import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/core_api_client.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/v2_ui.dart';
import 'data_section_page.dart';
import 'groups_players_pages.dart';
import 'shared_detail_views.dart';

enum _LogTab {
  logs('/api/logs', 'lastAt', 'logs.search_ph'),
  sessions('/api/game-sessions', 'status', 'logs.session_search_ph');

  const _LogTab(this.path, this.defaultSort, this.searchHint);

  final String path;
  final String defaultSort;
  final String searchHint;

  List<(String, String)> get sortFields => switch (this) {
    logs => const [
      ('lastAt', 'logs.col_last'),
      ('createdAt', 'logs.col_created'),
      ('name', 'logs.col_name'),
      ('group', 'logs.col_group'),
      ('status', 'logs.col_status'),
      ('count', 'logs.col_count'),
      ('storage', 'logs.col_storage'),
      ('game', 'logs.col_game'),
      ('creator', 'logs.col_creator'),
    ],
    sessions => const [
      ('status', 'logs.session_status'),
      ('createdAt', 'logs.col_created'),
      ('name', 'logs.session_name'),
      ('code', 'logs.session_code'),
      ('logCount', 'logs.log_stats'),
    ],
  };
}

enum _ExportFormat {
  txt('TXT'),
  csv('CSV (Excel)'),
  html('HTML');

  const _ExportFormat(this.label);
  final String label;
}

enum _LogAction { download, upload, end, delete }

class _LogList {
  _LogList(this.sort);
  String sort;
  bool descending = true;
  int page = 1;
  int total = 0;
  int request = 0;
  bool loading = true;
  Object? error;
  List<_LogRecord> items = const [];
}

class _LogRecord {
  const _LogRecord(this.tab, this.data);

  final _LogTab tab;
  final Map<String, dynamic> data;

  bool get isSession => tab == _LogTab.sessions;
  String get id =>
      (isSession ? data['code'] ?? data['id'] : data['id'])?.toString() ?? '';
  (_LogTab, String) get key => (tab, id);
  String get path => '${tab.path}/${Uri.encodeComponent(id)}';
  bool get active => data['active'] == true || data['status'] == 'active';
  bool get canExport => !isSession || number('logCount') != 0;

  String text(String key) => data[key]?.toString().trim() ?? '';
  num? number(String key) => num.tryParse(text(key));
  String joined(String key) {
    final list = data[key];
    return list is List ? list.join(' · ') : '';
  }

  String name(AppLocalizations l10n) => text('name').isNotEmpty
      ? text('name')
      : isSession
      ? l10n.t('logs.unnamed_session')
      : id;

  Map<String, String> groupNames(AppLocalizations l10n) {
    final groups = data['groups'];
    final names = data['groupNames'];
    return {
      if (groups is List)
        for (final id in groups.whereType<String>())
          id:
              names is Map &&
                  names[id] is String &&
                  (names[id] as String).trim().isNotEmpty
              ? names[id] as String
              : '${l10n.t('logs.group')} $id',
    };
  }

  String filename(_ExportFormat format) {
    final group = text('groupId');
    final label = text('name').isNotEmpty ? text('name') : 'log$id';
    final base = isSession ? 'cross_game_$id' : 'q_${group}_$label';
    return '$base.${format.name}';
  }

  Future<Uint8List> export(
    CoreApiClient api,
    AppLocalizations l10n,
    _ExportFormat format,
  ) {
    return isSession
        ? api.downloadAttachment(
            '$path/export',
            postBody: {'format': format.name, 'groupNames': groupNames(l10n)},
          )
        : api.downloadAttachment('$path/export?format=${format.name}');
  }
}

class GameLogsPage extends DataSectionPage {
  const GameLogsPage({super.key, super.initialPart}) : super('/logs');

  @override
  State<GameLogsPage> createState() => _GameLogsPageState();
}

class _GameLogsPageState extends DataSectionState<GameLogsPage> {
  static const _pageSize = 20;
  final _searchCtrl = TextEditingController();
  final _lists = {
    for (final tab in _LogTab.values) tab: _LogList(tab.defaultSort),
  };
  final _actions = <(_LogTab, String), _LogAction>{};
  _LogTab get _tab => _LogTab.values.byName(selectedPart);

  @override
  String countFor(String part) => '${_lists[_LogTab.values.byName(part)]!.total}';

  String _query = '';
  Timer? _searchTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload({bool firstPage = false}) async {
    await Future.wait(
      _LogTab.values.map((tab) => _load(tab, page: firstPage ? 1 : null)),
    );
  }

  Future<void> _load(_LogTab tab, {int? page}) async {
    if (!mounted) return;
    final list = _lists[tab]!;
    final api = context.read<AppState>().api;
    final nextPage = page ?? list.page;
    final request = ++list.request;
    setState(() {
      list.page = nextPage;
      list.loading = true;
      list.error = null;
    });
    try {
      final params = Uri(
        queryParameters: {
          'page': '$nextPage',
          'size': '$_pageSize',
          'sort': list.sort,
          'dir': list.descending ? 'desc' : 'asc',
          if (_query.isNotEmpty) 'q': _query,
        },
      ).query;
      final raw = await api.getJson('${tab.path}?$params');
      if (!mounted || request != list.request) return;
      if (raw is! List &&
          (raw is! Map || (raw['items'] is! List && raw[tab.name] is! List))) {
        throw const FormatException('Invalid log list');
      }
      final rows = extractDataMaps(raw, [tab.name]);
      final total = raw is Map && raw['total'] is num
          ? (raw['total'] as num).toInt()
          : rows.length;
      final serverPage = raw is Map && raw['page'] is num
          ? (raw['page'] as num).toInt()
          : nextPage;
      final lastPage = math.max(1, (total / _pageSize).ceil());
      if (serverPage > lastPage) {
        await _load(tab, page: lastPage);
        return;
      }
      final pageRows = raw is Map && raw['total'] is num
          ? rows
          : rows.skip((serverPage - 1) * _pageSize).take(_pageSize);
      setState(() {
        list.items = pageRows.map((row) => _LogRecord(tab, row)).toList();
        list.total = total;
        list.page = serverPage;
        list.loading = false;
      });
    } catch (error) {
      if (!mounted || request != list.request) return;
      setState(() {
        list.error = error;
        list.loading = false;
      });
    }
  }

  void _searchChanged(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(
      const Duration(milliseconds: 300),
      () => _search(value),
    );
  }

  void _search(String value) {
    _searchTimer?.cancel();
    final query = value.trim();
    if (query == _query) return;
    _query = query;
    unawaited(_reload(firstPage: true));
  }

  Future<void> _runAction(
    _LogRecord record,
    _LogAction action,
    String errorLabel,
    Future<void> Function() run,
  ) async {
    if (!mounted || _actions.containsKey(record.key)) return;
    setState(() => _actions[record.key] = action);
    try {
      await run();
    } catch (error) {
      if (mounted) showDataToast(context, '$errorLabel · $error');
    } finally {
      if (mounted) setState(() => _actions.remove(record.key));
    }
  }

  void _preview(_LogRecord record) {
    final l10n = AppLocalizations.of(context);
    final api = context.read<AppState>().api;
    showStudioDesktopModal<void>(
      context,
      title: record.name(l10n),
      subtitle: record.isSession
          ? '${l10n.t('logs.session_code')} ${record.id}'
          : '#${record.id}',
      child: _TranscriptPreview(
        load: (format) => record.export(api, l10n, format),
        filename: record.filename,
        onUpload: () => _upload(record),
      ),
    );
  }

  Future<void> _downloadWithFormat(
    _LogRecord record,
    _ExportFormat format,
  ) async {
    final l10n = AppLocalizations.of(context);
    await _runAction(
      record,
      _LogAction.download,
      l10n.t(
        record.isSession ? 'logs.cross_export_fail' : 'common.operation_fail',
      ),
      () async {
        final bytes = await record.export(
          context.read<AppState>().api,
          l10n,
          format,
        );
        if (!mounted) return;
        await saveDownloadedBytes(
          context,
          filename: record.filename(format),
          bytes: bytes,
        );
      },
    );
  }

  Future<void> _chooseDownload(BuildContext anchor, _LogRecord record) async {
    final format = await showStudioPopoverMenu<_ExportFormat>(
      context: anchor,
      entries: [
        for (final format in _ExportFormat.values)
          StudioPopoverItem(
            value: format,
            label: format.label,
            icon: LucideIcons.download,
          ),
      ],
    );
    if (!mounted || format == null) return;
    await _downloadWithFormat(record, format);
  }

  Future<void> _openNarrowMoreMenu(
    BuildContext anchor,
    _LogRecord record,
  ) async {
    final l10n = AppLocalizations.of(context);
    final action = _actions[record.key];
    final canAct = action == null && record.id.isNotEmpty;
    final canExport = canAct && record.canExport;
    final choice = await showStudioPopoverMenu<String>(
      context: anchor,
      alignRight: true,
      minWidth: 184,
      entries: [
        if (canExport) ...[
          for (final format in _ExportFormat.values)
            StudioPopoverItem(
              value: 'download_${format.name}',
              label: '${l10n.t('common.download')} ${format.label}',
              icon: LucideIcons.download,
            ),
          StudioPopoverItem(
            value: 'upload',
            label: l10n.t('common.upload'),
            icon: LucideIcons.cloudUpload,
          ),
        ],
        if (canAct) ...[
          if (canExport) const StudioPopoverDivider(),
          StudioPopoverItem(
            value: 'delete',
            label: l10n.t('common.delete'),
            icon: LucideIcons.trash2,
            destructive: true,
          ),
        ],
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'download_txt':
        await _downloadWithFormat(record, _ExportFormat.txt);
      case 'download_csv':
        await _downloadWithFormat(record, _ExportFormat.csv);
      case 'download_html':
        await _downloadWithFormat(record, _ExportFormat.html);
      case 'upload':
        await _upload(record);
      case 'delete':
        await _delete(record);
    }
  }

  Future<void> _upload(_LogRecord record) async {
    final l10n = AppLocalizations.of(context);
    await _runAction(
      record,
      _LogAction.upload,
      l10n.t('groups.log_upload_fail'),
      () async {
        final response = await context.read<AppState>().api.postJson(
          '${record.path}/upload',
          body: record.isSession
              ? {'groupNames': record.groupNames(l10n)}
              : null,
          timeout: const Duration(seconds: 60),
        );
        if (!mounted) return;
        final url = response is Map ? response['url']?.toString() ?? '' : '';
        if (url.isEmpty) {
          showDataToast(context, l10n.t('app_native.ui.logs_files.s003'));
          return;
        }
        await showLogUploadResult(context, url);
      },
    );
  }

  Future<void> _end(_LogRecord record) async {
    final l10n = AppLocalizations.of(context);
    final params = {'name': record.name(l10n), 'code': record.id};
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.t('logs.end_session_title')),
        content: Text(l10n.t('logs.end_session_desc', params)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.t('common.cancel')),
          ),
          V2Button(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            label: l10n.t('logs.end_session'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _runAction(
      record,
      _LogAction.end,
      l10n.t('logs.end_session_fail'),
      () async {
        await context.read<AppState>().api.putJson(record.path);
        if (!mounted) return;
        showDataToast(context, l10n.t('logs.session_ended_toast', params));
        await _reload();
      },
    );
  }

  Future<void> _delete(_LogRecord record) async {
    final l10n = AppLocalizations.of(context);
    final name = record.name(l10n);
    final params = {
      'name': name,
      'id': record.id,
      'code': record.id,
      'count': '${record.number('logCount') ?? 0}',
      'size': formatByteSize(record.number('storageBytes')),
      'imageSize': formatByteSize(record.number('imageBytes')),
    };
    final confirmed = await showDestructiveConfirm(
      context,
      title: l10n.t(
        record.isSession
            ? 'logs.delete_session_title'
            : 'logs.delete_log_title',
      ),
      message: l10n.t(
        record.isSession ? 'logs.delete_session_desc' : 'logs.delete_log_desc',
        params,
      ),
      confirmLabel: l10n.t('common.delete'),
    );
    if (!mounted || !confirmed) return;
    await _runAction(
      record,
      _LogAction.delete,
      l10n.t(
        record.isSession ? 'logs.delete_session_fail' : 'common.delete_fail',
      ),
      () async {
        await context.read<AppState>().api.deleteJson(record.path);
        if (!mounted) return;
        showDataToast(
          context,
          l10n.t(
            record.isSession ? 'logs.session_deleted_toast' : 'logs.deleted',
            params,
          ),
        );
        await _reload();
      },
    );
  }

  (String, V2BadgeVariant) _statusFor(_LogRecord record) {
    return record.isSession
        ? (
            record.active ? 'logs.session_active' : 'logs.session_ended',
            record.active ? V2BadgeVariant.success : V2BadgeVariant.neutral,
          )
        : switch (record.number('status')) {
            0 => ('logs.status_active', V2BadgeVariant.success),
            1 => ('logs.status_paused', V2BadgeVariant.warning),
            2 => ('logs.status_ended', V2BadgeVariant.neutral),
            _ when record.active || record.data['recording'] == true => (
              'logs.status_active',
              V2BadgeVariant.success,
            ),
            _ => ('—', V2BadgeVariant.neutral),
          };
  }

  String _storageLabel(_LogRecord record, AppLocalizations l10n) {
    final imageBytes = record.number('imageBytes') ?? 0;
    final storage =
        record.number('storageBytes') ??
        record.number('storageSize') ??
        record.number('size');
    return [
      if (storage != null) formatByteSize(storage),
      if (imageBytes > 0)
        l10n.t('logs.storage_images', {'size': formatByteSize(imageBytes)}),
    ].join(' · ');
  }

  Widget _buildWideTable(
    List<_LogRecord> rows,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final isSessions = _tab == _LogTab.sessions;
    final headerStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: tokens.mutedForeground,
    );
    return Container(
      key: ValueKey('logs-wide-table-${_tab.name}'),
      decoration: BoxDecoration(
        color: StudioGroupedStyleScope.cardColor(context),
        borderRadius: BorderRadius.circular(tokens.r(14)),
        border: Border.all(color: tokens.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: tokens.surface.withValues(alpha: 0.65),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    l10n.t(isSessions ? 'logs.session_name' : 'logs.col_name'),
                    style: headerStyle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: Text(
                    l10n.t(
                      isSessions ? 'logs.joined_groups' : 'logs.col_group',
                    ),
                    style: headerStyle,
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 84,
                  child: Text(
                    l10n.t(
                      isSessions ? 'logs.session_status' : 'logs.col_status',
                    ),
                    style: headerStyle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: Text(
                    l10n.t(
                      isSessions ? 'logs.log_stats' : 'logs.col_storage',
                    ),
                    style: headerStyle,
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 140,
                  child: Text(
                    l10n.t(isSessions ? 'logs.col_created' : 'logs.col_last'),
                    style: headerStyle,
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: isSessions ? 220 : 196,
                  child: Text(
                    l10n.t('common.actions'),
                    style: headerStyle,
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: tokens.hairline),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: tokens.hairline),
            _buildWideTableRow(rows[i], l10n, tokens, isSessions: isSessions),
          ],
        ],
      ),
    );
  }

  Widget _buildWideTableRow(
    _LogRecord record,
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isSessions,
  }) {
    final action = _actions[record.key];
    final canAct = action == null && record.id.isNotEmpty;
    final canExport = canAct && record.canExport;
    final status = _statusFor(record);
    final identifier = isSessions
        ? '${l10n.t('logs.session_code')} ${record.id}'
        : '#${record.id}';
    final groupCol = isSessions
        ? record
            .groupNames(l10n)
            .entries
            .map((g) => '${g.value} (${g.key})')
            .join(' · ')
        : [
            record.text('groupName'),
            record.text('groupId'),
          ].where((v) => v.isNotEmpty).toSet().join(' · ');
    final subMeta = isSessions
        ? [
            if (record.joined('gms').isNotEmpty) 'GM ${record.joined('gms')}',
            if (record.joined('players').isNotEmpty) record.joined('players'),
          ].join(' · ')
        : [
            record.text('gameName'),
            record.text('gameCode'),
            record.text('gmId'),
          ].where((v) => v.isNotEmpty).join(' · ');
    final statsPrimary = isSessions
        ? l10n.t('logs.log_stats_value', {
            'total': '${record.number('logCount') ?? 0}',
            'active': '${record.number('activeLogs') ?? 0}',
            'paused': '${record.number('pausedLogs') ?? 0}',
            'ended': '${record.number('endedLogs') ?? 0}',
          })
        : '${record.number('count') ?? record.number('messageCount') ?? '—'}';
    final storageText = isSessions ? '' : _storageLabel(record, l10n);
    final timePrimary =
        isSessions ? record.text('createdAt') : record.text('lastAt');
    final timeSecondary = isSessions ? '' : record.text('createdAt');

    return InkWell(
      key: ValueKey(record.key),
      onTap: canExport ? () => _preview(record) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.name(l10n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.foreground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subMeta.isEmpty ? identifier : '$identifier · $subMeta',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                      color: tokens.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: Text(
                groupCol.isEmpty ? '—' : groupCol,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: tokens.foreground),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 84,
              child: Align(
                alignment: Alignment.centerLeft,
                child: V2Badge(
                  label: l10n.t(status.$1),
                  variant: status.$2,
                  dot: true,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    statsPrimary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: tokens.foreground),
                  ),
                  if (storageText.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      storageText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.mutedForeground,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 140,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    timePrimary.isEmpty ? '—' : timePrimary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: tokens.foreground),
                  ),
                  if (timeSecondary.isNotEmpty &&
                      timeSecondary != timePrimary) ...[
                    const SizedBox(height: 2),
                    Text(
                      timeSecondary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: tokens.mutedForeground,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: isSessions ? 220 : 196,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 4,
                runSpacing: 4,
                children: [
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: LucideIcons.eye,
                    tooltip: l10n.t('app_native.ui.game_logs.preview'),
                    onPressed: canExport ? () => _preview(record) : null,
                  ),
                  Builder(
                    builder: (anchor) => V2Button(
                      variant: V2ButtonVariant.outline,
                      size: V2ButtonSize.sm,
                      icon: LucideIcons.download,
                      trailingIcon: LucideIcons.chevronDown,
                      label: l10n.t('common.download'),
                      loading: action == _LogAction.download,
                      onPressed: canExport
                          ? () => _chooseDownload(anchor, record)
                          : null,
                    ),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: LucideIcons.cloudUpload,
                    tooltip: l10n.t('app_native.ui.logs_files.s026'),
                    loading: action == _LogAction.upload,
                    onPressed: canExport ? () => _upload(record) : null,
                  ),
                  if (isSessions && record.active)
                    V2Button(
                      variant: V2ButtonVariant.ghost,
                      size: V2ButtonSize.icon,
                      icon: LucideIcons.circleStop,
                      tooltip: l10n.t('logs.end_session'),
                      loading: action == _LogAction.end,
                      onPressed: canAct ? () => _end(record) : null,
                    ),
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: LucideIcons.trash2,
                    tooltip: l10n.t('common.delete'),
                    destructiveText: true,
                    loading: action == _LogAction.delete,
                    onPressed: canAct ? () => _delete(record) : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recordCard(_LogRecord record, AppLocalizations l10n) {
    final action = _actions[record.key];
    final canAct = action == null && record.id.isNotEmpty;
    final canExport = canAct && record.canExport;
    final status = _statusFor(record);
    final storageText = _storageLabel(record, l10n);
    final facts = record.isSession
        ? [
            ('logs.col_created', record.text('createdAt')),
            ('GM', record.joined('gms')),
            ('logs.players', record.joined('players')),
            (
              'logs.joined_groups',
              record
                  .groupNames(l10n)
                  .entries
                  .map((group) => '${group.value} (${group.key})')
                  .join(' · '),
            ),
            (
              'logs.log_stats',
              l10n.t('logs.log_stats_value', {
                'total': '${record.number('logCount') ?? 0}',
                'active': '${record.number('activeLogs') ?? 0}',
                'paused': '${record.number('pausedLogs') ?? 0}',
                'ended': '${record.number('endedLogs') ?? 0}',
              }),
            ),
          ]
        : [
            (
              'logs.col_group',
              [
                record.text('groupName'),
                record.text('groupId'),
              ].where((value) => value.isNotEmpty).toSet().join(' · '),
            ),
            (
              'logs.col_count',
              '${record.number('count') ?? record.number('messageCount') ?? '—'}',
            ),
            ('logs.col_storage', storageText),
            (
              'logs.col_game',
              [
                record.text('gameName'),
                record.text('gameCode'),
              ].where((value) => value.isNotEmpty).join(' · '),
            ),
            ('logs.col_creator', record.text('gmId')),
            ('logs.col_last', record.text('lastAt')),
          ];
    return _LogRecordCard(
      key: ValueKey(record.key),
      name: record.name(l10n),
      identifier: record.isSession
          ? '${l10n.t('logs.session_code')} ${record.id}'
          : '#${record.id}',
      status: V2Badge(label: l10n.t(status.$1), variant: status.$2, dot: true),
      facts: facts.where((f) => f.$2.isNotEmpty).toList(),
      onPreview: canExport ? () => _preview(record) : null,
      actions: [
        V2Button(
          variant: V2ButtonVariant.outline,
          size: V2ButtonSize.sm,
          icon: LucideIcons.eye,
          label: l10n.t('app_native.ui.game_logs.preview'),
          onPressed: canExport ? () => _preview(record) : null,
        ),
        if (record.isSession && record.active)
          V2Button(
            variant: V2ButtonVariant.outline,
            size: V2ButtonSize.sm,
            icon: LucideIcons.circleStop,
            label: l10n.t('logs.end_session'),
            loading: action == _LogAction.end,
            onPressed: canAct ? () => _end(record) : null,
          ),
        Builder(
          builder: (anchor) => V2Button(
            key: ValueKey('log-more-${record.id}'),
            variant: V2ButtonVariant.outline,
            size: V2ButtonSize.sm,
            icon: LucideIcons.ellipsis,
            label: l10n.t('common.more_actions'),
            loading: action == _LogAction.download ||
                action == _LogAction.upload ||
                action == _LogAction.delete,
            onPressed:
                canAct ? () => _openNarrowMoreMenu(anchor, record) : null,
          ),
        ),
      ],
    );
  }

  @override
  Widget buildSection(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final list = _lists[_tab]!;
    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
        return RefreshIndicator(
          color: tokens.primary,
          onRefresh: _reload,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 32),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1040),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (MediaQuery.sizeOf(context).width >= 860)
                    V2PageHeader(
                      title: sectionTitle,
                      badge: V2Badge(label: '${list.total}', variant: V2BadgeVariant.neutral),
                      description: l10n.t('logs.subtitle'),
                      actions: Align(
                        alignment: Alignment.centerLeft,
                        child: V2Button(
                          variant: V2ButtonVariant.outline,
                          icon: LucideIcons.refreshCw,
                          label: l10n.t('common.refresh'),
                          onPressed: () => _reload(),
                        ),
                      ),
                    )
                    else
                      StudioGroupedSection(children: [
                        StudioGroupedRow(
                          leading: Icon(LucideIcons.refreshCw, size: 19, color: tokens.primary),
                          title: l10n.t('common.refresh'),
                          value: '${list.total}',
                          onTap: _reload,
                        ),
                      ]),
                    const SizedBox(height: 16),
                    StudioFilterToolbar(
                      search: StudioSearchField(
                        controller: _searchCtrl,
                        hintText: l10n.t(_tab.searchHint),
                        onChanged: _searchChanged,
                        onSubmitted: _search,
                        onClear: () => _search(''),
                      ),
                      filters: [
                        V2Select<String>(
                          value: list.sort,
                          width: 148,
                          tonal: true,
                          options: [
                            for (final (field, label) in _tab.sortFields)
                              V2SelectOption(
                                value: field,
                                label: l10n.t(label),
                              ),
                          ],
                          onChanged: (sort) {
                            list.sort = sort;
                            _load(_tab, page: 1);
                          },
                        ),
                        V2Button(
                          variant: V2ButtonVariant.outline,
                          icon: list.descending
                              ? LucideIcons.arrowDown
                              : LucideIcons.arrowUp,
                          label: l10n.t(
                            list.descending
                                ? 'logs.sort_desc'
                                : 'logs.sort_asc',
                          ),
                          onPressed: () {
                            list.descending = !list.descending;
                            _load(_tab, page: 1);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (list.loading)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else if (list.error != null)
                      V2EmptyState(
                        icon: LucideIcons.circleAlert,
                        title: l10n.t('common.load_fail'),
                        description: '${list.error}',
                        action: V2Button(
                          label: l10n.t('common.retry'),
                          onPressed: () => _load(_tab),
                        ),
                      )
                    else if (list.items.isEmpty)
                      V2EmptyState(
                        icon: LucideIcons.scrollText,
                        title: l10n.t(switch ((_tab, _query.isEmpty)) {
                          (_LogTab.logs, true) => 'logs.no_logs',
                          (_LogTab.logs, false) =>
                            'app_native.ui.game_logs.no_matching_logs',
                          (_LogTab.sessions, true) => 'logs.no_sessions',
                          (_LogTab.sessions, false) =>
                            'logs.no_matching_sessions',
                        }),
                        description: _tab == _LogTab.logs && _query.isEmpty
                            ? l10n.t('logs.no_logs_hint')
                            : null,
                      )
                    else if (constraints.maxWidth >= 760)
                      _buildWideTable(list.items, l10n, tokens)
                    else
                      for (final row in list.items)
                        Padding(
                          key: ValueKey(row.key),
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _recordCard(row, l10n),
                        ),
                    if (list.total > _pageSize && list.error == null)
                      _buildPagination(list, l10n, tokens),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPagination(
    _LogList list,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        V2Button(
          variant: V2ButtonVariant.outline,
          size: V2ButtonSize.icon,
          icon: LucideIcons.chevronLeft,
          tooltip: l10n.t('app_native.ui.logs_files.s027'),
          onPressed: !list.loading && list.page > 1
              ? () => _load(_tab, page: list.page - 1)
              : null,
        ),
        Text(
          l10n.t('app_native.ui.logs_files.s028', {
            'p0': '${list.page}',
            'p1': '${list.total}',
          }),
          style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
        ),
        V2Button(
          variant: V2ButtonVariant.outline,
          size: V2ButtonSize.icon,
          icon: LucideIcons.chevronRight,
          tooltip: l10n.t('app_native.ui.logs_files.s029'),
          onPressed: !list.loading && list.page * _pageSize < list.total
              ? () => _load(_tab, page: list.page + 1)
              : null,
        ),
      ],
    );
  }
}

class _LogRecordCard extends StatelessWidget {
  const _LogRecordCard({
    super.key,
    required this.name,
    required this.identifier,
    required this.status,
    required this.facts,
    required this.actions,
    this.onPreview,
  });

  final String name;
  final String identifier;
  final Widget status;
  final List<(String, String)> facts;
  final List<Widget> actions;
  final VoidCallback? onPreview;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    return V2Card(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: InkWell(
                  onTap: onPreview,
                  child: Text(
                    name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: tokens.foreground,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              status,
            ],
          ),
          const SizedBox(height: 4),
          SelectableText(
            identifier,
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: 'monospace',
              color: tokens.mutedForeground,
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 700
                  ? 4
                  : constraints.maxWidth >= 470
                  ? 3
                  : 2;
              const gap = 14.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: 10,
                children: [
                  for (final (label, value) in facts)
                    SizedBox(
                      width: width,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.t(label),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.mutedForeground,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            value.isEmpty ? '—' : value,
                            style: TextStyle(
                              fontSize: 13,
                              color: tokens.foreground,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: tokens.hairline),
          ),
          Wrap(spacing: 8, runSpacing: 6, children: actions),
        ],
      ),
    );
  }
}

class _TranscriptPreview extends StatefulWidget {
  const _TranscriptPreview({
    required this.load,
    required this.filename,
    required this.onUpload,
  });

  final Future<Uint8List> Function(_ExportFormat) load;
  final String Function(_ExportFormat) filename;
  final Future<void> Function() onUpload;

  @override
  State<_TranscriptPreview> createState() => _TranscriptPreviewState();
}

typedef _PreviewResult = ({Uint8List? bytes, Object? error});

class _TranscriptPreviewState extends State<_TranscriptPreview> {
  static const _characterLimit = 24000;
  _ExportFormat _format = _ExportFormat.txt;
  late Future<_PreviewResult> _result;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _result = _fetch(_format);
  }

  Future<_PreviewResult> _fetch(_ExportFormat format) async {
    try {
      return (bytes: await widget.load(format), error: null);
    } catch (error) {
      return (bytes: null, error: error);
    }
  }

  void _load(_ExportFormat format) {
    setState(() {
      _format = format;
      _result = _fetch(format);
    });
  }

  Future<void> _upload() async {
    setState(() => _uploading = true);
    try {
      await widget.onUpload();
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    return FutureBuilder<_PreviewResult>(
      future: _result,
      builder: (context, snapshot) {
        final done = snapshot.connectionState == ConnectionState.done;
        final result = done ? snapshot.data : null;
        final bytes = result?.bytes;
        final error = result?.error;
        final content = bytes == null
            ? ''
            : utf8.decode(
                Uint8List.sublistView(
                  bytes,
                  0,
                  math.min(bytes.length, _characterLimit * 4),
                ),
                allowMalformed: true,
              );
        final previewText = switch (content.length) {
          0 => l10n.t('app_native.ui.logs_files.s021'),
          > _characterLimit => l10n.t('app_native.ui.logs_files.s022', {
            'p0': content.substring(0, _characterLimit),
          }),
          _ => content,
        };
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioFilterToolbar(
                tabs: StudioSegmentedControl<_ExportFormat>(
                  value: _format,
                  options: [
                    for (final format in _ExportFormat.values)
                      V2SelectOption(
                        value: format,
                        label: format.name.toUpperCase(),
                      ),
                  ],
                  onChanged: _load,
                ),
                filters: [
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    icon: LucideIcons.download,
                    label: l10n.t('app_native.ui.logs_files.s018'),
                    onPressed: bytes == null
                        ? null
                        : () => saveDownloadedBytes(
                            context,
                            filename: widget.filename(_format),
                            bytes: bytes,
                          ),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    icon: LucideIcons.cloudUpload,
                    label: l10n.t('common.upload'),
                    tooltip: l10n.t('app_native.ui.logs_files.s026'),
                    loading: _uploading,
                    onPressed: _upload,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: !done
                    ? const Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : error != null
                    ? SingleChildScrollView(
                        child: V2EmptyState(
                          icon: LucideIcons.circleAlert,
                          title: l10n.t('app_native.ui.logs_files.s001', {
                            'p0': '$error',
                          }),
                          action: V2Button(
                            label: l10n.t('common.retry'),
                            onPressed: () => _load(_format),
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        key: ValueKey(_format),
                        child: SelectableText(
                          previewText,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            fontFamily: 'monospace',
                            color: tokens.foreground,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
