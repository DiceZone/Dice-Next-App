import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/api_models.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/brand_icons.dart';
import '../../widgets/load_failure_banner.dart';
import '../../widgets/v2_ui.dart';
import 'groups_players_pages.dart';

/// Faithful 1:1 native Flutter clone of the official Dice!Next V2 WebUI
/// Statistics dashboard (`Dice-Next-WebUI/src/pages/statistics-page.tsx` and
/// `src/components/statistics/availability-history.tsx`).
class StatisticsPage extends StatefulWidget {
  const StatisticsPage({super.key});

  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  // Range selector: '1', 'yesterday', '3', '7', '14', '30', '60', '90', '180', '365', 'custom'
  String _rangeKey = '7';
  DateTime _customFrom = DateTime.now().subtract(const Duration(days: 6));
  DateTime _customTo = DateTime.now();

  String _platformFilter = '';
  String _adapterFilter = '';
  String _granularity = '1h'; // 5m | 1h | 6h | 1d
  int? _tzOffsetMinutes;

  List<BotAdapter> _adapters = const [];
  Map<String, dynamic> _data = const {};
  Map<String, List<Map<String, dynamic>>> _slotsByDay = const {};
  bool _loading = true;
  bool _loadFailed = false;

  // Interactive chart states
  int? _hoveredDailyIdx;
  int? _hoveredHourIdx;
  String? _selectedAvailDay;
  int? _selectedAvailSlotIdx;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  int get _effectiveDays {
    if (_rangeKey == 'yesterday') return 1;
    if (_rangeKey == 'custom') {
      final diff = _customTo.difference(_customFrom).inDays.abs() + 1;
      return diff.clamp(1, 365);
    }
    return int.tryParse(_rangeKey) ?? 7;
  }

  String _fmtYmd(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String get _rangeSubtitle => switch (_rangeKey) {
        '1' => context.tr('statistics.today'),
        'yesterday' => context.tr('statistics.yesterday'),
        'custom' => '${_fmtYmd(_customFrom)} ~ ${_fmtYmd(_customTo)}',
        _ => context.tr('app_native.ui.statistics.s001', {'p0': '$_effectiveDays'}),
      };

  String get _tzLabel {
    final m = _tzOffsetMinutes;
    if (m == null) return 'UTC';
    final sign = m >= 0 ? '+' : '-';
    final absM = m.abs();
    final h = absM ~/ 60;
    final rem = absM % 60;
    return rem == 0
        ? 'UTC$sign$h'
        : 'UTC$sign$h:${rem.toString().padLeft(2, '0')}';
  }

  Future<void> _load() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;

    // 5m granularity is only valid for <= 7 days (exact WebUI rule)
    if (_granularity == '5m' && _effectiveDays > 7) {
      _granularity = '1h';
    }

    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final qp = <String, String>{
        'days': '$_effectiveDays',
        'granularity': _granularity,
      };
      if (_rangeKey == 'yesterday') {
        qp['period'] = 'yesterday';
      } else if (_rangeKey == 'custom') {
        final start = _customFrom.isBefore(_customTo) ? _customFrom : _customTo;
        final end = _customFrom.isBefore(_customTo) ? _customTo : _customFrom;
        qp['from'] = _fmtYmd(start);
        qp['to'] = _fmtYmd(end);
      }
      if (_platformFilter.isNotEmpty) qp['platform'] = _platformFilter;
      if (_adapterFilter.isNotEmpty) qp['adapter'] = _adapterFilter;

      final query = Uri(queryParameters: qp).query;
      final res = await Future.wait<dynamic>([
        api.getJson('/api/statistics/overview?$query'),
        api.fetchAdapters().catchError((_) => const <BotAdapter>[]),
        api
            .getJson('/api/system/timezone')
            .catchError((_) => const <String, dynamic>{}),
      ]);
      if (!mounted) return;

      final data = res[0] is Map<String, dynamic>
          ? Map<String, dynamic>.from(res[0] as Map<String, dynamic>)
          : const <String, dynamic>{};
      final adapters = res[1] as List<BotAdapter>;
      final tz = res[2] is Map ? res[2] as Map : const {};
      final tzRaw = tz['effective_offset_minutes'] ?? tz['offset_minutes'];
      final offset = tzRaw is num && tzRaw.isFinite ? tzRaw.toInt() : null;
      final slotsByDay = _groupOnlineHistory(
        extractDataMaps(data['online_history'] ?? data['availability_history']),
        offset ?? 0,
      );

      setState(() {
        _data = data;
        _adapters = adapters;
        _tzOffsetMinutes = offset;
        _slotsByDay = slotsByDay;
        _hoveredDailyIdx = null;
        _hoveredHourIdx = null;
        _selectedAvailSlotIdx = null;
        _loading = false;
        _loadFailed = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    }
  }

  Future<void> _pickCustomDate({required bool isStart}) async {
    final today = DateTime.now();
    final initial = isStart ? _customFrom : _customTo;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(today) ? today : initial,
      firstDate: DateTime(2023),
      lastDate: today,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _customFrom = picked;
        if (_customFrom.isAfter(_customTo)) _customTo = picked;
      } else {
        _customTo = picked;
        if (_customTo.isBefore(_customFrom)) _customFrom = picked;
      }
    });
    await _load();
  }

  String _formatCount(num? n) {
    final v = (n ?? 0).round();
    final s = v.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final rem = s.length - i;
      if (i > 0 && rem % 3 == 0 && s[i - 1] != '-') buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  String _shortRelativeTime(dynamic raw) {
    if (raw == null) return '—';
    final str = raw.toString().trim();
    if (str.isEmpty) return '—';
    DateTime? dt;
    final asInt = int.tryParse(str);
    if (asInt != null) {
      dt = DateTime.fromMillisecondsSinceEpoch(
        asInt > 1000000000000 ? asInt : asInt * 1000,
      );
    } else {
      dt = DateTime.tryParse(str);
    }
    if (dt == null) {
      return str.length > 10 ? str.substring(5, 10) : str;
    }
    final diff = DateTime.now().difference(dt.toLocal());
    if (diff.inMinutes < 1) return context.tr('app_native.ui.statistics.s003');
    if (diff.inMinutes < 60) return context.tr('app_native.ui.statistics.s004', {'p0': '${diff.inMinutes}'});
    if (diff.inHours < 24) return context.tr('app_native.ui.statistics.s005', {'p0': '${diff.inHours}'});
    if (diff.inDays < 30) return context.tr('app_native.ui.statistics.s006', {'p0': '${diff.inDays}'});
    return '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    final summary = _data['summary'] is Map<String, dynamic>
        ? _data['summary'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final daily = extractDataMaps(_data['daily_usage']);
    final hourly = _normalizeHourly(
      extractDataMaps(_data['usage_by_hour'] ?? _data['by_hour']),
    );
    final availDaily = extractDataMaps(_data['availability_daily']);
    final scopeComp = extractDataMaps(
      _data['scope_comparison'] ??
          _data['platform_comparison'] ??
          _data['adapter_comparison'],
    );
    final cmdDist = extractDataMaps(_data['command_distribution']);
    final adapterAvail = extractDataMaps(
      _data['adapter_availability'] ?? _data['adapters'],
    );
    final checkResults = _data['check_results'] is Map
        ? Map<String, dynamic>.from(_data['check_results'] as Map)
        : const <String, dynamic>{};
    final diceFaces = extractDataMaps(_data['dice_faces']);
    final topGroups = extractDataMaps(_data['top_groups']);
    final topUsers = extractDataMaps(_data['top_users']);

    // Build platform & adapter filter options (matching Core filters.platforms / filters.adapters)
    final filtersMap = _data['filters'] is Map
        ? _data['filters'] as Map
        : const <String, dynamic>{};
    final rawFilterPlats = filtersMap['platforms'] ?? _data['available_platforms'];
    final rawFilterAdapters = filtersMap['adapters'] ?? _data['available_adapters'];

    final platSet = <String>{
      for (final a in _adapters) a.chatPlatform,
      if (rawFilterPlats is List)
        for (final p in rawFilterPlats)
          if ('$p'.isNotEmpty && '$p' != 'openopq') '$p',
    };
    final platforms = platSet.toList()..sort();

    final adapterOptions = <({String id, String name, String platform})>[];
    final seenAdapterIds = <String>{};
    if (rawFilterAdapters is List) {
      for (final item in rawFilterAdapters) {
        if (item is Map) {
          final id = '${item['id'] ?? item['adapter_id'] ?? ''}';
          final rawPlat = '${item['platform'] ?? item['type'] ?? ''}';
          final plat = rawPlat == 'openopq' ? 'onebot_v11' : rawPlat;
          final name = '${item['name'] ?? id}';
          if (id.isNotEmpty &&
              seenAdapterIds.add(id) &&
              (_platformFilter.isEmpty || plat == _platformFilter)) {
            adapterOptions.add((id: id, name: name, platform: plat));
          }
        }
      }
    }
    for (final a in _adapters) {
      if (seenAdapterIds.add(a.id) &&
          (_platformFilter.isEmpty || a.chatPlatform == _platformFilter)) {
        adapterOptions.add((id: a.id, name: a.name, platform: a.chatPlatform));
      }
    }
    final validAdapter = adapterOptions.any((a) => a.id == _adapterFilter)
        ? _adapterFilter
        : '';

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final hPad = w >= 640 ? 28.0 : 16.0;
        final isWide = w >= 920;
        final isMed = w >= 640;

        return RefreshIndicator(
          color: tokens.primary,
          onRefresh: _load,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 36),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    V2PageHeader(title: l10n.t('nav.statistics')),
                    const SizedBox(height: 16),
                    if (_loadFailed) ...[
                      LoadFailureBanner(onRetry: _load),
                      const SizedBox(height: 12),
                    ],

                    // 1. WebUI Filter Card (Date Range + Platform + Account + Methodology note)
                    _buildFilterCard(
                      tokens: tokens,
                      platforms: platforms,
                      adapters: adapterOptions,
                      selectedAdapter: validAdapter,
                    ),
                    const SizedBox(height: 16),

                    if (_loading && _data.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(42),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: tokens.primary,
                          ),
                        ),
                      )
                    else ...[
                      // 2. Unified 5-Column Divided KPI Strip (exact WebUI style)
                      _buildKpiStrip(tokens, summary, isWide: isWide),
                      const SizedBox(height: 16),

                      // 3. Row 2: Daily Usage Trend Line Chart (2/3) + 24h Hourly Bars (1/3)
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 2,
                              child: _buildDailyTrendCard(tokens, daily),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              flex: 1,
                              child: _buildHourlyCard(tokens, hourly),
                            ),
                          ],
                        )
                      else ...[
                        _buildDailyTrendCard(tokens, daily),
                        const SizedBox(height: 16),
                        _buildHourlyCard(tokens, hourly),
                      ],
                      const SizedBox(height: 16),

                      // 4. Row 3: Availability History (Full-width interactive Day Strip + Slot Detail)
                      _buildAvailabilityHistoryCard(
                        tokens,
                        _slotsByDay,
                        availDaily,
                      ),
                      const SizedBox(height: 16),

                      // 5. Row 4: 3-Column Comparisons (Platform/Account, Command Dist, Adapter Uptime)
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _buildScopeComparisonCard(
                                tokens,
                                scopeComp,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: _buildCommandDistCard(tokens, cmdDist),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: _buildAdapterAvailabilityCard(
                                tokens,
                                adapterAvail,
                              ),
                            ),
                          ],
                        )
                      else ...[
                        _buildScopeComparisonCard(tokens, scopeComp),
                        const SizedBox(height: 16),
                        _buildCommandDistCard(tokens, cmdDist),
                        const SizedBox(height: 16),
                        _buildAdapterAvailabilityCard(tokens, adapterAvail),
                      ],
                      const SizedBox(height: 16),

                      // 6. Row 5: Check Outcomes (1/2) + Dice Face Histograms (1/2)
                      if (isMed)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _buildCheckResultsCard(
                                tokens,
                                checkResults,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: _buildDiceFacesCard(tokens, diceFaces),
                            ),
                          ],
                        )
                      else ...[
                        _buildCheckResultsCard(tokens, checkResults),
                        const SizedBox(height: 16),
                        _buildDiceFacesCard(tokens, diceFaces),
                      ],
                      const SizedBox(height: 16),

                      // 7. Row 6: Active Groups Ranking + Active Players Ranking (clean WebUI tables)
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _buildTopGroupsCard(tokens, topGroups),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: _buildTopUsersCard(tokens, topUsers),
                            ),
                          ],
                        )
                      else ...[
                        _buildTopGroupsCard(tokens, topGroups),
                        const SizedBox(height: 16),
                        _buildTopUsersCard(tokens, topUsers),
                      ],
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

  // ── 1. Filter Card ────────────────────────────────────────────────────────

  Widget _buildFilterCard({
    required AppTokens tokens,
    required List<String> platforms,
    required List<({String id, String name, String platform})> adapters,
    required String selectedAdapter,
  }) {
    return V2Card(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              _FilterField(
                label: context.tr('app_native.ui.statistics.s007'),
                child: V2Select<String>(
                  value: _rangeKey,
                  width: 168,
                  tonal: true,
                  options: [
                    V2SelectOption(value: '1', label: context.tr('statistics.today')),
                    V2SelectOption(value: 'yesterday', label: context.tr('statistics.yesterday')),
                    V2SelectOption(value: '3', label: context.tr('app_native.ui.statistics.s008')),
                    V2SelectOption(value: '7', label: context.tr('app_native.ui.statistics.s009')),
                    V2SelectOption(value: '14', label: context.tr('app_native.ui.statistics.s010')),
                    V2SelectOption(value: '30', label: context.tr('app_native.ui.statistics.s011')),
                    V2SelectOption(value: '60', label: context.tr('app_native.ui.statistics.s012')),
                    V2SelectOption(value: '90', label: context.tr('app_native.ui.statistics.s013')),
                    V2SelectOption(value: '180', label: context.tr('app_native.ui.statistics.s014')),
                    V2SelectOption(value: '365', label: context.tr('app_native.ui.statistics.s015')),
                    V2SelectOption(value: 'custom', label: context.tr('app_native.ui.statistics.s016')),
                  ],
                  onChanged: (v) {
                    setState(() => _rangeKey = v);
                    _load();
                  },
                ),
              ),
              _FilterField(
                label: context.tr('statistics.platform_filter'),
                child: V2Select<String>(
                  value: _platformFilter,
                  width: 162,
                  tonal: true,
                  options: [
                    V2SelectOption(value: '', label: context.tr('statistics.all_platforms')),
                    for (final p in platforms)
                      V2SelectOption(
                        value: p,
                        label: platformDisplayName(p),
                        leading: PlatformSvgIcon(platform: p, size: 14),
                      ),
                  ],
                  onChanged: (v) {
                    setState(() {
                      _platformFilter = v;
                      _adapterFilter = '';
                    });
                    _load();
                  },
                ),
              ),
              _FilterField(
                label: context.tr('app_native.ui.statistics.s017'),
                child: V2Select<String>(
                  value: selectedAdapter,
                  width: 184,
                  tonal: true,
                  options: [
                    V2SelectOption(value: '', label: context.tr('app_native.ui.statistics.s018')),
                    for (final a in adapters)
                      V2SelectOption(
                        value: a.id,
                        label: a.name,
                        leading: a.platform.isNotEmpty
                            ? PlatformSvgIcon(platform: a.platform, size: 14)
                            : null,
                      ),
                  ],
                  onChanged: (v) {
                    setState(() => _adapterFilter = v);
                    _load();
                  },
                ),
              ),
              if (_rangeKey == 'custom') ...[
                _FilterField(
                  label: context.tr('statistics.from'),
                  child: V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.md,
                    icon: LucideIcons.calendar,
                    label: _fmtYmd(_customFrom),
                    onPressed: () => _pickCustomDate(isStart: true),
                  ),
                ),
                _FilterField(
                  label: context.tr('statistics.to'),
                  child: V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.md,
                    icon: LucideIcons.calendar,
                    label: _fmtYmd(_customTo),
                    onPressed: () => _pickCustomDate(isStart: false),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: tokens.hairline),
          const SizedBox(height: 9),
          Row(
            children: [
              Icon(
                LucideIcons.info,
                size: 13.5,
                color: tokens.mutedForeground,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  context.tr('app_native.ui.statistics.s019', {'p0': _tzLabel}),
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.mutedForeground,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── 2. Unified 5-Column Divided KPI Strip ─────────────────────────────────

  Widget _buildKpiStrip(
    AppTokens tokens,
    Map<String, dynamic> summary, {
    required bool isWide,
  }) {
    final totalCmds = (summary['total_commands'] as num?) ?? 0;
    final totalRolls = (summary['total_rolls'] as num?) ?? 0;
    final rollPct = totalCmds > 0 ? (totalRolls * 100.0 / totalCmds) : 0.0;
    final activeUsers =
        (summary['active_users'] ?? summary['total_players'] ?? 0) as num;
    final activeGroups = (summary['active_groups'] as num?) ?? 0;
    final uptime = ((summary['uptime_percent'] ??
            summary['availability_rate'] ??
            0) as num)
        .toDouble();
    final onlineAdapters =
        ((summary['adapter_online'] ?? summary['online_adapters']) as num?)
                ?.toInt() ??
            _adapters.where((a) => a.status == 'connected').length;
    final totalAdapters =
        ((summary['adapter_total'] ?? summary['total_adapters']) as num?)
                ?.toInt() ??
            _adapters.length;

    final metrics = [
      (
        label: context.tr('app_native.ui.statistics.s020'),
        value: _formatCount(totalCmds),
        sub: _rangeSubtitle,
        accent: tokens.primary,
      ),
      (
        label: context.tr('app_native.ui.statistics.s021'),
        value: _formatCount(totalRolls),
        sub: context.tr('app_native.ui.statistics.s022', {'p0': rollPct.toStringAsFixed(1)}),
        accent: const Color(0xFF06B6D4),
      ),
      (
        label: context.tr('app_native.ui.statistics.s023'),
        value: _formatCount(activeUsers),
        sub: context.tr('app_native.ui.statistics.s024'),
        accent: const Color(0xFF8B5CF6),
      ),
      (
        label: context.tr('app_native.ui.statistics.s025'),
        value: _formatCount(activeGroups),
        sub: context.tr('app_native.ui.statistics.s024'),
        accent: const Color(0xFFF59E0B),
      ),
      (
        label: context.tr('app_native.ui.statistics.s026'),
        value: '${uptime.toStringAsFixed(1)}%',
        sub: context.tr('app_native.ui.statistics.s027', {'p0': '$onlineAdapters', 'p1': '$totalAdapters'}),
        accent: uptime >= 99
            ? const Color(0xFF10B981)
            : (uptime >= 90
                ? const Color(0xFFF59E0B)
                : const Color(0xFFF43F5E)),
      ),
    ];

    if (isWide) {
      return V2Card(
        padding: EdgeInsets.zero,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < metrics.length; i++) ...[
                if (i > 0) VerticalDivider(width: 1, color: tokens.hairline),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 16,
                    ),
                    child: _KpiCell(
                      label: metrics[i].label,
                      value: metrics[i].value,
                      sub: metrics[i].sub,
                      dotColor: metrics[i].accent,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return V2Card(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < metrics.length; i += 2) ...[
            if (i > 0) Divider(height: 1, color: tokens.hairline),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: _KpiCell(
                        label: metrics[i].label,
                        value: metrics[i].value,
                        sub: metrics[i].sub,
                        dotColor: metrics[i].accent,
                      ),
                    ),
                  ),
                  if (i + 1 < metrics.length) ...[
                    VerticalDivider(width: 1, color: tokens.hairline),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: _KpiCell(
                          label: metrics[i + 1].label,
                          value: metrics[i + 1].value,
                          sub: metrics[i + 1].sub,
                          dotColor: metrics[i + 1].accent,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── 3A. Daily Usage Trend Dual Line Chart ─────────────────────────────────

  Widget _buildDailyTrendCard(
    AppTokens tokens,
    List<Map<String, dynamic>> daily,
  ) {
    const cyanColor = Color(0xFF06B6D4);
    final hovered = (_hoveredDailyIdx != null &&
            _hoveredDailyIdx! >= 0 &&
            _hoveredDailyIdx! < daily.length)
        ? daily[_hoveredDailyIdx!]
        : null;

    return V2Card(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('statistics.daily_trend'),
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hovered != null
                          ? context.tr('app_native.ui.statistics.s028', {'p0': '${hovered['date'] ?? hovered['day'] ?? ''}', 'p1': '${hovered['commands'] ?? 0}', 'p2': '${hovered['rolls'] ?? 0}'})
                          : context.tr('app_native.ui.statistics.s029', {'p0': '${daily.length}'}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: hovered != null ? 'monospace' : null,
                        color: tokens.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _LegendDot(color: tokens.primary, label: context.tr('players.col_count')),
              const SizedBox(width: 12),
              _LegendDot(color: cyanColor, label: context.tr('app_native.ui.statistics.s030')),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 210,
            child: daily.isEmpty
                ? Center(
                    child: Text(
                      context.tr('app_native.ui.statistics.s031'),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tokens.mutedForeground,
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (ctx, box) {
                      void updateHover(Offset localPos) {
                        const leftPad = 42.0;
                        const rightPad = 12.0;
                        final plotW = math.max(
                          1.0,
                          box.maxWidth - leftPad - rightPad,
                        );
                        final rel = ((localPos.dx - leftPad) / plotW)
                            .clamp(0.0, 1.0);
                        final idx = daily.length <= 1
                            ? 0
                            : (rel * (daily.length - 1)).round();
                        if (_hoveredDailyIdx != idx) {
                          setState(() => _hoveredDailyIdx = idx);
                        }
                      }

                      return MouseRegion(
                        onHover: (e) => updateHover(e.localPosition),
                        onExit: (_) => setState(() => _hoveredDailyIdx = null),
                        child: GestureDetector(
                          onTapDown: (d) => updateHover(d.localPosition),
                          child: CustomPaint(
                            painter: _DailyTrendLinePainter(
                              items: daily,
                              cmdColor: tokens.primary,
                              rollColor: cyanColor,
                              gridColor: tokens.hairline,
                              labelColor: tokens.mutedForeground,
                              cardBg: tokens.card,
                              hoveredIdx: _hoveredDailyIdx,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // ── 3B. 24-Hour Active Distribution Paired Bars ───────────────────────────

  List<Map<String, dynamic>> _normalizeHourly(
    List<Map<String, dynamic>> raw,
  ) {
    if (raw.isEmpty) return const [];
    final byH = <int, Map<String, dynamic>>{};
    for (var i = 0; i < raw.length; i++) {
      final h = (raw[i]['hour'] as num?)?.toInt() ?? i;
      if (h >= 0 && h < 24) byH[h] = raw[i];
    }
    return [
      for (var h = 0; h < 24; h++)
        byH[h] ?? {'hour': h, 'commands': 0, 'rolls': 0},
    ];
  }

  Widget _buildHourlyCard(
    AppTokens tokens,
    List<Map<String, dynamic>> hourly,
  ) {
    const cyanColor = Color(0xFF06B6D4);
    final hovered = (_hoveredHourIdx != null &&
            _hoveredHourIdx! >= 0 &&
            _hoveredHourIdx! < hourly.length)
        ? hourly[_hoveredHourIdx!]
        : null;

    return V2Card(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('app_native.ui.statistics.s032'),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: tokens.foreground,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            hovered != null
                ? context.tr('app_native.ui.statistics.s033', {'p0': hovered['hour'].toString().padLeft(2, '0'), 'p1': '${hovered['commands'] ?? 0}', 'p2': '${hovered['rolls'] ?? 0}'})
                : context.tr('app_native.ui.statistics.s034'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontFamily: hovered != null ? 'monospace' : null,
              color: tokens.mutedForeground,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 184,
            child: hourly.isEmpty
                ? Center(
                    child: Text(
                      context.tr('app_native.ui.statistics.s035'),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tokens.mutedForeground,
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (ctx, box) {
                      void updateHover(Offset pos) {
                        final idx = ((pos.dx / math.max(1.0, box.maxWidth)) *
                                hourly.length)
                            .floor()
                            .clamp(0, hourly.length - 1);
                        if (_hoveredHourIdx != idx) {
                          setState(() => _hoveredHourIdx = idx);
                        }
                      }

                      return MouseRegion(
                        onHover: (e) => updateHover(e.localPosition),
                        onExit: (_) => setState(() => _hoveredHourIdx = null),
                        child: GestureDetector(
                          onTapDown: (d) => updateHover(d.localPosition),
                          child: CustomPaint(
                            painter: _HourlyBarsPainter(
                              items: hourly,
                              cmdColor: tokens.primary,
                              rollColor: cyanColor,
                              gridColor: tokens.hairline,
                              hoveredIdx: _hoveredHourIdx,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < 5; i++)
                Expanded(
                  child: Text(
                    const ['00:00', '06:00', '12:00', '18:00', '23:00'][i],
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    textAlign: i == 0
                        ? TextAlign.left
                        : (i == 4 ? TextAlign.right : TextAlign.center),
                    style: TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                      color: tokens.mutedForeground,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ── 4. Availability History (WebUI availability-history.tsx 1:1 Clone) ────

  Color _availabilityStateColor(
    String state,
    AppTokens tokens,
  ) =>
      switch (state) {
        'online' => const Color(0xFF10B981),
        'partial' || 'degraded' => const Color(0xFFF59E0B),
        'offline' => const Color(0xFFF43F5E),
        _ => tokens.tonalHover,
      };

  String _availabilityStateLabel(String state) => switch (state) {
        'online' => context.tr('statistics.online'),
        'partial' || 'degraded' => context.tr('statistics.partial'),
        'offline' => context.tr('statistics.offline'),
        _ => context.tr('app_native.ui.statistics.s036'),
      };

  String _deriveStatus(Map<String, dynamic> item) {
    final explicit = item['status']?.toString().toLowerCase() ?? '';
    if (explicit == 'online' ||
        explicit == 'partial' ||
        explicit == 'degraded' ||
        explicit == 'offline' ||
        explicit == 'none' ||
        explicit == 'empty') {
      return explicit == 'empty' ? 'none' : explicit;
    }
    final samples = (item['samples'] as num?)?.toInt() ??
        (item['total_samples'] as num?)?.toInt() ??
        -1;
    if (samples == 0) return 'none';
    final total = (item['total_count'] as num?)?.toInt() ??
        (item['total'] as num?)?.toInt() ??
        (item['total_adapters'] as num?)?.toInt() ??
        0;
    final online = (item['online_count'] as num?)?.toInt() ??
        (item['online'] as num?)?.toInt() ??
        (item['online_adapters'] as num?)?.toInt() ??
        0;
    if (total > 0) {
      if (online >= total) return 'online';
      if (online > 0) return 'partial';
      return 'offline';
    }
    final pct = (item['uptime_percent'] as num?)?.toDouble();
    if (pct == null) return 'none';
    if (pct >= 99.5) return 'online';
    if (pct > 0) return 'partial';
    return 'offline';
  }

  // The core sends UTC ISO strings. Older sources also use Unix seconds
  // or milliseconds. Never let an invalid sample take down the dashboard.
  static final _zoneSuffix = RegExp(r'(?:[zZ]|[+-]\d{2}:?\d{2})$');

  DateTime? _sampleTime(Object? raw) {
    final text = raw is String ? raw.trim() : '';
    final epoch = raw is num ? raw : int.tryParse(text);
    if (epoch != null) {
      if (!epoch.isFinite || epoch.abs() > 8640000000000000) return null;
      final millis = epoch.abs() < 100000000000 ? epoch * 1000 : epoch;
      return DateTime.fromMillisecondsSinceEpoch(millis.toInt(), isUtc: true);
    }
    if (text.length < 16) return null;
    return DateTime.tryParse(_zoneSuffix.hasMatch(text) ? text : '${text}Z');
  }

  Map<String, List<Map<String, dynamic>>> _groupOnlineHistory(
    List<Map<String, dynamic>> history,
    int offsetMinutes,
  ) {
    final days = <String, List<Map<String, dynamic>>>{};
    final offset = Duration(minutes: offsetMinutes);
    for (final slot in history) {
      final raw = slot['sampled_at'] ?? slot['ts'] ?? slot['timestamp'] ??
          slot['time'] ?? slot['bucket'];
      final utc = _sampleTime(raw);
      String day;
      String time;
      if (utc != null) {
        final millis = utc.millisecondsSinceEpoch + offset.inMilliseconds;
        if (millis.abs() > 8640000000000000) continue;
        final dt = utc.add(offset);
        day = _fmtYmd(dt);
        time = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      } else {
        // Some older responses provide a calendar date and a label only.
        final date = '${slot['date'] ?? slot['day'] ?? ''}'.trim();
        if (date.length < 10 || DateTime.tryParse(date.substring(0, 10)) == null) {
          continue;
        }
        day = date.substring(0, 10);
        time = '${slot['time'] ?? ''}';
      }
      final label = '${slot['label'] ?? ''}'.trim();
      (days[day] ??= []).add({
        ...slot,
        'label': label.isNotEmpty ? label : time,
        'online': slot['online_count'] ?? slot['online'],
        'total': slot['total_count'] ?? slot['total'],
      });
    }
    return days;
  }

  Widget _historyStrip({required double gap, required List<Widget> children}) {
    return LayoutBuilder(builder: (_, box) {
      // Keep room for the samples themselves, even with 288 slots or 365 days.
      final width = box.maxWidth / children.length;
      return Row(
        spacing: width < 3 ? 0 : math.min(gap, width / 3),
        children: children,
      );
    });
  }

  Widget _buildAvailabilityHistoryCard(
    AppTokens tokens,
    Map<String, List<Map<String, dynamic>>> slotsByDay,
    List<Map<String, dynamic>> dailyRaw,
  ) {
    // Build day overview list (prefer availability_daily, else aggregate from history)
    final daySummaries = <Map<String, dynamic>>[];
    if (dailyRaw.isNotEmpty) {
      daySummaries.addAll(dailyRaw);
    } else {
      final sortedDays = slotsByDay.keys.toList()..sort();
      for (final day in sortedDays) {
        final list = slotsByDay[day]!;
        var onlineCount = 0;
        var partialCount = 0;
        var offlineCount = 0;
        for (final s in list) {
          final st = _deriveStatus(s);
          if (st == 'online') onlineCount++;
          if (st == 'partial' || st == 'degraded') partialCount++;
          if (st == 'offline') offlineCount++;
        }
        final activeTotal = onlineCount + partialCount + offlineCount;
        final status = activeTotal == 0
            ? 'none'
            : (offlineCount == activeTotal
                ? 'offline'
                : (onlineCount == activeTotal ? 'online' : 'partial'));
        daySummaries.add({
          'date': day,
          'status': status,
          'uptime_percent': activeTotal > 0
              ? ((onlineCount + partialCount * 0.5) * 100.0 / activeTotal)
              : null,
        });
      }
    }

    final dayKeys = daySummaries
        .map((d) => '${d['date'] ?? d['day'] ?? ''}')
        .where((s) => s.isNotEmpty)
        .toList();
    final activeDay = (dayKeys.contains(_selectedAvailDay))
        ? _selectedAvailDay!
        : (dayKeys.isNotEmpty ? dayKeys.last : '');
    final activeDayIdx = dayKeys.indexOf(activeDay);
    final activeSlots = slotsByDay[activeDay] ?? const <Map<String, dynamic>>[];
    final inspectedSlot = (_selectedAvailSlotIdx != null &&
            _selectedAvailSlotIdx! >= 0 &&
            _selectedAvailSlotIdx! < activeSlots.length)
        ? activeSlots[_selectedAvailSlotIdx!]
        : (activeSlots.isNotEmpty ? activeSlots.last : null);

    return V2Card(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('app_native.ui.statistics.s037'),
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      context.tr('app_native.ui.statistics.s038'),
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              V2Select<String>(
                value: _granularity,
                width: 112,
                height: 32,
                fontSize: 12,
                tonal: true,
                options: [
                  if (_effectiveDays <= 7)
                    V2SelectOption(value: '5m', label: context.tr('app_native.ui.statistics.s039')),
                  V2SelectOption(value: '1h', label: context.tr('app_native.ui.statistics.s040')),
                  V2SelectOption(value: '6h', label: context.tr('app_native.ui.statistics.s041')),
                  V2SelectOption(value: '1d', label: context.tr('app_native.ui.statistics.s042')),
                ],
                onChanged: (v) {
                  setState(() => _granularity = v);
                  _load();
                },
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (daySummaries.isEmpty)
            Container(
              height: 82,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(tokens.r(10)),
              ),
              child: Text(
                context.tr('app_native.ui.statistics.s043'),
                style: TextStyle(
                  fontSize: 12.5,
                  color: tokens.mutedForeground,
                ),
              ),
            )
          else ...[
            // Top Day Overview Strip
            if (daySummaries.isNotEmpty) ...[
              SizedBox(
                height: 30,
                child: _historyStrip(
                  gap: 3,
                  children: [
                    for (var i = 0; i < daySummaries.length; i++) ...[
                      Expanded(
                        child: Builder(
                          builder: (_) {
                            final item = daySummaries[i];
                            final dateStr =
                                '${item['date'] ?? item['day'] ?? ''}';
                            final st = _deriveStatus(item);
                            final color = _availabilityStateColor(st, tokens);
                            final isSelected = dateStr == activeDay;
                            final pct =
                                (item['uptime_percent'] as num?)?.toDouble();
                            return Tooltip(
                              message:
                                  '$dateStr · ${_availabilityStateLabel(st)}${pct != null ? ' (${pct.toStringAsFixed(1)}%)' : ''}',
                              child: GestureDetector(
                                onTap: () => setState(() {
                                  _selectedAvailDay = dateStr;
                                  _selectedAvailSlotIdx = null;
                                }),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: color.withValues(
                                      alpha: isSelected ? 1.0 : 0.78,
                                    ),
                                    borderRadius:
                                        BorderRadius.circular(tokens.r(4)),
                                    border: isSelected
                                        ? Border.all(
                                            color: tokens.foreground,
                                            width: 1.5,
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    dayKeys.isNotEmpty ? dayKeys.first : '',
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: tokens.mutedForeground,
                    ),
                  ),
                  Text(
                    context.tr('app_native.ui.statistics.s044', {'p0': '${daySummaries.length}'}),
                    style: TextStyle(
                      fontSize: 11,
                      color: tokens.mutedForeground,
                    ),
                  ),
                  Text(
                    dayKeys.isNotEmpty ? dayKeys.last : '',
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: tokens.mutedForeground,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
            ],

            // Day Detail Sub-Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(tokens.r(10)),
                border: Border.all(color: tokens.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          V2Button(
                            variant: V2ButtonVariant.ghost,
                            size: V2ButtonSize.icon,
                            icon: LucideIcons.chevronLeft,
                            onPressed: activeDayIdx > 0
                                ? () => setState(() {
                                      _selectedAvailDay =
                                          dayKeys[activeDayIdx - 1];
                                      _selectedAvailSlotIdx = null;
                                    })
                                : null,
                          ),
                          if (dayKeys.length > 1)
                            V2Select<String>(
                              value: activeDay,
                              width: 118,
                              height: 30,
                              fontSize: 12,
                              tonal: true,
                              options: [
                                for (final dk in dayKeys)
                                  V2SelectOption(value: dk, label: dk),
                              ],
                              onChanged: (v) => setState(() {
                                _selectedAvailDay = v;
                                _selectedAvailSlotIdx = null;
                              }),
                            )
                          else
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                              child: Text(
                                activeDay.isEmpty ? context.tr('app_native.ui.statistics.s045') : activeDay,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w600,
                                  color: tokens.foreground,
                                ),
                              ),
                            ),
                          V2Button(
                            variant: V2ButtonVariant.ghost,
                            size: V2ButtonSize.icon,
                            icon: LucideIcons.chevronRight,
                            onPressed: activeDayIdx >= 0 &&
                                    activeDayIdx < dayKeys.length - 1
                                ? () => setState(() {
                                      _selectedAvailDay =
                                          dayKeys[activeDayIdx + 1];
                                      _selectedAvailSlotIdx = null;
                                    })
                                : null,
                          ),
                        ],
                      ),
                      if (inspectedSlot != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.card,
                            borderRadius: BorderRadius.circular(tokens.r(7)),
                            border: Border.all(color: tokens.hairline),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: _availabilityStateColor(
                                    _deriveStatus(inspectedSlot),
                                    tokens,
                                  ),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  '${inspectedSlot['label']} · ${_availabilityStateLabel(_deriveStatus(inspectedSlot))}'
                                  '${inspectedSlot['total'] != null ? ' (${inspectedSlot['online'] ?? 0}/${inspectedSlot['total']})' : ''}',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontFamily: 'monospace',
                                    color: tokens.foreground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 36,
                    child: activeSlots.isEmpty
                        ? Center(
                            child: Text(
                              context.tr('app_native.ui.statistics.s046'),
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.mutedForeground,
                              ),
                            ),
                          )
                        : _historyStrip(
                            gap: activeSlots.length > 60 ? 1 : 2,
                            children: [
                              for (var i = 0; i < activeSlots.length; i++) ...[
                                Expanded(
                                  child: MouseRegion(
                                    onEnter: (_) => setState(
                                      () => _selectedAvailSlotIdx = i,
                                    ),
                                    child: GestureDetector(
                                      onTap: () => setState(
                                        () => _selectedAvailSlotIdx = i,
                                      ),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: _availabilityStateColor(
                                            _deriveStatus(activeSlots[i]),
                                            tokens,
                                          ).withValues(
                                            alpha: _selectedAvailSlotIdx == i
                                                ? 1.0
                                                : 0.82,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            activeSlots.length > 60 ? 1.5 : 3,
                                          ),
                                          border: _selectedAvailSlotIdx == i
                                              ? Border.all(
                                                  color: tokens.foreground,
                                                  width: 1,
                                                )
                                              : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (var i = 0; i < 5; i++)
                        Expanded(
                          child: Text(
                            const ['00:00', '06:00', '12:00', '18:00', '24:00'][i],
                            maxLines: 1,
                            overflow: TextOverflow.fade,
                            softWrap: false,
                            textAlign: i == 0
                                ? TextAlign.left
                                : (i == 4
                                    ? TextAlign.right
                                    : TextAlign.center),
                            style: TextStyle(
                              fontSize: 10,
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
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              _LegendDot(color: Color(0xFF10B981), label: context.tr('statistics.online')),
              _LegendDot(color: Color(0xFFF59E0B), label: context.tr('statistics.partial')),
              _LegendDot(color: Color(0xFFF43F5E), label: context.tr('statistics.offline')),
              _LegendDot(color: tokens.tonalHover, label: context.tr('app_native.ui.statistics.s036')),
            ],
          ),
        ],
      ),
    );
  }

  // ── 5A. Scope Comparison Card ─────────────────────────────────────────────

  Widget _buildScopeComparisonCard(
    AppTokens tokens,
    List<Map<String, dynamic>> items,
  ) {
    final maxCmds = items.fold<num>(
      1,
      (m, e) => math.max(
        m,
        (e['commands'] ?? e['command_count'] ?? 0) as num,
      ),
    );

    return V2Card(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('app_native.ui.statistics.s047'),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: tokens.foreground,
            ),
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            _emptyBlock(tokens, context.tr('app_native.ui.statistics.s048'))
          else
            for (var i = 0; i < items.take(8).length; i++) ...[
              if (i > 0) const SizedBox(height: 11),
              Builder(
                builder: (_) {
                  final p = items[i];
                  final cmds =
                      (p['commands'] ?? p['command_count'] ?? 0) as num;
                  final rolls = (p['rolls'] ?? p['roll_count'] ?? 0) as num;
                  final plat = '${p['platform'] ?? p['type'] ?? ''}';
                  final label = '${p['label'] ?? p['name'] ?? ''}'.isNotEmpty
                      ? '${p['label'] ?? p['name']}'
                      : platformDisplayName(plat);
                  return _ProgressMetricRow(
                    leading: plat.isNotEmpty
                        ? PlatformSvgIcon(platform: plat, size: 14)
                        : null,
                    label: label,
                    valueText: _formatCount(cmds),
                    subText: context.tr('app_native.ui.statistics.s049', {'p0': _formatCount(rolls)}),
                    ratio: (cmds / maxCmds).clamp(0.0, 1.0),
                    barColor: tokens.primary,
                  );
                },
              ),
            ],
        ],
      ),
    );
  }

  // ── 5B. Command Distribution Card ─────────────────────────────────────────

  Widget _buildCommandDistCard(
    AppTokens tokens,
    List<Map<String, dynamic>> items,
  ) {
    final total = items.fold<num>(
      0,
      (sum, e) => sum + ((e['count'] as num?) ?? 0),
    );
    final colors = [
      tokens.primary,
      const Color(0xFF06B6D4),
      const Color(0xFF10B981),
      const Color(0xFFF59E0B),
      const Color(0xFF8B5CF6),
      const Color(0xFFEC4899),
    ];

    return V2Card(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('app_native.ui.statistics.s050'),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: tokens.foreground,
            ),
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            _emptyBlock(tokens, context.tr('app_native.ui.statistics.s051'))
          else
            for (var i = 0; i < items.take(8).length; i++) ...[
              if (i > 0) const SizedBox(height: 11),
              Builder(
                builder: (_) {
                  final c = items[i];
                  final name =
                      '${c['category'] ?? c['command'] ?? c['name'] ?? 'Other'}';
                  final count = (c['count'] as num?) ?? 0;
                  final ratio = total > 0 ? (count / total) : 0.0;
                  return _ProgressMetricRow(
                    label: name,
                    valueText:
                        '${_formatCount(count)} (${(ratio * 100).toStringAsFixed(1)}%)',
                    ratio: ratio.clamp(0.0, 1.0),
                    barColor: colors[i % colors.length],
                  );
                },
              ),
            ],
        ],
      ),
    );
  }

  // ── 5C. Adapter Online Availability Card ──────────────────────────────────

  Widget _buildAdapterAvailabilityCard(
    AppTokens tokens,
    List<Map<String, dynamic>> items,
  ) {
    return V2Card(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('app_native.ui.statistics.s052'),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: tokens.foreground,
            ),
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            _emptyBlock(tokens, context.tr('app_native.ui.statistics.s053'))
          else
            for (var i = 0; i < items.take(8).length; i++) ...[
              if (i > 0) const SizedBox(height: 11),
              Builder(
                builder: (_) {
                  final a = items[i];
                  final name =
                      '${a['name'] ?? a['adapter_name'] ?? a['adapter_id'] ?? '—'}';
                  final pct =
                      ((a['uptime_percent'] ?? a['availability_rate'] ?? 0)
                              as num)
                          .toDouble();
                  final samples = (a['samples'] as num?)?.toInt();
                  final barColor = pct >= 99
                      ? const Color(0xFF10B981)
                      : (pct >= 90
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFFF43F5E));
                  final onlineNow = a['connected'] == true ||
                      a['online'] == true ||
                      a['status']?.toString() == 'connected';
                  return _ProgressMetricRow(
                    leading: Container(
                      width: 7.5,
                      height: 7.5,
                      decoration: BoxDecoration(
                        color: onlineNow
                            ? const Color(0xFF10B981)
                            : tokens.mutedForeground.withValues(alpha: 0.5),
                        shape: BoxShape.circle,
                      ),
                    ),
                    label: name,
                    valueText: '${pct.toStringAsFixed(1)}%',
                    subText: samples != null ? context.tr('app_native.ui.statistics.s054', {'p0': '$samples'}) : null,
                    ratio: (pct / 100.0).clamp(0.0, 1.0),
                    barColor: barColor,
                  );
                },
              ),
            ],
        ],
      ),
    );
  }

  // ── 6A. Check Outcomes Card ───────────────────────────────────────────────

  Widget _buildCheckResultsCard(
    AppTokens tokens,
    Map<String, dynamic> checkResults,
  ) {
    final tiers = [
      ('crit', context.tr('statistics.result_crit'), Color(0xFF10B981)),
      ('extreme', context.tr('statistics.result_extreme'), Color(0xFF14B8A6)),
      ('hard', context.tr('statistics.result_hard'), Color(0xFF3B82F6)),
      ('regular', context.tr('app_native.ui.statistics.s055'), Color(0xFF6366F1)),
      ('fail', context.tr('statistics.result_fail'), Color(0xFFF59E0B)),
      ('fumble', context.tr('statistics.result_fumble'), Color(0xFFF43F5E)),
    ];
    final total = tiers.fold<num>(
      0,
      (s, t) => s + ((checkResults[t.$1] as num?) ?? 0),
    );

    return V2Card(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                context.tr('statistics.check_results'),
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.foreground,
                ),
              ),
              const Spacer(),
              Text(
                context.tr('app_native.ui.statistics.s056', {'p0': _formatCount(total)}),
                style: TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  color: tokens.mutedForeground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (total == 0)
            _emptyBlock(tokens, context.tr('app_native.ui.statistics.s057'))
          else
            for (var i = 0; i < tiers.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              Builder(
                builder: (_) {
                  final (key, label, color) = tiers[i];
                  final count = (checkResults[key] as num?) ?? 0;
                  final ratio = total > 0 ? count / total : 0.0;
                  return _ProgressMetricRow(
                    leading: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    label: label,
                    valueText:
                        '${_formatCount(count)} (${(ratio * 100).toStringAsFixed(1)}%)',
                    ratio: ratio.clamp(0.0, 1.0),
                    barColor: color,
                  );
                },
              ),
            ],
        ],
      ),
    );
  }

  // ── 6B. Dice Faces Histogram Grid Card ────────────────────────────────────

  Widget _buildDiceFacesCard(
    AppTokens tokens,
    List<Map<String, dynamic>> diceFaces,
  ) {
    return V2Card(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('app_native.ui.statistics.s058'),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: tokens.foreground,
            ),
          ),
          const SizedBox(height: 14),
          if (diceFaces.isEmpty)
            _emptyBlock(tokens, context.tr('app_native.ui.statistics.s059'))
          else
            LayoutBuilder(
              builder: (ctx, box) {
                final cols = box.maxWidth >= 360 ? 2 : 1;
                final tileW = (box.maxWidth - (cols - 1) * 10) / cols;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final df in diceFaces.take(6))
                      SizedBox(
                        width: tileW,
                        child: _DiceFaceHistogramCard(
                          sides: (df['sides'] as num?)?.toInt() ?? 100,
                          total: (df['total'] as num?)?.toInt() ?? 0,
                          rawFaces: df['faces'] is List
                              ? (df['faces'] as List)
                                  .whereType<Map>()
                                  .toList()
                              : const [],
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  // ── 7A. Active Groups Ranking Table Card ──────────────────────────────────

  Widget _buildTopGroupsCard(
    AppTokens tokens,
    List<Map<String, dynamic>> groups,
  ) {
    return V2Card(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 15, 18, 12),
            child: Row(
              children: [
                Text(
                  context.tr('app_native.ui.statistics.s060'),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
                const Spacer(),
                Text(
                  'Top ${math.min(groups.length, 10)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: tokens.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: tokens.hairline),
          if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: _emptyBlock(tokens, context.tr('app_native.ui.statistics.s061')),
            )
          else ...[
            Container(
              color: tokens.surface,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  SizedBox(width: 24, child: _th('#', tokens)),
                  Expanded(flex: 4, child: _th(context.tr('playground.group'), tokens)),
                  SizedBox(width: 68, child: _th(context.tr('playground.platform'), tokens)),
                  SizedBox(
                    width: 44,
                    child: _th(context.tr('statistics.user'), tokens, align: TextAlign.right),
                  ),
                  SizedBox(
                    width: 58,
                    child: _th(context.tr('luamod.kind_cmd'), tokens, align: TextAlign.right),
                  ),
                  SizedBox(
                    width: 58,
                    child: _th(context.tr('app_native.ui.statistics.s062'), tokens, align: TextAlign.right),
                  ),
                ],
              ),
            ),
            for (var i = 0; i < groups.take(10).length; i++) ...[
              Divider(height: 1, color: tokens.hairline),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          fontFamily: 'monospace',
                          fontWeight:
                              i < 3 ? FontWeight.w700 : FontWeight.w400,
                          color: i < 3
                              ? tokens.primary
                              : tokens.mutedForeground,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${groups[i]['name'] ?? ''}'.isNotEmpty
                                ? '${groups[i]['name']}'
                                : '${groups[i]['group_id'] ?? '—'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: tokens.foreground,
                            ),
                          ),
                          if ('${groups[i]['group_id'] ?? ''}'.isNotEmpty)
                            Text(
                              '${groups[i]['group_id']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontFamily: 'monospace',
                                color: tokens.mutedForeground,
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 68,
                      child: Row(
                        children: [
                          PlatformSvgIcon(
                            platform: '${groups[i]['platform'] ?? 'onebot_v11'}',
                            size: 13,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              platformDisplayName(
                                '${groups[i]['platform'] ?? ''}',
                              ).split(' ').first,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.mutedForeground,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${groups[i]['active_users'] ?? '—'}',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12,
                          fontFamily: 'monospace',
                          color: tokens.mutedForeground,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 58,
                      child: Text(
                        _formatCount(
                          (groups[i]['command_count'] ??
                              groups[i]['commands'] ??
                              0) as num,
                        ),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                          color: tokens.foreground,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 58,
                      child: Text(
                        _shortRelativeTime(
                          groups[i]['last_command_at'] ??
                              groups[i]['last_used_at'] ??
                              groups[i]['last_active'],
                        ),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.mutedForeground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  // ── 7B. Active Players Ranking Table Card ─────────────────────────────────

  Widget _buildTopUsersCard(
    AppTokens tokens,
    List<Map<String, dynamic>> users,
  ) {
    return V2Card(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 15, 18, 12),
            child: Row(
              children: [
                Text(
                  context.tr('app_native.ui.statistics.s063'),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
                const Spacer(),
                Text(
                  'Top ${math.min(users.length, 10)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: tokens.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: tokens.hairline),
          if (users.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: _emptyBlock(tokens, context.tr('app_native.ui.statistics.s064')),
            )
          else ...[
            Container(
              color: tokens.surface,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  SizedBox(width: 24, child: _th('#', tokens)),
                  Expanded(flex: 4, child: _th(context.tr('statistics.user'), tokens)),
                  SizedBox(width: 68, child: _th(context.tr('playground.platform'), tokens)),
                  SizedBox(
                    width: 56,
                    child: _th(context.tr('luamod.kind_cmd'), tokens, align: TextAlign.right),
                  ),
                  SizedBox(
                    width: 58,
                    child: _th(context.tr('app_native.ui.statistics.s062'), tokens, align: TextAlign.right),
                  ),
                ],
              ),
            ),
            for (var i = 0; i < users.take(10).length; i++) ...[
              Divider(height: 1, color: tokens.hairline),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          fontFamily: 'monospace',
                          fontWeight:
                              i < 3 ? FontWeight.w700 : FontWeight.w400,
                          color: i < 3
                              ? tokens.primary
                              : tokens.mutedForeground,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${users[i]['nickname'] ?? ''}'.isNotEmpty
                                ? '${users[i]['nickname']}'
                                : '${users[i]['user_id'] ?? '—'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: tokens.foreground,
                            ),
                          ),
                          if ('${users[i]['user_id'] ?? ''}'.isNotEmpty)
                            Text(
                              '${users[i]['user_id']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontFamily: 'monospace',
                                color: tokens.mutedForeground,
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 68,
                      child: Row(
                        children: [
                          PlatformSvgIcon(
                            platform: '${users[i]['platform'] ?? 'onebot_v11'}',
                            size: 13,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              platformDisplayName(
                                '${users[i]['platform'] ?? ''}',
                              ).split(' ').first,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.mutedForeground,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 56,
                      child: Text(
                        _formatCount(
                          (users[i]['command_count'] ??
                              users[i]['commands'] ??
                              0) as num,
                        ),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                          color: tokens.foreground,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 58,
                      child: Text(
                        _shortRelativeTime(
                          users[i]['last_command_at'] ??
                              users[i]['last_used_at'] ??
                              users[i]['last_active'],
                        ),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.mutedForeground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _th(
    String text,
    AppTokens tokens, {
    TextAlign align = TextAlign.left,
  }) =>
      Text(
        text,
        textAlign: align,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          color: tokens.mutedForeground,
        ),
      );

  Widget _emptyBlock(AppTokens tokens, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 22),
        child: Center(
          child: Text(
            text,
            style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
          ),
        ),
      );
}

// ============================================================================
// Statistics Helper Widgets & CustomPainters
// ============================================================================

class _FilterField extends StatelessWidget {
  const _FilterField({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: tokens.mutedForeground,
          ),
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }
}

class _KpiCell extends StatelessWidget {
  const _KpiCell({
    required this.label,
    required this.value,
    required this.sub,
    required this.dotColor,
  });

  final String label;
  final String value;
  final String sub;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Container(
              width: 6.5,
              height: 6.5,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: tokens.mutedForeground,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            fontFamily: 'monospace',
            letterSpacing: -0.6,
            color: tokens.foreground,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          sub,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            color: tokens.mutedForeground,
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
        ),
      ],
    );
  }
}

class _ProgressMetricRow extends StatelessWidget {
  const _ProgressMetricRow({
    this.leading,
    required this.label,
    required this.valueText,
    this.subText,
    required this.ratio,
    required this.barColor,
  });

  final Widget? leading;
  final String label;
  final String valueText;
  final String? subText;
  final double ratio;
  final Color barColor;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: 7),
            ],
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.foreground,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              valueText,
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: tokens.foreground,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(tokens.r(4)),
          child: Container(
            height: 6,
            color: tokens.tonalFill,
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: ratio.clamp(0.0, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(tokens.r(4)),
                ),
              ),
            ),
          ),
        ),
        if (subText != null && subText!.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            subText!,
            style: TextStyle(fontSize: 11, color: tokens.mutedForeground),
          ),
        ],
      ],
    );
  }
}

class _DiceFaceHistogramCard extends StatelessWidget {
  const _DiceFaceHistogramCard({
    required this.sides,
    required this.total,
    required this.rawFaces,
  });

  final int sides;
  final int total;
  final List<Map> rawFaces;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    // Bin faces cleanly into at most 20 buckets (exact WebUI logic)
    final bins = <({String label, int count})>[];
    if (rawFaces.length <= 20) {
      for (final f in rawFaces) {
        bins.add((
          label: '${f['face'] ?? ''}',
          count: (f['count'] as num?)?.toInt() ?? 0,
        ));
      }
    } else {
      const targetBins = 20;
      final step = (sides / targetBins).ceil().clamp(1, sides);
      final bucketMap = <int, int>{};
      for (final f in rawFaces) {
        final face = (f['face'] as num?)?.toInt() ?? 1;
        final cnt = (f['count'] as num?)?.toInt() ?? 0;
        final b = ((face - 1) ~/ step).clamp(0, targetBins - 1);
        bucketMap[b] = (bucketMap[b] ?? 0) + cnt;
      }
      for (var b = 0; b < targetBins; b++) {
        final start = b * step + 1;
        final end = math.min(sides, (b + 1) * step);
        if (start > sides) break;
        bins.add((label: '$start–$end', count: bucketMap[b] ?? 0));
      }
    }
    final maxCount = bins.fold<int>(1, (m, b) => math.max(m, b.count));

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(tokens.r(10)),
        border: Border.all(color: tokens.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'D$sides',
                style: TextStyle(
                  fontSize: 13,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  color: tokens.foreground,
                ),
              ),
              const Spacer(),
              Text(
                context.tr('app_native.ui.statistics.s065', {'p0': '$total'}),
                style: TextStyle(
                  fontSize: 11.5,
                  fontFamily: 'monospace',
                  color: tokens.mutedForeground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 54,
            child: bins.isEmpty
                ? Center(
                    child: Text(
                      '—',
                      style: TextStyle(color: tokens.mutedForeground),
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < bins.length; i++) ...[
                        if (i > 0) const SizedBox(width: 2),
                        Expanded(
                          child: Tooltip(
                            message: context.tr('app_native.ui.statistics.s066', {'p0': bins[i].label, 'p1': '${bins[i].count}'}),
                            child: FractionallySizedBox(
                              heightFactor: (bins[i].count / maxCount)
                                  .clamp(0.06, 1.0),
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: tokens.primary.withValues(alpha: 0.78),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(2.5),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '1',
                style: TextStyle(
                  fontSize: 10,
                  fontFamily: 'monospace',
                  color: tokens.mutedForeground,
                ),
              ),
              Text(
                '$sides',
                style: TextStyle(
                  fontSize: 10,
                  fontFamily: 'monospace',
                  color: tokens.mutedForeground,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Crisp dual-series Line Chart matching WebUI Recharts Daily Usage Trend.
class _DailyTrendLinePainter extends CustomPainter {
  const _DailyTrendLinePainter({
    required this.items,
    required this.cmdColor,
    required this.rollColor,
    required this.gridColor,
    required this.labelColor,
    required this.cardBg,
    required this.hoveredIdx,
  });

  final List<Map<String, dynamic>> items;
  final Color cmdColor;
  final Color rollColor;
  final Color gridColor;
  final Color labelColor;
  final Color cardBg;
  final int? hoveredIdx;

  @override
  void paint(Canvas canvas, Size size) {
    if (items.isEmpty || size.width <= 60 || size.height <= 40) return;

    const leftPad = 42.0;
    const rightPad = 12.0;
    const topPad = 10.0;
    const bottomPad = 24.0;
    final plotW = size.width - leftPad - rightPad;
    final plotH = size.height - topPad - bottomPad;

    var maxVal = 4.0;
    for (final d in items) {
      final c = (d['commands'] as num?)?.toDouble() ?? 0;
      final r = (d['rolls'] as num?)?.toDouble() ?? 0;
      maxVal = math.max(maxVal, math.max(c, r));
    }
    // Nice rounded ceiling
    final mag = math.pow(10, (math.log(maxVal) / math.ln10).floor()).toDouble();
    final niceMax = ((maxVal / mag).ceil() * mag).toDouble();

    // Horizontal gridlines & Y ticks
    const gridSteps = 4;
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var s = 0; s <= gridSteps; s++) {
      final frac = s / gridSteps;
      final y = topPad + plotH * (1.0 - frac);
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(leftPad + plotW, y),
        gridPaint,
      );
      final val = (niceMax * frac).round();
      final tp = TextPainter(
        text: TextSpan(
          text: val >= 1000
              ? '${(val / 1000).toStringAsFixed(val % 1000 == 0 ? 0 : 1)}k'
              : '$val',
          style: TextStyle(
            fontSize: 10.5,
            fontFamily: 'monospace',
            color: labelColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 8, y - tp.height / 2));
    }

    Offset pointAt(int i, double val) {
      final x = items.length <= 1
          ? leftPad + plotW / 2
          : leftPad + (i / (items.length - 1)) * plotW;
      final y = topPad + plotH * (1.0 - (val / niceMax).clamp(0.0, 1.0));
      return Offset(x, y);
    }

    final cmdPts = [
      for (var i = 0; i < items.length; i++)
        pointAt(i, (items[i]['commands'] as num?)?.toDouble() ?? 0),
    ];
    final rollPts = [
      for (var i = 0; i < items.length; i++)
        pointAt(i, (items[i]['rolls'] as num?)?.toDouble() ?? 0),
    ];

    Path smoothPath(List<Offset> pts) {
      final p = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 0; i < pts.length - 1; i++) {
        final cur = pts[i];
        final next = pts[i + 1];
        final cx = (cur.dx + next.dx) / 2;
        p.cubicTo(cx, cur.dy, cx, next.dy, next.dx, next.dy);
      }
      return p;
    }

    // Soft area fill under primary commands line
    if (cmdPts.length >= 2) {
      final area = smoothPath(cmdPts)
        ..lineTo(cmdPts.last.dx, topPad + plotH)
        ..lineTo(cmdPts.first.dx, topPad + plotH)
        ..close();
      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            cmdColor.withValues(alpha: 0.16),
            cmdColor.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(leftPad, topPad, plotW, plotH));
      canvas.drawPath(area, fillPaint);
    }

    // Rolls line (cyan)
    if (rollPts.length >= 2) {
      canvas.drawPath(
        smoothPath(rollPts),
        Paint()
          ..color = rollColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round,
      );
    } else {
      canvas.drawCircle(rollPts.first, 4, Paint()..color = rollColor);
    }

    // Commands line (primary)
    if (cmdPts.length >= 2) {
      canvas.drawPath(
        smoothPath(cmdPts),
        Paint()
          ..color = cmdColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.3
          ..strokeCap = StrokeCap.round,
      );
    } else {
      canvas.drawCircle(cmdPts.first, 4.5, Paint()..color = cmdColor);
    }

    // X-axis date ticks (up to 6 evenly spaced)
    final tickCount = math.min(items.length, 6);
    for (var t = 0; t < tickCount; t++) {
      final idx = tickCount <= 1
          ? 0
          : ((t * (items.length - 1)) / (tickCount - 1)).round();
      final rawDate = '${items[idx]['date'] ?? items[idx]['day'] ?? ''}';
      final shortDate =
          rawDate.length >= 10 ? rawDate.substring(5, 10) : rawDate;
      final tp = TextPainter(
        text: TextSpan(
          text: shortDate,
          style: TextStyle(
            fontSize: 10.5,
            fontFamily: 'monospace',
            color: labelColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final cx = cmdPts[idx].dx;
      final dx = (cx - tp.width / 2)
          .clamp(leftPad, leftPad + plotW - tp.width);
      tp.paint(canvas, Offset(dx, topPad + plotH + 7));
    }

    // Hover crosshair + dots
    if (hoveredIdx != null && hoveredIdx! >= 0 && hoveredIdx! < items.length) {
      final cp = cmdPts[hoveredIdx!];
      final rp = rollPts[hoveredIdx!];
      canvas.drawLine(
        Offset(cp.dx, topPad),
        Offset(cp.dx, topPad + plotH),
        Paint()
          ..color = labelColor.withValues(alpha: 0.35)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(rp, 4.5, Paint()..color = cardBg);
      canvas.drawCircle(rp, 3.2, Paint()..color = rollColor);
      canvas.drawCircle(cp, 5.0, Paint()..color = cardBg);
      canvas.drawCircle(cp, 3.6, Paint()..color = cmdColor);
    }
  }

  @override
  bool shouldRepaint(covariant _DailyTrendLinePainter old) =>
      old.items != items ||
      old.cmdColor != cmdColor ||
      old.hoveredIdx != hoveredIdx;
}

/// Paired thin vertical bars for 24-hour distribution.
class _HourlyBarsPainter extends CustomPainter {
  const _HourlyBarsPainter({
    required this.items,
    required this.cmdColor,
    required this.rollColor,
    required this.gridColor,
    required this.hoveredIdx,
  });

  final List<Map<String, dynamic>> items;
  final Color cmdColor;
  final Color rollColor;
  final Color gridColor;
  final int? hoveredIdx;

  @override
  void paint(Canvas canvas, Size size) {
    if (items.isEmpty || size.width <= 0 || size.height <= 0) return;

    var maxVal = 1.0;
    for (final d in items) {
      maxVal = math.max(
        maxVal,
        math.max(
          (d['commands'] as num?)?.toDouble() ?? 0,
          (d['rolls'] as num?)?.toDouble() ?? 0,
        ),
      );
    }

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var s = 0; s <= 3; s++) {
      final y = size.height * (s / 3);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final slotW = size.width / items.length;
    final barW = math.max(2.0, math.min(6.0, slotW * 0.34));

    for (var i = 0; i < items.length; i++) {
      final isHot = hoveredIdx == i;
      if (isHot) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(i * slotW, 0, slotW, size.height),
            const Radius.circular(4),
          ),
          Paint()..color = cmdColor.withValues(alpha: 0.08),
        );
      }
      final cmds = (items[i]['commands'] as num?)?.toDouble() ?? 0;
      final rolls = (items[i]['rolls'] as num?)?.toDouble() ?? 0;
      final hCmd = (cmds / maxVal) * (size.height - 6);
      final hRoll = (rolls / maxVal) * (size.height - 6);
      final cx = i * slotW + slotW / 2;

      if (hCmd > 0.5) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(cx - barW - 0.5, size.height - hCmd, barW, hCmd),
            topLeft: const Radius.circular(2.5),
            topRight: const Radius.circular(2.5),
          ),
          Paint()..color = cmdColor.withValues(alpha: isHot ? 1.0 : 0.85),
        );
      }
      if (hRoll > 0.5) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(cx + 0.5, size.height - hRoll, barW, hRoll),
            topLeft: const Radius.circular(2.5),
            topRight: const Radius.circular(2.5),
          ),
          Paint()..color = rollColor.withValues(alpha: isHot ? 1.0 : 0.78),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HourlyBarsPainter old) =>
      old.items != items ||
      old.cmdColor != cmdColor ||
      old.hoveredIdx != hoveredIdx;
}
