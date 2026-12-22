import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/v2_ui.dart';

String _text(dynamic value) => '${value ?? ''}'.trim();

List<String> _texts(dynamic value) => [
      if (value is List)
        for (final item in value)
          if (_text(item).isNotEmpty) _text(item),
    ];

/// Lua modules keep their folder in `name` and their display name in `title`.
String moduleTitle(Map<String, dynamic> item) {
  for (final key in const ['title', 'name', 'filename', 'file']) {
    if (_text(item[key]).isNotEmpty) return _text(item[key]);
  }
  return '—';
}

/// Command triggers of a plugin: `(trigger, kind)`, kind only for Lua.
List<(String, String)> moduleCommands(Map<String, dynamic> item) {
  final raw = item['commandList'] is List ? item['commandList'] : item['commands'];
  return [
    if (raw is List)
      for (final c in raw)
        if (c is Map && _text(c['trigger']).isNotEmpty)
          (_text(c['trigger']), _text(c['kind']))
        else if (c is String && c.trim().isNotEmpty)
          (c.trim(), ''),
  ];
}

bool moduleSuperseded(Map<String, dynamic> item) => item['superseded'] == true;

/// The state badge of a plugin row: an older copy that a newer one replaces, or
/// a plugin that provides a rule system.
Widget? moduleBadge(BuildContext context, Map<String, dynamic> item) {
  if (moduleSuperseded(item)) {
    return V2Badge(
      label: context.tr('modules.superseded', {'v': _text(item['supersededBy'])}),
      variant: V2BadgeVariant.neutral,
    );
  }
  if (item['ruleCompat'] == true) {
    return V2Badge(
      label: context.tr('modules.rule_compat'),
      variant: V2BadgeVariant.info,
    );
  }
  if (item['builtin'] == true) {
    return V2Badge(
      label: context.tr('common.builtin'),
      variant: V2BadgeVariant.info,
    );
  }
  return null;
}

/// Source, compatibility, commands and help entries of a plugin.
class ModuleInfoSections extends StatelessWidget {
  const ModuleInfoSections({super.key, required this.item, required this.isJs});

  final Map<String, dynamic> item;
  final bool isJs;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final homepage = _text(item['homepage']);
    final home = Uri.tryParse(homepage);
    final updateUrl = _text(item['updateUrl']);
    final warnings = _texts(item['compatibilityWarnings']);
    final commands = moduleCommands(item);
    final help = _texts(item['helpTopics']);
    final info = <Widget>[
      StudioGroupedRow(
        title: context.tr('modules.detail_lang'),
        value: _text(item['lang']).isEmpty
            ? (isJs ? 'JS' : 'LUA')
            : _text(item['lang']).toUpperCase(),
      ),
      if (_text(item['license']).isNotEmpty)
        StudioGroupedRow(
          title: context.tr('modules.detail_license'),
          value: _text(item['license']),
        ),
      if (homepage.isNotEmpty)
        StudioGroupedRow(
          title: context.tr('modules.detail_homepage'),
          value: homepage,
          trailingIcon: LucideIcons.externalLink,
          onTap: home != null && const {'http', 'https'}.contains(home.scheme)
              ? () => launchUrl(home, mode: LaunchMode.externalApplication)
              : null,
        ),
      if (updateUrl.isNotEmpty)
        StudioGroupedRow(
          title: context.tr('modules.detail_update_url'),
          value: updateUrl,
          valueMono: true,
        ),
    ];
    Widget chips(List<String> labels) => Padding(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final label in labels.take(200))
                V2Badge(label: label, variant: V2BadgeVariant.neutral),
              if (labels.length > 200)
                Text(
                  '+${labels.length - 200}',
                  style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
                ),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        StudioGroupedSection(children: info),
        if (warnings.isNotEmpty) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: context.tr('modules.detail_compatibility'),
            children: [
              for (final warning in warnings)
                StudioGroupedRow(
                  leading: Icon(
                    LucideIcons.triangleAlert,
                    size: 17,
                    color: tokens.warning,
                  ),
                  title: warning,
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: '${context.tr('modules.detail_commands')} (${commands.length})',
          footer: !isJs && commands.isNotEmpty
              ? context.tr('luamod.cmd_hint')
              : null,
          children: [
            if (commands.isEmpty)
              StudioGroupedRow(title: context.tr('modules.detail_no_commands'))
            else if (isJs)
              chips([for (final c in commands) c.$1])
            else
              for (final (trigger, kind) in commands)
                StudioGroupedRow(
                  title: trigger,
                  value: const {'cmd', 'key', 'search'}.contains(kind)
                      ? context.tr('luamod.kind_$kind')
                      : kind,
                ),
          ],
        ),
        if (help.isNotEmpty) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: '${context.tr('luamod.help_topics')} (${help.length})',
            footer: context.tr('luamod.help_hint'),
            children: [chips(help)],
          ),
        ],
      ],
    );
  }
}

/// One `(ext, key, type, default, description, value, options)` plugin setting.
typedef PluginConfigItem = Map<String, dynamic>;

/// The form shows a list setting one entry per line; the core stores JSON.
String pluginConfigToText(PluginConfigItem config) {
  final value = '${config['value'] ?? ''}';
  if (config['type'] != 'template') return value;
  try {
    final list = jsonDecode(value.isEmpty ? '[]' : value);
    if (list is List) return list.join('\n');
  } catch (_) {}
  return value;
}

String pluginConfigFromText(PluginConfigItem config, String text) =>
    config['type'] == 'template'
        ? jsonEncode([
            for (final line in text.split('\n'))
              if (line.isNotEmpty) line,
          ])
        : text;

/// Typed form for the settings a JS plugin registers.
class PluginConfigPage extends StatefulWidget {
  const PluginConfigPage({super.key, required this.configs, required this.onSave});

  final List<PluginConfigItem> configs;

  /// Receives the changed items as `{ext, key, value}`.
  final Future<void> Function(List<Map<String, dynamic>> items) onSave;

  @override
  State<PluginConfigPage> createState() => _PluginConfigPageState();
}

class _PluginConfigPageState extends State<PluginConfigPage> {
  late final List<TextEditingController> _values = [
    for (final c in widget.configs)
      TextEditingController(text: pluginConfigToText(c)),
  ];
  late List<String> _saved = [for (final v in _values) v.text];
  bool _saving = false;

  bool get _dirty {
    for (var i = 0; i < _values.length; i++) {
      if (_values[i].text != _saved[i]) return true;
    }
    return false;
  }

  @override
  void dispose() {
    for (final v in _values) {
      v.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final sent = [for (final v in _values) v.text];
    setState(() => _saving = true);
    String message;
    try {
      await widget.onSave([
        for (var i = 0; i < sent.length; i++)
          if (sent[i] != _saved[i])
            {
              'ext': widget.configs[i]['ext'],
              'key': widget.configs[i]['key'],
              'value': pluginConfigFromText(widget.configs[i], sent[i]),
            },
      ]);
      _saved = sent;
      message = appTr('modules.config_saved');
    } catch (e) {
      message = appTr('app_native.ui.modules_rules_decks.s090', {'p0': '$e'});
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _field(BuildContext context, int i) {
    final tokens = AppTokens.of(context);
    final config = widget.configs[i];
    final value = _values[i];
    final type = _text(config['type']);
    final options = _texts(config['options']);
    final key = ValueKey('plugin-config-${config['key']}');
    void set(String text) => setState(() => value.text = text);
    final Widget? trailing = switch (type) {
      'bool' => V2Switch(
          key: key,
          value: value.text == '1' || value.text == 'true',
          onChanged: (v) => set(v ? '1' : '0'),
        ),
      'option' when options.isNotEmpty => SizedBox(
          width: 180,
          child: V2Select<String>(
            key: key,
            value: value.text,
            options: [
              for (final o in {...options, value.text})
                V2SelectOption(value: o, label: o),
            ],
            onChanged: set,
          ),
        ),
      _ => null,
    };
    final description = _text(config['description']);
    final label = '${config['key'] ?? ''}';
    if (trailing != null) {
      return StudioGroupedRow(
        title: label,
        subtitle: description.isEmpty ? null : description,
        trailing: trailing,
      );
    }
    final number = type == 'int' || type == 'float';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: TextStyle(fontSize: 14, color: tokens.foreground)),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              description,
              style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
            ),
          ],
          const SizedBox(height: 8),
          TextField(
            key: key,
            controller: value,
            minLines: type == 'template' ? 4 : 1,
            maxLines: type == 'template' ? 12 : (number ? 1 : 6),
            keyboardType: number
                ? const TextInputType.numberWithOptions(
                    signed: true,
                    decimal: true,
                  )
                : null,
            style: studioCompactInputStyle(
              fontSize: 13.5,
              color: tokens.foreground,
            ),
            decoration: InputDecoration(
              hintText: type == 'template'
                  ? context.tr('modules.template_hint')
                  : '${config['default'] ?? ''}',
              errorText: number &&
                      value.text.trim().isNotEmpty &&
                      num.tryParse(value.text.trim()) == null
                  ? context.tr('app_native.modules.number_required')
                  : null,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );
  }

  bool get _valid {
    for (var i = 0; i < _values.length; i++) {
      final text = _values[i].text.trim();
      final type = widget.configs[i]['type'];
      if (type == 'int' && text.isNotEmpty && int.tryParse(text) == null) {
        return false;
      }
      if (type == 'float' && text.isNotEmpty && num.tryParse(text) == null) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.configs.isEmpty) {
      return V2EmptyState(
        icon: LucideIcons.slidersHorizontal,
        title: context.tr('common.empty'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          footer: context.tr('modules.config_desc'),
          children: [
            for (var i = 0; i < widget.configs.length; i++) _field(context, i),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          key: const ValueKey('plugin-config-save'),
          label: context.tr('common.save'),
          icon: LucideIcons.save,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving || !_dirty || !_valid ? null : _save,
        ),
      ],
    );
  }
}

/// Data a JS plugin has stored: view, export as JSON, clear.
class PluginStoragePage extends StatefulWidget {
  const PluginStoragePage({super.key, required this.name, required this.file});

  final String name;
  final String file;

  @override
  State<PluginStoragePage> createState() => _PluginStoragePageState();
}

class _PluginStoragePageState extends State<PluginStoragePage> {
  List<Map<String, dynamic>>? _entries;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await context.read<AppState>().api.getJson(
            '/api/plugins/js/storage?file=${Uri.encodeQueryComponent(widget.file)}',
          );
      final list = raw is Map ? raw['entries'] : null;
      if (!mounted) return;
      setState(() {
        _error = null;
        _entries = [
          if (list is List)
            for (final e in list)
              if (e is Map) Map<String, dynamic>.from(e),
        ];
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _clear() async {
    final ok = await showDestructiveConfirm(
      context,
      title: context.tr('modules.storage_clear'),
      message: widget.name,
      confirmLabel: context.tr('modules.storage_clear_confirm'),
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await context.read<AppState>().api.postJson(
        '/api/plugins/js/storage/clear',
        body: {'file': widget.file, 'filename': widget.file},
      );
      messenger.showSnackBar(SnackBar(
        content: Text(appTr('modules.storage_cleared', {
          'n': '${r is Map ? r['removed'] ?? 0 : 0}',
        })),
      ));
      await _load();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    if (_error != null) {
      return V2EmptyState(
        icon: LucideIcons.circleAlert,
        title: context.tr('app_native.ui.modules_rules_decks.s094', {
          'p0': _error!,
        }),
      );
    }
    if (entries == null) return const StudioDelayedSpinner();
    if (entries.isEmpty) {
      return V2EmptyState(
        icon: LucideIcons.database,
        title: context.tr('modules.storage_empty'),
      );
    }
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: '${context.tr('modules.storage_title')} (${entries.length})',
          children: [
            for (final e in entries)
              StudioGroupedRow(
                title: '${e['key'] ?? e['fullKey'] ?? ''}',
                value: '${e['value'] ?? ''}',
                valueMono: true,
              ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          children: [
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.download,
                size: 18,
                color: tokens.foreground.withValues(alpha: 0.82),
              ),
              title: context.tr('modules.storage_export'),
              onTap: () => saveDownloadedBytes(
                context,
                filename: '${widget.name}-storage.json',
                bytes: utf8.encode(
                  const JsonEncoder.withIndent('  ').convert({
                    for (final e in entries)
                      '${e['fullKey'] ?? e['key'] ?? ''}': e['value'],
                  }),
                ),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.trash2,
                size: 18,
                color: tokens.destructive,
              ),
              title: context.tr('modules.storage_clear'),
              destructive: true,
              onTap: _clear,
            ),
          ],
        ),
      ],
    );
  }
}
