import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/local_file_io.dart';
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

  Future<void> _reloadAll() async {
    final api = context.read<AppState>().api;
    setState(() => _busy = true);
    try {
      await api.postJson(
        _tab == 'js' ? '/api/plugins/js/reload' : '/api/mod/lua/reload',
      );
      await _load();
      if (mounted) {
        showExtToast(
          context,
          '已重载全部${_tab == 'js' ? ' JS 插件' : ' Lua 模组'}',
        );
      }
    } catch (e) {
      if (mounted) showExtToast(context, '重载失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _uploadModule() async {
    final isJs = _tab == 'js';
    final picked = await pickLocalFile(
      context,
      title: isJs ? '上传 JS 插件 (.js)' : '上传 Lua 模组 (.lua)',
      extensions: isJs ? const ['js'] : const ['lua'],
    );
    if (picked == null || !mounted) return;
    final content = utf8.decode(picked.bytes, allowMalformed: true);
    final api = context.read<AppState>().api;
    setState(() => _busy = true);
    try {
      if (isJs) {
        await api.postJson('/api/plugins/js/upload', body: {
          'filename': picked.name,
          'content': content,
        });
      } else {
        final check = await api.postJson('/api/mod/lua/upload', body: {
          'filename': picked.name,
          'content': content,
          'dry_run': true,
        });
        if (!mounted) return;
        final warnings = (check is Map && check['warnings'] is List)
            ? (check['warnings'] as List).map((e) => e.toString()).toList()
            : const <String>[];
        if (warnings.isNotEmpty) {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Lua 安全预检警告'),
              content: SingleChildScrollView(
                child: Text(
                  '检测到以下风险调用，确认仍要安装「${picked.name}」吗？\n\n${warnings.map((w) => '• $w').join('\n')}',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('确认安装'),
                ),
              ],
            ),
          );
          if (ok != true || !mounted) return;
        }
        await api.postJson('/api/mod/lua/upload', body: {
          'filename': picked.name,
          'content': content,
          'dry_run': false,
        });
      }
      await _load();
      if (mounted) showExtToast(context, '已安装 ${picked.name}');
    } catch (e) {
      if (mounted) showExtToast(context, '上传失败：$e');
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
      if (mounted) showExtToast(context, '切换失败：$e');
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
      final hasUpdate = res is Map && res['hasUpdate'] == true;
      if (!hasUpdate) {
        showExtToast(context, '「${item['name'] ?? file}」已是最新版本');
        return;
      }
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('发现插件更新 · ${item['name'] ?? file}'),
          content: Text(
            '最新版本：${res['latestVersion'] ?? '新版'}\n${res['changelog'] ?? ''}\n\n确认立即更新吗？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('稍后'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('立即更新'),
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
      if (mounted) showExtToast(context, '插件更新完成');
    } catch (e) {
      if (mounted) showExtToast(context, '检查更新失败：$e');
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
        content: Text('确定删除「$name」？'),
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
      if (mounted) showExtToast(context, '删除失败：$e');
      return false;
    }
  }

  void _openModuleDetail(Map<String, dynamic> initialItem, {required bool isJs}) {
    final itemKey =
        '${initialItem['filename'] ?? initialItem['file'] ?? initialItem['name'] ?? ''}';
    final title =
        initialItem['name']?.toString() ?? initialItem['filename']?.toString() ?? '模块详情';

    _drill.push(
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
                title: '模块概览',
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
                        ? const V2Badge(
                            label: '内置',
                            variant: V2BadgeVariant.info,
                          )
                        : V2Badge(
                            label: isJs ? 'JS 插件' : 'Lua 模组',
                            variant: V2BadgeVariant.neutral,
                          ),
                  ),
                  if (version.isNotEmpty)
                    StudioGroupedRow(
                      title: '版本',
                      value: 'v$version',
                      valueMono: true,
                    ),
                  if (author.isNotEmpty)
                    StudioGroupedRow(
                      title: '作者',
                      value: author,
                    ),
                  StudioGroupedRow(
                    title: '启用状态',
                    subtitle: enabled ? '当前已加载并生效' : '已停用',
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
                  title: '插件配置与数据',
                  children: [
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.slidersHorizontal,
                        size: 18,
                        color: iconInk,
                      ),
                      title: '插件配置 (JSON)',
                      subtitle: '查看并编辑该插件的运行参数',
                      showChevron: true,
                      onTap: () => _openJsConfigSubPage(item, file),
                    ),
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.database,
                        size: 18,
                        color: iconInk,
                      ),
                      title: '持久化存储',
                      subtitle: '查看或清空插件本地 KV 数据',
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
                        title: '检查插件更新',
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
                      title: isJs ? '删除此 JS 插件' : '删除此 Lua 模组',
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
      title: '插件配置 · ${item['name'] ?? file}',
      builder: (_) => _JsonRemoteEditorSubPage(
        loadFn: () async {
          final raw = await context.read<AppState>().api.getJson(
                '/api/plugins/js/config?file=${Uri.encodeQueryComponent(file)}',
              );
          return const JsonEncoder.withIndent('  ').convert(raw ?? const {});
        },
        saveFn: (text) async {
          final decoded = jsonDecode(text);
          await context.read<AppState>().api.postJson(
            '/api/plugins/js/config',
            body: {'file': file, 'filename': file, 'config': decoded},
          );
        },
        validateJson: true,
        saveLabel: '保存插件配置',
      ),
    );
  }

  void _openJsStorageSubPage(Map<String, dynamic> item, String file) {
    _drill.push(
      title: '持久化存储 · ${item['name'] ?? file}',
      builder: (_) => _JsStorageSubPage(
        file: file,
        onCleared: () {
          showExtToast(context, '已清空插件存储');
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
        final source = _tab == 'js' ? _jsPlugins : _luaMods;
        final filtered = q.isEmpty
            ? source
            : source.where((p) {
                return '${p['name'] ?? ''} ${p['author'] ?? ''} ${p['desc'] ?? ''} ${p['description'] ?? ''}'
                    .toLowerCase()
                    .contains(q);
              }).toList();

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
                          title: l10n.t('nav.modules'),
                          actions: Wrap(
                            spacing: 8,
                            children: [
                              V2Button(
                                size: V2ButtonSize.sm,
                                icon: LucideIcons.upload,
                                label: _tab == 'js' ? '上传 JS' : '上传 Lua',
                                onPressed: _busy ? null : _uploadModule,
                              ),
                              V2Button(
                                variant: V2ButtonVariant.outline,
                                size: V2ButtonSize.sm,
                                icon: LucideIcons.refreshCw,
                                label: l10n.t('common.reload'),
                                onPressed: _busy ? null : _reloadAll,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        StudioFilterToolbar(
                          tabs: StudioSegmentedControl<String>(
                            value: _tab,
                            options: [
                              V2SelectOption(
                                value: 'js',
                                label: 'JS 插件 (${_jsPlugins.length})',
                              ),
                              V2SelectOption(
                                value: 'lua',
                                label: 'Lua 模组 (${_luaMods.length})',
                              ),
                            ],
                            onChanged: (v) => setState(() => _tab = v),
                          ),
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
                            description: _tab == 'js'
                                ? 'data/plugins/js'
                                : 'data/mod/lua',
                          )
                        else
                          StudioGroupedSection(
                            children: [
                              for (final item in filtered)
                                StudioGroupedRow(
                                  leading: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color:
                                          tokens.primary.withValues(alpha: 0.12),
                                      borderRadius:
                                          BorderRadius.circular(tokens.r(9)),
                                    ),
                                    alignment: Alignment.center,
                                    child: Icon(
                                      _tab == 'js'
                                          ? LucideIcons.fileCode2
                                          : LucideIcons.sparkles,
                                      size: 16,
                                      color: tokens.primary,
                                    ),
                                  ),
                                  title: item['name']?.toString() ??
                                      item['filename']?.toString() ??
                                      '—',
                                  subtitle: [
                                    if ('${item['version'] ?? ''}'.isNotEmpty)
                                      'v${item['version']}',
                                    if ('${item['author'] ?? ''}'.isNotEmpty)
                                      '${item['author']}',
                                    if ('${item['desc'] ?? item['description'] ?? ''}'
                                        .isNotEmpty)
                                      '${item['desc'] ?? item['description']}',
                                  ].join(' · '),
                                  badge: item['builtin'] == true
                                      ? const V2Badge(
                                          label: '内置',
                                          variant: V2BadgeVariant.info,
                                        )
                                      : null,
                                  trailing: V2Switch(
                                    value: item['enabled'] != false,
                                    onChanged: (v) => _togglePlugin(
                                      item,
                                      v,
                                      isJs: _tab == 'js',
                                    ),
                                  ),
                                  showChevron: true,
                                  onTap: () => _openModuleDetail(
                                    item,
                                    isJs: _tab == 'js',
                                  ),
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
      if (mounted) showExtToast(context, '切换失败：$e');
    }
  }

  Future<void> _uploadRuleJson() async {
    final picked = await pickLocalFile(
      context,
      title: '导入规则包 JSON (.json)',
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
      if (mounted) showExtToast(context, '已导入规则 ${picked.name}');
    } catch (e) {
      if (mounted) showExtToast(context, '导入失败：$e');
    }
  }

  Future<void> _uploadBundle() async {
    final picked = await pickLocalFile(
      context,
      title: '导入规则整合包 (.zip / .dnpkg)',
      extensions: const ['zip', 'dnpkg'],
    );
    if (picked == null || !mounted) return;
    try {
      await context.read<AppState>().api.postMultipart(
            '/api/rulepacks/upload',
            fieldName: 'file',
            filename: picked.name,
            bytes: picked.bytes,
          );
      await _load();
      if (mounted) showExtToast(context, '已导入规则整合包 ${picked.name}');
    } catch (e) {
      if (mounted) showExtToast(context, '导入整合包失败：$e');
    }
  }

  void _openPackDetail(Map<String, dynamic> initialPack) {
    final fileKey = '${initialPack['file'] ?? initialPack['name'] ?? ''}';
    final title = '${initialPack['name'] ?? initialPack['file'] ?? '规则详情'}';

    _drill.push(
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
                title: '规则配置概览',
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
                        ? const V2Badge(
                            label: '内置',
                            variant: V2BadgeVariant.info,
                          )
                        : null,
                  ),
                  if (p['helpCount'] != null)
                    StudioGroupedRow(
                      title: '关联帮助词条',
                      value: '${p['helpCount']} 条',
                      valueMono: true,
                    ),
                  if (p['aliasGroups'] != null)
                    StudioGroupedRow(
                      title: '属性同义词组',
                      value: '${p['aliasGroups']} 组',
                      valueMono: true,
                    ),
                  StudioGroupedRow(
                    title: '启用状态',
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
                  title: '编辑与调试',
                  children: [
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.fileCode2,
                        size: 18,
                        color: iconInk,
                      ),
                      title: '编辑规则 JSON 源码',
                      subtitle: '修改检定算法、属性映射、同义词与模板定义',
                      showChevron: true,
                      onTap: () => _openRuleJsonEditor(file),
                    ),
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.play,
                        size: 18,
                        color: iconInk,
                      ),
                      title: '规则指令沙箱测试',
                      subtitle: '输入 .ra / .st 等指令验证本规则集响应',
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
                      title: '删除此规则配置',
                      destructive: true,
                      onTap: () async {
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
        saveLabel: '保存规则 JSON',
      ),
    );
  }

  void _openRuleTester(String file) {
    _drill.push(
      title: '规则测试 · $file',
      builder: (_) => _RuleTesterSubPage(file: file),
    );
  }

  void _openBundleDetail(Map<String, dynamic> initialBundle) {
    final bid = '${initialBundle['id'] ?? ''}';
    _drill.push(
      title: '${initialBundle['name'] ?? bid}',
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final b = _bundles.firstWhere(
            (x) => '${x['id'] ?? ''}' == bid,
            orElse: () => initialBundle,
          );
          final desc = '${b['description'] ?? ''}'.trim();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: '整合包信息',
                footer: desc.isEmpty ? null : desc,
                children: [
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.package,
                      size: 18,
                      color: tokens.primary,
                    ),
                    title: '${b['name'] ?? bid}',
                    subtitle: bid.isNotEmpty ? bid : null,
                  ),
                  if ('${b['version'] ?? ''}'.isNotEmpty)
                    StudioGroupedRow(
                      title: '版本',
                      value: '${b['version']}',
                      valueMono: true,
                    ),
                  if ('${b['author'] ?? ''}'.isNotEmpty)
                    StudioGroupedRow(
                      title: '作者',
                      value: '${b['author']}',
                    ),
                  StudioGroupedRow(
                    title: '启用整合包',
                    trailing: V2Switch(
                      value: b['enabled'] != false,
                      onChanged: (v) async {
                        await context.read<AppState>().api.postJson(
                          '/api/rulepacks/toggle',
                          body: {'id': b['id'], 'enabled': v},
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
                    title: '卸载此规则整合包',
                    destructive: true,
                    onTap: () async {
                      await context.read<AppState>().api.postJson(
                        '/api/rulepacks/delete',
                        body: {'id': b['id']},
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    return StudioDrillDownScaffold(
      controller: _drill,
      rootBuilder: (context) {
        final q = _searchCtrl.text.trim().toLowerCase();
        final filteredPacks = q.isEmpty
            ? _packs
            : _packs
                .where((p) => '${p['name'] ?? ''} ${p['file'] ?? ''}'
                    .toLowerCase()
                    .contains(q))
                .toList();
        final filteredBundles = q.isEmpty
            ? _bundles
            : _bundles
                .where((b) =>
                    '${b['name'] ?? ''} ${b['author'] ?? ''} ${b['description'] ?? ''}'
                        .toLowerCase()
                        .contains(q))
                .toList();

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
                          title: l10n.t('nav.rules'),
                          actions: V2Button(
                            size: V2ButtonSize.sm,
                            icon: LucideIcons.upload,
                            label: _tab == 'packs' ? '导入规则 JSON' : '导入整合包',
                            onPressed: _tab == 'packs'
                                ? _uploadRuleJson
                                : _uploadBundle,
                          ),
                        ),
                        const SizedBox(height: 16),
                        StudioFilterToolbar(
                          tabs: StudioSegmentedControl<String>(
                            value: _tab,
                            options: [
                              V2SelectOption(
                                value: 'packs',
                                label: '规则配置 (${_packs.length})',
                              ),
                              V2SelectOption(
                                value: 'bundles',
                                label: '规则整合包 (${_bundles.length})',
                              ),
                            ],
                            onChanged: (v) => setState(() => _tab = v),
                          ),
                          search: StudioSearchField(
                            controller: _searchCtrl,
                            hintText: '搜索规则名称或文件名',
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_loading)
                          const StudioDelayedSpinner()
                        else if (_tab == 'bundles')
                          filteredBundles.isEmpty
                              ? const V2EmptyState(
                                  icon: LucideIcons.package,
                                  title: '暂无规则整合包',
                                )
                              : StudioGroupedSection(
                                  children: [
                                    for (final b in filteredBundles)
                                      StudioGroupedRow(
                                        leading: Icon(
                                          LucideIcons.package,
                                          size: 17,
                                          color: tokens.primary,
                                        ),
                                        title:
                                            '${b['name'] ?? b['id'] ?? '整合包'}',
                                        subtitle:
                                            '${b['version'] ?? ''} · ${b['author'] ?? ''} ${b['description'] ?? ''}'
                                                .trim(),
                                        trailing: V2Switch(
                                          value: b['enabled'] != false,
                                          onChanged: (v) async {
                                            await context
                                                .read<AppState>()
                                                .api
                                                .postJson(
                                              '/api/rulepacks/toggle',
                                              body: {
                                                'id': b['id'],
                                                'enabled': v,
                                              },
                                            );
                                            await _load();
                                          },
                                        ),
                                        showChevron: true,
                                        onTap: () => _openBundleDetail(b),
                                      ),
                                  ],
                                )
                        else if (filteredPacks.isEmpty)
                          V2EmptyState(
                            icon: LucideIcons.scroll,
                            title: l10n.t('common.none'),
                          )
                        else
                          StudioGroupedSection(
                            children: [
                              for (final p in filteredPacks)
                                StudioGroupedRow(
                                  leading: Icon(
                                    LucideIcons.scroll,
                                    size: 17,
                                    color: tokens.primary,
                                  ),
                                  title: p['name']?.toString() ??
                                      p['file']?.toString() ??
                                      '—',
                                  subtitle: [
                                    if (p['file'] != null) p['file'].toString(),
                                    if (p['helpCount'] != null)
                                      '帮助 ${p['helpCount']}',
                                    if (p['aliasGroups'] != null)
                                      '同义词 ${p['aliasGroups']}',
                                  ].join(' · '),
                                  badge: p['builtin'] == true
                                      ? const V2Badge(
                                          label: '内置',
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
      if (mounted) showExtToast(context, '已重载全部牌堆');
    } catch (e) {
      if (mounted) showExtToast(context, '重载失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importDeckFile() async {
    final picked = await pickLocalFile(
      context,
      title: '导入牌堆文件 (.json 或 .deck)',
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
      if (mounted) showExtToast(context, '已导入牌堆 ${picked.name}');
    } catch (e) {
      if (mounted) showExtToast(context, '导入失败：$e');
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
        await saveDownloadedBytes(
          context,
          filename: filename.endsWith('.json') ? filename : '$filename.json',
          bytes: bytes,
        );
      }
    } catch (e) {
      if (mounted) showExtToast(context, '导出失败：$e');
    }
  }

  Future<void> _copyBuiltinDeck(Map<String, dynamic> deck) async {
    final filename =
        deck['filename']?.toString() ?? deck['name']?.toString() ?? '';
    if (filename.isEmpty) return;
    try {
      await context.read<AppState>().api.postJson('/api/decks/copy', body: {
        'name': filename,
        'filename': filename,
      });
      await _load();
      if (mounted) showExtToast(context, '已复制到用户可编辑牌堆');
    } catch (e) {
      if (mounted) showExtToast(context, '复制失败：$e');
    }
  }

  void _openCreateDeckSubPage() {
    _drill.push(
      title: '新建自定义牌堆',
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
        '牌堆详情';
    final filename =
        deck['filename']?.toString() ?? deck['name']?.toString() ?? '';
    final source = deck['source']?.toString() ?? '';
    final readonly = deck['readonly'] == true;

    _drill.push(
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
                    saveLabel: '保存牌堆 JSON',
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
      return '${entries.length} 个词条 · $preview${entries.length > 5 ? '…' : ''}';
    }
    final cards = d['cards'];
    if (cards is List) return '${cards.length} 张牌';
    return d['filename']?.toString() ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    return StudioDrillDownScaffold(
      controller: _drill,
      rootBuilder: (context) {
        final q = _searchCtrl.text.trim().toLowerCase();
        final filtered = _decks.where((d) {
          if (_scope == 'custom' && d['readonly'] == true) return false;
          if (_scope == 'builtin' && d['readonly'] != true) return false;
          if (q.isEmpty) return true;
          return '${d['title'] ?? ''} ${d['name'] ?? ''} ${d['filename'] ?? ''} ${d['entries'] ?? ''}'
              .toLowerCase()
              .contains(q);
        }).toList();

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
                          title: l10n.t('nav.decks'),
                          actions: Wrap(
                            spacing: 8,
                            children: [
                              V2Button(
                                size: V2ButtonSize.sm,
                                icon: LucideIcons.plus,
                                label: '新建牌堆',
                                onPressed:
                                    _busy ? null : _openCreateDeckSubPage,
                              ),
                              V2Button(
                                variant: V2ButtonVariant.outline,
                                size: V2ButtonSize.sm,
                                icon: LucideIcons.upload,
                                label: '导入',
                                onPressed: _busy ? null : _importDeckFile,
                              ),
                              V2Button(
                                variant: V2ButtonVariant.outline,
                                size: V2ButtonSize.sm,
                                icon: LucideIcons.refreshCw,
                                label: '重载',
                                onPressed: _busy ? null : _reloadDecks,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        StudioFilterToolbar(
                          tabs: StudioSegmentedControl<String>(
                            value: _scope,
                            options: [
                              V2SelectOption(
                                value: 'all',
                                label: '全部 (${_decks.length})',
                              ),
                              V2SelectOption(
                                value: 'custom',
                                label:
                                    '自定义 (${_decks.where((d) => d['readonly'] != true).length})',
                              ),
                              V2SelectOption(
                                value: 'builtin',
                                label:
                                    '内置 (${_decks.where((d) => d['readonly'] == true).length})',
                              ),
                            ],
                            onChanged: (v) => setState(() => _scope = v),
                          ),
                          search: StudioSearchField(
                            controller: _searchCtrl,
                            hintText: '搜索牌堆名称或词条',
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_loading)
                          const StudioDelayedSpinner()
                        else if (filtered.isEmpty)
                          V2EmptyState(
                            icon: LucideIcons.layers,
                            title: l10n.t('common.none'),
                          )
                        else
                          StudioGroupedSection(
                            children: [
                              for (final deck in filtered)
                                StudioGroupedRow(
                                  leading: Icon(
                                    LucideIcons.layers,
                                    size: 17,
                                    color: tokens.primary,
                                  ),
                                  title: deck['title']?.toString() ??
                                      deck['name']?.toString() ??
                                      deck['filename']?.toString() ??
                                      '—',
                                  subtitle: _deckSubtitle(deck),
                                  badge: deck['readonly'] == true
                                      ? const V2Badge(
                                          label: '内置',
                                          variant: V2BadgeVariant.neutral,
                                        )
                                      : const V2Badge(
                                          label: '自定义',
                                          variant: V2BadgeVariant.primary,
                                        ),
                                  showChevron: true,
                                  onTap: () => _openDeckDetail(deck),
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

// ============================================================================
// Shared Drill-Down Sub-Page Views for Modules, Rules & Decks
// ============================================================================

class _JsonRemoteEditorSubPage extends StatefulWidget {
  const _JsonRemoteEditorSubPage({
    required this.loadFn,
    this.saveFn,
    this.readOnly = false,
    this.validateJson = false,
    this.saveLabel = '保存',
  });

  final Future<String> Function() loadFn;
  final Future<void> Function(String text)? saveFn;
  final bool readOnly;
  final bool validateJson;
  final String saveLabel;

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
          _error = '读取失败：$e';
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
        showExtToast(context, 'JSON 语法错误：$e');
        return;
      }
    }
    setState(() => _saving = true);
    try {
      await widget.saveFn!(_ctrl.text);
      if (mounted) showExtToast(context, '已保存');
    } catch (e) {
      if (mounted) showExtToast(context, '保存失败：$e');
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
          title: widget.readOnly ? '只读源码预览' : '源码编辑',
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
            label: _saving ? '保存中…' : widget.saveLabel,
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
          _pretty = '读取存储失败：$e';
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
          title: '持久化数据快照',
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
              title: '清空此插件持久化存储',
              destructive: true,
              onTap: () async {
                await context.read<AppState>().api.postJson(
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
  final TextEditingController _ctrl =
      TextEditingController(text: '.ra 侦查 60');
  String? _output;
  bool _running = false;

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
      final res = await context.read<AppState>().api.postJson(
        '/api/rules/test',
        body: {'file': widget.file, 'input': cmd, 'text': cmd},
      );
      if (mounted) {
        setState(
          () => _output = const JsonEncoder.withIndent('  ').convert(res),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _output = '测试失败：$e');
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
          title: '测试指令输入',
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
                      decoration: const InputDecoration(
                        hintText: '输入指令，如 .ra 侦查 60',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _run(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.sm,
                    icon: LucideIcons.play,
                    label: _running ? '运行中…' : '执行测试',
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
            title: '响应结果',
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
      if (mounted) showExtToast(context, '抽牌测试失败：$e');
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
          title: '牌堆信息',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.layers, size: 18, color: tokens.primary),
              title: '${d['title'] ?? d['name'] ?? d['filename'] ?? '—'}',
              subtitle: d['filename']?.toString(),
              badge: readonly
                  ? const V2Badge(label: '内置', variant: V2BadgeVariant.neutral)
                  : const V2Badge(label: '自定义', variant: V2BadgeVariant.primary),
            ),
            StudioGroupedRow(
              title: '包含词条数',
              value: '${entries.length} 个',
              valueMono: true,
            ),
          ],
        ),
        if (entries.isNotEmpty) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: '抽牌试抽 (.draw)',
            footer: '点击任意词条标签即可实时模拟抽牌效果。',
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
          title: '文件与操作',
          children: [
            if (widget.onOpenJson != null)
              StudioGroupedRow(
                leading:
                    Icon(LucideIcons.fileCode2, size: 18, color: iconInk),
                title: readonly ? '查看牌堆 JSON 源码' : '编辑牌堆 JSON 源码',
                showChevron: true,
                onTap: widget.onOpenJson,
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.download, size: 18, color: iconInk),
              title: '导出牌堆文件 (.json)',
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
                title: '复制为可编辑自定义牌堆',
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
                title: '删除此牌堆',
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
      showExtToast(context, '请输入牌堆名称');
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
      if (mounted) showExtToast(context, '创建失败：$e');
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
          title: '牌堆定义',
          footer: '创建后可在牌堆详情页内继续编辑完整 JSON 权重与嵌套抽取语法。',
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '牌堆名称',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(hintText: '例如：今日运势'),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '牌堆条目（每行一张牌）',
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
                    decoration: const InputDecoration(
                      hintText: '大吉：今天骰运爆棚！\n中吉：稳扎稳打\n小凶：小心大失败…',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving ? '创建中…' : '创建牌堆',
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}
