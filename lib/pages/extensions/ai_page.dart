import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/local_file_io.dart';
import '../../utils/load_tracker.dart';
import '../../widgets/load_failure_banner.dart';
import '../../widgets/secret_text_field.dart';
import '../../widgets/studio_drilldown.dart';
import '../../widgets/v2_ui.dart';
import 'modules_rules_decks_pages.dart';

// ============================================================================
// 7. AI & Knowledge Base Page (/ai) — Multi-Level Settings Grouped Layout
// ============================================================================

class AiPage extends StatefulWidget {
  const AiPage({super.key});

  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  final StudioDrillController _drill = StudioDrillController();
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  String _activeCat = 'providers';

  Map<String, dynamic> _aiCfg = {};
  Map<String, dynamic> _kbStatus = {};
  Map<String, dynamic> _kbSettings = {};
  List<Map<String, dynamic>> _kbEntries = const [];
  List<Map<String, dynamic>> _memories = const [];

  final TextEditingController _memSearchCtrl = TextEditingController();
  bool _loading = true;
  final LoadTracker _loads = LoadTracker();
  bool _saving = false;

  static List<(String, String, String)> get _usageDefs =>
      [
    ('reply', appTr('ai.usage_reply'), 'reply'),
    ('npc', appTr('app_native.ui.ai.s001'), 'npc'),
    ('polish', appTr('app_native.ui.ai.s002'), 'polish'),
    ('translate', appTr('app_native.ui.ai.s003'), 'translate'),
    ('memory', appTr('app_native.ui.ai.s004'), 'memory'),
    ('summary', appTr('app_native.ui.ai.s005'), 'summary'),
    ('vision', appTr('app_native.ui.ai.s006'), 'vision'),
    ('speech', appTr('app_native.ui.ai.s007'), 'speech'),
    ('tools', appTr('app_native.ui.ai.s008'), 'tools'),
    ('embed', appTr('app_native.ui.ai.s009'), 'embed'),
    ('rerank', appTr('app_native.ui.ai.s010'), 'rerank'),
  ];

  static List<(String, String, String, IconData)> get _featureDefs =>
      [
    ('chat', appTr('app_native.ui.ai.s011'), appTr('app_native.ui.ai.s012'), LucideIcons.messageSquare),
    ('npc', appTr('app_native.ui.ai.s013'), appTr('app_native.ui.ai.s014'), LucideIcons.venetianMask),
    ('polish', appTr('app_native.ui.ai.s015'), appTr('app_native.ui.ai.s016'), LucideIcons.wandSparkles),
    ('translate', appTr('app_native.ui.ai.s017'), appTr('app_native.ui.ai.s018'), LucideIcons.languages),
    ('speech', appTr('app_native.ui.ai.s019'), appTr('app_native.ui.ai.s020'), LucideIcons.mic),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _drill.dispose();
    _rev.dispose();
    _memSearchCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _providers => _aiCfg['providers'] is List
      ? (_aiCfg['providers'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList()
      : const [];

  List<Map<String, dynamic>> get _models => _aiCfg['models'] is List
      ? (_aiCfg['models'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList()
      : const [];

  Map<String, dynamic> get _usages => _aiCfg['usages'] is Map
      ? Map<String, dynamic>.from(_aiCfg['usages'] as Map)
      : const {};

  Map<String, dynamic> get _params => _aiCfg['params'] is Map
      ? Map<String, dynamic>.from(_aiCfg['params'] as Map)
      : const {};

  Future<void> _load() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    _loads.reset();
    try {
      final res = await Future.wait<dynamic>([
        _loads.track('/api/system/ai', api.getJson('/api/system/ai'), const {}),
        api.getJson('/api/knowledge/status').catchError((_) => const {}),
        _loads.track('/api/knowledge/settings', api.getJson('/api/knowledge/settings'), const {}),
        api.getJson('/api/knowledge/entries').catchError((_) => const []),
        api.getJson('/api/system/ai/memory').catchError((_) => const []),
      ]);
      if (!mounted) return;
      setState(() {
        _aiCfg = res[0] is Map<String, dynamic>
            ? Map<String, dynamic>.from(res[0] as Map)
            : {};
        _kbStatus = res[1] is Map<String, dynamic>
            ? Map<String, dynamic>.from(res[1] as Map)
            : {};
        _kbSettings = res[2] is Map<String, dynamic>
            ? Map<String, dynamic>.from(res[2] as Map)
            : {};
        _kbEntries = extractExtMaps(res[3]);
        _memories = extractExtMaps(res[4], ['memories', 'items', 'entries']);
        _loading = false;
      });
      _rev.value++;
    } catch (_) {
      _loads.failAll();
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<bool> _saveAi(Map<String, dynamic> patch) async {
    // Merging into an unread (empty) config would replace the whole AI setup.
    if (refuseUnreadSave(context, _loads, '/api/system/ai')) return false;
    final api = context.read<AppState>().api;
    setState(() => _saving = true);
    try {
      final merged = {..._aiCfg, ...patch};
      final saved = await api.putJson('/api/system/ai', body: merged);
      if (!mounted) return false;
      setState(() {
        _aiCfg = saved is Map<String, dynamic>
            ? Map<String, dynamic>.from(saved)
            : merged;
      });
      _rev.value++;
      return true;
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.ai.s021', {'p0': '$e'}));
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testModel(Map<String, dynamic> m) async {
    final prov = _providers
        .where((p) => p['id'] == m['provider_id'])
        .firstOrNull;
    try {
      final res = await context.read<AppState>().api.postJson(
        '/api/system/ai/test',
        body: {
          'id': m['id'],
          'model': m,
          'provider': ?prov,
        },
      );
      if (mounted) {
        final latency = res is Map && res['latency_ms'] != null
            ? ' (${res['latency_ms']}ms)'
            : '';
        showExtToast(context, context.tr('app_native.ui.ai.s022', {'p0': latency}));
      }
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.ai.s023', {'p0': '$e'}));
    }
  }

  Future<void> _importKbJson() async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('app_native.ui.ai.s024'),
      extensions: const ['json'],
    );
    if (picked == null || !mounted) return;
    try {
      final decoded =
          jsonDecode(utf8.decode(picked.bytes, allowMalformed: true));
      await context.read<AppState>().api.postJson(
        '/api/knowledge/import',
        body: decoded is Map ? decoded : {'entries': decoded},
      );
      await _load();
      if (mounted) showExtToast(context, context.tr('app_native.ui.ai.s025'));
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.ai.s026', {'p0': '$e'}));
    }
  }

  void _openProviderEditor({Map<String, dynamic>? existing}) {
    _drill.push(
      title: existing == null ? context.tr('app_native.ui.ai.s027') : context.tr('ai.edit_provider'),
      builder: (_) => _AiProviderEditorSubPage(
        existing: existing,
        onSave: (entry) async {
          final list = _providers.toList();
          final idx = list.indexWhere((p) => p['id'] == entry['id']);
          if (idx >= 0) {
            list[idx] = entry;
          } else {
            list.add(entry);
          }
          final ok = await _saveAi({'providers': list});
          if (ok && mounted) _drill.pop();
        },
        onDelete: existing == null
            ? null
            : () async {
                final next = _providers
                    .where((p) => p['id'] != existing['id'])
                    .toList();
                final ok = await _saveAi({'providers': next});
                if (ok && mounted) _drill.pop();
              },
      ),
    );
  }

  void _openModelEditor({Map<String, dynamic>? existing}) {
    final providers = _providers;
    if (providers.isEmpty) {
      showExtToast(context, context.tr('app_native.ui.ai.s028'));
      return;
    }
    _drill.push(
      title: existing == null ? context.tr('app_native.ui.ai.s029') : context.tr('app_native.ui.ai.s030'),
      builder: (_) => _AiModelEditorSubPage(
        existing: existing,
        providers: providers,
        onTest: existing == null ? null : () => _testModel(existing),
        onSave: (entry) async {
          final list = _models.toList();
          final idx = list.indexWhere((m) => m['id'] == entry['id']);
          if (idx >= 0) {
            list[idx] = entry;
          } else {
            list.add(entry);
          }
          final ok = await _saveAi({'models': list});
          if (ok && mounted) _drill.pop();
        },
        onDelete: existing == null
            ? null
            : () async {
                final next =
                    _models.where((m) => m['id'] != existing['id']).toList();
                final ok = await _saveAi({'models': next});
                if (ok && mounted) _drill.pop();
              },
      ),
    );
  }

  void _openUsageEditor(String usageKey, String label) {
    _drill.push(
      title: label,
      builder: (_) => _AiUsageEditorSubPage(
        usageKey: usageKey,
        title: label,
        models: _models,
        current: _usages[usageKey] is Map
            ? Map<String, dynamic>.from(_usages[usageKey] as Map)
            : const {'strategy': 'balance', 'models': []},
        onSave: (slot) async {
          final next = Map<String, dynamic>.from(_usages);
          next[usageKey] = slot;
          final ok = await _saveAi({'usages': next});
          if (ok && mounted) _drill.pop();
        },
      ),
    );
  }

  void _openFeatureEditor(String key, String label, String desc) {
    final sub = _aiCfg[key] is Map
        ? Map<String, dynamic>.from(_aiCfg[key] as Map)
        : <String, dynamic>{};
    _drill.push(
      title: label,
      builder: (_) => _AiFeatureEditorSubPage(
        label: label,
        description: desc,
        initial: sub,
        onSave: (next) async {
          final ok = await _saveAi({key: next});
          if (ok && mounted) _drill.pop();
        },
      ),
    );
  }

  void _openKbEntryEditor({Map<String, dynamic>? existing}) {
    _drill.push(
      title: existing == null ? context.tr('app_native.ui.ai.s031') : context.tr('app_native.ui.ai.s032'),
      builder: (_) => _AiKbEntryEditorSubPage(
        existing: existing,
        onSave: (body) async {
          final api = context.read<AppState>().api;
          try {
            if (existing != null && existing['id'] != null) {
              await api.putJson('/api/knowledge/entries', body: body);
            } else {
              await api.postJson('/api/knowledge/entries', body: body);
            }
            await _load();
            if (mounted) _drill.pop();
          } catch (e) {
            if (mounted) showExtToast(context, context.tr('app_native.ui.ai.s033', {'p0': '$e'}));
          }
        },
        onDelete: existing == null || existing['id'] == null
            ? null
            : () async {
                try {
                  await context.read<AppState>().api.deleteJson(
                        '/api/knowledge/entries?id=${Uri.encodeQueryComponent('${existing['id']}')}',
                      );
                  await _load();
                  if (mounted) _drill.pop();
                } catch (e) {
                  if (mounted) showExtToast(context, context.tr('app_native.ui.ai.s034', {'p0': '$e'}));
                }
              },
      ),
    );
  }

  void _openKbSettingsEditor() {
    _drill.push(
      title: context.tr('app_native.ui.ai.s035'),
      builder: (_) => _AiKbSettingsSubPage(
        initial: _kbSettings,
        onSave: (next) async {
          if (refuseUnreadSave(context, _loads, '/api/knowledge/settings')) {
            return;
          }
          try {
            await context
                .read<AppState>()
                .api
                .putJson('/api/knowledge/settings', body: next);
            if (!mounted) return;
            setState(() => _kbSettings = next);
            _rev.value++;
            _drill.pop();
          } catch (e) {
            if (mounted) showExtToast(context, context.tr('app_native.ui.ai.s036', {'p0': '$e'}));
          }
        },
      ),
    );
  }

  void _openKbSearchTester() {
    _drill.push(
      title: context.tr('app_native.ui.ai.s037'),
      builder: (_) => _AiKbSearchSubPage(settings: _kbSettings),
    );
  }

  Widget _buildEngineMasterCard(AppTokens tokens) {
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    return StudioGroupedSection(
      footer: context.tr('app_native.ui.ai.s038'),
      children: [
        StudioGroupedRow(
          leading: Icon(LucideIcons.sparkles, size: 19, color: iconInk),
          title: context.tr('app_native.ui.ai.s039'),
          subtitle: _aiCfg['enabled'] == true ? context.tr('app_native.ui.ai.s040') : context.tr('app_native.ui.ai.s041'),
          trailing: V2Switch(
            value: _aiCfg['enabled'] == true,
            onChanged: _saving ? null : (v) => _saveAi({'enabled': v}),
          ),
        ),
      ],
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
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final isDesktop = MediaQuery.sizeOf(context).width >= 760;

    if (_loading) {
      return const StudioDelayedSpinner();
    }

    switch (catId) {
      case 'providers':
        final providers = _providers;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isDesktop) ...[
              _buildEngineMasterCard(tokens),
              const SizedBox(height: 16),
            ],
            StudioGroupedSection(
              title: context.tr('app_native.ui.ai.s042', {'p0': '${providers.length}'}),
              footer: context.tr('app_native.ui.ai.s043'),
              children: [
                if (providers.isEmpty)
                  StudioGroupedRow(
                    title: context.tr('app_native.ui.ai.s044'),
                    subtitle: context.tr('app_native.ui.ai.s045'),
                  )
                else
                  for (final p in providers)
                    StudioGroupedRow(
                      leading: Icon(LucideIcons.server, size: 18, color: iconInk),
                      title: p['name']?.toString() ?? 'Provider',
                      subtitle: p['base_url']?.toString(),
                      value: p['enabled'] == false ? context.tr('replies.filter_disabled') : context.tr('common.enabled'),
                      showChevron: true,
                      onTap: () => _openProviderEditor(existing: p),
                    ),
                StudioGroupedRow(
                  leading: Icon(
                    LucideIcons.plus,
                    size: 18,
                    color: tokens.primary,
                  ),
                  title: context.tr('app_native.ui.ai.s027'),
                  titleColor: tokens.primary,
                  showChevron: true,
                  onTap: () => _openProviderEditor(),
                ),
              ],
            ),
          ],
        );

      case 'models':
        final models = _models;
        final providersById = {
          for (final p in _providers) '${p['id']}': '${p['name'] ?? p['id']}',
        };
        return StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s046', {'p0': '${models.length}'}),
          footer: context.tr('app_native.ui.ai.s047'),
          children: [
            if (models.isEmpty)
              StudioGroupedRow(
                title: context.tr('app_native.ui.ai.s048'),
                subtitle: context.tr('app_native.ui.ai.s049'),
              )
            else
              for (final m in models)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.cpu, size: 18, color: iconInk),
                  title:
                      '${m['name'] ?? m['model'] ?? 'Model'}',
                  subtitle:
                      '${m['model'] ?? ''} · ${m['kind'] ?? 'chat'} · ${providersById['${m['provider_id']}'] ?? m['provider_id'] ?? ''}',
                  trailing: V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    label: context.tr('common.test'),
                    onPressed: () => _testModel(m),
                  ),
                  showChevron: true,
                  onTap: () => _openModelEditor(existing: m),
                ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
              title: context.tr('app_native.ui.ai.s029'),
              titleColor: tokens.primary,
              showChevron: true,
              onTap: () => _openModelEditor(),
            ),
          ],
        );

      case 'routing':
        final usages = _usages;
        return StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s050'),
          footer: context.tr('app_native.ui.ai.s051'),
          children: [
            for (final (key, label, code) in _usageDefs)
              StudioGroupedRow(
                title: label,
                subtitle: code,
                value: () {
                  final u = usages[key];
                  if (u is Map && u['models'] is List) {
                    final cnt = (u['models'] as List).length;
                    if (cnt == 0) return context.tr('app_native.ui.ai.s052');
                    final strat =
                        u['strategy'] == 'priority' ? context.tr('app_native.ui.ai.s053') : context.tr('ai.strategy_balance');
                    return context.tr('app_native.ui.ai.s054', {'p0': '$cnt', 'p1': strat});
                  }
                  return context.tr('app_native.ui.ai.s052');
                }(),
                showChevron: true,
                onTap: () => _openUsageEditor(key, label),
              ),
          ],
        );

      case 'params':
        return _AiGlobalParamsSection(
          params: _params,
          saving: _saving,
          onSave: (p) => _saveAi({'params': p}),
        );

      case 'features':
        return StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s055'),
          footer: context.tr('app_native.ui.ai.s056'),
          children: [
            for (final (key, label, desc, icon) in _featureDefs)
              StudioGroupedRow(
                leading: Icon(icon, size: 18, color: iconInk),
                title: label,
                subtitle: desc,
                trailing: V2Switch(
                  value: _aiCfg[key] is Map &&
                      (_aiCfg[key] as Map)['enabled'] == true,
                  onChanged: _saving
                      ? null
                      : (v) {
                          final sub = _aiCfg[key] is Map
                              ? Map<String, dynamic>.from(_aiCfg[key] as Map)
                              : <String, dynamic>{};
                          sub['enabled'] = v;
                          _saveAi({key: sub});
                        },
                ),
                showChevron: true,
                onTap: () => _openFeatureEditor(key, label, desc),
              ),
          ],
        );

      case 'memory':
        final q = _memSearchCtrl.text.trim().toLowerCase();
        final filtered = q.isEmpty
            ? _memories
            : _memories
                .where((m) =>
                    '${m['content'] ?? ''} ${m['summary'] ?? ''} ${m['scope'] ?? ''} ${m['groupId'] ?? ''}'
                        .toLowerCase()
                        .contains(q))
                .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioSearchField(
              controller: _memSearchCtrl,
              hintText: context.tr('app_native.ui.ai.s057'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            if (filtered.isEmpty)
              V2EmptyState(
                icon: LucideIcons.brain,
                title: context.tr('app_native.ui.ai.s058'),
              )
            else
              StudioGroupedSection(
                title: context.tr('app_native.ui.ai.s059', {'p0': '${filtered.length}'}),
                children: [
                  for (final mem in filtered.take(80))
                    StudioGroupedRow(
                      title:
                          '${mem['content'] ?? mem['summary'] ?? mem['text'] ?? ''}',
                      subtitle:
                          '${mem['type'] ?? 'fact'} · ${mem['scope'] ?? mem['groupId'] ?? context.tr('app_native.ui.ai.f01')}',
                      trailing: mem['id'] != null
                          ? V2Button(
                              variant: V2ButtonVariant.ghost,
                              size: V2ButtonSize.icon,
                              destructiveText: true,
                              icon: LucideIcons.trash2,
                              onPressed: () async {
                                await context.read<AppState>().api.deleteJson(
                                      '/api/system/ai/memory?id=${Uri.encodeQueryComponent('${mem['id']}')}',
                                    );
                                await _load();
                              },
                            )
                          : null,
                    ),
                ],
              ),
          ],
        );

      case 'knowledge':
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioGroupedSection(
              title: context.tr('app_native.ui.ai.s061'),
              children: [
                StudioGroupedRow(
                  leading: Icon(LucideIcons.database, size: 18, color: iconInk),
                  title: context.tr('app_native.ui.ai.s062'),
                  value:
                      '${_kbStatus['help'] ?? 0} / ${_kbStatus['docs'] ?? 0} / ${_kbStatus['custom'] ?? _kbEntries.length}',
                  valueMono: true,
                ),
                StudioGroupedRow(
                  leading: Icon(LucideIcons.radar, size: 18, color: iconInk),
                  title: context.tr('app_native.ui.ai.s063'),
                  value: _kbStatus['aiEnabled'] == true
                      ? '${_kbStatus['embedModel'] ?? context.tr('app_native.ui.ai.f02')}'
                      : context.tr('app_native.ui.ai.s065'),
                ),
                StudioGroupedRow(
                  leading: Icon(LucideIcons.slidersHorizontal,
                      size: 18, color: iconInk),
                  title: context.tr('app_native.ui.ai.s035'),
                  value:
                      context.tr('app_native.ui.ai.s066', {'p0': '${_kbSettings['topK'] ?? _kbSettings['top_k'] ?? 5}', 'p1': '${_kbSettings['threshold'] ?? 0.5}'}),
                  showChevron: true,
                  onTap: _openKbSettingsEditor,
                ),
                StudioGroupedRow(
                  leading: Icon(LucideIcons.search, size: 18, color: iconInk),
                  title: context.tr('app_native.ui.ai.s067'),
                  subtitle: context.tr('app_native.ui.ai.s068'),
                  showChevron: true,
                  onTap: _openKbSearchTester,
                ),
                StudioGroupedRow(
                  leading: Icon(LucideIcons.upload,
                      size: 18, color: tokens.primary),
                  title: context.tr('app_native.ui.ai.s024'),
                  titleColor: tokens.primary,
                  showChevron: true,
                  onTap: _importKbJson,
                ),
              ],
            ),
            const SizedBox(height: 16),
            StudioGroupedSection(
              title: context.tr('app_native.ui.ai.s069', {'p0': '${_kbEntries.length}'}),
              children: [
                if (_kbEntries.isEmpty)
                  StudioGroupedRow(
                    title: context.tr('app_native.ui.ai.s070'),
                    subtitle: context.tr('app_native.ui.ai.s071'),
                  )
                else
                  for (final e in _kbEntries.take(80))
                    StudioGroupedRow(
                      title: e['title']?.toString() ??
                          e['topic']?.toString() ??
                          '#${e['id']}',
                      subtitle: '${e['content'] ?? e['text'] ?? ''}',
                      showChevron: true,
                      onTap: () => _openKbEntryEditor(existing: e),
                    ),
                StudioGroupedRow(
                  leading:
                      Icon(LucideIcons.plus, size: 18, color: tokens.primary),
                  title: context.tr('app_native.ui.ai.s031'),
                  titleColor: tokens.primary,
                  showChevron: true,
                  onTap: () => _openKbEntryEditor(),
                ),
              ],
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final providers = _providers;
    final models = _models;
    final usages = _usages;
    final boundUsages = _usageDefs.where((u) {
      final slot = usages[u.$1];
      return slot is Map &&
          slot['models'] is List &&
          (slot['models'] as List).isNotEmpty;
    }).length;
    final enabledFeatures = _featureDefs.where((f) {
      final sub = _aiCfg[f.$1];
      return sub is Map && sub['enabled'] == true;
    }).length;
    final temp = _params['temperature'] ?? 0.7;

    final categories = [
      StudioSettingsCategory(
        id: 'providers',
        group: context.tr('app_native.ui.ai.s072'),
        icon: LucideIcons.server,
        title: context.tr('app_native.ui.ai.s073'),
        value: context.tr('app_native.ui.ai.s074', {'p0': '${providers.length}'}),
      ),
      StudioSettingsCategory(
        id: 'models',
        group: context.tr('app_native.ui.ai.s072'),
        icon: LucideIcons.cpu,
        title: context.tr('app_native.ui.ai.s075'),
        value: context.tr('app_native.ui.ai.s074', {'p0': '${models.length}'}),
      ),
      StudioSettingsCategory(
        id: 'routing',
        group: context.tr('app_native.ui.ai.s072'),
        icon: LucideIcons.gitBranch,
        title: context.tr('app_native.ui.ai.s076'),
        value: '$boundUsages / ${_usageDefs.length}',
      ),
      StudioSettingsCategory(
        id: 'params',
        group: context.tr('app_native.ui.ai.s072'),
        icon: LucideIcons.slidersHorizontal,
        title: context.tr('app_native.ui.ai.s077'),
        value: 'T=$temp',
      ),
      StudioSettingsCategory(
        id: 'features',
        group: context.tr('app_native.ui.ai.s078'),
        icon: LucideIcons.wandSparkles,
        title: context.tr('app_native.ui.ai.s079'),
        value: '$enabledFeatures / ${_featureDefs.length}',
      ),
      StudioSettingsCategory(
        id: 'memory',
        group: context.tr('app_native.ui.ai.s080'),
        icon: LucideIcons.brain,
        title: context.tr('app_native.ui.ai.s081'),
        value: context.tr('app_native.ui.ai.s082', {'p0': '${_memories.length}'}),
      ),
      StudioSettingsCategory(
        id: 'knowledge',
        group: context.tr('app_native.ui.ai.s080'),
        icon: LucideIcons.bookOpen,
        title: context.tr('app_native.ui.ai.s083'),
        value: context.tr('app_native.ui.ai.s082', {'p0': '${_kbEntries.length}'}),
      ),
    ];

    return ListenableBuilder(
      listenable: _rev,
      builder: (context, _) {
        return StudioSettingsPageShell(
          pageTitle: l10n.t('nav.ai'),
          categories: categories,
          activeCategoryId: _activeCat,
          onSelectCategory: (id) => setState(() => _activeCat = id),
          drillController: _drill,
          mobileIndexTopBuilder: (_) => _buildEngineMasterCard(tokens),
          headerTrailing: V2Badge(
            label: _aiCfg['enabled'] == true ? context.tr('common.enabled') : context.tr('app_native.ui.ai.s084'),
            variant: _aiCfg['enabled'] == true
                ? V2BadgeVariant.success
                : V2BadgeVariant.neutral,
            dot: true,
          ),
          sectionBuilder: _buildSection,
        );
      },
    );
  }
}

// ── Sub-Pages (Clean QQ-NT Grouped Editors — zero cramped raw-ID dialogs) ──

class _AiProviderEditorSubPage extends StatefulWidget {
  const _AiProviderEditorSubPage({
    required this.existing,
    required this.onSave,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final Future<void> Function(Map<String, dynamic> entry) onSave;
  final Future<void> Function()? onDelete;

  @override
  State<_AiProviderEditorSubPage> createState() =>
      _AiProviderEditorSubPageState();
}

class _AiProviderEditorSubPageState extends State<_AiProviderEditorSubPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final ObscuringTextEditingController _keyCtrl;
  late bool _enabled;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: '${widget.existing?['name'] ?? ''}');
    _urlCtrl = TextEditingController(
      text: '${widget.existing?['base_url'] ?? 'https://api.openai.com/v1'}',
    );
    _keyCtrl = ObscuringTextEditingController(
      text: '${widget.existing?['api_key'] ?? ''}',
    );
    _enabled = widget.existing?['enabled'] != false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final url = _urlCtrl.text.trim();
    if (name.isEmpty || url.isEmpty) {
      showExtToast(context, context.tr('app_native.ui.ai.s085'));
      return;
    }
    setState(() => _saving = true);
    try {
      final id = widget.existing?['id']?.toString() ??
          'prov_${DateTime.now().millisecondsSinceEpoch}';
      final entry = <String, dynamic>{
        ...?widget.existing,
        'id': id,
        'name': name,
        'base_url': url,
        if (_keyCtrl.text.trim().isNotEmpty) 'api_key': _keyCtrl.text.trim(),
        'enabled': _enabled,
      };
      await widget.onSave(entry);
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
          title: context.tr('app_native.ui.ai.s086'),
          footer: context.tr('app_native.ui.ai.s087'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.tr('app_native.ui.ai.s088'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(
                      hintText: context.tr('app_native.ui.ai.s089'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Base URL',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _urlCtrl,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'https://api.openai.com/v1',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'API Key',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SecretTextField(
                    controller: _keyCtrl,
                    hintText: widget.existing != null ? context.tr('app_native.ui.ai.s090') : 'sk-...',
                  ),
                ],
              ),
            ),
            StudioGroupedRow(
              title: context.tr('app_native.ui.ai.s091'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.ai.s092') : context.tr('app_native.ui.ai.s093'),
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
                title: context.tr('app_native.ui.ai.s094'),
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

class _AiModelEditorSubPage extends StatefulWidget {
  const _AiModelEditorSubPage({
    required this.existing,
    required this.providers,
    required this.onSave,
    this.onTest,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final List<Map<String, dynamic>> providers;
  final Future<void> Function(Map<String, dynamic> entry) onSave;
  final VoidCallback? onTest;
  final Future<void> Function()? onDelete;

  @override
  State<_AiModelEditorSubPage> createState() => _AiModelEditorSubPageState();
}

class _AiModelEditorSubPageState extends State<_AiModelEditorSubPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _maxTokensCtrl;
  late String _providerId;
  late String _kind;
  late bool _enabled;
  bool _saving = false;

  static List<(String, String)> get _kinds =>
      [
    ('chat', appTr('app_native.ui.ai.s095')),
    ('embed', appTr('app_native.ui.ai.s096')),
    ('vision', appTr('app_native.ui.ai.s097')),
    ('speech', appTr('app_native.ui.ai.s098')),
    ('rerank', appTr('app_native.ui.ai.s099')),
  ];

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: '${widget.existing?['name'] ?? ''}');
    _modelCtrl =
        TextEditingController(text: '${widget.existing?['model'] ?? ''}');
    _maxTokensCtrl = TextEditingController(
      text: '${widget.existing?['max_tokens'] ?? 2048}',
    );
    _providerId = widget.existing?['provider_id']?.toString() ??
        '${widget.providers.first['id']}';
    _kind = widget.existing?['kind']?.toString() ?? 'chat';
    _enabled = widget.existing?['enabled'] != false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _modelCtrl.dispose();
    _maxTokensCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final model = _modelCtrl.text.trim();
    if (model.isEmpty) {
      showExtToast(context, context.tr('app_native.ui.ai.s100'));
      return;
    }
    setState(() => _saving = true);
    try {
      final id = widget.existing?['id']?.toString() ??
          'mdl_${DateTime.now().millisecondsSinceEpoch}';
      final entry = <String, dynamic>{
        ...?widget.existing,
        'id': id,
        'name': _nameCtrl.text.trim().isEmpty ? model : _nameCtrl.text.trim(),
        'provider_id': _providerId,
        'model': model,
        'kind': _kind,
        'max_tokens': int.tryParse(_maxTokensCtrl.text.trim()) ?? 2048,
        'enabled': _enabled,
      };
      await widget.onSave(entry);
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
          title: context.tr('app_native.ui.ai.s101'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.tr('ruleed.full_name'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(hintText: context.tr('app_native.ui.ai.s102')),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    context.tr('app_native.ui.ai.s103'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _modelCtrl,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'deepseek-chat / gpt-4o-mini / qwen2.5',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    context.tr('app_native.ui.ai.s104'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _maxTokensCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  ),
                ],
              ),
            ),
            StudioGroupedRow(
              title: context.tr('app_native.ui.ai.s105'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s106'),
          children: [
            for (final p in widget.providers)
              StudioGroupedRow(
                title: '${p['name'] ?? p['id']}',
                subtitle: p['base_url']?.toString(),
                trailing: '${p['id']}' == _providerId
                    ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                    : null,
                onTap: () => setState(() => _providerId = '${p['id']}'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s107'),
          children: [
            for (final (k, label) in _kinds)
              StudioGroupedRow(
                title: label,
                trailing: k == _kind
                    ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                    : null,
                onTap: () => setState(() => _kind = k),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (widget.onTest != null) ...[
              Expanded(
                child: V2Button(
                  variant: V2ButtonVariant.outline,
                  icon: LucideIcons.activity,
                  label: context.tr('app_native.ui.ai.s108'),
                  onPressed: widget.onTest,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: V2Button(
                label: _saving ? context.tr('app_native.ui.ai.s092') : context.tr('app_native.ui.ai.s109'),
                icon: LucideIcons.check,
                loading: _saving,
                onPressed: _saving ? null : _submit,
              ),
            ),
          ],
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
                title: context.tr('app_native.ui.ai.s110'),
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

class _AiUsageEditorSubPage extends StatefulWidget {
  const _AiUsageEditorSubPage({
    required this.usageKey,
    required this.title,
    required this.models,
    required this.current,
    required this.onSave,
  });

  final String usageKey;
  final String title;
  final List<Map<String, dynamic>> models;
  final Map<String, dynamic> current;
  final Future<void> Function(Map<String, dynamic> slot) onSave;

  @override
  State<_AiUsageEditorSubPage> createState() => _AiUsageEditorSubPageState();
}

class _AiUsageEditorSubPageState extends State<_AiUsageEditorSubPage> {
  late String _strategy;
  late List<String> _selectedIds;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _strategy = '${widget.current['strategy'] ?? 'balance'}';
    final raw = widget.current['models'];
    _selectedIds = raw is List
        ? raw
            .map((e) => e is Map ? '${e['id']}' : '$e')
            .where((s) => s.isNotEmpty)
            .toList()
        : <String>[];
  }

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      await widget.onSave({
        'strategy': _strategy,
        'models': [
          for (final id in _selectedIds) {'id': id, 'weight': 1},
        ],
      });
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
          title: context.tr('app_native.ui.ai.s111'),
          children: [
            StudioGroupedRow(
              title: context.tr('app_native.ui.ai.s112'),
              subtitle: context.tr('app_native.ui.ai.s113'),
              trailing: _strategy == 'balance'
                  ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                  : null,
              onTap: () => setState(() => _strategy = 'balance'),
            ),
            StudioGroupedRow(
              title: context.tr('app_native.ui.ai.s114'),
              subtitle: context.tr('app_native.ui.ai.s115'),
              trailing: _strategy == 'priority'
                  ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                  : null,
              onTap: () => setState(() => _strategy = 'priority'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s116', {'p0': '${_selectedIds.length}'}),
          footer: widget.models.isEmpty
              ? context.tr('app_native.ui.ai.s117')
              : context.tr('app_native.ui.ai.s118', {'p0': widget.title}),
          children: [
            if (widget.models.isEmpty)
              StudioGroupedRow(title: context.tr('app_native.ui.ai.s119'))
            else
              for (final m in widget.models)
                StudioGroupedRow(
                  leading: StudioCheckbox(
                    value: _selectedIds.contains('${m['id']}'),
                    onChanged: (v) {
                      final id = '${m['id']}';
                      setState(() {
                        if (v) {
                          if (!_selectedIds.contains(id)) _selectedIds.add(id);
                        } else {
                          _selectedIds.remove(id);
                        }
                      });
                    },
                  ),
                  title: '${m['name'] ?? m['model']}',
                  subtitle: '${m['model'] ?? ''} · ${m['kind'] ?? 'chat'}',
                  onTap: () {
                    final id = '${m['id']}';
                    setState(() {
                      if (_selectedIds.contains(id)) {
                        _selectedIds.remove(id);
                      } else {
                        _selectedIds.add(id);
                      }
                    });
                  },
                ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.ai.s092') : context.tr('app_native.ui.ai.s120'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}

class _AiGlobalParamsSection extends StatefulWidget {
  const _AiGlobalParamsSection({
    required this.params,
    required this.saving,
    required this.onSave,
  });

  final Map<String, dynamic> params;
  final bool saving;
  final Future<bool> Function(Map<String, dynamic> params) onSave;

  @override
  State<_AiGlobalParamsSection> createState() => _AiGlobalParamsSectionState();
}

class _AiGlobalParamsSectionState extends State<_AiGlobalParamsSection> {
  late double _temperature;
  late double _topP;
  late TextEditingController _timeoutCtrl;

  @override
  void initState() {
    super.initState();
    _temperature =
        ((widget.params['temperature'] as num?)?.toDouble() ?? 0.7)
            .clamp(0.0, 2.0);
    _topP = ((widget.params['top_p'] as num?)?.toDouble() ?? 0.95)
        .clamp(0.05, 1.0);
    _timeoutCtrl = TextEditingController(
      text: '${widget.params['timeout_sec'] ?? 30}',
    );
  }

  @override
  void dispose() {
    _timeoutCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s121'),
          footer: context.tr('app_native.ui.ai.s122'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.tr('app_native.ui.ai.s123'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Text(
                        _temperature.toStringAsFixed(2),
                        style: TextStyle(
                          fontSize: 13,
                          fontFamily: 'monospace',
                          color: tokens.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _temperature,
                    min: 0.0,
                    max: 2.0,
                    divisions: 40,
                    activeColor: tokens.primary,
                    onChanged: (v) => setState(() => _temperature = v),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.tr('app_native.ui.ai.s124'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Text(
                        _topP.toStringAsFixed(2),
                        style: TextStyle(
                          fontSize: 13,
                          fontFamily: 'monospace',
                          color: tokens.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _topP,
                    min: 0.05,
                    max: 1.0,
                    divisions: 19,
                    activeColor: tokens.primary,
                    onChanged: (v) => setState(() => _topP = v),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.tr('app_native.ui.ai.s125'),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _timeoutCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: widget.saving ? context.tr('app_native.ui.ai.s092') : context.tr('app_native.ui.ai.s126'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: widget.saving,
          onPressed: widget.saving
              ? null
              : () async {
                  await widget.onSave({
                    ...widget.params,
                    'temperature': double.parse(_temperature.toStringAsFixed(2)),
                    'top_p': double.parse(_topP.toStringAsFixed(2)),
                    'timeout_sec': int.tryParse(_timeoutCtrl.text.trim()) ?? 30,
                  });
                },
        ),
      ],
    );
  }
}

class _AiFeatureEditorSubPage extends StatefulWidget {
  const _AiFeatureEditorSubPage({
    required this.label,
    required this.description,
    required this.initial,
    required this.onSave,
  });

  final String label;
  final String description;
  final Map<String, dynamic> initial;
  final Future<void> Function(Map<String, dynamic> next) onSave;

  @override
  State<_AiFeatureEditorSubPage> createState() =>
      _AiFeatureEditorSubPageState();
}

class _AiFeatureEditorSubPageState extends State<_AiFeatureEditorSubPage> {
  late bool _enabled;
  late final TextEditingController _promptCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _enabled = widget.initial['enabled'] == true;
    _promptCtrl = TextEditingController(
      text: '${widget.initial['system_prompt'] ?? widget.initial['prompt'] ?? ''}',
    );
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          footer: widget.description,
          children: [
            StudioGroupedRow(
              title: context.tr('app_native.ui.ai.s127', {'p0': widget.label}),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s128'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                controller: _promptCtrl,
                minLines: 6,
                maxLines: 14,
                style: TextStyle(fontSize: 13.5, color: tokens.foreground),
                decoration: InputDecoration(
                  hintText: context.tr('app_native.ui.ai.s129'),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.ai.s092') : context.tr('app_native.ui.ai.s130'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving
              ? null
              : () async {
                  setState(() => _saving = true);
                  try {
                    await widget.onSave({
                      ...widget.initial,
                      'enabled': _enabled,
                      'system_prompt': _promptCtrl.text,
                    });
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
        ),
      ],
    );
  }
}

class _AiKbSettingsSubPage extends StatefulWidget {
  const _AiKbSettingsSubPage({
    required this.initial,
    required this.onSave,
  });

  final Map<String, dynamic> initial;
  final Future<void> Function(Map<String, dynamic> next) onSave;

  @override
  State<_AiKbSettingsSubPage> createState() => _AiKbSettingsSubPageState();
}

class _AiKbSettingsSubPageState extends State<_AiKbSettingsSubPage> {
  late final TextEditingController _topKCtrl;
  late double _threshold;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _topKCtrl = TextEditingController(
      text: '${widget.initial['topK'] ?? widget.initial['top_k'] ?? 5}',
    );
    _threshold =
        ((widget.initial['threshold'] as num?)?.toDouble() ?? 0.5)
            .clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    _topKCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s131'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.tr('app_native.ui.ai.s132'),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _topKCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.tr('app_native.ui.ai.s133'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Text(
                        _threshold.toStringAsFixed(2),
                        style: TextStyle(
                          fontSize: 13,
                          fontFamily: 'monospace',
                          color: tokens.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _threshold,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    activeColor: tokens.primary,
                    onChanged: (v) => setState(() => _threshold = v),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.ai.s092') : context.tr('app_native.ui.ai.s134'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving
              ? null
              : () async {
                  setState(() => _saving = true);
                  try {
                    await widget.onSave({
                      ...widget.initial,
                      'topK': int.tryParse(_topKCtrl.text.trim()) ?? 5,
                      'threshold': double.parse(_threshold.toStringAsFixed(2)),
                    });
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
        ),
      ],
    );
  }
}

class _AiKbSearchSubPage extends StatefulWidget {
  const _AiKbSearchSubPage({required this.settings});

  final Map<String, dynamic> settings;

  @override
  State<_AiKbSearchSubPage> createState() => _AiKbSearchSubPageState();
}

class _AiKbSearchSubPageState extends State<_AiKbSearchSubPage> {
  final TextEditingController _ctrl = TextEditingController();
  List<Map<String, dynamic>> _hits = const [];
  List<Map<String, dynamic>> _below = const [];
  bool _searching = false;
  bool _searched = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final q = _ctrl.text.trim();
    if (q.isEmpty) return;
    setState(() => _searching = true);
    try {
      final res = await context.read<AppState>().api.postJson(
        '/api/knowledge/search',
        body: {'query': q, 'settings': widget.settings},
      );
      if (!mounted) return;
      setState(() {
        _hits = extractExtMaps(res, ['hits', 'results']);
        _below = res is Map && res['below'] is List
            ? (res['below'] as List).whereType<Map<String, dynamic>>().toList()
            : const [];
        _searched = true;
      });
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.ai.s135', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s136'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: StudioSearchField(
                      controller: _ctrl,
                      hintText: context.tr('app_native.ui.ai.s137'),
                      onSubmitted: (_) => _run(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.sm,
                    label: _searching ? context.tr('app_native.ui.ai.s138') : context.tr('knowledge.test_run'),
                    loading: _searching,
                    onPressed: _searching ? null : _run,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_searched && _hits.isEmpty)
          V2EmptyState(
            icon: LucideIcons.searchX,
            title: context.tr('app_native.ui.ai.s139'),
            description: context.tr('app_native.ui.ai.s140'),
          )
        else if (_hits.isNotEmpty)
          StudioGroupedSection(
            title: context.tr('app_native.ui.ai.s141', {'p0': '${_hits.length}', 'p1': '${_below.length}'}),
            children: [
              for (final h in _hits)
                StudioGroupedRow(
                  title:
                      '${h['title'] ?? h['source'] ?? context.tr('app_native.ui.ai.f03')}${h['score'] != null ? ' (${(h['score'] as num).toStringAsFixed(2)})' : ''}',
                  subtitle: '${h['text'] ?? h['content'] ?? h['snippet'] ?? ''}',
                ),
            ],
          ),
      ],
    );
  }
}

class _AiKbEntryEditorSubPage extends StatefulWidget {
  const _AiKbEntryEditorSubPage({
    required this.existing,
    required this.onSave,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final Future<void> Function(Map<String, dynamic> body) onSave;
  final Future<void> Function()? onDelete;

  @override
  State<_AiKbEntryEditorSubPage> createState() =>
      _AiKbEntryEditorSubPageState();
}

class _AiKbEntryEditorSubPageState extends State<_AiKbEntryEditorSubPage> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _tagsCtrl;
  late final TextEditingController _contentCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(
      text: '${widget.existing?['title'] ?? widget.existing?['topic'] ?? ''}',
    );
    _tagsCtrl = TextEditingController(
      text: widget.existing?['tags'] is List
          ? (widget.existing!['tags'] as List).join(', ')
          : '${widget.existing?['tags'] ?? ''}',
    );
    _contentCtrl = TextEditingController(
      text: '${widget.existing?['content'] ?? widget.existing?['text'] ?? ''}',
    );
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _tagsCtrl.dispose();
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
          title: context.tr('app_native.ui.ai.s143'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.tr('app_native.ui.ai.s144'),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _titleCtrl,
                    decoration: InputDecoration(hintText: context.tr('app_native.ui.ai.s145')),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    context.tr('app_native.ui.ai.s146'),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _tagsCtrl,
                    decoration: InputDecoration(hintText: context.tr('app_native.ui.ai.s147')),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    context.tr('app_native.ui.ai.s148'),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _contentCtrl,
                    minLines: 6,
                    maxLines: 14,
                    decoration: InputDecoration(hintText: context.tr('app_native.ui.ai.s149')),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('app_native.ui.ai.s092') : context.tr('app_native.ui.ai.s150'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving
              ? null
              : () async {
                  if (_contentCtrl.text.trim().isEmpty) {
                    showExtToast(context, context.tr('app_native.ui.ai.s151'));
                    return;
                  }
                  setState(() => _saving = true);
                  try {
                    final tags = _tagsCtrl.text
                        .split(RegExp(r'[,，]+'))
                        .map((s) => s.trim())
                        .where((s) => s.isNotEmpty)
                        .toList();
                    await widget.onSave({
                      if (widget.existing?['id'] != null)
                        'id': widget.existing!['id'],
                      'title': _titleCtrl.text.trim(),
                      'tags': tags,
                      'content': _contentCtrl.text.trim(),
                    });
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
                title: context.tr('app_native.ui.ai.s152'),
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
