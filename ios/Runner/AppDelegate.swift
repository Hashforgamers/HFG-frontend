import Flutter
import UIKit
import GoogleMaps
import FBSDKCoreKit
import FirebaseCore
import FirebaseMessaging
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, MessagingDelegate {
  private let metaAppEventsChannelName = "com.hfg.hash/meta_app_events"
  /// Set by SceneDelegate when tapping a push started the app.
  var launchPush: UNNotificationResponse?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    FirebaseApp.configure()
    ApplicationDelegate.shared.initializeSDK()
    Settings.shared.graphAPIVersion = "v24.0"
    Settings.shared.isAutoLogAppEventsEnabled = true
    Settings.shared.isAdvertiserIDCollectionEnabled = true

    GMSServices.provideAPIKey("AIzaSyDjaI5XOoq4r0AbJVfDSz9tiQqLGBC_yNU")
    UNUserNotificationCenter.current().delegate = self
    application.registerForRemoteNotifications()
    Messaging.messaging().delegate = self

    // The window does not exist yet: UIKit creates it later, with the scene.
    // Plugins must still register here, not in didInitializeImplicitFlutterEngine:
    // firebase_messaging sets itself up from the didFinishLaunching notification.
    let messenger = registrar(forPlugin: "HashAppChannels")!.messenger()
    let channel = FlutterMethodChannel(name: "pem_channel", binaryMessenger: messenger)
    let metaChannel = FlutterMethodChannel(
      name: metaAppEventsChannelName,
      binaryMessenger: messenger
    )
    let launchPushChannel = FlutterMethodChannel(
      name: "com.hfg.hash/launch_push",
      binaryMessenger: messenger
    )

    launchPushChannel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "take" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self?.launchPush?.notification.request.content.userInfo)
      self?.launchPush = nil
    }

    channel.setMethodCallHandler { [weak self] (call, result) in
      switch call.method {
      case "getPrivateKey":
        if let key = self?.readPemFile(named: "flutter_private", withExtension: "pem") {
          result(key)
        } else {
          result(FlutterError(code: "UNAVAILABLE", message: "Private key not found", details: nil))
        }

      case "getPublicKey":
        if let key = self?.readPemFile(named: "public_key", withExtension: "pem") {
          result(key)
        } else {
          result(FlutterError(code: "UNAVAILABLE", message: "Public key not found", details: nil))
        }

      default:
        result(FlutterMethodNotImplemented)
      }
    }

    metaChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "activateApp":
        let arguments = call.arguments as? [String: Any] ?? [:]
        if let applicationId = arguments["applicationId"] as? String, !applicationId.isEmpty {
          AppEvents.shared.loggingOverrideAppID = applicationId
        }
        AppEvents.shared.activateApp()
        result(nil)

      case "logEvent":
        let arguments = call.arguments as? [String: Any] ?? [:]
        guard let eventName = arguments["name"] as? String else {
          result(FlutterError(code: "INVALID_ARGUMENT", message: "Event name is required", details: nil))
          return
        }

        let rawParams = arguments["parameters"] as? [String: Any] ?? [:]
        let parameters: [AppEvents.ParameterName: Any] = Dictionary(
          uniqueKeysWithValues: rawParams.map { key, value in
            (AppEvents.ParameterName(key), value)
          }
        )

        if let valueToSum = arguments["_valueToSum"] as? Double {
          AppEvents.shared.logEvent(AppEvents.Name(eventName), valueToSum: valueToSum, parameters: parameters)
        } else {
          AppEvents.shared.logEvent(AppEvents.Name(eventName), parameters: parameters)
        }
        result(nil)

      case "setAdvertiserTracking":
        let arguments = call.arguments as? [String: Any] ?? [:]
        let enabled = arguments["enabled"] as? Bool ?? false
        let collectId = arguments["collectId"] as? Bool ?? true
        Settings.shared.isAdvertiserTrackingEnabled = enabled
        Settings.shared.isAdvertiserIDCollectionEnabled = enabled && collectId
        result(nil)

      case "setGraphApiVersion":
        guard let version = call.arguments as? String else {
          result(FlutterError(code: "INVALID_ARGUMENT", message: "Graph API version string is required", details: nil))
          return
        }
        Settings.shared.graphAPIVersion = version
        result(nil)

      default:
        result(FlutterMethodNotImplemented)
      }
    }

    GeneratedPluginRegistrant.register(with: self)
    ApplicationDelegate.shared.application(
      application,
      didFinishLaunchingWithOptions: launchOptions
    )
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Messaging.messaging().apnsToken = deviceToken
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    print("Remote notification registration failed: \(error.localizedDescription)")
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
    if let fcmToken {
      print("FCM registration token refreshed: \(fcmToken)")
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .badge, .sound])
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    // Dart collects the push that started the app over launch_push. Forwarding
    // it too would send it before Dart listens, or open the screen twice.
    if response == launchPush {
      completionHandler()
      return
    }
    // Forward taps to the Flutter plugins (firebase_messaging,
    // flutter_local_notifications); without this no tap reaches Dart.
    super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
  }

  private func readPemFile(named: String, withExtension: String) -> String? {
    if let filePath = Bundle.main.path(forResource: named, ofType: withExtension) {
      do {
        let contents = try String(contentsOfFile: filePath, encoding: .utf8)
        return contents
      } catch {
        print("Error reading PEM file: \(error)")
      }
    }
    return nil
  }
}

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    let appDelegate = UIApplication.shared.delegate as? AppDelegate
    if let response = connectionOptions.notificationResponse,
      response.notification.request.content.userInfo["gcm.message_id"] != nil
    {
      appDelegate?.launchPush = response
    }

    super.scene(scene, willConnectTo: session, options: connectionOptions)

    // Some SDKs still look the window up on the app delegate.
    appDelegate?.window = window

    // UIKit delivers links that start the app only here, and app_links only
    // understands the "opened while running" callbacks.
    if !connectionOptions.urlContexts.isEmpty {
      self.scene(scene, openURLContexts: connectionOptions.urlContexts)
    }
    for activity in connectionOptions.userActivities {
      self.scene(scene, continue: activity)
    }
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    let unhandled = URLContexts.filter { context in
      !ApplicationDelegate.shared.application(
        UIApplication.shared,
        open: context.url,
        sourceApplication: context.options.sourceApplication,
        annotation: context.options.annotation
      )
    }
    if !unhandled.isEmpty {
      super.scene(scene, openURLContexts: unhandled)
    }
  }
}
