import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let engine = FlutterEngine(name: "dice-next", project: nil)
    let enableMultiView = NSSelectorFromString("enableMultiView")
    let appDelegate = NSApp.delegate as? AppDelegate
    if let appDelegate = appDelegate, engine.responds(to: enableMultiView) {
      // The macOS embedder requires this before attaching its first view.
      _ = engine.perform(enableMultiView)
      appDelegate.configureWindows(engine: engine, mainWindow: self)
      appDelegate.configureEditChannel(messenger: engine.binaryMessenger)
      RegisterGeneratedPlugins(registry: engine)
      engine.run(withEntrypoint: nil)
      self.contentViewController = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    } else {
      let controller = FlutterViewController()
      self.contentViewController = controller
      RegisterGeneratedPlugins(registry: controller)
      appDelegate?.configureEditChannel(messenger: controller.engine.binaryMessenger)
    }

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

    super.awakeFromNib()
  }

  override func close() {
    (NSApp.delegate as? AppDelegate)?.closeSettingsWindow()
    super.close()
  }
}
