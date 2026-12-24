import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'skin_glyphs.dart';
import 'skin_theme.dart';

/// 机壳的尺寸，与 WebUI 的 frameRules 相同。卡片窄于 [_narrow] 时图案缩小到 [_small]。
const _over = 14.0, _top = 78.0, _bottom = 52.0, _lap = 22.0, _slot = 22.0, _narrow = 560.0, _small = .55;

/// 带外框的登录卡片，外框见 [SkinFrame]。标题与内容排在图案右侧，超出卡片的图案不显示。
class SkinLoginCard extends StatelessWidget {
  const SkinLoginCard({super.key, required this.frame, required this.decoration, required this.heading, required this.subtitle, required this.child});

  final SkinFrame frame;
  final Decoration decoration;
  final String heading, subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, limits) {
        final tokens = AppTokens.of(context), narrow = limits.maxWidth < _narrow, scale = narrow ? _small : 1.0, reel = frame.kind == 'reel';
        final image = frame.src == null ? null : tokens.skin?.loaded.images[frame.src];
        final look = decoration, line = look is SkinDecoration ? look.box.border?.width ?? 0.0 : 0.0;
        final (above, side, below) = narrow ? (44.0, 20.0, 40.0) : (54.0, 48.0, 50.0);
        final room = limits.maxWidth - 2 * (line + side);
        // 图案露出的右缘与下缘；图片四周通常留有空白。
        final right = math.max(0.0, frame.x + frame.size * .86 + 8), low = math.max(0.0, frame.y + frame.size * .9);
        final indent = frame.src == null ? 0.0 : math.max(0.0, math.min(right * scale - side, narrow ? room / 2 : room - 280));
        final font = tokens.skinBox('page.title')?.font;
        final title = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              heading,
              style: SkinBox({'font': SkinFont(weight: font?.weight ?? 700, italic: font?.italic ?? false)})
                  .style(TextStyle(fontSize: narrow ? 30 : 42, height: 1.12, letterSpacing: narrow ? -.75 : -1.05, color: tokens.foreground)),
            ),
            const SizedBox(height: 4),
            Text(subtitle, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: tokens.mutedForeground)),
          ],
        );
        final card = Container(
          width: double.infinity,
          decoration: decoration,
          clipBehavior: Clip.antiAlias,
          padding: EdgeInsets.all(line),
          child: CustomPaint(
            foregroundPainter: reel ? _ShadePainter(frame.arrow) : null,
            child: Stack(children: [
              if (image != null)
                Positioned(
                  left: frame.x * scale, top: frame.y * scale, width: frame.size * scale, height: frame.size * scale,
                  child: ExcludeSemantics(child: Transform.rotate(
                    angle: frame.rotate * math.pi / 180,
                    child: RawImage(image: image, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                  )),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(side, above, side, below),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(
                    constraints: BoxConstraints(minHeight: narrow && frame.src != null ? math.max(0, low * scale - above) : 0),
                    margin: EdgeInsets.only(left: indent, bottom: narrow ? 20 : 26),
                    child: title,
                  ),
                  Padding(padding: EdgeInsets.only(left: narrow ? 0 : indent), child: child),
                ]),
              ),
            ]),
          ),
        );
        if (!reel) return card;
        final over = narrow ? 6.0 : _over;
        Widget cap(bool top) => Positioned(
              left: -over, right: -over, top: top ? 0 : null, bottom: top ? null : 0, height: top ? _top : _bottom,
              child: IgnorePointer(child: ExcludeSemantics(child: CustomPaint(painter: _CapPainter(frame, top, narrow)))),
            );
        return Stack(clipBehavior: Clip.none, children: [
          cap(true),
          cap(false),
          Padding(padding: const EdgeInsets.only(top: _top - _lap, bottom: _bottom - _lap), child: card),
        ]);
      });
}

/// 上下两端的机壳，[top] 为上方，带有散热孔与压印的文字。
class _CapPainter extends CustomPainter {
  const _CapPainter(this.frame, this.top, this.narrow);

  final SkinFrame frame;
  final bool top, narrow;

  static const _black = Color(0xFF000000);

  @override
  void paint(Canvas canvas, Size size) {
    final color = frame.color, area = Offset.zero & size, shell = RRect.fromRectAndRadius(area, const Radius.circular(12)), inner = shell.deflate(2);
    Color dark(double amount) => Color.lerp(color, _black, amount)!;
    final edge = Paint()..color = dark(.86);
    Paint face(Rect area) => Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, .42, 1],
        colors: [Color.lerp(color, const Color(0xFFFFFFFF), .1)!, color, dark(.42)],
      ).createShader(area);

    canvas.drawRRect(shell.shift(const Offset(0, 8)), Paint()..color = const Color(0x80000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9));
    // 右侧的旋钮。
    final knob = Rect.fromLTWH(size.width, top ? 18 : 10, narrow ? 5 : 8, top ? 34 : 28), cap = Rect.fromLTRB(knob.left, knob.top + 2, knob.right - 2, knob.bottom - 2);
    canvas
      ..drawRRect(RRect.fromRectAndCorners(knob, topRight: const Radius.circular(5), bottomRight: const Radius.circular(5)), edge)
      ..drawRRect(RRect.fromRectAndCorners(cap, topRight: const Radius.circular(3), bottomRight: const Radius.circular(3)), face(cap))
      ..drawRRect(shell, edge)
      ..drawRRect(inner, face(inner.outerRect))
      ..drawPath(Path.combine(PathOperation.difference, Path()..addRRect(inner), Path()..addRRect(inner.shift(const Offset(0, 1)))), Paint()..color = const Color(0x26FFFFFF));

    // 卡片从这道开口里伸出。
    final slot = RRect.fromRectAndRadius(Rect.fromLTWH(8, top ? size.height - 11 - _slot : 11, size.width - 16, _slot), const Radius.circular(_slot / 2));
    canvas
      ..drawRRect(slot.shift(const Offset(0, 1)), Paint()..color = const Color(0x1FFFFFFF))
      ..drawRRect(slot, Paint()..color = _black);
    if (!top) return;
    if (frame.vents) {
      for (final (down, tone) in const [(1.0, Color(0x2EFFFFFF)), (0.0, _black)]) {
        final paint = Paint()..color = tone;
        for (final left in [26.0, size.width - 71]) {
          for (var column = 0; column < 5; column++) {
            for (var row = 0; row < 3; row++) {
              canvas.drawCircle(Offset(left + 4.5 + column * 9, 19 + down + row * 9), 2.35, paint);
            }
          }
        }
      }
    }
    if (frame.text.isEmpty) return;
    final (letters, path) = skinLetters(frame.text, 26, face: frame.face ?? 'bold', spacing: .02);
    final fit = math.min(1.0, (size.width - 4) * .56 / letters.width);
    canvas
      ..translate(size.width / 2, 28)
      ..scale(fit)
      ..translate(-letters.width / 2, -13)
      ..drawPath(path.shift(const Offset(0, 1)), Paint()..color = const Color(0x2EFFFFFF))
      ..drawPath(path, Paint()..color = dark(.7));
  }

  @override
  bool shouldRepaint(_CapPainter old) => !identical(old.frame, frame) || old.top != top || old.narrow != narrow;
}

/// 卡片伸出开口处的阴影，以及底部向下的箭头。
class _ShadePainter extends CustomPainter {
  const _ShadePainter(this.arrow);
  final bool arrow;

  static final _arrow = Path()
    ..moveTo(1, 0)
    ..lineTo(19, 0)
    ..quadraticBezierTo(20.5, .8, 19, 2)
    ..lineTo(11.5, 8)
    ..quadraticBezierTo(10, 9, 8.5, 8)
    ..lineTo(1, 2)
    ..quadraticBezierTo(-.5, .8, 1, 0)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    const colors = [Color(0xCC000000), Color(0x00000000)];
    final top = Rect.fromLTWH(0, 0, size.width, 20), bottom = Rect.fromLTWH(0, size.height - 20, size.width, 20);
    canvas
      ..drawRect(top, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors).createShader(top))
      ..drawRect(bottom, Paint()..shader = const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: colors).createShader(bottom));
    if (arrow) canvas.drawPath(_arrow.shift(Offset(size.width / 2 - 10, size.height - 18)), Paint()..color = const Color(0xFFFFFFFF));
  }

  @override
  bool shouldRepaint(_ShadePainter old) => old.arrow != arrow;
}
