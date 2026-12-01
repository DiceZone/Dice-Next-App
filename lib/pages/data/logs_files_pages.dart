import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/api_models.dart';
import '../../api/core_api_client.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/v2_ui.dart';
import 'groups_players_pages.dart';
import 'shared_detail_views.dart';

// ============================================================================
// 3. Game Logs & Cross-Group TRPG Sessions (/logs) — Uniform 36px Design
// ============================================================================

class GameLogsPage extends StatefulWidget {
  const GameLogsPage({super.key});

  @override
  State<GameLogsPage> createState() => _GameLogsPageState();
}

class _GameLogsPageState extends State<GameLogsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _tab = 'logs'; // logs | sessions
  int _page = 1;
  int _total = 0;
  String _sort = 'updatedAt';
  bool _loading = true;

  List<Map<String, dynamic>> _logs = const [];
  List<Map<String, dynamic>> _sessions = const [];

  Map<String, dynamic>? _previewItem;
  String _previewFormat = 'txt';
  String _previewContent = '';
  bool _loadingPreview = false;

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

  Future<void> _load({int? page}) async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    final nextPage = page ?? _page;
    setState(() => _loading = true);
    try {
      final q = _searchCtrl.text.trim();
      final params = <String>[
        'page=$nextPage',
        'pageSize=20',
        'sort=$_sort',
        'dir=desc',
        if (q.isNotEmpty) 'q=${Uri.encodeQueryComponent(q)}',
      ].join('&');

      final res = await Future.wait<dynamic>([
        api.getJson('/api/logs?$params').catchError((_) => const {}),
        api.getJson('/api/game-sessions?$params').catchError((_) => const {}),
      ]);
      if (!mounted) return;
      final logItems = extractDataMaps(res[0], ['logs', 'items']);
      final sesItems = extractDataMaps(res[1], ['sessions', 'items']);
      final logTotal = res[0] is Map
          ? ((res[0] as Map)['total'] as num?)?.toInt() ?? logItems.length
          : logItems.length;
      final sesTotal = res[1] is Map
          ? ((res[1] as Map)['total'] as num?)?.toInt() ?? sesItems.length
          : sesItems.length;

      setState(() {
        _logs = logItems;
        _sessions = sesItems;
        _page = nextPage;
        _total = _tab == 'logs' ? logTotal : sesTotal;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _previewLog(
    Map<String, dynamic> item, {
    bool isSession = false,
    String format = 'txt',
  }) async {
    final id = isSession
        ? '${item['code'] ?? item['id'] ?? ''}'
        : '${item['id'] ?? ''}';
    if (id.isEmpty) return;
    setState(() {
      _previewItem = {...item, '_isSession': isSession};
      _previewFormat = format;
      _previewContent = '';
      _loadingPreview = true;
    });
    try {
      final path = isSession
          ? '/api/game-sessions/${Uri.encodeComponent(id)}/export?format=$format'
          : '/api/logs/${Uri.encodeComponent(id)}/export?format=$format';
      final text = await context.read<AppState>().api.getText(path);
      if (mounted) {
        setState(() {
          _previewContent = text;
          _loadingPreview = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _previewContent = '导出预览失败：$e';
          _loadingPreview = false;
        });
      }
    }
  }

  Future<void> _downloadPreview() async {
    if (_previewItem == null || _previewContent.isEmpty) return;
    final rawName =
        '${_previewItem!['name'] ?? _previewItem!['code'] ?? _previewItem!['id'] ?? 'log'}';
    await saveDownloadedBytes(
      context,
      filename: '$rawName.$_previewFormat',
      bytes: utf8.encode(_previewContent),
    );
  }

  Future<void> _uploadTarget(
    Map<String, dynamic> item, {
    bool isSession = false,
  }) async {
    final id = isSession
        ? '${item['code'] ?? item['id'] ?? ''}'
        : '${item['id'] ?? ''}';
    if (id.isEmpty) return;
    try {
      final path = isSession
          ? '/api/game-sessions/${Uri.encodeComponent(id)}/upload'
          : '/api/logs/${Uri.encodeComponent(id)}/upload';
      final res = await context.read<AppState>().api.postJson(path);
      if (!mounted) return;
      final url = res is Map<String, dynamic> ? res['url']?.toString() : null;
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

  Future<void> _endSession(Map<String, dynamic> ses) async {
    final code = '${ses['code'] ?? ses['id'] ?? ''}';
    if (code.isEmpty) return;
    try {
      await context
          .read<AppState>()
          .api
          .postJson('/api/game-sessions/${Uri.encodeComponent(code)}/end');
      await _load();
      if (mounted) showDataToast(context, '会话已结束');
    } catch (e) {
      if (mounted) showDataToast(context, '结束会话失败：$e');
    }
  }

  Future<void> _deleteItem(
    Map<String, dynamic> item, {
    bool isSession = false,
  }) async {
    final id = isSession
        ? '${item['code'] ?? item['id'] ?? ''}'
        : '${item['id'] ?? ''}';
    if (id.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isSession ? '删除跨群会话' : '删除跑团记录'),
        content: Text('确定删除「${item['name'] ?? item['code'] ?? '#$id'}」？此操作不可撤销。'),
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
      final path = isSession
          ? '/api/game-sessions/${Uri.encodeComponent(id)}'
          : '/api/logs/${Uri.encodeComponent(id)}';
      await context.read<AppState>().api.deleteJson(path);
      if (_previewItem != null &&
          ('${_previewItem!['id']}' == id ||
              '${_previewItem!['code']}' == id)) {
        setState(() => _previewItem = null);
      }
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, '删除失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final list = _tab == 'logs' ? _logs : _sessions;

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
        return RefreshIndicator(
          color: tokens.primary,
          onRefresh: () => _load(page: 1),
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
                      title: l10n.t('nav.logs'),
                      badge: V2Badge(
                        label: '${list.length}',
                        variant: V2BadgeVariant.neutral,
                      ),
                    ),
                    const SizedBox(height: 16),
                    StudioFilterToolbar(
                      tabs: StudioSegmentedControl<String>(
                        value: _tab,
                        options: [
                          V2SelectOption(
                            value: 'logs',
                            label: '跑团记录 (${_logs.length})',
                          ),
                          V2SelectOption(
                            value: 'sessions',
                            label: '跨群会话 (${_sessions.length})',
                          ),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _tab = v;
                            _page = 1;
                          });
                          _load(page: 1);
                        },
                      ),
                      search: StudioSearchField(
                        controller: _searchCtrl,
                        hintText: '搜索记录名、群号或会话码',
                        onSubmitted: (_) => _load(page: 1),
                        onClear: () => _load(page: 1),
                      ),
                      filters: [
                        V2Select<String>(
                          value: _sort,
                          width: 132,
                          tonal: true,
                          options: const [
                            V2SelectOption(value: 'updatedAt', label: '按更新时间'),
                            V2SelectOption(value: 'createdAt', label: '按创建时间'),
                            V2SelectOption(value: 'name', label: '按名称'),
                          ],
                          onChanged: (v) {
                            setState(() => _sort = v);
                            _load(page: 1);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_previewItem != null) ...[
                      V2Card(
                        tonal: true,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            StudioFilterToolbar(
                              tabs: StudioSegmentedControl<String>(
                                value: _previewFormat,
                                options: const [
                                  V2SelectOption(value: 'txt', label: 'TXT'),
                                  V2SelectOption(value: 'csv', label: 'CSV'),
                                  V2SelectOption(value: 'html', label: 'HTML'),
                                ],
                                onChanged: (f) => _previewLog(
                                  _previewItem!,
                                  isSession: _previewItem!['_isSession'] == true,
                                  format: f,
                                ),
                              ),
                              trailing: [
                                V2Button(
                                  variant: V2ButtonVariant.outline,
                                  size: V2ButtonSize.md,
                                  icon: LucideIcons.download,
                                  label: '保存文件',
                                  onPressed: _loadingPreview
                                      ? null
                                      : _downloadPreview,
                                ),
                                V2Button(
                                  variant: V2ButtonVariant.outline,
                                  size: V2ButtonSize.md,
                                  icon: LucideIcons.cloudUpload,
                                  label: '上传日志站',
                                  onPressed: () => _uploadTarget(
                                    _previewItem!,
                                    isSession:
                                        _previewItem!['_isSession'] == true,
                                  ),
                                ),
                                V2Button(
                                  variant: V2ButtonVariant.ghost,
                                  size: V2ButtonSize.icon,
                                  icon: LucideIcons.x,
                                  tooltip: '关闭预览',
                                  onPressed: () =>
                                      setState(() => _previewItem = null),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '${_previewItem!['name'] ?? _previewItem!['code'] ?? '#${_previewItem!['id']}'}',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: tokens.foreground,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              constraints: const BoxConstraints(maxHeight: 340),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: tokens.card,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: tokens.hairline),
                              ),
                              child: _loadingPreview
                                  ? const Center(
                                      child: Padding(
                                        padding: EdgeInsets.all(20),
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                    )
                                  : SingleChildScrollView(
                                      child: SelectableText(
                                        _previewContent.isEmpty
                                            ? '（空记录）'
                                            : (_previewContent.length > 24000
                                                ? '${_previewContent.substring(0, 24000)}\n...（内容过长，请点击「保存文件」查看完整导出）'
                                                : _previewContent),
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
                      ),
                      const SizedBox(height: 16),
                    ],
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
                    else if (list.isEmpty)
                      V2EmptyState(
                        icon: LucideIcons.scrollText,
                        title: l10n.t('common.none'),
                      )
                    else
                      StudioGroupedSection(
                        children: [
                          for (final item in list)
                            StudioGroupedRow(
                              leading: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: tokens.primary.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  _tab == 'sessions'
                                      ? LucideIcons.network
                                      : LucideIcons.scrollText,
                                  size: 16,
                                  color: tokens.primary,
                                ),
                              ),
                              title: item['name']?.toString().isNotEmpty == true
                                  ? item['name'].toString()
                                  : (item['code']?.toString() ??
                                      '#${item['id']}'),
                              subtitle: [
                                if (_tab == 'sessions' && item['code'] != null)
                                  '会话码 ${item['code']}',
                                if (item['groupName'] != null ||
                                    item['groupId'] != null)
                                  '${item['groupName'] ?? item['groupId']}',
                                if (item['count'] != null ||
                                    item['messageCount'] != null)
                                  '${item['count'] ?? item['messageCount']} 条消息',
                                if (item['size'] != null ||
                                    item['storageSize'] != null)
                                  formatByteSize(
                                    (item['size'] ?? item['storageSize'])
                                        as num?,
                                  ),
                              ].join(' · '),
                              badge: item['active'] == true ||
                                      item['recording'] == true
                                  ? const V2Badge(
                                      label: '记录中',
                                      variant: V2BadgeVariant.success,
                                      dot: true,
                                    )
                                  : null,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_tab == 'sessions' &&
                                      (item['active'] == true ||
                                          item['status'] == 'active'))
                                    V2Button(
                                      variant: V2ButtonVariant.ghost,
                                      size: V2ButtonSize.icon,
                                      icon: LucideIcons.square,
                                      tooltip: '结束会话',
                                      onPressed: () => _endSession(item),
                                    ),
                                  V2Button(
                                    variant: V2ButtonVariant.ghost,
                                    size: V2ButtonSize.icon,
                                    icon: LucideIcons.cloudUpload,
                                    tooltip: '上传到日志站',
                                    onPressed: () => _uploadTarget(
                                      item,
                                      isSession: _tab == 'sessions',
                                    ),
                                  ),
                                  V2Button(
                                    variant: V2ButtonVariant.ghost,
                                    size: V2ButtonSize.icon,
                                    destructiveText: true,
                                    icon: LucideIcons.trash2,
                                    tooltip: l10n.t('common.delete'),
                                    onPressed: () => _deleteItem(
                                      item,
                                      isSession: _tab == 'sessions',
                                    ),
                                  ),
                                ],
                              ),
                              onTap: () => _previewLog(
                                item,
                                isSession: _tab == 'sessions',
                              ),
                            ),
                        ],
                      ),
                    if (_total > 20) ...[
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          V2Button(
                            variant: V2ButtonVariant.outline,
                            size: V2ButtonSize.sm,
                            label: '上一页',
                            onPressed:
                                _page > 1 ? () => _load(page: _page - 1) : null,
                          ),
                          Text(
                            '第 $_page 页 · 共 $_total 条',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: tokens.mutedForeground,
                            ),
                          ),
                          V2Button(
                            variant: V2ButtonVariant.outline,
                            size: V2ButtonSize.sm,
                            label: '下一页',
                            onPressed: _page * 20 < _total
                                ? () => _load(page: _page + 1)
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ============================================================================
// 4. Native File Manager (/files) — Full Directory Browser + Official Bot Host
// ============================================================================

class _FileClipboard {
  const _FileClipboard({required this.action, required this.paths});

  final String action; // 'copy' | 'move'
  final List<String> paths;
}

class FilesPage extends StatefulWidget {
  const FilesPage({super.key});

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _tab = 'images'; // images | official

  // Real File Browser State (100% aligned with WebUI lib/image-resources.ts)
  String _directory = '';
  bool _trash = false;
  String _sort = 'name'; // name | modified | size | path
  bool _descending = false;
  bool _gridView = false;
  int _page = 1;
  static const int _pageSize = 60;
  int _total = 0;

  bool _loading = true;
  bool _busy = false;
  List<Map<String, dynamic>> _items = const [];
  Map<String, dynamic>? _migration;
  List<String> _recoveryWarnings = const [];
  final Set<String> _selectedPaths = {};
  _FileClipboard? _clipboard;

  // QQ Official Host Materials (`官机图床`)
  List<BotAdapter> _qqAdapters = const [];
  String _selectedQqAdapterId = '';
  List<Map<String, dynamic>> _qqMaterials = const [];
  int? _qqTotal;
  List<String> _qqCursors = const [''];
  String _qqNextCursor = '';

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

  static String _joinPath(String dir, String name) =>
      dir.isEmpty ? name : '$dir/$name';

  static String _parentDir(String dir) {
    final trimmed = dir.replaceAll(RegExp(r'^/+|/+$'), '');
    final idx = trimmed.lastIndexOf('/');
    return idx > 0 ? trimmed.substring(0, idx) : '';
  }

  static String _imageCodeForPath(String path) {
    final escaped = path
        .replaceAll('&', '&amp;')
        .replaceAll(',', '&#44;')
        .replaceAll('[', '&#91;')
        .replaceAll(']', '&#93;');
    return '[img,file=data/images/$escaped]';
  }

  static String _formatModified(dynamic raw) {
    if (raw == null) return '';
    final n = raw is num ? raw.toInt() : int.tryParse('$raw');
    if (n == null || n <= 0) return '$raw';
    final ms = n > 100000000000 ? n : n * 1000;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String p2(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${p2(dt.month)}-${p2(dt.day)} ${p2(dt.hour)}:${p2(dt.minute)}';
  }

  bool _isDir(Map<String, dynamic> item) => item['isDirectory'] == true;

  String _itemPath(Map<String, dynamic> item) =>
      '${item['path'] ?? item['id'] ?? ''}'.replaceFirst(RegExp(r'^data/images/'), '');

  String _itemId(Map<String, dynamic> item) =>
      '${item['id'] ?? 'data/images/${_itemPath(item)}'}';

  Future<void> _load({int? page, String? directory, bool? trash}) async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    final nextDir = directory ?? _directory;
    final nextTrash = trash ?? _trash;
    final nextPage = page ?? _page;
    setState(() {
      _directory = nextDir;
      _trash = nextTrash;
      _page = nextPage;
      _loading = true;
    });
    try {
      final query = Uri(
        queryParameters: {
          'directory': nextDir,
          'page': '$nextPage',
          'size': '$_pageSize',
          'q': _searchCtrl.text.trim(),
          'sort': _sort,
          'dir': _descending ? 'desc' : 'asc',
          'trash': nextTrash ? '1' : '0',
        },
      ).query;
      final res = await Future.wait<dynamic>([
        api.getJson('/api/resources/images?$query').catchError((_) => const {}),
        api.fetchAdapters().catchError((_) => const <BotAdapter>[]),
      ]);
      if (!mounted) return;

      final raw = res[0];
      final rawItems = extractDataMaps(raw, ['items', 'images', 'resources']);
      // Guarantee directories appear cleanly grouped before files while keeping server ordering inside each group.
      final dirs = rawItems.where(_isDir).toList();
      final files = rawItems.where((e) => !_isDir(e)).toList();

      final total = raw is Map && raw['total'] is num
          ? (raw['total'] as num).toInt()
          : rawItems.length;
      final mig = raw is Map && raw['migration'] is Map
          ? Map<String, dynamic>.from(raw['migration'] as Map)
          : null;
      final warns = raw is Map && raw['recoveryWarnings'] is List
          ? (raw['recoveryWarnings'] as List).map((e) => '$e').toList()
          : const <String>[];

      final adapters = (res[1] as List<BotAdapter>)
          .where((a) => a.type == 'qq_official')
          .toList();
      final nextQqId = adapters.any((a) => a.id == _selectedQqAdapterId)
          ? _selectedQqAdapterId
          : (adapters.isNotEmpty ? adapters.first.id : '');

      setState(() {
        _items = [...dirs, ...files];
        _total = total;
        _migration = mig;
        _recoveryWarnings = warns;
        _selectedPaths.clear();
        _qqAdapters = adapters;
        _selectedQqAdapterId = nextQqId;
        _loading = false;
      });
      if (_tab == 'official' && nextQqId.isNotEmpty) {
        await _loadQqMaterials(nextQqId);
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<bool> _confirmOverwrite(String title, String hint) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(hint),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('替换'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _runOperation(
    String action,
    List<String> paths, {
    String target = '',
    bool overwrite = false,
  }) async {
    if (paths.isEmpty) return;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.postJson(
        '/api/resources/images/operation',
        body: {
          'action': action,
          'paths': paths,
          'target': target,
          'overwrite': overwrite,
        },
      );
      if (action == 'move' && _clipboard?.action == 'move') {
        _clipboard = null;
      }
      await _load();
    } on ApiException catch (e) {
      if (e.code == 409 && !overwrite && mounted) {
        final replace = await _confirmOverwrite(
          '替换同名文件？',
          '目标位置已存在同名文件，是否替换其内容？文件夹内的其他文件仍会保留。',
        );
        if (replace && mounted) {
          setState(() => _busy = false);
          await _runOperation(action, paths, target: target, overwrite: true);
          return;
        }
      } else if (mounted) {
        showDataToast(context, '操作失败：${e.message}');
      }
    } catch (e) {
      if (mounted) showDataToast(context, '操作失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _uploadFile({bool overwrite = false, PickedLocalFile? retry}) async {
    final picked = retry ??
        await pickLocalFile(
          context,
          title: '上传文件到 ${_directory.isEmpty ? 'data/images' : 'data/images/$_directory'}',
          extensions: const ['png', 'jpg', 'jpeg', 'gif', 'webp', 'svg', 'bmp', 'avif'],
        );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final q = Uri(
        queryParameters: {
          'directory': _directory,
          'filename': picked.name,
          'overwrite': overwrite ? '1' : '0',
        },
      ).query;
      await context.read<AppState>().api.postBytes(
            '/api/resources/images/upload?$q',
            picked.bytes,
            contentType: 'application/octet-stream',
            timeout: const Duration(seconds: 90),
          );
      await _load();
      if (mounted) showDataToast(context, '已上传 ${picked.name}');
    } on ApiException catch (e) {
      if (e.code == 409 && !overwrite && mounted) {
        final replace = await _confirmOverwrite(
          '替换同名文件？',
          '「${picked.name}」已存在，是否覆盖原文件？',
        );
        if (replace && mounted) {
          setState(() => _busy = false);
          await _uploadFile(overwrite: true, retry: picked);
          return;
        }
      } else if (mounted) {
        showDataToast(context, '上传失败：${e.message}');
      }
    } catch (e) {
      if (mounted) showDataToast(context, '上传失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importZip({bool overwrite = false, PickedLocalFile? retry}) async {
    final picked = retry ??
        await pickLocalFile(
          context,
          title: '导入 ZIP 压缩包到当前目录',
          extensions: const ['zip'],
        );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final q = Uri(
        queryParameters: {
          'directory': _directory,
          'overwrite': overwrite ? '1' : '0',
        },
      ).query;
      await context.read<AppState>().api.postBytes(
            '/api/resources/images/extract?$q',
            picked.bytes,
            contentType: 'application/octet-stream',
            timeout: const Duration(seconds: 120),
          );
      await _load();
      if (mounted) showDataToast(context, '已解压导入 ${picked.name}');
    } on ApiException catch (e) {
      if (e.code == 409 && !overwrite && mounted) {
        final replace = await _confirmOverwrite(
          '替换同名文件？',
          '压缩包内包含已存在的同名文件，是否替换？',
        );
        if (replace && mounted) {
          setState(() => _busy = false);
          await _importZip(overwrite: true, retry: picked);
          return;
        }
      } else if (mounted) {
        showDataToast(context, '导入失败：${e.message}');
      }
    } catch (e) {
      if (mounted) showDataToast(context, '导入失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportZip(List<String> paths) async {
    if (paths.isEmpty) return;
    setState(() => _busy = true);
    try {
      final bytes = await context.read<AppState>().api.postJsonForBytes(
        '/api/resources/images/archive',
        body: {'paths': paths},
      );
      if (mounted) {
        await saveDownloadedBytes(
          context,
          filename: paths.length == 1
              ? '${paths.first.split('/').last}.zip'
              : 'resources-archive.zip',
          bytes: bytes,
        );
      }
    } catch (e) {
      if (mounted) showDataToast(context, '打包下载失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _downloadSingleFile(Map<String, dynamic> item) async {
    final id = _itemId(item);
    final name = '${item['name'] ?? _itemPath(item).split('/').last}';
    try {
      final bytes = await context.read<AppState>().api.getBytes(
            '/api/resources/images/content?id=${Uri.encodeQueryComponent(id)}',
          );
      if (mounted) {
        await saveDownloadedBytes(context, filename: name, bytes: bytes);
      }
    } catch (e) {
      if (mounted) showDataToast(context, '下载失败：$e');
    }
  }

  Future<void> _createFolder() async {
    final name = await showStudioInputDialog(
      context,
      title: '新建文件夹',
      fieldLabel: '文件夹名称',
      hintText: '例如：stickers 或 deck-assets',
      cancelLabel: '取消',
      confirmLabel: '创建',
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.postJson(
        '/api/resources/images/folder',
        body: {'path': _joinPath(_directory, name.trim())},
      );
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, '新建文件夹失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renameItem(Map<String, dynamic> item) async {
    final path = _itemPath(item);
    final currentName = '${item['name'] ?? path.split('/').last}';
    final nextName = await showStudioInputDialog(
      context,
      title: _isDir(item) ? '重命名文件夹' : '重命名文件',
      fieldLabel: '新名称',
      initialValue: currentName,
      cancelLabel: '取消',
      confirmLabel: '保存',
    );
    if (nextName == null ||
        nextName.trim().isEmpty ||
        nextName.trim() == currentName ||
        !mounted) {
      return;
    }
    final parent = _parentDir(path);
    await _runOperation(
      'rename',
      [path],
      target: _joinPath(parent, nextName.trim()),
    );
  }

  Future<void> _confirmDeleteOrPurge(List<String> paths, {required bool purge}) async {
    if (paths.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(purge ? '永久删除所选 ${paths.length} 项？' : '将所选 ${paths.length} 项移入回收站？'),
        content: Text(
          purge
              ? '永久删除后无法从回收站恢复。'
              : '已识别为仍被引用的文件不能删除；移入回收站后可随时恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(purge ? '永久删除' : '移入回收站'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await _runOperation(purge ? 'purge' : 'delete', paths);
    }
  }

  Future<void> _scanReferences() async {
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.postJson('/api/resources/images/scan');
      await _load();
      if (mounted) showDataToast(context, '引用扫描完成');
    } catch (e) {
      if (mounted) showDataToast(context, '扫描失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _migrateLegacy() async {
    setState(() => _busy = true);
    try {
      await context
          .read<AppState>()
          .api
          .postJson('/api/resources/images/migration');
      await _load();
      if (mounted) showDataToast(context, '旧图片迁移已在后台开始');
    } catch (e) {
      if (mounted) showDataToast(context, '启动迁移失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _jumpToPathDialog() async {
    final next = await showStudioInputDialog(
      context,
      title: '前往路径',
      description: '输入相对于 data/images 的子目录路径，留空返回根目录。',
      fieldLabel: '目录路径',
      initialValue: _directory,
      monospace: true,
      cancelLabel: '取消',
      confirmLabel: '前往',
    );
    if (next == null || !mounted) return;
    final clean = next.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    await _load(directory: clean, page: 1);
  }

  Future<void> _openPreviewAndUsages(Map<String, dynamic> item) async {
    final path = _itemPath(item);
    final id = _itemId(item);
    final code = '${item['code'] ?? ''}'.isNotEmpty
        ? '${item['code']}'
        : _imageCodeForPath(path);
    await showStudioDesktopModal<void>(
      context,
      title: '${item['name'] ?? path.split('/').last}',
      subtitle: 'data/images/$path · ${formatByteSize(item['size'] as num?)}',
      leading: Icon(
        LucideIcons.image,
        size: 18,
        color: AppTokens.of(context).primary,
      ),
      maxWidth: 620,
      maxHeight: 620,
      child: _AuthenticatedFilePreviewBody(
        item: item,
        id: id,
        path: path,
        code: code,
        onDownload: () => _downloadSingleFile(item),
      ),
    );
  }

  Future<void> _openItemMenu(
    BuildContext anchorCtx,
    Map<String, dynamic> item,
  ) async {
    final isDir = _isDir(item);
    final path = _itemPath(item);
    final code = '${item['code'] ?? ''}'.isNotEmpty
        ? '${item['code']}'
        : _imageCodeForPath(path);

    final choice = await showStudioPopoverMenu<String>(
      context: anchorCtx,
      alignRight: true,
      minWidth: 168,
      entries: _trash
          ? const [
              StudioPopoverItem(
                value: 'restore',
                label: '恢复到原位置',
                icon: LucideIcons.rotateCcw,
              ),
              StudioPopoverItem(
                value: 'purge',
                label: '永久删除',
                icon: LucideIcons.trash2,
                destructive: true,
              ),
            ]
          : [
              if (isDir)
                const StudioPopoverItem(
                  value: 'open',
                  label: '打开文件夹',
                  icon: LucideIcons.folderOpen,
                )
              else ...[
                const StudioPopoverItem(
                  value: 'preview',
                  label: '预览与引用',
                  icon: LucideIcons.eye,
                ),
                const StudioPopoverItem(
                  value: 'copy_code',
                  label: '复制图片代码',
                  icon: LucideIcons.code,
                ),
                const StudioPopoverItem(
                  value: 'download',
                  label: '下载文件',
                  icon: LucideIcons.download,
                ),
              ],
              const StudioPopoverItem(
                value: 'copy_path',
                label: '复制路径',
                icon: LucideIcons.link2,
              ),
              const StudioPopoverItem(
                value: 'zip',
                label: '打包下载 (.zip)',
                icon: LucideIcons.archive,
              ),
              const StudioPopoverDivider(),
              const StudioPopoverItem(
                value: 'copy',
                label: '复制',
                icon: LucideIcons.copy,
              ),
              const StudioPopoverItem(
                value: 'cut',
                label: '剪切',
                icon: LucideIcons.scissors,
              ),
              if (item['protected'] != true) ...[
                const StudioPopoverItem(
                  value: 'rename',
                  label: '重命名',
                  icon: LucideIcons.pencil,
                ),
                const StudioPopoverDivider(),
                const StudioPopoverItem(
                  value: 'delete',
                  label: '移入回收站',
                  icon: LucideIcons.trash2,
                  destructive: true,
                ),
              ],
            ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'open':
        await _load(directory: path, page: 1);
      case 'preview':
        await _openPreviewAndUsages(item);
      case 'copy_code':
        await Clipboard.setData(ClipboardData(text: code));
        if (mounted) showDataToast(context, '已复制图片代码');
      case 'copy_path':
        await Clipboard.setData(ClipboardData(text: 'data/images/$path'));
        if (mounted) showDataToast(context, '已复制路径');
      case 'download':
        await _downloadSingleFile(item);
      case 'zip':
        await _exportZip([path]);
      case 'copy':
        setState(() => _clipboard = _FileClipboard(action: 'copy', paths: [path]));
      case 'cut':
        setState(() => _clipboard = _FileClipboard(action: 'move', paths: [path]));
      case 'rename':
        await _renameItem(item);
      case 'delete':
        await _confirmDeleteOrPurge([path], purge: false);
      case 'restore':
        await _runOperation('restore', [path]);
      case 'purge':
        await _confirmDeleteOrPurge([path], purge: true);
    }
  }

  // ── QQ Official Host Materials (`官机图床`) ────────────────────────────

  Future<void> _loadQqMaterials(
    String adapterId, {
    List<String> cursors = const [''],
  }) async {
    if (adapterId.isEmpty) return;
    setState(() => _busy = true);
    try {
      final raw = await context.read<AppState>().api.postJson(
        '/api/adapters/${Uri.encodeComponent(adapterId)}/qq-official-actions',
        body: {
          'action': 'qq_material_list',
          'params': {'cursor': cursors.last},
        },
      );
      if (!mounted) return;
      final inner = (raw is Map && raw['platform_data'] is Map)
          ? raw['platform_data'] as Map
          : (raw is Map ? raw : const {});
      setState(() {
        _qqMaterials = extractDataMaps(inner, ['images', 'items', 'materials']);
        _qqTotal = (inner['total'] as num?)?.toInt();
        _qqNextCursor = '${inner['next_cursor'] ?? ''}';
        _qqCursors = cursors;
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showDataToast(context, '加载官机图床失败：$e');
      }
    }
  }

  Future<void> _uploadQqMaterial() async {
    if (_selectedQqAdapterId.isEmpty) return;
    final picked = await pickLocalFile(
      context,
      title: '上传图片到官机图床',
      extensions: const ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'],
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.postJson(
        '/api/adapters/${Uri.encodeComponent(_selectedQqAdapterId)}/qq-official-actions',
        body: {
          'action': 'qq_material_upload',
          'params': {
            'fileName': picked.name,
            'base64': base64Encode(picked.bytes),
            'source': 'manual',
          },
        },
        timeout: const Duration(seconds: 120),
      );
      await _loadQqMaterials(_selectedQqAdapterId, cursors: _qqCursors);
      if (mounted) showDataToast(context, '已上传 ${picked.name}');
    } catch (e) {
      if (mounted) showDataToast(context, '上传失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _buildBreadcrumbs(AppTokens tokens) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final segments = _directory.isEmpty
        ? const <String>[]
        : _directory.split('/').where((s) => s.isNotEmpty).toList();
    final bg = isDark ? const Color(0xFF1A1D26) : const Color(0xFFF6F7F9);

    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(tokens.r(10)),
        border: Border.all(color: tokens.hairline),
      ),
      child: Row(
        children: [
          Icon(
            _trash ? LucideIcons.trash2 : LucideIcons.hardDrive,
            size: 14.5,
            color: _trash ? tokens.destructive : tokens.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _BreadcrumbChip(
                    label: _trash ? '回收站' : 'data/images',
                    active: segments.isEmpty,
                    onTap: () => _load(directory: '', page: 1),
                  ),
                  for (var i = 0; i < segments.length; i++) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Icon(
                        LucideIcons.chevronRight,
                        size: 13,
                        color: tokens.mutedForeground.withValues(alpha: 0.65),
                      ),
                    ),
                    _BreadcrumbChip(
                      label: segments[i],
                      active: i == segments.length - 1,
                      onTap: () => _load(
                        directory: segments.sublist(0, i + 1).join('/'),
                        page: 1,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_directory.isNotEmpty)
            V2Button(
              variant: V2ButtonVariant.ghost,
              size: V2ButtonSize.icon,
              icon: LucideIcons.cornerLeftUp,
              tooltip: '返回上级目录',
              onPressed: () => _load(directory: _parentDir(_directory), page: 1),
            ),
          V2Button(
            variant: V2ButtonVariant.ghost,
            size: V2ButtonSize.icon,
            icon: LucideIcons.folderSearch,
            tooltip: '输入路径跳转',
            onPressed: _jumpToPathDialog,
          ),
        ],
      ),
    );
  }

  Widget _buildFileRow(
    BuildContext context,
    Map<String, dynamic> item,
    AppTokens tokens,
  ) {
    final isDir = _isDir(item);
    final path = _itemPath(item);
    final name = '${item['name'] ?? path.split('/').last}';
    final refs = (item['references'] as num?)?.toInt();
    final selected = _selectedPaths.contains(path);

    final subtitleParts = <String>[
      if (isDir) '文件夹' else formatByteSize(item['size'] as num?),
      if (item['modified'] != null) _formatModified(item['modified']),
      if (!isDir && refs != null && refs > 0) '$refs 处引用',
      if (item['protected'] == true) '系统目录',
    ].where((e) => e.isNotEmpty).join(' · ');

    return Builder(
      builder: (rowCtx) => StudioGroupedRow(
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StudioCheckbox(
              value: selected,
              onChanged: (checked) => setState(() {
                if (checked) {
                  _selectedPaths.add(path);
                } else {
                  _selectedPaths.remove(path);
                }
              }),
            ),
            const SizedBox(width: 10),
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: isDir
                    ? const Color(0xFF3B82F6).withValues(alpha: 0.12)
                    : tokens.primary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(tokens.r(9)),
              ),
              alignment: Alignment.center,
              child: Icon(
                isDir ? LucideIcons.folder : LucideIcons.fileImage,
                size: 17,
                color: isDir ? const Color(0xFF2563EB) : tokens.primary,
              ),
            ),
          ],
        ),
        title: name,
        subtitle: subtitleParts,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isDir && !_trash)
              V2Button(
                variant: V2ButtonVariant.ghost,
                size: V2ButtonSize.icon,
                icon: LucideIcons.copy,
                tooltip: '复制图片代码',
                onPressed: () {
                  final code = '${item['code'] ?? ''}'.isNotEmpty
                      ? '${item['code']}'
                      : _imageCodeForPath(path);
                  Clipboard.setData(ClipboardData(text: code));
                  showDataToast(context, '已复制图片代码');
                },
              ),
            V2Button(
              variant: V2ButtonVariant.ghost,
              size: V2ButtonSize.icon,
              icon: LucideIcons.ellipsis,
              tooltip: '更多操作',
              onPressed: () => _openItemMenu(rowCtx, item),
            ),
            if (isDir) ...[
              const SizedBox(width: 2),
              Icon(
                LucideIcons.chevronRight,
                size: 15,
                color: tokens.mutedForeground.withValues(alpha: 0.55),
              ),
            ],
          ],
        ),
        onTap: () {
          if (isDir) {
            _load(directory: path, page: 1);
          } else if (!_trash) {
            _openPreviewAndUsages(item);
          } else {
            _openItemMenu(rowCtx, item);
          }
        },
      ),
    );
  }

  Widget _buildGridItem(
    BuildContext context,
    Map<String, dynamic> item,
    AppTokens tokens,
  ) {
    final isDir = _isDir(item);
    final path = _itemPath(item);
    final name = '${item['name'] ?? path.split('/').last}';
    final selected = _selectedPaths.contains(path);

    return Builder(
      builder: (tileCtx) => _FileGridTile(
        isDir: isDir,
        name: name,
        sizeLabel: isDir ? '文件夹' : formatByteSize(item['size'] as num?),
        selected: selected,
        onToggleSelect: (checked) => setState(() {
          if (checked) {
            _selectedPaths.add(path);
          } else {
            _selectedPaths.remove(path);
          }
        }),
        onOpenMenu: () => _openItemMenu(tileCtx, item),
        onTap: () {
          if (isDir) {
            _load(directory: path, page: 1);
          } else if (!_trash) {
            _openPreviewAndUsages(item);
          } else {
            _openItemMenu(tileCtx, item);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final allSelectablePaths = _items.map(_itemPath).where((p) => p.isNotEmpty).toList();
    final allSelected = allSelectablePaths.isNotEmpty &&
        allSelectablePaths.every(_selectedPaths.contains);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final hPad = w >= 640 ? 28.0 : 16.0;
        final gridCols = w >= 980 ? 5 : (w >= 720 ? 4 : (w >= 480 ? 3 : 2));

        return RefreshIndicator(
          color: tokens.primary,
          onRefresh: () => _load(),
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
                      title: l10n.t('image_resources.title'),
                      badge: V2Badge(
                        label: _tab == 'images'
                            ? '$_total'
                            : '${_qqTotal ?? _qqMaterials.length}',
                        variant: V2BadgeVariant.neutral,
                      ),
                      actions: _tab == 'images'
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!_trash) ...[
                                  V2Button(
                                    size: V2ButtonSize.md,
                                    icon: LucideIcons.upload,
                                    label: '上传文件',
                                    onPressed: _busy ? null : _uploadFile,
                                  ),
                                  const SizedBox(width: 8),
                                  V2Button(
                                    variant: V2ButtonVariant.outline,
                                    size: V2ButtonSize.md,
                                    icon: LucideIcons.folderPlus,
                                    label: '新建文件夹',
                                    onPressed: _busy ? null : _createFolder,
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Builder(
                                  builder: (btnCtx) => V2Button(
                                    variant: V2ButtonVariant.outline,
                                    size: V2ButtonSize.md,
                                    icon: LucideIcons.ellipsis,
                                    tooltip: '更多文件工具',
                                    onPressed: _busy
                                        ? null
                                        : () async {
                                            final act =
                                                await showStudioPopoverMenu<
                                                    String>(
                                              context: btnCtx,
                                              alignRight: true,
                                              minWidth: 184,
                                              entries: [
                                                if (!_trash)
                                                  const StudioPopoverItem(
                                                    value: 'import_zip',
                                                    label: '导入 ZIP 到当前目录',
                                                    icon:
                                                        LucideIcons.folderInput,
                                                  ),
                                                StudioPopoverItem(
                                                  value: 'trash',
                                                  label: _trash
                                                      ? '返回文件目录'
                                                      : '打开回收站',
                                                  icon: _trash
                                                      ? LucideIcons.folderOpen
                                                      : LucideIcons.trash2,
                                                ),
                                                const StudioPopoverDivider(),
                                                const StudioPopoverItem(
                                                  value: 'scan',
                                                  label: '扫描资源引用',
                                                  icon: LucideIcons.scanSearch,
                                                ),
                                                const StudioPopoverItem(
                                                  value: 'migrate',
                                                  label: '迁移旧图片目录',
                                                  icon: LucideIcons.arrowRightLeft,
                                                ),
                                              ],
                                            );
                                            if (act == null || !mounted) return;
                                            if (act == 'import_zip') {
                                              await _importZip();
                                            } else if (act == 'trash') {
                                              await _load(
                                                trash: !_trash,
                                                directory: '',
                                                page: 1,
                                              );
                                            } else if (act == 'scan') {
                                              await _scanReferences();
                                            } else if (act == 'migrate') {
                                              await _migrateLegacy();
                                            }
                                          },
                                  ),
                                ),
                              ],
                            )
                          : (_qqAdapters.isNotEmpty
                              ? V2Button(
                                  size: V2ButtonSize.md,
                                  icon: LucideIcons.upload,
                                  label: '上传到官机图床',
                                  onPressed: _busy ? null : _uploadQqMaterial,
                                )
                              : null),
                    ),
                    const SizedBox(height: 16),

                    // Unified 36px Filter Toolbar
                    StudioFilterToolbar(
                      tabs: StudioSegmentedControl<String>(
                        value: _tab,
                        options: [
                          V2SelectOption(
                            value: 'images',
                            label: l10n.t('image_resources.images'),
                          ),
                          V2SelectOption(
                            value: 'official',
                            label: l10n.t('image_resources.official_host'),
                          ),
                        ],
                        onChanged: (v) {
                          setState(() => _tab = v);
                          if (v == 'official' &&
                              _selectedQqAdapterId.isNotEmpty) {
                            _loadQqMaterials(_selectedQqAdapterId);
                          }
                        },
                      ),
                      search: _tab == 'images'
                          ? StudioSearchField(
                              controller: _searchCtrl,
                              hintText: '搜索文件名或路径',
                              onSubmitted: (_) => _load(page: 1),
                              onClear: () => _load(page: 1),
                            )
                          : null,
                      filters: _tab == 'images'
                          ? [
                              V2Select<String>(
                                value: _sort,
                                width: 122,
                                tonal: true,
                                options: const [
                                  V2SelectOption(value: 'name', label: '按名称'),
                                  V2SelectOption(
                                    value: 'modified',
                                    label: '按修改时间',
                                  ),
                                  V2SelectOption(value: 'size', label: '按大小'),
                                  V2SelectOption(value: 'path', label: '按路径'),
                                ],
                                onChanged: (v) {
                                  setState(() => _sort = v);
                                  _load(page: 1);
                                },
                              ),
                            ]
                          : (_qqAdapters.isNotEmpty
                              ? [
                                  V2Select<String>(
                                    value: _selectedQqAdapterId,
                                    width: 210,
                                    tonal: true,
                                    options: [
                                      for (final a in _qqAdapters)
                                        V2SelectOption(
                                          value: a.id,
                                          label: a.name,
                                        ),
                                    ],
                                    onChanged: (id) {
                                      setState(() => _selectedQqAdapterId = id);
                                      _loadQqMaterials(id);
                                    },
                                  ),
                                ]
                              : const []),
                      trailing: _tab == 'images'
                          ? [
                              V2Button(
                                variant: V2ButtonVariant.secondary,
                                size: V2ButtonSize.md,
                                icon: _descending
                                    ? LucideIcons.arrowDownWideNarrow
                                    : LucideIcons.arrowUpNarrowWide,
                                tooltip: _descending ? '降序' : '升序',
                                onPressed: () {
                                  setState(() => _descending = !_descending);
                                  _load(page: 1);
                                },
                              ),
                              V2Button(
                                variant: V2ButtonVariant.secondary,
                                size: V2ButtonSize.md,
                                icon: _gridView
                                    ? LucideIcons.list
                                    : LucideIcons.layoutGrid,
                                tooltip: _gridView ? '切换列表视图' : '切换网格视图',
                                onPressed: () =>
                                    setState(() => _gridView = !_gridView),
                              ),
                            ]
                          : const [],
                    ),

                    if (_tab == 'images') ...[
                      const SizedBox(height: 12),
                      _buildBreadcrumbs(tokens),

                      if (_migration != null &&
                          '${_migration!['status'] ?? ''}' == 'running') ...[
                        const SizedBox(height: 10),
                        V2Card(
                          tonal: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '正在后台迁移旧图片目录（已复制 ${_migration!['copied'] ?? 0} 个文件）…',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: tokens.foreground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_recoveryWarnings.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        V2Card(
                          tonal: true,
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            _recoveryWarnings.join('\n'),
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.warning,
                            ),
                          ),
                        ),
                      ],

                      // Clipboard Banner (Copy / Cut -> Paste into current directory)
                      if (_clipboard != null && !_trash) ...[
                        const SizedBox(height: 10),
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
                              Icon(
                                _clipboard!.action == 'move'
                                    ? LucideIcons.scissors
                                    : LucideIcons.copy,
                                size: 15,
                                color: tokens.primary,
                              ),
                              Text(
                                '已${_clipboard!.action == 'move' ? '剪切' : '复制'} ${_clipboard!.paths.length} 项',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: tokens.foreground,
                                ),
                              ),
                              V2Button(
                                size: V2ButtonSize.sm,
                                icon: LucideIcons.clipboardPaste,
                                label: '粘贴到当前目录',
                                onPressed: _busy
                                    ? null
                                    : () => _runOperation(
                                          _clipboard!.action,
                                          _clipboard!.paths,
                                          target: _directory,
                                        ),
                              ),
                              V2Button(
                                variant: V2ButtonVariant.ghost,
                                size: V2ButtonSize.sm,
                                label: '取消',
                                onPressed: () =>
                                    setState(() => _clipboard = null),
                              ),
                            ],
                          ),
                        ),
                      ],

                      // Multi-select Batch Action Bar
                      if (_selectedPaths.isNotEmpty) ...[
                        const SizedBox(height: 10),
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
                                '已选择 ${_selectedPaths.length} 项',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.foreground,
                                ),
                              ),
                              if (!_trash) ...[
                                V2Button(
                                  variant: V2ButtonVariant.outline,
                                  size: V2ButtonSize.sm,
                                  icon: LucideIcons.copy,
                                  label: '复制',
                                  onPressed: () => setState(() {
                                    _clipboard = _FileClipboard(
                                      action: 'copy',
                                      paths: _selectedPaths.toList(),
                                    );
                                    _selectedPaths.clear();
                                  }),
                                ),
                                V2Button(
                                  variant: V2ButtonVariant.outline,
                                  size: V2ButtonSize.sm,
                                  icon: LucideIcons.scissors,
                                  label: '剪切',
                                  onPressed: () => setState(() {
                                    _clipboard = _FileClipboard(
                                      action: 'move',
                                      paths: _selectedPaths.toList(),
                                    );
                                    _selectedPaths.clear();
                                  }),
                                ),
                                V2Button(
                                  variant: V2ButtonVariant.outline,
                                  size: V2ButtonSize.sm,
                                  icon: LucideIcons.archive,
                                  label: '打包下载',
                                  onPressed: _busy
                                      ? null
                                      : () =>
                                          _exportZip(_selectedPaths.toList()),
                                ),
                                V2Button(
                                  variant: V2ButtonVariant.destructive,
                                  size: V2ButtonSize.sm,
                                  icon: LucideIcons.trash2,
                                  label: '移入回收站',
                                  onPressed: _busy
                                      ? null
                                      : () => _confirmDeleteOrPurge(
                                            _selectedPaths.toList(),
                                            purge: false,
                                          ),
                                ),
                              ] else ...[
                                V2Button(
                                  variant: V2ButtonVariant.outline,
                                  size: V2ButtonSize.sm,
                                  icon: LucideIcons.rotateCcw,
                                  label: '批量恢复',
                                  onPressed: _busy
                                      ? null
                                      : () => _runOperation(
                                            'restore',
                                            _selectedPaths.toList(),
                                          ),
                                ),
                                V2Button(
                                  variant: V2ButtonVariant.destructive,
                                  size: V2ButtonSize.sm,
                                  icon: LucideIcons.trash2,
                                  label: '彻底删除',
                                  onPressed: _busy
                                      ? null
                                      : () => _confirmDeleteOrPurge(
                                            _selectedPaths.toList(),
                                            purge: true,
                                          ),
                                ),
                              ],
                              V2Button(
                                variant: V2ButtonVariant.ghost,
                                size: V2ButtonSize.sm,
                                label: allSelected ? '取消全选' : '全选本页',
                                onPressed: () => setState(() {
                                  if (allSelected) {
                                    _selectedPaths.clear();
                                  } else {
                                    _selectedPaths.addAll(allSelectablePaths);
                                  }
                                }),
                              ),
                            ],
                          ),
                        ),
                      ],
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
                    else if (_tab == 'official') ...[
                      if (_qqAdapters.isEmpty)
                        const V2EmptyState(
                          icon: LucideIcons.cloud,
                          title: '请先添加 QQ 官方机器人适配器',
                          description:
                              'QQ 官方机器人为每个机器人提供最多 100 张平台图片缓存，添加官机适配器后可在此上传、置顶或清理。',
                        )
                      else if (_qqMaterials.isEmpty)
                        const V2EmptyState(
                          icon: LucideIcons.image,
                          title: '这个机器人还没有平台图片',
                          description: '点击右上角「上传到官机图床」即可添加图片并获取 Markdown 链接。',
                        )
                      else ...[
                        StudioGroupedSection(
                          title:
                              '官机图床 (${_qqTotal ?? _qqMaterials.length} / 100)',
                          children: [
                            for (final m in _qqMaterials)
                              StudioGroupedRow(
                                leading: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: tokens.info.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    LucideIcons.image,
                                    size: 16,
                                    color: tokens.info,
                                  ),
                                ),
                                title:
                                    '${m['file_name'] ?? m['name'] ?? m['image_id'] ?? '未命名'}',
                                subtitle: [
                                  m['source'] == 'manual'
                                      ? '手动保留'
                                      : (m['source'] == 'cache'
                                          ? '自动缓存'
                                          : '平台托管'),
                                  '${m['image_id'] ?? ''}',
                                ].join(' · '),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (m['source'] != 'manual')
                                      V2Button(
                                        variant: V2ButtonVariant.ghost,
                                        size: V2ButtonSize.icon,
                                        icon: LucideIcons.pin,
                                        tooltip: '保留（不自动淘汰）',
                                        onPressed: () async {
                                          await context
                                              .read<AppState>()
                                              .api
                                              .postJson(
                                            '/api/adapters/${Uri.encodeComponent(_selectedQqAdapterId)}/qq-official-actions',
                                            body: {
                                              'action': 'qq_material_pin',
                                              'params': {
                                                'imageId': m['image_id'],
                                                'url': m['url'],
                                                'source': 'manual',
                                              },
                                            },
                                          );
                                          await _loadQqMaterials(
                                            _selectedQqAdapterId,
                                            cursors: _qqCursors,
                                          );
                                        },
                                      ),
                                    V2Button(
                                      variant: V2ButtonVariant.ghost,
                                      size: V2ButtonSize.icon,
                                      icon: LucideIcons.copy,
                                      tooltip: '复制 Markdown 图片语法',
                                      onPressed: () {
                                        final url = '${m['url'] ?? ''}';
                                        Clipboard.setData(
                                          ClipboardData(
                                            text: '![image]($url)',
                                          ),
                                        );
                                        showDataToast(context, '已复制 Markdown 图片');
                                      },
                                    ),
                                    V2Button(
                                      variant: V2ButtonVariant.ghost,
                                      size: V2ButtonSize.icon,
                                      destructiveText: true,
                                      icon: LucideIcons.trash2,
                                      tooltip: '删除',
                                      onPressed: () async {
                                        await context
                                            .read<AppState>()
                                            .api
                                            .postJson(
                                          '/api/adapters/${Uri.encodeComponent(_selectedQqAdapterId)}/qq-official-actions',
                                          body: {
                                            'action': 'qq_material_delete',
                                            'params': {
                                              'imageId': m['image_id'],
                                            },
                                          },
                                        );
                                        await _loadQqMaterials(
                                          _selectedQqAdapterId,
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        if (_qqCursors.length > 1 || _qqNextCursor.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              V2Button(
                                variant: V2ButtonVariant.outline,
                                size: V2ButtonSize.sm,
                                label: '上一页',
                                onPressed: !_busy && _qqCursors.length > 1
                                    ? () => _loadQqMaterials(
                                          _selectedQqAdapterId,
                                          cursors: _qqCursors.sublist(
                                            0,
                                            _qqCursors.length - 1,
                                          ),
                                        )
                                    : null,
                              ),
                              const SizedBox(width: 8),
                              V2Button(
                                variant: V2ButtonVariant.outline,
                                size: V2ButtonSize.sm,
                                label: '下一页',
                                onPressed: !_busy && _qqNextCursor.isNotEmpty
                                    ? () => _loadQqMaterials(
                                          _selectedQqAdapterId,
                                          cursors: [
                                            ..._qqCursors,
                                            _qqNextCursor,
                                          ],
                                        )
                                    : null,
                              ),
                            ],
                          ),
                        ],
                      ],
                    ] else if (_items.isEmpty)
                      V2EmptyState(
                        icon: _trash
                            ? LucideIcons.trash2
                            : LucideIcons.folderOpen,
                        title: _trash
                            ? '回收站为空'
                            : (_searchCtrl.text.trim().isNotEmpty
                                ? '没有匹配的文件'
                                : '这个文件夹是空的'),
                        description: _trash
                            ? '移入回收站的文件会保留在这里，随时可以恢复。'
                            : '支持上传文件、创建子文件夹或导入 ZIP 资源包。',
                        action: _directory.isNotEmpty
                            ? V2Button(
                                variant: V2ButtonVariant.outline,
                                size: V2ButtonSize.sm,
                                icon: LucideIcons.cornerLeftUp,
                                label: '返回上级目录',
                                onPressed: () => _load(
                                  directory: _parentDir(_directory),
                                  page: 1,
                                ),
                              )
                            : null,
                      )
                    else if (_gridView)
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _items.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: gridCols,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 0.94,
                        ),
                        itemBuilder: (ctx, i) =>
                            _buildGridItem(ctx, _items[i], tokens),
                      )
                    else
                      StudioGroupedSection(
                        children: [
                          if (_directory.isNotEmpty)
                            StudioGroupedRow(
                              leading: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: tokens.surface,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  LucideIcons.cornerLeftUp,
                                  size: 16,
                                  color: tokens.mutedForeground,
                                ),
                              ),
                              title: '..',
                              subtitle: '返回上级目录',
                              onTap: () => _load(
                                directory: _parentDir(_directory),
                                page: 1,
                              ),
                            ),
                          for (final item in _items)
                            _buildFileRow(context, item, tokens),
                        ],
                      ),

                    if (_tab == 'images' && _total > _pageSize) ...[
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          V2Button(
                            variant: V2ButtonVariant.outline,
                            size: V2ButtonSize.sm,
                            label: '上一页',
                            onPressed:
                                _page > 1 ? () => _load(page: _page - 1) : null,
                          ),
                          Text(
                            '第 $_page 页 · 共 $_total 项',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: tokens.mutedForeground,
                            ),
                          ),
                          V2Button(
                            variant: V2ButtonVariant.outline,
                            size: V2ButtonSize.sm,
                            label: '下一页',
                            onPressed: _page * _pageSize < _total
                                ? () => _load(page: _page + 1)
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BreadcrumbChip extends StatelessWidget {
  const _BreadcrumbChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: active ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontFamily: label == 'data/images' ? 'monospace' : null,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? tokens.foreground : tokens.mutedForeground,
          ),
        ),
      ),
    );
  }
}

/// Authenticated file preview & usage inspector modal body:
/// loads image bytes via `CoreApiClient.getBytes` (automatically attaching the
/// session Cookie) and queries `/api/resources/images/usages?path=...`.
class _AuthenticatedFilePreviewBody extends StatefulWidget {
  const _AuthenticatedFilePreviewBody({
    required this.item,
    required this.id,
    required this.path,
    required this.code,
    required this.onDownload,
  });

  final Map<String, dynamic> item;
  final String id;
  final String path;
  final String code;
  final VoidCallback onDownload;

  @override
  State<_AuthenticatedFilePreviewBody> createState() =>
      _AuthenticatedFilePreviewBodyState();
}

class _AuthenticatedFilePreviewBodyState
    extends State<_AuthenticatedFilePreviewBody> {
  Uint8List? _bytes;
  bool _loadingBytes = true;
  String? _byteError;

  List<Map<String, dynamic>> _usages = const [];
  bool _dynamicUncertain = false;
  bool _loadingUsages = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final api = context.read<AppState>().api;
    final bytesFuture = api
        .getBytes(
          '/api/resources/images/content?id=${Uri.encodeQueryComponent(widget.id)}',
        )
        .then<Uint8List?>((b) => b)
        .catchError((Object e) {
      _byteError = '$e';
      return null;
    });
    final usagesFuture = api
        .getJson(
          '/api/resources/images/usages?path=${Uri.encodeQueryComponent(widget.path)}',
        )
        .catchError((_) => const {});

    final res = await Future.wait<dynamic>([bytesFuture, usagesFuture]);
    if (!mounted) return;
    final rawU = res[1];
    setState(() {
      _bytes = res[0] as Uint8List?;
      _loadingBytes = false;
      _usages = extractDataMaps(rawU, ['items', 'usages']);
      _dynamicUncertain =
          rawU is Map && rawU['dynamicReferencesUncertain'] == true;
      _loadingUsages = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          height: 240,
          decoration: BoxDecoration(
            color: StudioGroupedStyleScope.cardColor(context),
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          child: _loadingBytes
              ? const CircularProgressIndicator(strokeWidth: 2)
              : (_bytes != null && _bytes!.isNotEmpty
                  ? InteractiveViewer(
                      child: Image.memory(
                        _bytes!,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => _previewFallback(tokens),
                      ),
                    )
                  : _previewFallback(tokens)),
        ),
        const SizedBox(height: 14),
        StudioGroupedSection(
          title: '快捷操作与引用',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.code, size: 17, color: tokens.primary),
              title: '图片引用代码',
              subtitle: widget.code,
              trailing: V2Button(
                variant: V2ButtonVariant.outline,
                size: V2ButtonSize.sm,
                icon: LucideIcons.copy,
                label: '复制',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: widget.code));
                  showDataToast(context, '已复制图片代码');
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.download,
                size: 17,
                color: tokens.foreground.withValues(alpha: 0.78),
              ),
              title: '下载原文件',
              value: formatByteSize(widget.item['size'] as num?),
              showChevron: true,
              onTap: widget.onDownload,
            ),
          ],
        ),
        const SizedBox(height: 14),
        StudioGroupedSection(
          title: '引用位置 (${_usages.length})',
          footer: _dynamicUncertain
              ? '插件动态生成的路径可能无法识别；未发现引用不代表一定未使用。'
              : null,
          children: [
            if (_loadingUsages)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_usages.isEmpty)
              const StudioGroupedRow(title: '未发现已识别的引用')
            else
              for (final u in _usages)
                StudioGroupedRow(
                  title: '${u['label'] ?? u['id'] ?? '未知引用'}',
                  subtitle: '${u['type'] ?? ''} · ${u['path'] ?? ''}',
                ),
          ],
        ),
      ],
    );
  }

  Widget _previewFallback(AppTokens tokens) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          LucideIcons.fileImage,
          size: 30,
          color: tokens.mutedForeground,
        ),
        const SizedBox(height: 8),
        Text(
          _byteError != null ? '无法预览此文件（非图像或加载失败）' : '暂无预览',
          style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
        ),
      ],
    );
  }
}

class _FileGridTile extends StatefulWidget {
  const _FileGridTile({
    required this.isDir,
    required this.name,
    required this.sizeLabel,
    required this.selected,
    required this.onToggleSelect,
    required this.onOpenMenu,
    required this.onTap,
  });

  final bool isDir;
  final String name;
  final String sizeLabel;
  final bool selected;
  final ValueChanged<bool> onToggleSelect;
  final VoidCallback onOpenMenu;
  final VoidCallback onTap;

  @override
  State<_FileGridTile> createState() => _FileGridTileState();
}

class _FileGridTileState extends State<_FileGridTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = widget.selected
        ? tokens.primary.withValues(alpha: 0.09)
        : (_hovered
            ? (isDark
                ? Colors.white.withValues(alpha: 0.045)
                : Colors.black.withValues(alpha: 0.03))
            : tokens.card);
    final border = widget.selected
        ? tokens.primary
        : (_hovered ? tokens.border : tokens.hairline);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(tokens.r(12)),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  StudioCheckbox(
                    value: widget.selected,
                    onChanged: widget.onToggleSelect,
                  ),
                  const Spacer(),
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: LucideIcons.ellipsis,
                    onPressed: widget.onOpenMenu,
                  ),
                ],
              ),
              Expanded(
                child: Center(
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: widget.isDir
                          ? const Color(0xFF3B82F6).withValues(alpha: 0.12)
                          : tokens.primary.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(tokens.r(14)),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      widget.isDir ? LucideIcons.folder : LucideIcons.fileImage,
                      size: 26,
                      color: widget.isDir
                          ? const Color(0xFF2563EB)
                          : tokens.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: tokens.foreground,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.sizeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: tokens.mutedForeground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
