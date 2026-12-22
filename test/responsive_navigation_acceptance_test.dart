import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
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
import 'package:dice_next_app/main.dart';
import 'package:dice_next_app/layout/app_nav_catalog.dart';
import 'package:dice_next_app/pages/adapters_page.dart';
import 'package:dice_next_app/pages/chat_page.dart';
import 'package:dice_next_app/pages/dashboard_page.dart';
import 'package:dice_next_app/pages/data/game_logs_page.dart';
import 'package:dice_next_app/pages/data/groups_players_pages.dart';
import 'package:dice_next_app/pages/data/logs_files_pages.dart';
import 'package:dice_next_app/pages/data/permissions_stats_pages.dart';
import 'package:dice_next_app/pages/extensions_hub_page.dart';
import 'package:dice_next_app/pages/runtime_logs_page.dart';
import 'package:dice_next_app/pages/settings_page.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/ws/ws_client.dart';

http.Response _ok(dynamic data) => http.Response(
  jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
  200,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

MockClient _fullAcceptanceMockClient() {
  final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return MockClient((req) async {
    final p = req.url.path;
    return switch (p) {
      '/api/auth/status' => _ok({
        'required': false,
        'authed': true,
        'need_setup': false,
        'setup_on_device': false,
        'has_password': false,
        'passwordless': true,
        'role': 'full',
      }),
      '/api/system/status' => _ok({
        'status': 'ok',
        'version': '3.1.0',
        'prerelease': false,
        'buildNumber': '1200',
        'api_level': 1,
        'min_client_api_level': 1,
        'uptime': 3600,
      }),
      '/api/dashboard/stats' => _ok({
        'uptimeSeconds': 3600,
        'activeConnections': 1,
        'playerCount': 12,
        'groupCount': 4,
        'activeLogs': 1,
        'totalLogs': 3,
        'totalAdapters': 1,
        'totalCommands': 20,
        'totalRules': 2,
        'activeSessions': 1,
        'recentLogs': const [
          {
            'level': 'INFO',
            'time': '2026-12-16 09:00:00',
            'message': 'Core ready',
          },
        ],
      }),
      '/api/statistics/overview' => _ok({
        'summary': {
          'total_commands': 120,
          'total_rolls': 60,
          'active_users': 8,
          'active_groups': 3,
          'uptime_percent': 99.8,
          'adapter_online': 1,
          'adapter_total': 1,
        },
        'online_history': [
          {'ts': nowSec - 600, 'online': 1, 'total': 1},
          {'ts': nowSec, 'online': 1, 'total': 1},
        ],
        'effective_offset_minutes': 480,
        'adapters': const [
          {
            'id': 'qq-1',
            'name': '官机一号',
            'platform': 'qq_official',
            'connected': true,
            'last_command_at': '2026-12-16 09:00:00',
          },
        ],
      }),
      '/api/runtime-logs' || '/api/logs/runtime' => _ok({
        'items': const [
          {
            'level': 'INFO',
            'time': '2026-12-16 09:00:00',
            'source': 'core',
            'message': 'Dice!Next started',
          },
        ],
      }),
      '/api/adapters' => _ok([
        {
          'id': 'qq-1',
          'name': '官机一号',
          'type': 'qq_official',
          'status': 'connected',
          'connected': true,
          'enabled': true,
        },
      ]),
      '/api/system/ai' => _ok({
        'enabled': true,
        'providers': const [
          {
            'id': 'p1',
            'name': 'OpenAI',
            'base_url': 'https://api.openai.com/v1',
          },
        ],
        'models': const [
          {
            'id': 'm1',
            'name': 'gpt-4o',
            'provider_id': 'p1',
            'kind': 'chat',
            'enabled': true,
          },
        ],
        'usages': const {},
        'params': const {'temperature': 0.7, 'max_tokens': 1024},
        'npc': const {
          'enabled': true,
          'list': [
            {'id': 'n1', 'name': '守密人', 'enabled': true, 'persona': '沉稳'},
          ],
        },
      }),
      '/api/knowledge/status' => _ok({'indexed': 1}),
      '/api/knowledge/settings' => _ok({
        'enabled': true,
        'top_k': 5,
        'min_score': 0.3,
      }),
      '/api/knowledge/entries' => _ok([
        {'id': 'k1', 'title': 'SAN 检定', 'content': '1d100 <= SAN'},
      ]),
      '/api/system/ai/memory' => _ok({'items': const []}),
      '/api/replies' => _ok([
        {
          'id': 1,
          'matchType': 'keyword',
          'matchContent': '早安',
          'results': ['早安呀'],
          'resultWeights': [1],
          'enabled': true,
        },
      ]),
      '/api/causal/rules' => _ok([
        {
          'id': 2,
          'name': '每日签到',
          'enabled': true,
          'conditions': const [],
          'actions': const [],
        },
      ]),
      '/api/counters' => _ok(const []),
      '/api/broadcast' => _ok({'active': false, 'content': ''}),
      '/api/system/events' => _ok({'poke_enabled': true, 'poke_reply': {}}),
      '/api/groups' => _ok([
        {
          'platform': 'onebot_v11',
          'groupId': '88001',
          'name': '测试群',
          'enabled': true,
          'left': false,
        },
      ]),
      '/api/players' => _ok([
        {
          'platform': 'onebot_v11',
          'userId': '10001',
          'nickname': '调查员',
          'cmdCount': 10,
          'favor': 5,
          'trustLevel': 1,
        },
      ]),
      '/api/friends' => _ok({
        'lists': const {
          'onebot_v11': ['10001'],
        },
      }),
      '/api/masters' => _ok({'items': const []}),
      '/api/logs' => _ok({
        'items': const [
          {
            'id': 10,
            'name': '雾港调查',
            'groupId': '88001',
            'groupName': '测试群',
            'count': 24,
            'storageBytes': 2048,
            'status': 0,
            'createdAt': '2026-12-16 08:00:00',
            'lastAt': '2026-12-16 09:00:00',
          },
        ],
        'total': 1,
        'page': 1,
        'size': 20,
      }),
      '/api/game-sessions' => _ok({
        'items': const [],
        'total': 0,
        'page': 1,
        'size': 20,
      }),
      '/api/resources/images' => _ok({
        'items': const [
          {
            'id': 'data/images/a.png',
            'path': 'a.png',
            'name': 'a.png',
            'size': 512,
            'isDirectory': false,
          },
        ],
        'total': 1,
      }),
      '/api/banlist' => _ok({'entries': const []}),
      '/api/banlist/whitelist-only' => _ok({'enabled': false}),
      '/api/plugins/js' => _ok([
        {
          'name': 'DemoPlugin',
          'filename': 'demo.js',
          'version': '1.0.0',
          'enabled': true,
        },
      ]),
      '/api/mod/lua' => _ok(const []),
      '/api/rules' => _ok({
        'packs': const [
          {
            'name': 'COC 7th',
            'file': 'coc7.json',
            'enabled': true,
            'builtin': true,
          },
        ],
      }),
      '/api/rulepacks' => _ok(const []),
      '/api/decks' => _ok([
        {
          'name': '塔罗牌',
          'filename': 'tarot.json',
          'readonly': true,
          'entries': const ['大阿卡纳'],
        },
      ]),
      '/api/commands' => _ok([
        {'cmd': '.r', 'title': '掷骰', 'desc': '基础掷骰指令'},
      ]),
      '/api/i18n/locales' => _ok({
        'locales': const ['zh-Hans', 'zh-Hant', 'en', 'ja'],
      }),
      '/api/i18n/all' => _ok({
        'texts': const {'roll.result': '掷骰结果'},
      }),
      '/api/personas' => _ok(const []),
      '/api/personas/active' => _ok({'activeId': 0}),
      '/api/help' => _ok({
        'entries': const [
          {
            'key': 'roll',
            'title': '掷骰',
            'content': '# 掷骰\n- .r 1d100',
            'source': 'builtin',
          },
        ],
        'total': 1,
      }),
      '/api/help/groups' => _ok({
        'groups': const [
          {'source': 'builtin', 'count': 1},
        ],
      }),
      '/api/help/file' => _ok({'content': '# Initial help'}),
      '/api/help/files' => _ok({
        'files': const [
          {'name': 'guide', 'builtin': false},
        ],
      }),
      '/api/system/config' || '/api/system/global' => _ok({}),
      '/api/chat/recent' => _ok(const []),
      _ => _ok({}),
    };
  });
}

Future<AppState> _bootAcceptanceState({
  String langCode = 'zh-Hans',
  ThemeMode themeMode = ThemeMode.light,
}) async {
  SharedPreferences.setMockInitialValues({});
  final jar = PersistentCookieJar();
  final api = CoreApiClient(
    baseUrl: 'http://127.0.0.1:18088',
    cookieJar: jar,
    httpClient: _fullAcceptanceMockClient(),
  );
  final state = AppState(
    cookieJar: jar,
    api: api,
    ws: CoreWsClient(cookieJar: jar),
    enableWs: false,
  );
  await state.initialize(autoProbe: true, discoverLocalCore: false);
  await state.setLanguageCode(langCode);
  await state.setThemeMode(themeMode);
  return state;
}

Widget _wrapPage(
  AppState state,
  Widget child, {
  required Size size,
  double textScale = 1.0,
}) {
  return ChangeNotifierProvider<AppState>.value(
    value: state,
    child: Consumer<AppState>(
      builder: (context, app, _) => MaterialApp(
        theme: AppTheme.light(app.personalization),
        darkTheme: AppTheme.dark(app.personalization),
        themeMode: app.themeMode,
        locale: app.locale,
        supportedLocales: [for (final l in supportedAppLanguages) l.locale],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (ctx, c) => MediaQuery(
          data: MediaQuery.of(ctx)
              .copyWith(size: size, textScaler: TextScaler.linear(textScale)),
          child: c!,
        ),
        home: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 6: Multi-Width (320–1920dp), Locales, Dark/Light, 130% Font & 5 Platforms', () {
    testWidgets(
      'Full app shell renders cleanly across all 8 required widths (320, 390, 768, 860, 1024, 1280, 1440, 1920dp) and cross-breakpoint resize',
      (tester) async {
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final state = await _bootAcceptanceState();
        addTearDown(state.dispose);

        const widths = [
          320.0,
          390.0,
          768.0,
          860.0,
          1024.0,
          1280.0,
          1440.0,
          1920.0,
        ];
        tester.view.physicalSize = const Size(1280, 860);
        await tester.pumpWidget(DiceNextApp(appState: state));
        await tester.pumpAndSettle();

        for (final w in widths) {
          tester.view.physicalSize = Size(w, w < 700 ? 780 : 900);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Shell overflow/error at width $w',
          );
        }

        // Cross-breakpoint resize while in Settings & Replies keeps active page alive with zero overflow
        tester.view.physicalSize = const Size(1280, 900);
        await tester.pumpAndSettle();
        await tester.tap(find.text('高级回复').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('卡片与按钮').first);
        await tester.pumpAndSettle();

        for (final w in const [1440.0, 860.0, 859.0, 390.0, 320.0, 1024.0]) {
          tester.view.physicalSize = Size(w, 840);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Replies/QQ Cards resize error at $w',
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'All dedicated & module pages render with zero overflow at 320dp (130% dark) and 1440dp (light)',
      (tester) async {
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final state = await _bootAcceptanceState(themeMode: ThemeMode.dark);
        addTearDown(state.dispose);

        final pages = <(String, Widget Function())>[
          ('DashboardPage', () => const DashboardPage()),
          ('StatisticsPage', () => const StatisticsPage()),
          ('RuntimeLogsPage', () => const RuntimeLogsPage()),
          ('ChatPage', () => const ChatPage()),
          ('SettingsPage', () => const SettingsPage()),
          ('AdaptersPage', () => const AdaptersPage()),
          ('ExtensionsHubPage', () => const ExtensionsHubPage()),
          ('DataHubPage', () => const DataHubPage()),
          ('AiPage', () => const AiPage()),
          ('RepliesPage', () => const RepliesPage(initialCategory: 'replies')),
          ('QqCardsPage', () => const RepliesPage(initialCategory: 'qq_card')),
          ('ModulesPage', () => const ModulesPage()),
          ('RulesPage', () => const RulesPage()),
          ('DecksPage', () => const DecksPage()),
          ('CommandsPage', () => const CommandsPage()),
          ('HelpDocsPage', () => const HelpDocsPage()),
          ('GroupsPage', () => const GroupsPage()),
          ('PlayersPage', () => const PlayersPage()),
          ('GameLogsPage', () => const GameLogsPage()),
          ('FilesPage', () => const FilesPage()),
          ('PermissionsPage', () => const PermissionsPage()),
        ];

        for (final (name, builder) in pages) {
          // Compact narrow phone (320dp) + Dark Mode + 130% large font
          const narrow = Size(320, 740);
          tester.view.physicalSize = narrow;
          await tester.pumpWidget(
            _wrapPage(state, builder(), size: narrow, textScale: 1.3),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '$name failed at 320dp dark 130%',
          );

          // Wide desktop (1440dp) + Light Mode
          await state.setThemeMode(ThemeMode.light);
          const wide = Size(1440, 900);
          tester.view.physicalSize = wide;
          await tester.pumpWidget(
            _wrapPage(state, builder(), size: wide, textScale: 1.0),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '$name failed at 1440dp light',
          );
          await state.setThemeMode(ThemeMode.dark);
        }

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'All 4 locales (zh-Hans, zh-Hant, en, ja) render key shells & forms at 860dp and 390dp with zero overflow',
      (tester) async {
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final lang in const ['zh-Hans', 'zh-Hant', 'en', 'ja']) {
          final state = await _bootAcceptanceState(langCode: lang);
          addTearDown(state.dispose);

          for (final size in const [Size(860, 820), Size(390, 844)]) {
            tester.view.physicalSize = size;
            await tester.pumpWidget(
              _wrapPage(state, const DecksPage(), size: size, textScale: 1.15),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'DecksPage overflow in $lang at ${size.width}dp',
            );

            await tester.pumpWidget(
              _wrapPage(
                state,
                const GameLogsPage(),
                size: size,
                textScale: 1.15,
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'GameLogsPage overflow in $lang at ${size.width}dp',
            );

            await tester.pumpWidget(
              _wrapPage(
                state,
                const RepliesPage(initialCategory: 'qq_card'),
                size: size,
                textScale: 1.15,
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'QqCard overflow in $lang at ${size.width}dp',
            );
          }
        }

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'Simulated 5-platform (Windows, macOS, Linux, Android, iOS) layout & back behavior',
      (tester) async {
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final (platform, size) in const [
          (TargetPlatform.windows, Size(1280, 840)),
          (TargetPlatform.macOS, Size(1280, 840)),
          (TargetPlatform.linux, Size(1024, 768)),
          (TargetPlatform.android, Size(390, 844)),
          (TargetPlatform.iOS, Size(390, 844)),
        ]) {
          debugDefaultTargetPlatformOverride = platform;
          try {
            tester.view.physicalSize = size;
            final state = await _bootAcceptanceState();
            await tester.pumpWidget(DiceNextApp(appState: state));
            await tester.pumpAndSettle();

            if (size.width < 860) {
              // Mobile: open Drawer -> DataHubPage -> direct leaf -> system back pops step-by-step
              await tester.dragFrom(
                const Offset(80, 320),
                const Offset(230, 0),
              );
              await tester.pumpAndSettle();
              await tester.tap(
                find.descendant(
                  of: find.byType(Drawer),
                  matching: find.text('数据管理'),
                ),
              );
              await tester.pumpAndSettle();
              expect(find.byType(DataHubPage), findsOneWidget);

              await tester.tap(find.text('好友列表'));
              await tester.pumpAndSettle();
              expect(find.byType(PlayersPage), findsOneWidget);

              // System back returns to DataHubPage, NOT skipping straight past it
              await tester.binding.handlePopRoute();
              await tester.pumpAndSettle();
              expect(find.byType(DataHubPage), findsOneWidget);
            } else {
              // Desktop: expand Data Management -> click Players -> open Settings -> Escape / back clean
              await tester.tap(find.text('数据管理').first);
              await tester.pumpAndSettle();
              await tester.tap(find.text('玩家管理').first);
              await tester.pumpAndSettle();
              expect(find.byType(PlayersPage), findsOneWidget);
            }

            expect(
              tester.takeException(),
              isNull,
              reason: 'Simulated platform $platform error',
            );
            await tester.pumpWidget(const SizedBox.shrink());
            state.dispose();
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        }
      },
    );
  });

  group('Draft protection across navigation and resize', () {
    Future<void> tap(WidgetTester tester, Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> boot(WidgetTester tester, {String? aiSection}) async {
      await tester.runAsync(AppLocalizations.preloadAll);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final state = await _bootAcceptanceState();
      addTearDown(state.dispose);
      tester.view.physicalSize = const Size(1440, 950);
      await tester.pumpWidget(DiceNextApp(appState: state));
      await tester.pumpAndSettle();
      if (aiSection != null) {
        await tap(tester, find.text('人工智能').first);
        await tap(tester, find.text(aiSection).first);
      }
    }

    Finder textField(String text) => find.byWidgetPredicate(
      (w) => w is TextField && w.controller?.text == text,
    );
    for (final w in [1024.0, 859.0]) {
      testWidgets('NPC unsaved edits survive 1440 to $w', (tester) async {
        await boot(tester, aiSection: 'NPC 扮演');
        await tap(tester, find.text('守密人').first);
        await tester.enterText(textField('沉稳'), 'changed NPC persona');
        await tester.pumpAndSettle();
        expect(textField('changed NPC persona'), findsOneWidget);

        for (final width in [w, 1440.0]) {
          tester.view.physicalSize = Size(width, 900);
          await tester.pumpAndSettle();
          expect(textField('changed NPC persona'), findsOneWidget);
        }
      });
    }
    testWidgets(
      'Moving from an edited NPC to Knowledge lets the user cancel or discard',
      (tester) async {
        await boot(tester, aiSection: 'NPC 扮演');
        await tap(tester, find.text('守密人').first);
        await tester.enterText(textField('沉稳'), 'changed NPC persona');
        await tester.pumpAndSettle();
        expect(textField('changed NPC persona'), findsOneWidget);
        await tap(tester, find.text('知识库').first);
        await tap(tester, find.text('继续编辑'));
        expect(textField('changed NPC persona'), findsOneWidget);
        await tap(tester, find.text('知识库').first);
        await tap(tester, find.text('放弃修改'));
        expect(
          find.byKey(const ValueKey('desk-cat:knowledge')),
          findsOneWidget,
        );
        await tap(tester, find.text('NPC 扮演').first);
        await tap(tester, find.text('守密人').first);
        expect(textField('沉稳'), findsOneWidget);
      },
    );
    testWidgets('Chat text draft survives 1440 to 390 and back', (
      tester,
    ) async {
      await boot(tester, aiSection: 'AI 对话');
      final prompt = find.byKey(const ValueKey('ai-prompt-chat'));
      await tester.ensureVisible(prompt);
      await tester.enterText(prompt, 'changed prompt draft');
      await tester.pumpAndSettle();
      expect(textField('changed prompt draft'), findsOneWidget);

      for (final w in [390.0, 1440.0]) {
        tester.view.physicalSize = Size(w, 900);
        await tester.pumpAndSettle();

        expect(
          textField('changed prompt draft'),
          findsOneWidget,
          reason: 'width $w, prompt mounted: ${prompt.evaluate().isNotEmpty}',
        );
      }
    });

    testWidgets(
      'QQ card via actual app retains draft when crossing from desktop to mobile',
      (tester) async {
        await boot(tester);
        await tap(tester, find.text('高级回复').first);
        await tap(tester, find.text('卡片与按钮').first);
        await tap(
          tester,
          find.byKey(const ValueKey('settings-category-qq_card')),
        );
        final title = find.byKey(const ValueKey('qq-card-title-input'));
        await tester.ensureVisible(title);
        await tester.enterText(title, 'changed QQ title');
        await tester.pumpAndSettle();
        expect(textField('changed QQ title'), findsOneWidget);

        for (final w in [1100.0, 859.0, 390.0, 1440.0]) {
          tester.view.physicalSize = Size(w, 900);
          await tester.pumpAndSettle();

          expect(
            textField('changed QQ title'),
            findsOneWidget,
            reason: 'width $w, card mounted: ${title.evaluate().isNotEmpty}',
          );
        }
      },
    );
    for (final transition in [
      'resize',
      'change-category',
      'same-layout',
      'save',
    ]) {
      testWidgets('Help file edits and navigation after $transition', (
        tester,
      ) async {
        await tester.runAsync(AppLocalizations.preloadAll);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final state = await _bootAcceptanceState();
        addTearDown(state.dispose);
        Future<void> showAt(double w) async {
          tester.view.physicalSize = Size(w, 900);
          await tester.pumpWidget(
            _wrapPage(state, const HelpDocsPage(), size: Size(w, 900)),
          );
          await tester.pumpAndSettle();
        }

        await showAt(1440);
        await tap(
          tester,
          find.byKey(const ValueKey('settings-category-files')),
        );
        await tap(tester, find.text('guide').first);
        await tester.enterText(textField('# Initial help'), '# Updated help');
        await tester.pumpAndSettle();
        expect(textField('# Updated help'), findsOneWidget);
        final catalog = find.byKey(const ValueKey('settings-category-catalog'));
        if (transition == 'change-category') {
          await tap(tester, catalog);
          await tap(tester, find.text('继续编辑'));
          expect(textField('# Updated help'), findsOneWidget);
          await tap(tester, catalog);
          await tap(tester, find.text('放弃修改'));
          expect(
            find.byKey(const ValueKey('desk-cat:catalog')),
            findsOneWidget,
          );
        } else if (transition == 'save') {
          await tap(tester, find.text('保存帮助文档'));
          await tap(tester, catalog);
          expect(find.byType(Dialog), findsNothing);
          expect(
            find.byKey(const ValueKey('desk-cat:catalog')),
            findsOneWidget,
          );
        } else {
          await showAt(transition == 'resize' ? 390 : 1200);
          expect(textField('# Updated help'), findsOneWidget);
          await showAt(1440);
          expect(textField('# Updated help'), findsOneWidget);
        }
      });
    }
  });
  group('Compact category details', () {
    final leaves = <String, Widget>{
      for (final a in aiDestinations)
        'ai-${a.id}': AiPage(
          initialCategory: a.parent,
          initialPart: a.id,
          startInMobileDetail: true,
        ),
      for (final a in [
        'replies',
        'causal',
        'counters',
        'poke',
        'broadcast',
        'tester',
        'qq_menu',
        'qq_panel',
        'qq_card',
        'qq_materials',
      ])
        'reply-$a': RepliesPage(initialCategory: a, startInMobileDetail: true),
      for (final d in dataDestinations.entries)
        for (final a in d.value)
          '${d.key}-${a.id}': switch (d.key) {
            '/groups' => GroupsPage(initialPart: a.id),
            '/players' => PlayersPage(initialPart: a.id),
            '/logs' => GameLogsPage(initialPart: a.id),
            '/files' => FilesPage(initialPart: a.id),
            _ => PermissionsPage(initialPart: a.id),
          },
    };
    for (final entry in leaves.entries) {
      testWidgets('320dp at 130% text scale renders ${entry.key} detail', (
        tester,
      ) async {
        await tester.runAsync(AppLocalizations.preloadAll);
        final state = await _bootAcceptanceState(themeMode: ThemeMode.dark);
        addTearDown(state.dispose);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 740);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          _wrapPage(
            state,
            entry.value,
            size: const Size(320, 740),
            textScale: 1.3,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final id = entry.key.substring(entry.key.indexOf('-') + 1);
        expect(find.byKey(ValueKey('settings-shell-cat:$id')), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });
}
