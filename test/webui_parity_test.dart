// Pages and forms that mirror the WebUI: what they send must be what the core
// accepts, and what they show must be translated.
import 'dart:convert';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/data/group_persona_picker.dart';
import 'package:dice_next_app/pages/extensions/deck_editor.dart';
import 'package:dice_next_app/pages/extensions/module_details.dart';
import 'package:dice_next_app/pages/extensions/modules_rules_decks_pages.dart';
import 'package:dice_next_app/pages/extensions/replies_editors.dart';
import 'package:dice_next_app/pages/extensions/rule_pack_form.dart';
import 'package:dice_next_app/pages/extensions/rule_share_pages.dart';
import 'package:dice_next_app/pages/legacy_import_page.dart';
import 'package:dice_next_app/pages/notice_webhook_editor.dart';
import 'package:dice_next_app/pages/project_info_pages.dart';
import 'package:dice_next_app/pages/settings_cloud_mcp_views.dart';
import 'package:dice_next_app/pages/settings_ops_views.dart';
import 'package:dice_next_app/pages/sso_settings_page.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';
import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _Sent = ({String method, String path, dynamic body});

http.Response _ok(dynamic data) => http.Response.bytes(
      utf8.encode(jsonEncode({'code': 0, 'message': 'ok', 'data': data})),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Future<List<_Sent>> _pump(
  WidgetTester tester,
  Widget page,
  Map<String, dynamic> replies, {
  bool scroll = true,
  String baseUrl = 'http://127.0.0.1:18088',
  int? apiLevel,
}) async {
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final jar = PersistentCookieJar(prefs: prefs);
  final sent = <_Sent>[];
  final api = CoreApiClient(
    baseUrl: baseUrl,
    cookieJar: jar,
    httpClient: MockClient((req) async {
      if (req.method != 'GET') {
        sent.add((
          method: req.method,
          path: req.url.path,
          body: req.body.isEmpty ? null : jsonDecode(req.body),
        ));
      }
      if (apiLevel != null && req.url.path == '/api/system/status') {
        return _ok({'status': 'ok', 'version': '9.9.9', 'api_level': apiLevel});
      }
      final reply = replies['${req.method} ${req.url.path}'];
      return _ok(reply ?? <String, dynamic>{});
    }),
  );
  final state = AppState(
    api: api,
    ws: CoreWsClient(cookieJar: jar),
    cookieJar: jar,
    enableWs: false,
  );
  addTearDown(state.dispose);
  if (apiLevel != null) await state.refreshCoreMeta();
  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: AppTheme.light(),
        locale:
            const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [
          Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) => StudioSettingsNavScope(
              isDesktop: true,
              pushPage: ({required title, required builder, trailingBuilder}) =>
                  Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (c) =>
                      Scaffold(body: SingleChildScrollView(child: builder(c))),
                ),
              ),
              popPage: () => Navigator.of(context).pop(),
              popCount: (_) {},
              child: scroll ? SingleChildScrollView(child: page) : page,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return sent;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppLocalizations.preloadAll();
  });

  group('Webhook notice', () {
    test('keeps an edited body, and drops the secret on a type change', () {
      final draft = NoticeWebhookDraft({
        'kind': 'webhook',
        'url': 'https://example.com/hook',
        'profile': 'dingtalk',
        'sign_secret': 'fixture',
        'body_template': {
          'msgtype': 'markdown',
          'markdown': {'text': '{{message}}'},
        },
        'extra': 1,
      });
      addTearDown(draft.dispose);
      var saved = draft.build().channel!;
      expect(saved['body_template'], {
        'msgtype': 'markdown',
        'markdown': {'text': '{{message}}'},
      });
      expect(saved['sign_secret'], 'fixture');
      expect(saved['extra'], 1);

      draft.selectProfile('wecom');
      saved = draft.build().channel!;
      expect(saved['profile'], 'wecom');
      expect(saved.containsKey('sign_secret'), isFalse);
      expect(saved.containsKey('body_template'), isFalse);
    });

    test('names what the core would refuse', () {
      final draft = NoticeWebhookDraft(const {});
      addTearDown(draft.dispose);
      expect(draft.build().error, 'invalid_webhook');
      draft.url.text = 'https://example.com/hook';
      expect(draft.build().error, isNull);
      draft.body.text = '{"text": "{{unknown_name}}"}';
      expect(draft.build().error, 'invalid_body');
      draft.body.text = '{"text": "{{message}}"}';
      draft.headers.text = '[]';
      expect(draft.build().error, 'invalid_headers');
    });
  });

  group('Rule pack', () {
    final pack = {
      'name': 'demo',
      'fullName': '示例规则',
      'version': '2.0',
      'set': {
        'diceSides': 20,
        'keys': ['demo', 'dm'],
        'keep': true,
      },
      'alias': {
        'str': ['力量', 'STR'],
      },
      'defaults': {'力量': 10},
      'commands': {
        'alias': {'ra': 'rc'},
        'disable': ['sc'],
        'add': {
          'hit': {'output': '{roll:1d20}', 'help': '命中'},
        },
      },
      'unknownField': {'x': 1},
    };

    test('the form keeps fields it does not show', () {
      final out = RulePackForm.fromJson(pack).toJson();
      expect(out['unknownField'], {'x': 1});
      expect(out['name'], 'demo');
      expect(out['version'], '2.0');
      expect(out['set'], {
        'diceSides': 20,
        'keys': ['demo', 'dm'],
        'keep': true,
      });
      expect(out['alias'], isNull);
      expect(out['defaults'], isNull);
      expect(out['attributes'], [
        {'name': 'str', 'alias': ['力量', 'STR'], 'value': 10},
      ]);
      expect((out['commands'] as Map)['alias'], {'ra': 'rc'});
      expect((out['commands'] as Map)['disable'], ['sc']);
      expect(((out['commands'] as Map)['add'] as Map)['hit'], {
        'output': '{roll:1d20}',
        'help': '命中',
      });
    });

    test('every field of the current format survives a round trip', () {
      final source = {
        'name': 'adv', 'fullName': '冒险', 'version': '1.2.0', 'author': '希亚', 'description': '说明', 'extends': 'none',
        'set': {'keys': ['adv', '冒险'], 'diceSides': 20, 'tip': '开始'},
        'script': 'func f(x) { return x }',
        'attributes': [
          {'name': '力量', 'alias': ['str'], 'group': '六维', 'value': 10, 'create': '4d6kh3', 'future': 1},
          {'name': '体力', 'value': '力量*2', 'max': '力量*2', 'show': '{体力}', 'hidden': true},
        ],
        'check': {
          'dice': '1d20', 'bonus': '2d20kh1', 'penalty': '2d20kl1', 'total': '出目 + 技能', 'dc': '10',
          'levels': [
            {'name': '成功', 'when': '结果 >= 难度', 'grade': 'success', 'text': '好'},
            {'name': '失败', 'grade': 'failure'},
          ],
          'reply': '{过程}', 'commands': ['检定'], 'future': 2,
        },
        'sn': {'a': '{nick}', 'b': 'HP{体力}'},
        'commands': {
          'add': {'冲刺': {'script': '{敏捷}', 'help': '移动'}, '旧式': '{敏捷}'},
          'alias': {'攻击': 'ra 力量'},
          'disable': ['sc'],
        },
        'entries': {'掩体': '+2'}, 'help': {'冒险': '说明'}, 'decks': {'签': ['上', '下']},
        'texts': {'dice.roll.result': '{res}'},
        'create': {'hero': {'力量': '18'}},
      };
      expect(RulePackForm.fromJson(source).toJson(), source);
      expect(RulePackForm.fromJson({'name': 'x', 'sn': '{nick}'}).toJson()['sn'], '{nick}');
    });

    test('the attribute table is editable as text without losing settings', () {
      final rows = RulePackForm.fromJson({
        'attributes': [
          {'name': '力量', 'alias': ['str'], 'group': '六维', 'value': 10, 'create': '4d6kh3'},
          {'name': '侦查', 'group': '技能'},
        ],
      }).attributes;
      expect(ruleAttributesToText(rows), '[六维]\n力量 = 10 | str\n\n[技能]\n侦查');
      final edited = ruleAttributesFromText('[六维]\n力量 = 12 | str, 臂力\n【技能】\n聆听＝力量/2', rows);
      expect([for (final r in edited) (r.name, r.group, r.value, r.alias, r.create)], [
        ('力量', '六维', '12', 'str, 臂力', '4d6kh3'),
        ('聆听', '技能', '力量/2', '', ''),
      ]);
    });

    test('test attributes accept the usual ways of writing them', () {
      expect(ruleTestAttributes('力量50, 敏捷=60；hp:-3'), {'力量': 50, '敏捷': 60, 'hp': -3});
    });

    testWidgets('an older core only offers the source of a pack', (tester) async {
      final sent = await _pump(
        tester,
        RulePackEditorPage(file: 'demo.json', onSaved: () async {}),
        {
          'GET /api/rules/file': {'content': jsonEncode(pack)},
        },
        apiLevel: 9,
      );
      expect(find.byKey(const ValueKey('rule-tabs')), findsNothing);
      expect(find.byKey(const ValueKey('rule-source')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('rule-save')));
      await tester.pumpAndSettle();
      final save = sent.singleWhere((s) => s.path == '/api/rules/save');
      expect(jsonDecode(save.body['content'] as String), pack);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a new rule starts from a starter and does not overwrite',
        (tester) async {
      final sent = await _pump(
        tester,
        RulePackEditorPage(onSaved: () async {}),
        {
          'GET /api/rules/starters': {
            'starters': [
              {'kind': 'blank', 'content': jsonEncode(pack)},
            ],
          },
          'POST /api/rules/inspect': {'kind': 'rule', 'file': 'demo.json', 'exists': false},
        },
        apiLevel: 10,
      );
      await tester.tap(find.byIcon(LucideIcons.dices));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rule-save')));
      await tester.pumpAndSettle();
      final save = sent.singleWhere((s) => s.path == '/api/rules/upload');
      expect(save.body['filename'], 'demo.json');
      expect(save.body['overwrite'], isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('an import shows what it contains before it is stored',
        (tester) async {
      var done = false;
      final sent = await _pump(
        tester,
        RuleImportPage(onImported: () => done = true),
        {
          'POST /api/rules/inspect': {
            'kind': 'rule',
            'file': 'demo.json',
            'content': '{}',
            'exists': true,
            'currentVersion': '1.0',
            'rule': {
              'name': 'demo', 'fullName': '示例规则', 'keys': ['demo'], 'commands': ['冲刺'], //
            },
            'problems': <Object>[],
          },
        },
        apiLevel: 10,
      );
      await tester.enterText(find.byKey(const ValueKey('rule-import-text')), 'DNRULE1.x');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('rule-import-next')));
      await tester.pumpAndSettle();
      expect(sent.map((s) => s.path), ['/api/rules/inspect']);
      expect(find.text('示例规则'), findsOneWidget);
      expect(find.text('.冲刺'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('rule-import-confirm')));
      await tester.pumpAndSettle();
      expect(sent.last.path, '/api/rules/upload');
      expect(sent.last.body['overwrite'], isTrue);
      expect(done, isTrue);
    });

    testWidgets('opens a pack as a form and saves the same file',
        (tester) async {
      final sent = await _pump(
        tester,
        RulePackEditorPage(file: 'demo.json', onSaved: () async {}),
        {
          'GET /api/rules/file': {'content': jsonEncode(pack)},
        },
        apiLevel: 10,
      );
      expect(find.text('示例规则'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('rule-save')));
      await tester.pumpAndSettle();
      final save = sent.singleWhere((s) => s.path == '/api/rules/save');
      expect(save.method, 'PUT');
      expect(save.body['file'], 'demo.json');
      expect(
        (jsonDecode(save.body['content'] as String) as Map)['unknownField'],
        {'x': 1},
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the list has compatible rules and hides bundle contents',
        (tester) async {
      await _pump(
        tester,
        const RulesPage(),
        {
          'GET /api/rules': {
            'packs': [
              {
                'file': 'demo.json',
                'name': 'demo',
                'fullName': '示例规则',
                'enabled': true,
                'aliasGroups': 3,
                'computedCount': 2,
                'manualCount': 1,
              },
              {'file': 'inner.json', 'name': '包内规则', 'ownerBundle': 'b'},
            ],
          },
          'GET /api/plugins/js': {
            'items': [
              {'name': 'seal-x', 'file': 'x.js', 'ruleCompat': true, 'enabled': true},
              {'name': 'plain', 'file': 'y.js', 'enabled': true},
            ],
          },
        },
        scroll: false,
      );
      expect(find.text('示例规则'), findsOneWidget);
      expect(find.text('包内规则'), findsNothing);
      expect(find.text('seal-x'), findsOneWidget);
      expect(find.text('plain'), findsNothing);
    });
  });

  testWidgets('plugin settings are typed and only changes are sent',
      (tester) async {
    List<Map<String, dynamic>>? items;
    await _pump(
      tester,
      PluginConfigPage(
        configs: const [
          {'ext': 'e', 'key': '开关', 'type': 'bool', 'value': '0'},
          {'ext': 'e', 'key': '次数', 'type': 'int', 'value': '3'},
          {'ext': 'e', 'key': '台词', 'type': 'template', 'value': '["a","b"]'},
        ],
        onSave: (v) async => items = v,
      ),
      const {},
    );
    await tester.tap(find.byKey(const ValueKey('plugin-config-开关')));
    await tester.enterText(
      find.byKey(const ValueKey('plugin-config-台词')),
      'a\n\nc',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plugin-config-save')));
    await tester.pumpAndSettle();
    expect(items, [
      {'ext': 'e', 'key': '开关', 'value': '1'},
      {'ext': 'e', 'key': '台词', 'value': '["a","c"]'},
    ]);
  });

  testWidgets('match test explains skipped rules in words', (tester) async {
    await _pump(tester, const StructuredReplyMatchTester(), {
      'POST /api/replies/test': {
        'matched': false,
        'ruleId': null,
        'reply': '请稍后再试',
        'notice': true,
        'noticeRuleId': 7,
        'candidates': [
          {
            'id': 7,
            'priority': 5,
            'matchType': 'keyword',
            'matchContent': '早安',
            'prob': 100,
            'cooldownSec': 60,
          },
        ],
        'skipped': [
          {'id': 7, 'reason': 'cooldown'},
        ],
      },
    });
    await tester.enterText(find.byType(TextField).first, '早安');
    await tester.tap(find.byIcon(LucideIcons.play));
    await tester.pumpAndSettle();
    expect(find.text('请稍后再试'), findsOneWidget);
    expect(find.text('冷却中'), findsOneWidget);
    expect(find.textContaining('完全匹配'), findsOneWidget);
    expect(find.text('true'), findsNothing);
    expect(find.textContaining('reason'), findsNothing);
  });

  group('MCP', () {
    const now = 1800000000;
    final settings = {
      'enabled': true,
      'allow_remote': false,
      'allowed_hosts': [],
      'allowed_origins': [],
      'protocol_versions': ['2025-06-18'],
      'server_time': now,
      'usage_available': false,
      'restored_access_reset': true,
      'grants': [
        {
          'id': 'g1',
          'name': '即将到期',
          'enabled': true,
          'expires_at': now + 86400,
          'tools': ['roll_dice'],
        },
        {
          'id': 'g2',
          'name': '已过期',
          'enabled': true,
          'expires_at': now - 1,
          'tools': ['search_help'],
        },
      ],
    };

    testWidgets('grant states use the server clock and are translated',
        (tester) async {
      final sent = await _pump(
        tester,
        const McpSettingsView(),
        {'GET /api/system/mcp': settings},
      );
      expect(find.text('7 天内到期'), findsOneWidget);
      expect(find.text('已过期'), findsWidgets);
      expect(find.textContaining('调用记录暂不可读'), findsNWidgets(2));
      expect(find.textContaining('备份恢复后'), findsOneWidget);

      // Both destructive actions ask first.
      await tester.tap(find.byTooltip('重新生成凭据').first);
      await tester.pumpAndSettle();
      expect(find.text('重新生成此凭据？'), findsOneWidget);
      expect(sent, isEmpty);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
    });
  });

  group('Legacy import', () {
    test('a report with failures is not a complete import', () {
      expect(LegacyMigration.read({'ok': true, 'complete': true}).status,
          'complete');
      expect(LegacyMigration.read({'ok': true}).status, 'partial');
      final view = LegacyMigration.read({
        'ok': true,
        'complete': true,
        'diagnostics': [
          {'name': 'a.json', 'status': 'success'},
          {'name': 'b.json', 'status': 'failed', 'reason': '格式错误'},
        ],
        'errors': [
          {'stage': 'decks', 'reason': '格式错误'},
        ],
      });
      expect(view.status, 'failed');
      expect(view.details.map((d) => d.name), ['b.json', 'a.json']);
    });

    test('uploads a ZIP in order without changing the binary body', () async {
      final file = Uint8List(4194305)..last = 255;
      final offsets = <String>[];
      final progress = <int>[];
      final api = CoreApiClient(
        baseUrl: 'http://localhost:18088',
        cookieJar: PersistentCookieJar(),
        httpClient: MockClient((request) async {
          expect(request.url.path, '/api/legacy/archive');
          expect(request.url.queryParameters['size'], '${file.length}');
          offsets.add(request.url.queryParameters['offset']!);
          if (offsets.length == 1) {
            expect(request.bodyBytes.length, 4194304);
            expect(request.headers['X-Upload-Id'], isNull);
          } else {
            expect(request.headers['X-Upload-Id'], 'test-id');
            expect(request.bodyBytes, [255]);
          }
          return _ok({'upload_id': 'test-id'});
        }),
      );
      final id = await uploadLegacyArchive(
        api, XFile.fromData(file, name: 'dice.zip'), file.length, progress.add,
      );
      expect(id, 'test-id');
      expect(offsets, ['0', '4194304']);
      expect(progress.last, 100);
    });

    for (final level in [10, 11]) {
      testWidgets('archive buttons and directory import on API $level', (tester) async {
        await _pump(tester, LegacyImportPage(onImported: () async {}), {}, apiLevel: level);
        expect(find.byKey(const ValueKey('legacy-import-dir')), findsOneWidget);
        for (final kind in ['dice', 'seal']) {
          final row = tester.widget<StudioGroupedRow>(find.byKey(ValueKey('legacy-import-zip-$kind')));
          expect(row.onTap != null, level >= 11);
          expect(row.title, contains('压缩包'));
        }
      });
    }

    testWidgets('shows the report and sends the chosen session',
        (tester) async {
      final sent = await _pump(
        tester,
        LegacyImportPage(onImported: () async {}),
        {
          'POST /api/legacy/import': {
            'ok': true,
            'cards': 12,
            'diagnostics': [
              {'name': 'x.lua', 'status': 'disabled', 'reason': '需要确认'},
            ],
            'sessionConfirmations': [
              {
                'key': '0123456789abcdef',
                'file': 'log.json',
                'name': '旧团',
                'candidates': [
                  {'id': 'legacy-1', 'code': 'A1', 'name': '早期导入'},
                ],
              },
            ],
          },
        },
      );
      await tester.tap(find.byKey(const ValueKey('legacy-import-start')));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(find.text('请输入数据目录或备份压缩包的路径'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('legacy-import-dir')),
        'D:/Dice',
      );
      await tester.tap(find.byKey(const ValueKey('legacy-import-start')));
      await tester.pumpAndSettle();
      expect(find.text('已导入，仍有待确认项'), findsOneWidget);
      expect(find.text('已导入但停用'), findsOneWidget);
      expect(find.text('旧团 · log.json'), findsOneWidget);
      expect(sent.single.body['dir'], 'D:/Dice');
      expect(sent.single.body['session_mappings'], isEmpty);
    });

    testWidgets('shows what a SealDice import brought in', (tester) async {
      await _pump(tester, LegacyImportPage(onImported: () async {}), {
        'POST /api/legacy/import': {
          'ok': true,
          'source': 'seal',
          'cards': 3,
          'variables': 41,
          'shortcuts': 7,
          'images': {'success': 23},
        },
      });
      await tester.enterText(find.byKey(const ValueKey('legacy-import-dir')), 'D:/SealDice');
      await tester.tap(find.byKey(const ValueKey('legacy-import-start')));
      await tester.pumpAndSettle();
      final summary = find.textContaining('41');
      expect(summary, findsWidgets);
      expect(tester.widget<Text>(summary.first).data, allOf(contains('23'), contains('7')));
    });
  });

  testWidgets('schedules can be disabled together', (tester) async {
    final sent = await _pump(tester, const SchedulesSettingsView(), {
      'GET /api/schedules': [
        for (final id in [1, 2, 3])
          {'id': id, 'name': '任务$id', 'enabled': true, 'action': 'send'},
      ],
    });
    await tester.tap(find.byKey(const ValueKey('schedule-select')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('任务1'));
    await tester.tap(find.text('任务3'));
    await tester.pumpAndSettle();
    expect(find.text('已选择 2 项'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('schedule-batch-disable')));
    await tester.pumpAndSettle();
    expect(sent.map((s) => '${s.method} ${s.path} ${s.body}'), [
      'PUT /api/schedules/1 {enabled: false}',
      'PUT /api/schedules/3 {enabled: false}',
    ]);
    expect(find.byType(Checkbox), findsNothing);
  });

  group('Deck editor', () {
    const content = '{"_title":"t","天气":["晴","雨"],"权重":[{"w":1}]}';

    testWidgets('saves the open group, keeps the rest and reloads decks',
        (tester) async {
      final dirty = ValueNotifier(false);
      addTearDown(dirty.dispose);
      final sent = await _pump(
        tester,
        DeckEditorPage(filename: 'w.json', dirty: dirty, onSaved: () async {}),
        {
          'GET /api/decks/file': {'content': content},
        },
      );
      expect(dirty.value, isFalse);
      await tester.enterText(find.byKey(const ValueKey('deck-entry-1')), '雪');
      await tester.pumpAndSettle();
      expect(dirty.value, isTrue);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(
        [for (final s in sent) '${s.method} ${s.path}'],
        ['PUT /api/decks/file', 'POST /api/decks/reload'],
      );
      final body = sent.first.body as Map;
      expect(body['filename'], 'w.json');
      expect(jsonDecode(body['content'] as String), {
        '_title': 't',
        '天气': ['晴', '雪'],
        '权重': [
          {'w': 1},
        ],
      });
      expect(dirty.value, isFalse);
    });

    testWidgets('never sends a deck that is not valid JSON', (tester) async {
      final dirty = ValueNotifier(false);
      addTearDown(dirty.dispose);
      final sent = await _pump(
        tester,
        DeckEditorPage(filename: 'w.json', dirty: dirty, onSaved: () async {}),
        {
          'GET /api/decks/file': {'content': '{broken'},
        },
      );
      await tester.enterText(find.byType(TextField).first, '{still broken');
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
    });
  });

  testWidgets('a group persona names what it inherits', (tester) async {
    await _pump(tester, const SizedBox(), const {});
    final context = tester.element(find.byType(Scaffold));
    const personas = [
      {'id': 3, 'name': '希亚'},
    ];
    String name(Map<String, dynamic> info) =>
        GroupPersonaState(personas, info).inheritedName(context);
    expect(name({'globalId': 3}), '希亚');
    expect(name({'adapterDefaultId': 3, 'globalId': 0}), '希亚');
    // The account default wins over the pool; without one the pool decides.
    const pool = [
      {'personaId': 3, 'weight': 2},
    ];
    expect(name({'adapterDefaultId': 3, 'pool': pool}), '希亚');
    expect(name({'globalId': 0, 'pool': pool}), isNot('希亚'));
    expect(name({'globalId': 0}), isNot('希亚'));
  });

  group('Backups', () {
    const replies = {
      'GET /api/backup/list': [
        {'name': 'a.zip', 'automatic': true, 'size': 10, 'created': 1766000000},
      ],
      'GET /api/backup/config': {
        'enabled': true,
        'schedule': 'daily',
        'dailyTime': '03:00',
        'keepDays': 90,
      },
    };

    testWidgets('OpenOPQ is a separate manual and scheduled choice', (tester) async {
      final sent = await _pump(tester, const BackupSettingsView(), {
        ...replies,
        'GET /api/backup/config': {'enabled': true, 'openopqAvailable': true},
      });
      final login = find.byKey(const ValueKey('backup-openopq'));
      await tester.tap(find.text('备份内容'));
      await tester.pumpAndSettle();
      expect(tester.widget<V2Switch>(login).value, isFalse);
      await tester.tap(login);
      await tester.pumpAndSettle();
      expect(sent.single.path, '/api/backup/config');
      expect(sent.single.body['selection']['openopq'], isTrue);
      Navigator.of(tester.element(login)).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('立即备份到服务器'));
      await tester.pumpAndSettle();
      expect(tester.widget<V2Switch>(login).value, isTrue);
      await tester.tap(login);
      await tester.pumpAndSettle();
      final create = find.text('开始备份（已选 17 项）');
      await tester.ensureVisible(create);
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(sent.last.path, '/api/backup/create');
      expect(sent.last.body['selection']['openopq'], isFalse);
      expect(sent.last.body['selection']['coreDatabase'], isTrue);
    });

    testWidgets('hides OpenOPQ on older cores or without built-in login', (tester) async {
      final sent = await _pump(tester, const BackupSettingsView(), replies);
      expect(find.text('选择本次范围 (17/17)'), findsOneWidget);
      await tester.tap(find.text('备份内容'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('backup-openopq')), findsNothing);
      await tester.tap(find.text('全选'));
      await tester.pumpAndSettle();
      expect(sent.single.body['selection']['openopq'], isFalse);
    });

    testWidgets('deleting one needs a confirmation', (tester) async {
      final sent = await _pump(tester, const BackupSettingsView(), replies);
      expect(find.textContaining('90'), findsWidgets);
      await tester.tap(find.byTooltip('删除此备份'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(find.byTooltip('删除此备份'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(sent.single.method, 'DELETE');
      expect(sent.single.path, '/api/backup/a.zip');
    });
  });

  testWidgets('deleting a schedule needs a confirmation', (tester) async {
    final sent = await _pump(tester, const SchedulesSettingsView(), {
      'GET /api/schedules': [
        {'id': 1, 'name': '任务1', 'enabled': true, 'action': 'send'},
      ],
    });
    await tester.tap(find.byTooltip('删除定时任务'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect('${sent.single.method} ${sent.single.path}', 'DELETE /api/schedules/1');
  });

  testWidgets('an upgrade report explains issues in words', (tester) async {
    final report = LegacyTextReport.read({
      'appliedAt': '2026-12-01',
      'items': [
        {
          'source': 'strA',
          'target': 'coc.a',
          'status': 'partial',
          'issues': ['unavailable variable: nick', 'unclosed template brace'],
        },
        {'source': 1, 'target': 'x', 'status': 'active'},
      ],
    })!;
    expect(report.items, hasLength(1));
    expect(LegacyTextReport.read({'items': const []}), isNull);
    await _pump(
      tester,
      LegacyTextReportView(report: report, filename: 'r.json'),
      const {},
    );
    expect(find.text('strA → coc.a'), findsOneWidget);
    expect(find.textContaining('unavailable'), findsNothing);
    expect(find.textContaining('unclosed'), findsNothing);
    expect(find.textContaining('nick'), findsOneWidget);
  });

  group('Third-party sign-in settings', () {
    Map<String, dynamic> replies(List<String> uris) => {
          'GET /api/auth/sso/config': {
            'bdc': {'enabled': false, 'redirect_uris': uris, 'has_key': true},
            'providers': [
              {
                'id': 'github',
                'name': 'GitHub',
                'issuer': 'https://id.example.com',
                'client_id': 'cid',
                'has_secret': true,
                'scopes': 'openid',
                'enabled': true,
                'logo': '',
                'logo_url': '',
                'bindings': [
                  {'sub': 's1', 'label': '希亚', 'bound_at': '2026-12-01'},
                ],
              },
            ],
            'callback_path': '/api/auth/sso/callback',
            'session_hours': 24,
          },
        };

    testWidgets('registers the HTTPS address the App uses', (tester) async {
      final sent = await _pump(
        tester,
        const SsoSettingsPage(),
        replies(const []),
        baseUrl: 'https://panel.example.com',
      );
      expect(
        find.text('https://panel.example.com/api/auth/sso/callback'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('sso-bdc')));
      await tester.pumpAndSettle();
      expect(sent.single.path, '/api/auth/sso/bdc');
      expect(sent.single.body, {
        'enabled': true,
        'base': 'https://panel.example.com',
      });
    });

    testWidgets('cannot be enabled over plain HTTP', (tester) async {
      final sent = await _pump(
        tester,
        const SsoSettingsPage(),
        replies(const []),
      );
      expect(find.text('第三方登录仅支持通过 HTTPS 访问的后台。'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sso-bdc')));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
    });

    testWidgets('switching a provider off keeps its other fields',
        (tester) async {
      final sent = await _pump(
        tester,
        const SsoSettingsPage(),
        replies(const []),
        baseUrl: 'https://panel.example.com',
      );
      await tester.tap(find.text('GitHub'));
      await tester.pumpAndSettle();
      expect(find.text('希亚'), findsOneWidget);
      // This core does not say it can return to an App.
      await tester.tap(find.byKey(const ValueKey('sso-bind')));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(find.byType(V2Switch).last);
      await tester.pumpAndSettle();
      expect('${sent.single.method} ${sent.single.path}',
          'PUT /api/auth/sso/providers/github');
      expect(sent.single.body, {
        'name': 'GitHub',
        'issuer': 'https://id.example.com',
        'client_id': 'cid',
        'scopes': 'openid',
        'logo_url': '',
        'enabled': false,
      });
      await tester.tap(find.text('解除绑定'));
      await tester.pumpAndSettle();
      expect(sent, hasLength(1));
      await tester.tap(find.text('解除绑定').last);
      await tester.pumpAndSettle();
      expect(sent.last.path, '/api/auth/sso/providers/github/bindings');
      expect(sent.last.body, {'sub': 's1'});
    });
  });

  test('roadmap follows the WebUI parser', () {
    final map = Roadmap.parse('''
# 开发计划
## ✅ 已完成功能摘要
| 状态 | 功能 | 说明 |
| --- | --- | --- |
| ✅ | **掷骰** | `.r` |
| ✅ | 日志 | [文档](https://example.com) |
## 进行中与计划中
| 状态 | 功能 | 说明 |
| :--- | --- | --- |
| ⬜ | 地图 | |
## 其他
**第一梯队**
- [x] 甲
- [ ] 乙
''');
    expect((map.done, map.total), (2, 3));
    expect(map.tables.first.completedSummary, isTrue);
    expect(map.tables.first.rows, [
      ['✅', '掷骰', '.r'],
      ['✅', '日志', '文档'],
    ]);
    expect(map.sections.single.items.first.label, '第一梯队');
    expect(map.sections.single.items.map((i) => i.done), [true, false]);
  });

  test('release notes keep the user-facing part only', () {
    final notes = parseReleaseNotes({
      'schema': 1,
      'releases': [
        {'tag_name': 'v3.1.0', 'draft': true, 'body': 'x'},
        {
          'tag_name': 'v3.0.5',
          'published_at': '2026-12-20T01:02:03Z',
          'body': '## 更新\r\n- **修复** `更新` 失败\n## 源码与完整比较\nabc',
        },
        {'tag_name': 'nightly', 'body': 'x'},
      ],
    });
    expect(notes.single.tag, 'v3.0.5');
    expect(notes.single.date, '2026-12-20');
    expect(notes.single.notes, '更新\n- 修复 更新 失败');
  });
}
