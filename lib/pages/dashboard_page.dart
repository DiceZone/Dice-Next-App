import 'dart:async';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../layout/app_shell.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/brand_icons.dart';
import '../widgets/v2_ui.dart';
import 'settings_page.dart';

/// Clean native Overview page: live KPIs, interactive smooth Bezier server
/// telemetry (with official handcrafted OS SVG logos), and quick native
/// drill-downs (Runtime Logs now has its own dedicated top-level page!).
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  static const int _chartVisibleWindowSec = 600; // Matches WebUI SERVER_CHART_WINDOW_SECONDS (10 min)
  DashboardStats? _stats;
  SystemInfo? _sysInfo;
  List<SystemHistorySample> _history = const [];
  int _historyRetentionSec = 3600;
  int _lastSampleTs = 0;

  bool _loading = true;
  String? _error;
  Timer? _sysTimer;
  Timer? _statsTimer;
  bool _startedLive = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  @override
  void dispose() {
    _sysTimer?.cancel();
    _statsTimer?.cancel();
    super.dispose();
  }

  void _mergeSysInfo(SystemInfo info) {
    _sysInfo = info;
    final hist = info.history;
    if (hist != null) {
      _historyRetentionSec = hist.window > 0 ? hist.window : 3600;
      if (hist.samples.isNotEmpty) {
        final byTs = <int, SystemHistorySample>{
          for (final s in _history) s.timestampSec: s,
        };
        for (final s in hist.samples) {
          byTs[s.timestampSec] = s;
        }
        final sorted = byTs.values.toList()
          ..sort((a, b) => a.timestampSec.compareTo(b.timestampSec));
        final cutoff = sorted.last.timestampSec - _historyRetentionSec;
        _history = sorted.where((s) => s.timestampSec >= cutoff).toList();
        _lastSampleTs = _history.last.timestampSec;
      }
    } else if (info.cpuLoad >= 0) {
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final sample = SystemHistorySample(
        timestampSec: nowSec,
        cpuLoad: info.cpuLoad,
        memLoad: info.memLoad,
      );
      final next = [..._history, sample];
      final cutoff = nowSec - _historyRetentionSec;
      _history = next.where((s) => s.timestampSec >= cutoff).toList();
    }
  }

  List<SystemHistorySample> get _visibleHistory {
    if (_history.isEmpty) return const [];
    final end = _history.last.timestampSec;
    final cutoff = end - _chartVisibleWindowSec;
    return _history.where((s) => s.timestampSec > cutoff).toList();
  }

  Future<void> _initialLoad() async {
    if (!mounted) return;
    final app = context.read<AppState>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        app.api.fetchDashboardStats(),
        app.api
            .fetchSystemInfo(since: 0)
            .then<SystemInfo?>((v) => v)
            .catchError((_) => null),
      ]);
      if (!mounted) return;
      final stats = results[0] as DashboardStats;
      final sys = results[1] as SystemInfo? ?? stats.system;
      app.markCoreReachable();
      setState(() {
        _stats = stats;
        if (sys != null) _mergeSysInfo(sys);
        _loading = false;
      });

      if (app.enableWs && !_startedLive) {
        _startedLive = true;
        _startPolling(app);
      }
    } on CoreUnreachableException catch (e) {
      if (!mounted) return;
      app.markCoreDisconnected();
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _startPolling(AppState app) {
    _sysTimer?.cancel();
    _sysTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (!mounted) return;
      try {
        final info = await app.api.fetchSystemInfo(since: _lastSampleTs);
        if (!mounted) return;
        setState(() => _mergeSysInfo(info));
      } catch (_) {}
    });

    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      if (!mounted) return;
      try {
        final stats = await app.api.fetchDashboardStats();
        if (!mounted) return;
        app.markCoreReachable();
        setState(() => _stats = stats);
      } catch (_) {}
    });
  }

  String _formatUptime(int seconds) {
    final d = seconds ~/ 86400;
    final h = (seconds % 86400) ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (d > 0) return '${d}d ${h}h';
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  Color _loadColor(double pct, AppTokens tokens) {
    if (!pct.isFinite || pct < 0) return tokens.mutedForeground;
    if (pct >= 90) return const Color(0xFFEF4444);
    if (pct >= 70) return const Color(0xFFF59E0B);
    return const Color(0xFF22C55E);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    if (_loading && _stats == null) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: tokens.primary,
        ),
      );
    }

    if (_error != null && _stats == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.circleAlert, size: 30, color: tokens.destructive),
              const SizedBox(height: 10),
              Text(l10n.t('common.load_fail')),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
              ),
              const SizedBox(height: 14),
              V2Button(
                size: V2ButtonSize.sm,
                icon: LucideIcons.refreshCw,
                label: l10n.t('common.retry'),
                onPressed: _initialLoad,
              ),
            ],
          ),
        ),
      );
    }

    final stats = _stats!;
    final sys = _sysInfo ?? stats.system;
    final latestLog = stats.recentLogs.isNotEmpty ? stats.recentLogs.last : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final hPad = w >= 640 ? 28.0 : 16.0;

        return RefreshIndicator(
          color: tokens.primary,
          onRefresh: _initialLoad,
          child: SingleChildScrollView(
            key: const PageStorageKey('dashboard-scroll'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                V2PageHeader(
                  title: l10n.t('nav.dashboard'),
                  description: l10n.t('dashboard.subtitle'),
                ),
                const SizedBox(height: 20),

                // Unified tonal KPI strip / Apple 2x3 tiles
                _buildKpiStrip(stats, l10n, tokens, isWide: w >= 780),
                const SizedBox(height: 18),

                // Server Health Telemetry with handcrafted OS SVG logos
                _buildTelemetryPanel(sys, l10n, tokens, compact: w < 640),
                const SizedBox(height: 18),

                // Quick Native Destinations (drill into dedicated full pages)
                _buildQuickNavigationGrid(stats, latestLog, l10n, tokens,
                    availableWidth: w - hPad * 2),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildKpiStrip(
    DashboardStats stats,
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isWide,
  }) {
    final metrics = [
      (
        LucideIcons.plugZap,
        l10n.t('dashboard.online_adapters'),
        '${stats.activeConnections} / ${stats.totalAdapters}',
        '/adapters',
      ),
      (
        LucideIcons.users,
        l10n.t('dashboard.user_count'),
        '${stats.playerCount}',
        '/players',
      ),
      (
        LucideIcons.messagesSquare,
        l10n.t('dashboard.group_count'),
        '${stats.groupCount}',
        '/groups',
      ),
      (
        LucideIcons.scrollText,
        l10n.t('dashboard.log_count'),
        '${stats.activeLogs} / ${stats.totalLogs}',
        '/logs',
      ),
      (
        LucideIcons.terminal,
        l10n.t('dashboard.total_commands'),
        '${stats.totalCommands}',
        '/statistics',
      ),
      (
        LucideIcons.clock,
        l10n.t('dashboard.uptime'),
        _formatUptime(stats.uptimeSeconds),
        '/about',
      ),
    ];

    if (isWide) {
      return Container(
        decoration: BoxDecoration(
          color: tokens.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tokens.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(
            children: [
              for (var i = 0; i < metrics.length; i++) ...[
                if (i > 0)
                  VerticalDivider(
                    width: 1,
                    indent: 14,
                    endIndent: 14,
                    color: tokens.hairline,
                  ),
                Expanded(
                  child: _KpiCell(
                    icon: metrics[i].$1,
                    label: metrics[i].$2,
                    value: metrics[i].$3,
                    onTap: () {
                      final route = metrics[i].$4;
                      if (route == '/about') {
                        showSettingsModal(context, section: 'about');
                      } else {
                        StudioShellScope.navigate(context, route);
                      }
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final rows = <Widget>[];
    void openMetric(String route) {
      if (route == '/about') {
        showSettingsModal(context, section: 'about');
      } else {
        StudioShellScope.navigate(context, route);
      }
    }

    for (var i = 0; i < metrics.length; i += 2) {
      rows.add(
        Row(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: tokens.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: tokens.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: _KpiCell(
                  icon: metrics[i].$1,
                  label: metrics[i].$2,
                  value: metrics[i].$3,
                  onTap: () => openMetric(metrics[i].$4),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: tokens.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: tokens.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: _KpiCell(
                  icon: metrics[i + 1].$1,
                  label: metrics[i + 1].$2,
                  value: metrics[i + 1].$3,
                  onTap: () => openMetric(metrics[i + 1].$4),
                ),
              ),
            ),
          ],
        ),
      );
      if (i + 2 < metrics.length) rows.add(const SizedBox(height: 10));
    }
    return Column(children: rows);
  }

  Widget _buildTelemetryPanel(
    SystemInfo? sys,
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool compact,
  }) {
    final cpuPct = sys?.cpuLoad ?? -1.0;
    final memPct = sys != null && sys.memTotalMb > 0 ? sys.memLoad : -1.0;
    final cpuMeta = sys == null ? '' : [
      if (sys.cpuModel.trim().isNotEmpty) sys.cpuModel.trim(),
      if (sys.cpuPhysical > 0 || sys.cpuCores > 0)
        '${sys.cpuPhysical > 0 ? sys.cpuPhysical : sys.cpuCores} ${l10n.t('dashboard.physical')}',
      if (sys.cpuCores > 0) '${sys.cpuCores} ${l10n.t('dashboard.logical')}',
      if (sys.cpuMhz >= 1000) '${(sys.cpuMhz / 1000).toStringAsFixed(2)} GHz'
      else if (sys.cpuMhz > 0) '${sys.cpuMhz.toStringAsFixed(0)} MHz',
    ].join(' · ');
    final memMeta = sys == null || sys.memTotalMb <= 0 ? '' : [
      '${_formatMemory(sys.memUsedMb)} / ${_formatMemory(sys.memTotalMb)}',
      if (sys.memSpeedMhz case final speed? when speed > 0) '$speed MHz',
    ].join(' · ');

    final visibleSamples = _visibleHistory;
    final cpuChart = _InteractiveMetricChart(
      key: const ValueKey('dashboard-cpu-meter'),
      icon: LucideIcons.cpu,
      label: l10n.t('dashboard.cpu'),
      subtitle: cpuMeta,
      compact: compact,
      percent: cpuPct,
      color: _loadColor(cpuPct, tokens),
      samples: visibleSamples,
      windowSec: _chartVisibleWindowSec,
      valueSelector: (s) => s.cpuLoad,
    );
    final memChart = _InteractiveMetricChart(
      key: const ValueKey('dashboard-memory-meter'),
      icon: LucideIcons.memoryStick,
      label: l10n.t('dashboard.memory'),
      subtitle: memMeta,
      compact: compact,
      percent: memPct,
      color: _loadColor(memPct, tokens),
      samples: visibleSamples,
      windowSec: _chartVisibleWindowSec,
      valueSelector: (s) => s.memLoad,
    );

    return Container(
      padding: EdgeInsets.all(compact ? 16 : 20),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.server, size: 16, color: tokens.mutedForeground),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      l10n.t('dashboard.server_info'),
                      style: TextStyle(
                        fontSize: compact ? 14 : 15,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                  ),
                  _cardHelp(tokens, l10n.t('dashboard.history_window', {
                    'minutes': '${_chartVisibleWindowSec ~/ 60}',
                  })),
                ],
              ),
              if (sys != null && sys.os.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OsSvgIcon(osId: sys.osId, size: 15),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        sys.os,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 12 : 13,
                          color: tokens.mutedForeground,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          SizedBox(height: compact ? 12 : 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: cpuChart),
              SizedBox(width: compact ? 12 : 24),
              Expanded(child: memChart),
            ],
          ),
          SizedBox(height: compact ? 10 : 18),
          Row(
            children: [
              Icon(LucideIcons.hardDrive, size: 16, color: tokens.mutedForeground),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  l10n.t('dashboard.disk'),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: tokens.foreground,
                  ),
                ),
              ),
              _cardHelp(tokens, l10n.t('dashboard.disk_hint')),
            ],
          ),
          const SizedBox(height: 8),
          if (sys == null || sys.disks.isEmpty)
            Text(
              l10n.t('dashboard.disk_unavailable'),
              style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
            )
          else for (var idx = 0; idx < sys.disks.length; idx++) ...[
            if (idx > 0) const SizedBox(height: 12),
            _buildDiskBar(sys.disks[idx], tokens),
          ],
        ],
      ),
    );
  }

  String _formatMemory(double mb) => mb >= 1024
      ? '${(mb / 1024).toStringAsFixed(1)} GB'
      : '${mb.toStringAsFixed(0)} MB';

  Widget _cardHelp(AppTokens tokens, String message) => Tooltip(
    message: message,
    triggerMode: TooltipTriggerMode.tap,
    child: SizedBox.square(
      dimension: 24,
      child: Icon(LucideIcons.circleHelp, size: 14, color: tokens.mutedForeground),
    ),
  );

  Widget _buildDiskBar(DiskInfo disk, AppTokens tokens) {
    final pct = disk.load.clamp(0.0, 100.0);
    final barColor = _loadColor(pct, tokens);
    final mount = disk.mount.isNotEmpty ? disk.mount : (disk.path ?? '/');
    final details = [
      if (disk.label.isNotEmpty) disk.label,
      if (disk.model.isNotEmpty) disk.model,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Tooltip(
                message: details.isEmpty ? mount : '$mount · $details',
                triggerMode: TooltipTriggerMode.tap,
                child: Text.rich(
                  TextSpan(
                    text: mount,
                    children: [
                      if (details.isNotEmpty)
                        TextSpan(text: ' · $details', style: TextStyle(color: tokens.mutedForeground)),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: tokens.foreground),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '${disk.usedGb.toStringAsFixed(0)} / ${disk.totalGb.toStringAsFixed(0)} GB · ${pct.toStringAsFixed(0)}%',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: tokens.mutedForeground,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 6,
            child: LinearProgressIndicator(
              value: pct / 100.0,
              backgroundColor: tokens.muted,
              valueColor: AlwaysStoppedAnimation(barColor),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickNavigationGrid(
    DashboardStats stats,
    RecentLogEntry? latestLog,
    AppLocalizations l10n,
    AppTokens tokens, {
    required double availableWidth,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // AppFlowy pastel dopamine palette (borderless soft washes, zero gray-on-white monotony)
    final cards = [
      (
        LucideIcons.terminal,
        l10n.t('app.runtime_logs'),
        latestLog?.message ?? l10n.t('app.runtime_logs_desc'),
        '/runtime-logs',
        isDark ? const Color(0xFF23243B) : const Color(0xFFEBEBFF),
        const Color(0xFF5B57E5),
      ),
      (
        LucideIcons.barChart3,
        l10n.t('nav.statistics'),
        '${stats.totalCommands} · ${stats.groupCount} / ${stats.playerCount}',
        '/statistics',
        isDark ? const Color(0xFF1E2B3B) : const Color(0xFFE5F1FE),
        const Color(0xFF0284C7),
      ),
      (
        LucideIcons.plugZap,
        l10n.t('nav.adapters'),
        '${stats.activeConnections} / ${stats.totalAdapters}',
        '/adapters',
        isDark ? const Color(0xFF1C3028) : const Color(0xFFE3F6EE),
        const Color(0xFF0D9488),
      ),
      (
        LucideIcons.scrollText,
        l10n.t('nav.logs'),
        '${stats.activeLogs} / ${stats.totalLogs}',
        '/logs',
        isDark ? const Color(0xFF35261E) : const Color(0xFFFDEEE5),
        const Color(0xFFEA580C),
      ),
    ];

    const gap = 12.0;
    final cols = availableWidth >= 820 ? 4 : (availableWidth >= 520 ? 2 : 1);
    final cardWidth = (availableWidth - gap * (cols - 1)) / cols;

    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final (icon, title, subtitle, route, cardBg, accent) in cards)
          SizedBox(
            width: cardWidth,
            child: _QuickDrillCard(
              icon: icon,
              title: title,
              subtitle: subtitle,
              cardBg: cardBg,
              accent: accent,
              onTap: () => StudioShellScope.navigate(context, route),
            ),
          ),
      ],
    );
  }
}

class _QuickDrillCard extends StatefulWidget {
  const _QuickDrillCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.cardBg,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color cardBg;
  final Color accent;
  final VoidCallback onTap;

  @override
  State<_QuickDrillCard> createState() => _QuickDrillCardState();
}

class _QuickDrillCardState extends State<_QuickDrillCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hoverBg = Color.lerp(
      widget.cardBg,
      widget.accent,
      isDark ? 0.14 : 0.08,
    )!;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: _hovered ? hoverBg : widget.cardBg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.white.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Icon(widget.icon, size: 15, color: widget.accent),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 14,
                    color: tokens.mutedForeground,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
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

class _KpiCell extends StatefulWidget {
  const _KpiCell({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  State<_KpiCell> createState() => _KpiCellState();
}

class _KpiCellState extends State<_KpiCell> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          color: _hovered
              ? tokens.surfaceHover
              : tokens.surfaceHover.withValues(alpha: 0),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(widget.icon, size: 13.5, color: tokens.mutedForeground),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: tokens.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: tokens.foreground,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InteractiveMetricChart extends StatefulWidget {
  const _InteractiveMetricChart({
    super.key,
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.compact,
    required this.percent,
    required this.color,
    required this.samples,
    required this.windowSec,
    required this.valueSelector,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final bool compact;
  final double percent;
  final Color color;
  final List<SystemHistorySample> samples;
  final int windowSec;
  final double Function(SystemHistorySample) valueSelector;

  @override
  State<_InteractiveMetricChart> createState() =>
      _InteractiveMetricChartState();
}

class _InteractiveMetricChartState extends State<_InteractiveMetricChart> {
  double? _hoverXRatio;

  SystemHistorySample? _hoveredSample() {
    if (_hoverXRatio == null || widget.samples.isEmpty) return null;
    if (widget.samples.length == 1) return widget.samples.first;
    final latestTs = widget.samples.last.timestampSec;
    final span = math.max(widget.windowSec, 60).toDouble();
    final targetTs = (latestTs - span) + _hoverXRatio! * span;
    var best = widget.samples.first;
    var bestDist = (best.timestampSec - targetTs).abs();
    for (final s in widget.samples) {
      final d = (s.timestampSec - targetTs).abs();
      if (d < bestDist) {
        best = s;
        bestDist = d;
      }
    }
    return best;
  }

  String _formatClock(int unixSec) {
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSec * 1000).toLocal();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${p2(dt.hour)}:${p2(dt.minute)}:${p2(dt.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final hovered = _hoveredSample();
    final known = widget.percent.isFinite && widget.percent >= 0;
    final percent = known ? widget.percent.clamp(0.0, 100.0) : 0.0;
    final subtitle = widget.subtitle.isEmpty ? '—' : widget.subtitle;
    final chartHeight = widget.compact ? 20.0 : 132.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(widget.icon, size: 14.5, color: tokens.mutedForeground),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.foreground,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              known ? '${percent.toStringAsFixed(0)}%' : '—',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: tokens.foreground,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Tooltip(
          message: subtitle,
          triggerMode: TooltipTriggerMode.tap,
          child: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 4.5,
            child: LinearProgressIndicator(
              value: percent / 100.0,
              backgroundColor: tokens.muted,
              valueColor: AlwaysStoppedAnimation(widget.color),
            ),
          ),
        ),
        SizedBox(height: widget.compact ? 8 : 14),
        LayoutBuilder(
          builder: (ctx, box) => MouseRegion(
            onHover: (ev) {
              if (box.maxWidth > 0) {
                setState(() {
                  _hoverXRatio =
                      (ev.localPosition.dx / box.maxWidth).clamp(0.0, 1.0);
                });
              }
            },
            onExit: (_) => setState(() => _hoverXRatio = null),
            child: SizedBox(
              height: chartHeight,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(
                    painter: _SmoothTelemetryPainter(
                      samples: widget.samples,
                      windowSec: widget.windowSec,
                      valueSelector: widget.valueSelector,
                      color: widget.color,
                      fallbackPercent: known ? percent : null,
                      hoveredSample: hovered,
                    ),
                  ),
                  if (hovered != null)
                    Align(
                      alignment: AlignmentDirectional.topEnd,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: tokens.card.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            child: Text(
                              '${_formatClock(hovered.timestampSec)} · '
                              '${widget.valueSelector(hovered).clamp(0.0, 100.0).toStringAsFixed(0)}%',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10, color: tokens.mutedForeground),
                            ),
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
    );
  }
}

class _SmoothTelemetryPainter extends CustomPainter {
  _SmoothTelemetryPainter({
    required this.samples,
    required this.windowSec,
    required this.valueSelector,
    required this.color,
    required this.fallbackPercent,
    required this.hoveredSample,
  });

  final List<SystemHistorySample> samples;
  final int windowSec;
  final double Function(SystemHistorySample) valueSelector;
  final Color color;
  final double? fallbackPercent;
  final SystemHistorySample? hoveredSample;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final pts = <Offset>[];
    Offset? hoverPt;
    final padding = size.height > 24 ? 4.0 : 1.0;
    if (samples.length >= 2) {
      final latestTs = samples.last.timestampSec;
      final span = math.max(windowSec, 60).toDouble();
      final minTs = latestTs - span;
      for (final s in samples) {
        final xRatio = ((s.timestampSec - minTs) / span).clamp(0.0, 1.0);
        final yRatio = (valueSelector(s) / 100.0).clamp(0.0, 1.0);
        final pt = Offset(
          xRatio * size.width,
          size.height - (yRatio * (size.height - 2 * padding)) - padding,
        );
        pts.add(pt);
        if (hoveredSample != null &&
            s.timestampSec == hoveredSample!.timestampSec) {
          hoverPt = pt;
        }
      }
    } else if (fallbackPercent case final percent?) {
      final yRatio = (percent / 100.0).clamp(0.0, 1.0);
      final y = size.height - (yRatio * (size.height - 2 * padding)) - padding;
      pts.add(Offset(0, y));
      pts.add(Offset(size.width, y));
    }
    if (pts.isEmpty) return;

    // Crisp hi-tech telemetry polyline (matching Figure 1 sharp peaks!)
    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      linePath.lineTo(pts[i].dx, pts[i].dy);
    }

    final fillPath = Path.from(linePath)
      ..lineTo(pts.last.dx, size.height)
      ..lineTo(pts.first.dx, size.height)
      ..close();

    final fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: 0.17),
          color.withValues(alpha: 0.09),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = color;

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(linePath, strokePaint);

    if (hoverPt != null) {
      canvas.drawLine(
        Offset(hoverPt.dx, 0),
        Offset(hoverPt.dx, size.height),
        Paint()
          ..color = color.withValues(alpha: 0.40)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(
        hoverPt,
        5.0,
        Paint()..color = color.withValues(alpha: 0.22),
      );
      canvas.drawCircle(hoverPt, 2.8, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _SmoothTelemetryPainter old) {
    return old.samples != samples ||
        old.color != color ||
        old.hoveredSample != hoveredSample ||
        old.fallbackPercent != fallbackPercent;
  }
}
