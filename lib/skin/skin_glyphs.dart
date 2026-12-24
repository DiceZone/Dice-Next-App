import 'dart:ui';

import 'package:vector_math/vector_math_64.dart' show Matrix4;

import 'skin_shapes.dart';

/// 等高线图块，边长 1000，上下左右可以无缝拼接。
final Path skinContour = _path(skinContourData);

/// 斜排字带里的图形，高 1000。
final Map<String, (double, Path)> skinBandShapes = {
  for (final MapEntry(:key, :value) in skinBandShapeData.entries) key: (value.$1.toDouble(), _path(value.$2)),
};

/// 感叹号标记，绘制在 1000×900 的范围里。
final ({Path body, Path bar, Path dot}) skinAlert = (body: _path(skinAlertData.body), bar: _path(skinAlertData.bar), dot: _path(skinAlertData.dot));

final Map<(String, String), (double, Path)> _glyphs = {};
final Map<(String, String, double, double, double, double), (Size, Path)> _texts = {};

/// 斜体的倾斜程度，约 10 度。
const _slant = 0.18;

/// [face] 可用 bold、mono 或 line；line 是字母的中心线，需要描边。
const _faces = {'bold': skinGlyphData, 'mono': skinMonoGlyphData, 'line': skinLineGlyphData};

/// 描边的粗细；0 为实心。[outline] 是皮肤指定的粗细，细线字母没有指定时约为字高的八分之一。
double skinStroke(String face, double size, double outline) => outline > 0 ? outline : face == 'line' ? size * 0.12 : 0;

/// 一行字母的轮廓，左上角在原点，大写字母的高度为 [size]。[lean] 指定倾斜的程度，默认由 [italic] 决定。
(Size, Path) skinLetters(String text, double size, {String face = 'bold', double stretch = 1, double spacing = 0, bool italic = false, double? lean}) {
  final slant = lean ?? (italic ? _slant : 0.0);
  if (_texts.length > 64) _texts.clear();
  return _texts.putIfAbsent((text, face, size, stretch, spacing, slant), () {
    final scale = size / 1000, path = Path();
    var x = 0.0;
    for (final char in text.split('')) {
      final (advance, outline) = _glyphs.putIfAbsent((char, face), () {
        final (width, data) = _faces[face]![char] ?? (0, '');
        return (width.toDouble(), _path(data));
      });
      path.addPath(outline, Offset.zero,
          matrix4: Matrix4(scale * stretch, 0, 0, 0, -slant * scale, scale, 0, 0, 0, 0, 1, 0, x + slant * size, 0, 0, 1).storage);
      x += advance * stretch * scale + spacing * size;
    }
    return (Size((x - spacing * size).clamp(0, double.infinity) + slant * size, size), path);
  });
}

/// 只含绝对坐标的 M、L、Q、Z。
Path _path(String data) {
  final path = Path();
  for (final match in RegExp(r'([MLQZ])([^MLQZ]*)').allMatches(data)) {
    final at = [for (final item in RegExp(r'-?\d+').allMatches(match[2]!)) double.parse(item[0]!)];
    switch (match[1]) {
      case 'M':
        path.moveTo(at[0], at[1]);
      case 'L':
        path.lineTo(at[0], at[1]);
      case 'Q':
        path.quadraticBezierTo(at[0], at[1], at[2], at[3]);
      default:
        path.close();
    }
  }
  return path;
}
