import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Minimal settings host: renders the top pushed page with its bar trailing.
class _Host extends StatefulWidget {
  const _Host({required this.onReady});

  final void Function(BuildContext scoped) onReady;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final _pages = <(String, WidgetBuilder, WidgetBuilder?)>[];

  @override
  Widget build(BuildContext context) {
    return StudioSettingsNavScope(
      isDesktop: false,
      pushPage: ({required title, required builder, trailingBuilder}) =>
          setState(() => _pages.add((title, builder, trailingBuilder))),
      popPage: () => setState(_pages.removeLast),
      popCount: (n) => setState(() => _pages.removeRange(_pages.length - n, _pages.length)),
      child: Builder(builder: (scoped) {
        if (_pages.isEmpty) {
          return TextButton(
            onPressed: () => widget.onReady(scoped),
            child: const Text('open'),
          );
        }
        final (title, builder, trailing) = _pages.last;
        return Column(
          children: [
            Row(children: [
              Expanded(child: Text(title)),
              if (trailing != null) trailing(scoped),
            ]),
            Expanded(child: SingleChildScrollView(child: builder(scoped))),
          ],
        );
      }),
    );
  }
}

void main() {
  testWidgets('Narrow settings form saves from the bar icon, no bottom button',
      (tester) async {
    await tester.runAsync(AppLocalizations.preloadAll);
    final saved = <Map<String, String>>[];
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: _Host(
          onReady: (ctx) => StudioSettingsNavScope.maybeOf(ctx)!.openFormEditor(
            ctx,
            title: '添加核心连接',
            saveLabel: '添加',
            fields: const [
              StudioFormFieldSpec(key: 'url', label: '地址'),
            ],
            validator: (v) => (v['url'] ?? '').isEmpty ? '请输入地址' : null,
            onSave: (v) async => saved.add(v),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('添加核心连接'), findsOneWidget);
    expect(find.widgetWithText(V2Button, '添加'), findsNothing);
    final save = find.byTooltip('保存');
    expect(save, findsOneWidget);

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('请输入地址'), findsOneWidget);
    expect(saved, isEmpty);

    await tester.enterText(find.byType(TextField), 'http://127.0.0.1:18088');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved.single['url'], 'http://127.0.0.1:18088');
    expect(find.text('添加核心连接'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
