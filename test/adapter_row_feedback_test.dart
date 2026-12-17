import 'dart:ui' as ui;

import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/theme/personalization.dart';
import 'package:dice_next_app/widgets/adapter_sub_page.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'Inset adapter rows keep rounded ink in ${dark ? "dark" : "light"} mode',
      (tester) async {
        const boundary = ValueKey('adapter-feedback');
        const config = PersonalizationConfig(radiusScale: 1.5);
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.dark(config) : AppTheme.light(config),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 360,
                  child: StudioGroupedStyleScope(
                    groupedSheet: true,
                    child: StudioGroupedSection(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: RepaintBoundary(
                            key: boundary,
                            child: AdapterChoice<String>(
                              title: '适配器类型',
                              value: 'onebot_v11',
                              options: const [
                                V2SelectOption(
                                  value: 'onebot_v11',
                                  label: 'OneBot v11',
                                ),
                              ],
                              onChanged: (_) {},
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final target = find.byKey(boundary);
        final ink = tester.widget<InkWell>(
          find.descendant(of: target, matching: find.byType(InkWell)),
        );
        expect(ink.borderRadius, BorderRadius.circular(12));
        final layer = tester.renderObject<RenderRepaintBoundary>(target);

        // Sample the ink itself, independent of the theme's background color.
        Future<void> checkCorners(String state) async {
          await tester.pumpAndSettle();
          final pixels = await tester.runAsync(() async {
            final image = await layer.toImage();
            try {
              final bytes = (await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!;
              int alpha(int x, int y) =>
                  bytes.getUint8((y * image.width + x) * 4 + 3);
              return [
                alpha(1, 1),
                alpha(image.width - 2, 1),
                alpha(1, image.height - 2),
                alpha(image.width - 2, image.height - 2),
                alpha(image.width ~/ 2, 2),
              ];
            } finally {
              image.dispose();
            }
          });
          expect(pixels!.take(4), everyElement(0), reason: state);
          expect(pixels.last, greaterThan(0), reason: state);
        }

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        final center = tester.getCenter(target);
        await mouse.moveTo(center);
        await checkCorners('hover');
        await mouse.down(center);
        await checkCorners('pressed');
        await mouse.cancel();
        await mouse.removePointer();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await checkCorners('focus');
      },
    );
  }
}
