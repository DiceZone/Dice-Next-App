import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dice_next_app/theme/dice_logo.dart';
import 'package:dice_next_app/widgets/about_badge.dart';
import 'package:dice_next_app/widgets/badge_motion.dart';
import 'package:dice_next_app/widgets/badge_painter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('gold turns up about once in a hundred', () {
    final random = math.Random(7);
    var gold = 0;
    for (var i = 0; i < 200000; i++) {
      if (strikesGold(random)) gold++;
    }
    expect(gold / 200000, closeTo(0.01, 0.001));
  });

  testWidgets('both strikes draw, and gold is the warmer one', (tester) async {
    await tester.runAsync(() async {
      final art = await BadgeArt.load();
      final warmth = <int>[];
      for (final gold in [0.0, 1.0]) {
        final motion = BadgeMotion();
        final painter = BadgePainter(motion, art)
          ..gold = gold
          ..glow = 1
          ..beam = 1;
        final recorder = ui.PictureRecorder();
        painter.paint(Canvas(recorder), const Size.square(200));
        final picture = recorder.endRecording();
        final image = await picture.toImage(200, 200);
        final bytes = (await image.toByteData())!.buffer.asUint8List();
        var red = 0, blue = 0;
        for (var i = 0; i < bytes.length; i += 4) {
          red += bytes[i];
          blue += bytes[i + 2];
        }
        warmth.add(red - blue);
        // The middle of the die is opaque metal.
        expect(bytes[(100 * 200 + 100) * 4 + 3], 255);
        image.dispose();
        picture.dispose();
        painter.dispose();
        motion.dispose();
      }
      expect(warmth[1], greaterThan(warmth[0] + 1000000));
    });
  });

  test(
    'tap rotates three times, restores the held angle and resumes hovering',
    () {
      final m = BadgeMotion()
        ..drag(const Offset(0.23, -0.48))
        ..advance(0.8);
      addTearDown(m.dispose);
      final initial = m.pose;
      final lift = m.lift;
      m.spin();
      var angle = 0.0;
      const step = BadgeMotion.spinSeconds / 256;
      for (var i = 0; i < 256; ++i) {
        final previous = m.pose;
        m.advance(step);
        final delta = m.pose * previous.conjugated();
        angle += 2 * math.atan(delta.y / delta.w);
      }
      expect(angle, closeTo(6 * math.pi, 1e-8));
      expect(m.pose, initial);
      expect(m.lift, lift);
      expect(m.spinning, isFalse);
      m.advance(0.1);
      expect(m.pose, isNot(initial));
      expect(m.lift, isNot(lift));
    },
  );

  test('tap eases into idle without a stalled frame or a jump in lift', () {
    for (final fps in [30, 60, 120]) {
      final m = BadgeMotion()..spin();
      addTearDown(m.dispose);
      final dt = 1 / fps;
      m.advance(BadgeMotion.spinSeconds - 1.5 * dt);
      for (var i = 0; i < 3; ++i) {
        final last = m.pose;
        final height = m.lift;
        m.advance(dt);
        final delta = m.pose * last.conjugated();
        final speed = 2 * math.atan(delta.y / delta.w) / dt;
        expect(
          speed,
          closeTo(math.pi / 9, 0.002),
          reason: '$fps fps, frame $i',
        );
        expect((m.lift - height) / dt, closeTo(0.04 * 1.7, 0.001));
      }
      expect(m.spinning, isFalse);
    }
  });

  test(
    'fast flicks coast for several turns, then settle into idle rotation',
    () {
      final m = BadgeMotion()
        ..grab()
        ..release(const Offset(8, 0));
      addTearDown(m.dispose);
      var distance = 0.0;
      for (int i = 0; i < 600; i++) {
        final last = m.pose;
        m.advance(1 / 60);
        final cosine = (m.pose * last.conjugated()).w.abs().clamp(0, 1);
        final step = 2 * math.acos(cosine);
        distance += step;
        if (i == 599) expect(step, closeTo(math.pi / 540, 1e-6));
      }
      expect(distance, greaterThan(6 * math.pi));
      m.spin();
      m.advance(0.3);
      m.grab();
      final held = m.pose;
      m.advance(1);
      expect(m.pose, held);
      m.drag(const Offset(0, -0.4));
      expect(m.pose, isNot(held));
      expect(m.spinning, isFalse);
    },
  );

  for (final embedded in [false, true]) {
    testWidgets(
      'five consecutive taps cover only the settings window (embedded=$embedded)',
      (tester) async {
        final logo = find.byType(DiceNextLogo);
        final overlay = find.byKey(const ValueKey('about-badge-overlay'));
        final badge = find.byKey(const ValueKey('about-badge'));
        final close = find.byKey(const ValueKey('about-badge-close'));
        var behind = 0;
        final panel = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => behind++,
          child: const Center(child: AboutBadgeTrigger()),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: embedded
                  ? Center(
                      child: SizedBox(
                        width: 600,
                        height: 480,
                        child: AboutBadgeHost(child: panel),
                      ),
                    )
                  : panel,
            ),
          ),
        );
        await tester.runAsync(BadgeArt.load);
        Future<void> tap(int count) async {
          for (int i = 0; i < count; i++) {
            await tester.tap(logo);
            await tester.pump(const Duration(milliseconds: 100));
          }
          // The pictures are decoded in real time.
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          await tester.pump();
        }

        await tap(3);
        await tester.pump(const Duration(milliseconds: 1100));
        await tap(4);
        expect(overlay, findsNothing);
        await tester.pump(const Duration(milliseconds: 850));
        await tap(1);
        await tester.pump(const Duration(milliseconds: 650));
        expect(overlay, findsOneWidget);
        expect(
          tester.getSize(overlay),
          embedded ? const Size(600, 480) : const Size(800, 600),
        );
        expect(tester.widget<Material>(overlay).color, const Color(0xCC000000));
        expect(tester.getCenter(badge), tester.getCenter(overlay));
        await tester.tapAt(tester.getTopLeft(overlay) + const Offset(16, 75));
        expect(behind, 0);
        final painter =
            tester
                    .widget<CustomPaint>(
                      find.descendant(
                        of: badge,
                        matching: find.byType(CustomPaint),
                      ),
                    )
                    .painter!
                as BadgePainter;
        final motion = painter.motion;
        await tester.tap(badge);
        await tester.pump(const Duration(milliseconds: 220));
        expect(motion.spinning, isTrue);
        final pose = motion.pose;
        await tester.drag(
          badge,
          const Offset(-100, 90),
          kind: PointerDeviceKind.mouse,
        );
        expect(motion.spinning, isFalse);
        expect(motion.pose, isNot(pose));

        // Twenty taps in a row turn it to gold; a pause starts the count over.
        Future<void> poke(int count) async {
          for (var i = 0; i < count; i++) {
            await tester.tap(badge);
            await tester.pump(const Duration(milliseconds: 200));
          }
        }

        painter.gold = 0; // one in a hundred opens in gold
        await tester.pump(const Duration(milliseconds: 1100));
        await poke(19);
        await tester.pump(const Duration(milliseconds: 1100));
        await poke(19);
        expect(painter.gold, 0);
        await poke(1);
        await tester.pump(const Duration(milliseconds: 400));
        expect(painter.gold, inExclusiveRange(0, 1));
        await tester.pump(const Duration(seconds: 1));
        expect(painter.gold, 1);
        await tester.tap(close);
        await tester.pumpAndSettle();
        expect(overlay, findsNothing);
        await tap(5);
        await tester.pump(const Duration(milliseconds: 600));
        expect(overlay, findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 2),
        );
        expect(overlay, findsNothing);
        expect(logo, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
