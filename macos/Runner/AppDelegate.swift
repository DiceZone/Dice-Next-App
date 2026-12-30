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
  private var mainWindow: NSWindow?
  /// Set once the menu bar icon exists, from which the window opens again.
  private var closeToTray = false
  private let bundledCoreHost = MacBundledCoreHost()

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return !closeToTray
  }

  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    showMainWindow()
    return false
  }

  private func showMainWindow() {
    guard let window = mainWindow else { return }
    if window.isMiniaturized { window.deminiaturize(nil) }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationWillTerminate(_ notification: Notification) {
    bundledCoreHost.stopManagedCores()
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
    self.mainWindow = mainWindow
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
      case "setCloseToTray":
        self.closeToTray = call.arguments as? Bool ?? false
        result(nil)
      case "show":
        self.showMainWindow()
        result(nil)
      case "openTrayMenu":
        let objects = (call.arguments as? [Int] ?? []).compactMap { UnsafeRawPointer(bitPattern: $0) }
        if objects.count == 2 {
          let item = Unmanaged<NSStatusItem>.fromOpaque(objects[0]).takeUnretainedValue()
          let menu = Unmanaged<NSMenu>.fromOpaque(objects[1]).takeUnretainedValue()
          // Not on the main queue, which stands still until the menu closes.
          RunLoop.main.perform {
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
          }
        }
        result(nil)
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
        result(self.bundledCoreHost.info(stateDir: self.coreStateDir(call)))
      case "restartBundledCore", "stopBundledCore":
        let stateDir = self.coreStateDir(call)
        let restart = call.method == "restartBundledCore"
        DispatchQueue.global(qos: .userInitiated).async {
          let ok = restart
            ? self.bundledCoreHost.restart(stateDir: stateDir)
            : self.bundledCoreHost.stop(stateDir: stateDir)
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

  /// The folder of the core a call is about; nil means the App's own core.
  private func coreStateDir(_ call: FlutterMethodCall) -> String? {
    return (call.arguments as? [String: Any])?["stateDir"] as? String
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

/// Inspects, starts and stops the Dice!Next cores of a macOS `.app` bundle.
///
/// All cores run the same program from the bundle, each in a folder of its own:
/// the App's own core, which `cross-compile/macos/app-launcher.c` of Dice-Next
/// prepares and starts before the App, and those the user added, whose folders
/// `lib/platform/bundled_core_host.dart` passes in.
private final class MacBundledCoreHost {
  private let lock = NSLock()
  /// Cores started by this process, by folder.
  private var managed: [String: Process] = [:]
  private var quitting = false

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

  private var mainStateDir: String {
    let env = ProcessInfo.processInfo.environment
    if let explicit = env["DICENEXT_BUNDLED_CORE_STATE_DIR"], !explicit.isEmpty {
      return explicit
    }
    return FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support/DiceNext/Core")
      .path
  }

  private func pidFile(_ dir: String) -> String {
    return (dir as NSString).appendingPathComponent(".core.pid")
  }

  private func panelUrlFile(_ dir: String) -> String {
    return (dir as NSString).appendingPathComponent(".panel-url")
  }

  func info(stateDir: String?) -> [String: Any] {
    let dir = stateDir ?? mainStateDir
    let server = serverPath
    var map: [String: Any] = [
      "bundled": server != nil,
      "running": server != nil && corePid(dir) != nil,
      "stateDir": dir,
    ]
    if let server = server {
      map["server"] = server
      if let url = readPanelUrl(dir) {
        map["panelUrl"] = url
      }
    }
    return map
  }

  func restart(stateDir: String?) -> Bool {
    guard let server = serverPath else { return false }
    let dir = stateDir ?? mainStateDir
    try? FileManager.default.createDirectory(
      atPath: dir,
      withIntermediateDirectories: true
    )

    guard stop(stateDir: dir) else { return false }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: server)
    process.currentDirectoryURL = URL(fileURLWithPath: dir)
    var env = ProcessInfo.processInfo.environment
    env["DICENEXT_APP_MANAGED"] = "1"
    env.removeValue(forKey: "DICENEXT_BUNDLED_CORE_URL")
    process.environment = env
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice

    // Quitting must see every core that was started.
    lock.lock()
    defer { lock.unlock() }
    guard !quitting else { return false }
    do {
      try process.run()
    } catch {
      return false
    }

    let spawnedPid = process.processIdentifier
    writePid(spawnedPid, dir)
    process.terminationHandler = { [weak self] _ in
      self?.clearPid(ifMatching: spawnedPid, dir)
    }
    managed[dir] = process
    return true
  }

  /// Shuts a core down cleanly, whether this process or the launcher started
  /// it. Returns whether it is gone.
  func stop(stateDir: String?) -> Bool {
    let dir = stateDir ?? mainStateDir
    lock.lock()
    managed.removeValue(forKey: dir)
    lock.unlock()

    var gone = true
    if let pid = corePid(dir) {
      kill(pid, SIGTERM)
      gone = waitForExit([pid], seconds: 5.0)
      if !gone {
        kill(pid, SIGKILL)
        gone = waitForExit([pid], seconds: 1.5)
      }
      if gone { clearPid(ifMatching: pid, dir) }
    }
    if gone { try? FileManager.default.removeItem(atPath: panelUrlFile(dir)) }
    return gone
  }

  /// Stops the cores this process started, all at once. The launcher's watcher
  /// stops the others when the App exits.
  func stopManagedCores() {
    lock.lock()
    quitting = true
    let cores = managed
    managed = [:]
    lock.unlock()
    let pids = cores.values.filter { $0.isRunning }.map { $0.processIdentifier }
    pids.forEach { kill($0, SIGTERM) }
    if !waitForExit(pids, seconds: 5.0) {
      pids.filter(isCore).forEach { kill($0, SIGKILL) }
    }
    for (dir, process) in cores {
      clearPid(ifMatching: process.processIdentifier, dir)
    }
  }

  private func waitForExit(_ pids: [pid_t], seconds: TimeInterval) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while pids.contains(where: isCore) {
      if Date() >= deadline { return false }
      Thread.sleep(forTimeInterval: 0.1)
    }
    return true
  }

  /// The recorded process of the core in `dir` while it is alive.
  private func corePid(_ dir: String) -> pid_t? {
    lock.lock()
    let owned = managed[dir]
    lock.unlock()
    if let owned = owned, owned.isRunning { return owned.processIdentifier }
    guard let pid = readPid(dir), isCore(pid) else { return nil }
    return pid
  }

  /// After a crash or a reboot a recorded number may belong to another program.
  private func isCore(_ pid: pid_t) -> Bool {
    guard pid > 0 else { return false }
    var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return false }
    return String(cString: path).hasSuffix("/dice-next-server")
  }

  private func readPid(_ dir: String) -> pid_t? {
    guard let text = try? String(contentsOfFile: pidFile(dir), encoding: .utf8) else {
      return nil
    }
    return pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private func writePid(_ pid: pid_t, _ dir: String) {
    try? "\(pid)\n".write(toFile: pidFile(dir), atomically: true, encoding: .utf8)
  }

  private func clearPid(ifMatching pid: pid_t, _ dir: String) {
    if readPid(dir) == pid {
      try? FileManager.default.removeItem(atPath: pidFile(dir))
    }
  }

  private func readPanelUrl(_ dir: String) -> String? {
    guard let raw = try? String(contentsOfFile: panelUrlFile(dir), encoding: .utf8) else {
      return nil
    }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    return trimmed.hasPrefix("http://") ? trimmed : nil
  }
}
