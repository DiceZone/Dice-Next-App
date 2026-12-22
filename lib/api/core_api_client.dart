import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../l10n/app_localizations.dart';
import 'api_models.dart';
import 'cookie_jar.dart';
import 'generated/core_wire.g.dart';

class ApiException implements Exception {
  const ApiException(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => '[$code] $message';
}

class CoreUnreachableException implements Exception {
  const CoreUnreachableException(this.message);

  final String message;

  @override
  String toString() => message;
}

class CoreApiClient {
  CoreApiClient({
    required String baseUrl,
    required this.cookieJar,
    http.Client? httpClient,
    this.onUnauthorized,
  })  : _baseUrl = normalizeBaseUrl(baseUrl),
        _client = httpClient ?? http.Client();

  final PersistentCookieJar cookieJar;
  final http.Client _client;

  /// The last requests to the core (method, path, status, duration), for the
  /// diagnostics bundle. Paths only: no query strings, bodies or cookies.
  final _requestLog = <Map<String, Object>>[];
  static const _requestLogLimit = 200;

  List<Map<String, Object>> recentRequests() => List.unmodifiable(_requestLog);

  void _logRequest(String method, Uri uri, int status, Stopwatch watch, [String? failure]) {
    if (_requestLog.length >= _requestLogLimit) _requestLog.removeAt(0);
    _requestLog.add({
      'time': DateTime.now().toIso8601String(),
      'method': method,
      'path': uri.path,
      'status': status,
      'ms': watch.elapsedMilliseconds,
      'failure': ?failure,
    });
  }
  final void Function()? onUnauthorized;

  /// Called when the core has no route for an `/api/` request: it answers
  /// those with its plain 404 page, while its own errors are JSON.
  void Function(String path)? onEndpointMissing;

  String _baseUrl;
  String get baseUrl => _baseUrl;

  void setBaseUrl(String url) {
    _baseUrl = normalizeBaseUrl(url);
  }

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return 'http://127.0.0.1:18088';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Uri resolve(String path) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$_baseUrl$normalizedPath');
  }

  /// Origin header matching this client's configured core base URL
  /// (e.g. `http://127.0.0.1:18088`), required by MCP write/self-check endpoints.
  String get origin {
    final uri = resolve('/');
    final hasNonDefaultPort = uri.hasPort &&
        !((uri.scheme == 'http' && uri.port == 80) ||
            (uri.scheme == 'https' && uri.port == 443));
    return hasNonDefaultPort
        ? '${uri.scheme}://${uri.host}:${uri.port}'
        : '${uri.scheme}://${uri.host}';
  }

  static final Random _rng = Random.secure();

  /// Required CSRF / audit headers for `/api/system/mcp*` mutation & self-check calls.
  Map<String, String> mcpHeaders({bool includeOperationId = false}) {
    final map = <String, String>{
      'X-Dice-MCP-Request': 'webui',
      'Origin': origin,
      'Content-Type': 'application/json',
    };
    if (includeOperationId) {
      final buf = StringBuffer();
      for (var i = 0; i < 32; i++) {
        buf.write(_rng.nextInt(16).toRadixString(16));
      }
      map['X-Dice-MCP-Operation-ID'] = buf.toString();
    }
    return map;
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? headers,
    bool forceJsonContentType = false,
    Duration timeout = const Duration(seconds: 12),
    bool notifyUnauthorized = true,
    bool notifyMissing = true,
    Uri? probeUri,
  }) async {
    final baseUrl = _baseUrl;
    final uri = probeUri ?? resolve(path);
    final reqHeaders = <String, String>{'Accept': 'application/json'};
    if (body != null || forceJsonContentType) {
      reqHeaders['Content-Type'] = 'application/json';
    }
    if (headers != null && headers.isNotEmpty) {
      reqHeaders.addAll(headers);
    }
    final cookieHeader = cookieJar.cookieHeaderFor(uri);
    if (cookieHeader != null) {
      reqHeaders['Cookie'] = cookieHeader;
    }

    http.Response response;
    final watch = Stopwatch()..start();
    try {
      final request = http.Request(method, uri)
        ..followRedirects = probeUri == null
        ..headers.addAll(reqHeaders);
      if (body != null) {
        request.body = jsonEncode(body);
      }
      final streamed = await _client.send(request).timeout(timeout);
      response = await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      _logRequest(method, uri, 0, watch, 'timeout');
      throw const CoreUnreachableException('Request timed out');
    } on SocketException catch (e) {
      _logRequest(method, uri, 0, watch, e.message);
      throw CoreUnreachableException(e.message);
    } on http.ClientException catch (e) {
      _logRequest(method, uri, 0, watch, e.message);
      throw CoreUnreachableException(e.message);
    }
    if (probeUri == null) _logRequest(method, uri, response.statusCode, watch);

    // A candidate check may read that origin's session without changing it.
    if (probeUri != null) return response;

    final setCookie = response.headers['set-cookie'];
    if (setCookie != null) {
      await cookieJar.saveFromResponse(uri, setCookie);
    }
    if (baseUrl != _baseUrl) return response;

    if (response.statusCode == 401 && notifyUnauthorized) {
      onUnauthorized?.call();
    }
    if (notifyMissing &&
        response.statusCode == 404 &&
        uri.path.startsWith('/api/') &&
        !(response.headers['content-type'] ?? '').contains('json')) {
      onEndpointMissing?.call(uri.path);
    }
    return response;
  }

  Map<String, dynamic> _decodeJsonObject(http.Response response) {
    if (response.body.isEmpty) return const {};
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) return decoded;
    throw ApiException(response.statusCode, 'Unexpected response payload');
  }

  dynamic _unwrapEnvelope(http.Response response) {
    final body = _decodeJsonObject(response);
    final code = (body['code'] as num?)?.toInt();
    final message = body['message'] as String? ?? response.reasonPhrase ?? 'Error';

    // A signed-in admin who is not an owner may only do some things.
    if (response.statusCode == 403 && message == 'restricted') {
      throw ApiException(403, appTr('app_native.sso.restricted'));
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(code ?? response.statusCode, message);
    }
    if (code != null && code != 0) {
      throw ApiException(code, message);
    }
    return body.containsKey('data') ? body['data'] : body;
  }

  // ── Generic REST helpers for full beta.992 feature parity ───────────

  Future<dynamic> getJson(
    String path, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final resp = await _send('GET', path, headers: headers, timeout: timeout);
    return _unwrapEnvelope(resp);
  }

  /// [getJson] for a route that older cores lack. Yields null when the core
  /// has no such route; that still raises the "update the core" notice.
  Future<dynamic> getJsonIfPresent(String path) async {
    final resp = await _send('GET', path);
    if (resp.statusCode == 404 &&
        !(resp.headers['content-type'] ?? '').contains('json')) {
      return null;
    }
    return _unwrapEnvelope(resp);
  }

  Future<dynamic> postJson(
    String path, {
    Object? body,
    Map<String, String>? headers,
    bool forceJsonContentType = false,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final resp = await _send(
      'POST',
      path,
      body: body,
      headers: headers,
      forceJsonContentType: forceJsonContentType,
      timeout: timeout,
    );
    return _unwrapEnvelope(resp);
  }

  Future<dynamic> putJson(
    String path, {
    Object? body,
    Map<String, String>? headers,
    bool forceJsonContentType = false,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final resp = await _send(
      'PUT',
      path,
      body: body,
      headers: headers,
      forceJsonContentType: forceJsonContentType,
      timeout: timeout,
    );
    return _unwrapEnvelope(resp);
  }

  Future<dynamic> patchJson(
    String path, {
    Object? body,
    Map<String, String>? headers,
    bool forceJsonContentType = false,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final resp = await _send(
      'PATCH',
      path,
      body: body,
      headers: headers,
      forceJsonContentType: forceJsonContentType,
      timeout: timeout,
    );
    return _unwrapEnvelope(resp);
  }

  Future<dynamic> deleteJson(
    String path, {
    Object? body,
    Map<String, String>? headers,
    bool forceJsonContentType = false,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final resp = await _send(
      'DELETE',
      path,
      body: body,
      headers: headers,
      forceJsonContentType: forceJsonContentType,
      timeout: timeout,
    );
    return _unwrapEnvelope(resp);
  }

  Future<Uint8List> getBytes(
    String path, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final resp = await _send(
      'GET',
      path,
      headers: {'Accept': '*/*', ...?headers},
      timeout: timeout,
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ApiException(resp.statusCode, resp.reasonPhrase ?? 'Download failed');
    }
    return resp.bodyBytes;
  }

  /// Some export endpoints accept a JSON POST and return an attachment.
  Future<Uint8List> downloadAttachment(
    String path, {
    Map<String, Object?>? postBody,
  }) async {
    final response = await _send(
      postBody == null ? 'GET' : 'POST',
      path,
      body: postBody,
      headers: const {'Accept': '*/*'},
      timeout: const Duration(seconds: 60),
    );
    final contentType = response.headers['content-type']?.toLowerCase() ?? '';
    if (contentType.contains('json')) {
      _unwrapEnvelope(response);
      throw ApiException(response.statusCode, 'Expected a file attachment');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        response.statusCode,
        response.reasonPhrase ?? 'Download failed',
      );
    }
    return response.bodyBytes;
  }

  Future<String> getText(
    String path, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final bytes = await getBytes(path, headers: headers, timeout: timeout);
    return utf8.decode(bytes, allowMalformed: true);
  }

  Future<dynamic> postBytes(
    String path,
    List<int> bytes, {
    required String contentType,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final uri = resolve(path);
    final reqHeaders = <String, String>{
      'Accept': 'application/json',
      'Content-Type': contentType,
      ...?headers,
    };
    final cookieHeader = cookieJar.cookieHeaderFor(uri);
    if (cookieHeader != null) {
      reqHeaders['Cookie'] = cookieHeader;
    }

    http.Response response;
    try {
      final request = http.Request('POST', uri)
        ..headers.addAll(reqHeaders)
        ..bodyBytes = bytes;
      final streamed = await _client.send(request).timeout(timeout);
      response = await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw const CoreUnreachableException('Request timed out');
    } on SocketException catch (e) {
      throw CoreUnreachableException(e.message);
    } on http.ClientException catch (e) {
      throw CoreUnreachableException(e.message);
    }
    final setCookie = response.headers['set-cookie'];
    if (setCookie != null) {
      await cookieJar.saveFromResponse(uri, setCookie);
    }
    if (response.statusCode == 401) {
      onUnauthorized?.call();
    }
    return _unwrapEnvelope(response);
  }

  /// POST a JSON body and return raw binary response bytes (e.g. ZIP archive export).
  Future<Uint8List> postJsonForBytes(
    String path, {
    Object? body,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final resp = await _send(
      'POST',
      path,
      body: body,
      headers: {'Accept': '*/*', ...?headers},
      forceJsonContentType: true,
      timeout: timeout,
    );
    final ct = resp.headers['content-type'] ?? '';
    if (resp.statusCode < 200 ||
        resp.statusCode >= 300 ||
        ct.contains('application/json')) {
      try {
        final decoded = _decodeJsonObject(resp);
        final code = (decoded['code'] as num?)?.toInt() ?? resp.statusCode;
        final msg = decoded['message'] as String? ?? 'Archive failed';
        throw ApiException(code, msg);
      } on ApiException {
        rethrow;
      } catch (_) {
        throw ApiException(resp.statusCode, resp.reasonPhrase ?? 'Archive failed');
      }
    }
    return resp.bodyBytes;
  }

  Future<dynamic> postMultipart(
    String path, {
    required String fieldName,
    required String filename,
    required List<int> bytes,
    Map<String, String>? fields,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final uri = resolve(path);
    final req = http.MultipartRequest('POST', uri);
    req.headers['Accept'] = 'application/json';
    if (headers != null) req.headers.addAll(headers);
    final cookieHeader = cookieJar.cookieHeaderFor(uri);
    if (cookieHeader != null) {
      req.headers['Cookie'] = cookieHeader;
    }
    if (fields != null) req.fields.addAll(fields);
    req.files.add(
      http.MultipartFile.fromBytes(fieldName, bytes, filename: filename),
    );

    http.Response response;
    try {
      final streamed = await _client.send(req).timeout(timeout);
      response = await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw const CoreUnreachableException('Request timed out');
    } on SocketException catch (e) {
      throw CoreUnreachableException(e.message);
    } on http.ClientException catch (e) {
      throw CoreUnreachableException(e.message);
    }
    final setCookie = response.headers['set-cookie'];
    if (setCookie != null) {
      await cookieJar.saveFromResponse(uri, setCookie);
    }
    if (response.statusCode == 401) {
      onUnauthorized?.call();
    }
    return _unwrapEnvelope(response);
  }

  // ── Auth (/api/auth/*) ──────────────────────────────────────────────

  Future<AuthStatus> probeCoreAddress(String url) async {
    const path = '/api/auth/status';
    final response = await _send(
      'GET',
      path,
      probeUri: Uri.parse('${normalizeBaseUrl(url)}$path'),
      timeout: const Duration(seconds: 5),
    );
    return _parseAuthStatus(response);
  }

  AuthStatus _parseAuthStatus(http.Response response) {
    final data = _unwrapEnvelope(response);
    if (data is! Map<String, dynamic> ||
        data['required'] is! bool ||
        data['authed'] is! bool) {
      throw const CoreUnreachableException('Unexpected core status response');
    }
    return AuthStatus.fromJson(data);
  }

  Future<AuthStatus> fetchAuthStatus({
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final resp = await _send(
      'GET',
      '/api/auth/status',
      timeout: timeout,
      notifyUnauthorized: false,
    );
    return _parseAuthStatus(resp);
  }

  /// Third-party sign-in works only where the provider may return to: the
  /// core's HTTPS address.
  bool get supportsSso => Uri.parse(_baseUrl).scheme == 'https';

  Uri ssoLoginUrl(String provider, int port, String challenge) =>
      resolve('/api/auth/sso/start').replace(queryParameters: {
        'provider': provider,
        'base': _baseUrl,
        'app_port': '$port',
        'app_challenge': challenge,
      });

  /// A one-time address that binds an account for the current session.
  Future<Uri> ssoBindUrl(String provider, int port, String challenge) async {
    final data = await postJson(
      '/api/auth/sso/app/bind',
      body: {
        'provider': provider,
        'base': _baseUrl,
        'app_port': '$port',
        'app_challenge': challenge,
      },
    );
    final url = Uri.parse('${(data as Map)['url']}');
    if (url.origin != Uri.parse(_baseUrl).origin) {
      throw const ApiException(502, 'Unexpected address');
    }
    return url;
  }

  Future<void> exchangeSsoCode(String code, String verifier) async {
    final resp = await _send(
      'POST',
      '/api/auth/sso/app/exchange',
      body: {'code': code, 'verifier': verifier},
      notifyUnauthorized: false,
    );
    _unwrapEnvelope(resp);
  }

  Future<LoginResult> setupPassword({
    required String password,
    required bool trustDevice,
  }) async {
    final resp = await _send(
      'POST',
      '/api/auth/setup',
      body: {'password': password, 'trust_device': trustDevice},
      notifyUnauthorized: false,
    );
    final body = _decodeJsonObject(resp);
    if (resp.statusCode >= 200 &&
        resp.statusCode < 300 &&
        (body['code'] == 0 || body['code'] == null)) {
      return const LoginResult(ok: true);
    }
    return LoginResult(
      ok: false,
      errorMessage: body['message'] as String?,
    );
  }

  Future<LoginResult> login({
    required String password,
    required bool trustDevice,
    String? newPassword,
  }) async {
    final payload = <String, dynamic>{
      'password': password,
      'trust_device': trustDevice,
      'new_password': ?newPassword,
    };
    final resp = await _send(
      'POST',
      '/api/auth/login',
      body: payload,
      notifyUnauthorized: false,
    );
    final body = _decodeJsonObject(resp);
    final data = body['data'];
    if (data is Map<String, dynamic> && data['must_change_password'] == true) {
      return const LoginResult(ok: false, mustChangePassword: true);
    }
    if (resp.statusCode == 429) {
      return LoginResult(
        ok: false,
        rateLimited: true,
        errorMessage: body['message'] as String?,
      );
    }
    if (resp.statusCode >= 200 &&
        resp.statusCode < 300 &&
        (body['code'] == 0 || body['code'] == null)) {
      return const LoginResult(ok: true);
    }
    return LoginResult(
      ok: false,
      errorMessage: body['message'] as String?,
    );
  }

  Future<void> logout() async {
    try {
      await _send('POST', '/api/auth/logout', notifyUnauthorized: false);
    } finally {
      await cookieJar.clearOrigin(resolve('/'));
    }
  }

  // ── Playground (/api/test/message) ──────────────────────────────────

  Future<PlaygroundReply> sendPlaygroundMessage({
    required String text,
    required String platform,
    required String messageType,
    required String nickname,
    required String locale,
    String userId = '10001',
    String groupId = '100001',
  }) async {
    final resp = await _send(
      'POST',
      '/api/test/message',
      body: {
        'text': text,
        'platform': platform,
        'messageType': messageType,
        'nickname': nickname,
        'locale': locale,
        'userId': userId,
        'groupId': groupId,
      },
      timeout: const Duration(seconds: 20),
    );
    if (resp.statusCode == 401) {
      throw const ApiException(401, 'Unauthorized');
    }
    final json = _decodeJsonObject(resp);
    return PlaygroundReply.fromJson(json);
  }

  // ── Dashboard & System (/api/dashboard/*, /api/system/*) ────────────

  Future<DashboardStats> fetchDashboardStats({bool includeLogs = true}) async {
    final path = includeLogs ? '/api/dashboard/stats' : '/api/dashboard/stats?logs=0';
    final resp = await _send('GET', path);
    final data = _unwrapEnvelope(resp);
    return DashboardStats.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  Future<SystemInfo> fetchSystemInfo({
    int since = 0,
    bool includeResources = false,
  }) async {
    final extra = includeResources ? 'performance=1&' : '';
    final resp = await _send('GET', '/api/system/sysinfo?${extra}since=$since');
    final data = _unwrapEnvelope(resp);
    return SystemInfo.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  Future<PerformanceSnapshotWire> fetchPerformance({int since = 0}) async =>
      (await fetchPerformanceWithHardware(since: since)).snapshot;

  Future<({PerformanceSnapshotWire snapshot, SystemInfo hardware})>
      fetchPerformanceWithHardware({int since = 0}) async {
    final response = await _send('GET', '/api/system/sysinfo?performance=1&since=$since');
    final data = _unwrapEnvelope(response);
    if (data is! Map<String, dynamic> || data['os_id'] is! String) {
      throw const FormatException('Invalid system snapshot');
    }
    return (
      snapshot: PerformanceSnapshotWire.fromJson(data),
      hardware: SystemInfo.fromJson({...data, 'history': null}),
    );
  }

  Future<Map<String, dynamic>> feedback(Map<String, dynamic> request) async {
    final response = await postJson('/api/feedback', body: request);
    if (response is! Map<String, dynamic>) throw const FormatException('feedback');
    return response;
  }

  Future<StorageUsageWire?> scanStorage() async {
    final response = await _send('GET', '/api/system/storage',
        timeout: const Duration(minutes: 1), notifyMissing: false);
    if (response.statusCode == 404) return null;
    return _storageResult(response);
  }

  Future<StorageUsageWire> cleanStorage(String scanId, List<String> categories) async {
    final response = await _send('POST', '/api/system/storage',
        body: {'scan_id': scanId, 'categories': categories},
        timeout: const Duration(minutes: 2));
    return _storageResult(response);
  }

  StorageUsageWire _storageResult(http.Response response) {
    final data = _unwrapEnvelope(response);
    if (data is! Map<String, dynamic>) throw const FormatException('Invalid storage report');
    final usage = StorageUsageWire.fromJson(data);
    if (usage.scanId == null || usage.categories == null || usage.dataBytes == null) {
      throw const FormatException('Incomplete storage report');
    }
    return usage;
  }

  Future<LogModeConfig> fetchLogMode() async {
    final resp = await _send('GET', '/api/system/log-mode');
    final data = _unwrapEnvelope(resp);
    return LogModeConfig.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  Future<LogModeConfig> updateLogMode({String? level, bool? raw}) async {
    final resp = await _send(
      'PUT',
      '/api/system/log-mode',
      body: {
        'level': ?level,
        'raw': ?raw,
      },
    );
    final data = _unwrapEnvelope(resp);
    return LogModeConfig.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  Future<void> restartCore() async {
    final resp = await _send('POST', '/api/system/restart');
    _unwrapEnvelope(resp);
  }

  Future<VersionInfo> fetchSystemStatus() async {
    final resp = await _send('GET', '/api/system/status');
    final data = _unwrapEnvelope(resp);
    return VersionInfo.fromStatus(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  /// Probes `/api/system/status` at [url] without modifying the active core's
  /// session or auth callbacks (used to inspect the local bundled core while
  /// connected to a remote core).
  Future<VersionInfo> fetchSystemStatusAt(String url) async {
    const path = '/api/system/status';
    final resp = await _send(
      'GET',
      path,
      probeUri: Uri.parse('${normalizeBaseUrl(url)}$path'),
      timeout: const Duration(seconds: 5),
      notifyUnauthorized: false,
      notifyMissing: false,
    );
    final data = _unwrapEnvelope(resp);
    return VersionInfo.fromStatus(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  Future<ServerConfig> fetchServerConfig() async {
    final resp = await _send('GET', '/api/system/server-config');
    final data = _unwrapEnvelope(resp);
    return ServerConfig.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  Future<ServerConfig> updateServerConfig({
    required String host,
    required int port,
    bool? allowExternal,
  }) async {
    final resp = await _send(
      'PUT',
      '/api/system/server-config',
      body: {
        'host': host,
        'port': port,
        'allow_external': ?allowExternal,
      },
    );
    final data = _unwrapEnvelope(resp);
    return ServerConfig.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  /// Allows or stops external WebUI access immediately via
  /// `/api/system/external-webui` without changing the listen host or
  /// interrupting bot webhooks/MCP. Falls back to changing `host` on older
  /// cores that do not expose `/api/system/external-webui`.
  Future<ServerConfig> setExternalWebui(
    bool allowExternal, {
    required int port,
  }) async {
    final resp = await _send(
      'PUT',
      '/api/system/external-webui',
      body: {'allow_external': allowExternal},
      notifyMissing: false,
    );
    if (resp.statusCode == 404) {
      return updateServerConfig(
        host: allowExternal ? '0.0.0.0' : '127.0.0.1',
        port: port,
      );
    }
    final data = _unwrapEnvelope(resp);
    return ServerConfig.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  Future<bool> updatePanelPassword(String password) async {
    final resp = await _send(
      'PUT',
      '/api/system/webui-auth',
      body: {'password': password},
    );
    final data = _unwrapEnvelope(resp);
    if (data is Map<String, dynamic>) {
      return data['enabled'] == true;
    }
    return password.isNotEmpty;
  }

  Future<NetworkInfo> fetchNetworkInfo({bool refresh = false}) async {
    final resp = refresh
        ? await _send('POST', '/api/system/network-info/refresh',
            timeout: const Duration(seconds: 8))
        : await _send('GET', '/api/system/network-info',
            timeout: const Duration(seconds: 8));
    final data = _unwrapEnvelope(resp);
    return NetworkInfo.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  // ── Adapters (/api/adapters) ────────────────────────────────────────

  Future<List<BotAdapter>> fetchAdapters() async {
    final resp = await _send('GET', '/api/adapters');
    final data = _unwrapEnvelope(resp);
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(BotAdapter.fromJson)
          .toList();
    }
    return const [];
  }

  Future<BotAdapter> createAdapter(Map<String, dynamic> payload) async {
    final resp = await _send('POST', '/api/adapters', body: payload);
    final data = _unwrapEnvelope(resp);
    return BotAdapter.fromJson(data as Map<String, dynamic>);
  }

  Future<BotAdapter> updateAdapter(
    String id,
    Map<String, dynamic> payload,
  ) async {
    final resp = await _send('PUT', '/api/adapters/$id', body: payload);
    final data = _unwrapEnvelope(resp);
    return BotAdapter.fromJson(data as Map<String, dynamic>);
  }

  Future<BotAdapter> setAdapterEnabled(String id, bool enabled) async {
    final resp = await _send(
      'PATCH',
      '/api/adapters/$id',
      body: {'enabled': enabled},
    );
    final data = _unwrapEnvelope(resp);
    return BotAdapter.fromJson(data as Map<String, dynamic>);
  }

  Future<void> deleteAdapter(String id) async {
    final resp = await _send('DELETE', '/api/adapters/$id');
    _unwrapEnvelope(resp);
  }

  Future<void> reconnectAdapter(String id) async {
    final resp = await _send('POST', '/api/adapters/$id/reconnect');
    _unwrapEnvelope(resp);
  }

  Future<AdapterTestResult> testAdapter(String id) async {
    final resp = await _send('POST', '/api/adapters/$id/test');
    final data = _unwrapEnvelope(resp);
    return AdapterTestResult.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  // ── Updates (/api/system/update*) ───────────────────────────────────

  Future<UpdateStatus> fetchUpdateStatus() async {
    final resp = await _send('GET', '/api/system/update');
    final data = _unwrapEnvelope(resp);
    return UpdateStatus.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  /// Saves automatic update settings; [values] holds only the changed keys.
  Future<UpdateStatus> saveUpdateSettings(Map<String, Object> values) async {
    final resp = await _send('PUT', '/api/system/update', body: values);
    final data = _unwrapEnvelope(resp);
    return UpdateStatus.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  /// [action] is check, download, install or cancel. The paths are spelled
  /// out so the API contract test can see each one.
  Future<UpdateStatus> runUpdateAction(String action) async {
    final path = switch (action) {
      'check' => '/api/system/update/check',
      'download' => '/api/system/update/download',
      'install' => '/api/system/update/install',
      'cancel' => '/api/system/update/cancel',
      _ => throw ArgumentError.value(action, 'action'),
    };
    final resp = await _send(
      'POST',
      path,
      timeout: const Duration(seconds: 20),
    );
    final data = _unwrapEnvelope(resp);
    return UpdateStatus.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  Future<UpdateStatus> deletePendingUpdate() async {
    final resp = await _send('DELETE', '/api/system/update/pending');
    final data = _unwrapEnvelope(resp);
    return UpdateStatus.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  void dispose() {
    _client.close();
  }
}
