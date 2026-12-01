import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var editChannel: FlutterMethodChannel?
  private var asciiOnlyInput = false

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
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
    guard let window = mainFlutterWindow ?? NSApp.keyWindow else { return }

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
