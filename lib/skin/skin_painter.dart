import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show BoxParentData, RenderBox, RenderDecoratedBox, RenderObject;
import 'package:material_ui/material_ui.dart';

import 'skin.dart';
import 'skin_glyphs.dart';
import 'skin_plate.dart';
import 'skin_spec.dart';

/// 皮肤里引用的图片，键为 `images/...`。
typedef SkinImages = Map<String, ui.Image>;

/// 按皮肤绘制一个元件。[base] 是元件原有外观，皮肤没有更改的内容沿用它。
class SkinDecoration extends Decoration {
  const SkinDecoration(this.box, this.base, this.images, {this.pageName = '', this.hover, this.safeBottom = 0, this.frame});

  final SkinBox box;
  final BoxDecoration base;
  final SkinImages images;

  /// 当前页面的英文名称，只有页首与登录页使用。
  final String pageName;

  /// 悬停动效目前的进度；没有动效时为 null。
  final SkinHover? hover;

  /// 底部留给系统手势与浮动菜单栏的高度，靠下的文字移到它的上方。
  final double safeBottom;

  /// 页面底的底纹与装饰以这个范围为准，见 [skinFrame]；为 null 时以元件本身为准。
  final ValueGetter<Rect>? frame;

  // 外框不影响元件尺寸：内边距始终与原有外观一致。
  @override
  EdgeInsetsGeometry get padding => base.padding;

  @override
  bool get isComplex => true;

  Color? get _color => switch (box.values['fill']) {
        Color color => color,
        SkinGradient() => null,
        _ => box.has('fill') ? null : base.color,
      };

  SkinBorder? get _border {
    if (box.has('border')) return box.border;
    final side = base.border?.top;
    return side == null || side.style == BorderStyle.none || !base.border!.isUniform ? null : SkinBorder(side.color, side.width);
  }

  _Outline _outline(Rect rect, [TextDirection? direction]) {
    final shape = box.shape;
    if (shape == null) {
      if (base.shape == BoxShape.circle) return _Outline.round(rect, List.filled(4, rect.shortestSide / 2));
      final radius = base.borderRadius?.resolve(direction) ?? BorderRadius.zero;
      return _Outline.round(rect, [radius.topLeft.x, radius.topRight.x, radius.bottomRight.x, radius.bottomLeft.x]);
    }
    return switch (shape.style) {
      'pill' => _Outline.round(rect, List.filled(4, rect.shortestSide / 2)),
      'cut' => _Outline.cut(rect, shape.corners),
      'custom' => _Outline.plate(rect, shape.plate!),
      _ => _Outline.round(rect, shape.corners),
    };
  }

  @override
  Path getClipPath(Rect rect, TextDirection textDirection) => _outline(rect, textDirection).path;

  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) => (Offset.zero & size).contains(position);

  @override
  Decoration? lerpFrom(Decoration? a, double t) => a is SkinDecoration ? _mix(a, this, t) : this;

  @override
  Decoration? lerpTo(Decoration? b, double t) => b is SkinDecoration ? _mix(this, b, t) : b ?? this;

  /// 状态切换时，纯色底与外框渐变，其余内容直接换成新的样子。
  static SkinDecoration _mix(SkinDecoration a, SkinDecoration b, double t) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    final values = {...b.box.values};
    if (b.box.values['fill'] is! SkinGradient) {
      values['fill'] = Color.lerp(a._color ?? b._color?.withAlpha(0), b._color ?? a._color?.withAlpha(0), t);
    }
    final from = a._border, to = b._border;
    if (from != null && to != null) values['border'] = SkinBorder(Color.lerp(from.color, to.color, t)!, to.width);
    return SkinDecoration(SkinBox(values), b.base, b.images, pageName: b.pageName, hover: SkinHover.lerp(a.hover, b.hover, t), safeBottom: b.safeBottom, frame: b.frame);
  }

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _SkinPainter(this);

  /// 外框改画在内容之上，放在卡片里、铺满整行的底色不会盖住它。没有外框或使用图片外框时为 null。
  ({SkinDecoration under, SkinDecoration over})? get split {
    if (box.border == null || box.image != null) return null;
    final (under, over) = _split[box] ??= (
      SkinBox({...box.values, 'border': null}),
      SkinBox({'fill': null, 'shadow': null, 'border': box.border, 'shape': ?box.shape}),
    );
    return (
      under: SkinDecoration(under, base, images, pageName: pageName, hover: hover, safeBottom: safeBottom, frame: frame),
      over: SkinDecoration(over, BoxDecoration(borderRadius: base.borderRadius), images),
    );
  }

  static final _split = Expando<(SkinBox, SkinBox)>();

  /// 不播放动效时的样子：单色的底色停在动效的 color，[rim] 为输入框，改为外框的颜色。
  SkinDecoration rested({bool rim = false}) {
    final color = box.motion!.color, border = _border;
    if (rim ? border == null : box.values['fill'] is! Color) return this;
    final still = _rested[box] ??= SkinBox({...box.values, if (rim) 'border': SkinBorder(color, border!.width) else 'fill': color});
    return SkinDecoration(still, base, images, pageName: pageName, hover: hover, safeBottom: safeBottom, frame: frame);
  }

  static final _rested = Expando<SkinBox>();

  /// 只画上层的外框与标记，用于底色由 Material 自己绘制的元件。
  void paintForeground(Canvas canvas, Rect rect, [TextDirection? direction]) {
    final shape = _outline(rect, direction);
    _marks(canvas, rect, shape, rect.bottom);
    _edge(canvas, rect, shape);
  }

  /// 元件外侧的光。切角与自带图形的零件不绘制，与 WebUI 一致。
  void paintGlow(Canvas canvas, Rect rect, Color color, double amount, [TextDirection? direction]) {
    if (amount <= 0 || (box.shape?.clipped ?? false)) return;
    final shape = _outline(rect, direction);
    canvas.save();
    canvas.clipPath(Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect.inflate(48))
      ..addPath(shape.path, Offset.zero));
    canvas.drawPath(shape.inset(-1), BoxShadow(color: color.withValues(alpha: color.a * amount), blurRadius: 16).toPaint());
    canvas.restore();
  }

  void paint(Canvas canvas, Rect rect, [TextDirection? direction]) {
    if (rect.isEmpty) return;
    final shape = _outline(rect, direction), field = frame?.call().shift(rect.topLeft) ?? rect;
    if (hover case final hover? when hover.fill == null) paintGlow(canvas, rect, hover.color!, hover.amount, direction);
    // 切角与自带图形的零件不绘制阴影，与 WebUI 一致。
    if (!(box.shape?.clipped ?? false)) {
      if (box.has('shadow')) {
        if (box.shadow case final shadow?) {
          _shadow(canvas, shape, BoxShadow(color: shadow.color, offset: Offset(shadow.x, shadow.y), blurRadius: shadow.blur));
        }
      } else {
        for (final shadow in base.boxShadow ?? const <BoxShadow>[]) {
          _shadow(canvas, shape, shadow);
        }
      }
    }
    if (_color case final color? when color.a > 0) canvas.drawPath(shape.path, Paint()..color = color);
    if (box.values['fill'] case final SkinGradient fill) {
      canvas.drawPath(shape.path, Paint()..shader = _gradient(field, fill));
    } else if (!box.has('fill') && base.gradient != null) {
      canvas.drawPath(shape.path, Paint()..shader = base.gradient!.createShader(rect, textDirection: direction));
    }
    if (hover case SkinHover(:final fill?, :final amount) when amount > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(rect.left, rect.top, rect.width * amount, rect.height));
      canvas.drawPath(shape.path, fill is SkinGradient ? (Paint()..shader = _gradient(rect, fill)) : (Paint()..color = fill as Color));
      canvas.restore();
    }
    if (box.texture case final texture?) {
      canvas.save();
      canvas.clipPath(shape.path);
      _texture(canvas, field, texture);
      canvas.restore();
    }
    _marks(canvas, field, shape, rect.bottom - safeBottom);
    _edge(canvas, rect, shape);
  }

  void _shadow(Canvas canvas, _Outline shape, BoxShadow shadow) =>
      canvas.drawPath(shape.path.shift(shadow.offset), shadow.toPaint());

  void _edge(Canvas canvas, Rect rect, _Outline shape) {
    if (box.image case final image?) {
      if (images[image.src] case final picture?) _nineSlice(canvas, rect, picture, image);
      return;
    }
    if (_border case final border? when border.color.a > 0) {
      shape.stroke(canvas, border.width, Paint()..color = border.color);
    }
  }

  /// [bottom] 是靠下的文字对齐的位置。
  void _marks(Canvas canvas, Rect rect, _Outline shape, double bottom) {
    if (box.marks.isEmpty) return;
    canvas.save();
    canvas.clipPath(shape.path);
    // 靠前的标记画在上层。
    for (final mark in box.marks.reversed) {
      final paint = Paint()..color = mark.color;
      if (mark.kind == 'text') {
        _text(canvas, Rect.fromLTRB(rect.left, rect.top, rect.right, bottom), mark);
        continue;
      }
      if (mark.kind == 'index') {
        _index(canvas, rect, mark);
        continue;
      }
      if (mark.kind == 'shape') {
        _shape(canvas, rect, mark);
        continue;
      }
      if (mark.kind == 'dots') {
        _dots(canvas, rect, mark);
        continue;
      }
      if (mark.kind == 'bracket') {
        final right = mark.side.endsWith('r'), bottom = mark.side.startsWith('b'), half = mark.width / 2;
        final corner = Offset(right ? rect.right - mark.inset - half : rect.left + mark.inset + half,
            bottom ? rect.bottom - mark.inset - half : rect.top + mark.inset + half);
        final arm = mark.size - half;
        canvas.drawPath(
          Path()
            ..moveTo(corner.dx, corner.dy + (bottom ? -arm : arm))
            ..lineTo(corner.dx, corner.dy)
            ..lineTo(corner.dx + (right ? -arm : arm), corner.dy),
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = mark.width,
        );
        continue;
      }
      if (mark.kind == 'corner') {
        final (corner, x, y) = switch (mark.side) {
          'tl' => (rect.topLeft, 1, 1),
          'tr' => (rect.topRight, -1, 1),
          'br' => (rect.bottomRight, -1, -1),
          _ => (rect.bottomLeft, 1, -1),
        };
        canvas.drawPath(
          Path()..addPolygon([corner, corner.translate(x * mark.size, 0), corner.translate(0, y * mark.size)], true),
          paint,
        );
        continue;
      }
      final vertical = mark.side == 'left' || mark.side == 'right';
      final size = vertical
          ? Size(mark.size, rect.height * mark.length / 100)
          : Size(rect.width * mark.length / 100, mark.size);
      final along = switch (mark.align) { 'start' => -1.0, 'end' => 1.0, _ => 0.0 };
      final across = mark.side == 'left' || mark.side == 'top' ? -1.0 : 1.0;
      final bar = (vertical ? Alignment(across, along) : Alignment(along, across)).inscribe(size, rect);
      if (mark.pattern == 'solid') {
        canvas.drawRect(bar, paint);
        continue;
      }
      canvas.save();
      canvas.clipRect(bar);
      if (mark.pattern == 'stripes') {
        _diagonals(canvas, bar, 4, 8, mark.color);
      } else {
        // 两行方格，靠边缘的一行在先；另一行错开一格。
        final cell = mark.size / 2, length = vertical ? bar.height : bar.width;
        final near = mark.side == 'left' || mark.side == 'top';
        final squares = <Offset>[];
        for (var row = 0; row < 2; row++) {
          final depth = (near ? row + 0.5 : 1.5 - row) * cell;
          for (var at = row * cell; at < length; at += cell * 2) {
            squares.add(bar.topLeft + (vertical ? Offset(depth, at + cell / 2) : Offset(at + cell / 2, depth)));
          }
        }
        _squares(canvas, squares, cell, mark.color);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  void _text(Canvas canvas, Rect rect, SkinMark mark) {
    final named = mark.text == skinPageName;
    final text = named ? pageName : mark.text;
    if (text.isEmpty) return;
    var (size, path) = _letters(mark, text, mark.size);
    final limit = rect.width * (mark.separateName ? skinIndexSpan : skinPageNameSpan);
    if (named && size.width > limit) (size, path) = _letters(mark, text, mark.size * limit / size.width);
    final area = mark.rotate == 0 ? size : size.flipped, stroke = skinStroke(mark.face, size.height, mark.outline);
    canvas.save();
    canvas.translate(
      mark.side.endsWith('r') ? rect.right - mark.x - area.width : rect.left + mark.x,
      mark.side.startsWith('b') ? rect.bottom - mark.y - area.height : rect.top + mark.y,
    );
    if (mark.rotate == 90) {
      canvas.translate(area.width, 0);
      canvas.rotate(math.pi / 2);
    } else if (mark.rotate == -90) {
      canvas.translate(0, area.height);
      canvas.rotate(-math.pi / 2);
    }
    canvas.drawPath(path, Paint()
      ..color = mark.color
      ..style = stroke > 0 ? PaintingStyle.stroke : PaintingStyle.fill
      ..strokeWidth = stroke);
    canvas.restore();
  }

  /// 自带的图形。角落与边上的以所在的边为准，居中的方向为偏移。与 WebUI 的 `shapeLayer` 相同。
  static void _shape(Canvas canvas, Rect rect, SkinMark mark) {
    final (wide, high) = skinExtent(mark.figure!, mark.size, mark.rotate);
    final at = mark.side;
    final center = Offset(
      switch (at) { 'tl' || 'left' || 'bl' => rect.left + mark.x + wide / 2, 'tr' || 'right' || 'br' => rect.right - mark.x - wide / 2, _ => rect.center.dx + mark.x },
      switch (at) { 'tl' || 'top' || 'tr' => rect.top + mark.y + high / 2, 'bl' || 'bottom' || 'br' => rect.bottom - mark.y - high / 2, _ => rect.center.dy + mark.y },
    );
    paintSkinShape(canvas, mark.figure!, center, mark.size, Paint()..color = mark.color, angle: mark.rotate * math.pi / 180, outline: mark.outline);
  }

  /// 页码组合各部分的位置，与 WebUI 的 `indexLayer` 相同。
  static List<(Offset, Size, Path, Color)> _indexParts(SkinMark mark, String name) {
    String two(int value) => '$value'.padLeft(2, '0');
    final size = mark.size, ink = mark.ink!, face = mark.face == '' ? 'bold' : mark.face, at = name == skinLoginName ? '00' : two(skinPages.indexOf(name) + 1);
    final (number, digits) = skinLetters(at, size, face: face, spacing: -0.03);
    final (title, letters) = skinLetters(name, size * 0.25, face: face, spacing: 0.1);
    final (counter, count) = skinLetters('// $at / ${two(skinPages.length)}', size * 0.18, face: 'line');
    final (label, words) = skinLetters(mark.label, size * 0.095, face: face, spacing: 0.4);
    // 编号字形右侧有空隙，靠右对齐时不计算在内。
    final countWidth = counter.width - size * 0.18 * 0.14;
    final right = math.max(size * 0.28 + title.width, number.width + size * 0.1 + math.max(countWidth, label.width));
    return [
      (Offset.zero, number, digits, mark.color),
      (Offset(size * 0.28, size * 0.695), title, letters, ink),
      (Offset(right - countWidth, size * 0.22), Size(countWidth, counter.height), count, ink),
      (Offset(right - label.width, size * 0.5), label, words, ink),
    ];
  }

  /// 页码组合的宽度。
  static double indexWidth(SkinMark mark, String name) => mark.separateName ? _letters(mark, name, mark.size).$1.width : [
        for (final (offset, size, _, _) in _indexParts(mark, name)) offset.dx + size.width,
      ].reduce(math.max);

  /// 页首里页面名称或页码组合画出来的高度；没有使用时为 0。[width] 较窄时按比例缩小，与 WebUI 的 `pageNameStyle` 相同。
  static double pageNameHeight(SkinBox box, String name, double width) => [
        0.0,
        for (final mark in box.marks)
          if (mark.kind == 'index')
            mark.size * skinIndexHeight * math.min(1, width * skinIndexSpan / indexWidth(mark, name))
          else if (mark.text == skinPageName)
            mark.size * math.min(1, width * (mark.separateName ? skinIndexSpan : skinPageNameSpan) / _letters(mark, name, mark.size).$1.width),
      ].reduce(math.max);

  static (Size, Path) _letters(SkinMark mark, String text, double size) =>
      skinLetters(text, size, face: mark.face, stretch: mark.stretch, spacing: mark.spacing, italic: mark.italic);

  void _index(Canvas canvas, Rect rect, SkinMark mark) {
    final login = pageName == skinLoginName;
    // 窄而矮的窗口放不下页码组合，避免压住登录卡片下方的内容。
    if (pageName.isEmpty || login && rect.width < 960 && rect.height < 760) return;
    final width = indexWidth(mark, pageName);
    final scale = math.min(1.0, rect.width * (login ? skinPageNameSpan : skinIndexSpan) / width);
    canvas.save();
    canvas.translate(
      mark.side.endsWith('r') ? rect.right - mark.x - width * scale : rect.left + mark.x,
      mark.side.startsWith('b') ? rect.bottom - mark.y - mark.size * skinIndexHeight * scale : rect.top + mark.y,
    );
    canvas.scale(scale);
    for (final (i, (offset, _, path, color)) in _indexParts(mark, pageName).indexed) {
      canvas.save();
      // 数字在约三分之二高处平切，名称紧接在切口下方。
      if (i == 0) canvas.clipRect(Rect.fromLTRB(-mark.size, -mark.size, width, mark.size * 0.68));
      final paint = Paint()..color = color;
      if (i == 2) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = mark.size * 0.18 * 0.13;
      }
      canvas.drawPath(path.shift(offset), paint);
      canvas.restore();
    }
    canvas.restore();
  }

  /// 从所在角向内逐渐变淡的点阵。
  static void _dots(Canvas canvas, Rect rect, SkinMark mark) {
    final right = mark.side.endsWith('r'), bottom = mark.side.startsWith('b'), reach = mark.size * mark.rows;
    final corner = Offset(right ? rect.right : rect.left, bottom ? rect.bottom : rect.top);
    final points = <double>[];
    for (var y = mark.size / 2; y < math.min(reach, rect.height + mark.size); y += mark.size) {
      for (var x = mark.size / 2; x < math.min(reach, rect.width + mark.size) && x * x + y * y < reach * reach; x += mark.size) {
        points
          ..add(corner.dx + (right ? -x : x))
          ..add(corner.dy + (bottom ? -y : y));
      }
    }
    canvas.drawRawPoints(ui.PointMode.points, Float32List.fromList(points), Paint()
      ..shader = ui.Gradient.radial(corner, reach, [mark.color, mark.color.withAlpha(0)])
      ..strokeWidth = mark.size * 2 / 7
      ..strokeCap = StrokeCap.round);
  }

  static void _squares(Canvas canvas, List<Offset> centers, double size, Color color) => canvas.drawPoints(
      ui.PointMode.points,
      centers,
      Paint()
        ..color = color
        ..strokeWidth = size
        ..strokeCap = StrokeCap.square);

  void _texture(Canvas canvas, Rect rect, SkinTexture texture) {
    if (texture.kind == 'image') {
      final image = images[texture.src];
      if (image == null) return;
      if (texture.fit == 'cover') {
        return paintImage(canvas: canvas, rect: rect, image: image, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
      }
      final matrix = Matrix4.identity()
        ..translateByDouble(rect.left, rect.top, 0, 1)
        ..scaleByDouble(1 / texture.scale, 1 / texture.scale, 1, 1);
      canvas.drawRect(rect, Paint()..shader = ImageShader(image, TileMode.repeated, TileMode.repeated, matrix.storage));
      return;
    }
    if (texture.kind == 'shape') {
      // 图形可能很小而数量很多，先画成一块图案再平铺。
      final ratio = ui.PlatformDispatcher.instance.implicitView?.devicePixelRatio ?? 1;
      var tile = _tiles[texture];
      if (tile == null || tile.$1 != ratio) _tiles[texture] = tile = (ratio, skinTile(texture, ratio)!);
      canvas.drawRect(rect, Paint()..shader = skinTileShader(texture, tile.$2, rect.topLeft));
      return;
    }
    paintTexture(canvas, rect, texture);
  }

  static final _tiles = Expando<(double, ui.Image)>();

  /// 可以无缝拼接的一块底纹；[ratio] 为屏幕的像素密度。不能拼接的底纹返回 null。
  static ui.Image? skinTile(SkinTexture texture, double ratio) {
    final (wide, high) = texture.period ?? (0.0, 0.0);
    if (wide == 0) return null;
    // 很大的图案缩小后再放大显示，不超过显卡允许的大小。
    final scale = math.min(ratio, 4096 / math.max(wide, high)), width = (wide * scale).ceil(), height = (high * scale).ceil(), recorder = ui.PictureRecorder();
    final area = Rect.fromLTWH(0, 0, wide, high), canvas = Canvas(recorder)..scale(width / wide, height / high)..clipRect(area);
    if (texture.figure case final figure?) {
      // 错开的一行跨过图案的左右两侧，各画一次。
      final row = texture.stagger ? high / 2 : high, paint = Paint()..color = texture.color!;
      for (final spot in [Offset(wide / 2, row / 2), if (texture.stagger) ...[Offset(0, row * 1.5), Offset(wide, row * 1.5)]]) {
        paintSkinShape(canvas, figure, spot, texture.size, paint, angle: texture.rotate * math.pi / 180);
      }
    } else {
      paintTexture(canvas, area, texture);
    }
    final picture = recorder.endRecording(), image = picture.toImageSync(width, height);
    picture.dispose();
    return image;
  }

  /// 从 [origin] 开始平铺的一块底纹。
  static ui.ImageShader skinTileShader(SkinTexture texture, ui.Image tile, Offset origin) {
    final (wide, high) = texture.period!;
    final matrix = Matrix4.identity()
      ..translateByDouble(origin.dx, origin.dy, 0, 1)
      ..scaleByDouble(wide / tile.width, high / tile.height, 1, 1);
    return ui.ImageShader(tile, TileMode.repeated, TileMode.repeated, matrix.storage, filterQuality: FilterQuality.low);
  }

  /// 图片以外的底纹。
  static void paintTexture(Canvas canvas, Rect rect, SkinTexture texture) {
    final size = texture.size, color = texture.color!;
    switch (texture.kind) {
      case 'stripes':
        return _diagonals(canvas, rect, 1, size, color);
      case 'hatch':
        // 与 stripes 方向相反，线与间隔各占一半。
        final step = size * math.sqrt2, tall = rect.height;
        canvas.save();
        canvas.clipRect(rect);
        canvas.drawPoints(
          ui.PointMode.lines,
          [for (var x = rect.left - tall; x < rect.right + step; x += step) ...[Offset(x, rect.top), Offset(x + tall, rect.bottom)]],
          Paint()
            ..color = color
            ..strokeWidth = size * 0.52,
        );
        canvas.restore();
        return;
      case 'contour':
        final scale = size / 1000;
        for (var y = rect.top; y < rect.bottom; y += size) {
          for (var x = rect.left; x < rect.right; x += size) {
            canvas.save();
            canvas.clipRect(Rect.fromLTWH(x, y, size, size));
            canvas.translate(x, y);
            canvas.scale(scale);
            canvas.drawPath(skinContour, Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1 / scale);
            canvas.restore();
          }
        }
        return;
      case 'checker':
        return _squares(canvas, [
          for (var (y, row) = (rect.top + size / 2, 0); y - size / 2 < rect.bottom; y += size, row++)
            for (var x = rect.left + size * (row.isEven ? 1.5 : 0.5); x - size / 2 < rect.right; x += size * 2) Offset(x, y),
        ], size, color);
      case 'halftone':
        final top = texture.side == 'top';
        for (var row = 0; row < skinHalftoneRows; row++) {
          final y = top ? rect.top + (row + 0.5) * size : rect.bottom - (row + 0.5) * size;
          canvas.drawPoints(
            ui.PointMode.points,
            [for (var x = rect.left + (row.isEven ? size / 2 : 0); x - size / 2 < rect.right; x += size) Offset(x, y)],
            Paint()
              ..color = color
              ..strokeWidth = size * (1 - (row + 0.5) / skinHalftoneRows)
              ..strokeCap = StrokeCap.round,
          );
        }
        return;
      case 'cross':
        final middle = (size / 2).floor() + 0.5, arm = math.max(2.5, (size / 10).round() + 0.5);
        canvas.drawPoints(
          ui.PointMode.lines,
          [
            for (var y = rect.top + middle; y - arm < rect.bottom; y += size)
              for (var x = rect.left + middle; x - arm < rect.right; x += size) ...[
                Offset(x - arm, y), Offset(x + arm, y), Offset(x, y - arm), Offset(x, y + arm),
              ],
          ],
          Paint()
            ..color = color
            ..strokeWidth = 1,
        );
        return;
    }
    final points = <double>[];
    final lines = texture.kind == 'grid' || texture.kind == 'lattice';
    if (lines) {
      for (var x = rect.left + 0.5; x < rect.right; x += size) {
        points.addAll([x, rect.top, x, rect.bottom]);
      }
      for (var y = rect.top + 0.5; y < rect.bottom; y += size) {
        points.addAll([rect.left, y, rect.right, y]);
      }
      if (texture.kind == 'lattice') {
        for (var y = rect.top; y < rect.bottom; y += size) {
          for (var x = rect.left; x < rect.right; x += size) {
            points.addAll([x, y, x + size, y + size, x + size, y, x, y + size]);
          }
        }
      }
    } else {
      for (var y = rect.top + size / 2; y < rect.bottom + 1; y += size) {
        for (var x = rect.left + size / 2; x < rect.right + 1; x += size) {
          points..add(x)..add(y);
        }
      }
    }
    canvas.drawRawPoints(
      lines ? ui.PointMode.lines : ui.PointMode.points,
      Float32List.fromList(points),
      Paint()
        ..color = color
        ..strokeWidth = lines ? 1 : 2.5
        ..strokeCap = lines ? StrokeCap.butt : StrokeCap.round,
    );
  }

  /// 自左上角起、向右上倾斜的平行线，[width] 为线宽，[period] 为间距。
  static void _diagonals(Canvas canvas, Rect rect, double width, double period, Color color) {
    final points = <double>[];
    final end = (rect.width + rect.height) / math.sqrt2;
    for (var offset = width / 2; offset - width / 2 < end; offset += period) {
      final reach = offset * math.sqrt2;
      points.addAll([rect.left + reach + width, rect.top - width, rect.left - width, rect.top + reach + width]);
    }
    canvas.drawRawPoints(ui.PointMode.lines, Float32List.fromList(points), Paint()
      ..color = color
      ..strokeWidth = width);
  }

  static ui.Gradient _gradient(Rect rect, SkinGradient fill) {
    final angle = fill.angle * math.pi / 180;
    final direction = Offset(math.sin(angle), -math.cos(angle));
    final reach = direction * ((rect.width * direction.dx).abs() + (rect.height * direction.dy).abs()) / 2;
    return ui.Gradient.linear(rect.center - reach, rect.center + reach, [fill.from, fill.to]);
  }

  static void _nineSlice(Canvas canvas, Rect rect, ui.Image picture, SkinImage image) {
    final [top, right, bottom, left] = image.slice;
    final center = Rect.fromLTRB(left, top, picture.width - right, picture.height - bottom);
    if (center.width < 1 || center.height < 1) return;
    canvas.save();
    canvas.translate(rect.left, rect.top);
    canvas.scale(1 / image.scale);
    canvas.drawImageNine(picture, center, Offset.zero & (rect.size * image.scale), Paint()..filterQuality = FilterQuality.medium);
    canvas.restore();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is SkinDecoration && identical(other.box, box) && other.base == base && other.pageName == pageName && identical(other.images, images) && other.hover == hover &&
          other.safeBottom == safeBottom && (other.frame == null) == (frame == null);

  @override
  int get hashCode => Object.hash(identityHashCode(box), base, pageName, hover, safeBottom);
}

/// 悬停动效。[fill] 不为 null 时由左侧展开这个底色（wipe），否则在外侧发出 [color] 的光（glow）。
class SkinHover {
  const SkinHover.wipe(Object this.fill, this.amount) : color = null;
  const SkinHover.glow(Color this.color, this.amount) : fill = null;
  const SkinHover._(this.fill, this.color, this.amount);

  final Object? fill;
  final Color? color;
  final double amount;

  static SkinHover? lerp(SkinHover? a, SkinHover? b, double t) =>
      a == null || b == null ? b : SkinHover._(b.fill, b.color, a.amount + (b.amount - a.amount) * t);

  @override
  bool operator ==(Object other) => other is SkinHover && other.fill == fill && other.color == color && other.amount == amount;

  @override
  int get hashCode => Object.hash(fill, color, amount);
}

/// 几层页面底叠放时（例如外框与其中的页面），底纹以最外面同宽的一层为准，接缝两侧对齐。
/// 返回那一层相对于 [box] 的范围；滑动切换时的位移不计算在内。
Rect skinFrame(RenderBox box) {
  var frame = Offset.zero & box.size, at = Offset.zero;
  for (RenderObject? node = box; node != null; node = node.parent) {
    if (node is RenderDecoratedBox && at.dx == 0 && node.size.width == box.size.width) {
      if (node.decoration case SkinDecoration(frame: _?)) frame = -at & node.size;
    }
    if (node.parentData case BoxParentData(:final offset)) at += offset;
  }
  return frame;
}

class _SkinPainter extends BoxPainter {
  _SkinPainter(this.decoration);
  final SkinDecoration decoration;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) =>
      decoration.paint(canvas, offset & configuration.size!, configuration.textDirection);
}

/// 元件外形：圆角、45 度切角，或自带图形的轮廓。
class _Outline {
  const _Outline.round(this.rect, this.corners) : cut = false, plate = null;
  const _Outline.cut(this.rect, this.corners) : cut = true, plate = null;
  const _Outline.plate(this.rect, SkinPlate this.plate) : cut = false, corners = const [];

  final Rect rect;
  final List<double> corners;
  final bool cut;
  final SkinPlate? plate;

  /// 沿外形的内侧描边。
  void stroke(Canvas canvas, double width, Paint paint) {
    paint.style = PaintingStyle.stroke;
    if (plate == null) {
      canvas.drawPath(inset(width / 2), paint..strokeWidth = width);
      return;
    }
    // 线条有一半在外形以外，由裁切去掉，因此画成两倍粗。
    canvas
      ..save()
      ..clipPath(path)
      ..drawPath(path, paint..strokeWidth = width * 2)
      ..restore();
  }

  Path get path => inset(0);

  Path inset(double by) {
    final area = rect.deflate(by);
    if (area.isEmpty) return Path();
    if (plate case final plate?) return skinPlatePath(plate, area.size).shift(area.topLeft);
    if (!cut) {
      final [tl, tr, br, bl] = [for (final corner in corners) Radius.circular(math.max(0, corner - by))];
      return Path()..addRRect(RRect.fromRectAndCorners(area, topLeft: tl, topRight: tr, bottomRight: br, bottomLeft: bl).scaleRadii());
    }
    // 直边内缩时，斜边与直边的交点要多移动 by × (√2 − 1)；相邻切角之和不超过边长。
    final limit = math.min(rect.width, rect.height);
    final scale = math.min(1.0, limit / math.max(1, 2 * corners.reduce(math.max)));
    final [tl, tr, br, bl] = [
      for (final corner in corners) corner == 0 ? 0.0 : math.max(0.0, corner * scale - by * (2 - math.sqrt2)),
    ];
    return Path()
      ..addPolygon([
        Offset(area.left + tl, area.top),
        Offset(area.right - tr, area.top),
        if (tr > 0) Offset(area.right, area.top + tr),
        Offset(area.right, area.bottom - br),
        if (br > 0) Offset(area.right - br, area.bottom),
        Offset(area.left + bl, area.bottom),
        if (bl > 0) Offset(area.left, area.bottom - bl),
        if (tl > 0) Offset(area.left, area.top + tl),
      ], true);
  }
}

/// 供弹窗、通知等使用 Material 外形的元件。底色由 Material 绘制，
/// [foreground] 为真时在上层画出外框与标记；为假时只画元件指定的 [side]，例如勾选框的外框。
class SkinShapeBorder extends OutlinedBorder {
  const SkinShapeBorder(this.decoration, {this.foreground = true, super.side});

  final SkinDecoration decoration;
  final bool foreground;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => decoration.getClipPath(rect, textDirection ?? TextDirection.ltr);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (foreground) return decoration.paintForeground(canvas, rect, textDirection);
    if (side.style == BorderStyle.none || side.width == 0) return;
    decoration._outline(rect, textDirection).stroke(canvas, side.width, side.toPaint());
  }

  @override
  OutlinedBorder copyWith({BorderSide? side}) => foreground ? this : SkinShapeBorder(decoration, foreground: false, side: side ?? this.side);

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) => other is SkinShapeBorder && other.decoration == decoration && other.foreground == foreground && other.side == side;

  @override
  int get hashCode => Object.hash(decoration, foreground, side);
}

/// 输入框。整个外观都由它绘制，因此输入框自身不再填充底色。
class SkinInputBorder extends InputBorder {
  const SkinInputBorder(this.decoration, {super.borderSide = const BorderSide()});

  final SkinDecoration decoration;

  @override
  bool get isOutline => true;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(borderSide.width);

  @override
  SkinInputBorder copyWith({BorderSide? borderSide}) => SkinInputBorder(decoration, borderSide: borderSide ?? this.borderSide);

  @override
  ShapeBorder scale(double t) => this;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => decoration.getClipPath(rect, textDirection ?? TextDirection.ltr);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {double? gapStart, double gapExtent = 0, double gapPercentage = 0, TextDirection? textDirection}) =>
      decoration.paint(canvas, rect, textDirection);

  @override
  bool operator ==(Object other) => other is SkinInputBorder && other.decoration == decoration && other.borderSide == borderSide;

  @override
  int get hashCode => Object.hash(decoration, borderSide);
}
