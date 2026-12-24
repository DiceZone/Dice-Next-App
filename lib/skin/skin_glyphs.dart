import 'dart:ui';

import 'package:vector_math/vector_math_64.dart' show Matrix4;

import 'skin.dart';
import 'skin_shapes.dart';

/// 等高线图块，边长 1000，上下左右可以无缝拼接。
final Path skinContour = _path(skinContourData);

final Map<String, (double, Path)> _glyphs = {};
final Map<(String, double, double, double, bool), (Size, Path)> _texts = {};

/// 斜体的倾斜程度，约 10 度。
const _slant = 0.18;

/// 装饰文字的轮廓，左上角在原点，大写字母的高度为 [size]。
(Size, Path) skinTextPath(SkinMark mark, String text, double size) {
  if (_texts.length > 64) _texts.clear();
  return _texts.putIfAbsent((text, size, mark.stretch, mark.spacing, mark.italic), () {
    final scale = size / 1000, slant = mark.italic ? _slant : 0.0, path = Path();
    var x = 0.0;
    for (final char in text.split('')) {
      final (advance, outline) = _glyphs.putIfAbsent(char, () {
        final (width, data) = skinGlyphData[char] ?? (0, '');
        return (width.toDouble(), _path(data));
      });
      path.addPath(outline, Offset.zero,
          matrix4: Matrix4(scale * mark.stretch, 0, 0, 0, -slant * scale, scale, 0, 0, 0, 0, 1, 0, x + slant * size, 0, 0, 1).storage);
      x += advance * mark.stretch * scale + mark.spacing * size;
    }
    return (Size((x - mark.spacing * size).clamp(0, double.infinity) + slant * size, size), path);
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
