import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerAppIconChannel(messenger: engineBridge.applicationRegistrar.messenger())
  }

  /// Settings > App icon: alternate icons are the `AppIcon-<id>` sets in
  /// Assets.xcassets, listed in ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES.
  /// iOS shows its own "icon changed" alert.
  private func registerAppIconChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "io.devopen.dondurma/app_icon", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let app = UIApplication.shared
      switch call.method {
      case "isSupported":
        result(app.supportsAlternateIcons)
      case "currentIcon":
        let name = app.alternateIconName
        result(name.map { String($0.dropFirst("AppIcon-".count)) } ?? "default")
      case "setIcon":
        guard let id = (call.arguments as? [String: Any])?["id"] as? String else {
          result(FlutterError(code: "args", message: "id is required", details: nil))
          return
        }
        guard app.supportsAlternateIcons else {
          result(FlutterError(code: "unsupported", message: nil, details: nil))
          return
        }
        let name = id == "default" ? nil : "AppIcon-\(id)"
        if app.alternateIconName == name {
          result(nil)
          return
        }
        app.setAlternateIconName(name) { error in
          // Flutter results must be delivered on the main thread.
          DispatchQueue.main.async {
            if let error = error {
              result(FlutterError(code: "failed", message: error.localizedDescription, details: nil))
            } else {
              result(nil)
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
