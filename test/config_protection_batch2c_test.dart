import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dice_next_app/api/api_models.dart';
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/adapters_page.dart';
import 'package:dice_next_app/pages/settings_cloud_mcp_views.dart';
import 'package:dice_next_app/pages/settings_ops_views.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/studio_drilldown.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';

AppState _makeAppState(CoreApiClient api, PersistentCookieJar jar) {
  return AppState(
    api: api,
    ws: CoreWsClient(cookieJar: jar),
    cookieJar: jar,
    enableWs: false,
  );
}

http.Response _ok(dynamic data) => http.Response(
      jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Widget _wrapPage(AppState state, Widget child) {
  return ChangeNotifierProvider<AppState>.value(
    value: state,
    child: MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [
        Locale('zh', 'CN'),
        Locale('zh', 'TW'),
        Locale('en'),
        Locale('ja'),
      ],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      theme: AppTheme.light(),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 2C-1: Auth, CookieJar, Logs & Server Config Protection', () {
    test('AuthStatus.fromJson honors explicit has_password=false (passwordless Android)', () {
      final status = AuthStatus.fromJson({
        'required': false,
        'authed': true,
        'need_setup': false,
        'setup_on_device': false,
        'has_password': false,
        'passwordless': true,
        'role': 'full',
      });
      expect(status.hasPassword, isFalse);
      expect(status.passwordless, isTrue);
    });

    test('PersistentCookieJar keeps session cookies in memory only (not persisted)', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final jar = PersistentCookieJar(prefs: prefs);
      await jar.load(prefs);
      final uri = Uri.parse('http://127.0.0.1:8080/api/auth/login');

      await jar.saveFromResponse(
        uri,
        'session_only=temp123; Path=/; HttpOnly, trusted_cookie=perm456; Path=/; Max-Age=86400',
      );

      // Both are active in-memory for the current process
      final activeHeader = jar.cookieHeaderFor(uri);
      expect(activeHeader, contains('session_only=temp123'));
      expect(activeHeader, contains('trusted_cookie=perm456'));

      // After simulated restart (reload from SharedPreferences), ONLY persistent cookie survives
      final reloaded = PersistentCookieJar(prefs: prefs);
      await reloaded.load(prefs);
      final afterRestart = reloaded.cookieHeaderFor(uri);
      expect(afterRestart, isNot(contains('session_only=temp123')));
      expect(afterRestart, contains('trusted_cookie=perm456'));
    });

    test('AppState.logout() does not immediately auto-login with saved profile password', () async {
      var loginCount = 0;
      var authed = true;
      final client = MockClient((req) async {
        if (req.url.path == '/api/auth/status') {
          return _ok({
            'required': true,
            'authed': authed,
            'need_setup': false,
            'setup_on_device': false,
            'has_password': true,
            'passwordless': false,
            'role': authed ? 'full' : 'none',
          });
        }
        if (req.url.path == '/api/auth/logout') {
          authed = false;
          return _ok({});
        }
        if (req.url.path == '/api/auth/login') {
          loginCount++;
          authed = true;
          return _ok({'role': 'full'});
        }
        return _ok({});
      });

      SharedPreferences.setMockInitialValues({
        'dicenext_core_connections': jsonEncode([
          {
            'id': 'c1',
            'name': 'Remote',
            'url': 'http://127.0.0.1:8080',
            'password': 'SavedPassword123!',
          },
        ]),
        'dicenext_active_core_id': 'c1',
        'dicenext_core_url': 'http://127.0.0.1:8080',
      });
      final prefs = await SharedPreferences.getInstance();
      final jar = PersistentCookieJar(prefs: prefs);
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:8080',
        cookieJar: jar,
        httpClient: client,
      );
      final state = _makeAppState(api, jar);
      await state.initialize(discoverLocalCore: false);
      expect(state.authPhase, AuthGatePhase.authenticated);

      await state.logout();
      expect(loginCount, 0, reason: 'logout must NOT re-trigger saved-password auto-login');
      expect(state.authPhase, AuthGatePhase.login);
    });

    test('409 must_change_password from auto-login retains old password and clears/updates saved password on success', () async {
      Map<String, dynamic>? changePayload;
      var changed = false;
      final client = MockClient((req) async {
        if (req.url.path == '/api/auth/status') {
          return _ok({
            'required': true,
            'authed': changed,
            'need_setup': false,
            'setup_on_device': false,
            'has_password': true,
            'passwordless': false,
            'role': changed ? 'full' : 'none',
          });
        }
        if (req.url.path == '/api/auth/login') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if (body['new_password'] == null) {
            return http.Response(
              jsonEncode({
                'code': 409,
                'message': 'must change password',
                'data': {'must_change_password': true},
              }),
              409,
              headers: const {'content-type': 'application/json'},
            );
          }
          changePayload = body;
          if (body['password'] != 'weak123') {
            return http.Response(
              jsonEncode({'code': 401, 'message': 'wrong old password'}),
              401,
            );
          }
          changed = true;
          return _ok({'role': 'full'});
        }
        return _ok({});
      });

      SharedPreferences.setMockInitialValues({
        'dicenext_core_connections': jsonEncode([
          {
            'id': 'c1',
            'name': 'Remote',
            'url': 'http://127.0.0.1:8080',
            'password': 'weak123',
          },
        ]),
        'dicenext_active_core_id': 'c1',
        'dicenext_core_url': 'http://127.0.0.1:8080',
      });
      final prefs = await SharedPreferences.getInstance();
      final jar = PersistentCookieJar(prefs: prefs);
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:8080',
        cookieJar: jar,
        httpClient: client,
      );
      final state = _makeAppState(api, jar);
      await state.initialize(discoverLocalCore: false);
      expect(state.authPhase, AuthGatePhase.changePassword);
      expect(state.pendingChangePasswordOldPassword, 'weak123');

      final res = await state.login(
        password: state.pendingChangePasswordOldPassword ?? '',
        trustDevice: true,
        newPassword: 'StrongNewPassword#2026',
      );
      expect(res.ok, isTrue);
      expect(changePayload?['password'], 'weak123');
      expect(changePayload?['new_password'], 'StrongNewPassword#2026');
      expect(state.activeConnection?.password, 'StrongNewPassword#2026');
    });

    test('RecentLogEntry reads top-level msg_id and fetchDashboardStats supports logs=0', () async {
      Uri? capturedUri;
      final client = MockClient((req) async {
        capturedUri = req.url;
        return _ok({
          'uptimeSeconds': 10,
          'activeConnections': 1,
          'playerCount': 2,
          'groupCount': 3,
          'activeLogs': 0,
          'totalLogs': 0,
          'totalAdapters': 1,
          'totalCommands': 10,
          'totalRules': 1,
          'activeSessions': 0,
          'recentLogs': const [],
        });
      });
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:8080',
        cookieJar: PersistentCookieJar(),
        httpClient: client,
      );
      await api.fetchDashboardStats(includeLogs: false);
      expect(capturedUri?.queryParameters['logs'], '0');

      final log = RecentLogEntry.fromJson({
        'id': '1',
        'timestamp': '2026-12-15T10:00:00Z',
        'level': 'trace',
        'module': 'router',
        'message': 'hi',
        'msg_id': 'msg-top-99',
      });
      expect(log.normalizedLevel, 'trace');
      expect(log.messageId, 'msg-top-99');
    });
  });

  group('Batch 2C-1: Notice Window Lossless Editing & Targets', () {
    testWidgets('editing multi-policy Notice Window preserves all subscriptions, events, sources & senders', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      final windows = <Map<String, dynamic>>[
        {
          'id': 'rule-1@0',
          'name': 'Ops Alerts',
          'enabled': true,
          'mixed_delivery': true,
          'channel': {
            'kind': 'chat',
            'platform': 'onebot_v11',
            'chat_id': '888888',
            'is_group': true,
            'delivery': 'selected',
            'adapter_ids': ['adp_qq_1'],
            'preferred_adapter': 'legacy_pref_1',
          },
          'subscriptions': [
            {
              'name': 'Critical Events',
              'enabled': true,
              'subscription': 'events',
              'level_mask': 3,
              'events': ['adapter_offline', 'rule_changed'],
              'source': {
                'mode': 'platforms',
                'platforms': ['onebot_v11', 'discord'],
                'adapter_ids': <String>[],
                'include_system': false,
              },
              'sender': {
                'delivery': 'selected',
                'adapter_ids': ['adp_qq_1'],
              },
            },
            {
              'name': 'Account Specific',
              'enabled': false,
              'subscription': 'levels',
              'level_mask': 8,
              'events': <String>[],
              'source': {
                'mode': 'accounts',
                'platforms': <String>[],
                'adapter_ids': ['adp_qq_2'],
                'include_system': true,
              },
              'sender': {
                'delivery': 'auto',
                'adapter_ids': <String>[],
                'preferred_adapter': 'legacy_pref_2',
              },
            },
          ],
        },
      ];
      Map<String, dynamic>? putPayload;

      final client = MockClient((req) async {
        if (req.url.path == '/api/system/notice/meta') {
          return _ok({
            'smtp_ready': true,
            'smtp_host': 'smtp.example.com',
            'accounts': [
              {'id': 'adp_qq_1', 'platform': 'onebot_v11', 'name': 'Bot One', 'login_id': '10001'},
              {'id': 'adp_qq_2', 'platform': 'onebot_v11', 'name': 'Bot Two', 'login_id': '10002'},
            ],
            'catalog': [
              {'op': 'adapter_offline', 'area': 1, 'default': true},
              {'op': 'rule_changed', 'area': 4, 'default': true},
            ],
          });
        }
        if (req.url.path == '/api/system/notice/windows' && req.method == 'GET') {
          return _ok({'items': windows, 'total': windows.length, 'page': 1, 'size': 20});
        }
        if (req.url.path.startsWith('/api/system/notice/windows/') && req.method == 'PUT') {
          putPayload = jsonDecode(req.body) as Map<String, dynamic>;
          return _ok({'saved': true});
        }
        return _ok({});
      });

      final jar = PersistentCookieJar();
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:8080',
        cookieJar: jar,
        httpClient: client,
      );
      final state = _makeAppState(api, jar);

      tester.view.physicalSize = const Size(1100, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(_wrapPage(
        state,
        const SingleChildScrollView(child: NoticeSettingsView()),
      ));
      await tester.pumpAndSettle();

      // Tap existing window to edit
      await tester.tap(find.text('Ops Alerts'));
      await tester.pumpAndSettle();

      // Change ONLY the window name and save
      final nameField = find.byType(TextField).first;
      await tester.enterText(nameField, 'Ops Alerts Renamed');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(putPayload, isNotNull);
      expect(putPayload!['name'], 'Ops Alerts Renamed');
      final ch = putPayload!['channel'] as Map<String, dynamic>;
      expect(ch['delivery'], 'selected');
      expect(ch['adapter_ids'], ['adp_qq_1']);
      expect(ch['preferred_adapter'], 'legacy_pref_1');

      final subs = (putPayload!['subscriptions'] as List).cast<Map<String, dynamic>>();
      expect(subs.length, 2, reason: 'must NOT flatten multi-subscription notice window!');
      expect(subs[0]['name'], 'Critical Events');
      expect(subs[0]['subscription'], 'events');
      expect(subs[0]['events'], ['adapter_offline', 'rule_changed']);
      expect((subs[0]['source'] as Map)['mode'], 'platforms');
      expect((subs[0]['source'] as Map)['platforms'], ['onebot_v11', 'discord']);
      expect((subs[0]['source'] as Map)['include_system'], isFalse);
      expect((subs[0]['sender'] as Map)['adapter_ids'], ['adp_qq_1']);

      expect(subs[1]['name'], 'Account Specific');
      expect(subs[1]['enabled'], isFalse);
      expect(subs[1]['level_mask'], 8);
      expect((subs[1]['source'] as Map)['mode'], 'accounts');
      expect((subs[1]['source'] as Map)['adapter_ids'], ['adp_qq_2']);
      expect((subs[1]['sender'] as Map)['preferred_adapter'], 'legacy_pref_2');
    });

    testWidgets('creating new chat Notice Window uses explicit sender delivery=selected and target search', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      Map<String, dynamic>? postPayload;
      var targetsQueried = false;

      final client = MockClient((req) async {
        if (req.url.path == '/api/system/notice/meta') {
          return _ok({
            'smtp_ready': false,
            'accounts': [
              {'id': 'adp_qq_1', 'platform': 'onebot_v11', 'name': 'Bot One', 'login_id': '10001'},
            ],
            'catalog': [
              {'op': 'adapter_offline', 'area': 1, 'default': true},
            ],
          });
        }
        if (req.url.path == '/api/system/notice/windows' && req.method == 'GET') {
          return _ok({'items': const [], 'total': 0, 'page': 1, 'size': 20});
        }
        if (req.url.path == '/api/system/notice/targets') {
          targetsQueried = true;
          return _ok({
            'items': [
              {
                'platform': 'onebot_v11',
                'chat_id': '777666',
                'name': 'Dice Squad',
                'display_name': 'Dice Squad',
                'is_group': true,
                'kind': 'chat',
              },
            ],
            'total': 1,
            'page': 1,
            'pageSize': 10,
          });
        }
        if (req.url.path == '/api/system/notice/windows' && req.method == 'POST') {
          postPayload = jsonDecode(req.body) as Map<String, dynamic>;
          return _ok({'saved': true});
        }
        return _ok({});
      });

      final jar = PersistentCookieJar();
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:8080',
        cookieJar: jar,
        httpClient: client,
      );
      final state = _makeAppState(api, jar);

      tester.view.physicalSize = const Size(1100, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(_wrapPage(
        state,
        const SingleChildScrollView(child: NoticeSettingsView()),
      ));
      await tester.pumpAndSettle();

      // Open create dialog
      await tester.tap(find.byIcon(LucideIcons.plus));
      await tester.pumpAndSettle();

      // Search & pick target via /api/system/notice/targets
      final targetSearch = find.byKey(const ValueKey('notice-target-search'));
      expect(targetSearch, findsOneWidget);
      await tester.enterText(targetSearch, 'Dice');
      await tester.tap(find.byKey(const ValueKey('notice-target-search-btn')));
      await tester.pumpAndSettle();
      expect(targetsQueried, isTrue);

      await tester.tap(find.textContaining('Dice Squad'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(postPayload, isNotNull);
      final ch = postPayload!['channel'] as Map<String, dynamic>;
      expect(ch['kind'], 'chat');
      expect(ch['chat_id'], '777666');
      expect(ch['delivery'], 'selected', reason: 'new chat notice window MUST NOT send delivery=auto');
      expect(ch['adapter_ids'], ['adp_qq_1']);
    });
  });

  group('Batch 2C-1: Adapters OneBot http/Token & Milky Token & Cloud OpenOPQ Protection', () {
    testWidgets('editing OneBot http adapter preserves http mode and does not wipe accessToken', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      Map<String, dynamic>? putPayload;
      final adaptersJson = [
        {
          'id': 'ob1',
          'name': 'Legacy HTTP OneBot',
          'type': 'onebot_v11',
          'connectionMode': 'http',
          'endpoint': 'http://127.0.0.1:5700',
          'accessToken': 'super-secret-token',
          'enabled': true,
          'status': 'connected',
        },
        {
          'id': 'mk1',
          'name': 'Milky Bot',
          'type': 'milky',
          'connectionMode': 'forward_ws',
          'endpoint': 'http://127.0.0.1:8080',
          'eventEndpoint': 'ws://127.0.0.1:8080/event',
          'accessToken': 'milky-secret',
          'enabled': true,
          'status': 'connected',
        },
      ];

      final client = MockClient((req) async {
        if (req.url.path == '/api/adapters' && req.method == 'GET') {
          return _ok(adaptersJson);
        }
        if (req.url.path.startsWith('/api/adapters/') && req.method == 'PUT') {
          putPayload = jsonDecode(req.body) as Map<String, dynamic>;
          return _ok({
            ...adaptersJson.firstWhere((a) => req.url.path.endsWith('/${a['id']}')),
            ...putPayload!,
          });
        }
        return _ok({});
      });

      final jar = PersistentCookieJar();
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:8080',
        cookieJar: jar,
        httpClient: client,
      );
      final state = _makeAppState(api, jar);

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(_wrapPage(state, const AdaptersPage()));
      await tester.pumpAndSettle();

      // Open OneBot http adapter detail -> edit -> save without changing token
      await tester.tap(find.text('Legacy HTTP OneBot'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      final saveBtn = find.text('保存');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(putPayload, isNotNull);
      expect(putPayload!['connectionMode'], 'http', reason: 'must NOT coerce http mode to forward_ws');
      expect(putPayload!['endpoint'], 'http://127.0.0.1:5700');
      expect(putPayload!.containsKey('accessToken'), isFalse,
          reason: 'leaving token blank on edit must omit accessToken, not wipe it!');

      // Now open Milky adapter -> edit -> toggle explicit clear access token -> save
      putPayload = null;
      await tester.tap(find.text('Milky Bot'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      final clearToggle = find.byKey(const ValueKey('adapter-clear-token-toggle'));
      expect(clearToggle, findsOneWidget);
      await tester.ensureVisible(clearToggle);
      await tester.tap(clearToggle);
      await tester.pump();

      final saveBtn2 = find.text('保存');
      await tester.ensureVisible(saveBtn2);
      await tester.tap(saveBtn2);
      await tester.pumpAndSettle();

      expect(putPayload, isNotNull);
      expect(putPayload!['accessToken'], '',
          reason: 'explicit clear toggle must send empty accessToken for Milky');
    });

    testWidgets('CloudSettingsView does NOT offer Clear Key for OpenOPQ adapters', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      final client = MockClient((req) async {
        if (req.url.path == '/api/adapters') {
          return _ok([
            {
              'id': 'opq1',
              'name': 'My OpenOPQ',
              'type': 'openopq',
              'connectionMode': 'reverse_ws',
              'endpoint': '',
              'qqNumber': '12345678',
              'enabled': true,
              'status': 'connected',
              'heartApiKeyConfigured': true,
            },
          ]);
        }
        if (req.url.path == '/api/system/logsite') {
          return _ok({'url': '', 'token': '', 'protocol': 'default'});
        }
        if (req.url.path == '/api/system/cloudban') {
          return _ok({'enabled': false, 'min_danger': 2, 'sync_interval': 3600});
        }
        if (req.url.path == '/api/system/heartbeat') {
          return _ok({'enabled': false});
        }
        return _ok({});
      });

      final jar = PersistentCookieJar();
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:8080',
        cookieJar: jar,
        httpClient: client,
      );
      final state = _makeAppState(api, jar);
      final drill = StudioDrillController();

      tester.view.physicalSize = const Size(1100, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(_wrapPage(
        state,
        StudioSettingsNavScope(
          isDesktop: true,
          pushPage: ({required title, required builder, trailingBuilder}) =>
              drill.push(title: title, builder: builder),
          popPage: () => drill.pop(),
          popCount: (n) {
            for (var i = 0; i < n; i++) {
              drill.pop();
            }
          },
          child: ListenableBuilder(
            listenable: drill,
            builder: (ctx, _) => drill.isNotEmpty
                ? SingleChildScrollView(child: drill.stack.last.builder(ctx))
                : const SingleChildScrollView(child: CloudSettingsView()),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('My OpenOPQ'));
      await tester.pumpAndSettle();

      // OpenOPQ must NOT show the "清除 Key" destructive button
      expect(find.text('清除密钥'), findsNothing);
      expect(find.text('清除 Key'), findsNothing);
    });
  });
}
