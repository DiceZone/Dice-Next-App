import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/auth/auth_gate.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/layout/app_nav_catalog.dart';
import 'package:dice_next_app/pages/about_page.dart';
import 'package:dice_next_app/pages/personalization_settings_view.dart';
import 'package:dice_next_app/skin/skin_parser.dart';
import 'package:dice_next_app/skin/skin_frame.dart';
import 'package:dice_next_app/pages/settings_page.dart';
import 'package:dice_next_app/skin/skin_spec.dart';
import 'package:dice_next_app/skin/skin_assets.dart';
import 'package:dice_next_app/skin/skin_effects.dart' show SkinClock;
import 'package:dice_next_app/skin/skin_glyphs.dart';
import 'package:dice_next_app/skin/skin_store.dart';
import 'package:dice_next_app/skin/skin_sweep.dart';
import 'package:dice_next_app/skin/skin_theme.dart';
import 'package:dice_next_app/skin/skin_widgets.dart';
import 'package:dice_next_app/skin/skin_words.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/theme/dice_logo.dart';
import 'package:dice_next_app/theme/app_tokens.dart';
import 'package:dice_next_app/theme/personalization.dart';
import 'package:dice_next_app/widgets/confirm_dialog.dart';
import 'package:dice_next_app/widgets/overflow_text.dart';
import 'package:dice_next_app/widgets/theme_switch.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppState _app({bool login = false}) {
  final jar = PersistentCookieJar();
  return AppState(
    cookieJar: jar,
    api: CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async => login && request.url.path == '/api/auth/status'
          ? http.Response('{"code":0,"data":{"required":true,"authed":false,"has_password":true}}', 200)
          : http.Response('{}', 503)),
    ),
    ws: CoreWsClient(cookieJar: jar),
    enableWs: false,
  );
}

Widget _host(AppState app, Widget child, {bool scroll = true}) => ChangeNotifierProvider.value(
      value: app,
      child: Consumer<AppState>(
        builder: (context, app, _) => MaterialApp(
          theme: AppTheme.light(app.personalization, app.skin),
          darkTheme: AppTheme.dark(app.personalization, app.skin),
          themeMode: app.shownThemeMode,
          locale: const Locale('zh', 'Hans'),
          supportedLocales: const [Locale('zh', 'Hans')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: scroll ? SingleChildScrollView(child: child) : child),
        ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    // Assets cached by one test never arrive in the next one's fake time.
    rootBundle.clear();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => null);
    await AppLocalizations.preloadAll();
  });

  test('every built-in skin loads and is named in all four languages', () async {
    final skins = await builtinSkins();
    expect(skins, isNotEmpty);
    for (final skin in skins) {
      expect(skin.name.keys, containsAll(['zh-Hans', 'zh-Hant', 'en', 'ja']), reason: skin.id);
      expect((await loadBuiltinSkin(skin.id)).skin.id, skin.id);
    }
    await expectLater(loadBuiltinSkin('missing'), throwsStateError);
  });

  testWidgets('imported skins control only the navigation logo and can use their own glyphs', (tester) async {
    for (final face in ['mono', '@myFont']) {
      final parsed = parseSkin(jsonDecode(jsonEncode({
        'format': 1, 'id': 'my-header', 'name': 'my header', 'colors': {'light': {}},
        'fonts': {'myFont': {'D': '800 M0 0L800 500L0 1000Z'}},
        'parts': {
          'brand': {
            'iconSize': 35, 'iconColor': '#ABCDEF', 'text': '#234567', 'accent': '#A80000',
            'font': {'size': 22, 'face': face, 'weight': 700, 'italic': true},
          },
        },
      })));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(const PersonalizationConfig(), LoadedSkin(parsed.skin!, const {}, true)),
        home: const Scaffold(body: Column(children: [
          SizedBox(width: 120, height: 30, child: Row(children: [
            NavigationLogo(size: 23), Expanded(child: BrandWordmark(navigation: true)),
          ])),
          BrandWordmark(),
        ])),
      ));
      await tester.pump(const Duration(seconds: 1));
      final icon = tester.widget<DiceNextLogo>(find.byType(DiceNextLogo));
      expect(icon.size, 35);
      expect(icon.tint, const Color(0xFFABCDEF));
      final words = tester.widgetList<Text>(find.descendant(of: find.byType(BrandWordmark), matching: find.byType(Text))).toList();
      final span = words.first.textSpan! as TextSpan;
      expect(span.style!.fontSize, 22);
      expect(span.style!.fontWeight, FontWeight.w700);
      expect(span.style!.fontStyle, FontStyle.italic);
      expect(span.style!.color, const Color(0xFF234567));
      expect(span.children![1].style!.color, const Color(0xFFA80000));
      if (face == 'mono') {
        expect(span.style!.fontFamily, navigationFontFamily('mono'));
      } else {
        expect((span.children!.first as TextSpan).children!.first, isA<WidgetSpan>());
        expect(span.toPlainText(), contains('ice!Next'));
      }
      expect(words.last.textSpan!.style!.fontFamily, kBrandWordmarkFontFamily);
      expect(words.last.textSpan!.style!.fontSize, 17);
      expect(tester.takeException(), isNull);
    }
  });

  test('without a skin every part keeps the decoration it was given', () {
    final tokens = AppTheme.light().extension<AppTokens>()!;
    const base = BoxDecoration(color: Colors.white);
    for (final part in ['card', 'dialog', 'nav.item', 'button.primary']) {
      expect(tokens.skinned(part, base), same(base));
    }
    expect(tokens.primaryFill, tokens.primary);
  });

  test('the chosen skin is kept for the next start and removed by a reset', () async {
    final first = _app();
    await first.initialize(autoProbe: false, discoverLocalCore: false);
    expect(first.skin, isNull);
    await first.setSkin('industrial');

    final second = _app();
    await second.initialize(autoProbe: false, discoverLocalCore: false);
    expect(second.skin?.skin.id, 'industrial');
    await second.resetPersonalization();
    expect(second.skin, isNull);

    final third = _app();
    await third.initialize(autoProbe: false, discoverLocalCore: false);
    expect(third.skin, isNull);
  });

  test('a skin that is no longer included falls back to the default look', () async {
    SharedPreferences.setMockInitialValues({'dicenext_personalization_v1': '{"skinId":"removed","fontScale":1.2}'});
    final app = _app();
    await app.initialize(autoProbe: false, discoverLocalCore: false);
    expect(app.skin, isNull);
    expect(app.personalization.fontScale, 1.2);
  });

  test('the last of two quick choices wins', () async {
    final app = _app();
    await app.initialize(autoProbe: false, discoverLocalCore: false);
    await Future.wait([app.setSkin('industrial'), app.setSkin('')]);
    expect(app.skin, isNull);
    expect(app.personalization.skinId, '');
  });

  test('a skin with one mode decides the mode without changing the setting', () {
    Skin only(SkinMode mode) => Skin(
          id: 'x',
          name: const {'en': 'x'},
          version: '1',
          author: '',
          description: const {},
          modes: [mode],
          colors: const {},
          parts: const {},
        );
    expect(LoadedSkin(only(SkinMode.dark)).lockedMode, ThemeMode.dark);
    expect(LoadedSkin(only(SkinMode.light)).lockedMode, ThemeMode.light);
  });

  testWidgets('buttons follow the skin, including hover, and keep their size', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.pumpWidget(_host(app, Center(child: V2Button(label: '保存', onPressed: () {}))));
    await tester.pumpAndSettle();
    final button = find.byType(V2Button);
    final size = tester.getSize(button);
    Decoration look() => tester.widget<AnimatedContainer>(find.descendant(of: button, matching: find.byType(AnimatedContainer))).decoration!;
    expect(look(), isA<BoxDecoration>());

    await tester.runAsync(() => app.setSkin('industrial'));
    await tester.pumpAndSettle();
    final normal = look();
    expect(normal, isA<SkinDecoration>());
    expect(tester.getSize(button), size);
    final tokens = AppTokens.of(tester.element(button));
    expect(tokens.primaryFill, app.skin!.skin.colors[SkinMode.light]!['primary']);
    expect(tester.widget<Text>(find.text('保存')).style!.color, tokens.primaryForeground);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pumpAndSettle();
    expect(look(), isNot(normal));
  });

  testWidgets('street paints opposite bands and responsive controls without moving hit targets', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.runAsync(() => app.setSkin('street'));
    const options = [V2SelectOption(value: 0, label: 'All'), V2SelectOption(value: 1, label: 'Live')];
    final tabsKey = GlobalKey();
    await tester.pumpWidget(_host(app, scroll: false, StudioCanvas(
      child: Center(child: StudioDialog(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          RepaintBoundary(key: tabsKey, child: Padding(
            padding: const EdgeInsets.all(12),
            child: StudioSegmentedControl(value: 1, options: options, onChanged: (_) {}),
          )),
          const SizedBox(height: 16),
          V2Select(value: 0, width: 160, options: options, onChanged: (_) {}),
          const SizedBox(height: 16),
          V2Button(label: 'Confirm', onPressed: () {}),
        ]),
      ))),
    )));
    await tester.pump();
    final context = tester.element(find.byType(V2Button));
    final tokens = AppTokens.of(context);
    for (final part in ['page', 'dialog', 'login']) {
      expect([for (final effect in tokens.skinBox(part)!.effects) effect.kind], [if (part == 'page') ...['bands', 'sweep'] else 'bands']);
    }
    expect(tokens.skinBox('button.primary')!.motion!.kind, 'drive');
    final selected = tokens.skinBox('tabs.item', {SkinState.selected})!;
    expect(selected.motion!.color, tokens.skinBox('nav.item')!.motion!.color);
    final name = tokens.skinBox('page.header')!.sideIndex!;
    expect(name.stretch, 1);
    expect(name.color.a, 1);
    // Measure the bright face in two rendered frames independently of the stationary label.
    Future<int> tabHeight() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(tabsKey));
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final rgba = (await image.toByteData())!.buffer.asUint8List();
          final rows = <int>{};
          for (var i = 0; i < rgba.length; i += 4) {
            if (rgba[i] > 120 && rgba[i + 1] > 150 && rgba[i + 2] < 40) rows.add(i ~/ (4 * image.width));
          }
          return rows.length;
        } finally {
          image.dispose();
        }
      }))!;
    }
    final label = tester.getRect(find.text('Live'));
    await tester.pump(Duration(milliseconds: (1700 - SkinClock.instance.seconds * 1000 % 1700).round()));
    final large = await tabHeight();
    await tester.pump(const Duration(milliseconds: 850));
    final small = await tabHeight();
    expect(small, greaterThan(0));
    expect(large, greaterThan(small + 2));
    expect(tester.getRect(find.text('Live')), label);
    final button = find.byType(V2Button);
    final bounds = tester.getRect(button), start = SkinClock.instance.seconds;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(bounds.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(SkinClock.instance.seconds, greaterThan(start));
    expect(tester.getRect(button), bounds);
    await mouse.removePointer();
    await tester.pump();
    skinMotionToggle(context, app)!.toggle();
    await tester.pumpAndSettle();
    final stopped = SkinClock.instance.seconds;
    await tester.pump(const Duration(milliseconds: 200));
    expect(SkinClock.instance.seconds, stopped);
    expect(tester.getRect(button), bounds);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the selected navigation item changes color without moving or changing shape', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.runAsync(() => app.setSkin('street'));
    final key = GlobalKey();
    await tester.pumpWidget(_host(app, scroll: false, Center(child: RepaintBoundary(key: key, child: const Padding(
      padding: EdgeInsets.all(24),
      child: SkinContainer('nav.item', width: 208, height: 36, decoration: BoxDecoration(), states: {SkinState.selected}, child: Text('Item')),
    )))));
    await tester.pump();
    // 逐行找出底板的左右边缘。
    Future<List<(int, int)>> rows() async => (await tester.runAsync(() async {
          final image = await tester.renderObject<RenderRepaintBoundary>(find.byKey(key)).toImage();
          try {
            final rgba = (await image.toByteData())!.buffer.asUint8List(), result = <(int, int)>[];
            for (var y = 0; y < image.height; y++) {
              final lit = [
                for (var x = 0; x < image.width; x++)
                  if (rgba[4 * (y * image.width + x)] > 120 && rgba[4 * (y * image.width + x) + 1] > 150 && rgba[4 * (y * image.width + x) + 2] < 40) x,
              ];
              if (lit.isNotEmpty) result.add((lit.first, lit.last));
            }
            return result;
          } finally {
            image.dispose();
          }
        }))!;
    Future<int> color() async => (await tester.runAsync(() async {
          final image = await tester.renderObject<RenderRepaintBoundary>(find.byKey(key)).toImage();
          try {
            return (await image.toByteData())!.getUint32(4 * ((image.height ~/ 2) * image.width + image.width - 60));
          } finally {
            image.dispose();
          }
        }))!;
    final label = tester.getRect(find.text('Item'));
    await tester.pump(Duration(milliseconds: (1700 - SkinClock.instance.seconds * 1000 % 1700).round()));
    final yellow = await color(), first = await rows();
    await tester.pump(const Duration(milliseconds: 850));
    expect(await color(), isNot(yellow));
    // 四角的半透明像素随颜色明暗略有出入，只比较中间；上半部的左侧被文字挡住。
    final second = await rows();
    expect(second, hasLength(first.length));
    expect(second.sublist(18, 30), first.sublist(18, 30));
    // 是占满整项的圆角方块：左右都贴着边缘，只有四角收进去。
    expect(first, hasLength(36));
    expect(first.sublist(18, 30).toSet(), {(24, 231)});
    expect(first.sublist(6, 30).every((row) => row.$2 == 231), isTrue);
    expect(tester.getRect(find.text('Item')), label);
    skinMotionToggle(tester.element(find.text('Item')), app)!.toggle();
    await tester.pumpAndSettle();
    final still = await rows();
    await tester.pump(const Duration(milliseconds: 850));
    expect(await rows(), still);
  });

  testWidgets('horizontal tabs cover the track at every size and keep its rounded ends', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.runAsync(() => app.setSkin('street'));
    const options = [V2SelectOption(value: 0, label: 'First'), V2SelectOption(value: 1, label: 'Second'), V2SelectOption(value: 2, label: 'Third')];
    final key = GlobalKey();
    Future<Rect> show(int value, {double? width}) async {
      await tester.pumpWidget(_host(app, scroll: false, Center(child: RepaintBoundary(key: key, child: Padding(
        padding: const EdgeInsets.all(12),
        child: SizedBox(width: width, child: StudioSegmentedControl(value: value, options: options, onChanged: (_) {})),
      )))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final origin = tester.getTopLeft(find.byKey(key));
      return tester.getRect(find.byType(StudioSegmentedControl<int>)).shift(-origin);
    }

    // 每一行底板的左右边缘，以图片左上角为原点。
    Future<Map<int, (int, int)>> rows() async => (await tester.runAsync(() async {
          final image = await tester.renderObject<RenderRepaintBoundary>(find.byKey(key)).toImage();
          try {
            final rgba = (await image.toByteData())!.buffer.asUint8List(), result = <int, (int, int)>{};
            for (var y = 0; y < image.height; y++) {
              for (var x = 0; x < image.width; x++) {
                final at = 4 * (y * image.width + x);
                if (rgba[at] > 120 && rgba[at + 1] > 150 && rgba[at + 2] < 40) result[y] = (result[y]?.$1 ?? x, x);
              }
            }
            return result;
          } finally {
            image.dispose();
          }
        }))!;
    Future<void> at(int ms) => tester.pump(Duration(milliseconds: (1700 + ms - SkinClock.instance.seconds * 1000 % 1700).round()));

    for (final value in [0, 1, 2]) {
      final track = await show(value);
      await at(0);
      final large = await rows();
      await at(850);
      final small = await rows(), top = small.keys.first, bottom = small.keys.last, middle = track.center.dy.round();
      expect(large.length, greaterThan(small.length + 2));
      // 最小时仍盖住轨道的外框。
      expect(top, lessThanOrEqualTo(track.top));
      expect(bottom, greaterThanOrEqualTo(track.bottom - 1));
      final (left, right) = small[middle]!;
      if (value == 0) expect(left, lessThanOrEqualTo(track.left));
      if (value == 2) expect(right, greaterThanOrEqualTo(track.right - 1));
      // 靠边的一侧上下对称，另一侧上边比下边靠右。
      int leftAt(int y) => small[y]!.$1;
      int rightAt(int y) => small[y]!.$2;
      expect(leftAt(top + 9) - leftAt(bottom - 9), value == 0 ? closeTo(0, 1) : greaterThan(4));
      expect(rightAt(top + 9) - rightAt(bottom - 9), value == 2 ? closeTo(0, 1) : greaterThan(4));
    }

    // 放不下时可以左右滚动，底板不超出轨道。
    final track = await show(0, width: 120);
    await at(0);
    final cut = await rows();
    expect(cut.keys.first, greaterThanOrEqualTo(track.top));
    expect(cut.keys.last, lessThan(track.bottom));
    expect(cut.values.map((row) => row.$1).reduce(math.min), greaterThanOrEqualTo(track.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrollbars follow the skin', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.pumpWidget(_host(app, const Text('x')));
    ScrollbarThemeData bar() => Theme.of(tester.element(find.text('x'))).scrollbarTheme;
    expect(bar().radius, const Radius.circular(999));

    await tester.runAsync(() => app.setSkin('terminal'));
    await tester.pumpAndSettle();
    expect(bar().radius, Radius.zero);
    expect(bar().thickness!.resolve({}), 5);
    expect(bar().thumbColor!.resolve({}), const Color(0xFF33D1FF));
    expect(bar().thumbColor!.resolve({WidgetState.hovered}), isNot(const Color(0xFF33D1FF)));
  });

  testWidgets('an empty checkbox keeps its border', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.runAsync(() => app.setSkin('tactical'));
    await tester.pumpWidget(_host(app, Checkbox(value: false, onChanged: (_) {})));
    await tester.pumpAndSettle();
    final border = app.skin!.skin.parts['checkbox']![Brightness.light == Theme.of(tester.element(find.byType(Checkbox))).brightness ? SkinMode.light : SkinMode.dark]!.normal.border!;
    expect(find.byType(Checkbox), paints..path(style: PaintingStyle.fill)..path(style: PaintingStyle.stroke, color: border.color, strokeWidth: border.width));
  });

  testWidgets('a dark-only skin explains why the mode cannot be switched', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await app.setThemeMode(ThemeMode.light);
    await tester.pumpWidget(_host(
      app,
      Builder(builder: (context) => TextButton(onPressed: () => switchThemeMode(context, app), child: const Text('切换'))),
    ));
    final note = find.textContaining('不能切换为浅色');
    await tester.tap(find.text('切换'));
    await tester.pump();
    expect(app.themeMode, isNot(ThemeMode.light));
    expect(note, findsNothing);

    await app.setThemeMode(ThemeMode.light);
    await tester.runAsync(() => app.setSkin('street'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('切换'));
    await tester.pump();
    expect(note, findsOneWidget);
    expect(app.themeMode, ThemeMode.light);
    expect(app.shownThemeMode, ThemeMode.dark);
  });

  testWidgets('the page header shows its English name only when the skin asks for it', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.pumpWidget(_host(app, const V2PageHeader(title: '数据统计', pageName: 'STATISTICS')));
    final height = tester.getSize(find.byType(V2PageHeader)).height;
    Finder named() => find.byWidgetPredicate(
        (widget) => widget is Container && widget.decoration is SkinDecoration && (widget.decoration! as SkinDecoration).pageName == 'STATISTICS');
    expect(named(), findsNothing);

    await tester.runAsync(() => app.setSkin('industrial'));
    await tester.pumpAndSettle();
    expect(named(), findsOneWidget);
    expect(tester.getSize(find.byType(V2PageHeader)).height, greaterThan(height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a phone the page number is not cut off and the description starts below it', (tester) async {
    tester.view.physicalSize = const Size(393, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    for (final skin in ['terminal', 'tactical']) {
      await tester.runAsync(() => app.setSkin(skin));
      await tester.pumpWidget(_host(app, const V2PageHeader(title: '控制', pageName: 'CONTROL')));
      await tester.pumpAndSettle();
      final box = AppTokens.of(tester.element(find.text('控制'))).skinBox('page.header')!;
      final height = SkinDecoration.pageNameHeight(box, 'CONTROL', 393);
      expect(height, inInclusiveRange(40, 74 * skinIndexHeight), reason: skin);
      expect(tester.getSize(find.byType(V2PageHeader)).height, greaterThanOrEqualTo(height), reason: skin);

      await tester.pumpWidget(_host(app, V2PageHeader(title: '控制', pageName: 'CONTROL', description: '说明' * 30)));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('说明' * 30)).dy - tester.getTopLeft(find.byType(V2PageHeader)).dy, greaterThanOrEqualTo(height), reason: skin);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('pages on top of each other look like one page', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.runAsync(() => app.setSkin('terminal'));
    await tester.pumpWidget(_host(app, const Text('x')));
    final tokens = AppTokens.of(tester.element(find.text('x')));
    List<String> kinds(bool covered) => [for (final mark in (tokens.page(tokens.background, covered: covered) as SkinDecoration).box.marks) mark.kind];
    expect(kinds(false), contains('text'));
    expect(kinds(true), isNot(contains('text')));
    expect(kinds(true), contains('dots'));
    expect(tokens.page(Colors.transparent, covered: true), isA<BoxDecoration>());

    // The lettering at the bottom stays above the system gesture area.
    tester.view.viewPadding = FakeViewPadding(bottom: 16 * tester.view.devicePixelRatio);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(app, scroll: false, SkinSurface(decoration: tokens.page(tokens.background), child: const SizedBox.expand())));
    final looks = tester.widgetList<DecoratedBox>(find.descendant(of: find.byType(SkinSurface), matching: find.byType(DecoratedBox))).map((box) => box.decoration);
    expect(looks.whereType<SkinDecoration>().where((look) => look.box.marks.any((mark) => mark.kind == 'text')).single.safeBottom, 16);

    // Pages on top of each other share one pattern, wherever the inner one starts.
    final page = tokens.page(tokens.background);
    await tester.pumpWidget(_host(app, scroll: false, SkinSurface(
      decoration: page,
      child: Padding(padding: const EdgeInsets.only(top: 40, bottom: 74), child: Transform.translate(offset: const Offset(30, 0), child: SkinSurface(decoration: page, child: const SizedBox.expand()))),
    )));
    final outer = tester.renderObject<RenderBox>(find.byType(SkinSurface).first), inner = tester.renderObject<RenderBox>(find.byType(SkinSurface).last);
    expect(skinFrame(outer), Offset.zero & outer.size);
    expect(skinFrame(inner), const Offset(0, -40) & outer.size);
    await tester.pumpWidget(_host(app, scroll: false, SkinSurface(
      decoration: page,
      child: Padding(padding: const EdgeInsets.only(left: 200), child: SkinSurface(decoration: page, child: const SizedBox.expand())),
    )));
    final beside = tester.renderObject<RenderBox>(find.byType(SkinSurface).last);
    expect(skinFrame(beside), Offset.zero & beside.size);
  });

  testWidgets('progress bars use the load colors of the skin and stop moving with the effects', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.pumpWidget(_host(app, const StudioProgressBar(value: 0.4)));
    AppTokens tokens() => AppTokens.of(tester.element(find.byType(StudioProgressBar)));
    expect([10.0, 69.9, 70.0, 89.9, 90.0].map(tokens().loadColor), const [
      Color(0xFF22C55E), Color(0xFF22C55E), Color(0xFFF59E0B), Color(0xFFF59E0B), Color(0xFFEF4444),
    ]);
    Finder tip() => find.descendant(of: find.byType(SkinTip), matching: find.byType(ClipPath));
    expect(tip(), findsNothing);

    await tester.runAsync(() => app.setSkin('terminal'));
    await tester.pumpAndSettle();
    final colors = app.skin!.skin.colors[tokens().skin!.mode]!;
    expect([10.0, 70.0, 90.0].map(tokens().loadColor), [colors['loadLow'], colors['loadMedium'], colors['loadHigh']]);
    expect(tokens().skinColor('chart2', Colors.white), colors['chart2']);
    final paint = find.descendant(of: find.byType(SkinTip), matching: find.byWidgetPredicate((widget) => widget is CustomPaint && widget.foregroundPainter != null));
    expect(tip(), findsOneWidget);
    // Between the filled part and its end is a gap.
    final size = tester.getSize(tip()), clip = tester.widget<ClipPath>(tip()).clipper!.getClip(size);
    expect([size.width - 1, size.width - 5, size.width - 8].map((x) => clip.contains(Offset(x, size.height / 2))), [true, false, true]);
    await tester.pump(const Duration(milliseconds: 1600));
    expect(paint, paints..rect());

    await app.updatePersonalization(app.personalization.copyWith(skinStill: true));
    await tester.pumpAndSettle();
    expect(tip(), findsOneWidget);
    expect(paint, isNot(paints..rect()));
  });

  testWidgets('every skin has its own loading animation', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    final builtIn = [for (final skin in (await tester.runAsync(builtinSkins))!) skin.id], sizes = <String, Size>{};
    for (final skin in builtIn) {
      await tester.runAsync(() => app.setSkin(skin));
      await tester.pumpWidget(_host(app, const Row(children: [StudioLoading(), StudioLoading(showLabel: false)])));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: skin);
      sizes[skin] = tester.getSize(find.byType(StudioLoading).first);
      // 潮酷的动画本身就是文字，旁边已有说明时也照常显示。
      final plain = tester.getSize(find.byType(StudioLoading).last);
      expect(plain, skin == 'street' ? sizes[skin] : predicate<Size>((size) => size.height < sizes[skin]!.height), reason: skin);
      expect(tester.takeException(), isNull, reason: skin);
    }
    expect(sizes.values.toSet(), hasLength(builtIn.length));
  });

  /// 画面里明亮的像素所在的列与行。
  Future<({Set<int> columns, Set<int> rows})> lit(WidgetTester tester, GlobalKey key) async => (await tester.runAsync(() async {
        final image = await tester.renderObject<RenderRepaintBoundary>(find.byKey(key)).toImage();
        try {
          final rgba = (await image.toByteData())!.buffer.asUint8List(), columns = <int>{}, rows = <int>{};
          for (var i = 0; i < rgba.length; i += 4) {
            if (rgba[i] < 120 || rgba[i + 1] < 150 || rgba[i + 2] > 60) continue;
            columns.add(i ~/ 4 % image.width);
            rows.add(i ~/ 4 ~/ image.width);
          }
          return (columns: columns, rows: rows);
        } finally {
          image.dispose();
        }
      }))!;

  Future<AppState> street(WidgetTester tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.runAsync(() => app.setSkin('street'));
    return app;
  }

  testWidgets('the loading letters rise and leave one by one inside their own box', (tester) async {
    final app = await street(tester), key = GlobalKey();
    await tester.pumpWidget(_host(app, scroll: false, ColoredBox(color: Colors.black, child: Center(child: RepaintBoundary(key: key, child: const Padding(
      padding: EdgeInsets.all(20),
      child: StudioLoading(),
    ))))));
    final size = tester.getSize(find.byType(StudioLoading)), right = 20 + size.width;
    // 刚开始时一个字母都没有露出。
    expect((await lit(tester, key)).columns, isEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    final rising = await lit(tester, key);
    expect(rising.columns.where((x) => x < 60), isNotEmpty);
    expect(rising.columns.where((x) => x > right - 40), isEmpty);
    await tester.pump(const Duration(milliseconds: 600));
    final full = await lit(tester, key);
    expect(full.columns.where((x) => x > right - 40), isNotEmpty);
    await tester.pump(const Duration(milliseconds: 750));
    final leaving = await lit(tester, key);
    expect(leaving.columns.where((x) => x < 60), isEmpty);
    expect(leaving.columns.where((x) => x > right - 40), isNotEmpty);
    // 超出上下边缘的部分被切掉。
    for (final frame in [rising, full, leaving]) {
      expect(frame.rows.every((y) => y >= 20 && y < 20 + size.height), isTrue);
    }

    // 要求减少动态效果时显示全部文字，不再移动。
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    final still = await lit(tester, key);
    expect([still.columns, still.rows], [full.columns, full.rows]);
  });

  testWidgets('page changes are covered first and switch at once when the effects are stopped', (tester) async {
    final app = await street(tester);
    var page = 'old';
    late StateSetter update;
    await tester.pumpWidget(_host(app, scroll: false, SkinSweep(child: StatefulBuilder(builder: (_, set) {
      update = set;
      return Center(child: Text(page));
    }))));
    void go(String next) => update(() => page = next);
    final cover = find.byWidgetPredicate((widget) => widget is CustomPaint && '${widget.painter.runtimeType}' == '_SweepPainter');
    SkinSweep.run('FIRST', () => go('first'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(cover, findsOneWidget);
    expect(find.text('old'), findsOneWidget);
    // 盖住期间改选另一页，只切换一次。
    SkinSweep.run('SECOND', () => go('second'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('second'), findsOneWidget);
    expect(cover, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(cover, findsNothing);

    await app.updatePersonalization(app.personalization.copyWith(skinStill: true));
    await tester.pumpAndSettle();
    SkinSweep.run('THIRD', () => go('third'));
    await tester.pump();
    expect(find.text('third'), findsOneWidget);
    expect(cover, findsNothing);
  });

  test('every page the menu opens has its own English name', () {
    expect(skinPageNameOf('/'), 'OVERVIEW');
    expect(skinPageNameOf('/sub/groups?tab=requests'), 'GROUPS');
    expect(skinPageNameOf('/settings?section=about'), 'SETTINGS');
    for (final item in [...appPrimaryNavItems, ...appSecondaryDirectItems, ...appTopLevelToolItems, ...appModuleNavItems, ...appSystemNavItems, ...appAllModuleGroups.expand((group) => group.children)]) {
      if (item.path != '/') expect(skinPageNameOf(item.path), isNot('OVERVIEW'), reason: item.path);
    }
  });

  testWidgets('primary buttons carry the English words of their label', (tester) async {
    final app = await street(tester);
    await tester.pumpWidget(_host(app, const SizedBox()));
    final l10n = AppLocalizations.of(tester.element(find.byType(SizedBox).first));
    expect(skinButtonWords(l10n, l10n.t('adapters.add')), 'ADD CONNECTION');
    // 通用的文字与没有对应英文的文字沿用箭头。
    expect(skinButtonWords(l10n, l10n.t('common.save')), '');
    expect(skinButtonWords(l10n, '希亞'), '');
    await tester.pumpWidget(_host(app, Row(children: [
      V2Button(label: l10n.t('adapters.add'), onPressed: () {}),
      V2Button(label: l10n.t('common.save'), onPressed: () {}),
      V2Button(label: l10n.t('adapters.add'), variant: V2ButtonVariant.outline, onPressed: () {}),
    ])));
    List<bool> words() => [for (final button in tester.widgetList<SkinContainer>(find.byType(SkinContainer))) button.words != null];
    expect(words(), [true, false, false]);
    // 停止特效后文字停住，不换成箭头。
    await app.updatePersonalization(app.personalization.copyWith(skinStill: true));
    await tester.pumpAndSettle();
    expect(words(), [true, false, false]);
  });

  testWidgets('dialogs blur and darken the page and keep their content on a dark panel', (tester) async {
    final app = await street(tester);
    await tester.pumpWidget(_host(app, scroll: false, Builder(builder: (context) => Center(child: V2Button(
      label: 'Open',
      onPressed: () => showConfirmDialog(context, title: 'Title', message: 'Message'),
    )))));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final scrim = find.byWidgetPredicate((widget) => '${widget.runtimeType}' == 'SkinScrim');
    expect(scrim, findsOneWidget);
    expect(find.descendant(of: scrim, matching: find.byType(BackdropFilter)), findsOneWidget);
    final panel = tester.getRect(find.byType(SkinDialogBody));
    expect(panel.contains(tester.getCenter(find.text('Message'))), isTrue);
    expect(tester.getRect(find.text('Title')).bottom, lessThan(panel.top));
    expect(tester.getRect(find.byType(V2Button).last).top, greaterThan(panel.bottom));
    // 点按空白处仍然可以关闭，遮罩随之移除。
    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(scrim, findsNothing);
    expect(find.text('Title'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('update and warning marks are drawn by the skin and fall back to the default ones', (tester) async {
    final app = await street(tester);
    await tester.pumpWidget(_host(app, const Row(children: [
      SkinSign('new', size: 12, child: Text('dot')),
      SkinSign('alert', size: 18, child: Text('icon')),
    ])));
    expect(find.byType(Text), findsNothing);
    expect(tester.getSize(find.byType(SkinSign).last), const Size(20, 18));
    await tester.runAsync(() => app.setSkin('terminal'));
    await tester.pumpAndSettle();
    expect(find.text('dot'), findsOneWidget);
    expect(find.text('icon'), findsOneWidget);
  });

  testWidgets('the NEW mark lies on the title and takes no room from it', (tester) async {
    final app = await street(tester);
    Future<double> width(bool isNew) async {
      await tester.pumpWidget(_host(app, StudioGroupedRow(title: 'Update', value: 'v1.2.3', isNew: isNew, showChevron: true, onTap: () {})));
      return tester.getRect(find.text('v1.2.3')).right;
    }
    final plain = await width(false);
    expect(find.byType(SkinSign), findsNothing);
    expect(await width(true), plain);
    final mark = tester.getRect(find.byType(SkinSign)), title = tester.getRect(find.text('Update'));
    expect(mark.left, lessThan(title.left));
    expect(mark.bottom, lessThan(title.center.dy));
    // 没有标记的皮肤仍然显示红点。
    await tester.runAsync(() => app.setSkin('terminal'));
    await tester.pumpAndSettle();
    expect(find.byType(SkinSign), findsNothing);
    expect(tester.getRect(find.text('v1.2.3')).right, lessThan(plain));
  });

  testWidgets('the switch thumb looks the same on and off', (tester) async {
    final app = await street(tester);
    await tester.pumpWidget(_host(app, V2Switch(value: true, onChanged: (_) {})));
    final tokens = AppTokens.of(tester.element(find.byType(V2Switch)));
    expect(tokens.skinBox('switch.thumb', {SkinState.selected})!.values, tokens.skinBox('switch.thumb')!.values);
    expect(tokens.skinBox('switch', {SkinState.selected})!.values['fill'], isNot(tokens.skinBox('switch')!.values['fill']));
  });

  testWidgets('previous and next buttons light their ring only while pressed', (tester) async {
    final app = await street(tester);
    await tester.pumpWidget(_host(app, scroll: false, Center(child: V2Button(step: true, size: V2ButtonSize.icon, variant: V2ButtonVariant.outline, icon: Icons.chevron_left, onPressed: () {}))));
    expect(tester.widget<SkinContainer>(find.byType(SkinContainer)).part, 'button.step');
    final bounds = tester.getRect(find.byType(V2Button));
    final press = await tester.startGesture(bounds.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<SkinContainer>(find.byType(SkinContainer)).states, contains(SkinState.pressed));
    expect(tester.getRect(find.byType(V2Button)), bounds);
    await press.up();
    await tester.runAsync(() => app.setSkin('terminal'));
    await tester.pumpAndSettle();
    // 没有单独设置的皮肤沿用描边按钮的外观。
    final tokens = AppTokens.of(tester.element(find.byType(V2Button)));
    for (final key in ['fill', 'text']) {
      expect(tokens.skinBox('button.step')!.values[key], tokens.skinBox('button.outline')!.values[key], reason: key);
    }
    expect(tester.widget<Icon>(find.byType(Icon)).size, 15.5);
  });

  test('every page name in the App has a number', () {
    final names = {
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((file) => file.path.endsWith('.dart')))
        for (final match in RegExp("pageName: '([^']+)'").allMatches(file.readAsStringSync())) match.group(1),
    };
    expect(names, isNotEmpty);
    expect(skinPages, containsAll(names));
  });

  testWidgets('page effects play, stop at once, and stay stopped after a restart', (tester) async {
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    ({String label, VoidCallback toggle})? button;
    await tester.pumpWidget(_host(
      app,
      scroll: false,
      Consumer<AppState>(builder: (context, app, _) {
        final motion = skinMotionToggle(context, app);
        button = motion == null ? null : (label: motion.label, toggle: motion.toggle);
        return const StudioCanvas(child: Center(child: TextField()));
      }),
    ));
    final backdrop = find.descendant(of: find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_Backdrop'), matching: find.byType(CustomPaint));
    bool playing() => tester.widget<CustomPaint>(backdrop).willChange;
    final letters = paints..path(style: PaintingStyle.fill);
    await tester.enterText(find.byType(TextField), '希亚');
    expect(button, isNull);
    expect(backdrop, findsNothing);

    await tester.runAsync(() => app.setSkin('terminal'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(playing(), isTrue);
    expect(backdrop, letters);
    expect(button!.label, '停止特效');
    expect(find.text('希亚'), findsOneWidget);

    button!.toggle();
    // The large letters stay, but nothing keeps drawing once the effects are stopped.
    await tester.pumpAndSettle();
    expect(playing(), isFalse);
    expect(backdrop, letters);
    expect(button!.label, '播放特效');
    expect(find.text('希亚'), findsOneWidget);
    final next = _app();
    addTearDown(next.dispose);
    await tester.runAsync(() => next.initialize(autoProbe: false, discoverLocalCore: false));
    expect(next.skin?.skin.id, 'terminal');
    expect(next.personalization.skinStill, isTrue);

    button!.toggle();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(playing(), isTrue);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    expect(playing(), isFalse);
    expect(button, isNull);
  });

  testWidgets('the glow on the About page leaves the background of a skin unbroken', (tester) async {
    tester.view.physicalSize = const Size(686, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = await street(tester);
    await app.updatePersonalization(app.personalization.copyWith(skinStill: true));
    final key = GlobalKey();
    // 光晕宽 520，左侧边缘在 83。取边缘内侧、没有内容的一块。
    Future<List<int>> edge(Widget child) async {
      await tester.pumpWidget(_host(app, scroll: false, RepaintBoundary(key: key, child: StudioCanvas(child: child))));
      await tester.pump(const Duration(seconds: 1));
      return (await tester.runAsync(() async {
        final image = tester.renderObject<RenderRepaintBoundary>(find.byKey(key)).toImageSync(), data = (await image.toByteData())!;
        final result = [for (var y = 0; y < 180; y++) for (var x = 84; x < 96; x++) data.getUint8((y * image.width + x) * 4 + 1)];
        image.dispose();
        return result;
      }))!;
    }
    final page = await edge(const AboutScrollHost(mobileMode: false)), bare = await edge(const SizedBox.expand());
    expect(bare.reduce(math.max), greaterThan(18));
    expect([for (final (i, value) in page.indexed) (value - bare[i]).abs()].reduce(math.max), lessThan(8));
  });

  testWidgets('the login card opens between two housings and fits a phone', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = _app(login: true);
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: true, discoverLocalCore: false));
    await tester.runAsync(() => app.setSkin('street'));
    await tester.pumpWidget(_host(app, scroll: false, const AuthGate(child: SizedBox())));
    await tester.pump(const Duration(seconds: 1));
    final card = find.byType(SkinLoginCard), art = find.descendant(of: card, matching: find.byType(RawImage));
    final title = find.text('登录 D.N'), password = find.byType(TextField);
    expect(tester.getSize(card).width, 704);
    // 图案从左上角伸出卡片，标题与输入框排在它的右侧。
    expect(tester.getRect(art).left, lessThan(tester.getRect(card).left));
    expect(tester.getRect(title).left, greaterThan(tester.getRect(card).left + 240));
    expect(tester.getRect(password).left, tester.getRect(title).left);

    tester.view.physicalSize = const Size(360, 800);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getSize(card).width, 320);
    expect(tester.getRect(password).left, lessThan(tester.getRect(title).left));
    expect(tester.getRect(password).top, greaterThan(tester.getRect(title).bottom));
    expect(tester.takeException(), isNull);

    // 没有外框的皮肤仍然使用默认的卡片。
    await tester.runAsync(() => app.setSkin('terminal'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(card, findsNothing);
    expect(title, findsNothing);
    expect(password, findsOneWidget);
  });

  testWidgets('the border of a card stays visible beside its rows', (tester) async {
    tester.view.physicalSize = const Size(400, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final json = jsonDecode(File('assets/skins/street/skin.json').readAsStringSync()) as Map<String, dynamic>, parts = json['parts'] as Map<String, dynamic>;
    (parts['card'] as Map<String, dynamic>)['border'] = {'color': '#FF0000', 'width': 3};
    // 内置皮肤不填写行的底色；用户的皮肤填写了也不会盖住卡片的外框。
    expect((parts['row'] as Map<String, dynamic>).containsKey('fill'), isFalse);
    for (final fill in [null, '#00FF00']) {
      if (fill != null) (parts['row'] as Map<String, dynamic>)['fill'] = fill;
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark(const PersonalizationConfig(), LoadedSkin(parseSkin(json).skin!)),
        home: Scaffold(body: RepaintBoundary(key: key, child: const StudioGroupedSection(children: [StudioGroupedRow(title: 'One'), StudioGroupedRow(title: 'Two')]))),
      ));
      await tester.pump(const Duration(seconds: 1));
      final (edge, inside) = (await tester.runAsync(() async {
        final image = tester.renderObject<RenderRepaintBoundary>(find.byKey(key)).toImageSync(), data = (await image.toByteData())!;
        int at(int x) => data.getUint32((image.height ~/ 4 * image.width + x) * 4);
        final result = (at(1), at(8));
        image.dispose();
        return result;
      }))!;
      expect(edge, 0xFF0000FF, reason: '$fill');
      expect(inside == 0x00FF00FF, fill != null);
    }
  });

  testWidgets('stopped effects rest on the color of the effect', (tester) async {
    final skin = LoadedSkin(parseSkin(jsonDecode(File('assets/skins/street/skin.json').readAsStringSync()) as Map<String, dynamic>).skin!);
    late ThemeData theme;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(const PersonalizationConfig(skinStill: true), skin),
      home: Scaffold(body: Builder(builder: (context) {
        theme = Theme.of(context);
        return Column(children: [
          StudioSegmentedControl(value: 0, options: const [V2SelectOption(value: 0, label: 'All'), V2SelectOption(value: 1, label: 'Live')], onChanged: (_) {}),
          const SkinContainer('nav.item', states: {SkinState.selected}, decoration: BoxDecoration(), child: SizedBox(width: 80, height: 40)),
          const SkinContainer('nav.item', states: {SkinState.selected, SkinState.pressed}, decoration: BoxDecoration(), child: SizedBox(width: 80, height: 40)),
        ]);
      })),
    ));
    await tester.pump(const Duration(seconds: 1));
    final fills = [
      for (final paint in tester.widgetList<CustomPaint>(find.byType(CustomPaint)))
        if ('${paint.painter.runtimeType}' == '_PopPainter') ((paint.painter! as dynamic).look as SkinDecoration).box.values['fill'],
    ];
    // 选中的选项卡与导航项停在 color；没有选中的没有底色，按下时显示按下的底色。
    expect(fills, [const Color(0xFF9BCD00), null, const Color(0xFF9BCD00), const Color(0xFFC2DC00)]);
    final focused = WidgetStateProperty.resolveAs<InputBorder?>(theme.inputDecorationTheme.border, {WidgetState.focused});
    expect(((focused! as dynamic).decoration as SkinDecoration).box.border!.color, const Color(0xFF9BCD00));
  });

  testWidgets('the options of a skin decide its tabs, words, marks and page change', (tester) async {
    tester.view.physicalSize = const Size(600, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final json = jsonDecode(File('assets/skins/street/skin.json').readAsStringSync()) as Map<String, dynamic>;
    LoadedSkin skin(void Function(Map<String, dynamic> parts) change) {
      final copy = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
      change(copy['parts'] as Map<String, dynamic>);
      final (skin: parsed, issues: _) = parseSkin(copy);
      return LoadedSkin(parsed!);
    }

    final key = GlobalKey();
    Future<void> show(LoadedSkin skin) => tester.pumpWidget(MaterialApp(
          theme: AppTheme.dark(const PersonalizationConfig(), skin),
          locale: const Locale('zh', 'Hans'),
          supportedLocales: const [Locale('zh', 'Hans')],
          localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
          home: Scaffold(body: RepaintBoundary(key: key, child: SkinSweep(child: Column(children: [
            StudioSegmentedControl(value: 0, options: const [V2SelectOption(value: 0, label: 'All'), V2SelectOption(value: 1, label: 'Live')], onChanged: (_) {}),
            const SkinSign('new', size: 10, child: SizedBox()),
            Builder(builder: (context) => V2Button(label: AppLocalizations.of(context).t('adapters.add'), onPressed: () {})),
          ])))),
        ));
    // 选项卡的斜边底板、按钮里的英文与标记的宽度。
    (List<bool>, bool, double) look() => (
          [for (final paint in tester.widgetList<CustomPaint>(find.descendant(of: find.byType(StudioSegmentedControl<int>), matching: find.byType(CustomPaint)))) if ('${paint.painter.runtimeType}' == '_PopPainter') (paint.painter! as dynamic).spot != null],
          tester.widget<SkinContainer>(find.descendant(of: find.byType(V2Button), matching: find.byType(SkinContainer))).words != null,
          tester.getSize(find.byType(SkinSign)).width,
        );
    /// 过场进行到一半时，左右两侧是否已被色块盖住。
    Future<(bool, bool)> covered() async {
      SkinSweep.run('GROUPS', () {});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      final sides = (await tester.runAsync(() async {
        final image = tester.renderObject<RenderRepaintBoundary>(find.byKey(key)).toImageSync();
        final data = (await image.toByteData())!;
        bool green(int x) => data.getUint8((300 * image.width + x) * 4 + 1) > 120;
        final result = (green(3), green(image.width - 4));
        image.dispose();
        return result;
      }))!;
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      return sides;
    }

    await show(skin((_) {}));
    await tester.pump(const Duration(milliseconds: 300));
    final (plates, words, width) = look();
    // 没有选中的一项平时没有底板。
    expect(plates, [true, false]);
    expect(words, isTrue);
    expect(await covered(), (false, true));

    await show(skin((parts) {
      void motion(String part, Map<String, Object> options) => ((parts[part] as Map<String, dynamic>)['motion'] as Map<String, dynamic>).addAll(options);
      motion('tabs.item', {'plate': false});
      motion('button.primary', {'words': false});
      (parts['sign.new'] as Map<String, dynamic>)['label'] = 'UP';
      for (final effect in (parts['page'] as Map<String, dynamic>)['effects'] as List) {
        if ((effect as Map<String, dynamic>)['kind'] == 'sweep') effect.addAll({'to': 'right', 'edge': 'straight'});
      }
    }));
    await tester.pump(const Duration(milliseconds: 300));
    final (flat, arrows, short) = look();
    expect(flat, [false, false]);
    expect(arrows, isFalse);
    expect(short, lessThan(width));
    expect(await covered(), (true, false));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the login page and loading animation follow the skin', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = _app(login: true);
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: true, discoverLocalCore: false));
    await app.updatePersonalization(app.personalization.copyWith(skinStill: true));
    await tester.pumpWidget(_host(app, scroll: false, const AuthGate(child: SizedBox())));
    await tester.pump(const Duration(seconds: 1));
    final password = find.byType(TextField);
    expect(password, findsOneWidget);
    expect(tester.getCenter(password).dx, closeTo(640, 60));

    await tester.runAsync(() => app.setSkin('terminal'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getCenter(password).dx, greaterThan(800));
    // The dice made of particles are still drawn while the effects are stopped.
    expect(
      find.descendant(of: find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_Backdrop'), matching: find.byType(CustomPaint)),
      paints..something((method, _) => method == #drawRawPoints),
    );
    expect(
      find.byWidgetPredicate((widget) => widget is SkinSurface && widget.decoration is SkinDecoration && (widget.decoration as SkinDecoration).pageName == skinLoginName),
      findsOneWidget,
    );
    tester.view.physicalSize = const Size(390, 800);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getCenter(password).dx, closeTo(195, 60));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(_host(app, const Center(child: StudioLoading())));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.runAsync(() => app.setSkin(''));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  /// 使用自带图形与字体的皮肤：缺了左上与右上两角的底板、实心方块、线条方框，以及两个字的字体。
  LoadedSkin drawn(Map<String, Object?> parts) {
    final (:skin, :issues) = parseSkin(jsonDecode(jsonEncode({
      'format': 1, 'id': 'drawn', 'name': 'Drawn', 'colors': {'dark': {'background': '#000000'}},
      'shapes': {
        'notch': {'width': 2000, 'path': 'M200 0L1800 0L2000 200L2000 1000L0 1000L0 200Z'},
        'block': {'width': 1000, 'path': 'M0 0L1000 0L1000 1000L0 1000Z'},
        'frame': {'width': 1000, 'path': 'M100 100L900 100L900 900L100 900Z', 'line': 100},
        'wave': {'width': 1000, 'path': 'M0 500C250 0 750 0 1000 500Q500 1000 0 500Z'},
      },
      'fonts': {'own': {'A': '1000 M0 0L1000 0L1000 1000L0 1000Z', '骰': '1200 M0 -200L1200 -200L1200 1200L0 1200Z'}},
      'parts': parts,
    })));
    expect([for (final issue in issues) if (issue.code != 'contrast') issue.toJson()], isEmpty);
    return LoadedSkin(skin!);
  }

  Widget dressed(LoadedSkin skin, Widget child, {bool still = false, bool reduced = false}) => MaterialApp(
        theme: AppTheme.dark(PersonalizationConfig(skinStill: still), skin),
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduced), child: child!),
        home: Scaffold(body: child),
      );

  test('a shape of the skin is the outline of a part and keeps its ends', () {
    final skin = drawn({'card': {'shape': {'style': 'custom', 'shape': '@notch', 'height': 40, 'slice': [12, 12, 12, 12]}, 'shadow': {'color': '#FFFFFF', 'blur': 8}}});
    final look = AppTheme.dark(const PersonalizationConfig(), skin).extension<AppTokens>()!.skinned('card', const BoxDecoration(color: Colors.white)) as SkinDecoration;
    expect(look.box.shape!.clipped, isTrue);
    for (final (size, notch) in [(const Size(300, 40), 8.0), (const Size(300, 160), 8.0), (const Size(12, 12), 4.0)]) {
      final path = look.getClipPath(const Offset(10, 20) & size, TextDirection.ltr).shift(const Offset(-10, -20));
      expect(path.contains(Offset(notch * .4, notch * .4)), isFalse, reason: '$size');
      expect(path.contains(Offset(size.width - notch * .4, notch * .4)), isFalse, reason: '$size');
      expect(path.contains(Offset(notch * .6, notch * .6)), isTrue, reason: '$size');
      expect(path.contains(Offset(size.width - notch * .6, notch * .6)), isTrue, reason: '$size');
      expect(path.getBounds(), rectMoreOrLessEquals(Offset.zero & size, epsilon: .01), reason: '$size');
    }
  });

  test('a font of the skin draws its own characters and borrows the rest', () {
    final own = drawn({'loading': {'label': {'text': '骰a', 'face': '@own', 'spacing': 0}}}).skin.parts['loading']![SkinMode.dark]!.normal.label!;
    // 小写的 a 与没有收录的字不在字体里：前者改用大写字母，后者去掉。
    expect(own.text, '骰A');
    expect(skinDrawable('骰子b', 24, own.face), '骰B');
    expect(skinLetters('骰A', 100, face: own.face).$1.width, moreOrLessEquals(220));
    expect(skinLetters('B', 100, face: own.face).$1.width, skinLetters('B', 100).$1.width);
    expect(skinOverhang('骰', own.face), moreOrLessEquals(.2));
    expect(skinOverhang('A', own.face), 0);
  });

  testWidgets('shapes lie at every spot, repeat as a pattern and leave no particles once stopped', (tester) async {
    const spots = {
      'tl': Offset(20, 20), 'top': Offset(110, 20), 'tr': Offset(180, 20), 'left': Offset(20, 110), 'center': Offset(110, 110), 'right': Offset(180, 110),
      'bl': Offset(20, 180), 'bottom': Offset(110, 180), 'br': Offset(180, 180),
    };
    final key = GlobalKey();
    Future<Color Function(Offset)> pixels() async => (await tester.runAsync(() async {
          final image = await tester.renderObject<RenderRepaintBoundary>(find.byKey(key)).toImage();
          final rgba = (await image.toByteData())!.buffer.asUint8List(), width = image.width;
          image.dispose();
          return (Offset at) {
            final i = (at.dy.floor() * width + at.dx.floor()) * 4;
            return Color.fromARGB(rgba[i + 3], rgba[i], rgba[i + 1], rgba[i + 2]);
          };
        }))!;
    Widget card(LoadedSkin skin, {bool still = false}) => dressed(skin, still: still, Center(child: RepaintBoundary(key: key, child: SizedBox.square(dimension: 200, child: Builder(builder: (context) =>
        SkinSurface(local: true, decoration: AppTokens.of(context).skinned('dialog', const BoxDecoration(color: Colors.black))))))));

    for (final at in spots.keys) {
      await tester.pumpWidget(card(drawn({'dialog': {'marks': [{'kind': 'shape', 'shape': '@block', 'at': at, 'size': 20, 'x': 10, 'y': 10, 'color': '#FF0000'}]}})));
      // MaterialApp 更换主题需要一小段时间。
      await tester.pump(const Duration(seconds: 1));
      final look = await pixels();
      for (final MapEntry(key: other, value: place) in spots.entries) {
        expect(look(place), other == at ? const Color(0xFFFF0000) : const Color(0xFF000000), reason: '$at $other');
      }
    }

    // 单双行错开：第二行的图形在第一行两个图形的中间。
    final tiled = drawn({'dialog': {'texture': {'kind': 'shape', 'shape': '@block', 'size': 20, 'gap': 20, 'color': '#00FF00'}}});
    expect(tiled.skin.parts['dialog']![SkinMode.dark]!.normal.texture!.period, (40.0, 80.0));
    await tester.pumpWidget(card(tiled));
    await tester.pump(const Duration(seconds: 1));
    final pattern = await pixels();
    for (final (at, filled) in const [(Offset(20, 20), true), (Offset(60, 20), true), (Offset(40, 20), false), (Offset(40, 60), true), (Offset(20, 60), false), (Offset(20, 100), true)]) {
      expect(pattern(at), filled ? const Color(0xFF00FF00) : const Color(0xFF000000), reason: '$at');
    }

    final busy = drawn({
      'dialog': {
        'texture': {'kind': 'shape', 'shape': '@frame', 'size': 12, 'rotate': 30, 'color': '#003300'},
        'effects': [
          {'kind': 'drift', 'to': 'tl'},
          {'kind': 'particles', 'shape': '@wave', 'size': 30, 'count': 150, 'color': '#0000FF'},
          {'kind': 'bands', 'text': '骰', 'face': '@own', 'shapes': ['@frame', '@wave'], 'color': '#330000'},
          {'kind': 'marquee', 'text': '骰A', 'face': '@own', 'color': '#330000'},
        ],
      },
    });
    final backdrop = find.descendant(of: find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_Backdrop'), matching: find.byType(CustomPaint));
    await tester.pumpWidget(card(busy));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 200));
    final particle = paints..something((method, arguments) => method == #drawPath && (arguments[1] as Paint).color.b > .3);
    expect(backdrop, particle);
    await tester.pumpWidget(card(busy, still: true));
    await tester.pumpAndSettle();
    expect(backdrop, isNot(particle));
    expect(backdrop, paints..path());
    expect(tester.takeException(), isNull);
  });

  testWidgets('shapes replace the loading ring and the marks', (tester) async {
    for (final move in skinSpinMoves.keys) {
      final skin = drawn({
        'loading': {'spinner': {'kind': 'shape', 'shape': '@notch', 'size': 60, 'move': move}, 'label': {'text': '骰', 'face': '@own', 'size': 10}},
        'sign.new': {'fill': '#FFFFFF', 'symbol': '@notch', 'motion': {'kind': 'hop'}},
        'sign.alert': {'fill': '#FFFFFF', 'symbol': '@frame'},
      });
      Widget page({bool reduced = false}) => dressed(skin, reduced: reduced, const Column(children: [
            StudioLoading(),
            SkinSign('new', size: 12, child: Text('dot')),
            SkinSign('alert', size: 18, child: Text('icon')),
          ]));
      await tester.pumpWidget(page());
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(Text), findsNothing);
      // 图形高 60，间隔 16，文字高 10。
      expect(tester.getSize(find.byType(StudioLoading)), const Size(120, 86));
      expect(tester.getSize(find.byType(SkinSign).first), const Size(24, 12));
      expect(tester.getSize(find.byType(SkinSign).last), const Size(18, 18));
      expect(tester.hasRunningAnimations, isTrue, reason: move);
      await tester.pumpWidget(page(reduced: true));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse, reason: move);
      expect(tester.takeException(), isNull, reason: move);
    }
  });

  testWidgets('quit navigation has its own colors without recoloring the confirmation', (tester) async {
    tester.view.physicalSize = const Size(1280, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.pumpWidget(_host(app, const SettingsPage(inModal: true, initialSection: 'appearance'), scroll: false));
    await tester.pump();

    final sidebar = find.byKey(const PageStorageKey<String>('settings-desktop-sidebar'));
    final label = find.descendant(of: sidebar, matching: find.byWidgetPredicate((w) => w is OverflowText && w.data == '退出程序'));
    final tile = find.ancestor(of: label, matching: find.byType(SkinContainer)).first;
    void checkInk(String part, Color expected) {
      expect(tester.widget<SkinContainer>(tile).part, part);
      expect(tester.widget<OverflowText>(label).style?.color, expected);
      expect(tester.widget<Icon>(find.descendant(of: tile, matching: find.byType(Icon))).color, expected);
    }

    await tester.ensureVisible(label);
    checkInk('nav.item', AppTokens.of(tester.element(label)).destructive);
    for (final id in ['industrial', 'seal-v1']) {
      await tester.runAsync(() => app.setSkin(id));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      if (id == 'industrial') checkInk('nav.item', AppTokens.of(tester.element(label)).destructive);
    }
    void checkQuit(Color fill) {
      checkInk('nav.destructive', const Color(0xFFFFFFFF));
      final container = tester.widget<SkinContainer>(tile);
      final box = AppTokens.of(tester.element(tile)).skinBox(container.part, container.states);
      expect(box?.values['fill'], fill);
    }
    checkQuit(const Color(0xFFBA3430));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(label));
    await tester.pump();
    checkQuit(const Color(0xFFCF3D35));
    await tester.tap(label);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    checkQuit(const Color(0xFFA92B28));
    final confirm = tester.widget<StudioGroupedRow>(find.widgetWithText(StudioGroupedRow, '确认退出程序'));
    expect(confirm.destructive, isTrue);
    expect((confirm.leading as Icon).color, const Color(0xFFDB2828));
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings: choose a skin, then return to the default', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = _app();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.pumpWidget(_host(app, const PersonalizationSettingsView()));
    await tester.pumpAndSettle();
    final accent = app.personalization.accentColorValue;
    final note = find.textContaining('由当前皮肤决定');
    expect(note, findsNothing);

    await tester.tap(find.text('工业'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(app.skin?.skin.id, 'industrial');
    expect(note, findsNWidgets(2));
    // The skin owns the accent colour: the swatches are shown but inactive.
    final other = presetAccentSwatches.firstWhere((swatch) => swatch.color.toARGB32() != accent);
    await tester.tap(find.byTooltip(other.name), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(app.personalization.accentColorValue, accent);

    await tester.tap(find.text('默认'));
    await tester.pumpAndSettle();
    expect(app.skin, isNull);
    expect(note, findsNothing);
    await tester.tap(find.byTooltip(other.name));
    await tester.pumpAndSettle();
    expect(app.personalization.accentColorValue, other.color.toARGB32());
  });

  testWidgets('settings: import a skin, keep it after a restart, then delete it', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final root = Directory.systemTemp.createTempSync('skins');
    addTearDown(() => root.deleteSync(recursive: true));
    final file = File('${root.path}/shia.json')
      ..writeAsStringSync('{"format":1,"id":"shia","name":{"zh-Hans":"希亚的皮肤"},"version":"1.0","author":"希亚","colors":{"light":{"primary":"#00C853"},"dark":{}},"parts":{}}');
    final app = _app()..skins = SkinLibrary(root);
    addTearDown(app.dispose);
    await tester.runAsync(() => app.initialize(autoProbe: false, discoverLocalCore: false));
    await tester.pumpWidget(_host(app, const PersonalizationSettingsView()));
    // Reading files takes real time, and each step continues only after a frame.
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
    }

    await tester.pumpAndSettle();
    await tester.tap(find.text('导入皮肤'));
    await tester.pumpAndSettle();
    // Without a system file chooser the path is typed in.
    await tester.enterText(find.byType(EditableText).last, file.path);
    await tester.tap(find.byType(V2Button).last);
    await until(() => find.text('导入皮肤“希亚的皮肤”？').evaluate().isNotEmpty);
    expect(find.text('导入皮肤“希亚的皮肤”？'), findsOneWidget);
    expect(find.textContaining('作者：希亚 · 版本 1.0'), findsOneWidget);
    await tester.tap(find.text('导入并使用'));
    await until(() => app.skin != null);
    expect(app.personalization.skinId, 'user:shia');
    expect(app.skin!.skin.colors[SkinMode.light]!['primary'], const Color(0xFF00C853));

    // Importing the same skin again replaces the one in use.
    file.writeAsStringSync(file.readAsStringSync().replaceFirst('#00C853', '#2962FF').replaceFirst('"1.0"', '"1.1"'));
    await tester.tap(find.text('导入皮肤'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, file.path);
    await tester.tap(find.byType(V2Button).last);
    await until(() => find.text('导入并使用').evaluate().isNotEmpty);
    expect(find.textContaining('版本 1.1'), findsOneWidget);
    await tester.tap(find.text('导入并使用'));
    await until(() => app.skin!.skin.version == '1.1');
    expect(app.skin!.skin.colors[SkinMode.light]!['primary'], const Color(0xFF2962FF));
    expect(AppTokens.of(tester.element(find.text('导入皮肤'))).primary, const Color(0xFF2962FF));
    expect(find.text('希亚的皮肤'), findsOneWidget);

    final restarted = _app()..skins = SkinLibrary(root);
    addTearDown(restarted.dispose);
    await tester.runAsync(() => restarted.initialize(autoProbe: false, discoverLocalCore: false));
    expect(restarted.skin?.id, 'user:shia');

    await tester.tap(find.text('删除“希亚的皮肤”'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(V2Button, '删除'));
    await until(() => find.text('希亚的皮肤').evaluate().isEmpty);
    expect(app.skin, isNull);
    expect(find.text('希亚的皮肤'), findsNothing);
    expect(File('${root.path}/skins/skin-shia.zip').existsSync(), isFalse);
  });
}
