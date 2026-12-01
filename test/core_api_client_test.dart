import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/auth/admin_password.dart';

void main() {
  group('Admin password rules', () {
    test('matches WebAuth::isValidNewPassword requirements', () {
      expect(isValidAdminPassword('Abc123!@'), isTrue);
      expect(isValidAdminPassword('short1!A'.substring(0, 7)), isFalse);
      expect(isValidAdminPassword('alllowercase1!'), isFalse);
      expect(isValidAdminPassword('ALLUPPERCASE1!'), isFalse);
      expect(isValidAdminPassword('NoDigitsHere!'), isFalse);
      expect(isValidAdminPassword('NoSpecialChar1'), isFalse);
      expect(sanitizeAdminPassword('Abc 123!中文'), 'Abc123!');
    });
  });

  group('CoreApiClient against real local HttpServer', () {
    late HttpServer server;
    late CoreApiClient client;
    late PersistentCookieJar jar;
    bool hasPassword = false;
    bool authedByCookie = false;
    bool unauthorizedTriggered = false;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      hasPassword = false;
      authedByCookie = false;
      unauthorizedTriggered = false;

      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final cookie = req.headers.value(HttpHeaders.cookieHeader) ?? '';
        authedByCookie = cookie.contains('dn_session_test=valid-token');

        final path = req.uri.path;
        req.response.headers.contentType = ContentType.json;

        if (path == '/api/auth/status') {
          req.response.write(jsonEncode({
            'code': 0,
            'message': 'ok',
            'data': {
              'required': hasPassword,
              'authed': hasPassword ? authedByCookie : false,
              'need_setup': !hasPassword,
              'passwordless': false,
              'role': authedByCookie ? 'full' : 'none',
            },
          }));
        } else if (path == '/api/auth/setup' && req.method == 'POST') {
          final body = jsonDecode(await utf8.decoder.bind(req).join())
              as Map<String, dynamic>;
          hasPassword = true;
          final maxAge = body['trust_device'] == true ? 2592000 : 3600;
          req.response.headers.add(
            HttpHeaders.setCookieHeader,
            'dn_session_test=valid-token; Path=/; Max-Age=$maxAge; HttpOnly',
          );
          req.response.write(jsonEncode({
            'code': 0,
            'message': 'ok',
            'data': {'authed': true},
          }));
        } else if (path == '/api/auth/login' && req.method == 'POST') {
          final body = jsonDecode(await utf8.decoder.bind(req).join())
              as Map<String, dynamic>;
          if (body['password'] == 'legacy' && body['new_password'] == null) {
            req.response.statusCode = HttpStatus.conflict;
            req.response.write(jsonEncode({
              'code': 409,
              'message': 'must change',
              'data': {'must_change_password': true},
            }));
          } else {
            req.response.headers.add(
              HttpHeaders.setCookieHeader,
              'dn_session_test=valid-token; Path=/; Max-Age=2592000; HttpOnly',
            );
            req.response.write(jsonEncode({
              'code': 0,
              'message': 'ok',
              'data': {'authed': true},
            }));
          }
        } else if (path == '/api/test/message' && req.method == 'POST') {
          if (!authedByCookie) {
            req.response.statusCode = HttpStatus.unauthorized;
            req.response.write(jsonEncode({'code': 401, 'message': 'denied'}));
          } else {
            final body = jsonDecode(await utf8.decoder.bind(req).join())
                as Map<String, dynamic>;
            req.response.write(jsonEncode({
              'reply': '测试员 掷骰 ${body['text']}: 1D6=4',
              'markdown': false,
              'matched': true,
            }));
          }
        } else if (path == '/api/dashboard/stats') {
          req.response.write(jsonEncode({
            'code': 0,
            'message': 'ok',
            'data': {
              'uptime_seconds': 3720,
              'active_connections': 1,
              'total_adapters': 2,
              'player_count': 15,
              'group_count': 4,
              'active_logs': 1,
              'total_logs': 3,
              'total_commands': 42,
              'total_rules': 5,
              'active_sessions': 1,
              'recent_logs': [],
            },
          }));
        } else {
          req.response.statusCode = HttpStatus.notFound;
          req.response.write(jsonEncode({'code': 404, 'message': 'not found'}));
        }
        await req.response.close();
      });

      final prefs = await SharedPreferences.getInstance();
      jar = PersistentCookieJar(prefs: prefs);
      client = CoreApiClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        cookieJar: jar,
        onUnauthorized: () => unauthorizedTriggered = true,
      );
    });

    tearDown(() async {
      client.dispose();
      await server.close(force: true);
    });

    test('completes setup -> cookie persistence -> playground roll -> dashboard',
        () async {
      final initial = await client.fetchAuthStatus();
      expect(initial.needSetup, isTrue);
      expect(initial.authed, isFalse);

      // Calling protected endpoint before auth triggers onUnauthorized.
      await expectLater(
        () => client.sendPlaygroundMessage(
          text: '.r 1d6',
          platform: 'onebot_v11',
          messageType: 'group',
          nickname: '测试员',
          locale: 'zh-Hans',
        ),
        throwsA(isA<ApiException>()),
      );
      expect(unauthorizedTriggered, isTrue);

      // Setup password and capture session cookie.
      final setupRes = await client.setupPassword(
        password: 'Dice!Next2026',
        trustDevice: true,
      );
      expect(setupRes.ok, isTrue);

      final afterSetup = await client.fetchAuthStatus();
      expect(afterSetup.authed, isTrue);
      expect(afterSetup.role, 'full');

      // Playground reads top-level reply/markdown/matched.
      final roll = await client.sendPlaygroundMessage(
        text: '.r 1d6',
        platform: 'onebot_v11',
        messageType: 'group',
        nickname: '测试员',
        locale: 'zh-Hans',
      );
      expect(roll.matched, isTrue);
      expect(roll.reply, contains('1D6=4'));

      // Dashboard stats unwraps standard envelope.
      final stats = await client.fetchDashboardStats();
      expect(stats.activeConnections, 1);
      expect(stats.totalAdapters, 2);
      expect(stats.totalCommands, 42);
    });

    test('handles forced legacy password change (409)', () async {
      final step1 = await client.login(password: 'legacy', trustDevice: true);
      expect(step1.ok, isFalse);
      expect(step1.mustChangePassword, isTrue);

      final step2 = await client.login(
        password: 'legacy',
        newPassword: 'Dice!Next2026',
        trustDevice: true,
      );
      expect(step2.ok, isTrue);
    });
  });
}
