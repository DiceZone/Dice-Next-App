import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/api_models.dart';
import '../../l10n/app_localizations.dart';
import '../../layout/app_shell.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/brand_icons.dart';
import '../../widgets/v2_ui.dart';
import 'shared_detail_views.dart';

List<Map<String, dynamic>> extractDataMaps(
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
      'entries',
      'list',
      'logs',
      'groups',
      'players',
      'friends',
      'images',
      'files',
      'sessions',
      'data',
    ]) {
      final v = raw[k];
      if (v is List) return v.whereType<Map<String, dynamic>>().toList();
    }
  }
  return const [];
}

void showDataToast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
  );
}

// ============================================================================
// 1. Groups Management (/groups) — Full 2nd-Level Workspace + Uniform 36px Bar
// ============================================================================

class GroupsPage extends StatefulWidget {
  const GroupsPage({super.key});

  @override
  State<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends State<GroupsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _groups = const [];
  List<BotAdapter> _adapters = const [];
  bool _loading = true;

  String _statusTab = 'active'; // active | archived
  String _platformFilter = '';
  String _sortBy = 'activity'; // activity | name

  final Set<String> _selectedKeys = {};

  // 2nd-level full detail page state (NOT a cramped narrow side panel!)
  Map<String, dynamic>? _activeGroup;
  Map<String, dynamic> _detailData = const {};
  String _detailTab = 'settings'; // settings | members | plugins | ai | logs | files
  bool _loadingDetail = false;
  bool _navForward = true;

  StudioShellScope? _shell;
  late final StudioBackRegistration _backReg = StudioBackRegistration(
    canBack: () => _activeGroup != null,
    onBack: _closeDetail,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextShell = StudioShellScope.maybeOf(context);
    if (nextShell != _shell) {
      _shell?.unregisterBackHandler(_backReg);
      _shell = nextShell;
      _shell?.registerBackHandler(_backReg);
    }
  }

  @override
  void dispose() {
    _shell?.unregisterBackHandler(_backReg);
    _searchCtrl.dispose();
    super.dispose();
  }

  String _groupKey(Map<String, dynamic> g) =>
      '${g['platform'] ?? 'onebot_v11'}:${g['groupId'] ?? g['id'] ?? ''}';

  void _closeDetail() {
    if (_activeGroup == null) return;
    setState(() {
      _navForward = false;
      _activeGroup = null;
    });
    _shell?.notifyBackStateChanged();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    setState(() => _loading = true);
    try {
      final res = await Future.wait<dynamic>([
        api.getJson('/api/groups').catchError((_) => const []),
        api.fetchAdapters().catchError((_) => const <BotAdapter>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _groups = extractDataMaps(res[0], ['groups']);
        _adapters = res[1] as List<BotAdapter>;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openGroupDetail(Map<String, dynamic> g) async {
    final plat = g['platform']?.toString() ?? 'onebot_v11';
    final gid = g['groupId']?.toString() ?? g['id']?.toString() ?? '';
    if (gid.isEmpty) return;
    setState(() {
      _navForward = true;
      _activeGroup = g;
      _detailTab = 'settings';
      _detailData = Map<String, dynamic>.from(g);
      _loadingDetail = true;
    });
    _shell?.notifyBackStateChanged();
    try {
      final raw = await context.read<AppState>().api.getJson(
            '/api/groups/${Uri.encodeComponent(plat)}/${Uri.encodeComponent(gid)}',
          );
      if (!mounted) return;
      setState(() {
        if (raw is Map<String, dynamic>) {
          _detailData = {...g, ...raw};
        }
        _loadingDetail = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingDetail = false);
    }
  }

  Future<void> _patchGroup(
    Map<String, dynamic> g,
    Map<String, dynamic> patch,
  ) async {
    final plat = g['platform']?.toString() ?? 'onebot_v11';
    final gid = g['groupId']?.toString() ?? g['id']?.toString() ?? '';
    if (gid.isEmpty) return;
    try {
      await context.read<AppState>().api.putJson(
        '/api/groups/${Uri.encodeComponent(plat)}/${Uri.encodeComponent(gid)}',
        body: patch,
      );
      if (mounted &&
          _activeGroup != null &&
          _groupKey(_activeGroup!) == _groupKey(g)) {
        setState(() => _detailData = {..._detailData, ...patch});
      }
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, '更新群设置失败：$e');
    }
  }

  Future<void> _deleteOrLeaveGroup(
    Map<String, dynamic> g, {
    required bool leave,
  }) async {
    final plat = g['platform']?.toString() ?? 'onebot_v11';
    final gid = g['groupId']?.toString() ?? g['id']?.toString() ?? '';
    if (gid.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(leave ? '退出群聊' : '删除本地群记录'),
        content: Text(
          leave
              ? '确定让骰娘退出群聊「${g['name'] ?? gid}」？'
              : '确定删除群聊「${g['name'] ?? gid}」的本地记录？此操作不可撤销。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(leave ? '退出' : '删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<AppState>().api.deleteJson(
        '/api/groups/${Uri.encodeComponent(plat)}/${Uri.encodeComponent(gid)}',
        body: {'leave': leave},
      );
      if (_activeGroup != null && _groupKey(_activeGroup!) == _groupKey(g)) {
        _closeDetail();
      }
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, '操作失败：$e');
    }
  }

  Future<void> _runBatch(String action) async {
    if (_selectedKeys.isEmpty) return;
    final targets =
        _groups.where((g) => _selectedKeys.contains(_groupKey(g))).toList();
    final api = context.read<AppState>().api;
    for (final g in targets) {
      final plat =
          Uri.encodeComponent(g['platform']?.toString() ?? 'onebot_v11');
      final gid = Uri.encodeComponent(
        g['groupId']?.toString() ?? g['id']?.toString() ?? '',
      );
      try {
        if (action == 'enable' || action == 'disable') {
          await api.putJson(
            '/api/groups/$plat/$gid',
            body: {'enabled': action == 'enable'},
          );
        } else if (action == 'leave' || action == 'delete') {
          await api.deleteJson(
            '/api/groups/$plat/$gid',
            body: {'leave': action == 'leave'},
          );
        }
      } catch (_) {}
    }
    if (mounted) {
      setState(() => _selectedKeys.clear());
      await _load();
      if (mounted) showDataToast(context, '已批量处理 ${targets.length} 个群聊');
    }
  }

  Widget _buildListView(
    BuildContext context,
    BoxConstraints constraints,
    AppTokens tokens,
    AppLocalizations l10n,
  ) {
    final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
    final q = _searchCtrl.text.trim().toLowerCase();

    final activeCount = _groups.where((g) => g['left'] != true).length;
    final archivedCount = _groups.where((g) => g['left'] == true).length;

    final filtered = _groups.where((g) {
      final isLeft = g['left'] == true;
      if (_statusTab == 'active' && isLeft) return false;
      if (_statusTab == 'archived' && !isLeft) return false;
      if (_platformFilter.isNotEmpty &&
          g['platform']?.toString() != _platformFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return '${g['name'] ?? ''} ${g['groupId'] ?? ''} ${g['remark'] ?? ''} ${g['platform'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    if (_sortBy == 'name') {
      filtered.sort(
        (a, b) => '${a['name'] ?? a['groupId']}'
            .compareTo('${b['name'] ?? b['groupId']}'),
      );
    } else {
      filtered.sort(
        (a, b) => '${b['lastActiveAt'] ?? b['updatedAt'] ?? ''}'
            .compareTo('${a['lastActiveAt'] ?? a['updatedAt'] ?? ''}'),
      );
    }

    final distinctPlatforms = {
      for (final g in _groups)
        if ((g['platform']?.toString() ?? '').isNotEmpty)
          g['platform'].toString(),
      for (final a in _adapters) a.type,
    }.toList()
      ..sort();

    return RefreshIndicator(
      color: tokens.primary,
      onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                V2PageHeader(
                  title: l10n.t('nav.groups'),
                  badge: V2Badge(
                    label: '${filtered.length}',
                    variant: V2BadgeVariant.neutral,
                  ),
                ),
                const SizedBox(height: 16),
                StudioFilterToolbar(
                  tabs: StudioSegmentedControl<String>(
                    value: _statusTab,
                    options: [
                      V2SelectOption(
                        value: 'active',
                        label: '在群中 ($activeCount)',
                      ),
                      V2SelectOption(
                        value: 'archived',
                        label: '已归档 ($archivedCount)',
                      ),
                    ],
                    onChanged: (v) => setState(() {
                      _statusTab = v;
                      _selectedKeys.clear();
                    }),
                  ),
                  search: StudioSearchField(
                    controller: _searchCtrl,
                    hintText: '搜索群名、群号或备注',
                    onChanged: (_) => setState(() {}),
                  ),
                  filters: [
                    if (distinctPlatforms.isNotEmpty)
                      V2Select<String>(
                        value: _platformFilter,
                        width: 144,
                        tonal: true,
                        options: [
                          const V2SelectOption(value: '', label: '全部平台'),
                          for (final p in distinctPlatforms)
                            V2SelectOption(
                              value: p,
                              label: platformDisplayName(p),
                            ),
                        ],
                        onChanged: (v) => setState(() => _platformFilter = v),
                      ),
                    V2Select<String>(
                      value: _sortBy,
                      width: 126,
                      tonal: true,
                      options: const [
                        V2SelectOption(value: 'activity', label: '按活跃度'),
                        V2SelectOption(value: 'name', label: '按名称'),
                      ],
                      onChanged: (v) => setState(() => _sortBy = v),
                    ),
                  ],
                ),
                if (_selectedKeys.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  V2Card(
                    tonal: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '已选 ${_selectedKeys.length} 个群聊',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.foreground,
                          ),
                        ),
                        V2Button(
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.sm,
                          label: '批量开启',
                          onPressed: () => _runBatch('enable'),
                        ),
                        V2Button(
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.sm,
                          label: '批量关闭',
                          onPressed: () => _runBatch('disable'),
                        ),
                        V2Button(
                          variant: V2ButtonVariant.destructive,
                          size: V2ButtonSize.sm,
                          label: _statusTab == 'active' ? '批量退群' : '批量删除',
                          onPressed: () => _runBatch(
                            _statusTab == 'active' ? 'leave' : 'delete',
                          ),
                        ),
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.sm,
                          label: '取消选择',
                          onPressed: () =>
                              setState(() => _selectedKeys.clear()),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (_loading)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(36),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.primary,
                      ),
                    ),
                  )
                else if (filtered.isEmpty)
                  V2EmptyState(
                    icon: LucideIcons.users,
                    title: l10n.t('common.none'),
                  )
                else
                  StudioGroupedSection(
                    children: [
                      for (final g in filtered)
                        StudioGroupedRow(
                          leading: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              StudioCheckbox(
                                value: _selectedKeys.contains(_groupKey(g)),
                                onChanged: (checked) => setState(() {
                                  if (checked) {
                                    _selectedKeys.add(_groupKey(g));
                                  } else {
                                    _selectedKeys.remove(_groupKey(g));
                                  }
                                }),
                              ),
                              const SizedBox(width: 10),
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: tokens.surface,
                                  borderRadius:
                                      BorderRadius.circular(tokens.r(10)),
                                ),
                                alignment: Alignment.center,
                                child: PlatformSvgIcon(
                                  platform:
                                      g['platform']?.toString() ?? 'onebot_v11',
                                  size: 18,
                                ),
                              ),
                            ],
                          ),
                          title: (g['name']?.toString().trim().isNotEmpty ==
                                  true)
                              ? g['name'].toString()
                              : (g['groupId']?.toString() ?? '—'),
                          subtitle: [
                            '${g['groupId'] ?? g['id'] ?? ''}',
                            platformDisplayName(
                              g['platform']?.toString() ?? '',
                            ),
                            if ('${g['remark'] ?? ''}'.isNotEmpty)
                              '备注：${g['remark']}',
                          ].join(' · '),
                          badge: g['left'] == true
                              ? const V2Badge(
                                  label: '已退群',
                                  variant: V2BadgeVariant.neutral,
                                )
                              : null,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              V2Button(
                                variant: V2ButtonVariant.ghost,
                                size: V2ButtonSize.icon,
                                icon: LucideIcons.messageCircle,
                                tooltip: '在聊天中打开',
                                onPressed: () {
                                  final plat =
                                      g['platform']?.toString() ?? 'onebot_v11';
                                  final gid = g['groupId']?.toString() ??
                                      g['id']?.toString() ??
                                      '';
                                  StudioShellScope.navigate(
                                    context,
                                    '/chat?room=${Uri.encodeQueryComponent('group:$plat:$gid')}',
                                  );
                                },
                              ),
                              const SizedBox(width: 4),
                              V2Switch(
                                value:
                                    g['enabled'] != false && g['left'] != true,
                                onChanged: (v) => _patchGroup(g, {'enabled': v}),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                LucideIcons.chevronRight,
                                size: 16,
                                color: tokens.mutedForeground
                                    .withValues(alpha: 0.55),
                              ),
                            ],
                          ),
                          onTap: () => _openGroupDetail(g),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetailPage(
    BuildContext context,
    BoxConstraints constraints,
    AppTokens tokens,
  ) {
    final g = _activeGroup!;
    final d = _detailData;
    final features = d['features'] is Map<String, dynamic>
        ? d['features'] as Map<String, dynamic>
        : d;
    final plat = g['platform']?.toString() ?? 'onebot_v11';
    final gid = g['groupId']?.toString() ?? g['id']?.toString() ?? '';
    final adapterId = '${d['adapterId'] ?? g['adapterId'] ?? ''}';
    final endpointId = '${d['endpointId'] ?? g['endpointId'] ?? ''}';
    final groupTitle = (d['name']?.toString().trim().isNotEmpty == true)
        ? d['name'].toString()
        : gid;
    final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
    final canvasBg = StudioGroupedStyleScope.canvasColor(context);

    return ColoredBox(
      color: canvasBg,
      child: StudioGroupedStyleScope(
        groupedSheet: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Full-width 2nd-level page header
            Container(
              color: StudioGroupedStyleScope.cardColor(context),
              padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 14),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      V2PageHeader(
                        title: groupTitle,
                        description: '$gid · ${platformDisplayName(plat)}',
                        showBack: true,
                        onBack: _closeDetail,
                        badge: g['left'] == true
                            ? const V2Badge(
                                label: '已退群',
                                variant: V2BadgeVariant.neutral,
                              )
                            : V2Badge(
                                label: d['enabled'] != false ? '已启用' : '已停用',
                                variant: d['enabled'] != false
                                    ? V2BadgeVariant.success
                                    : V2BadgeVariant.neutral,
                                dot: true,
                              ),
                        actions: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            V2Button(
                              variant: V2ButtonVariant.outline,
                              size: V2ButtonSize.md,
                              icon: LucideIcons.copy,
                              label: '复制群号',
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: gid));
                                showDataToast(context, '已复制群号 $gid');
                              },
                            ),
                            const SizedBox(width: 8),
                            V2Button(
                              size: V2ButtonSize.md,
                              icon: LucideIcons.messageCircle,
                              label: '进入聊天',
                              onPressed: () => StudioShellScope.navigate(
                                context,
                                '/chat?room=${Uri.encodeQueryComponent('group:$plat:$gid')}',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      StudioSegmentedControl<String>(
                        value: _detailTab,
                        options: const [
                          V2SelectOption(value: 'settings', label: '功能设置'),
                          V2SelectOption(value: 'members', label: '群成员'),
                          V2SelectOption(value: 'plugins', label: '群插件'),
                          V2SelectOption(value: 'ai', label: 'AI 记忆'),
                          V2SelectOption(value: 'logs', label: '跑团记录'),
                          V2SelectOption(value: 'files', label: '群文件'),
                        ],
                        onChanged: (v) => setState(() => _detailTab = v),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: tokens.hairline),

            // Spacious centered workspace body
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: switch (_detailTab) {
                    'members' => GroupMembersManagerView(
                        key: ValueKey('gm-$plat-$gid'),
                        platform: plat,
                        groupId: gid,
                        adapterId: adapterId,
                        endpointId: endpointId,
                        padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 32),
                        onSendDm: (m) {
                          final uid = '${m['userId'] ?? m['id'] ?? ''}';
                          if (uid.isNotEmpty) {
                            StudioShellScope.navigate(
                              context,
                              '/chat?room=${Uri.encodeQueryComponent('player:$plat:$uid')}',
                            );
                          }
                        },
                      ),
                    'plugins' => GroupPluginsManagerView(
                        key: ValueKey('gp-$plat-$gid'),
                        platform: plat,
                        groupId: gid,
                        adapterId: adapterId,
                        padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 32),
                      ),
                    'ai' => GroupAiMemoryManagerView(
                        key: ValueKey('gai-$plat-$gid'),
                        platform: plat,
                        groupId: gid,
                        groupName: groupTitle,
                        aiEnabled: d['ai_enabled'] == true ||
                            features['ai_enabled'] == true,
                        onToggleAi: (v) => _patchGroup(g, {'ai_enabled': v}),
                        padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 32),
                      ),
                    'logs' => GroupLogsManagerView(
                        key: ValueKey('gl-$plat-$gid'),
                        groupId: gid,
                        padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 32),
                      ),
                    'files' => GroupFilesManagerView(
                        key: ValueKey('gf-$plat-$gid'),
                        platform: plat,
                        groupId: gid,
                        padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 32),
                      ),
                    _ => _loadingDetail
                        ? const Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : ListView(
                            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 36),
                            children: [
                              StudioGroupedSection(
                                title: '核心功能开关',
                                children: [
                                  StudioGroupedRow(
                                    title: '本群启用骰娘',
                                    subtitle: '关闭后骰娘在本群静默（.bot off）',
                                    trailing: V2Switch(
                                      value: d['enabled'] != false,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: '掷骰与检定',
                                    trailing: V2Switch(
                                      value: features['roll_enabled'] != false,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'roll_enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: '自定义回复',
                                    trailing: V2Switch(
                                      value: features['reply_enabled'] != false,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'reply_enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: '跑团日志记录',
                                    trailing: V2Switch(
                                      value: features['log_enabled'] != false,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'log_enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: '扩展插件与模组',
                                    trailing: V2Switch(
                                      value:
                                          features['plugin_enabled'] != false,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'plugin_enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: 'AI 对话',
                                    trailing: V2Switch(
                                      value: d['ai_enabled'] == true ||
                                          features['ai_enabled'] == true,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'ai_enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: '入群欢迎语',
                                    trailing: V2Switch(
                                      value: d['welcome_enabled'] == true,
                                      onChanged: (v) => _patchGroup(
                                        g,
                                        {'welcome_enabled': v},
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              StudioGroupedSection(
                                title: '群资料、规则与人设覆盖',
                                children: [
                                  StudioGroupedRow(
                                    title: '群聊备注',
                                    value: '${d['remark'] ?? ''}'.isEmpty
                                        ? '未设置'
                                        : '${d['remark']}',
                                    showChevron: true,
                                    onTap: () async {
                                      final next = await showStudioInputDialog(
                                        context,
                                        title: '编辑群聊备注',
                                        fieldLabel: '群聊备注',
                                        initialValue: '${d['remark'] ?? ''}',
                                        cancelLabel: '取消',
                                        confirmLabel: '保存',
                                      );
                                      if (next != null) {
                                        await _patchGroup(g, {'remark': next});
                                      }
                                    },
                                  ),
                                  StudioGroupedRow(
                                    title: '骰娘本群名片',
                                    value: '${d['card'] ?? ''}'.isEmpty
                                        ? '默认昵称'
                                        : '${d['card']}',
                                    showChevron: true,
                                    onTap: () async {
                                      final next = await showStudioInputDialog(
                                        context,
                                        title: '修改骰娘本群名片',
                                        fieldLabel: '本群名片',
                                        initialValue: '${d['card'] ?? ''}',
                                        cancelLabel: '取消',
                                        confirmLabel: '保存',
                                      );
                                      if (next != null) {
                                        await _patchGroup(g, {'card': next});
                                      }
                                    },
                                  ),
                                  StudioGroupedRow(
                                    title: '回复语言覆盖',
                                    value: '${d['locale'] ?? ''}'.isEmpty
                                        ? '跟随全局'
                                        : '${d['locale']}',
                                    showChevron: true,
                                    onTap: () async {
                                      final chosen =
                                          await showStudioPopoverMenu<String>(
                                        context: context,
                                        minWidth: 180,
                                        entries: [
                                          for (final (code, lbl) in const [
                                            ('', '跟随全局'),
                                            ('zh-CN', '简体中文 (zh-CN)'),
                                            ('zh-TW', '繁體中文 (zh-TW)'),
                                            ('en-US', 'English (en-US)'),
                                            ('ja-JP', '日本語 (ja-JP)'),
                                          ])
                                            StudioPopoverItem<String>(
                                              value: code,
                                              label: lbl,
                                              selected:
                                                  '${d['locale'] ?? ''}' ==
                                                      code,
                                            ),
                                        ],
                                      );
                                      if (chosen != null) {
                                        await _patchGroup(
                                          g,
                                          {'locale': chosen},
                                        );
                                      }
                                    },
                                  ),
                                  StudioGroupedRow(
                                    title: '人设与入群欢迎语',
                                    value: '${d['persona_id'] ?? ''}'.isEmpty
                                        ? '全局人设'
                                        : '${d['persona_id']}',
                                    showChevron: true,
                                    onTap: () async {
                                      final vals = await showStudioFormDialog(
                                        context,
                                        title: '人设与欢迎语配置',
                                        fields: [
                                          StudioFormFieldSpec(
                                            key: 'persona_id',
                                            label: '人设 ID（留空继承全局）',
                                            initialValue:
                                                '${d['persona_id'] ?? ''}',
                                            monospace: true,
                                          ),
                                          StudioFormFieldSpec(
                                            key: 'welcome_msg',
                                            label: '入群欢迎语内容',
                                            initialValue:
                                                '${d['welcome_msg'] ?? d['welcome'] ?? ''}',
                                            maxLines: 4,
                                          ),
                                        ],
                                        cancelLabel: '取消',
                                        confirmLabel: '保存',
                                      );
                                      if (vals != null) {
                                        await _patchGroup(g, {
                                          'persona_id':
                                              vals['persona_id'] ?? '',
                                          'welcome_msg':
                                              vals['welcome_msg'] ?? '',
                                        });
                                      }
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              StudioGroupedSection(
                                title: '危险操作',
                                children: [
                                  StudioGroupedRow(
                                    leading: Icon(
                                      LucideIcons.logOut,
                                      size: 18,
                                      color: tokens.destructive,
                                    ),
                                    title:
                                        g['left'] == true ? '删除本地群记录' : '退出群聊',
                                    destructive: true,
                                    onTap: () => _deleteOrLeaveGroup(
                                      g,
                                      leave: g['left'] != true,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final listView = _buildListView(context, constraints, tokens, l10n);
        final detail = _activeGroup == null
            ? null
            : _buildDetailPage(context, constraints, tokens);

        return StudioDirectionalSwitcher(
          forward: _navForward,
          canSwipeBack: _activeGroup != null,
          underlyingChild: _activeGroup != null ? listView : null,
          onSwipeBack: _closeDetail,
          child: detail != null
              ? KeyedSubtree(
                  key: ValueKey('group-detail-${_groupKey(_activeGroup!)}'),
                  child: detail,
                )
              : KeyedSubtree(
                  key: const ValueKey('groups-list'),
                  child: listView,
                ),
        );
      },
    );
  }
}

// ============================================================================
// 2. Players Management (/players) — Full 2nd-Level Workspace + Uniform 36px Bar
// ============================================================================

class PlayersPage extends StatefulWidget {
  const PlayersPage({super.key});

  @override
  State<PlayersPage> createState() => _PlayersPageState();
}

class _PlayersPageState extends State<PlayersPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _tab = 'players'; // players | friends
  String _platformFilter = '';
  String _sortBy = 'cmds'; // cmds | trust | favor | name

  List<Map<String, dynamic>> _players = const [];
  List<Map<String, dynamic>> _friends = const [];
  Set<String> _masterKeys = const {};
  Set<String> _deleteFriendPlatforms = const {};
  bool _loading = true;

  // Full 2nd-level Player detail page state
  Map<String, dynamic>? _activePlayer;
  bool _navForward = true;

  StudioShellScope? _shell;
  late final StudioBackRegistration _backReg = StudioBackRegistration(
    canBack: () => _activePlayer != null,
    onBack: _closeDetail,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextShell = StudioShellScope.maybeOf(context);
    if (nextShell != _shell) {
      _shell?.unregisterBackHandler(_backReg);
      _shell = nextShell;
      _shell?.registerBackHandler(_backReg);
    }
  }

  @override
  void dispose() {
    _shell?.unregisterBackHandler(_backReg);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _closeDetail() {
    if (_activePlayer == null) return;
    setState(() {
      _navForward = false;
      _activePlayer = null;
    });
    _shell?.notifyBackStateChanged();
  }

  void _openPlayerDetail(Map<String, dynamic> p) {
    setState(() {
      _navForward = true;
      _activePlayer = p;
    });
    _shell?.notifyBackStateChanged();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    setState(() => _loading = true);
    try {
      final res = await Future.wait<dynamic>([
        api.getJson('/api/players').catchError((_) => const []),
        api.getJson('/api/friends').catchError((_) => const {}),
        api.getJson('/api/masters').catchError((_) => const {}),
      ]);
      if (!mounted) return;
      final players = extractDataMaps(res[0], ['players']);

      final rawFriends = res[1];
      final playerByKey = <String, Map<String, dynamic>>{
        for (final p in players)
          '${p['platform'] ?? 'onebot_v11'}:${p['userId'] ?? p['id']}': p,
      };
      final parsedFriends = <Map<String, dynamic>>[];
      final delPlats = <String>{};
      if (rawFriends is Map<String, dynamic>) {
        if (rawFriends['deletePlatforms'] is List) {
          delPlats.addAll(
            (rawFriends['deletePlatforms'] as List).map((e) => e.toString()),
          );
        }
        final lists = rawFriends['lists'];
        if (lists is Map) {
          lists.forEach((plat, uids) {
            if (uids is List) {
              for (final uid in uids) {
                final uidStr = uid.toString();
                final match = playerByKey['$plat:$uidStr'];
                parsedFriends.add(
                  match ??
                      {
                        'platform': plat.toString(),
                        'userId': uidStr,
                        'nickname': uidStr,
                      },
                );
              }
            }
          });
        } else {
          parsedFriends.addAll(extractDataMaps(rawFriends, ['friends']));
        }
      } else if (rawFriends is List) {
        parsedFriends.addAll(extractDataMaps(rawFriends));
      }

      final mastersData = res[2] is Map ? res[2] as Map : const {};
      final rawMasters = mastersData['items'] is List
          ? (mastersData['items'] as List).whereType<Map>()
          : const <Map>[];
      final masterKeys = {
        for (final m in rawMasters) '${m['platform'] ?? ''}:${m['id'] ?? ''}',
      };

      setState(() {
        _players = players;
        _friends = parsedFriends;
        _deleteFriendPlatforms = delPlats;
        _masterKeys = masterKeys;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _buildListView(
    BuildContext context,
    BoxConstraints constraints,
    AppTokens tokens,
    AppLocalizations l10n,
  ) {
    final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
    final source = _tab == 'players' ? _players : _friends;
    final q = _searchCtrl.text.trim().toLowerCase();

    final filtered = source.where((p) {
      if (_platformFilter.isNotEmpty &&
          p['platform']?.toString() != _platformFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return '${p['nickname'] ?? ''} ${p['userId'] ?? ''} ${p['platform'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    filtered.sort((a, b) {
      if (_sortBy == 'name') {
        return '${a['nickname'] ?? a['userId']}'
            .compareTo('${b['nickname'] ?? b['userId']}');
      }
      if (_sortBy == 'trust') {
        return ((b['trustLevel'] ?? b['trust'] as num?) ?? 0)
            .compareTo((a['trustLevel'] ?? a['trust'] as num?) ?? 0);
      }
      if (_sortBy == 'favor') {
        return ((b['favor'] as num?) ?? 0).compareTo((a['favor'] as num?) ?? 0);
      }
      return ((b['cmdCount'] as num?) ?? 0)
          .compareTo((a['cmdCount'] as num?) ?? 0);
    });

    final platforms = {
      for (final p in [..._players, ..._friends])
        if ('${p['platform'] ?? ''}'.isNotEmpty) '${p['platform']}',
    }.toList()
      ..sort();

    return RefreshIndicator(
      color: tokens.primary,
      onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                V2PageHeader(
                  title: l10n.t('nav.players'),
                  badge: V2Badge(
                    label: '${filtered.length}',
                    variant: V2BadgeVariant.neutral,
                  ),
                ),
                const SizedBox(height: 16),
                StudioFilterToolbar(
                  tabs: StudioSegmentedControl<String>(
                    value: _tab,
                    options: [
                      V2SelectOption(
                        value: 'players',
                        label: '${l10n.t('nav.players')} (${_players.length})',
                      ),
                      V2SelectOption(
                        value: 'friends',
                        label: '好友列表 (${_friends.length})',
                      ),
                    ],
                    onChanged: (v) => setState(() => _tab = v),
                  ),
                  search: StudioSearchField(
                    controller: _searchCtrl,
                    hintText: '搜索昵称或用户 ID',
                    onChanged: (_) => setState(() {}),
                  ),
                  filters: [
                    if (platforms.isNotEmpty)
                      V2Select<String>(
                        value: _platformFilter,
                        width: 140,
                        tonal: true,
                        options: [
                          const V2SelectOption(value: '', label: '全部平台'),
                          for (final pl in platforms)
                            V2SelectOption(
                              value: pl,
                              label: platformDisplayName(pl),
                            ),
                        ],
                        onChanged: (v) => setState(() => _platformFilter = v),
                      ),
                    V2Select<String>(
                      value: _sortBy,
                      width: 126,
                      tonal: true,
                      options: const [
                        V2SelectOption(value: 'cmds', label: '按指令数'),
                        V2SelectOption(value: 'trust', label: '按信任度'),
                        V2SelectOption(value: 'favor', label: '按好感度'),
                        V2SelectOption(value: 'name', label: '按昵称'),
                      ],
                      onChanged: (v) => setState(() => _sortBy = v),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_loading)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(36),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.primary,
                      ),
                    ),
                  )
                else if (filtered.isEmpty)
                  V2EmptyState(
                    icon: LucideIcons.userCog,
                    title: l10n.t('common.none'),
                  )
                else
                  StudioGroupedSection(
                    children: [
                      for (final p in filtered)
                        Builder(
                          builder: (_) {
                            final plat =
                                p['platform']?.toString() ?? 'onebot_v11';
                            final uid = p['userId']?.toString() ??
                                p['id']?.toString() ??
                                '';
                            final trust = (p['trustLevel'] as num?)?.toInt() ??
                                (p['trust'] as num?)?.toInt() ??
                                0;
                            final isMaster =
                                _masterKeys.contains('$plat:$uid') ||
                                    trust >= 256;
                            return StudioGroupedRow(
                              leading: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: tokens.surface,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: PlatformSvgIcon(
                                  platform: plat,
                                  size: 18,
                                ),
                              ),
                              title: (p['nickname']?.toString().trim().isNotEmpty ==
                                      true)
                                  ? p['nickname'].toString()
                                  : (uid.isNotEmpty ? uid : '—'),
                              subtitle:
                                  '$uid · ${platformDisplayName(plat)} · ${p['cmdCount'] ?? 0} 次指令 · 好感 ${p['favor'] ?? 0}',
                              badge: isMaster
                                  ? const V2Badge(
                                      label: 'Master',
                                      variant: V2BadgeVariant.info,
                                    )
                                  : (trust > 0
                                      ? V2Badge(
                                          label: 'T$trust',
                                          variant: V2BadgeVariant.success,
                                        )
                                      : null),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  V2Button(
                                    variant: V2ButtonVariant.ghost,
                                    size: V2ButtonSize.icon,
                                    icon: LucideIcons.messageCircle,
                                    tooltip: '私聊窗口',
                                    onPressed: () => StudioShellScope.navigate(
                                      context,
                                      '/chat?room=${Uri.encodeQueryComponent('player:$plat:$uid')}',
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    LucideIcons.chevronRight,
                                    size: 16,
                                    color: tokens.mutedForeground
                                        .withValues(alpha: 0.55),
                                  ),
                                ],
                              ),
                              onTap: () => _openPlayerDetail(p),
                            );
                          },
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetailPage(
    BuildContext context,
    BoxConstraints constraints,
    AppTokens tokens,
  ) {
    final p = _activePlayer!;
    final plat = p['platform']?.toString() ?? 'onebot_v11';
    final uid = p['userId']?.toString() ?? p['id']?.toString() ?? '';
    final nick = (p['nickname']?.toString().trim().isNotEmpty == true)
        ? p['nickname'].toString()
        : uid;
    final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
    final canvasBg = StudioGroupedStyleScope.canvasColor(context);

    return ColoredBox(
      color: canvasBg,
      child: StudioGroupedStyleScope(
        groupedSheet: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: StudioGroupedStyleScope.cardColor(context),
              padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 14),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: V2PageHeader(
                    title: nick,
                    description: '$uid · ${platformDisplayName(plat)}',
                    showBack: true,
                    onBack: _closeDetail,
                    actions: V2Button(
                      size: V2ButtonSize.md,
                      icon: LucideIcons.messageCircle,
                      label: '打开私聊',
                      onPressed: () => StudioShellScope.navigate(
                        context,
                        '/chat?room=${Uri.encodeQueryComponent('player:$plat:$uid')}',
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: tokens.hairline),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: PlayerDetailView(
                    key: ValueKey('player-detail-$plat-$uid'),
                    platform: plat,
                    userId: uid,
                    initialData: p,
                    canDeleteFriend: _deleteFriendPlatforms.contains(plat),
                    showOpenChatButton: true,
                    padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 36),
                    onOpenChat: () => StudioShellScope.navigate(
                      context,
                      '/chat?room=${Uri.encodeQueryComponent('player:$plat:$uid')}',
                    ),
                    onChanged: _load,
                    onDeleted: () {
                      _closeDetail();
                      _load();
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final listView = _buildListView(context, constraints, tokens, l10n);
        final detail = _activePlayer == null
            ? null
            : _buildDetailPage(context, constraints, tokens);

        return StudioDirectionalSwitcher(
          forward: _navForward,
          canSwipeBack: _activePlayer != null,
          underlyingChild: _activePlayer != null ? listView : null,
          onSwipeBack: _closeDetail,
          child: detail != null
              ? KeyedSubtree(
                  key: ValueKey(
                    'player-${_activePlayer!['platform']}-${_activePlayer!['userId'] ?? _activePlayer!['id']}',
                  ),
                  child: detail,
                )
              : KeyedSubtree(
                  key: const ValueKey('players-list'),
                  child: listView,
                ),
        );
      },
    );
  }
}
