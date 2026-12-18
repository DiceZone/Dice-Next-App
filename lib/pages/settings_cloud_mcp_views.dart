import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../utils/load_tracker.dart';
import '../widgets/brand_icons.dart';
import '../widgets/load_failure_banner.dart';
import '../widgets/bot_api_key.dart';
import '../widgets/v2_ui.dart';

/// Cloud Services (`cloud.title`):
/// - BDC Cloud Keys per adapter (`PUT /api/adapters/{id}` `{heartApiKey}`)
/// - CloudBan shared banlist sync (`/api/system/cloudban`, `/sync`)
/// - Heartbeat reporting (`/api/system/heartbeat`, `/test`)
/// - Logsite endpoint & protocol (`/api/system/logsite`)
class CloudSettingsView extends StatefulWidget {
  const CloudSettingsView({super.key});

  @override
  State<CloudSettingsView> createState() => _CloudSettingsViewState();
}

class _CloudSettingsViewState extends State<CloudSettingsView> {
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  bool _loading = true;
  bool _hasLoaded = false;
  final LoadTracker _loads = LoadTracker();

  // Adapters (for BDC Cloud Keys)
  List<BotAdapter> _adapters = const [];

  // CloudBan (/api/system/cloudban)
  bool _cbEnabled = false;
  String _cbUrl = '';
  bool _cbTokenSet = false;
  String _cbTokenTail = '';
  bool _cbShare = false;
  int _cbMinDanger = 2;
  int _cbSyncInterval = 21600;
  String _cbLastSyncAt = '';
  int _cbLastAdded = 0;
  int _cbLastRemoved = 0;
  String _cbLastError = '';
  bool _cbSyncing = false;

  // Heartbeat (/api/system/heartbeat)
  bool _hbEnabled = false;
  bool _hbPublicShow = true;
  String _hbUrl = 'https://heart.dice.zone';
  int _hbInterval = 300;
  String _hbMasterQq = '';
  String _hbMasterNick = '';
  String _hbLastStatus = '';
  String _hbLastReportAt = '';
  String _hbLastError = '';
  String? _hbTestStatus;
  bool _hbTesting = false;

  // Logsite (/api/system/logsite)
  static const _defaultLogsiteUrl = 'https://log-api.dice.zone/api/dice/log';
  String _logsiteUrl = '';
  String _logsiteFormat = 'dicenext';
  String _logsiteOfficialUrl = _defaultLogsiteUrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _rev.dispose();
    super.dispose();
  }

  void _bump([VoidCallback? fn]) {
    if (!mounted) return;
    setState(fn ?? () {});
    _rev.value++;
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    if (!_hasLoaded) setState(() => _loading = true);
    _loads.reset();
    try {
      final res = await Future.wait<dynamic>([
        _loads.track('/api/system/heartbeat', app.api.getJson('/api/system/heartbeat'), const {}),
        _loads.track('/api/system/logsite', app.api.getJson('/api/system/logsite'), const {}),
        _loads.track('/api/system/cloudban', app.api.getJson('/api/system/cloudban'), const {}),
        app.api.fetchAdapters().catchError((_) => const <BotAdapter>[]),
      ]);
      if (!mounted) return;
      final hb = res[0] is Map ? res[0] as Map : const {};
      final ls = res[1] is Map ? res[1] as Map : const {};
      final cb = res[2] is Map ? res[2] as Map : const {};
      _bump(() {
        _hbEnabled = hb['enabled'] == true;
        _hbPublicShow = hb['public_show'] != false;
        _hbUrl = (hb['url']?.toString().isNotEmpty == true)
            ? hb['url'].toString()
            : 'https://heart.dice.zone';
        _hbInterval = (hb['interval'] as num?)?.toInt() ?? 300;
        _hbMasterQq = '${hb['master_qq'] ?? ''}';
        _hbMasterNick = '${hb['master_nickname'] ?? ''}';
        _hbLastStatus = '${hb['last_status'] ?? ''}';
        _hbLastReportAt = '${hb['last_report_at'] ?? ''}';
        _hbLastError = '${hb['last_error'] ?? ''}';

        final official = '${ls['official'] ?? ls['official_url'] ?? ls['default_url'] ?? ''}'.trim();
        _logsiteOfficialUrl = official.isEmpty ? _defaultLogsiteUrl : official;
        final configured = '${ls['url'] ?? ''}'.trim();
        _logsiteUrl = configured.isEmpty && !_loads.failed('/api/system/logsite')
            ? _logsiteOfficialUrl
            : configured;
        _logsiteFormat = '${ls['format'] ?? 'dicenext'}';

        _cbEnabled = cb['enabled'] == true;
        _cbUrl = '${cb['url'] ?? ''}';
        _cbTokenSet = cb['token_set'] == true;
        _cbTokenTail = '${cb['token_tail'] ?? ''}';
        _cbShare = cb['share'] == true;
        _cbMinDanger = (cb['min_danger'] as num?)?.toInt() ?? 2;
        _cbSyncInterval = (cb['sync_interval'] as num?)?.toInt() ?? 21600;
        _cbLastSyncAt = '${cb['last_sync_at'] ?? ''}';
        _cbLastAdded = (cb['last_sync_added'] as num?)?.toInt() ?? 0;
        _cbLastRemoved = (cb['last_sync_removed'] as num?)?.toInt() ?? 0;
        _cbLastError = '${cb['last_error'] ?? ''}';

        _adapters = res[3] as List<BotAdapter>;
        _loading = false;
        _hasLoaded = true;
      });
    } catch (_) {
      _loads.failAll();
      if (mounted) {
        _bump(() {
          _loading = false;
          _hasLoaded = true;
        });
      }
    }
  }

  Future<void> _saveCloudBan({String token = ''}) async {
    if (refuseUnreadSave(context, _loads, '/api/system/cloudban')) {
      _load();
      return;
    }
    final app = context.read<AppState>();
    try {
      await app.api.putJson('/api/system/cloudban', body: {
        'enabled': _cbEnabled,
        'url': _cbUrl.trim(),
        'token': token,
        'share': _cbShare,
        'min_danger': _cbMinDanger.clamp(1, 3),
        'sync_interval': _cbSyncInterval < 600 ? 600 : _cbSyncInterval,
      });
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_cloud_mcp.s001', {'p0': '$e'}));
    }
  }

  Future<void> _syncCloudBan() async {
    final app = context.read<AppState>();
    _bump(() => _cbSyncing = true);
    try {
      final d = await app.api.postJson('/api/system/cloudban/sync');
      final added = (d is Map ? d['added'] : null) ?? 0;
      final removed = (d is Map ? d['removed'] : null) ?? 0;
      _toast(appTr('app_native.ui.settings_cloud_mcp.s002', {'p0': '$added', 'p1': '$removed'}));
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_cloud_mcp.s003', {'p0': '$e'}));
    } finally {
      if (mounted) _bump(() => _cbSyncing = false);
    }
  }

  Future<void> _saveHeartbeat() async {
    if (refuseUnreadSave(context, _loads, '/api/system/heartbeat')) {
      _load();
      return;
    }
    final app = context.read<AppState>();
    final clamped = _hbInterval.clamp(180, 480);
    _bump(() {
      _hbInterval = clamped;
    });
    try {
      await app.api.putJson('/api/system/heartbeat', body: {
        'enabled': _hbEnabled,
        'url': _hbUrl.trim(),
        'public_show': _hbPublicShow,
        'interval': clamped,
        'master_qq': _hbMasterQq.trim(),
        'master_nickname': _hbMasterNick.trim(),
      });
    } catch (e) {
      _toast(appTr('app_native.ui.settings_cloud_mcp.s004', {'p0': '$e'}));
    }
  }

  Future<void> _testHeartbeat() async {
    final app = context.read<AppState>();
    _bump(() => _hbTesting = true);
    try {
      final r = await app.api.postJson('/api/system/heartbeat/test');
      String summary = appTr('app_native.ui.settings_cloud_mcp.s005');
      if (r is Map) {
        final rawBody = r['body'];
        Map? parsed;
        if (rawBody is String && rawBody.trim().startsWith('{')) {
          try {
            final dec = jsonDecode(rawBody);
            if (dec is Map) parsed = dec;
          } catch (_) {}
        } else if (rawBody is Map) {
          parsed = rawBody;
        }
        final results = (parsed?['results'] ?? r['results']);
        if (results is List && results.isNotEmpty) {
          summary = results
              .whereType<Map>()
              .map((it) =>
                  '${it['adapter_name'] ?? 'Bot'}: HTTP ${it['http'] ?? 200}')
              .join(' · ');
        } else if (r['status'] != null) {
          summary = appTr('app_native.ui.settings_cloud_mcp.s006', {'p0': '${r['status']}'});
        }
      }
      _bump(() => _hbTestStatus = summary);
      _toast(summary);
    } catch (e) {
      _bump(() => _hbTestStatus = context.tr('app_native.ui.settings_cloud_mcp.s007', {'p0': '$e'}));
      _toast(appTr('app_native.ui.settings_cloud_mcp.s008', {'p0': '$e'}));
    } finally {
      if (mounted) _bump(() => _hbTesting = false);
    }
  }

  String _logsiteFormatLabel(BuildContext context, String format) =>
      switch (format) {
        'seal' => context.tr('settings.logsite_format_seal'),
        'dicenext' => context.tr('settings.logsite_format_dicenext'),
        'seal_v105' => context.tr('settings.logsite_format_seal_v105'),
        'legacy' => context.tr('settings.logsite_format_legacy'),
        _ => format,
      };

  Future<bool> _saveLogsite(String url, String format) async {
    if (refuseUnreadSave(context, _loads, '/api/system/logsite')) {
      _load();
      return false;
    }
    final app = context.read<AppState>();
    final value = url.trim();
    try {
      await app.api.putJson('/api/system/logsite', body: {
        'url': value,
        'format': format,
      });
      _bump(() {
        _logsiteUrl = value.isEmpty ? _logsiteOfficialUrl : value;
        _logsiteFormat = format;
      });
      return true;
    } catch (e) {
      _toast(appTr('app_native.ui.settings_cloud_mcp.s009', {'p0': '$e'}));
      return false;
    }
  }

  void _openCloudBanPage(BuildContext ctx, AppLocalizations l10n) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: context.tr('app_native.ui.settings_cloud_mcp.s010'),
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final iconInk = tokens.foreground.withValues(alpha: 0.82);
          final syncDesc = _cbLastError.isNotEmpty
              ? context.tr('app_native.ui.settings_cloud_mcp.s011', {'p0': _cbLastError})
              : (_cbLastSyncAt.isNotEmpty
                  ? context.tr('app_native.ui.settings_cloud_mcp.s012', {'p0': _cbLastSyncAt.replaceAll('T', ' ').substring(0, _cbLastSyncAt.length.clamp(0, 19)), 'p1': '$_cbLastAdded', 'p2': '$_cbLastRemoved'})
                  : context.tr('app_native.ui.settings_cloud_mcp.s013'));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: context.tr('app_native.ui.settings_cloud_mcp.s014'),
                footer: syncDesc,
                children: [
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.cloud, size: 19, color: iconInk),
                    title: context.tr('app_native.ui.settings_cloud_mcp.s015'),
                    trailing: V2Switch(
                      value: _cbEnabled,
                      onChanged: (v) async {
                        _bump(() => _cbEnabled = v);
                        await _saveCloudBan();
                      },
                    ),
                  ),
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.share2, size: 19, color: iconInk),
                    title: context.tr('app_native.ui.settings_cloud_mcp.s016'),
                    trailing: V2Switch(
                      value: _cbShare,
                      onChanged: (v) async {
                        _bump(() => _cbShare = v);
                        await _saveCloudBan();
                      },
                    ),
                  ),
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.link2, size: 19, color: iconInk),
                    title: context.tr('app_native.ui.settings_cloud_mcp.s017'),
                    value: _cbUrl.isEmpty ? context.tr('app_native.ui.settings_cloud_mcp.s018') : _cbUrl,
                    valueMono: _cbUrl.isNotEmpty,
                    showChevron: true,
                    onTap: () => nav.openFormEditor(
                      c,
                      title: context.tr('app_native.ui.settings_cloud_mcp.s017'),
                      description: _cbTokenSet
                          ? context.tr('app_native.ui.settings_cloud_mcp.s019', {'p0': _cbTokenTail})
                          : context.tr('app_native.ui.settings_cloud_mcp.s020'),
                      saveLabel: l10n.t('common.save'),
                      cancelLabel: l10n.t('common.cancel'),
                      fields: [
                        StudioFormFieldSpec(
                          key: 'url',
                          label: context.tr('app_native.ui.settings_cloud_mcp.s021'),
                          initialValue: _cbUrl,
                          hintText: 'https://...',
                          monospace: true,
                          autofocus: true,
                        ),
                        StudioFormFieldSpec(
                          key: 'token',
                          label: 'API Token',
                          hintText: _cbTokenSet ? context.tr('app_native.ui.settings_cloud_mcp.s022') : context.tr('app_native.ui.settings_cloud_mcp.s023'),
                          isSecret: true,
                        ),
                      ],
                      onSave: (v) async {
                        _bump(() => _cbUrl = (v['url'] ?? '').trim());
                        await _saveCloudBan(token: v['token'] ?? '');
                      },
                    ),
                  ),
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.gauge, size: 19, color: iconInk),
                    title: context.tr('app_native.ui.settings_cloud_mcp.s024'),
                    value: context.tr('app_native.ui.settings_cloud_mcp.s025', {'p0': '$_cbMinDanger'}),
                    showChevron: true,
                    onTap: () => nav.pushPage(
                      title: context.tr('app_native.ui.settings_cloud_mcp.s024'),
                      builder: (_) => StudioSettingsChoicePage<int>(
                        selectedValue: _cbMinDanger,
                        options: [
                          StudioChoiceOption(value: 1, label: context.tr('app_native.ui.settings_cloud_mcp.s026')),
                          StudioChoiceOption(value: 2, label: context.tr('app_native.ui.settings_cloud_mcp.s027')),
                          StudioChoiceOption(value: 3, label: context.tr('app_native.ui.settings_cloud_mcp.s028')),
                          StudioChoiceOption(value: 4, label: context.tr('app_native.ui.settings_cloud_mcp.s029')),
                          StudioChoiceOption(value: 5, label: context.tr('app_native.ui.settings_cloud_mcp.s030')),
                        ],
                        onSelected: (v) async {
                          _bump(() => _cbMinDanger = v);
                          await _saveCloudBan();
                        },
                      ),
                    ),
                  ),
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.timer, size: 19, color: iconInk),
                    title: context.tr('app_native.ui.settings_cloud_mcp.s031'),
                    value: context.tr('app_native.ui.settings_cloud_mcp.s032', {'p0': (_cbSyncInterval / 3600).toStringAsFixed(1)}),
                    showChevron: true,
                    onTap: () => nav.openFormEditor(
                      c,
                      title: context.tr('app_native.ui.settings_cloud_mcp.s033'),
                      saveLabel: l10n.t('common.save'),
                      cancelLabel: l10n.t('common.cancel'),
                      fields: [
                        StudioFormFieldSpec(
                          key: 'sec',
                          label: context.tr('app_native.ui.settings_cloud_mcp.s034'),
                          initialValue: '$_cbSyncInterval',
                          keyboardType: TextInputType.number,
                          monospace: true,
                          autofocus: true,
                        ),
                      ],
                      onSave: (v) async {
                        final s =
                            (int.tryParse(v['sec'] ?? '') ?? 21600).clamp(300, 604800);
                        _bump(() => _cbSyncInterval = s);
                        await _saveCloudBan();
                      },
                    ),
                  ),
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.refreshCw,
                      size: 19,
                      color: tokens.primary,
                    ),
                    title: _cbSyncing ? context.tr('app_native.ui.settings_cloud_mcp.s035') : context.tr('app_native.ui.settings_cloud_mcp.s036'),
                    titleColor: tokens.primary,
                    onTap: _cbSyncing ? null : _syncCloudBan,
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
    final nav = StudioSettingsNavScope.maybeOf(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    if (_loading) {
      return const StudioDelayedSpinner();
    }

    final isUnofficialLogsite =
        _logsiteUrl.isNotEmpty && _logsiteUrl != _logsiteOfficialUrl;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loads.hasFailures) LoadFailureBanner(onRetry: _load),
        // 1. BDC Cloud Keys per adapter (now fully editable!)
        StudioGroupedSection(
          title: l10n.t('cloud.keys_title'),
          footer: l10n.t('cloud.keys_desc'),
          children: [
            if (_adapters.isEmpty)
              StudioGroupedRow(
                leading: const DiceZoneAccountSvg(size: 18),
                title: l10n.t('cloud.no_adapters'),
              )
            else
              for (final a in _adapters)
                StudioGroupedRow(
                  leading: PlatformSvgIcon(platform: a.type, size: 17),
                  title: a.name,
                  subtitle: platformDisplayName(a.type),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      V2Badge(
                        label: a.heartApiKeyConfigured
                            ? l10n.t('cloud.key_configured')
                            : l10n.t('cloud.key_missing'),
                        variant: a.heartApiKeyConfigured
                            ? V2BadgeVariant.success
                            : V2BadgeVariant.neutral,
                        dot: true,
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 15,
                        color: tokens.mutedForeground.withValues(alpha: 0.55),
                      ),
                    ],
                  ),
                  onTap: nav == null
                      ? null
                      : () => nav.openFormEditor(
                            context,
                            title: '${l10n.t('adapters.heart_api_key')} · ${a.name}',
                            description: a.heartApiKeyConfigured
                                ? context.tr('app_native.ui.settings_cloud_mcp.s039')
                                : l10n.t('adapters.heart_api_key_unset'),
                            saveLabel: l10n.t('common.save'),
                            cancelLabel: l10n.t('common.cancel'),
                            fields: [
                              StudioFormFieldSpec(
                                key: 'key',
                                label: l10n.t('adapters.heart_api_key'),
                                labelSuffix: const BotApiKeyHelp(),
                                belowField: const BotApiKeyLink(),
                                hintText: context.tr('app_native.ui.settings_cloud_mcp.s041'),
                                isSecret: true,
                                autofocus: true,
                              ),
                            ],
                            destructiveActionLabel:
                                a.heartApiKeyConfigured && a.type != 'openopq'
                                    ? context.tr('app_native.ui.settings_cloud_mcp.s042')
                                    : null,
                            onDestructiveAction:
                                a.heartApiKeyConfigured && a.type != 'openopq'
                                    ? () async {
                                        await context
                                            .read<AppState>()
                                            .api
                                            .updateAdapter(
                                              a.id,
                                              {'heartApiKey': ''},
                                            );
                                        await _load();
                                      }
                                    : null,
                            onSave: (v) async {
                              final key = (v['key'] ?? '').trim();
                              if (key.isEmpty) return;
                              await context
                                  .read<AppState>()
                                  .api
                                  .updateAdapter(a.id, {'heartApiKey': key});
                              await _load();
                            },
                          ),
                ),
          ],
        ),
        const SizedBox(height: 16),

        // 2. CloudBan shared banlist
        StudioGroupedSection(
          title: context.tr('app_native.ui.settings_cloud_mcp.s043'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.shieldAlert, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_cloud_mcp.s044'),
              value: _cbEnabled ? context.tr('app_native.ui.settings_cloud_mcp.s045', {'p0': '$_cbMinDanger'}) : context.tr('app_native.ui.settings_cloud_mcp.s046'),
              showChevron: true,
              onTap: () => _openCloudBanPage(context, l10n),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // 3. Heartbeat reporting
        StudioGroupedSection(
          title: context.tr('app_native.ui.settings_cloud_mcp.s047'),
          footer: _hbLastError.isNotEmpty
              ? context.tr('app_native.ui.settings_cloud_mcp.s011', {'p0': _hbLastError})
              : (_hbLastReportAt.isNotEmpty
                  ? context.tr('app_native.ui.settings_cloud_mcp.s048', {'p0': _hbLastStatus.isEmpty ? context.tr('app_native.ui.settings_cloud_mcp.f01') : _hbLastStatus, 'p1': _hbLastReportAt})
                  : context.tr('app_native.ui.settings_cloud_mcp.s049')),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.heartPulse, size: 19, color: iconInk),
              title: context.tr('settings.heartbeat_enable'),
              trailing: V2Switch(
                value: _hbEnabled,
                onChanged: (v) async {
                  _bump(() => _hbEnabled = v);
                  await _saveHeartbeat();
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.eye, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_cloud_mcp.s050'),
              trailing: V2Switch(
                value: _hbPublicShow,
                onChanged: (v) async {
                  _bump(() => _hbPublicShow = v);
                  await _saveHeartbeat();
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.link2, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_cloud_mcp.s051'),
              value: '$_hbUrl · ${_hbInterval}s',
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.openFormEditor(
                        context,
                        title: context.tr('app_native.ui.settings_cloud_mcp.s052'),
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'url',
                            label: 'Heartbeat URL',
                            initialValue: _hbUrl,
                            hintText: 'https://heart.dice.zone',
                            monospace: true,
                            autofocus: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'interval',
                            label: context.tr('app_native.ui.settings_cloud_mcp.s053'),
                            initialValue: '$_hbInterval',
                            keyboardType: TextInputType.number,
                            monospace: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'master_qq',
                            label: context.tr('app_native.ui.settings_cloud_mcp.s054'),
                            initialValue: _hbMasterQq,
                            monospace: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'master_nick',
                            label: context.tr('app_native.ui.settings_cloud_mcp.s055'),
                            initialValue: _hbMasterNick,
                          ),
                        ],
                        onSave: (v) async {
                          _bump(() {
                            _hbUrl = (v['url'] ?? '').trim();
                            _hbInterval =
                                int.tryParse(v['interval'] ?? '300') ?? 300;
                            _hbMasterQq = (v['master_qq'] ?? '').trim();
                            _hbMasterNick = (v['master_nick'] ?? '').trim();
                          });
                          await _saveHeartbeat();
                        },
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.activity, size: 19, color: iconInk),
              title: _hbTesting ? context.tr('app_native.ui.settings_cloud_mcp.s056') : context.tr('app_native.ui.settings_cloud_mcp.s057'),
              subtitle: _hbTestStatus,
              showChevron: true,
              onTap: _hbTesting ? null : _testHeartbeat,
            ),
          ],
        ),
        const SizedBox(height: 16),

        // 4. Logsite
        StudioGroupedSection(
          title: context.tr('app_native.ui.settings_cloud_mcp.s058'),
          footer: isUnofficialLogsite
              ? context.tr('app_native.ui.settings_cloud_mcp.s059')
              : context.tr('app_native.ui.settings_cloud_mcp.s060'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_cloud_mcp.s061'),
              value: _logsiteUrl.isEmpty ? context.tr('app_native.ui.settings_cloud_mcp.s062') : _logsiteUrl,
              valueMono: _logsiteUrl.isNotEmpty,
              valueColor: isUnofficialLogsite ? tokens.warning : null,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.openFormEditor(
                        context,
                        title: context.tr('app_native.ui.settings_cloud_mcp.s061'),
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'url',
                            label: context.tr('app_native.ui.settings_cloud_mcp.s063'),
                            initialValue: _logsiteUrl,
                            hintText: context.tr('app_native.ui.settings_cloud_mcp.s064'),
                            monospace: true,
                            autofocus: true,
                            restore: (
                              label: context.tr('app_native.ui.settings_cloud_mcp.s065'),
                              apply: () async {
                                final official = _logsiteOfficialUrl;
                                return await _saveLogsite(official, 'dicenext')
                                    ? official
                                    : null;
                              },
                            ),
                          ),
                        ],
                        onSave: (v) =>
                            _saveLogsite(v['url'] ?? '', _logsiteFormat),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.fileCode, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_cloud_mcp.s066'),
              value: _logsiteFormatLabel(context, _logsiteFormat),
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: context.tr('app_native.ui.settings_cloud_mcp.s067'),
                        builder: (_) => StudioSettingsChoicePage<String>(
                          selectedValue: _logsiteFormat,
                          options: [
                            StudioChoiceOption(
                              value: 'seal',
                              label: context.tr('settings.logsite_format_seal'),
                            ),
                            StudioChoiceOption(
                              value: 'dicenext',
                              label: context.tr('settings.logsite_format_dicenext'),
                            ),
                            StudioChoiceOption(
                              value: 'seal_v105',
                              label: context.tr('settings.logsite_format_seal_v105'),
                            ),
                            StudioChoiceOption(
                              value: 'legacy',
                              label: context.tr('settings.logsite_format_legacy'),
                            ),
                          ],
                          onSelected: (f) => _saveLogsite(_logsiteUrl, f),
                        ),
                      ),
            ),
          ],
        ),
      ],
    );
  }
}

/// MCP Server settings (`/api/system/mcp*`) with strict required MCP headers,
/// Grants CRUD + Token rotation + Character Card picker, Self-Check, and Audit Log!
class McpSettingsView extends StatefulWidget {
  const McpSettingsView({super.key});

  @override
  State<McpSettingsView> createState() => _McpSettingsViewState();
}

class _McpSettingsViewState extends State<McpSettingsView> {
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  bool _loading = true;
  bool _hasLoaded = false;
  final LoadTracker _loads = LoadTracker();
  bool _saving = false;

  bool _enabled = false;
  bool _allowRemote = false;
  List<String> _allowedHosts = const [];
  List<String> _allowedOrigins = const [];
  String _localEndpoint = '';
  List<String> _protocolVersions = const [];
  int _auditRetention = 0;
  List<Map<String, dynamic>> _grants = const [];

  Map<String, dynamic>? _selfCheckData;
  bool _checking = false;

  List<Map<String, dynamic>> _auditItems = const [];
  int _auditTotal = 0;
  int _auditPage = 1;
  String _auditOutcome = '';
  bool _loadingAudit = false;

  static List<(String, String)> get _mcpTools =>
      [
    ('roll_dice', appTr('app_native.ui.settings_cloud_mcp.s071')),
    ('search_help', appTr('app_native.ui.settings_cloud_mcp.s072')),
    ('get_status', appTr('app_native.ui.settings_cloud_mcp.s073')),
    ('get_character_card', appTr('app_native.ui.settings_cloud_mcp.s074')),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _rev.dispose();
    super.dispose();
  }

  void _bump([VoidCallback? fn]) {
    if (!mounted) return;
    setState(fn ?? () {});
    _rev.value++;
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    if (!_hasLoaded) setState(() => _loading = true);
    _loads.reset();
    try {
      final raw = await app.api.getJson('/api/system/mcp');
      if (!mounted) return;
      final d = raw is Map<String, dynamic> ? raw : const <String, dynamic>{};
      final rawGrants = d['grants'];
      _bump(() {
        _enabled = d['enabled'] == true;
        _allowRemote = d['allow_remote'] == true;
        _allowedHosts = (d['allowed_hosts'] is List)
            ? (d['allowed_hosts'] as List).map((e) => e.toString()).toList()
            : const [];
        _allowedOrigins = (d['allowed_origins'] is List)
            ? (d['allowed_origins'] as List).map((e) => e.toString()).toList()
            : const [];
        _localEndpoint = '${d['local_endpoint'] ?? '${app.api.baseUrl}/mcp'}';
        _protocolVersions = (d['protocol_versions'] is List)
            ? (d['protocol_versions'] as List).map((e) => e.toString()).toList()
            : const [];
        _auditRetention = (d['audit_retention'] as num?)?.toInt() ?? 0;
        _grants = rawGrants is List
            ? rawGrants.whereType<Map<String, dynamic>>().toList()
            : const [];
        _loading = false;
        _hasLoaded = true;
      });
    } catch (e) {
      _loads.failAll();
      if (mounted) {
        _bump(() {
          _loading = false;
          _hasLoaded = true;
        });
        _toast(context.tr('app_native.ui.settings_cloud_mcp.s075', {'p0': '$e'}));
      }
    }
  }

  Future<void> _saveConfig({
    bool? enabled,
    bool? allowRemote,
    List<String>? allowedHosts,
    List<String>? allowedOrigins,
  }) async {
    if (refuseUnreadSave(context, _loads, '/api/system/mcp')) {
      _load();
      return;
    }
    final app = context.read<AppState>();
    final nextEn = enabled ?? _enabled;
    final nextRem = allowRemote ?? _allowRemote;
    final nextHosts = allowedHosts ?? _allowedHosts;
    final nextOrigins = allowedOrigins ?? _allowedOrigins;
    _bump(() {
      _enabled = nextEn;
      _allowRemote = nextRem;
      _allowedHosts = nextHosts;
      _allowedOrigins = nextOrigins;
      _saving = true;
    });
    try {
      await app.api.putJson(
        '/api/system/mcp',
        headers: app.api.mcpHeaders(includeOperationId: true),
        body: {
          'enabled': nextEn,
          'allow_remote': nextRem,
          'allowed_hosts': nextHosts,
          'allowed_origins': nextOrigins,
        },
      );
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_cloud_mcp.s076', {'p0': '$e'}));
      await _load();
    } finally {
      if (mounted) _bump(() => _saving = false);
    }
  }

  Future<void> _runSelfCheck() async {
    final app = context.read<AppState>();
    _bump(() => _checking = true);
    try {
      final res = await app.api.postJson(
        '/api/system/mcp/self-check',
        headers: app.api.mcpHeaders(),
        body: const {},
      );
      if (mounted && res is Map<String, dynamic>) {
        _bump(() => _selfCheckData = res);
      }
    } catch (e) {
      _toast(appTr('app_native.ui.settings_cloud_mcp.s077', {'p0': '$e'}));
    } finally {
      if (mounted) _bump(() => _checking = false);
    }
  }

  Future<void> _loadAudit({int? page, String? outcome}) async {
    final app = context.read<AppState>();
    final nextPage = page ?? _auditPage;
    final nextOutcome = outcome ?? _auditOutcome;
    _bump(() {
      _auditPage = nextPage;
      _auditOutcome = nextOutcome;
      _loadingAudit = true;
    });
    try {
      final q = <String>['page=$nextPage', 'pageSize=20'];
      if (nextOutcome.isNotEmpty) {
        q.add('outcome=${Uri.encodeQueryComponent(nextOutcome)}');
      }
      final raw = await app.api.getJson('/api/system/mcp/audit?${q.join('&')}');
      if (!mounted) return;
      final d = raw is Map<String, dynamic> ? raw : const <String, dynamic>{};
      final items = d['items'] is List
          ? (d['items'] as List).whereType<Map<String, dynamic>>().toList()
          : const <Map<String, dynamic>>[];
      _bump(() {
        _auditItems = items;
        _auditTotal = (d['total'] as num?)?.toInt() ?? items.length;
        _loadingAudit = false;
      });
    } catch (_) {
      if (mounted) _bump(() => _loadingAudit = false);
    }
  }

  Future<void> _showOneTimeTokenDialog(String grantName, String token) async {
    final tokens = AppTokens.of(context);
    final snippet = const JsonEncoder.withIndent('  ').convert({
      'transport': 'streamable-http',
      'url': _localEndpoint,
      'headers': {'Authorization': 'Bearer $token'},
    });
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: tokens.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radius2Xl),
          side: BorderSide(color: tokens.hairline),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.tr('app_native.ui.settings_cloud_mcp.s078', {'p0': grantName}),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr('app_native.ui.settings_cloud_mcp.s079'),
                  style: TextStyle(fontSize: 13, color: tokens.warning),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(tokens.r(10)),
                  ),
                  child: SelectableText(
                    token,
                    style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace'),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    V2Button(
                      variant: V2ButtonVariant.outline,
                      size: V2ButtonSize.md,
                      icon: LucideIcons.code,
                      label: context.tr('app_native.ui.settings_cloud_mcp.s080'),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: snippet));
                        _toast(context.tr('app_native.ui.settings_cloud_mcp.s081'));
                      },
                    ),
                    const SizedBox(width: 8),
                    V2Button(
                      size: V2ButtonSize.md,
                      icon: LucideIcons.copy,
                      label: context.tr('app_native.ui.settings_cloud_mcp.s082'),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: token));
                        Navigator.of(ctx).pop();
                        _toast(context.tr('app_native.ui.settings_cloud_mcp.s083'));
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

  Future<void> _openGrantEditor(
    BuildContext ctx, {
    Map<String, dynamic>? existing,
  }) async {
    final app = context.read<AppState>();
    List<Map<String, dynamic>> cardOptions = const [];
    try {
      final raw = await app.api.getJson('/api/system/mcp/card-options');
      if (raw is Map && raw['items'] is List) {
        cardOptions =
            (raw['items'] as List).whereType<Map<String, dynamic>>().toList();
      } else if (raw is List) {
        cardOptions = raw.whereType<Map<String, dynamic>>().toList();
      }
    } catch (_) {}
    if (!ctx.mounted) return;
    final res = await showDialog<Map<String, dynamic>>(
      context: ctx,
      builder: (_) => _McpGrantDialog(
        existing: existing,
        availableTools: _mcpTools,
        cardOptions: cardOptions,
      ),
    );
    if (res == null || !mounted) return;
    try {
      dynamic out;
      if (existing != null) {
        final id = Uri.encodeComponent('${existing['id']}');
        out = await app.api.putJson(
          '/api/system/mcp/grants/$id',
          headers: app.api.mcpHeaders(includeOperationId: true),
          body: res,
        );
      } else {
        out = await app.api.postJson(
          '/api/system/mcp/grants',
          headers: app.api.mcpHeaders(includeOperationId: true),
          body: res,
        );
      }
      await _load();
      final issuedToken =
          (out is Map) ? (out['token'] ?? out['access_token'])?.toString() : null;
      if (issuedToken != null && issuedToken.isNotEmpty && mounted) {
        await _showOneTimeTokenDialog('${res['name']}', issuedToken);
      }
    } catch (e) {
      _toast(appTr('app_native.ui.settings_cloud_mcp.s084', {'p0': '$e'}));
    }
  }

  Future<void> _rotateGrant(Map<String, dynamic> g) async {
    final app = context.read<AppState>();
    final id = Uri.encodeComponent('${g['id']}');
    try {
      final out = await app.api.postJson(
        '/api/system/mcp/grants/$id/rotate',
        headers: app.api.mcpHeaders(includeOperationId: true),
        body: const {'expires_days': 30},
      );
      await _load();
      final token =
          (out is Map) ? (out['token'] ?? out['access_token'])?.toString() : null;
      if (token != null && token.isNotEmpty && mounted) {
        await _showOneTimeTokenDialog('${g['name'] ?? g['id']}', token);
      }
    } catch (e) {
      _toast(appTr('app_native.ui.settings_cloud_mcp.s085', {'p0': '$e'}));
    }
  }

  Future<void> _deleteGrant(Map<String, dynamic> g) async {
    final app = context.read<AppState>();
    final id = Uri.encodeComponent('${g['id']}');
    try {
      await app.api.deleteJson(
        '/api/system/mcp/grants/$id',
        headers: app.api.mcpHeaders(includeOperationId: true),
      );
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_cloud_mcp.s086', {'p0': '$e'}));
    }
  }

  void _openStringListEditor(
    BuildContext ctx, {
    required String title,
    required String hint,
    required List<String> Function() read,
    required Future<void> Function(List<String> next) save,
  }) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: title,
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final items = read();
          return StudioGroupedSection(
            title: title,
            children: [
              for (var i = 0; i < items.length; i++)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.globe, size: 17, color: tokens.mutedForeground),
                  title: items[i],
                  trailing: V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    destructiveText: true,
                    icon: LucideIcons.trash2,
                    onPressed: () {
                      final next = List<String>.from(items)..removeAt(i);
                      save(next);
                    },
                  ),
                ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
                title: context.tr('app_native.ui.settings_cloud_mcp.s087'),
                titleColor: tokens.primary,
                showChevron: true,
                onTap: () => nav.openFormEditor(
                  c,
                  title: context.tr('app_native.ui.settings_cloud_mcp.s088', {'p0': title}),
                  saveLabel: context.tr('common.add'),
                  cancelLabel: context.tr('app_native.ui.settings_cloud_mcp.s089'),
                  fields: [
                    StudioFormFieldSpec(
                      key: 'val',
                      label: title,
                      hintText: hint,
                      monospace: true,
                      autofocus: true,
                    ),
                  ],
                  onSave: (v) async {
                    final item = (v['val'] ?? '').trim();
                    if (item.isEmpty || items.contains(item)) return;
                    await save([...items, item]);
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openAuditPage(BuildContext ctx) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    _loadAudit(page: 1, outcome: '');
    nav.pushPage(
      title: context.tr('app_native.ui.settings_cloud_mcp.s090'),
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: context.tr('app_native.ui.settings_cloud_mcp.s091', {'p0': '$_auditTotal'}),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (k, lbl) in [
                          ('', context.tr('app_native.ui.settings_cloud_mcp.s092')),
                          ('success', context.tr('statistics.result_regular')),
                          ('denied', context.tr('app_native.ui.settings_cloud_mcp.s093')),
                          ('error', context.tr('adapters.conn_error')),
                        ])
                          V2Button(
                            variant: _auditOutcome == k
                                ? V2ButtonVariant.primary
                                : V2ButtonVariant.outline,
                            size: V2ButtonSize.sm,
                            label: lbl,
                            onPressed: () => _loadAudit(page: 1, outcome: k),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_loadingAudit)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                StudioGroupedSection(
                  children: [
                    if (_auditItems.isEmpty)
                      StudioGroupedRow(title: context.tr('app_native.ui.settings_cloud_mcp.s094'))
                    else
                      for (final it in _auditItems)
                        StudioGroupedRow(
                          title:
                              '${it['client_name'] ?? it['client_id'] ?? 'Unknown'} · ${it['operation'] ?? ''}',
                          subtitle: '${it['message'] ?? ''}',
                          trailing: V2Badge(
                            label: '${it['outcome'] ?? ''}',
                            variant: it['outcome'] == 'success'
                                ? V2BadgeVariant.success
                                : (it['outcome'] == 'denied'
                                    ? V2BadgeVariant.warning
                                    : V2BadgeVariant.danger),
                          ),
                        ),
                  ],
                ),
              if (_auditTotal > 20) ...[
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    V2Button(
                      variant: V2ButtonVariant.outline,
                      size: V2ButtonSize.sm,
                      label: context.tr('app_native.ui.settings_cloud_mcp.s095'),
                      onPressed: _auditPage > 1
                          ? () => _loadAudit(page: _auditPage - 1)
                          : null,
                    ),
                    Text(
                      context.tr('app_native.ui.settings_cloud_mcp.s096', {'p0': '$_auditPage'}),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tokens.mutedForeground,
                      ),
                    ),
                    V2Button(
                      variant: V2ButtonVariant.outline,
                      size: V2ButtonSize.sm,
                      label: context.tr('app_native.ui.settings_cloud_mcp.s097'),
                      onPressed: _auditPage * 20 < _auditTotal
                          ? () => _loadAudit(page: _auditPage + 1)
                          : null,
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

  String _formatEpoch(dynamic v) {
    final sec = (v as num?)?.toInt();
    if (sec == null || sec <= 0) return '—';
    final dt = DateTime.fromMillisecondsSinceEpoch(sec * 1000).toLocal();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${p2(dt.month)}-${p2(dt.day)} ${p2(dt.hour)}:${p2(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    if (_loading) {
      return const StudioDelayedSpinner();
    }

    final checks = _selfCheckData?['checks'] is List
        ? (_selfCheckData!['checks'] as List)
            .whereType<Map<String, dynamic>>()
            .toList()
        : const <Map<String, dynamic>>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loads.hasFailures) LoadFailureBanner(onRetry: _load),
        StudioGroupedSection(
          title: l10n.t('mcp.title'),
          footer: _protocolVersions.isNotEmpty
              ? context.tr('app_native.ui.settings_cloud_mcp.s098', {'p0': _protocolVersions.join(', '), 'p1': _auditRetention > 0 ? context.tr('app_native.ui.settings_cloud_mcp.f02', {'p0': '$_auditRetention'}) : ''})
              : context.tr('app_native.ui.settings_cloud_mcp.s099'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.plugZap, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_cloud_mcp.s100'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: _saving ? null : (v) => _saveConfig(enabled: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_cloud_mcp.s101'),
              trailing: V2Switch(
                value: _allowRemote,
                onChanged: _saving ? null : (v) => _saveConfig(allowRemote: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.link2, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_cloud_mcp.s102'),
              value: _localEndpoint,
              valueMono: true,
              trailingIcon: LucideIcons.copy,
              onTap: () {
                Clipboard.setData(ClipboardData(text: _localEndpoint));
                _toast(context.tr('app_native.ui.settings_cloud_mcp.s103'));
              },
            ),
            if (_allowRemote) ...[
              StudioGroupedRow(
                leading: Icon(LucideIcons.server, size: 19, color: iconInk),
                title: context.tr('app_native.ui.settings_cloud_mcp.s104'),
                value: _allowedHosts.isEmpty ? context.tr('commands.v2_none') : context.tr('app_native.ui.settings_cloud_mcp.s105', {'p0': '${_allowedHosts.length}'}),
                showChevron: true,
                onTap: () => _openStringListEditor(
                  context,
                  title: context.tr('app_native.ui.settings_cloud_mcp.s104'),
                  hint: 'example.com:18088',
                  read: () => _allowedHosts,
                  save: (next) => _saveConfig(allowedHosts: next),
                ),
              ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.shield, size: 19, color: iconInk),
                title: context.tr('app_native.ui.settings_cloud_mcp.s106'),
                value:
                    _allowedOrigins.isEmpty ? context.tr('commands.v2_none') : context.tr('app_native.ui.settings_cloud_mcp.s105', {'p0': '${_allowedOrigins.length}'}),
                showChevron: true,
                onTap: () => _openStringListEditor(
                  context,
                  title: context.tr('app_native.ui.settings_cloud_mcp.s106'),
                  hint: 'https://client.example.com',
                  read: () => _allowedOrigins,
                  save: (next) => _saveConfig(allowedOrigins: next),
                ),
              ),
            ],
            StudioGroupedRow(
              leading: Icon(LucideIcons.activity, size: 19, color: iconInk),
              title: _checking ? context.tr('app_native.ui.settings_cloud_mcp.s107') : context.tr('app_native.ui.settings_cloud_mcp.s108'),
              value: checks.isEmpty
                  ? null
                  : context.tr('app_native.ui.settings_cloud_mcp.s109', {'p0': '${checks.where((c) => c['state'] == 'pass').length}', 'p1': '${checks.length}'}),
              showChevron: true,
              onTap: _checking ? null : _runSelfCheck,
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.scrollText, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_cloud_mcp.s110'),
              showChevron: true,
              onTap: () => _openAuditPage(context),
            ),
          ],
        ),
        if (checks.isNotEmpty) ...[
          const SizedBox(height: 12),
          StudioGroupedSection(
            title: context.tr('app_native.ui.settings_cloud_mcp.s111'),
            children: [
              for (final ch in checks)
                StudioGroupedRow(
                  title: '${ch['name'] ?? ''}',
                  subtitle: '${ch['detail'] ?? ''}',
                  trailing: V2Badge(
                    label: '${ch['state'] ?? ''}',
                    variant: ch['state'] == 'pass'
                        ? V2BadgeVariant.success
                        : (ch['state'] == 'skip'
                            ? V2BadgeVariant.neutral
                            : V2BadgeVariant.danger),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: context.tr('app_native.ui.settings_cloud_mcp.s112', {'p0': '${_grants.length}'}),
          children: [
            if (_grants.isEmpty)
              StudioGroupedRow(title: l10n.t('common.none'))
            else
              for (final g in _grants)
                StudioGroupedRow(
                  title: g['name']?.toString() ?? g['id']?.toString() ?? 'Grant',
                  subtitle:
                      context.tr('app_native.ui.settings_cloud_mcp.s113', {'p0': (g['tools'] is List ? (g['tools'] as List).join(', ') : '—'), 'p1': _formatEpoch(g['expires_at'])}),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (g['requires_rotation'] == true) ...[
                        V2Badge(
                          label: context.tr('app_native.ui.settings_cloud_mcp.s114'),
                          variant: V2BadgeVariant.warning,
                        ),
                        const SizedBox(width: 6),
                      ],
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.refreshCw,
                        tooltip: context.tr('app_native.ui.settings_cloud_mcp.s115'),
                        onPressed: () => _rotateGrant(g),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: context.tr('app_native.ui.settings_cloud_mcp.s116'),
                        onPressed: () => _deleteGrant(g),
                      ),
                    ],
                  ),
                  onTap: () => _openGrantEditor(context, existing: g),
                ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 19, color: tokens.primary),
              title: context.tr('app_native.ui.settings_cloud_mcp.s117'),
              titleColor: tokens.primary,
              showChevron: true,
              onTap: () => _openGrantEditor(context),
            ),
          ],
        ),
      ],
    );
  }
}

class _McpGrantDialog extends StatefulWidget {
  const _McpGrantDialog({
    required this.existing,
    required this.availableTools,
    required this.cardOptions,
  });

  final Map<String, dynamic>? existing;
  final List<(String, String)> availableTools;
  final List<Map<String, dynamic>> cardOptions;

  @override
  State<_McpGrantDialog> createState() => _McpGrantDialogState();
}

class _McpGrantDialogState extends State<_McpGrantDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _daysCtrl;
  late bool _enabled;
  late Set<String> _tools;
  late Set<int> _cardIds;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?['name']?.toString() ?? '');
    _daysCtrl = TextEditingController(text: '30');
    _enabled = e?['enabled'] != false;
    _tools = e != null && e['tools'] is List
        ? (e['tools'] as List).map((x) => x.toString()).toSet()
        : {'roll_dice', 'search_help', 'get_status'};
    _cardIds = e != null && e['card_ids'] is List
        ? (e['card_ids'] as List)
            .map((x) => int.tryParse(x.toString()))
            .whereType<int>()
            .toSet()
        : {};
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _daysCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = context.tr('app_native.ui.settings_cloud_mcp.s118'));
      return;
    }
    if (_tools.isEmpty) {
      setState(() => _error = context.tr('app_native.ui.settings_cloud_mcp.s119'));
      return;
    }
    if (_tools.contains('get_character_card') && _cardIds.isEmpty) {
      setState(() => _error = context.tr('app_native.ui.settings_cloud_mcp.s120'));
      return;
    }
    final days = int.tryParse(_daysCtrl.text.trim()) ?? 30;
    if (widget.existing == null && (days < 1 || days > 365)) {
      setState(() => _error = context.tr('app_native.ui.settings_cloud_mcp.s121'));
      return;
    }
    Navigator.of(context).pop({
      'name': name,
      'enabled': _enabled,
      'tools': _tools.toList(),
      'card_ids':
          _tools.contains('get_character_card') ? _cardIds.toList() : const [],
      if (widget.existing == null) 'expires_days': days,
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Dialog(
      backgroundColor: tokens.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radius2Xl),
        side: BorderSide(color: tokens.hairline),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.existing == null ? context.tr('app_native.ui.settings_cloud_mcp.s122') : context.tr('app_native.ui.settings_cloud_mcp.s123'),
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: LucideIcons.x,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _nameCtrl,
                        decoration: InputDecoration(
                          labelText: context.tr('app_native.ui.settings_cloud_mcp.s124'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              context.tr('app_native.ui.settings_cloud_mcp.s125'),
                              style: TextStyle(
                                fontSize: 13.5,
                                color: tokens.foreground,
                              ),
                            ),
                          ),
                          V2Switch(
                            value: _enabled,
                            onChanged: (v) => setState(() => _enabled = v),
                          ),
                        ],
                      ),
                      if (widget.existing == null) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _daysCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: context.tr('app_native.ui.settings_cloud_mcp.s126'),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Text(
                        context.tr('app_native.ui.settings_cloud_mcp.s127'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: tokens.mutedForeground,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final (code, label) in widget.availableTools)
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: _tools.contains(code),
                          title: Text(label, style: const TextStyle(fontSize: 13)),
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              _tools.add(code);
                            } else {
                              _tools.remove(code);
                            }
                          }),
                        ),
                      if (_tools.contains('get_character_card')) ...[
                        const SizedBox(height: 10),
                        Text(
                          context.tr('app_native.ui.settings_cloud_mcp.s128', {'p0': '${_cardIds.length}'}),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (widget.cardOptions.isEmpty)
                          Text(
                            context.tr('app_native.ui.settings_cloud_mcp.s129'),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: tokens.mutedForeground,
                            ),
                          )
                        else
                          for (final c in widget.cardOptions)
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              value: _cardIds.contains(
                                (c['card_id'] as num?)?.toInt() ?? -1,
                              ),
                              title: Text(
                                '${c['name'] ?? '#${c['card_id']}'} (${c['user_id'] ?? ''})',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              onChanged: (v) {
                                final id = (c['card_id'] as num?)?.toInt();
                                if (id == null) return;
                                setState(() {
                                  if (v == true) {
                                    _cardIds.add(id);
                                  } else {
                                    _cardIds.remove(id);
                                  }
                                });
                              },
                            ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12.5, color: tokens.destructive),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.md,
                    label: context.tr('app_native.ui.settings_cloud_mcp.s089'),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.md,
                    label: context.tr('common.save'),
                    onPressed: _submit,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
