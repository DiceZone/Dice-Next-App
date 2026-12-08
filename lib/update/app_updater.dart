import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../platform/android_bridge.dart';
import '../platform/desktop_shell.dart';
import 'release_feed.dart';

/// Version of this client, set by the release build.
const String appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '0.1.0');

/// How this copy of the App is installed, which decides how it updates.
enum AppInstallKind {
  /// Windows: the portable launcher exe is replaced.
  windowsLauncher,

  /// macOS: the whole `.app` is replaced. With a core inside, from the
  /// Dice!Next release; otherwise from the App release.
  macBundle,

  /// Linux: the AppImage file is replaced.
  linuxAppImage,

  /// Android without a core: the system installer installs the new APK.
  androidApk,

  /// Android with a core: the core's own update installs App and core together.
  androidWithCore,

  /// Updates must be downloaded by hand (development builds, unknown layout).
  manual,
}

class AppInstallTarget {
  const AppInstallTarget({
    required this.kind,
    this.path = '',
    this.coreInside = false,
    this.relaunch = true,
  });

  final AppInstallKind kind;

  /// Launcher exe, `.app` bundle or AppImage being replaced.
  final String path;

  /// The core lives inside the App and is updated together with it.
  final bool coreInside;

  /// The App restarts itself after installing; otherwise the user reopens it.
  final bool relaunch;

  ReleaseSource get source => coreInside ? ReleaseSource.coreBundle : ReleaseSource.app;
}

enum AppUpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  installing,

  /// Android: the system installer is open and waits for the user.
  installerOpened,

  /// Installed; takes effect when the user reopens the App.
  reopenRequired,
  error,
}

/// Checks for and installs new versions of the App itself.
class AppUpdater extends ChangeNotifier {
  AppUpdater._();

  static final AppUpdater instance = AppUpdater._();

  ReleaseFeed _feed = ReleaseFeed();

  @visibleForTesting
  set debugFeed(ReleaseFeed feed) => _feed = feed;

  /// Build number of the connected core, for packages whose core is inside the
  /// App (their version is the core's build).
  int? Function() coreBuild = () => null;

  AppInstallTarget? _target;
  AppUpdatePhase _phase = AppUpdatePhase.idle;
  ReleaseInfo? _latest;
  ReleaseAsset? _asset;
  String? _error;
  int _received = 0;
  int _total = 0;
  bool _cancel = false;
  Timer? _timer;

  AppInstallTarget? get target => _target;
  AppUpdatePhase get phase => _phase;
  ReleaseInfo? get latest => _latest;
  ReleaseAsset? get asset => _asset;
  String? get error => _error;
  int get received => _received;
  int get total => _total;
  bool get busy =>
      _phase == AppUpdatePhase.checking ||
      _phase == AppUpdatePhase.downloading ||
      _phase == AppUpdatePhase.installing;
  bool get updateAvailable => _phase == AppUpdatePhase.available;

  /// Whether this build was produced by the release workflow.
  static bool get isReleaseBuild => kReleaseMode && appVersion != '0.1.0';

  /// The version shown for this copy: the core build when the core is inside.
  String currentLabel() {
    if (_target?.coreInside == true) {
      final build = coreBuild();
      return build == null ? 'v$appVersion' : 'v$appVersion · core $build';
    }
    return 'v$appVersion';
  }

  /// Checks now and then every 12 hours; quiet unless an update is found.
  void startAutoCheck() {
    if (!isReleaseBuild || _timer != null) return;
    Timer(const Duration(seconds: 20), () => unawaited(check()));
    _timer = Timer.periodic(const Duration(hours: 12), (_) {
      if (!busy && _phase != AppUpdatePhase.installerOpened) unawaited(check());
    });
  }

  Future<AppInstallTarget> resolveTarget() async => _target ??= await _detect();

  @visibleForTesting
  set debugTarget(AppInstallTarget target) => _target = target;

  Future<void> check() async {
    if (busy) return;
    _setPhase(AppUpdatePhase.checking);
    _error = null;
    try {
      final target = await resolveTarget();
      if (target.kind == AppInstallKind.androidWithCore) {
        _setPhase(AppUpdatePhase.idle);
        return;
      }
      final latest = await _feed.latest(target.source);
      _latest = latest;
      _asset = latest.assetFor(_os, _arch);
      final newer = target.coreInside
          ? (latest.build != null && (coreBuild() ?? 1 << 30) < latest.build!)
          : isNewerVersion(latest.version, appVersion);
      _setPhase(newer && _asset != null ? AppUpdatePhase.available : AppUpdatePhase.upToDate);
    } catch (e) {
      _fail(e);
    }
  }

  void cancel() => _cancel = true;

  Future<void> install() async {
    final target = _target, asset = _asset;
    if (target == null || asset == null || busy) return;
    if (target.kind == AppInstallKind.manual || target.kind == AppInstallKind.androidWithCore) {
      return;
    }
    _cancel = false;
    _error = null;
    _received = 0;
    _total = asset.size;
    _setPhase(AppUpdatePhase.downloading);
    try {
      switch (target.kind) {
        case AppInstallKind.windowsLauncher:
          await _installWindows(target, asset);
        case AppInstallKind.macBundle:
          await _installMac(target, asset);
        case AppInstallKind.linuxAppImage:
          await _installLinux(target, asset);
        case AppInstallKind.androidApk:
          await _installAndroid(asset);
        case AppInstallKind.androidWithCore:
        case AppInstallKind.manual:
          break;
      }
    } catch (e) {
      if (_cancel) {
        _setPhase(AppUpdatePhase.available);
      } else {
        _fail(e);
      }
    }
  }

  // ── Detection ─────────────────────────────────────────────────────────────

  static String get _os {
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isAndroid) return 'android';
    return 'linux';
  }

  /// Release assets exist for arm64, amd64 (x86_64) and 32-bit Android ARM
  /// (armv7); other ABIs match no asset and are offered no download.
  static String get _arch => switch (Abi.current()) {
        Abi.windowsArm64 || Abi.macosArm64 || Abi.linuxArm64 || Abi.androidArm64 => 'arm64',
        Abi.windowsX64 || Abi.macosX64 || Abi.linuxX64 || Abi.androidX64 => 'amd64',
        Abi.androidArm => 'armv7',
        _ => 'unsupported',
      };

  static Future<AppInstallTarget> _detect() async {
    if (kIsWeb || !isReleaseBuild) {
      return const AppInstallTarget(kind: AppInstallKind.manual);
    }
    if (Platform.isAndroid) {
      final info = await AndroidBridge.getCoreInfo();
      return AppInstallTarget(
        kind: info?.nativeAvailable == true
            ? AppInstallKind.androidWithCore
            : AppInstallKind.androidApk,
      );
    }
    if (Platform.isWindows) {
      var launcher = Platform.environment['DICENEXT_APP_LAUNCHER'] ?? '';
      if (launcher.isEmpty) {
        // Launchers before 1.0.2 do not pass their path; the integrated
        // package keeps the launcher next to its core directory.
        final core = await DesktopShell.instance.bundledCoreRoot();
        if (core != null) launcher = '${Directory(core).parent.path}\\DiceNext-App.exe';
      }
      if (launcher.isEmpty || !File(launcher).existsSync()) {
        return const AppInstallTarget(kind: AppInstallKind.manual);
      }
      return AppInstallTarget(kind: AppInstallKind.windowsLauncher, path: launcher);
    }
    if (Platform.isMacOS) {
      // …/Dice!Next.app/Contents/MacOS/Dice!Next
      final bundle = File(Platform.resolvedExecutable).parent.parent.parent.path;
      if (!bundle.endsWith('.app')) {
        return const AppInstallTarget(kind: AppInstallKind.manual);
      }
      return AppInstallTarget(
        kind: AppInstallKind.macBundle,
        path: bundle,
        coreInside: File('$bundle/Contents/Resources/core/dice-next-server').existsSync(),
      );
    }
    final appImage = Platform.environment['APPIMAGE'] ?? '';
    if (appImage.isEmpty || !File(appImage).existsSync()) {
      return const AppInstallTarget(kind: AppInstallKind.manual);
    }
    // The integrated package starts the core from its launch script; the
    // replaced AppImage is used the next time that script runs.
    final integrated = Platform.environment.containsKey('DICENEXT_BUNDLED_CORE_URL');
    return AppInstallTarget(
      kind: AppInstallKind.linuxAppImage,
      path: appImage,
      relaunch: !integrated,
    );
  }

  // ── Installation ──────────────────────────────────────────────────────────

  Future<void> _download(ReleaseAsset asset, File file) => _feed.download(
        asset,
        file,
        cancelled: () => _cancel,
        onProgress: (received, total) {
          _received = received;
          _total = total;
          notifyListeners();
        },
      );

  Future<void> _installWindows(AppInstallTarget target, ReleaseAsset asset) async {
    final launcher = File(target.path);
    final staged = File('${launcher.path}.new');
    final old = File('${launcher.path}.old');
    await _download(asset, staged);
    _setPhase(AppUpdatePhase.installing);
    if (old.existsSync()) {
      try {
        old.deleteSync();
      } catch (_) {}
    }
    // A running exe cannot be overwritten but can be renamed. The launcher has
    // already exited; the runtime it started lives elsewhere.
    launcher.renameSync(old.path);
    try {
      staged.renameSync(launcher.path);
    } catch (_) {
      old.renameSync(launcher.path);
      rethrow;
    }
    await Process.start(
      launcher.path,
      ['--dicenext-wait-pid=$pid'],
      mode: ProcessStartMode.detached,
    );
    await DesktopShell.instance.quitApp();
  }

  Future<void> _installMac(AppInstallTarget target, ReleaseAsset asset) async {
    final bundle = Directory(target.path);
    final parent = bundle.parent.path;
    final name = bundle.uri.pathSegments.where((s) => s.isNotEmpty).last;
    _requireWritable(parent);
    final work = await Directory.systemTemp.createTemp('dicenext-update');
    try {
      final dmg = File('${work.path}/update.dmg');
      await _download(asset, dmg);
      _setPhase(AppUpdatePhase.installing);
      final mount = '${work.path}/volume';
      await _run('/usr/bin/hdiutil',
          ['attach', '-nobrowse', '-readonly', '-noautoopen', '-mountpoint', mount, dmg.path]);
      final staged = Directory('$parent/.$name.update');
      try {
        final source = Directory(mount)
            .listSync()
            .whereType<Directory>()
            .firstWhere((d) => d.path.endsWith('.app'),
                orElse: () => throw const ReleaseFeedException('no App in the package'));
        if (staged.existsSync()) staged.deleteSync(recursive: true);
        await _run('/usr/bin/ditto', [source.path, staged.path]);
      } finally {
        await Process.run('/usr/bin/hdiutil', ['detach', mount, '-force']);
      }
      await _run('/usr/bin/codesign', ['--verify', '--deep', '--strict', staged.path]);
      final id = await _bundleId(bundle.path);
      if (id.isEmpty || id != await _bundleId(staged.path)) {
        staged.deleteSync(recursive: true);
        throw const ReleaseFeedException('the package contains a different App');
      }
      final old = Directory('$parent/.$name.old');
      if (old.existsSync()) old.deleteSync(recursive: true);
      bundle.renameSync(old.path);
      try {
        staged.renameSync(bundle.path);
      } catch (_) {
        old.renameSync(bundle.path);
        rethrow;
      }
      try {
        old.deleteSync(recursive: true);
      } catch (_) {}
    } finally {
      try {
        work.deleteSync(recursive: true);
      } catch (_) {}
    }
    await _relaunchAfterExit(['/usr/bin/open', target.path]);
    exit(0);
  }

  Future<void> _installLinux(AppInstallTarget target, ReleaseAsset asset) async {
    final appImage = File(target.path);
    _requireWritable(appImage.parent.path);
    final staged = File('${appImage.parent.path}/.${appImage.uri.pathSegments.last}.new');
    await _download(asset, staged);
    _setPhase(AppUpdatePhase.installing);
    await _run('/bin/chmod', ['755', staged.path]);
    // The running AppImage stays mounted from the replaced file.
    staged.renameSync(appImage.path);
    if (!target.relaunch) {
      _setPhase(AppUpdatePhase.reopenRequired);
      return;
    }
    await _relaunchAfterExit([appImage.path]);
    exit(0);
  }

  Future<void> _installAndroid(ReleaseAsset asset) async {
    final info = await AndroidBridge.getCoreInfo();
    final files = info?.filesDir;
    if (files == null || files.isEmpty) {
      throw const ReleaseFeedException('cannot locate the App storage');
    }
    // FileProvider only shares this directory with the system installer.
    final pending = Directory('$files/updates/pending')..createSync(recursive: true);
    for (final old in pending.listSync().whereType<File>()) {
      if (old.path.endsWith('.apk')) old.deleteSync();
    }
    final apk = File('${pending.path}/${asset.name}');
    await _download(asset, apk);
    _setPhase(AppUpdatePhase.installing);
    final error = await AndroidBridge.installUpdate(apk.path);
    if (error.isNotEmpty) throw ReleaseFeedException(error);
    _setPhase(AppUpdatePhase.installerOpened);
  }

  /// Starts [command] once this process has exited.
  static Future<void> _relaunchAfterExit(List<String> command) async {
    await Process.start(
      '/bin/sh',
      [
        '-c',
        r'while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; shift; exec "$@"',
        'sh',
        '$pid',
        ...command,
      ],
      mode: ProcessStartMode.detached,
    );
  }

  static void _requireWritable(String directory) {
    final probe = File('$directory/.dicenext-write-test-$pid');
    try {
      probe.writeAsStringSync('');
      probe.deleteSync();
    } catch (_) {
      throw ReleaseFeedException('no permission to write $directory');
    }
  }

  static Future<String> _bundleId(String bundle) async {
    final result = await Process.run('/usr/bin/plutil',
        ['-extract', 'CFBundleIdentifier', 'raw', '$bundle/Contents/Info.plist']);
    return result.exitCode == 0 ? (result.stdout as String).trim() : '';
  }

  static Future<void> _run(String executable, List<String> args) async {
    final result = await Process.run(executable, args);
    if (result.exitCode != 0) {
      final detail = '${result.stderr}'.trim();
      throw ReleaseFeedException(
          '${executable.split('/').last} failed${detail.isEmpty ? '' : ': $detail'}');
    }
  }

  void _setPhase(AppUpdatePhase phase) {
    _phase = phase;
    notifyListeners();
  }

  void _fail(Object error) {
    _error = error.toString();
    _setPhase(AppUpdatePhase.error);
  }
}
