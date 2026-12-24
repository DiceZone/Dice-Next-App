import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show FlexParentData, RenderFlex;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'skin_figure.dart';
import 'skin_glyphs.dart';
import 'skin_overlay.dart' show SkinScrim;
import 'skin_painter.dart' show SkinShapeBorder;
import 'skin_shapes.dart' show skinBandGroups;
import 'skin_spec.dart' show skinArrowSpeed, skinWordsSpeed;
import 'skin_theme.dart';
import 'skin_words.dart';

/// 是否播放皮肤的动态效果。系统要求减少动态效果，或用户已停止特效时不播放。
bool skinPlays(BuildContext context) =>
    AppTokens.of(context).skin?.still == false && !MediaQuery.disableAnimationsOf(context) && TickerMode.valuesOf(context).enabled;

/// 动态背景与进度条共用的时钟。没有画面使用时停止，App 在后台时不计时。
class SkinClock extends ChangeNotifier {
  SkinClock._();
  static final instance = SkinClock._();

  /// 页面底的动态背景使用的时钟。弹窗的遮罩盖住页面时停在原处，不必每一帧都重新模糊后方的画面。
  static final page = SkinClock._();
  int _held = 0;
  void held(bool on) => _held += on ? 1 : -1;

  /// 每秒约 30 次。
  static const interval = 33;
  Timer? _timer;
  double seconds = 0;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _timer ??= Timer.periodic(const Duration(milliseconds: interval), (_) {
      if (_held > 0 || !SchedulerBinding.instance.framesEnabled) return;
      seconds += interval / 1000;
      notifyListeners();
    });
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners) return;
    _timer?.cancel();
    _timer = null;
  }
}

/// 弹窗用自己的尺寸平铺，裁切底图时保留外侧阴影和内容原有的内边距。
class SkinPanel extends StatefulWidget {
  const SkinPanel({super.key, required this.decoration, required this.child, this.width, this.height,
    this.padding, this.clipBehavior = Clip.none, this.includeBorder = true});

  final Decoration decoration;
  final Widget child;
  final double? width, height;
  final EdgeInsetsGeometry? padding;
  final Clip clipBehavior;
  final bool includeBorder;

  @override
  State<SkinPanel> createState() => _SkinPanelState();
}

class _SkinPanelState extends State<SkinPanel> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) SkinScrim.attach(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final SkinPanel(:decoration, :child, :width, :height, :padding, :clipBehavior, :includeBorder) = widget;
    final look = decoration;
    if (look is! SkinDecoration || look.box.effects.isEmpty) {
      if (!includeBorder) return DecoratedBox(decoration: look, child: child);
      return Container(width: width, height: height, padding: padding, decoration: look, clipBehavior: clipBehavior, child: child);
    }
    final insets = (padding ?? EdgeInsets.zero).add(includeBorder ? look.padding : EdgeInsets.zero);
    final content = Padding(padding: insets, child: child);
    return SizedBox(
      width: width,
      height: height,
      child: SkinSurface(
        decoration: look,
        local: true,
        child: clipBehavior == Clip.none ? content : ClipPath(clipper: ShapeBorderClipper(shape: SkinShapeBorder(look)), child: content),
      ),
    );
  }
}

/// 带有皮肤底色与底纹的一块区域，例如页面底与登录页。皮肤含有动态背景时在 [child] 之后播放；
/// 停止特效后只留下大字与骰子，并保持不动。
class SkinSurface extends StatelessWidget {
  const SkinSurface({super.key, required this.decoration, this.child, this.local = false});
  final bool local;

  final Decoration decoration;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    var look = decoration;
    Widget? backdrop;
    final bottom = local ? 0.0 : MediaQuery.viewPaddingOf(context).bottom;
    Rect frame() {
      final render = context.findRenderObject()! as RenderBox;
      return local ? Offset.zero & render.size : skinFrame(render);
    }
    if (look is SkinDecoration) look = SkinDecoration(look.box, look.base, look.images, pageName: look.pageName, safeBottom: bottom, frame: frame);
    if (look is SkinDecoration && look.box.effects.isNotEmpty) {
      final box = look.box, playing = skinPlays(context);
      final moving = playing && box.effects.any((effect) => effect.kind == 'drift') && box.texture?.period != null;
      if (playing || box.effects.any((effect) => effect.kind == 'marquee' || effect.kind == 'bands' || effect.kind == 'figure')) {
        final layers = _layers[box] ??= _Layers(box);
        backdrop = Stack(
          fit: StackFit.expand,
          children: [
            _Backdrop(box, playing, frame, local ? SkinClock.instance : SkinClock.page),
            // 标记盖在图案之上。
            if (box.marks.isNotEmpty)
              IgnorePointer(child: RepaintBoundary(child: DecoratedBox(decoration: SkinDecoration(layers.marks, const BoxDecoration(), look.images, pageName: look.pageName, safeBottom: bottom, frame: frame)))),
          ],
        );
        if (local) backdrop = ClipPath(clipper: ShapeBorderClipper(shape: SkinShapeBorder(look)), child: backdrop);
        // 移动的底纹由动态背景绘制。
        look = SkinDecoration(moving ? layers.plain : layers.unmarked, look.base, look.images, pageName: look.pageName, frame: frame);
      }
    }
    // 无论有没有动态背景，元件的层级都相同，切换皮肤时 child 的状态不变。
    return DecoratedBox(
      decoration: look,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(child: backdrop ?? const SizedBox.shrink()),
          ?child,
        ],
      ),
    );
  }

  static final _layers = Expando<_Layers>();
}

/// 有动态背景时，底色、底纹与标记分开绘制。
class _Layers {
  _Layers(SkinBox box)
      : unmarked = SkinBox({...box.values}..remove('marks')),
        plain = SkinBox({...box.values}..remove('marks')..remove('texture')),
        marks = SkinBox({'fill': null, 'marks': box.marks});

  final SkinBox unmarked, plain, marks;
}

class _Backdrop extends StatefulWidget {
  const _Backdrop(this.box, this.playing, this.frame, this.clock);
  final SkinBox box;
  final bool playing;
  final ValueGetter<Rect> frame;
  final SkinClock clock;

  @override
  State<_Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<_Backdrop> {
  final _field = _Field();
  ui.Image? _tile;
  (SkinTexture, double)? _tileOf;

  /// 把底纹画成一个可以无缝拼接的图块，移动时只平移图块。
  void _render(SkinTexture? texture, double ratio) {
    if (texture == null || texture.period == null) return;
    if (_tileOf case (final from, final at) when identical(from, texture) && at == ratio) return;
    _tileOf = (texture, ratio);
    _tile?.dispose();
    _tile = SkinDecoration.skinTile(texture, ratio);
  }

  _BandTiles? _bands;

  @override
  void dispose() {
    _tile?.dispose();
    _bands?.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final box = widget.box;
    if (box.effects.any((effect) => effect.kind == 'drift')) _render(box.texture, MediaQuery.devicePixelRatioOf(context));
    final bands = box.effects.where((effect) => effect.kind == 'bands').firstOrNull, old = _bands;
    _bands = bands == null ? null : _BandTiles.of(bands, MediaQuery.devicePixelRatioOf(context));
    old?.release();
    return IgnorePointer(
      child: RepaintBoundary(
        child: ClipRect(
          child: CustomPaint(painter: _EffectPainter(box, _tile, _bands, widget.playing ? _field : null, widget.frame, widget.clock), willChange: widget.playing),
        ),
      ),
    );
  }
}

typedef _BandKey = (String, String, bool, double, Color, double, SkinGlyphs?, List<SkinFigure>);

/// 斜排字带的图块。各组只画一次，之后每一帧只平移，不再逐个描绘字母。
/// 相同的图块由叠在一起的各层共用，没有使用者时释放。
class _BandTiles {
  _BandTiles._(this._key, SkinEffect effect, double ratio) {
    final (tall, rows) = _layout(effect);
    height = tall;
    for (final (period, items) in rows) {
      final bounds = items.map((item) => item.at).reduce((a, b) => a.expandToInclude(b));
      final top = bounds.top.floorToDouble() - 1, high = bounds.bottom.ceilToDouble() + 1 - top;
      // 过宽的图块缩小后再放大显示，不超过显卡允许的大小。
      final scale = math.min(ratio, 4096 / period), wide = (period * scale).ceil(), deep = (high * scale).ceil();
      final recorder = ui.PictureRecorder(), canvas = Canvas(recorder)..scale(wide / period, deep / high)..translate(0, -top);
      final paint = Paint()..color = effect.color!;
      for (final (at: _, :path, :line) in items) {
        canvas.drawPath(path, skinShapePaint(paint, line));
      }
      final picture = recorder.endRecording();
      groups.add((period, top, high, picture.toImageSync(wide, deep)));
      picture.dispose();
    }
  }

  static final _shared = <_BandKey, _BandTiles>{};

  /// 取得图块，用完后要调用 [release]。
  static _BandTiles of(SkinEffect effect, double ratio) {
    final key = (effect.text, effect.lines.join('\n'), effect.figures, effect.size, effect.color!, ratio, effect.face, effect.shapes);
    return (_shared[key] ??= _BandTiles._(key, effect, ratio)).._users += 1;
  }

  final _BandKey _key;
  int _users = 0;
  late final double height;

  /// 每组的周期、上边缘、高度与图块。
  final groups = <(double, double, double, ui.Image)>[];

  void release() {
    if (--_users > 0) return;
    _shared.remove(_key);
    for (final (_, _, _, image) in groups) {
      image.dispose();
    }
  }

  void paint(Canvas canvas, Size size, SkinEffect effect, double now) {
    final angle = effect.angle * math.pi / 180, moved = now * effect.speed;
    final paint = Paint()..filterQuality = FilterQuality.low;
    // 旋转前留出覆盖四角的余量。
    final spare = math.sin(angle).abs() * 1.08;
    final area = Rect.fromCenter(center: Offset.zero, width: size.width + spare * size.height, height: size.height + spare * size.width);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-angle);
    for (final (period, top, high, image) in groups) {
      final all = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
      for (var y = area.top; y < area.bottom; y += height) {
        for (var x = area.left + (effect.to == 'right' ? moved % period - period : -(moved % period)); x < area.right; x += period) {
          final at = Rect.fromLTWH(x, y + top, period, high);
          if (at.overlaps(area)) canvas.drawImageRect(image, all, at, paint);
        }
      }
    }
    canvas.restore();
  }

  /// 斜排字带的一个图块：每组是一行特大字与紧接着的中字、小字，下方留空。与 WebUI 的 bandTiles 相同。
  /// 各组的周期与组内的内容；[line] 不为 null 的是线条图形。
  static (double, List<(double, List<({Rect at, Path path, double? line})>)>) _layout(SkinEffect effect) {
    const lines = .18;
    final SkinEffect(:text, :size) = effect;
    // 自订的短句依次替换默认的短句，用完后从头开始。
    var next = 0, used = 0;
    final groups = <(double, List<({Rect at, Path path, double? line})>)>[];
    var top = 0.0;
    for (final rows in skinBandGroups) {
      final drawn = <(double, double, double, List<(double, Path, double?)>)>[];
      for (final row in rows) {
        final high = row.size * size, items = <(double, Path, double?)>[];
        for (final original in row.items) {
          final phrase = original.startsWith('=');
          if (!effect.figures && !phrase && original != r'$text') continue;
          final item = phrase && effect.lines.isNotEmpty ? '=${effect.lines[next++ % effect.lines.length]}' : original;
          final words = item == r'$text' ? [text] : item.startsWith('=') ? item.substring(1).split('|') : null;
          if (words == null) {
            final scale = high / 1000, own = effect.shapes.isEmpty ? null : effect.shapes[used++ % effect.shapes.length];
            final (advance, shape) = own == null ? skinBandShapes[item]! : (own.width, skinOutline(own));
            final path = shape.transform(Matrix4.diagonal3Values(scale, scale, 1).storage)..fillType = own == null ? PathFillType.evenOdd : PathFillType.nonZero;
            items.add((advance * scale, path, own?.line == null ? null : own!.line! * scale));
            continue;
          }
          final cap = words.length > 1 ? high * (1 - lines * (words.length - 1)) / words.length : high;
          final path = Path()..fillType = effect.face == null ? PathFillType.evenOdd : PathFillType.nonZero;
          var width = 0.0;
          for (final (i, word) in words.indexed) {
            final (area, letters) = skinLetters(word, cap, face: effect.face ?? 'bold');
            path.addPath(letters, Offset(0, i * (cap + high * lines)));
            width = math.max(width, area.width);
          }
          items.add((width, path, null));
        }
        final gap = row.gap * high;
        drawn.add((top, gap, items.fold(0.0, (sum, item) => sum + item.$1 + gap), items));
        top += high + row.after * size;
      }
      // 组内各行以最长的一行为准补足间隔，一起移动。
      final period = drawn.map((row) => row.$3).reduce(math.max).ceilToDouble(), placed = <({Rect at, Path path, double? line})>[];
      for (final (y, gap, natural, items) in drawn) {
        final space = gap + (period - natural) / items.length;
        var x = 0.0;
        for (final (width, path, line) in items) {
          final at = path.shift(Offset(x, y));
          placed.add((at: at.getBounds().inflate((line ?? 0) / 2), path: at, line: line));
          x += width + space;
        }
      }
      groups.add((period, placed));
    }
    return (top.ceilToDouble(), groups);
  }
}

class _EffectPainter extends CustomPainter {
  _EffectPainter(this.box, this.tile, this.bands, this.field, this.frame, this.clock) : super(repaint: field == null ? null : clock);

  final SkinBox box;
  final ui.Image? tile;
  final _BandTiles? bands;

  /// 停止特效后为 null，此时只绘制大字与骰子。
  final _Field? field;
  final ValueGetter<Rect> frame;
  final SkinClock clock;

  @override
  void paint(Canvas canvas, Size _) {
    final now = clock.seconds, field = this.field;
    final Rect(:topLeft, :size) = frame();
    canvas.translate(topLeft.dx, topLeft.dy);
    for (final effect in box.effects) {
      // 切换页面的过场由 SkinSweep 绘制。
      if (effect.kind == 'sweep') continue;
      if (effect.kind == 'marquee') {
        _marquee(canvas, size, effect, field == null ? 0 : now);
      } else if (effect.kind == 'bands') {
        bands?.paint(canvas, size, effect, now);
      } else if (effect.kind == 'figure') {
        paintSkinFigure(canvas, size, effect, field?.since(now));
      } else if (field == null) {
        continue;
      } else if (effect.kind == 'drift') {
        _drift(canvas, size, effect, now);
      } else {
        field
          ..advance(effect, size, now)
          ..paint(canvas, effect, size);
      }
    }
  }

  void _drift(Canvas canvas, Size size, SkinEffect effect, double now) {
    final tile = this.tile, texture = box.texture;
    if (tile == null || texture?.period == null) return;
    final (across, down) = texture!.period!;
    final (x, y) = switch (effect.to) {
      'left' => (-1, 0), 'right' => (1, 0), 'up' => (0, -1), 'down' => (0, 1),
      'tl' => (-1, -1), 'tr' => (1, -1), 'bl' => (-1, 1), _ => (1, 1),
    };
    // 斜向移动时，横向与纵向同时走完各自的一段。
    final moved = now * effect.speed / (x != 0 ? across : down) % 1;
    canvas.drawRect(Offset.zero & size, Paint()..shader = SkinDecoration.skinTileShader(texture, tile, Offset(x * moved * across, y * moved * down)));
  }

  /// 横向重复的一行大字，间隔与 WebUI 的 `marqueeLayer` 相同。
  static void _marquee(Canvas canvas, Size size, SkinEffect effect, double now) {
    final face = effect.face ?? 'bold', room = effect.face == null ? 0.0 : skinOverhang(effect.text, face) * effect.size;
    final (area, path) = skinLetters(effect.text, effect.size, face: face, stretch: effect.stretch, spacing: 0.02);
    final period = (area.width + effect.size * 0.4).ceilToDouble(), height = (effect.size * 1.04 + room * 2).ceilToDouble();
    final moved = now * effect.speed % period, paint = Paint()..color = effect.color!;
    final top = (size.height - height) * effect.y / 100 + effect.size * 0.02 + room;
    for (var x = effect.to == 'right' ? moved - period : -moved; x < size.width; x += period) {
      canvas.drawPath(path.shift(Offset(x, top)), paint);
    }
  }

  @override
  bool shouldRepaint(_EffectPainter old) => !identical(old.box, box) || !identical(old.tile, tile) || !identical(old.bands, bands) || !identical(old.field, field);
}

/// 粒子。数值与 WebUI 的 backdrop.ts 相同。
class _Field {
  static const most = 200, mostLinked = 90, link = 130.0;

  final _random = math.Random();
  final _items = <_Particle>[];
  double? _last, _start;

  /// 开始播放以来的秒数。
  double since(double now) => now - (_start ??= now);

  void advance(SkinEffect effect, Size area, double now) {
    final wanted = math.min(effect.style == 'link' ? mostLinked : most, (area.width * area.height * effect.count / 1e6).round());
    while (_items.length < wanted) {
      _items.add(_Particle(_random.nextDouble() * area.width, _random.nextDouble() * area.height, _random.nextDouble() * math.pi * 2, 0.4 + _random.nextDouble() * 0.6));
    }
    _items.length = wanted;
    final seconds = math.min(0.1, now - (_last ?? now));
    _last = now;
    if (seconds <= 0) return;
    double wrap(double value, double limit) => value < -effect.size ? limit + effect.size : value > limit + effect.size ? -effect.size : value;
    final vertical = switch (effect.style) { 'rise' => -1.0, 'fall' => 1.0, _ => 0.0 };
    for (final item in _items) {
      final step = effect.speed * item.depth * seconds;
      if (vertical != 0) item.angle += seconds;
      item
        ..x = wrap(item.x + (vertical == 0 ? math.cos(item.angle) * step : math.sin(item.angle) * step * 0.4), area.width)
        ..y = wrap(item.y + (vertical == 0 ? math.sin(item.angle) * step : vertical * step), area.height);
    }
  }

  void paint(Canvas canvas, SkinEffect effect, Size area) {
    final color = effect.color!, paint = Paint();
    Color faded(double amount) => color.withValues(alpha: color.a * amount.clamp(0.0, 1.0));
    if (effect.style == 'link') {
      paint.strokeWidth = 1;
      for (var i = 0; i < _items.length; i++) {
        for (var j = i + 1; j < _items.length; j++) {
          final from = Offset(_items[i].x, _items[i].y), to = Offset(_items[j].x, _items[j].y), distance = (from - to).distance;
          if (distance < link) canvas.drawLine(from, to, paint..color = faded((1 - distance / link) * 0.5));
        }
      }
    }
    for (final item in _items) {
      final side = effect.size * item.depth, center = Offset(item.x, item.y);
      // 上浮的粒子在接近顶部时淡出，飘落的在接近底部时淡出。
      final fade = switch (effect.style) { 'rise' => item.y / area.height, 'fall' => 1 - item.y / area.height, _ => 1.0 };
      paint.color = faded(item.depth * math.min(1, math.max(0, fade * 2)));
      if (effect.particle case final figure?) {
        // 上升与落下时左右摇摆，漂浮时朝着移动的方向。
        paintSkinShape(canvas, figure, center, side * 2, paint, angle: effect.style == 'rise' || effect.style == 'fall' ? math.sin(item.angle) * 0.6 : item.angle);
      } else if (effect.shape == 'square') {
        canvas.drawRect(Rect.fromCircle(center: center, radius: side), paint);
      } else {
        canvas.drawCircle(center, side, paint);
      }
    }
  }
}

class _Particle {
  _Particle(this.x, this.y, this.angle, this.depth);
  double x, y, angle;
  final double depth;
}

/// 选项卡在横排里的位置。[scrolls] 表示整行放不下，需要左右滚动。
typedef SkinTabSpot = ({bool first, bool last, bool scrolls});

/// 横排的选项卡。选中的一项最后绘制，它的底板可以盖住相邻两项的边缘。
class SkinTabRow extends Row {
  const SkinTabRow({super.key, super.mainAxisSize, required this.selected, super.children});

  final int selected;

  @override
  RenderFlex createRenderObject(BuildContext context) => _RenderTabRow(selected)
    ..mainAxisSize = mainAxisSize
    ..textDirection = getEffectiveTextDirection(context);

  @override
  void updateRenderObject(BuildContext context, covariant RenderFlex renderObject) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _RenderTabRow).selected = selected;
  }
}

class _RenderTabRow extends RenderFlex {
  _RenderTabRow(this._selected);

  int _selected;
  set selected(int value) {
    if (_selected == value) return;
    _selected = value;
    markNeedsPaint();
  }

  @override
  void defaultPaint(PaintingContext context, Offset offset) {
    final children = getChildrenAsList();
    void paint(RenderBox child) => context.paintChild(child, offset + (child.parentData! as FlexParentData).offset);
    for (final (index, child) in children.indexed) {
      if (index != _selected) paint(child);
    }
    if (_selected >= 0 && _selected < children.length) paint(children[_selected]);
  }
}

/// 按皮肤绘制的方框，并播放零件的动效。没有动效时与 [AnimatedContainer] 相同，
/// [duration] 为零则与 [Container] 相同。
class SkinContainer extends StatelessWidget {
  const SkinContainer(
    this.part, {
    super.key,
    required this.decoration,
    this.states = const {},
    this.own = const {},
    this.duration = Duration.zero,
    this.curve = Curves.linear,
    this.width,
    this.height,
    this.margin,
    this.padding,
    this.alignment,
    this.iconOnly = false,
    this.spot,
    this.words,
    this.child,
  });

  final String part;
  final BoxDecoration decoration;
  final Set<SkinState> states;
  final Set<String> own;
  final Duration duration;
  final Curve curve;
  final double? width, height;
  final EdgeInsetsGeometry? margin, padding;
  final AlignmentGeometry? alignment;
  final bool iconOnly;

  /// 横排的选项卡在整行里的位置。
  final SkinTabSpot? spot;

  /// 主按钮底纹里流动的英文；没有时显示箭头。
  final SkinWords? words;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final motion = tokens.skin?.motion(part);
    final look = tokens.skinned(part, decoration, states: states, own: own);
    if (look is SkinDecoration && (look.box.motion?.kind == 'pop' || look.box.motion?.kind == 'drive')) {
      // 将动画限制在底板上，文字、输入焦点和命中区域都不动。
      final enabled = !states.contains(SkinState.disabled);
      final play = enabled && skinPlays(context);
      final press = states.contains(SkinState.pressed);
      final hover = states.contains(SkinState.hover);
      final selected = states.contains(SkinState.selected);
      final input = part == 'input';
      // 横排的选项卡画成盖住轨道的斜底板。竖排的选项与导航项是圆角方块，只变色，不倾斜也不缩放。
      final spot = look.box.values['fill'] is Color && look.box.motion!.plate != false ? this.spot : null;
      final flat = spot == null && (part == 'tabs.item' || part == 'nav.item');
      final bleed = spot != null ? _PopPainter.plateBleed : 0.0;
      final lit = enabled && !own.contains('fill') &&
          (input ? states.contains(SkinState.focus) : part.startsWith('button.') ? hover : selected);
      final tint = play && !press && lit;
      // 不播放时停在 color。按下时另有底色的，仍显示按下的底色。
      final face = lit && !play && !(press && tokens.skin!.styles(part, SkinState.pressed)) ? look.rested(rim: input) : look;
      final drive = enabled && !iconOnly && !hover && !press && look.box.motion!.kind == 'drive';
      final target = !play || input || flat ? 0.0 : press ? -1.0 : hover ? 1.0 : 0.0;
      return Container(
        width: width, height: height, margin: margin,
        child: Stack(fit: StackFit.passthrough, clipBehavior: Clip.none, children: [
          Positioned.fill(left: -bleed, right: -bleed, top: -bleed, bottom: -bleed, child: IgnorePointer(child: RepaintBoundary(
            child: TweenAnimationBuilder<double>(
              duration: !play ? Duration.zero : Duration(milliseconds: press ? 65 : 180),
              curve: Curves.easeOutBack,
              tween: Tween<double>(begin: target, end: target),
              builder: (_, amount, _) => CustomPaint(painter: _PopPainter(
                face, spot != null && !selected ? 0 : amount, grow: look.box.motion!.growOf(part), spot: spot, words: words, under: !selected, rim: input, tint: tint,
                drive: drive, moving: play && (drive || tint),
              )),
            ),
          ))),
          Container(color: Colors.transparent, padding: (padding ?? EdgeInsets.zero).add(look.padding), alignment: alignment, child: child),
        ]),
      );
    }
    if (look is SkinDecoration && look.box.motion?.kind == 'halo') {
      final press = states.contains(SkinState.pressed);
      return Container(
        width: width, height: height, margin: margin,
        child: Stack(fit: StackFit.passthrough, clipBehavior: Clip.none, children: [
          Positioned.fill(child: IgnorePointer(child: TweenAnimationBuilder<double>(
            duration: Duration(milliseconds: press ? 80 : 160),
            tween: Tween<double>(begin: 0, end: press ? 1 : 0),
            builder: (_, amount, _) => CustomPaint(painter: _HaloPainter(look, amount, tokens.ring, press && skinPlays(context) ? SkinClock.instance : null)),
          ))),
          Container(padding: padding, alignment: alignment, decoration: look, child: child),
        ]),
      );
    }
    final overlay = motion != null && look is SkinDecoration && motion.kind == 'pulse' && skinPlays(context);
    final hovering = motion != null && !MediaQuery.disableAnimationsOf(context);
    final box = AnimatedContainer(
      duration: hovering && (motion.kind == 'wipe' || motion.kind == 'glow') ? Duration(milliseconds: (motion.seconds * 1000).round()) : duration,
      curve: hovering && motion.kind == 'wipe' ? const Cubic(0.2, 0.7, 0.2, 1) : curve,
      width: width,
      height: height,
      margin: overlay ? null : margin,
      padding: padding,
      alignment: alignment,
      decoration: look,
      child: child,
    );
    if (!overlay) return box;
    final playing = SkinMotionLayer(look: look, motion: motion, child: box);
    return margin == null ? playing : Padding(padding: margin!, child: playing);
  }
}

/// 选中、悬停和输入框使用同一时钟，后打开的菜单也能跟上当前颜色。
class _PopPainter extends CustomPainter {
  // 只给底板留出斜边和缩放的绘制范围，命中框仍是原来的大小。
  static const plateBleed = 16.0;

  /// 底板在轨道内边距之外再盖住 1 像素，外框不会从边缘露出来。
  static const tabOutset = 4.0;
  static const slope = .325;

  _PopPainter(this.look, this.amount, {required this.grow, required this.spot, required this.words, required this.under, required this.rim, required this.tint, required this.drive, required this.moving})
      : super(repaint: moving ? SkinClock.instance : null);

  final SkinDecoration look;
  final double amount;

  /// 放大的百分比。
  final double grow;
  final SkinTabSpot? spot;
  final SkinWords? words;
  final bool under, rim, tint, drive, moving;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final now = moving ? SkinClock.instance.seconds : 0.0;
    final box = look.box, fill = box.values['fill'];
    final motion = box.motion!, color = motion.color, phase = motion.phase(now);
    final face = tint && !rim && fill is Color
        ? SkinDecoration(SkinBox({...box.values, 'fill': Color.lerp(fill, color, phase)}), look.base, look.images)
        : look;
    final center = size.center(Offset.zero);
    if (spot case final spot?) {
      _paintTab(canvas, center, size, spot, face.box.values['fill']! as Color, tint ? 1 - phase : 0);
      return;
    }
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(1 + amount * grow * .003, 1 + amount * grow / 100);
    canvas.translate(-center.dx, -center.dy);
    final rect = Offset.zero & size;
    face.paint(canvas, rect);
    if (rim && tint && box.border != null) {
      canvas.drawPath(face.getClipPath(rect.inflate(2), TextDirection.ltr), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Color.lerp(box.border!.color, color, phase)!);
    }
    if (drive && size.width > size.height * 1.2 && size.height > 6) {
      final area = rect.deflate(3);
      canvas.clipPath(face.getClipPath(area, TextDirection.ltr));
      if (words case (:final period, :final path)) {
        final paint = Paint()..color = const Color(0x2BFFFFFF);
        for (var x = area.left + now * (motion.speed ?? skinWordsSpeed) % period - period; x < area.right; x += period) {
          canvas.drawPath(path.shift(Offset(x, center.dy - skinWordsSize / 2)), paint);
        }
        canvas.restore();
        return;
      }
      final paint = Paint()..shader = const LinearGradient(
        colors: [Color(0x29FFFFFF), Color(0x0AFFFFFF), Color(0x0AFFFFFF), Color(0x29FFFFFF)],
        stops: [0, .4, .6, 1],
      ).createShader(area);
      final path = Path();
      for (var x = area.left + now * (motion.speed ?? skinArrowSpeed) % 32 - 32; x < area.right; x += 32) {
        path
          ..moveTo(x, area.top)..lineTo(x + 13, area.top)..lineTo(x + 24, center.dy)
          ..lineTo(x + 13, area.bottom)..lineTo(x, area.bottom)..lineTo(x + 11, center.dy)..close();
      }
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  /// 靠边的一侧与轨道的圆角重合，另一侧为斜边。缩到最小时仍盖住整条轨道。
  void _paintTab(Canvas canvas, Offset center, Size item, SkinTabSpot spot, Color color, double pulse) {
    final width = item.width - 2 * plateBleed, height = item.height - 2 * plateBleed + 2 * tabOutset;
    final lean = slope * height / 2, end = spot.scrolls ? 7.0 : height / 2;
    // 悬停的底板伸到选中的底板下面，两块之间不留缝。
    final reach = lean + (under ? 4 : 0);
    final area = Rect.fromLTRB(center.dx - width / 2 - (spot.first ? tabOutset : reach), center.dy - height / 2,
        center.dx + width / 2 + (spot.last ? tabOutset : reach), center.dy + height / 2);
    final hover = grow * .0018 * math.max(0, amount), middle = area.center;
    canvas.save();
    canvas.translate(middle.dx, middle.dy);
    // 较宽的条目横向最多伸出 4 像素。
    canvas.scale(1 + math.min(grow * .006, 8 / area.width) * pulse + hover, 1 + grow / 100 * pulse + hover);
    canvas.translate(-middle.dx, -middle.dy);
    canvas.drawPath(tabPath(area, start: spot.first ? end : null, end: spot.last ? end : null), Paint()..color = color);
    canvas.restore();
  }

  /// [start] 与 [end] 为左右两侧的圆角，为 null 的一侧是斜边，圆角随斜边倾斜。与 WebUI 的 plateShape 相同。
  static Path tabPath(Rect area, {double? start, double? end}) {
    final half = area.height / 2, points = <Offset>[];
    for (final (side, radius) in [(1, end), (-1, start)]) {
      final r = math.min(radius ?? 7, half), steps = (r / 1.4).ceil();
      for (final part in [-1, 1]) {
        for (var i = 0; i <= steps; i++) {
          // 右侧由上往下，左侧由下往上，合起来绕一圈。
          final angle = (part < 0 ? i / steps - 1 : i / steps) * math.pi / 2;
          final dy = part * (half - r) + r * math.sin(angle);
          final inward = r - r * math.cos(angle) + (radius == null ? slope * (half + dy) : 0);
          points.add(Offset(side > 0 ? area.right - inward : area.left + inward, area.center.dy + side * dy));
        }
      }
    }
    return Path()..addPolygon(points, true);
  }

  @override
  bool shouldRepaint(_PopPainter old) => old.look != look || old.amount != amount || old.grow != grow || old.spot != spot || old.words != words || old.under != under ||
      old.rim != rim || old.tint != tint || old.drive != drive || old.moving != moving;
}

/// 按住时亮起的外圈，颜色与其他选中的元件同步。
class _HaloPainter extends CustomPainter {
  _HaloPainter(this.look, this.amount, this.ring, this.clock) : super(repaint: clock);

  final SkinDecoration look;
  final double amount;
  final Color ring;

  /// 停止特效后为 null，外圈只使用一种颜色。
  final SkinClock? clock;

  @override
  void paint(Canvas canvas, Size size) {
    if (amount == 0) return;
    final motion = look.box.motion!, color = clock == null ? motion.color : Color.lerp(ring, motion.color, motion.phase(clock!.seconds))!;
    canvas.drawPath(look.getClipPath((Offset.zero & size).inflate(3.5), TextDirection.ltr), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = color.withValues(alpha: color.a * amount));
  }

  @override
  bool shouldRepaint(_HaloPainter old) => old.look != look || old.amount != amount || old.ring != ring || old.clock != clock;
}

/// 在 [child] 后面播放 pulse。画在独立的图层上，不使元件反复重绘。
class SkinMotionLayer extends StatefulWidget {
  const SkinMotionLayer({super.key, required this.look, required this.motion, required this.child});

  final SkinDecoration look;
  final SkinMotion motion;
  final Widget child;

  @override
  State<SkinMotionLayer> createState() => _SkinMotionLayerState();
}

class _SkinMotionLayerState extends State<SkinMotionLayer> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this)
    ..repeat(reverse: true, period: _period);

  Duration get _period => Duration(milliseconds: (widget.motion.seconds * 1000).round());

  @override
  void didUpdateWidget(SkinMotionLayer old) {
    super.didUpdateWidget(old);
    if (old.motion.seconds != widget.motion.seconds) _controller.repeat(reverse: true, period: _period);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layer = Positioned.fill(
      child: IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: _MotionPainter(widget.look, widget.motion, _controller)))),
    );
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [layer, widget.child],
    );
  }
}

class _MotionPainter extends CustomPainter {
  _MotionPainter(this.look, this.motion, this.progress) : super(repaint: progress);

  final SkinDecoration look;
  final SkinMotion motion;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    look.paintGlow(canvas, Offset.zero & size, motion.color, 0.15 + 0.85 * Curves.easeInOut.transform(progress.value));
  }

  @override
  bool shouldRepaint(_MotionPainter old) => old.look != look || !identical(old.motion, motion);
}
