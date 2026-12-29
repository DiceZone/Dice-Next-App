import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../l10n/app_localizations.dart';

/// The status probe and password forms can both receive a proxy's response.
/// Only display a short message, never the whole response or a redirect URL.
class AuthResponse {
  AuthResponse(http.Response response)
    : status = response.statusCode,
      _isPlainText =
          response.headers['content-type']?.toLowerCase().startsWith(
            'text/plain',
          ) ??
          false,
      _text = utf8.decode(response.bodyBytes, allowMalformed: true).trimLeft();

  final int status;
  final String _text;
  final bool _isPlainText;
  late final Map<String, dynamic>? _body = _decode();

  Map<String, dynamic>? _decode() {
    if (!_text.startsWith('{')) return null;
    try {
      return jsonDecode(_text) as Map<String, dynamic>;
    } on FormatException {
      return null;
    }
  }

  Object? get data =>
      _body?.containsKey('data') == true ? _body!['data'] : _body;
  Object? get _code => _body?['code'];
  bool get ok =>
      status >= 200 &&
      status < 300 &&
      _body != null &&
      (_code == null || _code == 0);
  bool get signedIn {
    final payload = data;
    if (!ok) return false;
    if (payload is Map && payload.containsKey('authed')) {
      return payload['authed'] == true;
    }
    // Older cores only send the success code.
    return _code == 0;
  }

  bool get rateLimited => status == 429 || _code == 429;

  // A proxy can also send a 401, and the core uses 401 for missing setup.
  bool get wrongPassword {
    if (status != 401 && _code != 401) return false;
    final message = _body?['message'];
    return message is String &&
        const {
          '密码错误',
          '密碼錯誤',
          'wrong',
          'wrong password',
          'incorrect password',
          'invalid password',
        }.contains(message.trim().toLowerCase());
  }

  static final _heading = RegExp(
    r'<(title|h1)\b[^>]*>([^<>]{1,180})</\1\s*>',
    caseSensitive: false,
  );
  static final _sensitive = RegExp(
    r'https?://|[?&]\w+=|bearer\s|cookie|authorization|(?:password|token|secret|api[_-]?key|密码|密碼)\s*["\x27]?\s*[:=：]|[A-Za-z0-9_/-]{40,}',
    caseSensitive: false,
  );

  String? _detail(Iterable<String> secrets) {
    final message = _body?['message'] ?? _body?['error'];
    String? raw;
    if (message is String) {
      raw = message;
    } else if (_text.startsWith('<')) {
      final head = _text.length > 8192 ? _text.substring(0, 8192) : _text;
      raw = _heading.firstMatch(head)?.group(2);
    } else if (status >= 400 &&
        _isPlainText &&
        !_text.startsWith('{') &&
        !_text.startsWith('[') &&
        !_text.trim().contains('\n')) {
      raw = _text.trim();
    }
    if (raw == null ||
        raw.length > 180 ||
        raw.contains('<') ||
        _sensitive.hasMatch(raw)) {
      return null;
    }
    for (final secret in secrets) {
      if (secret.isNotEmpty && raw.contains(secret)) return null;
    }
    final text = raw
        .replaceAll(RegExp(r'[\x00-\x20\x7f\u202a-\u202e\u2066-\u2069]+'), ' ')
        .trim();
    if (text.isEmpty || text.toLowerCase() == 'ok') return null;
    return text;
  }

  String failure({Iterable<String> secrets = const []}) {
    final key = switch (status) {
      >= 300 && < 400 => 'core.err_redirect',
      401 || 403 => 'core.err_access',
      404 => 'core.err_missing',
      408 || 504 => 'core.err_timeout',
      _ when rateLimited => 'auth.rate_limited',
      502 => 'core.err_gateway',
      503 => 'core.err_unavailable',
      >= 500 => 'core.err_server',
      _ when _text.startsWith('<') => 'core.err_webpage',
      _ when status >= 400 || (_code != null && _code != 0) =>
        'core.err_request',
      _ => 'core.err_invalid',
    };
    final reason = appTr(key);
    final detail = _detail(secrets);
    final code = _code;
    final label = code is int && code != 0 && code != status
        ? 'HTTP $status / $code'
        : 'HTTP $status';
    final summary = '$reason [$label]';
    return detail == null || detail == reason ? summary : '$summary $detail';
  }
}

String describeCoreNetworkError(Object error) {
  final text = error.toString().toLowerCase();
  if (text.contains('connection refused') ||
      text.contains('errno = 61') ||
      text.contains('errno = 111') ||
      text.contains('10061')) {
    return appTr('core.err_refused');
  }
  if (text.contains('failed host lookup') ||
      text.contains('nodename nor servname') ||
      text.contains('name or service not known') ||
      text.contains('no such host')) {
    return appTr('core.err_dns');
  }
  if (text.contains('timed out') || text.contains('timeout')) {
    return appTr('core.err_timeout');
  }
  if (error is TlsException ||
      text.contains('handshake') ||
      text.contains('certificate')) {
    return appTr('core.err_tls');
  }
  return appTr('core.err_network');
}
