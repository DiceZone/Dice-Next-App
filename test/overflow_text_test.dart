import 'dart:ui' as ui;

import 'package:dice_next_app/theme/personalization.dart';
import 'package:dice_next_app/widgets/overflow_text.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _style = TextStyle(fontSize: 10, height: 1);
const _red = Color(0xFFFF0000);
const _green = Color(0xFF00FF00);

Widget _host(
  Widget child, {
  bool scroll = true,
  bool reduceMotion = false,
}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: OverflowTextScope(
          scroll: scroll,
          child: Center(child: child),
        ),
      ),
    );

/// 40 characters are 400 px wide in the test font. With the gap of 40 px one
/// lap takes 11 s at 40 px/s.
Widget _long({double width = 100}) => SizedBox(
      width: width,
      child: OverflowText('A' * 40, style: _style),
    );

bool get _animating => SchedulerBinding.instance.transientCallbackCount > 0;

void main() {
  setUp(() => OverflowText.debugScroll = true);
  tearDown(() => OverflowText.debugScroll = false);

  testWidgets('text that fits never moves', (tester) async {
    await tester.pumpWidget(_host(_long(width: 500)));
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(_animating, isFalse);
  });

  testWidgets('long text waits, goes round once and starts over',
      (tester) async {
    await tester.pumpWidget(_host(_long()));
    final size = tester.getSize(find.byType(OverflowText));
    await tester.pump(const Duration(milliseconds: 2900));
    expect(_animating, isFalse);
    await tester.pump(const Duration(milliseconds: 200));
    expect(_animating, isTrue);
    // The layout and the text in the tree stay as they were.
    expect(tester.getSize(find.byType(OverflowText)), size);
    expect(find.text('A' * 40), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 10900));
    expect(_animating, isTrue);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(_animating, isFalse);
    await tester.pump(const Duration(milliseconds: 2900));
    expect(_animating, isFalse);
    await tester.pump(const Duration(milliseconds: 200));
    expect(_animating, isTrue);
  });

  testWidgets('the setting and reduced motion keep the ellipsis',
      (tester) async {
    for (final (scroll, reduce) in [(false, false), (true, true)]) {
      await tester.pumpWidget(
        _host(_long(), scroll: scroll, reduceMotion: reduce),
      );
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(_animating, isFalse, reason: '$scroll $reduce');
    }
  });

  testWidgets('switching the setting off stops text that is moving',
      (tester) async {
    await tester.pumpWidget(_host(_long()));
    await tester.pump(const Duration(milliseconds: 3100));
    await tester.pump(const Duration(seconds: 1));
    expect(_animating, isTrue);
    await tester.pumpWidget(_host(_long(), scroll: false));
    await tester.pump();
    expect(_animating, isFalse);
    await tester.pump(const Duration(seconds: 10));
    expect(_animating, isFalse);
  });

  testWidgets('moving text comes to rest when it is widened or replaced',
      (tester) async {
    await tester.pumpWidget(_host(_long()));
    await tester.pump(const Duration(milliseconds: 3100));
    await tester.pumpWidget(_host(_long(width: 500)));
    await tester.pump();
    await tester.pump();
    expect(_animating, isFalse);

    await tester.pumpWidget(_host(_long()));
    await tester.pump(const Duration(milliseconds: 3100));
    expect(_animating, isTrue);
    await tester.pumpWidget(_host(
      const SizedBox(width: 100, child: OverflowText('AB', style: _style)),
    ));
    await tester.pump();
    expect(_animating, isFalse);
  });

  testWidgets('text off stage or scrolled away does not animate',
      (tester) async {
    Widget stack(int index) => _host(
          IndexedStack(
            index: index,
            children: [_long(), const SizedBox(width: 100, height: 10)],
          ),
        );
    await tester.pumpWidget(stack(0));
    await tester.pump(const Duration(milliseconds: 3100));
    expect(_animating, isTrue);
    await tester.pumpWidget(stack(1));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_animating, isFalse);
    await tester.pump(const Duration(seconds: 10));
    expect(_animating, isFalse);
    // Shown again, it waits as usual.
    await tester.pumpWidget(stack(0));
    expect(_animating, isFalse);
    await tester.pump(const Duration(milliseconds: 3100));
    expect(_animating, isTrue);

    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(_host(
      SizedBox(
        height: 100,
        child: SingleChildScrollView(
          controller: scroll,
          child: Column(
            children: [const SizedBox(height: 300), _long()],
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(_animating, isFalse);
    scroll.jumpTo(210);
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(_animating, isTrue);
  });

  testWidgets('the end passes by and the start follows after the gap',
      (tester) async {
    final boundary = GlobalKey();
    await tester.pumpWidget(_host(
      RepaintBoundary(
        key: boundary,
        child: const SizedBox(
          width: 100,
          child: OverflowText.rich(
            TextSpan(
              children: [
                TextSpan(text: 'AAAAAAAAAAAAAAA', style: TextStyle(color: _red)),
                TextSpan(
                  text: 'BBBBBBBBBBBBBBB',
                  style: TextStyle(color: _green),
                ),
              ],
            ),
            style: _style,
          ),
        ),
      ),
    ));

    Future<Color> pixel(double x) async {
      final color = await tester.runAsync(() async {
        final render = boundary.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await render.toImage();
        final data =
            (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        final at = (5 * image.width + x.round()) * 4;
        image.dispose();
        return Color.fromARGB(
          data.getUint8(at + 3),
          data.getUint8(at),
          data.getUint8(at + 1),
          data.getUint8(at + 2),
        );
      });
      return color!;
    }

    expect(await pixel(5), _red);
    expect(await pixel(75), _red);
    await tester.pump(const Duration(milliseconds: 3001));
    await tester.pump();
    // 200 px further, the end of the 300 px reaches the right edge.
    await tester.pump(const Duration(milliseconds: 5000));
    expect(await pixel(25), _green);
    expect(await pixel(75), _green);
    // 280 px: the end stands at 20 px, then the gap up to 60 px.
    await tester.pump(const Duration(milliseconds: 2000));
    expect(await pixel(15), _green);
    expect((await pixel(40)).a, 0);
    expect(await pixel(75), _red);
    // Almost round (339 of 340 px) the start is already sharp and in place.
    await tester.pump(const Duration(milliseconds: 1475));
    expect((await pixel(15)).r, 1);
    expect(await pixel(75), _red);
    expect(_animating, isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(_animating, isFalse);
    expect(await pixel(5), _red);
    expect(await pixel(75), _red);
  });

  testWidgets('a value cut in the middle scrolls through all of it',
      (tester) async {
    const address = 'https://example.test/some/long/path/index.html';
    final cut = <bool>[];
    await tester.pumpWidget(_host(
      SizedBox(
        width: 100,
        child: StudioRowValueText(
          address,
          style: _style,
          onTruncated: cut.add,
        ),
      ),
    ));
    expect(cut.last, isTrue);
    expect(find.text(address), findsNothing);
    await tester.pump(const Duration(milliseconds: 3100));
    expect(_animating, isTrue);
    // 46 characters are 460 px and take 12.5 s with the gap.
    await tester.pump(const Duration(milliseconds: 12300));
    expect(_animating, isTrue);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(_animating, isFalse);
  });

  testWidgets('two-line text and intrinsic layouts are left alone',
      (tester) async {
    await tester.pumpWidget(_host(
      SizedBox(
        width: 100,
        child: OverflowText('A' * 40, style: _style, maxLines: 2),
      ),
    ));
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(_animating, isFalse);

    await tester.pumpWidget(_host(
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 80),
        child: IntrinsicWidth(child: OverflowText('A' * 40, style: _style)),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(OverflowText)).width, 80);
  });

  test('the setting is on by default and is saved', () {
    expect(PersonalizationConfig.fromJson({}).scrollLongText, isTrue);
    final off = const PersonalizationConfig().copyWith(scrollLongText: false);
    expect(off, isNot(const PersonalizationConfig()));
    expect(PersonalizationConfig.fromJsonString(off.toJsonString()), off);
  });
}
