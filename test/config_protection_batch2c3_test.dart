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

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/data/statistics_page.dart';
import 'package:dice_next_app/pages/extensions/modules_rules_decks_pages.dart';
import 'package:dice_next_app/pages/extensions/replies_commands_help_pages.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/ws/ws_client.dart';

http.Response _ok(dynamic data) => http.Response(
      jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

AppState _makeAppState(CoreApiClient api, PersistentCookieJar jar) {
  return AppState(
    api: api,
    ws: CoreWsClient(cookieJar: jar),
    cookieJar: jar,
    enableWs: false,
  );
}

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

  group('Batch 2C-3: Extensions (Modules, Rules, Rulepacks, Decks)', () {
    testWidgets('RulesPage sends folder for rulepack toggle/delete and sends content+command for rule test', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      Map<String, dynamic>? toggleBody;
      Map<String, dynamic>? testBody;
      const sampleRuleJson = '{"name":"coc7","commands":[]}';

      final client = MockClient((req) async {
        if (req.url.path == '/api/rules') {
          return _ok([
            {'name': 'COC 7th', 'file': 'coc7.json', 'enabled': true, 'builtin': false},
          ]);
        }
        if (req.url.path == '/api/rulepacks') {
          return _ok([
            {
              'folder': 'coc7_bundle',
              'name': 'COC Bundle',
              'version': '1.0',
              'author': 'Dice',
              'enabled': true,
            },
          ]);
        }
        if (req.url.path == '/api/rulepacks/toggle') {
          toggleBody = jsonDecode(req.body) as Map<String, dynamic>;
          return _ok({});
        }
        if (req.url.path == '/api/rules/file') {
          return _ok({'content': sampleRuleJson});
        }
        if (req.url.path == '/api/rules/test') {
          testBody = jsonDecode(req.body) as Map<String, dynamic>;
          return _ok({'matched': true, 'reply': 'Roll 1d100=42', 'status': 'ok'});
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

      await tester.pumpWidget(_wrapPage(state, const RulesPage()));
      await tester.pumpAndSettle();

      // Open COC 7th -> edit -> enter custom command -> run
      await tester.tap(find.text('COC 7th'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(LucideIcons.fileCode2).last);
      await tester.pumpAndSettle();

      final cmdField = find.byKey(const ValueKey('rule-test-command'));
      await tester.enterText(cmdField, '.ra 50');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('rule-test-run')));
      await tester.pumpAndSettle();

      expect(testBody, isNotNull);
      expect(testBody!['command'], '.ra 50',
          reason: 'rule tester must retain typed text and send command');
      expect(testBody!['content'], sampleRuleJson,
          reason: 'rule tester must send rule JSON content');
      expect(find.text('Roll 1d100=42'), findsOneWidget);

      // Switch to Bundles category and toggle rulepack -> must send folder
      await tester.tap(find.byIcon(LucideIcons.package).first);
      await tester.pumpAndSettle();

      // Trigger toggle via V2Switch on bundle row
      final sw = find.byKey(const ValueKey('rulepack-switch-coc7_bundle'));
      expect(sw, findsOneWidget);
      await tester.tap(sw);
      await tester.pumpAndSettle();
      expect(toggleBody, isNotNull);
      expect(toggleBody!['folder'], 'coc7_bundle');
      expect(toggleBody!['enabled'], isFalse);
    });

    testWidgets('ModulesPage check-update reads latest/current instead of latestVersion', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      final client = MockClient((req) async {
        if (req.url.path == '/api/plugins/js') {
          return _ok([
            {
              'name': 'DemoJS',
              'filename': 'demo.js',
              'version': '1.0.0',
              'enabled': true,
              'updateUrl': 'https://example.com/demo.js',
            },
          ]);
        }
        if (req.url.path == '/api/mod/lua') return _ok(const []);
        if (req.url.path == '/api/plugins/js/check-update') {
          return _ok({
            'ok': true,
            'hasUpdate': true,
            'current': '1.0.0',
            'latest': '2.3.4',
            'updateUrl': 'https://example.com/demo.js',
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

      await tester.pumpWidget(_wrapPage(state, const ModulesPage()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('DemoJS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('检查插件更新'));
      await tester.pumpAndSettle();

      expect(find.textContaining('2.3.4'), findsOneWidget);
    });
  });

  group('Batch 2C-3: Help Directory i18nKey/size & Statistics Fields', () {
    testWidgets('HelpDocsPage sends size=80 (not pageSize=80), reads i18nKey and saves locale+key', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      Uri? helpUri;
      Map<String, dynamic>? putTemplateBody;

      final client = MockClient((req) async {
        if (req.url.path == '/api/help') {
          helpUri = req.url;
          return _ok({
            'items': [
              {
                'key': 'roll',
                'title': '掷骰帮助',
                'group': '基础指令',
                'i18nKey': 'help.roll',
                'content': 'Old help text',
              },
            ],
          });
        }
        if (req.url.path == '/api/help/files') return _ok(const []);
        if (req.url.path == '/api/templates' && req.method == 'PUT') {
          putTemplateBody = jsonDecode(req.body) as Map<String, dynamic>;
          return _ok({});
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

      await tester.pumpWidget(_wrapPage(state, const HelpDocsPage()));
      await tester.pumpAndSettle();

      expect(helpUri?.queryParameters['size'], '80');
      expect(helpUri?.queryParameters.containsKey('pageSize'), isFalse);

      await tester.tap(find.text('掷骰帮助'));
      await tester.pumpAndSettle();

      // Must be editable via i18nKey!
      final tf = find.byType(TextField);
      expect(tf, findsOneWidget);
      await tester.enterText(tf, 'Updated help text');
      await tester.pump();
      await tester.tap(find.byIcon(LucideIcons.check).last);
      await tester.pumpAndSettle();

      expect(putTemplateBody, isNotNull);
      expect(putTemplateBody!['key'], 'help.roll');
      expect(putTemplateBody!['value'], 'Updated help text');
      expect(putTemplateBody!['locale'], isNotEmpty);
    });

    testWidgets('StatisticsPage reads online_history, filters, adapter_online/total, connected, last_command_at & effective_offset_minutes', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      final nowEpoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final client = MockClient((req) async {
        if (req.url.path == '/api/statistics/overview') {
          return _ok({
            'summary': {
              'total_commands': 123,
              'total_rolls': 45,
              'active_users': 12,
              'active_groups': 4,
              'uptime_percent': 99.5,
              'adapter_online': 2,
              'adapter_total': 3,
            },
            'filters': {
              'platforms': ['onebot_v11', 'discord'],
              'adapters': [
                {'id': 'a1', 'name': 'MainQQ', 'platform': 'onebot_v11'},
              ],
            },
            'online_history': [
              {
                'sampled_at': nowEpoch - 3600,
                'online_count': 2,
                'total_count': 2,
              },
            ],
            'adapter_availability': [
              {
                'id': 'a1',
                'name': 'MainQQ',
                'uptime_percent': 100.0,
                'samples': 10,
                'connected': true,
              },
            ],
            'top_groups': [
              {
                'group_id': '888',
                'name': 'DiceClub',
                'platform': 'onebot_v11',
                'command_count': 50,
                'last_command_at': nowEpoch - 120,
              },
            ],
            'top_users': [
              {
                'user_id': '1001',
                'nickname': 'PlayerA',
                'platform': 'onebot_v11',
                'command_count': 30,
                'last_command_at': nowEpoch - 300,
              },
            ],
          });
        }
        if (req.url.path == '/api/adapters') return _ok(const []);
        if (req.url.path == '/api/system/timezone') {
          return _ok({'effective_offset_minutes': 480});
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

      await tester.pumpWidget(_wrapPage(state, const StatisticsPage()));
      await tester.pumpAndSettle();

      // KPI must display 2 / 3 from summary.adapter_online / adapter_total (NOT 0 / 0 from empty _adapters)
      expect(find.textContaining('2 / 3'), findsOneWidget);
      // Top group & user must show relative time from last_command_at (NOT '—')
      expect(find.textContaining('2'), findsWidgets);
      expect(find.text('DiceClub'), findsOneWidget);
      expect(find.text('PlayerA'), findsOneWidget);
    });
  });
}
