import 'dart:io';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../platform/desktop_shell.dart';
import '../skin/skin_pack.dart';
import '../skin/skin_store.dart';
import '../skin/skin_theme.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../theme/personalization.dart';
import '../utils/local_file_io.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/theme_switch.dart';
import '../widgets/v2_ui.dart';
import '../l10n/app_localizations.dart';

/// Rich Personalization control sections embedded in Settings -> 界面设置:
/// - Skin (the look of buttons, cards, menus and other controls)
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
  late final Future<List<Skin>> _builtinSkins = builtinSkins();
  List<Skin> _importedSkins = const [];

  @override
  void initState() {
    super.initState();
    _reloadSkins();
  }

  Future<void> _reloadSkins() async {
    final list = await context.read<AppState>().skins.list().catchError((Object _) => const <Skin>[]);
    if (mounted) setState(() => _importedSkins = list);
  }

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
      return context.tr('app_native.ui.personalization_settings.s001', {'p0': cfg.customFontName});
    }
    return switch (cfg.fontPreset) {
      'system' => context.tr('app_native.ui.personalization_settings.s002'),
      'serif' => context.tr('app_native.ui.personalization_settings.s003'),
      'mono' => context.tr('app_native.ui.personalization_settings.s004'),
      _ => context.tr('app_native.ui.personalization_settings.s005'),
    };
  }

  Future<void> _pickWallpaper(AppState app) async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('app_native.ui.personalization_settings.s006'),
      extensions: const ['png', 'jpg', 'jpeg', 'webp'],
    );
    if (picked == null || !mounted) return;
    setState(() => _importing = true);
    try {
      await app.importWallpaper(
        filename: picked.name,
        bytes: picked.bytes,
      );
      if (mounted) _toast(context.tr('app_native.ui.personalization_settings.s007', {'p0': picked.name}));
    } catch (e) {
      if (mounted) _toast(context.tr('app_native.ui.personalization_settings.s008', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _pickCustomFont(AppState app) async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('app_native.ui.personalization_settings.s009'),
      extensions: const ['ttf', 'otf'],
    );
    if (picked == null || !mounted) return;
    setState(() => _importing = true);
    try {
      await app.importCustomFont(
        filename: picked.name,
        bytes: picked.bytes,
      );
      if (mounted) _toast(context.tr('app_native.ui.personalization_settings.s010', {'p0': picked.name}));
    } catch (e) {
      if (mounted) _toast(context.tr('app_native.ui.personalization_settings.s011', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _selectSkin(AppState app, String id) async {
    try {
      await app.setSkin(id);
    } catch (e) {
      debugPrint('Skin $id not loaded: $e');
      if (mounted) _toast(context.tr('common.load_fail'));
    }
  }

  String _skinName(Skin skin, String language) =>
      skin.name[language] ?? skin.name['zh-Hans'] ?? skin.name.values.first;

  Future<void> _importSkin(AppState app) async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('app_native.ui.personalization_settings.skin_import'),
      extensions: const ['zip', 'json'],
    );
    if (picked == null || !mounted) return;
    setState(() => _importing = true);
    try {
      final pack = await openSkinPack(picked.bytes);
      if (!mounted) return;
      final skin = pack.skin, name = _skinName(skin, app.languageCode);
      final existing = _importedSkins.where((item) => item.id == skin.id).firstOrNull;
      final about = skin.description[app.languageCode] ?? skin.description['zh-Hans'] ?? skin.description.values.firstOrNull;
      final confirmed = await showConfirmDialog(
        context,
        title: context.tr('skin_editor.import_title', {'name': name}),
        message: [
          [
            if (skin.author.isNotEmpty) context.tr('skin_editor.by', {'author': skin.author}),
            if (skin.version.isNotEmpty) context.tr('skin_editor.version', {'version': skin.version}),
          ].join(' · '),
          about ?? '',
          if (existing != null) context.tr('skin_editor.import_replace', {'name': _skinName(existing, app.languageCode)}),
          if (pack.issues.isNotEmpty) context.tr('skin_editor.import_issues', {'count': '${pack.issues.length}'}),
          if (pack.hasCss) context.tr('app_native.ui.personalization_settings.skin_css'),
        ].where((line) => line.isNotEmpty).join('\n\n'),
        confirmLabel: context.tr('skin_editor.import_use'),
      );
      if (!confirmed) return;
      await app.skins.save(pack);
      await _reloadSkins();
      await app.setSkin('$userSkinPrefix${skin.id}');
    } on SkinPackException catch (e) {
      if (!mounted) return;
      final detail = joinSentences(e.issues.map((issue) => context.tr('skin_editor.${skinIssueKey(issue.code)}')));
      _toast(context.tr('skin_editor.pack_${e.problem}', {'detail': detail.isEmpty ? e.detail : detail}));
    } catch (e) {
      debugPrint('Skin import failed: $e');
      if (mounted) _toast(context.tr('common.operation_fail'));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _exportSkin(AppState app, Skin skin) async {
    try {
      final bytes = await app.skins.read(skin.id);
      if (!mounted) return;
      final version = skin.version.replaceAll(RegExp('[^A-Za-z0-9._-]+'), '_');
      await saveDownloadedBytes(context, filename: '${skin.id}${version.isEmpty ? '' : '-$version'}.zip', bytes: bytes);
    } catch (e) {
      debugPrint('Skin export failed: $e');
      if (mounted) _toast(context.tr('common.operation_fail'));
    }
  }

  Future<void> _deleteSkin(AppState app, Skin skin) async {
    final confirmed = await showDestructiveConfirm(
      context,
      title: context.tr('skin_editor.delete_title', {'name': _skinName(skin, app.languageCode)}),
      message: context.tr('app_native.ui.personalization_settings.skin_delete_desc'),
      confirmLabel: context.tr('common.delete'),
    );
    if (!confirmed) return;
    try {
      await app.setSkin('');
      await app.skins.remove(skin.id);
      await _reloadSkins();
    } catch (e) {
      debugPrint('Skin delete failed: $e');
      if (mounted) _toast(context.tr('common.delete_fail'));
    }
  }

  Widget _skinSection(AppState app) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final mode = dark ? ThemeMode.dark : ThemeMode.light;
    final tokens = AppTokens.of(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final current = app.skin;
    Widget card(Skin skin, String id) => StudioThemePreviewCard(
          mode: LoadedSkin(skin).lockedMode ?? mode,
          label: _skinName(skin, app.languageCode),
          skin: skin,
          selected: current?.id == id,
          onTap: () => _selectSkin(app, id),
        );
    return StudioGroupedSection(
      title: context.tr('skin.title'),
      footer: context.tr('app_native.ui.personalization_settings.skin_desc'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          child: FutureBuilder<List<Skin>>(
            future: _builtinSkins,
            builder: (context, skins) => Wrap(
              alignment: WrapAlignment.center,
              spacing: 24,
              runSpacing: 14,
              children: [
                StudioThemePreviewCard(
                  mode: mode,
                  label: context.tr('common.default'),
                  radiusScale: app.personalization.radiusScale,
                  selected: app.skin == null,
                  onTap: () => _selectSkin(app, ''),
                ),
                for (final skin in skins.data ?? const <Skin>[]) card(skin, skin.id),
                for (final skin in _importedSkins) card(skin, '$userSkinPrefix${skin.id}'),
              ],
            ),
          ),
        ),
        if (skinMotionToggle(context, app) case final motion?)
          StudioGroupedRow(
            leading: Icon(motion.icon, size: 19, color: iconInk),
            title: motion.label,
            onTap: motion.toggle,
          )
        else if (current != null && SkinTheme.moves(current.skin))
          StudioGroupedRow(
            title: context.tr('skin.motion_reduced'),
            titleMaxLines: 3,
            titleColor: tokens.mutedForeground,
          ),
        StudioGroupedRow(
          leading: Icon(LucideIcons.upload, size: 19, color: tokens.primary),
          title: context.tr('app_native.ui.personalization_settings.skin_import'),
          titleColor: tokens.primary,
          value: '.zip',
          showChevron: true,
          onTap: _importing ? null : () => _importSkin(app),
        ),
        if (current != null && current.imported) ...[
          StudioGroupedRow(
            leading: Icon(LucideIcons.download, size: 19, color: iconInk),
            title: context.tr('app_native.ui.personalization_settings.skin_export', {'p0': _skinName(current.skin, app.languageCode)}),
            showChevron: true,
            onTap: () => _exportSkin(app, current.skin),
          ),
          StudioGroupedRow(
            leading: Icon(LucideIcons.trash2, size: 18, color: tokens.destructive),
            title: context.tr('app_native.ui.personalization_settings.skin_delete', {'p0': _skinName(current.skin, app.languageCode)}),
            destructive: true,
            onTap: () => _deleteSkin(app, current.skin),
          ),
        ],
      ],
    );
  }

  /// Settings that the active skin decides are shown but cannot be changed.
  Widget _unlessSkinned(AppState app, Widget child) => IgnorePointer(
        ignoring: app.skin != null,
        child: ExcludeFocus(
          excluding: app.skin != null,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: app.skin != null ? 0.38 : 1,
            child: child,
          ),
        ),
      );

  void _openColorPickerPage(BuildContext ctx, AppState app) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: context.tr('app_native.ui.personalization_settings.s012'),
      builder: (_) => HsvColorPickerPage(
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
      title: context.tr('app_native.ui.personalization_settings.s013'),
      builder: (_) => StudioSettingsChoicePage<String>(
        sectionTitle: context.tr('app_native.ui.personalization_settings.s014'),
        selectedValue: pers.fontPreset,
        options: [
          StudioChoiceOption(
            value: 'builtin',
            label: context.tr('app_native.ui.personalization_settings.s005'),
            subtitle: context.tr('app_native.ui.personalization_settings.s015'),
          ),
          StudioChoiceOption(
            value: 'system',
            label: context.tr('app_native.ui.personalization_settings.s002'),
            subtitle: context.tr('app_native.ui.personalization_settings.s016'),
          ),
          StudioChoiceOption(
            value: 'serif',
            label: context.tr('app_native.ui.personalization_settings.s003'),
            subtitle: context.tr('app_native.ui.personalization_settings.s017'),
          ),
          StudioChoiceOption(
            value: 'mono',
            label: context.tr('app_native.ui.personalization_settings.s004'),
            subtitle: context.tr('app_native.ui.personalization_settings.s018'),
          ),
          if (pers.customFontFamily.isNotEmpty &&
              pers.customFontPath.isNotEmpty)
            StudioChoiceOption(
              value: 'custom',
              label:
                  context.tr('app_native.ui.personalization_settings.s001', {'p0': pers.customFontName.isEmpty ? context.tr('app_native.ui.personalization_settings.f01') : pers.customFontName}),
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
    final skinNote = app.skin == null
        ? null
        : context.tr('app_native.ui.personalization_settings.skin_owned');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _skinSection(app),
        const SizedBox(height: 18),
        StudioGroupedSection(
          title: context.tr('app_native.ui.personalization_settings.s019'),
          footer: skinNote,
          children: [
            _unlessSkinned(app, Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        context.tr('app_native.ui.personalization_settings.s021'),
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
            )),
            _unlessSkinned(app, StudioGroupedRow(
              leading: Icon(LucideIcons.palette, size: 19, color: iconInk),
              title: context.tr('app_native.ui.personalization_settings.s012'),
              value: _colorHex(pers.accentColor),
              valueMono: true,
              showChevron: true,
              onTap: () => _openColorPickerPage(context, app),
            )),
          ],
        ),
        const SizedBox(height: 18),

        // 2. Background Wallpaper
        StudioGroupedSection(
          title: context.tr('app_native.ui.personalization_settings.s024'),
          footer: context.tr('app_native.ui.personalization_settings.s025'),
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
                              context.tr('app_native.ui.personalization_settings.s026', {'p0': '${(pers.wallpaperOpacity * 100).round()}', 'p1': '${pers.wallpaperBlur.round()}'}),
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
              title: pers.hasWallpaper ? context.tr('app_native.ui.personalization_settings.s027') : context.tr('app_native.ui.personalization_settings.s006'),
              value: pers.hasWallpaper ? context.tr('common.enabled') : context.tr('common.not_set'),
              showChevron: true,
              onTap: _importing ? null : () => _pickWallpaper(app),
            ),
            if (pers.hasWallpaper) ...[
              _SliderSettingRow(
                icon: LucideIcons.eye,
                title: context.tr('app_native.ui.personalization_settings.s029'),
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
                title: context.tr('app_native.ui.personalization_settings.s030'),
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
                title: context.tr('app_native.ui.personalization_settings.s031'),
                destructive: true,
                onTap: () => app.clearWallpaper(),
              ),
            ],
          ],
        ),
        const SizedBox(height: 18),

        // 3. Font Size & Font Family (with Custom Font Upload)
        StudioGroupedSection(
          title: context.tr('app_native.ui.personalization_settings.s032'),
          footer: context.tr('app_native.ui.personalization_settings.s033'),
          children: [
            _SliderSettingRow(
              icon: LucideIcons.aLargeSmall,
              title: context.tr('app_native.ui.personalization_settings.s034'),
              valueLabel: '${(pers.fontScale * 100).round()}%',
              value: pers.fontScale,
              min: 0.85,
              max: 1.30,
              divisions: 18,
              onChanged: (v) => app.updatePersonalization(
                pers.copyWith(fontScale: v),
              ),
              presets: [
                (context.tr('app_native.ui.personalization_settings.s035'), 0.95),
                (context.tr('app_native.ui.personalization_settings.s036'), 1.00),
                (context.tr('app_native.ui.personalization_settings.s037'), 1.06),
                (context.tr('app_native.ui.personalization_settings.s038'), 1.15),
                (context.tr('app_native.ui.personalization_settings.s039'), 1.25),
              ],
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.type, size: 19, color: iconInk),
              title: context.tr('app_native.ui.personalization_settings.s013'),
              value: _fontDisplayLabel(pers),
              showChevron: true,
              onTap: () => _openFontPresetPage(context, app),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.upload, size: 19, color: tokens.primary),
              title: context.tr('app_native.ui.personalization_settings.s040'),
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

        StudioGroupedSection(
          footer: context.tr(
            'app_native.ui.personalization_settings.scroll_long_text_desc',
          ),
          children: [
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.moveHorizontal,
                size: 19,
                color: iconInk,
              ),
              title: context.tr(
                'app_native.ui.personalization_settings.scroll_long_text',
              ),
              onTap: () => app.updatePersonalization(
                pers.copyWith(scrollLongText: !pers.scrollLongText),
              ),
              trailing: V2Switch(
                value: pers.scrollLongText,
                onChanged: (on) => app.updatePersonalization(
                  pers.copyWith(scrollLongText: on),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // 4. Global Component Corner Roundness
        StudioGroupedSection(
          title: context.tr('app_native.ui.personalization_settings.s041'),
          footer: skinNote ??
              context.tr('app_native.ui.personalization_settings.s042'),
          children: [
            _unlessSkinned(app, Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: studioControlHeight,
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
                            context.tr('app_native.ui.personalization_settings.s043'),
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
                    height: studioControlHeight,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: tokens.primaryFill,
                      borderRadius: BorderRadius.circular(tokens.r(8)),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      context.tr('app_native.ui.personalization_settings.s044'),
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
                    height: studioControlHeight,
                    decoration: BoxDecoration(
                      color: tokens.card,
                      borderRadius: BorderRadius.circular(tokens.r(12)),
                      border: Border.all(color: tokens.border),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      context.tr('app_native.ui.personalization_settings.s045'),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
            )),
            _unlessSkinned(app, _SliderSettingRow(
              icon: LucideIcons.squareRoundCorner,
              title: context.tr('app_native.ui.personalization_settings.s046'),
              valueLabel: '${pers.radiusScale.toStringAsFixed(2)}×',
              value: pers.radiusScale,
              min: 0.0,
              max: 2.0,
              divisions: 20,
              onChanged: (v) => app.updatePersonalization(
                pers.copyWith(radiusScale: v),
              ),
              presets: [
                (context.tr('app_native.ui.personalization_settings.s047'), 0.0),
                (context.tr('app_native.ui.personalization_settings.s048'), 0.5),
                (context.tr('app_native.ui.personalization_settings.s036'), 1.0),
                (context.tr('app_native.ui.personalization_settings.s049'), 1.4),
                (context.tr('app_native.ui.personalization_settings.s050'), 1.9),
              ],
            )),
            if (DesktopShell.supported)
              _SliderSettingRow(
                icon: LucideIcons.squareRoundCorner,
                title: context.tr(
                  'app_native.ui.personalization_settings.window_radius',
                ),
                valueLabel: '${pers.windowRadiusScale.toStringAsFixed(2)}×',
                value: pers.windowRadiusScale,
                min: 0,
                max: 2,
                divisions: 20,
                onChanged: (v) => app.updatePersonalization(
                  pers.copyWith(windowRadiusScale: v),
                ),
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
              title: context.tr('app_native.ui.personalization_settings.s051'),
              destructive: true,
              onTap: () async {
                await app.resetPersonalization();
                if (mounted) _toast(appTr('app_native.ui.personalization_settings.s052'));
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
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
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
class HsvColorPickerPage extends StatefulWidget {
  const HsvColorPickerPage({
    super.key,
    required this.initialColor,
    required this.onApply,
    this.title,
    this.footer,
  });

  /// Default to the accent color copy; other color settings pass their own.
  final String? title;
  final String? footer;

  final Color initialColor;
  final ValueChanged<Color> onApply;

  @override
  State<HsvColorPickerPage> createState() => _HsvColorPickerPageState();
}

class _HsvColorPickerPageState extends State<HsvColorPickerPage> {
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
      title: widget.title ??
          context.tr('app_native.ui.personalization_settings.s053'),
      footer: widget.footer ??
          context.tr('app_native.ui.personalization_settings.s054'),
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
                      style: studioCompactInputStyle(fontSize: 13.5, color: tokens.foreground),
                      decoration: InputDecoration(
                        hintText: '#5250F5',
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
