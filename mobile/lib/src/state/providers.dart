import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/i18n.dart';
import '../core/lifecycle.dart';
import '../core/location.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../features/jobs/history_filter.dart';

final apiProvider = Provider<ApiClient>((ref) {
  final client = ApiClient();
  client.language = () => ref.read(langProvider).name;
  // A request can finish after the app's state has been torn down (a test
  // ending, the app closing); there is then no session left to sign out of.
  client.onUnauthenticated = () {
    try {
      ref.read(sessionProvider.notifier).forceSignOut();
    } on StateError {
      /* already disposed */
    }
  };
  return client;
});

// --------------------------------------------------------------------- session

class SessionState {
  const SessionState({this.user, this.loading = true});
  final User? user;
  final bool loading;

  bool get signedIn => user != null;

  SessionState copyWith({User? user, bool? loading, bool clearUser = false}) =>
      SessionState(
        user: clearUser ? null : (user ?? this.user),
        loading: loading ?? this.loading,
      );
}

class SessionNotifier extends StateNotifier<SessionState> {
  SessionNotifier(this._ref) : super(const SessionState()) {
    restore();
  }

  final Ref _ref;
  ApiClient get _api => _ref.read(apiProvider);

  /// Reads the stored tokens and resolves the account behind them.
  Future<void> restore() async {
    var token = await _api.tokens.access;
    if (token == null && await _devSignIn()) {
      token = await _api.tokens.access;
    }
    if (token == null) {
      state = const SessionState(loading: false);
      return;
    }
    // Only the server saying no ends the session. No signal or a server
    // hiccup at launch used to clear the tokens too, signing people out for
    // opening the app on a weak network; now it waits and tries again.
    while (true) {
      try {
        final user = await _api.me();
        state = SessionState(user: user, loading: false);
        _ref.read(langProvider.notifier).state = user.locale == 'sw'
            ? Lang.sw
            : Lang.en;
        return;
      } on ApiException catch (e) {
        if (e.statusCode == 401 || e.statusCode == 403) {
          await _api.tokens.clear();
          state = const SessionState(loading: false);
          return;
        }
        if (!mounted) return;
        await nextPoll(const Duration(seconds: 3));
        if (!mounted) return;
      }
    }
  }

  /// Development only: `--dart-define=KAZI_DEV_SIGNIN_PHONE=+2557…` signs
  /// that account in at launch, for simulators nothing can type into. Debug
  /// builds only, and it needs the code a development API hands back (a real
  /// one sends it by SMS), so it can never work against production.
  Future<bool> _devSignIn() async {
    const phone = String.fromEnvironment('KAZI_DEV_SIGNIN_PHONE');
    if (!kDebugMode || phone.isEmpty) return false;
    try {
      final code = await _api.startPhone(phone);
      if (code == null) return false;
      await _api.verifyPhone(phone, code);
      return true;
    } on ApiException {
      return false;
    }
  }

  /// Re-reads the signed-in account after it has been edited.
  ///
  /// Deliberately not [restore]: that treats a failed read as a dead session
  /// and signs the person out, which is the wrong answer to a network blip
  /// while changing a profile picture. Here a failure changes nothing.
  Future<void> refreshUser() async {
    try {
      final user = await _api.me();
      state = state.copyWith(user: user, loading: false);
    } on ApiException {
      /* keep what we have */
    }
  }

  Future<void> signIn(String phone, String code) async {
    await _api.verifyPhone(phone, code);
    await restore();
  }

  /// Signs in with Apple or Google, then loads the account behind it.
  Future<void> signInWithProvider({
    required String provider,
    required String idToken,
    String? fullName,
  }) async {
    await _api.socialSignIn(
      provider: provider,
      idToken: idToken,
      fullName: fullName,
    );
    await restore();
  }

  Future<void> signOut() async {
    await _api.logout();
    state = const SessionState(loading: false);
  }

  /// Called when a refresh token is rejected mid-session.
  void forceSignOut() {
    state = const SessionState(loading: false);
  }
}

final sessionProvider = StateNotifierProvider<SessionNotifier, SessionState>(
  SessionNotifier.new,
);

// ----------------------------------------------------------------- preferences

const _langKey = 'kazi.lang';
const _themeKey = 'kazi.theme';

final langProvider = StateProvider<Lang>((ref) => Lang.en);
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);

/// Loads stored preferences once at startup and persists later changes.
Future<void> loadPreferences(WidgetRef ref) async {
  final prefs = await SharedPreferences.getInstance();
  final lang = prefs.getString(_langKey);
  final theme = prefs.getString(_themeKey);
  if (lang != null) {
    ref.read(langProvider.notifier).state = lang == 'sw' ? Lang.sw : Lang.en;
  }
  if (theme != null) {
    ref.read(themeModeProvider.notifier).state = switch (theme) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
  }
}

Future<void> persistLang(WidgetRef ref, Lang lang) async {
  ref.read(langProvider.notifier).state = lang;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_langKey, lang.name);
  // Keep the server copy in step so SMS and notifications use the same language.
  if (ref.read(sessionProvider).signedIn) {
    try {
      await ref.read(apiProvider).updateMe({'locale': lang.name});
    } on ApiException {
      // Preference is local-first; a failed sync is not worth interrupting for.
    }
  }
}

Future<void> persistThemeMode(WidgetRef ref, ThemeMode mode) async {
  ref.read(themeModeProvider.notifier).state = mode;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_themeKey, mode.name);
}

/// Identifies the signed-in account, or null when nobody is.
///
/// Every provider holding account data watches this. Riverpod caches a failure
/// as durably as a value, so a request made before sign-in — which the API
/// answers with 401 — used to keep replaying that error afterwards, leaving the
/// customer's own jobs missing with no way to retry. Depending on the account
/// key rebuilds them the moment the session changes, and stops one person's
/// data surviving into the next person's session.
final accountKeyProvider = Provider<String?>(
  (ref) => ref.watch(sessionProvider).user?.id,
);

// ----------------------------------------------------------------------- data

/// The trades catalogue. Pickers everywhere read it, so a failed load must
/// not stick: a provider keeps its error until something refreshes it, and a
/// blip at start-up (the API restarting, the phone between networks) left
/// "Add or remove skills" dead for the rest of the session. A failure retries
/// a few seconds later on its own.
final servicesProvider = FutureProvider<List<Service>>((ref) async {
  try {
    return await ref.watch(apiProvider).services();
  } catch (_) {
    final retry = Timer(const Duration(seconds: 3), ref.invalidateSelf);
    ref.onDispose(retry.cancel);
    rethrow;
  }
});

final addressesProvider = FutureProvider<List<Address>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).addresses();
});

/// The customer's default saved address, when they have one.
final homeAddressProvider = Provider<Address?>((ref) {
  final addresses =
      ref.watch(addressesProvider).valueOrNull ?? const <Address>[];
  if (addresses.isEmpty) return null;
  return addresses.firstWhere(
    (a) => a.isDefault,
    orElse: () => addresses.first,
  );
});

/// Where to search from.
///
/// The device's own position comes first — the question this app answers is
/// "who is near me right now" — then a saved address, then the city centre.
final customerLocationProvider = FutureProvider<ResolvedLocation>((ref) async {
  ref.watch(accountKeyProvider);
  final fromDevice = await deviceLocation();
  if (fromDevice != null) {
    return ResolvedLocation(fromDevice, LocationSource.device);
  }

  final saved = ref.watch(homeAddressProvider);
  if (saved != null) {
    return ResolvedLocation((
      lat: saved.lat,
      lng: saved.lng,
    ), LocationSource.savedAddress);
  }
  return const ResolvedLocation(darCentre, LocationSource.fallback);
});

final activeJobsProvider = FutureProvider<List<Job>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).jobs(active: true);
});

/// Everything finished, from both sides of the marketplace.
///
/// One account can hire and be hired, and the history tab only ever asked for
/// the customer side — so a worker's completed jobs appeared nowhere, which is
/// why they were being left in "Assigned to me".
/// What History is narrowed to; kept while switching tabs. Changing it
/// reloads [jobHistoryProvider] from the first page.
final historyFilterProvider = StateProvider<HistoryFilter>(
  (_) => const HistoryFilter(),
);

/// History, a page at a time — searched, filtered and sorted by the server,
/// so the whole record is reachable, not just the latest hundred.
final jobHistoryProvider = AsyncNotifierProvider<JobHistory, HistoryPage>(
  JobHistory.new,
);

class JobHistory extends AsyncNotifier<HistoryPage> {
  bool _loading = false;

  @override
  Future<HistoryPage> build() {
    ref.watch(accountKeyProvider);
    final filter = ref.watch(historyFilterProvider);
    return ref.watch(apiProvider).jobHistory(filter.params);
  }

  /// The next page, appended. Safe to call on every scroll tick.
  Future<void> loadMore() async {
    final page = state.valueOrNull;
    if (page == null || !page.hasMore || _loading || state.isLoading) return;
    _loading = true;
    try {
      final next = await ref
          .read(apiProvider)
          .jobHistory(
            ref.read(historyFilterProvider).params,
            offset: page.nextOffset!,
          );
      // The filter changed meanwhile: that page belongs to another list.
      if (identical(state.valueOrNull, page)) {
        state = AsyncData(page.append(next));
      }
    } on ApiException {
      // Offline: the list stays as it is; the next scroll tries again.
    } finally {
      _loading = false;
    }
  }
}

final nearbyWorkersProvider = FutureProvider<List<Worker>>((ref) async {
  ref.watch(accountKeyProvider);
  final location = await ref.watch(customerLocationProvider.future);
  return ref
      .watch(apiProvider)
      .workers(lat: location.coords.lat, lng: location.coords.lng);
});

/// The customer's position, named. Mirrors how a ride-hailing app fills in a
/// pickup point: the phone knows where you are, so the field fills itself.
final currentPlaceProvider = FutureProvider<Place>((ref) async {
  ref.watch(accountKeyProvider);
  final location = await ref.watch(customerLocationProvider.future);
  try {
    return await ref
        .watch(apiProvider)
        .reverseGeocode(location.coords.lat, location.coords.lng);
  } on ApiException {
    return Place(
      label:
          '${location.coords.lat.toStringAsFixed(4)}, ${location.coords.lng.toStringAsFixed(4)}',
      ward: null,
      city: 'Dar es Salaam',
      lat: location.coords.lat,
      lng: location.coords.lng,
      resolved: false,
    );
  }
});

final jobProvider = FutureProvider.family<Job, String>((ref, id) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).job(id);
});

/// Bids on a job, live: polled every three seconds while the screen is open,
/// so an offer arrives the moment it is made and a counter is answered while
/// both people are still looking.
final bidsProvider = StreamProvider.autoDispose.family<List<Bid>, String>((
  ref,
  jobId,
) async* {
  ref.watch(accountKeyProvider);
  final api = ref.watch(apiProvider);
  // Stops with the provider: a poll must not outlive what it polls for.
  var alive = true;
  try {
    ref.onDispose(() => alive = false);
  } on StateError {
    return; // closed before it first ran
  }
  while (alive) {
    try {
      yield await api.bids(jobId);
    } on ApiException catch (e) {
      // Offline: keep what is on screen until a poll gets through.
      if (e.statusCode != 0) yield const [];
    }
    await nextPoll(const Duration(seconds: 3));
  }
});

final matchesProvider = FutureProvider.family<List<Worker>, String>((
  ref,
  jobId,
) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).matches(jobId);
});

final workerProvider = FutureProvider.family<Worker, String>(
  (ref, id) => ref.watch(apiProvider).worker(id),
);

final workerReviewsProvider = FutureProvider.family<List<Review>, String>(
  (ref, id) => ref.watch(apiProvider).workerReviews(id),
);

final paymentMethodsProvider = FutureProvider<List<PaymentMethod>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).paymentMethods();
});

/// The notification panel, a page at a time (see [Notifications.loadMore]).
final notificationsProvider =
    AsyncNotifierProvider<Notifications, List<AppNotification>>(
      Notifications.new,
    );

class Notifications extends AsyncNotifier<List<AppNotification>> {
  static const _page = 30;

  /// Whether older alerts exist beyond the loaded ones.
  bool hasMore = false;
  bool _loading = false;

  @override
  Future<List<AppNotification>> build() async {
    ref.watch(accountKeyProvider);
    // A live refresh re-reads as many as were on screen (up to the API's
    // 50), so a new alert doesn't snap someone scrolled down back to the top.
    final had = state.valueOrNull?.length ?? 0;
    final limit = had.clamp(_page, 50);
    final rows = await ref.watch(apiProvider).notifications(limit: limit);
    hasMore = rows.length == limit;
    return rows;
  }

  Future<void> loadMore() async {
    final rows = state.valueOrNull;
    if (rows == null || rows.isEmpty || !hasMore || _loading) return;
    _loading = true;
    try {
      final next = await ref
          .read(apiProvider)
          .notifications(before: rows.last.id, limit: _page);
      if (identical(state.valueOrNull, rows)) {
        hasMore = next.length == _page;
        state = AsyncData([...rows, ...next]);
      }
    } on ApiException {
      // Offline: try again on the next scroll.
    } finally {
      _loading = false;
    }
  }
}

/// This person's plan: pay per job, or KAZI Plus / KAZI Pro.
final billingProvider = FutureProvider<Billing>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).billing();
});

/// What paying for this job costs this customer — the service fee is zero on
/// KAZI Plus, which the app cannot work out alone.
final paymentQuoteProvider = FutureProvider.family<PaymentQuote, String>((ref, jobId) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).quote(jobId);
});

/// One team request, re-read when anything on it changes (live events).
final teamRequestProvider = FutureProvider.family<TeamRequest, String>((ref, id) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).teamRequest(id);
});

/// A customer's spending and what they still owe (Account → Spending, and
/// the "payment waiting" reminder on home).
final spendingProvider = FutureProvider<Spending>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).spending();
});

/// The count on the bell, kept fresh while the app is open.
final unreadNotificationsProvider = StreamProvider<int>((ref) async* {
  ref.watch(accountKeyProvider);
  final api = ref.watch(apiProvider);
  var alive = true;
  try {
    ref.onDispose(() => alive = false);
  } on StateError {
    return; // closed before it first ran
  }
  while (alive) {
    try {
      yield await api.unreadNotifications();
    } on ApiException {
      // Keep the last count; the next poll may get through.
    }
    await nextPoll(const Duration(seconds: 20));
  }
});

/// Offers waiting on this worker, polled while the app is open.
///
/// An offer expires in well under a minute, so a stale list is worse than no
/// list — it is refreshed on a short interval rather than on navigation.
final myOffersProvider = StreamProvider<List<Offer>>((ref) async* {
  final api = ref.watch(apiProvider);
  if (!(ref.watch(sessionProvider).user?.isWorker ?? false)) {
    yield const [];
    return;
  }
  // Stops with the provider: a poll must not outlive what it polls for.
  var alive = true;
  try {
    ref.onDispose(() => alive = false);
  } on StateError {
    return; // closed before it first ran
  }
  while (alive) {
    try {
      yield await api.myOffers();
    } on ApiException catch (e) {
      // Offline: keep what is on screen until a poll gets through.
      if (e.statusCode != 0) yield const [];
    }
    await nextPoll(const Duration(seconds: 5));
  }
});

/// Statuses where a worker is on their way to, or at, a job.
const _travellingStatuses = {
  'worker_selected',
  'worker_en_route',
  'arrived',
  'in_progress',
};

/// Publishes a worker's position while they are on a job.
///
/// Nothing sent it before, so the customer's tracking map drew a line from the
/// worker's registered base that could never move. Only while there is live
/// work: a marketplace app that reports someone's position all day is a
/// tracking device, and the battery cost is not repaid by anything.
final workerLocationPublisherProvider = StreamProvider<DateTime?>((ref) async* {
  final api = ref.watch(apiProvider);
  ref.watch(accountKeyProvider);
  if (!(ref.watch(sessionProvider).user?.isWorker ?? false)) {
    yield null;
    return;
  }

  // Stops with the provider: a poll must not outlive what it polls for.

  var alive = true;

  try {
    ref.onDispose(() => alive = false);
  } on StateError {
    return; // closed before it first ran
  }

  while (alive) {
    final jobs = ref.read(workerJobsProvider).valueOrNull ?? const <Job>[];
    final onAJob = jobs.any((j) => _travellingStatuses.contains(j.status));
    // Also while simply available: it is what makes "Active now" true rather
    // than a switch someone left on, and it keeps the position the matching
    // engine ranks on from going stale.
    final available =
        ref.read(myWorkerProfileProvider).valueOrNull?.availability ==
        'available';
    if (onAJob || available) {
      final fix = await deviceLocation();
      if (fix != null) {
        try {
          await api.updateLocation(fix.lat, fix.lng);
          yield DateTime.now();
        } on ApiException {
          // A missed position is not worth surfacing; the next one is due in
          // fifteen seconds.
        }
      }
    }
    // On a job the customer is watching the map, so keep reporting even with
    // the app in the background; merely available, wait until it is back.
    if (onAJob) {
      await Future<void>.delayed(const Duration(seconds: 15));
    } else {
      await nextPoll(const Duration(seconds: 15));
    }
  }
});

/// A job re-read on a timer, for the screens that watch someone move.
final trackedJobProvider = StreamProvider.family<Job?, String>((
  ref,
  jobId,
) async* {
  final api = ref.watch(apiProvider);
  ref.watch(accountKeyProvider);
  // Stops with the provider: a poll must not outlive what it polls for.
  var alive = true;
  try {
    ref.onDispose(() => alive = false);
  } on StateError {
    return; // closed before it first ran
  }
  while (alive) {
    try {
      yield await api.job(jobId);
    } on ApiException catch (e) {
      // Offline: keep what is on screen until a poll gets through.
      if (e.statusCode != 0) yield null;
    }
    await nextPoll(const Duration(seconds: 10));
  }
});

/// The caller's own worker profile, or null if they are not a worker yet.
///
/// Null is an ordinary answer, not an error: "have you registered to work" is
/// the question the account screen asks on every load.
final myWorkerProfileProvider = FutureProvider<Worker?>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).myWorkerProfile();
});

/// This worker's own verification requests, newest first.
///
/// Separate from the profile because it answers a different question: the
/// profile says what level they hold, and this says what is still being
/// decided and what was sent for it.
final myVerificationsProvider = FutureProvider<List<VerificationRequest>>((
  ref,
) async {
  ref.watch(accountKeyProvider);
  if (!(ref.watch(sessionProvider).user?.isWorker ?? false)) return const [];
  try {
    return await ref.watch(apiProvider).myVerifications();
  } on ApiException {
    return const [];
  }
});

/// The worker's own live bids, polled so a counter-offer surfaces without them
/// hunting for the job again on the open board.
final myBidsProvider = StreamProvider<List<MyBid>>((ref) async* {
  final api = ref.watch(apiProvider);
  ref.watch(accountKeyProvider);
  if (!(ref.watch(sessionProvider).user?.isWorker ?? false)) {
    yield const [];
    return;
  }
  // Stops with the provider: a poll must not outlive what it polls for.
  var alive = true;
  try {
    ref.onDispose(() => alive = false);
  } on StateError {
    return; // closed before it first ran
  }
  while (alive) {
    try {
      yield await api.myBids();
    } on ApiException catch (e) {
      // Offline: keep what is on screen until a poll gets through.
      if (e.statusCode != 0) yield const [];
    }
    await nextPoll(const Duration(seconds: 4));
  }
});

/// Live search state for a bidding job, polled while the customer watches.
///
/// Each poll also widens the invitation server-side, so workers who have just
/// come free are reached without the customer touching anything.
final bidSearchProvider = StreamProvider.family<BidSearch?, String>((
  ref,
  jobId,
) async* {
  ref.watch(accountKeyProvider);
  final api = ref.watch(apiProvider);
  // Stops with the provider: a poll must not outlive what it polls for.
  var alive = true;
  try {
    ref.onDispose(() => alive = false);
  } on StateError {
    return; // closed before it first ran
  }
  while (alive) {
    try {
      yield await api.bidSearch(jobId);
    } on ApiException catch (e) {
      // Offline: keep what is on screen until a poll gets through.
      if (e.statusCode != 0) yield null;
    }
    await nextPoll(const Duration(seconds: 6));
  }
});

/// The offer currently out on a job the customer is watching.
final jobOfferProvider = StreamProvider.family<Offer?, String>((
  ref,
  jobId,
) async* {
  ref.watch(accountKeyProvider);
  final api = ref.watch(apiProvider);
  // Stops with the provider: a poll must not outlive what it polls for.
  var alive = true;
  try {
    ref.onDispose(() => alive = false);
  } on StateError {
    return; // closed before it first ran
  }
  while (alive) {
    try {
      yield await api.jobOffer(jobId);
    } on ApiException catch (e) {
      // Offline: keep what is on screen until a poll gets through.
      if (e.statusCode != 0) yield null;
    }
    await nextPoll(const Duration(seconds: 5));
  }
});

final openJobsProvider = FutureProvider<List<Job>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).openJobs();
});

/// Work the worker currently holds.
///
/// Unfiltered this returned every job they had ever been assigned, so
/// "Assigned to me" filled up with cancelled and paid ones and the work they
/// actually had to do was buried among them.
final workerJobsProvider = FutureProvider<List<Job>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).jobs(role: 'worker', active: true);
});

/// Work the worker has finished or lost.
final workerHistoryProvider = FutureProvider<List<Job>>((ref) {
  ref.watch(accountKeyProvider);
  return ref.watch(apiProvider).jobs(role: 'worker', active: false);
});

/// Which of the worker's skills the job lists are narrowed to; null is all.
///
/// One choice for the whole app, so narrowing to "Cleaning" on the home screen
/// also narrows the map and the jobs tab — the same question asked once.
final workSkillFilterProvider = StateProvider<String?>((ref) => null);

/// The open conversation, polled every two seconds while someone is looking
/// at it: close enough to live for "I'm at the gate", without a socket.
final chatProvider = StreamProvider.autoDispose.family<ChatState, String>((
  ref,
  jobId,
) async* {
  final api = ref.watch(apiProvider);
  // Stops with the provider: a poll must not outlive what it polls for.
  var alive = true;
  try {
    ref.onDispose(() => alive = false);
  } on StateError {
    return; // closed before it first ran
  }
  while (alive) {
    try {
      yield await api.chat(jobId);
    } on ApiException {
      /* keep what is on screen; the next poll may succeed */
    }
    await nextPoll(const Duration(seconds: 2));
  }
});

/// The conversation as seen from outside it, for the unread badge. Reads the
/// messages without opening them, so they stay unread until the chat is.
final unreadMessagesProvider = StreamProvider.autoDispose
    .family<List<JobMessage>, String>((ref, jobId) async* {
      final api = ref.watch(apiProvider);
      // Stops with the provider: a poll must not outlive what it polls for.
      var alive = true;
      try {
        ref.onDispose(() => alive = false);
      } on StateError {
        return; // closed before it first ran
      }
      while (alive) {
        try {
          yield await api.peekMessages(jobId);
        } on ApiException catch (e) {
          // Offline: keep what is on screen until a poll gets through.
          if (e.statusCode != 0) yield const [];
        }
        await nextPoll(const Duration(seconds: 5));
      }
    });

/// The inbox behind the chat icon, polled every five seconds so the badge
/// counts a message soon after it is sent. Empty for staff and signed-out.
final conversationsProvider = StreamProvider<List<Conversation>>((ref) async* {
  final api = ref.watch(apiProvider);
  ref.watch(accountKeyProvider);
  final user = ref.watch(sessionProvider).user;
  if (user == null || user.isStaff) {
    yield const [];
    return;
  }
  // Stops with the provider: a poll must not outlive what it polls for.
  var alive = true;
  try {
    ref.onDispose(() => alive = false);
  } on StateError {
    return; // closed before it first ran
  }
  while (alive) {
    try {
      yield await api.conversations();
    } on ApiException {
      /* keep the last good inbox */
    }
    await nextPoll(const Duration(seconds: 5));
  }
});

/// Messages waiting across every conversation: the number on the chat icon.
final unreadTotalProvider = Provider<int>(
  (ref) =>
      (ref.watch(conversationsProvider).valueOrNull ?? const <Conversation>[])
          .fold(0, (n, c) => n + c.unread),
);

/// The worker's earnings, for the home card and the earnings screen.
final earningsProvider = FutureProvider.autoDispose<Earnings?>((ref) async {
  ref.watch(accountKeyProvider);
  if (!(ref.watch(sessionProvider).user?.isWorker ?? false)) return null;
  try {
    return await ref.watch(apiProvider).earnings();
  } on ApiException catch (e) {
    if (e.statusCode == 404) return null; // no worker profile yet
    rethrow;
  }
});
