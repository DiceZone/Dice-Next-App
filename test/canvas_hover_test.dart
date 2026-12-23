import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/theme/personalization.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

double _distance(Color a, Color b) => [
      (a.r - b.r).abs(),
      (a.g - b.g).abs(),
      (a.b - b.b).abs(),
    ].reduce((x, y) => x > y ? x : y) * 255;

void main() {
  // DESIGN_GUIDELINES.md §4 checklist: hover must stay distinguishable from
  // the canvas. A white control darkened a little lands on the light canvas
  // colour and seems to vanish.
  for (final dark in [false, true]) {
    for (final variant in [
      V2ButtonVariant.secondary,
      V2ButtonVariant.outline,
      V2ButtonVariant.ghost,
    ]) {
      testWidgets(
        'Hovered ${variant.name} button stands out from the canvas '
        '(${dark ? 'dark' : 'light'})',
        (tester) async {
          const config = PersonalizationConfig();
          await tester.pumpWidget(
            MaterialApp(
              theme: dark ? AppTheme.dark(config) : AppTheme.light(config),
              home: Scaffold(
                body: StudioCanvas(
                  child: Center(
                    child: V2Button(
                      variant: variant,
                      icon: LucideIcons.refreshCw,
                      label: 'Button',
                      onPressed: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          final button = find.byType(V2Button);
          final canvasBox = tester
              .widget<DecoratedBox>(
                find
                    .descendant(
                      of: find.byType(StudioCanvas),
                      matching: find.byType(DecoratedBox),
                    )
                    .first,
              )
              .decoration as BoxDecoration;
          final canvas = canvasBox.color!;
          Color fill() {
            final box = tester.widget<AnimatedContainer>(
              find.descendant(
                of: button,
                matching: find.byType(AnimatedContainer),
              ),
            );
            return (box.decoration! as BoxDecoration).color!;
          }

          final normal = fill();
          final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
          await mouse.addPointer(location: Offset.zero);
          addTearDown(mouse.removePointer);
          await mouse.moveTo(tester.getCenter(button));
          await tester.pump(const Duration(milliseconds: 200));
          final hovered = Color.alphaBlend(fill(), canvas);

          expect(hovered, isNot(normal));
          expect(
            _distance(hovered, canvas),
            greaterThanOrEqualTo(10),
            reason: 'hover $hovered on canvas $canvas',
          );
        },
      );
    }
  }
}
