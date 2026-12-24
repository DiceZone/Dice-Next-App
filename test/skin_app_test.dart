import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/personalization_settings_view.dart';
import 'package:dice_next_app/skin/skin_store.dart';
import 'package:dice_next_app/skin/skin_theme.dart';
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

AppState _app() {
  final jar = PersistentCookieJar();
  return AppState(
    cookieJar: jar,
    api: CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((_) async => http.Response('{}', 503)),
    ),
    ws: CoreWsClient(cookieJar: jar),
    enableWs: false,
  );
}

Widget _host(AppState app, Widget child) => ChangeNotifierProvider.value(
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
          home: Scaffold(body: SingleChildScrollView(child: child)),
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
