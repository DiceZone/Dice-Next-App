import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/auth/auth_gate.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/personalization_settings_view.dart';
import 'package:dice_next_app/skin/skin_spec.dart';
import 'package:dice_next_app/skin/skin_store.dart';
import 'package:dice_next_app/skin/skin_theme.dart';
import 'package:dice_next_app/skin/skin_widgets.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/theme/app_tokens.dart';
import 'package:dice_next_app/theme/personalization.dart';
import 'package:dice_next_app/widgets/theme_switch.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';
import 'package:flutter/gestures.dart';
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
      expect(sizes[skin]!.height, greaterThan(tester.getSize(find.byType(StudioLoading).last).height), reason: skin);
      expect(tester.takeException(), isNull, reason: skin);
    }
    expect(sizes.values.toSet(), hasLength(builtIn.length));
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
