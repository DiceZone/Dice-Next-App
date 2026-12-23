import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Tells every [OverflowText] below it whether text that does not fit scrolls
/// (设置 › 界面设置 › 过长文字自动滚动). Without a scope the text only ellipsizes.
class OverflowTextScope extends InheritedWidget {
  const OverflowTextScope({
    super.key,
    required this.scroll,
    required super.child,
  });

  final bool scroll;

  static bool scrollOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OverflowTextScope>()?.scroll ??
      false;

  @override
  bool updateShouldNotify(OverflowTextScope oldWidget) =>
      oldWidget.scroll != scroll;
}

/// Text that ellipsizes when it does not fit. On a single line it also
/// scrolls in a loop if [OverflowTextScope] allows it: after a rest the text
/// leaves to the left, its beginning follows after a gap and stops in place.
///
/// The ordinary [Text] stays in the tree and keeps doing layout, semantics and
/// hit testing; scrolling only replaces what is painted, so the size of the
/// surrounding layout never changes.
class OverflowText extends StatefulWidget {
  const OverflowText(
    String this.data, {
    super.key,
    this.fullText,
    this.style,
    this.textAlign,
    this.textScaler,
    this.maxLines = 1,
  }) : span = null;

  const OverflowText.rich(
    InlineSpan this.span, {
    super.key,
    this.style,
    this.textAlign,
    this.textScaler,
  })  : data = null,
        fullText = null,
        maxLines = 1;

  final String? data;
  final InlineSpan? span;

  /// The complete text when [data] was already shortened by the caller.
  final String? fullText;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextScaler? textScaler;

  /// Only single-line text scrolls. More lines ellipsize at the end, null wraps
  /// without a limit.
  final int? maxLines;

  /// How long the text rests before each lap.
  static const rest = Duration(seconds: 3);

  /// Space between the end of the text and its returning beginning.
  static const gap = 40.0;

  /// Reading speed in logical pixels per second.
  static const speed = 40.0;

  /// Tests that wait for a still screen turn this off: with several texts
  /// going round, one of them is always moving.
  @visibleForTesting
  static bool debugScroll = true;

  @override
  State<OverflowText> createState() => _OverflowTextState();
}

class _OverflowTextState extends State<OverflowText>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;
  Timer? _timer;
  bool _moving = false;
  bool _allowed = false;

  _RenderOverflowText? get _box {
    final found = mounted ? context.findRenderObject() : null;
    return found is _RenderOverflowText ? found : null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _allowed = OverflowText.debugScroll &&
        OverflowTextScope.scrollOf(context) &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (!_allowed) _halt();
  }

  @override
  void didUpdateWidget(covariant OverflowText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data ||
        oldWidget.fullText != widget.fullText ||
        oldWidget.span != widget.span) {
      _halt();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl?.dispose();
    super.dispose();
  }

  /// Back to the resting state. The next paint starts a new wait.
  void _halt() {
    _timer?.cancel();
    _timer = null;
    _moving = false;
    _ctrl?.value = 0;
  }

  void _haltAndRebuild() {
    if (mounted && _moving) setState(_halt);
  }

  /// Called while painting, so nothing here may touch the render tree.
  void _painted(bool overflowing) {
    if (!overflowing) {
      _timer?.cancel();
      _timer = null;
      if (_moving) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _haltAndRebuild());
      }
    } else if (!_moving && _timer == null) {
      _wait();
    }
  }

  void _wait() => _timer = Timer(OverflowText.rest, _begin);

  void _begin() {
    _timer = null;
    final box = _box;
    final lap = box?.lapExtent;
    if (!_allowed || box == null || lap == null) return;
    if (!box.inViewport) return _wait();
    final ctrl = _ctrl ??= AnimationController(vsync: this)
      ..addStatusListener(_statusChanged);
    setState(() => _moving = true);
    ctrl.animateTo(
      1,
      duration: Duration(
        milliseconds: (lap / OverflowText.speed * 1000).round(),
      ),
    );
  }

  /// After a lap the text is where it started; painting it starts a new rest.
  void _statusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed) _haltAndRebuild();
  }

  @override
  Widget build(BuildContext context) {
    final span = widget.span;
    final text = span != null
        ? Text.rich(
            span,
            style: widget.style,
            textAlign: widget.textAlign,
            textScaler: widget.textScaler,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          )
        : Text(
            widget.data!,
            style: widget.style,
            textAlign: widget.textAlign,
            textScaler: widget.textScaler,
            // Screen readers get the text the caller had to shorten.
            semanticsLabel: widget.fullText,
            maxLines: widget.maxLines,
            overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
          );
    if (!_allowed || widget.maxLines != 1) return text;
    return _OverflowPaint(
      fullText: widget.fullText,
      position: _moving ? _ctrl : null,
      onPaint: _painted,
      onHidden: _haltAndRebuild,
      child: text,
    );
  }
}

class _OverflowPaint extends SingleChildRenderObjectWidget {
  const _OverflowPaint({
    required this.fullText,
    required this.position,
    required this.onPaint,
    required this.onHidden,
    required super.child,
  });

  final String? fullText;
  final Animation<double>? position;
  final ValueChanged<bool> onPaint;
  final VoidCallback onHidden;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderOverflowText()
    ..fullText = fullText
    ..onPaint = onPaint
    ..onHidden = onHidden
    ..position = position;

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderOverflowText renderObject,
  ) {
    renderObject
      ..fullText = fullText
      ..onPaint = onPaint
      ..onHidden = onHidden
      ..position = position;
  }
}

class _RenderOverflowText extends RenderProxyBox {
  /// Width of the soft edge where moving text enters and leaves.
  static const _fade = 12.0;

  late ValueChanged<bool> onPaint;
  late VoidCallback onHidden;

  String? _fullText;
  set fullText(String? value) {
    if (value == _fullText) return;
    _fullText = value;
    markNeedsPaint();
  }

  Animation<double>? _position;
  set position(Animation<double>? value) {
    if (identical(value, _position)) return;
    if (attached) _position?.removeListener(_tick);
    _position = value;
    _awaitingPaint = false;
    if (attached) _position?.addListener(_tick);
    // Moving text repaints alone, not together with the page around it.
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get isRepaintBoundary => _position != null;

  bool _awaitingPaint = false;

  void _tick() {
    // The previous step was never painted: the text is off stage.
    if (_awaitingPaint) return onHidden();
    _awaitingPaint = true;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position?.addListener(_tick);
  }

  @override
  void detach() {
    _position?.removeListener(_tick);
    super.detach();
  }

  @override
  void dispose() {
    _painter?.dispose();
    super.dispose();
  }

  RenderParagraph? get _paragraph {
    RenderObject? node = child;
    while (node != null && node is! RenderParagraph) {
      RenderObject? next;
      node.visitChildren((found) => next ??= found);
      node = next;
    }
    return node as RenderParagraph?;
  }

  static bool _scrollable(RenderParagraph paragraph) =>
      paragraph.textDirection == TextDirection.ltr &&
      paragraph.text.visitChildren((span) => span is! PlaceholderSpan);

  TextPainter? _painter;

  /// The complete text on one line, rebuilt when the paragraph changed.
  TextPainter _fullPainter(RenderParagraph paragraph) {
    final full = _fullText;
    final text = full == null
        ? paragraph.text
        : TextSpan(text: full, style: paragraph.text.style);
    return (_painter ??= TextPainter())
      ..text = text
      ..textDirection = paragraph.textDirection
      ..textScaler = paragraph.textScaler
      ..strutStyle = paragraph.strutStyle
      ..locale = paragraph.locale
      ..textHeightBehavior = paragraph.textHeightBehavior
      ..maxLines = 1
      ..layout();
  }

  /// How far one lap moves the text, or null when all of it fits.
  double? get lapExtent {
    final paragraph = _paragraph;
    if (paragraph == null || !hasSize || !_scrollable(paragraph)) return null;
    final width = _fullPainter(paragraph).width;
    return width > size.width ? width + OverflowText.gap : null;
  }

  /// Whether any part is inside every scroll area around it. A page inside a
  /// scroll view is painted as a whole, including what is scrolled away.
  bool get inViewport {
    if (!attached || !hasSize) return false;
    var viewport = RenderAbstractViewport.maybeOf(this);
    while (viewport != null) {
      final rect = MatrixUtils.transformRect(
        getTransformTo(viewport),
        Offset.zero & size,
      );
      if (!rect.overlaps(viewport.paintBounds)) return false;
      viewport = RenderAbstractViewport.maybeOf(viewport.parent);
    }
    return true;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _awaitingPaint = false;
    final paragraph = _paragraph;
    final overflowing = paragraph != null &&
        size.width > 0 &&
        (_fullText != null || paragraph.didExceedMaxLines) &&
        _scrollable(paragraph);
    onPaint(overflowing);
    final position = _position;
    if (!overflowing || position == null) {
      super.paint(context, offset);
      return;
    }
    final painter = _fullPainter(paragraph);
    if (painter.width <= size.width) {
      super.paint(context, offset);
      return;
    }
    final lap = painter.width + OverflowText.gap;
    final shift = lap * position.value;
    // Glyphs may reach above or below a tight line box.
    final slack = size.height / 4;
    final area = Rect.fromLTRB(
      offset.dx,
      offset.dy - slack,
      offset.dx + size.width,
      offset.dy + size.height + slack,
    );
    final edge = (_fade / size.width).clamp(0.0, 0.25);
    // The beginning is fully visible whenever it stands at its place.
    final left = 1 - (math.min(shift, lap - shift) / _fade).clamp(0.0, 1.0);
    context.canvas
      ..saveLayer(area, Paint())
      ..clipRect(area);
    painter
      ..paint(context.canvas, offset.translate(-shift, 0))
      ..paint(context.canvas, offset.translate(lap - shift, 0));
    context.canvas
      ..drawRect(
        area,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            area.centerLeft,
            area.centerRight,
            [
              Color.fromRGBO(0, 0, 0, left),
              const Color(0xFF000000),
              const Color(0xFF000000),
              const Color(0x00000000),
            ],
            [0, edge, 1 - edge, 1],
          ),
      )
      ..restore();
  }
}
