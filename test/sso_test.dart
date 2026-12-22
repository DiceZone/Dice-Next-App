// Third-party sign-in: the browser returns to a loopback address, and only a
// result carrying this attempt's challenge counts.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/auth/sso_login.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<String> _get(int port, String target) async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
  socket.write('GET $target HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n');
  return utf8.decodeStream(socket);
}

void main() {
  test('accepts only the answer to its own request', () async {
    late int port;
    late String challenge;
    final replies = <String>[];
    final attempt = SsoAttempt(
      launch: (url) async {
        expect(url.host, 'panel.example.com');
        () async {
          replies
            ..add(await _get(port, '/sso?state=other&code=evil'))
            ..add(await _get(port, '/favicon.ico'))
            ..add(await _get(port, '/sso?state=$challenge&code=good'));
        }();
        return true;
      },
    );
    final result = await attempt.run((p, c) async {
      port = p;
      challenge = c;
      return Uri.parse('https://panel.example.com/start');
    });
    expect(result!['code'], 'good');
    expect(
      challenge,
      base64Url
          .encode(sha256.convert(ascii.encode(attempt.verifier)).bytes)
          .replaceAll('=', ''),
    );
    expect(attempt.verifier.length, greaterThanOrEqualTo(43));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(replies[0], startsWith('HTTP/1.1 404'));
    expect(replies[1], startsWith('HTTP/1.1 404'));
    expect(replies[2], startsWith('HTTP/1.1 200'));
    // The address is gone once the attempt is over.
    await expectLater(
      Socket.connect(InternetAddress.loopbackIPv4, port),
      throwsA(isA<SocketException>()),
    );
  });

  test('reports refusal, a missing browser, a timeout and cancelling', () async {
    late int port;
    late String challenge;
    Future<Uri> start(int p, String c) async {
      port = p;
      challenge = c;
      return Uri.parse('https://panel.example.com/start');
    }

    Matcher fails(String reason) => throwsA(
          isA<SsoException>().having((e) => e.reason, 'reason', reason),
        );
    await expectLater(
      SsoAttempt(launch: (_) async {
        _get(port, '/sso?state=$challenge&sso_error=unregistered');
        return true;
      }).run(start),
      fails('unregistered'),
    );
    await expectLater(
      SsoAttempt(launch: (_) async => false).run(start),
      fails('browser'),
    );
    await expectLater(
      SsoAttempt(
        launch: (_) async => true,
        timeout: const Duration(milliseconds: 50),
      ).run(start),
      fails('timeout'),
    );
    late final SsoAttempt cancelled;
    cancelled = SsoAttempt(launch: (_) async {
      cancelled.cancel();
      return true;
    });
    expect(await cancelled.run(start), isNull);
  });

  test('requests name the core address with its path and keep the session',
      () async {
    SharedPreferences.setMockInitialValues({});
    final jar = PersistentCookieJar();
    final bodies = <String, Map<String, dynamic>>{};
    final api = CoreApiClient(
      baseUrl: 'https://panel.example.com/shia/',
      cookieJar: jar,
      httpClient: MockClient((req) async {
        bodies[req.url.path] = jsonDecode(req.body) as Map<String, dynamic>;
        final bind = req.url.path.endsWith('/bind');
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              if (bind) 'url': 'https://evil.example/api/auth/sso/start?ticket=t',
            },
          }),
          200,
          headers: {
            if (!bind) 'set-cookie': 'dn_session_x=tok; Path=/; Max-Age=86400',
          },
        );
      }),
    );
    expect(api.supportsSso, isTrue);
    final url = api.ssoLoginUrl('bdc', 5000, 'c');
    expect(url.path, '/shia/api/auth/sso/start');
    expect(url.queryParameters, {
      'provider': 'bdc',
      'base': 'https://panel.example.com/shia',
      'app_port': '5000',
      'app_challenge': 'c',
    });
    await api.exchangeSsoCode('code', 'verifier');
    expect(bodies['/shia/api/auth/sso/app/exchange'],
        {'code': 'code', 'verifier': 'verifier'});
    expect(jar.cookieHeaderFor(url), contains('dn_session_x=tok'));
    // A binding address elsewhere is never opened.
    await expectLater(
      api.ssoBindUrl('github', 5000, 'c'),
      throwsA(isA<ApiException>()),
    );
  });
}
