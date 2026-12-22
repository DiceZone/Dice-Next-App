import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/secret_text_field.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLocalizations.preloadAll);

  Future<ObscuringTextEditingController> open(WidgetTester tester) async {
    final controller = ObscuringTextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: SecretTextField(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  final note = find.textContaining('仅可输入英文字母');

  testWidgets('a password takes printable ASCII only', (tester) async {
    final controller = await open(tester);
    await tester.enterText(find.byType(TextField), 'Ab1! ~\\"');
    await tester.pump();
    expect(controller.text, 'Ab1! ~\\"');
    expect(note, findsNothing);

    await tester.enterText(find.byType(TextField), 'Ab密码1！é😀');
    await tester.pump();
    expect(controller.text, 'Ab1');
    expect(note, findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Ab12');
    await tester.pump();
    expect(controller.text, 'Ab12');
    expect(note, findsNothing);
  });

  testWidgets('text committed by an input method is left out', (tester) async {
    final controller = await open(tester);
    await tester.showKeyboard(find.byType(TextField));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'Abmima',
        selection: TextSelection.collapsed(offset: 6),
        composing: TextRange(start: 2, end: 6),
      ),
    );
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'Ab密码',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await tester.pump();
    expect(controller.text, 'Ab');
    expect(controller.selection.baseOffset, 2);
    expect(note, findsOneWidget);
  });

  testWidgets('pasting keeps the ASCII part and says so', (tester) async {
    final controller = await open(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': '口令：Pass1!\n'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.byTooltip('粘贴'));
    await tester.pumpAndSettle();
    expect(controller.text, 'Pass1!');
    expect(note, findsOneWidget);
  });
}
