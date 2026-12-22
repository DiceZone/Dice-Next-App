import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import '../widgets/v2_ui.dart';

/// Upload settings of one image host, as in the WebUI presets.
class ImageHostPreset {
  const ImageHostPreset(
    this.name, {
    this.url = '',
    required this.fileField,
    required this.resultPath,
    required this.placeholder,
  });

  final String name;
  final String url;
  final String fileField;
  final String resultPath;
  final String placeholder;
}

const imageHostPresets = {
  'imgbb': ImageHostPreset(
    'ImgBB',
    url: 'https://api.imgbb.com/1/upload',
    fileField: 'image',
    resultPath: 'data.url',
    placeholder: 'https://api.imgbb.com/1/upload',
  ),
  'lsky': ImageHostPreset(
    'Lsky Pro',
    fileField: 'file',
    resultPath: 'data.links.url',
    placeholder: 'https://your-imagehost/api/v1/upload',
  ),
  'chevereto': ImageHostPreset(
    'Chevereto',
    fileField: 'source',
    resultPath: 'image.url',
    placeholder: 'https://your-imagehost/api/1/upload',
  ),
};

/// `''` until a provider is chosen. A stored URL without a provider counts as
/// custom, so its fields are never replaced by a guess.
String imageHostProvider(Map<String, dynamic> host) {
  final provider = '${host['provider'] ?? ''}';
  if (provider == 'custom' || imageHostPresets.containsKey(provider)) {
    return provider;
  }
  return '${host['url'] ?? ''}'.isEmpty ? '' : 'custom';
}

/// Fills in the fields of [provider]. The key, headers and form fields of one
/// host never follow to another.
Map<String, dynamic> selectImageHostProvider(
  Map<String, dynamic> host,
  String provider,
) {
  if (provider == 'custom') {
    return {...host, 'provider': provider, 'api_key': ''};
  }
  final preset = imageHostPresets[provider];
  if (preset == null) return host;
  return {
    ...host,
    'provider': provider,
    'url': preset.url,
    'file_field': preset.fileField,
    'result_path': preset.resultPath,
    'api_key': '',
    'headers': <String>[],
    'extra_fields': <String, String>{},
  };
}

bool _isHttpUrl(String value) =>
    RegExp(r'^https?://[^/]+', caseSensitive: false).hasMatch(value);

bool imageHostReady(Map<String, dynamic> host) =>
    host['mode'] != 'generic' ||
    (imageHostProvider(host).isNotEmpty && _isHttpUrl('${host['url'] ?? ''}'));

/// Null when [text] is not a JSON object with string values.
Map<String, String>? parseImageHostFields(String text) {
  if (text.trim().isEmpty) return const {};
  try {
    final decoded = jsonDecode(text);
    if (decoded is! Map || decoded.values.any((v) => v is! String)) return null;
    return {for (final e in decoded.entries) '${e.key}': e.value as String};
  } on FormatException {
    return null;
  }
}

String imageHostModeLabel(BuildContext context, Map<String, dynamic> host) {
  final mode = '${host['mode'] ?? 'qq'}';
  if (mode != 'generic') return context.tr('settings.imghost_$mode');
  final provider = imageHostProvider(host);
  return imageHostPresets[provider]?.name ??
      context.tr('settings.imghost_generic');
}

/// Source of the picture links in session logs (`image_host`). A choice that
/// still needs an address stays on this page until the address is entered.
class ImageHostSettingsPage extends StatefulWidget {
  const ImageHostSettingsPage({
    super.key,
    required this.host,
    required this.onSave,
    this.onReset,
    this.resetLabel,
  });

  final Map<String, dynamic> host;
  final Future<void> Function(Map<String, dynamic> host) onSave;

  /// Set while the selected scope overrides the value it inherits.
  final Future<void> Function()? onReset;
  final String? resetLabel;

  @override
  State<ImageHostSettingsPage> createState() => _ImageHostSettingsPageState();
}

class _ImageHostSettingsPageState extends State<ImageHostSettingsPage> {
  late Map<String, dynamic> _host;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _host = _read(widget.host);
  }

  @override
  void didUpdateWidget(ImageHostSettingsPage old) {
    super.didUpdateWidget(old);
    if (jsonEncode(old.host) != jsonEncode(widget.host)) {
      _host = _read(widget.host);
    }
  }

  static Map<String, dynamic> _read(Map<String, dynamic> raw) {
    final host = {...raw};
    // The name an earlier App version wrote.
    host['provider'] ??= host.remove('preset');
    host.remove('preset');
    host['mode'] ??= 'qq';
    return host;
  }

  Future<void> _apply(Map<String, dynamic> next) async {
    setState(() => _host = next);
    if (!imageHostReady(next)) return;
    setState(() => _saving = true);
    try {
      await widget.onSave(next);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _text(String key) => '${_host[key] ?? ''}';

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final nav = StudioSettingsNavScope.maybeOf(context);
    final mode = _text('mode');
    final provider = imageHostProvider(_host);
    final preset = imageHostPresets[provider];
    final ready = imageHostReady(_host);

    Widget choice(String label, bool selected, VoidCallback onTap, {Key? key}) =>
        StudioGroupedRow(
          key: key,
          title: label,
          trailing: selected
              ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
              : const SizedBox(width: 18),
          onTap: _saving || selected ? null : onTap,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('settings.imghost_title'),
          footer: [
            context.tr('settings.imghost_desc'),
            if (mode == 'qq') context.tr('settings.imghost_qq_hint'),
          ].join('\n\n'),
          children: [
            for (final m in const ['qq', 'none', 'generic', 'local'])
              choice(
                context.tr('settings.imghost_$m'),
                mode == m,
                () => _apply({..._host, 'mode': m}),
                key: ValueKey('image-host-mode-$m'),
              ),
          ],
        ),
        if (mode == 'generic') ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: context.tr('settings.imghost_provider'),
            footer: context.tr('settings.imghost_generic_hint'),
            children: [
              for (final MapEntry(:key, :value) in imageHostPresets.entries)
                choice(
                  value.name,
                  provider == key,
                  () => _apply(selectImageHostProvider(_host, key)),
                  key: ValueKey('image-host-provider-$key'),
                ),
              choice(
                context.tr('common.custom'),
                provider == 'custom',
                () => _apply(selectImageHostProvider(_host, 'custom')),
                key: const ValueKey('image-host-provider-custom'),
              ),
            ],
          ),
          if (provider.isNotEmpty) ...[
            const SizedBox(height: 16),
            StudioGroupedSection(
              footer: ready ? null : context.tr('settings.imghost_url_required'),
              children: [
                StudioGroupedRow(
                  key: const ValueKey('image-host-url'),
                  title: context.tr('settings.imghost_url'),
                  value: _text('url').isEmpty
                      ? context.tr('common.empty')
                      : _text('url'),
                  valueMono: _text('url').isNotEmpty,
                  showChevron: true,
                  onTap: nav == null ? null : () => _editUpload(nav, preset),
                ),
                if (preset != null)
                  StudioGroupedRow(
                    title: context.tr('settings.imghost_api_key'),
                    value: _text('api_key').isEmpty
                        ? context.tr('common.empty')
                        : '••••••••',
                    showChevron: true,
                    onTap: nav == null ? null : () => _editUpload(nav, preset),
                  ),
                StudioGroupedRow(
                  key: const ValueKey('image-host-advanced'),
                  title: context.tr('settings.sec_network_system'),
                  value: '${_text('file_field')} · ${_text('result_path')}',
                  valueMono: true,
                  showChevron: true,
                  onTap: nav == null ? null : () => _editAdvanced(nav),
                ),
              ],
            ),
          ],
        ],
        if (mode == 'local') ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            footer: '${context.tr('settings.imghost_local_hint')}\n\n'
                '${context.tr('settings.imghost_local_warning')}',
            children: [
              StudioGroupedRow(
                key: const ValueKey('image-host-base'),
                title: context.tr('settings.imghost_base'),
                value: _text('public_base').isEmpty
                    ? context.tr('common.empty')
                    : _text('public_base'),
                valueMono: _text('public_base').isNotEmpty,
                showChevron: true,
                onTap: nav == null
                    ? null
                    : () => nav.openFormEditor(
                          context,
                          title: context.tr('settings.imghost_base'),
                          description: context.tr('settings.imghost_local_hint'),
                          saveLabel: context.tr('common.save'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'public_base',
                              label: context.tr('settings.imghost_base'),
                              initialValue: _text('public_base'),
                              hintText: 'https://your-domain.com',
                              monospace: true,
                              autofocus: true,
                            ),
                          ],
                          onSave: (v) => _apply({
                            ..._host,
                            'public_base': (v['public_base'] ?? '').trim(),
                          }),
                        ),
              ),
            ],
          ),
        ],
        if (widget.onReset case final reset?) ...[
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
                onTap: _saving ? null : reset,
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _editUpload(
    StudioSettingsNavScope nav,
    ImageHostPreset? preset,
  ) {
    return nav.openFormEditor(
      context,
      title: preset?.name ?? context.tr('common.custom'),
      saveLabel: context.tr('common.save'),
      fields: [
        StudioFormFieldSpec(
          key: 'url',
          label: context.tr('settings.imghost_url'),
          initialValue: _text('url'),
          hintText: preset?.placeholder ?? 'https://your-imagehost/api/upload',
          monospace: true,
          autofocus: true,
        ),
        if (preset != null)
          StudioFormFieldSpec(
            key: 'api_key',
            label: context.tr('settings.imghost_api_key'),
            initialValue: _text('api_key'),
            isSecret: true,
          ),
      ],
      validator: (v) => _isHttpUrl((v['url'] ?? '').trim())
          ? null
          : context.tr('settings.imghost_url_required'),
      onSave: (v) => _apply({
        ..._host,
        'provider': imageHostProvider(_host),
        'url': (v['url'] ?? '').trim(),
        if (v.containsKey('api_key')) 'api_key': v['api_key'],
      }),
    );
  }

  Future<void> _editAdvanced(StudioSettingsNavScope nav) {
    final headers = _host['headers'];
    final extra = _host['extra_fields'];
    return nav.openFormEditor(
      context,
      title: context.tr('settings.sec_network_system'),
      saveLabel: context.tr('common.save'),
      fields: [
        StudioFormFieldSpec(
          key: 'file_field',
          label: context.tr('settings.imghost_field'),
          initialValue: _text('file_field'),
          hintText: 'file',
          monospace: true,
        ),
        StudioFormFieldSpec(
          key: 'result_path',
          label: context.tr('settings.imghost_result'),
          initialValue: _text('result_path'),
          hintText: 'data.url',
          monospace: true,
        ),
        StudioFormFieldSpec(
          key: 'headers',
          label: context.tr('settings.imghost_headers'),
          initialValue: headers is List ? headers.join('\n') : '',
          hintText: 'Authorization: Bearer xxxx',
          monospace: true,
          maxLines: 4,
        ),
        StudioFormFieldSpec(
          key: 'extra_fields',
          label: context.tr('settings.imghost_extra_fields'),
          initialValue: extra is Map && extra.isNotEmpty
              ? const JsonEncoder.withIndent('  ').convert(extra)
              : '{}',
          monospace: true,
          maxLines: 5,
        ),
      ],
      validator: (v) => parseImageHostFields(v['extra_fields'] ?? '') == null
          ? context.tr('settings.imghost_extra_invalid')
          : null,
      onSave: (v) => _apply({
        ..._host,
        'file_field': (v['file_field'] ?? '').trim(),
        'result_path': (v['result_path'] ?? '').trim(),
        'headers': [
          for (final line in (v['headers'] ?? '').split('\n'))
            if (line.trim().isNotEmpty) line.trim(),
        ],
        'extra_fields': parseImageHostFields(v['extra_fields'] ?? '') ?? {},
      }),
    );
  }
}
