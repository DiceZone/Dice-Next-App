import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/v2_ui.dart';
import 'rule_pack_form.dart';

void _toast(BuildContext context, String text) {
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

List<String> _names(dynamic value) => value is List ? [for (final item in value) '$item'] : const [];

/// Choose a file or paste a share code or link, look at the contents, then
/// confirm.
class RuleImportPage extends StatefulWidget {
  const RuleImportPage({super.key, required this.onImported});

  final VoidCallback onImported;

  @override
  State<RuleImportPage> createState() => _RuleImportPageState();
}

class _RuleImportPageState extends State<RuleImportPage> {
  final _text = TextEditingController();
  bool _busy = false;
  Map<String, dynamic>? _found;

  /// Contents of the rule pack ZIP that was inspected.
  String _data = '';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) _toast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _inspect({String text = '', String data = '', String filename = ''}) => _run(() async {
        final raw = await context.read<AppState>().api.postJson(
          '/api/rules/inspect',
          body: {if (data.isEmpty) 'text': text else 'data': data, 'filename': filename},
          timeout: const Duration(seconds: 90),
        );
        if (raw is! Map || !mounted) return;
        setState(() {
          _found = Map<String, dynamic>.from(raw);
          _data = '${raw['data'] ?? data}';
        });
      });

  Future<void> _pick() async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('rules.import'),
      extensions: const ['json', 'yaml', 'yml', 'zip', 'sealpack', 'txt'],
    );
    if (picked != null && mounted) await _inspect(data: base64Encode(picked.bytes), filename: picked.name);
  }

  Future<void> _confirm() => _run(() async {
        final found = _found!, api = context.read<AppState>().api;
        if (found['kind'] == 'bundle') {
          final name = '${found['filename'] ?? ''}';
          await api.postJson(
            '/api/rulepacks/upload',
            body: {'filename': name.isEmpty ? 'pack.zip' : name, 'content': _data, 'overwrite': true},
            timeout: const Duration(seconds: 90),
          );
        } else {
          await api.postJson('/api/rules/upload', body: {'filename': found['file'], 'content': found['content'], 'overwrite': true});
        }
        if (!mounted) return;
        final item = found[found['kind']] as Map, keys = _names(item['keys']);
        _toast(
          context,
          [
            context.tr('rules.import_done', {'name': '${item['fullName'] ?? item['name']}'}),
            if (keys.isNotEmpty) context.tr('rules.import_done_key', {'command': '.set ${keys.first}'}),
          ].join('\n'),
        );
        widget.onImported();
      });

  Widget _summary(Map<dynamic, dynamic> rule, {bool bundle = false}) {
    final tokens = AppTokens.of(context);
    final keys = _names(rule['keys']), name = '${rule['fullName'] ?? ''}';
    return StudioGroupedSection(
      footer: '${rule['description'] ?? ''}'.trim().isEmpty ? null : '${rule['description']}',
      children: [
        StudioGroupedRow(
          leading: Icon(bundle ? LucideIcons.package : LucideIcons.dices, size: 18, color: tokens.primary),
          title: name.isEmpty ? '${rule['name']}' : name,
          subtitle: [
            if ('${rule['version'] ?? ''}'.isNotEmpty) 'v${rule['version']}',
            if ('${rule['author'] ?? ''}'.isNotEmpty) context.tr('rules.by', {'author': '${rule['author']}'}),
          ].join(' · '),
        ),
        if (keys.isNotEmpty) StudioGroupedRow(title: context.tr('ruleed.set_keys'), value: keys.join(', '), valueMono: true),
        if (!bundle)
          StudioGroupedRow(
            title: context.tr('ruleed.tab_check'),
            value: '${rule['check'] ?? ''}'.isEmpty ? context.tr('rules.check_coc') : '${rule['check']}',
          ),
        for (final (label, names) in [
          if (bundle) ...[
            ('JavaScript', _names(rule['js'])),
            ('Lua', _names(rule['lua'])),
            (context.tr('ruleed.decks'), _names(rule['decks'])),
            (context.tr('rules.bundle_cards'), _names(rule['cards'])),
            (context.tr('rules.bundle_helpdocs'), _names(rule['help'])),
          ] else ...[
            (context.tr('rules.levels'), _names(rule['levels'])),
            (context.tr('ruleed.tab_attributes'), _names(rule['attributes'])),
            (context.tr('ruleed.custom'), [for (final name in _names(rule['commands'])) '.$name']),
            (context.tr('ruleed.disabled'), [for (final name in _names(rule['disabled'])) '.$name']),
            (context.tr('ruleed.decks'), _names(rule['decks'])),
          ],
        ])
          if (names.isNotEmpty)
            StudioGroupedRow(
              title: '$label (${names.length})',
              subtitle: [...names.take(24), if (names.length > 24) '…'].join('  '),
              subtitleMaxLines: 4,
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context), found = _found;
    if (found == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StudioGroupedSection(
            footer: context.tr('rules.import_help'),
            children: [
              StudioGroupedRow(
                leading: Icon(LucideIcons.upload, size: 18, color: tokens.primary),
                title: context.tr('common.upload'),
                subtitle: 'JSON · YAML · ZIP · SEALPACK',
                showChevron: true,
                onTap: _busy ? null : _pick,
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: TextField(
                  key: const ValueKey('rule-import-text'),
                  controller: _text,
                  minLines: 5,
                  maxLines: 10,
                  decoration: InputDecoration(hintText: context.tr('rules.import_paste')),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          V2Button(
            key: const ValueKey('rule-import-next'),
            fullWidth: true,
            label: context.tr('rules.import_next'),
            loading: _busy,
            onPressed: _busy || _text.text.trim().isEmpty ? null : () => _inspect(text: _text.text),
          ),
        ],
      );
    }
    final bundle = found['bundle'] is Map ? found['bundle'] as Map : null;
    final rule = found['rule'] is Map ? found['rule'] as Map : null;
    final plugins = bundle != null && (_names(bundle['js']).isNotEmpty || _names(bundle['lua']).isNotEmpty);
    // The keywords of a rule pack must not belong to another rule.
    final blocked = bundle != null && (found['keyOwners'] as List? ?? const []).isNotEmpty;
    final version = '${found['currentVersion'] ?? ''}';
    final notes = [
      if (found['exists'] == true)
        ('exists', found['builtin'] == true
            ? context.tr('rules.import_builtin')
            : context.tr('rules.import_replace', {'version': version.isEmpty ? '-' : version})),
      if (found['converted'] == true) ('converted', context.tr('rules.import_converted')),
      if (plugins) ('plugins', context.tr('rules.import_plugins')),
      ...ruleNotes(context, found),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notes.isNotEmpty) ...[RuleNotes(notes), const SizedBox(height: 16)],
        if (rule != null) _summary(rule),
        if (bundle != null) ...[
          _summary(bundle, bundle: true),
          for (final item in (bundle['rules'] as List? ?? const []).whereType<Map>()) ...[
            const SizedBox(height: 16),
            _summary(item),
          ],
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: V2Button(
                variant: V2ButtonVariant.outline,
                fullWidth: true,
                label: context.tr('common.back'),
                onPressed: _busy ? null : () => setState(() => _found = null),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: V2Button(
                key: const ValueKey('rule-import-confirm'),
                fullWidth: true,
                label: context.tr(found['exists'] == true ? 'common.replace' : 'common.import'),
                loading: _busy,
                onPressed: _busy || blocked ? null : _confirm,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Shows the share code of a rule.
class RuleSharePage extends StatefulWidget {
  const RuleSharePage({super.key, required this.file, this.folder = ''});

  final String file;
  final String folder;

  @override
  State<RuleSharePage> createState() => _RuleSharePageState();
}

class _RuleSharePageState extends State<RuleSharePage> {
  Map<String, dynamic>? _shared;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    try {
      final raw = await context.read<AppState>().api.getJson(
            '/api/rules/share?file=${Uri.encodeQueryComponent(widget.file)}&folder=${Uri.encodeQueryComponent(widget.folder)}',
          );
      if (mounted && raw is Map) setState(() => _shared = Map<String, dynamic>.from(raw));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return V2EmptyState(icon: LucideIcons.circleAlert, title: _error!);
    if (_shared == null) return const StudioDelayedSpinner();
    final tokens = AppTokens.of(context), code = '${_shared!['code'] ?? ''}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('rules.share_code'),
          footer: context.tr('rules.share_desc'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: SelectableText(
                code,
                key: const ValueKey('rule-share-code'),
                maxLines: 8,
                style: TextStyle(fontSize: 12, fontFamily: 'monospace', height: 1.5, color: tokens.foreground),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          fullWidth: true,
          icon: LucideIcons.copy,
          label: context.tr('rules.copy_code'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: code));
            if (context.mounted) _toast(context, context.tr('common.copy_success'));
          },
        ),
        const SizedBox(height: 10),
        V2Button(
          fullWidth: true,
          variant: V2ButtonVariant.outline,
          icon: LucideIcons.download,
          label: context.tr('rules.download_file'),
          onPressed: () => saveDownloadedBytes(
            context,
            filename: '${_shared!['filename']}',
            bytes: utf8.encode('${_shared!['content']}'),
          ),
        ),
      ],
    );
  }
}
