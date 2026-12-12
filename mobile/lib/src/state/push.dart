import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'alerts.dart';
import 'providers.dart';

/// Firebase project values, from `dart_defines.json` (see the example file).
/// They identify the app to Firebase and are not secrets — the same values
/// ship inside every Firebase app — but they differ per project, so they are
/// not written into the source.
const _projectId = String.fromEnvironment('KAZI_FIREBASE_PROJECT_ID');
const _senderId = String.fromEnvironment('KAZI_FIREBASE_SENDER_ID');
const _apiKey = String.fromEnvironment('KAZI_FIREBASE_API_KEY');
const _androidAppId = String.fromEnvironment('KAZI_FIREBASE_ANDROID_APP_ID');
const _iosAppId = String.fromEnvironment('KAZI_FIREBASE_IOS_APP_ID');

String get _appId =>
    defaultTargetPlatform == TargetPlatform.iOS ? _iosAppId : _androidAppId;

/// Push needs a phone and a Firebase project. Without either — the browser
/// copy, a build without the defines — the app simply relies on the live
/// socket while open, as before.
bool get pushConfigured =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) &&
    _projectId.isNotEmpty &&
    _senderId.isNotEmpty &&
    _apiKey.isNotEmpty &&
    _appId.isNotEmpty;

/// Phone push: alerts that reach a closed app.
///
/// After sign-in this asks once for permission, registers the phone's token
/// with the API (`POST /me/devices`) and keeps it current as Firebase rotates
/// it. Signing out unregisters it (see [ApiClient.logout]), so a shared phone
/// stops getting the last person's news. Tapping an alert opens what it is
/// about. While the app is open, alerts are not shown as banners — the live
/// socket has already updated the screen.
final pushProvider = Provider<Push>((ref) {
  final push = Push(ref);
  ref.onDispose(push.dispose);
  ref.listen(sessionProvider, (_, next) => push.sync(), fireImmediately: true);
  return push;
});

class Push {
  Push(this._ref);

  final Ref _ref;
  bool _started = false;
  String? _registeredFor;
  final _subs = <StreamSubscription<dynamic>>[];

  Future<void> sync() async {
    if (!pushConfigured) return;
    final user = _ref.read(sessionProvider).user;
    if (user == null || user.isStaff) {
      _registeredFor = null;
      return;
    }
    if (_registeredFor == user.id) return;
    _registeredFor = user.id;
    try {
      await _start();
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      final token = await messaging.getToken();
      if (token != null) await _register(token);
    } catch (e) {
      // No Play services, APNs not set up, offline: the app still works on the
      // live socket. Try again at the next sign-in or app start.
      _registeredFor = null;
      debugPrint('push unavailable: $e');
    }
  }

  Future<void> _start() async {
    if (_started) return;
    _started = true;
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: _apiKey,
          appId: _appId,
          messagingSenderId: _senderId,
          projectId: _projectId,
        ),
      );
    }
    final messaging = FirebaseMessaging.instance;
    _subs
      ..add(messaging.onTokenRefresh.listen(_register))
      ..add(FirebaseMessaging.onMessageOpenedApp.listen(_open))
      // Open and on screen: the socket has it; just make sure the bell agrees.
      ..add(
        FirebaseMessaging.onMessage.listen(
          (_) => _ref.invalidate(unreadNotificationsProvider),
        ),
      );
    // The app was closed and this alert's tap launched it.
    final launch = await messaging.getInitialMessage();
    if (launch != null) {
      // Let the router settle on the signed-in home first.
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(launch));
    }
  }

  Future<void> _register(String token) async {
    final api = _ref.read(apiProvider);
    await api.registerDevice(
      token,
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
    );
  }

  void _open(RemoteMessage message) => openAlert(_ref, message.data);

  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
  }
}
