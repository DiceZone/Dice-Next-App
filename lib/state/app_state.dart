import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_compat.dart';
import '../api/api_models.dart';
import '../api/cookie_jar.dart';
import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../platform/android_bridge.dart';
import '../platform/core_discovery.dart';
import '../platform/desktop_shell.dart';
import '../theme/personalization.dart';
import '../update/app_updater.dart';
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
  static const _prefThemeMode = 'dicenext_theme_mode';
  static const _prefLanguageCode = 'dicenext_language_code';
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

  bool _updateAvailable = false;
  bool _appUpdateAvailable = false;

  /// A newer core or a newer App is available.
  bool get updateAvailable => _updateAvailable || _appUpdateAvailable;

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

  bool _wsConnected = false;
  bool get wsConnected => _wsConnected;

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

  String _languageCode = 'zh-Hans';
  String get languageCode => _languageCode;
  Locale get locale => languageFromCode(_languageCode).locale;

  PersonalizationConfig _personalization = const PersonalizationConfig();
  PersonalizationConfig get personalization => _personalization;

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

    if (discoverLocalCore && AndroidBridge.isAndroid) {
      _adoptLocalCore(
        await AndroidBridge.waitForPanelUrl(),
        id: 'android-local',
        name: appTr('app_native.ui.app_state.s001'),
      );
    } else if (discoverLocalCore && CoreDiscovery.isDesktopPlatform) {
      _adoptLocalCore(
        CoreDiscovery.unixBundledCoreUrl ??
            await DesktopShell.instance.waitForBundledCoreUrl(),
        id: 'desktop-local',
        name: appTr('app_native.desktop.local_core'),
      );
    }
    await _persistConnections();
    api.setBaseUrl(_coreUrl);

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
    }

    _initialized = true;
    notifyListeners();

    if (autoProbe) {
      await probeCore();
    }
  }

  void handleWsConnectionChanged(bool connected) {
    _wsConnected = connected;
    if (connected) {
      _coreDisconnected = false;
    }
    notifyListeners();
  }

  void handleUnauthorized() {
    if (_authPhase == AuthGatePhase.authenticated) {
      ws.disconnect();
      _wsConnected = false;
      _authPhase = AuthGatePhase.login;
      notifyListeners();
    }
  }

  void markCoreDisconnected() {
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

  Future<CoreConnectionProfile> addConnection({
    required String name,
    required String url,
    String password = '',
    bool activate = false,
  }) async {
    final normalized = CoreApiClient.normalizeBaseUrl(url);
    final label =
        name.trim().isNotEmpty ? name.trim() : _defaultNameForUrl(normalized);
    final prof = CoreConnectionProfile(
      id: 'conn-${DateTime.now().microsecondsSinceEpoch}',
      name: label,
      url: normalized,
      password: password,
    );
    _connections = [..._connections, prof];
    if (activate) {
      _activeConnectionId = prof.id;
      _coreUrl = normalized;
      api.setBaseUrl(normalized);
    }
    await _persistConnections();
    notifyListeners();
    if (activate) {
      await ws.disconnect();
      _wsConnected = false;
      await probeCore();
    }
    return prof;
  }

  Future<void> updateConnection(
    String id, {
    required String name,
    required String url,
    String? password,
  }) async {
    final normalized = CoreApiClient.normalizeBaseUrl(url);
    final label =
        name.trim().isNotEmpty ? name.trim() : _defaultNameForUrl(normalized);
    bool urlChangedOnActive = false;
    _connections = [
      for (final c in _connections)
        if (c.id == id)
          () {
            if (id == _activeConnectionId && c.url != normalized) {
              urlChangedOnActive = true;
            }
            return c.copyWith(
              name: label,
              url: normalized,
              password: password ?? c.password,
            );
          }()
        else
          c,
    ];
    if (urlChangedOnActive) {
      _coreUrl = normalized;
      api.setBaseUrl(normalized);
    }
    await _persistConnections();
    notifyListeners();
    if (urlChangedOnActive) {
      await ws.disconnect();
      _wsConnected = false;
      await probeCore();
    }
  }

  Future<void> deleteConnection(String id) async {
    if (_connections.length <= 1) return;
    final wasActive = id == _activeConnectionId;
    _connections = _connections.where((c) => c.id != id).toList();
    if (wasActive) {
      final fallback = _connections.first;
      _activeConnectionId = fallback.id;
      _coreUrl = fallback.url;
      api.setBaseUrl(fallback.url);
    }
    await _persistConnections();
    notifyListeners();
    if (wasActive) {
      await ws.disconnect();
      _wsConnected = false;
      await probeCore();
    }
  }

  Future<void> selectConnection(String id, {bool reconnect = true}) async {
    CoreConnectionProfile? target;
    for (final c in _connections) {
      if (c.id == id) {
        target = c;
        break;
      }
    }
    if (target == null) return;
    _activeConnectionId = target.id;
    _coreUrl = target.url;
    api.setBaseUrl(target.url);
    await _persistConnections();
    notifyListeners();
    if (reconnect) {
      await ws.disconnect();
      _wsConnected = false;
      await probeCore();
    }
  }

  /// Makes the core started with the App the active connection.
  void _adoptLocalCore(String? discovered, {required String id, required String name}) {
    if (discovered == null || !CoreDiscovery.isValidCoreUrl(discovered)) return;
    final norm = CoreApiClient.normalizeBaseUrl(discovered);
    _coreUrl = norm;
    final existing = _connections.where((c) => c.url == norm).toList();
    if (existing.isNotEmpty) {
      _activeConnectionId = existing.first.id;
    } else {
      final localProf = CoreConnectionProfile(id: id, name: name, url: norm);
      _connections = [localProf, ..._connections.where((c) => c.id != id)];
      _activeConnectionId = localProf.id;
    }
  }

  Future<void> setCoreUrl(String url, {bool reconnect = true}) async {
    final normalized = CoreApiClient.normalizeBaseUrl(url);
    // Reuse matching profile if already saved; otherwise update active or append
    final existing = _connections.where((c) => c.url == normalized).toList();
    if (existing.isNotEmpty) {
      _activeConnectionId = existing.first.id;
    } else if (_connections.isEmpty) {
      final prof = CoreConnectionProfile(
        id: 'default',
        name: _defaultNameForUrl(normalized),
        url: normalized,
      );
      _connections = [prof];
      _activeConnectionId = prof.id;
    } else {
      _connections = [
        for (final c in _connections)
          if (c.id == _activeConnectionId)
            c.copyWith(url: normalized)
          else
            c,
      ];
    }
    _coreUrl = normalized;
    api.setBaseUrl(normalized);
    await _persistConnections();
    notifyListeners();
    if (reconnect) {
      await ws.disconnect();
      _wsConnected = false;
      await probeCore();
    }
  }

  Future<void> refreshCoreMeta() async {
    try {
      final ver = await api.fetchSystemStatus();
      _coreVersion = ver;
      _coreApiLevel = ver.apiLevel;
      _minClientApiLevel = ver.minClientApiLevel;
      notifyListeners();
    } catch (_) {}
    try {
      final upd = await api.fetchUpdateStatus();
      _updateAvailable = upd.updateAvailable;
      if (upd.current.version.isNotEmpty) {
        _coreVersion = upd.current;
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> probeCore({bool allowAutoLogin = true}) async {
    _missingEndpoint = false;
    _compatDismissed = false;
    _authPhase = AuthGatePhase.loading;
    _connectionError = null;
    notifyListeners();

    try {
      final status = await api.fetchAuthStatus();
      _authStatus = status;
      _coreDisconnected = false;
      if (status.passwordless) {
        _authPhase = AuthGatePhase.authenticated;
        unawaited(refreshCoreMeta());
        if (enableWs) {
          ws.connect(_coreUrl);
        }
      } else if (status.setupOnDevice) {
        _authPhase = AuthGatePhase.waitDevice;
      } else if (status.needSetup) {
        _authPhase = AuthGatePhase.setup;
      } else if (status.required && !status.authed) {
        final savedPw = activeConnection?.password ?? '';
        if (allowAutoLogin && savedPw.isNotEmpty) {
          final res = await api.login(password: savedPw, trustDevice: true);
          if (res.mustChangePassword) {
            _authPhase = AuthGatePhase.changePassword;
          } else if (res.ok) {
            await probeCore(allowAutoLogin: false);
            return;
          } else {
            _authPhase = AuthGatePhase.login;
          }
        } else {
          _authPhase = AuthGatePhase.login;
        }
      } else {
        _authPhase = AuthGatePhase.authenticated;
        unawaited(refreshCoreMeta());
        if (enableWs) {
          ws.connect(_coreUrl);
        }
      }
    } on CoreUnreachableException catch (e) {
      _connectionError = e.message;
      _coreDisconnected = true;
      _authPhase = AuthGatePhase.unreachable;
    } catch (e) {
      _connectionError = e.toString();
      _coreDisconnected = true;
      _authPhase = AuthGatePhase.unreachable;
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
      await probeCore();
    }
    return result;
  }

  Future<LoginResult> login({
    required String password,
    required bool trustDevice,
    String? newPassword,
  }) async {
    final result = await api.login(
      password: password,
      trustDevice: trustDevice,
      newPassword: newPassword,
    );
    if (result.mustChangePassword) {
      _authPhase = AuthGatePhase.changePassword;
      notifyListeners();
    } else if (result.ok) {
      await probeCore();
    }
    return result;
  }

  Future<void> logout() async {
    await ws.disconnect();
    _wsConnected = false;
    try {
      await api.logout();
    } catch (_) {}
    await probeCore();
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

  Future<void> toggleTheme(Brightness currentBrightness) async {
    await cycleThemeMode(currentBrightness);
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

  Future<void> resetPersonalization() async {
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
    ws.dispose();
    api.dispose();
    super.dispose();
  }
}
