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
import 'package:dice_next_app/main.dart';
import 'package:dice_next_app/pages/data/game_logs_page.dart';
import 'package:dice_next_app/pages/data/groups_players_pages.dart';
import 'package:dice_next_app/pages/data/permissions_stats_pages.dart';
import 'package:dice_next_app/pages/extensions/ai_sections.dart';
import 'package:dice_next_app/pages/data/qq_material_library.dart';
import 'package:dice_next_app/pages/extensions_hub_page.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/studio_drilldown.dart';
import 'package:dice_next_app/widgets/studio_form_sheet.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';

http.Response _ok(dynamic data) => http.Response(
      jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Widget _wrapPage(AppState state, Widget child) {
  return ChangeNotifierProvider<AppState>.value(
    value: state,
    child: MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      locale: state.locale,
      supportedLocales: [for (final lang in supportedAppLanguages) lang.locale],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: child),
    ),
  );
}

MockClient _dataMockClient({
  List<Map<String, dynamic>>? onlineHistory,
  bool Function()? failWhitelistOnly,
  bool whitelistOnlyValue = true,
  List<String>? deletedBanIds,
  List<Map<String, dynamic>>? addedBans,
}) {
  return MockClient((req) async {
    final p = req.url.path;
    if (p == '/api/statistics/overview') {
      return _ok({
        'summary': {'total_commands': 42, 'total_rolls': 21},
        'daily_usage': [
          {'date': '2026-12-16', 'commands': 42, 'rolls': 21},
        ],
        'online_history': onlineHistory ?? [],
      });
    }
    if (p == '/api/system/timezone') {
      return _ok({'offset_minutes': null, 'effective_offset_minutes': 480});
    }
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
        'activeConnections': 1,
        'playerCount': 2,
        'groupCount': 2,
        'activeLogs': 1,
        'totalLogs': 1,
        'totalAdapters': 1,
        'totalCommands': 0,
        'totalRules': 0,
        'activeSessions': 1,
        'recentLogs': const [],
      });
    }
    if (p == '/api/adapters') {
      return _ok([
        {
          'id': 'qq-bot-1',
          'name': '官机一号',
          'type': 'qq_official',
          'connected': true,
          'enabled': true,
        },
      ]);
    }
    if (p == '/api/adapters/qq-bot-1/qq-official-actions') {
      return _ok({
        'platform_data': {
          'total': 1,
          'images': [
            {
              'image_id': 'img-01',
              'file_name': 'banner.png',
              'source': 'manual',
              'url': 'https://example.test/banner.png',
            },
          ],
        },
      });
    }
    if (p == '/api/groups') {
      return _ok([
        {
          'platform': 'qq_official',
          'groupId': 'QQG-100',
          'adapterId': 'qq-bot-1',
          'name': '官机测试群',
          'enabled': true,
          'left': false,
          'accounts': [
            {
              'platform': 'qq_official',
              'adapterId': 'qq-bot-1',
              'connected': true,
              'left': false,
            },
          ],
        },
        {
          'platform': 'onebot_v11',
          'groupId': 'OBG-200',
          'name': '历史归档群',
          'enabled': false,
          'left': true,
        },
      ]);
    }
    if (p == '/api/players') {
      return _ok([
        {
          'platform': 'onebot_v11',
          'userId': '10001',
          'nickname': '调查员甲',
          'cmdCount': 18,
          'favor': 10,
          'trustLevel': 2,
          'bindings': [
            {'adapterType': 'qq_official', 'adapterAccount': '102030', 'endpointId': 'OPENID-A'},
          ],
        },
        {
          'platform': 'onebot_v11',
          'userId': '10002',
          'nickname': '调查员乙',
          'cmdCount': 5,
          'favor': 3,
          'trustLevel': 1,
        },
      ]);
    }
    if (p == '/api/players/onebot_v11/10001/detail') {
      return _ok({
        'platform': 'onebot_v11',
        'userId': '10001',
        'nickname': '调查员甲',
        'trustLevel': 2,
        'favor': 10,
        'groups': [
          {'id': '777001', 'name': '希亚的跑团群'},
        ],
        'cards': [
          {
            'name': '探员卡',
            'attrs': {'STR': 60, 'SAN': 55},
          },
        ],
        'settings': const [],
      });
    }
    if (p == '/api/friends') {
      return _ok({
        'lists': {
          'onebot_v11': ['10002'],
        },
        'deletePlatforms': ['onebot_v11'],
      });
    }
    if (p == '/api/masters') {
      return _ok({
        'items': [
          {
            'platform': 'onebot_v11',
            'adapter_id': '',
            'id': '90001',
            'nickname': 'AlphaMaster',
          },
          {
            'platform': 'onebot_v11',
            'adapter_id': '',
            'id': '90002',
            'nickname': 'BetaMaster',
          },
        ],
      });
    }
    if (p == '/api/logs') {
      return _ok({
        'items': [
          {
            'id': 42,
            'name': '深海调查',
            'groupId': '987654',
            'groupName': '调查员群',
            'gmId': '10086',
            'count': 17,
            'storageBytes': 2048,
            'status': 0,
            'createdAt': '2026-12-01 18:00:00',
            'lastAt': '2026-12-01 21:00:00',
          },
        ],
        'total': 1,
        'page': 1,
        'size': 20,
      });
    }
    if (p == '/api/game-sessions') {
      return _ok({
        'items': [
          {
            'code': 'SESS-1',
            'name': '跨群主线',
            'groups': ['987654'],
            'groupNames': {'987654': '调查员群'},
            'gms': ['10086'],
            'players': ['10001'],
            'logCount': 3,
            'activeLogs': 1,
            'pausedLogs': 0,
            'endedLogs': 2,
            'active': true,
          },
        ],
        'total': 1,
        'page': 1,
        'size': 20,
      });
    }
    if (p == '/api/resources/images') {
      return _ok({
        'items': [
          {
            'id': 'data/images/hero.png',
            'path': 'hero.png',
            'name': 'hero.png',
            'size': 1024,
            'isDirectory': false,
          },
        ],
        'total': 1,
      });
    }
    if (p == '/api/banlist' && req.method == 'GET') {
      return _ok({
        'entries': [
          {
            'id': 7,
            'listType': 0,
            'targetType': 0,
            'targetId': '555001',
            'targetName': '黑名单用户',
            'reason': '刷屏',
          },
          {
            'id': 8,
            'listType': 1,
            'targetType': 1,
            'targetId': '666001',
            'targetName': '白名单群',
            'reason': '授权',
          },
        ],
      });
    }
    if (p == '/api/banlist' && req.method == 'POST') {
      addedBans?.add(jsonDecode(req.body) as Map<String, dynamic>);
      return _ok({});
    }
    if (p.startsWith('/api/banlist/') && req.method == 'DELETE') {
      deletedBanIds?.add(p.split('/').last);
      return _ok({});
    }
    if (p == '/api/banlist/whitelist-only') {
      if (failWhitelistOnly?.call() == true) {
        return http.Response(jsonEncode({'code': 500, 'message': 'read err'}), 500);
      }
      return _ok({'enabled': whitelistOnlyValue});
    }
    return _ok({});
  });
}

Future<AppState> _bootState(MockClient client) async {
  SharedPreferences.setMockInitialValues({});
  final jar = PersistentCookieJar();
  final api = CoreApiClient(
    baseUrl: 'http://127.0.0.1:18088',
    cookieJar: jar,
    httpClient: client,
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

  testWidgets('StatisticsPage renders core UTC samples on the server day at both widths', (tester) async {
    await tester.runAsync(AppLocalizations.preloadAll);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = await _bootState(_dataMockClient(onlineHistory: [
      {'sampled_at': '2026-12-15T16:00:00Z', 'online_count': 1, 'total_count': 2},
    ]));
    addTearDown(state.dispose);

    for (final width in [1280.0, 390.0]) {
      tester.view.physicalSize = Size(width, 860);
      await tester.pumpWidget(_wrapPage(state, const StatisticsPage()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('2026-12-16'), findsWidgets);
      expect(find.textContaining('00:00 · '), findsOneWidget);
      expect(find.textContaining('(1/2)'), findsOneWidget);
    }
  });

  testWidgets('StatisticsPage skips invalid dates and keeps dense history visible', (tester) async {
    await tester.runAsync(AppLocalizations.preloadAll);
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final start = DateTime.utc(2026, 12, 15, 16);
    final state = await _bootState(_dataMockClient(onlineHistory: [
      for (var i = 0; i < 288; i++)
        {
          'sampled_at': start.add(Duration(minutes: 5 * i)).toIso8601String(),
          'online_count': 2,
          'total_count': 3,
        },
      {'sampled_at': 'bad timestamp'},
      {'sampled_at': '999999999999999999'},
      {'sampled_at': null},
    ]));
    addTearDown(state.dispose);
    await tester.pumpWidget(_wrapPage(state, const StatisticsPage()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('23:55 · '), findsOneWidget);
    expect(find.textContaining('(2/3)'), findsOneWidget);
  });

  group('Batch 4: Data Management 5 Entries & Responsive Layouts', () {
    testWidgets('Narrow DataHubPage directly enters Friends, Cross-group Sessions, Official Materials, and Blacklist', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = await _bootState(_dataMockClient());
      addTearDown(state.dispose);

      await tester.pumpWidget(DiceNextApp(appState: state));
      await tester.pumpAndSettle();

      // Open narrow Drawer -> tap 数据管理 -> DataHubPage
      await tester.dragFrom(const Offset(80, 320), const Offset(230, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.text('数据管理')));
      await tester.pumpAndSettle();

      expect(find.byType(DataHubPage), findsOneWidget);
      expect(find.text('好友列表'), findsOneWidget);
      expect(find.text('跨群团务'), findsOneWidget);
      expect(find.text('官方机器人图床'), findsOneWidget);

      // Direct entry to Friends list (skips extra Players category index)
      await tester.tap(find.text('好友列表'));
      await tester.pumpAndSettle();
      expect(find.text('调查员乙'), findsOneWidget);
      expect(find.text('调查员甲'), findsNothing);

      // Back to DataHubPage -> direct entry to Official Host materials
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(DataHubPage), findsOneWidget);

      await tester.scrollUntilVisible(find.text('官方机器人图床'), 200);
      await tester.tap(find.text('官方机器人图床'));
      await tester.pumpAndSettle();
      expect(find.byType(QqMaterialLibrary), findsOneWidget);
      expect(find.text('banner.png'), findsOneWidget);
      // Upload/refresh sit beside the account select, icons only, not in
      // a bar of their own.
      expect(find.text('上传到官方机器人图床'), findsNothing);
      final upload = find.ancestor(
        of: find.byTooltip('上传到官方机器人图床'),
        matching: find.byType(V2Button),
      );
      final refresh = find.ancestor(
        of: find.byTooltip('刷新'),
        matching: find.byType(V2Button),
      );
      expect(tester.widget<V2Button>(upload).variant, V2ButtonVariant.primary);
      expect(tester.widget<V2Button>(upload).label, isNull);
      final select = tester.getRect(find.byType(V2Select<String>));
      expect(tester.getRect(upload).center.dy, select.center.dy);
      expect(tester.getRect(refresh).center.dy, select.center.dy);
      expect(tester.getRect(upload).left, greaterThan(select.right));
      expect(tester.getRect(refresh).left, greaterThan(tester.getRect(upload).right));

      // Back -> direct entry to Blacklist
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('黑名单'), 200);
      await tester.tap(find.text('黑名单'));
      await tester.pumpAndSettle();
      expect(find.text('黑名单用户 (555001)'), findsOneWidget);
      expect(find.text('白名单群 (666001)'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('GroupsPage filters active/archived and shows QQ Official group admin among 7 detail sections', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = await _bootState(_dataMockClient());
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrapPage(state, const GroupsPage()));
      await tester.pumpAndSettle();

      expect(find.text('官机测试群'), findsOneWidget);
      expect(find.text('历史归档群'), findsNothing);

      // Switch Active -> Archived filter
      await tester.tap(find.text('已退群').first);
      await tester.pumpAndSettle();
      expect(find.text('历史归档群'), findsOneWidget);
      expect(find.text('官机测试群'), findsNothing);

      // Back to Active and open QQ Official group detail -> 7 sections including QQ Official Group Admin
      await tester.tap(find.text('活跃群组').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('官机测试群'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-category-settings')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-category-official')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-category-members')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-category-plugins')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-category-ai')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-category-logs')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-category-files')), findsOneWidget);

      // Shrink to narrow (<860dp): keeps group detail without overflow
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('PlayersPage opens a full detail page with a category menu like a group', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = await _bootState(_dataMockClient());
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrapPage(state, const PlayersPage()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('调查员甲'));
      await tester.pumpAndSettle();

      // The list gives way to the detail page and its own menu.
      expect(find.text('调查员乙'), findsNothing);
      for (final id in ['overview', 'cards', 'settings', 'lua', 'groups', 'bindings']) {
        expect(find.byKey(ValueKey('settings-category-$id')), findsOneWidget, reason: id);
      }
      expect(find.text('个人信息'), findsWidgets);
      expect(find.text('键值'), findsOneWidget);
      expect(find.text('已绑定身份'), findsOneWidget);
      expect(find.text('资料与权限'), findsNothing);
      // One identity header only (no second avatar + ID card).
      expect(find.text('10001 · QQ / OneBot'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('settings-category-cards')));
      await tester.pumpAndSettle();
      expect(find.text('探员卡'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('settings-category-groups')));
      await tester.pumpAndSettle();
      expect(find.text('希亚的跑团群'), findsOneWidget);
      expect(find.text('777001'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('settings-category-bindings')));
      await tester.pumpAndSettle();
      expect(find.textContaining('OPENID-A'), findsOneWidget);

      // Resize across 860dp boundary -> keeps the player's detail
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.text('调查员乙'), findsNothing);
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(1280, 860);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
      await tester.pumpAndSettle();
      expect(find.text('调查员乙'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('GameLogsPage switches between wide info table and narrow summary + more-actions menu', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = await _bootState(_dataMockClient());
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrapPage(state, const GameLogsPage()));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('logs-wide-table-logs')), findsOneWidget);
      expect(find.text('深海调查'), findsOneWidget);

      // Shrink to narrow phone -> compact summary card + more-actions menu
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('logs-wide-table-logs')), findsNothing);
      final moreBtn = find.byKey(const ValueKey('log-more-42'));
      expect(moreBtn, findsOneWidget);

      await tester.tap(moreBtn);
      await tester.pumpAndSettle();
      expect(find.text('下载 TXT'), findsOneWidget);
      expect(find.text('下载 CSV (Excel)'), findsOneWidget);
      expect(find.text('上传'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('PermissionsPage protects whitelist-only read failure, filters trusted search, and confirms delete', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      var failWhitelist = true;
      final deleted = <String>[];
      final state = await _bootState(
        _dataMockClient(
          failWhitelistOnly: () => failWhitelist,
          whitelistOnlyValue: true,
          deletedBanIds: deleted,
        ),
      );
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrapPage(state, const PermissionsPage()));
      await tester.pumpAndSettle();

      // Read failure must NOT display a false-off switch; shows retry row instead
      expect(find.byKey(const ValueKey('whitelist-only-retry')), findsOneWidget);
      expect(find.byType(V2Switch), findsNothing);

      // Recover and tap retry -> real enabled state appears
      failWhitelist = false;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('whitelist-only-retry')), findsNothing);
      final sw = tester.widget<V2Switch>(find.byType(V2Switch));
      expect(sw.value, isTrue);

      // Trusted users search filters Masters and Trusted players
      await tester.tap(find.byKey(const ValueKey('settings-category-trusted')));
      await tester.pumpAndSettle();
      expect(find.textContaining('AlphaMaster'), findsOneWidget);
      expect(find.textContaining('BetaMaster'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Alpha');
      await tester.pumpAndSettle();
      expect(find.textContaining('AlphaMaster'), findsOneWidget);
      expect(find.textContaining('BetaMaster'), findsNothing);

      // Clear search and test destructive confirmation on blacklist delete
      await tester.enterText(find.byType(TextField).first, '');
      await tester.tap(find.byKey(const ValueKey('settings-category-black')));
      await tester.pumpAndSettle();
      expect(find.text('黑名单用户 (555001)'), findsOneWidget);
      await tester.tap(find.byIcon(LucideIcons.trash2).first);
      await tester.pumpAndSettle();
      expect(deleted, isEmpty); // Not deleted before confirmation!
      await tester.tap(find.text('删除').last);
      await tester.pumpAndSettle();
      expect(deleted, ['7']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Narrow permissions add opens a sub-page that saves from the top-right icon', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(400, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final added = <Map<String, dynamic>>[];
      final state = await _bootState(_dataMockClient(addedBans: added));
      addTearDown(state.dispose);

      await tester.pumpWidget(
        _wrapPage(state, const PermissionsPage(initialPart: 'black')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('添加'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('新增名单'), findsOneWidget);

      // Save is a text-less icon in the bar, disabled until an ID is typed.
      final save = find.descendant(
        of: find.byType(StudioSubPageBar).last,
        matching: find.byTooltip('保存'),
      );
      expect(save, findsOneWidget);
      expect(
        find.descendant(of: find.byType(StudioSubPageBar).last, matching: find.text('保存')),
        findsNothing,
      );
      expect(tester.widget<StudioBarIconButton>(
        find.ancestor(of: save, matching: find.byType(StudioBarIconButton)),
      ).onPressed, isNull);

      // List type is a choice row that opens its own option page.
      await tester.tap(find.text('名单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('白名单').last);
      await tester.pumpAndSettle();
      expect(find.text('新增名单'), findsOneWidget);

      await tester.tap(find.text('目标'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('群').last);
      await tester.pumpAndSettle();

      // The ID can be picked from known groups, filtered while typing.
      await tester.tap(find.byTooltip('从列表选择'));
      await tester.pumpAndSettle();
      expect(find.text('选择群'), findsOneWidget);
      expect(find.text('官机测试群'), findsOneWidget);
      expect(find.text('历史归档群'), findsOneWidget);
      final filter = find.descendant(
        of: find.byType(StudioSearchField),
        matching: find.byType(TextField),
      );
      await tester.enterText(filter, '2');
      await tester.pump();
      expect(find.text('官机测试群'), findsNothing);
      expect(find.text('历史归档群'), findsOneWidget);
      await tester.enterText(filter, 'zzz');
      await tester.pump();
      expect(find.text('没有匹配的结果'), findsOneWidget);
      await tester.enterText(filter, 'QQG-1');
      await tester.pump();
      await tester.tap(find.text('官机测试群'));
      await tester.pumpAndSettle();
      expect(find.text('选择群'), findsNothing);
      expect(find.text('QQG-100'), findsOneWidget);

      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(added, [
        {'targetType': 1, 'listType': 1, 'targetId': 'QQG-100', 'reason': ''},
      ]);
      expect(find.text('新增名单'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AI whitelist add is a form whose ID can be picked from known groups', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(400, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = await _bootState(_dataMockClient());
      addTearDown(state.dispose);
      final added = <Map<String, dynamic>>[];
      await tester.pumpWidget(_wrapPage(
        state,
        SingleChildScrollView(
          child: AiToolsWhitelistSection(
            section: 'whitelist',
            tools: const {},
            whitelist: const {'enabled': true, 'list': []},
            saving: false,
            onPatchTools: (_) async => true,
            onToggleWhitelistEnabled: (_) async => true,
            onAddWhitelistItem: (item) async {
              added.add(item);
              return true;
            },
            onRemoveWhitelistItem: (_) async => true,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('添加群 / 用户'));
      await tester.pumpAndSettle();
      // A sub-page, not an inline list under the row.
      expect(find.byType(StudioSubPageBar), findsOneWidget);
      expect(find.byType(StudioSearchField), findsNothing);

      await tester.tap(find.byTooltip('从列表选择'));
      await tester.pumpAndSettle();
      expect(find.text('选择群'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byType(StudioSearchField),
          matching: find.byType(TextField),
        ),
        'OBG',
      );
      await tester.pump();
      expect(find.text('官机测试群'), findsNothing);
      await tester.tap(find.text('历史归档群'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('保存'));
      await tester.pumpAndSettle();
      expect(added, hasLength(1));
      expect(added.single['id'], 'OBG-200');
      expect(added.single['is_group'], isTrue);
      expect(added.single['name'], '历史归档群');
      expect(find.byType(StudioSubPageBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Medium-wide permissions keep search and add on one row', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(900, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = await _bootState(_dataMockClient());
      addTearDown(state.dispose);
      await tester.pumpWidget(
        _wrapPage(state, const PermissionsPage(initialPart: 'black')),
      );
      await tester.pumpAndSettle();

      final search = tester.getRect(find.byType(StudioSearchField));
      final add = tester.getRect(find.widgetWithText(V2Button, '添加'));
      expect(search.center.dy, add.center.dy);
      expect(add.left, greaterThan(search.right));
      expect(search.width, lessThanOrEqualTo(340));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Wide permissions add opens a right split panel beside the page', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(1400, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final added = <Map<String, dynamic>>[];
      final state = await _bootState(_dataMockClient(addedBans: added));
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrapPage(
        state,
        const StudioSidePanelHost(
          child: PermissionsPage(initialPart: 'black'),
        ),
      ));
      await tester.pumpAndSettle();

      final pageRight = tester.getRect(find.text('黑名单用户 (555001)')).right;
      await tester.tap(find.widgetWithText(V2Button, '添加'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      final panel = find.byType(StudioInspectorPanel);
      expect(panel, findsOneWidget);
      // The page stays visible to the left of the panel.
      expect(find.text('黑名单用户 (555001)'), findsOneWidget);
      expect(tester.getRect(panel).right, 1400);
      expect(tester.getRect(panel).width, StudioSidePanelHost.panelWidth);
      expect(tester.getRect(find.text('黑名单用户 (555001)')).right,
          lessThanOrEqualTo(tester.getRect(panel).left));
      expect(pageRight, greaterThan(0));

      await tester.enterText(
        find.descendant(of: panel, matching: find.byType(TextField)).first,
        '123',
      );
      await tester.pump();
      await tester.tap(find.descendant(
        of: panel,
        matching: find.widgetWithText(V2Button, '保存'),
      ));
      await tester.pumpAndSettle();
      expect(added.single['targetId'], '123');
      expect(added.single['listType'], 0);
      expect(find.byType(StudioInspectorPanel), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
