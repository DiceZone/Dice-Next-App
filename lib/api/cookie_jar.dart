import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Persists HTTP session cookies per origin (scheme://host:port) across restarts.
///
/// Dice-Next issues per-installation session cookie names (e.g. `dn_session_*`)
/// so storing all cookies from `Set-Cookie` headers preserves sessions without
/// hardcoding cookie names.
class PersistentCookieJar {
  PersistentCookieJar({this._prefs});

  static const _storageKey = 'dicenext_cookies_v1';

  SharedPreferences? _prefs;
  final Map<String, Map<String, _StoredCookie>> _store = {};

  Future<void> load([SharedPreferences? prefs]) async {
    _prefs = prefs ?? _prefs ?? await SharedPreferences.getInstance();
    final raw = _prefs?.getString(_storageKey);
    _store.clear();
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final now = DateTime.now().toUtc();
      for (final entry in decoded.entries) {
        final originMap = <String, _StoredCookie>{};
        final rawCookies = entry.value as Map<String, dynamic>;
        for (final c in rawCookies.entries) {
          final cookie = _StoredCookie.fromJson(c.value as Map<String, dynamic>);
          if (!cookie.isExpired(now)) {
            originMap[c.key] = cookie;
          }
        }
        if (originMap.isNotEmpty) {
          _store[entry.key] = originMap;
        }
      }
    } catch (_) {
      _store.clear();
    }
  }

  String _originKey(Uri uri) {
    final port = uri.hasPort
        ? uri.port
        : (uri.scheme == 'https' ? 443 : 80);
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}:$port';
  }

  /// Parses one or more `Set-Cookie` header values (including comma-joined
  /// headers produced by `package:http`) and saves updates.
  Future<void> saveFromResponse(Uri uri, String? setCookieHeader) async {
    if (setCookieHeader == null || setCookieHeader.trim().isEmpty) return;
    final rawList = splitSetCookieHeader(setCookieHeader);
    await saveFromHeaderList(uri, rawList);
  }

  Future<void> saveFromHeaderList(Uri uri, List<String> headers) async {
    if (headers.isEmpty) return;
    final key = _originKey(uri);
    final bucket = _store.putIfAbsent(key, () => {});
    final now = DateTime.now().toUtc();
    var changed = false;

    for (final raw in headers) {
      if (raw.trim().isEmpty) continue;
      try {
        final parsed = Cookie.fromSetCookieValue(raw);
        DateTime? expiresAt;
        if (parsed.maxAge != null) {
          if (parsed.maxAge! <= 0) {
            if (bucket.remove(parsed.name) != null) changed = true;
            continue;
          }
          expiresAt = now.add(Duration(seconds: parsed.maxAge!));
        } else if (parsed.expires != null) {
          expiresAt = parsed.expires!.toUtc();
          if (!expiresAt.isAfter(now)) {
            if (bucket.remove(parsed.name) != null) changed = true;
            continue;
          }
        }
        if (parsed.value.isEmpty) {
          if (bucket.remove(parsed.name) != null) changed = true;
          continue;
        }
        bucket[parsed.name] = _StoredCookie(
          name: parsed.name,
          value: parsed.value,
          expiresAt: expiresAt,
        );
        changed = true;
      } catch (_) {
        // Ignore malformed Set-Cookie segments.
      }
    }

    if (bucket.isEmpty) {
      _store.remove(key);
    }
    if (changed) {
      await _persist();
    }
  }

  String? cookieHeaderFor(Uri uri) {
    final key = _originKey(uri);
    final bucket = _store[key];
    if (bucket == null || bucket.isEmpty) return null;

    final now = DateTime.now().toUtc();
    final expired = <String>[];
    final pairs = <String>[];
    for (final entry in bucket.entries) {
      if (entry.value.isExpired(now)) {
        expired.add(entry.key);
      } else {
        pairs.add('${entry.value.name}=${entry.value.value}');
      }
    }
    if (expired.isNotEmpty) {
      for (final name in expired) {
        bucket.remove(name);
      }
      if (bucket.isEmpty) _store.remove(key);
      _persist();
    }
    return pairs.isEmpty ? null : pairs.join('; ');
  }

  Future<void> clearOrigin(Uri uri) async {
    if (_store.remove(_originKey(uri)) != null) {
      await _persist();
    }
  }

  Future<void> clearAll() async {
    _store.clear();
    await _persist();
  }

  Future<void> _persist() async {
    final prefs = _prefs;
    if (prefs == null) return;
    final serialized = <String, dynamic>{};
    for (final entry in _store.entries) {
      // Session cookies (expiresAt == null, issued when trust_device=false)
      // stay in memory only and must not be persisted across app restarts.
      final persistent = <String, dynamic>{
        for (final c in entry.value.entries)
          if (c.value.expiresAt != null) c.key: c.value.toJson(),
      };
      if (persistent.isNotEmpty) {
        serialized[entry.key] = persistent;
      }
    }
    await prefs.setString(_storageKey, jsonEncode(serialized));
  }

  /// Splits comma-joined `Set-Cookie` headers while preserving commas inside
  /// `Expires=Wed, 21 Oct 2026 07:28:00 GMT`.
  static List<String> splitSetCookieHeader(String header) {
    final result = <String>[];
    var start = 0;
    var inExpires = false;
    final lower = header.toLowerCase();

    for (var i = 0; i < header.length; i++) {
      if (!inExpires &&
          i + 8 <= header.length &&
          lower.startsWith('expires=', i)) {
        inExpires = true;
        i += 7;
        continue;
      }
      final ch = header[i];
      if (inExpires && ch == ';') {
        inExpires = false;
      } else if (!inExpires && ch == ',') {
        final part = header.substring(start, i).trim();
        if (part.isNotEmpty) result.add(part);
        start = i + 1;
      }
    }
    final tail = header.substring(start).trim();
    if (tail.isNotEmpty) result.add(tail);
    return result;
  }
}

class _StoredCookie {
  const _StoredCookie({
    required this.name,
    required this.value,
    this.expiresAt,
  });

  final String name;
  final String value;
  final DateTime? expiresAt;

  bool isExpired(DateTime now) {
    final exp = expiresAt;
    return exp != null && !exp.isAfter(now);
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'value': value,
        if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
      };

  factory _StoredCookie.fromJson(Map<String, dynamic> json) {
    final rawExp = json['expiresAt'] as String?;
    return _StoredCookie(
      name: json['name'] as String? ?? '',
      value: json['value'] as String? ?? '',
      expiresAt: rawExp != null ? DateTime.tryParse(rawExp)?.toUtc() : null,
    );
  }
}
