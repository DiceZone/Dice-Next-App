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
  // DESIGN_GUIDELINES.md §3: a choice row spans the card; hover, press and
  // focus cover the whole row and are clipped only by the card outline.
  for (final dark in [false, true]) {
    testWidgets(
      'Adapter choice rows fill the card with feedback in ${dark ? "dark" : "light"} mode',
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
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RepaintBoundary(
                          key: boundary,
                          child: StudioGroupedSection(
                            children: [
                              AdapterChoice<String>(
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
                            ],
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
        expect(ink.borderRadius, isNull, reason: 'no inner rounded shape');
        final layer = tester.renderObject<RenderRepaintBoundary>(target);

        Future<List<int>> sample() async {
          await tester.pumpAndSettle();
          return (await tester.runAsync(() async {
            final image = await layer.toImage();
            try {
              final bytes = (await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!;
              int pixel(int x, int y) =>
                  bytes.getUint32((y * image.width + x) * 4);
              final w = image.width, h = image.height;
              return [
                pixel(1, 1),
                pixel(w - 2, 1),
                pixel(1, h - 2),
                pixel(w - 2, h - 2),
                pixel(w ~/ 2, 1),
                pixel(1, h ~/ 2),
                pixel(w - 2, h ~/ 2),
              ];
            } finally {
              image.dispose();
            }
          }))!;
        }

        final idle = await sample();
        // The card outline cuts the corners.
        expect(idle.take(4).map((c) => c & 0xFF), everyElement(0));

        Future<void> check(String state) async {
          final now = await sample();
          expect(
            now.take(4).map((c) => c & 0xFF),
            everyElement(0),
            reason: '$state corners',
          );
          for (var i = 4; i < 7; i++) {
            expect(
              now[i],
              isNot(idle[i]),
              reason: '$state feedback reaches the card edge ($i)',
            );
          }
        }

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        final center = tester.getCenter(target);
        await mouse.moveTo(center);
        await check('hover');
        await mouse.down(center);
        await check('pressed');
        await mouse.cancel();
        await mouse.moveTo(Offset.zero);
        await mouse.removePointer();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await check('focus');
      },
    );
  }

  testWidgets('Long row values stay on the right and open in full', (
    tester,
  ) async {
    const url = 'ws://very-long-reverse-proxy-host.example.internal:4008';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: StudioGroupedStyleScope(
                groupedSheet: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StudioGroupedSection(
                      children: const [
                        StudioGroupedRow(title: '所属平台', value: 'OneBot v11'),
                        StudioGroupedRow(
                          title: '连接地址',
                          value: url,
                          valueMono: true,
                        ),
                      ],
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
    final rows = find.byType(StudioGroupedRow);
    // Both rows keep the one-line height; nothing wraps below the title.
    expect(tester.getSize(rows.at(0)).height, tester.getSize(rows.at(1)).height);
    // The long address keeps both ends.
    final shown = tester
        .widget<Text>(find.descendant(
          of: find.byType(StudioRowValueText),
          matching: find.byType(Text),
        ).last)
        .data!;
    expect(shown, startsWith('ws://'));
    expect(shown, endsWith(':4008'));
    expect(shown, contains('\u2026'));
    // A value that fits is static; a shortened one opens the full text.
    expect(
      find.descendant(of: rows.at(0), matching: find.byType(InkWell)),
      findsNothing,
    );
    await tester.tap(rows.at(1));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SelectableText, url), findsOneWidget);
  });
}
