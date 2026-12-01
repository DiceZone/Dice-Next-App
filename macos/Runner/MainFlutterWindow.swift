import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // Seamless AppFlowy / Linear style native macOS titlebar integration
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    self.toolbarStyle = .unifiedCompact
    self.minSize = NSSize(width: 400, height: 640)

    var frame = self.frame
    if frame.size.width < 1180 || frame.size.height < 760 {
      frame.size = NSSize(width: 1280, height: 820)
    }
    self.setFrame(frame, display: true)
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    if let appDelegate = NSApp.delegate as? AppDelegate {
      appDelegate.configureEditChannel(
        messenger: flutterViewController.engine.binaryMessenger
      )
    }

    super.awakeFromNib()
  }
}
