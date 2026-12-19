import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../api/qq_group.dart';
import '../../theme/app_tokens.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/brand_icons.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/draggable_panel.dart';
import '../../widgets/v2_ui.dart';
import 'groups_players_pages.dart';
import '../../l10n/app_localizations.dart';
import '../../layout/app_shell.dart';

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
      final panel = ConstrainedBox(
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
                  color: Colors.black.withValues(alpha: isDark ? 0.52 : 0.16),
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
                          child: StudioPanelDragHandle(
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
      );
      if (MediaQuery.sizeOf(dialogCtx).width >= 780) {
        return StudioDraggablePanel(child: panel);
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: panel,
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
        showDataToast(context, context.tr('app_native.ui.shared_detail.s001', {'p0': '$e'}));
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
            hintText: context.tr('app_native.ui.shared_detail.s002'),
            onChanged: (_) => setState(() {}),
          ),
          trailing: [
            V2Badge(
              label: offCount > 0 ? context.tr('app_native.ui.shared_detail.s003', {'p0': '$offCount'}) : context.tr('app_native.ui.shared_detail.s004', {'p0': '${_plugins.length}'}),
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
          V2EmptyState(
            icon: LucideIcons.puzzle,
            title: context.tr('app_native.ui.shared_detail.s005'),
            description: context.tr('app_native.ui.shared_detail.s006'),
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
                      ? V2Badge(
                          label: context.tr('groups.plugins_global_off'),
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
        title: Text(context.tr('app_native.ui.shared_detail.s007')),
        content: Text(
          context.tr('app_native.ui.shared_detail.s008', {'p0': widget.groupName.isNotEmpty ? widget.groupName : widget.groupId}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.tr('app_native.ui.shared_detail.s009')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.tr('ai.mem_clear')),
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
        showDataToast(context, context.tr('app_native.ui.shared_detail.s010', {'p0': '$e'}));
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
            title: context.tr('app_native.ui.shared_detail.s011'),
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.sparkles,
                  size: 18,
                  color: tokens.primary,
                ),
                title: context.tr('app_native.ui.shared_detail.s012'),
                subtitle: context.tr('app_native.ui.shared_detail.s013'),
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
          V2EmptyState(
            icon: LucideIcons.brain,
            title: context.tr('app_native.ui.shared_detail.s014'),
            description: context.tr('app_native.ui.shared_detail.s015'),
          )
        else ...[
          if (_summaries.isNotEmpty) ...[
            StudioGroupedSection(
              title: context.tr('app_native.ui.shared_detail.s016', {'p0': '${_summaries.length}'}),
              children: [
                for (final s in _summaries)
                  StudioGroupedRow(
                    title: '${s['content'] ?? s['summary'] ?? ''}',
                    onTap: () {
                      Clipboard.setData(
                        ClipboardData(text: '${s['content'] ?? ''}'),
                      );
                      showDataToast(context, context.tr('app_native.ui.shared_detail.s017'));
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          if (_facts.isNotEmpty) ...[
            StudioGroupedSection(
              title: context.tr('app_native.ui.shared_detail.s018', {'p0': '${_facts.length}'}),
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
                      showDataToast(context, context.tr('app_native.ui.shared_detail.s019'));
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
                title: _clearing ? context.tr('app_native.ui.shared_detail.s020') : context.tr('app_native.ui.shared_detail.s021'),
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

Future<void> showLogUploadResult(BuildContext context, String url) async {
  final copied = await _copyLogLink(url);
  if (!context.mounted) return;
  unawaited(
    showDialog<void>(
      context: context,
      builder: (_) => _LogUploadResultDialog(url: url, copied: copied),
    ),
  );
}

Future<bool> _copyLogLink(String url) async {
  try {
    await Clipboard.setData(ClipboardData(text: url));
    return true;
  } catch (_) {
    return false;
  }
}

class _LogUploadResultDialog extends StatefulWidget {
  const _LogUploadResultDialog({required this.url, required this.copied});

  final String url;
  final bool copied;

  @override
  State<_LogUploadResultDialog> createState() => _LogUploadResultDialogState();
}

class _LogUploadResultDialogState extends State<_LogUploadResultDialog> {
  late final _controller = TextEditingController(text: widget.url);
  late bool _copied = widget.copied;
  bool _copying = false;
  Timer? _copyConfirmation;

  @override
  void dispose() {
    _copyConfirmation?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    if (_copying) return;
    _copyConfirmation?.cancel();
    setState(() {
      _copyConfirmation = null;
      _copying = true;
    });
    final copied = await _copyLogLink(widget.url);
    if (!mounted) return;
    setState(() {
      _copied = copied;
      _copying = false;
      if (copied) {
        _copyConfirmation = Timer(const Duration(seconds: 2), () {
          setState(() => _copyConfirmation = null);
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final confirmed = _copyConfirmation != null;
    return AlertDialog(
      title: Text(l10n.t('app_native.ui.logs_files.s003')),
      content: SizedBox(
        width: 440,
        child: TextField(
          controller: _controller,
          readOnly: true,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: l10n.t('app_native.ui.game_logs.upload_link'),
            helperText: l10n.t(
              _copied ? 'common.copy_success' : 'common.copy_fail',
            ),
            helperMaxLines: 2,
            suffixIcon: Padding(
              padding: const EdgeInsets.all(6),
              child: V2Button(
                variant: confirmed
                    ? V2ButtonVariant.secondary
                    : V2ButtonVariant.outline,
                size: V2ButtonSize.sm,
                icon: confirmed ? LucideIcons.check : LucideIcons.copy,
                label: l10n.t(
                  confirmed
                      ? 'app_native.ui.game_logs.link_copied'
                      : 'common.copy',
                ),
                loading: _copying,
                onPressed: _copy,
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.t('common.close')),
        ),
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
          _previewText = context.tr('app_native.ui.shared_detail.s022', {'p0': '$e'});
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
        await showLogUploadResult(context, url);
      } else {
        showDataToast(context, context.tr('app_native.ui.shared_detail.s024'));
      }
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s025', {'p0': '$e'}));
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final id = '${item['id'] ?? ''}';
    if (id.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.tr('app_native.ui.shared_detail.s026')),
        content: Text(context.tr('app_native.ui.shared_detail.s027', {'p0': '${item['name'] ?? '#$id'}'})),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.tr('app_native.ui.shared_detail.s009')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.tr('common.delete')),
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
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s028', {'p0': '$e'}));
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
                      label: context.tr('common.save'),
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
                    borderRadius: BorderRadius.circular(tokens.r(10)),
                  ),
                  child: _loadingPreview
                      ? const Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : SingleChildScrollView(
                          child: SelectableText(
                            _previewText.isEmpty
                                ? context.tr('app_native.ui.shared_detail.s029')
                                : (_previewText.length > 18000
                                    ? context.tr('app_native.ui.shared_detail.s030', {'p0': _previewText.substring(0, 18000)})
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
          V2EmptyState(
            icon: LucideIcons.scrollText,
            title: context.tr('app_native.ui.shared_detail.s031'),
            description: context.tr('app_native.ui.shared_detail.s032'),
          )
        else
          StudioGroupedSection(
            title: context.tr('app_native.ui.shared_detail.s033', {'p0': '${_logs.length}'}),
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
                    context.tr('app_native.ui.shared_detail.s034', {'p0': '${lg['count'] ?? lg['messageCount'] ?? 0}'}),
                    if ('${lg['gmId'] ?? ''}'.isNotEmpty) context.tr('app_native.ui.shared_detail.s035', {'p0': '${lg['gmId']}'}),
                    if ('${lg['lastAt'] ?? lg['updatedAt'] ?? ''}'.isNotEmpty)
                      '${lg['lastAt'] ?? lg['updatedAt']}',
                  ].join(' · '),
                  badge: lg['status'] == 0 || lg['active'] == true
                      ? V2Badge(
                          label: context.tr('groups.recording'),
                          variant: V2BadgeVariant.success,
                          dot: true,
                        )
                      : lg['status'] == 1
                          ? V2Badge(
                              label: context.tr('logs.status_paused'),
                              variant: V2BadgeVariant.warning,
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
                        tooltip: context.tr('app_native.ui.shared_detail.s036'),
                        onPressed: () => _upload(lg),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: context.tr('players.del_record'),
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
  List<Map<String, dynamic>> _folders = const [];
  final List<({String id, String name})> _folderStack = [];
  bool _loading = true;
  bool _uploading = false;

  String get _folderId => _folderStack.isEmpty ? '' : _folderStack.last.id;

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
      final plat = Uri.encodeComponent(widget.platform);
      final gid = Uri.encodeComponent(widget.groupId);
      final raw = await context.read<AppState>().api.getJson(
            _folderId.isEmpty
                ? '/api/groups/$plat/$gid/files'
                : '/api/groups/$plat/$gid/files?folder=${Uri.encodeQueryComponent(_folderId)}',
          );
      if (!mounted) return;
      setState(() {
        _files = extractDataMaps(raw, ['files', 'items']);
        _folders = raw is Map && raw['folders'] is List
            ? (raw['folders'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : const [];
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _copyFileUrl(Map<String, dynamic> f) async {
    final fid = '${f['fileId'] ?? f['file_id'] ?? f['id'] ?? ''}';
    final busid = '${f['busid'] ?? f['busId'] ?? ''}';
    if (fid.isEmpty) return;
    try {
      final plat = Uri.encodeComponent(widget.platform);
      final gid = Uri.encodeComponent(widget.groupId);
      final raw = await context.read<AppState>().api.getJson(
            '/api/groups/$plat/$gid/file-url?file_id=${Uri.encodeQueryComponent(fid)}&busid=${Uri.encodeQueryComponent(busid)}',
          );
      final url = raw is Map ? '${raw['url'] ?? ''}'.trim() : '';
      if (url.isEmpty) {
        if (mounted) {
          showDataToast(context, context.tr('app_native.ui.shared_detail.s038', {'p0': 'empty url'}));
        }
        return;
      }
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) {
        showDataToast(
          context,
          context.tr('app_native.platform_ext.group_file_url_copied'),
        );
      }
    } catch (e) {
      if (mounted) {
        showDataToast(
          context,
          context.tr('app_native.ui.shared_detail.s038', {'p0': '$e'}),
        );
      }
    }
  }

  Future<void> _upload() async {
    final picked = await pickLocalFile(context, title: context.tr('groups.chat_send_file'));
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
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s037', {'p0': picked.name}));
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s025', {'p0': '$e'}));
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
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s038', {'p0': '$e'}));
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
            hintText: context.tr('app_native.ui.shared_detail.s039'),
            onChanged: (_) => setState(() {}),
          ),
          trailing: [
            V2Button(
              size: V2ButtonSize.md,
              icon: LucideIcons.upload,
              label: _uploading ? context.tr('app_native.ui.shared_detail.s040') : context.tr('groups.chat_send_file'),
              onPressed: _uploading ? null : _upload,
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_folderStack.isNotEmpty) ...[
          Row(
            children: [
              V2Button(
                variant: V2ButtonVariant.secondary,
                size: V2ButtonSize.sm,
                icon: LucideIcons.arrowLeft,
                label: context.tr('app_native.platform_ext.group_file_up'),
                onPressed: () {
                  setState(() => _folderStack.removeLast());
                  _load();
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  [
                    context.tr('app_native.platform_ext.group_file_root'),
                    for (final seg in _folderStack) seg.name,
                  ].join(' / '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (filtered.isEmpty && _folders.isEmpty)
          V2EmptyState(
            icon: LucideIcons.folderOpen,
            title: context.tr('app_native.ui.shared_detail.s041'),
            description: context.tr('app_native.ui.shared_detail.s042'),
          )
        else ...[
          if (_folders.isNotEmpty) ...[
            StudioGroupedSection(
              children: [
                for (final folder in _folders)
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.folder,
                      size: 17,
                      color: tokens.warning,
                    ),
                    title: '${folder['name'] ?? folder['folderId'] ?? '—'}',
                    value: folder['count'] != null ? '${folder['count']}' : null,
                    showChevron: true,
                    onTap: () {
                      final fid = '${folder['folderId'] ?? folder['folder_id'] ?? ''}';
                      if (fid.isEmpty) return;
                      setState(() => _folderStack.add((
                            id: fid,
                            name: '${folder['name'] ?? fid}',
                          )));
                      _load();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (filtered.isNotEmpty)
            StudioGroupedSection(
              title: context.tr('app_native.ui.shared_detail.s043', {'p0': '${filtered.length}'}),
              children: [
                for (final f in filtered)
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.fileText,
                      size: 17,
                      color: tokens.primary,
                    ),
                    title: '${f['name'] ?? f['fileName'] ?? context.tr('app_native.ui.shared_detail.f01')}',
                    subtitle: [
                      if (f['size'] != null) formatByteSize(f['size'] as num?),
                      if ('${f['uploaderName'] ?? f['uploader'] ?? ''}'.isNotEmpty)
                        context.tr('app_native.ui.shared_detail.s045', {'p0': '${f['uploaderName'] ?? f['uploader']}'}),
                    ].join(' · '),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        V2Button(
                          key: ValueKey('group-file-copy-url-${f['fileId'] ?? f['file_id'] ?? f['name']}'),
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.icon,
                          icon: LucideIcons.link,
                          tooltip: context.tr('app_native.platform_ext.group_file_copy_url'),
                          onPressed: () => _copyFileUrl(f),
                        ),
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.icon,
                          icon: LucideIcons.download,
                          tooltip: context.tr('common.download'),
                          onPressed: () => _download(f),
                        ),
                      ],
                    ),
                    onTap: () => _download(f),
                  ),
              ],
            ),
        ],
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
  bool? _removeGranted;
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
      bool? removeGranted;
      if (widget.platform == 'qq_official' && widget.adapterId.isNotEmpty) {
        try {
          final api = QQGroupApi(context.read<AppState>().api, widget.groupId,
              widget.adapterId, widget.endpointId);
          removeGranted = qqGrant(await api.read('botState'), 'remove_member');
        } catch (_) {
          // The platform may allow moderation without the state API.
        }
      }
      if (!mounted) return;
      final list = extractDataMaps(raw, ['members', 'items']);
      list.sort((a, b) {
        int rank(String? r) => r == 'owner' ? 0 : (r == 'admin' ? 1 : 2);
        return rank(a['role']?.toString())
            .compareTo(rank(b['role']?.toString()));
      });
      setState(() {
        _members = list;
        _removeGranted = removeGranted;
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
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s046', {'p0': '$e'}));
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
        StudioPopoverItem(
          value: 'profile',
          label: context.tr('app_native.ui.shared_detail.s047'),
          icon: LucideIcons.userCog,
        ),
        if (widget.onSendDm != null)
          StudioPopoverItem(
            value: 'dm',
            label: context.tr('app_native.ui.shared_detail.s048'),
            icon: LucideIcons.messageCircle,
          ),
        StudioPopoverItem(
          value: 'poke',
          label: context.tr('replies.poke_title'),
          icon: LucideIcons.hand,
        ),
        if (canManage && !isOwner) ...[
          const StudioPopoverDivider(),
          StudioPopoverItem(
            value: 'card',
            label: context.tr('app_native.ui.shared_detail.s049'),
            icon: LucideIcons.pencil,
          ),
          StudioPopoverItem(
            value: 'ban',
            label: context.tr('app_native.ui.shared_detail.s050'),
            icon: LucideIcons.volumeX,
          ),
          StudioPopoverItem(
            value: 'unban',
            label: context.tr('app_native.ui.shared_detail.s051'),
            icon: LucideIcons.volume2,
          ),
          StudioPopoverItem(
            value: 'kick',
            enabled: _removeGranted != false,
            label: context.tr('app_native.ui.shared_detail.s052'),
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
        if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s053'));
      } catch (e) {
        if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s046', {'p0': '$e'}));
      }
    } else if (choice == 'card') {
      final next = await showStudioInputDialog(
        context,
        title: context.tr('app_native.ui.shared_detail.s049'),
        fieldLabel: context.tr('app_native.ui.shared_detail.s054'),
        initialValue: '${m['card'] ?? m['nickname'] ?? ''}',
        cancelLabel: context.tr('app_native.ui.shared_detail.s009'),
        confirmLabel: context.tr('common.save'),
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
          title: Text(context.tr('app_native.ui.shared_detail.s052')),
          content: Text(
            context.tr('app_native.ui.shared_detail.s055', {'p0': '${m['card'] ?? m['nickname'] ?? uid}'}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.tr('app_native.ui.shared_detail.s009')),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.tr('app_native.ui.shared_detail.s056')),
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
            hintText: context.tr('app_native.ui.shared_detail.s057'),
            onChanged: (_) => setState(() {}),
          ),
          trailing: [
            V2Badge(
              label: context.tr('app_native.ui.shared_detail.s058', {'p0': '${filtered.length}'}),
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
          V2EmptyState(
            icon: LucideIcons.users,
            title: context.tr('app_native.ui.shared_detail.s059'),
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
                          ? V2Badge(
                              label: context.tr('groups.role_owner'),
                              variant: V2BadgeVariant.warning,
                            )
                          : (role == 'admin'
                              ? V2Badge(
                                  label: context.tr('groups.manage'),
                                  variant: V2BadgeVariant.success,
                                )
                              : null),
                      trailing: V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.ellipsis,
                        tooltip: context.tr('app_native.ui.shared_detail.s060'),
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
    this.initialTab = 'overview',
    this.onTabChanged,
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
  final String initialTab;
  final ValueChanged<String>? onTabChanged;
  final ValueChanged<String>? onOpenSection;
  final VoidCallback? onOpenChat;
  final VoidCallback? onDeleted;
  final VoidCallback? onChanged;
  final EdgeInsetsGeometry padding;

  @override
  State<PlayerDetailView> createState() => _PlayerDetailViewState();
}

class _PlayerDetailViewState extends State<PlayerDetailView> {
  late String _tab = widget.initialTab; // overview | cards | settings | lua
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

  List<Map<String, dynamic>> _mapsOf(String key) {
    final raw = _detail[key];
    if (raw is List) {
      return raw.whereType<Map>().map(Map<String, dynamic>.from).toList();
    }
    return const [];
  }

  /// 所在群: groups the player has spoken in or has settings for.
  List<Widget> _buildGroupsSection(AppTokens tokens) {
    final groups = _mapsOf('groups');
    if (groups.isEmpty) {
      return [
        V2EmptyState(
          icon: LucideIcons.users,
          title: context.tr('players.detail_none'),
        ),
      ];
    }
    return [
      StudioGroupedSection(
        children: [
          for (final g in groups)
            Builder(builder: (context) {
              final gid = '${g['id'] ?? ''}';
              final name = '${g['name'] ?? ''}';
              return StudioGroupedRow(
                leading: ManagementAvatar(
                  record: {'groupId': gid, 'platform': widget.platform},
                  group: true,
                ),
                title: name.isNotEmpty ? name : gid,
                subtitle: name.isNotEmpty && name != gid ? gid : null,
                trailing: V2Button(
                  variant: V2ButtonVariant.ghost,
                  size: V2ButtonSize.icon,
                  icon: LucideIcons.messageCircle,
                  tooltip: context.tr('app_native.ui.groups_players.s023'),
                  onPressed: () => StudioShellScope.navigate(
                    context,
                    '/chat?room=${Uri.encodeQueryComponent('group:${widget.platform}:$gid')}',
                  ),
                ),
              );
            }),
        ],
      ),
    ];
  }

  /// 已绑定身份: the accounts on other adapters that belong to this player.
  List<Widget> _buildBindingsSection(AppTokens tokens) {
    final bindings = _mapsOf('bindings');
    if (bindings.isEmpty) {
      return [
        V2EmptyState(
          icon: LucideIcons.link,
          title: context.tr('players.detail_none'),
        ),
      ];
    }
    return [
      StudioGroupedSection(
        children: [
          for (final b in bindings)
            Builder(builder: (context) {
              final type = '${b['adapterType'] ?? ''}';
              final account = '${b['adapterAccount'] ?? ''}';
              final endpoint = '${b['endpointId'] ?? ''}';
              return StudioGroupedRow(
                leading: PlatformSvgIcon(platform: type, size: 18),
                title: platformDisplayName(type),
                subtitle: [
                  if (account.isNotEmpty) account,
                  endpoint,
                ].join(' · '),
                trailing: V2Button(
                  variant: V2ButtonVariant.ghost,
                  size: V2ButtonSize.icon,
                  icon: LucideIcons.copy,
                  tooltip: context.tr('app_native.ui.shared_detail.s083'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: endpoint));
                    showDataToast(context, context.tr('app_native.ui.shared_detail.s084', {'p0': endpoint}));
                  },
                ),
              );
            }),
        ],
      ),
    ];
  }

  Future<void> _updateMeta({int? trustLevel, int? favor}) async {
    setState(() => _saving = true);
    final api = context.read<AppState>().api;
    try {
      await api.putJson(
        _base,
        body: {
          'trustLevel': ?trustLevel,
          'trust': ?trustLevel,
          'favor': ?favor,
        },
      );
      if (trustLevel != null && trustLevel >= 256) {
        await api.postJson(
          '/api/masters',
          body: {
            'platform': widget.platform,
            'adapter_id': '',
            'id': widget.userId,
          },
        );
      }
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
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s061', {'p0': '$e'}));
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
      title: context.tr('app_native.ui.shared_detail.s062', {'p0': cardName.isEmpty ? context.tr('app_native.ui.shared_detail.f02') : cardName}),
      description: context.tr('app_native.ui.shared_detail.s063'),
      fields: [
        StudioFormFieldSpec(
          key: 'attrs',
          label: context.tr('app_native.ui.shared_detail.s064'),
          initialValue: initial,
          monospace: true,
          maxLines: 10,
          autofocus: true,
        ),
      ],
      cancelLabel: context.tr('app_native.ui.shared_detail.s009'),
      confirmLabel: context.tr('onboarding.action_labels.save'),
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
      for (final oldEntry in visibleEntries) {
        if (!nextMap.containsKey(oldEntry.key)) {
          await api.postJson(
            '$_base/card-attr',
            body: {
              'card': cardName,
              'attr': oldEntry.key,
              'value': null,
            },
          );
        }
      }
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s065', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteCard(Map<String, dynamic> card) async {
    final name = '${card['name'] ?? ''}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.tr('players.del_card')),
        content: Text(context.tr('app_native.ui.shared_detail.s027', {'p0': name.isEmpty ? context.tr('app_native.ui.shared_detail.f02') : name})),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.tr('app_native.ui.shared_detail.s009')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.tr('common.delete')),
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
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s066', {'p0': '$e'}));
    }
  }

  Future<void> _editSetting(Map<String, dynamic> s) async {
    final id = s['id'];
    final key = '${s['key'] ?? s['groupId'] ?? s['scope'] ?? context.tr('app_native.ui.shared_detail.f03')}';
    final next = await showStudioInputDialog(
      context,
      title: context.tr('app_native.ui.shared_detail.s067', {'p0': key}),
      fieldLabel: context.tr('players.col_value'),
      initialValue: '${s['value'] ?? ''}',
      cancelLabel: context.tr('app_native.ui.shared_detail.s009'),
      confirmLabel: context.tr('common.save'),
    );
    if (next == null || !mounted || id == null) return;
    try {
      await context.read<AppState>().api.postJson(
        '$_base/setting',
        body: {'id': id, 'value': next},
      );
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s061', {'p0': '$e'}));
    }
  }

  Future<void> _deleteSetting(Map<String, dynamic> s) async {
    final id = s['id'];
    if (id == null) return;
    final key = '${s['key'] ?? '#$id'}';
    final ok = await showConfirmDialog(
      context,
      title: context.tr('common.delete'),
      message: key,
      confirmLabel: context.tr('common.delete'),
      cancelLabel: context.tr('app_native.ui.shared_detail.s009'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await context.read<AppState>().api.postJson(
        '$_base/setting',
        body: {'id': id},
      );
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s061', {'p0': '$e'}));
    }
  }

  Future<void> _editLuaCard(Map<String, dynamic> lc) async {
    final scope = '${lc['scope'] ?? ''}';
    final rawData = lc['data'];
    String initialJson;
    if (rawData is Map) {
      initialJson = const JsonEncoder.withIndent('  ').convert(rawData);
    } else {
      final s = '${rawData ?? '{}'}'.trim();
      try {
        final parsed = jsonDecode(s);
        initialJson = const JsonEncoder.withIndent('  ').convert(parsed);
      } catch (_) {
        initialJson = s.isEmpty ? '{}' : s;
      }
    }
    final vals = await showStudioFormDialog(
      context,
      title: scope.isEmpty ? 'Lua Card' : scope,
      fields: [
        StudioFormFieldSpec(
          key: 'data',
          label: 'JSON',
          initialValue: initialJson,
          monospace: true,
          maxLines: 10,
          autofocus: true,
        ),
      ],
      validator: (v) {
        try {
          final parsed = jsonDecode((v['data'] ?? '').trim());
          if (parsed is! Map) return context.tr('app_native.ui.settings_ops.s020');
          return null;
        } catch (_) {
          return context.tr('app_native.ui.settings_ops.s020');
        }
      },
      cancelLabel: context.tr('app_native.ui.shared_detail.s009'),
      confirmLabel: context.tr('common.save'),
    );
    if (vals == null || !mounted) return;
    try {
      final parsed = jsonDecode((vals['data'] ?? '').trim());
      final encPlat = Uri.encodeComponent(widget.platform);
      final encUid = Uri.encodeComponent(widget.userId);
      await context.read<AppState>().api.postJson(
        '/api/players/$encPlat/$encUid/luacard',
        body: {
          'scope': scope,
          'data': jsonEncode(parsed),
        },
      );
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s061', {'p0': '$e'}));
    }
  }

  Future<void> _deleteLuaCard(Map<String, dynamic> lc) async {
    final scope = '${lc['scope'] ?? ''}';
    final ok = await showConfirmDialog(
      context,
      title: context.tr('common.delete'),
      message: scope.isEmpty ? 'default' : scope,
      confirmLabel: context.tr('common.delete'),
      cancelLabel: context.tr('app_native.ui.shared_detail.s009'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      final encPlat = Uri.encodeComponent(widget.platform);
      final encUid = Uri.encodeComponent(widget.userId);
      await context.read<AppState>().api.postJson(
        '/api/players/$encPlat/$encUid/luacard',
        body: {'scope': scope},
      );
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s061', {'p0': '$e'}));
    }
  }

  Future<void> _editLuaVar(Map<String, dynamic> v) async {
    final key = '${v['key'] ?? ''}';
    if (key.isEmpty) return;
    final next = await showStudioInputDialog(
      context,
      title: context.tr('app_native.ui.shared_detail.s068', {'p0': key}),
      fieldLabel: context.tr('app_native.ui.shared_detail.s069'),
      initialValue: '${v['value'] ?? ''}',
      monospace: true,
      cancelLabel: context.tr('app_native.ui.shared_detail.s009'),
      confirmLabel: context.tr('common.save'),
    );
    if (next == null || !mounted) return;
    try {
      await context.read<AppState>().api.postJson(
        '$_base/luavar',
        body: {'key': key, 'value': next},
      );
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s061', {'p0': '$e'}));
    }
  }

  Future<void> _deleteFriendOrRecord({required bool deleteFriend}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(deleteFriend ? context.tr('app_native.ui.shared_detail.s070') : context.tr('app_native.ui.shared_detail.s071')),
        content: Text(
          deleteFriend
              ? context.tr('app_native.ui.shared_detail.s072', {'p0': _nickname})
              : context.tr('app_native.ui.shared_detail.s073', {'p0': _nickname}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.tr('app_native.ui.shared_detail.s009')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.tr('app_native.ui.shared_detail.s074')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      if (deleteFriend) {
        await context.read<AppState>().api.postJson('$_base/delete-friend');
        if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s075'));
        widget.onChanged?.call();
      } else {
        await context.read<AppState>().api.deleteJson(_base);
        widget.onDeleted?.call();
      }
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.shared_detail.s046', {'p0': '$e'}));
    }
  }

  String _trustLabel(int lv) => switch (lv) {
        >= 256 => context.tr('app_native.ui.shared_detail.s076'),
        4 => context.tr('app_native.ui.shared_detail.s077'),
        3 => context.tr('app_native.ui.shared_detail.s078'),
        2 => context.tr('app_native.ui.shared_detail.s079'),
        1 => context.tr('app_native.ui.shared_detail.s080'),
        _ => context.tr('app_native.ui.shared_detail.s081'),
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
          if (widget.section == 'overview') ...[
            ..._buildOverviewSections(tokens, cmdCount),
            const SizedBox(height: 14),
            _buildActionSection(tokens),
          ] else if (widget.section == 'cards')
            ..._buildCardsSection(tokens, cards)
          else if (widget.section == 'settings')
            ..._buildSettingsSection(settings)
          else if (widget.section == 'groups')
            ..._buildGroupsSection(tokens)
          else if (widget.section == 'bindings')
            ..._buildBindingsSection(tokens)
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
              ManagementAvatar(
                record: {
                  ..._detail,
                  'platform': widget.platform,
                  'userId': widget.userId,
                },
                group: false,
                size: 48,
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
                            context.tr('app_native.ui.shared_detail.s082', {'p0': widget.userId, 'p1': '$cmdCount', 'p2': '$_favor'}),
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
                tooltip: context.tr('app_native.ui.shared_detail.s083'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: widget.userId));
                  showDataToast(context, context.tr('app_native.ui.shared_detail.s084', {'p0': widget.userId}));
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
              V2SelectOption(value: 'overview', label: context.tr('app_native.ui.shared_detail.s085')),
              V2SelectOption(value: 'cards', label: context.tr('app_native.ui.shared_detail.s086', {'p0': '${cards.length}'})),
              V2SelectOption(
                value: 'settings',
                label: context.tr('app_native.ui.shared_detail.s087', {'p0': '${settings.length}'}),
              ),
              V2SelectOption(
                value: 'lua',
                label: context.tr('app_native.ui.shared_detail.s088', {'p0': '${luaVars.length + luaCards.length}'}),
              ),
            ],
            onChanged: (v) {
              setState(() => _tab = v);
              widget.onTabChanged?.call(v);
            },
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
            title: context.tr('app_native.ui.shared_detail.s089'),
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.idCard,
                  size: 18,
                  color: tokens.foreground.withValues(alpha: 0.78),
                ),
                title: context.tr('players.detail_cards'),
                value: context.tr('app_native.ui.shared_detail.s090', {'p0': '${cards.length}'}),
                showChevron: true,
                onTap: () => widget.onOpenSection?.call('cards'),
              ),
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.slidersHorizontal,
                  size: 18,
                  color: tokens.foreground.withValues(alpha: 0.78),
                ),
                title: context.tr('app_native.ui.shared_detail.s091'),
                value: context.tr('app_native.ui.shared_detail.s092', {'p0': '${settings.length}'}),
                showChevron: true,
                onTap: () => widget.onOpenSection?.call('settings'),
              ),
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.moon,
                  size: 18,
                  color: tokens.foreground.withValues(alpha: 0.78),
                ),
                title: context.tr('app_native.ui.shared_detail.s093'),
                value: context.tr('app_native.ui.shared_detail.s092', {'p0': '${luaVars.length + luaCards.length}'}),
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
          title: context.tr('app_native.ui.shared_detail.s094'),
          children: [
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.shieldCheck,
                size: 18,
                color: tokens.foreground.withValues(alpha: 0.78),
              ),
              title: context.tr('banlist.perm_col_trust'),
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
              title: context.tr('players.col_favor'),
              value: '$_favor',
              valueMono: true,
              showChevron: true,
              onTap: _saving
                  ? null
                  : () async {
                      final v = await showStudioInputDialog(
                        context,
                        title: context.tr('app_native.ui.shared_detail.s095'),
                        fieldLabel: context.tr('app_native.ui.shared_detail.s096'),
                        initialValue: '$_favor',
                        keyboardType: TextInputType.number,
                        monospace: true,
                        cancelLabel: context.tr('app_native.ui.shared_detail.s009'),
                        confirmLabel: context.tr('common.save'),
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
              title: context.tr('app_native.ui.shared_detail.s097'),
              value: '$cmdCount',
              valueMono: true,
            ),
          ],
        ),
      ];

  Widget _buildActionSection(AppTokens tokens) => StudioGroupedSection(
        title: context.tr('common.actions'),
        children: [
          if (widget.showOpenChatButton && widget.onOpenChat != null)
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.messageCircle,
                size: 18,
                color: tokens.primary,
              ),
              title: context.tr('app_native.ui.shared_detail.s098'),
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
              title: context.tr('app_native.ui.shared_detail.s070'),
              destructive: true,
              onTap: () => _deleteFriendOrRecord(deleteFriend: true),
            ),
          StudioGroupedRow(
            leading: Icon(
              LucideIcons.trash2,
              size: 18,
              color: tokens.destructive,
            ),
            title: context.tr('app_native.ui.shared_detail.s099'),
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
          V2EmptyState(
            icon: LucideIcons.idCard,
            title: context.tr('app_native.ui.shared_detail.s100'),
            description: context.tr('app_native.ui.shared_detail.s101'),
          )
        else
          StudioGroupedSection(
            title: context.tr('app_native.ui.shared_detail.s086', {'p0': '${cards.length}'}),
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
                          ? context.tr('app_native.ui.shared_detail.s102')
                          : '${c['name']}',
                      subtitle: preview.isEmpty
                          ? context.tr('app_native.ui.shared_detail.s103', {'p0': '${attrs.length}'})
                          : '$preview${attrs.length > 5 ? context.tr('app_native.ui.shared_detail.f04', {'p0': '${attrs.length}'}) : ''}',
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          V2Button(
                            variant: V2ButtonVariant.ghost,
                            size: V2ButtonSize.icon,
                            icon: LucideIcons.copy,
                            tooltip: context.tr('app_native.ui.shared_detail.s105'),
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
                              showDataToast(context, context.tr('app_native.ui.shared_detail.s106'));
                            },
                          ),
                          V2Button(
                            variant: V2ButtonVariant.ghost,
                            size: V2ButtonSize.icon,
                            destructiveText: true,
                            icon: LucideIcons.trash2,
                            tooltip: context.tr('players.del_card'),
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
          V2EmptyState(
            icon: LucideIcons.slidersHorizontal,
            title: context.tr('app_native.ui.shared_detail.s107'),
            description: context.tr('app_native.ui.shared_detail.s108'),
          )
        else
          StudioGroupedSection(
            title: context.tr('app_native.ui.shared_detail.s091'),
            children: [
              for (final s in settings)
                StudioGroupedRow(
                  title: '${s['key'] ?? s['name'] ?? '#${s['id']}'}',
                  subtitle: '${s['groupId'] ?? s['scope'] ?? ''}'.isNotEmpty
                      ? context.tr('app_native.ui.shared_detail.s109', {'p0': '${s['groupId'] ?? s['scope']}'})
                      : null,
                  value: '${s['value'] ?? ''}',
                  valueMono: true,
                  trailing: s['id'] != null
                      ? V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.icon,
                          destructiveText: true,
                          icon: LucideIcons.trash2,
                          tooltip: context.tr('common.delete'),
                          onPressed: () => _deleteSetting(s),
                        )
                      : null,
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
          V2EmptyState(
            icon: LucideIcons.moon,
            title: context.tr('app_native.ui.shared_detail.s110'),
          )
        else ...[
          if (luaVars.isNotEmpty)
            StudioGroupedSection(
              title: context.tr('app_native.ui.shared_detail.s111', {'p0': '${luaVars.length}'}),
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
              title: context.tr('app_native.ui.shared_detail.s112', {'p0': '${luaCards.length}'}),
              children: [
                for (final lc in luaCards)
                  StudioGroupedRow(
                    title: '${lc['scope'] ?? ''}'.isEmpty
                        ? 'default'
                        : '${lc['scope']}',
                    subtitle: '${lc['data'] ?? ''}',
                    showChevron: true,
                    trailing: V2Button(
                      variant: V2ButtonVariant.ghost,
                      size: V2ButtonSize.icon,
                      destructiveText: true,
                      icon: LucideIcons.trash2,
                      tooltip: context.tr('common.delete'),
                      onPressed: () => _deleteLuaCard(lc),
                    ),
                    onTap: () => _editLuaCard(lc),
                  ),
              ],
            ),
        ],
      ];
}
