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
import '../../widgets/confirm_dialog.dart';
import '../../widgets/entity_avatar.dart';
import '../../widgets/studio_drilldown.dart';
import '../../widgets/studio_pagination.dart';
import '../../widgets/v2_ui.dart';
import 'data_section_page.dart';
import 'group_persona_picker.dart';
import 'shared_detail_views.dart';
import 'qq_group_view.dart';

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

int _pageCount(int itemCount, int pageSize) =>
    studioPageCount(itemCount, pageSize);

/// Page controls under a management list; phones scroll instead.
class _ManagementListPagination extends StatelessWidget {
  const _ManagementListPagination({
    required this.page,
    required this.pageCount,
    required this.onPageChanged,
    required this.pageSize,
    required this.onPageSizeChanged,
    required this.child,
  });

  final int page;
  final int pageCount;
  final ValueChanged<int> onPageChanged;
  final int pageSize;
  final ValueChanged<int> onPageSizeChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (studioInfiniteScroll) return child;
    final tokens = AppTokens.of(context);
    return Column(
      children: [
        Expanded(child: child),
        Divider(height: 1, color: tokens.hairline),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: StudioPaginationBar(
            page: page,
            pageCount: pageCount,
            onPageChanged: onPageChanged,
            pageSize: pageSize,
            onPageSizeChanged: onPageSizeChanged,
          ),
        ),
      ],
    );
  }
}

/// Group or player avatar (QQ / official avatar, platform icon fallback).
class ManagementAvatar extends StatelessWidget {
  const ManagementAvatar({
    super.key,
    required this.record,
    required this.group,
    this.size = 34,
  });

  final Map<String, dynamic> record;
  final bool group;
  final double size;

  static final _virtualId = RegExp(r'^[12]\d{12}$');

  @override
  Widget build(BuildContext context) {
    final id = '${record[group ? 'groupId' : 'userId'] ?? record['id'] ?? ''}';
    final platform = record['platform']?.toString() ?? 'onebot_v11';
    final url = entityAvatarUrl(
      group: group,
      id: id,
      platform: platform,
      avatarUrl: record['avatarUrl']?.toString(),
      bindings: record['bindings'],
      virtualId: record['virtualId'] == true || _virtualId.hasMatch(id),
    );
    final fallback = ColoredBox(
      color: AppTokens.of(context).surface,
      child: Center(child: PlatformSvgIcon(platform: platform, size: 18)),
    );
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: url == null
            ? fallback
            : Image.network(
                url,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                frameBuilder: (_, image, frame, sync) =>
                    frame != null || sync ? image : fallback,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

// ============================================================================
// 1. Groups Management (/groups) — Full 2nd-Level Workspace + Uniform 36px Bar
// ============================================================================

class GroupsPage extends DataSectionPage {
  const GroupsPage({super.key, super.initialPart}) : super('/groups');

  @override
  State<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends DataSectionState<GroupsPage> {
  int _pageSize = 20;
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _groups = const [];
  List<BotAdapter> _adapters = const [];
  bool _loading = true;
  int _page = 1;

  /// Third-level menu: groups the bot is in, or groups it has left.
  String get _statusTab => selectedPart; // active | archived

  @override
  String countFor(String part) => '${_groups.where(
        (g) => (g['left'] == true) == (part == 'archived'),
      ).length}';

  @override
  bool get detailOpen => _activeGroup != null;
  @override
  Object? get pageTransitionKey =>
      _activeGroup == null ? null : _groupKey(_activeGroup!);
  @override
  bool get pageTransitionForward => _navForward;

  @override
  void onPartChanged() {
    _page = 1;
    _selectedKeys.clear();
    _activeGroup = null;
  }

  String _platformFilter = '';
  String _sortBy = 'activity'; // activity | inactive | name

  final Set<String> _selectedKeys = {};

  // 2nd-level full detail page state (NOT a cramped narrow side panel!)
  Map<String, dynamic>? _activeGroup;
  Map<String, dynamic> _detailData = const {};
  String? _officialAccount;
  final _groupDrill = StudioDrillController();
  String _detailTab = 'settings';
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
    _groupDrill.dispose();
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
        _page = _page.clamp(1, _pageCount(_matchingGroups.length, _pageSize));
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openGroupDetail(Map<String, dynamic> g) async {
    final gid = g['groupId']?.toString() ?? g['id']?.toString() ?? '';
    if (gid.isEmpty) return;
    setState(() {
      _navForward = true;
      _activeGroup = g;
      _officialAccount = null;
      _detailTab = 'settings';
      // The group list already carries every setting; the core has no
      // per-group GET (the WebUI reads the list entry too).
      _detailData = Map<String, dynamic>.from(g);
      _loadingDetail = false;
    });
    _shell?.notifyBackStateChanged();
  }

  // The core lists each bot account of a group under `accounts`; the group
  // itself carries no adapterId. Settings go to the account shown on the card
  // (a connected account that is still in the group), as in the WebUI.
  Map<String, dynamic> _groupAccountScope(Map<String, dynamic> g) {
    final adapterId = '${g['adapterId'] ?? g['adapter_id'] ?? ''}'.trim();
    final endpointId = '${g['endpointId'] ?? g['endpoint_id'] ?? ''}'.trim();
    if (adapterId.isNotEmpty) {
      return {'adapterId': adapterId, if (endpointId.isNotEmpty) 'endpointId': endpointId};
    }
    final accounts = _groupAccounts(g);
    final primary = accounts.where((a) => a['connected'] == true && a['left'] != true).firstOrNull ??
        accounts.firstOrNull;
    return primary == null ? const {} : _accountScope(primary);
  }

  List<Map<String, dynamic>> _groupAccounts(Map<String, dynamic> g) =>
      extractDataMaps(g['accounts'])
          .where((a) => '${a['adapterId'] ?? ''}'.trim().isNotEmpty)
          .toList();

  static Map<String, dynamic> _accountScope(Map<String, dynamic> account) => {
        'adapterId': '${account['adapterId']}'.trim(),
        if ('${account['endpointId'] ?? ''}'.trim().isNotEmpty)
          'endpointId': '${account['endpointId']}'.trim(),
      };

  /// The account that should leave [g], or the reason none can. Never guess
  /// which bot leaves a group that several of them are in.
  ({Map<String, dynamic>? scope, String? reason}) _leaveScope(Map<String, dynamic> g) {
    final joined = _groupAccounts(g).where((a) => a['left'] != true).toList();
    if (joined.length > 1) {
      return (scope: null, reason: context.tr('app_native.ui.groups_players.leave_ambiguous'));
    }
    final account = joined.firstOrNull;
    if (account == null || account['connected'] != true || account['canLeaveGroup'] != true ||
        '${account['endpointId'] ?? ''}'.trim().isEmpty) {
      return (scope: null, reason: context.tr('app_native.ui.groups_players.leave_unavailable'));
    }
    return (scope: _accountScope(account), reason: null);
  }

  /// The departed account whose record is removed; old records without any
  /// account binding are removed as a whole.
  ({Map<String, dynamic>? scope, String? reason}) _recordScope(Map<String, dynamic> g) {
    final accounts = _groupAccounts(g);
    if (accounts.isEmpty) return (scope: const <String, dynamic>{}, reason: null);
    final departed = accounts.where((a) => a['left'] == true).toList();
    if (accounts.length == 1 && departed.length == 1) {
      return (scope: _accountScope(departed.single), reason: null);
    }
    return (scope: null, reason: context.tr('app_native.ui.groups_players.leave_ambiguous'));
  }

  Future<void> _patchGroup(
    Map<String, dynamic> g,
    Map<String, dynamic> patch,
  ) async {
    final plat = g['platform']?.toString() ?? 'onebot_v11';
    final gid = g['groupId']?.toString() ?? g['id']?.toString() ?? '';
    if (gid.isEmpty) return;
    final payload = {
      ..._groupAccountScope(g),
      ...patch,
    };
    try {
      final result = await context.read<AppState>().api.putJson(
        '/api/groups/${Uri.encodeComponent(plat)}/${Uri.encodeComponent(gid)}',
        body: payload,
      );
      if (mounted && result is Map && result['logPaused'] == true) {
        showDataToast(
          context,
          context.tr('groups.log_paused_notice', {
            'name': '${result['logName'] ?? ''}',
          }),
        );
      }
      if (mounted &&
          _activeGroup != null &&
          _groupKey(_activeGroup!) == _groupKey(g)) {
        setState(() => _detailData = {..._detailData, ...patch});
      }
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.groups_players.s001', {'p0': '$e'}));
    }
  }

  /// A log is open: it only grows while the group and its log switch are on.
  Widget _logBadge(BuildContext context, Map<String, dynamic> g) {
    final recording = g['enabled'] != false &&
        g['locked'] != true &&
        g['log_enabled'] != false;
    return V2Badge(
      label: context.tr(recording ? 'groups.recording' : 'groups.log_paused'),
      variant: recording ? V2BadgeVariant.success : V2BadgeVariant.warning,
    );
  }

  Future<void> _openGroupPersonaPicker(Map<String, dynamic> g) async {
    final plat = g['platform']?.toString() ?? 'onebot_v11';
    final gid = g['groupId']?.toString() ?? g['id']?.toString() ?? '';
    if (gid.isEmpty) return;
    await pickGroupPersona(
      context,
      platform: plat,
      groupId: '${g['endpointId'] ?? ''}'.isEmpty ? gid : '${g['endpointId']}',
      adapterId: '${_groupAccountScope(g)['adapterId'] ?? ''}',
    );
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
      builder: (ctx) => StudioAlertDialog(
        title: Text(leave ? context.tr('app_native.ui.groups_players.s002') : context.tr('app_native.ui.groups_players.s003')),
        content: Text(
          leave
              ? context.tr('app_native.ui.groups_players.s004', {'p0': '${g['name'] ?? gid}'})
              : context.tr('app_native.ui.groups_players.s005', {'p0': '${g['name'] ?? gid}'}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.tr('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(leave ? context.tr('app_native.ui.groups_players.s002') : context.tr('common.delete')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final target = leave ? _leaveScope(g) : _recordScope(g);
    final scope = target.scope;
    if (scope == null) {
      showDataToast(context, context.tr('app_native.ui.groups_players.s007', {'p0': target.reason ?? ''}));
      return;
    }
    try {
      if (leave) {
        await context.read<AppState>().api.postJson(
          '/api/groups/${Uri.encodeComponent(plat)}/${Uri.encodeComponent(gid)}/action',
          body: {
            'action': 'leave',
            ...scope,
            'removeRecord': false,
          },
        );
      } else {
        await context.read<AppState>().api.deleteJson(
          '/api/groups/${Uri.encodeComponent(plat)}/${Uri.encodeComponent(gid)}',
          body: scope.isEmpty ? null : scope,
        );
      }
      if (_activeGroup != null && _groupKey(_activeGroup!) == _groupKey(g)) {
        _closeDetail();
      }
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.groups_players.s007', {'p0': '$e'}));
    }
  }

  Future<void> _runBatch(String action) async {
    if (_selectedKeys.isEmpty) return;
    final targets =
        _groups.where((g) => _selectedKeys.contains(_groupKey(g))).toList();
    if (action == 'leave' || action == 'delete') {
      final remove = action == 'delete';
      // The account that will act, or why this group is going to be skipped.
      String accountOf(Map<String, dynamic> g) {
        final target = remove ? _recordScope(g) : _leaveScope(g);
        if (target.scope == null) return target.reason ?? '';
        final id = '${target.scope!['adapterId'] ?? ''}';
        final name =
            _adapters.where((a) => a.id == id).map((a) => a.name).firstOrNull;
        return name == null || name.isEmpty ? id : '$name · $id';
      }

      final ok = await showConfirmDialog(
        context,
        title: context.tr(
          remove ? 'group_management.remove_title' : 'group_management.confirm_title',
          {'count': '${targets.length}'},
        ),
        message: context.tr(
          remove ? 'group_management.remove_desc' : 'group_management.confirm_desc',
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220),
          child: SingleChildScrollView(
            child: SelectableText(
              [
                for (final g in targets)
                  '${'${g['name'] ?? ''} (${g['groupId'] ?? g['id']})'.trim()}\n'
                      '${accountOf(g)}',
              ].join('\n\n'),
              style: const TextStyle(fontSize: 12.5, height: 1.6),
            ),
          ),
        ),
        confirmLabel: context.tr(
          remove ? 'group_management.remove_submit' : 'group_management.submit',
        ),
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    final api = context.read<AppState>().api;
    var failed = 0;
    String? firstError;
    for (final g in targets) {
      final plat =
          Uri.encodeComponent(g['platform']?.toString() ?? 'onebot_v11');
      final gid = Uri.encodeComponent(
        g['groupId']?.toString() ?? g['id']?.toString() ?? '',
      );
      final target = action == 'leave'
          ? _leaveScope(g)
          : action == 'delete'
              ? _recordScope(g)
              : (scope: _groupAccountScope(g), reason: null);
      final scope = target.scope;
      if (scope == null) {
        failed++;
        firstError ??= '${g['name'] ?? g['groupId'] ?? ''}：${target.reason}';
        continue;
      }
      try {
        if (action == 'enable' || action == 'disable') {
          await api.putJson(
            '/api/groups/$plat/$gid',
            body: {...scope, 'enabled': action == 'enable'},
          );
        } else if (action == 'leave') {
          await api.postJson(
            '/api/groups/$plat/$gid/action',
            body: {'action': 'leave', ...scope, 'removeRecord': false},
          );
        } else if (action == 'delete') {
          await api.deleteJson(
            '/api/groups/$plat/$gid',
            body: scope.isEmpty ? null : scope,
          );
        }
      } catch (e) {
        failed++;
        firstError ??= '${g['name'] ?? g['groupId'] ?? ''}：$e';
      }
    }
    if (mounted) {
      setState(() => _selectedKeys.clear());
      await _load();
      if (!mounted) return;
      showDataToast(
        context,
        failed == 0
            ? context.tr('app_native.ui.groups_players.s008', {'p0': '${targets.length}'})
            : context.tr('app_native.ui.groups_players.batch_partial', {
                'done': '${targets.length - failed}',
                'failed': '$failed',
                'reason': firstError ?? '',
              }),
      );
    }
  }

  Iterable<Map<String, dynamic>> get _matchingGroups {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _groups.where((g) {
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
    });
  }

  Widget _buildListView(
    BuildContext context,
    BoxConstraints constraints,
    AppTokens tokens,
    AppLocalizations l10n,
  ) {
    final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
    final filtered = _matchingGroups.toList();
    if (_sortBy == 'name') {
      filtered.sort(
        (a, b) => '${a['name'] ?? a['groupId']}'
            .compareTo('${b['name'] ?? b['groupId']}'),
      );
    } else {
      String at(Map<String, dynamic> g) =>
          '${g['lastCommandAt'] ?? g['lastActiveAt'] ?? g['updatedAt'] ?? ''}';
      filtered.sort(
        (a, b) => _sortBy == 'inactive'
            ? at(a).compareTo(at(b))
            : at(b).compareTo(at(a)),
      );
    }

    final distinctPlatforms = {
      for (final g in _groups)
        if ((g['platform']?.toString() ?? '').isNotEmpty)
          g['platform'].toString(),
      for (final a in _adapters) a.chatPlatform,
    }.toList()
      ..sort();
    // Phones keep every loaded page and add the next near the end.
    final pageItems = studioInfiniteScroll
        ? filtered.take(_page * _pageSize)
        : filtered.skip((_page - 1) * _pageSize).take(_pageSize);
    final hasMore = studioInfiniteScroll && _page * _pageSize < filtered.length;

    final list = RefreshIndicator(
      color: tokens.primary,
      onRefresh: _load,
      child: SingleChildScrollView(
        key: studioInfiniteScroll ? null : ValueKey(('groups-page', _page)),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (MediaQuery.sizeOf(context).width >= 860) ...[
                V2PageHeader(
                  title: sectionTitle,
                  pageName: 'GROUPS',
                  badge: V2Badge(
                    label: '${filtered.length}',
                    variant: V2BadgeVariant.neutral,
                  ),
                ),
                const SizedBox(height: 16),
                ],
                StudioFilterToolbar(
                  search: StudioSearchField(
                    controller: _searchCtrl,
                    hintText: context.tr('groups.search_placeholder'),
                    onChanged: (_) => setState(() => _page = 1),
                  ),
                  filters: [
                    if (distinctPlatforms.isNotEmpty)
                      V2Select<String>(
                        value: _platformFilter,
                        width: 144,
                        tonal: true,
                        options: [
                          V2SelectOption(value: '', label: context.tr('common.all_platforms')),
                          for (final p in distinctPlatforms)
                            V2SelectOption(
                              value: p,
                              label: platformDisplayName(p),
                            ),
                        ],
                        onChanged: (v) => setState(() {
                          _platformFilter = v;
                          _page = 1;
                        }),
                      ),
                    V2Select<String>(
                      value: _sortBy,
                      width: 160,
                      tonal: true,
                      options: [
                        V2SelectOption(value: 'activity', label: context.tr('group_management.sort_recent')),
                        V2SelectOption(value: 'inactive', label: context.tr('group_management.sort_inactive')),
                        V2SelectOption(value: 'name', label: context.tr('group_management.sort_name')),
                      ],
                      onChanged: (v) => setState(() {
                        _sortBy = v;
                        _page = 1;
                      }),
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
                          context.tr('group_management.selected', {'count': '${_selectedKeys.length}'}),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.foreground,
                          ),
                        ),
                        V2Button(
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.sm,
                          label: context.tr('app_native.ui.groups_players.s015'),
                          onPressed: () => _runBatch('enable'),
                        ),
                        V2Button(
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.sm,
                          label: context.tr('app_native.ui.groups_players.s016'),
                          onPressed: () => _runBatch('disable'),
                        ),
                        V2Button(
                          variant: V2ButtonVariant.destructive,
                          size: V2ButtonSize.sm,
                          label: context.tr(
                            _statusTab == 'active'
                                ? 'group_management.batch'
                                : 'group_management.batch_remove',
                          ),
                          onPressed: () => _runBatch(
                            _statusTab == 'active' ? 'leave' : 'delete',
                          ),
                        ),
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.sm,
                          label: context.tr('group_management.clear'),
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
                    title: l10n.t('common.empty'),
                  )
                else
                  StudioGroupedSection(
                    children: [
                      for (final g in pageItems)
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
                              ManagementAvatar(record: g, group: true),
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
                              context.tr('app_native.ui.groups_players.s019', {'p0': '${g['remark']}'}),
                          ].join(' · '),
                          badge: g['left'] == true
                              ? V2Badge(
                                  label: context.tr('groups.tab_archived'),
                                  variant: V2BadgeVariant.neutral,
                                )
                              : '${g['activeLog'] ?? ''}'.isEmpty ||
                                      g['activeLog'] == false
                                  ? null
                                  : _logBadge(context, g),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              V2Button(
                                variant: V2ButtonVariant.ghost,
                                size: V2ButtonSize.icon,
                                icon: LucideIcons.messageCircle,
                                tooltip: context.tr('app_native.ui.groups_players.s020'),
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
                if (hasMore)
                  StudioLoadMoreIndicator(
                    onLoadMore: () => setState(() => _page++),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    final paged = _ManagementListPagination(
      page: _page,
      pageCount: _loading ? 1 : _pageCount(filtered.length, _pageSize),
      onPageChanged: (page) => setState(() => _page = page),
      pageSize: _pageSize,
      onPageSizeChanged: (n) => setState(() {
        _pageSize = n;
        _page = 1;
      }),
      child: StudioLoadMore(
        hasMore: hasMore,
        onLoadMore: () => setState(() => _page++),
        child: list,
      ),
    );
    // The group rows are grouped cards; give them the settings canvas.
    return StudioGroupedStyleScope.isGroupedSheet(context)
        ? StudioCanvas(
            color: StudioGroupedStyleScope.areaColor(context),
            child: paged,
          )
        : paged;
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
    final scope = _groupAccountScope(d);
    final adapterId = '${scope['adapterId'] ?? ''}';
    final endpointId = '${scope['endpointId'] ?? ''}';
    final official = extractDataMaps(d['accounts']).where((a) =>
        a['platform'] == 'qq_official' && a['left'] != true &&
        '${a['adapterId'] ?? ''}'.isNotEmpty).toList();
    if (official.isEmpty && plat == 'qq_official' && adapterId.isNotEmpty && d['left'] != true) {
      official.add(d);
    }
    final selectedBot = official.where((a) => a['adapterId'] == _officialAccount).firstOrNull ??
        official.where((a) => a['connected'] == true).firstOrNull ?? official.firstOrNull;
    final memberAccount = plat == 'qq_official' ? selectedBot : null;
    final groupTitle = (d['name']?.toString().trim().isNotEmpty == true)
        ? d['name'].toString()
        : gid;
    final desktop = MediaQuery.sizeOf(context).width >= 860;
    final canvasBg = StudioGroupedStyleScope.canvasColor(context);
    final categories = [
      StudioSettingsCategory(id: 'settings', icon: LucideIcons.settings, title: context.tr('app_native.ui.groups_players.s024')),
      if (official.isNotEmpty)
        StudioSettingsCategory(id: 'official', icon: LucideIcons.bot, title: context.tr('qq_manage.tab')),
      StudioSettingsCategory(id: 'members', icon: LucideIcons.users, title: context.tr('groups.tab_members')),
      StudioSettingsCategory(id: 'plugins', icon: LucideIcons.puzzle, title: context.tr('groups.tab_plugins')),
      StudioSettingsCategory(id: 'ai', icon: LucideIcons.brain, title: context.tr('groups.ai_memory')),
      StudioSettingsCategory(id: 'logs', icon: LucideIcons.scrollText, title: context.tr('nav.logs')),
      StudioSettingsCategory(id: 'files', icon: LucideIcons.folderOpen, title: context.tr('groups.tab_files')),
    ];
    Widget groupHeaderCard({required bool showBackButton}) => V2PageHeader(
          title: groupTitle,
          leading: ManagementAvatar(record: d, group: true),
          description: '$gid · ${platformDisplayName(plat)}',
          showBack: showBackButton,
          onBack: _closeDetail,
          badge: g['left'] == true
              ? V2Badge(
                  label: context.tr('groups.tab_archived'),
                  variant: V2BadgeVariant.neutral,
                )
              : V2Badge(
                  label: d['enabled'] != false
                      ? context.tr('common.enabled')
                      : context.tr('common.inactive'),
                  variant: d['enabled'] != false
                      ? V2BadgeVariant.success
                      : V2BadgeVariant.neutral,
                  dot: true,
                ),
          actions: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              V2Button(
                variant: V2ButtonVariant.outline,
                size: V2ButtonSize.md,
                icon: LucideIcons.copy,
                label: context.tr('app_native.ui.groups_players.s021'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: gid));
                  showDataToast(
                    context,
                    context.tr('app_native.ui.groups_players.s022', {'p0': gid}),
                  );
                },
              ),
              V2Button(
                size: V2ButtonSize.md,
                icon: LucideIcons.messageCircle,
                label: context.tr('app_native.ui.groups_players.s023'),
                onPressed: () => StudioShellScope.navigate(
                  context,
                  '/chat?room=${Uri.encodeQueryComponent('group:$plat:$gid')}',
                ),
              ),
            ],
          ),
        );

    return StudioSettingsPageShell(
      drillController: _groupDrill,
      bodyOwnsScroll: true,
      fullBleedTop: false,
      onIndexBack: _closeDetail,
      pageTitle: groupTitle,
      mobileIndexTopBuilder: (_) => V2Card(
        padding: const EdgeInsets.all(14),
        child: groupHeaderCard(showBackButton: false),
      ),
      categories: categories,
      activeCategoryId: categories.any((item) => item.id == _detailTab) ? _detailTab : 'settings',
      onSelectCategory: (id) => setState(() => _detailTab = id),
      sectionBuilder: (context, part) => LayoutBuilder(builder: (context, pane) {
        final hPad = pane.maxWidth >= 640 ? 28.0 : 16.0;
    return StudioCanvas(
      color: canvasBg,
      child: StudioGroupedStyleScope(
        groupedSheet: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (desktop) ...[
              // Full-width 2nd-level workspace header on desktop
              Container(
                color: StudioGroupedStyleScope.cardColor(context),
                padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 14),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: groupHeaderCard(showBackButton: true),
                  ),
                ),
              ),
              Divider(height: 1, color: tokens.hairline),
            ],

            // Spacious centered workspace body
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: part == 'settings' ? 716 : 1040),
                  child: switch (part) {
                    'official' when official.isNotEmpty => QQGroupView(
                        key: ValueKey('official-$gid'),
                        group: gid,
                        accounts: official,
                        selectedId: selectedBot?['adapterId']?.toString(),
                        onSelected: (v) => setState(() => _officialAccount = v),
                        padding: hPad,
                      ),
                    'members' => GroupMembersManagerView(
                        key: ValueKey(('gm-$plat-$gid', _officialAccount)),
                        platform: plat,
                        groupId: gid,
                        adapterId: memberAccount?['adapterId']?.toString() ?? adapterId,
                        endpointId: memberAccount?['endpointId']?.toString() ?? endpointId,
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
                        aiEnabled: d['ai_enabled'] != false &&
                            features['ai_enabled'] != false,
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
                                title: context.tr('groups.tab_function'),
                                children: [
                                  StudioGroupedRow(
                                    title: context.tr('groups.feature_overall'),
                                    subtitle: d['enabled'] != false
                                        ? null
                                        : context.tr('groups.features_suspended'),
                                    trailing: V2Switch(
                                      value: d['enabled'] != false,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: context.tr('groups.feature_roll'),
                                    subtitle: context.tr('groups.feature_roll_hint'),
                                    trailing: V2Switch(
                                      value: features['roll_enabled'] != false,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'roll_enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: context.tr('groups.feature_reply'),
                                    subtitle: context.tr('groups.feature_reply_hint'),
                                    trailing: V2Switch(
                                      value: features['reply_enabled'] != false,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'reply_enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: context.tr('groups.feature_log'),
                                    subtitle: context.tr('groups.feature_log_hint'),
                                    trailing: V2Switch(
                                      value: features['log_enabled'] != false,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'log_enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: context.tr('groups.feature_plugin'),
                                    subtitle: context.tr('groups.feature_plugin_hint'),
                                    trailing: V2Switch(
                                      value:
                                          features['plugin_enabled'] != false,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'plugin_enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: context.tr('groups.ai_switch'),
                                    subtitle: context.tr('groups.ai_switch_desc'),
                                    trailing: V2Switch(
                                      value: d['ai_enabled'] != false &&
                                          features['ai_enabled'] != false,
                                      onChanged: (v) =>
                                          _patchGroup(g, {'ai_enabled': v}),
                                    ),
                                  ),
                                  StudioGroupedRow(
                                    title: context.tr('groups.lock'),
                                    subtitle: context.tr('groups.lock_hint'),
                                    trailing: V2Switch(
                                      key: const ValueKey('group-locked-switch'),
                                      value: d['locked'] == true,
                                      onChanged: (v) async {
                                        if (v &&
                                            !await showDestructiveConfirm(
                                              context,
                                              title: context.tr('groups.lock'),
                                              message: context.tr(
                                                'groups.lock_confirm',
                                                {'name': groupTitle},
                                              ),
                                              confirmLabel:
                                                  context.tr('groups.lock'),
                                            )) {
                                          return;
                                        }
                                        await _patchGroup(g, {'locked': v});
                                      },
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              StudioGroupedSection(
                                title: context.tr('app_native.ui.groups_players.s036'),
                                children: [
                                  StudioGroupedRow(
                                    title: context.tr('groups.remark'),
                                    value: '${d['remark'] ?? ''}'.isEmpty
                                        ? context.tr('common.not_set')
                                        : '${d['remark']}',
                                    showChevron: true,
                                    onTap: () async {
                                      final next = await showStudioInputDialog(
                                        context,
                                        title: context.tr('app_native.ui.groups_players.s039'),
                                        fieldLabel: context.tr('groups.remark'),
                                        initialValue: '${d['remark'] ?? ''}',
                                        cancelLabel: context.tr('common.cancel'),
                                        confirmLabel: context.tr('common.save'),
                                      );
                                      if (next != null) {
                                        await _patchGroup(g, {'remark': next});
                                      }
                                    },
                                  ),
                                  StudioGroupedRow(
                                    title: context.tr('groups.bot_card'),
                                    value: '${d['card'] ?? ''}'.isEmpty
                                        ? context.tr('groups.card_none')
                                        : '${d['card']}',
                                    showChevron: true,
                                    onTap: () async {
                                      final next = await showStudioInputDialog(
                                        context,
                                        title: context.tr('groups.bot_card'),
                                        fieldLabel: context.tr('groups.card_prompt'),
                                        initialValue: '${d['card'] ?? ''}',
                                        cancelLabel: context.tr('common.cancel'),
                                        confirmLabel: context.tr('common.save'),
                                      );
                                      if (next != null) {
                                        await _patchGroup(g, {'card': next});
                                      }
                                    },
                                  ),
                                  StudioGroupedRow(
                                    title: context.tr('groups.group_locale'),
                                    value: '${d['locale'] ?? ''}'.isEmpty
                                        ? context.tr('groups.locale_default')
                                        : '${d['locale']}',
                                    showChevron: true,
                                    onTap: () async {
                                      final chosen =
                                          await showStudioPopoverMenu<String>(
                                        context: context,
                                        minWidth: 180,
                                        entries: [
                                          for (final (code, lbl) in [
                                            ('', context.tr('groups.locale_default')),
                                            ('zh-Hans', context.tr('app_native.ui.groups_players.s046')),
                                            ('zh-Hant', context.tr('app_native.ui.groups_players.s047')),
                                            ('en', 'English (en)'),
                                            ('ja', context.tr('app_native.ui.groups_players.s048')),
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
                                    title: context.tr('groups.welcome_text'),
                                    value: '${d['welcome'] ?? ''}'.isEmpty
                                        ? context.tr('common.empty')
                                        : '${d['welcome']}',
                                    showChevron: true,
                                    onTap: () async {
                                      final vals = await showStudioFormDialog(
                                        context,
                                        title: context.tr('groups.welcome_text'),
                                        fields: [
                                          StudioFormFieldSpec(
                                            key: 'welcome',
                                            label: context.tr('groups.welcome_text'),
                                            initialValue: '${d['welcome'] ?? ''}',
                                            maxLines: 4,
                                          ),
                                          StudioFormFieldSpec(
                                            key: 'welcome_delay',
                                            label: context.tr('groups.welcome_delay'),
                                            initialValue: '${d['welcome_delay'] ?? ''}',
                                            keyboardType: TextInputType.number,
                                          ),
                                          StudioFormFieldSpec(
                                            key: 'welcome_cooldown',
                                            label: context.tr('groups.welcome_cooldown'),
                                            initialValue: '${d['welcome_cooldown'] ?? ''}',
                                            keyboardType: TextInputType.number,
                                          ),
                                        ],
                                        cancelLabel: context.tr('common.cancel'),
                                        confirmLabel: context.tr('common.save'),
                                      );
                                      if (vals != null) {
                                        await _patchGroup(g, {
                                          'welcome': vals['welcome'] ?? '',
                                          'welcome_delay': (vals['welcome_delay'] ?? '').trim(),
                                          'welcome_cooldown': (vals['welcome_cooldown'] ?? '').trim(),
                                        });
                                      }
                                    },
                                  ),
                                  StudioGroupedRow(
                                    title: context.tr('app_native.ui.groups_players.s049'),
                                    showChevron: true,
                                    onTap: () => _openGroupPersonaPicker(g),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              StudioGroupedSection(
                                title: context.tr('groups.danger_zone'),
                                children: [
                                  StudioGroupedRow(
                                    key: const ValueKey('group-leave-or-delete-row'),
                                    leading: Icon(
                                      LucideIcons.logOut,
                                      size: 18,
                                      color: tokens.destructive,
                                    ),
                                    title:
                                        g['left'] == true ? context.tr('app_native.ui.groups_players.s003') : context.tr('app_native.ui.groups_players.s002'),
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
      }),
    );
  }

  @override
  Widget buildSection(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final listView = _buildListView(context, constraints, tokens, l10n);
        final detail = _activeGroup == null
            ? null
            : _buildDetailPage(context, constraints, tokens);

        // The page slides as a whole (DataSectionState); this switcher only
        // follows a swipe back.
        return StudioDirectionalSwitcher(
          forward: _navForward,
          duration: Duration.zero,
          canSwipeBack: _activeGroup != null && !(_shell?.hasLocalBack ?? false),
          underlyingChild: _activeGroup != null ? listView : null,
          onSwipeBack: () {
            skipNextPageTransition();
            _closeDetail();
          },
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

class PlayersPage extends DataSectionPage {
  const PlayersPage({super.key, super.initialPart}) : super('/players');

  @override
  State<PlayersPage> createState() => _PlayersPageState();
}

class _PlayersPageState extends DataSectionState<PlayersPage> {
  int _pageSize = 20;
  final TextEditingController _searchCtrl = TextEditingController();
  String get _tab => selectedPart;

  @override
  String countFor(String part) => part == 'players' ? '${_players.length}' : '${_friends.length}';

  @override
  bool get detailOpen => _activePlayer != null;
  @override
  Object? get pageTransitionKey => _activePlayer == null
      ? null
      : '${_activePlayer!['platform']}:${_activePlayer!['userId'] ?? _activePlayer!['id']}';
  @override
  bool get pageTransitionForward => _navForward;

  @override
  void onPartChanged() {
    _page = 1;
    _activePlayer = null;
  }
  String _platformFilter = '';
  String _sortBy = 'cmds'; // cmds | trust | favor | name

  List<Map<String, dynamic>> _players = const [];
  List<Map<String, dynamic>> _friends = const [];
  Set<String> _masterKeys = const {};
  Set<String> _deleteFriendPlatforms = const {};
  bool _loading = true;
  int _page = 1;

  // Full 2nd-level Player detail page state
  Map<String, dynamic>? _activePlayer;
  String _playerDetailTab = 'overview';
  final _playerDrill = StudioDrillController();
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
    _playerDrill.dispose();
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
    final prevKey = _activePlayer == null
        ? null
        : '${_activePlayer!['platform']}:${_activePlayer!['userId'] ?? _activePlayer!['id']}';
    final nextKey = '${p['platform']}:${p['userId'] ?? p['id']}';
    setState(() {
      _navForward = true;
      _activePlayer = p;
      if (prevKey != nextKey) _playerDetailTab = 'overview';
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
        _page = _page.clamp(1, _pageCount(_matchingPlayers.length, _pageSize));
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Iterable<Map<String, dynamic>> get _matchingPlayers {
    final source = _tab == 'players' ? _players : _friends;
    final q = _searchCtrl.text.trim().toLowerCase();
    return source.where((p) {
      if (_platformFilter.isNotEmpty &&
          p['platform']?.toString() != _platformFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return '${p['nickname'] ?? ''} ${p['userId'] ?? ''} ${p['platform'] ?? ''}'
          .toLowerCase()
          .contains(q);
    });
  }

  Widget _buildListView(
    BuildContext context,
    BoxConstraints constraints,
    AppTokens tokens,
    AppLocalizations l10n,
  ) {
    final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
    final filtered = _matchingPlayers.toList();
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
    // Phones keep every loaded page and add the next near the end.
    final pageItems = studioInfiniteScroll
        ? filtered.take(_page * _pageSize)
        : filtered.skip((_page - 1) * _pageSize).take(_pageSize);
    final hasMore = studioInfiniteScroll && _page * _pageSize < filtered.length;

    final list = RefreshIndicator(
      color: tokens.primary,
      onRefresh: _load,
      child: SingleChildScrollView(
        key: studioInfiniteScroll ? null : ValueKey(('players-page', _page)),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (MediaQuery.sizeOf(context).width >= 860) ...[
                V2PageHeader(
                  title: sectionTitle,
                  pageName: 'PLAYERS',
                  badge: V2Badge(
                    label: '${filtered.length}',
                    variant: V2BadgeVariant.neutral,
                  ),
                ),
                const SizedBox(height: 16),
                ],
                StudioFilterToolbar(
                  search: StudioSearchField(
                    controller: _searchCtrl,
                    hintText: context.tr('players.search'),
                    onChanged: (_) => setState(() => _page = 1),
                  ),
                  filters: [
                    if (platforms.isNotEmpty)
                      V2Select<String>(
                        value: _platformFilter,
                        width: 140,
                        tonal: true,
                        options: [
                          V2SelectOption(value: '', label: context.tr('common.all_platforms')),
                          for (final pl in platforms)
                            V2SelectOption(
                              value: pl,
                              label: platformDisplayName(pl),
                            ),
                        ],
                        onChanged: (v) => setState(() {
                          _platformFilter = v;
                          _page = 1;
                        }),
                      ),
                    V2Select<String>(
                      value: _sortBy,
                      width: 126,
                      tonal: true,
                      options: [
                        V2SelectOption(value: 'cmds', label: context.tr('app_native.ui.groups_players.s057')),
                        V2SelectOption(value: 'trust', label: context.tr('app_native.ui.groups_players.s058')),
                        V2SelectOption(value: 'favor', label: context.tr('app_native.ui.groups_players.s059')),
                        V2SelectOption(value: 'name', label: context.tr('app_native.ui.groups_players.s060')),
                      ],
                      onChanged: (v) => setState(() {
                        _sortBy = v;
                        _page = 1;
                      }),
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
                    title: l10n.t('common.empty'),
                  )
                else
                  StudioGroupedSection(
                    children: [
                      for (final p in pageItems)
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
                            final isSelected = _activePlayer != null &&
                                '${_activePlayer!['platform'] ?? 'onebot_v11'}:${_activePlayer!['userId'] ?? _activePlayer!['id'] ?? ''}' ==
                                    '$plat:$uid';
                            return StudioGroupedRow(
                              leading: ManagementAvatar(
                                record: p,
                                group: false,
                              ),
                              title: (p['nickname']?.toString().trim().isNotEmpty ==
                                      true)
                                  ? p['nickname'].toString()
                                  : (uid.isNotEmpty ? uid : '—'),
                              titleColor: isSelected ? tokens.primary : null,
                              subtitle:
                                  context.tr('app_native.ui.groups_players.s061', {'p0': uid, 'p1': platformDisplayName(plat), 'p2': '${p['cmdCount'] ?? 0}', 'p3': '${p['favor'] ?? 0}'}),
                              badge: isMaster
                                  ? V2Badge(
                                      label: context.tr('banlist.perm_master'),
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
                                    tooltip: context.tr('common.private_chat'),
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
                if (hasMore)
                  StudioLoadMoreIndicator(
                    onLoadMore: () => setState(() => _page++),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    final paged = _ManagementListPagination(
      page: _page,
      pageCount: _loading ? 1 : _pageCount(filtered.length, _pageSize),
      onPageChanged: (page) => setState(() => _page = page),
      pageSize: _pageSize,
      onPageSizeChanged: (n) => setState(() {
        _pageSize = n;
        _page = 1;
      }),
      child: StudioLoadMore(
        hasMore: hasMore,
        onLoadMore: () => setState(() => _page++),
        child: list,
      ),
    );
    // The player rows are grouped cards; give them the settings canvas.
    return StudioGroupedStyleScope.isGroupedSheet(context)
        ? StudioCanvas(
            color: StudioGroupedStyleScope.areaColor(context),
            child: paged,
          )
        : paged;
  }

  // Same layout as a group's detail: a full page whose left menu (narrow:
  // index rows) opens each part of the player's data.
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
    final trust = (p['trustLevel'] as num?)?.toInt() ?? 0;
    final desktop = MediaQuery.sizeOf(context).width >= 860;
    final canvasBg = StudioGroupedStyleScope.canvasColor(context);
    final categories = [
      StudioSettingsCategory(id: 'overview', icon: LucideIcons.userRound, title: context.tr('players.tab_info')),
      StudioSettingsCategory(id: 'cards', icon: LucideIcons.idCard, title: context.tr('players.tab_cards')),
      StudioSettingsCategory(id: 'settings', icon: LucideIcons.slidersHorizontal, title: context.tr('players.tab_settings')),
      StudioSettingsCategory(id: 'lua', icon: LucideIcons.puzzle, title: context.tr('players.tab_plugins')),
      StudioSettingsCategory(id: 'groups', icon: LucideIcons.users, title: context.tr('players.detail_groups')),
      StudioSettingsCategory(id: 'bindings', icon: LucideIcons.link, title: context.tr('app_native.ui.groups_players.bindings')),
    ];
    Widget header({required bool showBackButton}) => V2PageHeader(
          title: nick,
          leading: ManagementAvatar(record: p, group: false),
          description: '$uid · ${platformDisplayName(plat)}',
          showBack: showBackButton,
          onBack: _closeDetail,
          badge: _masterKeys.contains('$plat:$uid') || trust >= 256
              ? V2Badge(label: context.tr('banlist.perm_master'), variant: V2BadgeVariant.info)
              : (trust > 0
                  ? V2Badge(label: 'T$trust', variant: V2BadgeVariant.success)
                  : null),
          actions: V2Button(
            variant: V2ButtonVariant.outline,
            size: V2ButtonSize.md,
            icon: LucideIcons.copy,
            label: context.tr('app_native.ui.shared_detail.s083'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: uid));
              showDataToast(context, context.tr('app_native.ui.shared_detail.s084', {'p0': uid}));
            },
          ),
        );

    return StudioSettingsPageShell(
      drillController: _playerDrill,
      bodyOwnsScroll: true,
      fullBleedTop: false,
      onIndexBack: _closeDetail,
      pageTitle: nick,
      mobileIndexTopBuilder: (_) => V2Card(
        padding: const EdgeInsets.all(14),
        child: header(showBackButton: false),
      ),
      categories: categories,
      activeCategoryId: categories.any((c) => c.id == _playerDetailTab)
          ? _playerDetailTab
          : 'overview',
      onSelectCategory: (id) => setState(() => _playerDetailTab = id),
      sectionBuilder: (context, part) => LayoutBuilder(builder: (context, pane) {
        final hPad = pane.maxWidth >= 640 ? 28.0 : 16.0;
        return StudioCanvas(
          color: canvasBg,
          child: StudioGroupedStyleScope(
            groupedSheet: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (desktop) ...[
                  Container(
                    color: StudioGroupedStyleScope.cardColor(context),
                    padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 14),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 960),
                        child: header(showBackButton: true),
                      ),
                    ),
                  ),
                  Divider(height: 1, color: tokens.hairline),
                ],
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: PlayerDetailView(
                        key: ValueKey('player-detail-$plat-$uid-$part'),
                        platform: plat,
                        userId: uid,
                        initialData: p,
                        section: part,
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
      }),
    );
  }

  @override
  Widget buildSection(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final listView = _buildListView(context, constraints, tokens, l10n);
        final detail = _activePlayer == null
            ? null
            : _buildDetailPage(context, constraints, tokens);

        // The page slides as a whole (DataSectionState); this switcher only
        // follows a swipe back.
        return StudioDirectionalSwitcher(
          forward: _navForward,
          duration: Duration.zero,
          canSwipeBack: _activePlayer != null && !(_shell?.hasLocalBack ?? false),
          underlyingChild: _activePlayer != null ? listView : null,
          onSwipeBack: () {
            skipNextPageTransition();
            _closeDetail();
          },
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
