import Cocoa
import Darwin
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate, NSWindowDelegate {
  private var editChannel: FlutterMethodChannel?
  private var asciiOnlyInput = false
  private var windowsChannel: FlutterMethodChannel?
  private var settingsWindow: SettingsWindow?
  private var settingsFrame: NSRect?
  private let bundledCoreHost = MacBundledCoreHost()

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationWillTerminate(_ notification: Notification) {
    bundledCoreHost.stopManagedCoreIfOwned()
  }

  private func hardwareInfo() -> [String: Any] {
    var fields: [String: Any] = [
      "manufacturer": "Apple", "ramBytes": Int64(ProcessInfo.processInfo.physicalMemory),
    ]
    for (field, name) in [("model", "hw.model"), ("cpu", "machdep.cpu.brand_string")] {
      var size = 0
      guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { continue }
      var text = [CChar](repeating: 0, count: size)
      if sysctlbyname(name, &text, &size, nil, 0) == 0 {
        fields[field] = String(cString: text)
      }
    }
    for (field, name) in [("physical", "hw.physicalcpu"),
                          ("l2Bytes", "hw.l2cachesize"), ("l3Bytes", "hw.l3cachesize")] {
      var value: Int64 = 0
      var size = MemoryLayout<Int64>.size
      if sysctlbyname(name, &value, &size, nil, 0) == 0, value > 0 {
        fields[field] = value
      }
    }
    fields["gpu"] = MTLCopyAllDevices().map { $0.name }.joined(separator: ", ")
    return fields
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
      case "hardwareInfo":
        result(self.hardwareInfo())
      case "processMemory":
        var info = task_vm_info_data_t()
        let capacity = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
          pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
          }
        }
        guard status == KERN_SUCCESS else {
          result(nil)
          return
        }
        result(["rss": Int64(info.resident_size), "compressed": Int64(info.compressed)])
      case "bundledCoreInfo":
        result(self.bundledCoreHost.info())
      case "restartBundledCore":
        DispatchQueue.global(qos: .userInitiated).async {
          let ok = self.bundledCoreHost.restart()
          DispatchQueue.main.async {
            result(ok)
          }
        }
      case "quitApp":
        result(true)
        DispatchQueue.main.async {
          self.closeSettingsWindow()
          NSApp.terminate(nil)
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

/// Inspects and restarts the bundled Dice!Next core inside macOS `.app` bundles.
private final class MacBundledCoreHost {
  private let lock = NSLock()
  private var managedProcess: Process?

  private var serverPath: String? {
    let env = ProcessInfo.processInfo.environment
    if let explicit = env["DICENEXT_BUNDLED_CORE_BIN"], !explicit.isEmpty,
       FileManager.default.isExecutableFile(atPath: explicit) {
      return explicit
    }
    let bundled = Bundle.main.bundleURL
      .appendingPathComponent("Contents/Resources/core/dice-next-server")
      .path
    return FileManager.default.isExecutableFile(atPath: bundled) ? bundled : nil
  }

  private var stateDirPath: String {
    let env = ProcessInfo.processInfo.environment
    if let explicit = env["DICENEXT_BUNDLED_CORE_STATE_DIR"], !explicit.isEmpty {
      return explicit
    }
    return FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support/DiceNext/Core")
      .path
  }

  private var pidFilePath: String {
    return (stateDirPath as NSString).appendingPathComponent(".core.pid")
  }

  private var panelUrlFilePath: String {
    return (stateDirPath as NSString).appendingPathComponent(".panel-url")
  }

  func info() -> [String: Any] {
    let bundled = serverPath != nil
    let running = bundled && isRunning()
    let panelUrl = bundled ? readPanelUrl() : nil
    var map: [String: Any] = [
      "bundled": bundled,
      "running": running,
      "stateDir": stateDirPath,
    ]
    if let url = panelUrl {
      map["panelUrl"] = url
    }
    return map
  }

  func isRunning() -> Bool {
    lock.lock()
    let owned = managedProcess
    lock.unlock()
    if let proc = owned, proc.isRunning {
      return true
    }
    guard let pid = readPid(), pid > 0 else { return false }
    return isPidAlive(pid)
  }

  func restart() -> Bool {
    guard let server = serverPath else { return false }
    let stateDir = stateDirPath
    try? FileManager.default.createDirectory(
      atPath: stateDir,
      withIntermediateDirectories: true
    )

    stopExistingCore()
    try? FileManager.default.removeItem(atPath: panelUrlFilePath)

    let process = Process()
    process.executableURL = URL(fileURLWithPath: server)
    process.currentDirectoryURL = URL(fileURLWithPath: stateDir)
    var env = ProcessInfo.processInfo.environment
    env["DICENEXT_APP_MANAGED"] = "1"
    env.removeValue(forKey: "DICENEXT_BUNDLED_CORE_URL")
    process.environment = env
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice

    do {
      try process.run()
    } catch {
      return false
    }

    let spawnedPid = process.processIdentifier
    writePid(spawnedPid)
    process.terminationHandler = { [weak self] _ in
      self?.clearPidIfMatching(spawnedPid)
    }

    lock.lock()
    managedProcess = process
    lock.unlock()
    return true
  }

  func stopManagedCoreIfOwned() {
    lock.lock()
    let proc = managedProcess
    managedProcess = nil
    lock.unlock()
    guard let proc = proc else { return }
    let pid = proc.processIdentifier
    if proc.isRunning {
      kill(pid, SIGTERM)
      let deadline = Date().addingTimeInterval(5.0)
      while proc.isRunning && Date() < deadline {
        Thread.sleep(forTimeInterval: 0.1)
      }
      if proc.isRunning {
        kill(pid, SIGKILL)
      }
    }
    clearPidIfMatching(pid)
  }

  private func stopExistingCore() {
    lock.lock()
    let owned = managedProcess
    managedProcess = nil
    lock.unlock()

    var targetPid: pid_t = 0
    if let owned = owned, owned.isRunning {
      targetPid = owned.processIdentifier
    } else if let recorded = readPid(), recorded > 0, isPidAlive(recorded) {
      targetPid = recorded
    }

    if targetPid > 0 {
      kill(targetPid, SIGTERM)
      let deadline = Date().addingTimeInterval(5.0)
      while isPidAlive(targetPid) && Date() < deadline {
        Thread.sleep(forTimeInterval: 0.1)
      }
      if isPidAlive(targetPid) {
        kill(targetPid, SIGKILL)
        let killDeadline = Date().addingTimeInterval(1.5)
        while isPidAlive(targetPid) && Date() < killDeadline {
          Thread.sleep(forTimeInterval: 0.05)
        }
      }
      clearPidIfMatching(targetPid)
    }
  }

  private func isPidAlive(_ pid: pid_t) -> Bool {
    if pid <= 0 { return false }
    if kill(pid, 0) == 0 { return true }
    return errno == EPERM
  }

  private func readPid() -> pid_t? {
    guard let text = try? String(contentsOfFile: pidFilePath, encoding: .utf8) else {
      return nil
    }
    return pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private func writePid(_ pid: pid_t) {
    try? "\(pid)\n".write(toFile: pidFilePath, atomically: true, encoding: .utf8)
  }

  private func clearPidIfMatching(_ pid: pid_t) {
    if readPid() == pid {
      try? FileManager.default.removeItem(atPath: pidFilePath)
    }
  }

  private func readPanelUrl() -> String? {
    guard let raw = try? String(contentsOfFile: panelUrlFilePath, encoding: .utf8) else {
      return nil
    }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    return trimmed.hasPrefix("http://") ? trimmed : nil
  }
}
