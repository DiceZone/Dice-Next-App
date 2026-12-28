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
import 'package:dice_next_app/pages/extensions/replies_commands_help_pages.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';

Map<String, dynamic> _copyMap(Map<String, dynamic> m) =>
    jsonDecode(jsonEncode(m)) as Map<String, dynamic>;

/// Fixture 3: account-scoped multi-condition weighted custom reply.
Map<String, dynamic> _fixtureReplyAccountScoped() => {
      'id': '42',
      'matchType': 'search',
      'matchContent': '早上好',
      'replyContent': '早安呀！',
      'conditions': [
        {'type': 'search', 'content': '早上好'},
        {'type': 'keyword', 'content': '早安'},
      ],
      'logic': 'or',
      'results': ['早安呀！', '起这么早！'],
      'resultWeights': [3, 7],
      'priority': 120,
      'enabled': true,
      'prob': 85,
      'cooldownSec': 30,
      'cooldownNotice': '冷却中',
      'dayLimit': 5,
      'dayLimitNotice': '今天够啦',
      'scopeMode': 'allow',
      'scopeIds': '10001,10002',
      'scopeUsersMode': 'deny',
      'scopeUsers': '99999',
      'channelScope': 'account',
      'channelTarget': 'adp_qq1',
    };

/// Fixture 4: compound causal rule with counter_check + counter_add + reply + api_call.
Map<String, dynamic> _fixtureCausalCompound() => {
      'id': 7,
      'name': '每日签到',
      'scope': 'group',
      'scopeIds': ['10001', '10002'],
      'enabled': true,
      'priority': 150,
      'cooldownMs': 60000,
      'cooldownKey': 'per-user',
      'logic': 'and',
      'conditions': [
        {'type': 'keyword', 'content': '签到'},
        {
          'type': 'counter_check',
          'content': '',
          'counterName': 'sign',
          'op': '<',
          'value': 10,
        },
      ],
      'actions': [
        {
          'type': 'counter_add',
          'counterName': 'sign',
          'counterScope': 'per-user',
          'counterDelta': 1,
        },
        {
          'type': 'reply',
          'replies': ['签到成功！第 {counter:sign} 次', '打卡+1'],
        },
        {
          'type': 'api_call',
          'apiUrl': 'https://example.com/hook',
          'apiVar': 'res',
        },
      ],
    };

class _FakeRepliesCore {
  _FakeRepliesCore({this.failEventsGet = false, this.failBroadcastGet = false})
      : replies = [_fixtureReplyAccountScoped()],
        causalRules = [_fixtureCausalCompound()],
        pokeEvent = {
          'poke_enabled': true,
          'poke_reply': {
            'results': ['别戳我啦！', '再戳咬你哦'],
            'resultWeights': [4, 6],
            'prob': 90,
            'cooldownSec': 15,
            'cooldownNotice': '戳太快啦',
            'dayLimit': 20,
            'dayLimitNotice': '今天不给戳了',
            'scopeMode': 'allow',
            'scopeIds': '10001',
            'scopeUsersMode': '',
            'scopeUsers': '',
            'command': '',
          },
        },
        broadcast = {
          'active': true,
          'content': '今晚八点准时开团',
          'pushed': 3,
          'total': 10,
        };

  List<Map<String, dynamic>> replies;
  List<Map<String, dynamic>> causalRules;
  Map<String, dynamic> pokeEvent;
  Map<String, dynamic> broadcast;
  bool failEventsGet;
  bool failBroadcastGet;
  int apiLevel = 9;

  final List<Map<String, dynamic>> replyPutBodies = [];
  final List<Map<String, dynamic>> replyPostBodies = [];
  final List<Map<String, dynamic>> causalPutBodies = [];
  final List<Map<String, dynamic>> eventPutBodies = [];
  final List<Map<String, dynamic>> broadcastPostBodies = [];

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

  MockClient buildClient() => MockClient((req) async {
        final p = req.url.path;
        if (p == '/api/system/status') {
          return _ok({'status': 'ok', 'version': '3.0.0', 'api_level': apiLevel});
        }
        if (p == '/api/replies' && req.method == 'GET') {
          return _ok(replies);
        }
        if (p == '/api/replies' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          replyPostBodies.add(_copyMap(body));
          // Mirror core reply_definition.h strict validation
          final conds = body['conditions'];
          final matchContent = '${body['matchContent'] ?? ''}';
          final hasCond = (conds is List &&
                  conds.any((c) => c is Map && '${c['content'] ?? ''}'.isNotEmpty)) ||
              matchContent.isNotEmpty;
          if (!hasCond) return _fail('match content required');
          final results = body['results'];
          final replyContent = '${body['replyContent'] ?? ''}';
          final hasRes = (results is List &&
                  results.any((r) => r is String && r.isNotEmpty)) ||
              replyContent.isNotEmpty;
          if (!hasRes) {
            return _fail('at least one non-empty reply must have positive weight');
          }
          final created = _copyMap(body)..['id'] = '${replies.length + 100}';
          replies.add(created);
          return _ok(created);
        }
        if (p.startsWith('/api/replies/') && req.method == 'PUT') {
          final id = p.substring('/api/replies/'.length);
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          replyPutBodies.add(_copyMap(body));
          final idx = replies.indexWhere((r) => '${r['id']}' == id);
          if (idx < 0) return _fail('not found');
          final merged = {...replies[idx], ...body};
          // Mirror core: ignore pattern/replies/cooldown, keep canonical fields
          merged.remove('pattern');
          merged.remove('replies');
          merged.remove('cooldown');
          replies[idx] = merged;
          return _ok(merged);
        }
        if (p == '/api/causal/rules' && req.method == 'GET') {
          return _ok(causalRules);
        }
        if (p.startsWith('/api/causal/rules/') && req.method == 'PUT') {
          final id = p.substring('/api/causal/rules/'.length);
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          causalPutBodies.add(_copyMap(body));
          final idx = causalRules.indexWhere((r) => '${r['id']}' == id);
          if (idx < 0) return _fail('not found');
          // Mirror core CausalRule::fromJSON: FULL REPLACE + replies ONLY keeps strings!
          final rawActs = body['actions'] is List ? body['actions'] as List : [];
          final normActs = <Map<String, dynamic>>[];
          for (final a in rawActs) {
            if (a is! Map) continue;
            final m = Map<String, dynamic>.from(a);
            if (m['type'] == 'reply') {
              final rps = m['replies'] is List
                  ? (m['replies'] as List).whereType<String>().toList()
                  : <String>[];
              m['replies'] = rps;
            }
            normActs.add(m);
          }
          final stored = <String, dynamic>{
            'id': int.tryParse(id) ?? 0,
            'name': '${body['name'] ?? ''}',
            'scope': '${body['scope'] ?? 'global'}',
            'scopeIds': body['scopeIds'] is List
                ? (body['scopeIds'] as List).whereType<String>().toList()
                : <String>[],
            'enabled': body['enabled'] != false,
            'priority': (body['priority'] as num?)?.toInt() ?? 100,
            'cooldownMs': (body['cooldownMs'] as num?)?.toInt() ?? 0,
            'cooldownKey': '${body['cooldownKey'] ?? 'per-user'}',
            'logic': '${body['logic'] ?? 'or'}',
            'conditions': body['conditions'] ?? const [],
            'actions': normActs,
          };
          causalRules[idx] = stored;
          return _ok(stored);
        }
        if (p == '/api/counters' && req.method == 'GET') {
          return _ok({'counters': []});
        }
        if (p == '/api/system/events' && req.method == 'GET') {
          if (failEventsGet) return _fail('err', status: 500);
          return _ok(pokeEvent);
        }
        if (p == '/api/system/events' && req.method == 'PUT') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          eventPutBodies.add(_copyMap(body));
          final vals = body['values'] is Map
              ? body['values'] as Map<String, dynamic>
              : body;
          if (vals.containsKey('poke_reply') && vals['poke_reply'] is! Map) {
            return _fail('poke_reply must be an object');
          }
          pokeEvent = {...pokeEvent, ...vals};
          return _ok(pokeEvent);
        }
        if (p == '/api/broadcast' && req.method == 'GET') {
          if (failBroadcastGet) return _fail('err', status: 500);
          return _ok(broadcast);
        }
        if (p == '/api/broadcast' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          broadcastPostBodies.add(_copyMap(body));
          final content = '${body['content'] ?? ''}'.trim();
          if (content.isEmpty) return _fail('empty');
          broadcast = {
            'active': true,
            'content': content,
            'pushed': 0,
            'total': 10,
          };
          return _ok(broadcast);
        }
        if (p == '/api/adapters' && req.method == 'GET') {
          return _ok([
            {
              'id': 'adp_qq1',
              'name': '官机1号',
              'type': 'qq_official',
              'enabled': true,
              'connected': true,
            },
          ]);
        }
        return _ok({});
      });
}

Future<void> _pumpRepliesPage(WidgetTester tester, _FakeRepliesCore core) async {
  tester.view.physicalSize = const Size(1280, 900);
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
  await tester.runAsync(state.refreshCoreMeta);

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
        home: const Scaffold(body: RepliesPage()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final apiLevel in [8, 9, 10]) {
    testWidgets('Reply options added with API levels 9 and 10 on a core of level $apiLevel', (tester) async {
      final core = _FakeRepliesCore()..apiLevel = apiLevel;
      await _pumpRepliesPage(tester, core);
      await tester.tap(find.textContaining('早上好').first);
      await tester.pumpAndSettle();

      final supported = apiLevel >= 9;
      expect(
        find.textContaining('更新核心后即可使用'),
        switch (apiLevel) { 8 => findsNWidgets(2), 9 => findsOneWidget, _ => findsNothing },
      );
      final template = find.byKey(const ValueKey('reply-seal-template'));
      expect(tester.widget<V2Switch>(template).onChanged, apiLevel >= 10 ? isNotNull : isNull);
      final suffix = find.widgetWithText(V2Button, '后缀匹配').first;
      expect(tester.widget<V2Button>(suffix).onPressed, supported ? isNotNull : isNull);
      expect(tester.widget<V2Button>(find.widgetWithText(V2Button, '前缀匹配').first).onPressed, isNotNull);
      if (!supported) return;

      if (apiLevel >= 10) {
        await tester.ensureVisible(template);
        await tester.tap(template);
        await tester.pumpAndSettle();
        expect(find.textContaining(r'{$t玩家}'), findsWidgets);
      }
      await tester.ensureVisible(suffix);
      await tester.tap(suffix);
      await tester.pumpAndSettle();
      final save = find.textContaining('保存').last;
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(core.replies.first['conditions'], [
        {'type': 'suffix', 'content': '早上好'},
        {'type': 'keyword', 'content': '早安'},
      ]);
      expect(core.replies.first['sealTemplate'], apiLevel >= 10 ? isTrue : isNull);
    });
  }

  testWidgets(
    'Custom reply reads canonical conditions/results/weights, single-field edit preserves all fields',
    (tester) async {
      final core = _FakeRepliesCore();
      await _pumpRepliesPage(tester, core);

      // List must display canonical match content (`早上好`) & reply (`早安呀！`)
      expect(find.textContaining('早上好'), findsWidgets);
      await tester.tap(find.textContaining('早上好').first);
      await tester.pumpAndSettle();

      // Change ONLY cooldownSec from 30 to 45
      final cdField = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '30',
      );
      expect(cdField, findsOneWidget);
      await tester.enterText(cdField, '45');
      await tester.pumpAndSettle();

      final saveBtn = find.textContaining('保存').last;
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(core.replyPutBodies, hasLength(1));
      final stored = core.replies.first;
      expect(stored['cooldownSec'], 45);
      expect(stored['conditions'], [
        {'type': 'search', 'content': '早上好'},
        {'type': 'keyword', 'content': '早安'},
      ]);
      expect(stored['logic'], 'or');
      expect(stored['results'], ['早安呀！', '起这么早！']);
      expect(stored['resultWeights'], [3, 7]);
      expect(stored['priority'], 120);
      expect(stored['prob'], 85);
      expect(stored['cooldownNotice'], '冷却中');
      expect(stored['dayLimit'], 5);
      expect(stored['dayLimitNotice'], '今天够啦');
      expect(stored['scopeMode'], 'allow');
      expect(stored['scopeIds'], '10001,10002');
      expect(stored['scopeUsersMode'], 'deny');
      expect(stored['scopeUsers'], '99999');
      expect(stored['channelScope'], 'account');
      expect(stored['channelTarget'], 'adp_qq1');
    },
  );

  testWidgets(
    'Compound causal rule edit preserves multi-conditions, counter/api actions, and sends string[] replies',
    (tester) async {
      final core = _FakeRepliesCore();
      await _pumpRepliesPage(tester, core);

      await tester.tap(find.text('因果规则').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('每日签到').first);
      await tester.pumpAndSettle();

      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '每日签到',
      );
      expect(nameField, findsOneWidget);
      await tester.enterText(nameField, '每日打卡');
      await tester.pumpAndSettle();

      final saveBtn = find.textContaining('保存').last;
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(core.causalPutBodies, hasLength(1));
      final stored = core.causalRules.first;
      expect(stored['name'], '每日打卡');
      expect(stored['scope'], 'group');
      expect(stored['scopeIds'], ['10001', '10002']);
      expect(stored['priority'], 150);
      expect(stored['cooldownMs'], 60000);
      expect(stored['cooldownKey'], 'per-user');
      expect(stored['logic'], 'and');
      expect((stored['conditions'] as List), hasLength(2));
      expect((stored['actions'] as List), hasLength(3));
      final replyAct = (stored['actions'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((a) => a['type'] == 'reply');
      expect(replyAct['replies'], ['签到成功！第 {counter:sign} 次', '打卡+1']);
    },
  );

  testWidgets(
    'Poke reply reads/writes structured object and broadcast reads/writes `content`',
    (tester) async {
      final core = _FakeRepliesCore();
      await _pumpRepliesPage(tester, core);

      // 1. Poke reply
      await tester.tap(find.text('戳一戳回复').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('别戳我啦！'), findsWidgets);

      final cdField = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '15',
      );
      expect(cdField, findsOneWidget);
      await tester.enterText(cdField, '25');
      await tester.pumpAndSettle();

      final toggle = find.byType(V2Switch).first;
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(core.eventPutBodies.single['values'], {'poke_enabled': false});
      expect(core.pokeEvent['poke_reply']['cooldownSec'], 15);
      expect(tester.widget<V2Switch>(toggle).value, isFalse);

      final savePoke = find.textContaining('保存').last;
      await tester.ensureVisible(savePoke);
      await tester.tap(savePoke);
      await tester.pumpAndSettle();

      expect(core.eventPutBodies, hasLength(2));
      expect((core.eventPutBodies.last['values'] as Map).keys, ['poke_reply']);
      expect(core.pokeEvent['poke_enabled'], isFalse);
      final sentPoke = core.pokeEvent['poke_reply'] as Map<String, dynamic>;
      expect(sentPoke['cooldownSec'], 25);
      expect(sentPoke['results'], ['别戳我啦！', '再戳咬你哦']);
      expect(sentPoke['resultWeights'], [4, 6]);

      // 2. Broadcast
      await tester.tap(find.text('触发式广播').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('今晚八点准时开团'), findsWidgets);

      final bcField = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '今晚八点准时开团',
      );
      expect(bcField, findsOneWidget);
      await tester.enterText(bcField, '明天下午两点续团');
      await tester.pumpAndSettle();

      final saveBc = find.byIcon(LucideIcons.send).first;
      await tester.ensureVisible(saveBc);
      await tester.tap(saveBc);
      await tester.pumpAndSettle();

      expect(core.broadcastPostBodies, hasLength(1));
      expect(core.broadcastPostBodies.last['content'], '明天下午两点续团');
      expect(core.broadcast['content'], '明天下午两点续团');
    },
  );

  testWidgets(
    'Read failure blocks saving poke/broadcast and concurrent causal edit preserves draft',
    (tester) async {
      final failCore = _FakeRepliesCore(failEventsGet: true, failBroadcastGet: true);
      await _pumpRepliesPage(tester, failCore);

      await tester.tap(find.text('触发式广播').first);
      await tester.pumpAndSettle();
      final bcField = find.byType(TextField).first;
      await tester.enterText(bcField, '不应覆盖');
      await tester.pumpAndSettle();
      final saveBtn = find.byIcon(LucideIcons.send).first;
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(failCore.broadcastPostBodies, isEmpty);

      // Concurrent edit protection on causal rule
      final core = _FakeRepliesCore();
      await _pumpRepliesPage(tester, core);
      await tester.tap(find.text('因果规则').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('每日签到').first);
      await tester.pumpAndSettle();

      // Mutate rule remotely before user clicks save
      core.causalRules.first['priority'] = 999;

      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '每日签到',
      );
      await tester.enterText(nameField, '我的本地修改');
      await tester.pumpAndSettle();
      final saveCausal = find.textContaining('保存').last;
      await tester.ensureVisible(saveCausal);
      await tester.tap(saveCausal);
      await tester.pumpAndSettle();

      // Must NOT overwrite remote rule, and must show conflict dialog!
      expect(core.causalPutBodies, isEmpty);
      expect(core.causalRules.first['priority'], 999);
      expect(find.text('配置已被其他端修改'), findsOneWidget);
    },
  );

  testWidgets(
    'Custom replies list+editor and match tester input+result sit side-by-side on wide screens and fit narrow screens cleanly',
    (tester) async {
      final core = _FakeRepliesCore();
      await _pumpRepliesPage(tester, core);

      // Wide screen: clicking a reply shows side-by-side list + editor
      await tester.tap(find.textContaining('早上好').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-editor-list')), findsOneWidget);

      // Close editor back to category rail, then switch to Match Tester
      await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-category-tester')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('editor-preview-split')), findsOneWidget);

      // Shrink to 320dp narrow phone -> stacks cleanly with zero overflow
      tester.view.physicalSize = const Size(320, 680);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('editor-preview-split')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
