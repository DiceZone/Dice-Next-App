import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_compat.dart';
import '../api/api_models.dart';
import '../api/auth_response.dart';
import '../api/cookie_jar.dart';
import '../api/core_api_client.dart';
import '../auth/panel_password.dart';
import '../auth/sso_login.dart';
import '../l10n/app_localizations.dart';
import '../platform/android_bridge.dart';
import '../platform/bundled_core_host.dart';
import '../platform/core_discovery.dart';
import '../skin/skin_store.dart';
import '../skin/skin_theme.dart';
import '../theme/personalization.dart';
import '../update/app_updater.dart';
import '../utils/core_time.dart';
import '../ws/ws_client.dart';

enum AuthGatePhase {
  loading,
  unreachable,
  setup,
  waitDevice,
  login,
  changePassword,
  authenticated,
}

extension on LocalCore {
  /// Takes over what the platform reports. Returns whether anything changed.
  bool _apply(BundledCoreStatus snap) {
    final before = (_name, _running, _autostart, _dataDir);
    _name = snap.name;
    _running = snap.running;
    _autostart = snap.autostart;
    _dataDir = snap.stateDir;
    if (snap.running) _closed = false;
    return before != (_name, _running, _autostart, _dataDir);
  }
}

/// A saved Dice!Next core endpoint with a user-defined remark name and optional
/// panel password for seamless multi-core switching.
class CoreConnectionProfile {
  const CoreConnectionProfile({
    required this.id,
    required this.name,
    required this.url,
    this.password = '',
    this.localCore,
  });

  final String id;
  final String name;
  final String url;
  final String password;

  /// Id of the local core this entry belongs to. Entries saved before cores
  /// could be added have none; see `AppState._localCoreIdOf`.
  final String? localCore;

  CoreConnectionProfile copyWith({
    String? name,
    String? url,
    String? password,
  }) =>
      CoreConnectionProfile(
        id: id,
        name: name ?? this.name,
        url: url ?? this.url,
        password: password ?? this.password,
        localCore: localCore,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        if (password.isNotEmpty) 'password': password,
        'localCore': ?localCore,
      };

  factory CoreConnectionProfile.fromJson(Map<String, dynamic> json) {
    final rawUrl = json['url']?.toString() ?? '';
    final normalized = rawUrl.isNotEmpty
        ? CoreApiClient.normalizeBaseUrl(rawUrl)
        : CoreDiscovery.defaultCoreUrl;
    return CoreConnectionProfile(
      id: (json['id']?.toString().isNotEmpty == true)
          ? json['id'].toString()
          : 'conn-${DateTime.now().microsecondsSinceEpoch}',
      name: json['name']?.toString().trim() ?? '',
      url: normalized,
      password: json['password']?.toString() ?? '',
      localCore: json['localCore']?.toString(),
    );
  }
}

/// What the App is doing with a local core at the moment.
enum LocalCoreTask { none, starting, restarting, stopping, deleting }

/// A core on this device that the App starts and stops: the one that ships
/// with the App, or one the user added.
class LocalCore {
  LocalCore._(this.id);

  final String id;
  bool get isMain => id == mainCoreId;

  String _name = '';

  bool? _running;

  /// Process liveness; null if unknown.
  bool? get running => _running;

  String? _url;

  /// Last discovered loopback address.
  String? get url => _url;

  VersionInfo? _version;

  /// Runtime-probed version, independent of the core the App is connected to.
  VersionInfo? get version => _version;

  bool _autostart = true;

  /// Whether the core starts together with the App.
  bool get autostart => _autostart;

  String? _dataDir;
  String? get dataDir => _dataDir;

  LocalCoreTask _task = LocalCoreTask.none;
  LocalCoreTask get task => _task;
  bool get busy => _task != LocalCoreTask.none;

  bool _closed = false;

  /// Stopped on purpose, by the user or because it does not start with the
  /// App, rather than exited unexpectedly.
  bool get closed => _running == false && _closed;
}

class AppState extends ChangeNotifier {
  AppState({
    required this.cookieJar,
    required this.api,
    required this.ws,
    this.enableWs = true,
    this._prefs,
  }) {
    AppUpdater.instance.addListener(_onAppUpdater);
    api.onEndpointMissing = _onEndpointMissing;
  }

  static const _prefCoreUrl = 'dicenext_core_url';
  static const _prefCoreConnections = 'dicenext_core_connections';
  static const _prefActiveCoreId = 'dicenext_active_core_id';
  static const _prefCoreConfigured = 'dicenext_core_configured';
  static const _prefThemeMode = 'dicenext_theme_mode';
  static const _prefLanguageCode = 'dicenext_language_code';
  static const _prefDashboardActions = 'dicenext_dashboard_actions';
  static const _prefPersonalization = 'dicenext_personalization_v1';

  final PersistentCookieJar cookieJar;
  final CoreApiClient api;
  final CoreWsClient ws;
  final bool enableWs;
  SharedPreferences? _prefs;

  String _coreUrl = CoreDiscovery.defaultCoreUrl;
  String get coreUrl => _coreUrl;

  List<CoreConnectionProfile> _connections = const [];
  List<CoreConnectionProfile> get connections => List.unmodifiable(_connections);

  String _activeConnectionId = '';
  String get activeConnectionId => _activeConnectionId;

  bool _changingCoreConnection = false;
  bool get changingCoreConnection => _changingCoreConnection;
  int _authProbeRevision = 0;

  CoreConnectionProfile? get activeConnection {
    for (final c in _connections) {
      if (c.id == _activeConnectionId) return c;
    }
    return _connections.isNotEmpty ? _connections.first : null;
  }

  AuthGatePhase _authPhase = AuthGatePhase.loading;
  AuthGatePhase get authPhase => _authPhase;

  AuthStatus? _authStatus;
  AuthStatus? get authStatus => _authStatus;

  VersionInfo? _coreVersion;
  VersionInfo? get coreVersion => _coreVersion;

  List<LocalCore> _localCores = const [];
  bool _hasConfiguredCore = false;

  /// The cores on this device, the one that ships with the App first. Empty in
  /// a client without a core.
  List<LocalCore> get localCores => List.unmodifiable(_localCores);

  LocalCore? localCore(String id) =>
      _localCores.where((c) => c.id == id).firstOrNull;

  LocalCore? get _mainCore => localCore(mainCoreId);

  /// Whether this App installation ships with a local bundled core.
  bool get hasBundledCore => _localCores.isNotEmpty;

  /// Whether the user has previously connected to or saved a core address
  /// (or this App bundles a local core). Standalone clients that have never
  /// connected yet show a clean Welcome/Connect page instead of an error screen.
  bool get hasConfiguredCore => _hasConfiguredCore || hasBundledCore;

  /// Last discovered loopback URL of the core that ships with the App, if any.
  String? get bundledCoreUrl => _mainCore?.url;

  /// Version of the core that ships with the App (independent of whichever core
  /// is currently active).
  VersionInfo? get bundledCoreVersion => _mainCore?.version;

  /// Process liveness of the core that ships with the App (`null` if unknown /
  /// unbundled).
  bool? get bundledCoreRunning => _mainCore?.running;

  /// The local core the App is connected to, or would be if it were running.
  LocalCore? get activeLocalCore {
    final id = _localCoreIdOf(activeConnection);
    final own = id == null ? null : localCore(id);
    if (own != null && (own.url == null || own.url == _coreUrl)) return own;
    return _localCores.where((c) => c.url == _coreUrl).firstOrNull;
  }

  /// Whether the active connection currently targets a core on this device that
  /// belongs to this App.
  bool get isConnectedToBundledCore => activeLocalCore?.url == _coreUrl;

  /// The core whose folder the tray opens: the connected one, or else the App's
  /// own.
  LocalCore? get trayCore =>
      isConnectedToBundledCore ? activeLocalCore : localCore(mainCoreId);

  /// Whether the active connection targets a core other than this App's local
  /// cores (a remote core, or any core in a standalone client).
  bool get isConnectedToRemoteCore => !isConnectedToBundledCore;

  bool _restartingRemote = false;

  /// True while a user-initiated start or restart of the core the App is
  /// connected to is in progress and waiting for reconnection.
  bool get restartingCore =>
      _restartingRemote ||
      const {LocalCoreTask.starting, LocalCoreTask.restarting}
          .contains(activeLocalCore?.task);

  bool _updateAvailable = false;
  bool _appUpdateAvailable = false;

  /// The currently connected core reports an available core update.
  bool get coreUpdateAvailable => _updateAvailable;

  /// A newer core or a newer App is available.
  bool get updateAvailable => _updateAvailable || _appUpdateAvailable;

  @visibleForTesting
  void debugSetBundledCore({
    bool hasBundledCore = true,
    String? url,
    VersionInfo? version,
    bool? running,
  }) {
    _localCores = [
      if (hasBundledCore)
        LocalCore._(mainCoreId)
          .._url = url == null ? null : CoreApiClient.normalizeBaseUrl(url)
          .._version = version
          .._running = running,
    ];
    notifyListeners();
  }

  @visibleForTesting
  void debugSetRestartingCore(bool value) {
    _restartingRemote = value;
    notifyListeners();
  }

  // Only the availability matters here; download progress would otherwise
  // rebuild everything that watches this state.
  void _onAppUpdater() {
    final available = AppUpdater.instance.updateAvailable;
    if (available == _appUpdateAvailable) return;
    _appUpdateAvailable = available;
    notifyListeners();
  }

  String? _connectionError;
  String? get connectionError => _connectionError;

  String? _loginNotice;
  String? get loginNotice => _loginNotice;

  void clearLoginNotice() {
    if (_loginNotice == null) return;
    _loginNotice = null;
    notifyListeners();
  }

  String _describeCoreError(Object error) => error is ApiException
      ? error.message
      : describeCoreNetworkError(error);

  bool _coreDisconnected = false;
  bool get coreDisconnected => _coreDisconnected;

  int? _coreApiLevel;
  int? _minClientApiLevel;
  bool _missingEndpoint = false;
  bool _compatDismissed = false;

  /// Whether the App or the core should be updated to work together in full.
  CompatNotice get compat {
    if (_compatDismissed || _coreDisconnected || _coreVersion == null) {
      return CompatNotice.none;
    }
    return compatNotice(
      coreApiLevel: _coreApiLevel,
      minClientApiLevel: _minClientApiLevel,
      missingEndpoint: _missingEndpoint,
    );
  }

  /// Whether the connected core offers what API [level] added.
  bool coreSupports(int level) => (_coreApiLevel ?? 0) >= level;

  /// Hides the notice until the App connects to a core again.
  void dismissCompatNotice() {
    _compatDismissed = true;
    notifyListeners();
  }

  void _onEndpointMissing(String path) {
    debugPrint('Core has no API route for $path');
    if (_missingEndpoint) return;
    _missingEndpoint = true;
    notifyListeners();
  }

  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;

  LoadedSkin? _skin;
  LoadedSkin? get skin => _skin;

  /// The mode on screen: a skin made for one mode only decides it.
  ThemeMode get shownThemeMode => _skin?.lockedMode ?? _themeMode;

  String _languageCode = 'zh-Hans';
  String get languageCode => _languageCode;
  Locale get locale => languageFromCode(_languageCode).locale;

  PersonalizationConfig _personalization = const PersonalizationConfig();
  PersonalizationConfig get personalization => _personalization;

  static const maxDashboardActions = 8;
  List<String>? get dashboardActions =>
      _prefs?.getStringList(_prefDashboardActions);

  Future<bool> saveDashboardActions(List<String> paths) async {
    if (paths.length > maxDashboardActions || paths.toSet().length != paths.length) {
      return false;
    }
    final saved = await _prefs?.setStringList(_prefDashboardActions, paths);
    if (saved == true) notifyListeners();
    return saved == true;
  }

  bool _initialized = false;
  bool get initialized => _initialized;

  Future<void> initialize({bool autoProbe = true, bool discoverLocalCore = true}) async {
    _prefs ??= await SharedPreferences.getInstance();
    await cookieJar.load(_prefs);

    final savedUrl = _prefs?.getString(_prefCoreUrl);
    if (savedUrl != null && CoreDiscovery.isValidCoreUrl(savedUrl)) {
      _coreUrl = CoreApiClient.normalizeBaseUrl(savedUrl);
    }

    // Load saved multi-connection profiles (migrating single coreUrl if needed)
    final rawProfiles = _prefs?.getString(_prefCoreConnections);
    final loaded = <CoreConnectionProfile>[];
    if (rawProfiles != null && rawProfiles.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawProfiles);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final prof = CoreConnectionProfile.fromJson(item);
              if (CoreDiscovery.isValidCoreUrl(prof.url)) {
                loaded.add(prof);
              }
            }
          }
        }
      } catch (_) {}
    }
    _hasConfiguredCore =
        (_prefs?.getBool(_prefCoreConfigured) ?? false) ||
        loaded.any(
          (c) => c.id != 'default' || c.url != CoreDiscovery.defaultCoreUrl,
        );
    if (loaded.isEmpty) {
      loaded.add(CoreConnectionProfile(
        id: 'default',
        name: _defaultNameForUrl(_coreUrl),
        url: _coreUrl,
      ));
    }
    _connections = loaded;
    final savedActiveId = _prefs?.getString(_prefActiveCoreId) ?? '';
    final activeProf = _connections.firstWhere(
      (c) => c.id == savedActiveId,
      orElse: () => _connections.firstWhere(
        (c) => c.url == _coreUrl,
        orElse: () => _connections.first,
      ),
    );
    _activeConnectionId = activeProf.id;
    _coreUrl = activeProf.url;

    final savedTheme = _prefs?.getString(_prefThemeMode);
    _themeMode = switch (savedTheme) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    final savedLang = _prefs?.getString(_prefLanguageCode);
    if (savedLang != null) {
      _languageCode = languageFromCode(savedLang).code;
    }

    final savedPers = _prefs?.getString(_prefPersonalization);
    if (savedPers != null && savedPers.isNotEmpty) {
      _personalization = PersonalizationConfig.fromJsonString(savedPers);
      await PersonalizationAssetStore.ensurePersistedFontLoaded(
        _personalization,
      );
      if (_personalization.skinId.isNotEmpty) {
        try {
          _skin = await _loadSkin(_personalization.skinId);
        } catch (e) {
          debugPrint('Skin ${_personalization.skinId} not loaded: $e');
          _personalization = _personalization.copyWith(skinId: '');
        }
      }
    }

    if (discoverLocalCore) {
      final hasCore = AndroidBridge.isAndroid
          ? await AndroidBridge.ensureCoreStarted()
          : CoreDiscovery.unixBundledCoreUrl != null;
      final snaps = await BundledCoreHost.instance.list();
      _localCores = [
        for (final snap in snaps)
          if (snap.bundled) _coreFrom(snap),
      ];
      if (_localCores.isEmpty && hasCore) _localCores = [LocalCore._(mainCoreId)];
      final active = _localCoreIdOf(activeProf);
      for (final snap in snaps) {
        final core = localCore(snap.id);
        final url = _localPanelUrl(snap);
        if (core == null) continue;
        // A saved remote profile should never wait for or switch to a local
        // service.
        if (url != null) {
          _rememberLocalCore(core, url,
              activate: active == core.id ||
                  active == null && activeProf.url == url);
        }
      }
      final core = active == null ? activeLocalCore : localCore(active);
      _startingBundledCore =
          autoProbe && core != null && (core.running == true || core.autostart);
    }
    await _persistConnections();
    api.setBaseUrl(_coreUrl);

    _initialized = true;
    notifyListeners();

    if (autoProbe) {
      if (discoverLocalCore) unawaited(_startAddedCores());
      await _probeCore(startup: _startingBundledCore);
    }
  }

  /// Starts the added cores that start with the App, one after another. The
  /// main core is started before Flutter runs, and Android starts all of them.
  Future<void> _startAddedCores() async {
    final host = BundledCoreHost.instance;
    if (host.startsAddedCores) return;
    final active = _localCoreIdOf(activeConnection);
    final ids = [
      for (final core in _localCores)
        if (!core.isMain && core.autostart && core.running != true) core.id,
    ]..sort((a, b) => a == active ? -1 : b == active ? 1 : 0);
    for (final id in ids) {
      if (_disposed) return;
      final core = localCore(id);
      // Started or closed by the user in the meantime.
      if (core == null || core.busy || core._closed || core.running == true) continue;
      // The start screen already waits for the core the App connects to.
      if (id != active) {
        core._task = LocalCoreTask.starting;
        notifyListeners();
      }
      try {
        await host.startAndWait(id);
      } catch (e) {
        debugPrint('Core $id not started: $e');
      }
      if (id != active) core._task = LocalCoreTask.none;
      if (_disposed) return;
      await refreshBundledCoreStatus();
      notifyListeners();
    }
  }

  bool _startingBundledCore = false;
  bool get startingBundledCore => _startingBundledCore;

  static const _loopbackHosts = {'127.0.0.1', '::1', 'localhost'};

  /// The local core a saved connection belongs to, or null for any other core.
  String? _localCoreIdOf(CoreConnectionProfile? profile) {
    if (profile == null) return null;
    // A user may have edited an entry the App made into a remote one.
    if (!_loopbackHosts.contains(Uri.tryParse(profile.url)?.host)) return null;
    if (profile.localCore != null) return profile.localCore;
    return const {'default', 'android-local', 'desktop-local'}
                .contains(profile.id) ||
            profile.id.startsWith('bundled-local-')
        ? mainCoreId
        : null;
  }

  /// The local core [profile] connects to, for showing it in lists.
  LocalCore? localCoreOf(CoreConnectionProfile profile) {
    final id = _localCoreIdOf(profile);
    final core = id == null ? null : localCore(id);
    // Left from before the core was found under another address.
    if (profile.id == 'default' && core?.url != null && core!.url != profile.url) {
      return null;
    }
    return core;
  }

  /// Name shown for a local core: the one in the saved connections, which the
  /// user can change, or the one it was created with.
  String localCoreName(LocalCore core) {
    final saved = _connections
        .where((c) => c.id != 'default' && _localCoreIdOf(c) == core.id)
        .firstOrNull;
    if (saved != null && saved.name.isNotEmpty) return saved.name;
    if (core._name.isNotEmpty) return core._name;
    return appTr(AndroidBridge.isAndroid
        ? 'app_native.ui.app_state.s001'
        : 'app_native.desktop.local_core');
  }

  LocalCore _coreFrom(BundledCoreStatus snap) =>
      LocalCore._(snap.id)
        .._apply(snap)
        .._closed = !snap.running && !snap.autostart;

  String? _localPanelUrl(BundledCoreStatus? snap) {
    // The previous run's .panel-url may now belong to a live WebView.
    // Android's running flag checks the PID of this App's own core service.
    if (snap != null && (!snap.bundled || !snap.running)) return null;
    final raw = snap?.panelUrl ?? CoreDiscovery.unixBundledCoreUrl;
    if (raw == null || !CoreDiscovery.isValidCoreUrl(raw)) return null;
    if (!_loopbackHosts.contains(Uri.parse(raw).host)) return null;
    return CoreApiClient.normalizeBaseUrl(raw);
  }

  // Only probe the listener reported by the running service, even on retry.
  Future<AuthStatus> _waitForBundledCore(int revision) async {
    final id = activeLocalCore?.id ?? mainCoreId;
    while (revision == _authProbeRevision && _startingBundledCore) {
      final snap = await BundledCoreHost.instance.status(id);
      if (revision != _authProbeRevision || !_startingBundledCore) break;
      final core = localCore(id);
      if (snap != null && snap.bundled) core?._apply(snap);
      final url = _localPanelUrl(snap);
      if (url != null && core != null) {
        if (url != _coreUrl || url != core.url) {
          _rememberLocalCore(core, url, activate: true);
          await _persistConnections();
          if (revision != _authProbeRevision || !_startingBundledCore) break;
        }
        try {
          final result = await api.fetchAuthStatus(
            timeout: const Duration(seconds: 2),
          );
          if (revision == _authProbeRevision && _startingBundledCore) {
            core._running = true;
          }
          return result;
        } on CoreUnreachableException {
          // Not listening yet.
        } on ApiException catch (error) {
          if (error.code < 500 || error.code >= 600) rethrow;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    throw const CoreUnreachableException('Startup cancelled');
  }

  void handleWsConnectionChanged(bool connected) {
    if (connected) {
      _coreDisconnected = false;
      if (isConnectedToBundledCore) activeLocalCore?._running = true;
    } else if (hasBundledCore && !restartingCore) {
      unawaited(refreshBundledCoreStatus());
    }
    notifyListeners();
  }

  void handleUnauthorized() {
    if (_authPhase == AuthGatePhase.authenticated) {
      ws.disconnect();
      _authPhase = AuthGatePhase.login;
      notifyListeners();
    }
  }

  void markCoreDisconnected() {
    if (restartingCore) return;
    if (hasBundledCore) {
      unawaited(refreshBundledCoreStatus());
    }
    if (!_coreDisconnected) {
      _coreDisconnected = true;
      notifyListeners();
    }
  }

  void markCoreReachable() {
    if (_coreDisconnected) {
      _coreDisconnected = false;
      notifyListeners();
    }
  }

  String _defaultNameForUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri != null &&
        (uri.host == '127.0.0.1' || uri.host == 'localhost')) {
      return appTr('app_native.ui.app_state.s002');
    }
    return uri?.host.isNotEmpty == true ? uri!.host : appTr('app_native.ui.app_state.s003');
  }

  Future<void> _persistConnections() async {
    await _prefs?.setString(
      _prefCoreConnections,
      jsonEncode(_connections.map((c) => c.toJson()).toList()),
    );
    await _prefs?.setString(_prefActiveCoreId, _activeConnectionId);
    await _prefs?.setString(_prefCoreUrl, _coreUrl);
  }

  Future<void> _applyConnections(
    List<CoreConnectionProfile> profiles, {
    CoreConnectionProfile? activate,
    bool reconnect = false,
    bool followBundled = false,
    bool verify = true,
  }) async {
    if (_changingCoreConnection) {
      throw CoreUnreachableException(appTr('header.connecting'));
    }
    _changingCoreConnection = true;
    notifyListeners();
    try {
      final addressChanged = activate != null && activate.url != _coreUrl;
      final shouldVerify = activate != null &&
          (addressChanged || _authPhase == AuthGatePhase.unreachable);
      AuthStatus? verifiedStatus;
      if (shouldVerify && verify && !followBundled) {
        try {
          verifiedStatus = await api.probeCoreAddress(activate.url);
        } catch (error) {
          throw CoreUnreachableException(
            "${appTr('core.switch_failed')}\n${_describeCoreError(error)}",
          );
        }
      }
      if (reconnect) {
        await ws.disconnect();
        _authPhase = AuthGatePhase.loading;
      }
      if (addressChanged || reconnect) _authProbeRevision++;
      _connections = profiles;
      if (activate != null) {
        _activeConnectionId = activate.id;
        _coreUrl = activate.url;
        api.setBaseUrl(activate.url);
        if (verifiedStatus != null || !reconnect) {
          _hasConfiguredCore = true;
          unawaited(_prefs?.setBool(_prefCoreConfigured, true));
        }
      }
      if (addressChanged) {
        _authStatus = null;
        _coreVersion = null;
        CoreTime.offsetMinutes = null;
        _coreApiLevel = null;
        _minClientApiLevel = null;
        _updateAvailable = false;
      }
      notifyListeners();
      await _persistConnections();
      if (reconnect) {
        await _probeCore(verifiedStatus: verifiedStatus, startup: followBundled);
      }
    } finally {
      _changingCoreConnection = false;
      notifyListeners();
    }
  }

  CoreConnectionProfile _newConnection(
    String normalized, {
    String name = '',
    String password = '',
  }) => CoreConnectionProfile(
    id: 'conn-${DateTime.now().microsecondsSinceEpoch}',
    name: name.trim().isEmpty ? _defaultNameForUrl(normalized) : name.trim(),
    url: normalized,
    password: password,
  );

  Future<CoreConnectionProfile> addConnection({
    required String name,
    required String url,
    String password = '',
    bool activate = false,
  }) async {
    final prof = _newConnection(
      CoreApiClient.normalizeBaseUrl(url),
      name: name,
      password: password,
    );
    await _applyConnections(
      [..._connections, prof],
      activate: activate ? prof : null,
      reconnect: activate,
    );
    return prof;
  }

  Future<void> updateConnection(
    String id, {
    required String name,
    required String url,
    String? password,
  }) async {
    final normalized = CoreApiClient.normalizeBaseUrl(url);
    final profile = _connections.where((c) => c.id == id).firstOrNull;
    if (profile == null) return;
    final label = name.trim().isNotEmpty
        ? name.trim()
        : _defaultNameForUrl(normalized);
    final own = localCoreOf(profile);
    final updated = CoreConnectionProfile(
      id: profile.id,
      name: label,
      url: normalized,
      password: password ?? profile.password,
      localCore: normalized == profile.url ? profile.localCore : null,
    );
    if (own != null && !own.isMain && normalized == profile.url) {
      await _renameAddedCore(own, label);
    }
    final reconnect = id == _activeConnectionId && normalized != _coreUrl;
    await _applyConnections(
      [for (final c in _connections) c.id == id ? updated : c],
      activate: reconnect ? updated : null,
      reconnect: reconnect,
    );
  }

  Future<void> deleteConnection(String id) async {
    if (_connections.length <= 1) return;
    final wasActive = id == _activeConnectionId;
    final remaining = _connections.where((c) => c.id != id).toList();
    await _applyConnections(
      remaining,
      activate: wasActive ? remaining.first : null,
      reconnect: wasActive,
    );
  }

  Future<void> selectConnection(String id, {bool reconnect = true}) async {
    final target = _connections.where((c) => c.id == id).firstOrNull;
    if (target == null) return;
    // A stopped local core cannot answer; its page offers to start it.
    final stopped = localCoreOf(target)?.running == false;
    await _applyConnections(
      _connections,
      activate: target,
      reconnect: reconnect,
      verify: !stopped,
    );
  }

  // Keep the local cores in the switcher even while managing a remote core.
  // An existing, user-created connection must not be rewritten on a port change.
  ({CoreConnectionProfile local, List<CoreConnectionProfile> profiles})
      _localProfiles(LocalCore core, String url) {
    final managed = _connections
        .where((c) => c.id != 'default' && _localCoreIdOf(c) == core.id)
        .firstOrNull;
    // The address may also be an outdated one of another local core.
    final existing = _connections
        .where((c) =>
            c.url == url &&
            (_localCoreIdOf(c) == null || _localCoreIdOf(c) == core.id))
        .firstOrNull;
    if (existing != null && (managed == null || managed == existing)) {
      return (local: existing, profiles: _connections);
    }
    final id = core.isMain
        ? (AndroidBridge.isAndroid ? 'android-local' : 'desktop-local')
        : 'local-core-${core.id}';
    final local = existing ??
        managed?.copyWith(url: url) ??
        CoreConnectionProfile(
          // A user may have edited an old auto-created entry into a remote one.
          id: !_connections.any((c) => c.id == id)
              ? id
              : '${core.isMain ? 'bundled-local' : id}'
                  '-${DateTime.now().microsecondsSinceEpoch}',
          name: localCoreName(core),
          url: url,
          localCore: core.isMain ? null : core.id,
        );
    final rest = [
      for (final c in _connections)
        if (c != managed && c != existing) c,
    ];
    if (core.isMain) return (local: local, profiles: [local, ...rest]);
    final at = _connections.indexWhere((c) => c == managed || c == existing);
    return (
      local: local,
      profiles: rest..insert(at < 0 ? rest.length : at.clamp(0, rest.length), local),
    );
  }

  void _rememberLocalCore(LocalCore core, String url, {required bool activate}) {
    final next = _localProfiles(core, url);
    if (core._url != url) core._version = null;
    core._url = url;
    _connections = next.profiles;
    if (activate) {
      _activeConnectionId = next.local.id;
      _coreUrl = url;
      api.setBaseUrl(url);
    }
  }

  /// Refreshes OS-level process status of the local cores.
  Future<void> refreshBundledCoreStatus({bool probeVersion = false}) async {
    try {
      final snaps = await BundledCoreHost.instance.list();
      if (snaps.isNotEmpty) {
        var changed = false;
        final bundled = snaps.where((snap) => snap.bundled).toList();
        final ids = {for (final snap in bundled) snap.id};
        if (_localCores.any((c) => !ids.contains(c.id)) ||
            ids.length != _localCores.length) {
          _localCores = [
            for (final snap in bundled) localCore(snap.id) ?? _coreFrom(snap),
          ];
          changed = true;
        }
        for (final snap in bundled) {
          final core = localCore(snap.id);
          if (core == null) continue;
          // The operation itself reports what became of the core.
          if (core.busy) continue;
          if (core._apply(snap)) changed = true;
          final url = _localPanelUrl(snap);
          if (url != null &&
              !_startingBundledCore &&
              !_changingCoreConnection &&
              (url != core._url || !_connections.any((c) => c.url == url))) {
            final follow =
                _localCoreIdOf(activeConnection) == core.id && _coreUrl != url;
            final next = _localProfiles(core, url);
            if (core._url != url) core._version = null;
            core._url = url;
            await _applyConnections(
              next.profiles,
              activate: follow ? next.local : null,
              reconnect: follow,
              followBundled: follow,
            );
            changed = true;
          }
        }
        if (changed) notifyListeners();
      }
    } catch (_) {}
    if (probeVersion) {
      await Future.wait([
        for (final core in _localCores)
          if (core.url != null && core.running != false) _refreshVersion(core),
      ]);
    }
  }

  /// Probes `/api/system/status` of the core that ships with the App without
  /// disturbing the active remote core connection or auth state.
  Future<void> refreshBundledCoreVersion() async {
    if (_mainCore?.url == null) {
      await refreshBundledCoreStatus(probeVersion: false);
    }
    final core = _mainCore;
    if (core != null) await _refreshVersion(core);
  }

  Future<void> _refreshVersion(LocalCore core) async {
    if (core == activeLocalCore && isConnectedToBundledCore && _coreVersion != null) {
      if (core._version != _coreVersion) {
        core._version = _coreVersion;
        notifyListeners();
      }
      return;
    }
    final target = core.url;
    if (target == null || core.running == false) return;
    try {
      final ver = await api.fetchSystemStatusAt(target);
      if (target != core.url) return;
      core._version = ver;
      if (!core.busy) core._running = true;
      notifyListeners();
    } catch (_) {
      await refreshBundledCoreStatus(probeVersion: false);
    }
  }

  /// Starts a stopped local core, polling until it is reachable.
  Future<({bool ok, String? error})> startLocalCore(String id) =>
      _bringUp(id, LocalCoreTask.starting, BundledCoreHost.instance.start,
          // The first start unpacks the core's files.
          timeout: const Duration(seconds: 60));

  /// Restarts (or starts, if stopped/crashed) a local core without killing the
  /// Flutter UI, polling until it comes back online.
  Future<({bool ok, String? error})> restartLocalCore(
    String id, {
    Duration timeout = const Duration(seconds: 25),
    Duration pollInterval = const Duration(milliseconds: 300),
  }) =>
      _bringUp(id, LocalCoreTask.restarting, BundledCoreHost.instance.restart,
          timeout: timeout, pollInterval: pollInterval);

  Future<({bool ok, String? error})> _bringUp(
    String id,
    LocalCoreTask task,
    Future<bool> Function(String id) launch, {
    required Duration timeout,
    Duration pollInterval = const Duration(milliseconds: 300),
  }) async {
    final core = localCore(id);
    if (core == null || core.busy) return (ok: false, error: null);
    final active = activeLocalCore == core;
    core._task = task;
    core._closed = false;
    if (active) _coreDisconnected = false;
    notifyListeners();

    if (active) await ws.disconnect();

    var launched = false;
    try {
      launched = await launch(id);
    } catch (e) {
      debugPrint('Core $id not launched: $e');
    }
    if (!launched) {
      core._task = LocalCoreTask.none;
      if (active) _coreDisconnected = true;
      await refreshBundledCoreStatus();
      notifyListeners();
      return (ok: false, error: appTr('core.restart_failed'));
    }

    final deadline = DateTime.now().add(timeout);
    String? url;
    VersionInfo? readyVersion;
    var ready = false;

    while (!ready && DateTime.now().isBefore(deadline) && !_disposed) {
      final snap = await BundledCoreHost.instance.status(id);
      if (snap != null) core._apply(snap);
      url = _localPanelUrl(snap);
      if (url != null) {
        try {
          readyVersion = await api.fetchSystemStatusAt(url);
          ready = true;
        } on ApiException catch (e) {
          // A core the App is not signed in to, such as a new one, is ready too.
          ready = e.code == 401 || e.code == 403;
        } catch (_) {}
      }
      if (!ready) await Future<void>.delayed(pollInterval);
    }

    // The user may have moved to another connection while the core started.
    final stillActive = active && activeLocalCore == core;
    if (ready && url != null) {
      _rememberLocalCore(core, url, activate: stillActive);
      core._version = readyVersion ?? core._version;
      core._running = true;
      await _persistConnections();
      if (stillActive) await _probeCore(allowAutoLogin: true);
      core._task = LocalCoreTask.none;
      notifyListeners();
      return (ok: true, error: null);
    }

    core._task = LocalCoreTask.none;
    if (stillActive) {
      // The old port may now serve a different process.
      _authPhase = AuthGatePhase.unreachable;
      _coreDisconnected = true;
    }
    await refreshBundledCoreStatus();
    notifyListeners();
    return (ok: false, error: appTr('core.restart_timeout'));
  }

  /// Shuts a local core down. The App keeps the connection and stays on the
  /// current page, where the core can be started again.
  Future<({bool ok, String? error})> stopLocalCore(String id) async {
    final core = localCore(id);
    if (core == null || core.busy) return (ok: false, error: null);
    final active = isConnectedToBundledCore && activeLocalCore == core;
    core._task = LocalCoreTask.stopping;
    notifyListeners();
    if (active) await ws.disconnect();
    var stopped = false;
    try {
      stopped = await BundledCoreHost.instance.stop(id);
    } catch (e) {
      debugPrint('Core $id not stopped: $e');
    }
    core._task = LocalCoreTask.none;
    if (stopped) {
      core._running = false;
      core._closed = true;
      if (active) _coreDisconnected = true;
    } else {
      await refreshBundledCoreStatus();
      if (active && core.running == true) await _probeCore();
    }
    notifyListeners();
    return (
      ok: stopped,
      error: stopped ? null : appTr('app_native.local_core.stop_failed'),
    );
  }

  Future<void> setLocalCoreAutostart(String id, bool enabled) async {
    await BundledCoreHost.instance.setAutostart(id, enabled);
    localCore(id)?._autostart = enabled;
    notifyListeners();
  }

  /// Adds a core with empty data to the list and returns its id. It is stopped
  /// until [startLocalCore] starts it.
  Future<String> createLocalCore(String name) async {
    final id = await BundledCoreHost.instance.create(name.trim());
    await refreshBundledCoreStatus();
    return id;
  }

  Future<void> renameLocalCore(String id, String name) async {
    final core = localCore(id);
    final label = name.trim();
    if (core == null || label.isEmpty) return;
    if (!core.isMain) await _renameAddedCore(core, label);
    _connections = [
      for (final c in _connections)
        c.id != 'default' && _localCoreIdOf(c) == id ? c.copyWith(name: label) : c,
    ];
    await _persistConnections();
    notifyListeners();
  }

  Future<void> _renameAddedCore(LocalCore core, String name) async {
    await BundledCoreHost.instance.rename(core.id, name);
    core._name = name;
  }

  /// Stops an added core and deletes it with all its data.
  Future<void> deleteLocalCore(String id) async {
    final core = localCore(id);
    if (core == null || core.isMain || core.busy) return;
    final wasActive = _localCoreIdOf(activeConnection) == id;
    core._task = LocalCoreTask.deleting;
    notifyListeners();
    if (wasActive) await ws.disconnect();
    try {
      await BundledCoreHost.instance.delete(id);
    } catch (_) {
      core._task = LocalCoreTask.none;
      await refreshBundledCoreStatus();
      if (wasActive) _coreDisconnected = core.running != true;
      notifyListeners();
      rethrow;
    }
    while (_changingCoreConnection) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    _localCores = [for (final c in _localCores) if (c != core) c];
    final rest = [
      for (final c in _connections)
        if (_localCoreIdOf(c) != id) c,
    ];
    final next = !wasActive || rest.isEmpty
        ? null
        : rest.where((c) => _localCoreIdOf(c) == mainCoreId).firstOrNull ??
            rest.first;
    await _applyConnections(rest,
        activate: next, reconnect: next != null, verify: false);
  }

  /// Gracefully restarts the currently connected core (local bundled via
  /// [restartLocalCore], or remote/standalone via `POST /api/system/restart`)
  /// and waits for it to come back online.
  Future<({bool ok, String? error})> restartConnectedCore({
    Duration timeout = const Duration(seconds: 30),
    Duration initialDelay = const Duration(milliseconds: 900),
    Duration pollInterval = const Duration(milliseconds: 400),
  }) async {
    if (restartingCore) return (ok: false, error: null);
    if (isConnectedToBundledCore) {
      return restartLocalCore(activeLocalCore!.id,
          timeout: timeout, pollInterval: pollInterval);
    }

    final targetUrl = _coreUrl;
    _restartingRemote = true;
    _coreDisconnected = false;
    notifyListeners();

    try {
      await api.restartCore();
    } on ApiException catch (e) {
      _restartingRemote = false;
      notifyListeners();
      return (ok: false, error: e.message);
    } catch (e) {
      _restartingRemote = false;
      notifyListeners();
      return (ok: false, error: e.toString());
    }

    await ws.disconnect();

    if (initialDelay > Duration.zero) {
      await Future<void>.delayed(initialDelay);
    }

    final deadline = DateTime.now().add(timeout);
    var recovered = false;
    while (DateTime.now().isBefore(deadline)) {
      if (_coreUrl != targetUrl) {
        _restartingRemote = false;
        notifyListeners();
        return (ok: true, error: null);
      }
      try {
        await api.fetchSystemStatusAt(targetUrl);
        recovered = true;
        break;
      } catch (_) {}
      await Future<void>.delayed(pollInterval);
    }

    if (_coreUrl == targetUrl) {
      await _probeCore(allowAutoLogin: true);
    }
    _restartingRemote = false;
    notifyListeners();
    if (recovered) {
      return (ok: true, error: null);
    }
    return (ok: false, error: appTr('core.restart_timeout'));
  }

  Future<void> setCoreUrl(String url, {bool reconnect = true}) async {
    final normalized = CoreApiClient.normalizeBaseUrl(url);
    final existing = _connections.where((c) => c.url == normalized).firstOrNull;
    if (existing != null) {
      await selectConnection(existing.id, reconnect: reconnect);
      return;
    }
    final profile = _newConnection(normalized);
    final baseProfiles = (!_hasConfiguredCore &&
            _connections.length == 1 &&
            _connections.first.id == 'default')
        ? <CoreConnectionProfile>[]
        : _connections;
    await _applyConnections(
      [...baseProfiles, profile],
      activate: profile,
      reconnect: reconnect,
    );
  }

  Future<void> _refreshCoreTimezone() async {
    final url = _coreUrl;
    try {
      final reply = await api.getJson('/api/system/timezone');
      if (url == _coreUrl && CoreTime.update(reply)) notifyListeners();
    } catch (_) {}
  }

  Future<void> refreshCoreMeta() async {
    unawaited(_refreshCoreTimezone());
    final url = _coreUrl;
    try {
      final ver = await api.fetchSystemStatus();
      if (url != _coreUrl) return;
      _coreVersion = ver;
      _coreApiLevel = ver.apiLevel;
      _minClientApiLevel = ver.minClientApiLevel;
      if (isConnectedToBundledCore) {
        activeLocalCore
          ?.._version = ver
          .._running = true;
      }
      notifyListeners();
    } catch (_) {}
    if (url != _coreUrl) return;
    try {
      final upd = await api.fetchUpdateStatus();
      if (url != _coreUrl) return;
      _updateAvailable = upd.updateAvailable;
      if (upd.current.version.isNotEmpty) {
        _coreVersion = upd.current;
        if (isConnectedToBundledCore) activeLocalCore?._version = upd.current;
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> probeCore({bool allowAutoLogin = true}) => _probeCore(
    allowAutoLogin: allowAutoLogin,
    startup: _authPhase == AuthGatePhase.unreachable &&
        activeLocalCore != null &&
        !activeLocalCore!.closed,
  );

  Future<void> _probeCore({
    bool allowAutoLogin = true,
    bool afterLogin = false,
    AuthStatus? verifiedStatus,
    bool startup = false,
  }) async {
    final revision = ++_authProbeRevision;
    _startingBundledCore = startup;
    _missingEndpoint = false;
    _compatDismissed = false;
    _authPhase = AuthGatePhase.loading;
    _connectionError = null;
    _loginNotice = null;
    notifyListeners();

    try {
      if (verifiedStatus == null && activeLocalCore?.closed == true) {
        // Nothing of ours listens there; do not ask whoever does.
        throw const CoreUnreachableException('');
      }
      final status = verifiedStatus ?? await (startup
          ? _waitForBundledCore(revision).timeout(
              const Duration(seconds: 25),
              onTimeout: () => throw CoreUnreachableException(
                appTr('app_native.startup.timeout'),
              ),
            )
          : api.fetchAuthStatus());
      if (revision != _authProbeRevision) return;
      _startingBundledCore = false;
      _authStatus = status;
      _coreDisconnected = false;
      if (!_hasConfiguredCore) {
        _hasConfiguredCore = true;
        unawaited(_prefs?.setBool(_prefCoreConfigured, true));
      }
      if (status.passwordless) {
        _pendingChangePasswordOldPassword = null;
        _authPhase = AuthGatePhase.authenticated;
        unawaited(refreshCoreMeta());
        if (enableWs) {
          ws.connect(_coreUrl);
        }
      } else if (status.setupOnDevice) {
        _pendingChangePasswordOldPassword = null;
        _authPhase = AuthGatePhase.waitDevice;
      } else if (status.needSetup) {
        _pendingChangePasswordOldPassword = null;
        _authPhase = AuthGatePhase.setup;
      } else if (status.required && !status.authed) {
        final savedPw = activeConnection?.password ?? '';
        if (afterLogin) {
          // Do not resubmit a saved password if the session cookie was lost.
          _pendingChangePasswordOldPassword = null;
          _loginNotice = appTr('auth.session_missing');
          _authPhase = _loginPhase(status);
        } else if (allowAutoLogin && savedPw.isNotEmpty) {
          final res = await api.login(password: savedPw, trustDevice: true);
          if (revision != _authProbeRevision) return;
          if (res.mustChangePassword) {
            _pendingChangePasswordOldPassword = savedPw;
            _authPhase = AuthGatePhase.changePassword;
          } else if (res.ok) {
            _pendingChangePasswordOldPassword = null;
            await _probeCore(afterLogin: true);
            return;
          } else {
            _pendingChangePasswordOldPassword = null;
            _loginNotice = res.wrongPassword
                ? appTr('auth.saved_wrong')
                : res.errorMessage ?? appTr('auth.error');
            _authPhase = _loginPhase(status);
          }
        } else {
          _pendingChangePasswordOldPassword = null;
          _authPhase = _loginPhase(status);
        }
      } else {
        _pendingChangePasswordOldPassword = null;
        _authPhase = AuthGatePhase.authenticated;
        unawaited(refreshCoreMeta());
        if (enableWs) {
          ws.connect(_coreUrl);
        }
      }
    } catch (error) {
      if (revision != _authProbeRevision) return;
      _startingBundledCore = false;
      // Local startup has its own timeout action and recovery instructions.
      _connectionError = startup && error is CoreUnreachableException
          ? error.message
          : activeLocalCore?.closed == true
              ? null
              : _describeCoreError(error);
      _coreDisconnected = true;
      _authPhase = AuthGatePhase.unreachable;
      if (hasBundledCore) unawaited(refreshBundledCoreStatus());
    }
    notifyListeners();
  }

  Future<LoginResult> setupPassword({
    required String password,
    required bool trustDevice,
  }) async {
    final result = await api.setupPassword(
      password: password,
      trustDevice: trustDevice,
    );
    if (result.ok) {
      await _probeCore(afterLogin: true);
    }
    return result;
  }

  String? _pendingChangePasswordOldPassword;
  String? get pendingChangePasswordOldPassword =>
      _pendingChangePasswordOldPassword;

  /// A password known to contain characters the login field refuses can only
  /// be entered on the change page, which takes the place of the login page.
  AuthGatePhase _loginPhase(AuthStatus status) =>
      status.nonstandardPassword == 'yes'
          ? AuthGatePhase.changePassword
          : AuthGatePhase.login;

  void openChangePassword() {
    _pendingChangePasswordOldPassword = null;
    _authPhase = AuthGatePhase.changePassword;
    notifyListeners();
  }

  void returnToLogin() {
    _pendingChangePasswordOldPassword = null;
    _authPhase = AuthGatePhase.login;
    notifyListeners();
  }

  /// Keeps the active connection profile's stored password consistent after
  /// changing or clearing the panel password.
  Future<void> syncActiveConnectionPassword(String newPassword) async {
    final idx = _connections.indexWhere((c) => c.id == _activeConnectionId);
    if (idx < 0) return;
    final current = _connections[idx];
    if (current.password.isEmpty && newPassword.isNotEmpty) return;
    if (current.password == newPassword) return;
    final updated = List<CoreConnectionProfile>.from(_connections);
    updated[idx] = current.copyWith(password: newPassword);
    _connections = updated;
    await _persistConnections();
    notifyListeners();
  }

  Future<LoginResult> login({
    required String password,
    required bool trustDevice,
    String? newPassword,
  }) async {
    _loginNotice = null;
    final result = await api.login(
      password: password,
      trustDevice: trustDevice,
      newPassword: newPassword,
    );
    if (result.mustChangePassword) {
      _pendingChangePasswordOldPassword = password;
      _authPhase = AuthGatePhase.changePassword;
      notifyListeners();
    } else if (result.ok) {
      _pendingChangePasswordOldPassword = null;
      if (newPassword != null) {
        // Cores that do not report nonstandardPassword ignore new_password when
        // the old one is acceptable, so it has to be set separately there.
        if (_authStatus?.nonstandardPassword == null &&
            isStrongPanelPassword(password)) {
          try {
            await api.updatePanelPassword(newPassword);
            final retry = await api.login(
              password: newPassword,
              trustDevice: trustDevice,
            );
            if (!retry.ok) return retry;
          } catch (_) {
            return const LoginResult(ok: false);
          }
        }
        await syncActiveConnectionPassword(newPassword);
      }
      await _probeCore(afterLogin: true);
    }
    return result;
  }

  /// Signs in with [provider]. False when cancelled or when the App moved on
  /// to another core meanwhile.
  Future<bool> loginWithSso(String provider, SsoAttempt attempt) async {
    final core = api.baseUrl;
    final params = await attempt
        .run((port, challenge) async => api.ssoLoginUrl(provider, port, challenge));
    if (params == null || api.baseUrl != core) return false;
    await api.exchangeSsoCode(params['code'] ?? '', attempt.verifier);
    await _probeCore(afterLogin: true);
    return true;
  }

  Future<void> logout() async {
    _pendingChangePasswordOldPassword = null;
    await ws.disconnect();
    try {
      await api.logout();
    } catch (_) {}
    await _probeCore(allowAutoLogin: false);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    await _prefs?.setString(_prefThemeMode, switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    });
    notifyListeners();
  }

  /// Cycles system -> light -> dark -> system (matching V2 WebUI header).
  Future<void> cycleThemeMode(Brightness platformBrightness) async {
    final next = switch (_themeMode) {
      ThemeMode.system => platformBrightness == Brightness.dark
          ? ThemeMode.light
          : ThemeMode.dark,
      ThemeMode.light => platformBrightness == Brightness.dark
          ? ThemeMode.system
          : ThemeMode.dark,
      ThemeMode.dark => platformBrightness == Brightness.dark
          ? ThemeMode.light
          : ThemeMode.system,
    };
    await setThemeMode(next);
  }

  Future<void> setLanguageCode(String code) async {
    final resolved = languageFromCode(code).code;
    _languageCode = resolved;
    await _prefs?.setString(_prefLanguageCode, resolved);
    notifyListeners();
  }

  Future<void> updatePersonalization(PersonalizationConfig next) async {
    if (_personalization == next) return;
    _personalization = next;
    await _prefs?.setString(_prefPersonalization, next.toJsonString());
    notifyListeners();
  }

  SkinLibrary skins = const SkinLibrary();
  Future<LoadedSkin> _loadSkin(String id) => id.startsWith(userSkinPrefix) ? skins.load(id.substring(userSkinPrefix.length)) : loadBuiltinSkin(id);

  /// Switches to a skin; an empty [id] returns to the App's own look.
  Future<void> setSkin(String id) async {
    final change = ++_skinChange;
    final next = id.isEmpty ? null : await _loadSkin(id);
    // Another choice was made while the images were loading.
    if (change != _skinChange) return;
    _skin = next;
    if (_personalization.skinId == id) {
      // The same skin was imported again with new contents.
      notifyListeners();
      return;
    }
    await updatePersonalization(_personalization.copyWith(skinId: id));
  }

  int _skinChange = 0;

  Future<void> resetPersonalization() async {
    _skinChange++;
    _skin = null;
    await updatePersonalization(const PersonalizationConfig());
  }

  Future<void> importCustomFont({
    required String filename,
    required Uint8List bytes,
  }) async {
    final (savedPath, family) = await PersonalizationAssetStore.saveAndLoadFont(
      filename: filename,
      bytes: bytes,
    );
    await updatePersonalization(
      _personalization.copyWith(
        fontPreset: 'custom',
        customFontName: filename,
        customFontPath: savedPath,
        customFontFamily: family,
      ),
    );
  }

  Future<void> importWallpaper({
    required String filename,
    required Uint8List bytes,
  }) async {
    final savedPath = await PersonalizationAssetStore.saveWallpaper(
      filename: filename,
      bytes: bytes,
    );
    if (savedPath == null) return;
    await updatePersonalization(
      _personalization.copyWith(wallpaperPath: savedPath),
    );
  }

  Future<void> clearWallpaper() async {
    await updatePersonalization(
      _personalization.copyWith(wallpaperPath: ''),
    );
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _authProbeRevision++;
    AppUpdater.instance.removeListener(_onAppUpdater);
    ws.dispose();
    api.dispose();
    super.dispose();
  }
}
