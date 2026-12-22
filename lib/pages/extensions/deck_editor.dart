import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/studio_pagination.dart';
import '../../widgets/v2_ui.dart';
import 'template_variables.dart';

const deckMetadata = {
  '_title', '_author', '_version', '_date', '_brief', '_meta', //
};

/// A deck file. Fields the editor does not understand stay as they are.
Map<String, dynamic>? parseDeck(String content) {
  try {
    final value = jsonDecode(content);
    return value is Map<String, dynamic> ? value : null;
  } on FormatException {
    return null;
  }
}

/// The entries of [value] when each one is plain text.
List<String>? editableEntries(Object? value) =>
    value is List && value.every((e) => e is String)
        ? value.cast<String>()
        : null;

/// Edits a user deck entry by entry, or as JSON.
class DeckEditorPage extends StatefulWidget {
  const DeckEditorPage({
    super.key,
    required this.filename,
    required this.dirty,
    required this.onSaved,
  });

  final String filename;
  final ValueNotifier<bool> dirty;
  final Future<void> Function() onSaved;

  @override
  State<DeckEditorPage> createState() => _DeckEditorPageState();
}

class _DeckEditorPageState extends State<DeckEditorPage> {
  static const _pageSize = 30;

  final _source = TextEditingController();
  String _saved = '';
  Map<String, dynamic>? _deck;
  String? _group;
  final List<TextEditingController> _entries = [];
  int _page = 1;
  bool _raw = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _source.dispose();
    for (final c in _entries) {
      c.dispose();
    }
    super.dispose();
  }

  void _toast(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await context.read<AppState>().api.getJson(
            '/api/decks/file?name=${Uri.encodeQueryComponent(widget.filename)}'
            '&source=user',
          );
      if (!mounted) return;
      final text = raw is Map && raw['content'] is String
          ? raw['content'] as String
          : const JsonEncoder.withIndent('  ').convert(raw);
      setState(() {
        _saved = text;
        _source.text = text;
        _deck = parseDeck(text);
        // A file that is not a deck object can only be repaired as source.
        _raw = _deck == null;
        _loading = false;
        _selectGroup(null);
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '${context.tr('ui_refresh.read_error')}\n$e';
        });
      }
    }
  }

  void _selectGroup(String? name) {
    final keys = _deck?.keys ?? const <String>[];
    _group = keys.contains(name)
        ? name
        : keys.where((k) => !deckMetadata.contains(k)).firstOrNull ??
            keys.firstOrNull;
    // Fields of the old group may still be mounted during this frame.
    final old = [..._entries];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in old) {
        c.dispose();
      }
    });
    _entries
      ..clear()
      ..addAll([
        for (final e in editableEntries(_deck?[_group]) ?? const <String>[])
          TextEditingController(text: e),
      ]);
    _page = 1;
  }

  String get _content => _raw
      ? _source.text
      : const JsonEncoder.withIndent('  ').convert(_deck);

  void _changed() => widget.dirty.value = _content != _saved;

  /// Only the open group changes; every other field survives as loaded.
  void _commitEntries() {
    final group = _group;
    if (group == null) return;
    _deck![group] = [for (final c in _entries) c.text];
    _changed();
  }

  void _switchMode(bool raw) {
    if (raw == _raw) return;
    if (raw) {
      _source.text = _content;
      setState(() => _raw = true);
      return;
    }
    final deck = parseDeck(_source.text);
    if (deck == null) {
      _toast(context.tr('ui_refresh.invalid_json'));
      return;
    }
    setState(() {
      _deck = deck;
      _raw = false;
      _selectGroup(_group);
    });
  }

  Future<void> _addGroup() async {
    final values = await showStudioFormDialog(
      context,
      title: context.tr('ui_refresh.add_group'),
      fields: [
        StudioFormFieldSpec(
          key: 'name',
          label: context.tr('ui_refresh.group_name'),
          autofocus: true,
        ),
      ],
      validator: (v) {
        final name = v['name']!.trim();
        return name.isEmpty || _deck!.containsKey(name)
            ? context.tr('ui_refresh.invalid_name')
            : null;
      },
      confirmLabel: context.tr('common.ok'),
      cancelLabel: context.tr('common.cancel'),
    );
    if (values == null || !mounted) return;
    final name = values['name']!.trim();
    setState(() {
      _deck![name] = <String>[];
      _selectGroup(name);
    });
    _changed();
  }

  Future<void> _save() async {
    if (parseDeck(_content) == null) {
      _toast(context.tr('ui_refresh.invalid_json'));
      return;
    }
    final api = context.read<AppState>().api;
    final content = _content;
    setState(() => _saving = true);
    try {
      await api.putJson(
        '/api/decks/file',
        body: {'filename': widget.filename, 'content': content},
      );
      _saved = content;
      if (mounted) widget.dirty.value = _content != _saved;
      // Saving alone leaves removed groups loaded until a rescan.
      var reloaded = true;
      try {
        await api.postJson('/api/decks/reload');
      } catch (_) {
        reloaded = false;
      }
      if (mounted) {
        _toast(
          context.tr(reloaded ? 'decks.saved' : 'ui_refresh.reload_failed'),
        );
      }
      await widget.onSaved();
    } catch (e) {
      if (mounted) _toast('${context.tr('common.save_fail')} · $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Map<String, String> _variables() => {
        ...templateVariables(AppLocalizations.of(context), const {}),
        for (final MapEntry(:key, :value) in _deck!.entries)
          if (key != _group && value is List)
            '{$key}': context.tr('visual_editor.variables.deck'),
      };

  Widget _entryRow(AppTokens tokens, int index) {
    final controller = _entries[index];
    return Padding(
      key: ObjectKey(controller),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 30,
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '${index + 1}',
                style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: ValueKey('deck-entry-$index'),
                  controller: controller,
                  enabled: !_saving,
                  minLines: 1,
                  maxLines: 8,
                  style: TextStyle(fontSize: 13.5, color: tokens.foreground),
                  onChanged: (_) => _commitEntries(),
                ),
                const SizedBox(height: 8),
                InsertVariableButton(
                  controller: controller,
                  options: _variables,
                  onChanged: _commitEntries,
                ),
              ],
            ),
          ),
          V2Button(
            variant: V2ButtonVariant.ghost,
            size: V2ButtonSize.icon,
            destructiveText: true,
            icon: LucideIcons.trash2,
            tooltip: context.tr(
              'ui_refresh.remove_entry',
              {'number': '${index + 1}'},
            ),
            onPressed: _saving
                ? null
                : () {
                    setState(() => _entries.removeAt(index));
                    WidgetsBinding.instance
                        .addPostFrameCallback((_) => controller.dispose());
                    _commitEntries();
                  },
          ),
        ],
      ),
    );
  }

  List<Widget> _visual(AppTokens tokens) {
    final deck = _deck!;
    final group = _group;
    final editable = group != null && editableEntries(deck[group]) != null;
    final pages = (_entries.length / _pageSize).ceil().clamp(1, 99999);
    final page = _page.clamp(1, pages);
    final start = (page - 1) * _pageSize;
    final end = (start + _pageSize).clamp(0, _entries.length);
    return [
      Row(
        children: [
          if (group != null)
            Expanded(
              child: V2Select<String>(
                key: const ValueKey('deck-group'),
                value: group,
                options: [
                  for (final key in deck.keys)
                    V2SelectOption(
                      value: key,
                      label: deckMetadata.contains(key)
                          ? '$key · ${context.tr('ui_refresh.metadata')}'
                          : key,
                    ),
                ],
                onChanged: (v) => setState(() => _selectGroup(v)),
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: 10),
          V2Button(
            key: const ValueKey('deck-add-group'),
            variant: V2ButtonVariant.outline,
            icon: LucideIcons.plus,
            label: context.tr('ui_refresh.add_group'),
            onPressed: _saving ? null : _addGroup,
          ),
        ],
      ),
      const SizedBox(height: 14),
      if (group != null && !editable)
        StudioGroupedSection(
          children: [
            StudioGroupedRow(
              title: context.tr('ui_refresh.source_only'),
              titleMaxLines: 4,
            ),
          ],
        )
      else if (group != null)
        StudioGroupedSection(
          title: context.tr(
            'ui_refresh.entries',
            {'count': '${_entries.length}'},
          ),
          footer: context.tr('ui_refresh.edit_hint'),
          children: [
            if (_entries.isEmpty)
              StudioGroupedRow(title: context.tr('ui_refresh.empty_group')),
            for (var i = start; i < end; i++) _entryRow(tokens, i),
            StudioGroupedRow(
              key: const ValueKey('deck-add-entry'),
              leading:
                  Icon(LucideIcons.plus, size: 18, color: tokens.primary),
              title: context.tr('ui_refresh.add_entry'),
              titleColor: tokens.primary,
              onTap: _saving
                  ? null
                  : () {
                      setState(() {
                        _entries.add(TextEditingController());
                        _page = (_entries.length / _pageSize).ceil();
                      });
                      _commitEntries();
                    },
            ),
          ],
        ),
      if (pages > 1) ...[
        const SizedBox(height: 12),
        StudioPaginationBar(
          page: page,
          pageCount: pages,
          pageSize: _pageSize,
          pageSizes: const [_pageSize],
          onPageSizeChanged: (_) {},
          onPageChanged: (p) => setState(() => _page = p),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    if (_loading) return const StudioDelayedSpinner();
    if (_error != null) {
      return V2EmptyState(
        icon: LucideIcons.circleAlert,
        title: _error!,
        action: V2Button(
          label: context.tr('common.retry'),
          onPressed: _load,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            V2Button(
              key: const ValueKey('deck-mode'),
              variant: V2ButtonVariant.outline,
              icon: _raw ? LucideIcons.list : LucideIcons.fileCode2,
              label: context.tr(
                _raw ? 'ui_refresh.visual' : 'ui_refresh.source',
              ),
              onPressed: _saving ? null : () => _switchMode(!_raw),
            ),
            const Spacer(),
          ],
        ),
        const SizedBox(height: 12),
        if (_raw)
          StudioGroupedSection(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: TextField(
                  key: const ValueKey('deck-source'),
                  controller: _source,
                  enabled: !_saving,
                  minLines: 14,
                  maxLines: 28,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontFamily: 'monospace',
                    height: 1.5,
                    color: tokens.foreground,
                  ),
                  onChanged: (_) => _changed(),
                ),
              ),
            ],
          )
        else
          ..._visual(tokens),
        const SizedBox(height: 16),
        ListenableBuilder(
          listenable: widget.dirty,
          builder: (context, _) => V2Button(
            key: const ValueKey('deck-save'),
            label: context.tr(_saving ? 'common.saving' : 'common.save'),
            icon: LucideIcons.save,
            fullWidth: true,
            loading: _saving,
            onPressed: _saving || !widget.dirty.value ? null : _save,
          ),
        ),
      ],
    );
  }
}
