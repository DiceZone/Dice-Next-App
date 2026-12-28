import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/studio_drilldown.dart';
import '../../widgets/v2_ui.dart';
import 'ai_sections.dart' show confirmDiscardAiChanges;
import 'deck_editor.dart';
import 'module_details.dart';
import 'rule_pack_form.dart';
import 'rule_share_pages.dart';

List<Map<String, dynamic>> extractExtMaps(
  dynamic raw, [
  List<String> keys = const [],
]) {
  if (raw is List) {
    return raw.whereType<Map<String, dynamic>>().toList();
  }
  if (raw is Map<String, dynamic>) {
    for (final k in [
      ...keys,
      'items',
      'list',
      'data',
      'entries',
      'packs',
      'bundles',
      'rules',
      'plugins',
      'mods',
      'files',
      'commands',
      'personas',
      'counters',
    ]) {
      final v = raw[k];
      if (v is List) return v.whereType<Map<String, dynamic>>().toList();
    }
  }
  return const [];
}

void showExtToast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
  );
}

// ============================================================================
// 1. Modules / Plugins Page (/modules) — Multi-Level Drill-Down Architecture
// ============================================================================

class ModulesPage extends StatefulWidget {
  const ModulesPage({super.key});

  @override
  State<ModulesPage> createState() => _ModulesPageState();
}

class _ModulesPageState extends State<ModulesPage> {
  final StudioDrillController _drill = StudioDrillController();
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  String _tab = 'js'; // js | lua
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _jsPlugins = const [];
  List<Map<String, dynamic>> _luaMods = const [];
  bool _loading = true;
  bool _busy = false;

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
    try {
      final res = await Future.wait<dynamic>([
        api.getJson('/api/plugins/js').catchError((_) => const []),
        api.getJson('/api/mod/lua').catchError((_) => const []),
      ]);
      if (!mounted) return;
      final jsList = extractExtMaps(res[0])
          .where((p) => (p['ownerBundle']?.toString() ?? '').isEmpty)
          .toList();
      final luaList = extractExtMaps(res[1])
          .where((p) => (p['ownerBundle']?.toString() ?? '').isEmpty)
          .toList();
      setState(() {
        _jsPlugins = jsList;
        _luaMods = luaList;
        _loading = false;
      });
      _rev.value++;
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reloadAll({required bool isJs}) async {
    final api = context.read<AppState>().api;
    setState(() => _busy = true);
    try {
      await api.postJson(
        isJs ? '/api/plugins/js/reload' : '/api/mod/lua/reload',
      );
      await _load();
      if (mounted) {
        showExtToast(
          context,
          context.tr('app_native.ui.modules_rules_decks.s001', {'p0': isJs ? context.tr('modules.tab_js') : context.tr('modules.tab_lua')}),
        );
      }
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s002', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _uploadModule({required bool isJs}) async {
    final picked = await pickLocalFile(
      context,
      title: isJs ? context.tr('app_native.ui.modules_rules_decks.s003') : context.tr('app_native.ui.modules_rules_decks.s004'),
      extensions: isJs ? const ['js'] : const ['lua', 'zip', 'json'],
    );
    if (picked == null || !mounted) return;
    final api = context.read<AppState>().api;
    setState(() => _busy = true);
    try {
      if (isJs) {
        final content = utf8.decode(picked.bytes, allowMalformed: true);
        await api.postJson('/api/plugins/js/upload', body: {
          'filename': picked.name,
          'content': content,
        });
      } else {
        final b64 = base64Encode(picked.bytes);
        final check = await api.postJson('/api/mod/lua/upload', body: {
          'filename': picked.name,
          'content': b64,
          'dry_run': true,
        });
        if (!mounted) return;
        final notices = <String>[];
        if (check is Map) {
          for (final key in const ['permissions', 'risks', 'warnings']) {
            final raw = check[key];
            if (raw is List) {
              notices.addAll(raw.map((e) => e.toString()).where((s) => s.isNotEmpty));
            }
          }
        }
        if (notices.isNotEmpty) {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => StudioAlertDialog(
              title: Text(context.tr('app_native.ui.modules_rules_decks.s005')),
              content: SingleChildScrollView(
                child: Text(
                  context.tr('app_native.ui.modules_rules_decks.s006', {'p0': picked.name, 'p1': notices.map((w) => '• $w').join('\n')}),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: Text(context.tr('common.cancel')),
                ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: Text(context.tr('app_native.ui.modules_rules_decks.s008')),
                ),
              ],
            ),
          );
          if (ok != true || !mounted) return;
        }
        await api.postJson('/api/mod/lua/upload', body: {
          'filename': picked.name,
          'content': b64,
          'dry_run': false,
        });
      }
      await _load();
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s009', {'p0': picked.name}));
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s010', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePlugin(
    Map<String, dynamic> item,
    bool enabled, {
    required bool isJs,
  }) async {
    final name = item['name']?.toString() ?? item['id']?.toString() ?? '';
    final file =
        item['filename']?.toString() ?? item['file']?.toString() ?? name;
    try {
      await context.read<AppState>().api.postJson(
        isJs ? '/api/plugins/js/toggle' : '/api/mod/lua/toggle',
        body: {'name': name, 'file': file, 'filename': file, 'enabled': enabled},
      );
      await _load();
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s011', {'p0': '$e'}));
    }
  }

  Future<void> _checkJsUpdate(Map<String, dynamic> item) async {
    final file = item['filename']?.toString() ?? item['file']?.toString() ?? '';
    if (file.isEmpty) return;
    final api = context.read<AppState>().api;
    try {
      final res = await api.postJson(
        '/api/plugins/js/check-update',
        body: {'file': file, 'filename': file},
      );
      if (!mounted) return;
      if (res is Map && res['ok'] == false) {
        final err = '${res['error'] ?? res['message'] ?? ''}'.trim();
        showExtToast(
          context,
          context.tr('app_native.ui.modules_rules_decks.s018', {'p0': err.isEmpty ? 'unknown' : err}),
        );
        return;
      }
      final hasUpdate = res is Map && res['hasUpdate'] == true;
      if (!hasUpdate) {
        showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s012', {'p0': '${item['name'] ?? file}'}));
        return;
      }
      final latestVer = '${res['latest'] ?? res['latestVersion'] ?? context.tr('app_native.ui.modules_rules_decks.f03')}';
      final currentVer = '${res['current'] ?? item['version'] ?? ''}'.trim();
      final detailNote = '${res['changelog'] ?? (currentVer.isNotEmpty ? '$currentVer → $latestVer' : '')}';
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StudioAlertDialog(
          title: Text(context.tr('app_native.ui.modules_rules_decks.s013', {'p0': '${item['name'] ?? file}'})),
          content: Text(
            context.tr('app_native.ui.modules_rules_decks.s014', {'p0': latestVer, 'p1': detailNote}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.tr('app_native.ui.modules_rules_decks.s015')),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.tr('app_native.ui.modules_rules_decks.s016')),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      await api.postJson(
        '/api/plugins/js/update',
        body: {'file': file, 'filename': file},
      );
      await _load();
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s017'));
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s018', {'p0': '$e'}));
    }
  }

  Future<bool> _deletePlugin(
    Map<String, dynamic> item, {
    required bool isJs,
  }) async {
    final l10n = AppLocalizations.of(context);
    final name = item['name']?.toString() ?? item['id']?.toString() ?? '';
    final file =
        item['filename']?.toString() ?? item['file']?.toString() ?? name;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StudioAlertDialog(
        title: Text(l10n.t('common.delete')),
        content: Text(context.tr('app_native.ui.modules_rules_decks.s019', {'p0': name})),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.t('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.t('common.delete')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return false;
    try {
      await context.read<AppState>().api.postJson(
        isJs ? '/api/plugins/js/delete' : '/api/mod/lua/delete',
        body: {'name': name, 'file': file, 'filename': file},
      );
      await _load();
      return true;
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s020', {'p0': '$e'}));
      return false;
    }
  }

  void _openModuleDetail(Map<String, dynamic> initialItem, {required bool isJs}) {
    final itemKey =
        '${initialItem['filename'] ?? initialItem['file'] ?? initialItem['name'] ?? ''}';
    final title =
        moduleTitle(initialItem);

    _drill.replaceRoot(
      context,
      tag: 'mod:${isJs ? 'js' : 'lua'}:$itemKey',
      title: title,
      builder: (ctx) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final iconInk = tokens.foreground.withValues(alpha: 0.82);
          final source = isJs ? _jsPlugins : _luaMods;
          final item = source.firstWhere(
            (x) => '${x['filename'] ?? x['file'] ?? x['name'] ?? ''}' == itemKey,
            orElse: () => initialItem,
          );
          final file =
              item['filename']?.toString() ?? item['file']?.toString() ?? '';
          final desc = '${item['desc'] ?? item['description'] ?? item['brief'] ?? ''}'.trim();
          final version = '${item['version'] ?? ''}'.trim();
          final author = '${item['author'] ?? ''}'.trim();
          final enabled = item['enabled'] != false;
          final builtin = item['builtin'] == true;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: context.tr('app_native.ui.modules_rules_decks.s022'),
                footer: desc.isEmpty ? null : desc,
                children: [
                  StudioGroupedRow(
                    leading: Icon(
                      isJs ? LucideIcons.fileCode2 : LucideIcons.sparkles,
                      size: 19,
                      color: tokens.primary,
                    ),
                    title: moduleTitle(item),
                    subtitle: file.isNotEmpty ? file : null,
                    badge: moduleBadge(c, item) ??
                        V2Badge(
                          label: isJs ? context.tr('modules.tab_js') : context.tr('modules.tab_lua'),
                          variant: V2BadgeVariant.neutral,
                        ),
                  ),
                  if (version.isNotEmpty)
                    StudioGroupedRow(
                      title: context.tr('ruleed.version'),
                      value: 'v$version',
                      valueMono: true,
                    ),
                  if (author.isNotEmpty)
                    StudioGroupedRow(
                      title: context.tr('ruleed.author'),
                      value: author,
                    ),
                  if (!moduleSuperseded(item)) StudioGroupedRow(
                    title: context.tr('common.enabled_state'),
                    subtitle: enabled ? context.tr('app_native.ui.modules_rules_decks.s023') : context.tr('common.inactive'),
                    trailing: V2Switch(
                      value: enabled,
                      onChanged: (v) => _togglePlugin(item, v, isJs: isJs),
                    ),
                  ),
                ],
              ),
              ModuleInfoSections(item: item, isJs: isJs),
              if (isJs && file.isNotEmpty) ...[
                const SizedBox(height: 16),
                StudioGroupedSection(
                  title: context.tr('modules.config'),
                  children: [
                    if (!moduleSuperseded(item) &&
                        item['configs'] is List &&
                        (item['configs'] as List).isNotEmpty) StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.slidersHorizontal,
                        size: 18,
                        color: iconInk,
                      ),
                      title: context.tr('modules.config'),
                      subtitle: context.tr('modules.config_desc'),
                      showChevron: true,
                      onTap: () => _openJsConfigSubPage(item, file),
                    ),
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.database,
                        size: 18,
                        color: iconInk,
                      ),
                      title: context.tr('modules.storage_title'),
                      showChevron: true,
                      onTap: () => _openJsStorageSubPage(item, file),
                    ),
                    if ('${item['updateUrl'] ?? ''}'.trim().isNotEmpty)
                      StudioGroupedRow(
                        leading: Icon(
                          LucideIcons.arrowUpCircle,
                          size: 18,
                          color: iconInk,
                        ),
                        title: context.tr('modules.check_update'),
                        showChevron: true,
                        onTap: () => _checkJsUpdate(item),
                      ),
                  ],
                ),
              ],
              if (!builtin) ...[
                const SizedBox(height: 16),
                StudioGroupedSection(
                  children: [
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.trash2,
                        size: 18,
                        color: tokens.destructive,
                      ),
                      title: isJs ? context.tr('app_native.ui.modules_rules_decks.s030') : context.tr('app_native.ui.modules_rules_decks.s031'),
                      destructive: true,
                      onTap: () async {
                        final deleted = await _deletePlugin(item, isJs: isJs);
                        if (deleted && mounted) _drill.pop();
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

  void _openJsConfigSubPage(Map<String, dynamic> item, String file) {
    _drill.push(
      title: context.tr('modules.config_title', {'name': moduleTitle(item)}),
      builder: (_) => PluginConfigPage(
        configs: [
          for (final c in item['configs'] as List)
            if (c is Map) Map<String, dynamic>.from(c),
        ],
        onSave: (items) async {
          await context.read<AppState>().api.postJson(
            '/api/plugins/js/config',
            body: {'items': items},
          );
          await _load();
        },
      ),
    );
  }

  void _openJsStorageSubPage(Map<String, dynamic> item, String file) {
    _drill.push(
      title: context.tr('modules.storage_title'),
      builder: (_) => PluginStoragePage(name: moduleTitle(item), file: file),
    );
  }

  Widget _buildSection(BuildContext context, String categoryId) {
    final l10n = AppLocalizations.of(context);
    final iconInk = AppTokens.of(context).foreground.withValues(alpha: 0.82);
    final isJs = categoryId == 'js';
    final q = _searchCtrl.text.trim().toLowerCase();
    final source = isJs ? _jsPlugins : _luaMods;
    final filtered = q.isEmpty
        ? source
        : source.where((p) {
            return '${p['name'] ?? ''} ${p['title'] ?? ''} ${p['author'] ?? ''} ${p['brief'] ?? ''} ${p['desc'] ?? ''} ${p['description'] ?? ''}'
                .toLowerCase()
                .contains(q);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioFilterToolbar(
          search: StudioSearchField(
            controller: _searchCtrl,
            hintText: l10n.t('common.search'),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(height: 16),
        if (_loading)
          const StudioDelayedSpinner()
        else if (filtered.isEmpty)
          V2EmptyState(
            icon: LucideIcons.puzzle,
            title: l10n.t('common.empty'),
            description: isJs ? 'data/plugins/js' : 'data/mod/lua',
          )
        else
          StudioGroupedSection(
            children: filtered.map((item) {
              final version = '${item['version'] ?? ''}'.trim();
              final author = '${item['author'] ?? ''}'.trim();
              final subtitle = [
                if (version.isNotEmpty) 'v$version',
                if (author.isNotEmpty) author,
              ].join(' · ');
              final itemKey =
                  '${item['filename'] ?? item['file'] ?? item['name'] ?? ''}';
              final selected =
                  _drill.topTag == 'mod:${isJs ? 'js' : 'lua'}:$itemKey';
              return StudioGroupedRow(
                leading: Icon(
                  isJs ? LucideIcons.fileCode2 : LucideIcons.sparkles,
                  size: 19,
                  color: selected ? AppTokens.of(context).primary : iconInk,
                ),
                title: moduleTitle(item),
                titleColor: selected ? AppTokens.of(context).primary : null,
                subtitle: subtitle.isEmpty ? null : subtitle,
                subtitleMaxLines: 1,
                badge: moduleBadge(context, item),
                trailing: moduleSuperseded(item)
                    ? null
                    : V2Switch(
                        value: item['enabled'] != false,
                        onChanged: (v) => _togglePlugin(item, v, isJs: isJs),
                      ),
                showChevron: true,
                onTap: () => _openModuleDetail(item, isJs: isJs),
              );
            }).toList(),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    List<StudioSettingsAction> actionsFor({required bool isJs}) => [
      StudioSettingsAction(
        icon: LucideIcons.upload,
        label: context.tr(
          isJs
              ? 'app_native.ui.modules_rules_decks.s036'
              : 'app_native.ui.modules_rules_decks.s037',
        ),
        onPressed: _busy ? null : () => _uploadModule(isJs: isJs),
      ),
      StudioSettingsAction(
        variant: V2ButtonVariant.outline,
        icon: LucideIcons.refreshCw,
        iconOnly: true,
        label: context.tr('common.reload'),
        onPressed: _busy ? null : () => _reloadAll(isJs: isJs),
      ),
    ];

    return StudioSettingsPageShell(
      contentWidth: 960,
      pageTitle: context.tr('nav.modules'),
      categories: [
        StudioSettingsCategory(
          id: 'js',
          icon: LucideIcons.fileCode2,
          title: context.tr('modules.tab_js'),
          value: '${_jsPlugins.length}',
          actions: actionsFor(isJs: true),
        ),
        StudioSettingsCategory(
          id: 'lua',
          icon: LucideIcons.sparkles,
          title: context.tr('modules.tab_lua'),
          value: '${_luaMods.length}',
          actions: actionsFor(isJs: false),
        ),
      ],
      activeCategoryId: _tab,
      onSelectCategory: (id) => setState(() => _tab = id),
      drillController: _drill,
      sectionBuilder: _buildSection,
      onRefresh: _load,
    );
  }
}

// ============================================================================
// 2. Rules & Rule Bundles Page (/rules) — Multi-Level Drill-Down Architecture
// ============================================================================

class RulesPage extends StatefulWidget {
  const RulesPage({super.key});

  @override
  State<RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends State<RulesPage> {
  final StudioDrillController _drill = StudioDrillController();
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  final TextEditingController _searchCtrl = TextEditingController();
  String _tab = 'packs'; // packs | bundles
  List<Map<String, dynamic>> _packs = const [];
  List<Map<String, dynamic>> _bundles = const [];

  /// Rules inside bundles, edited from the bundle they belong to.
  List<Map<String, dynamic>> _bundled = const [];

  /// Rules that `.set` can select, as key and name, and the default one.
  List<(String, String)> _choices = const [];
  String _default = '';

  /// Rule systems that JS plugins and Lua modules provide, with their kind.
  List<(bool, Map<String, dynamic>)> _compat = const [];
  bool _loading = true;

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
    try {
      final res = await Future.wait<dynamic>([
        api.getJson('/api/rules').catchError((_) => const {}),
        api.getJson('/api/rulepacks').catchError((_) => const []),
        api.getJson('/api/plugins/js').catchError((_) => const []),
        api.getJson('/api/mod/lua').catchError((_) => const []),
      ]);
      if (!mounted) return;
      // A bundle manages what is inside it.
      bool standalone(Map<String, dynamic> x) =>
          '${x['ownerBundle'] ?? ''}'.isEmpty;
      setState(() {
        final packs = extractExtMaps(res[0], ['packs']);
        _packs = packs.where(standalone).toList();
        _bundled = packs.where((x) => !standalone(x)).toList();
        final rules = res[0] is Map ? res[0] as Map : const {};
        _choices = [
          if (rules['choices'] is List)
            for (final x in (rules['choices'] as List).whereType<Map>()) ('${x['key']}', '${x['name']}'),
        ];
        _default = '${rules['default'] ?? ''}';
        _compat = [
          for (final (isJs, raw) in [(true, res[2]), (false, res[3])])
            for (final p in extractExtMaps(raw))
              if (p['ruleCompat'] == true && standalone(p)) (isJs, p),
        ];
        _bundles = extractExtMaps(res[1], ['bundles', 'rulepacks']);
        _loading = false;
      });
      _rev.value++;
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _togglePack(Map<String, dynamic> pack, bool enabled) async {
    try {
      await context.read<AppState>().api.postJson('/api/rules/toggle', body: {
        'file': pack['file'] ?? pack['name'],
        'name': pack['name'],
        'enabled': enabled,
      });
      await _load();
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s011', {'p0': '$e'}));
    }
  }

  Future<void> _toggleCompat(
    bool isJs,
    Map<String, dynamic> rule,
    bool enabled,
  ) async {
    try {
      await context.read<AppState>().api.postJson(
        isJs ? '/api/plugins/js/toggle' : '/api/mod/lua/toggle',
        body: {
          'name': rule['name'],
          'file': rule['file'] ?? rule['name'],
          'filename': rule['file'] ?? rule['name'],
          'enabled': enabled,
        },
      );
      await _load();
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s011', {'p0': '$e'}));
    }
  }

  Future<void> _exportPack(String file) async {
    try {
      final raw = await context
          .read<AppState>()
          .api
          .getJson('/api/rules/file?file=${Uri.encodeQueryComponent(file)}');
      if (!mounted) return;
      await saveDownloadedBytes(
        context,
        filename: file,
        bytes: utf8.encode(raw is Map ? '${raw['content'] ?? ''}' : ''),
      );
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s074', {'p0': '$e'}));
    }
  }

  /// Cores without `/api/rules/inspect` take a file as it is.
  Future<void> _import() async {
    if (context.read<AppState>().coreSupports(kRulePackApiLevel)) {
      await _drill.replaceRoot(
        context,
        tag: 'pack:import',
        title: context.tr('rules.import'),
        builder: (_) => RuleImportPage(
          onImported: () {
            _drill.pop();
            _load();
          },
        ),
      );
      return;
    }
    final picked = await pickLocalFile(
      context,
      title: context.tr('rules.import'),
      extensions: const ['json', 'zip'],
    );
    if (picked == null || !mounted) return;
    final zip = picked.name.toLowerCase().endsWith('.zip');
    try {
      await context.read<AppState>().api.postJson(
        zip ? '/api/rulepacks/upload' : '/api/rules/upload',
        body: {
          'filename': picked.name,
          'content': zip
              ? base64Encode(picked.bytes)
              : utf8.decode(picked.bytes, allowMalformed: true),
        },
        timeout: const Duration(seconds: 60),
      );
      await _load();
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s041', {'p0': picked.name}));
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s042', {'p0': '$e'}));
    }
  }

  Future<void> _exportBundle(String folder) async {
    try {
      final raw = await context.read<AppState>().api.getJson(
        '/api/rulepacks/export?folder=${Uri.encodeQueryComponent(folder)}',
      );
      if (!mounted || raw is! Map) return;
      await saveDownloadedBytes(
        context,
        filename: '${raw['filename']}',
        bytes: base64Decode('${raw['data']}'),
      );
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s074', {'p0': '$e'}));
    }
  }

  Future<void> _setDefault(String key) async {
    final previous = _default;
    setState(() => _default = key);
    try {
      await context.read<AppState>().api.putJson('/api/rules/default', body: {'key': key});
    } catch (e) {
      if (!mounted) return;
      setState(() => _default = previous);
      showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s090', {'p0': '$e'}));
    }
  }

  void _openShare(String file, {String folder = ''}) => _drill.push(
        title: context.tr('rules.share'),
        builder: (_) => RuleSharePage(file: file, folder: folder),
      );

  static String _packTitle(Map<String, dynamic> pack) {
    for (final key in const ['fullName', 'name', 'file']) {
      final text = '${pack[key] ?? ''}'.trim();
      if (text.isNotEmpty) return text;
    }
    return '—';
  }

  void _openPackDetail(Map<String, dynamic> initialPack) {
    final fileKey = '${initialPack['file'] ?? initialPack['name'] ?? ''}';
    final title = _packTitle(initialPack);

    _drill.replaceRoot(
      context,
      tag: 'pack:$fileKey',
      title: title,
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final iconInk = tokens.foreground.withValues(alpha: 0.82);
          final p = _packs.firstWhere(
            (x) => '${x['file'] ?? x['name'] ?? ''}' == fileKey,
            orElse: () => initialPack,
          );
          final file = p['file']?.toString() ?? '';
          final builtin = p['builtin'] == true;
          final enabled = p['enabled'] != false;
          final supported = context.read<AppState>().coreSupports(kRulePackApiLevel);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: context.tr('app_native.ui.modules_rules_decks.s047'),
                footer: '${p['description'] ?? ''}'.trim().isEmpty ? null : '${p['description']}',
                children: [
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.scroll,
                      size: 18,
                      color: tokens.primary,
                    ),
                    title: _packTitle(p),
                    subtitle: file.isNotEmpty ? file : null,
                    badge: builtin
                        ? V2Badge(
                            label: context.tr('common.builtin'),
                            variant: V2BadgeVariant.info,
                          )
                        : null,
                  ),
                  if ('${p['version'] ?? ''}'.isNotEmpty)
                    StudioGroupedRow(
                      title: context.tr('ruleed.version'),
                      value: '${p['version']}',
                      valueMono: true,
                    ),
                  if ('${p['author'] ?? ''}'.isNotEmpty)
                    StudioGroupedRow(
                      title: context.tr('ruleed.author'),
                      value: '${p['author']}',
                    ),
                  if (p['setKeys'] is List && (p['setKeys'] as List).isNotEmpty)
                    StudioGroupedRow(
                      title: '.set',
                      value: (p['setKeys'] as List).join(', '),
                      valueMono: true,
                    ),
                  if (p['diceSides'] is num && p['diceSides'] != 0)
                    StudioGroupedRow(
                      title: context.tr('ruleed.dice_sides'),
                      value: 'd${p['diceSides']}',
                      valueMono: true,
                    ),
                  for (final (key, label) in const [
                    ('attributeCount', 'ruleed.tab_attributes'),
                    ('manualCount', 'ruleed.entries'),
                    ('helpCount', 'ruleed.help'),
                  ])
                    if (p[key] is num && p[key] != 0)
                      StudioGroupedRow(
                        title: context.tr(label),
                        value: '${p[key]}',
                        valueMono: true,
                      ),
                  for (final (label, commands) in [
                    ('ruleed.custom', [
                      if (p['customCmds'] is List)
                        for (final x in p['customCmds'] as List) '.$x',
                    ]),
                    ('ruleed.cmd_alias', [
                      if (p['cmdAlias'] is List)
                        for (final x in p['cmdAlias'] as List)
                          if (x is Map) '.${x['from']} → .${x['to']}',
                    ]),
                    ('ruleed.disable', [
                      if (p['disableCmds'] is List)
                        for (final x in p['disableCmds'] as List) '.$x',
                    ]),
                  ])
                    if (commands.isNotEmpty)
                      StudioGroupedRow(
                        title: context.tr(label),
                        subtitle: commands.join('  '),
                      ),
                  StudioGroupedRow(
                    title: context.tr('common.enabled_state'),
                    trailing: V2Switch(
                      value: enabled,
                      onChanged: (v) => _togglePack(p, v),
                    ),
                  ),
                ],
              ),
              if (file.isNotEmpty) ...[
                const SizedBox(height: 16),
                StudioGroupedSection(
                  title: context.tr('app_native.ui.modules_rules_decks.s052'),
                  children: [
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.fileCode2,
                        size: 18,
                        color: iconInk,
                      ),
                      title: context.tr('common.edit'),
                      subtitle: context.tr('ruleed.test_title'),
                      showChevron: true,
                      onTap: () => _openRuleEditor(file),
                    ),
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.share2,
                        size: 18,
                        color: iconInk,
                      ),
                      title: context.tr('rules.share'),
                      subtitle: supported ? null : context.tr('app_native.compat.feature_needs_newer_core'),
                      showChevron: supported,
                      onTap: supported ? () => _openShare(file) : null,
                    ),
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.download,
                        size: 18,
                        color: iconInk,
                      ),
                      title: context.tr('common.export'),
                      onTap: () => _exportPack(file),
                    ),
                  ],
                ),
              ],
              if (!builtin && file.isNotEmpty) ...[
                const SizedBox(height: 16),
                StudioGroupedSection(
                  children: [
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.trash2,
                        size: 18,
                        color: tokens.destructive,
                      ),
                      title: context.tr('app_native.ui.modules_rules_decks.s057'),
                      destructive: true,
                      onTap: () async {
                        final ok = await showDestructiveConfirm(
                          c,
                          title: context.tr('app_native.ui.modules_rules_decks.s057'),
                          message: '${p['name'] ?? file}',
                          confirmLabel: context.tr('common.delete'),
                        );
                        if (!ok || !mounted) return;
                        await context
                            .read<AppState>()
                            .api
                            .postJson('/api/rules/delete', body: {'file': file});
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

  void _openRuleEditor(String? file, {String folder = ''}) {
    final title = file == null
        ? context.tr('ruleed.new')
        : context.tr('ruleed.edit', {'file': file});
    final dirty = ValueNotifier<bool Function()>(() => false);
    Widget page(BuildContext _) => RulePackEditorPage(
          file: file,
          folder: folder,
          choices: _choices,
          dirty: dirty,
          onSaved: () async {
            if (file == null) _drill.pop();
            await _load();
          },
        );
    Future<bool> confirmPop(BuildContext ctx) =>
        confirmDiscardAiChanges(ctx, ValueNotifier(dirty.value()));
    if (file == null) {
      _drill.replaceRoot(
        context,
        tag: 'pack:new',
        title: title,
        confirmPop: confirmPop,
        builder: page,
      );
    } else {
      _drill.push(title: title, confirmPop: confirmPop, builder: page);
    }
  }

  void _openBundleDetail(Map<String, dynamic> initialBundle) {
    final folder = '${initialBundle['folder'] ?? initialBundle['id'] ?? ''}';
    _drill.replaceRoot(
      context,
      tag: 'bundle:$folder',
      title: '${initialBundle['name'] ?? folder}',
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final b = _bundles.firstWhere(
            (x) => '${x['folder'] ?? x['id'] ?? ''}' == folder,
            orElse: () => initialBundle,
          );
          final bFolder = '${b['folder'] ?? b['id'] ?? folder}';
          final iconInk = tokens.foreground.withValues(alpha: 0.82);
          final supported = context.read<AppState>().coreSupports(kRulePackApiLevel);
          final desc = '${b['description'] ?? ''}'.trim();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: context.tr('rules.bundle_contents'),
                footer: desc.isEmpty ? null : desc,
                children: [
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.package,
                      size: 18,
                      color: tokens.primary,
                    ),
                    title: '${b['name'] ?? bFolder}',
                    subtitle: bFolder.isNotEmpty ? bFolder : null,
                  ),
                  if ('${b['version'] ?? ''}'.isNotEmpty)
                    StudioGroupedRow(
                      title: context.tr('ruleed.version'),
                      value: '${b['version']}',
                      valueMono: true,
                    ),
                  if ('${b['author'] ?? ''}'.isNotEmpty)
                    StudioGroupedRow(
                      title: context.tr('ruleed.author'),
                      value: '${b['author']}',
                    ),
                  StudioGroupedRow(
                    title: context.tr('app_native.ui.modules_rules_decks.s061'),
                    trailing: V2Switch(
                      value: b['enabled'] != false,
                      onChanged: (v) async {
                        await context.read<AppState>().api.postJson(
                          '/api/rulepacks/toggle',
                          body: {'folder': bFolder, 'enabled': v},
                        );
                        await _load();
                      },
                    ),
                  ),
                ],
              ),
              if (_bundled.any((p) => p['ownerBundleFolder'] == bFolder)) ...[
                const SizedBox(height: 16),
                StudioGroupedSection(
                  title: context.tr('rules.bundle_rules'),
                  children: [
                    for (final p in _bundled.where((p) => p['ownerBundleFolder'] == bFolder)) ...[
                      StudioGroupedRow(
                        leading: Icon(LucideIcons.fileCode2, size: 18, color: iconInk),
                        title: _packTitle(p),
                        subtitle: context.tr('common.edit'),
                        showChevron: true,
                        onTap: supported ? () => _openRuleEditor('${p['file']}', folder: bFolder) : null,
                      ),
                      StudioGroupedRow(
                        leading: Icon(LucideIcons.share2, size: 18, color: iconInk),
                        title: context.tr('rules.share_title', {'name': _packTitle(p)}),
                        showChevron: true,
                        onTap: supported ? () => _openShare('${p['file']}', folder: bFolder) : null,
                      ),
                    ],
                  ],
                ),
              ],
              for (final (label, names) in [
                if (!_bundled.any((p) => p['ownerBundleFolder'] == bFolder))
                  (context.tr('rules.bundle_rules'), b['ruleNames']),
                (context.tr('rules.bundle_helpdocs'), b['helpdocFiles']),
                (context.tr('ruleed.decks'), b['deckFiles']),
                (context.tr('rules.bundle_cards'), b['cardFiles']),
                ('Lua', b['luaNames']),
                ('JavaScript', b['jsNames']),
              ])
                if (names is List && names.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  StudioGroupedSection(
                    title: '$label (${names.length})',
                    children: [
                      for (final name in names) StudioGroupedRow(title: '$name'),
                    ],
                  ),
                ],
              const SizedBox(height: 16),
              StudioGroupedSection(
                children: [
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.download, size: 18, color: iconInk),
                    title: context.tr('common.export'),
                    subtitle: supported ? null : context.tr('app_native.compat.feature_needs_newer_core'),
                    onTap: supported ? () => _exportBundle(bFolder) : null,
                  ),
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.trash2,
                      size: 18,
                      color: tokens.destructive,
                    ),
                    title: context.tr('app_native.ui.modules_rules_decks.s062'),
                    destructive: true,
                    onTap: () async {
                      final ok = await showDestructiveConfirm(
                        c,
                        title: context.tr('app_native.ui.modules_rules_decks.s062'),
                        message: '${b['name'] ?? bFolder}',
                        confirmLabel: context.tr('common.delete'),
                      );
                      if (!ok || !mounted) return;
                      await context.read<AppState>().api.postJson(
                        '/api/rulepacks/delete',
                        body: {'folder': bFolder},
                      );
                      await _load();
                      if (mounted) _drill.pop();
                    },
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSection(BuildContext context, String categoryId) {
    final l10n = AppLocalizations.of(context);
    final iconInk = AppTokens.of(context).foreground.withValues(alpha: 0.82);
    final isBundle = categoryId == 'bundles';
    final q = _searchCtrl.text.trim().toLowerCase();
    final filteredPacks = q.isEmpty || isBundle
        ? _packs
        : _packs.where(
            (p) => '${p['fullName'] ?? ''} ${p['name'] ?? ''} ${p['file'] ?? ''}'
                .toLowerCase()
                .contains(q),
          );
    final filteredBundles = q.isEmpty || !isBundle
        ? _bundles
        : _bundles.where(
            (b) =>
                '${b['name'] ?? ''} ${b['author'] ?? ''} ${b['description'] ?? ''}'
                    .toLowerCase()
                    .contains(q),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioFilterToolbar(
          search: StudioSearchField(
            controller: _searchCtrl,
            hintText: context.tr('app_native.ui.modules_rules_decks.s067'),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(height: 16),
        if (!_loading && !isBundle && q.isEmpty) ...[
          _defaultRow(context),
          const SizedBox(height: 16),
        ],
        if (_loading)
          const StudioDelayedSpinner()
        else if (isBundle)
          filteredBundles.isEmpty
              ? V2EmptyState(
                  icon: LucideIcons.package,
                  title: context.tr('rules.empty'),
                )
              : StudioGroupedSection(
                  children: [
                    for (final b in filteredBundles)
                      Builder(
                        builder: (_) {
                          final bFolder = '${b['folder'] ?? b['id'] ?? ''}';
                          return StudioGroupedRow(
                            leading: Icon(
                              LucideIcons.package,
                              size: 17,
                              color: iconInk,
                            ),
                            title:
                                '${b['name'] ?? bFolder}',
                            subtitle:
                                '${b['version'] ?? ''} · ${b['author'] ?? ''} ${b['description'] ?? ''}'
                                    .trim(),
                            trailing: V2Switch(
                              key: ValueKey('rulepack-switch-$bFolder'),
                              value: b['enabled'] != false,
                              onChanged: (v) async {
                                await context.read<AppState>().api.postJson(
                                  '/api/rulepacks/toggle',
                                  body: {'folder': bFolder, 'enabled': v},
                                );
                                await _load();
                              },
                            ),
                            showChevron: true,
                            onTap: () => _openBundleDetail(b),
                          );
                        },
                      ),
                  ],
                )
        else if (filteredPacks.isEmpty)
          V2EmptyState(icon: LucideIcons.scroll, title: l10n.t('common.empty'))
        else
          StudioGroupedSection(
            children: [
              for (final p in filteredPacks)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.scroll, size: 17, color: iconInk),
                  title: _packTitle(p),
                  subtitle: [
                    if (p['setKeys'] is List && (p['setKeys'] as List).isNotEmpty)
                      '.set ${(p['setKeys'] as List).first}'
                    else
                      '${p['file'] ?? ''}',
                    if (p['customCheck'] == true) context.tr('rules.own_check'),
                    if (p['attributeCount'] is num && p['attributeCount'] != 0)
                      context.tr('rules.attribute_count', {'n': '${p['attributeCount']}'}),
                  ].join(' · '),
                  badge: p['builtin'] == true
                      ? V2Badge(
                          label: context.tr('common.builtin'),
                          variant: V2BadgeVariant.info,
                        )
                      : null,
                  trailing: V2Switch(
                    value: p['enabled'] != false,
                    onChanged: (v) => _togglePack(p, v),
                  ),
                  showChevron: true,
                  onTap: () => _openPackDetail(p),
                ),
            ],
          ),
        if (!_loading && !isBundle)
          for (final (isJs, label) in const [
            (true, 'modules.rule_compat'),
            (false, 'rules.lua_compat_badge'),
          ])
            if (_compat.any((r) => r.$1 == isJs)) ...[
              const SizedBox(height: 16),
              StudioGroupedSection(
                title: context.tr(label),
                children: [
                  for (final (_, rule) in _compat.where((r) => r.$1 == isJs))
                    StudioGroupedRow(
                      leading: Icon(
                        isJs ? LucideIcons.fileCode2 : LucideIcons.sparkles,
                        size: 17,
                        color: iconInk,
                      ),
                      title: moduleTitle(rule),
                      subtitle: [
                        if ('${rule['version'] ?? ''}'.isNotEmpty)
                          'v${rule['version']}',
                        if ('${rule['author'] ?? ''}'.isNotEmpty)
                          '${rule['author']}',
                      ].join(' · '),
                      trailing: V2Switch(
                        value: rule['enabled'] != false,
                        onChanged: (v) => _toggleCompat(isJs, rule, v),
                      ),
                    ),
                ],
              ),
            ],
      ],
    );
  }

  Widget _defaultRow(BuildContext context) {
    final supported = context.select<AppState, bool>((app) => app.coreSupports(kRulePackApiLevel));
    return StudioGroupedSection(
      footer: context.tr(supported ? 'rules.default_help' : 'app_native.compat.feature_needs_newer_core'),
      children: [
        StudioGroupedRow(
          title: context.tr('rules.default_title'),
          trailing: SizedBox(
            width: 190,
            child: V2Select<String>(
              key: const ValueKey('rule-default'),
              value: _default,
              enabled: supported,
              options: [
                V2SelectOption(value: '', label: context.tr('rules.default_coc')),
                if (_default.isNotEmpty && !_choices.any((x) => x.$1 == _default))
                  V2SelectOption(value: _default, label: context.tr('rules.default_missing', {'key': _default})),
                for (final (key, name) in _choices) V2SelectOption(value: key, label: '$name（$key）'),
              ],
              onChanged: _setDefault,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 860;
    return StudioSettingsPageShell(
      contentWidth: 960,
      pageTitle: context.tr('nav.rules'),
      headerTrailing: isDesktop
          ? Padding(
              padding: const EdgeInsets.only(left: 8),
              child: V2Button(
                variant: V2ButtonVariant.outline,
                size: V2ButtonSize.icon,
                icon: LucideIcons.refreshCw,
                tooltip: context.tr('common.refresh'),
                onPressed: _load,
              ),
            )
          : null,
      categories: [
        StudioSettingsCategory(
          id: 'packs',
          icon: LucideIcons.scroll,
          title: context.tr('rules.bundle_rules'),
          value: '${_packs.length}',
          actions: [
            StudioSettingsAction(
              icon: LucideIcons.plus,
              label: context.tr('ruleed.new'),
              onPressed: () => _openRuleEditor(null),
            ),
            StudioSettingsAction(
              variant: V2ButtonVariant.outline,
              icon: LucideIcons.upload,
              label: context.tr('rules.import'),
              onPressed: _import,
            ),
          ],
        ),
        StudioSettingsCategory(
          id: 'bundles',
          icon: LucideIcons.package,
          title: context.tr('rules.bundle_badge'),
          value: '${_bundles.length}',
          actions: [
            StudioSettingsAction(
              icon: LucideIcons.upload,
              label: context.tr('rules.import'),
              onPressed: _import,
            ),
          ],
        ),
      ],
      activeCategoryId: _tab,
      onSelectCategory: (id) => setState(() => _tab = id),
      drillController: _drill,
      sectionBuilder: _buildSection,
      onRefresh: _load,
    );
  }
}

// ============================================================================
// 3. Decks Page (/decks) — Multi-Level Drill-Down + Interactive Draw Tester
// ============================================================================

class DecksPage extends StatefulWidget {
  const DecksPage({super.key});

  @override
  State<DecksPage> createState() => _DecksPageState();
}

class _DecksPageState extends State<DecksPage> {
  final StudioDrillController _drill = StudioDrillController();
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  final TextEditingController _searchCtrl = TextEditingController();
  String _scope = 'all'; // all | custom | builtin
  List<Map<String, dynamic>> _decks = const [];
  bool _loading = true;
  bool _busy = false;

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
    try {
      final raw = await context.read<AppState>().api.getJson('/api/decks');
      if (!mounted) return;
      setState(() {
        _decks = extractExtMaps(raw);
        _loading = false;
      });
      _rev.value++;
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reloadDecks() async {
    setState(() => _busy = true);
    try {
      final result =
          await context.read<AppState>().api.postJson('/api/decks/reload');
      await _load();
      if (mounted) {
        showExtToast(
          context,
          result is Map && result['total_decks'] is num
              ? context.tr('decks.reloaded', {'n': '${result['total_decks']}'})
              : context.tr('app_native.ui.modules_rules_decks.s071'),
        );
      }
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s002', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importDeckFile() async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('decks.upload'),
      extensions: const ['json', 'jsonc', 'yaml', 'yml', 'toml', 'deck', 'zip'],
    );
    if (picked == null || !mounted) return;
    // The core converts the other text formats and saves them as .json.
    final text = RegExp(r'\.(jsonc?|ya?ml|toml)$', caseSensitive: false);
    final isText = text.hasMatch(picked.name);
    if (isText &&
        !picked.name.toLowerCase().endsWith('.json') &&
        !context.read<AppState>().coreSupports(9)) {
      showExtToast(context, context.tr('app_native.compat.feature_needs_newer_core'));
      return;
    }
    if (isText &&
        !await _confirmDeckOverwrite(context, _decks, picked.name.replaceFirst(text, '.json'))) {
      return;
    }
    if (!mounted) return;
    final api = context.read<AppState>().api;
    setState(() => _busy = true);
    try {
      if (isText) {
        await api.postJson('/api/decks/upload', body: {
          'filename': picked.name,
          'content': utf8.decode(picked.bytes, allowMalformed: true),
        });
      } else {
        await api.postBytes(
          '/api/decks/package?inspect=0',
          picked.bytes,
          contentType: 'application/octet-stream',
        );
      }
      await _load();
      if (mounted) showExtToast(context, context.tr('decks.uploaded', {'name': picked.name}));
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s042', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportDeck(Map<String, dynamic> deck) async {
    final filename =
        deck['filename']?.toString() ?? deck['name']?.toString() ?? '';
    if (filename.isEmpty) return;
    final source = deck['source']?.toString() ?? '';
    final q = <String>[
      'name=${Uri.encodeQueryComponent(filename)}',
      if (source.isNotEmpty) 'source=${Uri.encodeQueryComponent(source)}',
    ].join('&');
    try {
      final bytes =
          await context.read<AppState>().api.getBytes('/api/decks/export?$q');
      if (mounted) {
        final isZip = bytes.length >= 4 &&
            bytes[0] == 0x50 &&
            bytes[1] == 0x4B &&
            bytes[2] == 0x03 &&
            bytes[3] == 0x04;
        final base = filename.replaceAll(RegExp(r'\.(json|deck)$'), '');
        final outName = isZip ? '$base.deck' : '$base.json';
        await saveDownloadedBytes(
          context,
          filename: outName,
          bytes: bytes,
        );
      }
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s074', {'p0': '$e'}));
    }
  }

  Future<void> _copyBuiltinDeck(Map<String, dynamic> deck) async {
    final filename =
        deck['filename']?.toString() ?? deck['name']?.toString() ?? '';
    if (filename.isEmpty) return;
    final api = context.read<AppState>().api;
    final entries = <String>[];
    try {
      final raw = await api.getJson(
        '/api/decks/file?name=${Uri.encodeQueryComponent(filename)}&source=builtin',
      );
      if (raw is Map) {
        final content = raw['content'];
        final decoded = content is String ? jsonDecode(content) : raw;
        if (decoded is Map) {
          for (final e in decoded.entries) {
            final k = '${e.key}';
            if (!k.startsWith('_') && e.value is List) entries.add(k);
          }
        }
      }
    } catch (_) {}
    if (!mounted) return;
    final baseName = filename.replaceAll(RegExp(r'\.json$'), '');
    final vals = await showStudioFormDialog(
      context,
      title: context.tr('decks.copy_entry'),
      fields: [
        StudioFormFieldSpec(
          key: 'entry',
          label: context.tr('ui_refresh.group_name'),
          initialValue: entries.isNotEmpty ? entries.first : (deck['name']?.toString() ?? ''),
          autofocus: true,
        ),
        StudioFormFieldSpec(
          key: 'targetFilename',
          label: context.tr('app_native.deck_copy.filename'),
          initialValue: 'custom_$baseName.json',
          monospace: true,
        ),
      ],
      validator: (v) {
        if ((v['entry'] ?? '').trim().isEmpty) return context.tr('app_native.form.required');
        if ((v['targetFilename'] ?? '').trim().isEmpty) return context.tr('app_native.form.required');
        return null;
      },
      cancelLabel: context.tr('common.cancel'),
      confirmLabel: context.tr('common.ok'),
    );
    if (vals == null || !mounted) return;
    final entry = vals['entry']!.trim();
    var target = vals['targetFilename']!.trim();
    if (!target.endsWith('.json')) target = '$target.json';
    try {
      await api.postJson('/api/decks/copy', body: {
        'filename': filename,
        'entry': entry,
        'targetFilename': target,
      });
      await _load();
      if (mounted) showExtToast(context, context.tr('decks.copy_success', {'name': target}));
    } catch (e) {
      if (mounted) showExtToast(context, '${context.tr('common.copy_fail')} · $e');
    }
  }

  void _openCreateDeckSubPage() {
    _drill.replaceRoot(
      context,
      tag: 'deck:new',
      title: context.tr('app_native.ui.modules_rules_decks.s082'),
      builder: (_) => _NewDeckSubPage(
        decks: () => _decks,
        onCreated: () async {
          await _load();
          if (mounted) _drill.pop();
        },
      ),
    );
  }

  void _openDeckDetail(Map<String, dynamic> deck) {
    final title = deck['title']?.toString() ??
        deck['name']?.toString() ??
        deck['filename']?.toString() ??
        context.tr('app_native.ui.modules_rules_decks.s078');
    final filename =
        deck['filename']?.toString() ?? deck['name']?.toString() ?? '';
    final source = deck['source']?.toString() ?? '';
    final readonly = deck['readonly'] == true;

    _drill.replaceRoot(
      context,
      tag: 'deck:$filename',
      title: title,
      builder: (_) => _DeckDetailSubPage(
        deck: deck,
        onOpenJson: filename.isEmpty
            ? null
            : () {
                final q = <String>[
                  'name=${Uri.encodeQueryComponent(filename)}',
                  if (source.isNotEmpty)
                    'source=${Uri.encodeQueryComponent(source)}',
                ].join('&');
                if (!readonly) {
                  final dirty = ValueNotifier<bool>(false);
                  _drill.push(
                    title: context.tr('decks.edit_title', {'title': title}),
                    confirmPop: (ctx) => confirmDiscardAiChanges(ctx, dirty),
                    builder: (_) => DeckEditorPage(
                      filename: filename,
                      dirty: dirty,
                      onSaved: _load,
                    ),
                  );
                  return;
                }
                _drill.push(
                  title: filename,
                  builder: (_) => _DeckSourceSubPage(
                    loadFn: () async {
                      final raw = await context
                          .read<AppState>()
                          .api
                          .getJson('/api/decks/file?$q');
                      return raw is Map && raw['content'] is String
                          ? raw['content'] as String
                          : const JsonEncoder.withIndent('  ').convert(raw);
                    },
                  ),
                );
              },
        onExport: () => _exportDeck(deck),
        onCopyBuiltin: readonly ? () => _copyBuiltinDeck(deck) : null,
        onDelete: readonly
            ? null
            : () async {
                final ok = await showDestructiveConfirm(
                  context,
                  title: context.tr('app_native.ui.modules_rules_decks.s114'),
                  message: title,
                  confirmLabel: context.tr('common.delete'),
                );
                if (!ok || !mounted) return;
                final api = context.read<AppState>().api;
                final fn = deck['filename']?.toString();
                final id = deck['id']?.toString();
                try {
                  if (fn != null && fn.isNotEmpty) {
                    await api.deleteJson(
                      '/api/decks/file/${Uri.encodeComponent(fn)}',
                    );
                  } else if (id != null && id.isNotEmpty) {
                    await api.deleteJson('/api/decks/$id');
                  }
                } catch (e) {
                  if (mounted) {
                    showExtToast(
                      context,
                      '${context.tr('common.delete_fail')} · $e',
                    );
                  }
                  return;
                }
                await _load();
                if (mounted) _drill.pop();
              },
      ),
    );
  }

  String _deckSubtitle(Map<String, dynamic> d) {
    final entries = d['entries'];
    if (entries is List && entries.isNotEmpty) {
      final preview = entries.take(5).map((e) => e.toString()).join(', ');
      return context.tr('app_native.ui.modules_rules_decks.s080', {'p0': '${entries.length}', 'p1': preview, 'p2': entries.length > 5 ? '…' : ''});
    }
    final cards = d['cards'];
    if (cards is List) return context.tr('app_native.ui.modules_rules_decks.s081', {'p0': '${cards.length}'});
    return d['filename']?.toString() ?? '';
  }

  Widget _buildSection(BuildContext context, String categoryId) {
    final l10n = AppLocalizations.of(context);
    final iconInk = AppTokens.of(context).foreground.withValues(alpha: 0.82);
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _decks.where((d) {
      if (categoryId == 'custom' && d['readonly'] == true) return false;
      if (categoryId == 'builtin' && d['readonly'] != true) return false;
      if (q.isEmpty) return true;
      return '${d['title'] ?? ''} ${d['name'] ?? ''} ${d['filename'] ?? ''} ${d['entries'] ?? ''} ${d['hidden_entries'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioFilterToolbar(
          search: StudioSearchField(
            controller: _searchCtrl,
            hintText: context.tr('ui_refresh.search'),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(height: 16),
        if (_loading)
          const StudioDelayedSpinner()
        else if (filtered.isEmpty)
          V2EmptyState(icon: LucideIcons.layers, title: l10n.t('common.empty'))
        else
          StudioGroupedSection(
            children: [
              for (final deck in filtered)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.layers, size: 17, color: iconInk),
                  title:
                      deck['title']?.toString() ??
                      deck['name']?.toString() ??
                      deck['filename']?.toString() ??
                      '—',
                  subtitle: _deckSubtitle(deck),
                  badge: deck['readonly'] == true
                      ? V2Badge(
                          label: context.tr('common.builtin'),
                          variant: V2BadgeVariant.neutral,
                        )
                      : V2Badge(
                          label: context.tr('common.custom'),
                          variant: V2BadgeVariant.primary,
                        ),
                  showChevron: true,
                  onTap: () => _openDeckDetail(deck),
                ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final builtinCount = _decks.where((d) => d['readonly'] == true).length;
    final actions = [
      StudioSettingsAction(
        icon: LucideIcons.plus,
        label: context.tr('app_native.ui.modules_rules_decks.s082'),
        onPressed: _busy ? null : _openCreateDeckSubPage,
      ),
      StudioSettingsAction(
        variant: V2ButtonVariant.outline,
        icon: LucideIcons.upload,
        label: context.tr('common.import'),
        onPressed: _busy ? null : _importDeckFile,
      ),
      StudioSettingsAction(
        variant: V2ButtonVariant.outline,
        icon: LucideIcons.refreshCw,
        iconOnly: true,
        label: context.tr('common.reload'),
        onPressed: _busy ? null : _reloadDecks,
      ),
    ];
    return StudioSettingsPageShell(
      contentWidth: 960,
      pageTitle: context.tr('nav.decks'),
      categories: [
        StudioSettingsCategory(
          id: 'all',
          icon: LucideIcons.layers,
          title: context.tr('ui_refresh.all'),
          value: '${_decks.length}',
          actions: actions,
        ),
        StudioSettingsCategory(
          id: 'custom',
          icon: LucideIcons.folderOpen,
          title: context.tr('common.custom'),
          value: '${_decks.length - builtinCount}',
          actions: actions,
        ),
        StudioSettingsCategory(
          id: 'builtin',
          icon: LucideIcons.lock,
          title: context.tr('common.builtin'),
          value: '$builtinCount',
          actions: actions,
        ),
      ],
      activeCategoryId: _scope,
      onSelectCategory: (id) => setState(() => _scope = id),
      drillController: _drill,
      sectionBuilder: _buildSection,
      onRefresh: _load,
    );
  }
}

// ============================================================================
// Shared Drill-Down Sub-Page Views for Modules, Rules & Decks
// ============================================================================

class _DeckSourceSubPage extends StatefulWidget {
  const _DeckSourceSubPage({required this.loadFn});

  final Future<String> Function() loadFn;

  @override
  State<_DeckSourceSubPage> createState() => _DeckSourceSubPageState();
}

class _DeckSourceSubPageState extends State<_DeckSourceSubPage> {
  late final Future<String> _content = widget.loadFn();

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _content,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return V2EmptyState(
              icon: LucideIcons.circleAlert,
              title: context.tr(
                'app_native.ui.modules_rules_decks.s088',
                {'p0': '${snapshot.error}'},
              ),
            );
          }
          if (!snapshot.hasData) return const StudioDelayedSpinner();
          return StudioGroupedSection(
            title: context.tr('app_native.ui.modules_rules_decks.s091'),
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: SelectableText(
                  snapshot.data!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontFamily: 'monospace',
                    height: 1.5,
                    color: AppTokens.of(context).foreground,
                  ),
                ),
              ),
            ],
          );
        },
      );
}

class _DeckDetailSubPage extends StatefulWidget {
  const _DeckDetailSubPage({
    required this.deck,
    this.onOpenJson,
    required this.onExport,
    this.onCopyBuiltin,
    this.onDelete,
  });

  final Map<String, dynamic> deck;
  final VoidCallback? onOpenJson;
  final VoidCallback onExport;
  final VoidCallback? onCopyBuiltin;
  final Future<void> Function()? onDelete;

  @override
  State<_DeckDetailSubPage> createState() => _DeckDetailSubPageState();
}

class _DeckDetailSubPageState extends State<_DeckDetailSubPage> {
  String? _drawResult;
  bool _drawing = false;

  Future<void> _draw(String entryName) async {
    setState(() => _drawing = true);
    try {
      final res = await context.read<AppState>().api.sendPlaygroundMessage(
            text: '.draw $entryName',
            platform: 'onebot_v11',
            messageType: 'group',
            nickname: 'Tester',
            locale: 'zh-CN',
          );
      if (mounted) {
        setState(() => _drawResult = '.draw $entryName\n${res.reply}');
      }
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s103', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _drawing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final d = widget.deck;
    final readonly = d['readonly'] == true;
    final entries = d['entries'] is List
        ? (d['entries'] as List).map((e) => e.toString()).toList()
        : <String>[
            if ('${d['name'] ?? ''}'.isNotEmpty) '${d['name']}',
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.modules_rules_decks.s104'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.layers, size: 18, color: tokens.primary),
              title: '${d['title'] ?? d['name'] ?? d['filename'] ?? '—'}',
              subtitle: d['filename']?.toString(),
              badge: readonly
                  ? V2Badge(label: context.tr('common.builtin'), variant: V2BadgeVariant.neutral)
                  : V2Badge(label: context.tr('common.custom'), variant: V2BadgeVariant.primary),
            ),
            StudioGroupedRow(
              title: context.tr('app_native.ui.modules_rules_decks.s105'),
              value: context.tr('decks.entries_count', {'count': '${entries.length}'}),
              valueMono: true,
            ),
            if (d['hidden_entries'] is List &&
                (d['hidden_entries'] as List).isNotEmpty)
              StudioGroupedRow(
                title: context.tr('ui_refresh.hidden'),
                subtitle: (d['hidden_entries'] as List).join(' · '),
              ),
          ],
        ),
        if (entries.isNotEmpty) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: context.tr('app_native.ui.modules_rules_decks.s107'),
            footer: context.tr('app_native.ui.modules_rules_decks.s108'),
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in entries.take(36))
                      V2Button(
                        variant: V2ButtonVariant.outline,
                        size: V2ButtonSize.sm,
                        icon: LucideIcons.dices,
                        label: entry,
                        onPressed: _drawing ? null : () => _draw(entry),
                      ),
                  ],
                ),
              ),
              if (_drawResult != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: tokens.surface,
                      borderRadius: BorderRadius.circular(tokens.r(10)),
                    ),
                    child: SelectableText(
                      _drawResult!,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: tokens.foreground,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.modules_rules_decks.s109'),
          children: [
            if (widget.onOpenJson != null)
              StudioGroupedRow(
                leading:
                    Icon(LucideIcons.fileCode2, size: 18, color: iconInk),
                title: readonly ? context.tr('app_native.ui.modules_rules_decks.s110') : context.tr('app_native.ui.modules_rules_decks.edit_deck_json'),
                showChevron: true,
                onTap: widget.onOpenJson,
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.download, size: 18, color: iconInk),
              title: context.tr('ui_refresh.export_title'),
              showChevron: true,
              onTap: widget.onExport,
            ),
            if (widget.onCopyBuiltin != null)
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.copy,
                  size: 18,
                  color: tokens.primary,
                ),
                title: context.tr('decks.copy_entry'),
                titleColor: tokens.primary,
                showChevron: true,
                onTap: widget.onCopyBuiltin,
              ),
          ],
        ),
        if (widget.onDelete != null) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: context.tr('app_native.ui.modules_rules_decks.s114'),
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

/// Writing a deck file replaces a user file of the same name.
Future<bool> _confirmDeckOverwrite(
  BuildContext context,
  List<Map<String, dynamic>> decks,
  String filename,
) async =>
    !decks.any(
      (d) =>
          d['readonly'] != true &&
          '${d['filename']}'.toLowerCase() == filename.toLowerCase(),
    ) ||
    await showDestructiveConfirm(
      context,
      title: context.tr('ui_refresh.overwrite'),
      message: context.tr('ui_refresh.overwrite_hint', {'name': filename}),
      confirmLabel: context.tr('common.ok'),
    );

class _NewDeckSubPage extends StatefulWidget {
  const _NewDeckSubPage({required this.decks, required this.onCreated});

  final List<Map<String, dynamic>> Function() decks;
  final Future<void> Function() onCreated;

  @override
  State<_NewDeckSubPage> createState() => _NewDeckSubPageState();
}

class _NewDeckSubPageState extends State<_NewDeckSubPage> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _cardsCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _cardsCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s115'));
      return;
    }
    final cards = _cardsCtrl.text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final fn = name.endsWith('.json') ? name : '$name.json';
    if (!await _confirmDeckOverwrite(context, widget.decks(), fn)) return;
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      await context.read<AppState>().api.putJson('/api/decks/file', body: {
        'name': fn,
        'filename': fn,
        'content': const JsonEncoder.withIndent('  ').convert({name: cards}),
      });
      await widget.onCreated();
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s116', {'p0': '$e'}));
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
          title: context.tr('app_native.ui.modules_rules_decks.s117'),
          footer: context.tr('app_native.ui.modules_rules_decks.s118'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.tr('ui_refresh.group_name'),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(hintText: context.tr('app_native.ui.modules_rules_decks.s120')),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    context.tr('app_native.ui.modules_rules_decks.s121'),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _cardsCtrl,
                    minLines: 6,
                    maxLines: 14,
                    decoration: InputDecoration(
                      hintText: context.tr('app_native.ui.modules_rules_decks.s122'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? context.tr('common.creating') : context.tr('app_native.ui.modules_rules_decks.s124'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}
