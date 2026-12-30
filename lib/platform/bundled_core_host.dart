import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'android_bridge.dart';
import 'core_discovery.dart';
import 'desktop_shell.dart';
import 'local_core_store.dart';

export 'local_core_store.dart' show mainCoreId;

/// Runtime status snapshot of one local Dice!Next core.
class BundledCoreStatus {
  const BundledCoreStatus({
    required this.bundled,
    required this.running,
    this.panelUrl,
    this.stateDir,
    this.id = mainCoreId,
    this.name = '',
    this.autostart = true,
  });

  /// Whether this App installation contains a core.
  final bool bundled;
  final bool running;
  final String? panelUrl;

  /// The core's working directory, where its settings and data are.
  final String? stateDir;

  /// [mainCoreId], or the number of a core the user added.
  final String id;

  /// Name of an added core; empty for the main one.
  final String name;

  /// Whether the core is started together with the App.
  final bool autostart;

  BundledCoreStatus _as(String id, {required String name, required bool autostart}) =>
      BundledCoreStatus(
        bundled: bundled,
        running: running,
        panelUrl: panelUrl,
        stateDir: stateDir,
        id: id,
        name: name,
        autostart: autostart,
      );
}

/// Starts, stops and inspects core processes on one platform. The root is the
/// core's working directory; it is null only while asking about the main core,
/// whose place the platform decides.
abstract class CoreDriver {
  Future<BundledCoreStatus?> status(String id, String? root);

  /// Does nothing when the core runs already.
  Future<bool> start(String id, String root);
  Future<bool> stop(String id, String root);
  Future<bool> restart(String id, String root);

  /// Puts the program files a new core cannot share into its folder.
  Future<void> fill(String mainRoot, String root) async {}
}

/// Cross-platform lifecycle controller for the App's local cores: the one that
/// ships with the App and those the user added.
///
/// - Android: each core is a foreground service in a process of its own.
/// - Windows: each core runs in a job object of the runner.
/// - macOS: `Contents/Resources/core/dice-next-server`, by the native runner.
/// - Linux: `DICENEXT_BUNDLED_CORE_BIN`, by this file.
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
  CoreDriver? debugDriver;

  @visibleForTesting
  int? debugMaxCores;

  @visibleForTesting
  void resetForTesting() {
    debugStatusReader = null;
    debugRestarter = null;
    debugQuitter = null;
    debugDriver = null;
    debugMaxCores = null;
    _firstStart = null;
  }

  static bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  late final CoreDriver? _platformDriver = kIsWeb || _isFlutterTest
      ? null
      : Platform.isAndroid
          ? _AndroidDriver()
          : Platform.isWindows
              ? _WindowsDriver()
              : Platform.isMacOS
                  ? _MacDriver(_macosChannel)
                  : Platform.isLinux
                      ? _LinuxDriver()
                      : null;

  CoreDriver? get _driver => debugDriver ?? _platformDriver;

  /// How many local cores this device may have, or null for no limit. Android
  /// runs a core only in a service the package declares.
  int? get maxCores =>
      debugMaxCores ?? (!kIsWeb && Platform.isAndroid ? 8 : null);

  /// Whether cores can be added and kept from starting with the App. The Linux
  /// start script is not updated along with the App, and an older one always
  /// starts the main core and leaves the others running after a crash.
  bool get canManageCores =>
      debugDriver != null ||
      kIsWeb ||
      !Platform.isLinux ||
      Platform.environment['DICENEXT_LAUNCHER_CORES'] == '1';

  /// Whether the platform itself starts the added cores with the App.
  bool get startsAddedCores => debugDriver == null && !kIsWeb && Platform.isAndroid;

  LocalCoreStore? _storeFor(BundledCoreStatus? main) {
    final root = main?.stateDir;
    if (main == null || !main.bundled || root == null || root.isEmpty) return null;
    final parent = Directory(root).parent.path;
    final sep = Platform.pathSeparator;
    return LocalCoreStore(
      mainRoot: root,
      coresDir: !kIsWeb && Platform.isAndroid
          ? '$parent${sep}app_cores'
          : '$parent$sep${Platform.isMacOS ? 'Cores' : 'cores'}',
    );
  }

  Future<LocalCoreStore?> _store() async =>
      _storeFor(await _driver?.status(mainCoreId, null));

  Future<LocalCoreStore> _requireStore() async =>
      await _store() ?? (throw const FileSystemException('This App has no core'));

  Future<BundledCoreStatus?> _addedStatus(LocalCoreStore store, String id) async =>
      (await _driver!.status(id, store.rootOf(id)))
          ?._as(id, name: store.name(id), autostart: store.autostart(id));

  /// Status of all local cores, the main one first. Empty when unknown.
  Future<List<BundledCoreStatus>> list() async {
    if (debugStatusReader != null) return [?await debugStatusReader!()];
    final main = await _driver?.status(mainCoreId, null);
    if (main == null) return const [];
    final store = _storeFor(main);
    if (store == null) return [main];
    return [
      main._as(mainCoreId, name: '', autostart: store.autostart(mainCoreId)),
      for (final id in store.addedIds()) ?await _addedStatus(store, id),
    ];
  }

  Future<BundledCoreStatus?> status([String id = mainCoreId]) async {
    if (debugStatusReader != null) {
      return id == mainCoreId ? debugStatusReader!() : null;
    }
    final main = await _driver?.status(mainCoreId, null);
    final store = _storeFor(main);
    if (store == null) return id == mainCoreId ? main : null;
    return id == mainCoreId
        ? main!._as(id, name: '', autostart: store.autostart(id))
        : _addedStatus(store, id);
  }

  /// Starts a stopped core.
  Future<bool> start([String id = mainCoreId]) =>
      _launch(id, (driver, root) => driver.start(id, root));

  /// Restarts a core, or starts it if it is stopped, without touching the
  /// Flutter UI process.
  Future<bool> restart([String id = mainCoreId]) =>
      _launch(id, (driver, root) => driver.restart(id, root));

  /// Shuts a core down cleanly. It stays stopped until it is started again.
  Future<bool> stop(String id) async {
    final store = await _store();
    return store != null && await _driver!.stop(id, store.rootOf(id));
  }

  Completer<void>? _firstStart;

  Future<bool> _launch(
    String id,
    Future<bool> Function(CoreDriver driver, String root) run,
  ) async {
    if (debugRestarter != null) return debugRestarter!();
    final store = await _store();
    if (store == null) return false;
    // Another core that started now would find its own port occupied.
    while (_firstStart != null) {
      await _firstStart!.future;
    }
    final root = store.rootOf(id);
    if (id == mainCoreId || store.savedPort(id) != null) {
      return run(_driver!, root);
    }
    final done = _firstStart = Completer<void>();
    void finish() {
      if (identical(_firstStart, done)) _firstStart = null;
      done.complete();
    }

    Future<void> Function()? release;
    try {
      release = await store.reservePortsOfOthers(id);
      if (!await run(_driver!, root)) {
        await release();
        finish();
        return false;
      }
    } catch (_) {
      await release?.call();
      finish();
      rethrow;
    }
    unawaited(_untilListening(id).whenComplete(() async {
      await release!();
      finish();
    }));
    return true;
  }

  /// Waits until a core that was just launched has published its address, has
  /// exited, or a minute has passed.
  Future<bool> _untilListening(String id) async {
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(minutes: 1)) {
      final snap = await status(id);
      if (snap == null) return false;
      if (snap.running && snap.panelUrl != null) return true;
      if (!snap.running && clock.elapsed > const Duration(seconds: 15)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return false;
  }

  /// Starts an added core and waits until it listens, so that several cores do
  /// not all load at the same moment.
  Future<bool> startAndWait(String id) async =>
      await start(id) && await _untilListening(id);

  Future<void> setAutostart(String id, bool enabled) async =>
      (await _requireStore()).setAutostart(id, enabled);

  /// Adds a core with empty data and returns its id. It is not started yet.
  Future<String> create(String name) async {
    final store = await _requireStore();
    return store.create(
      name,
      maxCores: maxCores,
      fill: (root) => _driver!.fill(store.mainRoot, root),
    );
  }

  Future<void> rename(String id, String name) async =>
      (await _requireStore()).rename(id, name);

  /// Stops an added core and deletes it with all its data.
  Future<void> delete(String id) async {
    final store = await _requireStore();
    if (id == mainCoreId) throw ArgumentError.value(id, 'id');
    if ((await status(id))?.running == true && !await stop(id)) {
      throw const FileSystemException('The core did not stop');
    }
    await store.delete(id);
  }

  /// Completely terminates the App and cleanly stops all local cores owned by
  /// this installation.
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
    DesktopShell.instance.removeTray();
    if (Platform.isMacOS) {
      try {
        await _macosChannel.invokeMethod<void>('quitApp');
        return;
      } catch (_) {
        exit(0);
      }
    }
    if (Platform.isLinux) {
      final store = await _store();
      if (store != null) {
        await Future.wait([
          for (final id in [mainCoreId, ...store.addedIds()])
            _driver!.stop(id, store.rootOf(id)),
        ]);
      }
      try {
        await _linuxChannel.invokeMethod<void>('quitApp');
        return;
      } catch (_) {
        exit(0);
      }
    }
    exit(0);
  }
}

class _AndroidDriver extends CoreDriver {
  @override
  Future<BundledCoreStatus?> status(String id, String? root) async {
    final info = await AndroidBridge.getCoreInfo(lifecycleOnly: true, core: id);
    if (info == null) return null;
    return BundledCoreStatus(
      bundled: info.nativeAvailable,
      running: info.coreRunning,
      panelUrl: info.panelUrl,
      stateDir: info.filesDir,
    );
  }

  @override
  Future<bool> start(String id, String root) => AndroidBridge.startCore(id);

  @override
  Future<bool> stop(String id, String root) => AndroidBridge.stopCore(id);

  @override
  Future<bool> restart(String id, String root) => AndroidBridge.restartCore(id);
}

class _WindowsDriver extends CoreDriver {
  @override
  Future<BundledCoreStatus?> status(String id, String? root) async {
    final info = await DesktopShell.instance.coreInfo(id);
    if (info == null) return null;
    final dir = root ?? info.root;
    return BundledCoreStatus(
      bundled: info.bundled,
      running: info.running,
      panelUrl: info.bundled && dir != null
          ? await CoreDiscovery.readPanelUrlFile(dir)
          : null,
      stateDir: dir,
    );
  }

  @override
  Future<bool> start(String id, String root) =>
      DesktopShell.instance.controlCore('startCore', id, root);

  @override
  Future<bool> stop(String id, String root) =>
      DesktopShell.instance.controlCore('stopCore', id, root);

  @override
  Future<bool> restart(String id, String root) =>
      DesktopShell.instance.controlCore('restartCore', id, root);

  @override
  Future<void> fill(String mainRoot, String root) async {
    await LocalCoreStore.copyProgramFiles(mainRoot, root);
    for (final needed in const ['dice-next.exe', r'app\dice-next-core.exe']) {
      if (!File('$root\\$needed').existsSync()) {
        throw FileSystemException('Missing core file', needed);
      }
    }
  }
}

/// Files of the package a core on macOS and Linux reads from its working
/// directory. The start scripts of the integrated packages do the same for the
/// main core (Dice-Next `cross-compile/`).
Future<void> _refreshSharedFiles(
  String package,
  String root,
  Future<void> Function(String from, String to) copy,
) async {
  if (!Directory('$root/data').existsSync()) {
    await copy('$package/data', '$root/data');
  }
  String version(String dir) {
    try {
      return File('$dir/.bundle-version').readAsStringSync().trim();
    } catch (_) {
      return '';
    }
  }

  final bundled = version(package);
  if (bundled.isNotEmpty &&
      bundled == version(root) &&
      File('$root/web/dist/index.html').existsSync()) {
    return;
  }
  for (final item in const [
    'web', 'i18n', 'decks', 'card-templates', 'docs', 'lib', 'cacert.pem',
    'update-mirrors.json',
  ]) {
    if (FileSystemEntity.typeSync('$package/$item') !=
        FileSystemEntityType.notFound) {
      await copy('$package/$item', '$root/$item');
    }
  }
  File('$root/.bundle-version').writeAsStringSync('$bundled\n');
}

Future<void> _runCopy(String executable, List<String> args) async {
  final result = await Process.run(executable, args);
  if (result.exitCode != 0) {
    throw FileSystemException('Copying core files failed: ${result.stderr}');
  }
}

class _MacDriver extends CoreDriver {
  _MacDriver(this._channel);

  final MethodChannel _channel;
  String? _server;

  @override
  Future<BundledCoreStatus?> status(String id, String? root) async {
    final main = id == mainCoreId;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
          'bundledCoreInfo', {'stateDir': main ? null : root});
      if (raw == null) return null;
      final panelUrl = raw['panelUrl'];
      final stateDir = raw['stateDir'];
      if (raw['server'] case final String server) _server = server;
      return BundledCoreStatus(
        bundled: raw['bundled'] == true,
        running: raw['running'] == true,
        panelUrl: panelUrl is String && panelUrl.isNotEmpty ? panelUrl : null,
        stateDir: stateDir is String && stateDir.isNotEmpty ? stateDir : null,
      );
    } catch (_) {
      final envUrl = main ? CoreDiscovery.unixBundledCoreUrl : null;
      if (envUrl == null) return null;
      return BundledCoreStatus(bundled: true, running: true, panelUrl: envUrl);
    }
  }

  Future<bool> _call(String method, String id, String root) async {
    try {
      return await _channel.invokeMethod<bool>(
              method, {'stateDir': id == mainCoreId ? null : root}) ==
          true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _prepared(String id, String root) async {
    if (id == mainCoreId) return true;
    final server = _server;
    if (server == null) return false;
    try {
      await _refreshSharedFiles(
        File(server).parent.path,
        root,
        (from, to) => _runCopy('/usr/bin/ditto', ['--noqtn', from, to]),
      );
      return true;
    } catch (e) {
      debugPrint('Core $id not prepared: $e');
      return false;
    }
  }

  @override
  Future<bool> start(String id, String root) async =>
      (await status(id, root))?.running == true || await restart(id, root);

  @override
  Future<bool> restart(String id, String root) async =>
      await _prepared(id, root) && await _call('restartBundledCore', id, root);

  @override
  Future<bool> stop(String id, String root) => _call('stopBundledCore', id, root);
}

class _LinuxDriver extends CoreDriver {
  static String _env(String name) => Platform.environment[name] ?? '';

  @override
  Future<BundledCoreStatus?> status(String id, String? root) async {
    final main = id == mainCoreId;
    final bin = _env('DICENEXT_BUNDLED_CORE_BIN');
    final stateDir = main ? _env('DICENEXT_BUNDLED_CORE_STATE_DIR') : root ?? '';
    final envUrl = main ? CoreDiscovery.unixBundledCoreUrl : null;
    final hasBin = bin.isNotEmpty && File(bin).existsSync();
    if (!hasBin && envUrl == null) return null;

    var running = false;
    String? panelUrl;
    if (stateDir.isNotEmpty) {
      running = _corePid(stateDir) != null;
      panelUrl = await CoreDiscovery.readPanelUrlFile(stateDir);
    } else if (envUrl != null) {
      running = true;
    }
    return BundledCoreStatus(
      bundled: true,
      running: running,
      panelUrl: panelUrl ?? envUrl,
      stateDir: stateDir.isNotEmpty ? stateDir : null,
    );
  }

  /// The recorded process id while that process still is a core. After a crash
  /// or a reboot the number may belong to an unrelated program.
  static int? _corePid(String stateDir) {
    try {
      final file = File('$stateDir/.core.pid');
      if (!file.existsSync()) return null;
      final pid = int.tryParse(file.readAsStringSync().trim());
      return pid != null && _isCore(pid) ? pid : null;
    } catch (_) {
      return null;
    }
  }

  static bool _isCore(int pid) {
    if (pid <= 0) return false;
    try {
      final content = File('/proc/$pid/stat').readAsStringSync();
      final rparen = content.lastIndexOf(')');
      if (rparen >= 0 && rparen + 2 < content.length) {
        // Exclude zombie ('Z') and dead ('X'/'x') processes.
        if ('ZXx'.contains(content[rparen + 2])) return false;
      }
      return Link('/proc/$pid/exe').targetSync().contains('/dice-next-server');
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> stop(String id, String root) async {
    try {
      final pid = _corePid(root);
      if (pid != null) {
        Process.killPid(pid, ProcessSignal.sigterm);
        if (!await _gone(pid, const Duration(seconds: 5))) {
          Process.killPid(pid, ProcessSignal.sigkill);
          await _gone(pid, const Duration(seconds: 1));
        }
      }
      for (final name in const ['.panel-url', '.core.pid']) {
        final file = File('$root/$name');
        if (file.existsSync()) {
          try {
            file.deleteSync();
          } catch (_) {}
        }
      }
      return pid == null || !_isCore(pid);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _gone(int pid, Duration limit) async {
    final clock = Stopwatch()..start();
    while (_isCore(pid)) {
      if (clock.elapsed >= limit) return false;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return true;
  }

  @override
  Future<bool> start(String id, String root) async =>
      _corePid(root) != null || await restart(id, root);

  @override
  Future<bool> restart(String id, String root) async {
    final bin = _env('DICENEXT_BUNDLED_CORE_BIN');
    if (bin.isEmpty || root.isEmpty || !File(bin).existsSync()) return false;
    try {
      Directory(root).createSync(recursive: true);
      if (!await stop(id, root)) return false;
      if (id != mainCoreId) {
        await _refreshSharedFiles(
          File(bin).parent.path,
          root,
          (from, to) => _runCopy('cp', ['-aT', '--', from, to]),
        );
      }

      final env = Map<String, String>.from(Platform.environment);
      env.remove('DICENEXT_BUNDLED_CORE_URL');
      env['DICENEXT_APP_MANAGED'] = '1';
      final coreLib = _env('DICENEXT_BUNDLED_CORE_LIB');
      if (coreLib.isNotEmpty) {
        final existing = env['LD_LIBRARY_PATH'] ?? '';
        env['LD_LIBRARY_PATH'] =
            existing.isEmpty ? coreLib : '$coreLib:$existing';
      }

      final proc = await Process.start(
        bin,
        const [],
        workingDirectory: root,
        environment: env,
        mode: ProcessStartMode.detached,
      );
      File('$root/.core.pid').writeAsStringSync('${proc.pid}\n');
      return true;
    } catch (e) {
      debugPrint('Core $id not started: $e');
      return false;
    }
  }
}
