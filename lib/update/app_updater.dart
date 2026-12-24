import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_models.dart' show VersionInfo;
import '../platform/android_bridge.dart';
import '../platform/desktop_shell.dart';
import 'release_feed.dart';

/// Persistent update preferences for the client App itself (stored locally and
/// configured independently from any remote/separable core's update settings).
class ClientUpdateSettings {
  const ClientUpdateSettings({
    this.autoCheck = true,
    this.intervalHours = 12,
    this.autoAction = 'notify',
    this.source = 'auto',
    this.customMirror = '',
  });

  final bool autoCheck;
  final int intervalHours;

  /// `notify` or `download`.
  final String autoAction;

  /// `auto`, `direct`, `mirror`, or `custom`.
  final String source;
  final String customMirror;

  ClientUpdateSettings copyWith({
    bool? autoCheck,
    int? intervalHours,
    String? autoAction,
    String? source,
    String? customMirror,
  }) =>
      ClientUpdateSettings(
        autoCheck: autoCheck ?? this.autoCheck,
        intervalHours: intervalHours ?? this.intervalHours,
        autoAction: autoAction ?? this.autoAction,
        source: source ?? this.source,
        customMirror: customMirror ?? this.customMirror,
      );

  ClientUpdateSettings sanitized() {
    final hours = intervalHours.clamp(1, 168);
    final action =
        const {'notify', 'download'}.contains(autoAction) ? autoAction : 'notify';
    final src = const {'auto', 'direct', 'mirror', 'custom'}.contains(source)
        ? source
        : 'auto';
    return ClientUpdateSettings(
      autoCheck: autoCheck,
      intervalHours: hours,
      autoAction: action,
      source: src,
      customMirror: customMirror.trim(),
    );
  }

  Map<String, Object?> toJson() => {
        'autoCheck': autoCheck,
        'intervalHours': intervalHours,
        'autoAction': autoAction,
        'source': source,
        'customMirror': customMirror,
      };

  factory ClientUpdateSettings.fromJson(Map<String, dynamic> json) {
    final rawHours = json['intervalHours'];
    return ClientUpdateSettings(
      autoCheck: json['autoCheck'] is bool ? json['autoCheck'] as bool : true,
      intervalHours: rawHours is int ? rawHours : 12,
      autoAction: json['autoAction']?.toString() ?? 'notify',
      source: json['source']?.toString() ?? 'auto',
      customMirror: json['customMirror']?.toString() ?? '',
    ).sanitized();
  }
}

/// Metadata for an Android update APK currently sitting in `updates/pending`.
class StagedAppPackage {
  const StagedAppPackage({
    required this.name,
    required this.path,
    required this.size,
    this.tag = '',
    this.version = '',
    this.build,
  });

  final String name;
  final String path;
  final int size;
  final String tag;
  final String version;
  final int? build;
}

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

  /// Android with a core: App and bundled core ship in one APK and update
  /// together from the Dice!Next release feed.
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

  /// The core lives inside the App and cannot be updated independently
  /// (macOS integrated `.app` bundle or Android bundled APK — including dev/debug
  /// builds carrying an embedded core).
  bool get isBundledInseparable =>
      coreInside || kind == AppInstallKind.androidWithCore;

  ReleaseSource get source =>
      isBundledInseparable ? ReleaseSource.coreBundle : ReleaseSource.app;

  /// Bundle manifests and staged APKs carry the core's X.Y.Z. Stable builds
  /// can both be zero, and the build counter can reset across versions.
  int? comparePackage(String version, int? build, VersionInfo? localCore) {
    if (!isBundledInseparable) return compareVersions(version, appVersion);
    if (localCore == null) return null;
    final order = compareVersions(version, localCore.version);
    if (order == null || order != 0) return order;
    final currentBuild = localCore.build;
    if (build == null || build < 0 || currentBuild == null || currentBuild < 0) {
      return null;
    }
    return build.compareTo(currentBuild);
  }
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

  /// Always the local bundle, even when the panel is connected to a remote core.
  VersionInfo? Function() bundledCoreVersion = () => null;
  Future<void> Function()? refreshBundledCoreVersion;

  static const _prefClientSettings = 'dicenext_client_update_settings_v1';

  AppInstallTarget? _target;
  AppUpdatePhase _phase = AppUpdatePhase.idle;
  ReleaseInfo? _latest;
  ReleaseAsset? _asset;
  String? _error;
  Uri? _browserDownloadUrl;
  String _lastSource = '';
  int _received = 0;
  int _total = 0;
  bool _cancel = false;
  Timer? _startupTimer;
  Timer? _timer;
  bool _bundledCoreVersionMissing = false;
  StagedAppPackage? _stagedAndroidPackage;
  ClientUpdateSettings _settings = const ClientUpdateSettings();
  bool _settingsLoaded = false;

  AppInstallTarget? get target => _target;
  AppUpdatePhase get phase => _phase;
  ReleaseInfo? get latest => _latest;
  ReleaseAsset? get asset => _asset;
  String? get error => _error;
  Uri? get browserDownloadUrl => _browserDownloadUrl;
  String get lastSource => _lastSource;
  int get received => _received;
  int get total => _total;
  bool get bundledCoreVersionMissing => _bundledCoreVersionMissing;
  StagedAppPackage? get stagedAndroidPackage => _stagedAndroidPackage;
  ClientUpdateSettings get settings => _settings;
  bool get busy =>
      _phase == AppUpdatePhase.checking ||
      _phase == AppUpdatePhase.downloading ||
      _phase == AppUpdatePhase.installing;
  bool get updateAvailable => _phase == AppUpdatePhase.available;

  /// Whether this build was produced by the release workflow.
  static bool get isReleaseBuild => kReleaseMode && appVersion != '0.1.0';

  /// The version shown for this copy, including the bundled core when present.
  String currentLabel() {
    if (_target?.isBundledInseparable == true) {
      final core = bundledCoreVersion();
      if (core != null) return 'v$appVersion · core ${core.formatted()}';
    }
    return 'v$appVersion';
  }

  /// Loads persisted client update settings from SharedPreferences.
  Future<void> loadSettings() async {
    if (_settingsLoaded) return;
    _settingsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefClientSettings);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _settings = ClientUpdateSettings.fromJson(decoded);
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  /// Updates and persists client-side automatic update preferences, rescheduling
  /// the background check timer immediately.
  Future<void> updateSettings(ClientUpdateSettings next) async {
    final cleaned = next.sanitized();
    if (cleaned.source != _settings.source || cleaned.customMirror != _settings.customMirror) {
      _browserDownloadUrl = null;
    }
    _settings = cleaned;
    _settingsLoaded = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefClientSettings, jsonEncode(cleaned.toJson()));
    } catch (_) {}
    _rescheduleAutoCheck(runInitialCheck: false);
  }

  /// Starts background update checks according to [settings].
  void startAutoCheck() {
    if (!kIsWeb && Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(refreshStagedAndroidPackage());
    }
    unawaited(
      loadSettings().then((_) => _rescheduleAutoCheck(runInitialCheck: true)),
    );
  }

  void _rescheduleAutoCheck({required bool runInitialCheck}) {
    _startupTimer?.cancel();
    _startupTimer = null;
    _timer?.cancel();
    _timer = null;
    if (!isReleaseBuild || !_settings.autoCheck) return;
    if (runInitialCheck) {
      _startupTimer = Timer(
        const Duration(seconds: 20),
        () => unawaited(check(triggerAutoDownload: true)),
      );
    }
    _timer = Timer.periodic(Duration(hours: _settings.intervalHours), (_) {
      if (!busy && _phase != AppUpdatePhase.installerOpened) {
        unawaited(check(triggerAutoDownload: true));
      }
    });
  }

  Future<AppInstallTarget> resolveTarget() async {
    await loadSettings();
    return _target ??= await _detect();
  }

  @visibleForTesting
  set debugTarget(AppInstallTarget? target) {
    _target = target;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTesting() {
    _startupTimer?.cancel();
    _startupTimer = null;
    _timer?.cancel();
    _timer = null;
    _feed = ReleaseFeed();
    bundledCoreVersion = () => null;
    refreshBundledCoreVersion = null;
    _target = null;
    _phase = AppUpdatePhase.idle;
    _browserDownloadUrl = null;
    _latest = null;
    _asset = null;
    _error = null;
    _lastSource = '';
    _received = 0;
    _total = 0;
    _cancel = false;
    _bundledCoreVersionMissing = false;
    _stagedAndroidPackage = null;
    _settings = const ClientUpdateSettings();
    _settingsLoaded = false;
    notifyListeners();
  }

  @visibleForTesting
  set debugStagedAndroidPackage(StagedAppPackage? pkg) {
    _stagedAndroidPackage = pkg;
    notifyListeners();
  }

  Future<int?> _comparePackage(AppInstallTarget target, String version, int? build) async {
    final order = target.comparePackage(version, build, bundledCoreVersion());
    if (order != null || !target.isBundledInseparable) return order;
    try {
      await refreshBundledCoreVersion?.call();
    } catch (_) {}
    return target.comparePackage(version, build, bundledCoreVersion());
  }

  /// Inspects Android `filesDir/updates/pending`, automatically deleting any
  /// already-installed APK so old packages never linger after an upgrade.
  Future<void> refreshStagedAndroidPackage() async {
    if (kIsWeb || !Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      final info = await AndroidBridge.getCoreInfo();
      final files = info?.filesDir;
      if (files == null || files.isEmpty) return;
      final pendingDir = Directory('$files/updates/pending');
      if (!pendingDir.existsSync()) {
        if (_stagedAndroidPackage != null) {
          _stagedAndroidPackage = null;
          notifyListeners();
        }
        return;
      }
      File? apkFile;
      for (final entity in pendingDir.listSync().whereType<File>()) {
        if (entity.path.toLowerCase().endsWith('.apk')) {
          apkFile = entity;
          break;
        }
      }
      if (apkFile == null) {
        if (_stagedAndroidPackage != null) {
          _stagedAndroidPackage = null;
          notifyListeners();
        }
        return;
      }

      final name = apkFile.uri.pathSegments.where((s) => s.isNotEmpty).last;
      String tag = '';
      String version = '';
      int? build;
      final metaFile = File('${pendingDir.path}/update.json');
      if (metaFile.existsSync()) {
        try {
          final decoded = jsonDecode(metaFile.readAsStringSync());
          if (decoded is Map && (decoded['asset_name'] == null || decoded['asset_name'] == name)) {
            tag = decoded['tag']?.toString() ?? '';
            version = decoded['version']?.toString() ?? '';
            final rawBuild = decoded['build'];
            if (rawBuild is int) build = rawBuild;
          }
        } catch (_) {}
      }

      if (version.isEmpty) {
        final verMatch = RegExp(r'(\d+\.\d+\.\d+)').firstMatch(name);
        if (verMatch != null) version = verMatch.group(1)!;
      }
      if (build == null) {
        final buildMatch =
            RegExp(r'(?:\(|-beta\.)(\d+)\)?').firstMatch(name);
        if (buildMatch != null) build = int.tryParse(buildMatch.group(1)!);
      }

      // Auto-cleanup if this APK is already installed (or older than current).
      final target = await resolveTarget();
      final order = await _comparePackage(target, version, build);
      if (order != null && order <= 0) {
        await deleteStagedAndroidPackage();
        return;
      }

      final size = apkFile.lengthSync();
      _stagedAndroidPackage = StagedAppPackage(
        name: name,
        path: apkFile.path,
        size: size,
        tag: tag,
        version: version,
        build: build,
      );
      notifyListeners();
    } catch (_) {}
  }

  /// Deletes staged Android update APK files in `filesDir/updates/pending`.
  Future<bool> deleteStagedAndroidPackage() async {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      _stagedAndroidPackage = null;
      notifyListeners();
      return true;
    }
    try {
      final info = await AndroidBridge.getCoreInfo();
      final files = info?.filesDir;
      if (files != null && files.isNotEmpty) {
        final pendingDir = Directory('$files/updates/pending');
        if (pendingDir.existsSync()) {
          pendingDir.deleteSync(recursive: true);
        }
      }
      _stagedAndroidPackage = null;
      if (_phase == AppUpdatePhase.installerOpened) {
        _phase = _latest != null && _asset != null
            ? AppUpdatePhase.available
            : AppUpdatePhase.idle;
      }
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> check({bool triggerAutoDownload = false}) async {
    if (busy) return;
    _setPhase(AppUpdatePhase.checking);
    _error = null;
    _bundledCoreVersionMissing = false;
    try {
      final target = await resolveTarget();
      final latest = await _feed.latest(
        target.source,
        sourceMode: _settings.source,
        customMirror: _settings.customMirror,
      );
      _lastSource = _feed.lastSourceLabel;
      _latest = latest;
      _asset = latest.assetFor(_os, _arch);
      final order = await _comparePackage(target, latest.version, latest.build);
      if (order == null) {
        _bundledCoreVersionMissing = target.isBundledInseparable;
        _setPhase(AppUpdatePhase.idle);
        return;
      }
      if (order > 0 && _asset == null) {
        throw ReleaseFeedException('${latest.tag}: no update package for $_os-$_arch');
      }
      _setPhase(order > 0 ? AppUpdatePhase.available : AppUpdatePhase.upToDate);
      if (triggerAutoDownload &&
          _phase == AppUpdatePhase.available &&
          _settings.autoAction == 'download' &&
          target.kind != AppInstallKind.manual &&
          _asset != null) {
        unawaited(downloadOnly());
      }
    } catch (e) {
      _fail(e);
    }
  }

  /// Downloads and verifies the update package into local staging storage
  /// without launching an installer or restarting the running App.
  Future<void> downloadOnly() async {
    final target = _target, asset = _asset;
    if (target == null || asset == null || busy) return;
    if (target.kind != AppInstallKind.androidApk &&
        target.kind != AppInstallKind.androidWithCore) {
      return;
    }
    if (_stagedAndroidPackage?.name == asset.name &&
        File(_stagedAndroidPackage!.path).existsSync()) {
      return;
    }
    _cancel = false;
    _error = null;
    _received = 0;
    _total = asset.size;
    _setPhase(AppUpdatePhase.downloading);
    try {
      await _stageAndroidApk(asset);
      _setPhase(AppUpdatePhase.available);
    } catch (e) {
      if (_cancel) {
        _setPhase(AppUpdatePhase.available);
      } else {
        _fail(e);
      }
    }
  }

  void cancel() => _cancel = true;

  Future<void> install() async {
    final target = _target, asset = _asset;
    if (target == null || asset == null || busy) return;
    if (target.kind == AppInstallKind.manual) {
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
        case AppInstallKind.androidWithCore:
          await _installAndroid(asset);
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
    if (kIsWeb) {
      return const AppInstallTarget(kind: AppInstallKind.manual);
    }
    if (Platform.isAndroid) {
      final info = await AndroidBridge.getCoreInfo();
      final withCore = info?.nativeAvailable == true;
      if (!isReleaseBuild) {
        return AppInstallTarget(
          kind: AppInstallKind.manual,
          coreInside: withCore,
        );
      }
      return AppInstallTarget(
        kind: withCore
            ? AppInstallKind.androidWithCore
            : AppInstallKind.androidApk,
        coreInside: withCore,
      );
    }
    if (Platform.isMacOS) {
      // …/Dice!Next.app/Contents/MacOS/Dice!Next
      final bundle = File(Platform.resolvedExecutable).parent.parent.parent.path;
      final hasEmbeddedCore = bundle.endsWith('.app') &&
          File('$bundle/Contents/Resources/core/dice-next-server').existsSync();
      if (!isReleaseBuild || !bundle.endsWith('.app')) {
        return AppInstallTarget(
          kind: AppInstallKind.manual,
          coreInside: hasEmbeddedCore,
        );
      }
      return AppInstallTarget(
        kind: AppInstallKind.macBundle,
        path: bundle,
        coreInside: hasEmbeddedCore,
      );
    }
    if (!isReleaseBuild) {
      return const AppInstallTarget(kind: AppInstallKind.manual);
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

  Future<void> _download(ReleaseAsset asset, File file) async {
    // Until the first source is chosen, not the one that answered the check.
    _lastSource = '';
    notifyListeners();
    await _feed.download(
      asset,
      file,
      sourceMode: _settings.source,
      customMirror: _settings.customMirror,
      cancelled: () => _cancel,
      onSource: (label) {
        _lastSource = label;
        _received = 0;
        notifyListeners();
      },
      onProgress: (received, total) {
        _received = received;
        _total = total;
        notifyListeners();
      },
    );
  }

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

  Future<File> _stageAndroidApk(ReleaseAsset asset) async {
    final info = await AndroidBridge.getCoreInfo();
    final files = info?.filesDir;
    if (files == null || files.isEmpty) {
      throw const ReleaseFeedException('cannot locate the App storage');
    }
    // FileProvider only shares this directory with the system installer.
    final pending = Directory('$files/updates/pending')..createSync(recursive: true);
    final apk = File('${pending.path}/${asset.name}');
    var reuseExisting = false;
    if (apk.existsSync() && asset.sha256.isNotEmpty) {
      try {
        final digest = await sha256.bind(apk.openRead()).first;
        if (digest.toString().toLowerCase() == asset.sha256.toLowerCase()) {
          reuseExisting = true;
        }
      } catch (_) {}
    }
    if (!reuseExisting) {
      for (final old in pending.listSync().whereType<File>()) {
        if (old.path.endsWith('.apk')) old.deleteSync();
      }
      await _download(asset, apk);
    }
    // Persist update metadata alongside the APK so both AppUpdater and the
    // bundled core's UpdateService recognize its version and auto-clean it
    // after installation completes.
    final latestInfo = _latest;
    if (latestInfo != null) {
      try {
        final meta = <String, Object?>{
          'schema': 1,
          'tag': latestInfo.tag,
          'version': latestInfo.version,
          'build': latestInfo.build ?? 0,
          'asset_name': asset.name,
          'asset_size': apk.lengthSync(),
          'staged_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
          'install_plan_enabled': false,
          'auto_install_authorized': false,
          'kind': 'android-apk',
        };
        File('${pending.path}/update.json').writeAsStringSync(jsonEncode(meta));
        File('${pending.path}/.update-hold').writeAsStringSync(
          'Android APK installation requires the system package installer.\n',
        );
      } catch (_) {}
    }
    _stagedAndroidPackage = StagedAppPackage(
      name: asset.name,
      path: apk.path,
      size: apk.existsSync() ? apk.lengthSync() : asset.size,
      tag: latestInfo?.tag ?? '',
      version: latestInfo?.version ?? '',
      build: latestInfo?.build,
    );
    return apk;
  }

  Future<void> _installAndroid(ReleaseAsset asset) async {
    final apk = await _stageAndroidApk(asset);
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
    if (phase != AppUpdatePhase.error) _browserDownloadUrl = null;
    _phase = phase;
    notifyListeners();
  }

  void _fail(Object error) {
    _browserDownloadUrl = error is ReleaseFeedException ? error.browserUrl : null;
    _error = error.toString();
    _setPhase(AppUpdatePhase.error);
  }
}
