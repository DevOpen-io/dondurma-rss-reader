import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    registerAppIconChannel(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }

  /// Settings > App icon: macOS only swaps the Dock icon of the running app
  /// (`DockIcon-<id>` images in Assets.xcassets); Dart applies it again at
  /// launch. Finder and Launchpad keep the bundle icon.
  private func registerAppIconChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "io.devopen.dondurma/app_icon", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "setIcon" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let id = (call.arguments as? [String: Any])?["id"] as? String else {
        result(FlutterError(code: "args", message: "id is required", details: nil))
        return
      }
      if id == "default" {
        NSApp.applicationIconImage = nil  // back to the bundle icon
        result(nil)
        return
      }
      guard let image = NSImage(named: "DockIcon-\(id)") else {
        result(FlutterError(code: "missing", message: "no image for \(id)", details: nil))
        return
      }
      NSApp.applicationIconImage = image
      result(nil)
    }
  }
}
