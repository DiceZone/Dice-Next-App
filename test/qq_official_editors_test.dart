import 'dart:convert';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/ws/ws_client.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/extensions/qq_official_editors.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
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

Widget _wrapTestApp(AppState state, Widget child) => ChangeNotifierProvider.value(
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
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

void main() {
  group('Phase 4.2: QQ Official Bot Pure Codec & Validation', () {
    test('qqTextWidth counts CJK/emoji as 2 and ASCII as 1', () {
      expect(qqTextWidth('help'), 4);
      expect(qqTextWidth('跑团帮助'), 8);
      expect(qqTextWidth('骰子12'), 6);
    });

    test('parseQqMenu + serializeQqMenu preserves unknown fields & unknown types', () {
      final raw = {
        'version': 3,
        'menu': {
          'custom_root_ext': 'keep_me',
          'items': [
            {
              'name': '帮助',
              'type': 'send_message',
              'send_message': '.help',
              'extra_item_key': 42,
            },
            {
              'name': '未来类型',
              'type': 'future_action',
              'opaque_payload': {'k': 'v'},
            },
            {
              'name': '开关',
              'type': 'switch',
              'switch': {
                'switch_id': 'ai_mode',
                'default': true,
                'vendor_flag': 'x',
              },
            },
          ],
        },
      };
      final draft = parseQqMenu(raw);
      expect(draft.version, 3);
      expect(draft.items.length, 3);
      draft.items[0].message = '.help coc';

      final serialized = serializeQqMenu(draft);
      final menu = serialized['menu'] as Map<String, dynamic>;
      expect(menu['custom_root_ext'], 'keep_me');
      final items = menu['items'] as List;
      expect((items[0] as Map)['extra_item_key'], 42);
      expect((items[0] as Map)['send_message'], '.help coc');
      // Unknown menu type retains its opaque payload verbatim
      expect((items[1] as Map)['type'], 'future_action');
      expect((items[1] as Map)['opaque_payload'], {'k': 'v'});
      // Switch preserves unknown nested fields
      expect(((items[2] as Map)['switch'] as Map)['vendor_flag'], 'x');
    });

    test('parseQqPanel + serializeQqPanelBody strips version on update and preserves unknown fields', () {
      final raw = {
        'panel_id': 'p_100',
        'scope': 'group',
        'target_type': 'specific',
        'version': 7,
        'group_openids': ['G1', 'G2'],
        'panel': {
          'version': 7,
          'remark': '跑团面板',
          'vendor_meta': 'stay',
          'items': [
            {
              'name': '.r',
              'desc': '掷骰',
              'type': 'command',
              'only_admin': false,
              'custom_badge': 'new',
            },
          ],
        },
      };
      final draft = parseQqPanel(raw);
      expect(draft.id, 'p_100');
      expect(draft.targets, ['G1', 'G2']);
      draft.remark = '更新备注';

      final updateBody = serializeQqPanelBody(draft, create: false);
      final panel = updateBody['panel'] as Map<String, dynamic>;
      expect(panel.containsKey('version'), isFalse);
      expect(panel['vendor_meta'], 'stay');
      expect(panel['remark'], '更新备注');
      expect(((panel['items'] as List).first as Map)['custom_badge'], 'new');

      final targetParams = buildQqPanelTargetParams(
        panelId: draft.id,
        scope: 'group',
        targetType: 'specific',
        op: 'add',
        targets: parseQqTargets('G3, G4\nG3'),
      );
      expect(targetParams, {
        'panelId': 'p_100',
        'op': 'add',
        'groupOpenIds': ['G3', 'G4'],
      });
    });

    test('suggestions stay in the account draft and only accompany direct text or Markdown', () {
      final draft = QqCardComposerDraft(
        mode: 'text', scope: 'c2c', target: 'peer', markdown: '结果', suggestions: ' .r \n\n.help ',
      );
      Map<String, dynamic> body() => buildQqSendMessageParams(draft)['body'] as Map<String, dynamic>;
      expect(validateQqCardDraft(draft), isEmpty);
      expect(body(), {
        'msg_type': 0, 'content': '结果', 'msg_seq': 1,
        'suggest_prompt': [{'text': '.r'}, {'text': '.help'}],
      });
      draft.mode = 'markdown';
      expect(body()['msg_type'], 2);
      expect(body()['suggest_prompt'], hasLength(2));
      expect(draft.copy().suggestions, draft.suggestions);
      draft.suggestions = '🎲' * 20;
      expect(validateQqCardDraft(draft), isEmpty);
      draft.suggestions += '多';
      expect(validateQqCardDraft(draft), isNotEmpty);
      draft.suggestions = '1\n2\n3\n4';
      expect(validateQqCardDraft(draft), isNotEmpty);
      draft.scope = 'group';
      expect(validateQqCardDraft(draft), isEmpty);
      expect(body().containsKey('suggest_prompt'), isFalse);
      draft.scope = 'c2c';
      draft.mode = 'card';
      expect(body().containsKey('suggest_prompt'), isFalse);
      draft.mode = 'text';
      draft.suggestions = ' \n ';
      expect(body().containsKey('suggest_prompt'), isFalse);
    });

    test('card & markdown send payload builder and validator enforce rules', () {
      final card = QqCardComposerDraft(
        mode: 'card',
        scope: 'group',
        target: 'GRP_OPENID',
        title: '跑团公告',
        description: '周五晚八点开团',
        url: 'https://dice.zone/notice',
        picUrl: 'https://cdn.dice.zone/cover.png',
        replyMsgId: 'msg_99',
        msgSeq: 2,
      );
      expect(validateQqCardDraft(card), isEmpty);
      expect(buildQqSendMessageParams(card), {
        'groupId': 'GRP_OPENID',
        'body': {
          'msg_type': 8,
          'card': {
            'type': 'tuwen',
            'content': {
              'title': '跑团公告',
              'description': '周五晚八点开团',
              'url': 'https://dice.zone/notice',
              'pic_url': 'https://cdn.dice.zone/cover.png',
            },
          },
          'msg_seq': 2,
          'msg_id': 'msg_99',
        },
      });
    });
  });

  group('Phase 4.2: QQ Official Bot UI — Draft Isolation, Conflict & Failure Preservation', () {
    testWidgets(
      'isolates card drafts per account, picks material, confirms send & preserves draft on failure',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        var failSend = true;
        final sentRequests = <Map<String, dynamic>>[];

        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/qq-official-actions')) {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              final action = body['action'];
              if (action == 'qq_material_list') {
                return _okJson({
                  'images': [
                    {
                      'image_id': 'img_1',
                      'file_name': 'banner.png',
                      'url': 'https://cdn.dice.zone/banner.png',
                    },
                  ],
                  'next_cursor': '',
                });
              }
              if (action == 'qq_send_message') {
                sentRequests.add(body);
                if (failSend) {
                  return http.Response(
                    jsonEncode({'code': 1, 'message': 'simulated network failure'}),
                    500,
                    headers: {'content-type': 'application/json'},
                  );
                }
                return _okJson({'id': 'sent_1'});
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

        final store = QqAccountDraftStore();
        final adapters = [
          {
            'id': 'qq_bot_a',
            'type': 'qq_official',
            'name': '官机甲',
            'status': 'connected',
          },
          {
            'id': 'qq_bot_b',
            'type': 'qq_official',
            'name': '官机乙',
            'status': 'connected',
          },
        ];

        await tester.pumpWidget(_wrapTestApp(
          state,
          QqOfficialWorkspaceView(
            section: 'qq_card',
            adapters: adapters,
            draftStore: store,
          ),
        ));
        await tester.pumpAndSettle();

        // Fill Account A card draft + pick material image from library
        await tester.enterText(
          find.byKey(const ValueKey('qq-card-title-input')),
          '甲号活动卡',
        );
        await tester.enterText(
          find.byKey(const ValueKey('qq-card-desc-input')),
          '仅发给甲号群',
        );
        await tester.enterText(
          find.byKey(const ValueKey('qq-card-url-input')),
          'https://dice.zone/a',
        );
        await tester.enterText(
          find.byKey(const ValueKey('qq-card-target-input')),
          'GRP_A_123',
        );
        await tester.tap(find.byKey(const ValueKey('qq-card-pick-material-btn')));
        await tester.pumpAndSettle();
        expect(find.text('banner.png'), findsOneWidget);
        await tester.tap(find.text('选用此图'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byKey(const ValueKey('qq-card-pic-input'))).controller?.text,
          'https://cdn.dice.zone/banner.png',
        );

        // Switch to Account B -> draft must be clean & isolated from Account A
        await tester.tap(find.byKey(const ValueKey('qq-official-account-selector')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('官机乙 (qq_bot_b)').last);
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byKey(const ValueKey('qq-card-title-input'))).controller?.text,
          isEmpty,
        );
        await tester.enterText(
          find.byKey(const ValueKey('qq-card-title-input')),
          '乙号草稿',
        );
        await tester.pumpAndSettle();

        // Switch back to Account A -> Account A draft intact!
        await tester.tap(find.byKey(const ValueKey('qq-official-account-selector')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('官机甲 (qq_bot_a)').last);
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byKey(const ValueKey('qq-card-title-input'))).controller?.text,
          '甲号活动卡',
        );

        // Tap Send -> must show confirmation dialog naming bot account & target
        await tester.tap(find.byKey(const ValueKey('qq-card-send-btn')));
        await tester.pumpAndSettle();
        expect(find.text('确认发送 QQ 官方消息'), findsOneWidget);
        expect(find.textContaining('官机甲'), findsWidgets);
        expect(find.textContaining('GRP_A_123'), findsWidgets);

        // Confirm send -> simulated server failure MUST preserve all draft text
        await tester.tap(find.descendant(
          of: find.byType(Dialog),
          matching: find.text('发送消息'),
        ));
        await tester.pumpAndSettle();
        expect(sentRequests.length, 1);
        expect(find.textContaining('草稿内容已完整保留'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byKey(const ValueKey('qq-card-title-input'))).controller?.text,
          '甲号活动卡',
        );
        expect(
          tester.widget<TextField>(find.byKey(const ValueKey('qq-card-pic-input'))).controller?.text,
          'https://cdn.dice.zone/banner.png',
        );

        // Now allow send to succeed
        failSend = false;
        await tester.tap(find.byKey(const ValueKey('qq-card-send-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(
          of: find.byType(Dialog),
          matching: find.text('发送消息'),
        ));
        await tester.pumpAndSettle();
        expect(sentRequests.length, 2);
        expect(find.text('消息已发送'), findsWidgets);
      },
    );

    testWidgets('Menu requires a successful read per account, even after reopening', (tester) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      SharedPreferences.setMockInitialValues({});
      final jar = PersistentCookieJar();
      final reads = <String>[];
      final writes = <String>[];
      var failA = true;
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: MockClient((request) async {
          final account = request.url.pathSegments[2];
          final data = jsonDecode(request.body) as Map<String, dynamic>;
          if (data['action'] == 'qq_get_menu') {
            reads.add(account);
            if (account == 'a' && failA) {
              return http.Response('{"code":1,"message":"read failed"}', 500);
            }
            return _okJson({'menu': {'items': []}, 'version': 1});
          }
          if (data['action'] == 'qq_set_menu') writes.add(account);
          return _okJson({});
        }),
      );
      final state = AppState(
        cookieJar: jar, api: api, ws: CoreWsClient(cookieJar: jar), enableWs: false,
      );
      addTearDown(state.dispose);
      final store = QqAccountDraftStore();
      final save = find.byKey(const ValueKey('qq-menu-save-btn'));
      final add = find.byKey(const ValueKey('qq-menu-add-btn'));
      Future<void> open(String account) async {
        await tester.pumpWidget(_wrapTestApp(state, QqMenuEditorSection(
          key: ValueKey(account), accountName: account, adapterId: account,
          draftStore: store,
        )));
        await tester.pumpAndSettle();
      }

      await open('a');
      expect(store.menuDrafts, isEmpty);
      expect(tester.widget<V2Button>(add).onPressed, isNull);
      expect(tester.widget<V2Button>(save).onPressed, isNull);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      await open('b');
      expect(tester.widget<V2Button>(save).onPressed, isNotNull);
      await open('a');
      expect(reads, ['a', 'b', 'a']);
      expect(tester.widget<V2Button>(save).onPressed, isNull);
      failA = false;
      await tester.tap(find.byKey(const ValueKey('qq-menu-refresh-btn')));
      await tester.pumpAndSettle();
      expect(store.menuBaselines['a']?.items, isEmpty);
      expect(tester.widget<V2Button>(add).onPressed, isNotNull);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(writes, ['a']);
    });

    testWidgets(
      'Menu editor detects concurrent remote version change before overwriting',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        var remoteVersion = 1;
        var setCalls = 0;

        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            if (body['action'] == 'qq_get_menu') {
              return _okJson({
                'version': remoteVersion,
                'menu': {
                  'items': [
                    {
                      'name': '帮助',
                      'type': 'send_message',
                      'send_message': '.help',
                    },
                  ],
                },
              });
            }
            if (body['action'] == 'qq_set_menu') {
              setCalls++;
              return _okJson({});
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

        final store = QqAccountDraftStore();
        await tester.pumpWidget(_wrapTestApp(
          state,
          QqOfficialWorkspaceView(
            section: 'qq_menu',
            adapters: const [
              {
                'id': 'qq_bot_a',
                'type': 'qq_official',
                'name': '官机甲',
                'status': 'connected',
              },
            ],
            draftStore: store,
          ),
        ));
        await tester.pumpAndSettle();

        // Simulate concurrent WebUI edit incrementing remote version
        remoteVersion = 2;
        await tester.tap(find.byKey(const ValueKey('qq-menu-save-btn')));
        await tester.pumpAndSettle();

        // Conflict dialog appears and qq_set_menu was NOT invoked
        expect(setCalls, 0);
        expect(find.byType(Dialog), findsOneWidget);
      },
    );

    testWidgets(
      'Menu, Panel, and Card editors show side-by-side preview on wide screens and separate preview sheet on mobile without losing drafts',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async => _okJson({
                'panels': const [],
                'items': const [],
                'menu': {'items': const []},
              })),
        );
        final state = AppState(
          cookieJar: jar,
          api: api,
          ws: CoreWsClient(cookieJar: jar),
          enableWs: false,
        );
        addTearDown(state.dispose);

        final store = QqAccountDraftStore();
        const adapters = [
          {
            'id': 'qq_bot_a',
            'type': 'qq_official',
            'name': '官机甲',
            'status': 'connected',
          },
        ];

        // 1. Wide Card editor: side-by-side edit + preview
        await tester.pumpWidget(_wrapTestApp(
          state,
          QqOfficialWorkspaceView(
            section: 'qq_card',
            adapters: adapters,
            draftStore: store,
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('editor-preview-split')), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('qq-card-title-input')),
          '周末跑团通知',
        );
        await tester.pumpAndSettle();

        // 2. Narrow mobile (390dp): separate preview entry -> opens preview sheet -> closes with draft intact!
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('editor-preview-split')), findsNothing);
        final openPreview = find.byKey(const ValueKey('editor-open-preview'));
        expect(openPreview, findsOneWidget);

        await tester.ensureVisible(openPreview);
        await tester.tap(openPreview);
        await tester.pumpAndSettle();
        expect(find.text('周末跑团通知'), findsWidgets);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('qq-card-title-input')))
              .controller
              ?.text,
          '周末跑团通知',
        );

        // 3. Wide Panel editor: creating a panel shows live side-by-side panel preview
        tester.view.physicalSize = const Size(1100, 900);
        await tester.pumpWidget(_wrapTestApp(
          state,
          QqOfficialWorkspaceView(
            section: 'qq_panel',
            adapters: adapters,
            draftStore: store,
          ),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('qq-panel-create-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('editor-preview-split')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
