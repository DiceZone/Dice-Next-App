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
import 'package:dice_next_app/widgets/studio_drilldown.dart';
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
      expect(appRepliesGroup.children, hasLength(2));
      for (final section in ['replies', 'causal', 'counters', 'poke', 'broadcast', 'tester',
          'qq_menu', 'qq_panel', 'qq_card', 'qq_materials']) {
        final matches = appRepliesGroup.children.where((item) => matchesNavLocation(
          item.path, '/replies?section=$section', '/replies',
        ));
        expect(matches.single.path, section.startsWith('qq_')
            ? '/replies?section=qq_menu' : '/replies?section=replies');
      }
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

      // 控制 lists every first-level page outside the bottom bar, in menu order
      await tester.tap(find.text('控制').last);
      await tester.pumpAndSettle();
      expect(find.byType(ControlHubPage), findsOneWidget);
      const moduleLabels = ['平台连接', '数据统计', '高级回复', '指令列表', '帮助文档', '扩展管理', '数据管理', '人工智能', '系统设置'];
      expect(
        tester.widgetList<StudioGroupedRow>(find.byType(StudioGroupedRow)).map((r) => r.title),
        moduleLabels,
      );

      // Tapping one opens its page and Back returns here
      for (final (label, inside) in [('平台连接', null), ('数据管理', '群组管理'), ('人工智能', '模型与路由'), ('系统设置', '核心连接')]) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.byType(ControlHubPage), findsNothing, reason: label);
        if (inside != null) expect(find.text(inside), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(ControlHubPage), findsOneWidget, reason: label);
        expect(find.byType(Drawer), findsNothing);
      }

      // 扩展管理 -> Settings-style grouped rows (StudioGroupedRow), no big cards
      await tester.tap(find.text('扩展管理'));
      await tester.pumpAndSettle();
      expect(find.byType(ExtensionsHubPage), findsOneWidget);
      expect(find.byType(StudioGroupedRow), findsNWidgets(3));
      expect(find.text('插件'), findsOneWidget);
      expect(find.text('规则'), findsOneWidget);
      expect(find.text('牌堆'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Open narrow Drawer via right swipe from left half: lists modules ONLY (no sub-items inside drawer!)
      await tester.dragFrom(const Offset(80, 320), const Offset(230, 0));
      await tester.pumpAndSettle();
      final drawer = find.byType(Drawer);
      expect(drawer, findsOneWidget);
      for (final label in moduleLabels) {
        expect(find.descendant(of: drawer, matching: find.text(label)), findsOneWidget);
      }
      // The footer uses touch-sized controls and larger version text
      for (final tip in ['语言', '切换主题']) {
        final button = find.descendant(of: drawer, matching: find.byTooltip(tip));
        expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(44), reason: tip);
      }
      expect(
        tester.widget<Text>(find.descendant(of: drawer, matching: find.textContaining('3.0.0')).last).style!.fontSize,
        14,
      );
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

      await tester.tap(find.descendant(of: drawer, matching: find.text('高级回复')));
      await tester.pumpAndSettle();
      expect(find.text('因果规则'), findsOneWidget);
      expect(find.text('全局自定义菜单'), findsOneWidget);
      expect(find.text('消息与图文卡片'), findsOneWidget);
      expect(find.text('回复规则'), findsNothing);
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

      await tester.tap(find.text('控制').last);
      await tester.pumpAndSettle();
      expect(find.byType(ControlHubPage), findsOneWidget);
      await tester.dragFrom(const Offset(60, 280), const Offset(210, 0));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Phase 3: Wide Screen (>=860dp) — Desktop groups, category navigation, collapsed popover & resize', () {
    testWidgets('1280x900 wide layout: one open group, AI Knowledge without a duplicate rail and collapsed menus', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = await _bootAppState();
      addTearDown(state.dispose);

      await tester.pumpWidget(DiceNextApp(appState: state));
      await tester.pumpAndSettle();

      // Wide rail: no 控制; modules follow the primary items in menu order
      expect(find.text('控制'), findsNothing);
      final railY = [
        for (final label in ['运行概览', '聊天', '程序日志', '平台连接', '数据统计', '高级回复', '指令列表', '帮助文档', '扩展管理', '数据管理', '人工智能', '系统设置'])
          tester.getTopLeft(find.text(label).first).dy,
      ];
      expect(railY, orderedEquals([...railY]..sort()));

      // Expand 人工智能 in main sidebar -> click 知识库
      await tester.tap(find.text('人工智能').first);
      await tester.pumpAndSettle();
      expect(find.text('知识库'), findsOneWidget);
      await tester.tap(find.text('知识库').first);
      await tester.pumpAndSettle();

      expect(find.text('知识条目'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('settings-category-retrieval')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('desk-cat:retrieval')), findsOneWidget);

      // ZERO duplicate inner category column (each AI child title appears ONLY ONCE in the main sidebar!)
      expect(find.text('NPC 扮演'), findsOneWidget);
      expect(find.text('记忆管理'), findsOneWidget);
      expect(find.text('润色与翻译'), findsOneWidget);

      // Only the two parents live in the sidebar, including its collapsed mode.
      await tester.tap(find.text('高级回复').first);
      await tester.pumpAndSettle();
      expect(find.text('记忆管理'), findsNothing);
      expect(find.text('卡片与按钮'), findsOneWidget);
      await tester.tap(find.text('高级回复').first);
      await tester.pumpAndSettle();
      expect(find.text('卡片与按钮'), findsNothing);
      await tester.tap(find.text('高级回复').first);
      await tester.pumpAndSettle();
      expect(find.text('自定义回复'), findsOneWidget);
      expect(find.text('卡片与按钮'), findsOneWidget);
      expect(find.text('因果规则'), findsNothing);
      expect(find.text('全局自定义菜单'), findsNothing);
      await tester.tap(find.text('自定义回复'));
      await tester.pumpAndSettle();
      StudioSettingsPageShell page() => tester.widget<StudioSettingsPageShell>(
        find.byType(StudioSettingsPageShell),
      );
      expect(page().hideDesktopSidebar, isFalse);
      expect(page().pageTitle, '自定义回复');
      expect(page().categories.map((c) => c.id), [
        'replies', 'causal', 'counters', 'poke', 'broadcast', 'tester',
      ]);
      expect(find.byType(StudioSegmentedControl<String>), findsNothing);
      expect(find.byKey(const ValueKey('desktop-nav-back')), findsNothing);
      expect(find.byKey(const ValueKey('desktop-nav-forward')), findsNothing);
      expect(find.text('因果规则'), findsOneWidget);
      expect(tester.getCenter(find.text('因果规则')).dy,
          lessThan(tester.getCenter(find.text('匹配测试')).dy));
      await tester.tap(find.text('因果规则'));
      await tester.pumpAndSettle();
      expect(page().activeCategoryId, 'causal');
      expect(find.text('新建规则'), findsWidgets);
      expect(find.text('匹配测试'), findsOneWidget);
      expect(find.text('全局自定义菜单'), findsNothing);
      await tester.tap(find.text('卡片与按钮'));
      await tester.pumpAndSettle();
      expect(find.text('因果规则'), findsNothing);
      expect(page().hideDesktopSidebar, isFalse);
      expect(page().pageTitle, '卡片与按钮');
      expect(page().categories.map((c) => c.id), ['qq_menu', 'qq_panel', 'qq_card', 'qq_materials']);
      expect(find.byType(StudioSegmentedControl<String>), findsNothing);
      await tester.tap(find.text('消息与图文卡片').first);
      await tester.pumpAndSettle();
      expect(page().activeCategoryId, 'qq_card');
      expect(find.text('指令面板'), findsWidgets);
      expect(find.text('消息与图文卡片'), findsNWidgets(2));

      // Resizing across the desktop breakpoint keeps the selected QQ detail.
      tester.view.physicalSize = const Size(860, 820);
      await tester.pumpAndSettle();
      expect(page().activeCategoryId, 'qq_card');
      expect(find.text('指令面板'), findsOneWidget);
      tester.view.physicalSize = const Size(859, 820);
      await tester.pumpAndSettle();
      expect(page().activeCategoryId, 'qq_card');
      expect(find.text('指令面板'), findsNothing);
      expect(find.text('消息与图文卡片'), findsOneWidget);
      tester.view.physicalSize = const Size(1280, 900);
      await tester.pumpAndSettle();
      expect(page().activeCategoryId, 'qq_card');

      // Collapse sidebar -> collapsed group icon opens popover menu with all children
      await tester.tap(find.byIcon(LucideIcons.panelLeftClose));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('collapsed-group-replies')));
      await tester.pumpAndSettle();
      expect(find.text('自定义回复'), findsOneWidget);
      // The QQ page title is also visible behind the popover.
      expect(find.text('卡片与按钮'), findsNWidgets(2));
      expect(find.text('因果规则'), findsNothing);
      await tester.tap(find.text('自定义回复'));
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
      expect(find.text('知识条目'), findsWidgets);
    });
  });
}
