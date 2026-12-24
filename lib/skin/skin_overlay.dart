import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'skin_effects.dart' show SkinClock;
import 'skin_theme.dart';

/// 弹窗打开时盖住其余内容的一层：模糊、压暗并加上底纹。皮肤没有提供 `overlay` 时不显示任何内容。
///
/// 它插在弹窗路由自己的遮罩与内容之间，不受弹窗淡入的影响，并随路由一起移除；
/// 点按仍由原来的遮罩处理。
class SkinScrim extends StatefulWidget {
  const SkinScrim._(this.route);

  final RawDialogRoute<dynamic> route;

  static final _attached = Expando<bool>();

  /// [context] 所在的路由是弹窗时加上这一层。每个弹窗只加一次。
  static void attach(BuildContext context) {
    final route = ModalRoute.of(context), overlay = route?.navigator?.overlay;
    if (route is! RawDialogRoute || overlay == null || _attached[route] == true) return;
    final entries = route.overlayEntries;
    if (entries.length < 2 || !route.isActive) return;
    _attached[route] = true;
    final entry = OverlayEntry(builder: (_) => SkinScrim._(route));
    overlay.insert(entry, above: entries.first);
    // 记在路由自己的清单里，打开更多弹窗时层级不变，关闭时一并移除。
    entries.insert(1, entry);
  }

  @override
  State<SkinScrim> createState() => _SkinScrimState();
}

class _SkinScrimState extends State<SkinScrim> {
  late final _shown = CurvedAnimation(parent: widget.route.animation!, curve: Curves.easeOut);
  bool _holding = false;

  void _hold(bool on) {
    if (_holding == on) return;
    _holding = on;
    SkinClock.page.held(on);
  }

  @override
  void dispose() {
    _hold(false);
    _shown.dispose();
    super.dispose();
  }

  /// 路由自己的遮罩已经压暗了一部分，合起来等于皮肤指定的程度。
  SkinDecoration _look(SkinDecoration look) {
    final fill = look.box.values['fill'], under = widget.route.barrierColor?.a ?? 0;
    if (fill is! Color || under >= 1) return look;
    final rest = (1 - (1 - fill.a) / (1 - under)).clamp(0.0, 1.0);
    return SkinDecoration(SkinBox({...look.box.values, 'fill': fill.withValues(alpha: rest)}), look.base, look.images);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context), look = tokens.skinned('overlay', const BoxDecoration());
    _hold(look is SkinDecoration);
    if (look is! SkinDecoration) return const SizedBox.shrink();
    final layer = RepaintBoundary(child: DecoratedBox(decoration: _look(look), child: const SizedBox.expand()));
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _shown,
        child: FadeTransition(opacity: _shown, child: layer),
        builder: (_, child) {
          final sigma = look.box.blur * _shown.value;
          return sigma < 0.1 ? child! : BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: child);
        },
      ),
    );
  }
}

/// 弹窗标题以下、按钮以上的内容区。皮肤提供 `dialog.body` 时加上自己的底，否则原样显示 [child]。
class SkinDialogBody extends StatelessWidget {
  const SkinDialogBody({super.key, this.padding = const EdgeInsets.all(12), this.margin = EdgeInsets.zero, required this.child});

  /// 有底时，内容与底边缘的距离，以及底与标题、按钮的距离。
  final EdgeInsetsGeometry padding, margin;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = AppTokens.of(context).skinned('dialog.body', const BoxDecoration());
    // 有没有底，元件的层级都相同，切换皮肤时填写到一半的内容不变。
    final on = look is SkinDecoration;
    return Padding(
      padding: on ? margin : EdgeInsets.zero,
      child: DecoratedBox(
        decoration: look,
        // 点按的水波纹画在底上，不被它盖住。
        child: Material(
          type: MaterialType.transparency,
          textStyle: DefaultTextStyle.of(context).style,
          child: Padding(padding: on ? padding : EdgeInsets.zero, child: child),
        ),
      ),
    );
  }
}
