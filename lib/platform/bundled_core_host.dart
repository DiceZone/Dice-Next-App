import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'android_bridge.dart';
import 'core_discovery.dart';
import 'desktop_shell.dart';

/// Runtime status snapshot of the local bundled Dice!Next core shipped with
/// this App installation.
class BundledCoreStatus {
  const BundledCoreStatus({
    required this.bundled,
    required this.running,
    this.panelUrl,
    this.stateDir,
  });

  final bool bundled;
  final bool running;
  final String? panelUrl;
  final String? stateDir;
}

/// Cross-platform lifecycle controller for the App's local bundled core.
///
/// - Android: inspects & restarts the isolated `:core` foreground service.
/// - Windows: queries & restarts the Job Object hosted `core\dice-next.exe`.
/// - macOS: queries & restarts `Contents/Resources/core/dice-next-server`.
/// - Linux: queries `/proc/<pid>/stat` & restarts `DICENEXT_BUNDLED_CORE_BIN`.
class BundledCoreHost {
  BundledCoreHost._();

  static final BundledCoreHost instance = BundledCoreHost._();

  static const MethodChannel _macosChannel =
      MethodChannel('zone.dice.dicenext/macos_windows');
  static const MethodChannel _linuxChannel =
      MethodChannel('zone.dice.dicenext/linux_windows');

  @visibleForTesting
  Future<BundledCoreStatus?> Function()? debugStatusReader;

  @visibleForTesting
  Future<bool> Function()? debugRestarter;

  @visibleForTesting
  Future<void> Function()? debugQuitter;

  @visibleForTesting
  void resetForTesting() {
    debugStatusReader = null;
    debugRestarter = null;
    debugQuitter = null;
  }

  static bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  Future<BundledCoreStatus?> status() async {
    if (debugStatusReader != null) return debugStatusReader!();
    if (kIsWeb || _isFlutterTest) return null;

    if (Platform.isAndroid) {
      final info = await AndroidBridge.getCoreInfo(lifecycleOnly: true);
      if (info == null) return null;
      return BundledCoreStatus(
        bundled: info.nativeAvailable,
        running: info.coreRunning,
        panelUrl: info.panelUrl,
        stateDir: info.filesDir,
      );
    }

    if (Platform.isWindows) {
      final info = await DesktopShell.instance.coreInfo();
      if (info == null) return null;
      final panelUrl = info.bundled && info.root != null
          ? await CoreDiscovery.readPanelUrlFile(info.root!)
          : null;
      return BundledCoreStatus(
        bundled: info.bundled,
        running: info.running,
        panelUrl: panelUrl,
        stateDir: info.root,
      );
    }

    if (Platform.isMacOS) {
      try {
        final raw = await _macosChannel
            .invokeMapMethod<String, Object?>('bundledCoreInfo');
        if (raw == null) return null;
        final panelUrl = raw['panelUrl'];
        final stateDir = raw['stateDir'];
        return BundledCoreStatus(
          bundled: raw['bundled'] == true,
          running: raw['running'] == true,
          panelUrl: panelUrl is String && panelUrl.isNotEmpty ? panelUrl : null,
          stateDir: stateDir is String && stateDir.isNotEmpty ? stateDir : null,
        );
      } catch (_) {
        final envUrl = CoreDiscovery.unixBundledCoreUrl;
        if (envUrl == null) return null;
        return BundledCoreStatus(
          bundled: true,
          running: true,
          panelUrl: envUrl,
        );
      }
    }

    if (Platform.isLinux) {
      return _linuxStatus();
    }

    return null;
  }

  /// Restarts (or starts, if stopped/crashed) the local bundled core without
  /// killing or restarting the Flutter UI process.
  Future<bool> restart() async {
    if (debugRestarter != null) return debugRestarter!();
    if (kIsWeb || _isFlutterTest) return false;

    if (Platform.isAndroid) {
      return AndroidBridge.restartCore();
    }
    if (Platform.isWindows) {
      return DesktopShell.instance.restartBundledCore();
    }
    if (Platform.isMacOS) {
      try {
        return await _macosChannel.invokeMethod<bool>('restartBundledCore') ==
            true;
      } catch (_) {
        return false;
      }
    }
    if (Platform.isLinux) {
      return _restartLinux();
    }
    return false;
  }

  /// Completely terminates the App and cleanly stops any locally bundled core
  /// owned by this installation.
  Future<void> quitApp() async {
    if (debugQuitter != null) {
      await debugQuitter!();
      return;
    }
    if (kIsWeb || _isFlutterTest) return;

    if (Platform.isAndroid) {
      await AndroidBridge.quitApp();
      return;
    }
    if (Platform.isWindows) {
      await DesktopShell.instance.quitApp();
      return;
    }
    if (Platform.isMacOS) {
      try {
        await _macosChannel.invokeMethod<void>('quitApp');
        return;
      } catch (_) {
        exit(0);
      }
    }
    if (Platform.isLinux) {
      await _stopLinuxCore();
      try {
        await _linuxChannel.invokeMethod<void>('quitApp');
        return;
      } catch (_) {
        exit(0);
      }
    }
    exit(0);
  }

  /// Polls [status] until the bundled core publishes a valid `.panel-url`.
  Future<String?> waitForPanelUrl({
    Duration timeout = const Duration(seconds: 20),
    Duration pollInterval = const Duration(milliseconds: 250),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final snap = await status();
      final url = snap?.panelUrl?.trim();
      if (url != null && CoreDiscovery.isValidCoreUrl(url)) {
        return url;
      }
      await Future<void>.delayed(pollInterval);
    }
    return null;
  }

  // ── Linux bundled core helpers ──────────────────────────────────────────

  static Future<BundledCoreStatus?> _linuxStatus() async {
    final bin = Platform.environment['DICENEXT_BUNDLED_CORE_BIN'] ?? '';
    final stateDir = Platform.environment['DICENEXT_BUNDLED_CORE_STATE_DIR'] ?? '';
    final envUrl = CoreDiscovery.unixBundledCoreUrl;
    final hasBin = bin.isNotEmpty && File(bin).existsSync();
    if (!hasBin && envUrl == null) return null;

    var running = false;
    String? panelUrl;
    if (stateDir.isNotEmpty) {
      final pid = _readLinuxPid(stateDir);
      if (pid != null) {
        running = _isLinuxPidRunning(pid);
      }
      panelUrl = await CoreDiscovery.readPanelUrlFile(stateDir);
    } else if (envUrl != null) {
      running = true;
    }
    panelUrl ??= envUrl;
    return BundledCoreStatus(
      bundled: true,
      running: running,
      panelUrl: panelUrl,
      stateDir: stateDir.isNotEmpty ? stateDir : null,
    );
  }

  static int? _readLinuxPid(String stateDir) {
    try {
      final file = File('$stateDir/.core.pid');
      if (!file.existsSync()) return null;
      return int.tryParse(file.readAsStringSync().trim());
    } catch (_) {
      return null;
    }
  }

  static bool _isLinuxPidRunning(int pid) {
    if (pid <= 0) return false;
    try {
      final stat = File('/proc/$pid/stat');
      if (!stat.existsSync()) return false;
      final content = stat.readAsStringSync();
      final rparen = content.lastIndexOf(')');
      if (rparen < 0 || rparen + 2 >= content.length) return true;
      final state = content[rparen + 2];
      // Exclude zombie ('Z') and dead ('X'/'x') processes.
      return state != 'Z' && state != 'X' && state != 'x';
    } catch (_) {
      return false;
    }
  }

  static Future<void> _stopLinuxCore() async {
    final stateDir = Platform.environment['DICENEXT_BUNDLED_CORE_STATE_DIR'] ?? '';
    if (stateDir.isEmpty) return;
    try {
      final oldPid = _readLinuxPid(stateDir);
      if (oldPid != null && _isLinuxPidRunning(oldPid)) {
        Process.killPid(oldPid, ProcessSignal.sigterm);
        final deadline = DateTime.now().add(const Duration(seconds: 4));
        while (DateTime.now().isBefore(deadline) && _isLinuxPidRunning(oldPid)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        if (_isLinuxPidRunning(oldPid)) {
          Process.killPid(oldPid, ProcessSignal.sigkill);
        }
      }
      for (final name in const ['.panel-url', '.core.pid']) {
        final file = File('$stateDir/$name');
        if (file.existsSync()) {
          try {
            file.deleteSync();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  static Future<bool> _restartLinux() async {
    final bin = Platform.environment['DICENEXT_BUNDLED_CORE_BIN'] ?? '';
    final stateDir = Platform.environment['DICENEXT_BUNDLED_CORE_STATE_DIR'] ?? '';
    if (bin.isEmpty || stateDir.isEmpty || !File(bin).existsSync()) {
      return false;
    }
    try {
      final dir = Directory(stateDir);
      if (!dir.existsSync()) dir.createSync(recursive: true);

      final oldPid = _readLinuxPid(stateDir);
      if (oldPid != null && _isLinuxPidRunning(oldPid)) {
        Process.killPid(oldPid, ProcessSignal.sigterm);
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(deadline) && _isLinuxPidRunning(oldPid)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        if (_isLinuxPidRunning(oldPid)) {
          Process.killPid(oldPid, ProcessSignal.sigkill);
          final killDeadline = DateTime.now().add(const Duration(seconds: 1));
          while (DateTime.now().isBefore(killDeadline) && _isLinuxPidRunning(oldPid)) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }
      }

      for (final name in const ['.panel-url', '.core.pid']) {
        final file = File('$stateDir/$name');
        if (file.existsSync()) {
          try {
            file.deleteSync();
          } catch (_) {}
        }
      }

      final env = Map<String, String>.from(Platform.environment);
      env.remove('DICENEXT_BUNDLED_CORE_URL');
      env['DICENEXT_APP_MANAGED'] = '1';
      final coreLib = env['DICENEXT_BUNDLED_CORE_LIB'] ?? '';
      if (coreLib.isNotEmpty) {
        final existing = env['LD_LIBRARY_PATH'] ?? '';
        env['LD_LIBRARY_PATH'] =
            existing.isEmpty ? coreLib : '$coreLib:$existing';
      }

      final proc = await Process.start(
        bin,
        const [],
        workingDirectory: stateDir,
        environment: env,
        mode: ProcessStartMode.detached,
      );
      File('$stateDir/.core.pid').writeAsStringSync('${proc.pid}\n');
      return true;
    } catch (_) {
      return false;
    }
  }
}
