import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/extensions/commands_personas_editors.dart';
import 'package:dice_next_app/pages/extensions/replies_commands_help_pages.dart';
import 'package:dice_next_app/pages/extensions/template_simulation.dart';
import 'package:dice_next_app/pages/extensions/template_variables.dart';
import 'package:flutter_math_fork/flutter_math.dart' show Math;
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/ws/ws_client.dart';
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
  test(
    'Capture slots and inherited outcome metadata stay command-specific',
    () {
      expect(replyCaptureSlots([('regex', '('), ('prefix', 'hi')]), 2);
      expect(replyCaptureSlots([('regex', r'(a)(?:b)(c)')]), 3);
      expect(replyCaptureSlots([('keyword', 'hey')]), 0);
      const key = 'dice.outcome.bonus.hard';
      const standard = 'dice.outcome.standard.hard';
      final index = templateMetadata(
        [
          {
            'replies': [
              {
                'key': key,
                'vars': [
                  {'name': 'loss', 'desc': '扣除值'},
                ],
              },
            ],
          },
        ],
        [
          {
            'key': key,
            'outcome': {'family': 'bonus', 'grade': 'hard'},
            'fallbackKeys': [standard],
          },
          {'key': standard, 'default': ''},
        ],
      );
      expect(variableSearchText(index[key]), contains('{loss} 扣除值'));
      final source = inheritedTemplate(
        key,
        index,
        (slot) => slot == standard
            ? (key: slot, value: '**{nick}**', format: 'markdown', detail: null)
            : null,
      );
      expect(source?.key, standard);
      expect(source?.format, 'markdown');
      expect(TemplateSimulation.parse({'preview': {}}), isNull);
    },
  );

  testWidgets(
    'Variable insertion and simulated preview preserve grade, persona, seed and pages',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.physicalSize = const Size(1100, 980);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final vars = templateVariables(
        AppLocalizations(
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        ),
        const {
          'vars': [
            {'name': 'name', 'desc': '日志名称'},
          ],
          'default': r'[[math:\textcolor{red}{ {{loss}} }|{fallback}]]',
          'legacyReferences': ['旧名'],
        },
        draft: r'{var:备注=1&玩家?{nick}}',
      );
      expect(vars['{name}'], '日志名称');
      expect(
        vars.keys,
        containsAll([
          '{旧名}',
          '{loss}',
          '{fallback}',
          '{备注}',
          '{玩家}',
          '{sample:A|B}',
        ]),
      );
      expect(vars.containsKey('{red}'), isFalse);
      final requests = <Map<String, dynamic>>[];
      const outcome = {'family': 'sanity', 'grade': 'failure'};
      final jar = PersistentCookieJar();
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: MockClient((req) async {
          expect(req.url.path, '/api/templates/preview');
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          requests.add(body);
          return _okJson({
            'templateVersion': 1,
            'simulation': {
              'version': 1,
              'seed': body['simulation']['seed'],
              'command': '.sc 1/1d6',
              ...outcome,
              'args': {'loss': '4'},
              'unresolved': ['other'],
              'issues': [],
            },
            'preview': {
              'messages': [
                {
                  'text': r'**SAN** $\boxed{44}$',
                  'markdown': true,
                  'payload': {'number': 44},
                },
                {
                  'text': '失去4点',
                  'markdown': false,
                  'actions': [
                    {'label': '再来', 'text': '.sc'},
                  ],
                },
              ],
            },
          });
        }),
      );
      final state = AppState(
        cookieJar: jar,
        api: api,
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
      );
      addTearDown(state.dispose);
      await tester.pumpWidget(
        _wrapApp(
          state,
          SingleChildScrollView(
            child: TemplateKeyEditorSubPage(
              templateKey: 'dice.outcome.sanity.failure',
              lang: 'zh-Hans',
              personaId: 5,
              format: 'markdown',
              canReset: false,
              metadata: const {
                'outcome': outcome,
                'vars': [
                  {'name': 'loss', 'desc': '损失数值'},
                ],
              },
              initialText: writeTemplateVariants([
                WeightedTemplateVariant(text: '一', weight: 1),
                WeightedTemplateVariant(text: '扣？点', weight: 3),
              ]),
              onSaved: () async {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(requests.single['personaId'], 5);
      final simulation = requests.single['simulation'];
      expect(simulation['key'], 'dice.outcome.sanity.failure');
      expect(simulation['outcome'], outcome);
      expect(find.byType(Math), findsOneWidget);
      expect(find.text('失去4点'), findsOneWidget);
      expect(find.textContaining('.sc 1/1d6 · 失败'), findsOneWidget);
      expect(find.textContaining('{other}'), findsOneWidget);
      final editor = tester
          .widget<TextField>(
            find.byKey(const ValueKey('template-variant-text-1')),
          )
          .controller!;
      editor.selection = const TextSelection(baseOffset: 1, extentOffset: 2);
      final button = find.byKey(const ValueKey('template-variable-1'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('variable-search')),
        '损失数值',
      );
      await tester.pump();
      await tester.tap(find.text('{loss}'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(editor.text, '扣{loss}点');
      expect(requests.last['variants'][0]['text'], '一');
      expect(requests.last['variants'][1]['text'], '扣{loss}点');
      expect(requests.last['simulation']['seed'], simulation['seed']);
      final refresh = find.byKey(const ValueKey('template-preview-btn'));
      await tester.ensureVisible(refresh);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(requests.last['simulation']['seed'], isNot(simulation['seed']));
    },
  );

  group('Phase 4.3: Weighted Template Codec & Persona Policy Helpers', () {
    test('weighted template read/write preserves legacy plain and weighted v1 format', () {
      final plain = readTemplateVariants('普通回复');
      expect(plain.length, 1);
      expect(plain.first.text, '普通回复');
      expect(plain.first.weight, 1);
      expect(writeTemplateVariants(plain), '普通回复');

      final weighted = [
        WeightedTemplateVariant(text: '大成功A', weight: 3),
        WeightedTemplateVariant(text: '大成功B', weight: 7),
      ];
      final encoded = writeTemplateVariants(weighted);
      expect(encoded.startsWith(kWeightedTemplatePrefix), isTrue);
      final decoded = readTemplateVariants(encoded);
      expect(decoded.map((e) => e.text).toList(), ['大成功A', '大成功B']);
      expect(decoded.map((e) => e.weight).toList(), [3, 7]);
      expect(templateDisplaySummary(encoded), '大成功A / 大成功B');
      expect(templateVariantProbabilities(decoded), [30.0, 70.0]);
      expect(validTemplateWeights([WeightedTemplateVariant(text: 'x', weight: 0)]), isFalse);
    });

    test('adapter persona policy serializer emits only persona policy keys', () {
      final policy = readAdapterPersonaPolicy({
        'id': '1',
        'accessToken': 'SECRET_TOKEN',
        'defaultPersonaId': 4,
        'personaSelection': 'selected',
        'selectablePersonaIds': [2, 4],
      });
      final patch = serializeAdapterPersonaPolicy(policy);
      expect(patch, {
        'defaultPersonaId': 4,
        'personaSelection': 'selected',
        'selectablePersonaIds': [2, 4],
      });
      expect(patch.containsKey('accessToken'), isFalse);
    });
  });

  group('Phase 4.3: Template Editor, DryRun Batch Markdown, Persona Policy & Help', () {
    testWidgets(
      'TemplateKeyEditorSubPage edits weighted variants, converts single Markdown, previews & saves',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        Map<String, dynamic>? putBody;
        Map<String, dynamic>? previewBody;

        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/templates/markdown-source') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              return _okJson({'value': '${body['value']} (md)'});
            }
            if (req.url.path == '/api/templates/preview') {
              previewBody = jsonDecode(req.body) as Map<String, dynamic>;
              return _okJson({
                'messages': [
                  {'text': previewBody?['variants'][0]['weight'] == 6
                      ? '【手机预览】' : '【预览】投掷结果 1D100=5'},
                ],
              });
            }
            if (req.url.path == '/api/templates' && req.method == 'PUT') {
              putBody = jsonDecode(req.body) as Map<String, dynamic>;
              return _okJson(null);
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

        final initial = writeTemplateVariants([
          WeightedTemplateVariant(text: '文案甲', weight: 3),
          WeightedTemplateVariant(text: '文案乙', weight: 7),
        ]);
        var savedCalled = false;

        await tester.pumpWidget(_wrapApp(
          state,
          SingleChildScrollView(
            child: TemplateKeyEditorSubPage(
              templateKey: 'roll.result',
              lang: 'zh-Hans',
              personaId: null,
              format: 'plain',
              initialText: initial,
              canReset: true,
              onSaved: () async => savedCalled = true,
            ),
          ),
        ));
        await tester.pumpAndSettle();

        // Raw wire prefix must NOT leak into the text fields
        expect(find.textContaining('@dicenext:weighted:v1'), findsNothing);
        expect(find.text('文案甲'), findsOneWidget);
        expect(find.text('文案乙'), findsOneWidget);
        expect(find.textContaining('30.0%'), findsOneWidget);
        expect(find.textContaining('70.0%'), findsOneWidget);

        // Single Markdown conversion
        await tester.tap(find.byKey(const ValueKey('template-convert-single-md-btn')));
        await tester.pumpAndSettle();

        // Render preview
        final previewBtn = find.byKey(const ValueKey('template-preview-btn'));
        await tester.ensureVisible(previewBtn);
        await tester.tap(previewBtn);
        await tester.pumpAndSettle();
        expect(previewBody?['format'], 'markdown');
        expect(find.text('【预览】投掷结果 1D100=5'), findsOneWidget);

        // The compact preview runs the same request in its own route.
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(previewBtn, findsNothing);
        final open = find.byKey(const ValueKey('editor-open-preview'));
        final weight = find.byKey(const ValueKey('template-variant-weight-0'));
        await tester.ensureVisible(weight);
        await tester.enterText(weight, '6');
        await tester.pumpAndSettle();
        await tester.ensureVisible(open);
        await tester.tap(open);
        await tester.pumpAndSettle();
        await tester.tap(previewBtn);
        await tester.pumpAndSettle();
        expect(previewBody?['variants'][0]['weight'], 6);
        expect(find.text('【手机预览】'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(previewBtn, findsNothing);
        expect(tester.widget<TextField>(weight).controller!.text, '6');

        // Save
        final saveBtn = find.byKey(const ValueKey('template-save-btn'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        expect(savedCalled, isTrue);
        expect(putBody?['key'], 'roll.result');
        expect(putBody?['format'], 'markdown');
      },
    );

    testWidgets(
      'Batch Markdown dialog always runs dryRun=true before dryRun=false',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);

        final calls = <Map<String, dynamic>>[];
        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/templates/convert-markdown') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              calls.add(body);
              return _okJson({
                'total': 12,
                'escaped': 4,
                'converted': body['dryRun'] == true ? 0 : 12,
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
                onPressed: () => showBatchMarkdownConvertDialog(
                  ctx,
                  personaId: 2,
                  scopeLabel: '侦探人设',
                  lang: 'zh-Hans',
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(calls.length, 1);
        expect(calls.first, {'personaId': 2, 'locale': 'zh-Hans', 'dryRun': true});
        expect(find.textContaining('12'), findsWidgets);
        expect(find.textContaining('4'), findsWidgets);

        await tester.tap(find.byKey(const ValueKey('batch-md-confirm-btn')));
        await tester.pumpAndSettle();
        expect(calls.length, 2);
        expect(calls.last, {'personaId': 2, 'locale': 'zh-Hans', 'dryRun': false});
      },
    );

    testWidgets(
      'PersonaAccessPolicyPage sends partial policy patch without touching credentials',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);

        Map<String, dynamic>? savedPatch;
        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/adapters' && req.method == 'GET') {
              return _okJson([
                {
                  'id': '7',
                  'type': 'onebot_v11',
                  'name': '跑团一号',
                  'defaultPersonaId': 0,
                  'personaSelection': 'all',
                  'selectablePersonaIds': [],
                },
              ]);
            }
            if (req.url.path == '/api/personas' && req.method == 'GET') {
              return _okJson([
                {'id': 3, 'name': '克苏鲁守密人'},
              ]);
            }
            if (req.url.path == '/api/adapters/7' && req.method == 'PUT') {
              savedPatch = jsonDecode(req.body) as Map<String, dynamic>;
              return _okJson(null);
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
                onPressed: () => showPersonaAccessPolicyPage(ctx),
                child: const Text('Policy'),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Policy'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('persona-policy-selection-selector')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('仅允许勾选人格').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('克苏鲁守密人'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('persona-policy-save-btn')));
        await tester.pumpAndSettle();

        expect(savedPatch, {
          'defaultPersonaId': 0,
          'personaSelection': 'selected',
          'selectablePersonaIds': [3],
        });
      },
    );

    testWidgets(
      'HelpDocsPage loads source groups, paginates, and resets customized override',
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        String? deletedPath;
        final requestedSources = <String>[];
        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/help/groups') {
              return _okJson({
                'groups': [
                  {'source': 'builtin', 'kind': 'builtin', 'count': 90},
                  {'source': 'rule:coc7', 'kind': 'rule', 'count': 10},
                ],
                'total': 100,
              });
            }
            if (req.url.path == '/api/help') {
              requestedSources.add(req.url.queryParameters['source'] ?? '');
              return _okJson({
                'entries': [
                  {
                    'key': 'roll',
                    'content': '掷骰帮助内容',
                    'source': 'builtin',
                    'kind': 'builtin',
                    'editable': true,
                    'customized': true,
                    'i18nKey': 'help.roll',
                    'contentLocale': 'zh-Hans',
                  },
                ],
                'total': 100,
                'page': int.tryParse(req.url.queryParameters['page'] ?? '1') ?? 1,
                'size': 80,
              });
            }
            if (req.url.path == '/api/help/files') {
              return _okJson({'files': []});
            }
            if (req.url.path == '/api/templates/zh-Hans/help.roll' &&
                req.method == 'DELETE') {
              deletedPath = req.url.path;
              return _okJson(null);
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

        await tester.pumpWidget(_wrapApp(state, const HelpDocsPage()));
        await tester.pumpAndSettle();

        expect(find.text('规则包 · coc7 (10)'), findsOneWidget);
        expect(find.text('/ 2 页'), findsOneWidget);
        expect(find.text('共 100 条'), findsOneWidget);
        expect(find.byKey(const ValueKey('studio-pagination-input')), findsOneWidget);

        // Filter by source group
        await tester.tap(find.text('规则包 · coc7 (10)'));
        await tester.pumpAndSettle();
        expect(requestedSources.contains('rule:coc7'), isTrue);

        // Open item & reset override
        await tester.tap(find.text('roll'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('editor-preview-split')), findsOneWidget);
        await tester.tap(find.text('还原为默认'));
        await tester.pumpAndSettle();
        expect(deletedPath, isNot('/api/templates/zh-Hans/help.roll'));
        await tester.tap(find.text('还原为默认').last);
        await tester.pumpAndSettle();
        expect(deletedPath, '/api/templates/zh-Hans/help.roll');
      },
    );

    testWidgets(
      'HelpFileEditor renders live side-by-side preview on wide screens and separate preview sheet on mobile',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final jar = PersistentCookieJar();
        final api = CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/help') return _okJson({'entries': const [], 'total': 0});
            if (req.url.path == '/api/help/groups') return _okJson({'groups': const []});
            if (req.url.path == '/api/help/files') {
              return _okJson({
                'files': [
                  {'name': 'house_rules', 'builtin': false},
                ],
              });
            }
            if (req.url.path == '/api/help/file') {
              return _okJson({'content': '# 房规说明\n- 允许孤注一掷'});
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

        await tester.pumpWidget(_wrapApp(state, const HelpDocsPage()));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('settings-category-files')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('house_rules'));
        await tester.pumpAndSettle();

        // Wide screen: side-by-side editor & live formatted preview
        expect(find.byKey(const ValueKey('editor-preview-split')), findsOneWidget);
        expect(find.text('房规说明'), findsOneWidget);
        expect(find.text('• 允许孤注一掷'), findsOneWidget);

        // Shrink to mobile -> separate preview row opens formatted preview sheet
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('editor-preview-split')), findsNothing);
        final openPreview = find.byKey(const ValueKey('editor-open-preview'));
        expect(openPreview, findsOneWidget);
        await tester.ensureVisible(openPreview);
        await tester.tap(openPreview);
        await tester.pumpAndSettle();
        expect(find.text('房规说明'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
