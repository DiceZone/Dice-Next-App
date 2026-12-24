import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../api/dashboard_log_feed.dart';
import '../l10n/app_localizations.dart';
import '../layout/app_shell.dart';
import '../skin/skin_theme.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/overflow_text.dart';
import '../widgets/v2_ui.dart';
import 'settings_page.dart';

const Map<String, int> _runtimeLevelRank = {
  'trace': 0,
  'debug': 1,
  'info': 2,
  'success': 2,
  'warn': 3,
  'error': 4,
};

/// Dedicated full-screen Runtime Logs page across all platforms (desktop & mobile).
class RuntimeLogsPage extends StatefulWidget {
  const RuntimeLogsPage({super.key});

  @override
  State<RuntimeLogsPage> createState() => _RuntimeLogsPageState();
}

class _RuntimeLogsPageState extends State<RuntimeLogsPage> {
  static const _liveLogsStart = ValueKey('runtime-logs-live');
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  DashboardLogFeed? _feed;
  List<RecentLogEntry> _rows = const [];
  Set<String>? _initialLogIds;
  String _minLevel = 'info';
  String _selectedModule = '';
  RecentLogEntry? _selectedEntry;
  bool _autoFollow = true;
  bool _loading = true;

  StudioShellScope? _shell;
  late final StudioBackRegistration _backReg = StudioBackRegistration(
    canBack: () =>
        mounted &&
        MediaQuery.sizeOf(context).width < 860 &&
        _selectedEntry != null,
    onBack: () {
      setState(() => _selectedEntry = null);
      _shell?.notifyBackStateChanged();
    },
  );

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initStream());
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
    _feed?.dispose();
    _searchController.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final atBottom = (pos.maxScrollExtent - pos.pixels) <= 32;
    if (atBottom != _autoFollow) {
      setState(() => _autoFollow = atBottom);
    }
  }

  void _scrollToBottom({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_autoFollow || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      final target = position.maxScrollExtent;
      if ((target - position.pixels).abs() < 0.5) return;
      if (animate) {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(target);
      }
    });
  }

  Future<void> _initStream() async {
    if (!mounted) return;
    final app = context.read<AppState>();
    try {
      final stats = await app.api.fetchDashboardStats();
      if (!mounted) return;
      _updateRows(stats.recentLogs);
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }

    if (app.enableWs && mounted) {
      _feed?.dispose();
      _feed = DashboardLogFeed(
        baseUrl: app.coreUrl,
        cookieJar: app.cookieJar,
        initial: _rows,
        onRows: (rows) {
          if (!mounted) return;
          _updateRows(rows);
          if (_autoFollow) _scrollToBottom();
        },
      )..start();
    }
  }

  void _updateRows(List<RecentLogEntry> rows) {
    setState(() {
      if (rows.isNotEmpty) {
        _initialLogIds ??= {for (final row in rows) row.id};
      }
      _rows = rows;
      _loading = false;
    });
  }

  Widget _buildLogList(List<RecentLogEntry> rows, bool isDesktop) {
    final initialLogs = _initialLogIds;
    final liveStart = initialLogs == null
        ? rows.length
        : rows.lastIndexWhere((row) => initialLogs.contains(row.id)) + 1;
    final tokens = AppTokens.of(context);

    Widget buildLine(int index) {
      final entry = rows[index];
      return IndexedSemantics(
        index: index,
        child: _RuntimeLogLine(
          entry: entry,
          selected: _selectedEntry?.id == entry.id,
          compact: !isDesktop,
          onTap: () => _openEntryInspector(entry, isDesktop),
        ),
      );
    }

    Widget separator(BuildContext context, int index) => Padding(
          padding: const EdgeInsets.only(left: 14),
          child: Divider(height: 0.5, thickness: 0.5, color: tokens.hairline),
        );

    // Start at the end of the initial history, so only the newest visible
    // rows are built on entry. Live entries extend below the same anchor.
    return CustomScrollView(
      controller: _scrollController,
      center: _liveLogsStart,
      anchor: 1,
      semanticChildCount: rows.length,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          sliver: SliverList.separated(
            itemCount: liveStart,
            addSemanticIndexes: false,
            itemBuilder: (_, index) => buildLine(liveStart - index - 1),
            separatorBuilder: separator,
          ),
        ),
        SliverList.separated(
          key: _liveLogsStart,
          itemCount: rows.length - liveStart,
          addSemanticIndexes: false,
          itemBuilder: (_, index) => buildLine(liveStart + index),
          separatorBuilder: separator,
        ),
      ],
    );
  }

  List<String> get _modules {
    final set = <String>{};
    for (final r in _rows) {
      final m = r.module?.trim();
      if (m != null && m.isNotEmpty) set.add(m);
    }
    return set.toList()..sort();
  }

  List<RecentLogEntry> _filteredRows() {
    final minRank = _runtimeLevelRank[_minLevel] ?? 2;
    final q = _searchController.text.trim().toLowerCase();
    return _rows.where((entry) {
      final norm = entry.normalizedLevel;
      if (_minLevel == 'success') {
        if (norm != 'success' && norm != 'warn' && norm != 'error') {
          return false;
        }
      } else if ((_runtimeLevelRank[norm] ?? 2) < minRank) {
        return false;
      }
      if (_selectedModule.isNotEmpty && (entry.module ?? '') != _selectedModule) {
        return false;
      }
      if (q.isEmpty) return true;
      if (entry.message.toLowerCase().contains(q)) return true;
      if ((entry.module ?? '').toLowerCase().contains(q)) return true;
      if ((entry.messageId ?? '').toLowerCase().contains(q)) return true;
      if (entry.details != null &&
          jsonEncode(entry.details).toLowerCase().contains(q)) {
        return true;
      }
      return false;
    }).toList();
  }

  void _copyDiagnostic(RecentLogEntry entry) {
    final l10n = AppLocalizations.of(context);
    final payload = <String, dynamic>{
      'id': entry.id,
      'timestamp': entry.timestamp,
      'level': entry.level,
      if (entry.module != null && entry.module!.isNotEmpty)
        'module': entry.module,
      'message': entry.message,
      if (entry.details != null) ...entry.details!,
    };
    Clipboard.setData(
      ClipboardData(text: const JsonEncoder.withIndent('  ').convert(payload)),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.t('common.copy_success'))),
    );
  }

  void _openEntryInspector(RecentLogEntry entry, bool isDesktop) {
    setState(() {
      if (isDesktop) {
        _selectedEntry = _selectedEntry?.id == entry.id ? null : entry;
      } else {
        _selectedEntry = entry;
      }
    });
    _shell?.notifyBackStateChanged();
  }

  Future<void> _openModuleFilter(
    BuildContext triggerCtx,
    List<String> modules,
    AppLocalizations l10n,
  ) async {
    final chosen = await showStudioPopoverMenu<String>(
      context: triggerCtx,
      width: 196,
      entries: [
        StudioPopoverItem<String>(
          value: '',
          icon: _selectedModule.isEmpty ? LucideIcons.check : LucideIcons.layers,
          label: l10n.t('common.all'),
        ),
        const StudioPopoverDivider<String>(),
        for (final m in modules)
          StudioPopoverItem<String>(
            value: m,
            icon: _selectedModule == m ? LucideIcons.check : LucideIcons.box,
            label: m,
          ),
      ],
    );
    if (chosen != null && mounted) {
      setState(() => _selectedModule = chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _filteredRows();
    final modules = _modules;
    final hasWallpaper = context.select<AppState, bool>(
      (app) => app.personalization.hasWallpaper,
    );

    // Same colour as the other primary pages, paired with soft neutral pill
    // controls and a clean hairline-framed list. On the narrow canvas the
    // controls and the list take the card colour.
    final onCanvas = StudioSurface.isCanvas(context);
    final pageBg = StudioSurface.page(context, tokens.background);
    final listBg = StudioSurface.fill(context, tokens.background);
    final skinned = tokens.skin != null;
    final controlBg = StudioSurface.fill(
        context, skinned ? tokens.tonalFill : isDark ? const Color(0xFF1F222C) : const Color(0xFFF3F4F6));
    final trackBg = StudioSurface.fill(
        context, skinned ? tokens.tonalFill : isDark ? const Color(0xFF1D202A) : const Color(0xFFF1F2F5));
    final pillActiveBg = onCanvas
        ? tokens.tonalHover
        : skinned
            ? tokens.card
            : isDark ? const Color(0xFF2D313F) : const Color(0xFFFFFFFF);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final isDesktop = w >= 860;
        final hPad = w >= 640 ? 24.0 : 16.0;

        const levels = [
          ('trace', 'TRACE'),
          ('debug', 'DEBUG'),
          ('info', 'INFO'),
          ('success', 'SUCCESS'),
          ('warn', 'WARN'),
          ('error', 'ERROR'),
        ];

        Set<SkinState> levelStates(String level) =>
            {if (_minLevel == level) SkinState.selected};

        final segmentedLevels = Container(
          height: studioControlHeight,
          padding: const EdgeInsets.all(3),
          decoration: tokens.skinned(
            'tabs',
            BoxDecoration(
              color: trackBg,
              borderRadius: BorderRadius.circular(tokens.r(10)),
            ),
          ),
          child: SkinTabRow(
            mainAxisSize: isDesktop ? MainAxisSize.min : MainAxisSize.max,
            selected: levels.indexWhere((lvl) => lvl.$1 == _minLevel),
            children: [
              for (final (index, lvl) in levels.indexed)
                Expanded(
                  flex: isDesktop ? 0 : 1,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _minLevel = lvl.$1),
                    child: SkinContainer(
                      'tabs.item',
                      spot: (first: index == 0, last: index == levels.length - 1, scrolls: false),
                      duration: const Duration(milliseconds: 140),
                      curve: Curves.easeOutCubic,
                      padding: EdgeInsets.symmetric(
                        horizontal: isDesktop ? 12 : 4,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _minLevel == lvl.$1
                            ? pillActiveBg
                            : pillActiveBg.withValues(alpha: 0),
                        borderRadius: BorderRadius.circular(tokens.r(7.5)),
                        boxShadow: _minLevel == lvl.$1 && !isDark && !onCanvas
                            ? [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.06),
                                  blurRadius: 4,
                                  offset: const Offset(0, 1),
                                ),
                              ]
                            : null,
                      ),
                      states: levelStates(lvl.$1),
                      child: OverflowText(
                        lvl.$2,
                        style: tokens
                            .skinBox('tabs.item', levelStates(lvl.$1))
                            .style(TextStyle(
                              fontSize: isDesktop ? 12 : 11,
                              fontWeight: _minLevel == lvl.$1
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: _minLevel == lvl.$1
                                  ? tokens.foreground
                                  : tokens.mutedForeground,
                            )),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );

        final searchField = Container(
          height: studioControlHeight,
          decoration: tokens.skinned(
            'input',
            BoxDecoration(
              color: controlBg,
              borderRadius: BorderRadius.circular(tokens.r(10)),
            ),
          ),
          alignment: Alignment.center,
          child: TextField(
            controller: _searchController,
            style: TextStyle(fontSize: 13.5, color: tokens.foreground),
            decoration: InputDecoration(
              hintText: l10n.t('dashboard.search_logs'),
              hintStyle: TextStyle(
                fontSize: 13.5,
                color: tokens.mutedForeground.withValues(alpha: 0.78),
              ),
              prefixIcon: Icon(
                LucideIcons.search,
                size: 15,
                color: tokens.mutedForeground,
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 36),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: Icon(
                        LucideIcons.x,
                        size: 14,
                        color: tokens.mutedForeground,
                      ),
                      onPressed: () {
                        _searchController.clear();
                        setState(() {});
                      },
                    )
                  : null,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 9,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        );

        final moduleTrigger = modules.isEmpty
            ? null
            : Builder(
                builder: (btnCtx) => GestureDetector(
                  onTap: () => _openModuleFilter(btnCtx, modules, l10n),
                  child: Container(
                    height: studioControlHeight,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: controlBg,
                      borderRadius: BorderRadius.circular(tokens.r(10)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.listFilter,
                          size: 14.5,
                          color: _selectedModule.isNotEmpty
                              ? tokens.primary
                              : tokens.mutedForeground,
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 96),
                          child: OverflowText(
                            _selectedModule.isEmpty
                                ? l10n.t('common.all')
                                : _selectedModule,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: _selectedModule.isNotEmpty
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: _selectedModule.isNotEmpty
                                  ? tokens.primary
                                  : tokens.foreground,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          LucideIcons.chevronDown,
                          size: 14,
                          color: tokens.mutedForeground,
                        ),
                      ],
                    ),
                  ),
                ),
              );

        final mainPane = ColoredBox(
          // Under a skin the page behind already shows its pattern.
          color: hasWallpaper || tokens.skin != null ? Colors.transparent : pageBg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Unified clean header & filter controls
              Padding(
                padding: EdgeInsets.fromLTRB(hPad, 18, hPad, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    V2PageHeader(
                      title: l10n.t('app.runtime_logs'),
                      description: l10n.t('app.runtime_logs_desc'),
                      pageName: 'LOGS',
                      actionsInline: true,
                      actions: Tooltip(
                        message: l10n.t('settings.log_title'),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(tokens.r(10)),
                          onTap: () =>
                              showSettingsModal(context, section: 'basic'),
                          child: Container(
                            height: studioControlHeight,
                            padding: EdgeInsets.symmetric(
                              horizontal: isDesktop ? 12 : 9,
                            ),
                            decoration: BoxDecoration(
                              color: controlBg,
                              borderRadius: BorderRadius.circular(tokens.r(10)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.slidersHorizontal,
                                  size: 15.5,
                                  color: tokens.foreground.withValues(alpha: 0.8),
                                ),
                                if (isDesktop) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    l10n.t('settings.log_title'),
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: tokens.foreground,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (isDesktop)
                      Row(
                        children: [
                          SizedBox(width: 280, child: searchField),
                          if (moduleTrigger != null) ...[
                            const SizedBox(width: 8),
                            moduleTrigger,
                          ],
                          const SizedBox(width: 10),
                          segmentedLevels,
                        ],
                      )
                    else ...[
                      Row(
                        children: [
                          Expanded(child: searchField),
                          if (moduleTrigger != null) ...[
                            const SizedBox(width: 8),
                            moduleTrigger,
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      segmentedLevels,
                    ],
                  ],
                ),
              ),

              // Borderless pure-white grouped log card (matches QQ NT Settings & Overview!)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    0,
                    hPad,
                    isDesktop ? 22 : 16,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: listBg,
                      borderRadius: BorderRadius.circular(tokens.r(12)),
                      border: Border.all(color: tokens.hairline),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      children: [
                        if (_loading && _rows.isEmpty)
                          Center(
                            child: const StudioLoading(),
                          )
                        else if (filtered.isEmpty)
                          Center(
                            child: Text(
                              l10n.t('dashboard.no_logs'),
                              style: TextStyle(
                                fontSize: 13.5,
                                color: tokens.mutedForeground,
                              ),
                            ),
                          )
                        else
                          _buildLogList(filtered, isDesktop),
                        if (!_autoFollow && filtered.isNotEmpty)
                          Positioned(
                            right: 14,
                            bottom: 14,
                            child: GestureDetector(
                              onTap: () {
                                setState(() => _autoFollow = true);
                                _scrollToBottom(animate: true);
                              },
                              child: Container(
                                height: studioControlHeight,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF2B2F3D)
                                      : const Color(0xFF1F2430),
                                  borderRadius: BorderRadius.circular(tokens.r(studioControlHeight / 2)),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black
                                          .withValues(alpha: 0.16),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      LucideIcons.arrowDown,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      l10n.t('dashboard.back_to_latest'),
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

        if (!isDesktop) {
          // Dedicated full-page diagnostic detail screen on narrow viewports
          // with true 1:1 finger-following swipe-back!
          final hasDetail = _selectedEntry != null;
          return StudioDirectionalSwitcher(
            forward: hasDetail,
            surfaceColor: hasWallpaper && !hasDetail
                ? Colors.transparent
                : pageBg,
            canSwipeBack: hasDetail,
            underlyingChild: hasDetail ? mainPane : null,
            onSwipeBack: () {
              setState(() => _selectedEntry = null);
              _shell?.notifyBackStateChanged();
            },
            child: hasDetail
                ? Column(
                    key: ValueKey('log-detail:${_selectedEntry!.id}'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          border:
                              Border(bottom: BorderSide(color: tokens.hairline)),
                        ),
                        child: Row(
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(tokens.r(8)),
                              onTap: () {
                                setState(() => _selectedEntry = null);
                                _shell?.notifyBackStateChanged();
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.chevronLeft,
                                      size: 18,
                                      color: tokens.primary,
                                    ),
                                    Text(
                                      l10n.t('app.runtime_logs'),
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        color: tokens.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Spacer(),
                            V2Button(
                              variant: V2ButtonVariant.outline,
                              size: V2ButtonSize.sm,
                              icon: LucideIcons.copy,
                              label: l10n.t('common.copy'),
                              onPressed: () =>
                                  _copyDiagnostic(_selectedEntry!),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: _RuntimeLogDetail(entry: _selectedEntry!),
                        ),
                      ),
                    ],
                  )
                : KeyedSubtree(
                    key: const ValueKey('log-list'),
                    child: mainPane,
                  ),
          );
        }

        final selected = _selectedEntry;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: mainPane),
            StudioAnimatedSidePanel(
              visible: selected != null,
              width: 360,
              child: selected == null
                  ? null
                  : StudioInspectorPanel(
                      title: l10n.t('dashboard.diagnostic_details'),
                      subtitle: selected.timestamp,
                      leading: Icon(
                        LucideIcons.fileCode2,
                        size: 16,
                        color: tokens.primary,
                      ),
                      onClose: () => setState(() => _selectedEntry = null),
                      footer: V2Button(
                        variant: V2ButtonVariant.outline,
                        size: V2ButtonSize.sm,
                        fullWidth: true,
                        icon: LucideIcons.copy,
                        label: l10n.t('common.copy'),
                        onPressed: () => _copyDiagnostic(selected),
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: _RuntimeLogDetail(entry: selected),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _RuntimeLogLine extends StatefulWidget {
  const _RuntimeLogLine({
    required this.entry,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  final RecentLogEntry entry;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  State<_RuntimeLogLine> createState() => _RuntimeLogLineState();
}

class _RuntimeLogLineState extends State<_RuntimeLogLine> {
  bool _hovered = false;

  V2BadgeVariant _variant(String level) => switch (level) {
        'success' => V2BadgeVariant.success,
        'warn' => V2BadgeVariant.warning,
        'error' => V2BadgeVariant.danger,
        'info' => V2BadgeVariant.info,
        _ => V2BadgeVariant.neutral,
      };

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final norm = widget.entry.normalizedLevel;
    final moduleText = widget.entry.module?.trim() ?? '';
    final bg = widget.selected
        ? tokens.primary.withValues(alpha: 0.09)
        : (_hovered
            ? tokens.surfaceHover
            : tokens.surfaceHover.withValues(alpha: 0));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          color: bg,
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 14 : 20,
            vertical: widget.compact ? 10 : 8.5,
          ),
          child: widget.compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        V2Badge(
                          label: norm.toUpperCase(),
                          variant: _variant(norm),
                          fontSize: 9.5,
                        ),
                        if (moduleText.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Text(
                            moduleText,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.foreground,
                            ),
                          ),
                        ],
                        const Spacer(),
                        Text(
                          widget.entry.timestamp.length > 12
                              ? widget.entry.timestamp
                                  .substring(widget.entry.timestamp.length - 12)
                              : widget.entry.timestamp,
                          style: TextStyle(
                            fontSize: 11,
                            fontFamily: 'monospace',
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      widget.entry.message,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.42,
                        color: tokens.foreground,
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    SizedBox(
                      width: 174,
                      child: Text(
                        widget.entry.timestamp,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          color: tokens.mutedForeground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 82,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: V2Badge(
                          label: norm.toUpperCase(),
                          variant: _variant(norm),
                          fontSize: 10,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 86,
                      child: Text(
                        moduleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: tokens.mutedForeground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.entry.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: tokens.foreground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      LucideIcons.chevronRight,
                      size: 14,
                      color: tokens.mutedForeground.withValues(alpha: 0.5),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _RuntimeLogDetail extends StatelessWidget {
  const _RuntimeLogDetail({required this.entry});

  final RecentLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final payload = <String, dynamic>{
      'id': entry.id,
      'timestamp': entry.timestamp,
      'level': entry.level,
      if (entry.module != null && entry.module!.isNotEmpty)
        'module': entry.module,
      if (entry.details != null) ...entry.details!,
    };
    const encoder = JsonEncoder.withIndent('  ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectableText(
          entry.message,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.55,
            color: tokens.foreground,
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: tokens.card,
            borderRadius: BorderRadius.circular(tokens.r(10)),
            border: Border.all(color: tokens.hairline),
          ),
          child: SelectableText(
            encoder.convert(payload),
            style: TextStyle(
              fontSize: 12,
              fontFamily: 'monospace',
              height: 1.5,
              color: tokens.mutedForeground,
            ),
          ),
        ),
      ],
    );
  }
}
