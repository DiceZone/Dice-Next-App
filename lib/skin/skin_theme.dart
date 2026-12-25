import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'skin.dart';
import 'skin_painter.dart';
import 'skin_spec.dart';

export 'skin.dart';
export 'skin_effects.dart' show SkinContainer, SkinTabRow, SkinTabSpot, SkinSurface, SkinPanel, skinPlays;
export 'skin_overlay.dart' show SkinDialogBody;
export 'skin_painter.dart' show SkinDecoration, skinFrame;
export 'skin_sign.dart' show SkinNew, SkinSign;
export 'skin_spec.dart' show SkinMode, SkinState, skinIndexSpan, skinLoginName;

/// 已经载入图片、可以直接使用的皮肤。
class LoadedSkin {
  const LoadedSkin(this.skin, [this.images = const {}, this.imported = false]);
  final Skin skin;
  final SkinImages images;

  /// 由用户导入，不是随 App 附带的皮肤。
  final bool imported;

  /// 设置里保存的 id。
  String get id => imported ? 'user:${skin.id}' : skin.id;

  /// 只提供一种明暗的皮肤会固定 App 的明暗模式。
  ThemeMode? get lockedMode => skin.modes.length != 1 ? null : skin.modes.single == SkinMode.light ? ThemeMode.light : ThemeMode.dark;
}

/// 皮肤在当前明暗模式下的样子。没有启用皮肤时 [AppTokens.skin] 为 null。
class SkinTheme {
  const SkinTheme(this.loaded, this.mode, {this.still = false});
  final LoadedSkin loaded;
  final SkinMode mode;

  /// 用户停止了皮肤的动态效果。
  final bool still;

  /// 皮肤是否含有动态背景或元件动效。
  static bool moves(Skin skin) => skin.parts.values.any((part) => part.values.any((mode) => mode.normal.effects.isNotEmpty || mode.normal.motion != null));

  /// 零件的动效；已停止时为 null。
  SkinMotion? motion(String part) => still ? null : box(part)?.motion;

  SkinBox? box(String part, [Set<SkinState> states = const {}]) {
    assert(skinParts.containsKey(part), 'Unknown skin part $part');
    return loaded.skin.parts[part]?[mode]?.resolve(states);
  }

  /// 皮肤是否单独设置了 [part] 在 [state] 下的样子。
  bool styles(String part, SkinState state) => loaded.skin.parts[part]?[mode]?.states.containsKey(state) ?? false;

  /// 手写的圆角方框跟随卡片外形；切角皮肤里它们保持直角。皮肤没有指定时为 null。
  static double? radiusScale(Skin skin, SkinMode mode) => switch (skin.parts['card']?[mode]?.normal.shape) {
        null => null,
        SkinShape(clipped: true) => 0,
        SkinShape(:final corners) => math.min(16.0, corners.reduce(math.max)) / 12,
      };

  /// 用皮肤的配色替换 [base]。没有对应名称的颜色由相近的颜色推出。
  AppTokens tokens(AppTokens base) {
    final color = loaded.skin.colors[mode]!;
    Color over(Color under, double amount) => Color.alphaBlend(color['foreground']!.withValues(alpha: amount), under);
    return base.copyWith(
      skin: this,
      rail: color['sidebar'],
      railHover: over(color['sidebar']!, 0.07),
      railActive: over(color['sidebar']!, 0.12),
      background: color['background'],
      surface: color['muted'],
      surfaceHover: color['accent'],
      listSelected: color['accent'],
      canvasGrouped: color['background'],
      cardGrouped: color['card'],
      tonalFill: color['muted'],
      tonalHover: color['accent'],
      foreground: color['foreground'],
      card: color['card'],
      cardForeground: color['cardForeground'],
      popover: color['popover'],
      popoverForeground: color['popoverForeground'],
      primary: color['primaryText'],
      primaryFill: color['primary'],
      primaryForeground: color['primaryForeground'],
      secondary: color['secondary'],
      secondaryForeground: color['secondaryForeground'],
      muted: color['muted'],
      mutedForeground: color['mutedForeground'],
      accent: color['accent'],
      accentForeground: color['accentForeground'],
      destructive: color['destructive'],
      destructiveForeground: color['destructiveForeground'],
      border: color['border'],
      hairline: Color.lerp(color['card'], color['border'], 0.75),
      input: color['input'],
      ring: color['ring'],
      success: color['success'],
      warning: color['warning'],
      info: color['info'],
      glass: color['card']!.withValues(alpha: 0.92),
      radiusScale: radiusScale(loaded.skin, mode),
    );
  }
}

/// Keep the bar's ink local to its wordmark and actions. Search fields,
/// menus and page content still use their own surface colours.
class SkinBarText extends StatelessWidget {
  const SkinBarText({super.key, required this.part, required this.child});

  final String part;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final ink = tokens.skinBox(part)?.text;
    if (ink == null) return child;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(extensions: [
        ...theme.extensions.values.where((value) => value is! AppTokens),
        tokens.copyWith(foreground: ink, mutedForeground: ink, primary: ink),
      ]),
      child: child,
    );
  }
}

extension SkinnedTokens on AppTokens {
  Color get railMuted => skinBox('sidebar')?.text?.withValues(alpha: 0.82) ?? mutedForeground;
  Color get railLine => skinBox('sidebar')?.text?.withValues(alpha: 0.16) ?? hairline;
  Color get topbarInk => skinBox('topbar').ink(foreground);
  Color get navBarFill => skinBox('sidebar')?.text == null ? glass : rail;

  SkinBox? skinBox(String part, [Set<SkinState> states = const {}]) => skin?.box(part, states);

  /// 元件 [part] 的外观。没有启用皮肤，或皮肤没有更改这个零件时，原样返回 [base]。
  ///
  /// [own] 列出由调用处指定、带有含义的内容（例如红色的外框），皮肤不覆盖它们。
  ///
  /// [pageName] 是页首装饰文字使用的英文页面名称。
  Decoration skinned(String part, BoxDecoration base, {Set<SkinState> states = const {}, Set<String> own = const {}, String pageName = ''}) {
    final box = skinBox(part, states);
    if (box == null || box.values.isEmpty) return base;
    final (looks, hover) = _hover(part, box, states);
    final kept = own.isEmpty ? looks : SkinBox({for (final MapEntry(:key, :value) in looks.values.entries) if (!own.contains(key)) key: value});
    return SkinDecoration(kept, base, skin!.loaded.images, pageName: pageName, hover: hover);
  }

  /// 悬停时由动效画出变化的零件：展开底色时，元件自己的底色保持不变。
  (SkinBox, SkinHover?) _hover(String part, SkinBox box, Set<SkinState> states) {
    final motion = skin!.motion(part);
    if (motion == null) return (box, null);
    final entry = skin!.loaded.skin.parts[part]![skin!.mode]!, over = entry.states[SkinState.hover];
    if (motion.kind == 'glow') return (box, SkinHover.glow(motion.color, states.contains(SkinState.hover) ? 1 : 0));
    final fill = motion.kind == 'wipe' ? over?.values['fill'] : null;
    if (fill == null) return (box, null);
    if (identical(box, entry.normal)) return (box, SkinHover.wipe(fill, 0));
    if (!identical(box, over)) return (box, null);
    return (_wiped[box] ??= SkinBox({...box.values}..remove('fill')..addAll({if (entry.normal.has('fill')) 'fill': entry.normal.values['fill']})), SkinHover.wipe(fill, 1));
  }

  // 装饰以内容是否为同一对象来判断有没有变化，因此保留推出的结果。
  static final _wiped = Expando<SkinBox>();

  /// 与 [skinned] 相同，供由 Material 绘制底色与阴影的元件使用。
  ShapeBorder skinnedShape(String part, ShapeBorder normal) {
    final skin = skinned(part, const BoxDecoration());
    return skin is SkinDecoration ? SkinShapeBorder(skin) : normal;
  }

  /// 页面底。[color] 透明时（例如显示背景图片）不绘制皮肤的底色与底纹。
  /// [covered] 用于下方浮动菜单栏所在的外层：靠下的文字由盖在上面的页面绘制，避免重复出现。
  Decoration page(Color color, {List<BoxShadow>? boxShadow, bool covered = false}) {
    final base = BoxDecoration(color: color, boxShadow: boxShadow);
    if (color.a == 0) return base;
    final look = skinned('page', base);
    if (!covered || look is! SkinDecoration || look.box.marks.isEmpty) return look;
    return SkinDecoration(_covered[look.box] ??= look.box.withMarks((mark) => mark.kind != 'text' || !mark.side.startsWith('b')), base, look.images);
  }

  /// 按原来的外观保存，外观不变时返回同一个对象，动态背景不会重新开始。
  static final _covered = Expando<SkinBox>();

  /// 皮肤配色里的颜色，例如占用率与折线；没有启用皮肤时为 [normal]。
  Color skinColor(String key, Color normal) => skin?.loaded.skin.colors[skin!.mode]?[key] ?? normal;

  /// 占用率的进度条与折线：低于 70%、低于 90%、90% 以上。
  Color loadColor(double percent) => percent >= 90
      ? skinColor('loadHigh', const Color(0xFFEF4444))
      : percent >= 70
          ? skinColor('loadMedium', const Color(0xFFF59E0B))
          : skinColor('loadLow', const Color(0xFF22C55E));

  /// 状态色用作文字时的颜色：皮肤启用时由皮肤的状态色推出，否则为 [normal]。
  Color statusInk(Color status, Color normal, {required bool isDark}) => skin == null
      ? normal
      : Color.lerp(status, isDark ? Colors.white : Colors.black, isDark ? 0.22 : 0.46)!;
}

extension SkinText on SkinBox? {
  /// 皮肤为文字指定的颜色，没有指定时为 [normal]。
  Color ink(Color normal) => this?.text ?? normal;

  /// 图标与次要文字：皮肤指定了文字颜色时一并采用。
  TextStyle style(TextStyle normal) {
    final box = this;
    if (box == null) return normal;
    final font = box.font;
    return normal.copyWith(
      color: box.text,
      fontWeight: font?.weight == null ? null : FontWeight.values[(font!.weight! / 100).round() - 1],
      fontStyle: font?.italic == null ? null : font!.italic! ? FontStyle.italic : FontStyle.normal,
      letterSpacing: font?.spacing == null ? null : font!.spacing! * (normal.fontSize ?? 14),
    );
  }

  String label(String text) => this?.font?.upper ?? false ? text.toUpperCase() : text;
}
