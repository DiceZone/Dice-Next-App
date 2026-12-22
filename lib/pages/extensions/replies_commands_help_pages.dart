import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../layout/app_nav_catalog.dart';
import '../../layout/app_shell.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/load_tracker.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/load_failure_banner.dart';
import '../../widgets/studio_drilldown.dart';
import '../../widgets/studio_form_sheet.dart';
import '../../widgets/v2_ui.dart';
import 'ai_config_codec.dart';
import 'ai_sections.dart';
import 'commands_personas_editors.dart';
import 'template_simulation.dart';
import 'modules_rules_decks_pages.dart';
import '../data/qq_material_library.dart';
import 'qq_official_editors.dart';
import 'replies_config_codec.dart';
import 'replies_editors.dart';
import '../../widgets/studio_pagination.dart';

// ============================================================================
// 4. Replies, Causal Rules, Poke Reply, Broadcast & Counters (/replies)
//    Multi-Level Settings Grouped Layout (StudioSettingsPageShell)
// ============================================================================

class RepliesPage extends StatefulWidget {
  const RepliesPage({
    super.key,
    this.initialCategory,
    this.startInMobileDetail = false,
  });

  final String? initialCategory;
  final bool startInMobileDetail;

  @override
  State<RepliesPage> createState() => _RepliesPageState();
}

class _RepliesPageState extends State<RepliesPage> {
  final StudioDrillController _drill = StudioDrillController();
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  final QqAccountDraftStore _qqDrafts = QqAccountDraftStore();
  final QqMaterialController _qqMaterials = QqMaterialController();
  late String _activeCat;

  List<Map<String, dynamic>> _replies = const [];
  List<Map<String, dynamic>> _causalRules = const [];
  List<Map<String, dynamic>> _counters = const [];
  List<Map<String, dynamic>> _adapters = const [];
  bool _pokeEnabled = true;
  Map<String, dynamic> _pokeReplyObj = parsePokeReplyObject(null);
  String _broadcastContent = '';
  bool _broadcastActive = false;
  int _broadcastPushed = 0;
  int _broadcastTotal = 0;
  bool _loading = true;
  final LoadTracker _loads = LoadTracker();
  int _loadEpoch = 0;
  String? _loadedCoreUrl;

  @override
  void initState() {
    super.initState();
    _activeCat = widget.initialCategory ?? 'replies';
    _qqMaterials.addListener(_onQqMaterialsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _onQqMaterialsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant RepliesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initialCategory ?? 'replies';
    if (widget.initialCategory != oldWidget.initialCategory && next != _activeCat) {
      _drill.clear();
      _activeCat = next;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final url = context.read<AppState>().api.baseUrl;
    if (_loadedCoreUrl != null && _loadedCoreUrl != url) {
      _drill.clear();
      _qqDrafts.clear();
      _load();
    }
  }

  @override
  void dispose() {
    _drill.dispose();
    _rev.dispose();
    _qqMaterials.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    final coreUrl = api.baseUrl;
    final epoch = ++_loadEpoch;
    _loadedCoreUrl = coreUrl;
    _loads.reset();
    try {
      final res = await Future.wait<dynamic>([
        _loads.track('/api/replies', api.getJson('/api/replies'), const []),
        _loads.track(
            '/api/causal/rules', api.getJson('/api/causal/rules'), const []),
        api.getJson('/api/counters').catchError((_) => const []),
        _loads.track(
          '/api/system/events',
          api.getJson('/api/system/events?scope=global'),
          const {},
        ),
        _loads.track('/api/broadcast', api.getJson('/api/broadcast'), const {}),
        api.getJson('/api/adapters').catchError((_) => const []),
      ]);
      if (!mounted || epoch != _loadEpoch) return;
      if (context.read<AppState>().api.baseUrl != coreUrl) return;
      final ev = res[3] is Map ? res[3] as Map : const {};
      final bc = res[4] is Map ? res[4] as Map : const {};
      final content = '${bc['content'] ?? ''}';
      setState(() {
        _replies = extractExtMaps(res[0]);
        _causalRules = extractExtMaps(res[1]);
        _counters = extractExtMaps(res[2], ['counters']);
        _adapters = extractExtMaps(res[5]);
        _pokeEnabled = ev['poke_enabled'] != false;
        _pokeReplyObj = parsePokeReplyObject(ev['poke_reply']);
        _broadcastContent = content;
        _broadcastActive = bc['active'] == true || content.isNotEmpty;
        _broadcastPushed = (bc['pushed'] as num?)?.toInt() ?? 0;
        _broadcastTotal = (bc['total'] as num?)?.toInt() ?? 0;
        _loading = false;
      });
      _rev.value++;
    } catch (_) {
      if (!mounted || epoch != _loadEpoch) return;
      _loads.failAll();
      setState(() => _loading = false);
    }
  }

  void _showRemoteConflictDialog() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final reload = await showConfirmDialog(
        context,
        title: context.tr('app_native.ai_cfg.conflict_title'),
        message: context.tr('app_native.ai_cfg.conflict_desc'),
        confirmLabel: context.tr('common.reload'),
        cancelLabel: context.tr('common.keep_editing'),
      );
      if (reload && mounted) {
        _drill.pop();
        await _load();
      }
    });
  }

  void _openCustomReplyEditor({Map<String, dynamic>? existing}) {
    final dirty = ValueNotifier<bool>(false);
    final baseline = existing == null ? null : aiDeepCopyMap(existing);
    _drill.replaceRoot(
      context,
      tag: 'reply:${existing?['id'] ?? 'new'}',
      title: existing == null
          ? context.tr('replies.add_title')
          : context.tr('replies.edit_title'),
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      builder: (_) => CustomReplyEditorSubPage(
        existing: baseline,
        adapters: _adapters,
        dirty: dirty,
        onSave: (body) async {
          if (refuseUnreadSave(context, _loads, '/api/replies')) return false;
          final api = context.read<AppState>().api;
          if (baseline != null && baseline['id'] != null) {
            final freshList = extractExtMaps(await api.getJson('/api/replies'));
            final freshItem = freshList
                .where((r) => '${r['id']}' == '${baseline['id']}')
                .firstOrNull;
            if (freshItem == null ||
                !aiDeepEquals(
                  stripRuleTimestamps(freshItem),
                  stripRuleTimestamps(baseline),
                )) {
              _showRemoteConflictDialog();
              return false;
            }
            await api.putJson('/api/replies/${baseline['id']}', body: body);
          } else {
            await api.postJson('/api/replies', body: body);
          }
          await _load();
          if (mounted) _drill.pop();
          return true;
        },
        onDelete: baseline == null || baseline['id'] == null
            ? null
            : () async {
                await context
                    .read<AppState>()
                    .api
                    .deleteJson('/api/replies/${baseline['id']}');
                await _load();
                if (mounted) _drill.pop();
                return true;
              },
      ),
    );
  }

  void _openCausalRuleEditor({Map<String, dynamic>? existing}) {
    final dirty = ValueNotifier<bool>(false);
    final baseline = existing == null ? null : aiDeepCopyMap(existing);
    final api = context.read<AppState>().api;
    _drill.replaceRoot(
      context,
      tag: 'causal:${existing?['id'] ?? 'new'}',
      title: existing == null
          ? context.tr('causal.ed.new_title')
          : context.tr('causal.ed.edit_title'),
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      builder: (_) => CausalRuleEditorSubPage(
        existing: baseline,
        api: api,
        dirty: dirty,
        onSave: (body) async {
          if (refuseUnreadSave(context, _loads, '/api/causal/rules')) {
            return false;
          }
          if (baseline != null && baseline['id'] != null) {
            final freshList =
                extractExtMaps(await api.getJson('/api/causal/rules'));
            final freshItem = freshList
                .where((r) => '${r['id']}' == '${baseline['id']}')
                .firstOrNull;
            if (freshItem == null ||
                !aiDeepEquals(
                  stripRuleTimestamps(freshItem),
                  stripRuleTimestamps(baseline),
                )) {
              _showRemoteConflictDialog();
              return false;
            }
            await api.putJson('/api/causal/rules/${baseline['id']}', body: body);
          } else {
            await api.postJson('/api/causal/rules', body: body);
          }
          await _load();
          if (mounted) _drill.pop();
          return true;
        },
        onDelete: baseline == null || baseline['id'] == null
            ? null
            : () async {
                await api.deleteJson('/api/causal/rules/${baseline['id']}');
                await _load();
                if (mounted) _drill.pop();
                return true;
              },
      ),
    );
  }

  // Counters are created by causal rules; the core only edits or resets them.
  void _openCounterEditor(Map<String, dynamic> existing) {
    final key = Uri.encodeComponent('${existing['key'] ?? ''}');
    _drill.replaceRoot(
      context,
      tag: 'counter:${existing['key'] ?? ''}',
      title: context.tr('app_native.ui.replies_commands_help.s005'),
      builder: (_) => _CounterEditorSubPage(
        existing: existing,
        onSave: (_, val) async {
          await context
              .read<AppState>()
              .api
              .putJson('/api/counters/$key', body: {'value': val});
          await _load();
          if (mounted) _drill.pop();
        },
        onDelete: () async {
          final confirmed = await showConfirmDialog(
            context,
            title: context.tr('app_native.ui.replies_commands_help.s081'),
            message: context.tr('common.confirm_delete'),
            destructive: true,
          );
          if (!confirmed || !mounted) return;
          await context.read<AppState>().api.deleteJson('/api/counters/$key');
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
              title: context.tr('app_native.ui.replies_commands_help.s006',
                  {'p0': '${_replies.length}'}),
              footer: context.tr('app_native.ui.replies_commands_help.s007'),
              children: [
                if (_replies.isEmpty)
                  StudioGroupedRow(
                    title: context.tr('app_native.ui.replies_commands_help.s008'),
                    subtitle:
                        context.tr('app_native.ui.replies_commands_help.s009'),
                  )
                else
                  for (final r in _replies)
                    Builder(
                      builder: (_) {
                        final conds = parseReplyConditions(r);
                        final results = parseReplyResults(r);
                        final firstCond = conds.isNotEmpty
                            ? '[${context.tr('replies.mt_${conds.first.type}')}] ${conds.first.content}'
                            : '#${r['id']}';
                        final extraCond =
                            conds.length > 1 ? ' (+${conds.length - 1})' : '';
                        final preview =
                            results.isNotEmpty ? results.first.text : '';
                        final scopeTag = '${r['channelScope'] ?? 'global'}' !=
                                'global'
                            ? ' · ${r['channelScope']}:${r['channelTarget']}'
                            : '';
                        final selected =
                            _drill.topTag == 'reply:${r['id']}';
                        return StudioGroupedRow(
                          title: '$firstCond$extraCond',
                          titleColor: selected ? tokens.primary : null,
                          subtitle: '$preview$scopeTag',
                          trailing: V2Switch(
                            value: r['enabled'] != false,
                            onChanged: (v) async {
                              await context.read<AppState>().api.putJson(
                                '/api/replies/${r['id']}',
                                body: {'enabled': v},
                              );
                              await _load();
                            },
                          ),
                          showChevron: true,
                          onTap: () => _openCustomReplyEditor(existing: r),
                        );
                      },
                    ),
                StudioGroupedRow(
                  leading:
                      Icon(LucideIcons.plus, size: 18, color: tokens.primary),
                  title: context.tr('replies.add'),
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
              title: context.tr('app_native.ui.replies_commands_help.s010',
                  {'p0': '${_causalRules.length}'}),
              footer: context.tr('app_native.ui.replies_commands_help.s011'),
              children: [
                if (_causalRules.isEmpty)
                  StudioGroupedRow(
                    title: context.tr('app_native.ui.replies_commands_help.s012'),
                    subtitle:
                        context.tr('app_native.ui.replies_commands_help.s013'),
                  )
                else
                  for (final r in _causalRules)
                    StudioGroupedRow(
                      title: '${r['name'] ?? '#${r['id']}'}',
                      titleColor: _drill.topTag == 'causal:${r['id']}'
                          ? tokens.primary
                          : null,
                      subtitle: context.tr(
                        'app_native.ui.replies_commands_help.s014',
                        {
                          'p0':
                              '${r['conditions'] is List ? (r['conditions'] as List).length : 0}',
                          'p1':
                              '${r['actions'] is List ? (r['actions'] as List).length : 0}',
                        },
                      ),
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
                  title: context.tr('causal.new'),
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
                    try {
                      await context
                          .read<AppState>()
                          .api
                          .postJson('/api/causal/cooldowns/clear');
                    } catch (e) {
                      if (context.mounted) showExtToast(context, '$e');
                      return;
                    }
                    if (context.mounted) {
                      showExtToast(
                        context,
                        context.tr('app_native.ui.replies_commands_help.s016'),
                      );
                    }
                  },
                ),
              ],
            ),
          ],
        );

      case 'counters':
        return StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s017',
              {'p0': '${_counters.length}'}),
          footer: context.tr('app_native.ui.replies_commands_help.s018'),
          children: [
            if (_counters.isEmpty)
              StudioGroupedRow(title: context.tr('counter.empty'))
            else
              for (final c in _counters)
                StudioGroupedRow(
                  title: '${c['counterName'] ?? c['key'] ?? ''}',
                  subtitle: [
                    if (c['ruleId'] != null) '#${c['ruleId']}',
                    if (c['scope'] != null) '${c['scope']}',
                    if ('${c['scopeId'] ?? ''}'.isNotEmpty) '${c['scopeId']}',
                    if (c['key'] != null) '${c['key']}',
                  ].join(' · '),
                  value: '${c['value'] ?? 0}',
                  valueMono: true,
                  showChevron: true,
                  onTap: () => _openCounterEditor(c),
                ),
          ],
        );

      case 'poke':
        return PokeReplySection(
          key: ValueKey(_loadedCoreUrl),
          pokeEnabled: _pokeEnabled,
          pokeReplyObject: _pokeReplyObj,
          onPatch: (values) async {
            if (refuseUnreadSave(context, _loads, '/api/system/events')) {
              return false;
            }
            final api = context.read<AppState>().api;
            final url = api.baseUrl;
            try {
              final saved = await api.putJson('/api/system/events', body: {
                'scope': 'global',
                'values': values,
              });
              if (!mounted || !context.mounted ||
                  context.read<AppState>().api.baseUrl != url) {
                return false;
              }
              final result = saved is Map ? saved : values;
              setState(() {
                if (result.containsKey('poke_enabled')) {
                  _pokeEnabled = result['poke_enabled'] != false;
                }
                if (result.containsKey('poke_reply')) {
                  _pokeReplyObj = parsePokeReplyObject(result['poke_reply']);
                }
              });
              if (values.containsKey('poke_reply')) {
                showExtToast(
                  context,
                  context.tr('app_native.ui.replies_commands_help.s023'),
                );
              }
              return true;
            } catch (e) {
              if (context.mounted) showExtToast(context, '$e');
              return false;
            }
          },
        );

      case 'broadcast':
        return BroadcastSection(
          active: _broadcastActive,
          content: _broadcastContent,
          pushed: _broadcastPushed,
          total: _broadcastTotal,
          onPublish: (txt) async {
            if (refuseUnreadSave(context, _loads, '/api/broadcast')) return;
            final api = context.read<AppState>().api;
            try {
              if (txt.isEmpty) {
                await api.deleteJson('/api/broadcast');
              } else {
                await api.postJson('/api/broadcast', body: {'content': txt});
              }
              await _load();
              if (context.mounted) {
                showExtToast(
                  context,
                  context.tr('broadcast.saved'),
                );
              }
            } catch (e) {
              if (context.mounted) showExtToast(context, '$e');
            }
          },
          onCancel: () async {
            try {
              await context.read<AppState>().api.deleteJson('/api/broadcast');
              await _load();
              if (context.mounted) {
                showExtToast(
                  context,
                  context.tr('broadcast.cancelled'),
                );
              }
            } catch (e) {
              if (context.mounted) showExtToast(context, '$e');
            }
          },
        );

      case 'qq_menu':
      case 'qq_panel':
      case 'qq_card':
      case 'qq_materials':
        return QqOfficialWorkspaceView(
          section: catId,
          adapters: _adapters,
          draftStore: _qqDrafts,
          materialController: _qqMaterials,
        );

      case 'tester':
      default:
        return const StructuredReplyMatchTester();
    }
  }

  @override
  Widget build(BuildContext context) {
    final shell = StudioShellScope.maybeOf(context);
    final split = shell != null && !shell.isMobileShell;
    final qq = isQqReplySection(_activeCat);
    final pageTitle = !split
        ? context.tr('nav.replies')
        : context.tr(qq ? 'qq_editor.title' : 'nav.custom_replies');
    // On desktop the main rail already selects the parent. Only show its
    // children in the same category list used by Help Docs.
    String group(String key) => split ? '' : context.tr(key);
    String title(String full, String short) => context.tr(split ? short : full);

    final pokeResults = parseReplyResults(_pokeReplyObj);
    final pokeSet = pokeResults.any((r) => r.text.isNotEmpty) ||
        '${_pokeReplyObj['command'] ?? ''}'.isNotEmpty;
    final categories = [
      StudioSettingsCategory(
        id: 'replies',
        group: group('app_native.ui.replies_commands_help.s031'),
        icon: LucideIcons.messageSquareText,
        title: title(
          'nav.custom_replies',
          'app_native.nav_ext.reply_rules',
        ),
        value: context.tr('common.entry_count',
            {'count': '${_replies.length}'}),
      ),
      StudioSettingsCategory(
        id: 'causal',
        group: group('app_native.ui.replies_commands_help.s031'),
        icon: LucideIcons.gitBranch,
        title: context.tr('replies.tab_causal'),
        value: context.tr('common.entry_count',
            {'count': '${_causalRules.length}'}),
      ),
      StudioSettingsCategory(
        id: 'counters',
        group: group('app_native.ui.replies_commands_help.s031'),
        icon: LucideIcons.hash,
        title: title(
          'app_native.ui.replies_commands_help.s033',
          'replies.tab_counters',
        ),
        value: context.tr('app_native.ui.replies_commands_help.s034',
            {'p0': '${_counters.length}'}),
      ),
      StudioSettingsCategory(
        id: 'qq_menu',
        group: group('qq_editor.title'),
        icon: LucideIcons.menu,
        title: context.tr('qq_editor.menu'),
      ),
      StudioSettingsCategory(
        id: 'qq_panel',
        group: group('qq_editor.title'),
        icon: LucideIcons.layoutPanelTop,
        title: context.tr('qq_editor.panels'),
      ),
      StudioSettingsCategory(
        id: 'qq_card',
        group: group('qq_editor.title'),
        icon: LucideIcons.fileImage,
        title: context.tr('qq_editor.message_cards'),
      ),
      StudioSettingsCategory(
        id: 'qq_materials',
        group: group('qq_editor.title'),
        icon: LucideIcons.images,
        title: context.tr('qq_editor.materials'),
        actions: [
          if (_qqMaterials.attached) ...[
            StudioSettingsAction(
              label: context.tr('common.refresh'),
              icon: LucideIcons.refreshCw,
              variant: V2ButtonVariant.secondary,
              iconOnly: true,
              onPressed: _qqMaterials.busy ? null : _qqMaterials.reload,
            ),
            StudioSettingsAction(
              label: context.tr('common.upload'),
              icon: LucideIcons.upload,
              onPressed: _qqMaterials.busy ? null : _qqMaterials.upload,
            ),
          ],
        ],
      ),
      StudioSettingsCategory(
        id: 'poke',
        group: group('app_native.ui.replies_commands_help.s035'),
        icon: LucideIcons.hand,
        title: context.tr('replies.poke_title'),
        value: pokeSet
            ? context.tr('app_native.ui.replies_commands_help.s036')
            : context.tr('common.not_configured'),
      ),
      StudioSettingsCategory(
        id: 'broadcast',
        group: group('app_native.ui.replies_commands_help.s035'),
        icon: LucideIcons.megaphone,
        title: title(
          'app_native.ui.replies_commands_help.s024',
          'app_native.nav_ext.broadcast',
        ),
        value: _broadcastActive
            ? context.tr('broadcast.pending')
            : context.tr('app_native.ui.replies_commands_help.s039'),
      ),
      StudioSettingsCategory(
        id: 'tester',
        group: group('app_native.ui.replies_commands_help.s040'),
        icon: LucideIcons.play,
        title: title(
          'app_native.ui.replies_commands_help.s041',
          'replies.preview_title',
        ),
      ),
    ];

    return ListenableBuilder(
      listenable: _rev,
      builder: (context, _) {
        return StudioSettingsPageShell(
          pageTitle: pageTitle,
          categories: split
              ? categories.where((c) => isQqReplySection(c.id) == qq).toList()
              : categories,
          activeCategoryId: _activeCat,
          onSelectCategory: (id) {
            if (split) {
              shell.pushRoute('/replies?section=$id');
            } else {
              setState(() => _activeCat = id);
            }
          },
          drillController: _drill,
          startInMobileDetail: widget.startInMobileDetail,
          contentWidth: qq || _activeCat == 'tester' ? 1180 : 660,
          showListWithEditor: !qq,
          sectionBuilder: _buildSection,
        );
      },
    );
  }
}

// ── Replies Sub-Pages ──────────────────────────────────────────────────────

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
      text: '${widget.existing?['counterName'] ?? widget.existing?['key'] ?? ''}',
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
          label: _saving ? context.tr('common.saving') : context.tr('app_native.ui.replies_commands_help.s079'),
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


// ============================================================================
// 5. Commands, Reply Templates & Personas Page (/commands) — Multi-Level V2
// ============================================================================

class CommandsPage extends StatefulWidget {
  const CommandsPage({super.key});

  @override
  State<CommandsPage> createState() => _CommandsPageState();
}

typedef _CommandText = ({
  String value,
  String format,
  bool overridden,
  String? locale,
});

class _CommandsPageState extends State<CommandsPage> {
  static const _languageKeys = {
    'zh-Hans': 'language.zh-Hans',
    'zh-Hant': 'language.zh-Hant',
    'en': 'language.en',
    'ja': 'language.ja',
  };
  static const _legacyLocales = {
    'zh-CN': 'zh-Hans',
    'zh-TW': 'zh-Hant',
    'en-US': 'en',
    'ja-JP': 'ja',
  };

  final StudioDrillController _drill = StudioDrillController();
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  String _tab = 'commands'; // commands | texts
  String _lang = 'zh-Hans';
  int? _editingPersonaId;
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _commands = const [];
  Map<String, Map<String, dynamic>> _templateIndex = const {};
  Map<String, _CommandText> _allTexts = const {};
  Map<String, _CommandText> _personaTexts = const {};
  List<Map<String, dynamic>> _personas = const [];
  List<({String code, String name})> _availableLocales = const [];
  int? _activePersonaId;
  Map<int, int> _personaPool = const {};
  bool _savingPool = false;
  bool _loading = true;
  int _loadRequest = 0;
  LoadTracker _loads = LoadTracker();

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

  static int? _personaId(Map<String, dynamic> persona) =>
      int.tryParse('${persona['id']}');

  static _CommandText _baseText(Map<String, dynamic> row) {
    final override = row['override'];
    return (
      value: '${override ?? row['default'] ?? ''}',
      format:
          '${row[override == null ? 'defaultFormat' : 'format'] ?? 'plain'}',
      overridden: override != null,
      locale: null,
    );
  }

  static Map<String, _CommandText> _readGlobalTexts(dynamic data) {
    final rows = extractExtMaps(data);
    if (rows.isEmpty && data is Map<String, dynamic>) {
      return {
        for (final entry in data.entries)
          if (entry.value is String)
            entry.key: (
              value: entry.value as String,
              format: 'plain',
              overridden: true,
              locale: null,
            ),
      };
    }
    return {
      for (final row in rows)
        if (row['key'] case final String key when key.isNotEmpty)
          key: _baseText(row),
    };
  }

  static Map<String, _CommandText> _readPersonaTexts(
    dynamic data,
    String lang,
  ) {
    final texts = <String, _CommandText>{};
    for (final row in extractExtMaps(data)) {
      final key = row['key'];
      final locale = row['locale']?.toString();
      if (key is! String || key.isEmpty || locale == null) continue;
      if ((_legacyLocales[locale] ?? locale) != lang) continue;
      if (locale != lang && texts.containsKey(key)) continue;
      texts[key] = (
        value: '${row['value'] ?? ''}',
        format: '${row['format'] ?? 'plain'}',
        overridden: true,
        locale: locale,
      );
    }
    return texts;
  }

  Future<void> _load() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    final request = ++_loadRequest;
    final loads = LoadTracker();
    final lang = _lang;
    final personaId = _editingPersonaId;
    try {
      final encLang = Uri.encodeQueryComponent(lang);
      final res = await Future.wait<dynamic>([
        api.getJson('/api/commands?lang=$encLang').catchError((_) => const []),
        loads.track(
          '/api/i18n/all',
          api.getJson('/api/i18n/all?lang=$encLang'),
          const {},
        ),
        loads.track('/api/personas', api.getJson('/api/personas'), const []),
        loads.track(
          '/api/personas/active',
          api.getJson('/api/personas/active'),
          const {},
        ),
        api.getJson('/api/i18n/locales').catchError((_) => const []),
        if (personaId != null)
          loads.track(
            '/api/personas/$personaId/entries',
            api.getJson('/api/personas/$personaId/entries'),
            const [],
          ),
      ]);
      if (!mounted || request != _loadRequest) return;
      final activeMap = res[3] is Map<String, dynamic>
          ? res[3] as Map<String, dynamic>
          : const {};
      final rawPool = activeMap['pool'];
      final personas = extractExtMaps(res[2]);
      final fetchedLocales = <({String code, String name})>[];
      for (final row in extractExtMaps(res[4])) {
        final code = '${row['code'] ?? ''}'.trim();
        if (code.isNotEmpty) {
          fetchedLocales.add((
            code: code,
            name: '${row['name'] ?? code}'.trim(),
          ));
        }
      }
      final personaRemoved =
          personaId != null &&
          !loads.failed('/api/personas') &&
          !personas.any((p) => _personaId(p) == personaId);
      setState(() {
        _commands = extractExtMaps(res[0]);
        _allTexts = _readGlobalTexts(res[1]);
        _templateIndex = templateMetadata(_commands, extractExtMaps(res[1]));
        _personas = personas;
        if (fetchedLocales.isNotEmpty) _availableLocales = fetchedLocales;
        if (personaRemoved) _editingPersonaId = null;
        _personaTexts = personaId == null || personaRemoved
            ? const {}
            : _readPersonaTexts(res[5], lang);
        _activePersonaId = int.tryParse(
          '${activeMap['globalId'] ?? activeMap['activeId'] ?? activeMap['id']}',
        );
        _personaPool = rawPool is List
            ? {
                for (final entry in rawPool)
                  if (entry is Map<String, dynamic> &&
                      _personaId(entry) != null &&
                      entry['weight'] is int)
                    _personaId(entry)!: entry['weight'] as int,
              }
            : const {};
        _loads = loads;
        _loading = false;
      });
      _rev.value++;
    } catch (_) {
      if (!mounted || request != _loadRequest) return;
      loads.failAll();
      setState(() {
        _loads = loads;
        _loading = false;
      });
    }
  }

  Future<void> _setPoolWeight(int pid, int weight) async {
    if (_savingPool ||
        refuseUnreadSave(context, _loads, '/api/personas/active')) {
      return;
    }
    final next = Map<int, int>.of(_personaPool);
    if (weight <= 0) {
      next.remove(pid);
    } else {
      next[pid] = weight.clamp(1, kMaxTemplateWeight);
    }
    setState(() => _savingPool = true);
    try {
      await context.read<AppState>().api.putJson(
        '/api/personas/pool',
        body: {
          'pool': [
            for (final entry in next.entries)
              {'id': entry.key, 'weight': entry.value},
          ],
        },
      );
      await _load();
    } catch (e) {
      if (mounted) {
        showExtToast(
          context,
          context.tr('app_native.ui.replies_commands_help.s089', {'p0': '$e'}),
        );
      }
    } finally {
      if (mounted) setState(() => _savingPool = false);
    }
  }

  Future<void> _togglePool(int pid) =>
      _setPoolWeight(pid, _personaPool.containsKey(pid) ? 0 : 1);

  void _openTemplateEditorSubPage(
    String key,
    _CommandText baseText, {
    bool replace = false,
  }) {
    final personaId = _editingPersonaId;
    if (refuseUnreadSave(context, _loads, '/api/i18n/all') ||
        (personaId != null &&
            refuseUnreadSave(
              context,
              _loads,
              '/api/personas/$personaId/entries',
            ))) {
      return;
    }
    final override = _personaTexts[key];
    final current = override ?? baseText;
    final locale = override?.locale ?? _lang;
    final inherited = inheritedTemplate(key, _templateIndex, (slot) {
      final entry = _personaTexts[slot];
      final global = _allTexts[slot];
      final selected =
          entry != null &&
              (entry.value.isNotEmpty || !slot.startsWith('dice.outcome.'))
          ? entry
          : global?.overridden == true
          ? global
          : null;
      if (selected == null ||
          (slot.startsWith('dice.outcome.') && selected.value.isEmpty)) {
        return null;
      }
      return (
        key: slot,
        value: selected.value,
        format: selected.format,
        detail: null,
      );
    });
    String? editorId;
    Widget buildEditor(BuildContext _) => TemplateKeyEditorSubPage(
      templateKey: key,
      metadata: _templateIndex[key] ?? const {},
      inherited: inherited?.key == key ? null : inherited,
      lang: locale,
      personaId: personaId,
      format: current.format,
      initialText: current.value,
      canReset: personaId == null ? baseText.overridden : override != null,
      onSaved: () async {
        await _load();
        if (mounted &&
            editorId != null &&
            _drill.stack.lastOrNull?.id == editorId) {
          _drill.pop();
        }
      },
    );
    if (replace) {
      _drill
          .replaceRoot(
            context,
            tag: 'tpl:$key',
            title: context.tr('app_native.ui.replies_commands_help.s090'),
            builder: buildEditor,
          )
          .then((ok) {
            if (ok && _drill.isNotEmpty) editorId = _drill.stack.last.id;
          });
    } else {
      _drill.push(
        tag: 'tpl:$key',
        title: context.tr('app_native.ui.replies_commands_help.s090'),
        builder: buildEditor,
      );
      editorId = _drill.stack.last.id;
    }
  }

  void _openCommandDetail(Map<String, dynamic> cmd) {
    final cmdText = '${cmd['cmd'] ?? cmd['name'] ?? '—'}';
    final title = '${cmd['title'] ?? cmdText}';
    final desc = '${cmd['desc'] ?? ''}'.trim();
    final example = '${cmd['example'] ?? ''}'.trim();
    final category = '${cmd['category'] ?? ''}'.trim();
    final rawReplies = cmd['replies'];
    final replyKeys = <(String, String, _CommandText)>[];
    if (rawReplies is List) {
      for (final r in rawReplies) {
        if (r is Map<String, dynamic>) {
          final k = '${r['key'] ?? ''}';
          if (k.isNotEmpty) {
            replyKeys.add((k, '${r['label'] ?? r['desc'] ?? k}', _baseText(r)));
          }
        } else {
          final k = r.toString();
          if (k.isNotEmpty) replyKeys.add((k, k, _baseText(const {})));
        }
      }
    }

    _drill.replaceRoot(
      context,
      tag: 'cmd:$cmdText',
      title: cmdText,
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: context.tr('commands.col_desc'),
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
                      title: context.tr(
                        'commands.col_example',
                      ),
                      subtitle: example,
                      trailing: V2Button(
                        variant: V2ButtonVariant.outline,
                        size: V2ButtonSize.sm,
                        icon: LucideIcons.copy,
                        label: context.tr('common.copy'),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: example));
                          showExtToast(
                            c,
                            context.tr(
                              'ui_refresh.copied',
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
              if (replyKeys.isNotEmpty) ...[
                const SizedBox(height: 16),
                StudioGroupedSection(
                  title: context.tr(
                    'app_native.ui.replies_commands_help.s094',
                    {'p0': '${replyKeys.length}'},
                  ),
                  footer: context.tr(
                    'app_native.ui.replies_commands_help.s095',
                  ),
                  children: [
                    for (final (k, lbl, reply) in replyKeys)
                      StudioGroupedRow(
                        title: lbl,
                        subtitle: templateDisplaySummary(
                          (_personaTexts[k] ?? _allTexts[k] ?? reply).value,
                        ),
                        showChevron: true,
                        onTap: () => _openTemplateEditorSubPage(
                          k,
                          _allTexts[k] ?? reply,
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
    final pid = _personaId(initialPersona);
    if (pid == null || pid <= 0) return;
    _drill.push(
      title:
          initialPersona['name']?.toString() ??
          context.tr('app_native.ui.replies_commands_help.s096'),
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final p = _personas.firstWhere(
            (x) => _personaId(x) == pid,
            orElse: () => initialPersona,
          );
          final isActive = pid == _activePersonaId || p['active'] == true;
          final inPool = _personaPool.containsKey(pid);
          final builtin = p['isBuiltin'] == true || p['builtin'] == true;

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
                            label: context.tr(
                              'persona.current_badge',
                            ),
                            variant: V2BadgeVariant.success,
                            dot: true,
                          )
                        : null,
                  ),
                  StudioGroupedRow(
                    title: context.tr(
                      'app_native.ui.replies_commands_help.s099',
                    ),
                    subtitle: context.tr(
                      'app_native.ui.replies_commands_help.s100',
                    ),
                    trailing: V2Switch(
                      value: inPool,
                      onChanged: _savingPool ? null : (_) => _togglePool(pid),
                    ),
                  ),
                  if (inPool)
                    StudioGroupedRow(
                      title: context.tr('app_native.cmd_ext.pool_weight'),
                      value: '${_personaPool[pid] ?? 1}',
                      showChevron: true,
                      onTap: _savingPool
                          ? null
                          : () async {
                              await showStudioFormDialog(
                                c,
                                title: context
                                    .tr('app_native.cmd_ext.pool_weight'),
                                fields: [
                                  StudioFormFieldSpec(
                                    key: 'weight',
                                    label: context
                                        .tr('common.weight'),
                                    initialValue: '${_personaPool[pid] ?? 1}',
                                  ),
                                ],
                                validator: (vals) {
                                  final w =
                                      int.tryParse(vals['weight']!.trim());
                                  if (w == null || w < 1 || w > kMaxTemplateWeight) {
                                    return '1–$kMaxTemplateWeight';
                                  }
                                  return null;
                                },
                                onSubmit: (vals) => _setPoolWeight(
                                  pid,
                                  int.parse(vals['weight']!.trim()),
                                ),
                              );
                            },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              StudioGroupedSection(
                children: [
                  if (!builtin)
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.pencil,
                        size: 18,
                        color: tokens.foreground.withValues(alpha: 0.82),
                      ),
                      title: context.tr('app_native.cmd_ext.edit_persona'),
                      showChevron: true,
                      onTap: () async {
                        await showStudioFormDialog(
                          c,
                          title: context.tr('app_native.cmd_ext.edit_persona'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'name',
                              label: context.tr(
                                  'persona.name'),
                              initialValue: '${p['name'] ?? ''}',
                            ),
                            StudioFormFieldSpec(
                              key: 'description',
                              label: context.tr(
                                  'persona.desc_label'),
                              initialValue: '${p['description'] ?? ''}',
                              maxLines: 3,
                            ),
                          ],
                          validator: (v) => v['name']!.trim().isEmpty
                              ? context.tr(
                                  'persona.need_name')
                              : null,
                          onSubmit: (vals) async {
                            await context.read<AppState>().api.putJson(
                              '/api/personas/$pid',
                              body: {
                                'name': vals['name']!.trim(),
                                'description': vals['description']!.trim(),
                              },
                            );
                            await _load();
                          },
                        );
                      },
                    ),
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.copy,
                      size: 18,
                      color: tokens.foreground.withValues(alpha: 0.82),
                    ),
                    title: context.tr('persona.copy_title'),
                    showChevron: true,
                    onTap: () async {
                      await showStudioFormDialog(
                        c,
                        title: context.tr('persona.copy_title'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'newName',
                            label: context.tr('persona.name'),
                            initialValue: context.tr(
                              'persona.copy_default',
                              {'name': '${p['name'] ?? ''}'},
                            ),
                          ),
                        ],
                        validator: (v) => v['newName']!.trim().isEmpty
                            ? context.tr(
                                'persona.need_name')
                            : null,
                        onSubmit: (vals) async {
                          await context.read<AppState>().api.postJson(
                            '/api/personas/$pid/copy',
                            body: {'newName': vals['newName']!.trim()},
                          );
                          await _load();
                        },
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (!isActive)
                V2Button(
                  label: context.tr('persona.activate'),
                  icon: LucideIcons.check,
                  fullWidth: true,
                  onPressed: () async {
                    await context.read<AppState>().api.postJson(
                      '/api/personas/$pid/activate',
                      body: const {},
                    );
                    await _load();
                  },
                ),
              if (!builtin) ...[
                const SizedBox(height: 14),
                StudioGroupedSection(
                  children: [
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.trash2,
                        size: 18,
                        color: tokens.destructive,
                      ),
                      title: context.tr(
                        'app_native.ui.replies_commands_help.s102',
                      ),
                      destructive: true,
                      onTap: () async {
                        final ok = await showConfirmDialog(
                          c,
                          title: context.tr(
                            'app_native.ui.replies_commands_help.s102',
                          ),
                          message: context.tr(
                            'persona.del_confirm',
                            {'name': '${p['name'] ?? '#$pid'}'},
                          ),
                          destructive: true,
                        );
                        if (!ok || !mounted) return;
                        await context.read<AppState>().api.deleteJson(
                          '/api/personas/$pid',
                        );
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

  void _openPersonaManagement({required bool compact}) {
    _drill.push(
      title: context.tr('app_native.ui.replies_commands_help.persona_manage'),
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (context, _) {
          final l10n = AppLocalizations.of(context);
          final iconInk = AppTokens.of(context).foreground
              .withValues(alpha: 0.82);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                children: [
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.plus, size: 19, color: iconInk),
                    title: l10n.t('persona.new'),
                    showChevron: true,
                    onTap: _openCreatePersona,
                  ),
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.upload, size: 19, color: iconInk),
                    title: l10n.t('persona.import_title'),
                    showChevron: true,
                    onTap: _importPersona,
                  ),
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.shield, size: 19, color: iconInk),
                    title: l10n.t('commands.persona_access'),
                    showChevron: true,
                    onTap: () => showPersonaAccessPolicyPage(context),
                  ),
                  if (_activePersonaId != null && _activePersonaId! > 0)
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.rotateCcw,
                        size: 19,
                        color: iconInk,
                      ),
                      title: l10n
                          .t('persona.switch_default'),
                      onTap: () async {
                        const defaultPersonaId = 0;
                        await context.read<AppState>().api.postJson(
                          '/api/personas/$defaultPersonaId/activate',
                          body: const {},
                        );
                        await _load();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (_loads.failed('/api/personas'))
                LoadFailureBanner(onRetry: _load)
              else if (_personas.isEmpty)
                V2EmptyState(
                  icon: LucideIcons.sparkles,
                  title: l10n.t('common.empty'),
                )
              else
                StudioGroupedSection(
                  title: l10n.t('app_native.ui.replies_commands_help.s112', {
                    'p0': '${_personaPool.length}',
                  }),
                  children: [
                    for (final persona in _personas)
                      StudioGroupedRow(
                        title:
                            persona['name']?.toString() ?? '#${persona['id']}',
                        subtitle: [
                          if (persona['entryCount'] is num)
                            l10n.t('persona.entry_count', {
                              'count': '${persona['entryCount']}',
                            }),
                          if ('${persona['description'] ?? persona['author'] ?? ''}'
                              .isNotEmpty)
                            '${persona['description'] ?? persona['author']}',
                        ].join(' · '),
                        subtitleMaxLines: 1,
                        badge:
                            _personaId(persona) == _activePersonaId ||
                                persona['active'] == true
                            ? V2Badge(
                                label: l10n.t(
                                  'persona.current_badge',
                                ),
                                variant: V2BadgeVariant.success,
                                dot: true,
                              )
                            : _personaPool.containsKey(_personaId(persona))
                            ? V2Badge(
                                label: l10n.t(
                                  'app_native.ui.replies_commands_help.s113',
                                ),
                                variant: V2BadgeVariant.info,
                              )
                            : null,
                        showChevron: true,
                        onTap: () => _openPersonaDetail(persona),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openCreatePersona() async {
    final l10n = AppLocalizations.of(context);
    final title = l10n.t('persona.new');
    final saveLabel = l10n.t('persona.create');
    final fields = [
      StudioFormFieldSpec(
        key: 'name',
        label: l10n.t('persona.name'),
        hintText: l10n.t('persona.name_ph'),
      ),
      StudioFormFieldSpec(
        key: 'description',
        label: l10n.t('persona.desc_label'),
        hintText: l10n.t('persona.desc_ph'),
        maxLines: 3,
      ),
    ];

    String? validate(Map<String, String> values) => values['name']!.isEmpty
        ? l10n.t('persona.need_name')
        : null;

    Future<void> create(Map<String, String> values) async {
      await context.read<AppState>().api.postJson(
        '/api/personas',
        body: values,
      );
      await _load();
    }

    // Wide: right split panel; narrow: sub-page saved from the bar icon.
    await showStudioFormSheet(
      context,
      title: title,
      icon: LucideIcons.userPlus,
      body: (key) => StudioSettingsFormPage(
        key: key,
        fields: fields,
        saveLabel: saveLabel,
        validator: validate,
        onSave: create,
        popOnSave: false,
        showSaveButton: false,
      ),
    );
  }

  Future<void> _importPersona() async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('persona.import_title'),
      extensions: const ['json'],
    );
    if (picked == null || !mounted) return;
    try {
      final decoded = jsonDecode(utf8.decode(picked.bytes));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('JSON root must be an object');
      }
      await context.read<AppState>().api.postJson(
        '/api/personas/import',
        body: decoded,
      );
      if (!mounted) return;
      showExtToast(
        context,
        context.tr('persona.imported'),
      );
      await _load();
    } catch (e) {
      if (mounted) showExtToast(context, '$e');
    }
  }

  Future<void> _importTemplates() async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('app_native.cmd_ext.import_templates'),
      extensions: const ['json'],
    );
    if (picked == null || !mounted) return;
    try {
      final decoded = jsonDecode(utf8.decode(picked.bytes));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('JSON root must be an object');
      }
      final res = await context.read<AppState>().api.postJson(
        '/api/templates/import',
        body: {'data': decoded},
      );
      if (!mounted) return;
      final count = res is Map ? '${res['imported'] ?? 0}' : '0';
      showExtToast(
        context,
        context.tr('app_native.cmd_ext.import_templates_ok', {'count': count}),
      );
      await _load();
    } catch (e) {
      if (mounted) showExtToast(context, '$e');
    }
  }

  Future<void> _openBatchMarkdownConvert() async {
    final pid = _editingPersonaId ?? 0;
    final persona = _personas
        .where((p) => _personaId(p) == _editingPersonaId)
        .firstOrNull;
    final scopeLabel = pid == 0
        ? context.tr('commands.persona_default')
        : '${persona?['name'] ?? '#$pid'}';
    final converted = await showBatchMarkdownConvertDialog(
      context,
      personaId: pid,
      scopeLabel: scopeLabel,
      lang: _lang,
    );
    if (converted && mounted) await _load();
  }

  Future<void> _exportTemplates() async {
    final language = _lang;
    final personaId = _editingPersonaId;
    try {
      final raw = await context.read<AppState>().api.getJson(
        personaId == null
            ? '/api/templates/export'
            : '/api/personas/$personaId/export',
      );
      if (!mounted) return;
      final bytes = Uint8List.fromList(
        utf8.encode(const JsonEncoder.withIndent('  ').convert(raw)),
      );
      await saveDownloadedBytes(
        context,
        filename: personaId == null
            ? 'templates_$language.json'
            : 'persona_$personaId.json',
        bytes: bytes,
      );
    } catch (e) {
      if (!mounted) return;
      showExtToast(
        context,
        context.tr('app_native.ui.replies_commands_help.s106', {'p0': '$e'}),
      );
    }
  }

  void _openLanguagePicker(BuildContext context) {
    final options = _availableLocales.isNotEmpty
        ? [
            for (final loc in _availableLocales)
              StudioChoiceOption(
                value: loc.code,
                label: _languageKeys.containsKey(loc.code)
                    ? context.tr(_languageKeys[loc.code]!)
                    : (loc.name.isNotEmpty ? loc.name : loc.code),
              ),
          ]
        : [
            for (final entry in _languageKeys.entries)
              StudioChoiceOption(
                value: entry.key,
                label: context.tr(entry.value),
              ),
          ];
    _drill.push(
      title: context.tr('app_native.ui.replies_commands_help.language_scope'),
      builder: (context) => StudioSettingsChoicePage<String>(
        selectedValue: _lang,
        options: options,
        popOnSelect: false,
        onSelected: (language) => _applyScope(language, _editingPersonaId),
      ),
    );
  }

  void _openPersonaScope(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    _drill.push(
      title: l10n.t('app_native.ui.replies_commands_help.persona_scope'),
      builder: (_) => StudioSettingsChoicePage<int?>(
        selectedValue: _editingPersonaId,
        footer: l10n.t(
          'app_native.ui.replies_commands_help.persona_scope_hint',
        ),
        options: [
          StudioChoiceOption(
            value: null,
            label: l10n.t('commands.persona_default'),
          ),
          for (final persona in _personas)
            if (_personaId(persona) case final int id when id > 0)
              StudioChoiceOption(
                value: id,
                label: persona['name']?.toString() ?? '#$id',
              ),
        ],
        popOnSelect: false,
        onSelected: (personaId) => _applyScope(_lang, personaId),
      ),
    );
  }

  Future<void> _applyScope(String language, int? personaId) async {
    if (_lang == language && _editingPersonaId == personaId) {
      _drill.pop();
      return;
    }
    setState(() {
      _lang = language;
      _editingPersonaId = personaId;
      _personaTexts = const {};
      _loading = true;
    });
    _drill.pop();
    await _load();
  }

  Widget _buildSection(
    BuildContext context,
    String categoryId, {
    required bool compact,
  }) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final personaId = _editingPersonaId;
    final persona = _personas
        .where((p) => _personaId(p) == personaId)
        .firstOrNull;
    final q = _searchCtrl.text.trim().toLowerCase();
    final filteredCmds = q.isEmpty
        ? _commands
        : _commands.where((c) {
            if ('${c['cmd'] ?? c['name'] ?? ''} ${c['title'] ?? ''} ${c['category'] ?? ''} ${c['desc'] ?? ''}'
                .toLowerCase()
                .contains(q)) {
              return true;
            }
            final replies = c['replies'];
            return replies is List &&
                replies.whereType<Map>().any(
                  (r) =>
                      '${r['key']} ${r['override'] ?? r['default'] ?? ''} ${variableSearchText(r)}'
                          .toLowerCase()
                          .contains(q),
                );
          }).toList();

    final scopedTexts = {..._allTexts, ..._personaTexts};
    final textEntries = scopedTexts.entries.where((e) {
      if (q.isEmpty) return true;
      return '${e.key} ${e.value.value}'.toLowerCase().contains(q) ||
          variableSearchText(_templateIndex[e.key]).contains(q);
    }).toList()..sort((a, b) => a.key.compareTo(b.key));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.languages, size: 19, color: iconInk),
              title: l10n.t(
                'app_native.ui.replies_commands_help.language_scope',
              ),
              value: _languageKeys.containsKey(_lang)
                  ? l10n.t(_languageKeys[_lang]!)
                  : (_availableLocales
                          .where((l) => l.code == _lang)
                          .firstOrNull
                          ?.name ??
                      _lang),
              showChevron: true,
              onTap: () => _openLanguagePicker(context),
            ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.userRound,
                size: 19,
                color: personaId == null ? iconInk : tokens.destructive,
              ),
              title: l10n.t(
                'app_native.ui.replies_commands_help.persona_scope',
              ),
              value: personaId == null
                  ? l10n.t('commands.persona_default')
                  : persona?['name']?.toString() ?? '#$personaId',
              tintColor: personaId == null ? null : tokens.destructive,
              showChevron: true,
              onTap: () => _openPersonaScope(context),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.users, size: 19, color: iconInk),
              title: l10n.t(
                'app_native.ui.replies_commands_help.persona_manage',
              ),
              showChevron: true,
              onTap: () => _openPersonaManagement(compact: compact),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.upload, size: 19, color: iconInk),
              title: l10n.t('app_native.cmd_ext.import_templates'),
              showChevron: true,
              onTap: _importTemplates,
            ),
            StudioGroupedRow(
              leading:
                  Icon(LucideIcons.wandSparkles, size: 19, color: iconInk),
              title: l10n.t('visual_editor.convert_all'),
              showChevron: true,
              onTap: _openBatchMarkdownConvert,
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.shield, size: 19, color: iconInk),
              title: l10n.t('commands.persona_access'),
              showChevron: true,
              onTap: () => showPersonaAccessPolicyPage(context),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioFilterToolbar(
          search: StudioSearchField(
            controller: _searchCtrl,
            hintText: l10n.t('common.search'),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(height: 16),
        if (!_loading && _loads.hasFailures) LoadFailureBanner(onRetry: _load),
        if (_loading)
          const StudioDelayedSpinner()
        else if (categoryId == 'commands')
          filteredCmds.isEmpty
              ? V2EmptyState(
                  icon: LucideIcons.bookText,
                  title: l10n.t('common.empty'),
                )
              : StudioGroupedSection(
                  children: [
                    for (final c in filteredCmds)
                      StudioGroupedRow(
                        title:
                            '${c['cmd'] ?? c['name'] ?? '—'}${c['title'] != null ? ' · ${c['title']}' : ''}',
                        subtitle: c['desc']
                            ?.toString()
                            .trim()
                            .split('\n')
                            .first
                            .trim(),
                        subtitleMaxLines: 1,
                        showChevron: true,
                        onTap: () => _openCommandDetail(c),
                      ),
                  ],
                )
        else
          textEntries.isEmpty
              ? V2EmptyState(
                  icon: LucideIcons.fileText,
                  title: l10n.t('common.empty'),
                )
              : StudioGroupedSection(
                  title: context.tr('app_native.ui.replies_commands_help.s111'),
                  children: [
                    for (final e in textEntries.take(150))
                      StudioGroupedRow(
                        title: e.key,
                        subtitle: templateDisplaySummary(e.value.value),
                        showChevron: true,
                        onTap: () => _openTemplateEditorSubPage(
                          e.key,
                          _allTexts[e.key] ?? _baseText(const {}),
                          replace: true,
                        ),
                      ),
                  ],
                ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final exportActions = [
      StudioSettingsAction(
        variant: V2ButtonVariant.outline,
        icon: LucideIcons.download,
        label: context.tr('app_native.ui.replies_commands_help.s105'),
        onPressed: _exportTemplates,
      ),
    ];
    final categories = [
      StudioSettingsCategory(
        id: 'commands',
        icon: LucideIcons.bookText,
        title: context.tr('app_native.ui.replies_commands_help.s107'),
        value: '${_commands.length}',
        actions: exportActions,
      ),
      StudioSettingsCategory(
        id: 'texts',
        icon: LucideIcons.fileText,
        title: context.tr('commands.tab_all'),
        value: '${_allTexts.length}',
        actions: exportActions,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) => StudioSettingsPageShell(
        pageTitle: context.tr('nav.commands'),
        contentWidth: 1080,
        categories: categories,
        activeCategoryId: _tab,
        onSelectCategory: (id) => setState(() => _tab = id),
        drillController: _drill,
        sectionBuilder: (context, id) => _buildSection(
          context,
          id,
          compact:
              constraints.maxWidth < StudioSettingsPageShell.compactBreakpoint,
        ),
        onRefresh: _load,
      ),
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
  List<Map<String, dynamic>> _groups = const [];
  List<Map<String, dynamic>> _files = const [];
  String _selectedSource = '';
  int _page = 1;
  int _total = 0;
  int _pageSize = 80;
  static const _helpPageSizes = [20, 50, 80, 100, 200];
  bool _loadingMore = false;
  bool _loading = true;
  int _loadEpoch = 0;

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

  /// [append] adds the page to the loaded entries (phones scroll to load).
  Future<void> _load({int? page, bool append = false}) async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    final epoch = ++_loadEpoch;
    final targetPage = page ?? (studioInfiniteScroll ? 1 : _page);
    if (append) setState(() => _loadingMore = true);
    final lang = AppLocalizations.of(context).languageCode;
    final encLang = Uri.encodeQueryComponent(lang.isEmpty ? 'zh-Hans' : lang);
    try {
      final q = _searchCtrl.text.trim();
      final qParam = q.isNotEmpty ? '&q=${Uri.encodeQueryComponent(q)}' : '';
      final srcParam = _selectedSource.isNotEmpty
          ? '&source=${Uri.encodeQueryComponent(_selectedSource)}'
          : '';
      final res = await Future.wait<dynamic>([
        api
            .getJson(
              '/api/help?management=1&lang=$encLang&page=$targetPage&size=$_pageSize$qParam$srcParam',
            )
            .catchError((_) => const []),
        api.getJson('/api/help/files').catchError((_) => const []),
        api
            .getJson('/api/help/groups?management=1&lang=$encLang$qParam')
            .catchError((_) => const {}),
      ]);
      if (!mounted || epoch != _loadEpoch) return;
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
      final rawCatalog = res[0];
      final parsedCatalog =
          extractExtMaps(rawCatalog, ['items', 'entries', 'topics']);
      final total = rawCatalog is Map && rawCatalog['total'] is num
          ? (rawCatalog['total'] as num).toInt()
          : parsedCatalog.length;
      final parsedGroups = extractExtMaps(res[2], ['groups']);
      setState(() {
        _catalog = append ? [..._catalog, ...parsedCatalog] : parsedCatalog;
        _loadingMore = false;
        _total = total;
        _page = targetPage;
        _groups = parsedGroups;
        _files = fileList;
        _loading = false;
      });
    } catch (_) {
      if (mounted && epoch == _loadEpoch) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  bool get _hasMoreHelp =>
      studioInfiniteScroll && _catalog.length < _total;

  Future<void> _importHelpFile() async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('app_native.cmd_ext.help_import_file'),
      extensions: const ['md', 'txt'],
    );
    if (picked == null || !mounted) return;
    var name = picked.name.trim();
    if (name.toLowerCase().endsWith('.md')) {
      name = name.substring(0, name.length - 3);
    }
    if (name.isEmpty) return;
    try {
      await context.read<AppState>().api.postJson('/api/help/file', body: {
        'name': name,
        'content': utf8.decode(picked.bytes),
      });
      if (!mounted) return;
      await _load();
      if (mounted) {
        showExtToast(
          context,
          context.tr('app_native.ui.replies_commands_help.s139'),
        );
      }
    } catch (e) {
      if (mounted) showExtToast(context, '$e');
    }
  }

  void _openCatalogItemDetail(Map<String, dynamic> item) {
    final title =
        '${item['title'] ?? item['topic'] ?? item['key'] ?? context.tr('knowledge.source_help')}';
    final tKey =
        (item['i18nKey'] ?? item['templateKey'])?.toString().trim();
    final contentLocale =
        '${item['contentLocale'] ?? item['locale'] ?? ''}'.trim();
    final appLang = AppLocalizations.of(context).languageCode;
    final lang = contentLocale.isNotEmpty
        ? contentLocale
        : (appLang.isEmpty ? 'zh-Hans' : appLang);
    final format = '${item['format'] ?? ''}'.trim();
    final customized = item['customized'] == true;
    final dirty = ValueNotifier<bool>(false);
    _drill.replaceRoot(
      context,
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      tag: 'help-cat:${item['key'] ?? title}',
      title: title,
      builder: (_) => _HelpCatalogDetailSubPage(
        dirty: dirty,
        item: item,
        onSaved: tKey == null || tKey.isEmpty
            ? null
            : (val) async {
                await context.read<AppState>().api.putJson(
                  '/api/templates',
                  body: {
                    'locale': lang,
                    'key': tKey,
                    'value': val,
                    if (format.isNotEmpty) 'format': format,
                  },
                );
                await _load();
                if (mounted) _drill.pop();
              },
        onReset: (tKey == null || tKey.isEmpty || !customized)
            ? null
            : () async {
                try {
                  await context.read<AppState>().api.deleteJson(
                    '/api/templates/${Uri.encodeComponent(lang)}/${Uri.encodeComponent(tKey)}',
                  );
                } catch (e) {
                  if (mounted) showExtToast(context, '$e');
                  return;
                }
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
    final dirty = ValueNotifier<bool>(false);
    _drill.replaceRoot(
      context,
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      tag: 'help-file:$name',
      title: name,
      builder: (_) => _HelpFileEditorSubPage(
        dirty: dirty,
        name: name,
        builtin: builtin,
        onSaved: () async {
          await _load();
        },
        onDeleted: builtin
            ? null
            : () async {
                final ok = await showConfirmDialog(
                  context,
                  title: context.tr('app_native.ui.replies_commands_help.s142'),
                  message: context.tr(
                    'helpdoc.delete_confirm',
                    {'name': name},
                  ),
                  destructive: true,
                );
                if (!ok || !mounted) return;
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
    final dirty = ValueNotifier<bool>(false);
    _drill.replaceRoot(
      context,
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      tag: 'help-file:new',
      title: context.tr('helpdoc.new'),
      builder: (_) => _CreateHelpFileSubPage(
        dirty: dirty,
        onCreated: () async {
          await _load();
          if (mounted) _drill.pop();
        },
      ),
    );
  }

  Widget _buildSection(BuildContext context, String categoryId) {
    final l10n = AppLocalizations.of(context);
    final iconInk = AppTokens.of(context).foreground.withValues(alpha: 0.82);
    final totalPages = (_total / _pageSize).ceil().clamp(1, 999999);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (categoryId == 'catalog') ...[
          StudioFilterToolbar(
            search: StudioSearchField(
              controller: _searchCtrl,
              hintText: context.tr('helpdoc.search'),
              onSubmitted: (_) => _load(page: 1),
              onClear: () => _load(page: 1),
            ),
          ),
          if (_groups.isNotEmpty) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                          context.tr('ui_refresh.help_all_sources')),
                      selected: _selectedSource.isEmpty,
                      onSelected: (_) {
                        if (_selectedSource.isEmpty) return;
                        setState(() => _selectedSource = '');
                        _load(page: 1);
                      },
                    ),
                  ),
                  for (final g in _groups)
                    if ('${g['source'] ?? ''}'.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text('${helpSourceLabel(context, '${g['source']}', '${g['kind'] ?? ''}')} (${g['count'] ?? 0})'),
                          selected: _selectedSource == '${g['source']}',
                          onSelected: (_) {
                            final s = '${g['source']}';
                            setState(() =>
                                _selectedSource = _selectedSource == s ? '' : s);
                            _load(page: 1);
                          },
                        ),
                      ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
        ] else if (StudioToolbarActions.of(context).isNotEmpty) ...[
          const StudioFilterToolbar(),
          const SizedBox(height: 16),
        ],
        if (_loading)
          const StudioDelayedSpinner()
        else if (categoryId == 'catalog')
          _catalog.isEmpty
              ? V2EmptyState(
                  icon: LucideIcons.circleHelp,
                  title: l10n.t('common.empty'),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StudioGroupedSection(
                      children: [
                        for (final item in _catalog)
                          StudioGroupedRow(
                            leading: Icon(
                              LucideIcons.bookOpen,
                              size: 16,
                              color: iconInk,
                            ),
                            title:
                                '${item['title'] ?? item['topic'] ?? item['key'] ?? '—'}',
                            subtitle:
                                '${helpSourceLabel(context, '${item['source'] ?? item['group'] ?? ''}', '${item['kind'] ?? ''}')} · ${item['content'] ?? item['summary'] ?? ''}',
                            badge: item['customized'] == true
                                ? V2Badge(
                                    label: context.tr('help_library.customized'),
                                    variant: V2BadgeVariant.info,
                                  )
                                : null,
                            showChevron: true,
                            onTap: () => _openCatalogItemDetail(item),
                          ),
                      ],
                    ),
                    if (_hasMoreHelp)
                      StudioLoadMoreIndicator(
                        loading: _loading || _loadingMore,
                        onLoadMore: () => _load(page: _page + 1, append: true),
                      ),
                    if (!studioInfiniteScroll &&
                        _total > _helpPageSizes.first) ...[
                      const SizedBox(height: 12),
                      StudioPaginationBar(
                        page: _page,
                        pageCount: totalPages,
                        onPageChanged: (p) => _load(page: p),
                        pageSize: _pageSize,
                        pageSizes: _helpPageSizes,
                        total: _total,
                        onPageSizeChanged: (n) {
                          _pageSize = n;
                          _load(page: 1);
                        },
                      ),
                    ],
                  ],
                )
        else if (_files.isEmpty)
          V2EmptyState(
            icon: LucideIcons.circleHelp,
            title: l10n.t('common.empty'),
          )
        else
          StudioGroupedSection(
            children: [
              for (final f in _files)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.fileText, size: 16, color: iconInk),
                  title: f['name']?.toString() ?? f['file']?.toString() ?? '—',
                  badge: f['builtin'] == true
                      ? V2Badge(
                          label: context.tr('common.builtin'),
                          variant: V2BadgeVariant.info,
                        )
                      : null,
                  showChevron: true,
                  onTap: () => _openHelpFileSubPage(f),
                ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final actions = [
      StudioSettingsAction(
        variant: V2ButtonVariant.outline,
        icon: LucideIcons.upload,
        label: context.tr('app_native.cmd_ext.help_import_file'),
        onPressed: _importHelpFile,
      ),
      StudioSettingsAction(
        icon: LucideIcons.plus,
        label: context.tr('helpdoc.new'),
        onPressed: _openCreateFileSubPage,
      ),
    ];
    return StudioLoadMore(
      hasMore: _hasMoreHelp && _tab == 'catalog',
      loading: _loading || _loadingMore,
      onLoadMore: () => _load(page: _page + 1, append: true),
      child: StudioSettingsPageShell(
      pageTitle: context.tr('nav.help'),
      contentWidth: 1120,
      categories: [
        StudioSettingsCategory(
          id: 'catalog',
          icon: LucideIcons.bookOpen,
          title: context.tr('app_native.ui.replies_commands_help.s130'),
          value: '${_total > 0 ? _total : _catalog.length}',
          actions: actions,
        ),
        StudioSettingsCategory(
          id: 'files',
          icon: LucideIcons.fileText,
          title: context.tr('helpdoc.src_file'),
          value: '${_files.length}',
          actions: actions,
        ),
      ],
      activeCategoryId: _tab,
      onSelectCategory: (id) => setState(() => _tab = id),
      drillController: _drill,
      sectionBuilder: _buildSection,
      onRefresh: _load,
      ),
    );
  }
}

class _HelpCatalogDetailSubPage extends StatefulWidget {
  final ValueNotifier<bool> dirty;

  const _HelpCatalogDetailSubPage({
    required this.dirty,
    required this.item,
    this.onSaved,
    this.onReset,
  });

  final Map<String, dynamic> item;
  final Future<void> Function(String val)? onSaved;
  final Future<void> Function()? onReset;

  @override
  State<_HelpCatalogDetailSubPage> createState() =>
      _HelpCatalogDetailSubPageState();
}

class _HelpCatalogDetailSubPageState extends State<_HelpCatalogDetailSubPage> {
  late final TextEditingController _ctrl;
  late final String _original;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: '${widget.item['content'] ?? widget.item['summary'] ?? ''}',
    );
    _original = _ctrl.text;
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
    final source = '${widget.item['source'] ?? widget.item['group'] ?? ''}'.trim();
    final locale = '${widget.item['contentLocale'] ?? widget.item['locale'] ?? ''}'.trim();

    final editorBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s133'),
          children: [
            if (source.isNotEmpty)
              StudioGroupedRow(
                title: context.tr('ui_refresh.help_source'),
                value: helpSourceLabel(
                  context,
                  source,
                  '${widget.item['kind'] ?? ''}',
                ),
              ),
            if (locale.isNotEmpty)
              StudioGroupedRow(
                title: context.tr('app_native.ui.replies_commands_help.language_scope'),
                value: locale,
                valueMono: true,
              ),
            if ('${widget.item['i18nKey'] ?? widget.item['templateKey'] ?? ''}'.isNotEmpty)
              StudioGroupedRow(
                title: context.tr('app_native.ui.replies_commands_help.s135'),
                value: '${widget.item['i18nKey'] ?? widget.item['templateKey']}',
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
                      onChanged: (value) {
                        widget.dirty.value = value != _original;
                        setState(() {});
                      },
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
            label: _saving ? context.tr('common.saving') : context.tr('app_native.ui.replies_commands_help.s137'),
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
        if (widget.onReset != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.rotateCcw,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: context.tr('helpdoc.reset'),
                destructive: true,
                onTap: _saving
                    ? null
                    : () async {
                        final ok = await showDestructiveConfirm(
                          context,
                          title: context.tr('helpdoc.reset'),
                          message: context.tr('ui_refresh.help_reset_hint'),
                          confirmLabel: context.tr('helpdoc.reset'),
                        );
                        if (!ok || !mounted) return;
                        setState(() => _saving = true);
                        try {
                          await widget.onReset!();
                        } finally {
                          if (mounted) setState(() => _saving = false);
                        }
                      },
              ),
            ],
          ),
        ],
      ],
    );

    if (!editable) return editorBody;

    return StudioEditorPreview(
      minWidth: 640,
      separatePreviewOnCompact: true,
      previewTitle: context.tr('common.preview'),
      editor: editorBody,
      preview: _HelpFormattedPreview(text: _ctrl.text),
    );
  }
}

class _HelpFileEditorSubPage extends StatefulWidget {
  final ValueNotifier<bool> dirty;

  const _HelpFileEditorSubPage({
    required this.dirty,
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
  String _savedText = '';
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
      _savedText = _ctrl.text;
      widget.dirty.value = false;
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
    final text = _ctrl.text;
    setState(() => _saving = true);
    try {
      await context.read<AppState>().api.postJson('/api/help/file', body: {
        'name': widget.name,
        'content': text,
      });
      if (!mounted) return;
      _savedText = text;
      widget.dirty.value = _ctrl.text != text;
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

    final editorColumn = Column(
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
          title: context.tr('ui_refresh.help_content'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                controller: _ctrl,
                minLines: 14,
                maxLines: 28,
                readOnly: _loads.hasFailures,
                onChanged: (value) {
                  widget.dirty.value = value != _savedText;
                  setState(() {});
                },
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
        Row(
          children: [
            Expanded(
              child: V2Button(
                label: context.tr('app_native.cmd_ext.help_export_file'),
                icon: LucideIcons.download,
                variant: V2ButtonVariant.secondary,
                onPressed: () => saveDownloadedBytes(
                  context,
                  filename: '${widget.name}.md',
                  bytes: Uint8List.fromList(utf8.encode(_ctrl.text)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: V2Button(
                label: _saving
                    ? context.tr('common.saving')
                    : context.tr('app_native.ui.replies_commands_help.s141'),
                icon: LucideIcons.save,
                loading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ),
          ],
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

    return StudioEditorPreview(
      minWidth: 640,
      separatePreviewOnCompact: true,
      previewTitle: context.tr('common.preview'),
      editor: editorColumn,
      preview: _HelpFormattedPreview(text: _ctrl.text),
    );
  }
}

class _HelpFormattedPreview extends StatelessWidget {
  const _HelpFormattedPreview({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final trimmed = text.trim();
    final lines = trimmed.isEmpty ? const <String>[] : text.split('\n');
    return StudioGroupedSection(
      title: context.tr('common.preview'),
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: trimmed.isEmpty
              ? Text(
                  context.tr('app_native.ui.replies_commands_help.s136'),
                  style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final rawLine in lines) _buildLine(rawLine, tokens),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildLine(String rawLine, AppTokens tokens) {
    final line = rawLine.trimRight();
    if (line.isEmpty) return const SizedBox(height: 8);
    if (line.startsWith('### ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: SelectableText(
          line.substring(4),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: tokens.foreground,
          ),
        ),
      );
    }
    if (line.startsWith('## ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: SelectableText(
          line.substring(3),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: tokens.foreground,
          ),
        ),
      );
    }
    if (line.startsWith('# ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: SelectableText(
          line.substring(2),
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
            color: tokens.foreground,
          ),
        ),
      );
    }
    if (line.startsWith('- ') || line.startsWith('* ')) {
      return Padding(
        padding: const EdgeInsets.only(left: 8, bottom: 3),
        child: SelectableText(
          '• ${line.substring(2)}',
          style: TextStyle(fontSize: 13, height: 1.5, color: tokens.foreground),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: SelectableText(
        line,
        style: TextStyle(fontSize: 13, height: 1.5, color: tokens.foreground),
      ),
    );
  }
}

class _CreateHelpFileSubPage extends StatefulWidget {
  final ValueNotifier<bool> dirty;

  const _CreateHelpFileSubPage({required this.dirty, required this.onCreated});

  final Future<void> Function() onCreated;

  @override
  State<_CreateHelpFileSubPage> createState() => _CreateHelpFileSubPageState();
}

class _CreateHelpFileSubPageState extends State<_CreateHelpFileSubPage> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _contentCtrl = TextEditingController();
  bool _saving = false;

  void _markEdited(String _) {
    widget.dirty.value = _nameCtrl.text.isNotEmpty || _contentCtrl.text.isNotEmpty;
  }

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
                  Text(context.tr('helpdoc.name'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameCtrl,
                    onChanged: _markEdited,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: InputDecoration(hintText: context.tr('helpdoc.name_ph')),
                  ),
                  const SizedBox(height: 12),
                  Text(context.tr('ui_refresh.help_content'),
                      style: TextStyle(
                          fontSize: 12.5, color: tokens.mutedForeground)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _contentCtrl,
                    onChanged: _markEdited,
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
          label: _saving ? context.tr('common.creating') : context.tr('app_native.ui.replies_commands_help.s146'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving
              ? null
              : () async {
                  final name = _nameCtrl.text.trim();
                  if (name.isEmpty) {
                    showExtToast(context, context.tr('helpdoc.need_name'));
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

/// A help entry's origin as the WebUI names it; the core sends `rule:coc7`.
String helpSourceLabel(BuildContext context, String source, String kind) {
  final cut = source.indexOf(':');
  final name = {'name': cut < 0 ? '' : source.substring(cut + 1)};
  return switch (cut < 0 ? source : source.substring(0, cut)) {
    '' => '',
    'builtin' => context.tr('common.builtin'),
    'custom' => context.tr('help_library.custom'),
    'file' => '${context.tr('helpdoc.src_file')} · ${name['name']}',
    'rule' => context.tr('helpdoc.src_rule', name),
    'lua' => context.tr('helpdoc.src_lua', name),
    'helpdoc' => context.tr(
        kind == 'rule' ? 'helpdoc.src_rule' : 'help_library.pack',
        name,
      ),
    'plugin' => context.tr('helpdoc.src_plugin', name),
    _ => context.tr('help_library.other', {'source': source}),
  };
}
