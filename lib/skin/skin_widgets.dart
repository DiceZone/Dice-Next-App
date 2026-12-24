import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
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
          child: SkinContainer(
            'progress.bar',
            decoration: BoxDecoration(color: color ?? tokens.primaryFill, borderRadius: BorderRadius.circular(999)),
            own: {if (color != null) 'fill'},
          ),
        ),
      ),
    );
  }
}

/// 页面载入中的动画。皮肤可以更换样式，并在下方显示一行文字。
class StudioLoading extends StatelessWidget {
  const StudioLoading({super.key, this.size, this.showLabel = true});

  /// 没有启用皮肤时圆环的大小。
  final double? size;

  /// 旁边已有说明文字时设为 false。
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context), box = tokens.skinBox('loading');
    if (box == null || box.spinner == 'ring' && (!showLabel || box.label.isEmpty)) {
      final ring = CircularProgressIndicator(strokeWidth: 2, color: box.ink(tokens.primary));
      return size == null ? ring : SizedBox.square(dimension: size, child: ring);
    }
    final ink = box.ink(tokens.primary);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (box.spinner == 'ring')
          SizedBox.square(dimension: size ?? 36, child: CircularProgressIndicator(strokeWidth: 2, color: ink))
        else
          _Spinner(box.spinner, ink),
        if (showLabel && box.label.isNotEmpty) ...[const SizedBox(height: 16), _SpinnerLabel(box.label, ink)],
      ],
    );
  }
}

class _Spinner extends StatefulWidget {
  const _Spinner(this.kind, this.color);
  final String kind;
  final Color color;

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
    } else {
      _controller.repeat(period: Duration(milliseconds: widget.kind == 'blocks' ? 1000 : 1600));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          size: widget.kind == 'blocks' ? const Size(56, 8) : const Size(26, 26),
          painter: _SpinnerPainter(widget.kind, widget.color, _controller),
        ),
      );
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter(this.kind, this.color, this.progress) : super(repaint: progress);
  final String kind;
  final Color color;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    if (kind == 'blocks') {
      final lit = (progress.value * 5).floor() % 5;
      for (var i = 0; i < 5; i++) {
        canvas.drawRect(Rect.fromLTWH(i * 12, 0, 8, 8), paint..color = i == lit ? color : color.withValues(alpha: color.a * 0.25));
      }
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
  bool shouldRepaint(_SpinnerPainter old) => old.kind != kind || old.color != color;
}

/// 用字母轮廓绘制，不受系统字体影响。
class _SpinnerLabel extends StatelessWidget {
  const _SpinnerLabel(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final (size, path) = skinLetters(text, 8, face: 'mono', spacing: 0.41);
    return CustomPaint(size: size, painter: _LettersPainter(path, color));
  }
}

class _LettersPainter extends CustomPainter {
  const _LettersPainter(this.path, this.color);
  final Path path;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(path, Paint()..color = color);

  @override
  bool shouldRepaint(_LettersPainter old) => !identical(old.path, path) || old.color != color;
}
