import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../../skin/skin_theme.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/v2_ui.dart';

const _global = [
  'self',
  'nick',
  'name',
  'qqnick',
  'card',
  'pcname',
  'qqnickw',
  'cardw',
  'pcnamew',
  'user',
  'group',
  'date',
  'time',
  'FormFeed',
];
const _context = {
  'uid': 'uid',
  'gid': 'gid',
  'selfId': 'selfId',
  'char.hp': 'char',
  'char.mp': 'char',
  'char.san': 'char',
  'user.trust': 'trust',
  'user.favor': 'favor',
  'list_all_deck': 'allDeck',
  'list_extern_deck': 'externDeck',
  'list_extern_order': 'orders',
  'list_reply_deck': 'replies',
  'list_dice_sister': 'sisters',
  'strSelfName': 'selfName',
  'strSelfNick': 'selfName',
  'strSelfCall': 'selfCall',
  'sample:A|B': 'sample',
  'ran:1~100': 'random',
  'print:uid': 'identity',
  'print:gid': 'identity',
  'print:master': 'identity',
  'print:self': 'identity',
  'len:game.pls': 'players',
  'len:game.gms': 'gms',
  'at:': 'mention',
  'at:self': 'mention',
  'var:x=1': 'assign',
  'var:x?1': 'assign',
  'case:user.trust?0=A&else=B': 'exact',
  'grade:user.trust?1=A&else=B': 'threshold',
  'expired:x': 'expired',
  'wait:100': 'wait',
  'text:文案名': 'text',
};
const _replyOnly = {
  'a|b|c': 'sample',
  'roll:1d100': 'roll',
  'draw:牌堆名': 'deck',
  'deck:牌堆名': 'deck',
  'help:词条': 'help',
  'api:URL': 'api',
};

// Keep TeX groups such as {red} out of the picker. In a math block
// the expression uses double braces and the plain fallback uses single ones.
Iterable<String> _presetNames(String text) sync* {
  final formulaNames = <String>[];
  final ordinary = text.replaceAllMapped(
    RegExp(r'\[\[(math|bar):([\s\S]*?)\]\]'),
    (match) {
      if (match[1] == 'bar') return '';
      final body = match[2]!;
      final split = body.indexOf('|');
      if (split < 0) return '';
      for (final field in RegExp(
        r'\{\{([^{}]+)\}\}',
      ).allMatches(body.substring(0, split))) {
        formulaNames.add(field[1]!);
      }
      return body.substring(split + 1);
    },
  );
  yield* formulaNames;
  for (final m in RegExp(r'(?<!\\)\{([^{}:|\s]+)\}').allMatches(ordinary)) {
    yield m[1]!;
  }
}

Iterable<String> _localNames(String draft) sync* {
  final name = RegExp(
    r'^([^\s.{}:?&|=/\\\x00-\x1f\x7f]{1,128})[?=]',
    unicode: true,
  );
  final assignments = <int>[];
  for (var i = 0; i < draft.length; i++) {
    final char = draft[i];
    if (char == '\\') {
      i++;
      continue;
    }
    if (char == '{') {
      assignments.add(draft.startsWith('{var:', i) ? i + 5 : -1);
    } else if (assignments.isNotEmpty && (char == '}' || char == '&')) {
      final start = assignments.last;
      if (start >= 0 && start < i) {
        final key = name.firstMatch(draft.substring(start, i))?[1];
        if (key != null && utf8.encode(key).length <= 128) yield key;
      }
      if (char == '}') {
        assignments.removeLast();
      } else if (start >= 0) {
        assignments.last = i + 1;
      }
    }
  }
}

// Keep command-only variables first. A per-command meaning (e.g. log.on's
// {name}) must win over global help for the same token.
Map<String, String> templateVariables(
  AppLocalizations l10n,
  Map<String, dynamic> meta, {
  String draft = '',
  bool customReply = false,
  int captures = 0,
}) {
  // The App also lists local variables and text references.
  String help(String key) => l10n.t(
        const {'local', 'reference'}.contains(key)
            ? 'app_native.template_tools.$key'
            : 'visual_editor.variables.$key',
      );
  final fields = <String, String>{};
  final vars = meta['vars'];
  if (vars is List) {
    for (final v in vars.whereType<Map>()) {
      final key = v['name'];
      if (key is String && key.isNotEmpty) {
        fields[key] = (v['desc'] ?? '').toString().trim();
      }
    }
  }
  final presets = meta['presets'];
  for (final value in [
    meta['default'],
    if (presets is Map)
      ...presets.values.whereType<Map>().map((p) => p['value']),
  ]) {
    if (value is! String) continue;
    for (final name in _presetNames(value)) {
      fields.putIfAbsent(name, () => '');
    }
  }
  for (final name in _global) {
    if ((fields[name] ?? '').isEmpty) {
      fields[name] = l10n.t('commands.gvar_$name');
    }
  }
  for (final entry in {..._context, if (customReply) ..._replyOnly}.entries) {
    if ((fields[entry.key] ?? '').isEmpty) {
      fields[entry.key] = help(entry.value);
    }
  }
  if (!customReply) {
    fields.putIfAbsent('game.pls', () => help('players'));
    fields.putIfAbsent('game.gms', () => help('gms'));
  }
  for (final name in _localNames(draft)) {
    fields.putIfAbsent(name, () => help('local'));
  }
  for (var i = 0; i < captures; i++) {
    fields['\$$i'] = help(i == 0 ? 'capture0' : 'capture');
  }
  final references = meta['legacyReferences'];
  if (references is List) {
    for (final name in references.whereType<String>()) {
      fields.putIfAbsent(name, () => help('reference'));
    }
  }
  return {
    for (final e in fields.entries)
      '{${e.key}}': e.value.isEmpty ? help('unknown') : e.value,
  };
}

int replyCaptureSlots(Iterable<(String, String)> conditions) {
  var count = 0;
  for (final (kind, content) in conditions) {
    if (kind == 'prefix' && count < 2) count = 2;
    if (kind != 'regex' || content.isEmpty) continue;
    // The empty alternative always wins, so counting groups does not run
    // the user's expression against any sample data.
    try {
      final slots = RegExp('(?:)|(?:$content)').firstMatch('')!.groupCount + 1;
      if (slots > count) count = slots;
    } on FormatException {
      continue;
    }
  }
  return count;
}

class InsertVariableButton extends StatelessWidget {
  const InsertVariableButton({
    super.key,
    required this.controller,
    required this.options,
    this.onChanged,
  });
  final TextEditingController controller;
  final Map<String, String> Function() options;
  final VoidCallback? onChanged;

  Future<void> _select(BuildContext context) async {
    final value = controller.value;
    final range = value.selection;
    final start = range.isValid ? range.start : value.text.length;
    final end = range.isValid ? range.end : value.text.length;
    final before = value.text.substring(0, start);
    final math = before.lastIndexOf('[[math:');
    final formula =
        math >= 0 &&
        math > before.lastIndexOf(']]') &&
        math > before.lastIndexOf('|');
    final items = options();
    final choices = formula
        ? {
            for (final entry in items.entries)
              if (!entry.key.contains(':') && !entry.key.contains('|'))
                '{${entry.key}}': entry.value,
          }
        : items;
    final token = await showDialog<String>(
      context: context,
      builder: (_) => _VariablePicker(options: choices),
    );
    if (!context.mounted || token == null || controller.text != value.text) {
      return;
    }
    controller.value = TextEditingValue(
      text: value.text.replaceRange(start, end, token),
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context) => V2Button(
    label: context.tr('visual_editor.insert_variable'),
    icon: LucideIcons.braces,
    size: V2ButtonSize.sm,
    variant: V2ButtonVariant.outline,
    onPressed: () => _select(context),
  );
}

class _VariablePicker extends StatefulWidget {
  const _VariablePicker({required this.options});
  final Map<String, String> options;
  @override
  State<_VariablePicker> createState() => _VariablePickerState();
}

class _VariablePickerState extends State<_VariablePicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final matches = widget.options.entries
        .where((e) => '${e.key} ${e.value}'.toLowerCase().contains(query))
        .toList();
    return StudioDialog(
      backgroundColor: tokens.card,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(
        width: 510,
        height: 520,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr('visual_editor.insert_variable'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(LucideIcons.x, size: 18),
                  ),
                ],
              ),
              TextField(
                key: const ValueKey('variable-search'),
                decoration: InputDecoration(
                  hintText: context.tr('app_native.template_tools.search'),
                  prefixIcon: const Icon(LucideIcons.search, size: 17),
                ),
                onChanged: (v) =>
                    setState(() => query = v.trim().toLowerCase()),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: SkinDialogBody(
                  child: matches.isEmpty
                      ? Center(child: Text(context.tr('common.empty')))
                      : ListView.builder(
                          itemCount: matches.length,
                          itemBuilder: (context, index) {
                            final item = matches[index];
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              title: Text(
                                item.key,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 13,
                                  color: tokens.primary,
                                ),
                              ),
                              subtitle: Text(
                                item.value,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.mutedForeground,
                                ),
                              ),
                              onTap: () => Navigator.pop(context, item.key),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
