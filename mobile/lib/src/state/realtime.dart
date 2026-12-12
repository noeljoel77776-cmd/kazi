import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../core/lifecycle.dart';
import 'alerts.dart';
import 'providers.dart';
import 'push.dart';

/// Whether the other person in a job's chat is typing right now — set by a
/// live event, cleared a few seconds later or when their message arrives.
final liveTypingProvider = StateProvider.family<bool, String>((_, __) => false);

/// The app's one live-updates connection.
///
/// The server sends a short signal when something this person can see has
/// changed — "the bids on job X", "a new notification" — and this refreshes
/// exactly the screens that show it. Polling carries on underneath at a much
/// slower pace, so a dropped socket costs freshness, never correctness.
final realtimeProvider = Provider<Realtime>((ref) {
  final live = Realtime(ref);
  ref.onDispose(live.dispose);
  // Connect for whoever is signed in; reconnect when that changes.
  ref.listen(sessionProvider, (_, next) => live.sync(), fireImmediately: true);
  return live;
});

class Realtime {
  Realtime(this._ref) {
    appForeground.addListener(sync);
  }

  final Ref _ref;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _retry;
  Timer? _ping;
  int _attempt = 0;
  int _hellos = 0;
  bool _disposed = false;
  final _typingTimers = <String, Timer>{};

  bool get _wanted {
    final user = _ref.read(sessionProvider).user;
    // Kept connected in the background too: that is what lets news arrive as
    // a system notification while the phone is in a pocket. One quiet socket
    // with a ping every 25 s costs far less than the polls it replaced, which
    // still pause in the background. The system may suspend the app later;
    // it reconnects when it is opened again.
    return !_disposed && user != null && !user.isStaff;
  }

  /// Connects or disconnects to match: signed in and on screen means connected.
  void sync() {
    if (_wanted) {
      if (_channel == null && _retry == null) unawaited(_connect());
    } else {
      _close();
    }
  }

  Future<void> _connect() async {
    final api = _ref.read(apiProvider);
    final token = await api.freshAccessToken();
    if (token == null || !_wanted || _channel != null) return;
    final base = Uri.parse(api.baseUrl);
    // The token travels as the first message, never in the URL: URLs are
    // written to access and proxy logs.
    final url = base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: '${base.path}/live',
    );
    try {
      final channel = WebSocketChannel.connect(url);
      _channel = channel;
      await channel.ready;
      channel.sink.add(jsonEncode({'token': token}));
      _sub = channel.stream.listen(
        _onMessage,
        onDone: _lost,
        onError: (_) => _lost(),
        cancelOnError: true,
      );
      // Some mobile networks drop a connection that stays quiet.
      _ping = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _channel?.sink.add('ping');
        } catch (_) {}
      });
    } catch (_) {
      _lost();
    }
  }

  void _lost() {
    _teardown();
    if (!_wanted) return;
    // Back off: 1, 2, 4 … 30 seconds. Polling covers the gap meanwhile.
    final seconds = (1 << _attempt).clamp(1, 30);
    _attempt = (_attempt + 1).clamp(0, 5);
    _retry = Timer(Duration(seconds: seconds), () {
      _retry = null;
      sync();
    });
  }

  void _teardown() {
    realtimeLive.value = false;
    _ping?.cancel();
    _ping = null;
    unawaited(_sub?.cancel());
    _sub = null;
    try {
      unawaited(_channel?.sink.close());
    } catch (_) {}
    _channel = null;
  }

  void _close() {
    _retry?.cancel();
    _retry = null;
    _teardown();
  }

  void dispose() {
    _disposed = true;
    appForeground.removeListener(sync);
    for (final t in _typingTimers.values) {
      t.cancel();
    }
    _close();
  }

  void _onMessage(dynamic raw) {
    if (raw is! String || raw == 'pong') return;
    final Map<String, dynamic> event;
    try {
      event = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final data = (event['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    final jobId = data['job_id'] as String?;
    final r = _ref;
    switch (event['type']) {
      case 'hello':
        // Signed in on the socket: from here the server pushes changes.
        _attempt = 0;
        realtimeLive.value = true;
        // Back after being away (in the background, offline): whatever
        // changed meanwhile — on another device too — was not heard live.
        if (_hellos++ > 0) _sync('all', null);
      case 'notification':
        // A real system notification. With phone push set up and the app
        // put away, Firebase shows this one, so it is not shown twice.
        if (appForeground.value || !pushConfigured) {
          unawaited(r.read(alertsProvider).show(data));
        }
        r
          ..invalidate(unreadNotificationsProvider)
          ..invalidate(notificationsProvider)
          ..invalidate(myOffersProvider)
          ..invalidate(myBidsProvider);
        if (data['kind'] == 'bid_invite') r.invalidate(openJobsProvider);
        if (jobId != null) r.invalidate(jobProvider(jobId));
      case 'bids':
        r
          ..invalidate(myBidsProvider)
          ..invalidate(teamRequestProvider);
        if (jobId != null) {
          r
            ..invalidate(bidsProvider(jobId))
            ..invalidate(bidSearchProvider(jobId))
            ..invalidate(jobProvider(jobId));
        }
      case 'account':
        // Suspended or reinstated: the banner and the controls follow now.
        unawaited(r.read(sessionProvider.notifier).refreshUser());
        r
          ..invalidate(myWorkerProfileProvider)
          ..invalidate(myOffersProvider)
          ..invalidate(openJobsProvider);
      case 'job':
        _jobsChanged(jobId);
      case 'sync':
        // The same person changed something on another phone or the
        // website (or this one): re-read that area so every screen agrees.
        _sync(data['area'] as String? ?? 'all', jobId);
      case 'chat':
        r.invalidate(conversationsProvider);
        if (jobId != null) {
          r
            ..invalidate(chatProvider(jobId))
            ..invalidate(unreadMessagesProvider(jobId));
          _typing(jobId, false);
        }
      case 'typing':
        if (jobId != null) _typing(jobId, true);
      case 'location':
        // The worker this customer is waiting for moved: refresh the tracker.
        for (final id in _trackedJobs()) {
          r.invalidate(trackedJobProvider(id));
        }
    }
  }

  void _jobsChanged(String? jobId) {
    final r = _ref;
    r
      ..invalidate(teamRequestProvider)
      ..invalidate(spendingProvider)
      ..invalidate(jobHistoryProvider)
      ..invalidate(activeJobsProvider)
      ..invalidate(workerJobsProvider)
      ..invalidate(workerHistoryProvider)
      ..invalidate(openJobsProvider)
      ..invalidate(myOffersProvider)
      ..invalidate(myBidsProvider)
      ..invalidate(myWorkerProfileProvider)
      ..invalidate(conversationsProvider)
      ..invalidate(earningsProvider);
    if (jobId != null) {
      r
        ..invalidate(jobProvider(jobId))
        ..invalidate(trackedJobProvider(jobId))
        ..invalidate(bidsProvider(jobId))
        ..invalidate(paymentQuoteProvider(jobId));
    }
  }

  /// Re-reads one area of this person's own data after a change elsewhere.
  void _sync(String area, String? jobId) {
    final r = _ref;
    final all = area == 'all';
    if (all || area == 'profile') {
      unawaited(r.read(sessionProvider.notifier).refreshUser());
      r.invalidate(myVerificationsProvider);
    }
    if (all || area == 'billing') {
      r
        ..invalidate(billingProvider)
        ..invalidate(paymentQuoteProvider);
    }
    if (all || area == 'payment_methods') r.invalidate(paymentMethodsProvider);
    if (all || area == 'addresses') {
      r
        ..invalidate(addressesProvider)
        ..invalidate(homeAddressProvider);
    }
    if (all || area == 'notifications') {
      r
        ..invalidate(notificationsProvider)
        ..invalidate(unreadNotificationsProvider);
    }
    if (all || area == 'worker') {
      r
        ..invalidate(myWorkerProfileProvider)
        ..invalidate(openJobsProvider)
        ..invalidate(earningsProvider);
    }
    if (all || area == 'jobs') _jobsChanged(jobId);
  }

  void _typing(String jobId, bool on) {
    _typingTimers.remove(jobId)?.cancel();
    _ref.read(liveTypingProvider(jobId).notifier).state = on;
    if (on) {
      _typingTimers[jobId] = Timer(const Duration(seconds: 5), () {
        _typingTimers.remove(jobId);
        _ref.read(liveTypingProvider(jobId).notifier).state = false;
      });
    }
  }

  /// Jobs the customer is watching someone travel to.
  Iterable<String> _trackedJobs() {
    final jobs = _ref.read(activeJobsProvider).valueOrNull ?? const [];
    return jobs
        .where(
          (j) => const {
            'worker_selected',
            'worker_en_route',
            'arrived',
          }.contains(j.status),
        )
        .map((j) => j.id);
  }
}
