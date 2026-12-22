import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/v2_ui.dart';
import 'template_variables.dart';

/// An editable `key: value` row; [help] is used by custom commands only.
class RulePair {
  RulePair([this.key = '', this.value = '', this.help = '']);

  String key;
  String value;
  String help;
}

/// Keeper Companion switches and the default each has when a pack predates it.
const keeperCompanionOptions = {
  'creation': true,
  'skills': true,
  'movement': true,
  'sanity': true,
  'bases': false,
  'specialties': false,
  'take5': false,
};

/// Editable form of a rule pack, converted to and from its JSON the same way as
/// the WebUI (`src/lib/rule-pack-form.ts`). Fields without a form control are
/// kept from [original].
class RulePackForm {
  RulePackForm();

  factory RulePackForm.fromJson(Map<String, dynamic> json) {
    final f = RulePackForm()
      ..original = jsonDecode(jsonEncode(json)) as Map<String, dynamic>
      ..mechanics = json['mechanics'] is String ? json['mechanics'] as String : ''
      ..name = _str(json['name'])
      ..fullName = _str(json['fullName'])
      ..version = _str(json['version'], '1.0')
      ..author = _str(json['author'])
      ..alias = _pairs(json['alias'])
      ..defaults = _pairs(json['defaults'])
      ..computed = _pairs(json['computed'])
      ..entries = _pairs(json['entries']);
    if (json['options'] is Map) {
      (json['options'] as Map).forEach((k, v) {
        if (v is bool) f.options['$k'] = v;
      });
    }
    final set = json['set'] is Map ? json['set'] as Map : const {};
    f.diceSides = '${set['diceSides'] ?? 100}';
    f.setKeys = _joined(set['keys']);
    f.success = json['successLevels'] is Map
        ? _str((json['successLevels'] as Map)['builtin'])
        : '';
    final commands = json['commands'] is Map ? json['commands'] as Map : const {};
    f.disabled = _joined(commands['disable']);
    f.commandAlias = _pairs(commands['alias']);
    if (commands['add'] is Map) {
      f.commands = [
        for (final e in (commands['add'] as Map).entries)
          e.value is Map
              ? RulePair(
                  '${e.key}',
                  _str((e.value as Map)['output']),
                  _str((e.value as Map)['help']),
                )
              : RulePair('${e.key}', _str(e.value)),
      ];
    }
    return f;
  }

  static String _str(dynamic value, [String fallback = '']) {
    final text = '${value ?? ''}';
    return text.isEmpty ? fallback : text;
  }

  static String _joined(dynamic value) => value is List ? value.join(', ') : '';

  static List<RulePair> _pairs(dynamic value) => [
        if (value is Map)
          for (final e in value.entries)
            RulePair(
              '${e.key}',
              e.value is List ? _joined(e.value) : _str(e.value),
            ),
      ];

  static List<String> _split(String text) => [
        for (final part in text.split(RegExp('[,，]')))
          if (part.trim().isNotEmpty) part.trim(),
      ];

  static Map<String, dynamic> _object(
    List<RulePair> rows, [
    dynamic Function(RulePair row)? value,
  ]) =>
      {
        for (final row in rows)
          if (row.key.trim().isNotEmpty)
            row.key.trim(): value == null ? row.value : value(row),
      };

  Map<String, dynamic> original = {};
  String mechanics = '';
  Map<String, bool> options = {};
  String name = '';
  String fullName = '';
  String version = '1.0';
  String author = '';
  String setKeys = '';
  String diceSides = '100';
  String success = 'coc7';
  String disabled = '';
  List<RulePair> alias = [];
  List<RulePair> defaults = [];
  List<RulePair> computed = [];
  List<RulePair> entries = [];
  List<RulePair> commandAlias = [];
  List<RulePair> commands = [];

  Map<String, dynamic> toJson() {
    final json = jsonDecode(jsonEncode(original)) as Map<String, dynamic>;
    Map<String, dynamic> old(String key) => json[key] is Map
        ? Map<String, dynamic>.from(json[key] as Map)
        : <String, dynamic>{};
    void put(String key, Map<String, dynamic> value) {
      if (value.isEmpty) {
        json.remove(key);
      } else {
        json[key] = value;
      }
    }

    json['name'] = name.trim();
    json['fullName'] = fullName.trim().isEmpty ? name.trim() : fullName.trim();
    json['version'] = version.trim();
    json['set'] = {
      ...old('set'),
      'diceSides': int.tryParse(diceSides.trim()) ?? 100,
      'keys': _split(setKeys),
    };
    json.remove('author');
    if (author.trim().isNotEmpty) json['author'] = author.trim();
    if (mechanics.isNotEmpty) {
      json['mechanics'] = mechanics;
      json['options'] = {...old('options'), ...options};
    }
    if (success.isNotEmpty) {
      json['successLevels'] = {...old('successLevels'), 'builtin': success};
    } else if (json['successLevels'] is Map) {
      json['successLevels'] = old('successLevels')..remove('builtin');
    }
    put('alias', _object(alias, (row) => _split(row.value)));
    put('defaults', _object(defaults, (r) => int.tryParse(r.value.trim()) ?? 0));
    put('computed', _object(computed));
    put('entries', _object(entries));
    final cmds = old('commands')
      ..remove('disable')
      ..remove('alias')
      ..remove('add');
    final disable = _split(disabled);
    final aliases = _object(commandAlias);
    final added = _object(
      commands,
      (row) => row.help.trim().isEmpty
          ? row.value
          : {'output': row.value, 'help': row.help.trim()},
    );
    put('commands', {
      ...cmds,
      if (disable.isNotEmpty) 'disable': disable,
      if (aliases.isNotEmpty) 'alias': aliases,
      if (added.isNotEmpty) 'add': added,
    });
    return json;
  }
}

/// Values for the live test: the pack's defaults, overridden by "力量=50, 敏捷=60".
Map<String, int> ruleTestAttributes(List<RulePair> defaults, String overrides) {
  final out = <String, int>{};
  void add(String key, String value) {
    final number = int.tryParse(value.trim());
    if (key.trim().isNotEmpty && number != null) out[key.trim()] = number;
  }

  for (final row in defaults) {
    add(row.key, row.value);
  }
  for (final part in overrides.split(RegExp('[,，]'))) {
    final pair = part.split(RegExp('[=＝:：]'));
    if (pair.length >= 2) add(pair[0], pair[1]);
  }
  return out;
}

/// Creates or edits a rule pack with a form, or as JSON, and tests the unsaved
/// content.
class RulePackEditorPage extends StatefulWidget {
  const RulePackEditorPage({
    super.key,
    this.file,
    this.dirty,
    required this.onSaved,
  });

  /// Set by the open editor so that leaving it can ask first.
  final ValueNotifier<bool Function()>? dirty;

  /// Null creates a new pack.
  final String? file;
  final VoidCallback onSaved;

  @override
  State<RulePackEditorPage> createState() => _RulePackEditorPageState();
}

class _RulePackEditorPageState extends State<RulePackEditorPage> {
  RulePackForm _form = RulePackForm();
  final _source = TextEditingController();
  final _command = TextEditingController();
  final _attributes = TextEditingController();
  bool _raw = false;
  String _saved = '';
  bool _loading = true;
  bool _saving = false;
  bool _testing = false;
  String? _loadError;
  Map<String, dynamic>? _result;

  /// Rebuilds the fields when the form is replaced from JSON.
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    widget.dirty?.value = () => mounted && !_loading && _content != _saved;
    if (widget.file == null) {
      _saved = _content;
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _source.dispose();
    _command.dispose();
    _attributes.dispose();
    super.dispose();
  }

  void _toast(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _load() async {
    try {
      final raw = await context.read<AppState>().api.getJson(
            '/api/rules/file?file=${Uri.encodeQueryComponent(widget.file!)}',
          );
      final text = raw is Map ? '${raw['content'] ?? ''}' : '';
      _source.text = text;
      // A file that is not valid JSON can only be repaired as source.
      final parsed = _parse(text);
      if (!mounted) return;
      setState(() {
        if (parsed == null) {
          _raw = true;
        } else {
          _form = parsed;
        }
        _saved = _content;
        _revision++;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = '$e';
        });
      }
    }
  }

  RulePackForm? _parse(String text) {
    try {
      final json = jsonDecode(text);
      if (json is Map<String, dynamic>) return RulePackForm.fromJson(json);
    } catch (_) {}
    return null;
  }

  String get _content => _raw
      ? _source.text
      : const JsonEncoder.withIndent('  ').convert(_form.toJson());

  void _switchMode() {
    if (!_raw) {
      // Switching the view is not an edit.
      final clean = _content == _saved;
      _source.text = _content;
      setState(() => _raw = true);
      if (clean) _saved = _content;
      return;
    }
    final parsed = _parse(_source.text);
    if (parsed == null) {
      _toast(context.tr('ruleed.bad_json'));
      return;
    }
    final clean = _source.text == _saved;
    setState(() {
      _form = parsed;
      _revision++;
      _raw = false;
    });
    if (clean) _saved = _content;
  }

  Future<void> _save() async {
    final parsed = _parse(_content);
    if (parsed == null) {
      _toast(context.tr('ruleed.bad_json'));
      return;
    }
    final name = parsed.name.trim();
    if (name.isEmpty) {
      _toast(context.tr('ruleed.need_name'));
      return;
    }
    final api = context.read<AppState>().api;
    final content = _content;
    setState(() => _saving = true);
    try {
      if (widget.file == null) {
        await api.postJson(
          '/api/rules/upload',
          body: {'filename': '$name.json', 'content': content},
        );
      } else {
        await api.putJson(
          '/api/rules/save',
          body: {'file': widget.file, 'content': content},
        );
      }
      _saved = content;
      _toast(appTr('common.save_success'));
      widget.onSaved();
    } catch (e) {
      _toast(appTr('app_native.ui.modules_rules_decks.s090', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _test() async {
    final parsed = _parse(_content);
    if (parsed == null) {
      _toast(context.tr('ruleed.bad_json'));
      return;
    }
    setState(() {
      _testing = true;
      _result = null;
    });
    try {
      final r = await context.read<AppState>().api.postJson(
        '/api/rules/test',
        body: {
          'content': _content,
          'command': _command.text,
          'attrs': ruleTestAttributes(parsed.defaults, _attributes.text),
          'nick': context.tr('ruleed.test_nick'),
        },
      );
      if (mounted && r is Map) {
        setState(() => _result = Map<String, dynamic>.from(r));
      }
    } catch (e) {
      _toast('$e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Widget _input(
    String id,
    String value,
    ValueChanged<String> onChanged, {
    String? hint,
    String? label,
    int maxLines = 1,
  }) {
    final field = TextFormField(
      key: ValueKey('rule-$id-$_revision'),
      initialValue: value,
      minLines: 1,
      maxLines: maxLines,
      style: studioCompactInputStyle(
        fontSize: 13.5,
        color: AppTokens.of(context).foreground,
      ),
      decoration: InputDecoration(
        hintText: hint,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      onChanged: onChanged,
    );
    if (label == null) return field;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              color: AppTokens.of(context).mutedForeground,
            ),
          ),
          const SizedBox(height: 6),
          field,
        ],
      ),
    );
  }

  Widget _pairs(
    String id,
    String title,
    String keyHint,
    String valueHint,
    List<RulePair> rows, {
    String? footer,
    bool command = false,
  }) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: StudioGroupedSection(
        title: title,
        footer: footer,
        children: [
          for (final row in rows)
            Padding(
              key: ObjectKey(row),
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _input(
                          '$id-key-${identityHashCode(row)}',
                          row.key,
                          (v) => row.key = v,
                          hint: keyHint,
                        ),
                        const SizedBox(height: 8),
                        if (command)
                          _TemplateInput(
                            key: ValueKey('rule-$id-${identityHashCode(row)}'),
                            row: row,
                            hint: valueHint,
                            variables: _variables,
                          )
                        else
                          _input(
                            '$id-value-${identityHashCode(row)}',
                            row.value,
                            (v) => row.value = v,
                            hint: valueHint,
                            maxLines: 6,
                          ),
                        if (command) ...[
                          const SizedBox(height: 8),
                          _input(
                            '$id-help-${identityHashCode(row)}',
                            row.help,
                            (v) => row.help = v,
                            hint: context.tr('ruleed.cmd_help'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    destructiveText: true,
                    icon: LucideIcons.trash2,
                    tooltip: context.tr('common.delete'),
                    onPressed: () => setState(() => rows.remove(row)),
                  ),
                ],
              ),
            ),
          StudioGroupedRow(
            key: ValueKey('rule-$id-add'),
            leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
            title: context.tr('common.add'),
            titleColor: tokens.primary,
            onTap: () => setState(() => rows.add(RulePair())),
          ),
        ],
      ),
    );
  }

  Map<String, String> _variables() => {
        for (final name in const [
          'nick', 'user', 'group', 'self', 'date', 'time', 'arg', '1d100', //
        ])
          '{$name}': '',
        for (final row in [..._form.alias, ..._form.defaults])
          if (row.key.trim().isNotEmpty) '{${row.key.trim()}}': '',
      };

  List<Widget> _formSections() {
    final f = _form;
    return [
      if (f.mechanics == 'keeper-companion-2026') ...[
        StudioGroupedSection(
          title: context.tr('coc7r_ui.title'),
          footer:
              '${context.tr('coc7r_ui.scope')}\n${context.tr('coc7r_ui.test_hint')}',
          children: [
            for (final MapEntry(:key, :value) in keeperCompanionOptions.entries)
              StudioGroupedRow(
                title: context.tr('coc7r_ui.$key'),
                trailing: V2Switch(
                  value: f.options[key] ?? value,
                  onChanged: (v) => setState(() => f.options[key] = v),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
      ],
      StudioGroupedSection(
        children: [
          _input('name', f.name, (v) => f.name = v,
              label: context.tr('ruleed.name'), hint: 'coc7'),
          _input('full-name', f.fullName, (v) => f.fullName = v,
              label: context.tr('common.display_name')),
          _input('version', f.version, (v) => f.version = v,
              label: context.tr('ruleed.version')),
          _input('author', f.author, (v) => f.author = v,
              label: context.tr('ruleed.author')),
          _input('dice', f.diceSides, (v) => f.diceSides = v,
              label: context.tr('ruleed.dice_sides'), hint: '100'),
          _input('keys', f.setKeys, (v) => f.setKeys = v,
              label: context.tr('ruleed.set_keys'), hint: 'coc7, coc'),
          StudioGroupedRow(
            title: context.tr('ruleed.success'),
            trailing: SizedBox(
              width: 170,
              child: V2Select<String>(
                value: f.success,
                options: [
                  V2SelectOption(
                    value: 'coc7',
                    label: 'COC7 (${context.tr('ruleed.success_builtin')})',
                  ),
                  V2SelectOption(
                    value: '',
                    label: context.tr('ruleed.success_none'),
                  ),
                  if (!const ['', 'coc7'].contains(f.success))
                    V2SelectOption(value: f.success, label: f.success),
                ],
                onChanged: (v) => setState(() => f.success = v),
              ),
            ),
          ),
        ],
      ),
      _pairs('alias', context.tr('ruleed.alias'), context.tr('ruleed.canon'),
          context.tr('ruleed.alias_list'), f.alias),
      _pairs('computed', context.tr('ruleed.computed'),
          context.tr('ruleed.attr'), context.tr('ruleed.formula'), f.computed),
      _pairs('defaults', context.tr('ruleed.defaults'),
          context.tr('ruleed.attr'), context.tr('ruleed.value'), f.defaults),
      _pairs('entries', context.tr('ruleed.entries'), context.tr('ruleed.term'),
          context.tr('ruleed.explain'), f.entries),
      _pairs('cmd-alias', context.tr('ruleed.cmd_alias'),
          context.tr('ruleed.cmd_in'), context.tr('ruleed.cmd_target'),
          f.commandAlias),
      _pairs('cmd', context.tr('ruleed.custom'), context.tr('ruleed.cmd_name'),
          context.tr('ruleed.cmd_tmpl'), f.commands,
          footer: context.tr('ruleed.custom_hint'), command: true),
      const SizedBox(height: 16),
      StudioGroupedSection(
        children: [
          _input('disable', f.disabled, (v) => f.disabled = v,
              label: context.tr('ruleed.disable'), hint: 'jrrp, gugu'),
        ],
      ),
    ];
  }

  Widget _resultText() {
    final tokens = AppTokens.of(context);
    final (text, color) = switch ('${_result!['status'] ?? ''}') {
      'render_fail' => (context.tr('ruleed.test_render_fail'), tokens.destructive),
      'disabled' => (context.tr('ruleed.test_disabled'), tokens.warning),
      _ when _result!['matched'] != true => (
          context.tr('ruleed.test_nomatch'),
          tokens.mutedForeground,
        ),
      _ => ('${_result!['reply'] ?? ''}', tokens.foreground),
    };
    return SelectableText(
      text,
      key: const ValueKey('rule-test-result'),
      style: TextStyle(fontSize: 13.5, height: 1.5, color: color),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const StudioDelayedSpinner();
    if (_loadError != null) {
      return V2EmptyState(icon: LucideIcons.circleAlert, title: _loadError!);
    }
    final tokens = AppTokens.of(context);
    final mono = TextStyle(
      fontSize: 12.5,
      fontFamily: 'monospace',
      height: 1.5,
      color: tokens.foreground,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: V2Button(
            key: const ValueKey('rule-mode'),
            variant: V2ButtonVariant.outline,
            size: V2ButtonSize.sm,
            icon: _raw ? LucideIcons.listTree : LucideIcons.fileCode2,
            label: context.tr(_raw ? 'ruleed.form_mode' : 'ruleed.raw_mode'),
            onPressed: _switchMode,
          ),
        ),
        const SizedBox(height: 12),
        if (_raw)
          StudioGroupedSection(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: TextField(
                  key: const ValueKey('rule-source'),
                  controller: _source,
                  minLines: 14,
                  maxLines: 28,
                  style: mono,
                ),
              ),
            ],
          )
        else
          ..._formSections(),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('ruleed.test_title'),
          footer: context.tr('ruleed.test_hint'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const ValueKey('rule-test-command'),
                    controller: _command,
                    decoration: InputDecoration(
                      hintText: context.tr('ruleed.test_cmd_ph'),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (v) {
                      if (v.trim().isNotEmpty) _test();
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _attributes,
                    decoration: InputDecoration(
                      hintText: context.tr('ruleed.test_attrs_ph'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: V2Button(
                      variant: V2ButtonVariant.outline,
                      size: V2ButtonSize.sm,
                      icon: LucideIcons.flaskConical,
                      label: context.tr('common.test'),
                      loading: _testing,
                      onPressed: _testing || _command.text.trim().isEmpty
                          ? null
                          : _test,
                    ),
                  ),
                  if (_result != null) ...[
                    const SizedBox(height: 10),
                    _resultText(),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          key: const ValueKey('rule-save'),
          label: context.tr('common.save'),
          icon: LucideIcons.save,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}

/// Output template of a custom command, with a variable picker.
class _TemplateInput extends StatefulWidget {
  const _TemplateInput({
    super.key,
    required this.row,
    required this.hint,
    required this.variables,
  });

  final RulePair row;
  final String hint;
  final Map<String, String> Function() variables;

  @override
  State<_TemplateInput> createState() => _TemplateInputState();
}

class _TemplateInputState extends State<_TemplateInput> {
  late final _text = TextEditingController(text: widget.row.value);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _text,
            minLines: 1,
            maxLines: 6,
            style: studioCompactInputStyle(
              fontSize: 13.5,
              color: AppTokens.of(context).foreground,
            ),
            decoration: InputDecoration(
              hintText: widget.hint,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            onChanged: (v) => widget.row.value = v,
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: InsertVariableButton(
              controller: _text,
              options: widget.variables,
              onChanged: () => widget.row.value = _text.text,
            ),
          ),
        ],
      );
}
