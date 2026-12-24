import 'dart:math' as math;
import 'dart:ui';

import 'package:vector_math/vector_math_64.dart' show Matrix4;

import 'skin_assets.dart';
import 'skin_shapes.dart';

/// 等高线图块，边长 1000，上下左右可以无缝拼接。
final Path skinContour = _path(skinContourData);

/// 斜排字带里的图形，高 1000。
final Map<String, (double, Path)> skinBandShapes = {
  for (final MapEntry(:key, :value) in skinBandShapeData.entries) key: (value.$1.toDouble(), _path(value.$2)),
};

/// 感叹号标记，绘制在 1000×900 的范围里。
final ({Path body, Path bar, Path dot}) skinAlert = (body: _path(skinAlertData.body), bar: _path(skinAlertData.bar), dot: _path(skinAlertData.dot));

/// 每套字形已经换算过的字，不再使用的自带字体随之释放。
final _glyphs = Expando<Map<String, (double, Path)>>();
final Map<(String, Object, double, double, double, double), (Size, Path)> _texts = {};

/// 斜体的倾斜程度，约 10 度。
const _slant = 0.18;

/// [face] 可用 bold、mono 或 line；line 是字母的中心线，需要描边。
const _faces = {'bold': skinGlyphData, 'mono': skinMonoGlyphData, 'line': skinLineGlyphData};

SkinGlyphs _table(Object face) => face is SkinGlyphs ? face : _faces[face]!;

/// 自带字体没有的字使用附带的粗体。
(double, Path) _glyphOf(String char, Object face) {
  final table = _table(face);
  if (!table.containsKey(char) && !identical(table, skinGlyphData)) return _glyphOf(char, 'bold');
  return (_glyphs[table] ??= {}).putIfAbsent(char, () {
    final (width, data) = table[char] ?? (0, '');
    return (width.toDouble(), _path(data));
  });
}

final _descends = RegExp(r'[()/[\]_|Q%&?,;@$gjpqy{}]');

/// 一行文字超出大写字母上下边缘的高度，以字高为单位。自带字体里的汉字与带声调的字母会超出较多。与 WebUI 的 overhang 相同。
double skinOverhang(String text, Object face) => [
      _descends.hasMatch(text) ? .25 : 0.0,
      if (face is SkinGlyphs)
        for (final char in skinChars(text).toSet())
          if (face[char]?.$2 case final data?)
            for (final match in _points.allMatches(data)) ...[-double.parse(match[1]!) / 1000, double.parse(match[1]!) / 1000 - 1],
    ].reduce(math.max);
final _points = RegExp(r'-?\d+ (-?\d+)');

/// 描边的粗细；0 为实心。[outline] 是皮肤指定的粗细，细线字母没有指定时约为字高的八分之一。
double skinStroke(Object face, double size, double outline) => outline > 0 ? outline : face == 'line' ? size * 0.12 : 0;

/// 一行字母的轮廓，左上角在原点，大写字母的高度为 [size]。[face] 为附带字形的名称，或自带的字体。[lean] 指定倾斜的程度，默认由 [italic] 决定。
(Size, Path) skinLetters(String text, double size, {Object face = 'bold', double stretch = 1, double spacing = 0, bool italic = false, double? lean}) {
  final slant = lean ?? (italic ? _slant : 0.0);
  if (_texts.length > 64) _texts.clear();
  return _texts.putIfAbsent((text, face, size, stretch, spacing, slant), () {
    final scale = size / 1000, path = Path();
    var x = 0.0;
    for (final char in skinChars(text)) {
      final (advance, outline) = _glyphOf(char, face);
      path.addPath(outline, Offset.zero,
          matrix4: Matrix4(scale * stretch, 0, 0, 0, -slant * scale, scale, 0, 0, 0, 0, 1, 0, x + slant * size, 0, 0, 1).storage);
      x += advance * stretch * scale + spacing * size;
    }
    return (Size((x - spacing * size).clamp(0, double.infinity) + slant * size, size), path);
  });
}

final _outlines = Expando<Path>();

/// 自带图形的轮廓，高 1000。
Path skinOutline(SkinFigure figure) => _outlines[figure] ??= _path(figure.path);

/// 以 [center] 为中心绘制自带图形，[size] 为高度，[angle] 为旋转的弧度。[outline] 为描边的像素数；0 为填满，线条图形则使用原本的粗细。
void paintSkinShape(Canvas canvas, SkinFigure figure, Offset center, double size, Paint paint, {double angle = 0, double outline = 0}) {
  final scale = size / 1000;
  canvas
    ..save()
    ..translate(center.dx, center.dy)
    ..rotate(angle)
    ..scale(scale)
    ..translate(-figure.width / 2, -500)
    ..drawPath(skinOutline(figure), skinShapePaint(paint, outline > 0 ? outline / scale : figure.line))
    ..restore();
}

/// 填满，或以 [line] 的粗细描边。
Paint skinShapePaint(Paint paint, double? line) => line == null
    ? (paint..style = PaintingStyle.fill)
    : (paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = line
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round);

/// 只含绝对坐标的 M、L、Q、C、Z。
Path _path(String data) {
  final path = Path();
  for (final match in RegExp(r'([MLQCZ])([^MLQCZ]*)').allMatches(data)) {
    final at = [for (final item in RegExp(r'-?\d+').allMatches(match[2]!)) double.parse(item[0]!)];
    switch (match[1]) {
      case 'M':
        path.moveTo(at[0], at[1]);
      case 'L':
        path.lineTo(at[0], at[1]);
      case 'Q':
        path.quadraticBezierTo(at[0], at[1], at[2], at[3]);
      case 'C':
        path.cubicTo(at[0], at[1], at[2], at[3], at[4], at[5]);
      default:
        path.close();
    }
  }
  return path;
}
