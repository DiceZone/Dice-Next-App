import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/image_host_settings_page.dart';
import 'package:dice_next_app/pages/sn_banner_settings_page.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap(Widget child) => MaterialApp(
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
      home: Scaffold(
        body: Builder(
          builder: (context) => StudioSettingsNavScope(
            isDesktop: true,
            pushPage: ({required title, required builder, trailingBuilder}) =>
                Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (c) => Scaffold(body: builder(c)),
              ),
            ),
            popPage: () => Navigator.of(context).pop(),
            popCount: (_) {},
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppLocalizations.preloadAll();
  });

  void size(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('SN formats are translated and change the preview', (tester) async {
    size(tester);
    final saved = <Map<String, dynamic>>[];
    await tester.pumpWidget(_wrap(SnBannerSettingsPage(
      values: const {'qq_sn_banner': 'small_red'},
      onSave: (v) async => saved.add(v),
    )));
    await tester.pumpAndSettle();
    for (final label in ['彩色文字', '引用', '普通文字', '自定义格式', '关闭状态行']) {
      expect(find.text(label), findsOneWidget);
    }
    final preview = find.byKey(const ValueKey('sn-banner-preview'));
    const sample = '希亚 SAN50 HP0/0 DEX0';
    Finder status() => find.descendant(of: preview, matching: find.text(sample));
    expect(tester.widget<Text>(status()).style!.color, const Color(0xFFE5484D));

    await tester.tap(find.byKey(const ValueKey('sn-color-#0090FF')));
    await tester.pumpAndSettle();
    expect(saved.last, {'qq_sn_color': '#0090FF'});
    expect(tester.widget<Text>(status()).style!.color, const Color(0xFF0090FF));

    await tester.tap(find.byKey(const ValueKey('sn-banner-style-off')));
    await tester.pumpAndSettle();
    expect(saved.last, {'qq_sn_banner': 'off'});
    expect(status(), findsNothing);
  });

  testWidgets('the custom SN format is edited, checked and saved', (tester) async {
    size(tester);
    final saved = <Map<String, dynamic>>[];
    await tester.pumpWidget(_wrap(SnBannerSettingsPage(
      values: const {'qq_sn_banner': 'custom', 'qq_sn_template': '> {sn}'},
      onSave: (v) async => saved.add(v),
    )));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('sn-template-field'));
    final save = find.byKey(const ValueKey('sn-template-save'));

    await tester.enterText(field, 'no placeholder');
    await tester.pumpAndSettle();
    expect(tester.widget<V2Button>(save).onPressed, isNull);
    expect(find.textContaining('请填写包含'), findsOneWidget);

    await tester.enterText(field, '**{sn}**');
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved, [
      {'qq_sn_template': '**{sn}**'},
    ]);
  });

  test('choosing an image host never carries the last host\'s secrets', () {
    final next = selectImageHostProvider({
      'mode': 'generic',
      'provider': 'custom',
      'url': 'https://old.example/upload',
      'api_key': 'old',
      'headers': ['Authorization: Bearer old'],
      'extra_fields': {'album': '1'},
    }, 'imgbb');
    expect(next, {
      'mode': 'generic',
      'provider': 'imgbb',
      'url': 'https://api.imgbb.com/1/upload',
      'file_field': 'image',
      'result_path': 'data.url',
      'api_key': '',
      'headers': <String>[],
      'extra_fields': <String, String>{},
    });
    expect(imageHostProvider({'url': 'https://x.example'}), 'custom');
    expect(imageHostProvider(const {}), '');
    expect(parseImageHostFields('{"a":"b"}'), {'a': 'b'});
    expect(parseImageHostFields('{"a":1}'), isNull);
    expect(parseImageHostFields('[]'), isNull);
    expect(parseImageHostFields('{'), isNull);
  });

  testWidgets('an image host is saved once its address is known', (tester) async {
    size(tester);
    final saved = <Map<String, dynamic>>[];
    await tester.pumpWidget(_wrap(ImageHostSettingsPage(
      host: const {'mode': 'qq'},
      onSave: (v) async => saved.add(v),
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('image-host-mode-generic')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('image-host-provider-lsky')));
    await tester.pumpAndSettle();
    expect(saved, isEmpty, reason: 'Lsky Pro needs the address of a site');
    expect(find.text('请选择服务提供方并填写有效的上传网址。'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('image-host-url')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'https://img.example/api/v1/upload',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saved.single, containsPair('provider', 'lsky'));
    expect(saved.single, containsPair('url', 'https://img.example/api/v1/upload'));
    expect(saved.single, containsPair('result_path', 'data.links.url'));

    await tester.tap(find.byKey(const ValueKey('image-host-mode-local')));
    await tester.pumpAndSettle();
    expect(saved.last['mode'], 'local');
    expect(find.byKey(const ValueKey('image-host-base')), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
  });
}
