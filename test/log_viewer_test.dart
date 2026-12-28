import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/log_render/log_message.dart';
import 'package:dice_next_app/log_render/log_viewer_controller.dart';
import 'package:dice_next_app/log_render/log_viewer_store.dart';
import 'package:dice_next_app/pages/data/log_viewer/log_avatar.dart';
import 'package:dice_next_app/pages/data/log_viewer/log_message_list.dart';
import 'package:dice_next_app/pages/data/log_viewer/log_viewer.dart';
import 'package:dice_next_app/pages/data/shared_detail_views.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/utils/core_time.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _noon = 1798430400; // 2026-12-28 12:00:00 (UTC+8)

Map<String, dynamic> _item(
  int id,
  String nickname,
  String message, {
  bool dice = false,
}) => {
  'id': id,
  'nickname': nickname,
  'IMUserId': dice ? 'dice' : 'user-$nickname',
  'time': _noon + id,
  'message': message,
  'isDice': dice,
};

/// A core with one log, whose messages tests can change.
class _Core {
  _Core(this.items);

  List<Map<String, dynamic>> items;
  bool active = true;

  /// A core from before the preview API.
  bool old = false;
  final requests = <String>[];

  late final jar = PersistentCookieJar();
  late final api = CoreApiClient(
    baseUrl: 'http://127.0.0.1:8080',
    cookieJar: jar,
    httpClient: MockClient(_answer),
  );
  late final state = AppState(
    api: api,
    ws: CoreWsClient(cookieJar: jar),
    cookieJar: jar,
    enableWs: false,
  );

  Future<http.Response> _answer(http.Request request) async {
    final path = request.url.path;
    requests.add('${request.method} ${request.url.path}?${request.url.query}');
    http.Response reply(Object? data, [int status = 200]) =>
        http.Response.bytes(
          utf8.encode(
            jsonEncode({'code': status == 200 ? 0 : 1, 'data': data}),
          ),
          status,
          headers: const {'content-type': 'application/json'},
        );
    if (path.endsWith('/items')) {
      if (old) return http.Response('', 404);
      final after = int.parse(request.url.queryParameters['after'] ?? '0');
      return reply({
        'name': '雾港来信',
        'groupName': '周五跑团夜',
        'active': active,
        'total': items.length,
        'items': [
          for (final item in items)
            if ((item['id'] as int) > after) item,
        ],
      });
    }
    if (path.endsWith('/export')) {
      return http.Response.bytes(
        utf8.encode('希亚(10001) 2026/12/28 12:00:00\n旧版核心导出的内容\n\n'),
        200,
      );
    }
    if (path == '/api/logs') {
      return reply([
        {'id': 1, 'name': '雾港来信', 'status': 0, 'count': items.length},
      ]);
    }
    return reply({});
  }
}

final _story = [
  _item(1, '希亚', '灯塔的光一明一灭。'),
  _item(2, '阿澈', '.ra侦查'),
  _item(3, '骰娘', '<阿澈>检定成功', dice: true),
];

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _open(
  WidgetTester tester,
  _Core core, {
  Size size = const Size(1280, 860),
  bool session = false,
  Locale locale = const Locale.fromSubtags(
    languageCode: 'zh',
    scriptCode: 'Hans',
  ),
}) async {
  await tester.runAsync(AppLocalizations.preloadAll);
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  CoreTime.offsetMinutes = 480;
  addTearDown(() => CoreTime.offsetMinutes = null);
  addTearDown(core.state.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: core.state,
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: locale,
        supportedLocales: [
          for (final language in supportedAppLanguages) language.locale,
        ],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLogViewer(
                context,
                source: (id: session ? 'abc' : '1', session: session),
                title: '雾港来信',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await _settle(tester);
}

/// All text of the rows on screen.
String _screen(WidgetTester tester) => [
  for (final text in tester.widgetList<RichText>(
    find.descendant(
      of: find.byType(LogMessageList),
      matching: find.byType(RichText),
    ),
  ))
    text.text.toPlainText(),
].join('\n');

/// The option or role control next to [label].
Finder _switchOf(String label) => find.descendant(
  of: find.ancestor(
    of: find.text(label),
    matching: find.byType(StudioGroupedRow),
  ),
  matching: find.byType(V2Switch),
);

void main() {
  testWidgets('new messages appear, recalled ones go, closing stops it', (
    tester,
  ) async {
    final core = _Core([..._story]);
    await _open(tester, core);
    expect(_screen(tester), contains('12:00:01 '));
    expect(_screen(tester), contains('阿澈检定成功'));
    expect(find.text('周五跑团夜 · 直播中 · 3 条消息'), findsOneWidget);

    core.items = [_story[0], _story[2], _item(4, '希亚', '门开了。')];
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    expect(_screen(tester), contains('门开了。'));
    expect(_screen(tester), isNot(contains('.ra侦查')));

    await tester.tap(find.byTooltip('暂停更新'));
    core.items = [...core.items, _item(5, '希亚', '暂停之后')];
    await tester.pump(const Duration(seconds: 10));
    expect(_screen(tester), isNot(contains('暂停之后')));
    await tester.tap(find.byTooltip('继续更新'));
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    expect(_screen(tester), contains('暂停之后'));

    await tester.tap(find.byIcon(LucideIcons.x));
    await _settle(tester);
    final sent = core.requests.length;
    await tester.pump(const Duration(seconds: 10));
    expect(core.requests, hasLength(sent));
  });

  testWidgets('removing the whole page stops fetching', (tester) async {
    final core = _Core([..._story]);
    await _open(tester, core);
    await tester.pumpWidget(const SizedBox());
    final sent = core.requests.length;
    await tester.pump(const Duration(seconds: 10));
    expect(core.requests, hasLength(sent));
  });

  testWidgets('options and characters are changed in dialogs', (tester) async {
    await _open(tester, _Core([..._story])..active = false);
    expect(find.text('自动滚动'), findsNothing);
    await tester.tap(find.text('显示选项'));
    await _settle(tester);
    await tester.tap(_switchOf('隐藏骰子指令'));
    await tester.tap(_switchOf('隐藏平台账号'));
    await _settle(tester);
    expect(_screen(tester), isNot(contains('.ra侦查')));
    expect(_screen(tester), contains('<希亚(user-希亚)>：'));
    final prefs = await SharedPreferences.getInstance();
    expect(LogViewerStore(prefs).options, contains(LogOption.commandHide));
    await tester.tap(find.byIcon(LucideIcons.x).last);
    await _settle(tester);

    await tester.tap(find.text('角色'));
    await _settle(tester);
    const shia = (name: '希亚', account: 'user-希亚');
    await tester.tap(find.byKey(const ValueKey(('log-hide', shia))));
    await _settle(tester);
    expect(_screen(tester), isNot(contains('灯塔')));
    await tester.tap(find.byKey(const ValueKey(('log-hide', shia))));
    await _settle(tester);
    expect(_screen(tester), contains('灯塔'));

    await tester.tap(
      find.byKey(
        const ValueKey(('log-more', (name: '阿澈', account: 'user-阿澈'))),
      ),
    );
    await _settle(tester);
    await tester.tap(find.text('修改名字'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), '阿澄');
    await tester.tap(find.text('保存'));
    await _settle(tester);
    expect(_screen(tester), contains('阿澄检定成功'));
  });

  testWidgets('chat edits and deletes a message; edit changes the text', (
    tester,
  ) async {
    final core = _Core([..._story]);
    await _open(tester, core, size: const Size(390, 844));
    expect(find.text('角色'), findsNothing);
    expect(find.byTooltip('角色'), findsOneWidget);

    await tester.tap(find.text('聊天'));
    await _settle(tester);
    await tester.tap(find.byTooltip('更多操作').at(1));
    await _settle(tester);
    await tester.tap(find.text('编辑消息'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), '改过的话');
    await tester.tap(find.text('保存'));
    await _settle(tester);
    expect(_screen(tester), contains('改过的话'));
    expect(_screen(tester), isNot(contains('灯塔')));

    await tester.tap(find.text('编辑'));
    await _settle(tester);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, contains('2026/12/28 12:00:01\n改过的话'));
    await tester.enterText(
      find.byType(TextField),
      field.controller!.text.replaceFirst('改过的话', '直接修改'),
    );
    await tester.pump(const Duration(milliseconds: 500));
    core.items = [..._story, _item(4, '希亚', '编辑时的新消息')];
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    // Typing is not interrupted by what arrives.
    expect(field.controller!.text, isNot(contains('编辑时的新消息')));
    await tester.tap(find.text('预览'));
    await _settle(tester);
    expect(_screen(tester), contains('直接修改'));
    expect(_screen(tester), contains('检定成功'));
    expect(_screen(tester), contains('编辑时的新消息'));
    expect(core.requests, everyElement(startsWith('GET ')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long log opens at its end, and stays put when asked to', (
    tester,
  ) async {
    final core = _Core([
      for (var i = 1; i <= 5000; i++) _item(i, '希亚', '第 $i 句'),
    ]);
    await _open(tester, core);
    expect(_screen(tester), contains('第 5000 句'));
    // Only what is near the view has been built.
    expect(
      tester.widgetList(
        find.descendant(
          of: find.byType(LogMessageList),
          matching: find.byType(RichText),
        ),
      ),
      hasLength(lessThan(120)),
    );

    await tester.tap(find.byType(V2Switch));
    await tester.drag(find.byType(LogMessageList), const Offset(0, 400));
    await _settle(tester);
    final before = _screen(tester);
    core.items = [...core.items, _item(5001, '希亚', '新的一句')];
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    expect(find.textContaining('5001 条消息'), findsOneWidget);
    expect(_screen(tester).split('\n').first, before.split('\n').first);

    await tester.tap(find.byTooltip('跳到最新'));
    await _settle(tester);
    expect(_screen(tester), contains('新的一句'));

    await tester.tap(find.text('编辑'));
    await _settle(tester);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text.length, lessThan(20000));
    await tester.tap(find.byTooltip('跳到最新'));
    await _settle(tester);
    expect(field.controller!.text, contains('新的一句'));
  });

  testWidgets('small phones have room for everything in every language', (
    tester,
  ) async {
    for (final language in supportedAppLanguages) {
      await _open(
        tester,
        _Core([..._story, _item(4, '一个长到在窄屏幕上放不下的角色名字', '很长的名字')]),
        size: const Size(320, 640),
        locale: language.locale,
      );
      for (final icon in [LucideIcons.users, LucideIcons.slidersHorizontal]) {
        await tester.tap(find.byIcon(icon).hitTestable());
        await _settle(tester);
        expect(tester.takeException(), isNull, reason: '$language');
        await tester.tap(find.byIcon(LucideIcons.x));
        await _settle(tester);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('older cores: one log is read from its export', (tester) async {
    await _open(tester, _Core([])..old = true);
    expect(_screen(tester), contains('旧版核心导出的内容'));
    expect(find.text('自动滚动'), findsNothing);
  });

  testWidgets('older cores: a session needs an update', (tester) async {
    await _open(tester, _Core([])..old = true, session: true);
    expect(find.byType(LogMessageList), findsNothing);
    expect(find.textContaining('核心'), findsOneWidget);
  });

  testWidgets('an imported file replaces the log until it is loaded again', (
    tester,
  ) async {
    final core = _Core([..._story]);
    SharedPreferences.setMockInitialValues({});
    final log = LogViewerController(
      api: core.api,
      source: (id: '1', session: false),
      store: LogViewerStore(await SharedPreferences.getInstance()),
    );
    void listener() {}
    log.addListener(listener);
    await tester.pump();
    expect(log.doc.items, hasLength(3));
    expect(log.importText('没有发言人的文字', 'a'), isFalse);
    expect(log.doc.items, hasLength(3));
    expect(log.importText('2026-12-28 12:00:00 小满(10001)\n你好', '别的日志'), isTrue);
    expect(log.live, isFalse);
    expect(log.text, contains('小满(QQ:10001) 2026/12/28 '));
    await tester.pump(const Duration(seconds: 10));
    expect(log.doc.items.single.message, '你好');
    await tester.runAsync(log.load);
    expect(log.doc.items, hasLength(3));
    expect(log.live, isTrue);
    log.dispose();
  });

  testWidgets('an avatar is cropped to a small square picture', (tester) async {
    await _open(tester, _Core([..._story]));
    final image = (await tester.runAsync(() {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawRect(
          const Rect.fromLTWH(0, 0, 100, 60),
          Paint()..color = const Color(0xFFFF0000),
        )
        ..drawRect(
          const Rect.fromLTWH(70, 0, 30, 60),
          Paint()..color = const Color(0xFF0000FF),
        );
      return recorder.endRecording().toImage(100, 60);
    }))!;
    addTearDown(image.dispose);
    Uint8List? cropped;
    unawaited(
      showAvatarCropper(
        tester.element(find.byType(LogViewer)),
        image,
      ).then((png) => cropped = png),
    );
    await _settle(tester);
    // Far to the left shows the right end of the picture, and no further.
    await tester.drag(find.byType(Slider), const Offset(300, 0));
    await tester.drag(
      find
          .ancestor(of: find.byType(ClipOval), matching: find.byType(Listener))
          .first,
      const Offset(-900, 0),
    );
    await _settle(tester);
    await tester.tap(find.text('使用'));
    // The picture is made in real time, the dialog closes in the test's time.
    for (var i = 0; i < 50 && cropped == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    final pixels = (await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(cropped!);
      final frame = (await codec.getNextFrame()).image;
      expect((frame.width, frame.height), (128, 128));
      return frame.toByteData();
    }))!;
    expect(pixels.getUint32(0), 0x0000FFFF);
    expect(pixels.getUint32(pixels.lengthInBytes - 4), 0x0000FFFF);
    await _settle(tester);
  });

  testWidgets('group logs open the viewer and still offer downloads', (
    tester,
  ) async {
    final core = _Core([..._story]);
    await _open(tester, core);
    await tester.tap(find.byIcon(LucideIcons.x));
    await _settle(tester);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: core.state,
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hans',
          ),
          supportedLocales: [
            for (final language in supportedAppLanguages) language.locale,
          ],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Scaffold(body: GroupLogsManagerView(groupId: '9001')),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byTooltip('下载'));
    await _settle(tester);
    expect(find.text('HTML'), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await _settle(tester);
    await tester.tap(find.text('雾港来信'));
    await _settle(tester);
    expect(_screen(tester), contains('灯塔'));
  });
}
