import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/load_tracker.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/load_failure_banner.dart';
import '../../widgets/studio_drilldown.dart';
import '../../widgets/v2_ui.dart';
import 'modules_rules_decks_pages.dart';

// ============================================================================
// 4. Replies, Causal Rules, Poke Reply, Broadcast & Counters (/replies)
//    Multi-Level Settings Grouped Layout (StudioSettingsPageShell)
// ============================================================================

class RepliesPage extends StatefulWidget {
  const RepliesPage({super.key});

  @override
  State<RepliesPage> createState() => _RepliesPageState();
}

class _RepliesPageState extends State<RepliesPage> {
  final StudioDrillController _drill = StudioDrillController();
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  String _activeCat = 'replies';

  List<Map<String, dynamic>> _replies = const [];
  List<Map<String, dynamic>> _causalRules = const [];
  List<Map<String, dynamic>> _counters = const [];
  String _pokeReply = '';
  String _broadcastMsg = '';
  bool _broadcastActive = false;
  bool _loading = true;
  final LoadTracker _loads = LoadTracker();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _drill.dispose();
    _rev.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    _loads.reset();
    try {
      final res = await Future.wait<dynamic>([
        api.getJson('/api/replies').catchError((_) => const []),
        api.getJson('/api/causal/rules').catchError((_) => const []),
        api.getJson('/api/counters').catchError((_) => const []),
        _loads.track('/api/system/events', api.getJson('/api/system/events?scope=global'), const {}),
        _loads.track('/api/broadcast', api.getJson('/api/broadcast'), const {}),
      ]);
      if (!mounted) return;
      final ev = res[3] is Map ? res[3] as Map : const {};
      final bc = res[4] is Map ? res[4] as Map : const {};
      setState(() {
        _replies = extractExtMaps(res[0]);
        _causalRules = extractExtMaps(res[1]);
        _counters = extractExtMaps(res[2], ['counters']);
        _pokeReply = '${ev['poke_reply'] ?? ''}';
        _broadcastMsg = '${bc['message'] ?? bc['text'] ?? ''}';
        _broadcastActive = bc['active'] == true || _broadcastMsg.isNotEmpty;
        _loading = false;
      });
      _rev.value++;
    } catch (_) {
      _loads.failAll();
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openCustomReplyEditor({Map<String, dynamic>? existing}) {
    _drill.push(
      title: existing == null ? context.tr('app_native.ui.replies_commands_help.s001') : context.tr('app_native.ui.replies_commands_help.s002'),
      builder: (_) => _CustomReplyEditorSubPage(
        existing: existing,
        onSave: (body) async {
          final api = context.read<AppState>().api;
          if (existing != null && existing['id'] != null) {
            await api.putJson('/api/replies/${existing['id']}', body: body);
          } else {
            await api.postJson('/api/replies', body: body);
          }
          await _load();
          if (mounted) _drill.pop();
        },
        onDelete: existing == null || existing['id'] == null
            ? null
            : () async {
                await context
                    .read<AppState>()
                    .api
                    .deleteJson('/api/replies/${existing['id']}');
                await _load();
                if (mounted) _drill.pop();
              },
      ),
    );
  }

  void _openCausalRuleEditor({Map<String, dynamic>? existing}) {
    _drill.push(
      title: existing == null ? context.tr('app_native.ui.replies_commands_help.s003') : context.tr('causal.ed.edit_title'),
      builder: (_) => _CausalRuleEditorSubPage(
        existing: existing,
        onSave: (body) async {
          final api = context.read<AppState>().api;
          if (existing != null && existing['id'] != null) {
            await api.putJson('/api/causal/rules/${existing['id']}', body: body);
          } else {
            await api.postJson('/api/causal/rules', body: body);
          }
          await _load();
          if (mounted) _drill.pop();
        },
        onDelete: existing == null || existing['id'] == null
            ? null
            : () async {
                await context
                    .read<AppState>()
                    .api
                    .deleteJson('/api/causal/rules/${existing['id']}');
                await _load();
                if (mounted) _drill.pop();
              },
      ),
    );
  }

  void _openCounterEditor({Map<String, dynamic>? existing}) {
    _drill.push(
      title: existing == null ? context.tr('app_native.ui.replies_commands_help.s004') : context.tr('app_native.ui.replies_commands_help.s005'),
      builder: (_) => _CounterEditorSubPage(
        existing: existing,
        onSave: (name, val) async {
          await context.read<AppState>().api.postJson('/api/counters', body: {
            'name': name,
            'value': val,
          });
          await _load();
          if (mounted) _drill.pop();
        },
        onDelete: existing == null
            ? null
            : () async {
                final n = Uri.encodeComponent(
                  '${existing['name'] ?? existing['key'] ?? ''}',
                );
                await context.read<AppState>().api.deleteJson('/api/counters/$n');
                await _load();
                if (mounted) _drill.pop();
              },
      ),
    );
  }

  Widget _buildSection(BuildContext context, String catId) {
    final body = _buildSectionBody(context, catId);
    if (_loading || !_loads.hasFailures) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [LoadFailureBanner(onRetry: _load), body],
    );
  }

  Widget _buildSectionBody(BuildContext context, String catId) {
    final tokens = AppTokens.of(context);
    if (_loading) return const StudioDelayedSpinner();

    switch (catId) {
      case 'replies':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioGroupedSection(
              title: context.tr('app_native.ui.replies_commands_help.s006', {'p0': '${_replies.length}'}),
              footer: context.tr('app_native.ui.replies_commands_help.s007'),
              children: [
                if (_replies.isEmpty)
                  StudioGroupedRow(
                    title: context.tr('app_native.ui.replies_commands_help.s008'),
                    subtitle: context.tr('app_native.ui.replies_commands_help.s009'),
                  )
                else
                  for (final r in _replies)
                    StudioGroupedRow(
                      title: '${r['name'] ?? r['pattern'] ?? '#${r['id']}'}',
                      subtitle:
                          '[${r['matchType'] ?? r['match_type'] ?? 'keyword'}] ${r['pattern'] ?? ''} → ${r['reply'] ?? (r['replies'] is List && (r['replies'] as List).isNotEmpty ? (r['replies'] as List).first : '')}',
                      showChevron: true,
                      onTap: () => _openCustomReplyEditor(existing: r),
                    ),
                StudioGroupedRow(
                  leading:
                      Icon(LucideIcons.plus, size: 18, color: tokens.primary),
                  title: context.tr('app_native.ui.replies_commands_help.s001'),
                  titleColor: tokens.primary,
                  showChevron: true,
                  onTap: () => _openCustomReplyEditor(),
                ),
              ],
            ),
          ],
        );

      case 'causal':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioGroupedSection(
              title: context.tr('app_native.ui.replies_commands_help.s010', {'p0': '${_causalRules.length}'}),
              footer: context.tr('app_native.ui.replies_commands_help.s011'),
              children: [
                if (_causalRules.isEmpty)
                  StudioGroupedRow(
                    title: context.tr('app_native.ui.replies_commands_help.s012'),
                    subtitle: context.tr('app_native.ui.replies_commands_help.s013'),
                  )
                else
                  for (final r in _causalRules)
                    StudioGroupedRow(
                      title: '${r['name'] ?? '#${r['id']}'}',
                      subtitle:
                          context.tr('app_native.ui.replies_commands_help.s014', {'p0': '${r['conditions'] is List ? (r['conditions'] as List).length : 0}', 'p1': '${r['actions'] is List ? (r['actions'] as List).length : 0}'}),
                      trailing: V2Switch(
                        value: r['enabled'] != false,
                        onChanged: (v) async {
                          await context.read<AppState>().api.postJson(
                            '/api/causal/rules/${r['id']}/toggle',
                            body: {'enabled': v},
                          );
                          await _load();
                        },
                      ),
                      showChevron: true,
                      onTap: () => _openCausalRuleEditor(existing: r),
                    ),
                StudioGroupedRow(
                  leading:
                      Icon(LucideIcons.plus, size: 18, color: tokens.primary),
                  title: context.tr('app_native.ui.replies_commands_help.s003'),
                  titleColor: tokens.primary,
                  showChevron: true,
                  onTap: () => _openCausalRuleEditor(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            StudioGroupedSection(
              children: [
                StudioGroupedRow(
                  leading: Icon(
                    LucideIcons.rotateCcw,
                    size: 18,
                    color: tokens.foreground.withValues(alpha: 0.8),
                  ),
                  title: context.tr('app_native.ui.replies_commands_help.s015'),
                  onTap: () async {
                    await context
                        .read<AppState>()
                        .api
                        .postJson('/api/causal/cooldowns/clear')
                        .catchError((_) => null);
                    if (context.mounted) {
                      showExtToast(context, context.tr('app_native.ui.replies_commands_help.s016'));
                    }
                  },
                ),
              ],
            ),
          ],
        );

      case 'counters':
        return StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s017', {'p0': '${_counters.length}'}),
          footer: context.tr('app_native.ui.replies_commands_help.s018'),
          children: [
            if (_counters.isEmpty)
              StudioGroupedRow(title: context.tr('counter.empty'))
            else
              for (final c in _counters)
                StudioGroupedRow(
                  title: '${c['name'] ?? c['key'] ?? ''}',
                  value: '${c['value'] ?? 0}',
                  valueMono: true,
                  showChevron: true,
                  onTap: () => _openCounterEditor(existing: c),
                ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
              title: context.tr('app_native.ui.replies_commands_help.s004'),
              titleColor: tokens.primary,
              showChevron: true,
              onTap: () => _openCounterEditor(),
            ),
          ],
        );

      case 'poke':
        return _SingleTextSettingSection(
          sectionTitle: context.tr('app_native.ui.replies_commands_help.s019'),
          footer: context.tr('app_native.ui.replies_commands_help.s020'),
          initialText: _pokeReply,
          hintText: context.tr('app_native.ui.replies_commands_help.s021'),
          saveLabel: context.tr('app_native.ui.replies_commands_help.s022'),
          onSave: (txt) async {
            if (refuseUnreadSave(context, _loads, '/api/system/events')) return;
            await context.read<AppState>().api.putJson('/api/system/events', body: {
              'scope': 'global',
              'values': {'poke_reply': txt},
            });
            await _load();
            if (context.mounted) showExtToast(context, context.tr('app_native.ui.replies_commands_help.s023'));
          },
        );

      case 'broadcast':
        return _SingleTextSettingSection(
          sectionTitle: context.tr('app_native.ui.replies_commands_help.s024'),
          footer: context.tr('app_native.ui.replies_commands_help.s025'),
          initialText: _broadcastMsg,
          hintText: context.tr('app_native.ui.replies_commands_help.s026'),
          saveLabel: context.tr('app_native.ui.replies_commands_help.s027'),
          destructiveLabel: _broadcastActive ? context.tr('app_native.ui.replies_commands_help.s028') : null,
          onDestructive: _broadcastActive
              ? () async {
                  await context.read<AppState>().api.deleteJson('/api/broadcast');
                  await _load();
                  if (context.mounted) showExtToast(context, context.tr('app_native.ui.replies_commands_help.s029'));
                }
              : null,
          onSave: (txt) async {
            if (refuseUnreadSave(context, _loads, '/api/broadcast')) return;
            final api = context.read<AppState>().api;
            if (txt.isEmpty) {
              await api.deleteJson('/api/broadcast');
            } else {
              await api.postJson('/api/broadcast', body: {
                'message': txt,
                'text': txt,
              });
            }
            await _load();
            if (context.mounted) showExtToast(context, context.tr('app_native.ui.replies_commands_help.s030'));
          },
        );

      case 'tester':
      default:
        return const _ReplyMatchTesterSection();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final categories = [
      StudioSettingsCategory(
        id: 'replies',
        group: context.tr('app_native.ui.replies_commands_help.s031'),
        icon: LucideIcons.messageSquareText,
        title: context.tr('nav.custom_replies'),
        value: context.tr('app_native.ui.replies_commands_help.s032', {'p0': '${_replies.length}'}),
      ),
      StudioSettingsCategory(
        id: 'causal',
        group: context.tr('app_native.ui.replies_commands_help.s031'),
        icon: LucideIcons.gitBranch,
        title: context.tr('replies.tab_causal'),
        value: context.tr('app_native.ui.replies_commands_help.s032', {'p0': '${_causalRules.length}'}),
      ),
      StudioSettingsCategory(
        id: 'counters',
        group: context.tr('app_native.ui.replies_commands_help.s031'),
        icon: LucideIcons.hash,
        title: context.tr('app_native.ui.replies_commands_help.s033'),
        value: context.tr('app_native.ui.replies_commands_help.s034', {'p0': '${_counters.length}'}),
      ),
      StudioSettingsCategory(
        id: 'poke',
        group: context.tr('app_native.ui.replies_commands_help.s035'),
        icon: LucideIcons.hand,
        title: context.tr('commands.text_labels.poke'),
        value: _pokeReply.isEmpty ? context.tr('banlist.cloudban_token_unset_ph') : context.tr('app_native.ui.replies_commands_help.s036'),
      ),
      StudioSettingsCategory(
        id: 'broadcast',
        group: context.tr('app_native.ui.replies_commands_help.s035'),
        icon: LucideIcons.megaphone,
        title: context.tr('app_native.ui.replies_commands_help.s037'),
        value: _broadcastActive ? context.tr('app_native.ui.replies_commands_help.s038') : context.tr('app_native.ui.replies_commands_help.s039'),
      ),
      StudioSettingsCategory(
        id: 'tester',
        group: context.tr('app_native.ui.replies_commands_help.s040'),
        icon: LucideIcons.play,
        title: context.tr('app_native.ui.replies_commands_help.s041'),
      ),
    ];

    return ListenableBuilder(
      listenable: _rev,
      builder: (context, _) {
        return StudioSettingsPageShell(
          pageTitle: l10n.t('nav.replies'),
          categories: categories,
          activeCategoryId: _activeCat,
          onSelectCategory: (id) => setState(() => _activeCat = id),
          drillController: _drill,
          sectionBuilder: _buildSection,
        );
      },
    );
  }
}

// ── Replies Sub-Pages ──────────────────────────────────────────────────────

class _CustomReplyEditorSubPage extends StatefulWidget {
  const _CustomReplyEditorSubPage({
    required this.existing,
    required this.onSave,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final Future<void> Function(Map<String, dynamic> body) onSave;
  final Future<void> Function()? onDelete;

  @override
  State<_CustomReplyEditorSubPage> createState() =>
      _CustomReplyEditorSubPageState();
}

class _CustomReplyEditorSubPageState extends State<_CustomReplyEditorSubPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _patternCtrl;
  late final TextEditingController _repliesCtrl;
  late final TextEditingController _probCtrl;
  late final TextEditingController _cdCtrl;
  late String _matchType;
  late bool _enabled;
  bool _saving = false;

  static List<(String, String)> get _matchTypes =>
      [
    ('keyword', appTr('app_native.ui.replies_commands_help.s042')),
    ('prefix', appTr('app_native.ui.replies_commands_help.s043')),
    ('exact', appTr('app_native.ui.replies_commands_help.s044')),
    ('regex', appTr('app_native.ui.replies_commands_help.s045')),
  ];

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _nameCtrl = TextEditingController(text: '${ex?['name'] ?? ''}');
    _patternCtrl = TextEditingController(
      text: '${ex?['pattern'] ?? ex?['keyword'] ?? ''}',
    );
    _repliesCtrl = TextEditingController(
      text: ex?['replies'] is List
          ? (ex!['replies'] as List).join('\n')
          : '${ex?['reply'] ?? ''}',
    );
    _probCtrl = TextEditingController(
      text: '${ex?['prob'] ?? ex?['probability'] ?? 100}',
    );
    _cdCtrl = TextEditingController(text: '${ex?['cooldown'] ?? 0}');
    _matchType = '${ex?['matchType'] ?? ex?['match_type'] ?? 'keyword'}';
    _enabled = ex?['enabled'] != false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _patternCtrl.dispose();
    _repliesCtrl.dispose();
    _probCtrl.dispose();
    _cdCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pattern = _patternCtrl.text.trim();
    final lines = _repliesCtrl.text
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (pattern.isEmpty || lines.isEmpty) {
      showExtToast(context, context.tr('app_native.ui.replies_commands_help.s046'));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.onSave({
        'name': _nameCtrl.text.trim().isEmpty ? pattern : _nameCtrl.text.trim(),
        'matchType': _matchType,
        'pattern': pattern,
        'reply': lines.first,
        'replies': lines,
        'prob': (int.tryParse(_probCtrl.text.trim()) ?? 100).clamp(1, 100),
        'cooldown': (int.tryParse(_cdCtrl.text.trim()) ?? 0).clamp(0, 86400),
        'enabled': _enabled,
      });
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.replies_commands_help.s047', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('replies.cond_label'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(context.tr('causal.ed.name'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(hintText: context.tr('app_native.ui.replies_commands_help.s048')),
                  ),
                  const SizedBox(height: 12),
                  Text(context.tr('app_native.ui.replies_commands_help.s049'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _patternCtrl,
                    decoration: InputDecoration(hintText: context.tr('app_native.ui.replies_commands_help.s050')),
                  ),
                ],
              ),
            ),
            StudioGroupedRow(
              title: context.tr('app_native.ui.replies_commands_help.s051'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s052'),
          children: [
            for (final (v, label) in _matchTypes)
              StudioGroupedRow(
                title: label,
                trailing: v == _matchType
                    ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                    : null,
                onTap: () => setState(() => _matchType = v),
              ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s053'),
          footer: context.tr('app_native.ui.replies_commands_help.s054'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _repliesCtrl,
                    minLines: 5,
                    maxLines: 12,
                    decoration: InputDecoration(
                      hintText: context.tr('app_native.ui.replies_commands_help.s055'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.tr('app_native.ui.replies_commands_help.s056'),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: tokens.mutedForeground)),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _probCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(fontFamily: 'monospace'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.tr('app_native.ui.replies_commands_help.s057'),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: tokens.mutedForeground)),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _cdCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(fontFamily: 'monospace'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.replies_commands_help.s058') : context.tr('app_native.ui.replies_commands_help.s059'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
        if (widget.onDelete != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: context.tr('app_native.ui.replies_commands_help.s060'),
                destructive: true,
                onTap: () => widget.onDelete!(),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _CausalRuleEditorSubPage extends StatefulWidget {
  const _CausalRuleEditorSubPage({
    required this.existing,
    required this.onSave,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final Future<void> Function(Map<String, dynamic> body) onSave;
  final Future<void> Function()? onDelete;

  @override
  State<_CausalRuleEditorSubPage> createState() =>
      _CausalRuleEditorSubPageState();
}

class _CausalRuleEditorSubPageState extends State<_CausalRuleEditorSubPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _condCtrl;
  late final TextEditingController _repliesCtrl;
  late String _condType;
  late bool _enabled;
  bool _saving = false;

  static List<(String, String)> get _condTypes =>
      [
    ('search', appTr('app_native.ui.replies_commands_help.s061')),
    ('keyword', appTr('app_native.ui.replies_commands_help.s062')),
    ('prefix', appTr('app_native.ui.replies_commands_help.s043')),
    ('regex', appTr('app_native.ui.replies_commands_help.s063')),
  ];

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    final initCond = ex?['conditions'] is List && (ex!['conditions'] as List).isNotEmpty
        ? (ex['conditions'] as List).first as Map
        : const {};
    final initAct = ex?['actions'] is List && (ex!['actions'] as List).isNotEmpty
        ? (ex['actions'] as List).first as Map
        : const {};
    _nameCtrl = TextEditingController(text: '${ex?['name'] ?? ''}');
    _condCtrl = TextEditingController(text: '${initCond['content'] ?? ''}');
    _repliesCtrl = TextEditingController(
      text: initAct['replies'] is List
          ? (initAct['replies'] as List)
              .map((e) => e is Map ? (e['text'] ?? e['content'] ?? '') : '$e')
              .join('\n')
          : '',
    );
    _condType = '${initCond['type'] ?? 'search'}';
    _enabled = ex?['enabled'] != false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _condCtrl.dispose();
    _repliesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final cond = _condCtrl.text.trim();
    if (cond.isEmpty) {
      showExtToast(context, context.tr('app_native.ui.replies_commands_help.s064'));
      return;
    }
    final replyLines = _repliesCtrl.text
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    setState(() => _saving = true);
    try {
      await widget.onSave({
        'name': _nameCtrl.text.trim().isEmpty ? cond : _nameCtrl.text.trim(),
        'enabled': _enabled,
        'conditions': [
          {'type': _condType, 'content': cond},
        ],
        'actions': [
          {
            'type': 'reply',
            'replies': [
              for (final line in replyLines) {'text': line, 'weight': 1},
            ],
          },
        ],
      });
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.replies_commands_help.s047', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s065'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(context.tr('causal.ed.name'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(hintText: context.tr('app_native.ui.replies_commands_help.s066')),
                  ),
                  const SizedBox(height: 12),
                  Text(context.tr('app_native.ui.replies_commands_help.s067'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _condCtrl,
                    decoration: InputDecoration(hintText: context.tr('app_native.ui.replies_commands_help.s068')),
                  ),
                ],
              ),
            ),
            StudioGroupedRow(
              title: context.tr('app_native.ui.replies_commands_help.s069'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s070'),
          children: [
            for (final (v, label) in _condTypes)
              StudioGroupedRow(
                title: label,
                trailing: v == _condType
                    ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                    : null,
                onTap: () => setState(() => _condType = v),
              ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s071'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                controller: _repliesCtrl,
                minLines: 4,
                maxLines: 10,
                decoration: InputDecoration(hintText: context.tr('app_native.ui.replies_commands_help.s072')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.replies_commands_help.s058') : context.tr('app_native.ui.replies_commands_help.s073'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
        if (widget.onDelete != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: context.tr('app_native.ui.replies_commands_help.s074'),
                destructive: true,
                onTap: () => widget.onDelete!(),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _CounterEditorSubPage extends StatefulWidget {
  const _CounterEditorSubPage({
    required this.existing,
    required this.onSave,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final Future<void> Function(String name, int val) onSave;
  final Future<void> Function()? onDelete;

  @override
  State<_CounterEditorSubPage> createState() => _CounterEditorSubPageState();
}

class _CounterEditorSubPageState extends State<_CounterEditorSubPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _valCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: '${widget.existing?['name'] ?? widget.existing?['key'] ?? ''}',
    );
    _valCtrl = TextEditingController(text: '${widget.existing?['value'] ?? 0}');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _valCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s075'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(context.tr('app_native.ui.replies_commands_help.s076'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameCtrl,
                    readOnly: widget.existing != null,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: InputDecoration(hintText: context.tr('app_native.ui.replies_commands_help.s077')),
                  ),
                  const SizedBox(height: 12),
                  Text(context.tr('app_native.ui.replies_commands_help.s078'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _valCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontFamily: 'monospace'),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.replies_commands_help.s058') : context.tr('app_native.ui.replies_commands_help.s079'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving
              ? null
              : () async {
                  final name = _nameCtrl.text.trim();
                  if (name.isEmpty) {
                    showExtToast(context, context.tr('app_native.ui.replies_commands_help.s080'));
                    return;
                  }
                  setState(() => _saving = true);
                  try {
                    await widget.onSave(
                      name,
                      int.tryParse(_valCtrl.text.trim()) ?? 0,
                    );
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
        ),
        if (widget.onDelete != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: context.tr('app_native.ui.replies_commands_help.s081'),
                destructive: true,
                onTap: () => widget.onDelete!(),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _SingleTextSettingSection extends StatefulWidget {
  const _SingleTextSettingSection({
    required this.sectionTitle,
    required this.footer,
    required this.initialText,
    required this.hintText,
    required this.saveLabel,
    required this.onSave,
    this.destructiveLabel,
    this.onDestructive,
  });

  final String sectionTitle;
  final String footer;
  final String initialText;
  final String hintText;
  final String saveLabel;
  final Future<void> Function(String text) onSave;
  final String? destructiveLabel;
  final Future<void> Function()? onDestructive;

  @override
  State<_SingleTextSettingSection> createState() =>
      _SingleTextSettingSectionState();
}

class _SingleTextSettingSectionState extends State<_SingleTextSettingSection> {
  late final TextEditingController _ctrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialText);
  }

  @override
  void didUpdateWidget(covariant _SingleTextSettingSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialText != widget.initialText &&
        _ctrl.text == oldWidget.initialText) {
      _ctrl.text = widget.initialText;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: widget.sectionTitle,
          footer: widget.footer,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                controller: _ctrl,
                minLines: 4,
                maxLines: 10,
                decoration: InputDecoration(hintText: widget.hintText),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.replies_commands_help.s058') : widget.saveLabel,
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving
              ? null
              : () async {
                  setState(() => _saving = true);
                  try {
                    await widget.onSave(_ctrl.text.trim());
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
        ),
        if (widget.destructiveLabel != null && widget.onDestructive != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.circleX,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: widget.destructiveLabel!,
                destructive: true,
                onTap: () => widget.onDestructive!(),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ReplyMatchTesterSection extends StatefulWidget {
  const _ReplyMatchTesterSection();

  @override
  State<_ReplyMatchTesterSection> createState() =>
      _ReplyMatchTesterSectionState();
}

class _ReplyMatchTesterSectionState extends State<_ReplyMatchTesterSection> {
  String _mode = 'replies'; // replies | causal
  final TextEditingController _ctrl = TextEditingController();
  String? _output;
  bool _running = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    final api = context.read<AppState>().api;
    setState(() => _running = true);
    try {
      final res = _mode == 'causal'
          ? await api.postJson('/api/causal/rules/test', body: {
              'msg': text,
              'userId': '10001',
              'groupId': '100001',
              'nick': 'Tester',
            })
          : await api.postJson('/api/replies/test', body: {
              'msg': text,
              'text': text,
              'userId': '10001',
              'groupId': '100001',
              'nick': 'Tester',
            });
      if (mounted) {
        setState(
          () => _output = const JsonEncoder.withIndent('  ').convert(res),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _output = context.tr('app_native.ui.replies_commands_help.s082', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s083'),
          children: [
            StudioGroupedRow(
              title: context.tr('app_native.ui.replies_commands_help.s084'),
              trailing: _mode == 'replies'
                  ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                  : null,
              onTap: () => setState(() => _mode = 'replies'),
            ),
            StudioGroupedRow(
              title: context.tr('app_native.ui.replies_commands_help.s085'),
              trailing: _mode == 'causal'
                  ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                  : null,
              onTap: () => setState(() => _mode = 'causal'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s086'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      decoration: InputDecoration(
                        hintText: context.tr('app_native.ui.replies_commands_help.s087'),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _run(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.sm,
                    icon: LucideIcons.play,
                    label: _running ? context.tr('settings.heartbeat_testing') : context.tr('settings.censor_test_title'),
                    loading: _running,
                    onPressed: _running ? null : _run,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_output != null) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: context.tr('app_native.ui.replies_commands_help.s088'),
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: SelectableText(
                  _output!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontFamily: 'monospace',
                    height: 1.5,
                    color: tokens.foreground,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// ============================================================================
// 5. Commands, Reply Templates & Personas Page (/commands) — Multi-Level V2
// ============================================================================

class CommandsPage extends StatefulWidget {
  const CommandsPage({super.key});

  @override
  State<CommandsPage> createState() => _CommandsPageState();
}

class _CommandsPageState extends State<CommandsPage> {
  final StudioDrillController _drill = StudioDrillController();
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  String _tab = 'commands'; // commands | texts | personas
  String _lang = 'zh-CN';
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _commands = const [];
  Map<String, dynamic> _allTexts = const {};
  List<Map<String, dynamic>> _personas = const [];
  String? _activePersonaId;
  Set<String> _personaPool = const {};
  bool _loading = true;
  final LoadTracker _loads = LoadTracker();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _drill.dispose();
    _rev.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    _loads.reset();
    try {
      final encLang = Uri.encodeQueryComponent(_lang);
      final res = await Future.wait<dynamic>([
        api.getJson('/api/commands?lang=$encLang').catchError((_) => const []),
        _loads.track('/api/i18n/all', api.getJson('/api/i18n/all?lang=$encLang'), const {}),
        api.getJson('/api/personas').catchError((_) => const []),
        _loads.track('/api/personas/active', api.getJson('/api/personas/active'), const {}),
      ]);
      if (!mounted) return;
      final activeMap = res[3] is Map<String, dynamic>
          ? res[3] as Map<String, dynamic>
          : const {};
      final rawPool = activeMap['pool'];
      setState(() {
        _commands = extractExtMaps(res[0]);
        _allTexts = res[1] is Map<String, dynamic>
            ? Map<String, dynamic>.from(res[1] as Map)
            : const {};
        _personas = extractExtMaps(res[2]);
        _activePersonaId = activeMap['activeId']?.toString() ??
            activeMap['globalId']?.toString() ??
            activeMap['id']?.toString();
        _personaPool = rawPool is List
            ? rawPool.map((e) => e.toString()).toSet()
            : const {};
        _loading = false;
      });
      _rev.value++;
    } catch (_) {
      _loads.failAll();
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _togglePool(String pid) async {
    // The whole pool is written back; an unread pool would drop every entry.
    if (refuseUnreadSave(context, _loads, '/api/personas/active')) return;
    final next = Set<String>.from(_personaPool);
    if (next.contains(pid)) {
      next.remove(pid);
    } else {
      next.add(pid);
    }
    try {
      await context
          .read<AppState>()
          .api
          .putJson('/api/personas/pool', body: {'pool': next.toList()});
      await _load();
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.replies_commands_help.s089', {'p0': '$e'}));
    }
  }

  void _openTemplateEditorSubPage(String key, String currentText) {
    if (refuseUnreadSave(context, _loads, '/api/i18n/all')) return;
    _drill.push(
      title: context.tr('app_native.ui.replies_commands_help.s090'),
      builder: (_) => _TemplateKeyEditorSubPage(
        templateKey: key,
        lang: _lang,
        initialText: currentText,
        onSaved: () async {
          await _load();
          if (mounted) _drill.pop();
        },
      ),
    );
  }

  void _openCommandDetail(Map<String, dynamic> cmd) {
    final cmdText = '${cmd['cmd'] ?? cmd['name'] ?? '—'}';
    final title = '${cmd['title'] ?? cmdText}';
    final desc = '${cmd['desc'] ?? ''}'.trim();
    final example = '${cmd['example'] ?? ''}'.trim();
    final category = '${cmd['category'] ?? ''}'.trim();
    final rawReplies = cmd['replies'];
    final replyKeys = <(String, String)>[];
    if (rawReplies is List) {
      for (final r in rawReplies) {
        if (r is Map) {
          final k = '${r['key'] ?? ''}';
          if (k.isNotEmpty) {
            replyKeys.add((k, '${r['label'] ?? r['desc'] ?? k}'));
          }
        } else {
          final k = r.toString();
          if (k.isNotEmpty) replyKeys.add((k, k));
        }
      }
    }

    _drill.push(
      title: cmdText,
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: context.tr('app_native.ui.replies_commands_help.s091'),
                footer: desc.isEmpty ? null : desc,
                children: [
                  StudioGroupedRow(
                    title: title,
                    subtitle: cmdText,
                    badge: category.isNotEmpty
                        ? V2Badge(
                            label: category,
                            variant: V2BadgeVariant.neutral,
                          )
                        : null,
                  ),
                  if (example.isNotEmpty)
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.terminal,
                        size: 18,
                        color: tokens.primary,
                      ),
                      title: context.tr('app_native.ui.replies_commands_help.s092'),
                      subtitle: example,
                      trailing: V2Button(
                        variant: V2ButtonVariant.outline,
                        size: V2ButtonSize.sm,
                        icon: LucideIcons.copy,
                        label: context.tr('about.update_error_copy'),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: example));
                          showExtToast(c, context.tr('app_native.ui.replies_commands_help.s093'));
                        },
                      ),
                    ),
                ],
              ),
              if (replyKeys.isNotEmpty) ...[
                const SizedBox(height: 16),
                StudioGroupedSection(
                  title: context.tr('app_native.ui.replies_commands_help.s094', {'p0': '${replyKeys.length}'}),
                  footer: context.tr('app_native.ui.replies_commands_help.s095'),
                  children: [
                    for (final (k, lbl) in replyKeys)
                      StudioGroupedRow(
                        title: lbl,
                        subtitle: '${_allTexts[k] ?? k}',
                        showChevron: true,
                        onTap: () => _openTemplateEditorSubPage(
                          k,
                          '${_allTexts[k] ?? ''}',
                        ),
                      ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  void _openPersonaDetail(Map<String, dynamic> initialPersona) {
    final pid = '${initialPersona['id'] ?? ''}';
    _drill.push(
      title: initialPersona['name']?.toString() ?? context.tr('app_native.ui.replies_commands_help.s096'),
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final p = _personas.firstWhere(
            (x) => '${x['id'] ?? ''}' == pid,
            orElse: () => initialPersona,
          );
          final isActive =
              p['id']?.toString() == _activePersonaId || p['active'] == true;
          final inPool = _personaPool.contains(pid);
          final builtin = p['builtin'] == true;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: context.tr('app_native.ui.replies_commands_help.s097'),
                footer: p['description']?.toString(),
                children: [
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.sparkles,
                      size: 18,
                      color: tokens.primary,
                    ),
                    title: p['name']?.toString() ?? '#$pid',
                    subtitle: p['author']?.toString(),
                    badge: isActive
                        ? V2Badge(
                            label: context.tr('app_native.ui.replies_commands_help.s098'),
                            variant: V2BadgeVariant.success,
                            dot: true,
                          )
                        : null,
                  ),
                  StudioGroupedRow(
                    title: context.tr('app_native.ui.replies_commands_help.s099'),
                    subtitle: context.tr('app_native.ui.replies_commands_help.s100'),
                    trailing: V2Switch(
                      value: inPool,
                      onChanged: (_) => _togglePool(pid),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (!isActive)
                V2Button(
                  label: context.tr('app_native.ui.replies_commands_help.s101'),
                  icon: LucideIcons.check,
                  fullWidth: true,
                  onPressed: () async {
                    await context
                        .read<AppState>()
                        .api
                        .postJson('/api/personas/$pid/activate');
                    await _load();
                  },
                ),
              if (!builtin && pid.isNotEmpty) ...[
                const SizedBox(height: 14),
                StudioGroupedSection(
                  children: [
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.trash2,
                        size: 18,
                        color: tokens.destructive,
                      ),
                      title: context.tr('app_native.ui.replies_commands_help.s102'),
                      destructive: true,
                      onTap: () async {
                        await context
                            .read<AppState>()
                            .api
                            .deleteJson('/api/personas/$pid');
                        await _load();
                        if (mounted) _drill.pop();
                      },
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  void _openCreatePersonaSubPage() {
    _drill.push(
      title: context.tr('app_native.ui.replies_commands_help.s103'),
      builder: (_) => _CreatePersonaSubPage(
        onCreated: () async {
          await _load();
          if (mounted) _drill.pop();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    return StudioDrillDownScaffold(
      controller: _drill,
      rootBuilder: (context) {
        final q = _searchCtrl.text.trim().toLowerCase();
        final filteredCmds = q.isEmpty
            ? _commands
            : _commands.where((c) {
                return '${c['cmd'] ?? c['name'] ?? ''} ${c['title'] ?? ''} ${c['category'] ?? ''} ${c['desc'] ?? ''}'
                    .toLowerCase()
                    .contains(q);
              }).toList();

        final textEntries = _allTexts.entries.where((e) {
          if (q.isEmpty) return true;
          return '${e.key} ${e.value}'.toLowerCase().contains(q);
        }).toList()
          ..sort((a, b) => a.key.compareTo(b.key));

        return LayoutBuilder(
          builder: (context, constraints) {
            final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
            return RefreshIndicator(
              color: tokens.primary,
              onRefresh: _load,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        V2PageHeader(
                          title: l10n.t('nav.commands'),
                          actions: _tab == 'personas'
                              ? V2Button(
                                  size: V2ButtonSize.sm,
                                  icon: LucideIcons.plus,
                                  label: context.tr('app_native.ui.replies_commands_help.s104'),
                                  onPressed: _openCreatePersonaSubPage,
                                )
                              : V2Button(
                                  variant: V2ButtonVariant.outline,
                                  size: V2ButtonSize.sm,
                                  icon: LucideIcons.download,
                                  label: context.tr('app_native.ui.replies_commands_help.s105'),
                                  onPressed: () async {
                                    try {
                                      final bytes = await context
                                          .read<AppState>()
                                          .api
                                          .getBytes('/api/templates/export');
                                      if (context.mounted) {
                                        await saveDownloadedBytes(
                                          context,
                                          filename: 'templates_$_lang.json',
                                          bytes: bytes,
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        showExtToast(context, context.tr('app_native.ui.replies_commands_help.s106', {'p0': '$e'}));
                                      }
                                    }
                                  },
                                ),
                        ),
                        const SizedBox(height: 16),
                        StudioFilterToolbar(
                          tabs: StudioSegmentedControl<String>(
                            value: _tab,
                            options: [
                              V2SelectOption(
                                value: 'commands',
                                label: context.tr('app_native.ui.replies_commands_help.s107', {'p0': '${_commands.length}'}),
                              ),
                              V2SelectOption(
                                value: 'texts',
                                label: context.tr('app_native.ui.replies_commands_help.s108', {'p0': '${_allTexts.length}'}),
                              ),
                              V2SelectOption(
                                value: 'personas',
                                label: context.tr('app_native.ui.replies_commands_help.s109', {'p0': '${_personas.length}'}),
                              ),
                            ],
                            onChanged: (v) => setState(() => _tab = v),
                          ),
                          search: _tab != 'personas'
                              ? StudioSearchField(
                                  controller: _searchCtrl,
                                  hintText: l10n.t('common.search'),
                                  onChanged: (_) => setState(() {}),
                                )
                              : null,
                          trailing: _tab != 'personas'
                              ? [
                                  V2Select<String>(
                                    value: _lang,
                                    width: 120,
                                    height: 36,
                                    options: [
                                      V2SelectOption(
                                          value: 'zh-CN', label: context.tr('language.zh-Hans')),
                                      V2SelectOption(
                                          value: 'zh-TW', label: context.tr('language.zh-Hant')),
                                      V2SelectOption(
                                          value: 'en-US', label: 'English'),
                                      V2SelectOption(
                                          value: 'ja-JP', label: context.tr('language.ja')),
                                    ],
                                    onChanged: (v) {
                                      setState(() => _lang = v);
                                      _load();
                                    },
                                  ),
                                ]
                              : const [],
                        ),
                        const SizedBox(height: 16),
                        if (!_loading && _loads.hasFailures)
                          LoadFailureBanner(onRetry: _load),
                        if (_loading)
                          const StudioDelayedSpinner()
                        else if (_tab == 'commands')
                          filteredCmds.isEmpty
                              ? V2EmptyState(
                                  icon: LucideIcons.bookText,
                                  title: l10n.t('common.none'),
                                )
                              : StudioGroupedSection(
                                  children: [
                                    for (final c in filteredCmds)
                                      StudioGroupedRow(
                                        title:
                                            '${c['cmd'] ?? c['name'] ?? '—'}${c['title'] != null ? ' · ${c['title']}' : ''}',
                                        subtitle: [
                                          if ('${c['desc'] ?? ''}'.isNotEmpty)
                                            '${c['desc']}',
                                          if ('${c['example'] ?? ''}'.isNotEmpty)
                                            context.tr('app_native.ui.replies_commands_help.s110', {'p0': '${c['example']}'}),
                                        ].join(' · '),
                                        badge: c['category'] != null
                                            ? V2Badge(
                                                label: '${c['category']}',
                                                variant: V2BadgeVariant.neutral,
                                              )
                                            : null,
                                        showChevron: true,
                                        onTap: () => _openCommandDetail(c),
                                      ),
                                  ],
                                )
                        else if (_tab == 'texts')
                          textEntries.isEmpty
                              ? V2EmptyState(
                                  icon: LucideIcons.fileText,
                                  title: l10n.t('common.none'),
                                )
                              : StudioGroupedSection(
                                  title: context.tr('app_native.ui.replies_commands_help.s111'),
                                  children: [
                                    for (final e in textEntries.take(150))
                                      StudioGroupedRow(
                                        title: e.key,
                                        subtitle: '${e.value}',
                                        showChevron: true,
                                        onTap: () => _openTemplateEditorSubPage(
                                          e.key,
                                          '${e.value}',
                                        ),
                                      ),
                                  ],
                                )
                        else if (_personas.isEmpty)
                          V2EmptyState(
                            icon: LucideIcons.sparkles,
                            title: l10n.t('common.none'),
                          )
                        else
                          StudioGroupedSection(
                            title: context.tr('app_native.ui.replies_commands_help.s112', {'p0': '${_personaPool.length}'}),
                            children: [
                              for (final p in _personas)
                                StudioGroupedRow(
                                  title: p['name']?.toString() ?? '#${p['id']}',
                                  subtitle: p['description']?.toString() ??
                                      p['author']?.toString(),
                                  badge: p['id']?.toString() ==
                                              _activePersonaId ||
                                          p['active'] == true
                                      ? V2Badge(
                                          label: context.tr('app_native.ui.replies_commands_help.s098'),
                                          variant: V2BadgeVariant.success,
                                          dot: true,
                                        )
                                      : (_personaPool.contains('${p['id']}')
                                          ? V2Badge(
                                              label: context.tr('app_native.ui.replies_commands_help.s113'),
                                              variant: V2BadgeVariant.info,
                                            )
                                          : null),
                                  showChevron: true,
                                  onTap: () => _openPersonaDetail(p),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _TemplateKeyEditorSubPage extends StatefulWidget {
  const _TemplateKeyEditorSubPage({
    required this.templateKey,
    required this.lang,
    required this.initialText,
    required this.onSaved,
  });

  final String templateKey;
  final String lang;
  final String initialText;
  final Future<void> Function() onSaved;

  @override
  State<_TemplateKeyEditorSubPage> createState() =>
      _TemplateKeyEditorSubPageState();
}

class _TemplateKeyEditorSubPageState extends State<_TemplateKeyEditorSubPage> {
  late final TextEditingController _ctrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s114'),
          footer: context.tr('app_native.ui.replies_commands_help.s115'),
          children: [
            StudioGroupedRow(
              title: 'Template Key',
              value: widget.templateKey,
              valueMono: true,
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                controller: _ctrl,
                minLines: 6,
                maxLines: 16,
                style: TextStyle(fontSize: 13.5, color: tokens.foreground),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.replies_commands_help.s058') : context.tr('app_native.ui.replies_commands_help.s116'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving
              ? null
              : () async {
                  final lines = _ctrl.text
                      .split('\n')
                      .map((s) => s.trim())
                      .where((s) => s.isNotEmpty)
                      .toList();
                  setState(() => _saving = true);
                  try {
                    await context.read<AppState>().api.putJson(
                      '/api/templates',
                      body: {
                        'key': widget.templateKey,
                        'lang': widget.lang,
                        'value': lines.length == 1 ? lines.first : lines,
                        'entries': [
                          for (final l in lines) {'text': l, 'weight': 1},
                        ],
                      },
                    );
                    await widget.onSaved();
                  } catch (e) {
                    if (context.mounted) showExtToast(context, context.tr('app_native.ui.replies_commands_help.s047', {'p0': '$e'}));
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
        ),
        const SizedBox(height: 14),
        StudioGroupedSection(
          children: [
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.rotateCcw,
                size: 18,
                color: tokens.destructive,
              ),
              title: context.tr('app_native.ui.replies_commands_help.s117'),
              destructive: true,
              onTap: () async {
                await context.read<AppState>().api.deleteJson(
                      '/api/templates/${Uri.encodeComponent(widget.templateKey)}',
                    );
                await widget.onSaved();
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _CreatePersonaSubPage extends StatefulWidget {
  const _CreatePersonaSubPage({required this.onCreated});

  final Future<void> Function() onCreated;

  @override
  State<_CreatePersonaSubPage> createState() => _CreatePersonaSubPageState();
}

class _CreatePersonaSubPageState extends State<_CreatePersonaSubPage> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _authorCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _authorCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s118'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(context.tr('app_native.ui.replies_commands_help.s119'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(hintText: context.tr('app_native.ui.replies_commands_help.s120')),
                  ),
                  const SizedBox(height: 12),
                  Text(context.tr('app_native.ui.replies_commands_help.s121'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(controller: _authorCtrl),
                  const SizedBox(height: 12),
                  Text(context.tr('app_native.ui.replies_commands_help.s122'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(controller: _descCtrl, maxLines: 3),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.replies_commands_help.s123') : context.tr('app_native.ui.replies_commands_help.s124'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving
              ? null
              : () async {
                  if (_nameCtrl.text.trim().isEmpty) {
                    showExtToast(context, context.tr('app_native.ui.replies_commands_help.s125'));
                    return;
                  }
                  setState(() => _saving = true);
                  try {
                    await context
                        .read<AppState>()
                        .api
                        .postJson('/api/personas', body: {
                      'name': _nameCtrl.text.trim(),
                      'author': _authorCtrl.text.trim(),
                      'description': _descCtrl.text.trim(),
                    });
                    await widget.onCreated();
                  } catch (e) {
                    if (context.mounted) showExtToast(context, context.tr('app_native.ui.replies_commands_help.s126', {'p0': '$e'}));
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
        ),
      ],
    );
  }
}

// ============================================================================
// 6. Help Docs Page (/help) — Multi-Level Drill-Down Viewer & Editor
// ============================================================================

class HelpDocsPage extends StatefulWidget {
  const HelpDocsPage({super.key});

  @override
  State<HelpDocsPage> createState() => _HelpDocsPageState();
}

class _HelpDocsPageState extends State<HelpDocsPage> {
  final StudioDrillController _drill = StudioDrillController();
  String _tab = 'catalog'; // catalog | files
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _catalog = const [];
  List<Map<String, dynamic>> _files = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _drill.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    try {
      final q = _searchCtrl.text.trim();
      final res = await Future.wait<dynamic>([
        api
            .getJson(
              '/api/help?management=1&pageSize=80${q.isNotEmpty ? '&q=${Uri.encodeQueryComponent(q)}' : ''}',
            )
            .catchError((_) => const []),
        api.getJson('/api/help/files').catchError((_) => const []),
      ]);
      if (!mounted) return;
      final fileList = <Map<String, dynamic>>[];
      final rawFiles = res[1];
      if (rawFiles is List) {
        for (final item in rawFiles) {
          if (item is Map<String, dynamic>) {
            fileList.add(item);
          } else if (item is String) {
            fileList.add({'name': item});
          }
        }
      } else {
        fileList.addAll(extractExtMaps(rawFiles, ['files']));
      }
      setState(() {
        _catalog = extractExtMaps(res[0], ['items', 'entries', 'topics']);
        _files = fileList;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openCatalogItemDetail(Map<String, dynamic> item) {
    final title =
        '${item['title'] ?? item['topic'] ?? item['key'] ?? context.tr('app_native.ui.replies_commands_help.f01')}';
    final tKey = item['templateKey']?.toString();
    _drill.push(
      title: title,
      builder: (_) => _HelpCatalogDetailSubPage(
        item: item,
        onSaved: tKey == null || tKey.isEmpty
            ? null
            : (val) async {
                await context.read<AppState>().api.putJson(
                  '/api/templates',
                  body: {'key': tKey, 'value': val},
                );
                await _load();
                if (mounted) _drill.pop();
              },
      ),
    );
  }

  void _openHelpFileSubPage(Map<String, dynamic> fileMap) {
    final name =
        fileMap['name']?.toString() ?? fileMap['file']?.toString() ?? '';
    if (name.isEmpty) return;
    final builtin = fileMap['builtin'] == true;
    _drill.push(
      title: name,
      builder: (_) => _HelpFileEditorSubPage(
        name: name,
        builtin: builtin,
        onSaved: () async {
          await _load();
        },
        onDeleted: builtin
            ? null
            : () async {
                await context.read<AppState>().api.deleteJson(
                      '/api/help/file/${Uri.encodeComponent(name)}',
                    );
                await _load();
                if (mounted) _drill.pop();
              },
      ),
    );
  }

  void _openCreateFileSubPage() {
    _drill.push(
      title: context.tr('app_native.ui.replies_commands_help.s128'),
      builder: (_) => _CreateHelpFileSubPage(
        onCreated: () async {
          await _load();
          if (mounted) _drill.pop();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    return StudioDrillDownScaffold(
      controller: _drill,
      rootBuilder: (context) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
            return RefreshIndicator(
              color: tokens.primary,
              onRefresh: _load,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        V2PageHeader(
                          title: l10n.t('nav.help'),
                          actions: V2Button(
                            size: V2ButtonSize.sm,
                            icon: LucideIcons.plus,
                            label: context.tr('app_native.ui.replies_commands_help.s129'),
                            onPressed: _openCreateFileSubPage,
                          ),
                        ),
                        const SizedBox(height: 16),
                        StudioFilterToolbar(
                          tabs: StudioSegmentedControl<String>(
                            value: _tab,
                            options: [
                              V2SelectOption(
                                value: 'catalog',
                                label: context.tr('app_native.ui.replies_commands_help.s130', {'p0': '${_catalog.length}'}),
                              ),
                              V2SelectOption(
                                value: 'files',
                                label: context.tr('app_native.ui.replies_commands_help.s131', {'p0': '${_files.length}'}),
                              ),
                            ],
                            onChanged: (v) => setState(() => _tab = v),
                          ),
                          search: StudioSearchField(
                            controller: _searchCtrl,
                            hintText: context.tr('app_native.ui.replies_commands_help.s132'),
                            onSubmitted: (_) => _load(),
                            onClear: _load,
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_loading)
                          const StudioDelayedSpinner()
                        else if (_tab == 'catalog')
                          _catalog.isEmpty
                              ? V2EmptyState(
                                  icon: LucideIcons.circleHelp,
                                  title: l10n.t('common.none'),
                                )
                              : StudioGroupedSection(
                                  children: [
                                    for (final item in _catalog)
                                      StudioGroupedRow(
                                        leading: Icon(
                                          LucideIcons.bookOpen,
                                          size: 16,
                                          color: tokens.primary,
                                        ),
                                        title:
                                            '${item['title'] ?? item['topic'] ?? item['key'] ?? '—'}',
                                        subtitle:
                                            '${item['group'] ?? ''} · ${item['content'] ?? item['summary'] ?? ''}',
                                        showChevron: true,
                                        onTap: () =>
                                            _openCatalogItemDetail(item),
                                      ),
                                  ],
                                )
                        else if (_files.isEmpty)
                          V2EmptyState(
                            icon: LucideIcons.circleHelp,
                            title: l10n.t('common.none'),
                          )
                        else
                          StudioGroupedSection(
                            children: [
                              for (final f in _files)
                                StudioGroupedRow(
                                  leading: Icon(
                                    LucideIcons.fileText,
                                    size: 16,
                                    color: tokens.primary,
                                  ),
                                  title: f['name']?.toString() ??
                                      f['file']?.toString() ??
                                      '—',
                                  badge: f['builtin'] == true
                                      ? V2Badge(
                                          label: context.tr('decks.builtin'),
                                          variant: V2BadgeVariant.info,
                                        )
                                      : null,
                                  showChevron: true,
                                  onTap: () => _openHelpFileSubPage(f),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _HelpCatalogDetailSubPage extends StatefulWidget {
  const _HelpCatalogDetailSubPage({
    required this.item,
    this.onSaved,
  });

  final Map<String, dynamic> item;
  final Future<void> Function(String val)? onSaved;

  @override
  State<_HelpCatalogDetailSubPage> createState() =>
      _HelpCatalogDetailSubPageState();
}

class _HelpCatalogDetailSubPageState extends State<_HelpCatalogDetailSubPage> {
  late final TextEditingController _ctrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: '${widget.item['content'] ?? widget.item['summary'] ?? ''}',
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final editable = widget.onSaved != null;
    final group = '${widget.item['group'] ?? ''}'.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s133'),
          children: [
            if (group.isNotEmpty)
              StudioGroupedRow(title: context.tr('app_native.ui.replies_commands_help.s134'), value: group),
            if ('${widget.item['templateKey'] ?? ''}'.isNotEmpty)
              StudioGroupedRow(
                title: context.tr('app_native.ui.replies_commands_help.s135'),
                value: '${widget.item['templateKey']}',
                valueMono: true,
              ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: editable
                  ? TextField(
                      controller: _ctrl,
                      minLines: 8,
                      maxLines: 18,
                      style: TextStyle(fontSize: 13.5, color: tokens.foreground),
                    )
                  : SelectableText(
                      _ctrl.text.isEmpty ? context.tr('app_native.ui.replies_commands_help.s136') : _ctrl.text,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.55,
                        color: tokens.foreground,
                      ),
                    ),
            ),
          ],
        ),
        if (editable) ...[
          const SizedBox(height: 16),
          V2Button(
            label: _saving ? context.tr('app_native.ui.replies_commands_help.s058') : context.tr('app_native.ui.replies_commands_help.s137'),
            icon: LucideIcons.check,
            fullWidth: true,
            loading: _saving,
            onPressed: _saving
                ? null
                : () async {
                    setState(() => _saving = true);
                    try {
                      await widget.onSaved!(_ctrl.text);
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                  },
          ),
        ],
      ],
    );
  }
}

class _HelpFileEditorSubPage extends StatefulWidget {
  const _HelpFileEditorSubPage({
    required this.name,
    required this.builtin,
    required this.onSaved,
    this.onDeleted,
  });

  final String name;
  final bool builtin;
  final Future<void> Function() onSaved;
  final Future<void> Function()? onDeleted;

  @override
  State<_HelpFileEditorSubPage> createState() => _HelpFileEditorSubPageState();
}

class _HelpFileEditorSubPageState extends State<_HelpFileEditorSubPage> {
  final TextEditingController _ctrl = TextEditingController();
  bool _loading = true;
  final LoadTracker _loads = LoadTracker();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final raw = await context.read<AppState>().api.getJson(
            '/api/help/file?name=${Uri.encodeQueryComponent(widget.name)}',
          );
      if (!mounted) return;
      _ctrl.text = raw is Map<String, dynamic>
          ? (raw['content']?.toString() ?? '')
          : raw.toString();
      setState(() => _loading = false);
    } catch (e) {
      _loads.failAll();
      if (mounted) {
        showExtToast(context, context.tr('app_native.ui.replies_commands_help.s138', {'p0': '$e'}));
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _save() async {
    // Saving an editor that never received the file would replace it with
    // whatever was typed into the empty box.
    if (refuseUnreadSave(context, _loads, '/api/help/file')) return;
    setState(() => _saving = true);
    try {
      await context.read<AppState>().api.postJson('/api/help/file', body: {
        'name': widget.name,
        'content': _ctrl.text,
      });
      await widget.onSaved();
      if (mounted) showExtToast(context, context.tr('app_native.ui.replies_commands_help.s139'));
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.replies_commands_help.s047', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    if (_loading) return const StudioDelayedSpinner();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loads.hasFailures)
          LoadFailureBanner(
            onRetry: () {
              setState(() {
                _loading = true;
                _loads.reset();
              });
              _load();
            },
          ),
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s140'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                controller: _ctrl,
                minLines: 14,
                maxLines: 28,
                style: TextStyle(
                  fontSize: 12.5,
                  fontFamily: 'monospace',
                  height: 1.5,
                  color: tokens.foreground,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.replies_commands_help.s058') : context.tr('app_native.ui.replies_commands_help.s141'),
          icon: LucideIcons.save,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
        if (widget.onDeleted != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: context.tr('app_native.ui.replies_commands_help.s142'),
                destructive: true,
                onTap: () => widget.onDeleted!(),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _CreateHelpFileSubPage extends StatefulWidget {
  const _CreateHelpFileSubPage({required this.onCreated});

  final Future<void> Function() onCreated;

  @override
  State<_CreateHelpFileSubPage> createState() => _CreateHelpFileSubPageState();
}

class _CreateHelpFileSubPageState extends State<_CreateHelpFileSubPage> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _contentCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s143'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(context.tr('app_native.ui.replies_commands_help.s144'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameCtrl,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: const InputDecoration(hintText: 'my_help.json'),
                  ),
                  const SizedBox(height: 12),
                  Text(context.tr('app_native.ui.replies_commands_help.s145'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _contentCtrl,
                    minLines: 8,
                    maxLines: 18,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.replies_commands_help.s123') : context.tr('app_native.ui.replies_commands_help.s146'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving
              ? null
              : () async {
                  final name = _nameCtrl.text.trim();
                  if (name.isEmpty) {
                    showExtToast(context, context.tr('app_native.ui.replies_commands_help.s147'));
                    return;
                  }
                  setState(() => _saving = true);
                  try {
                    await context
                        .read<AppState>()
                        .api
                        .postJson('/api/help/file', body: {
                      'name': name,
                      'content': _contentCtrl.text,
                    });
                    await widget.onCreated();
                  } catch (e) {
                    if (context.mounted) showExtToast(context, context.tr('app_native.ui.replies_commands_help.s126', {'p0': '$e'}));
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
        ),
      ],
    );
  }
}
