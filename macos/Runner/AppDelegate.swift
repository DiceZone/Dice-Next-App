import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate, NSWindowDelegate {
  private var editChannel: FlutterMethodChannel?
  private var asciiOnlyInput = false
  private var windowsChannel: FlutterMethodChannel?
  private var settingsWindow: SettingsWindow?
  private var settingsFrame: NSRect?

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  func configureWindows(engine: FlutterEngine, mainWindow: NSWindow) {
    let channel = FlutterMethodChannel(
      name: "zone.dice.dicenext/macos_windows",
      binaryMessenger: engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self, weak engine, weak mainWindow] call, result in
      guard let self = self, let engine = engine else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "mainViewId":
        // A Flutter hot restart can leave the previous native panel open.
        self.closeSettingsWindow()
        result((mainWindow?.contentViewController as? FlutterViewController)?.viewIdentifier)
      case "openSettings":
        let window = self.openSettingsWindow(engine: engine)
        window.title = call.arguments as? String ?? "Settings"
        window.makeKeyAndOrderFront(nil)
        window.invalidateShadow()
        result((window.contentViewController as? FlutterViewController)?.viewIdentifier)
      case "closeSettings":
        self.closeSettingsWindow()
        result(nil)
      case "beginSettingsDrag":
        self.settingsWindow?.beginDrag()
        result(nil)
      case "chooseSavePath":
        guard let arguments = call.arguments as? [String: Any],
              let filename = arguments["filename"] as? String,
              let viewID = arguments["viewId"] as? NSNumber,
              let source = [self.settingsWindow, mainWindow].compactMap({ $0 }).first(where: {
                ($0.contentViewController as? FlutterViewController)?.viewIdentifier == viewID.int64Value
              }) else {
          result(nil)
          return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        panel.beginSheetModal(for: source) { response in
          result(response == .OK ? panel.url?.path : nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    windowsChannel = channel
  }

  private func openSettingsWindow(engine: FlutterEngine) -> SettingsWindow {
    if let window = settingsWindow { return window }
    let window = SettingsWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
      styleMask: [.borderless, .resizable],
      backing: .buffered,
      defer: false
    )
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = true
    window.contentMinSize = NSSize(width: 720, height: 480)
    window.level = .normal
    window.isMovable = true
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    window.delegate = self
    let controller = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    controller.backgroundColor = .clear
    window.contentViewController = controller
    window.setContentSize(NSSize(width: 900, height: 640))
    window.center()
    if let frame = settingsFrame,
       NSScreen.screens.contains(where: { $0.visibleFrame.contains(frame) }) {
      window.setFrame(frame, display: false)
    }
    settingsWindow = window
    return window
  }

  func closeSettingsWindow() {
    settingsWindow?.close()
  }

  func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? SettingsWindow, window === settingsWindow else { return }
    settingsFrame = window.frame
    settingsWindow = nil
    windowsChannel?.invokeMethod(
      "settingsClosed",
      arguments: (window.contentViewController as? FlutterViewController)?.viewIdentifier
    )
  }

  func configureEditChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "zone.dice.dicenext/macos_edit",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "setAsciiOnlyInput" {
        self.asciiOnlyInput = (call.arguments as? Bool) ?? false
        self.applyAsciiOnlyInput()
        DispatchQueue.main.async { [weak self] in
          self?.applyAsciiOnlyInput()
        }
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    self.editChannel = channel
  }

  private func applyAsciiOnlyInput() {
    let allowed: [String]? = asciiOnlyInput ? [NSAllRomanInputSourcesLocaleIdentifier] : nil
    guard let window = NSApp.keyWindow ?? mainFlutterWindow else { return }

    if let responderView = window.firstResponder as? NSView,
       let inputContext = responderView.inputContext {
      if asciiOnlyInput {
        inputContext.discardMarkedText()
      }
      inputContext.allowedInputSourceLocales = allowed
    }

    if let rootView = window.contentViewController?.view ?? window.contentView {
      applyInputLocalesRecursively(in: rootView, allowed: allowed)
    }
  }

  private func applyInputLocalesRecursively(in view: NSView, allowed: [String]?) {
    if let textView = view as? NSTextView, let inputContext = textView.inputContext {
      if asciiOnlyInput {
        inputContext.discardMarkedText()
      }
      inputContext.allowedInputSourceLocales = allowed
    }
    for subview in view.subviews {
      applyInputLocalesRecursively(in: subview, allowed: allowed)
    }
  }

  @IBAction func handleEditCut(_ sender: Any?) {
    editChannel?.invokeMethod("cut", arguments: nil)
  }

  @IBAction func handleEditCopy(_ sender: Any?) {
    editChannel?.invokeMethod("copy", arguments: nil)
  }

  @IBAction func handleEditPaste(_ sender: Any?) {
    editChannel?.invokeMethod("paste", arguments: nil)
  }

  @IBAction func handleEditSelectAll(_ sender: Any?) {
    editChannel?.invokeMethod("selectAll", arguments: nil)
  }
}

private final class SettingsWindow: NSWindow {
  private var mouseDownEvent: NSEvent?

  override var canBecomeKey: Bool { true }

  func beginDrag() {
    guard let event = mouseDownEvent, (NSEvent.pressedMouseButtons & 1) != 0 else { return }
    mouseDownEvent = nil

    // The Window Server may consume mouse-up after taking over the drag.
    // Finish the Flutter pointer sequence before handing off the original press.
    if let release = NSEvent.mouseEvent(
      with: .leftMouseUp,
      location: event.locationInWindow,
      modifierFlags: event.modifierFlags,
      timestamp: max(event.timestamp, ProcessInfo.processInfo.systemUptime),
      windowNumber: event.windowNumber,
      context: nil,
      eventNumber: event.eventNumber,
      clickCount: event.clickCount,
      pressure: 0
    ) {
      contentViewController?.mouseUp(with: release)
    }
    performDrag(with: event)
  }

  override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .leftMouseDown:
      mouseDownEvent = event
    case .leftMouseUp:
      mouseDownEvent = nil
    default:
      break
    }
    super.sendEvent(event)
  }
}
