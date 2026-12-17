import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/data/qq_group_view.dart';
import 'package:dice_next_app/pages/data/shared_detail_views.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/adapter_sub_page.dart';
import 'package:dice_next_app/widgets/openopq_login_view.dart';
import 'package:dice_next_app/ws/ws_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _okJson(dynamic data) => http.Response(
      jsonEncode({'code': 0, 'data': data}),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Widget _wrapApp(AppState state, Widget child) => ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [
          Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        ],
        home: Scaffold(body: child),
      ),
    );

void main() {
  group('Phase 4.4: OpenOPQ Login, Reverse WS & Webhook Helpers', () {
    test('isLocalOrPrivateCoreUrl flags localhost/LAN/http and accepts public https', () {
      expect(isLocalOrPrivateCoreUrl('http://127.0.0.1:8080'), isTrue);
      expect(isLocalOrPrivateCoreUrl('https://192.168.1.10:8080'), isTrue);
      expect(isLocalOrPrivateCoreUrl('https://10.0.0.5'), isTrue);
      expect(isLocalOrPrivateCoreUrl('https://172.20.1.2'), isTrue);
      expect(isLocalOrPrivateCoreUrl('http://bot.dice.zone'), isTrue);
      expect(isLocalOrPrivateCoreUrl('https://bot.dice.zone'), isFalse);
      expect(
        buildOfficialWebhookCallbackUrl('https://bot.dice.zone/'),
        'https://bot.dice.zone/api/qq-official/webhook',
      );
    });

    testWidgets(
      'OpenOpqLoginPage polls status, auto-triggers login, shows download & stops polling on close',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);

        var pollCount = 0;
        final postedActions = <String>[];
        var stage = 'downloading';
        var phase = 'idle';

        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/adapters/42/openopq' && req.method == 'GET') {
              pollCount++;
              if (pollCount >= 2) stage = 'running';
              return _okJson({
                'stage': stage,
                'version': '1.0.0',
                'download': {'bytes': 5 * 1024 * 1024, 'total': 10 * 1024 * 1024},
                'console': stage == 'running'
                    ? {'phase': phase, 'online': false, 'qr': ''}
                    : null,
              });
            }
            if (req.url.path.startsWith('/api/adapters/42/openopq/') &&
                req.method == 'POST') {
              final act = req.url.path.split('/').last;
              postedActions.add(act);
              if (act == 'login') phase = 'waiting';
              return _okJson({
                'stage': 'running',
                'console': {'phase': phase, 'online': false, 'qr': ''},
              });
            }
            return _okJson({});
          }),
        );
        final state = AppState(
          cookieJar: jar,
          api: api,
          ws: CoreWsClient(cookieJar: jar),
          enableWs: false,
        );
        addTearDown(state.dispose);

        await tester.pumpWidget(_wrapApp(
          state,
          Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () => pushAdapterPage<void>(ctx,
                  builder: (_) => const OpenOpqLoginPage(
                    adapterId: '42',
                    adapterName: '内置测试号',
                    pollInterval: Duration(milliseconds: 120),
                  ),
                ),
                child: const Text('OpenOPQ'),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OpenOPQ'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // First poll shows downloading 50%
        expect(pollCount, 1);
        expect(find.textContaining('50%'), findsOneWidget);

        // Next poll sees stage=running, phase=idle -> auto-triggers login once
        await tester.pump(const Duration(milliseconds: 150));
        expect(pollCount, greaterThanOrEqualTo(2));
        expect(postedActions, ['login']);

        // Leave page -> polling MUST stop completely
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        final pollsAtClose = pollCount;
        await tester.pump(const Duration(milliseconds: 500));
        expect(pollCount, pollsAtClose);
      },
    );

    testWidgets(
      'ReverseWsInfoPage loads LAN/WAN and OfficialWebhookWarning flags local URL',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);

        var refreshed = false;
        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/system/network-info/refresh' &&
                req.method == 'POST') {
              refreshed = true;
              return _okJson({
                'lan': {'ip': '192.168.1.99', 'stale': false},
                'wan': {'ip': '203.0.113.5', 'stale': false},
              });
            }
            if (req.url.path == '/api/system/network-info') {
              return _okJson({
                'lan': {'ip': '192.168.1.50', 'stale': false},
                'wan': {'ip': '', 'stale': true},
              });
            }
            return _okJson({});
          }),
        );
        final state = AppState(
          cookieJar: jar,
          api: api,
          ws: CoreWsClient(cookieJar: jar),
          enableWs: false,
        );
        addTearDown(state.dispose);

        await tester.pumpWidget(_wrapApp(
          state,
          Builder(
            builder: (ctx) => Column(
              children: [
                ElevatedButton(
                  onPressed: () => showReverseWsInfoPage(ctx, port: '8081'),
                  child: const Text('ReverseWS'),
                ),
                ElevatedButton(
                  onPressed: () => showOfficialWebhookInfoPage(
                    ctx,
                    adapterName: '官机 Webhook',
                    coreBaseUrl: 'http://127.0.0.1:18088',
                  ),
                  child: const Text('Webhook'),
                ),
              ],
            ),
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text('ReverseWS'));
        await tester.pumpAndSettle();
        expect(find.text('ws://127.0.0.1:8081'), findsOneWidget);
        expect(find.text('ws://192.168.1.50:8081'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('reverse-ws-refresh-btn')));
        await tester.pumpAndSettle();
        expect(refreshed, isTrue);
        expect(find.text('ws://203.0.113.5:8081'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        await tester.tap(find.text('Webhook'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('official-webhook-warning')), findsOneWidget);
        expect(
          find.text('http://127.0.0.1:18088/api/qq-official/webhook'),
          findsOneWidget,
        );
      },
    );
  });

  group('Phase 4.4 & 4.5: QQ Official Group Admin & Group File Subfolders/URL', () {
    testWidgets(
      'QQGroupView requests, mute & strategies pass adapterId/endpointId and reload after actions',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.physicalSize = const Size(1000, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final postBodies = <Map<String, dynamic>>[];
        var requestLoadCount = 0;

        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/groups/qq_official/G99/qq-official-admin') {
              if (req.method == 'GET') {
                expect(req.url.queryParameters['adapterId'], 'adp_qq_1');
                expect(req.url.queryParameters['endpointId'], 'EP_GROUP_99');
                final sec = req.url.queryParameters['section'];
                if (sec == 'botState') {
                  return _okJson({'member_role': 'admin', 'admin_permissions': []});
                }
                if (sec == 'info') {
                  return _okJson({'owner_openid': 'OWN_1'});
                }
                if (sec == 'requests') {
                  requestLoadCount++;
                  return _okJson({
                    'list': requestLoadCount == 1
                        ? [
                            {
                              'join_request_id': 'req_1',
                              'member_openid': 'U_NEW',
                              'username': '新调查员',
                              'verify_info': {'verify_message': '想跑团'},
                            },
                          ]
                        : [],
                  });
                }
                if (sec == 'mute') {
                  return _okJson({
                    'global_rule': {'mode': 'none'},
                    'members': [
                      {
                        'member_openid': 'U_MUTED',
                        'username': '话痨',
                        'mute_expire_at': '2026-12-16T00:00:00Z',
                      },
                    ],
                  });
                }
                if (sec == 'strategies') {
                  return _okJson({
                    'strategies': [
                      {
                        'strategy_id': 'st_1',
                        'remark': '老玩家自动通过',
                        'is_enable': 'on',
                        'whitelist_user_count': 3,
                      },
                    ],
                  });
                }
              } else if (req.method == 'POST') {
                final body = jsonDecode(req.body) as Map<String, dynamic>;
                postBodies.add(body);
                return _okJson({});
              }
            }
            return _okJson({});
          }),
        );
        final state = AppState(
          cookieJar: jar,
          api: api,
          ws: CoreWsClient(cookieJar: jar),
          enableWs: false,
        );
        addTearDown(state.dispose);

        await tester.pumpWidget(_wrapApp(
          state,
          const QQGroupView(
            group: 'G99',
            padding: 16,
            accounts: [
              {
                'adapterId': 'adp_qq_1',
                'endpointId': 'EP_GROUP_99',
                'adapterName': '官机主号',
              },
            ],
          ),
        ));
        await tester.pumpAndSettle();

        // 1. Join Requests -> approveJoin & reload
        await tester.tap(find.text('入群申请'));
        await tester.pumpAndSettle();
        expect(find.textContaining('新调查员'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('qq-req-approve-req_1')));
        await tester.pumpAndSettle();
        expect(postBodies.last['action'], 'approveJoin');
        expect(postBodies.last['adapterId'], 'adp_qq_1');
        expect(postBodies.last['endpointId'], 'EP_GROUP_99');
        expect(requestLoadCount, 2);

        // 2. Mute -> unmute member
        await tester.tap(find.text('群禁言'));
        await tester.pumpAndSettle();
        expect(find.text('话痨'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('qq-unmute-U_MUTED')));
        await tester.pumpAndSettle();
        expect(postBodies.last['action'], 'setMute');
        expect(postBodies.last['adapterId'], 'adp_qq_1');
        expect(postBodies.last['endpointId'], 'EP_GROUP_99');

        // 3. Strategies -> executeStrategy
        await tester.tap(find.text('自动审批策略'));
        await tester.pumpAndSettle();
        expect(find.text('老玩家自动通过'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('qq-strategy-exec-st_1')));
        await tester.pumpAndSettle();
        expect(postBodies.last['action'], 'executeStrategy');
        expect(postBodies.last['strategyId'], 'st_1');
      },
    );

    testWidgets(
      'GroupFilesManagerView navigates subfolders and copies direct file-url',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);

        String? copiedClipboard;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedClipboard = (call.arguments as Map)['text']?.toString();
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/groups/onebot_v11/8800/files') {
              if (req.url.queryParameters['folder'] == 'dir_coc') {
                return _okJson({
                  'folders': [],
                  'files': [
                    {
                      'fileId': 'f_sheet',
                      'busid': 102,
                      'name': '车卡.pdf',
                      'size': 2048,
                    },
                  ],
                });
              }
              return _okJson({
                'folders': [
                  {'folderId': 'dir_coc', 'name': '模组资料', 'count': 1},
                ],
                'files': [],
              });
            }
            if (req.url.path == '/api/groups/onebot_v11/8800/file-url') {
              expect(req.url.queryParameters['file_id'], 'f_sheet');
              expect(req.url.queryParameters['busid'], '102');
              return _okJson({'url': 'https://files.example.com/sheet.pdf'});
            }
            return _okJson({});
          }),
        );
        final state = AppState(
          cookieJar: jar,
          api: api,
          ws: CoreWsClient(cookieJar: jar),
          enableWs: false,
        );
        addTearDown(state.dispose);

        await tester.pumpWidget(_wrapApp(
          state,
          const GroupFilesManagerView(
            platform: 'onebot_v11',
            groupId: '8800',
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('模组资料'), findsOneWidget);
        await tester.tap(find.text('模组资料'));
        await tester.pumpAndSettle();

        expect(find.text('车卡.pdf'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('group-file-copy-url-f_sheet')));
        await tester.pumpAndSettle();
        expect(copiedClipboard, 'https://files.example.com/sheet.pdf');
      },
    );
  });
}
