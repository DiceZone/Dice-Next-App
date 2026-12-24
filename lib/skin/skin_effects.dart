import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'skin_theme.dart';

/// 是否播放皮肤的动态效果。系统要求减少动态效果，或用户已停止特效时不播放。
bool skinPlays(BuildContext context) =>
    AppTokens.of(context).skin?.still == false && !MediaQuery.disableAnimationsOf(context) && TickerMode.valuesOf(context).enabled;

/// 动态背景共用的时钟。没有画面使用时停止，App 在后台时不计时。
class _Clock extends ChangeNotifier {
  _Clock(this.interval);

  /// 每秒约 30 次；网点变化缓慢，每秒 15 次即可。
  static final fast = _Clock(33), slow = _Clock(66);

  final int interval;
  Timer? _timer;
  double seconds = 0;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _timer ??= Timer.periodic(Duration(milliseconds: interval), (_) {
      if (!SchedulerBinding.instance.framesEnabled) return;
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

/// 带有皮肤底色与底纹的一块区域，例如页面底与登录页。皮肤含有动态背景时在 [child] 之后播放；
/// 停止特效后只留下网点，并保持不动。
class SkinSurface extends StatelessWidget {
  const SkinSurface({super.key, required this.decoration, this.child});

  final Decoration decoration;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    var look = decoration;
    Widget? backdrop;
    if (look is SkinDecoration && look.box.effects.isNotEmpty) {
      final box = look.box, playing = skinPlays(context);
      final moving = playing && box.effects.any((effect) => effect.kind == 'drift') && (box.texture?.period ?? 0) > 0;
      if (playing || box.effects.any((effect) => effect.kind == 'flow')) {
        final layers = _layers[box] ??= _Layers(box);
        backdrop = Stack(
          fit: StackFit.expand,
          children: [
            _Backdrop(box, playing),
            // 标记盖在图案之上。
            if (box.marks.isNotEmpty)
              IgnorePointer(child: RepaintBoundary(child: DecoratedBox(decoration: SkinDecoration(layers.marks, const BoxDecoration(), look.images, pageName: look.pageName)))),
          ],
        );
        // 移动的底纹由动态背景绘制。
        look = SkinDecoration(moving ? layers.plain : layers.unmarked, look.base, look.images, pageName: look.pageName);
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
  const _Backdrop(this.box, this.playing);
  final SkinBox box;
  final bool playing;

  @override
  State<_Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<_Backdrop> {
  final _field = _Field();
  ui.Image? _tile;
  (SkinTexture, double)? _tileOf;

  /// 把底纹画成一个可以无缝拼接的图块，移动时只平移图块。
  void _render(SkinTexture? texture, double ratio) {
    if (texture == null || texture.period == 0) return;
    if (_tileOf case (final from, final at) when identical(from, texture) && at == ratio) return;
    _tileOf = (texture, ratio);
    final side = (texture.period * ratio).ceil(), recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(side / texture.period)
      ..clipRect(Rect.fromLTWH(0, 0, texture.period, texture.period));
    SkinDecoration.paintTexture(canvas, Rect.fromLTWH(0, 0, texture.period, texture.period), texture);
    final picture = recorder.endRecording();
    _tile?.dispose();
    _tile = picture.toImageSync(side, side);
    picture.dispose();
  }

  @override
  void dispose() {
    _tile?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final box = widget.box;
    if (box.effects.any((effect) => effect.kind == 'drift')) _render(box.texture, MediaQuery.devicePixelRatioOf(context));
    return IgnorePointer(
      child: RepaintBoundary(
        child: ClipRect(
          child: CustomPaint(painter: _EffectPainter(box, _tile, widget.playing ? _field : null), willChange: widget.playing),
        ),
      ),
    );
  }
}

class _EffectPainter extends CustomPainter {
  _EffectPainter(SkinBox box, ui.Image? tile, _Field? field)
      : this._(box, tile, field, box.effects.every((effect) => effect.kind == 'flow') ? _Clock.slow : _Clock.fast);
  _EffectPainter._(this.box, this.tile, this.field, this.clock) : super(repaint: field == null ? null : clock);

  final SkinBox box;
  final ui.Image? tile;

  /// 停止特效后为 null，此时只绘制网点。
  final _Field? field;
  final _Clock clock;

  @override
  void paint(Canvas canvas, Size size) {
    final now = clock.seconds, field = this.field;
    for (final effect in box.effects) {
      if (effect.kind == 'flow') {
        _flow(canvas, size, effect, now);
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
    final tile = this.tile, period = box.texture?.period ?? 0;
    if (tile == null || period == 0) return;
    final to = effect.to, moved = now * effect.speed % period;
    final (x, y) = switch (to) {
      'left' => (-1, 0), 'right' => (1, 0), 'up' => (0, -1), 'down' => (0, 1),
      'tl' => (-1, -1), 'tr' => (1, -1), 'bl' => (-1, 1), _ => (1, 1),
    };
    final matrix = Matrix4.identity()
      ..translateByDouble(x * moved, y * moved, 0, 1)
      ..scaleByDouble(period / tile.width, period / tile.height, 1, 1);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..shader = ImageShader(tile, TileMode.repeated, TileMode.repeated, matrix.storage, filterQuality: FilterQuality.low),
    );
  }

  /// 网点固定在原位，大小随一片缓慢变化的起伏增减。算法与 WebUI 的 backdrop.ts 相同。
  static void _flow(Canvas canvas, Size size, SkinEffect effect, double now) {
    const step = math.pi * 2 / 560;
    final gap = effect.size, time = now / effect.seconds * math.pi * 2;
    // 半径相近的网点一次画完。
    final groups = <int, List<double>>{};
    for (var y = gap / 2; y < size.height; y += gap) {
      final v = y * step, bend = 1.1 * math.sin(v * 0.7 + time * 0.6);
      for (var x = gap / 2; x < size.width; x += gap) {
        final a = x * step + bend, b = v + 1.1 * math.sin(x * step * 0.6 - time * 0.5);
        final rise = (math.sin(a) + math.sin(b * 0.9 + 1.3) + math.sin((a + b) * 0.6 + time * 0.8)) / 3;
        final radius = math.min(1.0, (rise + 0.15) / 0.95) * gap * 0.3;
        if (radius < 0.45) continue;
        (groups[(radius * 8).round()] ??= [])
          ..add(x)
          ..add(y);
      }
    }
    final paint = Paint()
      ..color = effect.color!
      ..strokeCap = StrokeCap.round;
    for (final MapEntry(key: radius, value: points) in groups.entries) {
      canvas.drawRawPoints(ui.PointMode.points, Float32List.fromList(points), paint..strokeWidth = radius / 4);
    }
  }

  @override
  bool shouldRepaint(_EffectPainter old) => !identical(old.box, box) || !identical(old.tile, tile) || !identical(old.field, field);
}

/// 粒子。数值与 WebUI 的 backdrop.ts 相同。
class _Field {
  static const most = 200, mostLinked = 90, link = 130.0;

  final _random = math.Random();
  final _items = <_Particle>[];
  double? _last;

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
      if (effect.shape == 'square') {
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
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final motion = tokens.skin?.motion(part), look = tokens.skinned(part, decoration, states: states, own: own);
    final overlay = motion != null && look is SkinDecoration && (motion.kind == 'shine' || motion.kind == 'pulse') && skinPlays(context);
    final hovering = motion != null && !MediaQuery.disableAnimationsOf(context);
    final box = AnimatedContainer(
      duration: hovering && motion.kind == 'wipe' ? const Duration(milliseconds: 280) : hovering && motion.kind == 'glow' ? const Duration(milliseconds: 250) : duration,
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

/// 在 [child] 上播放 shine 或 pulse。画在独立的图层上，不使元件反复重绘。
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
    ..repeat(reverse: !_shines, period: Duration(milliseconds: _shines ? 2400 : 1800));

  bool get _shines => widget.motion.kind == 'shine';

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
      children: [if (!_shines) layer, widget.child, if (_shines) layer],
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
    final rect = Offset.zero & size;
    if (motion.kind == 'pulse') return look.paintGlow(canvas, rect, motion.color, 0.15 + 0.85 * Curves.easeInOut.transform(progress.value));
    final at = progress.value;
    if (at == 0 || at == 1 || rect.isEmpty) return;
    // 光带宽 2.5 倍，中央在 40% 到 60% 之间发亮，由左向右经过元件。
    final wide = size.width * 2.5, left = -(wide - size.width) * (1 - at);
    final band = Rect.fromLTWH(left, 0, wide, size.height), clear = motion.color.withAlpha(0);
    canvas
      ..clipPath(look.getClipPath(rect, TextDirection.ltr))
      ..drawRect(rect, Paint()
        ..shader = ui.Gradient.linear(band.centerLeft, band.centerRight, [clear, motion.color, clear], const [0.4, 0.5, 0.6], TileMode.clamp,
            Matrix4.skewX(-0.26).storage));
  }

  @override
  bool shouldRepaint(_MotionPainter old) => old.look != look || !identical(old.motion, motion);
}
