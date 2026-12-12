import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Lets KAZI's notifications show as banners while the app is open too.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// While KAZI is open, iOS asks whether a notification may still show. The
  /// answer used to get lost between plugins, so nothing appeared until the
  /// app was closed. KAZI's own alerts show as a banner with sound, like any
  /// messaging app; a Firebase push is left to Firebase, because the live
  /// connection has already shown that news as one of ours.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if notification.request.content.userInfo["gcm.message_id"] != nil {
      super.userNotificationCenter(
        center, willPresent: notification, withCompletionHandler: completionHandler)
      return
    }
    completionHandler([.banner, .list, .sound, .badge])
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
