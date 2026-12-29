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

/// A saved Dice!Next core endpoint with a user-defined remark name and optional
/// panel password for seamless multi-core switching.
class CoreConnectionProfile {
  const CoreConnectionProfile({
    required this.id,
    required this.name,
    required this.url,
    this.password = '',
  });

  final String id;
  final String name;
  final String url;
  final String password;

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
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        if (password.isNotEmpty) 'password': password,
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
    );
  }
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

  bool _hasBundledCore = false;
  bool _hasConfiguredCore = false;
  String? _bundledCoreUrl;
  VersionInfo? _bundledCoreVersion;
  bool? _bundledCoreRunning;

  /// Whether this App installation ships with a local bundled core.
  bool get hasBundledCore => _hasBundledCore || _bundledCoreUrl != null;

  /// Whether the user has previously connected to or saved a core address
  /// (or this App bundles a local core). Standalone clients that have never
  /// connected yet show a clean Welcome/Connect page instead of an error screen.
  bool get hasConfiguredCore => _hasConfiguredCore || hasBundledCore;

  /// Last discovered loopback URL of the local bundled core, if any.
  String? get bundledCoreUrl => _bundledCoreUrl;

  /// Runtime-probed version of the local bundled core (independent of whichever
  /// remote core is currently active).
  VersionInfo? get bundledCoreVersion => _bundledCoreVersion;

  /// Process liveness of the local bundled core (`null` if unknown / unbundled).
  bool? get bundledCoreRunning => _bundledCoreRunning;

  /// Whether the active connection currently targets this App's local bundled core.
  bool get isConnectedToBundledCore =>
      _bundledCoreUrl != null && _coreUrl == _bundledCoreUrl;

  /// Whether the active connection targets a core other than this App's local
  /// bundled core (a remote core, or any core in a standalone client).
  bool get isConnectedToRemoteCore => !isConnectedToBundledCore;

  bool _restartingCore = false;
  String? _restartingTargetUrl;

  /// True while a user-initiated core restart is in progress and waiting for
  /// reconnection.
  bool get restartingCore => _restartingCore;

  /// True when the ongoing restart specifically targets the local bundled core.
  bool get restartingBundledCore =>
      _restartingCore &&
      (_restartingTargetUrl == null || _restartingTargetUrl == _bundledCoreUrl);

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
    _hasBundledCore = hasBundledCore;
    _bundledCoreUrl =
        url == null ? null : CoreApiClient.normalizeBaseUrl(url);
    _bundledCoreVersion = version;
    _bundledCoreRunning = running;
    notifyListeners();
  }

  @visibleForTesting
  void debugSetRestartingCore(bool value, {String? targetUrl}) {
    _restartingCore = value;
    _restartingTargetUrl = targetUrl;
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
      if (AndroidBridge.isAndroid) {
        _hasBundledCore = await AndroidBridge.ensureCoreStarted();
      }
      final snap = await BundledCoreHost.instance.status();
      _hasBundledCore = _hasBundledCore ||
          snap?.bundled == true || CoreDiscovery.unixBundledCoreUrl != null;
      if (_hasBundledCore) _bundledCoreRunning = snap?.running;
      final url = _localPanelUrl(snap);
      // A saved remote profile should never wait for or switch to a local service.
      final local = _isLocalProfile(activeProf) || activeProf.url == url;
      if (url != null) _rememberBundledCore(url, activate: local);
      _startingBundledCore = autoProbe && _hasBundledCore && local;
    }
    await _persistConnections();
    api.setBaseUrl(_coreUrl);

    _initialized = true;
    notifyListeners();

    if (autoProbe) {
      await _probeCore(startup: _startingBundledCore);
    }
  }

  bool _startingBundledCore = false;
  bool get startingBundledCore => _startingBundledCore;

  static const _loopbackHosts = {'127.0.0.1', '::1', 'localhost'};

  bool _isLocalProfile(CoreConnectionProfile? profile) =>
      profile != null &&
      (const {'default', 'android-local', 'desktop-local'}.contains(profile.id) ||
          profile.id.startsWith('bundled-local-')) &&
      _loopbackHosts.contains(Uri.tryParse(profile.url)?.host);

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
    while (revision == _authProbeRevision && _startingBundledCore) {
      final snap = await BundledCoreHost.instance.status();
      if (revision != _authProbeRevision || !_startingBundledCore) break;
      if (snap?.bundled == true) _bundledCoreRunning = snap!.running;
      final url = _localPanelUrl(snap);
      if (url != null) {
        if (url != _coreUrl || url != _bundledCoreUrl) {
          _rememberBundledCore(url, activate: true);
          await _persistConnections();
          if (revision != _authProbeRevision || !_startingBundledCore) break;
        }
        try {
          final result = await api.fetchAuthStatus(
            timeout: const Duration(seconds: 2),
          );
          if (revision == _authProbeRevision && _startingBundledCore) {
            _bundledCoreRunning = true;
          }
          return result;
        } on CoreUnreachableException {
          // Not listening yet.
        } on ApiException catch (error) {
          // The local listener can answer before its status is ready.
          if (error.code != 200 && (error.code < 500 || error.code >= 600)) {
            rethrow;
          }
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    throw const CoreUnreachableException('Startup cancelled');
  }

  void handleWsConnectionChanged(bool connected) {
    if (connected) {
      _coreDisconnected = false;
      if (isConnectedToBundledCore) {
        _bundledCoreRunning = true;
      }
    } else if (hasBundledCore && !_restartingCore) {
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
    if (_restartingCore) return;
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
      if (shouldVerify && !followBundled) {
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
    final updated = profile.copyWith(
      name: label,
      url: normalized,
      password: password,
    );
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
    await _applyConnections(
      _connections,
      activate: target,
      reconnect: reconnect,
    );
  }

  // Keep the bundled core in the switcher even while managing a remote core.
  // An existing, user-created connection must not be rewritten on a port change.
  ({CoreConnectionProfile local, List<CoreConnectionProfile> profiles})
      _bundledProfiles(String url) {
    final id = AndroidBridge.isAndroid ? 'android-local' : 'desktop-local';
    final managed = _connections
        .where((c) => c.id != 'default' && _isLocalProfile(c))
        .firstOrNull;
    final existing = _connections.where((c) => c.url == url).firstOrNull;
    if (existing != null && (managed == null || managed == existing)) {
      return (local: existing, profiles: _connections);
    }
    final local = existing ??
        managed?.copyWith(url: url) ??
        CoreConnectionProfile(
          // A user may have edited an old auto-created entry into a remote one.
          id: _connections.any((c) => c.id == id)
              ? 'bundled-local-${DateTime.now().microsecondsSinceEpoch}'
              : id,
          name: appTr(AndroidBridge.isAndroid
              ? 'app_native.ui.app_state.s001'
              : 'app_native.desktop.local_core'),
          url: url,
        );
    return (
      local: local,
      profiles: [
        local,
        for (final c in _connections)
          if (c != managed && c != existing) c,
      ],
    );
  }

  void _rememberBundledCore(String url, {required bool activate}) {
    final next = _bundledProfiles(url);
    if (_bundledCoreUrl != url) _bundledCoreVersion = null;
    _bundledCoreUrl = url;
    _connections = next.profiles;
    if (activate) {
      _activeConnectionId = next.local.id;
      _coreUrl = url;
      api.setBaseUrl(url);
    }
  }

  /// Refreshes OS-level process status of the local bundled core.
  Future<void> refreshBundledCoreStatus({bool probeVersion = false}) async {
    try {
      final snap = await BundledCoreHost.instance.status();
      if (snap != null) {
        var changed = false;
        if (_hasBundledCore != snap.bundled) {
          _hasBundledCore = snap.bundled;
          changed = true;
        }
        if (!snap.bundled) {
          if (_bundledCoreRunning != null ||
              _bundledCoreUrl != null ||
              _bundledCoreVersion != null) {
            _bundledCoreRunning = null;
            _bundledCoreUrl = null;
            _bundledCoreVersion = null;
            changed = true;
          }
        } else {
          if (_bundledCoreRunning != snap.running) {
            _bundledCoreRunning = snap.running;
            changed = true;
          }
          final url = _localPanelUrl(snap);
          if (url != null &&
              !_startingBundledCore &&
              !_restartingCore &&
              !_changingCoreConnection &&
              (url != _bundledCoreUrl ||
                  !_connections.any((c) => c.url == url))) {
            final follow = _isLocalProfile(activeConnection) && _coreUrl != url;
            final next = _bundledProfiles(url);
            if (_bundledCoreUrl != url) _bundledCoreVersion = null;
            _bundledCoreUrl = url;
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
    if (probeVersion &&
        _bundledCoreUrl != null &&
        _bundledCoreRunning != false) {
      await refreshBundledCoreVersion();
    }
  }

  /// Probes `/api/system/status` of the local bundled core without disturbing
  /// the active remote core connection or auth state.
  Future<void> refreshBundledCoreVersion() async {
    if (isConnectedToBundledCore && _coreVersion != null) {
      if (_bundledCoreVersion != _coreVersion) {
        _bundledCoreVersion = _coreVersion;
        notifyListeners();
      }
      return;
    }
    if (_bundledCoreUrl == null) {
      await refreshBundledCoreStatus(probeVersion: false);
    }
    final target = _bundledCoreUrl;
    if (target == null || _bundledCoreRunning == false) return;
    try {
      final ver = await api.fetchSystemStatusAt(target);
      if (target != _bundledCoreUrl) return;
      _bundledCoreVersion = ver;
      _bundledCoreRunning = true;
      notifyListeners();
    } catch (_) {
      await refreshBundledCoreStatus(probeVersion: false);
    }
  }

  /// Restarts (or starts, if stopped/crashed) the local bundled core without
  /// killing the Flutter UI, polling until it comes back online.
  Future<({bool ok, String? error})> restartBundledCore({
    Duration timeout = const Duration(seconds: 25),
    Duration pollInterval = const Duration(milliseconds: 300),
  }) async {
    if (_restartingCore) return (ok: false, error: null);
    final wasConnectedToBundled = isConnectedToBundledCore ||
        (_bundledCoreUrl == null && hasBundledCore && _isLocalProfile(activeConnection));
    _restartingCore = true;
    _restartingTargetUrl = _bundledCoreUrl;
    _coreDisconnected = false;
    notifyListeners();

    if (wasConnectedToBundled) {
      await ws.disconnect();
    }

    var launched = false;
    try {
      launched = await BundledCoreHost.instance.restart();
    } catch (_) {
      launched = false;
    }
    if (!launched) {
      _restartingCore = false;
      _restartingTargetUrl = null;
      await refreshBundledCoreStatus();
      notifyListeners();
      return (ok: false, error: appTr('core.restart_failed'));
    }

    final deadline = DateTime.now().add(timeout);
    String? discoveredUrl;
    VersionInfo? readyVersion;

    while (DateTime.now().isBefore(deadline)) {
      final snap = await BundledCoreHost.instance.status();
      if (snap != null) {
        _hasBundledCore = snap.bundled;
        _bundledCoreRunning = snap.running;
      }
      discoveredUrl = _localPanelUrl(snap);
      if (discoveredUrl != null) {
        _restartingTargetUrl = discoveredUrl;
        try {
          readyVersion = await api.fetchSystemStatusAt(discoveredUrl);
          break;
        } catch (_) {}
      }
      await Future<void>.delayed(pollInterval);
    }

    if (readyVersion != null && discoveredUrl != null) {
      _rememberBundledCore(discoveredUrl, activate: wasConnectedToBundled);
      _bundledCoreVersion = readyVersion;
      _bundledCoreRunning = true;
      await _persistConnections();
      if (wasConnectedToBundled) {
        await _probeCore(allowAutoLogin: true);
      }
      _restartingCore = false;
      _restartingTargetUrl = null;
      notifyListeners();
      return (ok: true, error: null);
    }

    await refreshBundledCoreStatus();
    if (wasConnectedToBundled) {
      // The old port may now serve a different process.
      _authPhase = AuthGatePhase.unreachable;
      _coreDisconnected = true;
    }
    _restartingCore = false;
    _restartingTargetUrl = null;
    notifyListeners();
    return (ok: false, error: appTr('core.restart_timeout'));
  }

  /// Gracefully restarts the currently connected core (local bundled via
  /// [restartBundledCore], or remote/standalone via `POST /api/system/restart`)
  /// and waits for it to come back online.
  Future<({bool ok, String? error})> restartConnectedCore({
    Duration timeout = const Duration(seconds: 30),
    Duration initialDelay = const Duration(milliseconds: 900),
    Duration pollInterval = const Duration(milliseconds: 400),
  }) async {
    if (_restartingCore) return (ok: false, error: null);
    if (isConnectedToBundledCore) {
      return restartBundledCore(timeout: timeout, pollInterval: pollInterval);
    }

    final targetUrl = _coreUrl;
    _restartingCore = true;
    _restartingTargetUrl = targetUrl;
    _coreDisconnected = false;
    notifyListeners();

    try {
      await api.restartCore();
    } on ApiException catch (e) {
      _restartingCore = false;
      _restartingTargetUrl = null;
      notifyListeners();
      return (ok: false, error: e.message);
    } catch (e) {
      _restartingCore = false;
      _restartingTargetUrl = null;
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
        _restartingCore = false;
        _restartingTargetUrl = null;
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
    _restartingCore = false;
    _restartingTargetUrl = null;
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
        _bundledCoreVersion = ver;
        _bundledCoreRunning = true;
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
        if (isConnectedToBundledCore) {
          _bundledCoreVersion = upd.current;
        }
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> probeCore({bool allowAutoLogin = true}) => _probeCore(
    allowAutoLogin: allowAutoLogin,
    startup: _authPhase == AuthGatePhase.unreachable &&
        hasBundledCore &&
        (isConnectedToBundledCore || _isLocalProfile(activeConnection)),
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

  @override
  void dispose() {
    _authProbeRevision++;
    AppUpdater.instance.removeListener(_onAppUpdater);
    ws.dispose();
    api.dispose();
    super.dispose();
  }
}
