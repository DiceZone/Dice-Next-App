import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dice_next_app/api/api_models.dart';
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/auth/auth_gate.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/layout/app_shell.dart';
import 'package:dice_next_app/main.dart';
import 'package:dice_next_app/pages/about_page.dart';
import 'package:dice_next_app/pages/adapters_page.dart';
import 'package:dice_next_app/pages/chat_page.dart';
import 'package:dice_next_app/pages/client_error_logs_view.dart';
import 'package:dice_next_app/pages/feedback_view.dart';
import 'package:dice_next_app/pages/performance_view.dart';
import 'package:dice_next_app/pages/storage_view.dart';
import 'package:dice_next_app/pages/dashboard_page.dart';
import 'package:dice_next_app/pages/data_pages.dart';
import 'package:dice_next_app/pages/extensions_hub_page.dart';
import 'package:dice_next_app/pages/runtime_logs_page.dart';
import 'package:dice_next_app/pages/settings_page.dart';
import 'package:dice_next_app/platform/bundled_core_host.dart';
import 'package:dice_next_app/platform/desktop_windows.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/theme/app_tokens.dart';
import 'package:dice_next_app/theme/personalization.dart';
import 'package:dice_next_app/theme/dice_logo.dart';
import 'package:dice_next_app/widgets/adapter_sub_page.dart';
import 'package:dice_next_app/widgets/badge_painter.dart';
import 'package:dice_next_app/pages/dashboard_actions.dart';
import 'package:dice_next_app/utils/core_time.dart';
import 'package:dice_next_app/widgets/chat_message_content.dart';
import 'package:dice_next_app/widgets/chat_emoji_picker.dart';
import 'package:dice_next_app/widgets/draggable_panel.dart';
import 'package:dice_next_app/widgets/overflow_text.dart';
import 'package:dice_next_app/widgets/secret_text_field.dart';
import 'package:dice_next_app/widgets/studio_drilldown.dart';
import 'package:dice_next_app/widgets/studio_pagination.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/widgets/windows_caption_bar.dart';
import 'package:dice_next_app/ws/ws_client.dart';

Widget _wrapWithApp(AppState state, Widget home) {
  return ChangeNotifierProvider<AppState>.value(
    value: state,
    child: Consumer<AppState>(
      builder: (context, app, _) => MaterialApp(
        theme: AppTheme.light(app.personalization),
        darkTheme: AppTheme.dark(app.personalization),
        themeMode: app.themeMode,
        locale: app.locale,
        supportedLocales: [
          for (final l in supportedAppLanguages) l.locale,
        ],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: home,
      ),
    ),
  );
}

Finder _chatMessageText(Finder matching) => find.descendant(
  of: find.byWidgetPredicate((widget) => widget is ChatMessageContent && !widget.compact),
  matching: matching,
);

http.Response _okJson(Object? data, {Map<String, String>? extraHeaders}) {
  return http.Response(
    jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
    200,
    headers: {'content-type': 'application/json', ...?extraHeaders},
  );
}

const _moduleDescription = '插件完整简介，包含用法与配置说明。';
const _commandSummary = '执行一次测试掷骰。';
const _commandDescription = '$_commandSummary\n可指定骰子数量和面数。';
const _commandExample = '.sample 4d17';
const _sampleReplyKey = 'dice.sample';
const _baseReply = '全局测试回复';
const _personaReply = '人设测试回复';

MockClient _createFullP0MockClient({
  bool startAuthed = false,
  bool initialAllowExternal = true,
  ValueChanged<Map<String, dynamic>>? onRuleChange,
  ValueChanged<String>? onRequest,
  List<Map<String, dynamic>>? recentChats,
  List<Map<String, dynamic>>? groupMessages,
  List<Map<String, dynamic>>? groups,
  List<Map<String, dynamic>>? players,
}) {
  var authed = startAuthed;
  var allowExternal = initialAllowExternal;
  final rules = <String, dynamic>{
    for (final key in const [
      'listen_group_kick', 'listen_other_dice_kick', 'kicked_ban_inviter',
      'listen_group_ban', 'leave_on_mute', 'banned_ban_inviter', 'leave_black_qq',
    ]) key: false,
  };
  final personas = <Map<String, dynamic>>[
    {'id': 7, 'name': '测试人设', 'description': '用于测试文案作用域'},
  ];
  final personaEntries = <String, Map<String, dynamic>>{
    'en': {
      'locale': 'en',
      'key': _sampleReplyKey,
      'value': _personaReply,
      'format': 'markdown',
    },
  };
  return MockClient((request) async {
    final path = request.url.path;
    onRequest?.call(path);
    if (path == '/api/auth/status') {
      return _okJson({
        'required': true,
        'authed': authed,
        'need_setup': false,
        'passwordless': false,
        'role': authed ? 'full' : 'none',
      });
    }
    if (path == '/api/auth/logout') authed = false;
    if (path == '/api/auth/login') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (body['password'] == 'Dice!Next2026') {
        authed = true;
        return _okJson(
          {'authed': true},
          extraHeaders: {'set-cookie': 'dn_session_w=ok; Path=/; Max-Age=3600'},
        );
      }
      return http.Response(
        jsonEncode({'code': 401, 'message': 'wrong'}),
        401,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path == '/api/test/message') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'reply': '测试员 掷骰 ${body['text']} = 5',
          'markdown': false,
          'matched': true,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path == '/api/feedback') {
      return _okJson({'items': [], 'enabled': true, 'more': false});
    }
    if (path == '/api/dashboard/stats') {
      return _okJson({
        'uptime_seconds': 3720,
        'active_connections': 1,
        'total_adapters': 1,
        'player_count': 12,
        'group_count': 3,
        'active_logs': 1,
        'total_logs': 2,
        'total_commands': 99,
        'total_rules': 4,
        'active_sessions': 1,
        'recent_logs': [
          {
            'id': '1',
            'timestamp': '2026-11-30T10:00:00Z',
            'level': 'info',
            'module': 'Core',
            'message': 'Dice!Next ready',
          }
        ],
      });
    }
    if (path == '/api/system/sysinfo') {
      return _okJson({
        'os': 'macOS 15.3',
        'os_id': 'macos',
        'cpu_model': 'Apple Silicon',
        'cpu_cores': 8,
        'cpu_physical': 8,
        'cpu_mhz': 3200,
        'cpu_load': 18.5,
        'mem_total_mb': 16384,
        'mem_used_mb': 8192,
        'mem_load': 50.0,
        'proc_mem_mb': 48,
        'disks': [
          {
            'mount': '/',
            'label': 'Macintosh HD',
            'fs': 'apfs',
            'model': 'Apple SSD',
            'total_gb': 500,
            'used_gb': 200,
            'load': 40,
          }
        ],
      });
    }
    if (path == '/api/adapters') {
      return _okJson([
        {
          'id': 'a1',
          'name': 'Test OneBot',
          'type': 'onebot_v11',
          'connectionMode': 'forward_ws',
          'endpoint': 'ws://127.0.0.1:3001',
          'enabled': true,
          'status': 'connected',
          'loginId': '2854196310',
          'createdAt': '2026-11-30T00:00:00Z',
        }
      ]);
    }
    if (path == '/api/groups') {
      return _okJson(groups ?? [
        {
          'platform': 'onebot_v11',
          'groupId': '88001234',
          'name': 'CoC 跑团测试群',
          'enabled': true,
        }
      ]);
    }
    if (path == '/api/players') {
      return _okJson(players ?? [
        {
          'platform': 'onebot_v11',
          'userId': '10086',
          'nickname': '调查员甲',
          'commandCount': 42,
        }
      ]);
    }
    if (path == '/api/chat/recent' && recentChats != null) {
      return _okJson(recentChats);
    }
    if (path == '/api/groups/onebot_v11/88001234/messages' && groupMessages != null) {
      return _okJson({'messages': groupMessages});
    }
    if (path == '/api/resources/images') {
      final dir = request.url.queryParameters['directory'] ?? '';
      if (dir == 'stickers') {
        return _okJson({
          'items': [
            {
              'id': 'data/images/stickers/happy.png',
              'path': 'stickers/happy.png',
              'name': 'happy.png',
              'isDirectory': false,
              'size': 2048,
              'modified': 1764500000,
              'references': 1,
              'code': '[img,file=data/images/stickers/happy.png]',
            }
          ],
          'total': 1,
          'page': 1,
          'size': 60,
          'directory': 'stickers',
          'root': 'data/images',
        });
      }
      return _okJson({
        'items': [
          {
            'id': 'data/images/stickers',
            'path': 'stickers',
            'name': 'stickers',
            'isDirectory': true,
            'size': 0,
            'modified': 1764500000,
            'references': 0,
            'code': '',
          },
          {
            'id': 'data/images/dice.png',
            'path': 'dice.png',
            'name': 'dice.png',
            'isDirectory': false,
            'size': 4096,
            'modified': 1764500000,
            'references': 2,
            'code': '[img,file=data/images/dice.png]',
          },
        ],
        'total': 2,
        'page': 1,
        'size': 60,
        'directory': '',
        'root': 'data/images',
      });
    }
    if (path == '/api/backup/config') {
      return _okJson({
        'enabled': true,
        'schedule': 'daily',
        'dailyTime': '03:00',
        'intervalHours': 24,
        'keepDays': 7,
        'selection': {'config': true, 'coreDatabase': true},
      });
    }
    if (path == '/api/backup/create') {
      return _okJson({'name': 'manual-test.zip'});
    }
    if (path == '/api/backup/list') {
      return _okJson([]);
    }
    if (path == '/api/system/server-config') {
      var listenChanged = false;
      if (request.method == 'PUT') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['host'] is String) {
          allowExternal = body['host'] != '127.0.0.1';
          listenChanged = true;
        }
        if (body['allow_external'] is bool) {
          allowExternal = body['allow_external'] as bool;
        }
      }
      return _okJson({
        'host': '0.0.0.0',
        'port': 18088,
        'allow_external': allowExternal,
        'loopback_only': false,
        'has_password': true,
        'restart_required': listenChanged,
      });
    }
    if (path == '/api/system/external-webui') {
      if (request.method == 'PUT') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['allow_external'] is bool) {
          allowExternal = body['allow_external'] as bool;
        }
      }
      return _okJson({
        'host': '0.0.0.0',
        'port': 18088,
        'allow_external': allowExternal,
        'loopback_only': false,
        'has_password': true,
        'restart_required': false,
      });
    }
    if (path == '/api/system/network-info') {
      return _okJson({
        'lan': {
          'status': 'ready',
          'addresses': ['192.168.1.25'],
          'stale': false,
          'checked_at': 0,
        },
        'wan': {
          'status': 'ready',
          'addresses': [],
          'stale': false,
          'checked_at': 0,
        },
        'refreshing': false,
        'attempted_at': 0,
      });
    }
    if (path == '/api/system/log-mode') {
      return _okJson({'level': 'info', 'raw': false});
    }
    if (path == '/api/system/status') {
      return _okJson({
        'version': '3.0.0',
        'build': 992,
        'prerelease': true,
        'buildTime': '2026-12-01T02:08:14Z',
      });
    }
    if (path == '/api/system/update') {
      return _okJson({
        'current': {
          'version': '3.0.0',
          'build': 992,
          'tag': 'v3.0.0-beta.992',
          'prerelease': true,
        },
        'platform': {'os': 'macos', 'arch': 'arm64'},
        'latest': null,
        'updateAvailable': false,
        'phase': 'idle',
        'error': '',
        'downloadedBytes': 0,
        'totalBytes': 0,
        'installSupported': true,
        'downloadSupported': true,
        'canCancel': false,
      });
    }
    // Scoped Basic Settings & Extensions endpoints
    if (path == '/api/masters') return _okJson([]);
    if (path == '/api/system/prefixes') {
      return _okJson({'prefixes': ['.', '。']});
    }
    if (path == '/api/system/timezone') {
      return _okJson({'timezone': 'Asia/Shanghai'});
    }
    if (path == '/api/system/global' && onRuleChange != null) {
      if (request.method == 'PUT') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        onRuleChange(body);
        rules.addAll(body['values'] as Map<String, dynamic>);
      }
      return _okJson({'values': rules, 'overrides': {}});
    }
    if (path == '/api/system/events' ||
        path == '/api/system/expression-engine' ||
        path == '/api/system/global' ||
        path == '/api/system/quote-reply' ||
        path == '/api/system/auto-card' ||
        path == '/api/system/respond-self' ||
        path == '/api/system/roll-reason' ||
        path == '/api/system/forward-long' ||
        path == '/api/system/reply-segment' ||
        path == '/api/system/nick-wrap' ||
        path == '/api/system/autostart' ||
        path == '/api/system/censor' ||
        path == '/api/system/js-fetch' ||
        path == '/api/system/plugin-verify' ||
        path == '/api/system/friend-clean' ||
        path == '/api/system/ai') {
      return _okJson({});
    }
    if (path == '/api/plugins/js') {
      return _okJson([
        {
          'name': '示例插件',
          'filename': 'example.js',
          'version': '1.2.3',
          'author': '测试作者',
          'desc': _moduleDescription,
        },
      ]);
    }
    if (path == '/api/commands') {
      return _okJson([
        {
          'cmd': '.sample',
          'title': request.url.queryParameters['lang'] == 'en'
              ? 'Sample roll'
              : '测试掷骰',
          'desc': _commandDescription,
          'example': _commandExample,
          'category': '测试分类',
          'replies': [
            {'key': _sampleReplyKey, 'default': _baseReply},
          ],
        },
      ]);
    }
    if (path == '/api/i18n/all') {
      return _okJson([
        {'key': _sampleReplyKey, 'default': _baseReply, 'override': null},
      ]);
    }
    if (path == '/api/personas/active') {
      return _okJson({'globalId': 0, 'pool': []});
    }
    if (path == '/api/personas') {
      if (request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final id = personas.length + 7;
        personas.add({'id': id, ...body});
        return _okJson({'id': id});
      }
      return _okJson(personas);
    }
    if (path == '/api/personas/7/entries') {
      if (request.method == 'GET') return _okJson(personaEntries.values.toList());
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final locale = body['locale'] as String;
      expect(body['key'], _sampleReplyKey);
      if (request.method == 'PUT') {
        expect(body['format'], 'markdown');
        personaEntries[locale] = body;
      } else if (request.method == 'DELETE') {
        personaEntries.remove(locale);
      }
      return _okJson(null);
    }
    if (path == '/api/mod/lua' ||
        path == '/api/decks' ||
        path == '/api/causal/rules' ||
        path == '/api/help/files') {
      return _okJson([]);
    }
    if (path == '/api/rules') return _okJson({'packs': []});
    return http.Response('{}', 404);
  });
}

Future<void> _openGroupPlayground(WidgetTester tester) async {
  await tester.tap(find.text('测试台'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('群测试'));
  await tester.pumpAndSettle();
}

Future<void> _tapDrawerItem(WidgetTester tester, String label) async {
  final item = find.descendant(of: find.byType(Drawer), matching: find.text(label));
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

// DESIGN_GUIDELINES.md §4: grouped cards need the settings canvas.
/// Soft-filled controls whose fill equals the colour painted behind them.
List<String> _controlsOnSameColor(WidgetTester tester) {
  final out = <String>[];
  final controls = find.byWidgetPredicate((w) =>
      w is StudioSearchField ||
      (w is V2Select && w.tonal) ||
      w is StudioSegmentedControl ||
      (w is V2Badge && (w.variant == V2BadgeVariant.neutral ||
          w.variant == V2BadgeVariant.secondary)) ||
      (w is V2Button && w.variant == V2ButtonVariant.secondary));
  for (final e in controls.evaluate()) {
    final root = e.renderObject;
    if (root is! RenderBox || !root.hasSize || root.size.isEmpty) continue;
    Color? fill;
    void visit(RenderObject o) {
      if (fill != null) return;
      fill = _paintedColor(o);
      if (fill == null) o.visitChildren(visit);
    }
    visit(root);
    if (fill == null) continue;
    RenderObject? p = root.parent;
    Color? behind;
    while (p != null) {
      behind = _paintedColor(p);
      if (behind != null) break;
      p = p.parent;
    }
    if (behind != null && behind == fill) {
      out.add(e.widget.runtimeType.toString());
    }
  }
  return out;
}

/// Opaque colour a render object paints, if any.
Color? _paintedColor(RenderObject o) {
  if (o is RenderDecoratedBox) {
    final d = o.decoration;
    if (d is BoxDecoration && d.color != null && d.color!.a > 0.99) return d.color;
    if (d is BoxDecoration && d.gradient != null) return const Color(0x01000000);
  }
  if (o is RenderPhysicalModel && o.color.a > 0.99) return o.color;
  if (o is RenderPhysicalShape && o.color.a > 0.99) return o.color;
  final n = o.runtimeType.toString();
  if (n == '_RenderColoredBox') {
    final c = (o as dynamic).color as Color;
    if (c.a > 0.99) return c;
  }
  return null;
}

/// Grouped cards whose nearest painted background is the card colour itself
/// (white on white).
List<String> _cardsOnSameColor(WidgetTester tester, Color card) {
  final out = <String>[];
  for (final e in find.byType(StudioGroupedSection).evaluate()) {
    final section = e.widget as StudioGroupedSection;
    RenderObject? cardBox;
    void visit(RenderObject o) {
      if (cardBox != null) return;
      if (o is RenderDecoratedBox && o.decoration is BoxDecoration &&
          (o.decoration as BoxDecoration).color == card &&
          (o.decoration as BoxDecoration).border == null) {
        cardBox = o;
        return;
      }
      o.visitChildren(visit);
    }
    visit(e.renderObject!);
    if (cardBox == null) continue;
    if (!(cardBox as RenderBox).hasSize || (cardBox as RenderBox).size.isEmpty) continue;
    RenderObject? p = cardBox!.parent;
    Color? behind;
    while (p != null) {
      behind = _paintedColor(p);
      if (behind != null) break;
      p = p.parent;
    }
    if (behind == card) {
      final texts = find
          .descendant(of: find.byWidget(section), matching: find.byType(Text))
          .evaluate()
          .take(2)
          .map((t) => (t.widget as Text).data)
          .join('/');
      out.add('${section.title ?? '(untitled)'} [$texts]');
    }
  }
  return out;
}

Future<void> _tapSettingsCategory(WidgetTester tester, String label, {bool upwards = false}) async {
  final sidebar = find.byKey(const PageStorageKey<String>('settings-desktop-sidebar'));
  final item = find.descendant(of: sidebar, matching: find.text(label));
  await tester.scrollUntilVisible(
    item,
    upwards ? -160 : 160,
    scrollable: find.descendant(of: sidebar, matching: find.byType(Scrollable)),
  );
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppLocalizations.preloadAll();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  for (final width in [390.0, 1050.0]) {
    testWidgets('Restoring the official log site fills the editor at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const official = 'https://log-api.dice.zone/api/dice/log';
      const custom = 'https://logs.example.test/upload';
      Map<String, dynamic>? saved;
      final jar = PersistentCookieJar();
      final app = AppState(
        cookieJar: jar,
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
        api: CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((request) async {
            if (request.url.path == '/api/system/logsite') {
              if (request.method == 'PUT') {
                saved = jsonDecode(request.body) as Map<String, dynamic>;
                return _okJson(saved);
              }
              return _okJson({
                'url': custom,
                'format': 'seal',
                if (width >= 700) 'official': official,
              });
            }
            return _okJson(request.url.path == '/api/adapters' ? [] : {});
          }),
        ),
      );
      addTearDown(app.dispose);
      await app.initialize(autoProbe: false);
      await tester.pumpWidget(_wrapWithApp(
        app,
        const Scaffold(body: SettingsPage(initialSection: 'cloud')),
      ));
      await tester.pumpAndSettle();

      final logSite = find.text('跑团日志站 API 地址');
      await tester.ensureVisible(logSite);
      await tester.tap(logSite);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, custom);
      final restoreLabel = find.text('恢复官方默认日志站');
      final restoreButton = find.ancestor(of: restoreLabel, matching: find.byType(V2Button));
      expect(find.descendant(of: restoreButton, matching: find.byType(SvgPicture)), findsOneWidget);
      expect(find.descendant(of: restoreButton, matching: find.byIcon(LucideIcons.trash2)), findsNothing);

      await tester.tap(restoreLabel);
      await tester.pumpAndSettle();
      expect(saved, {'url': official, 'format': 'dicenext'});
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, official);
    });
  }

  testWidgets('Log site upload protocol options match WebUI and save core-valid formats', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1050, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const official = 'https://log-api.dice.zone/api/dice/log';
    var currentFormat = 'dicenext';
    final savedFormats = <String>[];
    final jar = PersistentCookieJar();
    final app = AppState(
      cookieJar: jar,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/system/logsite') {
            if (request.method == 'PUT') {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              currentFormat = body['format'] as String;
              savedFormats.add(currentFormat);
              return _okJson({
                'url': official,
                'format': currentFormat,
                'official': official,
              });
            }
            return _okJson({
              'url': official,
              'format': currentFormat,
              'official': official,
            });
          }
          return _okJson(request.url.path == '/api/adapters' ? [] : {});
        }),
      ),
    );
    addTearDown(app.dispose);
    await app.initialize(autoProbe: false);
    await tester.pumpWidget(_wrapWithApp(
      app,
      const Scaffold(body: SettingsPage(initialSection: 'cloud')),
    ));
    await tester.pumpAndSettle();

    final protocolRow = find.text('跑团日志上传协议');
    await tester.ensureVisible(protocolRow);
    await tester.tap(protocolRow);
    await tester.pumpAndSettle();

    expect(find.text('SealDice 兼容（zlib 压缩 JSON）'), findsOneWidget);
    expect(find.text('DiceNext 专属（默认，zstd 压缩，体积小，需配套 DiceNext 日志站/染色器）'), findsOneWidget);
    expect(find.text('SealDice V105（Parquet 列式，体积更小，需日志站支持）'), findsOneWidget);
    expect(find.text('旧版（多段 txt POST，自建旧端点用）'), findsOneWidget);
    expect(find.text('自定义兼容协议'), findsNothing);

    await tester.tap(find.text('SealDice V105（Parquet 列式，体积更小，需日志站支持）'));
    await tester.pumpAndSettle();
    expect(savedFormats, ['seal_v105']);

    await tester.tap(protocolRow);
    await tester.pumpAndSettle();
    await tester.tap(find.text('旧版（多段 txt POST，自建旧端点用）'));
    await tester.pumpAndSettle();
    expect(savedFormats, ['seal_v105', 'legacy']);
  });

  test('setExternalWebui uses hot endpoint and falls back on 404 without reporting missing route', () async {
    final jar = PersistentCookieJar();
    final missingCalls = <String>[];
    final requests = <String>[];

    final hotApi = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        requests.add('${request.method} ${request.url.path} ${request.body}');
        if (request.url.path == '/api/system/external-webui' && request.method == 'PUT') {
          return _okJson({
            'host': '0.0.0.0',
            'port': 18088,
            'allow_external': false,
            'loopback_only': false,
            'has_password': true,
            'restart_required': false,
          });
        }
        return http.Response('not found', 404);
      }),
    )..onEndpointMissing = missingCalls.add;

    final hotResult = await hotApi.setExternalWebui(false, port: 18088);
    expect(hotResult.allowExternal, isFalse);
    expect(hotResult.host, '0.0.0.0');
    expect(hotResult.restartRequired, isFalse);
    expect(missingCalls, isEmpty);
    expect(requests, ['PUT /api/system/external-webui {"allow_external":false}']);

    requests.clear();
    final legacyApi = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        requests.add('${request.method} ${request.url.path} ${request.body}');
        if (request.url.path == '/api/system/external-webui') {
          return http.Response('404 Not Found', 404, headers: {'content-type': 'text/html'});
        }
        if (request.url.path == '/api/system/server-config' && request.method == 'PUT') {
          return _okJson({
            'host': '127.0.0.1',
            'port': 18088,
            'restart_required': true,
          });
        }
        return http.Response('not found', 404);
      }),
    )..onEndpointMissing = missingCalls.add;

    final legacyResult = await legacyApi.setExternalWebui(false, port: 18088);
    expect(legacyResult.allowExternal, isFalse);
    expect(legacyResult.host, '127.0.0.1');
    expect(legacyResult.restartRequired, isTrue);
    expect(missingCalls, isEmpty);
    expect(requests, [
      'PUT /api/system/external-webui {"allow_external":false}',
      'PUT /api/system/server-config {"host":"127.0.0.1","port":18088}',
    ]);
  });

  test('getJsonIfPresent yields null for a route an older core lacks and reports it', () async {
    final missingCalls = <String>[];
    CoreApiClient clientFor(bool supported) => CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: PersistentCookieJar(),
          httpClient: MockClient((request) async {
            if (supported && request.url.path == '/api/system/sn-auto') {
              return _okJson({'enabled': true});
            }
            return http.Response('404 Not Found', 404, headers: {'content-type': 'text/html'});
          }),
        )..onEndpointMissing = missingCalls.add;

    expect(await clientFor(true).getJsonIfPresent('/api/system/sn-auto'), {'enabled': true});
    expect(missingCalls, isEmpty);

    expect(await clientFor(false).getJsonIfPresent('/api/system/sn-auto'), isNull);
    expect(missingCalls, ['/api/system/sn-auto']);
  });

  test(
    'core switches verify the target before changing the active profile',
    () async {
      const badUrl = 'http://offline.test:18088';
      const newUrl = 'http://other-core.test:18088';
      final offlineStatus = Completer<http.Response>();
      final jar = PersistentCookieJar();
      final statusRequests = <String>[];
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: MockClient((request) async {
          if (request.url.path != '/api/auth/status') {
            return http.Response('{}', 404);
          }
          statusRequests.add(request.url.host);
          if (request.url.host == 'offline.test') return offlineStatus.future;
          if (request.url.host == 'other-core.test') {
            expect(request.headers['cookie'], 'target_session=saved');
            expect(request.followRedirects, isFalse);
          }
          return _okJson({
            'required': false,
            'authed': true,
            'passwordless': true,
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
      await state.initialize(discoverLocalCore: false);
      final original = state.activeConnection!;
      final offline = await state.addConnection(name: '无法使用的核心', url: badUrl);
      final prefs = await SharedPreferences.getInstance();
      final before = prefs.getString('dicenext_core_connections');

      final pending = state.selectConnection(offline.id);
      final rejected = expectLater(
        pending,
        throwsA(isA<CoreUnreachableException>()),
      );
      expect(state.changingCoreConnection, isTrue);
      expect(state.authPhase, AuthGatePhase.authenticated);
      expect(state.activeConnectionId, original.id);
      expect(api.baseUrl, original.url);
      expect(prefs.getString('dicenext_active_core_id'), original.id);
      offlineStatus.complete(_okJson({}));
      await rejected;
      expect(state.changingCoreConnection, isFalse);
      expect(state.authPhase, AuthGatePhase.authenticated);
      expect(prefs.getString('dicenext_core_connections'), before);
      expect(prefs.getString('dicenext_active_core_id'), original.id);

      await expectLater(
        state.updateConnection(original.id, name: '改坏的地址', url: badUrl),
        throwsA(isA<CoreUnreachableException>()),
      );
      expect(state.activeConnection!.url, original.url);
      expect(prefs.getString('dicenext_core_connections'), before);

      await jar.saveFromResponse(
        Uri.parse(newUrl),
        'target_session=saved; Path=/',
      );
      await state.setCoreUrl(newUrl);
      expect(state.authPhase, AuthGatePhase.authenticated);
      expect(api.baseUrl, newUrl);
      expect(prefs.getString('dicenext_core_url'), newUrl);
      expect(
        state.connections.map((c) => c.url),
        containsAll([original.url, badUrl, newUrl]),
      );
      expect(
        statusRequests.where((host) => host == 'other-core.test'),
        hasLength(1),
      );

      await state.selectConnection(original.id);
      expect(state.activeConnectionId, original.id);
      expect(api.baseUrl, original.url);
    },
  );

  testWidgets(
    'unreachable core shows saved addresses and keeps invalid edits open',
    (tester) async {
      const badUrl = 'http://offline.test:18088';
      const otherBadUrl = 'http://also-offline.test:18088';
      const healthyUrl = 'http://working.test:18088';
      const switchError = '无法连接目标核心，已保留当前连接。';
      SharedPreferences.setMockInitialValues({
        'dicenext_language_code': 'zh-Hans',
        'dicenext_active_core_id': 'offline',
        'dicenext_core_connections': jsonEncode([
          {'id': 'offline', 'name': '原核心', 'url': badUrl},
          {'id': 'healthy', 'name': '正常核心', 'url': healthyUrl},
        ]),
      });
      final jar = PersistentCookieJar();
      final app = AppState(
        cookieJar: jar,
        api: CoreApiClient(
          baseUrl: badUrl,
          cookieJar: jar,
          httpClient: MockClient((request) async {
            if (request.url.path != '/api/auth/status') {
              return http.Response('{}', 404);
            }
            if (request.url.host == 'also-offline.test') {
              return http.Response(
                '<html><title>Access verification</title><body>private</body></html>',
                200,
                headers: {'content-type': 'text/html'},
              );
            }
            if (request.url.host != 'working.test') {
              return http.Response('{"message":"maintenance"}', 503);
            }
            return _okJson({
              'required': false,
              'authed': true,
              'passwordless': true,
            });
          }),
        ),
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
      );
      addTearDown(app.dispose);
      await app.initialize(discoverLocalCore: false);
      await tester.pumpWidget(
        _wrapWithApp(app, const AuthGate(child: Scaffold(body: Text('核心已连接')))),
      );
      await tester.pumpAndSettle();

      expect(find.text('无法连接到核心'), findsOneWidget);
      expect(find.textContaining('[HTTP 503] maintenance'), findsOneWidget);
      expect(find.text('正常核心'), findsOneWidget);
      await tester.tap(find.text('切换核心地址'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), otherBadUrl);
      await tester.tap(find.text('连接核心'));
      await tester.pumpAndSettle();
      expect(find.textContaining(switchError), findsOneWidget);
      expect(find.textContaining('[HTTP 200] Access verification'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      expect(find.text(otherBadUrl), findsOneWidget);
      expect(app.coreUrl, badUrl);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('正常核心'));
      await tester.pumpAndSettle();
      expect(find.text('核心已连接'), findsOneWidget);
      expect(app.coreUrl, healthyUrl);
      expect(app.activeConnectionId, 'healthy');
    },
  );

  testWidgets('Game logs show metadata and support cross-group export, upload, and ending',
      (tester) async {
    tester.view.physicalSize = const Size(1050, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const uploadUrl = 'https://example.com/logs/table-a';
    final copiedLinks = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copiedLinks.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final requests = <http.Request>[];
    var active = true;
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.method == 'PUT' && request.url.path == '/api/game-sessions/TABLE-A') {
          active = false;
          return _okJson({'endedLogs': 1});
        }
        if (request.url.path.endsWith('/export') &&
            (jsonDecode(request.body) as Map)['format'] == 'csv') {
          return http.Response(
            jsonEncode({'code': 1, 'message': 'Export unavailable'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return switch ((request.method, request.url.path)) {
          ('GET', '/api/logs') => _okJson({
              'items': [
                {
                  'id': 42,
                  'name': '遗迹调查',
                  'groupId': '987654',
                  'groupName': '调查员群',
                  'gmId': '10086',
                  'count': 17,
                  'storageBytes': 1536,
                  'imageBytes': 512,
                  'status': 1,
                  'createdAt': '2026-11-03 19:00:00',
                  'lastAt': '2026-11-03 20:30:00',
                  'gameCode': 'TABLE-A',
                  'gameName': '雾港',
                },
              ],
              'total': 25,
              'page': 1,
              'size': 20,
            }),
          ('GET', '/api/game-sessions') => _okJson({
              'items': [
                {
                  'code': 'TABLE-A',
                  'name': '雾港',
                  'groups': ['987654'],
                  'groupNames': {'987654': '调查员群'},
                  'gms': ['10086'],
                  'players': ['10087'],
                  'logCount': 2,
                  'activeLogs': active ? 1 : 0,
                  'pausedLogs': 1,
                  'endedLogs': active ? 0 : 1,
                  'active': active,
                },
              ],
              'total': 1,
              'page': 1,
              'size': 20,
            }),
          ('GET', '/api/game-sessions/TABLE-A/items') => _okJson({
              'name': '雾港',
              'groupName': '调查员群',
              'active': false,
              'total': 1,
              'items': [
                {
                  'id': 1,
                  'nickname': '希亚',
                  'IMUserId': '10086',
                  'time': 1793700000,
                  'message': '跨群日志正文',
                  'isDice': false,
                },
              ],
            }),
          ('POST', '/api/game-sessions/TABLE-A/export') => http.Response(
              '跨群日志正文',
              200,
              headers: {'content-type': 'text/plain; charset=utf-8'},
            ),
          ('POST', '/api/game-sessions/TABLE-A/upload') =>
            _okJson({'url': uploadUrl}),
          ('GET', '/api/system/timezone') => _okJson({
              'offset_minutes': 540,
              'effective_offset_minutes': 540,
            }),
          _ => http.Response('{}', 404),
        };
      }),
    );
    final state = AppState(
      cookieJar: jar, api: api, ws: CoreWsClient(cookieJar: jar), enableWs: false,
    );
    addTearDown(state.dispose);
    addTearDown(() => CoreTime.offsetMinutes = null);
    await state.initialize(autoProbe: false);
    await state.refreshCoreMeta();
    await tester.pumpWidget(_wrapWithApp(state, const Scaffold(body: GameLogsPage())));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-category-logs')), findsOneWidget);
    expect(find.text('25'), findsWidgets);
    expect(find.text('调查员群 · 987654'), findsOneWidget);
    expect(find.text('已暂停'), findsOneWidget);
    expect(find.text('1.5 KB · 其中图片 512 B'), findsOneWidget);
    // Stored in UTC, shown in the time zone set in the core.
    expect(find.text('2026-11-04 05:30:00'), findsOneWidget);
    final logsRequest = requests.firstWhere((request) => request.url.path == '/api/logs');
    expect(logsRequest.url.queryParameters, containsPair('size', '20'));
    expect(logsRequest.url.queryParameters, containsPair('sort', 'lastAt'));
    await tester.enterText(find.byType(TextField).first, ' 雾港 ');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    for (final path in ['/api/logs', '/api/game-sessions']) {
      final filtered = requests.lastWhere((request) => request.url.path == path);
      expect(filtered.url.queryParameters, containsPair('q', '雾港'));
      expect(filtered.url.queryParameters, containsPair('page', '1'));
    }

    await tester.tap(find.text('下载'));
    await tester.pumpAndSettle();
    expect(find.text('TXT'), findsOneWidget);
    expect(find.text('CSV (Excel)'), findsOneWidget);
    expect(find.text('HTML'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(390, 820);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-category-sessions')));
    await tester.pumpAndSettle();
    expect(find.text('团号 TABLE-A'), findsOneWidget);
    expect(find.text('调查员群 (987654)'), findsOneWidget);
    expect(find.text('10087'), findsOneWidget);
    expect(find.text('共 2 条 · 进行中 1 条 · 暂停 1 条 · 已结束 0 条'), findsOneWidget);

    await tester.ensureVisible(find.text('预览'));
    await tester.tap(find.text('预览'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('跨群日志正文', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).last);
    await tester.pumpAndSettle();

    final more = find.byKey(const ValueKey('log-more-TABLE-A'));
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('上传').hitTestable());
    await tester.pumpAndSettle();
    final uploadDialog = find.byType(AlertDialog);
    expect(find.text('已上传到日志站'), findsOneWidget);
    expect(find.text('已复制到剪贴板'), findsOneWidget);
    final linkField = find.descendant(
      of: uploadDialog,
      matching: find.byType(TextField),
    );
    final field = tester.widget<TextField>(linkField);
    expect(field.readOnly, isTrue);
    expect(field.controller!.text, uploadUrl);
    expect(copiedLinks, [uploadUrl]);

    final copyButton = find.descendant(of: linkField, matching: find.text('复制'));
    final copiedButton = find.descendant(
      of: linkField,
      matching: find.text('已复制'),
    );
    expect(copyButton, findsOneWidget);
    expect(copiedButton, findsNothing);
    await tester.tap(copyButton);
    await tester.pumpAndSettle();
    expect(copiedLinks, [uploadUrl, uploadUrl]);
    expect(copiedButton, findsOneWidget);
    expect(
      find.descendant(of: linkField, matching: find.byIcon(LucideIcons.check)),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 2));
    expect(copyButton, findsOneWidget);
    expect(copiedButton, findsNothing);

    await tester.tap(copyButton);
    await tester.pumpAndSettle();
    expect(copiedLinks, [uploadUrl, uploadUrl, uploadUrl]);
    expect(copiedButton, findsOneWidget);
    await tester.tap(
      find.descendant(of: uploadDialog, matching: find.text('关闭')),
    );
    await tester.pumpAndSettle();
    expect(uploadDialog, findsNothing);

    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('下载 CSV (Excel)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Export unavailable'), findsOneWidget);
    final export = requests.singleWhere((request) => request.url.path.endsWith('/export'));
    expect(export.method, 'POST');
    expect(jsonDecode(export.body), {
      'format': 'csv', 'groupNames': {'987654': '调查员群'},
    });

    await tester.ensureVisible(find.text('标记结团'));
    await tester.tap(find.text('标记结团'));
    await tester.pumpAndSettle();
    expect(find.text('结束该跨群团务？'), findsOneWidget);
    expect(active, isTrue);
    await tester.tap(find.text('标记结团').last);
    await tester.pumpAndSettle();
    expect(find.text('已结团'), findsOneWidget);
    expect(active, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('AuthGate login unlocks Chat/Playground and sends .r3d6+2',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: false),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(
      _wrapWithApp(
        state,
        const AuthGate(child: Scaffold(body: ChatPage(initialRoomId: 'sim:group'))),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('登录'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Dice!Next2026');
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();

    expect(find.text('.r3d6+2'), findsOneWidget);
    await tester.tap(find.text('.r3d6+2'));
    await tester.pumpAndSettle();

    expect(find.textContaining('测试员 掷骰 .r3d6+2 = 5'), findsAtLeastNWidgets(1));
    state.dispose();
  });

  testWidgets(
    'Chat opens the newest room and retains the selected room, scroll and draft',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'chat.active.pinned.a1': ['group:onebot_v11:88001234'],
      });
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final jar = PersistentCookieJar();
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: _createFullP0MockClient(
          startAuthed: true,
          groupMessages: [
            for (var i = 1; i <= 40; i++)
              {'id': i, 'msgId': '$i', 'sender': '测试成员', 'content': '群消息 $i', 'time': 1764500000 + i},
          ],
          recentChats: [
            {
              'platform': 'onebot_v11',
              'kind': 'private',
              'id': '10099',
              'sender': '新私聊联系人',
              'time': 1764500100,
              'preview': '最新消息',
            },
            {
              'platform': 'onebot_v11',
              'kind': 'group',
              'id': '88001234',
              'time': 1764500000,
              'preview': '较早的群消息',
            },
          ],
        ),
      );
      final ws = CoreWsClient(cookieJar: jar);
      final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
      await state.initialize(autoProbe: true);

      await tester.pumpWidget(DiceNextApp(appState: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('聊天').first);
      await tester.pumpAndSettle();

      // A private chat can be recent even when it has no player profile.
      expect(find.text('新私聊联系人'), findsAtLeastNWidgets(2));
      expect(find.text('玩家信息'), findsOneWidget);
      expect(find.text('.r3d6+2'), findsNothing);
      expect(
        tester.getTopLeft(find.text('测试台')).dx,
        greaterThan(tester.getTopRight(find.text('私聊')).dx),
      );

      await tester.tap(find.text('CoC 跑团测试群').first);
      await tester.pumpAndSettle();
      final composer = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText == '输入消息发送到当前群聊 / 私聊…',
      );
      await tester.enterText(composer, '未发送的草稿');
      final timeline = find.descendant(
        of: find.byKey(const PageStorageKey('chat-messages:latest:group:onebot_v11:88001234')),
        matching: find.byType(Scrollable),
      ).first;
      ScrollPosition position() => tester.state<ScrollableState>(timeline).position;
      expect(position().maxScrollExtent, greaterThan(200));
      position().jumpTo(160);
      await tester.pumpAndSettle();
      await tester.tap(find.text('高级回复').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('自定义回复').first);
      await tester.pumpAndSettle();
      expect(find.byType(RepliesPage), findsOneWidget);
      await tester.tap(find.text('聊天').first);
      await tester.pumpAndSettle();

      expect(find.byTooltip('群插件'), findsOneWidget);
      expect(tester.widget<TextField>(composer).controller?.text, '未发送的草稿');
      expect(position().pixels, closeTo(160, 1));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      state.dispose();
    },
  );

  testWidgets(
    'Active chats separate OpenOPQ and OneBot accounts on the same platform',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final baseClient = _createFullP0MockClient(startAuthed: true);
      const firstPortrait = 'https://q1.qlogo.cn/g?b=qq&nk=50001&s=100';
      const secondPortrait = 'https://example.test/second-bot.png';
      final requestedAccounts = <String?>[];
      final historyAccounts = <String?>[];
      final memberQueries = <Map<String, String>>[];
      var groupDetailRequests = 0;
      final jar = PersistentCookieJar();
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: MockClient((request) async {
          switch (request.url.path) {
            case '/api/adapters':
              return _okJson([
                {
                  'id': 'a1',
                  'name': '骰娘甲',
                  'type': 'openopq',
                  'status': 'connected',
                  'loginId': '50001',
                },
                {
                  'id': 'a2',
                  'name': '骰娘乙',
                  'type': 'onebot_v11',
                  'status': 'connected',
                  'avatarUrl': secondPortrait,
                },
              ]);
            case '/api/groups':
              return _okJson([
                {
                  'platform': 'onebot_v11',
                  'groupId': '88001234',
                  'name': '乙的群聊',
                  'lastCommandAt': 1764500300,
                  'accounts': [
                    {
                      'adapterId': 'a2',
                      'endpointId': '88001235',
                      'lastCommandAt': 1764500300,
                    },
                  ],
                },
              ]);
            case '/api/groups/onebot_v11/88001234':
              groupDetailRequests++;
              return http.Response('{}', 404);
            case '/api/groups/onebot_v11/88001234/members':
              memberQueries.add(request.url.queryParameters);
              return _okJson({'members': []});
            case '/api/players/onebot_v11/10099/messages':
              historyAccounts.add(
                request.url.queryParameters['adapterAccount'],
              );
              return _okJson([]);
            case '/api/chat/recent':
              final account = request.url.queryParameters['adapterAccount'];
              requestedAccounts.add(account);
              if (account == 'a2') return http.Response('{}', 404);
              return _okJson([
                {
                  'platform': 'discord',
                  'kind': 'private',
                  'id': '9',
                  'sender': '其他平台联系人',
                  'time': 1764500400,
                },
                {
                  'platform': 'onebot_v11',
                  'kind': 'group',
                  'id': '88001234',
                  'time': 1764500300,
                },
                {
                  'platform': 'onebot_v11',
                  'kind': 'private',
                  'id': '10099',
                  'sender': '甲的私聊联系人',
                  'adapterId': 'a1',
                  'time': 1764500100,
                },
              ]);
            default:
              final forwarded = http.Request(request.method, request.url)
                ..headers.addAll(request.headers)
                ..bodyBytes = request.bodyBytes;
              return http.Response.fromStream(await baseClient.send(forwarded));
          }
        }),
      );
      final ws = CoreWsClient(cookieJar: jar);
      final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
      await state.initialize(autoProbe: true);

      await tester.pumpWidget(DiceNextApp(appState: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('聊天').first);
      await tester.pumpAndSettle();

      expect(find.text('甲的私聊联系人'), findsAtLeastNWidgets(2));
      expect(find.text('其他平台联系人'), findsNothing);
      expect(find.text('乙的群聊'), findsNothing);

      Finder roundPortrait(String url) => find.ancestor(
        of: find.image(NetworkImage(url)),
        matching: find.byType(ClipOval),
      );
      expect(roundPortrait(firstPortrait), findsOneWidget);
      expect(roundPortrait(secondPortrait), findsNothing);
      await tester.tap(find.text('骰娘甲'));
      await tester.pumpAndSettle();
      expect(roundPortrait(firstPortrait), findsNWidgets(2));
      expect(roundPortrait(secondPortrait), findsOneWidget);
      await tester.tap(find.text('骰娘乙'));
      await tester.pumpAndSettle();

      expect(roundPortrait(firstPortrait), findsNothing);
      expect(roundPortrait(secondPortrait), findsOneWidget);
      expect(find.text('乙的群聊'), findsAtLeastNWidgets(2));
      expect(find.text('甲的私聊联系人'), findsNothing);
      expect(requestedAccounts, ['a1', 'a2']);
      expect(historyAccounts, isNotEmpty);
      expect(historyAccounts, everyElement('a1'));
      expect(groupDetailRequests, 0);
      expect(memberQueries, [
        {'adapterId': 'a2', 'endpointId': '88001235'},
      ]);

      await tester.tap(find.text('指令列表').first);
      await tester.pumpAndSettle();
      expect(find.byType(CommandsPage), findsOneWidget);
      await tester.tap(find.text('聊天').first);
      await tester.pumpAndSettle();
      expect(roundPortrait(secondPortrait), findsOneWidget);
      expect(find.text('乙的群聊'), findsAtLeastNWidgets(2));
      expect(find.text('甲的私聊联系人'), findsNothing);
      expect(requestedAccounts.last, 'a2');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      state.dispose();
    },
  );

  testWidgets('File controls share a row below search in portrait', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(
      _wrapWithApp(state, const Scaffold(body: FilesPage())),
    );
    await tester.pumpAndSettle();

    expect(find.byType(StudioSegmentedControl<String>), findsNothing);
    final official = find.text('官方机器人图床');
    expect(official, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-category-images')));
    await tester.pumpAndSettle();
    final search = find.byType(StudioSearchField);
    final sort = tester.getRect(find.byType(V2Select<String>));
    final sortDirection = tester.getRect(find.byIcon(LucideIcons.arrowUpNarrowWide));
    final gridToggle = tester.getRect(find.byIcon(LucideIcons.layoutGrid));
    // Below search, one row: sort field, order, view, upload, more.
    final upload = find.ancestor(
      of: find.byTooltip('上传文件'),
      matching: find.byType(V2Button),
    );
    expect(tester.widget<V2Button>(upload).variant, V2ButtonVariant.primary);
    expect(tester.widget<V2Button>(upload).label, isNull);
    final uploadRect = tester.getRect(upload);
    final more = tester.getRect(find.ancestor(
      of: find.byTooltip('更多文件工具'),
      matching: find.byType(V2Button),
    ));
    final searchBottom = tester.getBottomLeft(search).dy;
    expect(sort.top, greaterThan(searchBottom));
    for (final r in [sortDirection, gridToggle, uploadRect, more]) {
      expect(r.center.dy, sort.center.dy);
    }
    expect(sortDirection.left, greaterThan(sort.right));
    expect(gridToggle.left, greaterThan(sortDirection.right));
    expect(uploadRect.left, greaterThan(gridToggle.right));
    expect(more.left, greaterThan(uploadRect.right));
    // "New folder" lives in the more menu.
    expect(find.byIcon(LucideIcons.folderPlus), findsNothing);
    await tester.tap(find.byTooltip('更多文件工具'));
    await tester.pumpAndSettle();
    expect(find.text('新建文件夹'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();
    await tester.tap(official);
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(official, findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('QQ Official sends to the selected bot binding when the group roster is stale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const publicGroup = '1000000000001';
    const fallbackGroup = '1000000000002';
    const platform = 'qq_official';
    final sent = <(String, Map<String, dynamic>)>[];
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        switch (request.url.path) {
          case '/api/adapters':
            return _okJson([
              {'id': 'bot-a', 'appId': '1001', 'type': platform, 'status': 'connected'},
              {'id': 'bot-b', 'appId': '1002', 'type': platform, 'status': 'connected'},
            ]);
          case '/api/groups':
            return _okJson([
              for (final (id, name) in [(publicGroup, '绑定测试群'), (fallbackGroup, '旧版核心群')])
                {
                  'platform': platform,
                  'groupId': id,
                  'name': name,
                  'accounts': [
                    {'adapterId': 'bot-a', 'platform': platform, 'endpointId': id, 'lastCommandAt': 1764500100},
                  ],
                  if (id == publicGroup)
                    'bindings': [
                      {'adapterType': platform, 'adapterAccount': '1002', 'endpointId': 'OPENID_B'},
                      {'adapterType': platform, 'adapterAccount': '1001', 'endpointId': 'OPENID_A'},
                    ],
                },
            ]);
          case '/api/groups/$platform/$publicGroup/messages':
          case '/api/groups/$platform/$fallbackGroup/messages':
            if (request.method == 'POST') {
              sent.add((request.url.pathSegments[3], jsonDecode(request.body) as Map<String, dynamic>));
              return _okJson(null);
            }
            return _okJson([]);
          default:
            return _okJson([]);
        }
      }),
    );
    final state = AppState(
      cookieJar: jar, api: api, ws: CoreWsClient(cookieJar: jar), enableWs: false,
    );
    await state.initialize(autoProbe: false);
    addTearDown(state.dispose);
    await tester.pumpWidget(_wrapWithApp(
      state,
      const Scaffold(body: ChatPage(initialRoomId: 'group:$platform:$publicGroup')),
    ));
    await tester.pumpAndSettle();

    final composer = find.byWidgetPredicate((widget) =>
        widget is TextField &&
        widget.decoration?.hintText == '输入消息发送到当前群聊 / 私聊…');
    Future<void> send(String text) async {
      await tester.enterText(composer, text);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
    }

    await send('官方测试');
    await tester.tap(find.text('旧版核心群').first);
    await tester.pumpAndSettle();
    await send('兼容测试');

    expect(sent.map((request) => request.$1), [publicGroup, fallbackGroup]);
    expect(sent.map((request) => request.$2['adapterAccount']), ['bot-a', 'bot-a']);
    expect(sent.map((request) => request.$2['endpointId']), ['OPENID_A', '']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Message quoting and forwarding use the selected adapter', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final sent = <Map<String, dynamic>>[];
    final destinations = <String>[];
    final requested = <String>[];
    var originalAvailable = true;
    final failureResponse = Completer<void>();
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        requested.add('${request.method} ${request.url.path}');
        switch (request.url.path) {
          case '/api/adapters':
            return _okJson([
              {
                'id': 'a1',
                'name': '测试 Bot',
                'type': 'onebot_v11',
                'status': 'connected',
              },
            ]);
          case '/api/groups':
            return _okJson([
              {'platform': 'onebot_v11', 'groupId': '88001234', 'name': '测试群'},
              {
                'platform': 'onebot_v11',
                'groupId': '88005678',
                'name': '转发目标群',
              },
            ]);
          case '/api/players':
          case '/api/chat/recent':
            return _okJson([]);
          case '/api/platform-caps':
            return _okJson({
              'onebot_v11': {'message_reply': true},
            });
          case '/api/groups/onebot_v11/88001234/messages':
          case '/api/groups/onebot_v11/88005678/messages':
            if (request.method == 'POST') {
              if (!originalAvailable) {
                await failureResponse.future;
                return http.Response(
                  jsonEncode({'code': 1, 'message': '原消息已失效', 'data': null}),
                  200,
                  headers: {'content-type': 'application/json'},
                );
              }
              destinations.add(request.url.pathSegments[3]);
              sent.add(jsonDecode(request.body) as Map<String, dynamic>);
              return _okJson(null);
            }
            return _okJson([
              {
                'id': 1,
                'msgId': '4567',
                'sender': '测试员',
                'content': '原消息',
                'time': 1764500100,
              },
              for (final (index, reply) in sent.indexed)
                if (reply['replyTo'] == '4567')
                {
                  'id': index + 2,
                  'self': true,
                  'content': '[CQ:reply,id=4567]${reply['text']}',
                  'time': 1764500101,
                },
            ]);
          default:
            return http.Response('{}', 404);
        }
      }),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    await state.initialize(autoProbe: false);
    await tester.pumpWidget(
      _wrapWithApp(
        state,
        const Scaffold(
          body: ChatPage(initialRoomId: 'group:onebot_v11:88001234'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    final bubble = _chatMessageText(find.text('原消息'));
    expect(bubble, findsOneWidget, reason: requested.join(', '));
    await tester.tapAt(
      tester.getCenter(bubble),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('引用'));
    await tester.pumpAndSettle();

    final composerQuote = find.byTooltip('跳转到原消息');
    expect(composerQuote, findsOneWidget);
    expect(
      find.descendant(of: composerQuote, matching: find.text('测试员')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: composerQuote, matching: find.text('原消息')),
      findsOneWidget,
    );

    final composer = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.hintText == '输入消息发送到当前群聊 / 私聊…',
    );
    expect(tester.widget<TextField>(composer).controller?.text, isEmpty);
    await tester.enterText(composer, '原生回复');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(sent.single, containsPair('text', '原生回复'));
    expect(sent.single, containsPair('replyTo', '4567'));
    expect(sent.single, containsPair('adapterAccount', 'a1'));
    final sentQuote = find.byTooltip('跳转到原消息');
    expect(
      find.descendant(of: sentQuote, matching: find.text('测试员')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sentQuote, matching: find.text('原消息')),
      findsOneWidget,
    );
    expect(_chatMessageText(find.text('原生回复')), findsOneWidget);

    await tester.tapAt(
      tester.getCenter(bubble),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('转发'));
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    final dialogFields = find.descendant(
      of: dialog,
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogFields.first, '88005678');
    await tester.pumpAndSettle();
    final targetGroup = find.descendant(
      of: dialog,
      matching: find.text('转发目标群'),
    );
    await tester.tap(targetGroup);
    await tester.enterText(dialogFields.first, '');
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: dialog, matching: find.text('测试群')));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 个会话'), findsOneWidget);
    await tester.enterText(dialogFields.last, '转发留言');
    await tester.tap(find.descendant(of: dialog, matching: find.text('转发')));
    await tester.pumpAndSettle();

    expect(destinations, ['88001234', '88005678', '88001234']);
    for (final message in sent.skip(1)) {
      expect(message, containsPair('text', '测试员\n原消息\n转发留言'));
      expect(message, containsPair('adapterAccount', 'a1'));
      expect(message.containsKey('replyTo'), isFalse);
    }

    originalAvailable = false;
    await tester.tapAt(
      tester.getCenter(bubble),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('引用'));
    await tester.pumpAndSettle();
    await tester.enterText(composer, '回复草稿');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    final sending = find.byKey(const ValueKey('chat-message-sending'));
    expect(sending, findsOneWidget);
    expect(tester.getCenter(sending).dx, lessThan(tester.getTopLeft(find.text('回复草稿')).dx));
    failureResponse.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(composer).controller?.text, isEmpty);
    final retry = find.byKey(const ValueKey('chat-message-retry'));
    expect(retry, findsOneWidget);
    expect(find.text('回复草稿'), findsOneWidget);
    expect(sending, findsNothing);

    originalAvailable = true;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(retry, findsNothing);
    expect(sent.last, containsPair('text', '回复草稿'));
    expect(sent.last, containsPair('replyTo', '4567'));
    expect(_chatMessageText(find.text('回复草稿')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    state.dispose();
  });

  testWidgets('A slow platform confirmation shows confirming, then one bubble or the reason', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final history = <Map<String, dynamic>>[];
    final outcomes = <String, List<String>>{
      'ref-ok': ['pending', 'sent'],
      'ref-lost': ['unconfirmed'],
    };
    var nextRef = 'ref-ok';
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/adapters') {
          return _okJson([
            {'id': 'a1', 'name': '测试 Bot', 'type': 'onebot_v11', 'status': 'connected'},
          ]);
        }
        if (path == '/api/groups') {
          return _okJson([
            {'platform': 'onebot_v11', 'groupId': '88001234', 'name': '测试群'},
          ]);
        }
        if (path == '/api/players' || path == '/api/chat/recent') return _okJson([]);
        if (path == '/api/platform-caps') return _okJson({});
        if (path == '/api/groups/onebot_v11/88001234/messages') {
          if (request.method == 'POST') return _okJson({'pending': true, 'ref': nextRef});
          return _okJson(history);
        }
        if (path.startsWith('/api/chat/outgoing/')) {
          final ref = request.url.pathSegments.last;
          final queue = outcomes[ref]!;
          final state = queue.length > 1 ? queue.removeAt(0) : queue.first;
          if (state == 'sent') {
            // The core records the confirmed message (with its platform ID)
            // just as it reports the outcome.
            if (history.isEmpty) {
              history.add({'id': 1, 'msgId': '9001', 'self': true, 'content': '希亞的慢訊息', 'time': 1764500101});
            }
            return _okJson({'state': 'sent', 'msgId': '9001', 'error': ''});
          }
          return _okJson({
            'state': state,
            'msgId': '',
            'error': state == 'unconfirmed' ? '平台两分钟内没有确认这条消息，无法确定是否已送达' : '',
          });
        }
        return http.Response('{}', 404);
      }),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    await state.initialize(autoProbe: false);
    await tester.pumpWidget(
      _wrapWithApp(
        state,
        const Scaffold(body: ChatPage(initialRoomId: 'group:onebot_v11:88001234')),
      ),
    );
    await tester.pumpAndSettle();

    final composer = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.hintText == '输入消息发送到当前群聊 / 私聊…',
    );
    await tester.enterText(composer, '希亞的慢訊息');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('chat-message-confirming')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-message-retry')), findsNothing);

    await tester.pump(const Duration(seconds: 3)); // still pending
    await tester.pump();
    expect(find.byKey(const ValueKey('chat-message-confirming')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3)); // sent
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-message-confirming')), findsNothing);
    expect(_chatMessageText(find.text('希亞的慢訊息')), findsOneWidget);

    nextRef = 'ref-lost';
    await tester.enterText(composer, '沒有回音的訊息');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    final retry = find.byKey(const ValueKey('chat-message-retry'));
    expect(retry, findsOneWidget);
    final tip = tester.widget<Tooltip>(find.ancestor(of: retry, matching: find.byType(Tooltip)).first);
    expect(tip.message, contains('无法确定是否已送达'));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    state.dispose();
  });

  testWidgets('Group remarks update the room header and conversation list', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var remark = '团名备注';
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAJAAAADICAIAAACI+f91AAABQUlEQVR42u3RQQ0AAAgDMb7I'
      'xhu+wAJfkl6mYI3sskcLFwAzYAYMmAEzYMAMmAEDZsAMGDADZsCAGTADBsyAGTBgBsyAATNg'
      'BgyYF4AZMAMGzIAZMGAGzIABM2AGDJgBM2DADJgBA2bADBgwA2bAgBkwAwbMgBkwAwbMgBkw'
      'YAbMgAEzYAYMmAEzYMAMmAEDZsAMGDADZsCAGTADBsyAGTADBsyAGTBgBsyAATNgBgyYAbMj'
      '2OhVwIAJmIABEzABAyZgAgZMwAQMmIAJGDABEzBgAiZgwARMwIAJmIABEzABEzBgAiZgwARM'
      'wIAJmIABEzABAyZgAgZMwAQMmIAJGDABEzBgAiZgAgZMwAQMmIAJGDABEzBgAiZgwARMwIAJ'
      'mIABEzABAyZgAgZMwARMwIAJmIABEzABAyZgAgZMwHRsAdANiOCRzVpDAAAAAElFTkSuQmCC',
    );
    final clipboard = const MethodChannel('xue_hua_navite_clipboard');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(clipboard, (call) async =>
      call.method == 'readItems' ? [{'imageBytes': png}] : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(clipboard, null));
    var pickerCalls = 0;
    final previousSelector = FileSelectorPlatform.instance;
    XFile chooseImage(List<XTypeGroup>? types) {
      expect(types!.single.extensions, containsAll(['png', 'jpg', 'gif', 'webp']));
      expect(types.single.allowsAny, isFalse);
      pickerCalls++;
      return XFile.fromData(png, name: 'image.png', length: png.length);
    }
    FileSelectorPlatform.instance = _TestFileSelector(chooseImage);
    addTearDown(() => FileSelectorPlatform.instance = previousSelector);
    final sent = <String>[];
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        final group = {
          'platform': 'onebot_v11', 'groupId': '1000', 'name': '原群名', 'remark': remark,
        };
        switch (request.url.path) {
          case '/api/adapters':
            return _okJson([{'id': 'a1', 'name': 'Bot', 'type': 'onebot_v11', 'status': 'connected'}]);
          case '/api/groups':
            return _okJson([group]);
          case '/api/players':
          case '/api/chat/recent':
          case '/api/groups/onebot_v11/1000/members':
            return _okJson([]);
          case '/api/groups/onebot_v11/1000':
            if (request.method == 'PUT') {
              remark = (jsonDecode(request.body) as Map)['remark'] as String;
            }
            return _okJson(group);
          case '/api/resources/images/upload':
            fail('OneBot image data must be sent in the message');
          case '/api/groups/onebot_v11/1000/messages':
            if (request.method == 'POST') {
              sent.add((jsonDecode(request.body) as Map)['text'] as String);
              return _okJson(null);
            }
            return _okJson([
              for (final (index, text) in sent.indexed)
                {'id': index + 1, 'content': text, 'self': true, 'time': 1796428800},
            ]);
          default:
            return http.Response('{}', 404);
        }
      }),
    );
    final state = AppState(
      cookieJar: jar, api: api, ws: CoreWsClient(cookieJar: jar), enableWs: false,
    );
    await state.initialize(autoProbe: false);
    await tester.pumpWidget(_wrapWithApp(state, const Scaffold(
      body: ChatPage(initialRoomId: 'group:onebot_v11:1000'),
    )));
    await tester.pumpAndSettle();
    expect(find.text('团名备注 (原群名)'), findsOneWidget);
    await tester.tap(find.text('群聊').first);
    await tester.pumpAndSettle();
    expect(find.text('团名备注'), findsOneWidget);

    final composer = find.byWidgetPredicate((widget) => widget is TextField &&
      widget.decoration?.hintText == '输入消息发送到当前群聊 / 私聊…');
    await tester.enterText(composer, '');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final inlineImages = find.descendant(of: composer, matching: find.byType(Image));
    final pictureButton = find.byIcon(LucideIcons.imagePlus).first;
    expect(inlineImages, findsOneWidget);
    expect(tester.getTopLeft(inlineImages).dy, greaterThanOrEqualTo(tester.getTopLeft(composer).dy));
    expect(tester.getTopLeft(inlineImages).dy, greaterThan(tester.getBottomLeft(pictureButton).dy));

    final editor = tester.widget<TextField>(composer).controller!;
    await tester.tap(pictureButton);
    await tester.pumpAndSettle();
    expect(pickerCalls, 1);
    expect(inlineImages, findsNWidgets(2));
    await tester.runAsync(() => precacheImage(
      tester.widget<Image>(inlineImages.first).image,
      tester.element(inlineImages.first),
    ));
    const caption = '混排文字';
    await tester.enterText(composer, '${editor.text}$caption');
    await tester.pumpAndSettle();
    final preview = tester.getRect(inlineImages.first);
    expect(preview.width / preview.height, closeTo(144 / 200, 0.01));
    expect(preview.top, greaterThanOrEqualTo(tester.getTopLeft(composer).dy));
    expect(preview.bottom, lessThanOrEqualTo(tester.getBottomLeft(composer).dy));
    final editable = tester.state<EditableTextState>(
      find.descendant(of: composer, matching: find.byType(EditableText)),
    ).renderEditable;
    final captionBounds = editable.getBoxesForSelection(TextSelection(
      baseOffset: editor.text.length - caption.length,
      extentOffset: editor.text.length,
    )).single.toRect();
    final captionPosition = editable.localToGlobal(captionBounds.bottomLeft);
    expect(captionPosition.dx, greaterThanOrEqualTo(tester.getRect(inlineImages.last).right));
    expect(captionPosition.dy, closeTo(preview.bottom, 8));

    await tester.runAsync(() => QqFace.catalog);
    await tester.tap(find.byIcon(LucideIcons.smile).first);
    await tester.pumpAndSettle();
    final picker = find.byType(ChatEmojiPicker);
    final faceTile = find.descendant(of: picker, matching: find.byType(QqFaceImage)).first;
    final face = tester.widget<QqFaceImage>(faceTile).face;
    await tester.tap(faceTile);
    await tester.pumpAndSettle();
    expect(find.descendant(of: composer, matching: find.byType(QqFaceImage)), findsOneWidget);
    expect(tester.widget<TextField>(composer).controller!.text, isNot(contains('[CQ:')));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    final imageCode = '[CQ:image,file=base64://${base64Encode(png)}]';
    expect(sent, ['$imageCode$imageCode$caption${face.code}']);
    expect(find.byWidgetPredicate((widget) => widget is Image &&
      widget.semanticLabel == '[图片]' && widget.image is MemoryImage), findsNWidgets(2));

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    final more = find.byKey(const ValueKey('chat-mobile-more'));
    final emoji = find.byKey(const ValueKey('chat-mobile-emoji'));
    final pages = find.byKey(const ValueKey('chat-mobile-tools-pages'));
    expect(more, findsOneWidget);
    expect(find.byIcon(LucideIcons.mic), findsNothing);
    await tester.tap(emoji);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(picker).dy, greaterThan(tester.getBottomLeft(composer).dy));
    await tester.tap(faceTile);
    await tester.pumpAndSettle();
    await tester.tap(faceTile);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    expect(find.descendant(of: composer, matching: find.byType(QqFaceImage)), findsNWidgets(2));
    expect(tester.testTextInput.isVisible, isFalse);
    editor.clear();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(find.text('照片'), findsOneWidget);
    expect(find.text('插入变量'), findsOneWidget);
    for (final label in ['语音通话', '视频通话', '位置', '群文件', '红包', '转账']) {
      expect(find.descendant(of: pages, matching: find.text(label)), findsNothing);
    }
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.drag(pages, const Offset(-330, 0));
    await tester.pumpAndSettle();
    expect(find.text('插入链接'), findsOneWidget);
    await tester.drag(pages, const Offset(330, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('照片'));
    await tester.pumpAndSettle();
    expect(inlineImages, findsNWidgets(2));
    expect(tester.testTextInput.isVisible, isFalse);
    final mobileDraft = tester.widget<TextField>(composer).controller!.text;
    final composerBottom = tester.getBottomLeft(more).dy;
    await tester.enterText(composer, '$mobileDraft手机图文');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(more).dy, closeTo(composerBottom - 300, 1));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(sent.last, '$imageCode$imageCode手机图文');

    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets(
    'Private chat retries history and refreshes when messages arrive',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var historyUnavailable = true;
      var hasIncoming = false;
      final jar = PersistentCookieJar();
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: MockClient((request) async {
          switch (request.url.path) {
            case '/api/adapters':
              return _okJson([
                {
                  'id': 'a1',
                  'type': 'onebot_v11',
                  'name': '测试 Bot',
                  'status': 'connected',
                },
              ]);
            case '/api/groups':
              return _okJson([]);
            case '/api/players':
              return _okJson([
                {
                  'userId': '10001',
                  'platform': 'onebot_v11',
                  'nickname': '测试联系人',
                },
              ]);
            case '/api/chat/recent':
              return _okJson([
                if (hasIncoming)
                  {
                    'platform': 'onebot_v11',
                    'kind': 'private',
                    'id': '10001',
                    'time': 1764500100,
                    'preview': '刚收到的私聊',
                  },
              ]);
            case '/api/players/onebot_v11/10001/messages':
              if (historyUnavailable) return http.Response('{}', 503);
              return _okJson({
                'messages': [
                  if (hasIncoming)
                    {
                      'id': 1,
                      'msgId': '10',
                      'transient': true,
                      'sender': '测试联系人',
                      'content': '刚收到的私聊',
                      'time': 1764500100,
                    },
                ],
                'quotes': {},
              });
            default:
              return http.Response('{}', 404);
          }
        }),
      );
      final state = AppState(
        cookieJar: jar,
        api: api,
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
      );
      await state.initialize(autoProbe: false);
      await tester.pumpWidget(
        _wrapWithApp(
          state,
          const Scaffold(
            body: ChatPage(initialRoomId: 'player:onebot_v11:10001'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('无法加载聊天记录。'), findsOneWidget);

      historyUnavailable = false;
      await tester.tap(find.byType(TextButton));
      await tester.pumpAndSettle();
      expect(find.text('无法加载聊天记录。'), findsNothing);

      hasIncoming = true;
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(
        _chatMessageText(find.text('刚收到的私聊')).hitTestable(),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      state.dispose();
    },
  );

  testWidgets('Reply previews jump to offscreen and archived chat messages', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const groupId = '88001234';
    const oldMessage = {
      'id': 42,
      'msgId': '-42',
      'sender': '早期成员',
      'content': '更早的原消息',
      'time': 1764500000,
    };
    final history = [
      for (var i = 100; i < 180; i++)
        {
          'id': i,
          'msgId': '$i',
          'sender': '测试成员',
          'content': '第 $i 则消息',
          'time': 1764500000 + i,
        },
      {
        'id': 180,
        'content': '[CQ:reply,id=106]回复可滚动消息',
        'self': true,
        'time': 1764500180,
      },
      {
        'id': 181,
        'content': '[CQ:reply,id=-42]回复历史消息',
        'sender': '测试成员',
        'time': 1764500181,
      },
    ];
    final loadedAnchors = <String>[];
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        switch (request.url.path) {
          case '/api/adapters':
            return _okJson([
              {
                'id': 'a1',
                'type': 'onebot_v11',
                'name': '测试 Bot',
                'status': 'connected',
              },
            ]);
          case '/api/groups':
            return _okJson([
              {'groupId': groupId, 'platform': 'onebot_v11', 'name': '测试群'},
            ]);
          case '/api/players':
          case '/api/chat/recent':
            return _okJson([]);
          case '/api/groups/onebot_v11/$groupId/messages':
            expect(request.url.queryParameters['adapterAccount'], 'a1');
            expect(request.url.queryParameters['includeQuotes'], '1');
            if (request.url.queryParameters['aroundMessageId']
                case final String id) {
              loadedAnchors.add(id);
              return _okJson({
                'messages': [oldMessage],
                'quotes': {},
              });
            }
            return _okJson({
              'messages': history,
              'quotes': {'-42': oldMessage},
            });
          default:
            return http.Response('{}', 404);
        }
      }),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    await state.initialize(autoProbe: false);
    await tester.pumpWidget(
      _wrapWithApp(
        state,
        const Scaffold(
          body: ChatPage(initialRoomId: 'group:onebot_v11:$groupId'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder message(String text) => _chatMessageText(find.text(text));
    final timeline = find
        .descendant(
          of: find.byKey(
            const PageStorageKey(
              'chat-messages:latest:group:onebot_v11:$groupId',
            ),
          ),
          matching: find.byType(Scrollable),
        )
        .first;
    expect(message('回复历史消息').hitTestable(), findsOneWidget);
    await tester.drag(timeline, const Offset(0, 260));
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      _chatMessageText(find.textContaining('则消息')).hitTestable(),
      findsWidgets,
    );
    await tester.pumpAndSettle();
    tester.state<ScrollableState>(timeline).position.jumpTo(0);
    await tester.pump();
    final quotePreviews = find.byTooltip('跳转到原消息');
    expect(
      find.descendant(of: quotePreviews, matching: find.text('早期成员')),
      findsOneWidget,
    );
    expect(message('第 106 则消息').hitTestable(), findsNothing);
    await tester.tap(
      find.descendant(of: quotePreviews, matching: find.text('第 106 则消息')),
    );
    await tester.pumpAndSettle();
    expect(message('第 106 则消息').hitTestable(), findsOneWidget);
    expect(loadedAnchors, isEmpty);

    final centeredTimeline = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      message('回复历史消息'),
      350,
      scrollable: centeredTimeline,
    );
    await tester.tap(
      find.descendant(of: quotePreviews, matching: find.text('更早的原消息')),
    );
    await tester.pumpAndSettle();
    expect(message('更早的原消息').hitTestable(), findsOneWidget);
    expect(loadedAnchors, ['-42']);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    state.dispose();
  });

  for (final width in [390.0, 1280.0]) {
    testWidgets('Component radii update live on overview, logs and chat at $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final jar = PersistentCookieJar();
      final state = AppState(
        cookieJar: jar,
        api: CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: _createFullP0MockClient(startAuthed: true),
        ),
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
      );
      addTearDown(state.dispose);
      await state.initialize(autoProbe: false);

      Future<void> checkPage(Widget page, void Function(double) check) async {
        await tester.pumpWidget(_wrapWithApp(state, Scaffold(body: page)));
        await tester.pumpAndSettle();
        for (final scale in [0.0, 0.5, 1.0, 2.0]) {
          await state.updatePersonalization(
            state.personalization.copyWith(radiusScale: scale),
          );
          await tester.pumpAndSettle();
          check(scale);
        }
      }

      final rounded = find.byWidgetPredicate((w) =>
          w is DecoratedBox && w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).borderRadius != null);
      List<BorderRadiusGeometry?> corners(Finder finder) => tester
          .widgetList<DecoratedBox>(finder)
          .map((w) => (w.decoration as BoxDecoration).borderRadius)
          .toList();

      await checkPage(const DashboardPage(), (scale) {
        final shortcut = find.byKey(const ValueKey('dashboard-action-/runtime-logs'));
        expect(corners(find.descendant(of: shortcut, matching: rounded)), [
          BorderRadius.circular(14 * scale),
          BorderRadius.circular(8 * scale),
        ]);
      });
      await checkPage(const RuntimeLogsPage(), (scale) {
        final search = find.byType(TextField);
        expect(corners(find.ancestor(of: search, matching: rounded)).first,
            BorderRadius.circular(10 * scale));
        final level = find.ancestor(of: find.text('INFO'), matching: rounded);
        expect(corners(level).take(2), [
          BorderRadius.circular(7.5 * scale),
          BorderRadius.circular(10 * scale),
        ]);
      });
      await checkPage(const ChatPage(), (scale) {
        final search = find.byKey(const ValueKey('chat-conversation-search-bar'));
        expect(corners(find.ancestor(of: search, matching: rounded)).first,
            BorderRadius.circular(6 * scale));
        final tabs = find.byKey(const ValueKey('chat-conversation-filters'));
        final radii = corners(find.descendant(of: tabs, matching: rounded));
        expect(radii.first, BorderRadius.circular(9 * scale));
        expect(radii.skip(1), isNotEmpty);
        expect(radii.skip(1), everyElement(BorderRadius.circular(7 * scale)));
      });
    });
  }

  test('Window radius defaults follow Windows generation and respect overrides', () {
    for (final (version, expected) in <(String?, double)>[
      (null, 1),
      ('"Windows 10 Pro" 10.0 (Build 19045)', 0),
      ('"Windows 11 Home" 10.0 (Build 22000)', 0.7),
      ('Windows Server 2022 Standard (Build 20348)', 0),
      ('Windows Server 2025 Datacenter (Build 26100)', 0.7),
      ('Windows Server 2019', 0),
      ('Windows Server 2025', 0.7),
      ('Windows 11', 0.7),
    ]) {
      expect(PersonalizationConfig.windowScaleFor(version), expected,
          reason: version);
    }
    expect(PersonalizationConfig.fromJson({}), const PersonalizationConfig());
    final saved = PersonalizationConfig.fromJson({
      'radiusScale': 0,
      'windowRadiusScale': 1,
    });
    expect(saved.radiusScale, 0);
    expect(saved.windowRadiusScale, 1);
  });

  // DESIGN_GUIDELINES.md §2: desktop and mobile sizes follow the platform's
  // density; a narrow desktop window keeps the desktop sizes.
  for (final (platform, width) in <(TargetPlatform, double)>[
    (TargetPlatform.android, 390),
    (TargetPlatform.windows, 1280),
    (TargetPlatform.windows, 600),
  ]) {
    final desktop = platform == TargetPlatform.windows;
    final label = '${platform.name} at $width';

    testWidgets('Shared controls follow the design sizes on $label',
        (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = Size(width, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final search = TextEditingController();
      addTearDown(search.dispose);
      const options = [V2SelectOption(value: 1, label: 'One')];
      final controls = <Widget>[
        const TextField(),
        TextField(
          decoration: InputDecoration(
            suffixIcon: IconButton(onPressed: () {}, icon: const Icon(Icons.visibility)),
          ),
        ),
        StudioSearchField(controller: search, hintText: 'Search'),
        const V2Select(value: 1, options: options, onChanged: null),
        StudioSegmentedControl(value: 1, options: options, onChanged: (_) {}),
        const V2Button(label: 'Small', size: V2ButtonSize.sm, onPressed: null),
        const V2Button(label: 'Default', onPressed: null),
        const TextButton(onPressed: null, child: Text('Action')),
      ];
      const iconButton =
          V2Button(icon: LucideIcons.plus, size: V2ButtonSize.icon, onPressed: null);
      final rows = <Widget>[
        StudioGroupedRow(title: 'Choose', value: 'Info', showChevron: true, onTap: () {}),
        StudioGroupedRow(title: 'Navigate', showChevron: true, onTap: () {}),
        StudioGroupedRow(title: 'Copy address', onTap: () {}),
        StudioGroupedRow(
          title: 'Toggle',
          trailing: V2Switch(value: true, onChanged: (_) {}),
        ),
        const StudioGroupedRow(title: 'Version', value: '1.0.0'),
      ];
      const summaryRow = StudioGroupedRow(title: 'Notify', subtitle: 'Summary');
      const editor = TextField(maxLines: 5);
      const invalid = TextField(decoration: InputDecoration(errorText: 'Required'));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: StudioGroupedStyleScope(
              groupedSheet: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...controls,
                  iconButton,
                  editor,
                  invalid,
                  StudioGroupedSection(children: [...rows, summaryRow]),
                ],
              ),
            ),
          ),
        ),
      ));
      final control = desktop ? 40.0 : 48.0;
      expect(studioControlHeight, control);
      for (final widget in controls) {
        expect(tester.getSize(find.byWidget(widget)).height, control,
            reason: widget.toString());
      }
      expect(tester.getSize(find.byWidget(iconButton)), Size(control, control));
      // No fixed height: multi-line editors grow, error text sits below.
      expect(tester.getSize(find.byWidget(editor)).height, greaterThan(control));
      expect(tester.getSize(find.byWidget(invalid)).height, greaterThan(control));

      final row = desktop ? 48.0 : 52.0;
      for (final widget in rows) {
        expect(tester.getSize(find.byWidget(widget)).height, row,
            reason: (widget as StudioGroupedRow).title);
      }
      expect(tester.getSize(find.byWidget(summaryRow)).height,
          greaterThanOrEqualTo(desktop ? 64.0 : 68.0));

      final track = find.descendant(
        of: find.byType(V2Switch),
        matching: find.byType(AnimatedContainer),
      );
      expect(tester.getSize(track),
          desktop ? const Size(36, 20) : const Size(40, 22));
      final thumb = find.descendant(of: track, matching: find.byType(Container)).last;
      expect(tester.getSize(thumb), desktop ? const Size(16, 16) : const Size(18, 18));
    });

    testWidgets('Add-connection form follows the design sizes on $label',
        (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = Size(width, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final jar = PersistentCookieJar();
      final state = AppState(
        cookieJar: jar,
        api: CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088',
          cookieJar: jar,
          httpClient: MockClient((_) async => _okJson([])),
        ),
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
      );
      addTearDown(state.dispose);
      await state.initialize(autoProbe: false);
      await tester.pumpWidget(
        _wrapWithApp(state, const Scaffold(body: AdaptersPage())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加连接').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AdapterChoice<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OneBot v11'));
      await tester.pumpAndSettle();
      final control = desktop ? 40.0 : 48.0;
      final row = desktop ? 48.0 : 52.0;
      // Inputs (including the token field's reveal button) and the form
      // buttons share the control height; the adapter and mode choices are
      // settings rows (§3 example).
      expect(tester.getSize(find.byType(SecretTextField).first).height, control);
      final fields = find.byType(TextField);
      final buttons = find.byWidgetPredicate((w) =>
          w is V2Button && w.label != null && w.label != '添加连接');
      final choices = find.byType(AdapterChoice<String>);
      expect(fields, findsWidgets);
      if (width >= 860) {
        // Wide: 放弃/保存 at the bottom of the side panel.
        expect(buttons, findsWidgets);
      } else {
        // Narrow: no form buttons; a text-less save icon in the bar.
        expect(buttons, findsNothing);
        final bar = find.byType(StudioSubPageBar).last;
        expect(find.descendant(of: bar, matching: find.byTooltip('保存')),
            findsOneWidget);
        expect(find.descendant(of: bar, matching: find.text('保存')),
            findsNothing);
      }
      expect(choices, findsNWidgets(2));
      for (final element in [...fields.evaluate(), ...buttons.evaluate()]) {
        expect(element.size!.height, control, reason: element.widget.toString());
      }
      for (final element in choices.evaluate()) {
        expect(element.size!.height, row, reason: element.widget.toString());
      }
    });
  }

  testWidgets('Fixed shapes ignore the component scale', (tester) async {
    for (final scale in [0.0, 0.7, 1.0]) {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(
          PersonalizationConfig(radiusScale: scale, windowRadiusScale: 1),
        ),
        home: Scaffold(
          body: Column(children: [
            V2Switch(value: false, onChanged: (_) {}),
            const V2Badge(label: '3'),
            const V2Button(label: 'Save', onPressed: null),
          ]),
        ),
      ));
      await tester.pumpAndSettle();
      BorderRadiusGeometry? radiusOf(Finder f) => (tester
              .widget<AnimatedContainer>(
                  find.descendant(of: f, matching: find.byType(AnimatedContainer)).first)
              .decoration as BoxDecoration)
          .borderRadius;
      final track = tester.getSize(find.descendant(
          of: find.byType(V2Switch), matching: find.byType(AnimatedContainer)));
      expect(radiusOf(find.byType(V2Switch)), BorderRadius.circular(track.height / 2),
          reason: 'switch track at $scale');
      final badge = tester.widget<Container>(find.descendant(
          of: find.byType(V2Badge), matching: find.byType(Container)).first);
      expect((badge.decoration as BoxDecoration).borderRadius,
          BorderRadius.circular(999), reason: 'badge at $scale');
      // Buttons do follow the component scale (base 8).
      expect(radiusOf(find.byType(V2Button)), BorderRadius.circular(8 * scale),
          reason: 'button at $scale');
    }
  });

  testWidgets('Dashboard shortcuts animate in sync with the app theme', (
    tester,
  ) async {
    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(baseUrl: 'http://127.0.0.1:18088', cookieJar: jar),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await state.initialize(autoProbe: false);
    const config = PersonalizationConfig(accentColorValue: 0xFF10B981);
    final theme = ValueNotifier(AppTheme.light());
    addTearDown(theme.dispose);
    await tester.pumpWidget(
      _wrapWithApp(
        state,
        ValueListenableBuilder(
          valueListenable: theme,
          builder: (_, data, child) => AnimatedTheme(
            duration: AppTheme.transitionDuration,
            curve: AppTheme.transitionCurve,
            data: data,
            child: child!,
          ),
          child: const Scaffold(body: DashboardActions()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    void checkFrame(AppTokens tokens) {
      final bg = Color.alphaBlend(
        tokens.primary.withValues(alpha: tokens.shortcutTint),
        tokens.card,
      );
      for (final path in [
        '/runtime-logs',
        '/statistics',
        '/adapters',
        '/logs',
      ]) {
        final item = find.byKey(ValueKey('dashboard-action-$path'));
        final icon = tester.widget<Icon>(
          find.descendant(of: item, matching: find.byType(Icon)).first,
        );
        expect(icon.color, tokens.primary);
        final card = tester.widget<Container>(
          find.descendant(of: item, matching: find.byType(Container)).first,
        );
        expect((card.decoration as BoxDecoration).color, bg);
      }
    }

    for (final data in [
      AppTheme.light(config),
      AppTheme.dark(config),
      AppTheme.light(),
    ]) {
      final before = theme.value.extension<AppTokens>()!;
      final after = data.extension<AppTokens>()!;
      theme.value = data;
      await tester.pump();
      await tester.pump(AppTheme.transitionDuration ~/ 2);
      final midpoint = AppTokens.of(tester.element(find.byType(DashboardActions)));
      expect(midpoint.primary, isNot(before.primary));
      expect(midpoint.primary, isNot(after.primary));
      checkFrame(midpoint);
      await tester.pump(AppTheme.transitionDuration ~/ 2);
      checkFrame(after);
    }
  });

  testWidgets('The platform list starts with the bots of each platform and Milky uses the QQ icon', (tester) async {
    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(baseUrl: 'http://127.0.0.1:18088', cookieJar: jar, httpClient: MockClient((_) async => _okJson([]))),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await state.initialize(autoProbe: false);
    await tester.pumpWidget(_wrapWithApp(state, const Scaffold(body: AdaptersPage())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加连接').first);
    await tester.pumpAndSettle();
    final options = tester.widget<AdapterChoice<String>>(find.byType(AdapterChoice<String>).first).options;
    expect([for (final option in options) option.value], ['qq_official', 'discord', 'kook', 'onebot_v11', 'milky', 'openopq']);
    // 新增时预先选中第一项；接收方式收在高级选项里。
    expect(tester.widget<AdapterChoice<String>>(find.byType(AdapterChoice<String>).first).value, 'qq_official');
    expect(find.text('事件接收方式'), findsNothing);
    await tester.tap(find.byType(AdapterChoice<String>).first);
    await tester.pumpAndSettle();
    final page = find.byType(StudioSettingsChoicePage<String>);
    final tops = [for (final option in options) tester.getTopLeft(find.descendant(of: page, matching: find.text(option.label))).dy];
    expect(tops, [...tops]..sort());
    final icons = [
      for (final picture in tester.widgetList<SvgPicture>(find.descendant(of: page, matching: find.byType(SvgPicture))))
        if (picture.bytesLoader case final SvgAssetLoader loader when loader.assetName.contains('platform-icons')) loader.assetName.split('/').last,
    ];
    expect(icons, ['qq-official.svg', 'discord.svg', 'kook.svg', 'onebot.svg', 'onebot.svg', 'onebot.svg']);
    await tester.tap(find.descendant(of: page, matching: find.text(options.first.label)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('高级选项').first);
    await tester.tap(find.text('高级选项').first);
    await tester.pumpAndSettle();
    expect(find.text('事件接收方式'), findsOneWidget);
  });

  testWidgets(
    'Adapter cards show round portraits and explicit connection types',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const officialPortrait = 'https://example.test/bot.png';
      const oneBotPortrait = 'https://q1.qlogo.cn/g?b=qq&nk=2854196310&s=100';
      final jar = PersistentCookieJar();
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: MockClient(
          (_) async => _okJson([
            for (final (index, type) in [
              'qq_official',
              'onebot_v11',
              'milky',
              'openopq',
            ].indexed)
              {
                'id': '$index',
                'name': '适配器 $index',
                'type': type,
                'loginName': '机器人 $index',
                'status': 'connected',
                'connectionMode': 'forward_ws',
                if (type == 'qq_official') ...{
                  'avatarUrl': officialPortrait,
                  'qqReceiveMode': 'webhook',
                },
                if (type == 'onebot_v11') 'loginId': '2854196310',
                if (type == 'openopq') 'openopqTransport': 'reverse_ws',
              },
          ]),
        ),
      );
      final state = AppState(
        cookieJar: jar,
        api: api,
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
      );
      await state.initialize(autoProbe: false);
      await tester.pumpWidget(
        _wrapWithApp(state, const Scaffold(body: AdaptersPage())),
      );
      await tester.pumpAndSettle();

      for (final label in [
        'QQ 官方机器人 2.0',
        'OneBot v11',
        'Milky',
        'OpenOPQ',
        '内置登录',
        'Webhook',
        '反向 WebSocket',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('分离式连接'), findsNWidgets(2));
      for (final url in [officialPortrait, oneBotPortrait]) {
        final portrait = find.image(NetworkImage(url));
        expect(
          find.ancestor(of: portrait, matching: find.byType(ClipOval)),
          findsOneWidget,
        );
      }

      final cancel = AppLocalizations.of(
        tester.element(find.byType(AdaptersPage)),
      ).t('common.cancel');
      await tester.tap(find.text('OpenOPQ'));
      await tester.pumpAndSettle();
      for (final label in [
        '测试连接',
        '重新连接',
        '内置登录',
        '人格开放范围',
        '编辑',
        '删除',
      ]) {
        expect(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(StudioGroupedRow),
          ),
          findsOneWidget,
        );
      }
      void expectDocked() {
        final panel = tester.getRect(find.byType(StudioAnimatedSidePanel));
        final page = tester.getRect(find.byType(AdapterSubPage).last);
        expect(page, panel);
        expect(panel.width, 420);
        expect(find.text('OpenOPQ').hitTestable(), findsOneWidget);
      }
      Future<void> popPanel() async {
        final back = find.descendant(
          of: find.byType(StudioSubPageBar).last,
          matching: find.byType(InkWell),
        );
        await tester.tap(back.first);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('内置登录').last);
      await tester.pumpAndSettle();
      expectDocked();
      await popPanel();
      await tester.tap(find.text('人格开放范围'));
      await tester.pumpAndSettle();
      expectDocked();
      await tester.tap(find.byKey(const ValueKey('persona-policy-selection-selector')));
      await tester.pumpAndSettle();
      expectDocked();
      await popPanel();
      expectDocked();
      await popPanel();

      await tester.ensureVisible(find.text('编辑'));
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      final transport = find.byType(AdapterChoice<String>).last;
      await tester.ensureVisible(transport);
      await tester.tap(transport);
      await tester.pumpAndSettle();
      expectDocked();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(StudioSettingsChoicePage<String>), findsOneWidget);
      await tester.tap(find.descendant(
        of: find.byType(StudioSettingsChoicePage<String>),
        matching: find.text('正向 WebSocket'),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(StudioSettingsChoicePage<String>), findsNothing);
      expect(
        tester.widget<AdapterChoice<String>>(transport).value,
        'forward_ws',
      );
      await tester.tap(find.text(cancel));
      await tester.pumpAndSettle();
      expect(find.text('内置登录'), findsWidgets);
      await tester.ensureVisible(find.text('删除'));
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expectDocked();
      await tester.tap(find.text(cancel));
      await tester.pumpAndSettle();
      expect(find.text('编辑'), findsOneWidget);

      tester.view.physicalSize = const Size(390, 760);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('编辑'));
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(transport);
      await tester.pumpAndSettle();
      await tester.tap(transport);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(AdapterSubPage)).width, 390);
      await tester.tap(find.descendant(
        of: find.byType(StudioSettingsChoicePage<String>),
        matching: find.text('正向 WebSocket'),
      ));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AdapterChoice<String>>(transport).value,
        'forward_ws',
      );
      final back = find
          .descendant(
            of: find.byType(StudioSubPageBar),
            matching: find.byType(InkWell),
          )
          .first;
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('内置登录'), findsWidgets);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('内置登录'), findsOneWidget, reason: 'only the card badge');
      expect(find.text('OpenOPQ'), findsOneWidget);

      // Narrow screens put "add" in the top-right corner as an icon.
      expect(find.text('添加连接'), findsNothing);
      await tester.tap(find.byTooltip('添加连接'));
      await tester.pumpAndSettle();
      expect(find.text('骰子之间 API Key（可选）'), findsOneWidget);
      final type = find.byType(AdapterChoice<String>).first;
      await tester.ensureVisible(type);
      await tester.tap(type);
      await tester.pumpAndSettle();
      await tester.tap(find.text('QQ 内置登录（实验性）'));
      await tester.pumpAndSettle();
      expect(find.text('骰子之间 API Key（必填）'), findsOneWidget);
      final help = find.byKey(const ValueKey('bot-api-key-help'));
      await tester.ensureVisible(help);
      await tester.pumpAndSettle();
      await tester.tap(help);
      await tester.pumpAndSettle();
      expect(find.textContaining('正式心跳'), findsOneWidget);
      expect(find.textContaining('云人物卡授权'), findsOneWidget);
      await tester.tap(find.text('关闭').last);
      await tester.pumpAndSettle();
      expect(find.text('骰子之间 API Key（必填）'), findsOneWidget);
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final generate = find.text('前往账号中心生成 Key');
      await tester.ensureVisible(generate);
      await tester.pumpAndSettle();
      await tester.tap(generate);
      await tester.pumpAndSettle();
      expect(calls.single.arguments['url'], 'https://account.dice.zone/dashboard/bindings');
      expect(calls.single.arguments['useWebView'], isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    state.dispose();
  });

  testWidgets('Narrow add form opens inside the app shell and goes back',
      (tester) async {
    tester.view.physicalSize = const Size(420, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(DiceNextApp(appState: state));
    await settle();
    GoRouter.of(tester.element(find.byType(AppShell)))
        .go('/permissions?part=black');
    await settle();

    await tester.tap(find.byTooltip('添加'));
    await settle();
    final title = find.text('新增名单');
    expect(title, findsOneWidget);
    // Pushed below the shell (window caption bar stays), not on the root.
    expect(find.ancestor(of: title, matching: find.byType(AppShell)),
        findsOneWidget);

    await tester.tap(find.descendant(
      of: find.byType(StudioSubPageBar).last,
      matching: find.byIcon(LucideIcons.chevronLeft),
    ));
    await settle();
    expect(title, findsNothing);
    expect(find.byTooltip('添加'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets(
      'Full native shell navigates Overview, Runtime Logs, Extensions, Adapters, Scoped Settings, and About',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // Overview rendered cleanly with KPI + telemetry (logs live on standalone /runtime-logs)
    expect(find.text('99'), findsOneWidget);
    expect(find.text('macOS 15.3'), findsOneWidget);

    // Navigate to standalone Runtime Logs page
    await tester.tap(find.text('程序日志').first);
    await tester.pumpAndSettle();
    expect(find.text('Dice!Next ready'), findsOneWidget);

    // Navigate to Extensions Hub
    await tester.tap(find.text('扩展管理').first);
    await tester.pumpAndSettle();
    expect(find.text('插件'), findsWidgets);
    expect(find.text('规则'), findsWidgets);

    // Navigate to Adapters
    await tester.tap(find.text('平台连接').first);
    await tester.pumpAndSettle();
    expect(find.text('Test OneBot'), findsOneWidget);

    // Navigate to System Settings -> opens AppFlowy centered modal on desktop (defaults to 基础设置)
    await tester.tap(find.text('系统设置').first);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('开机自启动'), findsOneWidget);

    // Switch to WebUI 设置 inside 核心连接
    await tester.tap(find.text('核心连接').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('WebUI 设置').first);
    await tester.pumpAndSettle();
    expect(find.text('http://192.168.1.25:18088'), findsOneWidget);

    // Toggle External WebUI switch OFF and verify live state update
    final extSwitch = find.byKey(const Key('external-webui-switch'));
    expect(extSwitch, findsOneWidget);
    expect(tester.widget<V2Switch>(extSwitch).value, isTrue);
    await tester.tap(extSwitch);
    await tester.pumpAndSettle();
    expect(tester.widget<V2Switch>(extSwitch).value, isFalse);

    // Switch language to English inside modal and verify reactive shared WebUI i18n
    await state.setLanguageCode('en');
    await tester.pumpAndSettle();
    expect(find.text('Network & External WebUI'), findsWidgets);

    // Updates live inside About
    await _tapSettingsCategory(tester, 'About');
    expect(find.text('Drogon (C++20)'), findsNothing);
    await tester.tap(find.text('Software Updates'));
    await tester.pumpAndSettle();
    expect(find.text('beta-3.0.0(992)'), findsWidgets);

    // Close Settings modal cleanly
    await tester.tap(find.byIcon(LucideIcons.x).first);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);

    state.dispose();
  });

  testWidgets('Extensions only requests counts for its three remaining cards', (tester) async {
    final requests = <String>[];
    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: _createFullP0MockClient(startAuthed: true, onRequest: requests.add),
      ),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await tester.pumpWidget(_wrapWithApp(state, const Scaffold(body: ExtensionsHubPage())));
    await tester.pumpAndSettle();
    expect(requests, unorderedEquals([
      '/api/plugins/js', '/api/mod/lua', '/api/rules', '/api/decks',
    ]));
    for (final title in ['插件', '规则', '牌堆']) {
      expect(find.text(title), findsOneWidget);
    }
    for (final title in ['高级回复', '指令列表', '帮助文档', '人工智能']) {
      expect(find.text(title), findsNothing);
    }
  });

  testWidgets('Direct menu pages keep existing shortcuts, search and mobile back destinations',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const pages = [
      ('/replies', '高级回复', RepliesPage),
      ('/commands', '指令列表', CommandsPage),
      ('/help', '帮助文档', HelpDocsPage),
      ('/ai', '人工智能', AiPage),
    ];
    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: _createFullP0MockClient(startAuthed: true),
      ),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await state.initialize(autoProbe: true);
    await state.saveDashboardActions([for (final page in pages) page.$1]);
    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    Future<void> checkPageAndReturn(Type type) async {
      expect(find.byType(type), findsOneWidget);
      final shell = tester.element(find.byType(type)).getInheritedWidgetOfExactType<StudioShellScope>();
      expect(shell!.inlineBackTarget, '/');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(DashboardPage), findsOneWidget);
      expect(find.byType(Drawer), findsNothing);
    }

    for (final (path, label, type) in pages) {
      final action = find.byKey(ValueKey('dashboard-action-$path'));
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pumpAndSettle();
      await checkPageAndReturn(type);

      await tester.tap(find.byIcon(LucideIcons.search).first);
      await tester.pumpAndSettle();
      final dialog = find.byType(Dialog);
      await tester.enterText(find.descendant(of: dialog, matching: find.byType(TextField)), path);
      await tester.pumpAndSettle();
      final result = find.descendant(of: dialog, matching: find.text(label));
      expect(result, findsOneWidget);
      await tester.tap(result);
      await tester.pumpAndSettle();
      await checkPageAndReturn(type);
    }

    await tester.tap(find.text('控制').last);
    await tester.pumpAndSettle();
    await state.updatePersonalization(state.personalization.copyWith(fontScale: 1.30));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(60, 280), const Offset(210, 0));
    await tester.pumpAndSettle();
    final drawer = find.byType(Drawer);
    final list = find.descendant(of: drawer, matching: find.byType(Scrollable)).first;
    double lastY = -1;
    for (final label in ['平台连接', '数据统计', '高级回复', '指令列表', '帮助文档', '扩展管理', '数据管理', '人工智能', '系统设置']) {
      final item = find.descendant(of: drawer, matching: find.text(label));
      await tester.scrollUntilVisible(item, 80, scrollable: list);
      await tester.pumpAndSettle();
      expect(item.hitTestable(), findsOneWidget);
      final y = tester.getTopLeft(item).dy + tester.state<ScrollableState>(list).position.pixels;
      expect(y, greaterThan(lastY), reason: label);
      lastY = y;
    }
    await _tapDrawerItem(tester, '帮助文档');
    expect(find.byType(HelpDocsPage), findsOneWidget);
    await tester.dragFrom(const Offset(8, 280), const Offset(190, 0));
    await tester.pumpAndSettle();
    expect(drawer, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ControlHubPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Mobile narrow viewport shows 4 frosted bottom tabs and swipe-right drawer',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // 4 primary bottom tabs
    expect(find.text('概览'), findsOneWidget);
    expect(find.text('聊天'), findsOneWidget);
    expect(find.text('日志'), findsOneWidget);
    expect(find.text('控制'), findsOneWidget);
    expect(find.text('扩展管理'), findsNothing);

    // Dashboard narrow header has ONLY enlarged logo trigger + search (no duplicate menu/panel buttons)
    expect(find.byIcon(LucideIcons.menu), findsNothing);
    expect(find.byIcon(LucideIcons.panelLeft), findsNothing);
    expect(find.byIcon(LucideIcons.search), findsOneWidget);

    // Open left drawer via Logo + Dice!Next trigger and verify secondary destinations
    await tester.tap(find.byKey(const ValueKey('mobile-drawer-trigger')));
    await tester.pumpAndSettle();
    expect(find.text('平台连接'), findsWidgets);
    expect(find.text('系统设置'), findsWidgets);

    // Tapping a drawer destination must close the drawer cleanly and render
    // the destination WITHOUT a redundant Shell top bar or black screen!
    await tester.tap(
      find.descendant(of: find.byType(Drawer), matching: find.text('平台连接')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Test OneBot'), findsOneWidget);
    expect(find.byKey(const ValueKey('mobile-drawer-trigger')), findsNothing);

    // Open drawer by swiping right from left edge, then navigate to System Settings
    await tester.dragFrom(const Offset(6, 300), const Offset(240, 0));
    await tester.pumpAndSettle();
    await _tapDrawerItem(tester, '系统设置');
    expect(find.text('基础设置'), findsWidgets);

    // Drill into 基础设置 -> single centered QQ-style header (NO duplicate '< 运行概览' bar!)
    await tester.tap(find.text('基础设置').first);
    await tester.pumpAndSettle();
    expect(find.text('运行概览'), findsNothing);
    expect(find.text('基础设置'), findsOneWidget);
    expect(find.byIcon(LucideIcons.chevronLeft), findsOneWidget);

    // Swipe right #1 pops 基础设置 back to Settings Index;
    // Swipe right #2 pops Settings Index back to Dashboard WITH Drawer reopened!
    await tester.dragFrom(const Offset(6, 300), const Offset(240, 0));
    await tester.pumpAndSettle();
    expect(find.text('功能设置'), findsOneWidget);
    await tester.dragFrom(const Offset(6, 300), const Offset(240, 0));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.text('搜索页面、功能或设置…'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.x).first);
    await tester.pumpAndSettle();
    expect(find.text('运行概览'), findsWidgets);

    state.dispose();
  });

  testWidgets('Wallpaper shows through the workspace while menu surfaces stay opaque',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: _createFullP0MockClient(startAuthed: true),
      ),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await state.initialize(autoProbe: true);
    final legacy = PersonalizationConfig.fromJson({
      'wallpaperPath': 'test-wallpaper.png',
      'wallpaperOpacity': 0.4,
      'wallpaperBlur': 2,
      'surfaceOpacity': 1,
      'frostBlur': 15,
    });
    await state.setThemeMode(ThemeMode.light);
    await state.updatePersonalization(legacy);
    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    final wallpaper = find.byWidgetPredicate(
      (widget) => widget is Opacity &&
          widget.opacity == 0.4 &&
          widget.child is ImageFiltered,
    );
    Finder workspaceSurface(Finder page, Color color) => find.ancestor(
      of: page,
      matching: find.byWidgetPredicate((widget) =>
          widget is DecoratedBox &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == color),
    );
    expect(wallpaper, findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(workspaceSurface(find.text('运行概览').last,
        AppTokens.light.background.withValues(alpha: 0.58)), findsOneWidget);
    final theme = Theme.of(tester.element(find.text('运行概览').last));
    expect(theme.popupMenuTheme.color?.a, 1);
    expect(theme.dialogTheme.backgroundColor?.a, 1);
    expect(legacy.toJson().keys, isNot(contains('surfaceOpacity')));
    expect(legacy.toJson().keys, isNot(contains('frostBlur')));

    await tester.tap(find.text('扩展管理').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('插件').first);
    await tester.pumpAndSettle();
    expect(tester.widget<StudioDirectionalSwitcher>(
      find.byType(StudioDirectionalSwitcher).first,
    ).surfaceColor, Colors.transparent);
    expect(wallpaper, findsOneWidget);

    await state.clearWallpaper();
    await tester.pumpAndSettle();
    expect(wallpaper, findsNothing);
    expect(workspaceSurface(find.text('插件').last, AppTokens.light.background),
        findsOneWidget);
  });

  testWidgets('Windows frame radii use their own personalization multiplier',
      (tester) async {
    const channel = MethodChannel('dicenext/desktop');
    final messenger = tester.binding.defaultBinaryMessenger;
    final radii = <String, double>{};
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setFrameStyle' ||
          call.method == 'setSettingsFrameStyle') {
        radii[call.method] = (call.arguments as Map)['radius'] as double;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final legacy = PersonalizationConfig.fromJson({'radiusScale': 0.8});
    expect(legacy.windowRadiusScale, 0.8);
    for (final (component, window) in [
      (0.8, 0.8),
      (0.0, 0.8),
      (0.0, 0.0),
      (0.0, 2.0),
    ]) {
      final config = legacy.copyWith(
        radiusScale: component,
        windowRadiusScale: window,
      );
      expect(PersonalizationConfig.fromJsonString(config.toJsonString()), config);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(config),
        themeAnimationDuration: Duration.zero,
        home: const Column(
          children: [
            WindowsCaptionBar(),
            SettingsWindowSurface(nativeFrame: true, child: SizedBox()),
          ],
        ),
      ));
      expect(radii, {
        'setFrameStyle': 12.0 * window,
        'setSettingsFrameStyle': 12.0 * window,
      });
    }
  });

  testWidgets('Windows presents the shared settings view after its first frame',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('zone.dice.dicenext/windows_settings');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'pickFile') {
        expect(call.arguments, [1, 'Background image', '*.png;*.webp']);
        return r'C:\Pictures\壁纸.webp';
      }
      return switch (call.method) {
        'mainViewId' => 0,
        'openSettings' => 1,
        'presentSettings' => null,
        _ => throw MissingPluginException(),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final windows = (await DesktopWindows.initialize())!;
    addTearDown(windows.dispose);
    const page = Text('Basic settings');
    final opened = windows.showSettings(
      title: 'System settings',
      page: page,
      replacePage: false,
    );
    await tester.pumpAndSettle();
    expect(calls, ['mainViewId', 'openSettings', 'presentSettings']);
    expect(await opened, isTrue);
    expect(windows.settingsViewId, 1);
    expect(windows.settingsPage, same(page));
    expect(
      await windows.pickSettingsFile(
        viewId: 1,
        title: 'Background image',
        extensions: ['png', 'webp'],
      ),
      r'C:\Pictures\壁纸.webp',
    );
  });

  testWidgets('Desktop settings yield to main navigation and restore in place',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    addTearDown(state.dispose);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('系统设置').first);
    await tester.pumpAndSettle();

    final settings = find.byType(Dialog);
    final title = find.byKey(const ValueKey('settings-title-drag'));
    final sidebarTitle = find.byKey(const ValueKey('settings-sidebar-drag'));
    expect(
      tester.widget<StudioPanelDragHandle>(title).cursor,
      SystemMouseCursors.basic,
    );
    expect(
      tester.widget<StudioPanelDragHandle>(sidebarTitle).cursor,
      SystemMouseCursors.basic,
    );
    final start = tester.getTopLeft(settings);
    await tester.drag(title, const Offset(-56, 40));
    await tester.pumpAndSettle();
    final titleMoved = tester.getTopLeft(settings);
    expect(titleMoved.dx, lessThan(start.dx));
    expect(titleMoved.dy, greaterThan(start.dy));
    await tester.drag(sidebarTitle, const Offset(34, -26));
    await tester.pumpAndSettle();
    final moved = tester.getTopLeft(settings);
    expect(moved.dx, greaterThan(titleMoved.dx));
    expect(moved.dy, lessThan(titleMoved.dy));
    final page = tester.state(find.byType(SettingsPage));

    await tester.tap(find.text('扩展管理').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('插件').first);
    await tester.pumpAndSettle();
    expect(find.byType(ModulesPage), findsOneWidget);
    expect(settings, findsNothing);
    expect(
      tester.state(find.byType(SettingsPage, skipOffstage: false)),
      same(page),
    );

    await tester.tap(find.text('系统设置').first);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(settings), moved);
    expect(tester.state(find.byType(SettingsPage)), same(page));

    await tester.tap(find.descendant(
      of: settings,
      matching: find.byIcon(LucideIcons.x),
    ));
    await tester.pumpAndSettle();
    expect(settings, findsNothing);
    expect(find.byType(ModulesPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant({TargetPlatform.windows, TargetPlatform.linux}));

  testWidgets('Exhaustive desktop click-through of every route, settings category, and chat modal',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final ruleWrites = <Map<String, dynamic>>[];
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true, onRuleChange: ruleWrites.add),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // Roadmap must not appear in the native app sidebar
    expect(find.text('开发计划'), findsNothing);

    // Visit every sidebar page (groups start collapsed by default on wide layout)
    expect(find.text('群组管理'), findsNothing);
    final sidebarScrollable = find.byType(Scrollable).first;
    Future<Finder> revealSidebarLabel(String label) async {
      final raw = find.descendant(
        of: sidebarScrollable,
        matching: find.text(label),
      );
      if (raw.evaluate().isEmpty) {
        tester.state<ScrollableState>(sidebarScrollable).position.jumpTo(0);
        await tester.pumpAndSettle();
      }
      await tester.scrollUntilVisible(raw, 80, scrollable: sidebarScrollable);
      await tester.pumpAndSettle();
      return raw.first;
    }
    Future<void> tapSidebarLabel(String label) async {
      final target = await revealSidebarLabel(label);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    for (final label in [
      '聊天',
      '程序日志',
      '扩展管理',
      '插件',
      '规则',
      '牌堆',
      '平台连接',
      '数据统计',
    ]) {
      await tapSidebarLabel(label);
    }
    await tapSidebarLabel('数据管理');
    for (final label in [
      '群组管理',
      '玩家管理',
      '跑团记录',
      '文件管理',
      '权限设置',
    ]) {
      await tapSidebarLabel(label);
    }

    // Exercise the core inbox without opening the test machine's local ticket store.
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));

    // Open AppFlowy System Settings modal -> visit every category
    await tester.tap(find.text('系统设置').first);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    for (final sec in [
      '基础设置',
      '功能设置',
      '云服务',
      'MCP 服务',
      '通知设置',
      '定时任务',
      '备份恢复',
      '界面设置',
      '核心连接',
      '关于项目',
    ]) {
      await _tapSettingsCategory(tester, sec);
      if (sec == '云服务') {
        final account = find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Test OneBot'),
        );
        await tester.ensureVisible(account);
        await tester.tap(account);
        await tester.pumpAndSettle();
        expect(find.text('骰子之间 API Key · Test OneBot'), findsOneWidget);
        expect(find.text('前往账号中心生成 Key'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('bot-api-key-help')));
        await tester.pumpAndSettle();
        expect(find.textContaining('正式心跳'), findsOneWidget);
        await tester.tap(find.text('关闭').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('取消').last);
        await tester.pumpAndSettle();
      }
    }

    final aboutLogo = find.descendant(
      of: find.byType(AboutScrollHost),
      matching: find.byType(DiceNextLogo),
    );
    await tester.runAsync(BadgeArt.load);
    for (var i = 0; i < 5; i++) {
      await tester.tap(aboutLogo);
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final badgeOverlay = find.byKey(const ValueKey('about-badge-overlay'));
    expect(tester.getRect(badgeOverlay), tester.getRect(find.byType(SettingsWindowSurface)));
    await tester.tap(find.byKey(const ValueKey('about-badge-close')));
    await tester.pumpAndSettle();
    expect(badgeOverlay, findsNothing);
    await tester.tap(find.descendant(
      of: find.byType(AboutScrollHost),
      matching: find.text('软件更新'),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSettingsView), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();
    expect(find.byType(AboutScrollHost), findsOneWidget);
    expect(find.byType(UpdateSettingsView), findsNothing);

    // Verify 基础设置 is pure global system config (NO 配置作用域, NO Master/Prefixes!) with selectable city timezone
    await _tapSettingsCategory(tester, '基础设置', upwards: true);
    expect(find.text('开机自启动'), findsOneWidget);
    expect(find.text('配置作用域'), findsNothing);
    expect(find.text('骰主'), findsNothing);
    await tester.tap(find.text('时区').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('北京'), findsWidgets);
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();

    // Verify 功能设置 holds multi-level Scope selector + Master + Prefixes + 3 Dicebot feature groups
    await tester.tap(find.text('功能设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('配置作用域').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('分适配器').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('QQ / OneBot').first);
    await tester.pumpAndSettle();
    // Should be back on 功能设置 root with red-highlighted non-global Scope value
    expect(find.text('分适配器 · QQ / OneBot'), findsOneWidget);
    // Reset back to 全局
    await tester.tap(find.text('配置作用域').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('全局').first);
    await tester.pumpAndSettle();

    // Adding a 骰主 opens as a dialog over the desktop settings window;
    // the user list opens inside that dialog.
    await tester.tap(find.text('骰主').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加骰主').first);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNWidgets(2));
    final masterDialog = find.byType(Dialog).last;
    await tester.tap(find.descendant(
      of: masterDialog,
      matching: find.byTooltip('从列表选择'),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNWidgets(2));
    expect(
      find.descendant(of: masterDialog, matching: find.text('选择用户')),
      findsOneWidget,
    );
    final pickFilter = find.descendant(
      of: find.byType(StudioSearchField),
      matching: find.byType(TextField),
    );
    await tester.enterText(pickFilter, '999');
    await tester.pump();
    expect(find.text('调查员甲'), findsNothing);
    await tester.enterText(pickFilter, '1008');
    await tester.pump();
    await tester.tap(find.text('调查员甲'));
    await tester.pumpAndSettle();
    expect(find.text('选择用户'), findsNothing);
    expect(
      find.descendant(of: masterDialog, matching: find.text('10086')),
      findsOneWidget,
    );
    await tester.tap(find.descendant(of: masterDialog, matching: find.text('取消')));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();

    // 指令前缀 uses per-row list + 添加指令前缀 dialog
    await tester.tap(find.text('指令前缀').first);
    await tester.pumpAndSettle();
    expect(find.text('.'), findsWidgets);
    await tester.tap(find.text('添加指令前缀').first);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNWidgets(2));
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();

    // Drill into all 5 remaining Feature Settings standard menu rows (添加审批 / 事件响应 / 自动清理 / 回复与显示 / 数据与图片)
    for (final tab in [
      '添加审批',
      '事件响应',
      '自动清理',
      '回复与显示',
      '数据与图片',
    ]) {
      await tester.tap(find.text(tab).first);
      await tester.pumpAndSettle();
      if (tab == '事件响应') {
        Finder rule(String key) => find.byKey(ValueKey('group-rule-$key'));
        for (final key in const [
          'listen_group_kick', 'listen_other_dice_kick', 'kicked_ban_inviter',
          'listen_group_ban', 'leave_on_mute', 'banned_ban_inviter', 'leave_black_qq',
        ]) {
          expect(tester.widget<V2Switch>(rule(key)).value, isFalse);
        }
        for (final key in ['leave_on_mute', 'listen_other_dice_kick', 'kicked_ban_inviter']) {
          await tester.ensureVisible(rule(key));
          await tester.pumpAndSettle();
          await tester.tap(rule(key));
          await tester.pumpAndSettle();
          expect(ruleWrites.last['values'], {key: true});
          expect(tester.widget<V2Switch>(rule(key)).value, isTrue);
        }
        expect(tester.widget<V2Switch>(rule('listen_group_kick')).value, isFalse);
        expect(tester.widget<V2Switch>(rule('listen_group_ban')).value, isFalse);
        expect(ruleWrites, hasLength(3));
      }
      await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
      await tester.pumpAndSettle();
    }

    // Verify 核心连接 multi-connection add with remarks + optional password
    await tester.tap(find.text('核心连接').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加核心连接').first);
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(Dialog).last,
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '测试服');
    await tester.enterText(fields.at(1), 'http://192.168.1.99:18088');
    await tester.enterText(fields.at(2), 'SecretPass99');
    await tester.tap(find.text('添加').last);
    await tester.pumpAndSettle();
    expect(find.text('测试服'), findsOneWidget);
    expect(state.connections.length, 2);
    expect(state.connections.last.password, 'SecretPass99');

    // Close Settings modal before continuing workspace navigation
    await tester.tap(find.byIcon(LucideIcons.x).first);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);

    // Collapsing leaves a fixed expand button above the settings gear
    // (Windows / Linux); the Logo still expands the sidebar too.
    await tester.tap(find.byIcon(LucideIcons.panelLeftClose).first);
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.panelLeftOpen), findsOneWidget);
    // Clicking Logo expands sidebar cleanly without opening popover menu!
    await tester.tap(find.byType(DiceNextLogo).first);
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.panelLeftClose), findsOneWidget);
    expect(find.text('切换核心地址'), findsNothing);

    const hubItems = ['插件', '规则', '牌堆'];
    const groupLeafs = {
      '高级回复': '自定义回复',
      '人工智能': '模型与路由',
    };
    for (final extLabel in [...hubItems, '高级回复', '指令列表', '帮助文档', '人工智能']) {
      if (hubItems.contains(extLabel) && find.text(extLabel).evaluate().isEmpty) {
        await tapSidebarLabel('扩展管理');
      }
      final leaf = groupLeafs[extLabel];
      if (leaf != null) {
        if (find.text(leaf).evaluate().isEmpty) {
          await tapSidebarLabel(extLabel);
        }
        await tapSidebarLabel(leaf);
      } else {
        await tapSidebarLabel(extLabel);
      }
      expect(find.byType(StudioSettingsPageShell), findsOneWidget);
      final extHeader = await revealSidebarLabel('扩展管理');
      expect(
        tester.widget<Text>(extHeader).style?.fontWeight,
        hubItems.contains(extLabel) ? FontWeight.w600 : FontWeight.w500,
      );
      if (!hubItems.contains(extLabel)) {
        final activeLabel = await revealSidebarLabel(extLabel);
        expect(tester.widget<Text>(activeLabel).style?.fontWeight,
            FontWeight.w600);
      }
      if (extLabel == '插件') {
        expect(find.text('v1.2.3 · 测试作者'), findsOneWidget);
        expect(find.text(_moduleDescription), findsNothing);
        // Wide screens put page actions after the search box: upload is a
        // filled button, reload a soft icon button on the same row.
        final upload = find.widgetWithText(V2Button, '上传 JS');
        expect(upload, findsOneWidget);
        expect(tester.widget<V2Button>(upload).variant, V2ButtonVariant.primary);
        expect(find.text('重新加载'), findsNothing);
        final reload = find.ancestor(
          of: find.byTooltip('重新加载'),
          matching: find.byType(V2Button),
        );
        expect(reload, findsOneWidget);
        final searchBox = tester.getRect(find.byType(StudioSearchField));
        expect(tester.getRect(upload).center.dy, searchBox.center.dy);
        expect(tester.getRect(reload).center.dy, searchBox.center.dy);
        expect(tester.getRect(upload).left,
            greaterThan(tester.getRect(reload).right));
        expect(find.byType(StudioSubPageBar), findsNothing);
        await tester.tap(find.text('示例插件'));
        await tester.pumpAndSettle();
        expect(find.text(_moduleDescription), findsOneWidget);
      }
      if (extLabel == '指令列表') {
        final search = find.byType(StudioSearchField);
        final export = find.widgetWithText(V2Button, '导出文案');
        expect(tester.getSize(search).height, tester.getSize(export).height);
        final summary = find.text(_commandSummary);
        expect(summary, findsOneWidget);
        expect(tester.widget<Text>(summary).maxLines, 1);
        expect(find.text(_commandDescription), findsNothing);
        expect(find.textContaining(_commandExample), findsNothing);
        expect(find.text('测试分类'), findsNothing);
        await tester.tap(find.text('.sample · 测试掷骰'));
        await tester.pumpAndSettle();
        expect(find.text(_commandDescription), findsOneWidget);
        expect(find.text(_commandExample), findsOneWidget);
        expect(find.text('测试分类'), findsOneWidget);
        await tester.tap(find.descendant(
          of: find.byType(StudioSettingsPageShell),
          matching: find.byIcon(LucideIcons.chevronLeft),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.text('人格管理'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('新建人格'));
        await tester.pumpAndSettle();
        // New persona opens in the right split panel, not a dialog.
        expect(find.byType(Dialog), findsNothing);
        final panel = find.byType(StudioInspectorPanel);
        expect(panel, findsOneWidget);
        final fields = find.descendant(of: panel, matching: find.byType(TextField));
        expect(fields, findsNWidgets(2));
        await tester.enterText(fields.first, '新建测试人设');
        await tester.tap(find.descendant(
          of: panel,
          matching: find.widgetWithText(V2Button, '保存'),
        ));
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(find.text('新建测试人设'), findsOneWidget);
      }
    }

    // Chat: open top-right Room Settings (`...`) AND top-left Bot Switcher modal
    await tapSidebarLabel('聊天');
      await _openGroupPlayground(tester);
    await tester.tap(find.byIcon(LucideIcons.ellipsis).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test OneBot').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('平台连接设置').first);
    await tester.pumpAndSettle();
    expect(find.text('Test OneBot'), findsOneWidget);

    // Cycle theme 3 times (light -> dark -> system -> light)
    await state.cycleThemeMode(Brightness.light);
    await tester.pumpAndSettle();
    await state.cycleThemeMode(Brightness.light);
    await tester.pumpAndSettle();
    await state.cycleThemeMode(Brightness.light);
    await tester.pumpAndSettle();

    state.dispose();
  });

  testWidgets(
      'macOS DiceNextApp AuthGate has Overlay, custom bullet masking, and clipboard paste',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': 'Dice!Next2026\n'};
      }
      if (call.method == 'Clipboard.hasStrings') {
        return <String, dynamic>{'value': true};
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: false),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    final textFieldElement = tester.element(find.byType(TextField).first);
    expect(Overlay.maybeOf(textFieldElement, rootOverlay: true), isNotNull);

    final tf = tester.widget<TextField>(find.byType(TextField).first);
    expect(tf.obscureText, isFalse);
    final controller = tf.controller! as ObscuringTextEditingController;
    expect(controller.obscure, isTrue);

    await tester.tap(find.byIcon(LucideIcons.clipboardPaste));
    await tester.pumpAndSettle();
    expect(controller.text, 'Dice!Next2026');

    final maskedSpan = controller.buildTextSpan(
      context: textFieldElement,
      withComposing: false,
    );
    expect(maskedSpan.toPlainText(), '•' * 'Dice!Next2026'.length);

    await tester.tap(find.byIcon(LucideIcons.eye));
    await tester.pumpAndSettle();
    expect(controller.obscure, isFalse);

    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    expect(find.text('99'), findsOneWidget);

    state.dispose();
  });

  testWidgets('Runtime logs open at the latest rows without building all history',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: MockClient((request) async {
          expect(request.url.path, '/api/dashboard/stats');
          return _okJson({
            'recent_logs': [
              for (var i = 0; i < 500; i++)
                {'id': '$i', 'level': 'info', 'message': '回归日志 $i'},
            ],
          });
        }),
      ),
    );
    await state.initialize(autoProbe: false);
    addTearDown(state.dispose);

    final rowsBuilt = <String>{};
    final previousObserver = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previousObserver?.call(element, builtOnce);
      if (element.widget case Text(data: final String text)
          when text.startsWith('回归日志 ')) {
        rowsBuilt.add(text);
      }
    };
    try {
      await tester.pumpWidget(_wrapWithApp(
        state,
        const Scaffold(body: RuntimeLogsPage()),
      ));
      await tester.pumpAndSettle();
    } finally {
      debugOnRebuildDirtyWidget = previousObserver;
    }

    final latest = find.text('回归日志 499');
    final previous = find.text('回归日志 498');
    expect(rowsBuilt, contains('回归日志 499'));
    expect(rowsBuilt.length, lessThan(60));
    expect(tester.getTopLeft(previous).dy, lessThan(tester.getTopLeft(latest).dy));

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 420));
    await tester.pumpAndSettle();
    await tester.tap(find.text('回到最新'));
    await tester.pumpAndSettle();
    expect(latest.hitTestable(), findsOneWidget);
  });

  testWidgets('Desktop route Fade-Through never overlaps outgoing and incoming pages mid-transition',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // Navigate to Adapters first
    await tester.tap(find.text('平台连接').first);
    await tester.pumpAndSettle();
    expect(find.text('Test OneBot'), findsOneWidget);

    // Helper: compute effective combined opacity of all ancestor FadeTransitions for a finder
    double effectiveOpacity(Finder finder) {
      if (finder.evaluate().isEmpty) return 0.0;
      double op = 1.0;
      final el = finder.evaluate().first;
      el.visitAncestorElements((anc) {
        final w = anc.widget;
        if (w is FadeTransition) {
          op *= w.opacity.value;
        }
        return true;
      });
      return op;
    }

    // Trigger switch to Statistics and sample every 15ms across the entire 210ms transition!
    await tester.tap(find.text('数据统计').first);
    for (var ms = 0; ms <= 240; ms += 15) {
      await tester.pump(const Duration(milliseconds: 15));
      final oldOp = effectiveOpacity(find.text('Test OneBot'));
      final newOp = effectiveOpacity(find.text('每日使用趋势'));
      expect(
        oldOp > 0.01 && newOp > 0.01,
        isFalse,
        reason: 'Overlap detected at ${ms}ms: oldOp=$oldOp newOp=$newOp',
      );
    }

    await tester.pumpAndSettle();
    expect(find.text('每日使用趋势'), findsOneWidget);

    final logs = find.text('核心实时运行输出与诊断信息');
    final adapters = find.byType(AdaptersPage);

    Future<void> expectSmoothSwitch(String label, Finder from, Finder to) async {
      await tester.tap(find.text(label).first);
      await tester.pump();

      var previousIncoming = effectiveOpacity(to);
      for (var frame = 1; frame <= 14; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final outgoing = effectiveOpacity(from);
        final incoming = effectiveOpacity(to);
        expect(outgoing > 0.01 && incoming > 0.01, isFalse);
        expect(incoming - previousIncoming, lessThan(0.24));
        if (frame == 1) expect(outgoing, inExclusiveRange(0.0, 0.9));
        if (frame == 4) expect(incoming, inExclusiveRange(0.01, 0.25));
        previousIncoming = incoming;
      }
      await tester.pumpAndSettle();
      expect(to, findsOneWidget);
      expect(effectiveOpacity(to), 1);
    }

    await expectSmoothSwitch('程序日志', find.text('每日使用趋势'), logs);
    await expectSmoothSwitch('平台连接', logs, adapters);
    await expectSmoothSwitch('程序日志', adapters, logs);
    state.dispose();
  });

  testWidgets(
      'Settings N-level push stack, red Scope, 1-tap LAN copy, and safe dialog cancel',
      (tester) async {
    SharedPreferences.setMockInitialValues({});

    // 1. Regression test for `_dependents.isEmpty` crash when canceling form dialogs!
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  showStudioFormDialog(
                    ctx,
                    title: '编辑测试',
                    cancelLabel: '取消',
                    confirmLabel: '保存',
                    fields: const [
                      StudioFormFieldSpec(
                        key: 'host',
                        label: '监听地址',
                        initialValue: '0.0.0.0',
                        autofocus: true,
                      ),
                      StudioFormFieldSpec(
                        key: 'port',
                        label: '监听端口',
                        initialValue: '18088',
                      ),
                    ],
                  );
                },
                child: const Text('Open Form'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Form'));
    await tester.pumpAndSettle();
    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(tester.takeException(), isNull);

    // 2. Narrow Mobile Settings flow: WebUI 1-tap copy + 3rd-level form + Basic red Scope + About intro
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    String? copiedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<dynamic, dynamic>?;
        copiedText = args?['text']?.toString();
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // Open mobile drawer via top-left brand header -> go to 系统设置
    await tester.tap(find.text('Dice!Next').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('系统设置').first);
    await tester.pumpAndSettle();

    // 界面设置 closes the 系统设置 group; 核心连接 and 关于项目 share the next one.
    // WebUI 设置 lives inside 核心连接, and 退出程序 sits at the bottom.
    StudioGroupedSection sectionOf(String title) =>
        tester.widget<StudioGroupedSection>(find.ancestor(
          of: find.widgetWithText(StudioGroupedRow, title),
          matching: find.byType(StudioGroupedSection),
        ));
    expect(sectionOf('界面设置'), same(sectionOf('基础设置')));
    expect(sectionOf('核心连接'), same(sectionOf('关于项目')));
    expect(sectionOf('核心连接'), isNot(same(sectionOf('基础设置'))));
    expect(find.text('客户端与面板'), findsNothing);
    expect(find.text('WebUI 设置'), findsNothing);
    expect(find.text('切换核心'), findsNothing);
    await tester.ensureVisible(find.text('退出程序').first);
    // 退出登录 sits one level down, below the quit confirmation
    expect(find.text('退出登录'), findsNothing);
    await tester.tap(find.text('退出程序').first);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('退出登录')).dy,
      greaterThan(tester.getTopLeft(find.text('取消')).dy),
    );
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();

    // Verify 界面设置 has 2 side-by-side cards (浅色 / 深色) + 跟随系统 switch below
    await tester.ensureVisible(find.text('界面设置').first);
    await tester.tap(find.text('界面设置').first);
    await tester.pumpAndSettle();
    final lightPos = tester.getTopLeft(find.text('浅色').first);
    final darkPos = tester.getTopLeft(find.text('深色').first);
    expect((lightPos.dy - darkPos.dy).abs(), lessThan(4.0));
    expect(find.text('跟随系统'), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();

    // Enter 核心连接 -> WebUI 设置
    await tester.ensureVisible(find.text('核心连接').first);
    await tester.tap(find.text('核心连接').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('WebUI 设置').first);
    await tester.tap(find.text('WebUI 设置').first);
    await tester.pumpAndSettle();

    // Verify 局域网 WebUI 地址 does NOT wrap (title height < 28px on 390px viewport!)
    final lanTitle = find.text('局域网 WebUI 地址');
    expect(lanTitle, findsOneWidget);
    expect(tester.getSize(lanTitle).height, lessThan(28.0));

    // Tap 局域网 WebUI 地址 -> copies immediately without opening dialog or sub-page
    await tester.tap(lanTitle);
    await tester.pumpAndSettle();
    expect(copiedText, 'http://192.168.1.25:18088');
    expect(find.byType(Dialog), findsNothing);

    // Opened from 核心连接, so no row leads back to it.
    expect(find.text('切换核心'), findsNothing);

    // Tap 监听地址 -> pushes 3rd-level StudioSettingsFormPage (NOT a dialog!)
    await tester.ensureVisible(find.text('监听地址').first);
    await tester.tap(find.text('监听地址').first);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(StudioSettingsFormPage), findsOneWidget);
    // Back to WebUI 设置
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();

    // Verify toggling External WebUI does NOT spam an '已保存' SnackBar
    await tester.tap(find.byKey(const Key('external-webui-switch')));
    await tester.pumpAndSettle();
    expect(find.text('已保存'), findsNothing);
    // Toggle back on so LAN address is visible
    await tester.tap(find.byKey(const Key('external-webui-switch')));
    await tester.pumpAndSettle();

    // Back to 核心连接, where the row shows the live state
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();
    expect(find.text('核心连接'), findsOneWidget);
    expect(find.text('WebUI 设置'), findsOneWidget);

    // Back to Settings Index (scroll position is preserved, so scroll 功能设置 into view)
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();

    // Enter 功能设置 -> multi-level Scope -> highlight RED on return
    await tester.ensureVisible(find.text('功能设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('功能设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('配置作用域').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('分适配器').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('QQ / OneBot').first);
    await tester.pumpAndSettle();

    // Verify scope value text is visible and tinted in destructive RED
    final scopeTitleText = tester.widget<Text>(find.text('配置作用域').first);
    expect(scopeTitleText.style?.color, isNotNull);
    expect(scopeTitleText.style!.color!.r, greaterThan(0.7));
    expect(find.text('分适配器 · QQ / OneBot'), findsOneWidget);

    // Drill into 添加审批 -> 群名触发关键词退群 (per-row list!) & 好友申请处理 -> 4th-level QQ-style choice page
    await tester.tap(find.text('添加审批').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('群名关键词自动退群'));
    await tester.tap(find.text('群名关键词自动退群'));
    await tester.pumpAndSettle();
    expect(find.text('添加退群关键词'), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();
    final friendPolicy = find.text('好友申请处理方式');
    await tester.ensureVisible(friendPolicy);
    await tester.tap(friendPolicy);
    await tester.pumpAndSettle();
    expect(find.byType(StudioSettingsChoicePage<String>), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsOneWidget);

    // Back 3 times to Settings Index
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
      await tester.pumpAndSettle();
    }

    // Enter 关于项目 -> verify 项目介绍 3rd-level page and the updates route
    await tester.ensureVisible(find.text('关于项目').first);
    await tester.tap(find.text('关于项目').first);
    await tester.pumpAndSettle();
    await tester.runAsync(BadgeArt.load);
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.descendant(
        of: find.byType(AboutScrollHost),
        matching: find.byType(DiceNextLogo),
      ));
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('about-badge')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('about-badge')), findsNothing);
    expect(find.byType(AboutScrollHost), findsOneWidget);
    await tester.scrollUntilVisible(find.text('项目介绍').first, -200);
    await tester.tap(find.text('项目介绍').first);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    final introTitle = find.text('项目介绍');
    expect(introTitle, findsOneWidget);
    final introX = tester.getTopLeft(introTitle).dx;
    final swipe = await tester.startGesture(const Offset(8, 300));
    await swipe.moveBy(const Offset(25, 0));
    await swipe.moveBy(const Offset(165, 0));
    await tester.pump();
    final draggedX = tester.getTopLeft(introTitle.last).dx;
    expect(draggedX, greaterThan(introX + 120));
    await swipe.up();
    await tester.pump();
    expect(tester.getTopLeft(introTitle.last).dx, closeTo(draggedX, 1.0));
    await tester.pump(const Duration(milliseconds: 32));
    expect(tester.getTopLeft(introTitle.last).dx, greaterThan(draggedX));
    await tester.pumpAndSettle();
    expect(find.byType(AboutScrollHost), findsOneWidget);

    final updateRow = find.text('软件更新');
    await Scrollable.ensureVisible(tester.element(updateRow), alignment: 0.45);
    await tester.pumpAndSettle();
    await tester.tap(updateRow);
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSettingsView), findsOneWidget);
    final coreRow = find.widgetWithText(StudioGroupedRow, '核心更新');
    await tester.ensureVisible(coreRow);
    await tester.pumpAndSettle();
    await tester.tap(coreRow);
    await tester.pumpAndSettle();
    expect(find.byType(CoreUpdatePage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSettingsView), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AboutScrollHost), findsOneWidget);
    expect(find.byType(UpdateSettingsView), findsNothing);

    state.dispose();
  });

  testWidgets(
      'Mobile global swipe-right back returns to exact previous page and reopens Drawer when opened from Drawer',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);
    await state.updatePersonalization(
      state.personalization.copyWith(wallpaperPath: 'test-wallpaper.png'),
    );

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // 1. Dashboard quick-access card push/pop (real push slide-in & slide-out!)
    await tester.ensureVisible(find.text('数据统计').first);
    await tester.tap(find.text('数据统计').first);
    await tester.pumpAndSettle();
    expect(find.text('每日使用趋势'), findsOneWidget);
    await tester.drag(find.byType(Scaffold).first, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(find.text('每日使用趋势'), findsNothing);
    expect(find.byKey(const ValueKey('mobile-drawer-trigger')), findsOneWidget);

    // 2. Switch to 控制 tab (NOT home `/`), open 扩展管理, then tap 牌堆 (`/decks`)
    await tester.tap(find.text('控制').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('扩展管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('牌堆').first);
    await tester.pumpAndSettle();
    expect(find.text('运行概览'), findsNothing);

    // Swipe right on `/decks` -> returns to `/extensions` (NOT home `/`!)
    await tester.drag(find.byType(Scaffold).first, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(find.byType(ExtensionsHubPage), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);

    // Swipe right on `/extensions` -> returns to the 控制 tab
    await tester.drag(find.byType(Scaffold).first, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(find.byType(ExtensionsHubPage), findsNothing);
    expect(find.byType(ControlHubPage), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);

    // 3. From `/control`, swipe right inside the LEFT HALF of the screen (x = 120 < 390*0.5) to pull open the Drawer!
    await tester.dragFrom(const Offset(120, 320), const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    Color? drawerBackground() =>
        tester.widget<Drawer>(find.byType(Drawer)).backgroundColor;
    for (final (mode, tokens) in [
      (ThemeMode.dark, AppTokens.dark),
      (ThemeMode.light, AppTokens.light),
      (ThemeMode.dark, AppTokens.dark),
    ]) {
      await state.setThemeMode(mode);
      await tester.pumpAndSettle();
      expect(drawerBackground(), tokens.rail);
    }

    // Tap 系统设置 FROM the Drawer -> drill into 核心连接 -> WebUI 设置 -> 监听地址
    await _tapDrawerItem(tester, '系统设置');
    expect(find.byType(Drawer), findsNothing);

    await tester.ensureVisible(find.text('核心连接').first);
    await tester.tap(find.text('核心连接').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('WebUI 设置').first);
    await tester.tap(find.text('WebUI 设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('监听地址').first);
    await tester.pumpAndSettle();
    expect(find.byType(StudioSettingsFormPage), findsOneWidget);

    // Swipe right #1: 监听地址 -> WebUI 设置
    await tester.drag(find.byType(Scaffold).first, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(find.byType(StudioSettingsFormPage), findsNothing);
    expect(find.text('允许外部 WebUI 访问'), findsOneWidget);

    // Swipe right #2: WebUI 设置 -> 核心连接
    await tester.drag(find.byType(Scaffold).first, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(find.text('添加核心连接'), findsOneWidget);

    // Swipe right #3: 核心连接 -> 系统设置 Index
    await tester.drag(find.byType(Scaffold).first, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(find.text('功能设置'), findsOneWidget);

    // Swipe right #4: 系统设置 Index -> returns to `/control` WITH Drawer REOPENED!
    await tester.drag(find.byType(Scaffold).first, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    // Close Drawer and confirm we are back on 控制 (NOT dumped to 运行概览 home!)
    await tester.tapAt(const Offset(375, 420));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(find.byType(ControlHubPage), findsOneWidget);

    // 4. Verify Command Palette hint no longer contains `(.r 1d100)`
    await tester.tap(find.text('概览').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.search).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('1d100'), findsNothing);
    await tester.tap(find.descendant(
      of: find.byType(Dialog),
      matching: find.byIcon(LucideIcons.x),
    ));
    await tester.pumpAndSettle();

    // 5. Chat tab: enter room -> swipe right returns to room list (not home!)
    await tester.tap(find.text('聊天').last);
    await tester.pumpAndSettle();
      await _openGroupPlayground(tester);
    final mobileComposer = find.byKey(const ValueKey('chat-mobile-more'));
    expect(mobileComposer, findsOneWidget);
    await tester.drag(find.byType(Scaffold).first, const Offset(150, 0));
    await tester.pumpAndSettle();
      expect(find.text('测试台'), findsOneWidget);
    expect(mobileComposer, findsNothing);

    state.dispose();
  });

  test('BotAdapter optional name falls back to loginName -> loginId -> platform',
      () {
    final withLoginName = BotAdapter.fromJson({
      'id': '1',
      'name': '',
      'type': 'onebot_v11',
      'connectionMode': 'forward_ws',
      'endpoint': 'ws://127.0.0.1:3001',
      'enabled': true,
      'status': 'connected',
      'loginName': '希亚的骰娘',
      'loginId': '2854196310',
      'createdAt': '',
    });
    expect(withLoginName.needsAutoName, isTrue);
    expect(withLoginName.name, '希亚的骰娘');

    final withOnlyBotId = BotAdapter.fromJson({
      'id': '2',
      'name': '   ',
      'type': 'discord',
      'connectionMode': 'forward_ws',
      'endpoint': '',
      'enabled': true,
      'status': 'connected',
      'loginName': '',
      'loginId': '9988776655',
      'createdAt': '',
    });
    expect(withOnlyBotId.needsAutoName, isTrue);
    expect(withOnlyBotId.name, '9988776655');

    final explicitName = BotAdapter.fromJson({
      'id': '3',
      'name': '自定义名称',
      'type': 'kook',
      'connectionMode': 'forward_ws',
      'endpoint': '',
      'enabled': true,
      'status': 'connected',
      'loginName': '其他名',
      'loginId': '12345',
      'createdAt': '',
    });
    expect(explicitName.needsAutoName, isFalse);
    expect(explicitName.name, '自定义名称');
  });

  testWidgets(
      'Wide desktop Chat renders Group Members rail, member context menu, and QQ NT multi-level Session Settings',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // Navigate to Chat
    await tester.tap(find.text('聊天').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部').first);
      await tester.pumpAndSettle();
      await _openGroupPlayground(tester);

    // Group Members right rail is automatically visible at 1280px for group rooms
    expect(find.text('群聊成员 3'), findsOneWidget);
    expect(find.text('KP 助手'), findsOneWidget);

    // Click member to open CatOfficial-style context menu
    await tester.tap(find.text('KP 助手').first);
    await tester.pumpAndSettle();
    expect(find.text('@提及'), findsOneWidget);
    expect(find.text('戳一戳'), findsOneWidget);
    expect(find.text('查看资料'), findsOneWidget);
    await tester.tap(find.text('@提及').first);
    await tester.pumpAndSettle();

    // Open QQ NT floating Session Settings (`...`) OVERLAYING the permanent Group Members rail
    await tester.tap(find.byIcon(LucideIcons.ellipsis).first);
    await tester.pumpAndSettle();
    // Both Group Members rail underneath AND floating Session Settings overlay exist simultaneously!
    expect(find.text('群聊成员 3'), findsOneWidget);
    expect(find.text('3 人'), findsOneWidget);
    // Tap '3 人' -> opens spacious Desktop Modal for Group Members management
    await tester.tap(find.text('3 人').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('群成员管理 · '), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.x).last);
    await tester.pumpAndSettle();

    // Switch to real group room -> verify desktop top-bar quick modal buttons (群文件 / 跑团记录 / 群插件 / AI 记忆)
    await tester.tap(find.text('全部').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('CoC 跑团测试群').first);
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.folderOpen), findsWidgets);
    expect(find.byIcon(LucideIcons.puzzle), findsWidgets);
    await tester.tap(find.byTooltip('群插件').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('群插件管理'), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.x).last);
    await tester.pumpAndSettle();

    state.dispose();
  });

  testWidgets(
      'Mobile pop transition keeps back chevron visible and title horizontally stable',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // Open drawer and navigate to 群组管理 (secondary route pushed on top of drawer)
    await tester.tap(find.byKey(const ValueKey('mobile-drawer-trigger')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据管理').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('群组管理').first);
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.chevronLeft), findsOneWidget);

    // Measure distance from `<` chevron to `群组管理` title before pop
    final chevronBefore = tester.getTopLeft(find.byIcon(LucideIcons.chevronLeft).last);
    final titleBefore = tester.getTopLeft(find.text('群组管理').last);
    final gapBefore = titleBefore.dx - chevronBefore.dx;

    // Tap `<` back and sample mid-animation to verify `<` NEVER disappears and title NEVER shifts left!
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).last);
    for (final ms in const [40, 80, 120]) {
      await tester.pump(Duration(milliseconds: ms));
      expect(find.byIcon(LucideIcons.chevronLeft), findsAtLeastNWidgets(1));
      final cPos = tester.getTopLeft(find.byIcon(LucideIcons.chevronLeft).last);
      final tPos = tester.getTopLeft(find.text('群组管理').last);
      expect((tPos.dx - cPos.dx - gapBefore).abs(), lessThan(0.5));
    }
    await tester.pumpAndSettle();

    state.dispose();
  });

  testWidgets(
      'File Manager navigates real isDirectory folders, Groups/Players open 2nd-level pages, and Backup splits Auto vs Manual scope',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // 1. File Manager: uses 文件管理 i18n, renders real folder `stickers`, clicking navigates into directory!
    await tester.tap(find.text('数据管理').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('文件管理').first);
    await tester.pumpAndSettle();
    expect(find.text('stickers'), findsOneWidget);
    expect(find.text('dice.png'), findsOneWidget);
    await tester.tap(find.text('stickers').first);
    await tester.pumpAndSettle();
    expect(find.text('happy.png'), findsOneWidget);
    expect(find.text('..'), findsOneWidget);

    // 2. Groups Management: tapping group opens spacious full 2nd-level page (with 6 tabs & `<` back)
    await tester.tap(find.text('群组管理').first);
    await tester.pumpAndSettle();
    expect(find.byType(StudioFilterToolbar), findsOneWidget);
    await tester.tap(find.text('CoC 跑团测试群').first);
    await tester.pumpAndSettle();
    expect(find.text('功能设置'), findsOneWidget);
    expect(find.text('插件'), findsWidgets);
    expect(find.text('本群记忆'), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();

    // 3. Players Management: tapping player opens full 2nd-level PlayerDetailView
    await tester.tap(find.text('玩家管理').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('调查员甲').first);
    await tester.pumpAndSettle();
    expect(find.text('个人信息'), findsWidgets);
    expect(find.text('信任等级'), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();

    // 4. Backup Settings: explicitly distinguishes 自动备份范围 vs manual scope picker on 立即创建备份
    await tester.ensureVisible(find.text('系统设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('系统设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('备份恢复').first);
    await tester.pumpAndSettle();
    expect(find.text('备份内容'), findsOneWidget);
    expect(find.text('立即备份到服务器'), findsOneWidget);
    await tester.tap(find.text('立即备份到服务器').first);
    await tester.pumpAndSettle();
    expect(find.text('全选'), findsOneWidget);
    expect(find.textContaining('开始备份'), findsOneWidget);

    state.dispose();
  });

  // Desktop: page controls with a page input and a page size.
  testWidgets('Group and player management paginate filtered rows with round avatars',
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const playerAvatar = 'https://example.test/player.png';
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(
        startAuthed: true,
        groups: [
          for (var i = 1; i <= 26; i++)
            {
              'platform': 'onebot_v11',
              'groupId': '${88000000 + i}',
              'name': '分页群-$i',
              'lastActiveAt': '${2000 - i}',
            },
        ],
        players: [
          for (var i = 1; i <= 21; i++)
            {
              'platform': i == 1 ? 'qq_official' : 'milky',
              'userId': '${10000 + i}',
              'nickname': '分页玩家-$i',
              'cmdCount': 100 - i,
              if (i == 1) 'avatarUrl': playerAvatar,
            },
        ],
      ),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await state.initialize(autoProbe: true);
    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    Finder roundPhoto(String url) => find.descendant(
          of: find.byType(ClipOval),
          matching: find.byWidgetPredicate((widget) {
            if (widget is! Image) return false;
            final image = widget.image;
            return image is NetworkImage && image.url == url;
          }),
        );

    final next = find.text('下一页');
    final pageInput = find.byKey(const ValueKey('studio-pagination-input'));
    final search = find.descendant(
      of: find.byType(StudioSearchField),
      matching: find.byType(TextField),
    );
    String pageText() => tester.widget<TextField>(pageInput).controller!.text;
    await tester.tap(find.text('数据管理').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('群组管理').first);
    await tester.pumpAndSettle();
    expect(find.text('/ 2 页'), findsOneWidget);
    expect(pageText(), '1');
    expect(roundPhoto('https://p.qlogo.cn/gh/88000001/88000001/100'),
        findsOneWidget);
    expect(find.text('分页群-26'), findsNothing);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(pageText(), '2');
    expect(find.text('分页群-26'), findsOneWidget);
    expect(find.text('分页群-1'), findsNothing);
    // Jump by typing a page number.
    await tester.enterText(pageInput, '1');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('分页群-1'), findsOneWidget);
    expect(find.text('分页群-26'), findsNothing);
    // Out of range clamps to the last page.
    await tester.enterText(pageInput, '99');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(pageText(), '2');
    expect(find.text('分页群-26'), findsOneWidget);
    // Page size.
    await tester.tap(find.text('20 条/页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50 条/页').last);
    await tester.pumpAndSettle();
    expect(find.text('/ 1 页'), findsOneWidget);
    expect(find.text('分页群-1'), findsOneWidget);
    expect(find.text('分页群-26'), findsOneWidget);
    await tester.enterText(search, '群-26');
    await tester.pumpAndSettle();
    expect(find.text('分页群-26'), findsOneWidget);
    expect(find.text('分页群-1'), findsNothing);

    await tester.tap(find.text('玩家管理').first);
    await tester.pumpAndSettle();
    expect(find.text('/ 2 页'), findsOneWidget);
    expect(roundPhoto(playerAvatar), findsOneWidget);
    expect(find.text('分页玩家-21'), findsNothing);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('分页玩家-21'), findsOneWidget);
    expect(find.text('分页玩家-1'), findsNothing);
    await tester.tap(find.text('上一页'));
    await tester.pumpAndSettle();
    expect(pageText(), '1');
    expect(find.text('分页玩家-1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  // The window's Back closes an open detail layer before leaving the page.
  testWidgets('Desktop caption Back closes the group detail before the page',
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await state.initialize(autoProbe: true);
    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据统计').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据管理').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('群组管理').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('CoC 跑团测试群').first);
    await tester.pumpAndSettle();
    expect(find.text('功能设置'), findsOneWidget);

    // Alt+← runs the same Back as the caption bar's arrow (the caption bar
    // itself is off under flutter test).
    Future<void> back() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
    }

    await back();
    // Back on the group list, not on the page before it.
    expect(find.text('功能设置'), findsNothing);
    expect(find.text('CoC 跑团测试群'), findsWidgets);
    expect(find.byType(StudioFilterToolbar), findsOneWidget);

    await back();
    expect(find.byType(StudioFilterToolbar), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  // Phones: no page controls; the next page loads near the end of the list.
  testWidgets('Phone management lists load more rows while scrolling',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(
        startAuthed: true,
        players: [
          for (var i = 1; i <= 45; i++)
            {
              'platform': 'milky',
              'userId': '${10000 + i}',
              'nickname': '滚动玩家-$i',
              'cmdCount': 100 - i,
            },
        ],
      ),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await state.initialize(autoProbe: true);
    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.byType(AppShell))).go('/players');
    await tester.pumpAndSettle();

    await tester.tap(find.text('玩家列表'));
    await tester.pumpAndSettle();
    expect(find.text('下一页'), findsNothing);
    expect(find.byKey(const ValueKey('studio-pagination-input')), findsNothing);
    expect(find.text('滚动玩家-1'), findsOneWidget);
    expect(find.text('滚动玩家-45'), findsNothing);
    final listScroll = find
        .ancestor(of: find.text('滚动玩家-1'), matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(
      find.text('滚动玩家-45'),
      400,
      scrollable: listScroll,
      maxScrolls: 60,
    );
    await tester.pumpAndSettle();
    expect(find.text('滚动玩家-45'), findsOneWidget);
    expect(find.byType(StudioLoadMoreIndicator), findsNothing); // all loaded
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('CoreApiClient MCP headers include required webui, origin, and 32-hex operation ID',
      () {
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
    );
    final h = api.mcpHeaders(includeOperationId: true);
    expect(h['X-Dice-MCP-Request'], 'webui');
    expect(h['Origin'], 'http://127.0.0.1:18088');
    expect(h['Content-Type'], 'application/json');
    expect(h['X-Dice-MCP-Operation-ID'], matches(RegExp(r'^[0-9a-f]{32}$')));
  });

  testWidgets(
      'Polish round: collapsed rail Settings gear, Log Mode in Basic Settings, Chat Player Info rail & menu settings, WebUI Statistics, StudioCheckbox & Personalization',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1380, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // 1. Collapsed left rail pins System Settings gear at bottom and removes theme icon
    final collapseBtn = find.byIcon(LucideIcons.panelLeftClose);
    expect(collapseBtn, findsOneWidget);
    await tester.tap(collapseBtn.first);
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.settings), findsOneWidget);
    expect(find.byTooltip('切换主题'), findsNothing);
    // Re-expand rail by tapping the collapsed brand logo
    await tester.tap(find.byIcon(LucideIcons.settings));
    await tester.pumpAndSettle();

    // 2. Log Recording Mode moved to 基础设置 (and removed from WebUI 设置)
    await tester.tap(find.text('核心连接').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('WebUI 设置').first);
    await tester.pumpAndSettle();
    expect(find.text('程序运行日志设置'), findsNothing);
    await tester.tap(find.text('基础设置').first);
    await tester.pumpAndSettle();
    expect(find.text('程序运行日志设置'), findsOneWidget);

    // 3. Personalization UI in 界面设置 scales accent color & corner radius live
    await tester.tap(find.text('界面设置').first);
    await tester.pumpAndSettle();
    expect(find.text('主题色'), findsOneWidget);
    expect(find.text('背景图片'), findsOneWidget);
    await state.updatePersonalization(
      state.personalization.copyWith(wallpaperPath: 'test-wallpaper.png'),
    );
    await tester.pumpAndSettle();
    expect(find.text('背景图片透明度'), findsOneWidget);
    expect(find.text('背景图片模糊度'), findsOneWidget);
    expect(find.text('界面不透明度'), findsNothing);
    expect(find.text('磨砂玻璃模糊度'), findsNothing);
    expect(find.text('字号与字体'), findsOneWidget);
    expect(find.text('组件圆滑度'), findsOneWidget);
    await state.updatePersonalization(
      state.personalization.copyWith(
        accentColorValue: 0xFF10B981,
        radiusScale: 1.6,
        fontScale: 1.12,
      ),
    );
    await tester.pumpAndSettle();
    expect(state.personalization.radiusScale, closeTo(1.6, 0.001));
    expect(state.personalization.fontScale, closeTo(1.12, 0.001));

    // 过长文字自动滚动 applies to the whole App at once.
    bool scrolls() => OverflowTextScope.scrollOf(
          tester.element(find.text('过长文字自动滚动')),
        );
    expect(scrolls(), isTrue);
    await tester.ensureVisible(find.text('过长文字自动滚动'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('过长文字自动滚动'));
    await tester.pumpAndSettle();
    expect(state.personalization.scrollLongText, isFalse);
    expect(scrolls(), isFalse);
    await tester.tap(find.text('过长文字自动滚动'));
    await tester.pumpAndSettle();
    expect(scrolls(), isTrue);

    // Close Settings modal
    await tester.tap(find.byIcon(LucideIcons.x).first);
    await tester.pumpAndSettle();

    // Expand left rail again via top brand icon
    await tester.tap(find.byType(DiceNextLogo).first);
    await tester.pumpAndSettle();

    // 4. Files page uses custom StudioCheckbox (zero Material Checkbox giant ripple) & transparent StudioSearchField
    await tester.tap(find.text('数据管理').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('文件管理').first);
    await tester.pumpAndSettle();
    expect(find.byType(StudioCheckbox), findsWidgets);
    expect(find.byType(Checkbox), findsNothing);
    final searchTf = tester.widget<TextField>(
      find.descendant(
        of: find.byType(StudioSearchField).first,
        matching: find.byType(TextField),
      ),
    );
    expect(searchTf.decoration?.filled, isFalse);

    // 5. Statistics page matches WebUI 1:1 sections cleanly with zero overflow
    await tester.tap(find.text('数据统计').first);
    await tester.pumpAndSettle();
    expect(find.text('累计指令数'), findsOneWidget);
    expect(find.text('每日使用趋势'), findsOneWidget);
    expect(find.text('24 小时活跃时段分布'), findsOneWidget);
    expect(find.text('历史在线状态'), findsOneWidget);
    expect(find.text('活跃群组排行'), findsOneWidget);
    expect(find.text('活跃用户排行'), findsOneWidget);

    // 6. Chat page: no AI jump row, no quick-dice in real group room, persistent Player Info right rail, menu-based Player Settings
    await tester.tap(find.text('聊天').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('NPC 扮演'), findsNothing);
    // In sim room, quick dice strip is visible
      await _openGroupPlayground(tester);
    expect(find.text('.r3d6+2'), findsOneWidget);
    // Switch to real group -> quick dice strip disappears
    await tester.tap(find.text('全部').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('CoC 跑团测试群').first);
    await tester.pumpAndSettle();
    expect(find.text('.r3d6+2'), findsNothing);
    // Switch to real player -> persistent right rail switches to 玩家信息
    await tester.tap(find.text('调查员甲').first);
    await tester.pumpAndSettle();
    expect(find.text('玩家信息'), findsOneWidget);
    // Open Player Settings overlay -> multi-level menu rows, ZERO horizontal segmented tabs!
    await tester.tap(find.byIcon(LucideIcons.ellipsis).first);
    await tester.pumpAndSettle();
    expect(find.text('玩家数据'), findsOneWidget);
    expect(find.text('键值'), findsOneWidget);
    expect(find.text('个人信息'), findsNothing);
    // Drill into 人物卡 sub-page
    await tester.tap(find.text('人物卡').first);
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.chevronLeft), findsOneWidget);

    state.dispose();
  });

  testWidgets('An open platform connections page updates to the live adapter status', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Future<void> setLifecycle(AppLifecycleState lifecycle) async {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.lifecycle.name,
        const StringCodec().encodeMessage(lifecycle.toString()),
        (_) {},
      );
      await tester.pump();
    }
    await setLifecycle(AppLifecycleState.resumed);
    var status = 'disconnected';
    var reads = 0;
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/adapters');
        reads++;
        return _okJson([
          {'id': 'official', 'type': 'qq_official', 'name': 'Official bot', 'enabled': true, 'status': status},
        ]);
      }),
    );
    final state = AppState(cookieJar: jar, api: api, ws: CoreWsClient(cookieJar: jar), enableWs: false);
    await state.initialize(autoProbe: false);
    await tester.pumpWidget(_wrapWithApp(state, const Scaffold(body: AdaptersPage())));
    await tester.pumpAndSettle();
    expect(find.text('连接中'), findsOneWidget);

    status = 'connected';
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('已连接'), findsOneWidget);
    expect(find.text('连接中'), findsNothing);

    await setLifecycle(AppLifecycleState.paused);
    final beforePause = reads;
    status = 'timeout';
    await tester.pump(const Duration(seconds: 8));
    expect(reads, beforePause);
    await setLifecycle(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(reads, greaterThan(beforePause));
    expect(find.text('已连接'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('overview columns, transfer rates and customizable persistent shortcuts', (tester) async {
    tester.view.physicalSize = const Size(1050, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088', cookieJar: jar,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/dashboard/stats') {
          return _okJson({'recent_logs': [{'message': 'hidden subtitle'}]});
        }
        expect(request.url.queryParameters['performance'], '1');
        return _okJson({
          'os': 'Linux', 'os_id': 'linux', 'cpu_model': 'Example CPU',
          'cpu_load': 18, 'mem_total_mb': 8192, 'mem_used_mb': 4096, 'mem_load': 50,
          'swap_used_mb': 128, 'swap_total_mb': 512,
          'proc_rss_mb': 84, 'proc_swap_mb': 0, 'net_rx_bps': 2048,
          'net_tx_bps': 0, 'disk_read_bps': 1048576, 'disk_write_bps': 800,
          'history': {
            'samples': [[100, 18, 50]],
            'resources': [{'t': 100, 'swap_used_mb': 128, 'swap_total_mb': 512}],
          },
        });
      }),
    );
    final state = AppState(cookieJar: jar, api: api, ws: CoreWsClient(cookieJar: jar), enableWs: false);
    await state.initialize(autoProbe: false);
    addTearDown(state.dispose);
    Future<void> showDashboard() async {
      await tester.pumpWidget(_wrapWithApp(state, const Scaffold(body: DashboardPage())));
      await tester.pumpAndSettle();
    }
    await showDashboard();
    final titles = ['服务器信息', '核心与 App 信息', '常用操作'];
    final positions = [for (final title in titles) tester.getTopLeft(find.text(title))];
    expect(positions[0].dy, positions[1].dy);
    expect(positions[0].dx, lessThan(positions[1].dx));
    expect(positions[2].dy, greaterThan(tester.getBottomLeft(find.text('网络流量')).dy));
    final buttons = [
      for (final path in ['/runtime-logs', '/statistics', '/adapters', '/logs'])
        tester.getTopLeft(find.byKey(ValueKey('dashboard-action-$path'))),
    ];
    expect(buttons.map((point) => point.dy).toSet(), hasLength(1));
    expect(buttons.first.dy, greaterThan(positions[2].dy));
    expect(buttons.last.dx, greaterThan(positions[1].dx));
    expect(find.text('hidden subtitle'), findsNothing);
    for (final value in ['84 MiB', '0 MiB', 'Swap  128 MB / 512 MB', '读取 1 MiB/s', '接收 2 KiB/s', '发送 0 B/s']) {
      expect(find.text(value, findRichText: true), findsOneWidget);
    }
    final edit = find.byKey(const ValueKey('dashboard-customize'));
    Finder choice(String path, IconData icon) => find.descendant(
      of: find.byKey(ValueKey('shortcut-choice-$path')), matching: find.byIcon(icon));
    Future<void> tap(Finder button) async {
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    await tap(edit);
    await tap(choice('/statistics', LucideIcons.chevronUp));
    await tap(choice('/logs', LucideIcons.minus));
    await tap(choice('/chat', LucideIcons.plus));
    await tap(find.text('保存'));
    expect(state.dashboardActions, ['/statistics', '/runtime-logs', '/adapters', '/chat']);
    await tester.pumpWidget(const SizedBox.shrink());
    await showDashboard();
    expect(find.byKey(const ValueKey('dashboard-action-/logs')), findsNothing);
    expect(find.byKey(const ValueKey('dashboard-action-/chat')), findsOneWidget);
    await tap(edit);
    expect(find.text('4 / 8'), findsOneWidget);
    for (final path in ['/extensions', '/modules', '/rules', '/decks']) {
      await tap(choice(path, LucideIcons.plus));
    }
    expect(find.text('8 / 8'), findsOneWidget);
    final ninth = choice('/replies', LucideIcons.plus);
    final add = find.ancestor(of: ninth, matching: find.byType(V2Button));
    expect(tester.widget<V2Button>(add).onPressed, isNull);
    await tester.scrollUntilVisible(
      choice('/modules', LucideIcons.minus), -96,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).last,
    );
    await tap(choice('/modules', LucideIcons.minus));
    expect(find.text('7 / 8'), findsOneWidget);
    await tester.scrollUntilVisible(
      ninth, 96,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).last,
    );
    await tap(ninth);
    await tap(find.text('保存'));
    expect(state.dashboardActions, hasLength(8));
    expect(state.dashboardActions!.last, '/replies');
    expect(await state.saveDashboardActions([...state.dashboardActions!, '/modules']), isFalse);
    expect(state.dashboardActions, hasLength(8));
    expect(find.byKey(const ValueKey('dashboard-action-/modules')), findsNothing);
    await tap(edit);
    await tap(find.text('恢复默认'));
    await tap(find.text('保存'));
    expect(find.byKey(const ValueKey('dashboard-action-/logs')), findsOneWidget);
    for (final w in [776.0, 720.0, 640.0, 390.0, 320.0]) {
      tester.view.physicalSize = Size(w, 800);
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (width, dark) in [(1000.0, false), (390.0, true)]) {
    testWidgets('About collects the tool pages and the project introduction at width $width', (tester) async {
      tester.view.physicalSize = Size(width, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(paths, (call) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
      final desktop = width > 700;
      final jar = PersistentCookieJar();
      final state = AppState(
        cookieJar: jar,
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
        api: CoreApiClient(
          baseUrl: 'http://127.0.0.1:18088', cookieJar: jar,
          httpClient: _createFullP0MockClient(startAuthed: true),
        ),
      );
      await state.initialize(autoProbe: false);
      addTearDown(state.dispose);
      if (dark) await state.setThemeMode(ThemeMode.dark);
      Future<void> open(String? section) async {
        await tester.pumpWidget(_wrapWithApp(state, Scaffold(
          body: SettingsPage(key: UniqueKey(), initialSection: section, inModal: desktop),
        )));
        await tester.pumpAndSettle();
      }
      const tools = ['软件更新', '性能统计', '存储管理', '诊断信息', '意见反馈'];

      // The settings index / sidebar no longer lists them.
      await open(desktop ? 'basic' : null);
      for (final tool in tools) {
        expect(find.text(tool), findsNothing, reason: tool);
      }

      await open('about');
      for (final gone in ['当前版本', '编译时间', '后端框架', '客户端框架', '项目文档', 'NapCat']) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      final tops = [for (final tool in [...tools, '项目介绍']) tester.getTopLeft(find.text(tool)).dy];
      expect(tops, orderedEquals([...tops]..sort()));
      for (final (tool, page) in [
        ('性能统计', PerformanceView), ('存储管理', StorageView),
        ('诊断信息', ClientErrorLogsView), ('意见反馈', FeedbackView),
        ('软件更新', UpdateSettingsView),
      ]) {
        await tester.ensureVisible(find.text(tool));
        await tester.pumpAndSettle();
        await tester.tap(find.text(tool));
        await tester.pumpAndSettle();
        expect(find.byType(page), findsOneWidget, reason: tool);
        await tester.tap(find.byIcon(LucideIcons.chevronLeft).last);
        await tester.pumpAndSettle();
        expect(find.byType(page), findsNothing, reason: tool);
        expect(find.byType(AboutScrollHost), findsOneWidget);
      }

      await tester.ensureVisible(find.text('项目介绍'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('项目介绍'));
      await tester.pumpAndSettle();
      expect(find.text('项目文档'), findsOneWidget);
      for (final group in ['后端', '脚本与骰点引擎', '前端', '客户端', '客户端原生层', '构建与测试']) {
        expect(find.descendant(of: find.byType(ProjectIntroView), matching: find.text(group)), findsOneWidget, reason: group);
      }
      expect(find.textContaining('Drogon'), findsOneWidget);
      expect(find.textContaining('go_router'), findsOneWidget);
      double y(String name) => tester.getTopLeft(find.descendant(
        of: find.byType(ProjectIntroView), matching: find.text(name)).first).dy;
      expect(y('CatOfficial'), lessThan(y('Dice!')));
      for (final (code, opening) in [('zh-Hant', '自架骰子機器人'), ('ja', 'ダイスボット')]) {
        await state.setLanguageCode(code);
        await tester.pumpAndSettle();
        expect(find.textContaining(opening, findRichText: true), findsOneWidget, reason: code);
      }
      await state.setLanguageCode('zh-Hans');
      await tester.pumpAndSettle();
      expect(y('Dice!'), lessThan(y('SnowLuma')));

      // A direct link opens the page itself. Desktop returns to About, whose
      // sidebar entry stays selected; a phone leaves settings the way it came.
      await open('performance');
      expect(find.byType(PerformanceView), findsOneWidget);
      if (desktop) {
        await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
        await tester.pumpAndSettle();
        expect(find.byType(PerformanceView), findsNothing);
        expect(find.byType(AboutScrollHost), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('hardware information opens as the second settings level', (tester) async {
    tester.view.physicalSize = const Size(390, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088', cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final state = AppState(cookieJar: jar, api: api, ws: CoreWsClient(cookieJar: jar), enableWs: false);
    await state.initialize(autoProbe: false);
    addTearDown(state.dispose);
    await tester.pumpWidget(_wrapWithApp(state,
      const Scaffold(body: SettingsPage(initialSection: 'performance'))));
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.circleHelp), findsNothing);
    final refresh = find.text('刷新');
    final hardware = find.text('硬件信息');
    final download = find.text('下载性能记录');
    expect(tester.getTopLeft(refresh).dy, lessThan(tester.getTopLeft(hardware).dy));
    expect(tester.getTopLeft(hardware).dy, lessThan(tester.getTopLeft(download).dy));
    expect(tester.getTopLeft(download).dy, lessThan(tester.getTopLeft(find.textContaining('每 5 秒采样一次')).dy));
    await tester.ensureVisible(hardware);
    await tester.pumpAndSettle();
    await tester.tap(find.text('硬件信息'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Apple Silicon'), findsOneWidget);
    expect(find.text('Macintosh HD'), findsOneWidget);
    expect(find.text('Apple SSD'), findsOneWidget);
    expect(find.text('3200 MHz'), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).last);
    await tester.pumpAndSettle();
    expect(find.text('Apple Silicon'), findsNothing);
    expect(find.text('硬件信息'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Dashboard disk capacity wraps at 130% and stays inline when space permits', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: _createFullP0MockClient(startAuthed: true),
      ),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await state.initialize(autoProbe: true);
    await state.updatePersonalization(state.personalization.copyWith(fontScale: 1.30));
    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    final disk = find.byTooltip('/ · Macintosh HD · Apple SSD');
    final capacity = find.text('200 / 500 GB · 40%');
    expect(tester.getTopLeft(capacity).dy, greaterThan(tester.getBottomLeft(disk).dy));
    expect(tester.renderObject<RenderParagraph>(capacity).didExceedMaxLines, isFalse);

    tester.view.physicalSize = const Size(1920, 1080);
    await tester.pumpAndSettle();
    expect(tester.getCenter(capacity).dy, closeTo(tester.getCenter(disk).dy, 1));
    expect(tester.getTopLeft(capacity).dx, greaterThan(tester.getTopRight(disk).dx));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Narrow server card keeps hardware details visible during chart hover', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async => switch (request.url.path) {
        '/api/dashboard/stats' => _okJson({}),
        '/api/system/sysinfo' => _okJson({
          'os': 'Android 14',
          'os_id': 'android',
          'cpu_model': 'Snapdragon 8+ Gen 1',
          'cpu_cores': 8,
          'cpu_mhz': 3187,
          'cpu_load': 19,
          'mem_used_mb': 5079,
          'mem_total_mb': 11195,
          'mem_load': 45,
          'mem_speed_mhz': 4800,
          'disks': [{
            'mount': '/data/data/zone.dice.dicenext',
            'total_gb': 223,
            'used_gb': 55,
            'load': 24,
          }],
          'history': {
            'samples': [[1796428800, 10, 42], [1796428805, 19, 45]],
          },
        }),
        _ => http.Response('{}', 404),
      }),
    );
    final state = AppState(
      cookieJar: jar, api: api, ws: CoreWsClient(cookieJar: jar), enableWs: false,
    );
    await state.initialize(autoProbe: false);
    await tester.pumpWidget(_wrapWithApp(state, const Scaffold(body: DashboardPage())));
    await tester.pumpAndSettle();

    final cpu = find.byKey(const ValueKey('dashboard-cpu-meter'));
    final memory = find.byKey(const ValueKey('dashboard-memory-meter'));
    expect(tester.getTopLeft(cpu).dy, tester.getTopLeft(memory).dy);
    expect(tester.getTopLeft(memory).dx, greaterThan(tester.getTopRight(cpu).dx));
    expect(tester.getTopLeft(find.text('数据所在分区')).dy, greaterThan(tester.getBottomLeft(memory).dy));

    final cpuDetail = find.text('Snapdragon 8+ Gen 1 · 8 物理核 · 8 逻辑核 · 3.19 GHz');
    expect(find.text('硬盘 I/O'), findsNothing);
    expect(find.text('网络流量'), findsNothing);
    expect(find.text('核心交换空间'), findsNothing);
    expect(find.text('Swap  —'), findsNothing);
    final memoryDetail = find.text('5.0 GB / 10.9 GB · 4800 MHz');
    final chart = find.descendant(
      of: cpu,
      matching: find.byWidgetPredicate((widget) => widget is MouseRegion && widget.onHover != null),
    );
    expect(tester.getSize(chart).height, 20);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(cpu));
    await mouse.moveTo(tester.getCenter(chart));
    await tester.pump();
    expect(find.textContaining(RegExp(r'\d\d:\d\d:\d\d · 10%')), findsOneWidget);
    expect(cpuDetail, findsOneWidget);
    expect(memoryDetail, findsOneWidget);
    expect(find.descendant(of: cpu, matching: find.text('19%')), findsOneWidget);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets(
      'Android device regression: drawer easy close without bottom bar lift, non-blanking 4-tab bar, N+2 system back, chat pop direction, built-in font & multi-level AI/Extensions',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // 1. Default built-in cross-platform HeiTi is HarmonyOS Sans SC (DiceNextSans),
    //    and BrandWordmark stays permanently locked to DiceNextBrand (DM Sans SemiBold 600)
    //    even when the user switches UI font presets!
    expect(const PersonalizationConfig().fontPreset, 'builtin');
    expect(AppTheme.light().textTheme.bodyMedium?.fontFamily, kBuiltInFontFamily);
    expect(
      AppTheme.light(const PersonalizationConfig(fontPreset: 'mono'))
          .textTheme
          .bodyMedium
          ?.fontFamily,
      isNot(kBuiltInFontFamily),
    );

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    final wordmarkText = tester.widget<Text>(
      find.descendant(
        of: find.byType(BrandWordmark).first,
        matching: find.byType(Text),
      ),
    );
    expect(wordmarkText.textSpan?.style?.fontFamily, kBrandWordmarkFontFamily);
    expect(wordmarkText.textSpan?.style?.fontWeight, FontWeight.w600);
    expect(wordmarkText.textScaler, TextScaler.noScaling);
    await state.updatePersonalization(
      state.personalization.copyWith(fontPreset: 'serif'),
    );
    await tester.pumpAndSettle();
    final wordmarkAfterSerif = tester.widget<Text>(
      find.descendant(
        of: find.byType(BrandWordmark).first,
        matching: find.byType(Text),
      ),
    );
    expect(
      wordmarkAfterSerif.textSpan?.style?.fontFamily,
      kBrandWordmarkFontFamily,
    );
    await state.updatePersonalization(
      state.personalization.copyWith(fontPreset: 'builtin'),
    );
    await tester.pumpAndSettle();

    // 2. Opening Drawer must NEVER lift or scale the floating bottom bar
    final bottomBarFinder = find.byKey(const ValueKey('mobile-persistent-bottom-bar'));
    expect(bottomBarFinder, findsOneWidget);
    final bottomBarYClosed = tester.getTopLeft(bottomBarFinder).dy;

    await tester.tap(find.byKey(const ValueKey('mobile-drawer-trigger')));
    await tester.pumpAndSettle();
    final bottomBarYOpen = tester.getTopLeft(bottomBarFinder).dy;
    expect(
      (bottomBarYOpen - bottomBarYClosed).abs(),
      lessThan(0.5),
      reason: 'Opening Drawer must not scale or lift the 4-tab bottom bar',
    );

    final drawer = find.byType(Drawer);
    final dataGroup = find.descendant(of: drawer, matching: find.text('数据管理'));
    final groups = find.descendant(of: drawer, matching: find.text('群组管理'));
    // Narrow Drawer lists modules only (no inline sub-tree expansion inside Drawer)
    expect(dataGroup, findsOneWidget);
    expect(groups, findsNothing);

    // 3. Closing Drawer only requires a short leftward drag/flick (~90px), NOT all the way to left edge
    await tester.flingFrom(const Offset(260, 400), const Offset(-90, 0), 500);
    await tester.pumpAndSettle();
    // Drawer panel should now be completely closed and unmounted!
    expect(find.byType(Drawer), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mobile-drawer-trigger')));
    await tester.pumpAndSettle();
    expect(groups, findsNothing);
    await tester.tap(dataGroup);
    await tester.pumpAndSettle();
    expect(find.byType(DataHubPage), findsOneWidget);
    expect(find.text('群组管理'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // Popping a drawer-launched page re-opens Drawer cleanly; close it to reach tabs.
    if (find.byType(Drawer).evaluate().isNotEmpty) {
      await tester.flingFrom(const Offset(260, 400), const Offset(-90, 0), 500);
      await tester.pumpAndSettle();
    }

    // 4. Switching all 4 primary bottom tabs NEVER hides or blanks the bottom bar mid-transition
    double effectiveOpacity(Finder finder) {
      if (finder.evaluate().isEmpty) return 0.0;
      double op = 1.0;
      finder.evaluate().first.visitAncestorElements((anc) {
        final w = anc.widget;
        if (w is FadeTransition) op *= w.opacity.value;
        return true;
      });
      return op;
    }

    for (final tabLabel in ['控制', '聊天', '日志', '概览']) {
      await tester.tap(
        find.descendant(of: bottomBarFinder, matching: find.text(tabLabel)),
      );
      for (final ms in [40, 80, 120]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(bottomBarFinder, findsOneWidget);
        expect(
          effectiveOpacity(bottomBarFinder),
          closeTo(1.0, 0.001),
          reason: 'Bottom bar must remain 100% opaque while switching to $tabLabel',
        );
      }
      await tester.pumpAndSettle();
    }

    // 5. Android/Xiaomi system back (handlePopRoute) on N+2 Settings pops ONE level at a time
    await tester.tap(find.byKey(const ValueKey('mobile-drawer-trigger')));
    await tester.pumpAndSettle();
    await _tapDrawerItem(tester, '系统设置');
    await tester.tap(find.text('功能设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加审批').first);
    await tester.pumpAndSettle();
    expect(find.text('添加审批'), findsWidgets);

    // System back #1: N+2 (添加审批) -> N+1 (功能设置)
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('功能设置'), findsWidgets);
    expect(find.text('骰主'), findsOneWidget);

    // System back #2: N+1 (功能设置) -> Settings Index
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('核心连接'), findsOneWidget);

    // System back #3: Settings Index -> pops /settings, reveals ALREADY-OPEN Drawer!
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);

    // System back #4: closes Drawer cleanly
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);

    // 6. Narrow Chat room back slides chat room OUT to the right (never slides contacts in from right!)
    await tester.tap(
      find.descendant(of: bottomBarFinder, matching: find.text('聊天')),
    );
    await tester.pumpAndSettle();
    final conversationFilters = find.byKey(const ValueKey('chat-conversation-filters'));
    expect(tester.widget<StudioSegmentedControl<String>>(conversationFilters).value, 'active');
    await tester.tap(find.text('全部').first);
    await tester.pumpAndSettle();
    expect(tester.widget<StudioSegmentedControl<String>>(conversationFilters).value, 'all');
    expect(
      find.descendant(
        of: conversationFilters,
        matching: find.text('测试台'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('CoC 跑团测试群').first);
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.ellipsis), findsOneWidget);
    expect(bottomBarFinder, findsNothing);

    // Record resting X of chat room header action button, tap '<', then advance 2 frames (start + 90ms)
    final restingEllipsisX =
        tester.getTopLeft(find.byIcon(LucideIcons.ellipsis)).dx;
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final roomEllipsisX =
        tester.getTopLeft(find.byIcon(LucideIcons.ellipsis)).dx;
    expect(
      roomEllipsisX,
      greaterThan(restingEllipsisX + 100),
      reason: 'Exiting chat room must slide OUT to the right',
    );
    await tester.pumpAndSettle();
    expect(find.text('CoC 跑团测试群'), findsOneWidget);
    expect(bottomBarFinder, findsOneWidget);

    // 7. Multi-level Settings-styled AI page & Extensions drill-down + Android system back
    await tester.tap(
      find.descendant(of: bottomBarFinder, matching: find.text('控制')),
    );
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(80, 320), const Offset(230, 0));
    await tester.pumpAndSettle();
    await _tapDrawerItem(tester, '人工智能');
    expect(find.text('模型与路由'), findsOneWidget);
    expect(find.text('对话设置'), findsOneWidget);

    // Push level-1 category inside AI Settings, then system back pops ONLY back to AI index
    await tester.tap(find.text('服务提供商').first);
    await tester.pumpAndSettle();
    expect(find.text('添加提供商'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('对话设置'), findsOneWidget);
    // System back reveals the drawer above the original 控制 tab.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);

    // Check Replies Settings multi-level layout
    await _tapDrawerItem(tester, '高级回复');
    expect(find.text('自定义回复'), findsOneWidget);
    expect(find.text('触发匹配测试器'), findsOneWidget);
    await tester.tap(find.text('触发匹配测试器').first);
    await tester.pumpAndSettle();
    expect(find.text('因果规则'), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(Drawer), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('扩展管理'));
    await tester.pumpAndSettle();
    expect(find.byType(ExtensionsHubPage), findsOneWidget);

    // Narrow screens put page actions in the top-right corner of the bar
    // as bare icons, not in a bar of their own; the title stays centred.
    void expectSectionActions(String category, List<String> labels) {
      final bar = find.byType(StudioSubPageBar);
      expect(bar, findsOneWidget);
      final barRect = tester.getRect(bar);
      for (final label in labels) {
        expect(find.widgetWithText(StudioGroupedRow, label), findsNothing);
        final icon = find.descendant(of: bar, matching: find.byTooltip(label));
        expect(icon, findsOneWidget, reason: label);
        expect(tester.getRect(icon).center.dx, greaterThan(barRect.center.dx));
        expect(tester.getRect(icon).center.dy, barRect.center.dy);
      }
      final title = find.descendant(of: bar, matching: find.text(category));
      expect(tester.getRect(title).center.dx,
          moreOrLessEquals(barRect.center.dx, epsilon: 0.5));
    }

    for (final (page, category, actions) in [
      ('插件', 'Lua 模组', ['上传 Lua', '重新加载']),
      ('规则', '规则包', ['导入规则']),
      ('指令列表', '指令表', ['导出文案']),
      ('帮助文档', '自定义帮助文档', ['导入 .md 文件', '新增帮助文档']),
    ]) {
      if (page == '指令列表' || page == '帮助文档') {
        // The drawer opens over tabs only; leave 扩展管理 first.
        if (find.byType(ExtensionsHubPage).evaluate().isNotEmpty) {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        if (find.byType(Drawer).evaluate().isEmpty) {
          await tester.dragFrom(const Offset(80, 320), const Offset(230, 0));
          await tester.pumpAndSettle();
        }
        await _tapDrawerItem(tester, page);
      } else {
        await tester.tap(find.text(page).first);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text(category));
      await tester.pumpAndSettle();
      expectSectionActions(category, actions);
      if (page == '指令列表') {
        final search = find.byType(StudioSearchField);
        final language = find.widgetWithText(StudioGroupedRow, '语言作用域');
        expect(tester.getSize(search).height, studioControlHeight);
        expect(tester.getSize(language).height, studioSettingRowHeight);
        expect(tester.widget<StudioGroupedRow>(language).value, '简体中文');
        await tester.enterText(
          find.descendant(of: search, matching: find.byType(TextField)),
          '.sample',
        );
        await tester.tap(language);
        await tester.pumpAndSettle();
        expect(find.byType(StudioSettingsChoicePage<String>), findsOneWidget);
        expect(find.byIcon(LucideIcons.check), findsOneWidget);
        await tester.tap(find.text('English'));
        await tester.pumpAndSettle();
        expect(find.byType(StudioSettingsChoicePage<String>), findsNothing);
        expect(tester.widget<StudioGroupedRow>(language).value, 'English');
        expect(tester.widget<StudioSearchField>(search).controller.text, '.sample');
        expect(find.text('.sample · Sample roll'), findsOneWidget);
        final scope = find.widgetWithText(StudioGroupedRow, '人格作用域');
        expect(tester.widget<StudioGroupedRow>(scope).value, '默认（全局）');
        await tester.tap(scope);
        await tester.pumpAndSettle();
        await tester.tap(find.text('测试人设'));
        await tester.pumpAndSettle();
        expect(tester.widget<StudioGroupedRow>(scope).value, '测试人设');
        await tester.tap(find.text('.sample · Sample roll'));
        await tester.pumpAndSettle();
        expect(find.text(_personaReply), findsOneWidget);
        await tester.tap(find.text(_sampleReplyKey));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('template-variant-text-0')),
          '修改后的人设回复',
        );
        final saveTpl = find.text('保存文案模板');
        await tester.ensureVisible(saveTpl);
        await tester.tap(saveTpl);
        await tester.pumpAndSettle();
        expect(find.text('修改后的人设回复'), findsOneWidget);
        await tester.tap(find.text(_sampleReplyKey));
        await tester.pumpAndSettle();
        final resetTpl = find.text('恢复继承文案');
        await tester.ensureVisible(resetTpl);
        await tester.tap(resetTpl);
        await tester.pumpAndSettle();
        expect(find.text(_baseReply), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('人格管理'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('新建人格'));
        await tester.pumpAndSettle();
        expect(find.byType(StudioSettingsFormPage), findsOneWidget);
        // Narrow: saved from the text-less icon in the bar.
        expect(find.text('创建人格'), findsNothing);
        final saveIcon = find.byTooltip('保存').last;
        await tester.tap(saveIcon);
        await tester.pumpAndSettle();
        expect(find.text('请输入人格名称'), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byType(StudioSettingsFormPage),
            matching: find.byType(TextField),
          ).first,
          '窄屏新建人设',
        );
        await tester.tap(find.byTooltip('保存').last);
        await tester.pumpAndSettle();
        expect(find.byType(StudioSettingsFormPage), findsNothing);
        expect(find.text('窄屏新建人设'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(tester.widget<StudioGroupedRow>(scope).value, '测试人设');
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    expect(find.byType(Drawer), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('扩展管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('牌堆').first);
    await tester.pumpAndSettle();
    expect(find.text('自定义'), findsOneWidget);
    expect(find.text('内置'), findsOneWidget);
    expect(find.text('新建牌堆'), findsNothing);
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    // Three actions: the primary one stays, the rest fold into "more".
    expectSectionActions('自定义', ['新建牌堆文件', '更多操作']);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('导入'), findsOneWidget);
    expect(find.text('重新加载'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('新建牌堆文件'));
    await tester.pumpAndSettle();
    expect(find.text('新建牌堆文件'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expectSectionActions('自定义', ['新建牌堆文件', '更多操作']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('内置'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ExtensionsHubPage), findsOneWidget);
    expect(find.text('高级回复'), findsNothing);

    state.dispose();
  });

  testWidgets('Android tablet keeps the status bar clear and opens settings in the workspace',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding =
        const FakeViewPadding(top: 48, right: 0, bottom: 24, left: 0);
    tester.view.viewPadding =
        const FakeViewPadding(top: 48, right: 0, bottom: 24, left: 0);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);

    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: _createFullP0MockClient(startAuthed: true),
      ),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    await state.initialize(autoProbe: true);
    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    final rail = find.byKey(const ValueKey('touch-status-gap'));
    final workspace = find.byKey(const ValueKey('touch-workspace-surface'));
    expect(tester.widget<Padding>(rail).padding, const EdgeInsets.only(top: 48, bottom: 24));
    expect(tester.getTopLeft(rail).dy, 0);
    expect(tester.getTopLeft(workspace).dy, 56);
    expect(tester.getBottomRight(workspace).dy, 800 - 24 - 8);
    final clip = tester.widget<ClipRRect>(
      find.ancestor(of: workspace, matching: find.byType(ClipRRect)).first,
    );
    final corners = clip.borderRadius.resolve(TextDirection.ltr);
    expect(corners.topLeft.x, greaterThan(0));
    expect(corners.topLeft, corners.bottomLeft);
    expect(corners.topRight, corners.bottomRight);
    expect(tester.getTopLeft(find.byType(BrandWordmark).first).dy, greaterThanOrEqualTo(48));

    await tester.tap(find.text('系统设置').first);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('运行概览'), findsWidgets);
    expect(find.text('核心连接'), findsOneWidget);
    expect(find.text('开机自启动'), findsNothing);

    await tester.tap(find.text('基础设置').first);
    await tester.pumpAndSettle();
    expect(find.text('开机自启动'), findsOneWidget);
    expect(find.text('运行概览'), findsWidgets);

    // Switching routes and rotating to a shorter screen must keep the
    // rounded top edge below the status bar, without double padding.
    tester.view.physicalSize = const Size(960, 480);
    tester.view.padding = tester.view.viewPadding =
        const FakeViewPadding(top: 24, left: 32, right: 16, bottom: 12);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(workspace).dy, 32);
    expect(tester.getBottomRight(workspace), const Offset(936, 460));
    expect(tester.widget<Padding>(rail).padding,
        const EdgeInsets.only(top: 24, left: 32, bottom: 12));
    expect(tester.takeException(), isNull);

    state.dispose();
  });

  testWidgets('Playground tab lists group and user test rooms and names the search field',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: _createFullP0MockClient(startAuthed: true),
      ),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    await state.initialize(autoProbe: true);
    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('聊天').first);
    await tester.pumpAndSettle();

    final search = find.byKey(const ValueKey('chat-conversation-search'));
    expect(tester.widget<TextField>(search).decoration?.hintText, '搜索群聊或用户…');
    final searchIcon = find.descendant(
      of: find.byKey(const ValueKey('chat-conversation-search-bar')),
      matching: find.byIcon(LucideIcons.search),
    );
    expect(
      tester.getCenter(search).dy,
      closeTo(tester.getCenter(searchIcon).dy, 1),
    );

    final filters = find.byKey(const ValueKey('chat-conversation-filters'));
    await tester.tap(find.descendant(of: filters, matching: find.text('测试台')));
    await tester.pumpAndSettle();
    expect(find.text('群测试'), findsOneWidget);
    expect(find.text('用户测试'), findsOneWidget);

    await tester.tap(find.text('用户测试'));
    await tester.pumpAndSettle();
    expect(find.text('用户测试'), findsWidgets);

    state.dispose();
  });

  testWidgets(
      'Settings preserves scroll position on back, collapses Data menu by default, hides narrow Switch Core, and confirms Quit App',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 620);
    tester.view.devicePixelRatio = 1.0;
    var quitCalls = 0;
    BundledCoreHost.instance.debugQuitter = () async {
      quitCalls++;
    };
    addTearDown(() {
      BundledCoreHost.instance.resetForTesting();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // Open mobile drawer: Data Management starts collapsed by default
    await tester.tap(find.byKey(const ValueKey('mobile-drawer-trigger')));
    await tester.pumpAndSettle();
    expect(find.text('数据管理'), findsOneWidget);
    expect(find.text('群组管理'), findsNothing);

    // Go to System Settings
    await _tapDrawerItem(tester, '系统设置');

    // Narrow-screen Settings index must NOT show duplicate 切换核心 row
    expect(find.text('切换核心'), findsNothing);
    expect(find.text('核心连接'), findsOneWidget);

    // Scroll System Settings index down to the bottom
    final indexScroll = find.byKey(
      const PageStorageKey<String>('settings-mobile-index'),
    );
    expect(indexScroll, findsOneWidget);
    await tester.drag(indexScroll, const Offset(0, -420));
    await tester.pumpAndSettle();
    final savedIndexOffset =
        tester.state<ScrollableState>(
          find.descendant(of: indexScroll, matching: find.byType(Scrollable)),
        ).position.pixels;
    expect(savedIndexOffset, greaterThan(80));

    // 关于项目 -> 性能统计, then return -> Index scroll offset must stay preserved!
    await tester.tap(find.text('关于项目').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('性能统计').first);
    await tester.pumpAndSettle();
    final perfScroll = find.byKey(
      const PageStorageKey<String>('settings-mobile-sub:sub-1'),
    );
    expect(perfScroll, findsOneWidget);
    await tester.drag(perfScroll, const Offset(0, -320));
    await tester.pumpAndSettle();
    final savedPerfOffset =
        tester.state<ScrollableState>(
          find.descendant(of: perfScroll, matching: find.byType(Scrollable)),
        ).position.pixels;
    expect(savedPerfOffset, greaterThan(80));

    // Drill into 硬件信息 and pop back -> Performance page keeps its scroll position!
    await tester.ensureVisible(find.text('硬件信息').first);
    await tester.pumpAndSettle();
    final beforeHardwareOffset =
        tester.state<ScrollableState>(
          find.descendant(of: perfScroll, matching: find.byType(Scrollable)),
        ).position.pixels;
    expect(beforeHardwareOffset, greaterThan(80));
    await tester.tap(find.text('硬件信息').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).last);
    await tester.pumpAndSettle();
    final restoredPerfOffset =
        tester.state<ScrollableState>(
          find.descendant(of: perfScroll, matching: find.byType(Scrollable)),
        ).position.pixels;
    expect(restoredPerfOffset, closeTo(beforeHardwareOffset, 1.0));

    // Pop back through 关于项目 to Settings Index -> Index keeps its scroll position!
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).last);
    await tester.pumpAndSettle();
    expect(find.byType(AboutScrollHost), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).last);
    await tester.pumpAndSettle();
    final restoredIndexOffset =
        tester.state<ScrollableState>(
          find.descendant(of: indexScroll, matching: find.byType(Scrollable)),
        ).position.pixels;
    expect(restoredIndexOffset, closeTo(savedIndexOffset, 1.0));

    // Tap 退出程序 -> enters secondary confirmation page without quitting immediately
    expect(find.text('退出程序'), findsOneWidget);
    await tester.ensureVisible(find.text('退出程序').first);
    await tester.pumpAndSettle();
    final quitRowOffset =
        tester.state<ScrollableState>(
          find.descendant(of: indexScroll, matching: find.byType(Scrollable)),
        ).position.pixels;
    await tester.tap(find.text('退出程序').first);
    await tester.pumpAndSettle();
    expect(quitCalls, 0);
    expect(find.text('确认退出 Dice!Next'), findsOneWidget);
    expect(find.text('确认退出程序'), findsOneWidget);

    // Cancel returns cleanly to Settings Index at the same scroll position
    await tester.tap(find.text('取消').first);
    await tester.pumpAndSettle();
    expect(quitCalls, 0);
    final afterCancelOffset =
        tester.state<ScrollableState>(
          find.descendant(of: indexScroll, matching: find.byType(Scrollable)),
        ).position.pixels;
    expect(afterCancelOffset, closeTo(quitRowOffset, 1.0));

    // Confirm triggers BundledCoreHost.quitApp()
    await tester.tap(find.text('退出程序').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认退出程序').first);
    await tester.pumpAndSettle();
    expect(quitCalls, 1);

    // 退出登录 on the same page returns to the login screen without quitting
    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    expect(state.authStatus?.authed, isFalse);
    expect(find.byType(SettingsPage), findsNothing);
    expect(quitCalls, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('Desktop Settings bottom Quit App opens confirmation pane and cancels back',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    var quitCalls = 0;
    BundledCoreHost.instance.debugQuitter = () async {
      quitCalls++;
    };
    addTearDown(() {
      BundledCoreHost.instance.resetForTesting();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: _createFullP0MockClient(startAuthed: true),
    );
    final ws = CoreWsClient(cookieJar: jar);
    final state = AppState(cookieJar: jar, api: api, ws: ws, enableWs: false);
    await state.initialize(autoProbe: true);

    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();

    // Data Management menu starts collapsed by default on desktop rail too
    expect(find.text('数据管理'), findsOneWidget);
    expect(find.text('群组管理'), findsNothing);

    await tester.tap(find.text('系统设置').first);
    await tester.pumpAndSettle();
    final sidebarScroll = find.byKey(
      const PageStorageKey<String>('settings-desktop-sidebar'),
    );
    await tester.drag(sidebarScroll, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('退出程序'), findsOneWidget);

    await tester.tap(find.text('退出程序').first);
    await tester.pumpAndSettle();
    expect(quitCalls, 0);
    expect(find.text('确认退出 Dice!Next'), findsOneWidget);
    expect(find.text('退出登录'), findsNothing);

    // Cancel returns to the previous settings section
    await tester.tap(find.text('取消').first);
    await tester.pumpAndSettle();
    expect(find.text('确认退出 Dice!Next'), findsNothing);
    expect(quitCalls, 0);

    // Re-open and confirm quits cleanly
    await tester.tap(find.text('退出程序').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认退出程序').first);
    await tester.pumpAndSettle();
    expect(quitCalls, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  for (final (platform, width) in [(TargetPlatform.android, 390.0), (TargetPlatform.windows, 1280.0), (TargetPlatform.windows, 700.0)]) {
    for (final dark in [false, true]) {
    testWidgets('Cards and soft controls stand out from the canvas: ${platform.name} $width dark=$dark', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final jar = PersistentCookieJar();
      final state = AppState(
        cookieJar: jar,
        api: CoreApiClient(baseUrl: 'http://127.0.0.1:18088', cookieJar: jar,
            httpClient: _createFullP0MockClient(startAuthed: true)),
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
      );
      addTearDown(state.dispose);
      await state.initialize(autoProbe: true);
      if (dark) {
        await state.setThemeMode(ThemeMode.dark);
      } else {
        await state.setThemeMode(ThemeMode.light);
      }
      await tester.pumpWidget(DiceNextApp(appState: state));
      for (var k = 0; k < 8; k++) { await tester.pump(const Duration(milliseconds: 100)); }
      final ctx = tester.element(find.byType(Scaffold).first);
      final results = <String>[];
      for (final path in const ['/','/control','/chat','/runtime-logs','/adapters','/statistics','/commands','/help','/modules','/rules','/decks','/extensions','/files','/groups','/players','/logs','/permissions','/data','/replies?section=replies','/replies?section=causal','/replies?section=counters','/replies?section=qq_menu','/replies?section=qq_panel','/replies?section=qq_card','/replies?section=poke','/replies?section=broadcast','/replies?section=tester','/replies?section=qq_materials','/ai?section=models','/ai?section=chat','/ai?section=npc','/ai?section=tools','/ai?section=memory','/ai?section=knowledge','/ai?section=polish_translate','/settings','/settings?section=about','/settings?section=android','/settings?section=appearance','/settings?section=backup','/settings?section=basic','/settings?section=cloud','/settings?section=connection','/settings?section=features','/settings?section=mcp','/settings?section=notice','/settings?section=performance','/settings?section=quit','/settings?section=schedules','/settings?section=storage','/settings?section=updates','/settings?section=webui']) {
        GoRouter.of(ctx).go(path);
        for (var k = 0; k < 8; k++) { await tester.pump(const Duration(milliseconds: 100)); }
        final tokens = AppTokens.of(tester.element(find.byType(Scaffold).last));
        final bad = [
          ..._cardsOnSameColor(tester, tokens.cardGrouped),
          ..._controlsOnSameColor(tester),
        ];
        if (bad.isNotEmpty) results.add('$path: ${bad.join(' | ')}');
        // adapters: open the first adapter's detail
        if (path == '/adapters') {
          final cards = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_StudioAdapterCard');
          if (cards.evaluate().isNotEmpty) {
            await tester.tap(cards.first);
            for (var k = 0; k < 8; k++) { await tester.pump(const Duration(milliseconds: 100)); }
            final b2 = [
              ..._cardsOnSameColor(tester, tokens.cardGrouped),
              ..._controlsOnSameColor(tester),
            ];
            if (b2.isNotEmpty) results.add('$path#detail: ${b2.join(' | ')}');
          }
        }
      }
      expect(results, isEmpty);
    });
    }
  }

  for (final dark in [false, true]) {
    testWidgets('Narrow pages keep one canvas from the status bar to the bottom edge: dark=$dark',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 40, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 40, bottom: 24);
      addTearDown(tester.view.reset);
      final jar = PersistentCookieJar();
      final state = AppState(
        cookieJar: jar,
        api: CoreApiClient(baseUrl: 'http://127.0.0.1:18088', cookieJar: jar,
            httpClient: _createFullP0MockClient(startAuthed: true)),
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
      );
      addTearDown(state.dispose);
      await state.initialize(autoProbe: true);
      await state.setThemeMode(dark ? ThemeMode.dark : ThemeMode.light);
      state.dismissCompatNotice(); // the mock lacks some endpoints
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(key: boundary, child: DiceNextApp(appState: state)),
      );
      await tester.pumpAndSettle();
      final tokens = dark ? AppTokens.dark : AppTokens.light;
      final ctx = tester.element(find.byType(Scaffold).first);

      // Colours down the left edge, as `#RRGGBB from–to`; 1px dividers skipped.
      Future<List<String>> edgeColors() async => (await tester.runAsync(() async {
        final image = await (boundary.currentContext!.findRenderObject()!
            as RenderRepaintBoundary).toImage();
        final data = (await image.toByteData())!;
        String at(int y) => data
            .getUint32((y * image.width + 2) * 4)
            .toRadixString(16)
            .padLeft(8, '0')
            .substring(0, 6);
        final colors = <String>[];
        for (var y = 0, from = 0; y < image.height; y++) {
          if (y + 1 < image.height && at(y + 1) == at(y)) continue;
          if (y > from) colors.add('${at(y)} $from–$y');
          from = y + 1;
        }
        image.dispose();
        return colors;
      }))!;

      final results = <String>[];
      for (final (path, canvas) in [
        for (final path in ['/', '/chat', '/runtime-logs', '/adapters', '/statistics', '/sub/chat', '/sub/runtime-logs',
            '/control', '/extensions', '/data', '/groups', '/players', '/commands', '/help', '/ai', '/replies', '/settings'])
          (path, tokens.canvasGrouped),
      ]) {
        GoRouter.of(ctx).go(path);
        for (var k = 0; k < 8; k++) { await tester.pump(const Duration(milliseconds: 100)); }
        final colors = await edgeColors();
        final expected = (canvas.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
        if (colors.any((c) => !c.startsWith(expected))) results.add('$path: $colors');
      }
      expect(results, isEmpty);

      // The back bar of a list page starts below the status bar.
      for (final path in ['/extensions', '/data']) {
        GoRouter.of(ctx).go(path);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.byType(StudioSubPageBar)).dy, 40, reason: path);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Desktop third-level menus fade between lists without sliding',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: _createFullP0MockClient(startAuthed: true),
      ),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await state.initialize(autoProbe: false);
    for (final (page, target) in <(Widget, String)>[
      (const PlayersPage(), 'settings-category-friends'),
      (const GroupsPage(), 'settings-category-archived'),
    ]) {
      await tester.pumpWidget(_wrapWithApp(state, Scaffold(body: page)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(target)));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        final shifted = tester
            .widgetList<Transform>(find.byType(Transform))
            .where((t) => t.transform.getTranslation().x.abs() > 0.5);
        expect(shifted, isEmpty, reason: '$target frame $i');
      }
      await tester.pumpAndSettle();
    }
  });
}

class _TestFileSelector extends FileSelectorPlatform {
  _TestFileSelector(this.onOpen);

  final XFile? Function(List<XTypeGroup>?) onOpen;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => onOpen(acceptedTypeGroups);

  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => [
    for (var index = 0; index < 2; index++)
      ?onOpen(acceptedTypeGroups),
  ];

}
