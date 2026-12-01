import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/brand_icons.dart';
import '../../widgets/v2_ui.dart';
import 'groups_players_pages.dart';

/// Opens a clean QQ NT / AppFlowy desktop modal dialog (soft neutral canvas,
/// crisp white grouped cards, smooth fade+scale entry) for in-chat management
/// of group files, game logs, group plugins, AI memory, or full player profile.
Future<T?> showStudioDesktopModal<T>(
  BuildContext context, {
  required String title,
  String? subtitle,
  Widget? leading,
  double maxWidth = 680,
  double maxHeight = 640,
  Widget? headerTrailing,
  required Widget child,
}) {
  final tokens = AppTokens.of(context);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final canvasBg = StudioGroupedStyleScope.canvasColor(context);

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss modal',
    barrierColor: Colors.black.withValues(alpha: isDark ? 0.56 : 0.34),
    transitionDuration: const Duration(milliseconds: 170),
    pageBuilder: (dialogCtx, _, _) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxWidth,
              maxHeight: maxHeight,
            ),
            child: Material(
              color: Colors.transparent,
              child: Container(
                decoration: BoxDecoration(
                  color: canvasBg,
                  borderRadius: BorderRadius.circular(tokens.r(16)),
                  border: Border.all(
                    color: isDark ? const Color(0xFF282C38) : tokens.hairline,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color:
                          Colors.black.withValues(alpha: isDark ? 0.52 : 0.16),
                      blurRadius: 34,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: StudioGroupedStyleScope(
                  groupedSheet: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        color: StudioGroupedStyleScope.cardColor(dialogCtx),
                        padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
                        child: Row(
                          children: [
                            if (leading != null) ...[
                              leading,
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.foreground,
                                    ),
                                  ),
                                  if (subtitle != null &&
                                      subtitle.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: tokens.mutedForeground,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (headerTrailing != null) ...[
                              headerTrailing,
                              const SizedBox(width: 6),
                            ],
                            V2Button(
                              variant: V2ButtonVariant.ghost,
                              size: V2ButtonSize.icon,
                              icon: LucideIcons.x,
                              onPressed: () => Navigator.of(dialogCtx).pop(),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: tokens.hairline),
                      Expanded(child: child),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (_, anim, _, dialogChild) {
      final curved = CurvedAnimation(
        parent: anim,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: dialogChild,
        ),
      );
    },
  );
}

// ============================================================================
// 1. Reusable Group Feature Panels (shared by Groups 2nd-level & Chat!)
// ============================================================================

/// Full per-group plugins manager (`GET /api/groups/plugins` + `POST /api/groups/plugins/toggle`).
class GroupPluginsManagerView extends StatefulWidget {
  const GroupPluginsManagerView({
    super.key,
    required this.platform,
    required this.groupId,
    this.adapterId = '',
    this.padding = const EdgeInsets.all(16),
  });

  final String platform;
  final String groupId;
  final String adapterId;
  final EdgeInsetsGeometry padding;

  @override
  State<GroupPluginsManagerView> createState() =>
      _GroupPluginsManagerViewState();
}

class _GroupPluginsManagerViewState extends State<GroupPluginsManagerView> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _plugins = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final q = Uri(
        queryParameters: {
          'platform': widget.platform,
          'group': widget.groupId,
          if (widget.adapterId.isNotEmpty) 'adapterId': widget.adapterId,
        },
      ).query;
      final raw = await context
          .read<AppState>()
          .api
          .getJson('/api/groups/plugins?$q');
      if (!mounted) return;
      setState(() {
        _plugins = extractDataMaps(raw, ['plugins', 'items']);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggle(Map<String, dynamic> p, bool on) async {
    final id = '${p['id'] ?? p['name'] ?? ''}';
    if (id.isEmpty) return;
    final prev = List<Map<String, dynamic>>.from(_plugins);
    setState(() {
      _plugins = _plugins
          .map(
            (e) => '${e['id'] ?? e['name']}' == id
                ? {...e, 'enabledInGroup': on, 'enabled': on}
                : e,
          )
          .toList();
    });
    try {
      await context.read<AppState>().api.postJson(
        '/api/groups/plugins/toggle',
        body: {
          'platform': widget.platform,
          'group': widget.groupId,
          'adapterId': widget.adapterId,
          'pluginId': id,
          'enabled': on,
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() => _plugins = prev);
        showDataToast(context, '切换插件失败：$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _plugins.where((p) {
      if (q.isEmpty) return true;
      return '${p['name'] ?? ''} ${p['id'] ?? ''} ${p['kind'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();
    final offCount = _plugins
        .where((p) => p['enabledInGroup'] == false || p['enabled'] == false)
        .length;

    return ListView(
      padding: widget.padding,
      children: [
        StudioFilterToolbar(
          search: StudioSearchField(
            controller: _searchCtrl,
            hintText: '搜索插件名称或 ID',
            onChanged: (_) => setState(() {}),
          ),
          trailing: [
            V2Badge(
              label: offCount > 0 ? '已停用 $offCount' : '共 ${_plugins.length} 项',
              variant: offCount > 0
                  ? V2BadgeVariant.warning
                  : V2BadgeVariant.neutral,
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (filtered.isEmpty)
          const V2EmptyState(
            icon: LucideIcons.puzzle,
            title: '暂无可配置的群插件',
            description: '在「扩展管理」启用 JS 或 Lua 插件后，可在此按群单独启停。',
          )
        else
          StudioGroupedSection(
            children: [
              for (final p in filtered)
                StudioGroupedRow(
                  leading: Icon(
                    p['kind'] == 'lua' ? LucideIcons.moon : LucideIcons.puzzle,
                    size: 17,
                    color: p['kind'] == 'lua' ? tokens.info : tokens.warning,
                  ),
                  title: '${p['name'] ?? p['id'] ?? 'Plugin'}',
                  subtitle: '${p['id'] ?? ''}',
                  badge: p['enabledGlobal'] == false
                      ? const V2Badge(
                          label: '全局已停用',
                          variant: V2BadgeVariant.neutral,
                        )
                      : null,
                  trailing: V2Switch(
                    value: p.containsKey('enabledInGroup')
                        ? p['enabledInGroup'] != false
                        : p['enabled'] != false,
                    onChanged: (v) => _toggle(p, v),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// Full per-group AI toggle + Memory viewer/cleaner (`/api/system/ai/memory`).
class GroupAiMemoryManagerView extends StatefulWidget {
  const GroupAiMemoryManagerView({
    super.key,
    required this.platform,
    required this.groupId,
    this.groupName = '',
    this.aiEnabled,
    this.onToggleAi,
    this.padding = const EdgeInsets.all(16),
  });

  final String platform;
  final String groupId;
  final String groupName;
  final bool? aiEnabled;
  final ValueChanged<bool>? onToggleAi;
  final EdgeInsetsGeometry padding;

  @override
  State<GroupAiMemoryManagerView> createState() =>
      _GroupAiMemoryManagerViewState();
}

class _GroupAiMemoryManagerViewState extends State<GroupAiMemoryManagerView> {
  List<Map<String, dynamic>> _summaries = const [];
  List<Map<String, dynamic>> _facts = const [];
  bool _loading = true;
  bool _clearing = false;
  late bool _aiOn;

  String get _scopeId => '${widget.platform}:${widget.groupId}';

  @override
  void initState() {
    super.initState();
    _aiOn = widget.aiEnabled ?? true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant GroupAiMemoryManagerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.aiEnabled != null && widget.aiEnabled != oldWidget.aiEnabled) {
      _aiOn = widget.aiEnabled!;
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final api = context.read<AppState>().api;
    final enc = Uri.encodeQueryComponent(_scopeId);
    try {
      final res = await Future.wait<dynamic>([
        api
            .getJson('/api/system/ai/memory?kind=summary&scope_id=$enc')
            .catchError((_) => const {}),
        api
            .getJson('/api/system/ai/memory?kind=fact&scope_id=$enc')
            .catchError((_) => const {}),
      ]);
      if (!mounted) return;
      setState(() {
        _summaries = extractDataMaps(res[0], ['items', 'memories']);
        _facts = extractDataMaps(res[1], ['items', 'memories']);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空本群 AI 记忆'),
        content: Text(
          '确定清空「${widget.groupName.isNotEmpty ? widget.groupName : widget.groupId}」的所有对话摘要与事实记忆？此操作不可恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await context.read<AppState>().api.deleteJson(
            '/api/system/ai/memory?scope_id=${Uri.encodeQueryComponent(_scopeId)}',
          );
      if (mounted) {
        setState(() {
          _summaries = const [];
          _facts = const [];
          _clearing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _clearing = false);
        showDataToast(context, '清空失败：$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final hasAny = _summaries.isNotEmpty || _facts.isNotEmpty;

    return ListView(
      padding: widget.padding,
      children: [
        if (widget.onToggleAi != null) ...[
          StudioGroupedSection(
            title: 'AI 对话开关',
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.sparkles,
                  size: 18,
                  color: tokens.primary,
                ),
                title: '本群启用 AI 对话',
                subtitle: '关闭后本群不再触发 AI 闲聊与工具调用',
                trailing: V2Switch(
                  value: _aiOn,
                  onChanged: (v) {
                    setState(() => _aiOn = v);
                    widget.onToggleAi?.call(v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (!hasAny)
          const V2EmptyState(
            icon: LucideIcons.brain,
            title: '本群暂无 AI 记忆',
            description: 'AI 在群内对话积累上下文摘要和长期事实后，会展示在此处。',
          )
        else ...[
          if (_summaries.isNotEmpty) ...[
            StudioGroupedSection(
              title: '对话摘要 (${_summaries.length})',
              children: [
                for (final s in _summaries)
                  StudioGroupedRow(
                    title: '${s['content'] ?? s['summary'] ?? ''}',
                    onTap: () {
                      Clipboard.setData(
                        ClipboardData(text: '${s['content'] ?? ''}'),
                      );
                      showDataToast(context, '已复制摘要');
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          if (_facts.isNotEmpty) ...[
            StudioGroupedSection(
              title: '长期事实 (${_facts.length})',
              children: [
                for (final f in _facts)
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.bookmark,
                      size: 15,
                      color: tokens.mutedForeground,
                    ),
                    title: '${f['content'] ?? f['fact'] ?? ''}',
                    onTap: () {
                      Clipboard.setData(
                        ClipboardData(text: '${f['content'] ?? ''}'),
                      );
                      showDataToast(context, '已复制条目');
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.trash2,
                  size: 17,
                  color: tokens.destructive,
                ),
                title: _clearing ? '正在清空…' : '清空本群全部 AI 记忆',
                destructive: true,
                onTap: _clearing ? null : _clear,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Full per-group TRPG Logs manager (`/api/logs?groupId=...` with TXT/CSV/HTML preview, download, upload, delete).
class GroupLogsManagerView extends StatefulWidget {
  const GroupLogsManagerView({
    super.key,
    required this.groupId,
    this.padding = const EdgeInsets.all(16),
  });

  final String groupId;
  final EdgeInsetsGeometry padding;

  @override
  State<GroupLogsManagerView> createState() => _GroupLogsManagerViewState();
}

class _GroupLogsManagerViewState extends State<GroupLogsManagerView> {
  List<Map<String, dynamic>> _logs = const [];
  bool _loading = true;
  Map<String, dynamic>? _preview;
  String _previewFmt = 'txt';
  String _previewText = '';
  bool _loadingPreview = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final raw = await context.read<AppState>().api.getJson(
            '/api/logs?groupId=${Uri.encodeQueryComponent(widget.groupId)}&pageSize=50',
          );
      if (!mounted) return;
      setState(() {
        _logs = extractDataMaps(raw, ['logs', 'items']);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openPreview(Map<String, dynamic> item, {String fmt = 'txt'}) async {
    final id = '${item['id'] ?? ''}';
    if (id.isEmpty) return;
    setState(() {
      _preview = item;
      _previewFmt = fmt;
      _loadingPreview = true;
    });
    try {
      final text = await context.read<AppState>().api.getText(
            '/api/logs/${Uri.encodeComponent(id)}/export?format=$fmt',
          );
      if (mounted) {
        setState(() {
          _previewText = text;
          _loadingPreview = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _previewText = '加载导出内容失败：$e';
          _loadingPreview = false;
        });
      }
    }
  }

  Future<void> _upload(Map<String, dynamic> item) async {
    final id = '${item['id'] ?? ''}';
    if (id.isEmpty) return;
    try {
      final res = await context
          .read<AppState>()
          .api
          .postJson('/api/logs/${Uri.encodeComponent(id)}/upload');
      if (!mounted) return;
      final url = res is Map ? res['url']?.toString() : null;
      if (url != null && url.isNotEmpty) {
        await Clipboard.setData(ClipboardData(text: url));
        if (mounted) showDataToast(context, '已上传并复制链接：$url');
      } else {
        showDataToast(context, '已上传到日志站');
      }
    } catch (e) {
      if (mounted) showDataToast(context, '上传失败：$e');
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final id = '${item['id'] ?? ''}';
    if (id.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除跑团记录'),
        content: Text('确定删除「${item['name'] ?? '#$id'}」？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context
          .read<AppState>()
          .api
          .deleteJson('/api/logs/${Uri.encodeComponent(id)}');
      if (_preview != null && '${_preview!['id']}' == id) {
        setState(() => _preview = null);
      }
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, '删除失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return ListView(
      padding: widget.padding,
      children: [
        if (_preview != null) ...[
          V2Card(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioFilterToolbar(
                  tabs: StudioSegmentedControl<String>(
                    value: _previewFmt,
                    options: const [
                      V2SelectOption(value: 'txt', label: 'TXT'),
                      V2SelectOption(value: 'csv', label: 'CSV'),
                      V2SelectOption(value: 'html', label: 'HTML'),
                    ],
                    onChanged: (f) => _openPreview(_preview!, fmt: f),
                  ),
                  trailing: [
                    V2Button(
                      variant: V2ButtonVariant.outline,
                      size: V2ButtonSize.md,
                      icon: LucideIcons.download,
                      label: '保存',
                      onPressed: _loadingPreview || _previewText.isEmpty
                          ? null
                          : () => saveDownloadedBytes(
                                context,
                                filename:
                                    '${_preview!['name'] ?? 'log'}.$_previewFmt',
                                bytes: utf8.encode(_previewText),
                              ),
                    ),
                    V2Button(
                      variant: V2ButtonVariant.ghost,
                      size: V2ButtonSize.icon,
                      icon: LucideIcons.x,
                      onPressed: () => setState(() => _preview = null),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  constraints: const BoxConstraints(maxHeight: 240),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: StudioGroupedStyleScope.canvasColor(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: _loadingPreview
                      ? const Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : SingleChildScrollView(
                          child: SelectableText(
                            _previewText.isEmpty
                                ? '（空记录）'
                                : (_previewText.length > 18000
                                    ? '${_previewText.substring(0, 18000)}\n…（内容过长，请保存查看完整文件）'
                                    : _previewText),
                            style: TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              height: 1.5,
                              color: tokens.foreground,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (_logs.isEmpty)
          const V2EmptyState(
            icon: LucideIcons.scrollText,
            title: '本群暂无跑团记录',
            description: '在群内使用 .log new / .log on 开始记录后，可在此导出或上传。',
          )
        else
          StudioGroupedSection(
            title: '本群跑团记录 (${_logs.length})',
            children: [
              for (final lg in _logs)
                StudioGroupedRow(
                  leading: Icon(
                    LucideIcons.scrollText,
                    size: 17,
                    color: tokens.primary,
                  ),
                  title: '${lg['name'] ?? '#${lg['id']}'}',
                  subtitle: [
                    '${lg['count'] ?? lg['messageCount'] ?? 0} 条消息',
                    if ('${lg['gmId'] ?? ''}'.isNotEmpty) '创建者 ${lg['gmId']}',
                    if ('${lg['lastAt'] ?? lg['updatedAt'] ?? ''}'.isNotEmpty)
                      '${lg['lastAt'] ?? lg['updatedAt']}',
                  ].join(' · '),
                  badge: lg['status'] == 1 || lg['active'] == true
                      ? const V2Badge(
                          label: '记录中',
                          variant: V2BadgeVariant.success,
                          dot: true,
                        )
                      : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.cloudUpload,
                        tooltip: '上传日志站',
                        onPressed: () => _upload(lg),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: '删除记录',
                        onPressed: () => _delete(lg),
                      ),
                    ],
                  ),
                  onTap: () => _openPreview(lg),
                ),
            ],
          ),
      ],
    );
  }
}

/// Full per-group Files manager (`/api/groups/{p}/{gid}/files`, upload & download).
class GroupFilesManagerView extends StatefulWidget {
  const GroupFilesManagerView({
    super.key,
    required this.platform,
    required this.groupId,
    this.padding = const EdgeInsets.all(16),
  });

  final String platform;
  final String groupId;
  final EdgeInsetsGeometry padding;

  @override
  State<GroupFilesManagerView> createState() => _GroupFilesManagerViewState();
}

class _GroupFilesManagerViewState extends State<GroupFilesManagerView> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _files = const [];
  bool _loading = true;
  bool _uploading = false;

  String get _base =>
      '/api/groups/${Uri.encodeComponent(widget.platform)}/${Uri.encodeComponent(widget.groupId)}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final raw = await context.read<AppState>().api.getJson('$_base/files');
      if (!mounted) return;
      setState(() {
        _files = extractDataMaps(raw, ['files', 'items']);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _upload() async {
    final picked = await pickLocalFile(context, title: '上传群文件');
    if (picked == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final b64 = base64Encode(picked.bytes);
      await context.read<AppState>().api.postJson(
        '$_base/file-upload',
        body: {
          'name': picked.name,
          'content': 'data:application/octet-stream;base64,$b64',
        },
      );
      if (mounted) showDataToast(context, '已提交上传：${picked.name}');
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, '上传失败：$e');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _download(Map<String, dynamic> f) async {
    final fid = '${f['fileId'] ?? f['file_id'] ?? f['id'] ?? ''}';
    final busid = '${f['busid'] ?? f['busId'] ?? ''}';
    final name = '${f['name'] ?? f['fileName'] ?? 'file'}';
    if (fid.isEmpty) return;
    try {
      final bytes = await context.read<AppState>().api.getBytes(
            '$_base/file-download?file_id=${Uri.encodeQueryComponent(fid)}&busid=${Uri.encodeQueryComponent(busid)}&name=${Uri.encodeQueryComponent(name)}',
          );
      if (mounted) {
        await saveDownloadedBytes(context, filename: name, bytes: bytes);
      }
    } catch (e) {
      if (mounted) showDataToast(context, '下载失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _files.where((f) {
      if (q.isEmpty) return true;
      return '${f['name'] ?? f['fileName'] ?? ''}'.toLowerCase().contains(q);
    }).toList();

    return ListView(
      padding: widget.padding,
      children: [
        StudioFilterToolbar(
          search: StudioSearchField(
            controller: _searchCtrl,
            hintText: '搜索群文件名',
            onChanged: (_) => setState(() {}),
          ),
          trailing: [
            V2Button(
              size: V2ButtonSize.md,
              icon: LucideIcons.upload,
              label: _uploading ? '上传中…' : '上传群文件',
              onPressed: _uploading ? null : _upload,
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (filtered.isEmpty)
          const V2EmptyState(
            icon: LucideIcons.folderOpen,
            title: '暂无群文件',
            description: '支持在当前群直接上传或下载群文件。',
          )
        else
          StudioGroupedSection(
            title: '群文件 (${filtered.length})',
            children: [
              for (final f in filtered)
                StudioGroupedRow(
                  leading: Icon(
                    LucideIcons.fileText,
                    size: 17,
                    color: tokens.primary,
                  ),
                  title: '${f['name'] ?? f['fileName'] ?? '未命名文件'}',
                  subtitle: [
                    if (f['size'] != null) formatByteSize(f['size'] as num?),
                    if ('${f['uploaderName'] ?? f['uploader'] ?? ''}'.isNotEmpty)
                      '上传者 ${f['uploaderName'] ?? f['uploader']}',
                  ].join(' · '),
                  trailing: V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: LucideIcons.download,
                    tooltip: '下载',
                    onPressed: () => _download(f),
                  ),
                  onTap: () => _download(f),
                ),
            ],
          ),
      ],
    );
  }
}

/// Full searchable Group Members manager with real `POST /member-action` support
/// AND direct drill-down into [PlayerDetailView] for any member!
class GroupMembersManagerView extends StatefulWidget {
  const GroupMembersManagerView({
    super.key,
    required this.platform,
    required this.groupId,
    this.adapterId = '',
    this.endpointId = '',
    this.onOpenPlayer,
    this.onSendDm,
    this.padding = const EdgeInsets.all(16),
  });

  final String platform;
  final String groupId;
  final String adapterId;
  final String endpointId;
  final void Function(Map<String, dynamic> member)? onOpenPlayer;
  final void Function(Map<String, dynamic> member)? onSendDm;
  final EdgeInsetsGeometry padding;

  @override
  State<GroupMembersManagerView> createState() =>
      _GroupMembersManagerViewState();
}

class _GroupMembersManagerViewState extends State<GroupMembersManagerView> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _members = const [];
  String _botRole = '';
  bool _loading = true;

  String get _base =>
      '/api/groups/${Uri.encodeComponent(widget.platform)}/${Uri.encodeComponent(widget.groupId)}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final q = Uri(
        queryParameters: {
          if (widget.adapterId.isNotEmpty) 'adapterId': widget.adapterId,
          if (widget.endpointId.isNotEmpty) 'endpointId': widget.endpointId,
        },
      ).query;
      final raw = await context
          .read<AppState>()
          .api
          .getJson('$_base/members${q.isNotEmpty ? '?$q' : ''}');
      if (!mounted) return;
      final list = extractDataMaps(raw, ['members', 'items']);
      list.sort((a, b) {
        int rank(String? r) => r == 'owner' ? 0 : (r == 'admin' ? 1 : 2);
        return rank(a['role']?.toString())
            .compareTo(rank(b['role']?.toString()));
      });
      setState(() {
        _members = list;
        _botRole = raw is Map ? '${raw['botRole'] ?? ''}' : '';
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _memberAction(
    Map<String, dynamic> m,
    String action, {
    Map<String, dynamic> extra = const {},
  }) async {
    final uid = '${m['userId'] ?? m['id'] ?? ''}';
    if (uid.isEmpty) return;
    try {
      await context.read<AppState>().api.postJson(
        '$_base/member-action',
        body: {
          'userId': uid,
          'action': action,
          'adapterId': widget.adapterId,
          'endpointId': widget.endpointId,
          ...extra,
        },
      );
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, '操作失败：$e');
    }
  }

  Future<void> _openMemberMenu(
    BuildContext anchorCtx,
    Map<String, dynamic> m,
  ) async {
    final canManage = _botRole == 'owner' || _botRole == 'admin';
    final isOwner = m['role'] == 'owner';
    final choice = await showStudioPopoverMenu<String>(
      context: anchorCtx,
      alignRight: true,
      minWidth: 168,
      entries: [
        const StudioPopoverItem(
          value: 'profile',
          label: '查看玩家资料与人物卡',
          icon: LucideIcons.userCog,
        ),
        if (widget.onSendDm != null)
          const StudioPopoverItem(
            value: 'dm',
            label: '发送私聊消息',
            icon: LucideIcons.messageCircle,
          ),
        const StudioPopoverItem(
          value: 'poke',
          label: '戳一戳',
          icon: LucideIcons.hand,
        ),
        if (canManage && !isOwner) ...[
          const StudioPopoverDivider(),
          const StudioPopoverItem(
            value: 'card',
            label: '修改群名片',
            icon: LucideIcons.pencil,
          ),
          const StudioPopoverItem(
            value: 'ban',
            label: '禁言 10 分钟',
            icon: LucideIcons.volumeX,
          ),
          const StudioPopoverItem(
            value: 'unban',
            label: '解除禁言',
            icon: LucideIcons.volume2,
          ),
          const StudioPopoverItem(
            value: 'kick',
            label: '移出群聊',
            icon: LucideIcons.userMinus,
            destructive: true,
          ),
        ],
      ],
    );
    if (choice == null || !mounted) return;
    final uid = '${m['userId'] ?? m['id'] ?? ''}';
    if (choice == 'profile') {
      if (widget.onOpenPlayer != null) {
        widget.onOpenPlayer!(m);
      } else {
        await showStudioDesktopModal<void>(
          context,
          title: '${m['card'] ?? ''}'.isNotEmpty
              ? '${m['card']}'
              : '${m['nickname'] ?? uid}',
          subtitle: '$uid · ${platformDisplayName(widget.platform)}',
          leading: PlatformSvgIcon(platform: widget.platform, size: 18),
          child: PlayerDetailView(
            platform: widget.platform,
            userId: uid,
            initialData: m,
          ),
        );
      }
    } else if (choice == 'dm') {
      widget.onSendDm?.call(m);
    } else if (choice == 'poke') {
      try {
        await context
            .read<AppState>()
            .api
            .postJson('$_base/poke', body: {'userId': uid});
        if (mounted) showDataToast(context, '已戳一戳');
      } catch (e) {
        if (mounted) showDataToast(context, '操作失败：$e');
      }
    } else if (choice == 'card') {
      final next = await showStudioInputDialog(
        context,
        title: '修改群名片',
        fieldLabel: '群名片',
        initialValue: '${m['card'] ?? m['nickname'] ?? ''}',
        cancelLabel: '取消',
        confirmLabel: '保存',
      );
      if (next != null) {
        await _memberAction(m, 'card', extra: {'card': next});
      }
    } else if (choice == 'ban') {
      await _memberAction(m, 'ban', extra: {'duration': 600});
    } else if (choice == 'unban') {
      await _memberAction(m, 'unban');
    } else if (choice == 'kick') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('移出群聊'),
          content: Text(
            '确定将「${m['card'] ?? m['nickname'] ?? uid}」移出本群？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('移出'),
            ),
          ],
        ),
      );
      if (ok == true) await _memberAction(m, 'kick');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _members.where((m) {
      if (q.isEmpty) return true;
      return '${m['card'] ?? ''} ${m['nickname'] ?? ''} ${m['userId'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return ListView(
      padding: widget.padding,
      children: [
        StudioFilterToolbar(
          search: StudioSearchField(
            controller: _searchCtrl,
            hintText: '搜索成员群名片、昵称或 ID',
            onChanged: (_) => setState(() {}),
          ),
          trailing: [
            V2Badge(
              label: '${filtered.length} 人',
              variant: V2BadgeVariant.neutral,
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (filtered.isEmpty)
          const V2EmptyState(
            icon: LucideIcons.users,
            title: '暂无群成员数据',
          )
        else
          StudioGroupedSection(
            children: [
              for (final m in filtered.take(150))
                Builder(
                  builder: (rowCtx) {
                    final displayName = '${m['card'] ?? ''}'.isNotEmpty
                        ? '${m['card']}'
                        : '${m['nickname'] ?? m['userId'] ?? ''}';
                    final role = '${m['role'] ?? ''}';
                    return StudioGroupedRow(
                      leading: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: tokens.primary.withValues(alpha: 0.10),
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          displayName.isNotEmpty
                              ? displayName.substring(0, 1).toUpperCase()
                              : '?',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.primary,
                          ),
                        ),
                      ),
                      title: displayName,
                      subtitle: '${m['userId'] ?? ''}',
                      badge: role == 'owner'
                          ? const V2Badge(
                              label: '群主',
                              variant: V2BadgeVariant.warning,
                            )
                          : (role == 'admin'
                              ? const V2Badge(
                                  label: '管理',
                                  variant: V2BadgeVariant.success,
                                )
                              : null),
                      trailing: V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.ellipsis,
                        tooltip: '成员操作',
                        onPressed: () => _openMemberMenu(rowCtx, m),
                      ),
                      onTap: () {
                        if (widget.onOpenPlayer != null) {
                          widget.onOpenPlayer!(m);
                        } else {
                          _openMemberMenu(rowCtx, m);
                        }
                      },
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }
}

// ============================================================================
// 2. Reusable Full Player Detail & Character Card Workspace
// ============================================================================

/// Full Player & Friend management view (Trust/Master, Favor, Character Cards
/// with full attribute editor + `.st` export, `.nn`/`.set` settings, Lua vars,
/// friend removal & record deletion). Reused identically in:
/// - Players 2nd-level page (`/players`)
/// - Chat Desktop Modal (from member right-click or private chat header)
/// - Chat Mobile sub-page (from member profile or private chat settings)
class PlayerDetailView extends StatefulWidget {
  const PlayerDetailView({
    super.key,
    required this.platform,
    required this.userId,
    this.initialData = const {},
    this.canDeleteFriend = false,
    this.showOpenChatButton = false,
    this.compactMenu = false,
    this.section,
    this.onOpenSection,
    this.onOpenChat,
    this.onDeleted,
    this.onChanged,
    this.padding = const EdgeInsets.all(16),
  });

  final String platform;
  final String userId;
  final Map<String, dynamic> initialData;
  final bool canDeleteFriend;
  final bool showOpenChatButton;

  /// When `true` (e.g. inside narrow Chat Settings overlay or mobile sheet),
  /// replaces cramped horizontal segmented tabs with clean QQ NT multi-level
  /// grouped menu rows (`人物卡 >`, `玩家偏好 >`, `插件与 Lua 数据 >`) that push
  /// sub-pages via [onOpenSection].
  final bool compactMenu;

  /// Optional dedicated sub-page section (`cards` | `settings` | `lua`) used
  /// together with [compactMenu] to render a pushed sub-page directly.
  final String? section;
  final ValueChanged<String>? onOpenSection;
  final VoidCallback? onOpenChat;
  final VoidCallback? onDeleted;
  final VoidCallback? onChanged;
  final EdgeInsetsGeometry padding;

  @override
  State<PlayerDetailView> createState() => _PlayerDetailViewState();
}

class _PlayerDetailViewState extends State<PlayerDetailView> {
  String _tab = 'overview'; // overview | cards | settings | lua
  Map<String, dynamic> _detail = const {};
  bool _loading = true;
  bool _saving = false;

  String get _base =>
      '/api/players/${Uri.encodeComponent(widget.platform)}/${Uri.encodeComponent(widget.userId)}';

  @override
  void initState() {
    super.initState();
    _detail = Map<String, dynamic>.from(widget.initialData);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final raw = await context.read<AppState>().api.getJson('$_base/detail');
      if (!mounted) return;
      setState(() {
        if (raw is Map<String, dynamic>) {
          _detail = {...widget.initialData, ...raw};
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  int get _trust =>
      (_detail['trustLevel'] as num?)?.toInt() ??
      (_detail['trust'] as num?)?.toInt() ??
      0;

  int get _favor => (_detail['favor'] as num?)?.toInt() ?? 0;

  String get _nickname {
    final n = _detail['nickname']?.toString().trim() ?? '';
    final c = _detail['card']?.toString().trim() ?? '';
    if (n.isNotEmpty) return n;
    if (c.isNotEmpty) return c;
    return widget.userId;
  }

  List<Map<String, dynamic>> get _cards {
    final raw = _detail['cards'];
    if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
    return const [];
  }

  List<Map<String, dynamic>> get _settingsList {
    final raw = _detail['settings'];
    if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
    if (raw is Map) {
      return raw.entries
          .map((e) => {'key': '${e.key}', 'value': '${e.value}'})
          .toList();
    }
    return const [];
  }

  List<Map<String, dynamic>> get _luaVarsList {
    final raw = _detail['luaVars'];
    if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
    if (raw is Map) {
      return raw.entries
          .map((e) => {'key': '${e.key}', 'value': '${e.value}'})
          .toList();
    }
    return const [];
  }

  List<Map<String, dynamic>> get _luaCardsList {
    final raw = _detail['luaCards'];
    if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
    return const [];
  }

  Future<void> _updateMeta({int? trustLevel, int? favor}) async {
    setState(() => _saving = true);
    try {
      await context.read<AppState>().api.putJson(
        _base,
        body: {
          'trustLevel': ?trustLevel,
          'trust': ?trustLevel,
          'favor': ?favor,
        },
      );
      if (mounted) {
        setState(() {
          if (trustLevel != null) {
            _detail = {..._detail, 'trustLevel': trustLevel, 'trust': trustLevel};
          }
          if (favor != null) {
            _detail = {..._detail, 'favor': favor};
          }
        });
        widget.onChanged?.call();
      }
    } catch (e) {
      if (mounted) showDataToast(context, '保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editCardAttrs(Map<String, dynamic> card) async {
    final cardName = '${card['name'] ?? ''}';
    final attrs = card['attrs'] is Map
        ? Map<String, dynamic>.from(card['attrs'] as Map)
        : <String, dynamic>{};
    final visibleEntries = attrs.entries
        .where((e) => !e.key.startsWith('__'))
        .toList();
    final initial =
        visibleEntries.map((e) => '${e.key}: ${e.value}').join('\n');

    final vals = await showStudioFormDialog(
      context,
      title: '编辑人物卡 · ${cardName.isEmpty ? '默认人物卡' : cardName}',
      description: '每行一项属性，格式：属性名: 数值或表达式（如 力量: 70）',
      fields: [
        StudioFormFieldSpec(
          key: 'attrs',
          label: '人物卡属性',
          initialValue: initial,
          monospace: true,
          maxLines: 10,
          autofocus: true,
        ),
      ],
      cancelLabel: '取消',
      confirmLabel: '保存修改',
    );
    if (vals == null || !mounted) return;

    final nextMap = <String, dynamic>{};
    for (final rawLine in (vals['attrs'] ?? '').split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final colonIdx = line.contains(':') ? line.indexOf(':') : line.indexOf('：');
      if (colonIdx <= 0) continue;
      final k = line.substring(0, colonIdx).trim();
      final vRaw = line.substring(colonIdx + 1).trim();
      if (k.isEmpty) continue;
      nextMap[k] = int.tryParse(vRaw) ?? double.tryParse(vRaw) ?? vRaw;
    }

    setState(() => _saving = true);
    final api = context.read<AppState>().api;
    try {
      for (final entry in nextMap.entries) {
        if (attrs[entry.key] != entry.value) {
          await api.postJson(
            '$_base/card-attr',
            body: {
              'card': cardName,
              'attr': entry.key,
              'value': entry.value,
            },
          );
        }
      }
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) showDataToast(context, '保存人物卡失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteCard(Map<String, dynamic> card) async {
    final name = '${card['name'] ?? ''}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除人物卡'),
        content: Text('确定删除「${name.isEmpty ? '默认人物卡' : name}」？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context
          .read<AppState>()
          .api
          .postJson('$_base/card-del', body: {'card': name});
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) showDataToast(context, '删除人物卡失败：$e');
    }
  }

  Future<void> _editSetting(Map<String, dynamic> s) async {
    final id = s['id'];
    final key = '${s['key'] ?? s['scope'] ?? '设置'}';
    final next = await showStudioInputDialog(
      context,
      title: '编辑玩家设置 · $key',
      fieldLabel: '值',
      initialValue: '${s['value'] ?? ''}',
      cancelLabel: '取消',
      confirmLabel: '保存',
    );
    if (next == null || !mounted || id == null) return;
    try {
      await context.read<AppState>().api.postJson(
        '$_base/setting',
        body: {'id': id, 'value': next},
      );
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, '保存失败：$e');
    }
  }

  Future<void> _editLuaVar(Map<String, dynamic> v) async {
    final key = '${v['key'] ?? ''}';
    if (key.isEmpty) return;
    final next = await showStudioInputDialog(
      context,
      title: '编辑 Lua 变量 · $key',
      fieldLabel: '变量值',
      initialValue: '${v['value'] ?? ''}',
      monospace: true,
      cancelLabel: '取消',
      confirmLabel: '保存',
    );
    if (next == null || !mounted) return;
    try {
      await context.read<AppState>().api.postJson(
        '$_base/luavar',
        body: {'key': key, 'value': next},
      );
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, '保存失败：$e');
    }
  }

  Future<void> _deleteFriendOrRecord({required bool deleteFriend}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(deleteFriend ? '删除平台好友' : '删除玩家本地记录'),
        content: Text(
          deleteFriend
              ? '确定将「$_nickname」从平台好友列表移除？'
              : '确定删除「$_nickname」的本地记录与数据？此操作不可撤销。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      if (deleteFriend) {
        await context.read<AppState>().api.postJson('$_base/delete-friend');
        if (mounted) showDataToast(context, '已删除平台好友');
        widget.onChanged?.call();
      } else {
        await context.read<AppState>().api.deleteJson(_base);
        widget.onDeleted?.call();
      }
    } catch (e) {
      if (mounted) showDataToast(context, '操作失败：$e');
    }
  }

  String _trustLabel(int lv) => switch (lv) {
        >= 256 => '骰主 Master (256)',
        4 => '信任 T4',
        3 => '信任 T3',
        2 => '信任 T2',
        1 => '信任 T1',
        _ => '普通用户 (0)',
      };

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final cards = _cards;
    final settings = _settingsList;
    final luaVars = _luaVarsList;
    final luaCards = _luaCardsList;
    final cmdCount = _detail['cmdCount'] ?? _detail['commandCount'] ?? 0;

    // Dedicated sub-page mode (pushed from compactMenu rows)
    if (widget.section != null) {
      if (_loading) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      }
      return ListView(
        padding: widget.padding,
        children: [
          if (widget.section == 'cards')
            ..._buildCardsSection(tokens, cards)
          else if (widget.section == 'settings')
            ..._buildSettingsSection(settings)
          else
            ..._buildLuaSection(luaVars, luaCards),
        ],
      );
    }

    return ListView(
      padding: widget.padding,
      children: [
        // Hero Identity Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: StudioGroupedStyleScope.cardColor(context),
            borderRadius: BorderRadius.circular(tokens.r(12)),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: tokens.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  _nickname.isNotEmpty
                      ? _nickname.substring(0, 1).toUpperCase()
                      : '?',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: tokens.primary,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _nickname,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: tokens.foreground,
                            ),
                          ),
                        ),
                        if (_trust >= 256) ...[
                          const SizedBox(width: 8),
                          const V2Badge(
                            label: 'Master',
                            variant: V2BadgeVariant.info,
                          ),
                        ] else if (_trust > 0) ...[
                          const SizedBox(width: 8),
                          V2Badge(
                            label: 'T$_trust',
                            variant: V2BadgeVariant.success,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        PlatformSvgIcon(platform: widget.platform, size: 13),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${widget.userId} · 指令 $cmdCount · 好感 $_favor',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              color: tokens.mutedForeground,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              V2Button(
                variant: V2ButtonVariant.ghost,
                size: V2ButtonSize.icon,
                icon: LucideIcons.copy,
                tooltip: '复制用户 ID',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: widget.userId));
                  showDataToast(context, '已复制 ${widget.userId}');
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        if (!widget.compactMenu) ...[
          StudioSegmentedControl<String>(
            value: _tab,
            options: [
              const V2SelectOption(value: 'overview', label: '资料与权限'),
              V2SelectOption(value: 'cards', label: '人物卡 (${cards.length})'),
              V2SelectOption(
                value: 'settings',
                label: '设置 (${settings.length})',
              ),
              V2SelectOption(
                value: 'lua',
                label: '插件数据 (${luaVars.length + luaCards.length})',
              ),
            ],
            onChanged: (v) => setState(() => _tab = v),
          ),
          const SizedBox(height: 14),
        ],

        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(28),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (widget.compactMenu) ...[
          ..._buildOverviewSections(tokens, cmdCount),
          const SizedBox(height: 14),
          StudioGroupedSection(
            title: '玩家数据',
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.idCard,
                  size: 18,
                  color: tokens.foreground.withValues(alpha: 0.78),
                ),
                title: '人物卡',
                value: '${cards.length} 张',
                showChevron: true,
                onTap: () => widget.onOpenSection?.call('cards'),
              ),
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.slidersHorizontal,
                  size: 18,
                  color: tokens.foreground.withValues(alpha: 0.78),
                ),
                title: '玩家偏好 (.nn / .set)',
                value: '${settings.length} 项',
                showChevron: true,
                onTap: () => widget.onOpenSection?.call('settings'),
              ),
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.moon,
                  size: 18,
                  color: tokens.foreground.withValues(alpha: 0.78),
                ),
                title: '插件与 Lua 数据',
                value: '${luaVars.length + luaCards.length} 项',
                showChevron: true,
                onTap: () => widget.onOpenSection?.call('lua'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildActionSection(tokens),
        ] else if (_tab == 'overview') ...[
          ..._buildOverviewSections(tokens, cmdCount),
          const SizedBox(height: 14),
          _buildActionSection(tokens),
        ] else if (_tab == 'cards') ...[
          ..._buildCardsSection(tokens, cards),
        ] else if (_tab == 'settings') ...[
          ..._buildSettingsSection(settings),
        ] else ...[
          ..._buildLuaSection(luaVars, luaCards),
        ],
      ],
    );
  }

  List<Widget> _buildOverviewSections(AppTokens tokens, Object cmdCount) => [
        StudioGroupedSection(
          title: '权限与关系',
          children: [
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.shieldCheck,
                size: 18,
                color: tokens.foreground.withValues(alpha: 0.78),
              ),
              title: '信任等级',
              value: _trustLabel(_trust),
              showChevron: true,
              onTap: _saving
                  ? null
                  : () async {
                      final chosen = await showStudioPopoverMenu<int>(
                        context: context,
                        minWidth: 200,
                        entries: [
                          for (final lv in const [0, 1, 2, 3, 4, 256])
                            StudioPopoverItem<int>(
                              value: lv,
                              label: _trustLabel(lv),
                              selected: _trust == lv,
                            ),
                        ],
                      );
                      if (chosen != null) {
                        await _updateMeta(trustLevel: chosen);
                      }
                    },
            ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.heart,
                size: 18,
                color: tokens.foreground.withValues(alpha: 0.78),
              ),
              title: '好感度',
              value: '$_favor',
              valueMono: true,
              showChevron: true,
              onTap: _saving
                  ? null
                  : () async {
                      final v = await showStudioInputDialog(
                        context,
                        title: '修改好感度',
                        fieldLabel: '好感度数值',
                        initialValue: '$_favor',
                        keyboardType: TextInputType.number,
                        monospace: true,
                        cancelLabel: '取消',
                        confirmLabel: '保存',
                      );
                      final parsed = int.tryParse(v?.trim() ?? '');
                      if (parsed != null) {
                        await _updateMeta(favor: parsed);
                      }
                    },
            ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.terminal,
                size: 18,
                color: tokens.foreground.withValues(alpha: 0.78),
              ),
              title: '累计指令数',
              value: '$cmdCount',
              valueMono: true,
            ),
          ],
        ),
      ];

  Widget _buildActionSection(AppTokens tokens) => StudioGroupedSection(
        title: '操作',
        children: [
          if (widget.showOpenChatButton && widget.onOpenChat != null)
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.messageCircle,
                size: 18,
                color: tokens.primary,
              ),
              title: '打开私聊会话',
              titleColor: tokens.primary,
              showChevron: true,
              onTap: widget.onOpenChat,
            ),
          if (widget.canDeleteFriend)
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.userMinus,
                size: 18,
                color: tokens.destructive,
              ),
              title: '删除平台好友',
              destructive: true,
              onTap: () => _deleteFriendOrRecord(deleteFriend: true),
            ),
          StudioGroupedRow(
            leading: Icon(
              LucideIcons.trash2,
              size: 18,
              color: tokens.destructive,
            ),
            title: '删除本地玩家记录',
            destructive: true,
            onTap: () => _deleteFriendOrRecord(deleteFriend: false),
          ),
        ],
      );

  List<Widget> _buildCardsSection(
    AppTokens tokens,
    List<Map<String, dynamic>> cards,
  ) =>
      [
        if (cards.isEmpty)
          const V2EmptyState(
            icon: LucideIcons.idCard,
            title: '暂无人物卡',
            description: '玩家使用 .st 录入人物卡后，可在此直接查看、修改属性或导出 .st 指令。',
          )
        else
          StudioGroupedSection(
            title: '人物卡 (${cards.length})',
            children: [
              for (final c in cards)
                Builder(
                  builder: (_) {
                    final attrs = c['attrs'] is Map
                        ? (c['attrs'] as Map)
                            .entries
                            .where((e) => !'${e.key}'.startsWith('__'))
                            .toList()
                        : const <MapEntry>[];
                    final preview = attrs
                        .take(5)
                        .map((e) => '${e.key} ${e.value}')
                        .join(' · ');
                    return StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.idCard,
                        size: 18,
                        color: tokens.primary,
                      ),
                      title: '${c['name'] ?? ''}'.isEmpty
                          ? '默认人物卡'
                          : '${c['name']}',
                      subtitle: preview.isEmpty
                          ? '${attrs.length} 项属性'
                          : '$preview${attrs.length > 5 ? ' …（共 ${attrs.length} 项）' : ''}',
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          V2Button(
                            variant: V2ButtonVariant.ghost,
                            size: V2ButtonSize.icon,
                            icon: LucideIcons.copy,
                            tooltip: '复制 .st 导入指令',
                            onPressed: () {
                              final parts = <String>[];
                              for (final e in attrs) {
                                if (e.value is num) {
                                  parts.add('${e.key}${e.value}');
                                } else if ('${e.value}'.isNotEmpty) {
                                  parts.add('${e.key}=${e.value}');
                                }
                              }
                              final cmd = '.st ${parts.join(' ')}';
                              Clipboard.setData(ClipboardData(text: cmd));
                              showDataToast(context, '已复制 .st 导入指令');
                            },
                          ),
                          V2Button(
                            variant: V2ButtonVariant.ghost,
                            size: V2ButtonSize.icon,
                            destructiveText: true,
                            icon: LucideIcons.trash2,
                            tooltip: '删除人物卡',
                            onPressed: () => _deleteCard(c),
                          ),
                        ],
                      ),
                      onTap: () => _editCardAttrs(c),
                    );
                  },
                ),
            ],
          ),
      ];

  List<Widget> _buildSettingsSection(List<Map<String, dynamic>> settings) => [
        if (settings.isEmpty)
          const V2EmptyState(
            icon: LucideIcons.slidersHorizontal,
            title: '暂无玩家偏好设置',
            description: '使用 .nn / .set 设置的昵称与规则偏好会显示在此处。',
          )
        else
          StudioGroupedSection(
            title: '玩家偏好 (.nn / .set)',
            children: [
              for (final s in settings)
                StudioGroupedRow(
                  title: '${s['key'] ?? s['name'] ?? '#${s['id']}'}',
                  subtitle: '${s['scope'] ?? ''}'.isNotEmpty
                      ? '作用域：${s['scope']}'
                      : null,
                  value: '${s['value'] ?? ''}',
                  valueMono: true,
                  showChevron: s['id'] != null,
                  onTap: s['id'] != null ? () => _editSetting(s) : null,
                ),
            ],
          ),
      ];

  List<Widget> _buildLuaSection(
    List<Map<String, dynamic>> luaVars,
    List<Map<String, dynamic>> luaCards,
  ) =>
      [
        if (luaVars.isEmpty && luaCards.isEmpty)
          const V2EmptyState(
            icon: LucideIcons.moon,
            title: '暂无 Lua 扩展数据',
          )
        else ...[
          if (luaVars.isNotEmpty)
            StudioGroupedSection(
              title: 'Lua 扩展变量 (${luaVars.length})',
              children: [
                for (final v in luaVars)
                  StudioGroupedRow(
                    title: '${v['key'] ?? ''}',
                    value: '${v['value'] ?? ''}',
                    valueMono: true,
                    showChevron: true,
                    onTap: () => _editLuaVar(v),
                  ),
              ],
            ),
          if (luaVars.isNotEmpty && luaCards.isNotEmpty)
            const SizedBox(height: 14),
          if (luaCards.isNotEmpty)
            StudioGroupedSection(
              title: 'Lua 人物卡数据 (${luaCards.length})',
              children: [
                for (final lc in luaCards)
                  StudioGroupedRow(
                    title: '${lc['scope'] ?? 'default'}',
                    subtitle: '${lc['data'] ?? ''}',
                  ),
              ],
            ),
        ],
      ];
}
