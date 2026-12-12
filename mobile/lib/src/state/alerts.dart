import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../router.dart';
import 'providers.dart';

/// System notifications — the banner, sound and lock-screen entry every other
/// app shows — for news that arrives over the live socket.
///
/// The socket stays connected while the app is open or recently put away, so
/// "new job request", "offer accepted" or a chat message appear as a real
/// notification, not only as a dot on the bell. Reaching a phone whose app
/// was closed long ago is phone push's job (state/push.dart); when push is set
/// up and the app is in the background, Firebase shows the notification and
/// this stays quiet, so nothing appears twice.
final alertsProvider = Provider<Alerts>((ref) {
  final alerts = Alerts(ref);
  ref.listen(sessionProvider, (_, next) => alerts.sync(), fireImmediately: true);
  return alerts;
});

/// Same channel id as the Android channel MainActivity creates and the API
/// names in pushes, so every KAZI notification shares one setting.
const _channel = AndroidNotificationDetails(
  'kazi_alerts',
  'Jobs and messages',
  channelDescription: 'New job requests, offers, arrivals and chat',
  importance: Importance.high,
  priority: Priority.high,
  icon: 'ic_notification',
  color: Color(0xFF0E6B5C),
);

const _details = NotificationDetails(
  android: _channel,
  iOS: DarwinNotificationDetails(
    presentAlert: true,
    presentBanner: true,
    presentList: true,
    presentSound: true,
    presentBadge: true,
  ),
);

bool get _supported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

class Alerts {
  Alerts(this._ref);

  final Ref _ref;
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<bool>? _ready;
  String? _askedFor;

  Future<bool> _init() => _ready ??= () async {
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
          iOS: DarwinInitializationSettings(
            // Asked once someone is signed in (see [sync]), not at launch on
            // the sign-in screen, where "KAZI would like to notify you" has
            // no reason attached yet.
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (r) => _openPayload(r.payload),
      );
      // Opened by tapping one of ours while the app was not running.
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        final payload = launch!.notificationResponse?.payload;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _openPayload(payload),
        );
      }
      return true;
    } catch (e) {
      debugPrint('notifications unavailable: $e');
      return false;
    }
  }();

  /// Asks for permission once per signed-in account.
  Future<void> sync() async {
    if (!_supported) return;
    final user = _ref.read(sessionProvider).user;
    if (user == null || user.isStaff || _askedFor == user.id) return;
    _askedFor = user.id;
    if (!await _init()) return;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('notification permission: $e');
    }
  }

  /// Shows a live `notification` event as a system notification.
  Future<void> show(Map<String, dynamic> data) async {
    if (!_supported) return;
    final title = data['title'] as String?;
    if (title == null || title.isEmpty) return;
    final user = _ref.read(sessionProvider).user;
    if (user == null || user.isStaff) return;
    if (!await _init()) return;
    final id = (data['notification_id'] as String?) ?? '$title${data['body']}';
    try {
      await _plugin.show(
        // The same alert twice (a reconnect replaying it) replaces itself.
        id: id.hashCode & 0x7fffffff,
        title: title,
        body: data['body'] as String?,
        notificationDetails: _details,
        payload: jsonEncode({
          for (final k in const ['job_id', 'offer_id', 'kind'])
            if (data[k] != null) k: data[k],
        }),
      );
    } catch (e) {
      debugPrint('notification not shown: $e');
    }
  }

  void _openPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      openAlert(_ref, (jsonDecode(payload) as Map).cast<String, dynamic>());
    } catch (_) {
      /* a malformed payload just opens nothing */
    }
  }
}

/// Where tapping a notification goes — shared by these and phone pushes.
void openAlert(Ref ref, Map<String, dynamic> data) {
  final context = rootNavigatorKey.currentContext;
  if (context == null) return;
  ref.invalidate(unreadNotificationsProvider);
  final user = ref.read(sessionProvider).user;
  final jobId = data['job_id'] as String?;
  if (data['offer_id'] != null && user?.isWorker == true) {
    // A job request: the request sheet pops over home by itself.
    context.go('/');
  } else if (jobId != null && jobId.isNotEmpty) {
    context.push('/jobs/$jobId');
  } else {
    context.push('/notifications');
  }
}
