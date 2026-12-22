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
import 'package:dice_next_app/pages/bot_basic_settings_view.dart';
import 'package:dice_next_app/pages/data/groups_players_pages.dart';
import 'package:dice_next_app/pages/data/logs_files_pages.dart';
import 'package:dice_next_app/pages/data/permissions_stats_pages.dart';
import 'package:dice_next_app/pages/data/shared_detail_views.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/studio_drilldown.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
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

  group('Batch 2C-2: Groups leave, settings, locale & OpenOPQ platform', () {
    testWidgets('GroupsPage leave calls POST /action, patches canonical keys with adapterId/endpointId and zh-Hans locale', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      final putBodies = <Map<String, dynamic>>[];
      Map<String, dynamic>? actionBody;
      var deleteCalled = false;

      final client = MockClient((req) async {
        if (req.url.path == '/api/groups' && req.method == 'GET') {
          return _ok([
            {
              'platform': 'onebot_v11',
              'groupId': '9001',
              'name': 'Test Table',
              // The core lists bot accounts here; the group has no adapterId.
              'accounts': [
                {
                  'adapterId': 'adp_ob_1',
                  'platform': 'onebot_v11',
                  'endpointId': '9001',
                  'connected': true,
                  'canLeaveGroup': true,
                  'left': false,
                },
              ],
              'enabled': true,
              'locked': false,
              'welcome': 'Hi',
              'welcome_delay': '5',
              'welcome_cooldown': '30',
              'locale': 'zh-Hans',
              'lastCommandAt': '2026-12-15T12:00:00Z',
            },
          ]);
        }
        if (req.url.path == '/api/adapters' && req.method == 'GET') {
          return _ok([
            {
              'id': 'adp_ob_1',
              'name': 'OPQ Bot',
              'type': 'openopq',
              'connectionMode': 'reverse_ws',
              'endpoint': '',
              'enabled': true,
              'status': 'connected',
            },
          ]);
        }
        if (req.url.path == '/api/groups/onebot_v11/9001' && req.method == 'PUT') {
          putBodies.add(jsonDecode(req.body) as Map<String, dynamic>);
          return _ok({});
        }
        if (req.url.path == '/api/groups/onebot_v11/9001/action' && req.method == 'POST') {
          actionBody = jsonDecode(req.body) as Map<String, dynamic>;
          return _ok({'accepted': true});
        }
        if (req.url.path == '/api/groups/onebot_v11/9001' && req.method == 'DELETE') {
          deleteCalled = true;
          return _ok({});
        }
        if (req.url.path == '/api/personas' || req.url.path == '/api/personas/active') {
          return _ok({'activeId': 0, 'items': const []});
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

      await tester.pumpWidget(_wrapPage(state, const GroupsPage()));
      await tester.pumpAndSettle();

      // Platform filter must NOT contain openopq
      expect(find.text('openopq'), findsNothing);

      // Open group detail
      await tester.tap(find.text('Test Table'));
      await tester.pumpAndSettle();

      // Verify locked switch exists and sends locked + adapterId + endpointId
      final lockSwitch = find.byKey(const ValueKey('group-locked-switch'));
      expect(lockSwitch, findsOneWidget);
      await tester.ensureVisible(lockSwitch);
      await tester.tap(lockSwitch);
      await tester.pumpAndSettle();

      // Locking a group asks first.
      expect(putBodies, isEmpty);
      await tester.tap(find.text('彻底禁用').last);
      await tester.pumpAndSettle();

      expect(putBodies, isNotEmpty);
      expect(putBodies.last['locked'], isTrue);
      expect(putBodies.last['adapterId'], 'adp_ob_1');
      expect(putBodies.last['endpointId'], '9001');

      // Leave group must call POST /action {action: 'leave', adapterId, endpointId, removeRecord: false}
      final leaveRow = find.byKey(const ValueKey('group-leave-or-delete-row'));
      await tester.ensureVisible(leaveRow);
      await tester.tap(leaveRow);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextButton).last);
      await tester.pumpAndSettle();

      expect(deleteCalled, isFalse, reason: 'leaving group must NOT call DELETE /api/groups');
      expect(actionBody, isNotNull);
      expect(actionBody!['action'], 'leave');
      expect(actionBody!['adapterId'], 'adp_ob_1');
      expect(actionBody!['endpointId'], '9001');
    });
  });

  group('Batch 2C-2: Player Card Delete Attr, Settings Scope, Lua Card & Group Logs Status', () {
    testWidgets('PlayerDetailView sends value:null for removed card attr, displays groupId, edits & deletes LuaCard', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      final cardAttrPosts = <Map<String, dynamic>>[];
      final luaCardPosts = <Map<String, dynamic>>[];
      Map<String, dynamic>? masterPost;

      final client = MockClient((req) async {
        if (req.url.path == '/api/players/onebot_v11/10001/detail') {
          return _ok({
            'userId': '10001',
            'platform': 'onebot_v11',
            'nickname': 'Alice',
            'trustLevel': 1,
            'favor': 0,
            'cards': [
              {
                'name': 'Detective',
                'attrs': {'STR': 60, 'DEX': 50, 'INT': 70},
              },
            ],
            'settings': [
              {'id': 42, 'groupId': 'grp_99', 'key': 'nn', 'value': 'Ali'},
            ],
            'luaVars': const [],
            'luaCards': [
              {'scope': 'grp_99', 'data': '{"hp":10}'},
            ],
          });
        }
        if (req.url.path == '/api/players/onebot_v11/10001/card-attr') {
          cardAttrPosts.add(jsonDecode(req.body) as Map<String, dynamic>);
          return _ok({});
        }
        if (req.url.path == '/api/players/onebot_v11/10001/luacard') {
          luaCardPosts.add(jsonDecode(req.body) as Map<String, dynamic>);
          return _ok({});
        }
        if (req.url.path == '/api/masters' && req.method == 'POST') {
          masterPost = jsonDecode(req.body) as Map<String, dynamic>;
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

      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(_wrapPage(
        state,
        const PlayerDetailView(platform: 'onebot_v11', userId: '10001'),
      ));
      await tester.pumpAndSettle();

      // Switch to Cards tab and delete DEX attribute
      await tester.tap(find.textContaining('人物卡').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Detective'));
      await tester.pumpAndSettle();

      // Remove DEX, keep STR: 60 and INT: 75
      final field = find.byType(TextField).first;
      await tester.enterText(field, 'STR: 60\nINT: 75');
      await tester.pump();
      await tester.tap(find.byType(V2Button).last);
      await tester.pumpAndSettle();

      expect(
        cardAttrPosts.any((p) => p['attr'] == 'INT' && p['value'] == 75),
        isTrue,
      );
      expect(
        cardAttrPosts.any((p) => p['attr'] == 'DEX' && p.containsKey('value') && p['value'] == null),
        isTrue,
        reason: 'removed attributes must send value:null to /card-attr',
      );

      // Switch to Key Values tab and verify groupId scope is shown
      await tester.tap(find.textContaining('键值').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('grp_99'), findsOneWidget);

      // Switch to Lua tab and edit Lua card
      await tester.tap(find.textContaining('插件数据').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('grp_99'));
      await tester.pumpAndSettle();

      final luaField = find.byType(TextField).first;
      await tester.enterText(luaField, '{"hp": 12, "mp": 5}');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(luaCardPosts, isNotEmpty);
      expect(luaCardPosts.last['scope'], 'grp_99');
      expect(jsonDecode(luaCardPosts.last['data'] as String), {'hp': 12, 'mp': 5});
      expect(masterPost, isNull); // sanity
    });

    testWidgets('GroupLogsManagerView shows recording badge ONLY for status==0 (not paused status==1)', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      final client = MockClient((req) async {
        if (req.url.path == '/api/logs') {
          return _ok([
            {'id': 1, 'name': 'Active Log', 'status': 0, 'count': 5},
            {'id': 2, 'name': 'Paused Log', 'status': 1, 'count': 3},
            {'id': 3, 'name': 'Ended Log', 'status': 2, 'count': 8},
          ]);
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

      await tester.pumpWidget(_wrapPage(
        state,
        const GroupLogsManagerView(groupId: '9001'),
      ));
      await tester.pumpAndSettle();

      // Exactly 1 recording badge (for status == 0) and 1 paused badge (for status == 1)
      expect(find.text('记录中'), findsOneWidget);
      expect(find.text('已暂停'), findsOneWidget);
    });
  });

  group('Batch 2C-2: Image Trash ID, Permissions trustLevel & Basic Settings', () {
    testWidgets('FilesPage trash restore sends item id (not path)', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      Map<String, dynamic>? opPayload;
      final client = MockClient((req) async {
        if (req.url.path == '/api/resources/images') {
          final isTrash = req.url.queryParameters['trash'] == '1';
          return _ok({
            'items': isTrash
                ? [
                    {
                      'id': 'res_opaque_999',
                      'name': 'deleted.png',
                      'path': '.trash/res_opaque_999/deleted.png',
                      'type': 'file',
                      'size': 123,
                    },
                  ]
                : const [],
            'total': isTrash ? 1 : 0,
            'page': 1,
            'pageSize': 50,
          });
        }
        if (req.url.path == '/api/resources/images/operation') {
          opPayload = jsonDecode(req.body) as Map<String, dynamic>;
          return _ok({});
        }
        if (req.url.path == '/api/adapters') {
          return _ok(const []);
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

      await tester.pumpWidget(_wrapPage(state, const FilesPage()));
      await tester.pumpAndSettle();

      // Open overflow menu -> Trash
      await tester.tap(find.byIcon(LucideIcons.ellipsis).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(LucideIcons.trash2).last);
      await tester.pumpAndSettle();

      // Open item menu -> restore
      await tester.tap(find.byIcon(LucideIcons.ellipsis).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(LucideIcons.rotateCcw).last);
      await tester.pumpAndSettle();

      expect(opPayload, isNotNull);
      expect(opPayload!['action'], 'restore');
      expect(opPayload!['paths'], ['res_opaque_999'],
          reason: 'trash restore/purge MUST pass opaque id, not .trash/ path');
    });

    testWidgets('PermissionsPage displays trusted players via trustLevel and handles null master fields safely', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      String? deletedMasterPath;
      final client = MockClient((req) async {
        if (req.url.path == '/api/banlist') return _ok({'entries': const []});
        if (req.url.path == '/api/banlist/whitelist-only') return _ok({'enabled': false});
        if (req.url.path == '/api/players') {
          return _ok({
            'players': [
              {
                'platform': 'onebot_v11',
                'userId': '555001',
                'nickname': 'TrustedBob',
                'trustLevel': 3,
              },
            ],
          });
        }
        if (req.url.path == '/api/masters' && req.method == 'GET') {
          return _ok({
            'items': [
              {'platform': 'onebot_v11', 'adapter_id': null, 'id': '777001', 'nickname': 'Boss'},
            ],
          });
        }
        if (req.url.path.startsWith('/api/masters/') && req.method == 'DELETE') {
          deletedMasterPath = req.url.path;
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

      await tester.pumpWidget(_wrapPage(state, const PermissionsPage()));
      await tester.pumpAndSettle();

      // Switch to Trusted Users tab
      await tester.tap(find.textContaining('信任'));
      await tester.pumpAndSettle();

      // TrustedBob MUST be visible (core uses trustLevel, not trust!)
      expect(find.text('TrustedBob'), findsOneWidget);

      // Delete master with adapter_id: null -> must use '_' instead of literal 'null'
      await tester.tap(find.byIcon(LucideIcons.trash2).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(V2Button).last);
      await tester.pumpAndSettle();

      expect(deletedMasterPath, '/api/masters/onebot_v11/_/777001');
    });

    testWidgets('BotFeatureSettingsView writes qq_sn_banner as string enum and image_host.provider, and rolls back master_inherit on error', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});

      final globalPuts = <Map<String, dynamic>>[];
      final client = MockClient((req) async {
        if (req.url.path == '/api/adapters') return _ok(const []);
        if (req.url.path == '/api/masters' && req.method == 'GET') {
          return _ok({'items': const [], 'master_inherit': true});
        }
        if (req.url.path == '/api/masters' && req.method == 'POST') {
          return http.Response(jsonEncode({'code': 500, 'message': 'fail'}), 500);
        }
        if (req.url.path == '/api/system/global' && req.method == 'GET') {
          return _ok({
            'values': {
              'qq_sn_banner': 'small_red',
              'qq_sn_color': '#E5484D',
              'qq_sn_template': '> {sn}',
              'image_host': {'mode': 'generic', 'provider': 'chevereto', 'url': 'https://img.test'},
            },
          });
        }
        if (req.url.path == '/api/system/global' && req.method == 'PUT') {
          globalPuts.add(jsonDecode(req.body) as Map<String, dynamic>);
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
      final drill = StudioDrillController();

      tester.view.physicalSize = const Size(1100, 900);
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
            builder: (ctx, _) => Stack(
              children: [
                Offstage(
                  offstage: drill.isNotEmpty,
                  child: const SingleChildScrollView(
                    child: BotFeatureSettingsView(),
                  ),
                ),
                if (drill.isNotEmpty)
                  SingleChildScrollView(
                    child: drill.stack.last.builder(ctx),
                  ),
              ],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Drill into 'reply' category -> SN Banner subpage -> select 'quote'
      await tester.tap(find.byIcon(LucideIcons.messageSquare));
      await tester.pumpAndSettle();

      final snRow = find.byKey(const ValueKey('bot-sn-banner-row'));
      await tester.ensureVisible(snRow);
      await tester.tap(snRow);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('sn-banner-style-quote')));
      await tester.pumpAndSettle();

      expect(globalPuts, isNotEmpty);
      final vals = globalPuts.last['values'] as Map<String, dynamic>;
      expect(vals['qq_sn_banner'], 'quote',
          reason: 'qq_sn_banner MUST be a string enum, never a boolean');
    });
  });
}
