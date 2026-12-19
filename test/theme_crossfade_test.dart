import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/theme/app_tokens.dart';
import 'package:dice_next_app/theme/theme_crossfade.dart';
import 'package:flutter/scheduler.dart' show timeDilation;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Light ↔ dark must move every pixel in one step. Widgets that pick a
/// colour by brightness, or animate colours on their own, used to lag behind
/// the rest of the window; this checks that under the fading capture the
/// whole tree already shows the final theme.
void main() {
  testWidgets('Theme switch covers the window and settles everything at once',
      (tester) async {
    final mode = ValueNotifier(ThemeMode.light);
    addTearDown(mode.dispose);
    await tester.pumpWidget(ValueListenableBuilder<ThemeMode>(
      valueListenable: mode,
      builder: (_, m, _) => ThemeModeCrossfade(
        themeMode: m,
        builder: (_, themeMode, duration) => MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: themeMode,
          themeAnimationDuration: duration,
          home: Builder(builder: (context) {
            final tokens = AppTokens.of(context);
            final isDark = Theme.of(context).brightness == Brightness.dark;
            return Scaffold(
              body: Column(children: [
                ColoredBox(
                  key: const ValueKey('branch'),
                  color: isDark ? Colors.black : Colors.white,
                  child: const SizedBox(width: 40, height: 40),
                ),
                AnimatedContainer(
                  key: const ValueKey('implicit'),
                  duration: const Duration(milliseconds: 300),
                  width: 40,
                  height: 40,
                  color: tokens.surface,
                ),
              ]),
            );
          }),
        ),
      ),
    ));

    Color implicitColor() => (tester
            .widget<DecoratedBox>(find.descendant(
              of: find.byKey(const ValueKey('implicit')),
              matching: find.byType(DecoratedBox),
            ))
            .decoration as BoxDecoration)
        .color!;
    Color branchColor() =>
        tester.widget<ColoredBox>(find.byKey(const ValueKey('branch'))).color;

    final darkSurface = AppTheme.dark().extension<AppTokens>()!.surface;
    expect(implicitColor(), isNot(darkSurface));

    mode.value = ThemeMode.dark;
    // Frame 1 still paints light; the capture is taken after it.
    await tester.pump();
    expect(branchColor(), Colors.white);
    await tester.pump();
    expect(find.byType(RawImage), findsOneWidget);
    // Two settle frames under the capture.
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(timeDilation, 1.0);
    expect(branchColor(), Colors.black);
    expect(implicitColor(), darkSurface);
    final fade = tester.widget<FadeTransition>(find.ancestor(
      of: find.byType(RawImage),
      matching: find.byType(FadeTransition),
    ));
    expect(fade.opacity.value, closeTo(1, 0.01));

    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(AppTheme.transitionDuration);
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    expect(implicitColor(), darkSurface);
  });
}
