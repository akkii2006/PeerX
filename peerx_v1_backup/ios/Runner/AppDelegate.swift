import Flutter
import UIKit
import AVFoundation
import FirebaseCore
import FirebaseMessaging
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Initialize Firebase
    FirebaseApp.configure()

    // Set messaging delegate
    Messaging.messaging().delegate = self

    // Request notification permissions
    UNUserNotificationCenter.current().delegate = self
    let authOptions: UNAuthorizationOptions = [.alert, .badge, .sound]
    UNUserNotificationCenter.current().requestAuthorization(
      options: authOptions,
      completionHandler: { _, _ in }
    )
    application.registerForRemoteNotifications()

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // During a call: screen goes dark when held to the ear, and stays on otherwise.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PeerXCall") {
      let channel = FlutterMethodChannel(name: "peerx/call", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        let on = (call.arguments as? Bool) ?? false
        DispatchQueue.main.async {
          switch call.method {
          case "headset":
            let ports: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio]
            let found = AVAudioSession.sharedInstance().currentRoute.outputs.contains { ports.contains($0.portType) }
            result(found)
            return
          case "proximity": UIDevice.current.isProximityMonitoringEnabled = on
          case "keepAwake": UIApplication.shared.isIdleTimerDisabled = on
          default: break
          }
          result(nil)
        }
      }
    }
  }

  // Called when APNs gives us a device token — forward it to Firebase
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Messaging.messaging().apnsToken = deviceToken
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  // Called if APNs registration fails
  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    print("APNs registration failed: \(error.localizedDescription)")
  }
}

// MARK: - MessagingDelegate
extension AppDelegate: MessagingDelegate {
  func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
    // FCM token is available here — flutter_fire_messaging also picks this up automatically
    print("FCM token: \(fcmToken ?? "nil")")
  }
}