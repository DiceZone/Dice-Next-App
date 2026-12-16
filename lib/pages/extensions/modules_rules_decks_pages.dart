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
          context.tr('app_native.ui.modules_rules_decks.s001', {'p0': isJs ? context.tr('app_native.ui.modules_rules_decks.f01') : context.tr('app_native.ui.modules_rules_decks.f02')}),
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
            builder: (ctx) => AlertDialog(
              title: Text(context.tr('app_native.ui.modules_rules_decks.s005')),
              content: SingleChildScrollView(
                child: Text(
                  context.tr('app_native.ui.modules_rules_decks.s006', {'p0': picked.name, 'p1': notices.map((w) => '• $w').join('\n')}),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: Text(context.tr('app_native.ui.modules_rules_decks.s007')),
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
        builder: (ctx) => AlertDialog(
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
      builder: (ctx) => AlertDialog(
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
        initialItem['name']?.toString() ?? initialItem['filename']?.toString() ?? context.tr('app_native.ui.modules_rules_decks.s021');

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
          final desc = '${item['desc'] ?? item['description'] ?? ''}'.trim();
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
                    title: '${item['name'] ?? file}',
                    subtitle: file.isNotEmpty ? file : null,
                    badge: builtin
                        ? V2Badge(
                            label: context.tr('decks.builtin'),
                            variant: V2BadgeVariant.info,
                          )
                        : V2Badge(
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
                  StudioGroupedRow(
                    title: context.tr('adapters.detail_enabled'),
                    subtitle: enabled ? context.tr('app_native.ui.modules_rules_decks.s023') : context.tr('replies.filter_disabled'),
                    trailing: V2Switch(
                      value: enabled,
                      onChanged: (v) => _togglePlugin(item, v, isJs: isJs),
                    ),
                  ),
                ],
              ),
              if (isJs && file.isNotEmpty) ...[
                const SizedBox(height: 16),
                StudioGroupedSection(
                  title: context.tr('app_native.ui.modules_rules_decks.s024'),
                  children: [
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.slidersHorizontal,
                        size: 18,
                        color: iconInk,
                      ),
                      title: context.tr('app_native.ui.modules_rules_decks.s025'),
                      subtitle: context.tr('app_native.ui.modules_rules_decks.s026'),
                      showChevron: true,
                      onTap: () => _openJsConfigSubPage(item, file),
                    ),
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.database,
                        size: 18,
                        color: iconInk,
                      ),
                      title: context.tr('app_native.ui.modules_rules_decks.s027'),
                      subtitle: context.tr('app_native.ui.modules_rules_decks.s028'),
                      showChevron: true,
                      onTap: () => _openJsStorageSubPage(item, file),
                    ),
                    if (item['updateUrl'] != null ||
                        item['repo'] != null ||
                        !builtin)
                      StudioGroupedRow(
                        leading: Icon(
                          LucideIcons.arrowUpCircle,
                          size: 18,
                          color: iconInk,
                        ),
                        title: context.tr('app_native.ui.modules_rules_decks.s029'),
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

  static Object _decodeTemplate(String value) {
    try {
      final parsed = jsonDecode(value);
      if (parsed is List) return parsed;
    } catch (_) {}
    return value;
  }

  void _openJsConfigSubPage(Map<String, dynamic> item, String file) {
    var configs = <Map>[];
    _drill.push(
      title: context.tr('app_native.ui.modules_rules_decks.s032', {'p0': '${item['name'] ?? file}'}),
      // Config items come with the plugin list; saving sends {ext, key, value}
      // per item, the same as the WebUI. The core stores non-string values as
      // JSON text, so template lists round-trip as arrays.
      builder: (_) => _JsonRemoteEditorSubPage(
        loadFn: () async {
          final list = await context.read<AppState>().api.getJson('/api/plugins/js');
          final plugin = (list is List ? list : const [])
              .whereType<Map>()
              .firstWhere((p) => p['file'] == file, orElse: () => const {});
          configs = (plugin['configs'] as List? ?? const []).whereType<Map>().toList();
          final values = <String, dynamic>{};
          for (final c in configs) {
            final value = '${c['value'] ?? ''}';
            values['${c['key']}'] =
                c['type'] == 'template' ? _decodeTemplate(value) : value;
          }
          return const JsonEncoder.withIndent('  ').convert(values);
        },
        saveFn: (text) async {
          final decoded = jsonDecode(text);
          if (decoded is! Map) throw const FormatException('{}');
          await context.read<AppState>().api.postJson(
            '/api/plugins/js/config',
            body: {
              'items': [
                for (final c in configs)
                  if (decoded.containsKey(c['key']))
                    {'ext': c['ext'], 'key': c['key'], 'value': decoded[c['key']]},
              ],
            },
          );
        },
        validateJson: true,
        saveLabel: context.tr('app_native.ui.modules_rules_decks.s033'),
      ),
    );
  }

  void _openJsStorageSubPage(Map<String, dynamic> item, String file) {
    _drill.push(
      title: context.tr('app_native.ui.modules_rules_decks.s034', {'p0': '${item['name'] ?? file}'}),
      builder: (_) => _JsStorageSubPage(
        file: file,
        onCleared: () {
          showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s035'));
        },
      ),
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
            return '${p['name'] ?? ''} ${p['author'] ?? ''} ${p['brief'] ?? ''} ${p['desc'] ?? ''} ${p['description'] ?? ''}'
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
            title: l10n.t('common.none'),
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
                title:
                    item['name']?.toString() ??
                    item['filename']?.toString() ??
                    '—',
                titleColor: selected ? AppTokens.of(context).primary : null,
                subtitle: subtitle.isEmpty ? null : subtitle,
                subtitleMaxLines: 1,
                badge: item['builtin'] == true
                    ? V2Badge(
                        label: context.tr('decks.builtin'),
                        variant: V2BadgeVariant.info,
                      )
                    : null,
                trailing: V2Switch(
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
          title: context.tr('app_native.ui.modules_rules_decks.s038'),
          value: '${_jsPlugins.length}',
          actions: actionsFor(isJs: true),
        ),
        StudioSettingsCategory(
          id: 'lua',
          icon: LucideIcons.sparkles,
          title: context.tr('app_native.ui.modules_rules_decks.s039'),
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
      ]);
      if (!mounted) return;
      setState(() {
        _packs = extractExtMaps(res[0], ['packs']);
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

  Future<void> _uploadRuleJson() async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('app_native.ui.modules_rules_decks.s040'),
      extensions: const ['json'],
    );
    if (picked == null || !mounted) return;
    try {
      await context.read<AppState>().api.postJson('/api/rules/upload', body: {
        'filename': picked.name,
        'file': picked.name,
        'content': utf8.decode(picked.bytes, allowMalformed: true),
      });
      await _load();
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s041', {'p0': picked.name}));
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s042', {'p0': '$e'}));
    }
  }

  Future<void> _uploadBundle() async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('app_native.ui.modules_rules_decks.s043'),
      extensions: const ['zip', 'dnpkg'],
    );
    if (picked == null || !mounted) return;
    try {
      await context.read<AppState>().api.postJson(
        '/api/rulepacks/upload',
        body: {
          'filename': picked.name,
          'content': base64Encode(picked.bytes),
        },
        timeout: const Duration(seconds: 60),
      );
      await _load();
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s044', {'p0': picked.name}));
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s045', {'p0': '$e'}));
    }
  }

  void _openPackDetail(Map<String, dynamic> initialPack) {
    final fileKey = '${initialPack['file'] ?? initialPack['name'] ?? ''}';
    final title = '${initialPack['name'] ?? initialPack['file'] ?? context.tr('app_native.ui.modules_rules_decks.f04')}';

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

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: context.tr('app_native.ui.modules_rules_decks.s047'),
                children: [
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.scroll,
                      size: 18,
                      color: tokens.primary,
                    ),
                    title: '${p['name'] ?? file}',
                    subtitle: file.isNotEmpty ? file : null,
                    badge: builtin
                        ? V2Badge(
                            label: context.tr('decks.builtin'),
                            variant: V2BadgeVariant.info,
                          )
                        : null,
                  ),
                  if (p['helpCount'] != null)
                    StudioGroupedRow(
                      title: context.tr('app_native.ui.modules_rules_decks.s048'),
                      value: context.tr('app_native.ui.modules_rules_decks.s049', {'p0': '${p['helpCount']}'}),
                      valueMono: true,
                    ),
                  if (p['aliasGroups'] != null)
                    StudioGroupedRow(
                      title: context.tr('app_native.ui.modules_rules_decks.s050'),
                      value: context.tr('app_native.ui.modules_rules_decks.s051', {'p0': '${p['aliasGroups']}'}),
                      valueMono: true,
                    ),
                  StudioGroupedRow(
                    title: context.tr('adapters.detail_enabled'),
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
                      title: context.tr('app_native.ui.modules_rules_decks.s053'),
                      subtitle: context.tr('app_native.ui.modules_rules_decks.s054'),
                      showChevron: true,
                      onTap: () => _openRuleJsonEditor(file),
                    ),
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.play,
                        size: 18,
                        color: iconInk,
                      ),
                      title: context.tr('app_native.ui.modules_rules_decks.s055'),
                      subtitle: context.tr('app_native.ui.modules_rules_decks.s056'),
                      showChevron: true,
                      onTap: () => _openRuleTester(file),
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

  void _openRuleJsonEditor(String file) {
    _drill.push(
      title: file,
      builder: (_) => _JsonRemoteEditorSubPage(
        loadFn: () async {
          final raw = await context
              .read<AppState>()
              .api
              .getJson('/api/rules/file?file=${Uri.encodeQueryComponent(file)}');
          return raw is Map<String, dynamic>
              ? (raw['content']?.toString() ??
                  const JsonEncoder.withIndent('  ').convert(raw))
              : raw.toString();
        },
        saveFn: (text) async {
          jsonDecode(text);
          await context.read<AppState>().api.putJson('/api/rules/save', body: {
            'file': file,
            'content': text,
          });
          await _load();
        },
        validateJson: true,
        saveLabel: context.tr('app_native.ui.modules_rules_decks.s058'),
      ),
    );
  }

  void _openRuleTester(String file) {
    _drill.push(
      title: context.tr('app_native.ui.modules_rules_decks.s059', {'p0': file}),
      builder: (_) => _RuleTesterSubPage(file: file),
    );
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
          final desc = '${b['description'] ?? ''}'.trim();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: context.tr('app_native.ui.modules_rules_decks.s060'),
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
              const SizedBox(height: 16),
              StudioGroupedSection(
                children: [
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
            (p) => '${p['name'] ?? ''} ${p['file'] ?? ''}'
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
        if (_loading)
          const StudioDelayedSpinner()
        else if (isBundle)
          filteredBundles.isEmpty
              ? V2EmptyState(
                  icon: LucideIcons.package,
                  title: context.tr('app_native.ui.modules_rules_decks.s068'),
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
          V2EmptyState(icon: LucideIcons.scroll, title: l10n.t('common.none'))
        else
          StudioGroupedSection(
            children: [
              for (final p in filteredPacks)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.scroll, size: 17, color: iconInk),
                  title: p['name']?.toString() ?? p['file']?.toString() ?? '—',
                  subtitle: [
                    if (p['file'] != null) p['file'].toString(),
                    if (p['helpCount'] != null)
                      context.tr('app_native.ui.modules_rules_decks.s069', {
                        'p0': '${p['helpCount']}',
                      }),
                    if (p['aliasGroups'] != null)
                      context.tr('app_native.ui.modules_rules_decks.s070', {
                        'p0': '${p['aliasGroups']}',
                      }),
                  ].join(' · '),
                  badge: p['builtin'] == true
                      ? V2Badge(
                          label: context.tr('decks.builtin'),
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
          title: context.tr('app_native.ui.modules_rules_decks.s065'),
          value: '${_packs.length}',
          actions: [
            StudioSettingsAction(
              icon: LucideIcons.upload,
              label: context.tr('app_native.ui.modules_rules_decks.s063'),
              onPressed: _uploadRuleJson,
            ),
          ],
        ),
        StudioSettingsCategory(
          id: 'bundles',
          icon: LucideIcons.package,
          title: context.tr('app_native.ui.modules_rules_decks.s066'),
          value: '${_bundles.length}',
          actions: [
            StudioSettingsAction(
              icon: LucideIcons.upload,
              label: context.tr('app_native.ui.modules_rules_decks.s064'),
              onPressed: _uploadBundle,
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
      await context.read<AppState>().api.postJson('/api/decks/reload');
      await _load();
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s071'));
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s002', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importDeckFile() async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('app_native.ui.modules_rules_decks.s072'),
      extensions: const ['json', 'deck', 'zip'],
    );
    if (picked == null || !mounted) return;
    final api = context.read<AppState>().api;
    setState(() => _busy = true);
    try {
      if (picked.name.toLowerCase().endsWith('.json')) {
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
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s073', {'p0': picked.name}));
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
      title: context.tr('decks.copy'),
      fields: [
        StudioFormFieldSpec(
          key: 'entry',
          label: context.tr('decks.entry'),
          initialValue: entries.isNotEmpty ? entries.first : (deck['name']?.toString() ?? ''),
          autofocus: true,
        ),
        StudioFormFieldSpec(
          key: 'targetFilename',
          label: context.tr('decks.filename'),
          initialValue: 'custom_$baseName.json',
          monospace: true,
        ),
      ],
      validator: (v) {
        if ((v['entry'] ?? '').trim().isEmpty) return context.tr('common.required');
        if ((v['targetFilename'] ?? '').trim().isEmpty) return context.tr('common.required');
        return null;
      },
      cancelLabel: context.tr('common.cancel'),
      confirmLabel: context.tr('common.confirm'),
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
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s075'));
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s076', {'p0': '$e'}));
    }
  }

  void _openCreateDeckSubPage() {
    _drill.replaceRoot(
      context,
      tag: 'deck:new',
      title: context.tr('app_native.ui.modules_rules_decks.s077'),
      builder: (_) => _NewDeckSubPage(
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
                _drill.push(
                  title: filename,
                  builder: (_) => _JsonRemoteEditorSubPage(
                    readOnly: readonly,
                    validateJson: true,
                    saveLabel: context.tr('app_native.ui.modules_rules_decks.s079'),
                    loadFn: () async {
                      final raw = await context
                          .read<AppState>()
                          .api
                          .getJson('/api/decks/file?$q');
                      return raw is Map && raw['content'] is String
                          ? raw['content'] as String
                          : const JsonEncoder.withIndent('  ').convert(raw);
                    },
                    saveFn: readonly
                        ? null
                        : (text) async {
                            jsonDecode(text);
                            await context
                                .read<AppState>()
                                .api
                                .putJson('/api/decks/file', body: {
                              'name': filename,
                              'filename': filename,
                              'content': text,
                            });
                            await _load();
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
                final fn = deck['filename']?.toString();
                final id = deck['id']?.toString();
                if (fn != null && fn.isNotEmpty) {
                  await context.read<AppState>().api.deleteJson(
                        '/api/decks/file/${Uri.encodeComponent(fn)}',
                      );
                } else if (id != null && id.isNotEmpty) {
                  await context
                      .read<AppState>()
                      .api
                      .deleteJson('/api/decks/$id');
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
      return '${d['title'] ?? ''} ${d['name'] ?? ''} ${d['filename'] ?? ''} ${d['entries'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioFilterToolbar(
          search: StudioSearchField(
            controller: _searchCtrl,
            hintText: context.tr('app_native.ui.modules_rules_decks.s087'),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(height: 16),
        if (_loading)
          const StudioDelayedSpinner()
        else if (filtered.isEmpty)
          V2EmptyState(icon: LucideIcons.layers, title: l10n.t('common.none'))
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
                          label: context.tr('decks.builtin'),
                          variant: V2BadgeVariant.neutral,
                        )
                      : V2Badge(
                          label: context.tr('settings.imghost_custom'),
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
        label: context.tr('luamod.import'),
        onPressed: _busy ? null : _importDeckFile,
      ),
      StudioSettingsAction(
        variant: V2ButtonVariant.outline,
        icon: LucideIcons.refreshCw,
        label: context.tr('app_native.ui.modules_rules_decks.s083'),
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
          title: context.tr('app_native.ui.modules_rules_decks.s084'),
          value: '${_decks.length}',
          actions: actions,
        ),
        StudioSettingsCategory(
          id: 'custom',
          icon: LucideIcons.folderOpen,
          title: context.tr('app_native.ui.modules_rules_decks.s085'),
          value: '${_decks.length - builtinCount}',
          actions: actions,
        ),
        StudioSettingsCategory(
          id: 'builtin',
          icon: LucideIcons.lock,
          title: context.tr('app_native.ui.modules_rules_decks.s086'),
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

class _JsonRemoteEditorSubPage extends StatefulWidget {
  const _JsonRemoteEditorSubPage({
    required this.loadFn,
    this.saveFn,
    this.readOnly = false,
    this.validateJson = false,
    this.saveLabel,
  });

  final Future<String> Function() loadFn;
  final Future<void> Function(String text)? saveFn;
  final bool readOnly;
  final bool validateJson;
  final String? saveLabel;

  @override
  State<_JsonRemoteEditorSubPage> createState() =>
      _JsonRemoteEditorSubPageState();
}

class _JsonRemoteEditorSubPageState extends State<_JsonRemoteEditorSubPage> {
  final TextEditingController _ctrl = TextEditingController();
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
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final content = await widget.loadFn();
      if (!mounted) return;
      _ctrl.text = content;
      setState(() {
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = context.tr('app_native.ui.modules_rules_decks.s088', {'p0': '$e'});
        });
      }
    }
  }

  Future<void> _save() async {
    if (widget.saveFn == null || widget.readOnly) return;
    if (widget.validateJson) {
      try {
        jsonDecode(_ctrl.text);
      } catch (e) {
        showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s089', {'p0': '$e'}));
        return;
      }
    }
    setState(() => _saving = true);
    try {
      await widget.saveFn!(_ctrl.text);
      if (mounted) showExtToast(context, context.tr('common.save_success'));
    } catch (e) {
      if (mounted) showExtToast(context, context.tr('app_native.ui.modules_rules_decks.s090', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    if (_loading) return const StudioDelayedSpinner();
    if (_error != null) {
      return V2EmptyState(
        icon: LucideIcons.circleAlert,
        title: _error!,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: widget.readOnly ? context.tr('app_native.ui.modules_rules_decks.s091') : context.tr('app_native.ui.modules_rules_decks.s092'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                controller: _ctrl,
                readOnly: widget.readOnly,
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
        if (!widget.readOnly && widget.saveFn != null) ...[
          const SizedBox(height: 16),
          V2Button(
            label: _saving ? context.tr('app_native.ui.modules_rules_decks.s093') : (widget.saveLabel ?? context.tr('common.save')),
            icon: LucideIcons.save,
            fullWidth: true,
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
        ],
      ],
    );
  }
}

class _JsStorageSubPage extends StatefulWidget {
  const _JsStorageSubPage({required this.file, required this.onCleared});

  final String file;
  final VoidCallback onCleared;

  @override
  State<_JsStorageSubPage> createState() => _JsStorageSubPageState();
}

class _JsStorageSubPageState extends State<_JsStorageSubPage> {
  String _pretty = '{}';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await context.read<AppState>().api.getJson(
            '/api/plugins/js/storage?file=${Uri.encodeQueryComponent(widget.file)}',
          );
      if (!mounted) return;
      setState(() {
        _pretty = const JsonEncoder.withIndent('  ').convert(raw ?? const {});
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _pretty = context.tr('app_native.ui.modules_rules_decks.s094', {'p0': '$e'});
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    if (_loading) return const StudioDelayedSpinner();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.modules_rules_decks.s095'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: SelectableText(
                _pretty,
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
        StudioGroupedSection(
          children: [
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.trash2,
                size: 18,
                color: tokens.destructive,
              ),
              title: context.tr('app_native.ui.modules_rules_decks.s096'),
              destructive: true,
              onTap: () async {
                final ok = await showDestructiveConfirm(
                  context,
                  title: context.tr('app_native.ui.modules_rules_decks.s096'),
                  message: widget.file,
                  confirmLabel: context.tr('common.delete'),
                );
                if (!ok || !mounted) return;
                await this.context.read<AppState>().api.postJson(
                  '/api/plugins/js/storage/clear',
                  body: {'file': widget.file, 'filename': widget.file},
                );
                await _load();
                widget.onCleared();
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _RuleTesterSubPage extends StatefulWidget {
  const _RuleTesterSubPage({required this.file});

  final String file;

  @override
  State<_RuleTesterSubPage> createState() => _RuleTesterSubPageState();
}

class _RuleTesterSubPageState extends State<_RuleTesterSubPage> {
  late final TextEditingController _ctrl = TextEditingController(
    text: appTr('app_native.ui.modules_rules_decks.s097'),
  );
  String? _ruleContent;
  String? _output;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadRuleContent());
  }

  Future<void> _loadRuleContent() async {
    if (!mounted) return;
    try {
      final raw = await context.read<AppState>().api.getJson(
            '/api/rules/file?file=${Uri.encodeQueryComponent(widget.file)}',
          );
      if (!mounted) return;
      _ruleContent = raw is Map<String, dynamic>
          ? (raw['content']?.toString() ?? jsonEncode(raw))
          : raw.toString();
    } catch (_) {}
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final cmd = _ctrl.text.trim();
    if (cmd.isEmpty) return;
    setState(() => _running = true);
    try {
      if (_ruleContent == null) {
        await _loadRuleContent();
      }
      if (!mounted) return;
      final res = await context.read<AppState>().api.postJson(
        '/api/rules/test',
        body: {
          'content': _ruleContent ?? '',
          'command': cmd,
          'file': widget.file,
        },
      );
      if (mounted) {
        setState(
          () => _output = const JsonEncoder.withIndent('  ').convert(res),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _output = context.tr('app_native.ui.modules_rules_decks.s098', {'p0': '$e'}));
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
          title: context.tr('app_native.ui.modules_rules_decks.s099'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      style: const TextStyle(
                        fontSize: 13,
                        fontFamily: 'monospace',
                      ),
                      decoration: InputDecoration(
                        hintText: context.tr('app_native.ui.modules_rules_decks.s100'),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _run(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.sm,
                    icon: LucideIcons.play,
                    label: _running ? context.tr('app_native.ui.modules_rules_decks.s101') : context.tr('onboarding.action_labels.test'),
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
            title: context.tr('app_native.ui.modules_rules_decks.s102'),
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
                  ? V2Badge(label: context.tr('decks.builtin'), variant: V2BadgeVariant.neutral)
                  : V2Badge(label: context.tr('settings.imghost_custom'), variant: V2BadgeVariant.primary),
            ),
            StudioGroupedRow(
              title: context.tr('app_native.ui.modules_rules_decks.s105'),
              value: context.tr('app_native.ui.modules_rules_decks.s106', {'p0': '${entries.length}'}),
              valueMono: true,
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
                title: readonly ? context.tr('app_native.ui.modules_rules_decks.s110') : context.tr('app_native.ui.modules_rules_decks.s111'),
                showChevron: true,
                onTap: widget.onOpenJson,
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.download, size: 18, color: iconInk),
              title: context.tr('app_native.ui.modules_rules_decks.s112'),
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
                title: context.tr('app_native.ui.modules_rules_decks.s113'),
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

class _NewDeckSubPage extends StatefulWidget {
  const _NewDeckSubPage({required this.onCreated});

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
    setState(() => _saving = true);
    try {
      final fn = name.endsWith('.json') ? name : '$name.json';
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
                    context.tr('app_native.ui.modules_rules_decks.s119'),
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
          label: _saving ? context.tr('app_native.ui.modules_rules_decks.s123') : context.tr('app_native.ui.modules_rules_decks.s124'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}
