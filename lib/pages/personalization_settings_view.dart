import 'dart:io';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../theme/personalization.dart';
import '../utils/local_file_io.dart';
import '../widgets/v2_ui.dart';

/// Rich Personalization control sections embedded in Settings -> 外观与语言:
/// - Theme accent color presets + interactive HSV Color Picker
/// - Surface opacity & frosted-glass blur (`磨砂`)
/// - Custom background wallpaper (upload + opacity + blur)
/// - Global font scale (`字号`) + font family presets + custom `.ttf/.otf` upload
/// - Global component corner roundness (`组件圆滑度`, live preview across buttons/inputs/cards)
class PersonalizationSettingsView extends StatefulWidget {
  const PersonalizationSettingsView({super.key});

  @override
  State<PersonalizationSettingsView> createState() =>
      _PersonalizationSettingsViewState();
}

class _PersonalizationSettingsViewState
    extends State<PersonalizationSettingsView> {
  bool _importing = false;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  String _colorHex(Color c) {
    final argb = c.toARGB32();
    return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  String _fontDisplayLabel(PersonalizationConfig cfg) {
    if (cfg.fontPreset == 'custom' && cfg.customFontName.isNotEmpty) {
      return '自定义 · ${cfg.customFontName}';
    }
    return switch (cfg.fontPreset) {
      'system' => '跟随系统字体',
      'serif' => '衬线体 (Serif)',
      'mono' => '等宽体 (Monospace)',
      _ => '鸿蒙黑体 (默认)',
    };
  }

  Future<void> _pickWallpaper(AppState app) async {
    final picked = await pickLocalFile(
      context,
      title: '选择背景图片',
      extensions: const ['png', 'jpg', 'jpeg', 'webp'],
    );
    if (picked == null || !mounted) return;
    setState(() => _importing = true);
    try {
      await app.importWallpaper(
        filename: picked.name,
        bytes: picked.bytes,
      );
      if (mounted) _toast('已应用背景图片：${picked.name}');
    } catch (e) {
      if (mounted) _toast('导入背景图失败：$e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _pickCustomFont(AppState app) async {
    final picked = await pickLocalFile(
      context,
      title: '导入自定义字体 (.ttf / .otf)',
      extensions: const ['ttf', 'otf'],
    );
    if (picked == null || !mounted) return;
    setState(() => _importing = true);
    try {
      await app.importCustomFont(
        filename: picked.name,
        bytes: picked.bytes,
      );
      if (mounted) _toast('已加载并应用字体：${picked.name}');
    } catch (e) {
      if (mounted) _toast('加载字体失败：$e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _openColorPickerPage(BuildContext ctx, AppState app) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: '色彩管理器',
      builder: (_) => _HsvColorPickerPage(
        initialColor: app.personalization.accentColor,
        onApply: (c) => app.updatePersonalization(
          app.personalization.copyWith(accentColorValue: c.toARGB32()),
        ),
      ),
    );
  }

  void _openFontPresetPage(BuildContext ctx, AppState app) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    final pers = app.personalization;
    nav.pushPage(
      title: '显示字体',
      builder: (_) => StudioSettingsChoicePage<String>(
        sectionTitle: '选择字体风格',
        selectedValue: pers.fontPreset,
        options: [
          const StudioChoiceOption(
            value: 'builtin',
            label: '鸿蒙黑体 (默认)',
            subtitle: '内置跨平台现代黑体（HarmonyOS Sans SC 400–700），各端清晰耐看且风格统一',
          ),
          const StudioChoiceOption(
            value: 'system',
            label: '跟随系统字体',
            subtitle: '使用当前设备操作系统自带字体',
          ),
          const StudioChoiceOption(
            value: 'serif',
            label: '衬线体 (Serif)',
            subtitle: '适合跑团阅读与叙事排版',
          ),
          const StudioChoiceOption(
            value: 'mono',
            label: '等宽体 (Monospace)',
            subtitle: '指令与数字对齐更清晰',
          ),
          if (pers.customFontFamily.isNotEmpty &&
              pers.customFontPath.isNotEmpty)
            StudioChoiceOption(
              value: 'custom',
              label:
                  '自定义 · ${pers.customFontName.isEmpty ? '已导入字体' : pers.customFontName}',
              subtitle: pers.customFontPath,
            ),
        ],
        onSelected: (v) => app.updatePersonalization(
          app.personalization.copyWith(fontPreset: v),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final tokens = AppTokens.of(context);
    final pers = app.personalization;
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Theme Accent Color, Opacity & Frosted Glass
        StudioGroupedSection(
          title: '主题色与材质',
          footer: '调整主题强调色、面板不透明度与磨砂模糊强度；搭配背景图片时可呈现半透明磨砂玻璃层次。',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '预设主题色',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: tokens.foreground,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.tonalFill,
                          borderRadius: BorderRadius.circular(tokens.r(6)),
                        ),
                        child: Text(
                          _colorHex(pers.accentColor),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontFamily: 'monospace',
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final swatch in presetAccentSwatches)
                        Tooltip(
                          message: swatch.name,
                          child: GestureDetector(
                            onTap: () => app.updatePersonalization(
                              pers.copyWith(
                                accentColorValue: swatch.color.toARGB32(),
                              ),
                            ),
                            child: Container(
                              width: 32,
                              height: 32,
                              padding: const EdgeInsets.all(2.5),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: pers.accentColorValue ==
                                          swatch.color.toARGB32()
                                      ? swatch.color
                                      : tokens.hairline,
                                  width: pers.accentColorValue ==
                                          swatch.color.toARGB32()
                                      ? 2.2
                                      : 1,
                                ),
                              ),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: swatch.color,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: pers.accentColorValue ==
                                        swatch.color.toARGB32()
                                    ? const Icon(
                                        LucideIcons.check,
                                        size: 14,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.palette, size: 19, color: iconInk),
              title: '色彩管理器',
              value: _colorHex(pers.accentColor),
              valueMono: true,
              showChevron: true,
              onTap: () => _openColorPickerPage(context, app),
            ),
            _SliderSettingRow(
              icon: LucideIcons.droplets,
              title: '界面不透明度',
              valueLabel: '${(pers.surfaceOpacity * 100).round()}%',
              value: pers.surfaceOpacity,
              min: 0.50,
              max: 1.0,
              divisions: 50,
              onChanged: (v) => app.updatePersonalization(
                pers.copyWith(surfaceOpacity: v),
              ),
            ),
            _SliderSettingRow(
              icon: LucideIcons.sparkles,
              title: '磨砂玻璃模糊度',
              valueLabel: '${pers.frostBlur.round()} px',
              value: pers.frostBlur,
              min: 0,
              max: 30,
              divisions: 30,
              onChanged: (v) => app.updatePersonalization(
                pers.copyWith(frostBlur: v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // 2. Background Wallpaper
        StudioGroupedSection(
          title: '背景图片',
          footer: '上传本地图片作为全局背景，可自由调节透明度与高斯模糊度以兼顾视觉氛围与文字可读性。',
          children: [
            if (pers.hasWallpaper && File(pers.wallpaperPath).existsSync())
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(tokens.r(10)),
                  child: SizedBox(
                    height: 112,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.file(
                          File(pers.wallpaperPath),
                          fit: BoxFit.cover,
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.56),
                              borderRadius: BorderRadius.circular(tokens.r(6)),
                            ),
                            child: Text(
                              '透明度 ${(pers.wallpaperOpacity * 100).round()}% · 模糊 ${pers.wallpaperBlur.round()}px',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.imagePlus, size: 19, color: iconInk),
              title: pers.hasWallpaper ? '更换背景图片' : '选择背景图片',
              value: pers.hasWallpaper ? '已启用' : '未设置',
              showChevron: true,
              onTap: _importing ? null : () => _pickWallpaper(app),
            ),
            if (pers.hasWallpaper) ...[
              _SliderSettingRow(
                icon: LucideIcons.eye,
                title: '背景图片透明度',
                valueLabel: '${(pers.wallpaperOpacity * 100).round()}%',
                value: pers.wallpaperOpacity,
                min: 0.05,
                max: 1.0,
                divisions: 19,
                onChanged: (v) => app.updatePersonalization(
                  pers.copyWith(wallpaperOpacity: v),
                ),
              ),
              _SliderSettingRow(
                icon: LucideIcons.blend,
                title: '背景图片模糊度',
                valueLabel: '${pers.wallpaperBlur.round()} px',
                value: pers.wallpaperBlur,
                min: 0,
                max: 30,
                divisions: 30,
                onChanged: (v) => app.updatePersonalization(
                  pers.copyWith(wallpaperBlur: v),
                ),
              ),
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: '移除背景图片',
                destructive: true,
                onTap: () => app.clearWallpaper(),
              ),
            ],
          ],
        ),
        const SizedBox(height: 18),

        // 3. Font Size & Font Family (with Custom Font Upload)
        StudioGroupedSection(
          title: '字号与字体',
          footer: '支持导入本地 TrueType (.ttf) 或 OpenType (.otf) 字体文件；品牌 Logo 字体固定保持统一，不受正文字体切换影响。',
          children: [
            _SliderSettingRow(
              icon: LucideIcons.aLargeSmall,
              title: '全局字号缩放',
              valueLabel: '${(pers.fontScale * 100).round()}%',
              value: pers.fontScale,
              min: 0.85,
              max: 1.30,
              divisions: 18,
              onChanged: (v) => app.updatePersonalization(
                pers.copyWith(fontScale: v),
              ),
              presets: [
                ('紧凑', 0.95),
                ('标准', 1.00),
                ('舒适', 1.06),
                ('偏大', 1.15),
                ('特大', 1.25),
              ],
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.type, size: 19, color: iconInk),
              title: '显示字体',
              value: _fontDisplayLabel(pers),
              showChevron: true,
              onTap: () => _openFontPresetPage(context, app),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.upload, size: 19, color: tokens.primary),
              title: '导入自定义字体',
              titleColor: tokens.primary,
              value: pers.customFontName.isEmpty
                  ? '.ttf / .otf'
                  : pers.customFontName,
              showChevron: true,
              onTap: _importing ? null : () => _pickCustomFont(app),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // 4. Global Component Corner Roundness
        StudioGroupedSection(
          title: '组件圆滑度',
          footer: '统一控制所有按钮、搜索框、弹窗、卡片、气泡与悬浮面板的圆角弧度。',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: tokens.tonalFill,
                        borderRadius: BorderRadius.circular(tokens.r(9)),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            LucideIcons.search,
                            size: 14,
                            color: tokens.mutedForeground,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '搜索框预览',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.mutedForeground,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: tokens.primary,
                      borderRadius: BorderRadius.circular(tokens.r(8)),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '按钮',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.primaryForeground,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    width: 48,
                    height: 36,
                    decoration: BoxDecoration(
                      color: tokens.card,
                      borderRadius: BorderRadius.circular(tokens.r(12)),
                      border: Border.all(color: tokens.border),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '卡片',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _SliderSettingRow(
              icon: LucideIcons.squareRoundCorner,
              title: '全局圆角倍率',
              valueLabel: '${pers.radiusScale.toStringAsFixed(2)}×',
              value: pers.radiusScale,
              min: 0.0,
              max: 2.0,
              divisions: 20,
              onChanged: (v) => app.updatePersonalization(
                pers.copyWith(radiusScale: v),
              ),
              presets: const [
                ('直角', 0.0),
                ('微圆', 0.5),
                ('标准', 1.0),
                ('圆润', 1.4),
                ('极润', 1.9),
              ],
            ),
          ],
        ),
        const SizedBox(height: 18),

        StudioGroupedSection(
          children: [
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.rotateCcw,
                size: 18,
                color: tokens.destructive,
              ),
              title: '恢复默认个性化外观',
              destructive: true,
              onTap: () async {
                await app.resetPersonalization();
                if (mounted) _toast('已恢复默认个性化外观');
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _SliderSettingRow extends StatelessWidget {
  const _SliderSettingRow({
    required this.icon,
    required this.title,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.presets = const [],
  });

  final IconData icon;
  final String title;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final List<(String, double)> presets;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: iconInk),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    color: tokens.foreground,
                  ),
                ),
              ),
              Text(
                valueLabel,
                style: TextStyle(
                  fontSize: 12.5,
                  fontFamily: 'monospace',
                  color: tokens.mutedForeground,
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: tokens.primary,
              inactiveTrackColor: tokens.tonalHover,
              thumbColor: tokens.primary,
              overlayColor: tokens.primary.withValues(alpha: 0.12),
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.5),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
          if (presets.isNotEmpty) ...[
            const SizedBox(height: 2),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (label, target) in presets)
                  GestureDetector(
                    onTap: () => onChanged(target),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: (value - target).abs() < 0.025
                            ? tokens.primary.withValues(alpha: 0.14)
                            : tokens.tonalFill,
                        borderRadius: BorderRadius.circular(tokens.r(7)),
                        border: (value - target).abs() < 0.025
                            ? Border.all(
                                color: tokens.primary.withValues(alpha: 0.5),
                              )
                            : null,
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: (value - target).abs() < 0.025
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: (value - target).abs() < 0.025
                              ? tokens.primary
                              : tokens.mutedForeground,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Interactive 2D HSV Color Picker sub-page (Saturation/Value square + Hue
/// rainbow bar + Hex `#RRGGBB` input + live preview).
class _HsvColorPickerPage extends StatefulWidget {
  const _HsvColorPickerPage({
    required this.initialColor,
    required this.onApply,
  });

  final Color initialColor;
  final ValueChanged<Color> onApply;

  @override
  State<_HsvColorPickerPage> createState() => _HsvColorPickerPageState();
}

class _HsvColorPickerPageState extends State<_HsvColorPickerPage> {
  late HSVColor _hsv;
  late TextEditingController _hexCtrl;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initialColor);
    _hexCtrl = TextEditingController(text: _formatHex(widget.initialColor));
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  String _formatHex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  void _updateHsv(HSVColor next) {
    setState(() {
      _hsv = next;
      _hexCtrl.text = _formatHex(next.toColor());
    });
    widget.onApply(next.toColor());
  }

  void _applyHexInput(String raw) {
    final cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final parsed = int.tryParse(cleaned, radix: 16);
      if (parsed != null) {
        final col = Color(0xFF000000 | parsed);
        setState(() => _hsv = HSVColor.fromColor(col));
        widget.onApply(col);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final currentColor = _hsv.toColor();

    return StudioGroupedSection(
      title: '自由调色板',
      footer: '拖动色盘或色相条即可实时预览全局主题强调色，也可直接输入 6 位十六进制色值。',
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 2D Saturation / Value plane
              LayoutBuilder(
                builder: (ctx, box) {
                  const h = 190.0;
                  final w = box.maxWidth;
                  void pickSv(Offset pos) {
                    final s = (pos.dx / w).clamp(0.0, 1.0);
                    final v = 1.0 - (pos.dy / h).clamp(0.0, 1.0);
                    _updateHsv(_hsv.withSaturation(s).withValue(v));
                  }

                  return GestureDetector(
                    onPanDown: (d) => pickSv(d.localPosition),
                    onPanUpdate: (d) => pickSv(d.localPosition),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(tokens.r(10)),
                      child: SizedBox(
                        width: w,
                        height: h,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(
                              color: HSVColor.fromAHSV(1, _hsv.hue, 1, 1)
                                  .toColor(),
                            ),
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [Colors.white, Colors.transparent],
                                ),
                              ),
                            ),
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Colors.transparent, Colors.black],
                                ),
                              ),
                            ),
                            Positioned(
                              left: (_hsv.saturation * w - 9).clamp(0, w - 18),
                              top: ((1.0 - _hsv.value) * h - 9)
                                  .clamp(0, h - 18),
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: currentColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          Colors.black.withValues(alpha: 0.35),
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),

              // Hue rainbow slider
              LayoutBuilder(
                builder: (ctx, box) {
                  final w = box.maxWidth;
                  void pickHue(double dx) {
                    final hue = ((dx / w).clamp(0.0, 1.0)) * 360.0;
                    _updateHsv(_hsv.withHue(hue.clamp(0.0, 359.9)));
                  }

                  return GestureDetector(
                    onPanDown: (d) => pickHue(d.localPosition.dx),
                    onPanUpdate: (d) => pickHue(d.localPosition.dx),
                    child: SizedBox(
                      height: 22,
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          Container(
                            height: 14,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              gradient: const LinearGradient(
                                colors: [
                                  Color(0xFFFF0000),
                                  Color(0xFFFFFF00),
                                  Color(0xFF00FF00),
                                  Color(0xFF00FFFF),
                                  Color(0xFF0000FF),
                                  Color(0xFFFF00FF),
                                  Color(0xFFFF0000),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            left: ((_hsv.hue / 360.0) * w - 9).clamp(0, w - 18),
                            child: Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                color: HSVColor.fromAHSV(1, _hsv.hue, 1, 1)
                                    .toColor(),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.28),
                                    blurRadius: 4,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),

              // Live color preview + Hex text field
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: currentColor,
                      borderRadius: BorderRadius.circular(tokens.r(10)),
                      border: Border.all(color: tokens.hairline),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _hexCtrl,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontFamily: 'monospace',
                        color: tokens.foreground,
                      ),
                      decoration: InputDecoration(
                        hintText: '#5250F5',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      onChanged: _applyHexInput,
                      onSubmitted: _applyHexInput,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
