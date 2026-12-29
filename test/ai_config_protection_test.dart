import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/extensions/ai_config_codec.dart';
import 'package:dice_next_app/pages/extensions/ai_page.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';

/// Deep RFC 7396 merge patch matching core `dice::ai::mergeSettings`.
Map<String, dynamic> _rfc7396Merge(
  Map<String, dynamic> target,
  Map<String, dynamic> patch,
) {
  final out = _deepCopyMap(target);
  for (final entry in patch.entries) {
    final k = entry.key;
    final v = entry.value;
    if (v == null) {
      out.remove(k);
    } else if (v is Map<String, dynamic> && out[k] is Map<String, dynamic>) {
      out[k] = _rfc7396Merge(out[k] as Map<String, dynamic>, v);
    } else if (v is Map) {
      out[k] = _deepCopyMap(Map<String, dynamic>.from(v));
    } else if (v is List) {
      out[k] = _deepCopyList(v);
    } else {
      out[k] = v;
    }
  }
  return out;
}

Map<String, dynamic> _deepCopyMap(Map<String, dynamic> src) =>
    jsonDecode(jsonEncode(src)) as Map<String, dynamic>;

List<dynamic> _deepCopyList(List<dynamic> src) =>
    jsonDecode(jsonEncode(src)) as List<dynamic>;

/// Fixture 1 + 2 combined complex realistic core AI state matching
/// `Dice-Next/server/src/service/api_service.h` + `ai_usage.h` + `ai_model_options.h`.
Map<String, dynamic> _fixtureAiConfig() => {
      'enabled': true,
      'providers': [
        {
          'id': 'p_ds',
          'name': 'DeepSeek',
          'base_url': 'https://api.deepseek.com/v1',
          'api_key': 'sk-ds-secret-123',
          'enabled': true,
        },
        {
          'id': 'p_sf',
          'name': 'SiliconFlow',
          'base_url': 'https://api.siliconflow.cn/v1',
          'api_key': 'sk-sf-secret-456',
          'enabled': true,
        },
      ],
      'models': [
        {
          'id': 'm_flash',
          'name': 'DeepSeek Flash',
          'provider_id': 'p_ds',
          'model': 'deepseek-flash',
          'kind': 'chat',
          'vision': true,
          'enabled': true,
          'thinking': 'enabled',
          'thinking_protocol': 'deepseek',
          'reasoning_effort': 'high',
          'max_tokens': 0,
          'price_in': 0.3,
          'price_out': 1.2,
          'price_cached_in': 0.03,
          'off_peak': {
            'enabled': true,
            'start': '00:30',
            'end': '08:30',
            'utc_offset_minutes': 480,
            'price_in': 0.15,
            'price_out': 0.6,
            'price_cached_in': 0.015,
          },
          'token_limit': 5000000,
          'cost_limit': 25.0,
          'used_tokens': 123456,
          'used_cost': 0.42,
        },
        {
          'id': 'm_pro',
          'name': 'DeepSeek V4 Pro',
          'provider_id': 'p_ds',
          'model': 'deepseek-v4-pro',
          'kind': 'chat',
          'vision': false,
          'enabled': true,
          'thinking': 'auto',
          'thinking_protocol': 'auto',
          'reasoning_effort': 'medium',
          'max_tokens': 4096,
          'price_in': 1.32,
          'price_out': 3.96,
          'price_cached_in': 0.132,
          'off_peak': {
            'enabled': false,
            'start': '00:00',
            'end': '08:00',
            'utc_offset_minutes': 480,
            'price_in': 1.32,
            'price_out': 3.96,
            'price_cached_in': 0.132,
          },
          'token_limit': 0,
          'cost_limit': 0.0,
          'used_tokens': 8000,
          'used_cost': 0.05,
        },
        {
          'id': 'm_embed',
          'name': 'BGE-M3',
          'provider_id': 'p_sf',
          'model': 'BAAI/bge-m3',
          'kind': 'embedding',
          'vision': false,
          'enabled': true,
          'max_tokens': 0,
          'price_in': 0.0,
          'price_out': 0.0,
          'price_cached_in': 0.0,
          'token_limit': 0,
          'cost_limit': 0.0,
          'used_tokens': 2048,
          'used_cost': 0.0,
        },
      ],
      'usages': {
        'reply': {
          'strategy': 'weight',
          'models': [
            {'id': 'm_flash', 'weight': 3},
            {'id': 'm_pro', 'weight': 7},
          ],
        },
        'decision': {
          'strategy': 'priority',
          'models': [
            {'id': 'm_flash', 'weight': 1},
          ],
        },
        'polish': {'strategy': 'balance', 'models': []},
        'translate': {'strategy': 'balance', 'models': []},
        'summary': {'strategy': 'balance', 'models': []},
        'extract': {'strategy': 'balance', 'models': []},
        'npc': {
          'strategy': 'priority',
          'models': [
            {'id': 'm_pro', 'weight': 5},
            {'id': 'm_flash', 'weight': 2},
          ],
        },
        'mood': {'strategy': 'balance', 'models': []},
        'vision': {
          'strategy': 'priority',
          'models': [
            {'id': 'm_flash', 'weight': 1},
          ],
        },
        'speech': {'strategy': 'balance', 'models': []},
        'embed': {
          'strategy': 'priority',
          'models': [
            {'id': 'm_embed', 'weight': 1},
          ],
        },
      },
      'params': {
        'temperature': 0.85,
        'top_p': 0.92,
        'max_tokens': 1536,
        'frequency_penalty': 0.25,
        'presence_penalty': 0.15,
      },
      'chat': {
        'enabled': true,
        'persona': '温柔克制的守秘人',
        'prompt': '你是 TRPG 跑团助手，请简洁回复。',
        'at_bot': true,
        'keywords': ['骰娘', '小助手'],
        'standby_prob': 15,
        'decision': true,
        'context_rounds': 16,
        'max_chars': 280,
        'cooldown_sec': 8,
        'reply_at': true,
        'reaction_enabled': true,
        'no_emoji': false,
        'filters': ['^\\.r', '广告'],
      },
      'polish': {
        'enabled': true,
        'mode': 'rp',
        'persona': '维多利亚时期调查员',
        'prompt': '保留所有掷骰数值，按调查员口吻润色。',
        'cov': {
          'roll': true,
          'deck': true,
          'fun': false,
          'custom': true,
          'plugin': false,
        },
      },
      'translate': {
        'enabled': true,
        'prompt': '将以下回复翻译为 {lang}，保留规则术语。',
        'cov': {
          'roll': true,
          'deck': true,
          'fun': true,
          'custom': false,
          'plugin': false,
        },
        'langs': [
          {
            'name': 'English',
            'keywords': ['en', 'english', '英语'],
          },
          {
            'name': '日本語',
            'keywords': ['ja', 'jp', '日语'],
          },
        ],
      },
      'memory': {
        'short': {
          'enabled': true,
          'rounds': 24,
          'max_chars': 600,
          'summary_prompt': '总结近期跑团剧情要点。',
        },
        'long': {
          'enabled': true,
          'top_k': 6,
          'min_similarity': 0.78,
          'max_facts': 400,
          'extract_prompt': '提取长期事实与群称呼。',
        },
      },
      'tools': {
        'enabled': true,
        'roll_dice': true,
        'draw_deck': true,
        'get_attr': true,
        'set_attr': false,
        'run_command': true,
        'search_help': true,
        'max_rounds': 4,
      },
      'npc': {
        'enabled': true,
        'list': [
          {
            'id': 'npc_keeper',
            'name': '阿卡姆图书管理员',
            'persona': '博学但神秘的古籍管理员',
            'knowledge': '熟知密斯卡托尼克大学馆藏',
            'triggers': ['图书管理员', '馆长'],
            'model_id': 'm_pro',
            'group': 'onebot_v11:10001',
            'enabled': true,
            'mood_enabled': true,
          },
          {
            'id': 'npc_bartender',
            'name': '酒馆老板',
            'persona': '健谈的情报贩子',
            'knowledge': '掌握码头传闻',
            'triggers': ['老板'],
            'model_id': '',
            'group': '',
            'enabled': false,
            'mood_enabled': false,
          },
        ],
      },
      'whitelist': {
        'enabled': true,
        'list': [
          {
            'platform': 'onebot_v11',
            'id': '10001',
            'is_group': true,
            'name': '跑团主群',
          },
        ],
      },
      'vision': {
        'enabled': true,
        'prompt': '请描述图片中的关键线索。',
        'max_images': 3,
        'max_image_kb': 2048,
        'pass_url': false,
        'max_tokens': 1024,
        'timeout_sec': 90,
        'thinking': 'disabled',
      },
      'speech': {
        'enabled': true,
      },
      'defaults': {
        'chat': '默认对话提示词',
        'polish_text': '默认文本润色提示词',
        'polish_rp': '默认 RP 润色提示词',
        'translate': '默认翻译提示词 {lang}',
        'summary': '默认摘要提示词',
        'extract': '默认抽取提示词',
        'vision': '默认识图提示词',
        'decision': '默认决策提示词',
      },
    };

Map<String, dynamic> _fixtureKbSettings() => {
      'enabled': true,
      'sources': {'help': true, 'docs': false, 'custom': true},
      'top_k': 4,
      'min_score': 0.55,
      'max_chars': 1800,
      'faq_direct': true,
      'faq_threshold': 0.72,
      'semantic': true,
    };

List<Map<String, dynamic>> _fixtureKbEntries() => [
      {
        'id': 'k_coc_san',
        'title': '理智检定说明',
        'content': '使用 .sc 1/1d6 进行理智检定。',
        'tags': ['COC', '理智'],
        'questions': ['怎么过理智', 'sc 怎么用'],
        'direct': true,
        'enabled': false,
        'updated_at': 1700000000,
      },
    ];

const _needsNewerCore = '当前连接的核心版本较旧，无法使用此功能。更新核心后即可使用。';

class _FakeAiCore {
  _FakeAiCore({
    Map<String, dynamic>? aiCfg,
    Map<String, dynamic>? kbSettings,
    List<Map<String, dynamic>>? kbEntries,
    this.failAiGet = false,
  })  : aiCfg = _deepCopyMap(aiCfg ?? _fixtureAiConfig()),
        kbSettings = _deepCopyMap(kbSettings ?? _fixtureKbSettings()),
        kbEntries = (kbEntries ?? _fixtureKbEntries())
            .map(_deepCopyMap)
            .toList();

  Map<String, dynamic> aiCfg;
  Map<String, dynamic> kbSettings;
  List<Map<String, dynamic>> kbEntries;
  bool failAiGet;
  bool failAiPut = false;
  Map<String, dynamic>? testResult;

  final List<Map<String, dynamic>> aiPutBodies = [];
  final List<Map<String, dynamic>> kbSettingsPutBodies = [];
  final List<Map<String, dynamic>> kbEntryPostBodies = [];
  final List<Uri> memoryGetUris = [];
  final List<Map<String, dynamic>> memoryPutBodies = [];

  final List<Map<String, dynamic>> memories = [
    {
      'id': 1,
      'kind': 'summary',
      'scope': 'group',
      'scope_id': 'onebot_v11:10001',
      'content': '调查员进入阿卡姆图书馆调查。',
      'updated_at': 1700000100,
      'hits': 3,
    },
    {
      'id': 2,
      'kind': 'fact',
      'scope': 'group',
      'scope_id': 'onebot_v11:10001',
      'content': '爱丽丝擅长图书馆使用。',
      'updated_at': 1700000200,
      'hits': 5,
      'meta': {'previous': []},
    },
    {
      'id': 3,
      'kind': 'alias',
      'scope': 'group',
      'scope_id': 'onebot_v11:10001',
      'content': '阿伟指代玩家10086',
      'updated_at': 1700000300,
      'hits': 2,
      'meta': {'term': '阿伟', 'approved': false},
    },
  ];

  http.Response _ok(dynamic data) => http.Response(
        jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  http.Response _fail(String msg, {int status = 200}) => http.Response(
        jsonEncode({'code': 1, 'message': msg}),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  /// Strict core normalizer mirroring `api_service.h` + `ai_usage.h`:
  /// drops unknown keys (`system_prompt`, `timeout_sec`, `usages.memory/tools/rerank`),
  /// coerces `kind != 'embedding'` -> `'chat'`, clamps weights, enforces embed<=1.
  Map<String, dynamic> _normalizeAi(Map<String, dynamic> merged) {
    final out = _deepCopyMap(merged);
    // Drop unknown keys inside feature sections (simulate core strict schema rebuild)
    for (final k in ['chat', 'polish', 'translate', 'npc', 'speech']) {
      if (out[k] is Map<String, dynamic>) {
        (out[k] as Map<String, dynamic>).remove('system_prompt');
      }
    }
    if (out['params'] is Map<String, dynamic>) {
      (out['params'] as Map<String, dynamic>).remove('timeout_sec');
    }
    if (out['models'] is List) {
      for (final m in out['models'] as List) {
        if (m is Map<String, dynamic>) {
          if (m['kind'] != 'embedding') m['kind'] = 'chat';
          if (m['kind'] == 'embedding') m['vision'] = false;
        }
      }
    }
    if (out['usages'] is Map<String, dynamic>) {
      const validKeys = {
        'reply', 'decision', 'polish', 'translate', 'summary',
        'extract', 'npc', 'mood', 'vision', 'speech', 'embed',
      };
      (out['usages'] as Map<String, dynamic>)
          .removeWhere((k, _) => !validKeys.contains(k));
    }
    return out;
  }

  MockClient buildClient() => MockClient((req) async {
        final p = req.url.path;
        if (p == '/api/system/ai' && req.method == 'GET') {
          if (failAiGet) return _fail('internal error', status: 500);
          return _ok(aiCfg);
        }
        if (p == '/api/system/ai' && req.method == 'PUT') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          aiPutBodies.add(_deepCopyMap(body));
          if (failAiPut) return _fail('write failed');
          aiCfg = _normalizeAi(_rfc7396Merge(aiCfg, body));
          return _ok(aiCfg);
        }
        if (p == '/api/system/ai/test' && req.method == 'POST') {
          return _ok(
            testResult ??
                {
                  'ok': false,
                  'reply': '',
                  'error': 'Invalid API Key 401',
                  'latencyMs': 87,
                  'promptTokens': 0,
                  'completionTokens': 0,
                  'totalTokens': 0,
                  'cost': 0.0,
                },
          );
        }
        if (p == '/api/system/ai/memory' && req.method == 'GET') {
          memoryGetUris.add(req.url);
          final kind = req.url.queryParameters['kind'] ?? 'summary';
          final scopeId = req.url.queryParameters['scope_id'];
          final idStr = req.url.queryParameters['id'];
          final items = memories.where((m) {
            if (m['kind'] != kind) return false;
            if (scopeId != null && scopeId.isNotEmpty && m['scope_id'] != scopeId) {
              return false;
            }
            if (idStr != null && '${m['id']}' != idStr) return false;
            return true;
          }).toList();
          return _ok({'items': items});
        }
        if (p == '/api/system/ai/memory' && req.method == 'PUT') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          memoryPutBodies.add(_deepCopyMap(body));
          final id = body['id'];
          final idx = memories.indexWhere((m) => m['id'] == id);
          if (idx < 0) return _fail('not found');
          final cur = memories[idx];
          if (body.containsKey('previous_content') &&
              body['previous_content'] != cur['content']) {
            return _fail('memory changed; reload before editing');
          }
          if (body.containsKey('content')) cur['content'] = body['content'];
          if (body.containsKey('approved') && cur['meta'] is Map) {
            (cur['meta'] as Map)['approved'] = body['approved'];
          }
          return _ok(cur);
        }
        if (p == '/api/knowledge/status' && req.method == 'GET') {
          return _ok({
            'help': 12,
            'docs': 5,
            'custom': kbEntries.length,
            'aiEnabled': aiCfg['enabled'] == true,
            'embedModel': true,
          });
        }
        if (p == '/api/knowledge/settings' && req.method == 'GET') {
          return _ok(kbSettings);
        }
        if (p == '/api/knowledge/settings' && req.method == 'PUT') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          kbSettingsPutBodies.add(_deepCopyMap(body));
          // Core strictly ignores topK / threshold, only merges canonical keys
          final clean = _deepCopyMap(body)
            ..remove('topK')
            ..remove('threshold');
          kbSettings = _rfc7396Merge(kbSettings, clean);
          return _ok(kbSettings);
        }
        if (p == '/api/knowledge/entries' && req.method == 'GET') {
          return _ok(kbEntries);
        }
        if (p == '/api/knowledge/entries' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          kbEntryPostBodies.add(_deepCopyMap(body));
          // Core replaces the ENTIRE entry; missing questions/direct/enabled reset!
          final normalized = <String, dynamic>{
            'id': body['id'] ?? 'k_new',
            'title': body['title'] ?? '',
            'content': body['content'] ?? '',
            'tags': body['tags'] ?? const [],
            'questions': body['questions'] ?? const [],
            'direct': body['direct'] == true,
            'enabled': body['enabled'] != false,
            'updated_at': 1700000999,
          };
          final idx = kbEntries.indexWhere((e) => e['id'] == normalized['id']);
          if (idx >= 0) {
            kbEntries[idx] = normalized;
          } else {
            kbEntries.add(normalized);
          }
          return _ok(normalized);
        }
        if (p == '/api/groups' && req.method == 'GET') {
          return _ok({'groups': []});
        }
        if (p == '/api/players' && req.method == 'GET') {
          return _ok({'players': []});
        }
        return _ok({});
      });
}

Future<AppState> _pumpAiPage(WidgetTester tester, _FakeAiCore core, {Size size = const Size(1280, 900)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  SharedPreferences.setMockInitialValues({});
  await tester.runAsync(AppLocalizations.preloadAll);
  final jar = PersistentCookieJar();
  final state = AppState(
    cookieJar: jar,
    api: CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: core.buildClient(),
    ),
    ws: CoreWsClient(cookieJar: jar),
    enableWs: false,
  );
  addTearDown(state.dispose);

  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: supportedAppLanguages.first.locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: [for (final l in supportedAppLanguages) l.locale],
        home: const Scaffold(body: AiPage()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

Future<void> _tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder _prompt(String id) => find.byKey(ValueKey('ai-prompt-$id'));

String _promptText(WidgetTester tester, String id) =>
    tester.widget<TextField>(_prompt(id)).controller!.text;

Future<void> _selectSection(WidgetTester tester, String id) =>
    _tapVisible(tester, find.byKey(ValueKey('settings-category-$id')));

void main() {
  testWidgets('Inherited prompts are editable, switches never send drafts and failed writes roll back', (tester) async {
    final core = _FakeAiCore();
    core.aiCfg['chat']['prompt'] = '';
    core.aiCfg['vision']['prompt'] = '';
    core.aiCfg['memory']['short']['summary_prompt'] = '';
    core.aiCfg['memory']['long']['extract_prompt'] = '';
    await _pumpAiPage(tester, core);
    await _tapVisible(tester, find.text('对话设置').first);
    expect(_promptText(tester, 'chat'), core.aiCfg['defaults']['chat']);
    expect(_prompt('vision'), findsNothing);
    expect(core.aiPutBodies, isEmpty);
    expect(find.text('保存编辑内容'), findsNothing);
    await tester.enterText(_prompt('chat'), '待保存的自定义内容');
    await tester.pumpAndSettle();
    final toggle = find.byType(V2Switch).first;
    core.failAiPut = true;
    await _tapVisible(tester, toggle);
    expect(core.aiPutBodies.single, {'chat': {'enabled': false}});
    expect(tester.widget<V2Switch>(toggle).value, isTrue);
    expect(_promptText(tester, 'chat'), '待保存的自定义内容');
    core.failAiPut = false;
    await _tapVisible(tester, toggle);
    expect(tester.widget<V2Switch>(toggle).value, isFalse);
    expect(core.aiCfg['chat']['prompt'], '');
    expect(_promptText(tester, 'chat'), '待保存的自定义内容');
    await _selectSection(tester, 'vision');
    expect(_promptText(tester, 'vision'), core.aiCfg['defaults']['vision']);
    await _selectSection(tester, 'memory_settings');
    for (final id in ['summary', 'extract']) {
      expect(_promptText(tester, id), core.aiCfg['defaults'][id]);
    }
    await _tapVisible(tester, find.byType(V2Switch).last);
    await _selectSection(tester, 'chat');
    expect(_promptText(tester, 'chat'), '待保存的自定义内容');
    expect(core.aiPutBodies.last, {'memory': {'long': {'enabled': false}}});
    await _tapVisible(tester, find.text('保存编辑内容'));
    expect(core.aiPutBodies.last, {'chat': {'prompt': '待保存的自定义内容'}});
    expect(core.aiCfg['chat']['enabled'], isFalse);
    expect(core.aiCfg['memory']['long']['enabled'], isFalse);
    await _tapVisible(tester, find.byKey(const ValueKey('ai-reset-chat')));
    expect(_promptText(tester, 'chat'), '默认对话提示词');
    expect(core.aiCfg['chat']['prompt'], '待保存的自定义内容');
    await _tapVisible(tester, find.text('保存编辑内容'));
    expect(core.aiPutBodies.last, {'chat': {'prompt': ''}});
    expect(_promptText(tester, 'chat'), '默认对话提示词');
  });

  testWidgets('Compact chat editor displays custom prompts and stages a restore before save', (tester) async {
    final core = _FakeAiCore();
    await _pumpAiPage(tester, core, size: const Size(320, 568));
    await _tapVisible(tester, find.text('对话设置').first);
    expect(_promptText(tester, 'chat'), core.aiCfg['chat']['prompt']);
    await _tapVisible(tester, find.byKey(const ValueKey('ai-reset-chat')));
    expect(_promptText(tester, 'chat'), core.aiCfg['defaults']['chat']);
    expect(core.aiPutBodies, isEmpty);
    expect(find.text('保存编辑内容'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Polish mode switches the inherited prompt only and preserves translation edits', (tester) async {
    final core = _FakeAiCore();
    core.aiCfg['polish']['prompt'] = '';
    core.aiCfg['translate']['prompt'] = '';
    await _pumpAiPage(tester, core);
    await _selectSection(tester, 'polish');
    expect(_promptText(tester, 'polish'), '默认 RP 润色提示词');
    await _selectSection(tester, 'translate');
    expect(_promptText(tester, 'translate'), '默认翻译提示词 {lang}');
    await tester.enterText(_prompt('translate'), '译为 {lang}');
    await tester.pumpAndSettle();
    await _selectSection(tester, 'polish');
    await _tapVisible(tester, find.text('仅润色措辞（保留数字/结果）'));
    expect(core.aiPutBodies.single, {'polish': {'mode': 'text'}});
    expect(_promptText(tester, 'polish'), '默认文本润色提示词');
    expect(_prompt('translate'), findsNothing);
    await tester.enterText(_prompt('polish'), '保留数值');
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('按情境增加 rp 描述'));
    expect(_promptText(tester, 'polish'), '保留数值');
    await _selectSection(tester, 'translate');
    expect(_promptText(tester, 'translate'), '译为 {lang}');
    await _tapVisible(tester, find.byType(V2Switch).last);
    expect(core.aiPutBodies.last, {'translate': {'cov': {'plugin': true}}});
    await _tapVisible(tester, find.text('保存编辑内容'));
    expect(core.aiPutBodies.last, {'translate': {'prompt': '译为 {lang}'}});
    await _selectSection(tester, 'polish');
    expect(_promptText(tester, 'polish'), '保留数值');
    await _tapVisible(tester, find.text('保存编辑内容'));
    expect(core.aiPutBodies.last, {'polish': {'prompt': '保留数值'}});
  });

  testWidgets('Global parameter sliders commit once on release without saving max_tokens', (tester) async {
    final core = _FakeAiCore();
    await _pumpAiPage(tester, core);
    await _selectSection(tester, 'params');
    final tokens = find.byWidgetPredicate((w) => w is TextField && w.controller?.text == '1536');
    await tester.enterText(tokens, '2026');
    await tester.pumpAndSettle();
    final slider = find.byType(Slider).first;
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveBy(const Offset(90, 0));
    await tester.pump();
    expect(core.aiPutBodies, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    expect((core.aiPutBodies.single['params'] as Map).keys, ['temperature']);
    expect(core.aiCfg['params']['max_tokens'], 1536);
    await _tapVisible(tester, find.text('保存编辑内容'));
    expect(core.aiPutBodies.last, {'params': {'max_tokens': 2026}});
  });


  testWidgets(
    'Usage routing exposes exact 11 core keys, preserves non-unit weights [3, 7], and sends minimal patch',
    (tester) async {
      final core = _FakeAiCore();
      await _pumpAiPage(tester, core);

      // Navigate to routing / models section and inspect usage keys
      if (find.text('用途路由').evaluate().isNotEmpty) {
        await tester.tap(find.text('用途路由').first);
        await tester.pumpAndSettle();
      } else if (find.text('模型与路由').evaluate().isNotEmpty) {
        await tester.tap(find.text('模型与路由').first);
        await tester.pumpAndSettle();
      }

      // Real core keys decision, extract, mood MUST exist; fake keys memory/tools/rerank MUST NOT appear as usage codes.
      expect(find.text('decision'), findsOneWidget);
      expect(find.text('extract'), findsOneWidget);
      expect(find.text('mood'), findsOneWidget);
      expect(find.text('rerank'), findsNothing);

      // Open `reply` usage editor (which currently has strategy='weight', weights [3, 7])
      final replyRow = find.text('reply').first;
      await tester.ensureVisible(replyRow);
      await tester.tap(replyRow);
      await tester.pumpAndSettle();

      // Save without making any edit -> MUST NOT corrupt weights [3, 7] to [1, 1]
      final saveBtn = find.textContaining('保存').last;
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      // Core reply usage MUST still have weights [3, 7] and strategy 'weight'!
      final replySlot = core.aiCfg['usages']['reply'] as Map<String, dynamic>;
      expect(replySlot['strategy'], 'weight');
      expect(
        replySlot['models'],
        [
          {'id': 'm_flash', 'weight': 3},
          {'id': 'm_pro', 'weight': 7},
        ],
      );
      // And if a PUT was sent, it must NOT overwrite whole _aiCfg or send read-only `defaults`.
      for (final body in core.aiPutBodies) {
        expect(body.containsKey('defaults'), isFalse);
        expect(body.containsKey('providers'), isFalse);
      }
    },
  );

  testWidgets(
    'Chat prompt edit writes `prompt` (never `system_prompt`), sends minimal patch, and preserves all sibling fields',
    (tester) async {
      final core = _FakeAiCore();
      await _pumpAiPage(tester, core);

      // Open chat settings (works for both old `features` layout and new `chat` category)
      if (find.text('对话设置').evaluate().isNotEmpty) {
        await tester.tap(find.text('对话设置').first);
        await tester.pumpAndSettle();
      } else {
        await tester.tap(find.text('功能开关与提示词').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('智能群聊对话').first);
        await tester.pumpAndSettle();
      }

      final promptField = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.controller?.text.contains('你是 TRPG 跑团助手') ?? false),
      );
      expect(promptField, findsOneWidget);
      await tester.enterText(promptField, '你是专业的克苏鲁守秘人，请简短回答。');
      await tester.pumpAndSettle();

      final saveBtn = find.textContaining('保存').last;
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(core.aiPutBodies, isNotEmpty);
      final sent = core.aiPutBodies.last;
      expect(sent.containsKey('defaults'), isFalse);
      expect(sent.containsKey('providers'), isFalse);
      expect(sent.containsKey('npc'), isFalse);
      expect(sent['chat'], isA<Map>());
      expect((sent['chat'] as Map).containsKey('system_prompt'), isFalse);
      expect(core.aiCfg['chat']['prompt'], '你是专业的克苏鲁守秘人，请简短回答。');
      // All untouched fields preserved!
      expect(core.aiCfg['chat']['standby_prob'], 15);
      expect(core.aiCfg['chat']['context_rounds'], 16);
      expect(core.aiCfg['chat']['keywords'], ['骰娘', '小助手']);
      expect(core.aiCfg['npc']['list'], hasLength(2));
    },
  );

  Future<void> openChatSettings(WidgetTester tester) async {
    await tester.tap(find.text('对话设置').first);
    await tester.pumpAndSettle();
  }

  testWidgets('Follow-up limits are saved within range and can be turned off', (
    tester,
  ) async {
    final core = _FakeAiCore();
    core.aiCfg['chat']['follow_seconds'] = 90;
    core.aiCfg['chat']['follow_rounds'] = 4;
    await _pumpAiPage(tester, core);
    await openChatSettings(tester);

    final seconds = find.byKey(const ValueKey('ai-chat-follow-seconds'));
    final rounds = find.byKey(const ValueKey('ai-chat-follow-rounds'));
    await tester.ensureVisible(seconds);
    expect(tester.widget<TextField>(seconds).controller!.text, '90');
    expect(tester.widget<TextField>(rounds).controller!.text, '4');
    expect(find.text(_needsNewerCore), findsNothing);
    await tester.enterText(seconds, '9999');
    await tester.enterText(rounds, '0');
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('保存编辑内容'));

    expect(core.aiPutBodies.last['chat'], {'follow_seconds': 600, 'follow_rounds': 0});
  });

  testWidgets('A core without follow-up limits shows them disabled and is not sent them', (
    tester,
  ) async {
    final core = _FakeAiCore();
    await _pumpAiPage(tester, core);
    await openChatSettings(tester);

    final seconds = find.byKey(const ValueKey('ai-chat-follow-seconds'));
    await tester.ensureVisible(seconds);
    expect(tester.widget<TextField>(seconds).enabled, isFalse);
    expect(find.text(_needsNewerCore), findsOneWidget);
    await tester.enterText(
      find.byWidgetPredicate((w) => w is TextField && w.controller?.text == '280'),
      '300',
    );
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('保存编辑内容'));

    expect(core.aiPutBodies.last['chat'], {'max_chars': 300});
  });

  testWidgets(
    'Knowledge settings use canonical `top_k`/`min_score` and editing KB entry preserves `questions`, `direct`, `enabled`',
    (tester) async {
      final core = _FakeAiCore();
      await _pumpAiPage(tester, core);

      await _selectSection(tester, 'knowledge');
      await tester.pumpAndSettle();

      // Status row must NOT render raw boolean `"true"`
      expect(find.text('true'), findsNothing);

      // Edit existing KB entry's title only
      final kbRow = find.textContaining('理智检定说明').first;
      await tester.ensureVisible(kbRow);
      await tester.tap(kbRow);
      await tester.pumpAndSettle();

      final titleField = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '理智检定说明',
      );
      expect(titleField, findsOneWidget);
      await tester.enterText(titleField, '理智检定速查');
      await tester.pumpAndSettle();

      final saveBtn = find.textContaining('保存').last;
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(core.kbEntryPostBodies, hasLength(1));
      expect(core.kbEntries.first['title'], '理智检定速查');
      // CRITICAL: questions, direct, enabled MUST be preserved!
      expect(core.kbEntries.first['questions'], ['怎么过理智', 'sc 怎么用']);
      expect(core.kbEntries.first['direct'], isTrue);
      expect(core.kbEntries.first['enabled'], isFalse);

      // Open KB settings and save a single change -> must send `top_k` / `min_score`, never `topK` / `threshold`
      final kbSettingsRow = find.byKey(const ValueKey('settings-category-retrieval'));
      await tester.ensureVisible(kbSettingsRow);
      await tester.tap(kbSettingsRow);
      await tester.pumpAndSettle();
      final topKField = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '4',
      );
      expect(topKField, findsOneWidget);
      await tester.enterText(topKField, '6');
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.byType(V2Switch).at(1));
      expect(core.kbSettingsPutBodies.single, {'sources': {'help': false}});
      expect(core.kbSettings['top_k'], 4);
      expect(core.kbSettings['sources']['custom'], isTrue);
      final saveKbBtn = find.textContaining('保存').last;
      await tester.ensureVisible(saveKbBtn);
      await tester.tap(saveKbBtn);
      await tester.pumpAndSettle();

      expect(core.kbSettingsPutBodies.last, {'top_k': 6});
      expect(core.kbSettingsPutBodies.last.containsKey('topK'), isFalse);
      expect(core.kbSettingsPutBodies.last.containsKey('threshold'), isFalse);
      expect(core.kbSettings['top_k'], 6);
      expect(core.kbSettings['min_score'], 0.55);
      expect(core.kbSettings['faq_direct'], isTrue);
    },
  );

  testWidgets(
    'Model test checks `ok` (no false positive on failure) and read failure refuses save',
    (tester) async {
      final core = _FakeAiCore();
      await _pumpAiPage(tester, core);

      await _selectSection(tester, 'models');
      await tester.tap(find.text('测试').first);
      await tester.pumpAndSettle();

      // Core returned ok:false, error:'Invalid API Key 401' -> MUST show error, NOT pass!
      expect(find.textContaining('Invalid API Key 401'), findsWidgets);
      expect(find.textContaining('测试通过'), findsNothing);
    },
  );

  testWidgets(
    'Read failure blocks saving AI settings to prevent empty overwrite',
    (tester) async {
      final core = _FakeAiCore(failAiGet: true);
      await _pumpAiPage(tester, core);

      // Toggling master switch when read failed MUST NOT PUT /api/system/ai!
      await _tapVisible(tester, find.byType(V2Switch).first);
      expect(core.aiPutBodies, isEmpty);
    },
  );

  test('Codec unit tests: diff patch, array concurrent merge, weights, embedding kind, KB entry', () {
    // 1. No-op diff produces empty patch
    final cfg = _fixtureAiConfig();
    expect(aiDiffPatch(cfg['chat'] as Map<String, dynamic>, _deepCopyMap(cfg['chat'] as Map<String, dynamic>)), isEmpty);

    // 2. Single-field diff sends only changed key
    final nextChat = _deepCopyMap(cfg['chat'] as Map<String, dynamic>);
    nextChat['cooldown_sec'] = 12;
    expect(aiDiffPatch(cfg['chat'] as Map<String, dynamic>, nextChat), {'cooldown_sec': 12});

    // 3. Concurrent sibling edit is preserved; same-item concurrent edit triggers conflict
    final freshNpcs = [
      _deepCopyMap((cfg['npc']['list'] as List)[0] as Map<String, dynamic>),
      _deepCopyMap((cfg['npc']['list'] as List)[1] as Map<String, dynamic>),
      {'id': 'npc_remote', 'name': '远端新增 NPC', 'enabled': true},
    ];
    final baseline0 = _deepCopyMap((cfg['npc']['list'] as List)[0] as Map<String, dynamic>);
    final edited0 = _deepCopyMap(baseline0)..['name'] = '新图书管理员';
    final okMerge = aiMergeArrayItem(
      freshList: freshNpcs,
      keyOf: (m) => '${m['id']}',
      baselineItem: baseline0,
      editedItem: edited0,
    );
    expect(okMerge.conflict, isFalse);
    expect(okMerge.merged.map((m) => m['id']), ['npc_keeper', 'npc_bartender', 'npc_remote']);
    expect(okMerge.merged.first['name'], '新图书管理员');

    // Now simulate remote concurrent modification of the SAME npc_keeper
    freshNpcs[0]['persona'] = '被 WebUI 修改的人设';
    final conflictMerge = aiMergeArrayItem(
      freshList: freshNpcs,
      keyOf: (m) => '${m['id']}',
      baselineItem: baseline0,
      editedItem: edited0,
    );
    expect(conflictMerge.conflict, isTrue);

    // 4. Usage slot preserves weights [3, 7] and caps embed to 1 + priority
    final replySlot = aiBuildUsageSlot(
      usageKey: 'reply',
      strategy: 'weight',
      entries: const [(id: 'm_flash', weight: 3), (id: 'm_pro', weight: 7)],
    );
    expect(replySlot['strategy'], 'weight');
    expect(replySlot['models'], [
      {'id': 'm_flash', 'weight': 3},
      {'id': 'm_pro', 'weight': 7},
    ]);
    final embedSlot = aiBuildUsageSlot(
      usageKey: 'embed',
      strategy: 'weight',
      entries: const [(id: 'm_embed', weight: 5), (id: 'm_embed2', weight: 9)],
    );
    expect(embedSlot['strategy'], 'priority');
    expect(embedSlot['models'], [
      {'id': 'm_embed', 'weight': 5},
    ]);

    // 5. Embedding model preserves kind='embedding', vision=false, max_tokens default 0
    final embModel = aiBuildModelEntry(
      id: 'm_e2',
      name: 'BGE',
      providerId: 'p_sf',
      model: 'BAAI/bge-m3',
      kind: 'embedding',
      vision: true,
      enabled: true,
    );
    expect(embModel['kind'], 'embedding');
    expect(embModel['vision'], isFalse);
    expect(embModel['max_tokens'], 0);

    // 6. Vision usage filter excludes non-vision and embedding models
    final models = (cfg['models'] as List).cast<Map<String, dynamic>>();
    expect(aiEligibleModelsForUsage('vision', models).map((m) => m['id']), ['m_flash']);
    expect(aiEligibleModelsForUsage('embed', models).map((m) => m['id']), ['m_embed']);
    expect(aiEligibleModelsForUsage('reply', models).map((m) => m['id']), ['m_flash', 'm_pro']);
  });

  testWidgets(
    'AI memory switches kinds (summary/fact/alias), edits with previous_content, and preserves draft on conflict',
    (tester) async {
      final core = _FakeAiCore();
      await _pumpAiPage(tester, core);

      await _selectSection(tester, 'summary');

      // Switch to `alias` tab and verify `?kind=alias` is requested
      await _selectSection(tester, 'alias');
      await tester.pumpAndSettle();
      expect(
        core.memoryGetUris.any((u) => u.queryParameters['kind'] == 'alias'),
        isTrue,
      );
      expect(find.text('阿伟指代玩家10086'), findsOneWidget);

      // Open alias editor
      await tester.tap(find.text('阿伟指代玩家10086').first);
      await tester.pumpAndSettle();

      // Simulate concurrent remote edit BEFORE user saves
      core.memories.firstWhere((m) => m['id'] == 3)['content'] = '远端刚更新的称呼说明';

      final contentField = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '阿伟指代玩家10086',
      );
      await tester.enterText(contentField, '我的本地草稿修改');
      await tester.pumpAndSettle();

      final saveBtn = find.text('保存').last;
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      // Sent previous_content and preserved draft on conflict!
      expect(core.memoryPutBodies, hasLength(1));
      expect(core.memoryPutBodies.last['previous_content'], '阿伟指代玩家10086');
      expect(core.memoryPutBodies.last['previous_approved'], isFalse);
      expect(find.textContaining('已保留你的草稿'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == '我的本地草稿修改',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'NPC section shows side-by-side list + editor on wide screens and replaces editor cleanly when switching NPCs',
    (tester) async {
      final core = _FakeAiCore();
      core.aiCfg['npc'] = {
        'enabled': true,
        'list': [
          {
            'id': 'npc_1',
            'name': '酒馆老板',
            'enabled': true,
            'triggers': ['老板'],
            'persona': '热情健谈',
          },
          {
            'id': 'npc_2',
            'name': '图书管理员',
            'enabled': true,
            'triggers': ['馆长'],
            'persona': '冷静严谨',
          },
        ],
      };
      await _pumpAiPage(tester, core);
      await _selectSection(tester, 'npc');

      // Tap first NPC -> wide screen renders list + editor side-by-side
      await tester.tap(find.text('酒馆老板').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-editor-list')), findsOneWidget);
      expect(find.text('图书管理员'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == '热情健谈',
        ),
        findsOneWidget,
      );

      // Tap second NPC directly from the left list -> replaces right editor cleanly without stacking
      await tester.tap(find.text('图书管理员').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-editor-list')), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == '冷静严谨',
        ),
        findsOneWidget,
      );

      // Shrink to narrow phone -> keeps editor open cleanly with zero overflow
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-editor-list')), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == '冷静严谨',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
