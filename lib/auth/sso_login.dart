import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';

/// Why a third-party sign-in did not finish, as a key of [message].
class SsoException implements Exception {
  const SsoException(this.reason);
  final String reason;

  static const _shared = {
    'state', 'denied', 'provider', 'token', 'userinfo', //
    'qq', 'forbidden', 'unbound', 'save',
  };
  static const _own = {'unregistered', 'browser', 'timeout'};

  String get message => _own.contains(reason)
      ? appTr('app_native.sso.error_$reason')
      : appTr('sso.error_${_shared.contains(reason) ? reason : 'provider'}');

  @override
  String toString() => message;
}

typedef SsoStart = Future<Uri> Function(int port, String challenge);

/// One authorization in the system browser. The browser hands its result to a
/// loopback address of this device (RFC 8252); a sign-in code is worthless
/// without [verifier], which never leaves the App before the exchange.
class SsoAttempt {
  SsoAttempt({
    Future<bool> Function(Uri url)? launch,
    this.timeout = const Duration(minutes: 10),
  }) : _launch = launch ?? _openBrowser;

  final Future<bool> Function(Uri url) _launch;
  final Duration timeout;
  final String verifier = _randomToken();
  late final String challenge =
      _base64Url(sha256.convert(ascii.encode(verifier)).bytes);
  final _result = Completer<Map<String, String>?>();

  static String _base64Url(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static String _randomToken() {
    final random = Random.secure();
    return _base64Url([for (var i = 0; i < 48; i++) random.nextInt(256)]);
  }

  static bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  /// Phones stop the App while another one is in front, and with it the address
  /// the browser returns to. A browser tab inside the App avoids that.
  static Future<bool> _openBrowser(Uri url) async {
    if (_isMobile) {
      try {
        if (await launchUrl(url, mode: LaunchMode.inAppBrowserView)) return true;
      } catch (_) {}
    }
    return launchUrl(url, mode: LaunchMode.externalApplication);
  }

  void cancel() {
    if (!_result.isCompleted) _result.complete(null);
  }

  /// What the core returned: `code` after a sign-in, `sso` after a binding.
  /// Null when cancelled.
  Future<Map<String, String>?> run(SsoStart start) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      server.listen(_answer);
      final url = await start(server.port, challenge);
      if (_result.isCompleted) return null;
      var opened = false;
      try {
        opened = await _launch(url);
      } catch (_) {}
      if (!opened) throw const SsoException('browser');
      final params = await _result.future.timeout(
        timeout,
        onTimeout: () => throw const SsoException('timeout'),
      );
      final error = params?['sso_error'];
      if (error != null) throw SsoException(error);
      return params;
    } finally {
      await server.close();
      if (_isMobile) unawaited(closeInAppWebView().catchError((_) {}));
    }
  }

  Future<void> _answer(HttpRequest request) async {
    final params = request.uri.queryParameters;
    final response = request.response;
    // Anything on this device can reach the port; only the browser that was
    // sent out knows the challenge.
    if (request.method != 'GET' ||
        request.uri.path != '/sso' ||
        params['state'] != challenge ||
        _result.isCompleted) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final error = params['sso_error'];
    final title = appTr(
      error == null
          ? 'app_native.sso.browser_done'
          : 'app_native.sso.browser_failed',
    );
    response.headers
      ..contentType = ContentType.html
      ..set('Cache-Control', 'no-store')
      ..set('Referrer-Policy', 'no-referrer')
      ..set(
        'Content-Security-Policy',
        "default-src 'none'; style-src 'unsafe-inline'",
      );
    const escape = HtmlEscape();
    response.write(
      '<!doctype html><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '<meta name="color-scheme" content="light dark">'
      '<title>Dice!Next</title>'
      '<style>body{font:16px/1.6 system-ui,sans-serif;display:grid;'
      'place-content:center;min-height:90vh;margin:0;padding:0 24px;'
      'text-align:center}h1{font-size:20px;margin:0 0 8px}p{margin:0;'
      'opacity:.7}</style>'
      '<h1>${escape.convert(title)}</h1>'
      '<p>${escape.convert(error == null ? appTr('app_native.sso.browser_return') : SsoException(error).message)}</p>',
    );
    try {
      await response.close();
    } finally {
      if (!_result.isCompleted) _result.complete(params);
    }
  }
}
