import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'skin_glyphs.dart';
import 'skin_theme.dart';

/// 切换主菜单时的过场：横带在中间展开，三层色块依次扫过，盖住旧页面后才切换。
/// 皮肤没有过场、已停止特效或系统要求减少动态效果时直接切换。各段的比例与 WebUI 的 sweep.ts 相同。
class SkinSweep extends StatefulWidget {
  const SkinSweep({super.key, required this.child});

  final Widget child;

  static final _hosts = <_SkinSweepState>[];

  /// 盖住页面后执行 [go]。[name] 为横带上显示的英文名称。
  static void run(String name, VoidCallback go) {
    final host = _hosts.lastOrNull, effect = host?._effect;
    if (host == null || effect == null) return go();
    host._cover(effect, name, go);
  }

  @override
  State<SkinSweep> createState() => _SkinSweepState();
}

/// 盖住旧页面、停留到新页面就位、露出新页面，占全长的比例。
const _coverEnd = .28, _hold = .06, _reveal = .7;

class _SkinSweepState extends State<SkinSweep> with SingleTickerProviderStateMixin {
  late final _progress = AnimationController.unbounded(vsync: this);
  SkinEffect? _shown;
  String _name = '';
  VoidCallback? _go;

  SkinEffect? get _effect => mounted && skinPlays(context)
      ? AppTokens.of(context).skinBox('page')?.effects.where((effect) => effect.kind == 'sweep').firstOrNull
      : null;

  @override
  void initState() {
    super.initState();
    SkinSweep._hosts.add(this);
  }

  @override
  void dispose() {
    SkinSweep._hosts.remove(this);
    _progress.dispose();
    super.dispose();
  }

  Future<void> _run(double to) => _progress.animateTo(to, duration: _shown == null ? Duration.zero : Duration(milliseconds: ((to - _progress.value) * _shown!.seconds * 1000).round())).orCancel;

  Future<void> _cover(SkinEffect effect, String name, VoidCallback go) async {
    final waiting = _go != null;
    _go = go;
    setState(() {
      _shown = effect;
      _name = name;
    });
    // 盖住期间又选了另一页，只更换名称与目标。
    if (waiting) return;
    _progress.value = 0;
    try {
      await _run(_coverEnd);
      final next = _go;
      _go = null;
      next?.call();
      // 等新页面绘制完成再扫出。
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await _run(_coverEnd + _hold + _reveal);
      if (mounted) setState(() => _shown = null);
    } on TickerCanceled {
      // 扫出期间又开始了下一次，或页面已经关闭。
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (_shown case final effect?)
            Positioned.fill(child: IgnorePointer(child: ExcludeSemantics(child: RepaintBoundary(child: ClipRect(child: CustomPaint(painter: _SweepPainter(effect, _name, _progress))))))),
        ],
      );
}

class _SweepPainter extends CustomPainter {
  _SweepPainter(this.effect, this.name, this.progress) : super(repaint: progress);

  final SkinEffect effect;
  final String name;
  final Animation<double> progress;

  static const _ease = Cubic(.4, 0, .25, 1);

  /// 从 [from] 开始、历时 [length] 的一段，经过缓动后的进度。
  static double _part(double at, double from, double length, [Curve curve = _ease]) => curve.transform(((at - from) / length).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final now = progress.value, out = now - _coverEnd - _hold, high = size.height;
    final lean = high * switch (effect.edge) { 'slant' => .26, 'straight' => 0, _ => .13 }, width = size.width + 2 * lean;
    // [at] 为 1 时在右侧之外，0 时盖满，-1 时在左侧之外。
    void block(double at, Color color) {
      final left = -lean + at * width, right = left + width;
      final shape = effect.edge == 'arrow'
          ? [Offset(left + lean, 0), Offset(right, 0), Offset(right - lean, high / 2), Offset(right, high), Offset(left + lean, high), Offset(left, high / 2)]
          : [Offset(left + lean, 0), Offset(right, 0), Offset(right - lean, high), Offset(left, high)];
      canvas.drawPath(Path()..addPolygon(shape, true), Paint()..color = color..shader = _stripes(color, left));
    }

    // 向右扫时整层左右翻转。
    final flipped = effect.to == 'right';
    if (flipped) canvas..save()..translate(size.width, 0)..scale(-1, 1);
    final color = effect.color!, next = effect.next!;
    if (out < .2) {
      block(1 - _part(now, .05, .22), color);
      block(out < 0 ? 1 - .2 * _part(now, .14, .14) : .8 * (1 - _part(out, 0, .12)), next);
    }
    if (out >= 0) block(out < .2 ? 1 - _part(out, .04, .15) : -_part(out, .2, .24), effect.last!);
    if (flipped) canvas.restore();
    if (!effect.name) return;

    final close = _part(out, .48, .2, Curves.easeIn), open = _part(now, 0, .08, Curves.easeOut) * (close < .4 ? 1 : (1 - close) / .6);
    if (open <= 0) return;
    final band = (high * .046).clamp(30.0, 52.0) * open;
    canvas.drawRect(Rect.fromCenter(center: size.center(Offset.zero), width: size.width, height: band), Paint()..color = effect.band!);
    if (open < .5 || close >= .2) return;
    final (area, path) = skinLetters(name, 15, face: effect.face ?? 'bold', spacing: 1.1, italic: true);
    final fit = area.width > size.width * .9 ? size.width * .9 / area.width : 1.0;
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(fit);
    canvas.drawPath(path.shift(Offset(-area.width / 2, -7.5)), Paint()..color = effect.ink!);
  }

  /// 与底色同宽的斜线，颜色取自较深的底色，跟随色块移动。与 WebUI 的 sweepRules 相同。
  ui.Shader? _stripes(Color color, double left) {
    final step = effect.stripes, angle = effect.angle * math.pi / 180;
    if (step <= 0) return null;
    final dark = Color.lerp(color, const Color(0xFF000000).withValues(alpha: color.a), .28)!, soft = math.min(.4 / step, .5);
    return ui.Gradient.linear(Offset(left, 0), Offset(left + math.sin(angle) * step, -math.cos(angle) * step), [color, color, dark, dark, color], [0, .5 - soft, .5, 1 - soft, 1], TileMode.repeated);
  }

  @override
  bool shouldRepaint(_SweepPainter old) => old.effect != effect || old.name != name;
}

const _pageNames = {
  '/': 'OVERVIEW', '/statistics': 'STATISTICS', '/playground': 'PLAYGROUND', '/adapters': 'CONNECTIONS', '/replies': 'REPLIES',
  '/qq-official': 'TEMPLATES', '/commands': 'COMMANDS', '/help': 'HELP', '/modules': 'MODULES', '/rules': 'RULES', '/decks': 'DECKS',
  '/files': 'FILES', '/groups': 'GROUPS', '/players': 'PLAYERS', '/logs': 'RECORDS', '/permissions': 'PERMISSIONS',
  '/ai': 'MODELS', '/settings': 'SETTINGS', '/about': 'ABOUT', '/extensions': 'EXTENSIONS', '/data': 'DATA', '/control': 'CONTROL',
  '/runtime-logs': 'LOGS', '/chat': 'CHAT', '/feedback': 'FEEDBACK',
};

/// 页面路径对应的英文名称，与界面语言无关。
String skinPageNameOf(String location) {
  var path = Uri.parse(location).path;
  if (path.startsWith('/sub/')) path = path.substring(4);
  while (path.length > 1 && !_pageNames.containsKey(path)) {
    path = path.substring(0, path.lastIndexOf('/'));
  }
  return _pageNames[path] ?? _pageNames['/']!;
}
