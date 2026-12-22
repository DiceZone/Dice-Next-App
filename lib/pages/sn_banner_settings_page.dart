import 'dart:async';
import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import '../widgets/v2_ui.dart';
import 'extensions/template_preview.dart';
import 'personalization_settings_view.dart';

/// Display formats the core accepts for `qq_sn_banner`, in WebUI order.
const snBannerStyles = ['small_red', 'quote', 'plain', 'custom', 'off'];
const snDefaultColor = '#E5484D';
const snDefaultTemplate = '> {sn}';
const snFormulaExample =
    r'$\scriptsize\textcolor{#E5484D}{\text{{sn_tex}}}$';
const snColorSwatches = [
  '#E5484D',
  '#F76B15',
  '#FFC53D',
  '#30A46C',
  '#12A594',
  '#0090FF',
  '#6E56CF',
  '#D6409F',
  '#8B8D98',
];

String normalizeSnStyle(Object? raw) {
  if (raw is bool) return raw ? 'small_red' : 'off';
  return snBannerStyles.contains(raw) ? raw as String : 'small_red';
}

/// The core only takes `#RRGGBB` and falls back to the default red.
String normalizeSnColor(Object? raw) =>
    raw is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(raw)
        ? raw.toUpperCase()
        : snDefaultColor;

bool validSnTemplate(String value) =>
    utf8.encode(value).length <= 2048 &&
    RegExp(r'\{sn(?:_tex)?\}').hasMatch(value);

Color _snColor(String hex) =>
    Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

/// QQ 官方 SN 状态行: format, color or custom Markdown, with a live preview.
class SnBannerSettingsPage extends StatefulWidget {
  const SnBannerSettingsPage({
    super.key,
    required this.values,
    required this.onSave,
    this.onReset,
    this.resetLabel,
  });

  /// Current `/api/system/global` values of the edited scope.
  final Map<String, dynamic> values;
  final Future<void> Function(Map<String, dynamic> values) onSave;

  /// Non-null when this scope overrides its parent.
  final Future<void> Function()? onReset;
  final String? resetLabel;

  @override
  State<SnBannerSettingsPage> createState() => _SnBannerSettingsPageState();
}

class _SnBannerSettingsPageState extends State<SnBannerSettingsPage> {
  late String _mode = normalizeSnStyle(widget.values['qq_sn_banner']);
  late String _color = normalizeSnColor(widget.values['qq_sn_color']);
  late String _savedTemplate = _templateOf(widget.values);
  late final _template = TextEditingController(text: _savedTemplate);
  Timer? _colorSave;
  bool _saving = false;

  static String _templateOf(Map<String, dynamic> values) {
    final raw = values['qq_sn_template'];
    return raw is String ? raw : snDefaultTemplate;
  }

  @override
  void didUpdateWidget(SnBannerSettingsPage old) {
    super.didUpdateWidget(old);
    if (_saving) return;
    _mode = normalizeSnStyle(widget.values['qq_sn_banner']);
    if (_colorSave == null) {
      _color = normalizeSnColor(widget.values['qq_sn_color']);
    }
    // Keep an unsaved draft; follow the core only when there is none.
    final next = _templateOf(widget.values);
    if (_template.text == _savedTemplate && next != _savedTemplate) {
      _template.text = next;
    }
    _savedTemplate = next;
  }

  @override
  void dispose() {
    if (_colorSave != null) {
      _colorSave!.cancel();
      unawaited(widget.onSave({'qq_sn_color': _color}));
    }
    _template.dispose();
    super.dispose();
  }

  Future<void> _save(Map<String, dynamic> values) async {
    setState(() => _saving = true);
    try {
      await widget.onSave(values);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _pickColor(String hex, {bool debounce = false}) {
    setState(() => _color = normalizeSnColor(hex));
    _colorSave?.cancel();
    if (!debounce) {
      _colorSave = null;
      unawaited(_save({'qq_sn_color': _color}));
      return;
    }
    _colorSave = Timer(const Duration(milliseconds: 500), () {
      _colorSave = null;
      unawaited(_save({'qq_sn_color': _color}));
    });
  }

  void _insert(String text) {
    final sel = _template.selection;
    final value = _template.text;
    final start = sel.isValid ? sel.start : value.length;
    final end = sel.isValid ? sel.end : value.length;
    _template.value = TextEditingValue(
      text: value.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final nav = StudioSettingsNavScope.maybeOf(context);
    final valid = validSnTemplate(_template.text);
    final dirty = _template.text != _savedTemplate;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('qq_sn.preview'),
          footer: context.tr('qq_sn.preview_hint'),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: SnBannerPreview(
                mode: _mode,
                color: _color,
                template: _template.text,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('qq_sn.mode'),
          footer: context.tr('qq_sn.fallback'),
          children: [
            for (final style in snBannerStyles)
              StudioGroupedRow(
                key: ValueKey('sn-banner-style-$style'),
                title: context.tr('qq_sn.$style'),
                trailing: _mode == style
                    ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                    : const SizedBox(width: 18),
                onTap: () {
                  if (_mode == style) return;
                  setState(() => _mode = style);
                  unawaited(_save({'qq_sn_banner': style}));
                },
              ),
          ],
        ),
        if (_mode == 'small_red') ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: context.tr('qq_sn.color'),
            footer: context.tr('app_native.sn.color_help'),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Semantics(
                  label: context.tr('qq_sn.color_swatches'),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final hex in snColorSwatches)
                        Semantics(
                          button: true,
                          selected: hex == _color,
                          label: hex,
                          child: InkWell(
                            key: ValueKey('sn-color-$hex'),
                            customBorder: const CircleBorder(),
                            onTap: () => _pickColor(hex),
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: _snColor(hex),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: hex == _color
                                      ? tokens.foreground
                                      : tokens.hairline,
                                  width: hex == _color ? 2 : 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              StudioGroupedRow(
                title: context.tr('qq_sn.color_hex'),
                value: _color,
                valueMono: true,
                showChevron: true,
                onTap: nav == null
                    ? null
                    : () => nav.pushPage(
                          title: context.tr('qq_sn.color'),
                          builder: (c) => HsvColorPickerPage(
                            initialColor: _snColor(_color),
                            title: c.tr('qq_sn.color'),
                            footer: c.tr('app_native.sn.color_help'),
                            onApply: (color) {
                              if (!mounted) return;
                              final rgb = color.toARGB32() & 0xFFFFFF;
                              _pickColor(
                                '#${rgb.toRadixString(16).padLeft(6, '0')}',
                                debounce: true,
                              );
                            },
                          ),
                        ),
              ),
            ],
          ),
        ],
        if (_mode == 'custom') ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: context.tr('qq_sn.template'),
            footer: context.tr('qq_sn.template_help'),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const ValueKey('sn-template-field'),
                      controller: _template,
                      minLines: 3,
                      maxLines: 8,
                      style: studioCompactInputStyle(
                        fontSize: 13.5,
                        color: tokens.foreground,
                      ),
                      decoration: InputDecoration(
                        errorText: valid ? null : context.tr('qq_sn.invalid'),
                        errorMaxLines: 3,
                        contentPadding: const EdgeInsets.all(12),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final token in const ['{sn}', '{sn_tex}'])
                          V2Button(
                            variant: V2ButtonVariant.outline,
                            size: V2ButtonSize.sm,
                            label: token,
                            onPressed: () => _insert(token),
                          ),
                        V2Button(
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.sm,
                          label: context.tr('qq_sn.example_quote'),
                          onPressed: () => setState(
                            () => _template.text = snDefaultTemplate,
                          ),
                        ),
                        V2Button(
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.sm,
                          label: context.tr('qq_sn.example_math'),
                          onPressed: () => setState(
                            () => _template.text = snFormulaExample,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Align(
                      alignment: Alignment.centerRight,
                      child: V2Button(
                        key: const ValueKey('sn-template-save'),
                        size: V2ButtonSize.md,
                        label: context.tr('common.save'),
                        onPressed: !valid || !dirty || _saving
                            ? null
                            : () => _save({'qq_sn_template': _template.text}),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
        if (widget.onReset != null) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.rotateCcw,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: widget.resetLabel ?? context.tr('settings.scope_reset'),
                destructive: true,
                onTap: () => unawaited(widget.onReset!()),
              ),
            ],
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 0),
          child: Text(
            '${context.tr('qq_sn.description')}\n${context.tr('qq_sn.help')}',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: tokens.mutedForeground,
            ),
          ),
        ),
      ],
    );
  }
}

/// Sample reply with the status line rendered the way each format looks in QQ.
class SnBannerPreview extends StatelessWidget {
  const SnBannerPreview({
    super.key,
    required this.mode,
    required this.color,
    required this.template,
  });

  final String mode;
  final String color;
  final String template;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final sample = context.tr('qq_sn.sample');
    final body = TextStyle(
      fontSize: 14,
      height: 1.45,
      color: tokens.foreground,
    );
    final status = switch (mode) {
      'small_red' => Text(
          sample,
          style: TextStyle(fontSize: 11, color: _snColor(color)),
        ),
      'quote' => Container(
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: tokens.mutedForeground.withValues(alpha: 0.4),
                width: 2,
              ),
            ),
          ),
          child: Text(
            sample,
            style: body.copyWith(color: tokens.mutedForeground),
          ),
        ),
      'plain' => Text(sample, style: body),
      'custom' => MarkdownPreview(
          text: template.replaceAll(RegExp(r'\{sn(?:_tex)?\}'), sample),
        ),
      _ => null,
    };
    return Column(
      key: const ValueKey('sn-banner-preview'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (status != null) ...[status, const SizedBox(height: 6)],
        Text(context.tr('qq_sn.sample_reply'), style: body),
      ],
    );
  }
}
