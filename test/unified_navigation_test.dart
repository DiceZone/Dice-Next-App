import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/layout/app_nav_catalog.dart';
import 'package:dice_next_app/layout/app_shell.dart';
import 'package:dice_next_app/main.dart';
import 'package:dice_next_app/pages/extensions_hub_page.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';

http.Response _ok(dynamic data) => http.Response(
      jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

MockClient _navMockClient() {
  return MockClient((req) async {
    final p = req.url.path;
    if (p == '/api/auth/status') {
      return _ok({
        'required': false,
        'authed': true,
        'need_setup': false,
        'setup_on_device': false,
        'has_password': false,
        'passwordless': true,
        'role': 'full',
      });
    }
    if (p == '/api/system/status') {
      return _ok({
        'status': 'ok',
        'version': '3.0.0',
        'prerelease': false,
        'buildNumber': '1000',
        'api_level': 1,
        'min_client_api_level': 1,
        'uptime': 60,
      });
    }
    if (p == '/api/dashboard/stats') {
      return _ok({
        'uptimeSeconds': 60,
        'activeConnections': 0,
        'playerCount': 0,
        'groupCount': 0,
        'activeLogs': 0,
        'totalLogs': 0,
        'totalAdapters': 0,
        'totalCommands': 0,
        'totalRules': 0,
        'activeSessions': 0,
        'recentLogs': const [],
      });
    }
    if (p == '/api/system/ai') {
      return _ok({
        'enabled': true,
        'providers': const [],
        'models': const [],
        'usages': const {},
        'params': const {},
      });
    }
    if (p == '/api/knowledge/status') return _ok({'indexed': 0});
    if (p == '/api/knowledge/settings') return _ok({'enabled': false});
    if (p == '/api/knowledge/entries') return _ok(const []);
    if (p == '/api/system/ai/memory') return _ok({'items': const []});
    if (p == '/api/replies' || p == '/api/causal/rules' || p == '/api/counters') {
      return _ok(const []);
    }
    if (p == '/api/broadcast') return _ok({'active': false, 'content': ''});
    if (p == '/api/system/events') return _ok({'values': const {}});
    if (p == '/api/plugins/js' ||
        p == '/api/mod/lua' ||
        p == '/api/rules' ||
        p == '/api/rulepacks' ||
        p == '/api/decks' ||
        p == '/api/groups' ||
        p == '/api/players' ||
        p == '/api/adapters') {
      return _ok(const []);
    }
    return _ok({});
  });
}

Future<AppState> _bootAppState() async {
  SharedPreferences.setMockInitialValues({});
  final jar = PersistentCookieJar();
  final api = CoreApiClient(
    baseUrl: 'http://127.0.0.1:18088',
    cookieJar: jar,
    httpClient: _navMockClient(),
  );
  final state = AppState(
    cookieJar: jar,
    api: api,
    ws: CoreWsClient(cookieJar: jar),
    enableWs: false,
  );
  await state.initialize(autoProbe: true, discoverLocalCore: false);
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 3: Unified Navigation Catalog & Shortcut Preservation', () {
    test('shortcutDestinations preserves exact legacy indices and includes granular sub-routes', () {
      final keys = StudioShellScope.shortcutDestinations.keys.toList();
      // Exact legacy ordering preserved so existing saved shortcut colors never shift:
      expect(keys.take(17).toList(), [
        '/chat',
        '/runtime-logs',
        '/extensions',
        '/adapters',
        '/statistics',
        '/modules',
        '/rules',
        '/decks',
        '/replies',
        '/commands',
        '/help',
        '/ai',
        '/groups',
        '/players',
        '/logs',
        '/files',
        '/permissions',
      ]);
      // Granular deep links also present in catalog:
      expect(keys, contains('/ai?section=knowledge'));
      expect(keys, contains('/replies?section=causal'));
      expect(keys, contains('/replies?section=qq_menu'));
      expect(keys, contains('/data'));
    });

    test('matchesNavLocation & navGroupIdForLocation resolve query sections and /qq-official accurately', () {
      expect(matchesNavLocation('/ai?section=models', '/ai', '/ai'), isTrue);
      expect(matchesNavLocation('/ai?section=knowledge', '/ai', '/ai'), isFalse);
      expect(
        matchesNavLocation('/ai?section=knowledge', '/ai?section=knowledge', '/ai'),
        isTrue,
      );
      expect(
        matchesNavLocation('/replies?section=qq_menu', '/qq-official', '/qq-official'),
        isTrue,
      );
      expect(navGroupIdForLocation('/ai?section=memory', '/ai'), 'ai');
      expect(navGroupIdForLocation('/replies?section=causal', '/replies'), 'replies');
      expect(navGroupIdForLocation('/modules', '/modules'), 'extensions');
      expect(navGroupIdForLocation('/groups', '/groups'), 'data');
    });
  });

  group('Phase 3: Narrow Screen (<860dp) — Modules-only Drawer & Settings-style Grouped Lists', () {
    testWidgets('390x844 narrow layout: drawer lists modules only, Data opens grouped list, Extensions uses grouped rows', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = await _bootAppState();
      addTearDown(state.dispose);

      await tester.pumpWidget(DiceNextApp(appState: state));
      await tester.pumpAndSettle();

      // Tap bottom bar "扩展" -> Settings-style grouped rows (StudioGroupedRow), no big cards
      await tester.tap(find.text('扩展').last);
      await tester.pumpAndSettle();
      expect(find.byType(ExtensionsHubPage), findsOneWidget);
      expect(find.byType(StudioGroupedRow), findsNWidgets(3));
      expect(find.text('插件'), findsOneWidget);
      expect(find.text('规则'), findsOneWidget);
      expect(find.text('牌堆'), findsOneWidget);

      // Open narrow Drawer via right swipe from left half: lists modules ONLY (no sub-items inside drawer!)
      await tester.dragFrom(const Offset(80, 320), const Offset(230, 0));
      await tester.pumpAndSettle();
      final drawer = find.byType(Drawer);
      expect(drawer, findsOneWidget);
      expect(find.descendant(of: drawer, matching: find.text('数据管理')), findsOneWidget);
      expect(find.descendant(of: drawer, matching: find.text('群组管理')), findsNothing);
      expect(find.descendant(of: drawer, matching: find.text('知识库')), findsNothing);

      // Tapping 数据管理 enters DataHubPage grouped list -> tapping 群组管理 enters GroupsPage
      await tester.tap(find.descendant(of: drawer, matching: find.text('数据管理')));
      await tester.pumpAndSettle();
      expect(find.byType(DataHubPage), findsOneWidget);
      expect(find.text('群组管理'), findsOneWidget);
      expect(find.text('权限设置'), findsOneWidget);

      // Back returns to Drawer
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
    });

    testWidgets('320x568 compact narrow + 130% text scale + dark mode renders with zero overflow', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = await _bootAppState();
      await state.setThemeMode(ThemeMode.dark);
      addTearDown(state.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(1.3),
          ),
          child: DiceNextApp(appState: state),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('扩展').last);
      await tester.pumpAndSettle();
      expect(find.byType(ExtensionsHubPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Phase 3: Wide Screen (>=860dp) — 4 Collapsible Groups, Zero Inner Duplicate Rail, Collapsed Popover & Resize Preservation', () {
    testWidgets('1280x900 wide layout: expands all 4 groups, opens AI Knowledge with NO duplicate inner rail, and collapsed icon opens group menu', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = await _bootAppState();
      addTearDown(state.dispose);

      await tester.pumpWidget(DiceNextApp(appState: state));
      await tester.pumpAndSettle();

      // Expand 人工智能 in main sidebar -> click 知识库
      await tester.tap(find.text('人工智能').first);
      await tester.pumpAndSettle();
      expect(find.text('知识库'), findsOneWidget);
      await tester.tap(find.text('知识库').first);
      await tester.pumpAndSettle();

      // ZERO duplicate inner category column (each AI child title appears ONLY ONCE in the main sidebar!)
      expect(find.text('NPC 角色'), findsOneWidget);
      expect(find.text('记忆管理'), findsOneWidget);
      expect(find.text('润色与翻译'), findsOneWidget);

      // Expand 高级回复 -> click 因果规则 (ZERO duplicate inner rail)
      await tester.tap(find.text('高级回复').first);
      await tester.pumpAndSettle();
      expect(find.text('因果规则'), findsOneWidget);
      await tester.tap(find.text('因果规则').first);
      await tester.pumpAndSettle();
      expect(find.text('QQ 官方菜单'), findsOneWidget);

      // Collapse sidebar -> collapsed group icon opens popover menu with all children
      await tester.tap(find.byIcon(LucideIcons.panelLeftClose));
      await tester.pumpAndSettle();
      final aiCollapsedIcon = find.byKey(const ValueKey('collapsed-group-ai'));
      expect(aiCollapsedIcon, findsOneWidget);
      await tester.tap(aiCollapsedIcon);
      await tester.pumpAndSettle();
      expect(find.text('模型与路由'), findsOneWidget);
      expect(find.text('知识库'), findsOneWidget);

      // Pick 知识库 from collapsed popover -> navigates cleanly
      await tester.tap(find.text('知识库'));
      await tester.pumpAndSettle();

      // Resize across 860dp boundary (860 -> 859) keeps 知识库 open instead of jumping back to index!
      tester.view.physicalSize = const Size(860, 820);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('collapsed-group-ai')), findsOneWidget);

      tester.view.physicalSize = const Size(859, 820);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('collapsed-group-ai')), findsNothing);
      // Still showing 知识库 detail bar, not bounced to the grouped index!
      expect(find.text('知识库'), findsOneWidget);
    });
  });
}
