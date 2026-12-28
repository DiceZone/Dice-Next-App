import 'dart:async';
import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/v2_ui.dart';
import 'rule_pack_model.dart';
import 'template_variables.dart';

export 'rule_pack_model.dart';

/// Creates or edits a rule with a form, or as JSON, and tests the unsaved
/// content.
class RulePackEditorPage extends StatefulWidget {
  const RulePackEditorPage({
    super.key,
    this.file,
    this.folder = '',
    this.choices = const [],
    this.dirty,
    required this.onSaved,
  });

  /// Set by the open editor so that leaving it can ask first.
  final ValueNotifier<bool Function()>? dirty;

  /// Null creates a new rule.
  final String? file;

  /// Rule pack that contains [file]; empty for a rule of its own.
  final String folder;

  /// Rules that can be selected with `.set`, as key and name.
  final List<(String, String)> choices;
  final VoidCallback onSaved;

  @override
  State<RulePackEditorPage> createState() => _RulePackEditorPageState();
}

enum _Tab { basic, attributes, check, commands, content, advanced, source }

class _RulePackEditorPageState extends State<RulePackEditorPage> {
  RulePackForm _form = RulePackForm();
  final _source = TextEditingController();
  final _command = TextEditingController();
  final _attributes = TextEditingController();
  final _table = TextEditingController();
  _Tab _tab = _Tab.basic;
  String _saved = '';
  bool _loading = true;
  bool _saving = false;
  bool _testing = false;
  String? _loadError;
  Map<String, dynamic>? _result;
  List<(String, String)> _problems = const [];
  Timer? _inspection;

  /// Starting points for a new rule; null once one was chosen.
  List<Map<String, dynamic>>? _starters;

  /// The row whose further settings are shown.
  Object? _open;

  /// Rows as they were when editing the table as text started.
  List<RuleAttribute>? _tableRows;

  /// Rebuilds the fields when the form is replaced from JSON.
  int _revision = 0;

  bool get _raw => _tab == _Tab.source;

  /// Cores before the current format would ignore what the form writes.
  bool get _supported => context.read<AppState>().coreSupports(kRulePackApiLevel);

  @override
  void initState() {
    super.initState();
    widget.dirty?.value = () => mounted && !_loading && _starters == null && _content != _saved;
    if (!_supported) _tab = _Tab.source;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _inspection?.cancel();
    _source.dispose();
    _command.dispose();
    _attributes.dispose();
    _table.dispose();
    super.dispose();
  }

  void _toast(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final app = context.read<AppState>();
    final lang = Localizations.localeOf(context).toLanguageTag();
    try {
      if (widget.file == null) {
        if (_supported) {
          final raw = await app.api.getJson('/api/rules/starters?lang=${Uri.encodeQueryComponent(lang)}');
          _starters = [
            if (raw is Map && raw['starters'] is List)
              for (final item in (raw['starters'] as List).whereType<Map>()) Map<String, dynamic>.from(item),
          ];
        } else {
          _source.text = const JsonEncoder.withIndent('  ').convert({
            'name': '', 'set': {'diceSides': 100, 'keys': <String>[]}, //
          });
        }
        if (_starters?.isEmpty ?? false) _starters = null;
        _saved = _content;
      } else {
        final raw = await app.api.getJson(
          '/api/rules/file?file=${Uri.encodeQueryComponent(widget.file!)}'
          '${widget.folder.isEmpty ? '' : '&folder=${Uri.encodeQueryComponent(widget.folder)}'}',
        );
        _open0(raw is Map ? '${raw['content'] ?? ''}' : '');
      }
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = '$e';
        });
      }
    }
  }

  void _open0(String text) {
    _source.text = text;
    // A file that is not valid JSON can only be repaired as source.
    final parsed = _parse(text);
    if (parsed == null) {
      _tab = _Tab.source;
    } else {
      _form = parsed;
    }
    _saved = _content;
    _revision++;
    _changed();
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

  /// Checks the draft shortly after the last change.
  void _changed() {
    _inspection?.cancel();
    if (!_supported) return;
    _inspection = Timer(const Duration(milliseconds: 700), () async {
      if (!mounted) return;
      final parsed = _parse(_content);
      var found = const <(String, String)>[];
      if (parsed != null && parsed.name.trim().isNotEmpty) {
        try {
          final raw = await context.read<AppState>().api.postJson('/api/rules/inspect', body: {'text': _content});
          if (raw is Map && mounted) found = ruleNotes(context, raw);
        } catch (_) {}
      }
      if (mounted) setState(() => _problems = found);
    });
  }

  void _edit(VoidCallback change) {
    setState(change);
    _changed();
  }

  void _switchTab(_Tab next) {
    if (next == _tab) return;
    if (_raw) {
      final parsed = _parse(_source.text);
      if (parsed == null) {
        _toast(context.tr('ruleed.bad_json'));
        return;
      }
      // Switching the view is not an edit.
      final clean = _source.text == _saved;
      _form = parsed;
      _revision++;
      _tab = next;
      if (clean) _saved = _content;
    } else {
      final clean = _content == _saved;
      if (next == _Tab.source) _source.text = _content;
      _tab = next;
      if (clean) _saved = _content;
    }
    _open = null;
    _tableRows = null;
    setState(() {});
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
      if (widget.file != null) {
        await api.putJson(
          '/api/rules/save',
          body: {'file': widget.file, if (widget.folder.isNotEmpty) 'folder': widget.folder, 'content': content},
        );
      } else {
        var file = '$name.json';
        if (_supported) {
          final found = await api.postJson('/api/rules/inspect', body: {'text': content});
          if (found is Map && found['exists'] == true) {
            _toast(appTr('ruleed.name_used', {'name': name}));
            return;
          }
          if (found is Map && '${found['file'] ?? ''}'.isNotEmpty) file = '${found['file']}';
        }
        await api.postJson('/api/rules/upload', body: {'filename': file, 'content': content, 'overwrite': false});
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

  Future<void> _test([String? text]) async {
    if (_parse(_content) == null) {
      _toast(context.tr('ruleed.bad_json'));
      return;
    }
    if (text != null) _command.text = text;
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
          'attrs': ruleTestAttributes(_attributes.text),
          'nick': context.tr('ruleed.test_nick'),
          'lang': Localizations.localeOf(context).toLanguageTag(),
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

  // ── Fields ──

  Widget _input(
    String id,
    String value,
    ValueChanged<String> onChanged, {
    String? hint,
    int maxLines = 1,
  }) =>
      TextFormField(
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
        onChanged: (v) {
          onChanged(v);
          _changed();
        },
      );

  Widget _field(String label, Widget field, {String? help}) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground)),
          const SizedBox(height: 6),
          field,
          if (help != null) ...[
            const SizedBox(height: 6),
            Text(help, style: TextStyle(fontSize: 12, height: 1.45, color: tokens.mutedForeground)),
          ],
        ],
      ),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback? onPressed, {bool destructive = false}) => V2Button(
        variant: V2ButtonVariant.ghost,
        size: V2ButtonSize.icon,
        destructiveText: destructive,
        icon: icon,
        tooltip: label,
        onPressed: onPressed,
      );

  /// Move and delete buttons of a row in [rows].
  Widget _rowActions<T>(List<T> rows, T row, {bool sortable = false}) {
    final index = rows.indexOf(row);
    void move(int by) => _edit(() {
          rows
            ..removeAt(index)
            ..insert(index + by, row);
        });
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (sortable) ...[
          _action(LucideIcons.arrowUp, context.tr('common.move_up'), index == 0 ? null : () => move(-1)),
          _action(LucideIcons.arrowDown, context.tr('common.move_down'), index == rows.length - 1 ? null : () => move(1)),
        ],
        _action(LucideIcons.trash2, context.tr('common.delete'), () => _edit(() => rows.remove(row)), destructive: true),
      ],
    );
  }

  Widget _addRow(String id, VoidCallback add) {
    final tokens = AppTokens.of(context);
    return StudioGroupedRow(
      key: ValueKey('rule-$id-add'),
      leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
      title: context.tr('common.add'),
      titleColor: tokens.primary,
      onTap: () => _edit(add),
    );
  }

  Widget _pairs(String id, String title, String keyHint, String valueHint, List<RulePair> rows, {String? footer, int maxLines = 6}) =>
      StudioGroupedSection(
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
                        _input('$id-key-${identityHashCode(row)}', row.key, (v) => row.key = v, hint: keyHint),
                        const SizedBox(height: 8),
                        _input('$id-value-${identityHashCode(row)}', row.value, (v) => row.value = v, hint: valueHint, maxLines: maxLines),
                      ],
                    ),
                  ),
                  _action(LucideIcons.trash2, context.tr('common.delete'), () => _edit(() => rows.remove(row)), destructive: true),
                ],
              ),
            ),
          _addRow(id, () => rows.add(RulePair())),
        ],
      );

  /// `name|description` lines of a translation, plus the attributes.
  Map<String, String> _variables(String key, {bool attributes = false}) => {
        for (final line in context.tr(key).split('\n')) '{${line.split('|').first}}': line.split('|').last,
        if (attributes)
          for (final row in _form.attributes)
            if (row.name.trim().isNotEmpty) '{${row.name.trim()}}': '',
      };

  // ── Tabs ──

  List<Widget> _basic() {
    final f = _form;
    final bases = {
      '': context.tr(f.customCheck ? 'ruleed.base_auto_none' : 'ruleed.base_auto_coc'),
      'none': context.tr('ruleed.base_none'),
      for (final (key, name) in widget.choices)
        if (key != f.name) key: '$name（$key）',
    };
    bases.putIfAbsent(f.base, () => f.base);
    return [
      if (f.mechanics == 'keeper-companion-2026')
        StudioGroupedSection(
          title: context.tr('coc7r_ui.title'),
          footer: context.tr('coc7r_ui.scope'),
          children: [
            for (final MapEntry(:key, :value) in keeperCompanionOptions.entries)
              StudioGroupedRow(
                title: context.tr('coc7r_ui.$key'),
                trailing: V2Switch(
                  value: f.options[key] ?? value,
                  onChanged: (v) => _edit(() => f.options[key] = v),
                ),
              ),
          ],
        ),
      StudioGroupedSection(
        children: [
          _field(context.tr('common.display_name'), _input('full-name', f.fullName, (v) => f.fullName = v, hint: context.tr('ruleed.full_name_ph'))),
          _field(context.tr('common.name'), _input('name', f.name, (v) => f.name = v, hint: 'my-rule'), help: context.tr('ruleed.name_help')),
          _field(context.tr('ruleed.set_keys'), _input('keys', f.setKeys, (v) => f.setKeys = v, hint: 'myrule'), help: context.tr('ruleed.set_keys_help')),
          _field(context.tr('ruleed.dice_sides'), _input('dice', f.diceSides, (v) => f.diceSides = v, hint: '100'), help: context.tr('ruleed.dice_sides_help')),
          _field(
            context.tr('ruleed.base'),
            V2Select<String>(
              value: f.base,
              options: [for (final e in bases.entries) V2SelectOption(value: e.key, label: e.value)],
              onChanged: (v) => _edit(() => f.base = v),
            ),
            help: context.tr('ruleed.base_help'),
          ),
        ],
      ),
      StudioGroupedSection(
        children: [
          _field(context.tr('ruleed.version'), _input('version', f.version, (v) => f.version = v)),
          _field(context.tr('ruleed.author'), _input('author', f.author, (v) => f.author = v)),
          _field(context.tr('common.description'), _input('description', f.description, (v) => f.description = v, maxLines: 6)),
          _field(context.tr('ruleed.tip'), _input('tip', f.tip, (v) => f.tip = v, maxLines: 4), help: context.tr('ruleed.tip_help')),
        ],
      ),
    ];
  }

  List<Widget> _attributeTable() {
    final rows = _form.attributes, asText = _tableRows != null;
    return [
      Align(
        alignment: Alignment.centerRight,
        child: V2Button(
          key: const ValueKey('rule-attributes-mode'),
          variant: V2ButtonVariant.outline,
          size: V2ButtonSize.sm,
          icon: asText ? LucideIcons.listTree : LucideIcons.fileText,
          label: context.tr(asText ? 'ruleed.edit_as_list' : 'ruleed.edit_as_text'),
          onPressed: () => setState(() {
            _tableRows = asText ? null : rows;
            _table.text = ruleAttributesToText(rows);
            _open = null;
            _revision++;
          }),
        ),
      ),
      StudioGroupedSection(
        footer: context.tr(asText ? 'ruleed.attributes_text_help' : 'ruleed.attributes_help'),
        children: [
          if (asText)
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                key: const ValueKey('rule-attributes-text'),
                controller: _table,
                minLines: 12,
                maxLines: 28,
                decoration: InputDecoration(hintText: context.tr('ruleed.attributes_text_ph')),
                onChanged: (v) {
                  _form.attributes = ruleAttributesFromText(v, _tableRows!);
                  _changed();
                },
              ),
            )
          else ...[
            for (final row in rows) ...[
              StudioGroupedRow(
                key: ObjectKey(row),
                title: row.name.trim().isEmpty ? context.tr('common.unnamed') : row.name,
                subtitle: [row.group, row.alias].where((text) => text.trim().isNotEmpty).join(' · '),
                value: row.value,
                valueMono: true,
                trailingIcon: _open == row ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                onTap: () => setState(() => _open = _open == row ? null : row),
              ),
              if (_open == row) ..._attributeFields(rows, row),
            ],
            _addRow('attributes', () {
              final row = RuleAttribute(group: rows.isEmpty ? '' : rows.last.group);
              rows.add(row);
              _open = row;
            }),
          ],
        ],
      ),
    ];
  }

  List<Widget> _attributeFields(List<RuleAttribute> rows, RuleAttribute row) {
    final id = 'attr-${identityHashCode(row)}';
    Widget field(String key, String value, ValueChanged<String> onChanged, {String? hint, bool help = false}) => _field(
          context.tr('ruleed.attr_$key'),
          _input('$id-$key', value, onChanged, hint: hint),
          help: help ? context.tr('ruleed.attr_${key}_help') : null,
        );
    return [
      field('name', row.name, (v) => setState(() => row.name = v)),
      field('value', row.value, (v) => setState(() => row.value = v)),
      field('alias', row.alias, (v) => setState(() => row.alias = v)),
      field('group', row.group, (v) => setState(() => row.group = v)),
      field('max', row.max, (v) => row.max = v, help: true),
      field('create', row.create, (v) => row.create = v, hint: '3d6*5', help: true),
      field('show', row.show, (v) => row.show = v, hint: context.tr('ruleed.attr_show_ph'), help: true),
      StudioGroupedRow(
        title: context.tr('ruleed.attr_hidden'),
        trailing: V2Switch(value: row.hidden, onChanged: (v) => _edit(() => row.hidden = v)),
      ),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), child: _rowActions(rows, row, sortable: true)),
    ];
  }

  List<Widget> _checkTab() {
    final f = _form;
    Widget field(String key, String hint) => _field(
          context.tr('ruleed.check_$key'),
          _input('check-$key', f.check[key]!, (v) => f.check[key] = v, hint: hint),
          help: context.tr('ruleed.check_${key}_help'),
        );
    return [
      StudioGroupedSection(
        footer: context.tr('ruleed.check_custom_help'),
        children: [
          StudioGroupedRow(
            title: context.tr('ruleed.check_custom'),
            trailing: V2Switch(
              key: const ValueKey('rule-check-custom'),
              value: f.customCheck,
              onChanged: (v) => _edit(() {
                f.customCheck = v;
                if (v && f.levels.isEmpty) {
                  f.levels = [RuleLevel(when: context.tr('ruleed.level_when_ph')), RuleLevel(grade: 'failure')];
                }
              }),
            ),
          ),
        ],
      ),
      if (f.customCheck) ...[
        StudioGroupedSection(
          children: [
            field('dice', '1d100'),
            field('total', context.tr('ruleed.check_total_ph')),
            field('dc', ''),
            field('bonus', '2d20kh1'),
            field('penalty', '2d20kl1'),
            _field(
              context.tr('ruleed.check_commands'),
              _input('check-commands', f.checkCommands, (v) => f.checkCommands = v),
              help: context.tr('ruleed.check_commands_help'),
            ),
          ],
        ),
        StudioGroupedSection(
          title: context.tr('ruleed.levels'),
          footer: context.tr('ruleed.levels_help'),
          children: [
            for (final (index, level) in f.levels.indexed)
              Padding(
                key: ObjectKey(level),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _input('level-name-${identityHashCode(level)}', level.name, (v) => level.name = v,
                              hint: context.tr('ruleed.level_name')),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 130,
                          child: V2Select<String>(
                            value: level.grade.isEmpty ? 'success' : level.grade,
                            options: [
                              for (final grade in {...ruleGrades, if (level.grade.isNotEmpty) level.grade})
                                V2SelectOption(
                                  value: grade,
                                  label: ruleGrades.contains(grade) ? context.tr('ruleed.grade_$grade') : grade,
                                ),
                            ],
                            onChanged: (v) => _edit(() => level.grade = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _input('level-when-${identityHashCode(level)}', level.when, (v) => level.when = v,
                        hint: context.tr(index == f.levels.length - 1 ? 'ruleed.level_else' : 'ruleed.level_when_ph')),
                    const SizedBox(height: 8),
                    _input('level-text-${identityHashCode(level)}', level.text, (v) => level.text = v,
                        hint: context.tr('ruleed.level_text'), maxLines: 4),
                    _rowActions(f.levels, level, sortable: true),
                  ],
                ),
              ),
            _addRow('levels', () => f.levels.add(RuleLevel())),
          ],
        ),
        StudioGroupedSection(
          title: context.tr('ruleed.check_reply'),
          footer: context.tr('ruleed.check_reply_help'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: _TemplateInput(
                key: ValueKey('rule-check-reply-$_revision'),
                value: f.check['reply']!,
                onChanged: (v) {
                  f.check['reply'] = v;
                  _changed();
                },
                hint: context.tr('ruleed.check_reply_ph'),
                variables: () => _variables('ruleed.check_variables'),
              ),
            ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _commandTab() {
    final f = _form;
    return [
      StudioGroupedSection(
        title: context.tr('ruleed.custom'),
        footer: context.tr('ruleed.custom_hint'),
        children: [
          for (final row in f.commands)
            Padding(
              key: ObjectKey(row),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _input('cmd-name-${identityHashCode(row)}', row.name, (v) => row.name = v, hint: context.tr('ruleed.cmd_name')),
                  const SizedBox(height: 8),
                  _TemplateInput(
                    key: ValueKey('rule-cmd-${identityHashCode(row)}-$_revision'),
                    value: row.text,
                    onChanged: (v) {
                      row.text = v;
                      _changed();
                    },
                    hint: context.tr('ruleed.cmd_tmpl_ph'),
                    variables: () => _variables('ruleed.command_variables', attributes: true),
                  ),
                  const SizedBox(height: 8),
                  _input('cmd-help-${identityHashCode(row)}', row.help, (v) => row.help = v, hint: context.tr('ruleed.cmd_help')),
                  Row(
                    children: [
                      if (row.legacy) ...[
                        V2Badge(label: context.tr('ruleed.legacy'), variant: V2BadgeVariant.neutral),
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.sm,
                          label: context.tr('ruleed.legacy_convert'),
                          onPressed: () => _edit(() => row.legacy = false),
                        ),
                      ],
                      Expanded(child: _rowActions(f.commands, row)),
                    ],
                  ),
                ],
              ),
            ),
          _addRow('cmd', () => f.commands.add(RuleCommand())),
        ],
      ),
      _pairs('cmd-alias', context.tr('ruleed.cmd_alias'), context.tr('ruleed.cmd_in'), context.tr('ruleed.cmd_target'), f.commandAlias,
          footer: context.tr('ruleed.cmd_alias_help'), maxLines: 1),
      StudioGroupedSection(
        children: [
          _field(context.tr('ruleed.disable'), _input('disable', f.disabled, (v) => f.disabled = v, hint: 'jrrp, tarot'),
              help: context.tr('ruleed.disable_help')),
        ],
      ),
    ];
  }

  List<Widget> _contentTab() => [
        _pairs('entries', context.tr('ruleed.entries'), context.tr('ruleed.term'), context.tr('ruleed.explain'), _form.entries,
            footer: context.tr('ruleed.entries_help')),
        _pairs('help', context.tr('ruleed.help'), context.tr('ruleed.term'), context.tr('ruleed.explain'), _form.help,
            footer: context.tr('ruleed.help_help')),
        _pairs('decks', context.tr('ruleed.decks'), context.tr('ruleed.deck_name'), context.tr('ruleed.deck_cards'), _form.decks,
            footer: context.tr('ruleed.decks_help')),
      ];

  List<Widget> _advancedTab() => [
        _pairs('name-cards', context.tr('ruleed.name_cards'), context.tr('ruleed.name_card_name'), context.tr('ruleed.name_card_text'),
            _form.nameCards, footer: context.tr('ruleed.name_cards_help'), maxLines: 1),
        _pairs('texts', context.tr('ruleed.texts'), context.tr('ruleed.text_key'), context.tr('ruleed.text_value'), _form.texts,
            footer: context.tr('ruleed.texts_help')),
        StudioGroupedSection(
          children: [
            _field(
              context.tr('ruleed.script'),
              _input('script', _form.script, (v) => _form.script = v, hint: context.tr('ruleed.script_ph'), maxLines: 14),
              help: context.tr('ruleed.script_help'),
            ),
          ],
        ),
      ];

  List<Widget> _sourceTab() => [
        StudioGroupedSection(
          footer: _supported ? null : context.tr('app_native.compat.feature_needs_newer_core'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                key: const ValueKey('rule-source'),
                controller: _source,
                minLines: 14,
                maxLines: 28,
                style: TextStyle(fontSize: 12.5, fontFamily: 'monospace', height: 1.5, color: AppTokens.of(context).foreground),
                onChanged: (_) => _changed(),
              ),
            ),
          ],
        ),
      ];

  // ── Live test ──

  List<Widget> _resultLines() {
    final tokens = AppTokens.of(context), result = _result!;
    Widget line(String text, Color color, {Key? key, double size = 13.5}) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SelectableText(text, key: key, style: TextStyle(fontSize: size, height: 1.5, color: color)),
        );
    final reply = '${result['reply'] ?? ''}', error = '${result['error'] ?? ''}';
    final changes = result['changes'] is Map ? result['changes'] as Map : const {};
    return [
      if (reply.isNotEmpty) line(reply, tokens.foreground, key: const ValueKey('rule-test-result')),
      if (result['status'] == 'disabled')
        line(context.tr('ruleed.test_disabled'), tokens.warning)
      else if (result['matched'] != true)
        line(context.tr('ruleed.test_nomatch'), tokens.mutedForeground),
      if (error.isNotEmpty) line(error, tokens.destructive, size: 12.5),
      if (changes.isNotEmpty)
        line(context.tr('ruleed.test_changes', {'list': [for (final e in changes.entries) '${e.key}=${e.value}'].join(' ')}),
            tokens.mutedForeground, size: 12.5),
    ];
  }

  Widget _testSection() => StudioGroupedSection(
        title: context.tr('ruleed.test_title'),
        footer: context.tr('ruleed.test_hint'),
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_raw && _form.samples.isNotEmpty) ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final sample in _form.samples)
                        V2Button(
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.sm,
                          label: sample,
                          onPressed: _testing ? null : () => _test(sample),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  key: const ValueKey('rule-test-command'),
                  controller: _command,
                  decoration: InputDecoration(hintText: context.tr('ruleed.test_cmd_ph')),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (v) {
                    if (v.trim().isNotEmpty) _test();
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _attributes,
                  decoration: InputDecoration(hintText: context.tr('ruleed.test_attrs_ph')),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: V2Button(
                    key: const ValueKey('rule-test-run'),
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    icon: LucideIcons.flaskConical,
                    label: context.tr('ruleed.test_run'),
                    loading: _testing,
                    onPressed: _testing || _command.text.trim().isEmpty ? null : _test,
                  ),
                ),
                if (_result != null) ..._resultLines(),
              ],
            ),
          ),
        ],
      );

  Widget _starterList() => StudioGroupedSection(
        footer: context.tr('ruleed.starter_desc'),
        children: [
          for (final starter in _starters!)
            StudioGroupedRow(
              leading: Icon(LucideIcons.dices, size: 18, color: AppTokens.of(context).primary),
              title: context.tr('ruleed.starter_${starter['kind']}'),
              subtitle: context.tr('ruleed.starter_${starter['kind']}_desc'),
              subtitleMaxLines: 3,
              showChevron: true,
              onTap: () => setState(() {
                _open0('${starter['content']}');
                _starters = null;
              }),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (_loading) return const StudioDelayedSpinner();
    if (_loadError != null) {
      return V2EmptyState(icon: LucideIcons.circleAlert, title: _loadError!);
    }
    if (_starters != null) return _starterList();
    final sections = switch (_tab) {
      _Tab.basic => _basic(),
      _Tab.attributes => _attributeTable(),
      _Tab.check => _checkTab(),
      _Tab.commands => _commandTab(),
      _Tab.content => _contentTab(),
      _Tab.advanced => _advancedTab(),
      _Tab.source => _sourceTab(),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_supported) ...[
          StudioSegmentedControl<_Tab>(
            key: const ValueKey('rule-tabs'),
            value: _tab,
            options: [
              for (final tab in _Tab.values) V2SelectOption(value: tab, label: context.tr('ruleed.tab_${tab.name}')),
            ],
            onChanged: _switchTab,
          ),
          const SizedBox(height: 16),
        ],
        for (final section in sections) ...[section, const SizedBox(height: 16)],
        if (_problems.isNotEmpty) ...[
          RuleNotes(_problems),
          const SizedBox(height: 16),
        ],
        _testSection(),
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

/// Problems and keyword conflicts reported by `/api/rules/inspect`.
List<(String, String)> ruleNotes(BuildContext context, Map<dynamic, dynamic> report) => [
      if (report['problems'] is List)
        for (final item in (report['problems'] as List).whereType<Map>())
          ('${item['code']}', context.tr('rules.problem_${item['code']}', {'where': '${item['where'] ?? ''}'})),
      if (report['keyOwners'] is List)
        for (final item in (report['keyOwners'] as List).whereType<Map>())
          (
            'key',
            context.tr(report['kind'] == 'bundle' ? 'rules.key_blocked' : 'rules.key_used', {
              'key': '${item['key']}',
              'owner': '${item['owner']}',
            }),
          ),
    ];

class RuleNotes extends StatelessWidget {
  const RuleNotes(this.notes, {super.key});

  final List<(String, String)> notes;

  @override
  Widget build(BuildContext context) => StudioGroupedSection(
        children: [
          for (final (_, text) in notes)
            StudioGroupedRow(
              leading: Icon(LucideIcons.circleAlert, size: 18, color: AppTokens.of(context).warning),
              title: text,
              titleMaxLines: 4,
            ),
        ],
      );
}

/// A reply template with a variable picker.
class _TemplateInput extends StatefulWidget {
  const _TemplateInput({
    super.key,
    required this.value,
    required this.onChanged,
    required this.hint,
    required this.variables,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String hint;
  final Map<String, String> Function() variables;

  @override
  State<_TemplateInput> createState() => _TemplateInputState();
}

class _TemplateInputState extends State<_TemplateInput> {
  late final _text = TextEditingController(text: widget.value);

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
            onChanged: widget.onChanged,
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: InsertVariableButton(
              controller: _text,
              options: widget.variables,
              onChanged: () => widget.onChanged(_text.text),
            ),
          ),
        ],
      );
}
