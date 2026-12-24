import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'skin_effects.dart' show SkinClock;
import 'skin_glyphs.dart';
import 'skin_painter.dart';
import 'skin_theme.dart';

/// 跟踪悬停与按下，供自身不记录这些状态的元件使用。没有启用皮肤时不跟踪。
class SkinTracker extends StatefulWidget {
  const SkinTracker({super.key, this.enabled = true, required this.builder});

  final bool enabled;
  final Widget Function(BuildContext context, Set<SkinState> states) builder;

  @override
  State<SkinTracker> createState() => _SkinTrackerState();
}

class _SkinTrackerState extends State<SkinTracker> {
  final _states = <SkinState>{};

  void _set(SkinState state, bool on) {
    if (on ? _states.add(state) : _states.remove(state)) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.enabled && AppTokens.of(context).skin != null;
    return MouseRegion(
      opaque: false,
      onEnter: track ? (_) => _set(SkinState.hover, true) : null,
      onExit: track ? (_) => _set(SkinState.hover, false) : null,
      child: Listener(
        onPointerDown: track ? (_) => _set(SkinState.pressed, true) : null,
        onPointerUp: track ? (_) => _set(SkinState.pressed, false) : null,
        onPointerCancel: track ? (_) => _set(SkinState.pressed, false) : null,
        child: Builder(builder: (context) => widget.builder(context, track ? {..._states} : const {})),
      ),
    );
  }
}

/// 标题文字，可以按皮肤加上底色、底纹、色条与内边距。
class SkinTitle extends StatelessWidget {
  const SkinTitle(this.part, this.text, {super.key, required this.style, this.builder});

  final String part;
  final String text;
  final TextStyle style;
  final Widget Function(String text, TextStyle style)? builder;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final box = tokens.skinBox(part);
    final label = box.label(text), look = box.style(style);
    final title = builder?.call(label, look) ?? Text(label, style: look);
    if (box == null) return title;
    final [top, right, bottom, left] = box.pad ?? const [0.0, 0.0, 0.0, 0.0];
    return DecoratedBox(
      decoration: tokens.skinned(part, const BoxDecoration()),
      child: Padding(padding: EdgeInsets.fromLTRB(left, top, right, bottom), child: title),
    );
  }
}

/// 与 [Dialog] 相同，启用皮肤时按皮肤绘制弹窗。
class StudioDialog extends StatefulWidget {
  const StudioDialog({
    super.key,
    this.backgroundColor,
    this.elevation,
    this.insetPadding,
    this.clipBehavior,
    this.shape,
    this.alignment,
    this.child,
  });

  /// 透明表示弹窗的外观由 [child] 自己绘制。
  final Color? backgroundColor;
  final double? elevation;
  final EdgeInsets? insetPadding;
  final Clip? clipBehavior;
  final ShapeBorder? shape;
  final AlignmentGeometry? alignment;
  final Widget? child;

  @override
  State<StudioDialog> createState() => _StudioDialogState();
}

class _StudioDialogState extends State<StudioDialog> {
  // 弹窗打开时切换皮肤，里面的内容与填写到一半的文字保持不变。
  final _content = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final content = widget.child == null ? null : KeyedSubtree(key: _content, child: widget.child!);
    final skin = widget.backgroundColor == Colors.transparent ? null : _dialogDecoration(context, widget.backgroundColor);
    return Dialog(
      backgroundColor: skin == null ? widget.backgroundColor : Colors.transparent,
      elevation: skin == null ? widget.elevation : 0,
      insetPadding: widget.insetPadding,
      clipBehavior: skin == null ? widget.clipBehavior : null,
      shape: skin == null ? widget.shape : const RoundedRectangleBorder(),
      alignment: widget.alignment,
      child: skin == null || content == null ? content : _surface(skin, content),
    );
  }
}

/// 与 [AlertDialog] 相同，启用皮肤时按皮肤绘制弹窗。
class StudioAlertDialog extends StatelessWidget {
  const StudioAlertDialog({
    super.key,
    this.title,
    this.content,
    this.actions,
    this.contentPadding,
    this.backgroundColor,
    this.surfaceTintColor,
    this.shape,
    this.scrollable = false,
  });

  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  final EdgeInsetsGeometry? contentPadding;
  final Color? backgroundColor;
  final Color? surfaceTintColor;
  final ShapeBorder? shape;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final skin = _dialogDecoration(context, backgroundColor);
    if (skin == null) {
      return AlertDialog(
        title: title,
        content: content,
        actions: actions,
        contentPadding: contentPadding,
        backgroundColor: backgroundColor,
        surfaceTintColor: surfaceTintColor,
        shape: shape,
        scrollable: scrollable,
      );
    }
    return _SkinnedAlertDialog(
      skin,
      title: title,
      content: content,
      actions: actions,
      contentPadding: contentPadding,
      scrollable: scrollable,
    );
  }
}

class _SkinnedAlertDialog extends AlertDialog {
  const _SkinnedAlertDialog(
    this.skin, {
    super.title,
    super.content,
    super.actions,
    super.contentPadding,
    super.scrollable,
  }) : super(backgroundColor: Colors.transparent, elevation: 0, shape: const RoundedRectangleBorder());

  final SkinDecoration skin;

  /// AlertDialog 生成的是一个 Dialog；把皮肤的底画在它的内容后面。
  @override
  Widget build(BuildContext context) {
    final dialog = super.build(context) as Dialog;
    return Dialog(
      backgroundColor: dialog.backgroundColor,
      elevation: dialog.elevation,
      insetPadding: dialog.insetPadding,
      shape: dialog.shape,
      alignment: dialog.alignment,
      semanticsRole: dialog.semanticsRole,
      child: _surface(skin, dialog.child!),
    );
  }
}

SkinDecoration? _dialogDecoration(BuildContext context, Color? color) {
  final tokens = AppTokens.of(context);
  final skinned = tokens.skinned(
    'dialog',
    BoxDecoration(
      color: color ?? tokens.popover,
      borderRadius: BorderRadius.circular(tokens.radius2Xl),
      border: Border.all(color: tokens.hairline),
    ),
  );
  return skinned is SkinDecoration ? skinned : null;
}

Widget _surface(SkinDecoration skin, Widget child) => DecoratedBox(
      decoration: skin,
      child: ClipPath(clipper: ShapeBorderClipper(shape: SkinShapeBorder(skin)), child: child),
    );

/// 进度条。[color] 用于颜色带有含义的进度（例如占用过高时的红色），皮肤保留它。
class StudioProgressBar extends StatelessWidget {
  const StudioProgressBar({super.key, this.value, this.minHeight, this.color, this.backgroundColor});

  /// 为 null 时表示无法得知进度。
  final double? value;
  final double? minHeight;
  final Color? color;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final ratio = value, height = tokens.skinBox('progress')?.thickness ?? minHeight;
    if (ratio == null || tokens.skinBox('progress') == null && tokens.skinBox('progress.bar') == null) {
      return LinearProgressIndicator(value: ratio, minHeight: height, color: color, backgroundColor: backgroundColor);
    }
    final track = tokens.skinned('progress', BoxDecoration(color: backgroundColor ?? tokens.tonalHover, borderRadius: BorderRadius.circular(999)));
    return Semantics(
      value: '${(ratio.clamp(0.0, 1.0) * 100).round()}%',
      child: Container(
        height: height ?? 4,
        width: double.infinity,
        decoration: track,
        clipBehavior: Clip.antiAlias,
        alignment: AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: ratio.clamp(0.0, 1.0),
          heightFactor: 1,
          child: SkinTip(
            child: SkinContainer(
              'progress.bar',
              decoration: BoxDecoration(color: color ?? tokens.primaryFill, borderRadius: BorderRadius.circular(999)),
              own: {if (color != null) 'fill'},
            ),
          ),
        ),
      ),
    );
  }
}

/// 进度条 `tip` 动效：末尾留出一道空隙，最前面的一小段缓慢变暗再亮起；胶囊形的末端是圆点。
/// 停止特效后保留空隙，不再变化。皮肤没有使用这种动效时原样返回 [child]。
class SkinTip extends StatelessWidget {
  const SkinTip({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context), box = tokens.skinBox('progress.bar');
    if (box?.motion?.kind != 'tip') return child;
    final pill = box!.shape?.style == 'pill';
    return RepaintBoundary(
      child: ClipPath(
        clipper: _TipClipper(pill),
        child: CustomPaint(foregroundPainter: _TipPainter(pill, tokens.card, skinPlays(context) ? SkinClock.instance : null), child: child),
      ),
    );
  }
}

/// 与 WebUI 的 `tipRules` 相同。
double _tipWidth(bool pill, Size size) => pill ? size.height : 4;

class _TipClipper extends CustomClipper<Path> {
  const _TipClipper(this.pill);
  final bool pill;

  @override
  Path getClip(Size size) {
    final tip = _tipWidth(pill, size), rest = Rect.fromLTRB(0, 0, math.max(0, size.width - tip - 3), size.height);
    final end = Rect.fromLTRB(size.width - tip, 0, size.width, size.height);
    if (!pill) return Path()..addRect(rest)..addRect(end);
    return Path()..addRRect(RRect.fromRectAndRadius(rest, Radius.circular(size.height / 2)))..addOval(end);
  }

  @override
  bool shouldReclip(_TipClipper old) => old.pill != pill;
}

class _TipPainter extends CustomPainter {
  const _TipPainter(this.pill, this.color, this.clock) : super(repaint: clock);
  final bool pill;
  final Color color;
  final SkinClock? clock;

  @override
  void paint(Canvas canvas, Size size) {
    if (clock == null) return;
    final phase = clock!.seconds / 1.6 % 2, at = phase > 1 ? 2 - phase : phase;
    final shade = 0.8 * Curves.easeInOut.transform(((at - 0.2) / 0.8).clamp(0, 1));
    canvas.drawRect(Rect.fromLTRB(size.width - _tipWidth(pill, size), 0, size.width, size.height), Paint()..color = color.withValues(alpha: shade));
  }

  @override
  bool shouldRepaint(_TipPainter old) => old.pill != pill || old.color != color || old.clock != clock;
}

/// 页面载入中的动画。皮肤可以更换样式，并显示一行文字。
class StudioLoading extends StatelessWidget {
  const StudioLoading({super.key, this.size, this.showLabel = true});

  /// 没有启用皮肤时圆环的大小。
  final double? size;

  /// 旁边已有说明文字时设为 false。
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context), box = tokens.skinBox('loading');
    final text = showLabel ? box?.label : null, ink = box.ink(tokens.primary);
    final label = text == null || text.text.isEmpty ? null : _SpinnerLabel(text, ink);
    if (box == null || box.spinner == 'ring' && label == null) {
      final ring = CircularProgressIndicator(strokeWidth: 2, color: ink);
      return size == null ? ring : SizedBox.square(dimension: size, child: ring);
    }
    final kind = box.spinner;
    if (kind == 'bracket') {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: _Spinner(kind, ink, tokens.primaryFill, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 18), child: label)),
      );
    }
    final spinner = kind == 'ring'
        ? SizedBox.square(dimension: size ?? 36, child: CircularProgressIndicator(strokeWidth: 2, color: ink))
        : _Spinner(kind, ink, tokens.primaryFill);
    // 有标记移动的几种，文字在上方；细线与色带的文字和线的起点对齐。
    final above = _tracks.containsKey(kind);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: kind == 'line' || kind == 'bar' ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          if (above && label != null) ...[label, SizedBox(height: kind == 'pill' ? 14 : 12)],
          spinner,
          if (!above && label != null) ...[const SizedBox(height: 16), label],
        ],
      ),
    );
  }
}

/// 在直线上来回移动的标记：长度、粗细与标记的长度。与 WebUI 的 `TRACKS` 相同。
const Map<String, (Size, double)> _tracks = {
  'line': (Size(168, 3), 28),
  'bar': (Size(168, 6), 34),
  'pill': (Size(150, 14), 34),
};

class _Spinner extends StatefulWidget {
  const _Spinner(this.kind, this.color, this.mark, {this.child});
  final String kind;
  final Color color;

  /// 移动的标记的颜色。
  final Color mark;
  final Widget? child;

  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      return;
    }
    final (duration, back) = switch (widget.kind) { 'blocks' => (1000, false), 'diamond' => (1600, false), 'bracket' => (1400, true), _ => (1700, true) };
    _controller.repeat(period: Duration(milliseconds: duration), reverse: back);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          size: widget.kind == 'blocks' ? const Size(56, 8) : _tracks[widget.kind]?.$1 ?? const Size(26, 26),
          painter: _SpinnerPainter(widget.kind, widget.color, widget.mark, _controller),
          child: widget.child,
        ),
      );
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter(this.kind, this.color, this.mark, this.progress) : super(repaint: progress);
  final String kind;
  final Color color, mark;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color, accent = Paint()..color = mark;
    if (kind == 'blocks') {
      final lit = (progress.value * 5).floor() % 5;
      for (var i = 0; i < 5; i++) {
        canvas.drawRect(Rect.fromLTWH(i * 12, 0, 8, 8), paint..color = i == lit ? color : color.withValues(alpha: color.a * 0.25));
      }
      return;
    }
    if (_tracks[kind] case (_, final length)?) {
      final at = const Cubic(0.65, 0, 0.35, 1).transform(progress.value);
      if (kind == 'pill') {
        Rect inset(double by) => (Offset.zero & size).deflate(by);
        final inner = inset(4);
        canvas
          ..drawRRect(RRect.fromRectAndRadius(inset(1), Radius.circular(size.height / 2)), paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2)
          ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(inner.left + at * (inner.width - length), inner.top, length, inner.height), Radius.circular(inner.height / 2)), accent);
        return;
      }
      final track = kind == 'line' ? Rect.fromLTWH(0, (size.height - 1) / 2, size.width, 1) : Offset.zero & size;
      canvas
        ..drawRect(track, paint..color = color.withValues(alpha: color.a * (kind == 'line' ? 0.3 : 0.14)))
        ..drawRect(Rect.fromLTWH(at * (size.width - length), 0, length, size.height), accent);
      return;
    }
    if (kind == 'bracket') {
      // 左上与右下的角括号围住文字，缓慢地张开与收拢；右上是主色的短标记。
      const arm = 10.0, line = 2.0;
      final d = 7 * (1 - Curves.easeInOut.transform(progress.value)), right = size.width - d, bottom = size.height - d;
      canvas
        ..drawRect(Rect.fromLTWH(d, d, arm, line), paint)
        ..drawRect(Rect.fromLTWH(d, d + line, line, arm - line), paint)
        ..drawRect(Rect.fromLTWH(right - arm, bottom - line, arm, line), paint)
        ..drawRect(Rect.fromLTWH(right - line, bottom - arm, line, arm - line), paint)
        ..drawRect(Rect.fromLTWH(right - 12, d, 12, 3), accent);
      return;
    }
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..rotate(math.pi * (0.25 + const Cubic(0.7, 0, 0.3, 1).transform(progress.value)))
      ..drawRect(Rect.fromCenter(center: Offset.zero, width: 16, height: 16), paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) => old.kind != kind || old.color != color || old.mark != mark;
}

/// 用字母轮廓绘制，不受系统字体影响。
class _SpinnerLabel extends StatelessWidget {
  const _SpinnerLabel(this.label, this.color);
  final SkinLabel label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final (size, path) = skinLetters(label.text, label.size, face: label.face, stretch: label.stretch, spacing: label.spacing, italic: label.italic);
    return CustomPaint(size: size, painter: _LettersPainter(path, color, skinStroke(label.face, label.size, label.outline)));
  }
}

class _LettersPainter extends CustomPainter {
  const _LettersPainter(this.path, this.color, this.stroke);
  final Path path;
  final Color color;

  /// 描边的粗细；0 为实心。
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(path, Paint()
    ..color = color
    ..style = stroke > 0 ? PaintingStyle.stroke : PaintingStyle.fill
    ..strokeWidth = stroke);

  @override
  bool shouldRepaint(_LettersPainter old) => !identical(old.path, path) || old.color != color || old.stroke != stroke;
}
