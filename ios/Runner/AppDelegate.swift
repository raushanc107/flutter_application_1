import Flutter
import UIKit
import WidgetKit
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "com.khatabook.backup.periodic", frequency: nil)

    // Lets reminders be shown and their taps reach the app.
    UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Called once the Flutter engine exists (UIScene lifecycle, required on iOS 27+).
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    WidgetBridge.shared.attach(engineBridge.applicationRegistrar.messenger())
  }
}

/// Passes the ledger's figures to the widgets, and their taps to the app.
final class WidgetBridge {
  static let shared = WidgetBridge()

  private var channel: FlutterMethodChannel?
  /// A tap that came before the app could take it.
  private var waiting: String?
  private var listening = false

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "hisabdiary/widgets", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "update":
        UserDefaults(suiteName: "group.com.raushan.khatabook")?
          .set(call.arguments as? String, forKey: "data")
        WidgetCenter.shared.reloadAllTimelines()
        result(nil)
      case "takeLink":
        self?.listening = true
        result(self?.waiting)
        self?.waiting = nil
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// True when [url] is a widget's.
  func open(_ url: URL) -> Bool {
    guard url.scheme == "hisabdiary-widget" else { return false }
    let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
    let link = parts?.queryItems?.first { $0.name == "link" }?.value ?? "home"
    if listening {
      channel?.invokeMethod("open", arguments: link)
    } else {
      waiting = link
    }
    return true
  }
}

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    for context in connectionOptions.urlContexts {
      _ = WidgetBridge.shared.open(context.url)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    let others = URLContexts.filter { !WidgetBridge.shared.open($0.url) }
    if !others.isEmpty { super.scene(scene, openURLContexts: others) }
  }
}
