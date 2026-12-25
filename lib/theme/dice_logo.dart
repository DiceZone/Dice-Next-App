import 'package:material_ui/material_ui.dart';

/// Vector painter for the Dice!Next faceted crystal emblem (from logo-stable.svg).
class DiceNextLogo extends StatelessWidget {
  const DiceNextLogo({super.key, this.size = 32, this.tint});

  final double size;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size * (144.61 / 163.21),
      child: CustomPaint(painter: _DiceNextLogoPainter(tint)),
    );
  }
}

class _DiceNextLogoPainter extends CustomPainter {
  _DiceNextLogoPainter(this.tint);
  final Color? tint;

  static const _viewW = 163.21;
  static const _viewH = 144.61;

  static const List<(Color, List<Offset>)> _facets = [
    (
      Color(0xFFD8D8D8),
      [Offset(21.88, 58.14), Offset(0.22, 68.50), Offset(33.30, 11.46)],
    ),
    (
      Color(0xFFEFEFEF),
      [
        Offset(96.13, 18.98),
        Offset(29.85, 55.37),
        Offset(42.19, 4.90),
        Offset(42.20, 4.88),
      ],
    ),
    (
      Color(0xFF262626),
      [
        Offset(124.91, 142.31),
        Offset(111.83, 109.43),
        Offset(162.74, 75.88),
        Offset(163.21, 76.37),
      ],
    ),
    (
      Color(0xFF515151),
      [Offset(118.19, 144.61), Offset(44.09, 144.59), Offset(105.61, 113.00)],
    ),
    (
      Color(0xFF828282),
      [Offset(100.25, 107.78), Offset(40.41, 138.51), Offset(30.27, 68.98)],
    ),
    (
      Color(0xFFA0A0A0),
      [Offset(32.22, 131.37), Offset(0.0, 75.62), Offset(22.52, 64.87)],
    ),
    (
      Color(0xFFBCBCBC),
      [Offset(102.41, 100.81), Offset(32.74, 62.19), Offset(104.07, 23.00)],
    ),
    (
      Color(0xFF6B6B6B),
      [Offset(157.64, 70.73), Offset(109.45, 102.50), Offset(111.15, 23.82)],
    ),
    (
      Color(0xFFCCCCCC),
      [Offset(160.16, 63.09), Offset(111.14, 13.64), Offset(125.06, 2.43)],
    ),
    (
      Color(0xFFEDEDED),
      [
        Offset(118.38, 0.06),
        Offset(102.14, 13.15),
        Offset(102.12, 13.14),
        Offset(51.83, 0.0),
      ],
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / _viewW;
    final sy = size.height / _viewH;
    final paint = Paint()..style = PaintingStyle.fill;

    for (final (color, pts) in _facets) {
      final path = Path()..moveTo(pts.first.dx * sx, pts.first.dy * sy);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx * sx, pts[i].dy * sy);
      }
      path.close();
      final ink = tint;
      paint.color = ink == null ? color : Color.alphaBlend(ink.withValues(alpha: ink.a * 0.8), color);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DiceNextLogoPainter oldDelegate) => tint != oldDelegate.tint;
}
