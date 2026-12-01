import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'api_models.dart';
import 'cookie_jar.dart';

/// Live SSE + JSON polling log stream aligned with
/// `Dice-Next-WebUI/src/lib/dashboard-log-feed.ts` (`/api/dashboard/logs`).
class DashboardLogFeed {
  DashboardLogFeed({
    required this.baseUrl,
    required this.cookieJar,
    required this.onRows,
    List<RecentLogEntry> initial = const [],
  }) : _rows = List<RecentLogEntry>.from(initial) {
    if (_rows.isNotEmpty) {
      _cursor = _rows.last.id;
    }
  }

  final String baseUrl;
  final PersistentCookieJar cookieJar;
  final void Function(List<RecentLogEntry> rows) onRows;

  List<RecentLogEntry> _rows;
  String _cursor = '';
  bool _stopped = false;
  bool _streaming = false;
  HttpClient? _sseClient;
  Timer? _pollTimer;
  Timer? _retryTimer;

  void start() {
    _stopped = false;
    unawaited(_fetchBatch());
    unawaited(_connectSse());
  }

  Uri _buildUri(String after) {
    final normalized = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final query = after.isNotEmpty
        ? '?after=${Uri.encodeQueryComponent(after)}'
        : '';
    return Uri.parse('$normalized/api/dashboard/logs$query');
  }

  void _acceptBatch(Map<String, dynamic> batch, String requestedAfter) {
    final rawEntries = batch['entries'];
    final reset = batch['reset'] == true;
    if (rawEntries is! List) return;
    final parsed = rawEntries
        .whereType<Map<String, dynamic>>()
        .map(RecentLogEntry.fromJson)
        .toList();
    if (parsed.isEmpty) return;

    final last = parsed.last;
    if (_rows.any((r) => r.id == last.id)) return;

    var entries = parsed;
    var shouldReset = reset;
    if (_cursor != requestedAfter && _cursor.isNotEmpty) {
      final overlap = entries.indexWhere((e) => e.id == _cursor);
      if (overlap < 0) return;
      entries = entries.sublist(overlap + 1);
      shouldReset = false;
    }
    if (entries.isEmpty) return;

    final known = _rows.map((r) => r.id).toSet();
    final merged = shouldReset
        ? entries
        : [..._rows, ...entries.where((e) => !known.contains(e.id))];
    _rows = merged.length > 500
        ? merged.sublist(merged.length - 500)
        : merged;
    _cursor = _rows.last.id;
    onRows(List.unmodifiable(_rows));
  }

  Future<void> _fetchBatch() async {
    if (_stopped || _streaming) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final after = _cursor;
      final uri = _buildUri(after);
      final req = await client.getUrl(uri);
      req.headers.set('Accept', 'application/json');
      final cookie = cookieJar.cookieHeaderFor(uri);
      if (cookie != null) req.headers.set('Cookie', cookie);
      final resp = await req.close().timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final body = await utf8.decoder.bind(resp).join();
        final decoded = jsonDecode(body);
        if (!_stopped && !_streaming && decoded is Map<String, dynamic>) {
          final data = decoded['data'];
          if (data is Map<String, dynamic>) {
            _acceptBatch(data, after);
          }
        }
      }
    } catch (_) {
      // Quiet fallback; next poll or SSE probe retries.
    } finally {
      client.close(force: true);
      if (!_stopped && !_streaming) {
        _pollTimer?.cancel();
        _pollTimer = Timer(const Duration(seconds: 4), _fetchBatch);
      }
    }
  }

  Future<void> _connectSse() async {
    if (_stopped) return;
    _sseClient?.close(force: true);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    _sseClient = client;
    var rotate = false;
    try {
      var after = _cursor;
      final uri = _buildUri(after);
      final req = await client.getUrl(uri);
      req.headers.set('Accept', 'text/event-stream');
      final cookie = cookieJar.cookieHeaderFor(uri);
      if (cookie != null) req.headers.set('Cookie', cookie);
      final resp = await req.close().timeout(const Duration(seconds: 6));
      final ct = resp.headers.contentType?.mimeType ?? '';
      if (resp.statusCode != 200 || ct != 'text/event-stream') {
        throw const HttpException('SSE unavailable');
      }

      var buffer = '';
      await for (final chunk in utf8.decoder.bind(resp)) {
        if (_stopped) break;
        buffer = (buffer + chunk).replaceAll('\r\n', '\n');
        int sep;
        while ((sep = buffer.indexOf('\n\n')) != -1) {
          final frame = buffer.substring(0, sep);
          buffer = buffer.substring(sep + 2);
          if (frame.startsWith('event: rotate')) {
            rotate = true;
            return;
          }
          if (frame.startsWith('data: ')) {
            final decoded = jsonDecode(frame.substring(6));
            if (decoded is Map<String, dynamic>) {
              _acceptBatch(decoded, after);
              after = _cursor;
            }
          }
          _streaming = true;
          _pollTimer?.cancel();
        }
      }
    } catch (_) {
      // Fall back to polling quietly.
    } finally {
      _streaming = false;
      client.close(force: true);
      if (!_stopped) {
        _pollTimer?.cancel();
        unawaited(_fetchBatch());
        _retryTimer?.cancel();
        _retryTimer = Timer(
          Duration(milliseconds: rotate ? 300 : 5000),
          _connectSse,
        );
      }
    }
  }

  void dispose() {
    _stopped = true;
    _streaming = false;
    _pollTimer?.cancel();
    _retryTimer?.cancel();
    _sseClient?.close(force: true);
    _sseClient = null;
  }
}
