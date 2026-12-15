import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/core_api_client.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/load_tracker.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/load_failure_banner.dart';
import '../../widgets/studio_drilldown.dart';
import '../../widgets/v2_ui.dart';
import 'ai_config_codec.dart';
import 'ai_sections.dart';
import 'modules_rules_decks_pages.dart';

// ============================================================================
// 7. AI & Knowledge Base Page (/ai) — Lossless Patching & 7 Unified Categories
// ============================================================================

const List<String> kAiCategoryIds = [
  'models',
  'chat',
  'npc',
  'tools',
  'memory',
  'knowledge',
  'polish_translate',
];

class AiPage extends StatefulWidget {
  const AiPage({
    super.key,
    this.initialCategory,
    this.hideInnerSidebar = false,
    this.startInMobileDetail = false,
  });

  final String? initialCategory;
  final bool hideInnerSidebar;
  final bool startInMobileDetail;

  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  final StudioDrillController _drill = StudioDrillController();
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  late String _activeCat;

  Map<String, dynamic> _aiCfg = {};
  Map<String, dynamic> _kbStatus = {};
  Map<String, dynamic> _kbSettings = {};
  List<Map<String, dynamic>> _kbEntries = const [];

  // Memory browser state (split by kind: summary | fact | alias)
  String _memKind = 'summary';
  String _memScopeFilter = '';
  List<Map<String, dynamic>> _memories = const [];
  bool _memLoading = false;
  final TextEditingController _memSearchCtrl = TextEditingController();

  // Models & Routing UI state
  bool _showAllUsages = true;
  final Map<String, AiModelTestOutcome> _modelTestOutcomes = {};
  final Set<String> _testingModelIds = {};

  bool _loading = true;
  final LoadTracker _loads = LoadTracker();
  bool _saving = false;
  int _loadEpoch = 0;
  String? _loadedCoreUrl;

  @override
  void initState() {
    super.initState();
    _activeCat = _normalizeCategory(widget.initialCategory);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant AiPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCategory != oldWidget.initialCategory &&
        widget.initialCategory != null) {
      final next = _normalizeCategory(widget.initialCategory);
      if (next != _activeCat) {
        _drill.clear();
        setState(() => _activeCat = next);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final currentUrl = context.read<AppState>().api.baseUrl;
    if (_loadedCoreUrl != null && _loadedCoreUrl != currentUrl) {
      _drill.clear();
      _modelTestOutcomes.clear();
      _load();
    }
  }

  @override
  void dispose() {
    _drill.dispose();
    _rev.dispose();
    _memSearchCtrl.dispose();
    super.dispose();
  }

  String _normalizeCategory(String? raw) {
    if (raw == null || raw.isEmpty) return 'models';
    if (kAiCategoryIds.contains(raw)) return raw;
    if (raw == 'providers' || raw == 'routing' || raw == 'params') {
      return 'models';
    }
    if (raw == 'features') return 'chat';
    if (raw == 'polish' || raw == 'translate') return 'polish_translate';
    return 'models';
  }

  List<Map<String, dynamic>> _mapList(dynamic raw) => raw is List
      ? raw.whereType<Map>().map((e) => aiDeepCopyMap(e)).toList()
      : const [];

  Map<String, dynamic> _mapSection(String key) => _aiCfg[key] is Map
      ? aiDeepCopyMap(_aiCfg[key] as Map)
      : const <String, dynamic>{};

  List<Map<String, dynamic>> get _providers => _mapList(_aiCfg['providers']);
  List<Map<String, dynamic>> get _models => _mapList(_aiCfg['models']);
  Map<String, dynamic> get _usages => _mapSection('usages');
  Map<String, dynamic> get _params => _mapSection('params');
  Map<String, dynamic> get _chat => _mapSection('chat');
  Map<String, dynamic> get _polish => _mapSection('polish');
  Map<String, dynamic> get _translate => _mapSection('translate');
  Map<String, dynamic> get _memoryCfg => _mapSection('memory');
  Map<String, dynamic> get _tools => _mapSection('tools');
  Map<String, dynamic> get _npc => _mapSection('npc');
  Map<String, dynamic> get _whitelist => _mapSection('whitelist');
  Map<String, dynamic> get _vision => _mapSection('vision');
  Map<String, dynamic> get _speech => _mapSection('speech');
  Map<String, dynamic> get _defaults => _mapSection('defaults');

  List<Map<String, dynamic>> get _npcList => _mapList(_npc['list']);

  bool get _hasEmbedModel {
    if (_kbStatus['embedModel'] == true) return true;
    final embedSlot = _usages['embed'];
    if (embedSlot is Map && embedSlot['models'] is List) {
      return (embedSlot['models'] as List).isNotEmpty;
    }
    return false;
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
        _loads.track('/api/system/ai', api.getJson('/api/system/ai'), const {}),
        api.getJson('/api/knowledge/status').catchError((_) => const {}),
        _loads.track(
          '/api/knowledge/settings',
          api.getJson('/api/knowledge/settings'),
          const {},
        ),
        api.getJson('/api/knowledge/entries').catchError((_) => const []),
        _fetchMemoriesRaw(api, _memKind, _memScopeFilter),
      ]);
      if (!mounted || epoch != _loadEpoch) return;
      if (context.read<AppState>().api.baseUrl != coreUrl) return;
      setState(() {
        _aiCfg = res[0] is Map ? aiDeepCopyMap(res[0] as Map) : {};
        _kbStatus = res[1] is Map ? aiDeepCopyMap(res[1] as Map) : {};
        _kbSettings = res[2] is Map ? aiDeepCopyMap(res[2] as Map) : {};
        _kbEntries = extractExtMaps(res[3]);
        _memories = res[4] as List<Map<String, dynamic>>;
        _loading = false;
      });
      _rev.value++;
    } catch (_) {
      if (!mounted || epoch != _loadEpoch) return;
      _loads.failAll();
      setState(() => _loading = false);
    }
  }

  Future<List<Map<String, dynamic>>> _fetchMemoriesRaw(
    CoreApiClient api,
    String kind,
    String scopeId,
  ) async {
    try {
      final params = <String, String>{
        'kind': kind,
        if (scopeId.isNotEmpty) 'scope_id': scopeId,
      };
      final uri = Uri(path: '/api/system/ai/memory', queryParameters: params);
      final res = await api.getJson(uri.toString());
      return extractExtMaps(res, ['items', 'memories', 'entries']);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _reloadMemories({String? kind, String? scopeId}) async {
    final nextKind = kind ?? _memKind;
    final nextScope = scopeId ?? _memScopeFilter;
    final api = context.read<AppState>().api;
    final coreUrl = api.baseUrl;
    final epoch = _loadEpoch;
    setState(() {
      _memKind = nextKind;
      _memScopeFilter = nextScope;
      _memLoading = true;
    });
    final items = await _fetchMemoriesRaw(api, nextKind, nextScope);
    if (!mounted || epoch != _loadEpoch) return;
    if (context.read<AppState>().api.baseUrl != coreUrl) return;
    setState(() {
      _memories = items;
      _memLoading = false;
    });
    _rev.value++;
  }

  /// Sends ONLY a minimal RFC 7396 merge patch to `PUT /api/system/ai`.
  /// Never sends untouched sections or read-only `defaults`.
  Future<bool> _patchAi(Map<String, dynamic> patch) async {
    if (patch.isEmpty) return true;
    if (refuseUnreadSave(context, _loads, '/api/system/ai')) return false;
    if (_saving) return false;
    final api = context.read<AppState>().api;
    final coreUrl = api.baseUrl;
    final cleanPatch = aiDeepCopyMap(patch)..remove('defaults');
    if (cleanPatch.isEmpty) return true;

    setState(() => _saving = true);
    try {
      final saved = await api.putJson('/api/system/ai', body: cleanPatch);
      if (!mounted || context.read<AppState>().api.baseUrl != coreUrl) {
        return false;
      }
      setState(() {
        if (saved is Map) {
          _aiCfg = aiDeepCopyMap(saved);
        }
      });
      _rev.value++;
      return true;
    } catch (e) {
      if (mounted) {
        showExtToast(context, context.tr('app_native.ui.ai.s021', {'p0': '$e'}));
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Re-reads `/api/system/ai`, merges a single array mutation by stable key,
  /// blocks overwrite on concurrent conflict, and sends ONLY the updated array.
  Future<bool> _mutateAiArray({
    required List<Map<String, dynamic>> Function(Map<String, dynamic> cfg)
        extractList,
    required Map<String, dynamic> Function(
      List<Map<String, dynamic>> merged,
      Map<String, dynamic> freshCfg,
    ) buildPatch,
    required String Function(Map<String, dynamic> item) keyOf,
    Map<String, dynamic>? baselineItem,
    Map<String, dynamic>? editedItem,
    bool delete = false,
    Set<String> ignoreServerFields = const {},
    String? Function(Map<String, dynamic> freshCfg)? precheckError,
  }) async {
    if (refuseUnreadSave(context, _loads, '/api/system/ai')) return false;
    if (_saving) return false;
    final api = context.read<AppState>().api;
    final coreUrl = api.baseUrl;
    setState(() => _saving = true);
    try {
      // Save-time re-read so concurrent edits on sibling items are never lost!
      final freshRaw = await api.getJson('/api/system/ai');
      if (!mounted || context.read<AppState>().api.baseUrl != coreUrl) {
        return false;
      }
      final freshCfg = freshRaw is Map ? aiDeepCopyMap(freshRaw) : _aiCfg;
      if (precheckError != null) {
        final err = precheckError(freshCfg);
        if (err != null) {
          showExtToast(context, err);
          return false;
        }
      }
      final freshList = extractList(freshCfg);
      final merge = aiMergeArrayItem(
        freshList: freshList,
        keyOf: keyOf,
        baselineItem: baselineItem,
        editedItem: editedItem,
        delete: delete,
        ignoreServerFields: ignoreServerFields,
      );
      if (merge.conflict) {
        if (mounted) {
          setState(() => _aiCfg = freshCfg);
          _rev.value++;
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted) return;
            final reload = await showConfirmDialog(
              context,
              title: context.tr('app_native.ai_cfg.conflict_title'),
              message: context.tr('app_native.ai_cfg.conflict_desc'),
              confirmLabel: context.tr('app_native.ai_cfg.reload_latest'),
              cancelLabel: context.tr('app_native.ai_cfg.keep_editing'),
            );
            if (reload && mounted) {
              _drill.pop();
              await _load();
            }
          });
        }
        return false;
      }

      final patch = buildPatch(merge.merged, freshCfg);
      final saved = await api.putJson('/api/system/ai', body: patch);
      if (!mounted || context.read<AppState>().api.baseUrl != coreUrl) {
        return false;
      }
      setState(() {
        if (saved is Map) _aiCfg = aiDeepCopyMap(saved);
      });
      _rev.value++;
      return true;
    } catch (e) {
      if (mounted) {
        showExtToast(context, context.tr('app_native.ui.ai.s021', {'p0': '$e'}));
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<AiModelTestOutcome> _runModelTest(
    Map<String, dynamic> modelDraft, {
    bool storeInline = false,
  }) async {
    final api = context.read<AppState>().api;
    final prov = _providers
        .where((p) => '${p['id']}' == '${modelDraft['provider_id']}')
        .firstOrNull;
    final modelId = '${modelDraft['id'] ?? ''}';
    if (storeInline && modelId.isNotEmpty) {
      setState(() => _testingModelIds.add(modelId));
    }
    try {
      final res = await api.postJson(
        '/api/system/ai/test',
        body: {
          if (modelId.isNotEmpty) 'id': modelId,
          'model': modelDraft,
          'provider': ?prov,
        },
        timeout: const Duration(seconds: 35),
      );
      final outcome = aiParseModelTestResult(res);
      if (mounted) {
        if (storeInline && modelId.isNotEmpty) {
          setState(() => _modelTestOutcomes[modelId] = outcome);
        }
        if (outcome.ok) {
          showExtToast(
            context,
            context.tr('app_native.ai_cfg.test_passed_reply', {
              'p0': '${outcome.latencyMs ?? 0}',
            }),
          );
        } else {
          showExtToast(
            context,
            context.tr('app_native.ai_cfg.test_failed_msg', {
              'p0': outcome.error.isNotEmpty ? outcome.error : 'Failed',
            }),
          );
        }
      }
      return outcome;
    } catch (e) {
      final outcome = AiModelTestOutcome(ok: false, reply: '', error: '$e');
      if (mounted) {
        if (storeInline && modelId.isNotEmpty) {
          setState(() => _modelTestOutcomes[modelId] = outcome);
        }
        showExtToast(
          context,
          context.tr('app_native.ai_cfg.test_failed_msg', {'p0': '$e'}),
        );
      }
      return outcome;
    } finally {
      if (mounted && storeInline && modelId.isNotEmpty) {
        setState(() => _testingModelIds.remove(modelId));
      }
    }
  }

  Future<void> _importKbJson() async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('knowledge.import'),
      extensions: const ['json'],
    );
    if (picked == null || !mounted) return;
    try {
      final decoded =
          jsonDecode(utf8.decode(picked.bytes, allowMalformed: true));
      Map<String, dynamic> payload;
      if (decoded is List) {
        payload = {'entries': decoded};
      } else if (decoded is Map && decoded['entries'] is List) {
        payload = {'entries': decoded['entries']};
      } else {
        showExtToast(context, context.tr('knowledge.import_invalid'));
        return;
      }
      final res = await context
          .read<AppState>()
          .api
          .postJson('/api/knowledge/import', body: payload);
      await _load();
      if (!mounted) return;
      final count = res is Map ? (res['imported'] as num?)?.toInt() : null;
      showExtToast(
        context,
        count != null
            ? context.tr('knowledge.import_done', {'count': '$count'})
            : context.tr('app_native.ui.ai.s025'),
      );
    } catch (e) {
      if (mounted) {
        showExtToast(context, context.tr('app_native.ui.ai.s026', {'p0': '$e'}));
      }
    }
  }

  // ── Sub-page openers with unsaved-changes guard ───────────────────────────

  void _openProviderEditor({Map<String, dynamic>? existing}) {
    final dirty = ValueNotifier<bool>(false);
    final baseline = existing == null ? null : aiDeepCopyMap(existing);
    final inUseCount = existing == null
        ? 0
        : _models
            .where((m) => '${m['provider_id']}' == '${existing['id']}')
            .length;
    _drill.push(
      title: existing == null
          ? context.tr('ai.add_provider')
          : context.tr('ai.edit_provider'),
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      builder: (_) => AiProviderEditorSubPage(
        existing: baseline,
        dirty: dirty,
        inUseModelCount: inUseCount,
        onSave: (entry) async {
          final ok = await _mutateAiArray(
            extractList: (cfg) => _mapList(cfg['providers']),
            buildPatch: (merged, _) => {'providers': merged},
            keyOf: (item) => '${item['id'] ?? ''}',
            baselineItem: baseline,
            editedItem: entry,
          );
          if (ok && mounted) _drill.pop();
          return ok;
        },
        onDelete: baseline == null
            ? null
            : () async {
                final ok = await _mutateAiArray(
                  extractList: (cfg) => _mapList(cfg['providers']),
                  buildPatch: (merged, _) => {'providers': merged},
                  keyOf: (item) => '${item['id'] ?? ''}',
                  baselineItem: baseline,
                  delete: true,
                  precheckError: (freshCfg) {
                    final refs = _mapList(freshCfg['models'])
                        .where((m) => '${m['provider_id']}' == '${baseline['id']}')
                        .length;
                    if (refs > 0) {
                      return context
                          .tr('ai.provider_in_use', {'count': '$refs'});
                    }
                    return null;
                  },
                );
                if (ok && mounted) _drill.pop();
                return ok;
              },
      ),
    );
  }

  void _openModelEditor({Map<String, dynamic>? existing}) {
    final providers = _providers;
    if (providers.isEmpty) {
      showExtToast(context, context.tr('ai.provider_none'));
      return;
    }
    final dirty = ValueNotifier<bool>(false);
    final baseline = existing == null ? null : aiDeepCopyMap(existing);
    _drill.push(
      title: existing == null
          ? context.tr('ai.add_model')
          : context.tr('ai.edit_model'),
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      builder: (_) => AiModelEditorSubPage(
        existing: baseline,
        providers: providers,
        dirty: dirty,
        onTestDraft: (draft) => _runModelTest(draft),
        onSave: (entry) async {
          final ok = await _mutateAiArray(
            extractList: (cfg) => _mapList(cfg['models']),
            buildPatch: (merged, freshCfg) {
              final freshUsages = freshCfg['usages'] is Map
                  ? aiDeepCopyMap(freshCfg['usages'] as Map)
                  : const <String, dynamic>{};
              final cleanedUsages = aiPruneInvalidUsages(freshUsages, merged);
              return {
                'models': merged,
                'usages': ?cleanedUsages,
              };
            },
            keyOf: (item) => '${item['id'] ?? ''}',
            baselineItem: baseline,
            editedItem: entry,
            ignoreServerFields: const {'used_tokens', 'used_cost'},
          );
          if (ok && mounted) _drill.pop();
          return ok;
        },
        onDelete: baseline == null
            ? null
            : () async {
                final ok = await _mutateAiArray(
                  extractList: (cfg) => _mapList(cfg['models']),
                  buildPatch: (merged, freshCfg) {
                    final freshUsages = freshCfg['usages'] is Map
                        ? aiDeepCopyMap(freshCfg['usages'] as Map)
                        : const <String, dynamic>{};
                    final cleanedUsages =
                        aiPruneInvalidUsages(freshUsages, merged);
                    return {
                      'models': merged,
                      'usages': ?cleanedUsages,
                    };
                  },
                  keyOf: (item) => '${item['id'] ?? ''}',
                  baselineItem: baseline,
                  delete: true,
                  ignoreServerFields: const {'used_tokens', 'used_cost'},
                );
                if (ok && mounted) _drill.pop();
                return ok;
              },
      ),
    );
  }

  void _openUsageEditor(String usageKey) {
    final def = aiUsageDefByKey(usageKey);
    if (def == null) return;
    final dirty = ValueNotifier<bool>(false);
    final currentSlot = _usages[usageKey] is Map
        ? aiDeepCopyMap(_usages[usageKey] as Map)
        : const <String, dynamic>{'strategy': 'balance', 'models': []};
    _drill.push(
      title: context.tr(def.labelKey),
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      builder: (_) => AiUsageEditorSubPage(
        def: def,
        models: _models,
        current: currentSlot,
        dirty: dirty,
        onSave: (slot) async {
          // Send ONLY this single usage slot — untouched usages stay intact!
          final ok = await _patchAi({
            'usages': {usageKey: slot},
          });
          if (ok && mounted) _drill.pop();
          return ok;
        },
      ),
    );
  }

  void _openNpcEditor({Map<String, dynamic>? existing}) {
    final dirty = ValueNotifier<bool>(false);
    final baseline = existing == null ? null : aiDeepCopyMap(existing);
    final chatModels = _models
        .where((m) => m['kind'] != 'embedding' && m['enabled'] != false)
        .toList();
    _drill.push(
      title: existing == null
          ? context.tr('ai.npc_add')
          : '${existing['name'] ?? context.tr('ai.npc')}',
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      builder: (_) => AiNpcEditorSubPage(
        existing: baseline,
        chatModels: chatModels,
        dirty: dirty,
        onSave: (entry) async {
          final ok = await _mutateAiArray(
            extractList: (cfg) =>
                cfg['npc'] is Map ? _mapList((cfg['npc'] as Map)['list']) : [],
            buildPatch: (merged, _) => {
              'npc': {'list': merged},
            },
            keyOf: (item) => '${item['id'] ?? ''}',
            baselineItem: baseline,
            editedItem: entry,
          );
          if (ok && mounted) _drill.pop();
          return ok;
        },
        onDelete: baseline == null
            ? null
            : () async {
                final ok = await _mutateAiArray(
                  extractList: (cfg) => cfg['npc'] is Map
                      ? _mapList((cfg['npc'] as Map)['list'])
                      : [],
                  buildPatch: (merged, _) => {
                    'npc': {'list': merged},
                  },
                  keyOf: (item) => '${item['id'] ?? ''}',
                  baselineItem: baseline,
                  delete: true,
                );
                if (ok && mounted) _drill.pop();
                return ok;
              },
      ),
    );
  }

  void _openMemoryEditor(Map<String, dynamic> item) {
    final dirty = ValueNotifier<bool>(false);
    final api = context.read<AppState>().api;
    _drill.push(
      title: context.tr('ai.memory_content'),
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      builder: (_) => AiMemoryEditorSubPage(
        api: api,
        kind: '${item['kind'] ?? _memKind}',
        item: item,
        dirty: dirty,
        onChanged: () async {
          await _reloadMemories();
          if (mounted) _drill.pop();
        },
      ),
    );
  }

  void _openKbEntryEditor({Map<String, dynamic>? existing}) {
    final dirty = ValueNotifier<bool>(false);
    final baseline = existing == null ? null : aiDeepCopyMap(existing);
    _drill.push(
      title: existing == null
          ? context.tr('knowledge.add')
          : context.tr('knowledge.edit'),
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      builder: (_) => AiKbEntryEditorSubPage(
        existing: baseline,
        dirty: dirty,
        onSave: (body) async {
          final api = context.read<AppState>().api;
          try {
            await api.postJson('/api/knowledge/entries', body: body);
            await _load();
            if (mounted) _drill.pop();
            return true;
          } catch (e) {
            if (mounted) {
              showExtToast(
                  context, context.tr('app_native.ui.ai.s033', {'p0': '$e'}));
            }
            return false;
          }
        },
        onDelete: baseline == null || baseline['id'] == null
            ? null
            : () async {
                try {
                  await context.read<AppState>().api.deleteJson(
                        '/api/knowledge/entries?id=${Uri.encodeQueryComponent('${baseline['id']}')}',
                      );
                  await _load();
                  if (mounted) _drill.pop();
                  return true;
                } catch (e) {
                  if (mounted) {
                    showExtToast(context,
                        context.tr('app_native.ui.ai.s034', {'p0': '$e'}));
                  }
                  return false;
                }
              },
      ),
    );
  }

  void _openKbSettingsEditor() {
    final dirty = ValueNotifier<bool>(false);
    _drill.push(
      title: context.tr('app_native.ui.ai.s035'),
      confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
      builder: (_) => AiKbSettingsSubPage(
        initial: aiDeepCopyMap(_kbSettings),
        hasEmbedModel: _hasEmbedModel,
        dirty: dirty,
        onSave: (diff) async {
          if (refuseUnreadSave(context, _loads, '/api/knowledge/settings')) {
            return false;
          }
          try {
            final saved = await context
                .read<AppState>()
                .api
                .putJson('/api/knowledge/settings', body: diff);
            if (!mounted) return false;
            setState(() {
              _kbSettings = saved is Map
                  ? aiDeepCopyMap(saved)
                  : {..._kbSettings, ...diff};
            });
            _rev.value++;
            _drill.pop();
            return true;
          } catch (e) {
            if (mounted) {
              showExtToast(
                  context, context.tr('app_native.ui.ai.s036', {'p0': '$e'}));
            }
            return false;
          }
        },
      ),
    );
  }

  void _openKbSearchTester() {
    final api = context.read<AppState>().api;
    _drill.push(
      title: context.tr('knowledge.test_title'),
      builder: (_) => AiKbSearchSubPage(api: api, settings: _kbSettings),
    );
  }

  // ── Shared UI Builders ────────────────────────────────────────────────────

  Widget _buildMasterOffBanner(AppTokens tokens) {
    if (_aiCfg['enabled'] == true || _loads.hasFailures) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.warning.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(tokens.r(10)),
          border: Border.all(color: tokens.warning.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Icon(LucideIcons.triangleAlert, size: 17, color: tokens.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.tr('ai.master_off_hint'),
                style: TextStyle(fontSize: 13, color: tokens.foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEngineMasterCard(AppTokens tokens) {
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    return StudioGroupedSection(
      footer: context.tr('ai.warn'),
      children: [
        StudioGroupedRow(
          leading: Icon(LucideIcons.sparkles, size: 19, color: iconInk),
          title: context.tr('ai.master'),
          subtitle: _aiCfg['enabled'] == true
              ? context.tr('app_native.ui.ai.s040')
              : context.tr('ai.master_desc'),
          trailing: V2Switch(
            value: _aiCfg['enabled'] == true,
            onChanged: _saving ? null : (v) => _patchAi({'enabled': v}),
          ),
        ),
      ],
    );
  }

  String _usageSummaryValue(AiUsageDef def) {
    final slot = _usages[def.key];
    if (slot is Map) {
      final entries = aiParseUsageModels(aiDeepCopyMap(slot));
      if (entries.isNotEmpty) {
        final rawStrat = '${slot['strategy'] ?? 'balance'}';
        final stratKey = def.maxModels == 1
            ? 'ai.strategy_priority'
            : (kAiUsageStrategies.contains(rawStrat)
                ? 'ai.strategy_$rawStrat'
                : 'ai.strategy_balance');
        return context.tr('app_native.ui.ai.s054', {
          'p0': '${entries.length}',
          'p1': context.tr(stratKey),
        });
      }
    }
    return def.noFallback
        ? context.tr('ai.usage_unassigned_none')
        : context.tr('ai.usage_unassigned_fallback');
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

    if (_loading) return const StudioDelayedSpinner();

    switch (catId) {
      case 'models':
        final providers = _providers;
        final models = _models;
        final providersById = {
          for (final p in providers) '${p['id']}': '${p['name'] ?? p['id']}',
        };
        final visibleUsages = _showAllUsages
            ? kAiUsageDefs
            : kAiUsageDefs.where((d) => d.primary).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildEngineMasterCard(tokens),
            const SizedBox(height: 16),
            StudioGroupedSection(
              title: context
                  .tr('app_native.ui.ai.s042', {'p0': '${providers.length}'}),
              footer: context.tr('ai.providers_desc'),
              children: [
                if (providers.isEmpty)
                  StudioGroupedRow(
                    title: context.tr('ai.no_providers'),
                  )
                else
                  for (final p in providers)
                    StudioGroupedRow(
                      leading:
                          Icon(LucideIcons.server, size: 18, color: iconInk),
                      title: p['name']?.toString() ?? 'Provider',
                      subtitle:
                          '${p['base_url'] ?? ''} · ${context.tr('ai.provider_models', {'count': '${models.where((m) => '${m['provider_id']}' == '${p['id']}').length}'})}',
                      value: p['enabled'] == false
                          ? context.tr('replies.filter_disabled')
                          : context.tr('common.enabled'),
                      showChevron: true,
                      onTap: () => _openProviderEditor(existing: p),
                    ),
                StudioGroupedRow(
                  leading:
                      Icon(LucideIcons.plus, size: 18, color: tokens.primary),
                  title: context.tr('ai.add_provider'),
                  titleColor: tokens.primary,
                  showChevron: true,
                  onTap: () => _openProviderEditor(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            StudioGroupedSection(
              title: context
                  .tr('app_native.ui.ai.s046', {'p0': '${models.length}'}),
              footer: context.tr('ai.models_desc'),
              children: [
                if (models.isEmpty)
                  StudioGroupedRow(title: context.tr('ai.no_models'))
                else
                  for (final m in models) ...[
                    StudioGroupedRow(
                      leading: Icon(LucideIcons.cpu, size: 18, color: iconInk),
                      title: '${m['name'] ?? m['model'] ?? 'Model'}',
                      subtitle:
                          '${m['model'] ?? ''} · ${m['kind'] == 'embedding' ? context.tr('ai.kind_embedding') : context.tr('ai.kind_chat')}${m['vision'] == true ? ' · Vision' : ''} · ${providersById['${m['provider_id']}'] ?? m['provider_id'] ?? ''}',
                      trailing: V2Button(
                        variant: V2ButtonVariant.outline,
                        size: V2ButtonSize.sm,
                        label: context.tr('ai.test'),
                        loading: _testingModelIds.contains('${m['id']}'),
                        onPressed: _testingModelIds.contains('${m['id']}')
                            ? null
                            : () => _runModelTest(m, storeInline: true),
                      ),
                      showChevron: true,
                      onTap: () => _openModelEditor(existing: m),
                    ),
                    if (_modelTestOutcomes['${m['id']}'] != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                        child: AiTestOutcomeBanner(
                          outcome: _modelTestOutcomes['${m['id']}']!,
                        ),
                      ),
                  ],
                StudioGroupedRow(
                  leading:
                      Icon(LucideIcons.plus, size: 18, color: tokens.primary),
                  title: context.tr('ai.add_model'),
                  titleColor: tokens.primary,
                  showChevron: true,
                  onTap: () => _openModelEditor(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            StudioGroupedSection(
              title: context.tr('ai.tab_usages'),
              footer: context.tr('ai.usages_desc'),
              children: [
                for (final def in visibleUsages)
                  StudioGroupedRow(
                    title: context.tr(def.labelKey),
                    subtitle: def.key,
                    value: _usageSummaryValue(def),
                    showChevron: true,
                    onTap: () => _openUsageEditor(def.key),
                  ),
                if (!_showAllUsages)
                  StudioGroupedRow(
                    title: context.tr('ai.advanced_usages'),
                    showChevron: true,
                    onTap: () => setState(() => _showAllUsages = true),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            AiGlobalParamsSection(
              params: _params,
              saving: _saving,
              onSave: (diff) => _patchAi({'params': diff}),
            ),
          ],
        );

      case 'chat':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildMasterOffBanner(tokens),
            AiChatSettingsSection(
              chat: _chat,
              vision: _vision,
              speech: _speech,
              memory: _memoryCfg,
              defaults: _defaults,
              saving: _saving,
              onPatchAi: _patchAi,
              onOpenUsage: _openUsageEditor,
              onOpenMemoryKind: (kind) {
                setState(() => _activeCat = 'memory');
                _reloadMemories(kind: kind);
              },
            ),
          ],
        );

      case 'npc':
        final npcs = _npcList;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildMasterOffBanner(tokens),
            StudioGroupedSection(
              title: context.tr('ai.npc'),
              footer: context.tr('ai.npc_desc'),
              children: [
                StudioGroupedRow(
                  title: context.tr('ai.npc'),
                  trailing: V2Switch(
                    value: _npc['enabled'] == true,
                    onChanged: _saving
                        ? null
                        : (v) => _patchAi({
                              'npc': {'enabled': v},
                            }),
                  ),
                ),
                StudioGroupedRow(
                  title: context.tr('ai.usage_npc'),
                  value: _usageSummaryValue(aiUsageDefByKey('npc')!),
                  showChevron: true,
                  onTap: () => _openUsageEditor('npc'),
                ),
                StudioGroupedRow(
                  title: context.tr('ai.usage_mood'),
                  value: _usageSummaryValue(aiUsageDefByKey('mood')!),
                  showChevron: true,
                  onTap: () => _openUsageEditor('mood'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            StudioGroupedSection(
              title: '${context.tr('ai.npc')} (${npcs.length})',
              children: [
                if (npcs.isEmpty)
                  StudioGroupedRow(title: context.tr('ai.npc_empty'))
                else
                  for (final n in npcs)
                    StudioGroupedRow(
                      leading: Icon(LucideIcons.venetianMask,
                          size: 18, color: iconInk),
                      title: '${n['name'] ?? n['id']}',
                      subtitle: [
                        if (n['group']?.toString().isNotEmpty == true)
                          '${n['group']}'
                        else
                          context.tr('app_native.ai_cfg.all_scopes'),
                        if (n['mood_enabled'] == true) context.tr('ai.npc_mood'),
                      ].join(' · '),
                      value: n['enabled'] == false
                          ? context.tr('replies.filter_disabled')
                          : context.tr('common.enabled'),
                      showChevron: true,
                      onTap: () => _openNpcEditor(existing: n),
                    ),
                StudioGroupedRow(
                  leading:
                      Icon(LucideIcons.plus, size: 18, color: tokens.primary),
                  title: context.tr('ai.npc_add'),
                  titleColor: tokens.primary,
                  showChevron: true,
                  onTap: () => _openNpcEditor(),
                ),
              ],
            ),
          ],
        );

      case 'tools':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildMasterOffBanner(tokens),
            AiToolsWhitelistSection(
              tools: _tools,
              whitelist: _whitelist,
              saving: _saving,
              onPatchTools: (diff) => _patchAi({'tools': diff}),
              onToggleWhitelistEnabled: (v) => _patchAi({
                'whitelist': {'enabled': v},
              }),
              onAddWhitelistItem: (item) => _mutateAiArray(
                extractList: (cfg) => cfg['whitelist'] is Map
                    ? _mapList((cfg['whitelist'] as Map)['list'])
                    : [],
                buildPatch: (merged, _) => {
                  'whitelist': {'list': merged},
                },
                keyOf: (e) =>
                    '${e['platform'] ?? ''}:${e['is_group'] == false ? 'u' : 'g'}:${e['id'] ?? ''}',
                editedItem: item,
              ),
              onRemoveWhitelistItem: (item) => _mutateAiArray(
                extractList: (cfg) => cfg['whitelist'] is Map
                    ? _mapList((cfg['whitelist'] as Map)['list'])
                    : [],
                buildPatch: (merged, _) => {
                  'whitelist': {'list': merged},
                },
                keyOf: (e) =>
                    '${e['platform'] ?? ''}:${e['is_group'] == false ? 'u' : 'g'}:${e['id'] ?? ''}',
                baselineItem: item,
                delete: true,
              ),
              onFetchGroupsAndPlayers: () async {
                final api = context.read<AppState>().api;
                final res = await Future.wait<dynamic>([
                  api.getJson('/api/groups').catchError((_) => const []),
                  api.getJson('/api/players').catchError((_) => const []),
                ]);
                return (
                  groups: extractExtMaps(res[0], ['groups', 'items']),
                  players: extractExtMaps(res[1], ['players', 'items']),
                );
              },
            ),
          ],
        );

      case 'memory':
        final q = _memSearchCtrl.text.trim().toLowerCase();
        final scopes = <String>{
          for (final m in _memories)
            if ('${m['scope_id'] ?? ''}'.isNotEmpty) '${m['scope_id']}',
          if (_memScopeFilter.isNotEmpty) _memScopeFilter,
        }.toList()
          ..sort();
        final filtered = q.isEmpty
            ? _memories
            : _memories
                .where((m) =>
                    '${m['content'] ?? ''} ${m['scope_id'] ?? ''} ${m['kind'] ?? ''} ${(m['meta'] is Map ? (m['meta'] as Map)['term'] : '') ?? ''}'
                        .toLowerCase()
                        .contains(q))
                .toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (k, labelKey) in const [
                  ('summary', 'ai.mem_stored'),
                  ('fact', 'ai.mlong_stored'),
                  ('alias', 'ai.group_terms'),
                ])
                  V2Button(
                    size: V2ButtonSize.sm,
                    variant: _memKind == k
                        ? V2ButtonVariant.primary
                        : V2ButtonVariant.outline,
                    label: context.tr(labelKey),
                    onPressed: () => _reloadMemories(kind: k),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (scopes.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  V2Button(
                    size: V2ButtonSize.sm,
                    variant: _memScopeFilter.isEmpty
                        ? V2ButtonVariant.primary
                        : V2ButtonVariant.outline,
                    label: context.tr('app_native.ai_cfg.memory_all_groups'),
                    onPressed: () => _reloadMemories(scopeId: ''),
                  ),
                  for (final s in scopes)
                    V2Button(
                      size: V2ButtonSize.sm,
                      variant: _memScopeFilter == s
                          ? V2ButtonVariant.primary
                          : V2ButtonVariant.outline,
                      label: s,
                      onPressed: () => _reloadMemories(scopeId: s),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: StudioSearchField(
                    controller: _memSearchCtrl,
                    hintText: context.tr('ai.memory_search'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                if (_memScopeFilter.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.sm,
                    variant: V2ButtonVariant.outline,
                    label: context.tr('app_native.ai_cfg.memory_fold_now'),
                    onPressed: () async {
                      final api = this.context.read<AppState>().api;
                      final doneMsg =
                          this.context.tr('app_native.ai_cfg.memory_fold_done');
                      try {
                        await api.postJson(
                          '/api/system/ai/memory',
                          body: {'scope_id': _memScopeFilter},
                          timeout: const Duration(seconds: 35),
                        );
                        await _reloadMemories();
                        if (mounted) {
                          showExtToast(this.context, doneMsg);
                        }
                      } catch (e) {
                        if (mounted) showExtToast(this.context, '$e');
                      }
                    },
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            if (_memLoading)
              const StudioDelayedSpinner()
            else if (filtered.isEmpty)
              V2EmptyState(
                icon: LucideIcons.brain,
                title: context.tr('app_native.ui.ai.s058'),
              )
            else
              StudioGroupedSection(
                title: context
                    .tr('app_native.ui.ai.s059', {'p0': '${filtered.length}'}),
                children: [
                  for (final mem in filtered)
                    StudioGroupedRow(
                      title: '${mem['content'] ?? ''}',
                      subtitle: [
                        '${mem['kind'] ?? _memKind}',
                        '${mem['scope_id'] ?? context.tr('app_native.ui.ai.f01')}',
                        if (mem['kind'] == 'alias' && mem['meta'] is Map)
                          (mem['meta'] as Map)['approved'] == true
                              ? context.tr('ai.term_active')
                              : context.tr('ai.term_pending'),
                      ].join(' · '),
                      showChevron: true,
                      onTap: () => _openMemoryEditor(mem),
                    ),
                ],
              ),
          ],
        );

      case 'polish_translate':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildMasterOffBanner(tokens),
            AiPolishTranslateSection(
              polish: _polish,
              translate: _translate,
              defaults: _defaults,
              saving: _saving,
              onPatchAi: _patchAi,
              onOpenUsage: _openUsageEditor,
            ),
          ],
        );

      case 'knowledge':
      default:
        final embedLabel = _kbStatus['aiEnabled'] == true
            ? (_kbStatus['embedModel'] == true
                ? context.tr('app_native.ai_cfg.embed_configured')
                : context.tr('app_native.ai_cfg.embed_unconfigured'))
            : context.tr('app_native.ui.ai.s065');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildMasterOffBanner(tokens),
            StudioGroupedSection(
              title: context.tr('app_native.ui.ai.s061'),
              footer: context.tr('knowledge.desc'),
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
                  value: embedLabel,
                ),
                StudioGroupedRow(
                  leading: Icon(LucideIcons.slidersHorizontal,
                      size: 18, color: iconInk),
                  title: context.tr('app_native.ui.ai.s035'),
                  value: context.tr('app_native.ui.ai.s066', {
                    'p0': '${_kbSettings['top_k'] ?? 3}',
                    'p1': '${_kbSettings['min_score'] ?? 0.45}',
                  }),
                  showChevron: true,
                  onTap: _openKbSettingsEditor,
                ),
                StudioGroupedRow(
                  leading: Icon(LucideIcons.search, size: 18, color: iconInk),
                  title: context.tr('knowledge.test_title'),
                  subtitle: context.tr('app_native.ui.ai.s068'),
                  showChevron: true,
                  onTap: _openKbSearchTester,
                ),
                StudioGroupedRow(
                  leading:
                      Icon(LucideIcons.upload, size: 18, color: tokens.primary),
                  title: context.tr('knowledge.import'),
                  titleColor: tokens.primary,
                  showChevron: true,
                  onTap: _importKbJson,
                ),
              ],
            ),
            const SizedBox(height: 16),
            StudioGroupedSection(
              title: context.tr('app_native.ui.ai.s069',
                  {'p0': '${_kbEntries.length}'}),
              footer: context.tr('knowledge.entries_desc'),
              children: [
                if (_kbEntries.isEmpty)
                  StudioGroupedRow(
                    title: context.tr('knowledge.empty'),
                  )
                else
                  for (final e in _kbEntries)
                    StudioGroupedRow(
                      title:
                          '${e['title']?.toString().isNotEmpty == true ? e['title'] : context.tr('knowledge.untitled')}${e['direct'] == true ? ' · ${context.tr('knowledge.direct_badge')}' : ''}',
                      subtitle: [
                        if (e['questions'] is List &&
                            (e['questions'] as List).isNotEmpty)
                          context.tr('knowledge.questions_list', {
                            'list': (e['questions'] as List).join(' / '),
                          }),
                        '${e['content'] ?? ''}',
                      ].join('\n'),
                      trailing: V2Switch(
                        value: e['enabled'] != false,
                        onChanged: (v) async {
                          final payload = aiBuildKbEntryPayload(
                            existing: e,
                            title: '${e['title'] ?? ''}',
                            content: '${e['content'] ?? ''}',
                            tags: e['tags'] is List
                                ? (e['tags'] as List)
                                    .map((x) => '$x')
                                    .toList()
                                : const [],
                            questions: e['questions'] is List
                                ? (e['questions'] as List)
                                    .map((x) => '$x')
                                    .toList()
                                : const [],
                            direct: e['direct'] == true,
                            enabled: v,
                          );
                          final api = this.context.read<AppState>().api;
                          try {
                            await api.postJson(
                              '/api/knowledge/entries',
                              body: payload,
                            );
                            await _load();
                          } catch (err) {
                            if (mounted) showExtToast(this.context, '$err');
                          }
                        },
                      ),
                      showChevron: true,
                      onTap: () => _openKbEntryEditor(existing: e),
                    ),
                StudioGroupedRow(
                  leading:
                      Icon(LucideIcons.plus, size: 18, color: tokens.primary),
                  title: context.tr('knowledge.add'),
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
    final models = _models;
    final npcs = _npcList;

    final categories = [
      StudioSettingsCategory(
        id: 'models',
        group: context.tr('app_native.ui.ai.s072'),
        icon: LucideIcons.cpu,
        title: context.tr('app_native.ai_cfg.cat_models_routing'),
        value: context.tr('app_native.ui.ai.s074', {'p0': '${models.length}'}),
      ),
      StudioSettingsCategory(
        id: 'chat',
        group: context.tr('app_native.ui.ai.s078'),
        icon: LucideIcons.messageSquare,
        title: context.tr('app_native.ai_cfg.cat_chat'),
        value: _chat['enabled'] == true
            ? context.tr('common.enabled')
            : context.tr('app_native.ui.ai.s084'),
      ),
      StudioSettingsCategory(
        id: 'npc',
        group: context.tr('app_native.ui.ai.s078'),
        icon: LucideIcons.venetianMask,
        title: context.tr('app_native.ai_cfg.cat_npc'),
        value: context.tr('app_native.ui.ai.s074', {'p0': '${npcs.length}'}),
      ),
      StudioSettingsCategory(
        id: 'tools',
        group: context.tr('app_native.ui.ai.s078'),
        icon: LucideIcons.wrench,
        title: context.tr('app_native.ai_cfg.cat_tools'),
        value: _tools['enabled'] == true
            ? context.tr('common.enabled')
            : context.tr('app_native.ui.ai.s084'),
      ),
      StudioSettingsCategory(
        id: 'memory',
        group: context.tr('app_native.ui.ai.s080'),
        icon: LucideIcons.brain,
        title: context.tr('app_native.ai_cfg.cat_memory'),
        value: context.tr('app_native.ui.ai.s082', {'p0': '${_memories.length}'}),
      ),
      StudioSettingsCategory(
        id: 'knowledge',
        group: context.tr('app_native.ui.ai.s080'),
        icon: LucideIcons.bookOpen,
        title: context.tr('app_native.ai_cfg.cat_knowledge'),
        value: context.tr('app_native.ui.ai.s082', {'p0': '${_kbEntries.length}'}),
      ),
      StudioSettingsCategory(
        id: 'polish_translate',
        group: context.tr('app_native.ui.ai.s078'),
        icon: LucideIcons.languages,
        title: context.tr('app_native.ai_cfg.cat_polish_translate'),
        value: (_polish['enabled'] == true || _translate['enabled'] == true)
            ? context.tr('common.enabled')
            : context.tr('app_native.ui.ai.s084'),
      ),
    ];

    return ListenableBuilder(
      listenable: _rev,
      builder: (context, _) {
        return StudioSettingsPageShell(
          pageTitle: l10n.t('nav.ai'),
          categories: categories,
          activeCategoryId: _activeCat,
          onSelectCategory: (id) {
            setState(() => _activeCat = id);
            if (id == 'memory') _reloadMemories();
          },
          drillController: _drill,
          mobileIndexTopBuilder: (_) => _buildEngineMasterCard(tokens),
          hideDesktopSidebar: widget.hideInnerSidebar,
          startInMobileDetail: widget.startInMobileDetail,
          headerTrailing: V2Badge(
            label: _aiCfg['enabled'] == true
                ? context.tr('common.enabled')
                : context.tr('app_native.ui.ai.s084'),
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
