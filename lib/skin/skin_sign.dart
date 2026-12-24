import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'skin_effects.dart' show SkinClock;
import 'skin_glyphs.dart';
import 'skin_theme.dart';

/// “有新版本”与“需要留意”的标记，[kind] 为 new 或 alert。皮肤没有提供时显示 [child]，即 App 默认的样子。
/// 数值与 WebUI 的 `signRules` 相同。
class SkinSign extends StatelessWidget {
  const SkinSign(this.kind, {super.key, required this.size, required this.child});

  final String kind;

  /// 图形的高度。
  final double size;
  final Widget child;

  /// 皮肤是否提供了自己的标记。
  static bool drawn(BuildContext context, String kind) => AppTokens.of(context).skinBox('sign.$kind')?.values.isNotEmpty ?? false;

  @override
  Widget build(BuildContext context) {
    if (!drawn(context, kind)) return child;
    final tokens = AppTokens.of(context), box = tokens.skinBox('sign.$kind')!;
    final color = switch (box.values['fill']) { Color fill => fill, SkinGradient(:final from) => from, _ => tokens.foreground };
    final clock = box.motion != null && skinPlays(context) ? SkinClock.instance : null;
    final letters = kind == 'new' ? _Letters.of(box.label) : null;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size(size * (letters?.aspect ?? 10 / 9), size),
          painter: letters != null ? _NewPainter(letters, color, box.border, box.motion, clock) : _AlertPainter(color, box.border, box.motion, clock),
        ),
      ),
    );
  }
}

/// 有新版本时，皮肤的文字标记叠在 [child] 的左上方，不占位置。皮肤没有提供时原样显示 [child]，由各处显示自己的圆点。
class SkinNew extends StatelessWidget {
  const SkinNew({super.key, required this.show, this.size = 11, required this.child});

  final bool show;

  /// 标记的高度。
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) => !show || !SkinSign.drawn(context, 'new')
      ? child
      : Stack(
          clipBehavior: Clip.none,
          children: [
            child,
            Positioned(left: -6, top: 1 - size, child: IgnorePointer(child: SkinSign('new', size: size, child: const SizedBox.shrink()))),
          ],
        );
}

/// 逐段匀速变化的数值，[at] 为 0–1。
double _step(List<(double, double)> frames, double at) {
  for (var i = 1; i < frames.length; i++) {
    final (from, before) = frames[i - 1];
    final (to, after) = frames[i];
    if (at <= to) return before + (after - before) * ((at - from) / (to - from));
  }
  return frames.last.$2;
}

abstract class _SignPainter extends CustomPainter {
  _SignPainter(this.color, this.border, this.motion, this.clock) : super(repaint: clock);

  final Color color;
  final SkinBorder? border;
  final SkinMotion? motion;

  /// 停止特效后为 null。
  final SkinClock? clock;

  double phase([double delay = 0]) => clock == null ? 0 : (clock!.seconds - delay) / motion!.seconds % 1;

  @override
  bool shouldRepaint(_SignPainter old) => old.color != color || old.border != border || !identical(old.motion, motion) || old.clock != clock;
}

/// “有新版本”标记的字母，字高 100，与 WebUI 的 newSign 相同。
class _Letters {
  _Letters._(this.aspect, this.paths);

  final double aspect;
  final List<(double, Path)> paths;

  /// 没有另外指定文字时的样子。
  static const _default = SkinLabel('NEW!', face: 'bold', spacing: 0, italic: true);

  /// 底边水平，斜体只有字母本身略微倾斜。
  static const _lean = .12;
  static final _drawn = <(String, String, double, double, bool), _Letters>{};

  static _Letters of(SkinLabel? label) {
    final look = label == null || label.text.isEmpty ? _default : label;
    if (_drawn.length > 16) _drawn.clear();
    return _drawn[(look.text, look.face, look.stretch, look.spacing, look.italic)] ??= () {
      final lean = look.italic ? _lean : 0.0, paths = <(double, Path)>[];
      var x = 0.0;
      for (final char in look.text.split('')) {
        final (area, path) = skinLetters(char, 100, face: look.face, stretch: look.stretch, lean: lean);
        paths.add((x, path));
        x += area.width + (look.spacing - lean) * 100;
      }
      return _Letters._(x / 100 + lean - look.spacing, paths);
    }();
  }
}

class _NewPainter extends _SignPainter {
  _NewPainter(this.letters, super.color, super.border, super.motion, super.clock);

  final _Letters letters;

  static const _hop = [(0.0, 1.0), (.08, .6), (.12, 1.24), (.19, 1.17), (.26, .9), (.32, 1.04), (.38, 1.0), (1.0, 1.0)];

  Color _flash(double at) {
    if (motion case SkinMotion(color: final first, next: final second?)) {
      return _between([(0.0, color), (.11, color), (.18, first), (.25, const Color(0xFFFFFFFF)), (.31, second), (.38, color)], at);
    }
    return color;
  }

  Color _between(List<(double, Color)> frames, double at) {
    for (var i = 1; i < frames.length; i++) {
      if (at <= frames[i].$1) return Color.lerp(frames[i - 1].$2, frames[i].$2, (at - frames[i - 1].$1) / (frames[i].$1 - frames[i - 1].$1))!;
    }
    return color;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / 100;
    canvas.scale(scale);
    // 先画全部描边，相邻字母的描边不会盖住颜色。
    for (final outline in [if (border != null) true, false]) {
      for (final (i, (x, path)) in letters.paths.indexed) {
        final at = phase(i * .05);
        canvas.save();
        canvas.translate(x, 100);
        canvas.scale(1, _step(_hop, at));
        canvas.translate(0, -100);
        canvas.drawPath(path, outline
            ? (Paint()
              ..color = border!.color
              ..style = PaintingStyle.stroke
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = border!.width * 2 / scale)
            : (Paint()..color = _flash(at)));
        canvas.restore();
      }
    }
  }
}

class _AlertPainter extends _SignPainter {
  _AlertPainter(super.color, super.border, super.motion, super.clock);

  static const _wide = [(0.0, 1.0), (.16, 1.0), (.2, .87), (.22, .8), (.25, .87), (.29, 1.0), (.355, .96), (.4, 1.0), (1.0, 1.0)];
  static const _high = [(0.0, 1.0), (.06, .92), (.13, .66), (.16, .66), (.2, 1.04), (.22, 1.15), (.25, 1.04), (.29, .81), (.355, 1.05), (.4, 1.0), (1.0, 1.0)];

  /// 三角压扁时，感叹号的一竖变宽，不随外形一起变细。
  static const _thick = [(0.0, 1.0), (.06, 1.35), (.13, 2.2), (.16, 2.2), (.2, 1.0), (.25, 1.0), (.29, 1.9), (.35, 1.0), (1.0, 1.0)];

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / 900, at = phase(), line = border?.color ?? const Color(0xFF000000);
    canvas.scale(scale);
    canvas.translate(500, 895);
    canvas.scale(_step(_wide, at), _step(_high, at));
    canvas.translate(-500, -895);
    if (border case final border?) {
      canvas.drawPath(skinAlert.body, Paint()
        ..color = border.color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = border.width * 2 / scale);
    }
    canvas.drawPath(skinAlert.body, Paint()..color = color);
    canvas.translate(500, 0);
    canvas.scale(_step(_thick, at), 1);
    canvas.translate(-500, 0);
    canvas
      ..drawPath(skinAlert.bar, Paint()..color = line)
      ..drawPath(skinAlert.dot, Paint()..color = line);
  }
}
