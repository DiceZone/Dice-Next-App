import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/brand_icons.dart';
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
  String _logsiteUrl = '';
  String _logsiteFormat = 'dicenext';
  String _logsiteOfficialUrl = '';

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
    setState(() => _loading = true);
    try {
      final res = await Future.wait<dynamic>([
        app.api.getJson('/api/system/heartbeat').catchError((_) => const {}),
        app.api.getJson('/api/system/logsite').catchError((_) => const {}),
        app.api.getJson('/api/system/cloudban').catchError((_) => const {}),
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

        _logsiteUrl = '${ls['url'] ?? ''}';
        _logsiteFormat = '${ls['format'] ?? 'dicenext'}';
        _logsiteOfficialUrl = '${ls['official_url'] ?? ls['default_url'] ?? ''}';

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
      });
    } catch (_) {
      if (mounted) _bump(() => _loading = false);
    }
  }

  Future<void> _saveCloudBan({String token = ''}) async {
    final app = context.read<AppState>();
    try {
      await app.api.putJson('/api/system/cloudban', body: {
        'enabled': _cbEnabled,
        'url': _cbUrl.trim(),
        'token': token,
        'share': _cbShare,
        'min_danger': _cbMinDanger,
        'sync_interval': _cbSyncInterval,
      });
      await _load();
    } catch (e) {
      _toast('云黑保存失败：$e');
    }
  }

  Future<void> _syncCloudBan() async {
    final app = context.read<AppState>();
    _bump(() => _cbSyncing = true);
    try {
      final d = await app.api.postJson('/api/system/cloudban/sync');
      final added = (d is Map ? d['added'] : null) ?? 0;
      final removed = (d is Map ? d['removed'] : null) ?? 0;
      _toast('云黑同步完成：新增 $added 条，移除 $removed 条');
      await _load();
    } catch (e) {
      _toast('云黑同步失败：$e');
    } finally {
      if (mounted) _bump(() => _cbSyncing = false);
    }
  }

  Future<void> _saveHeartbeat() async {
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
      _toast('心跳配置保存失败：$e');
    }
  }

  Future<void> _testHeartbeat() async {
    final app = context.read<AppState>();
    _bump(() => _hbTesting = true);
    try {
      final r = await app.api.postJson('/api/system/heartbeat/test');
      String summary = '心跳测试成功';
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
          summary = '状态：${r['status']}';
        }
      }
      _bump(() => _hbTestStatus = summary);
      _toast(summary);
    } catch (e) {
      _bump(() => _hbTestStatus = '测试失败：$e');
      _toast('心跳测试失败：$e');
    } finally {
      if (mounted) _bump(() => _hbTesting = false);
    }
  }

  Future<void> _saveLogsite(String url, String format) async {
    final app = context.read<AppState>();
    _bump(() {
      _logsiteUrl = url.trim();
      _logsiteFormat = format;
    });
    try {
      await app.api.putJson('/api/system/logsite', body: {
        'url': _logsiteUrl,
        'format': _logsiteFormat,
      });
    } catch (e) {
      _toast('日志站配置保存失败：$e');
    }
  }

  void _openCloudBanPage(BuildContext ctx, AppLocalizations l10n) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: '云黑名单同步',
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final iconInk = tokens.foreground.withValues(alpha: 0.82);
          final syncDesc = _cbLastError.isNotEmpty
              ? '最近错误：$_cbLastError'
              : (_cbLastSyncAt.isNotEmpty
                  ? '上次同步：${_cbLastSyncAt.replaceAll('T', ' ').substring(0, _cbLastSyncAt.length.clamp(0, 19))} (+$_cbLastAdded / -$_cbLastRemoved)'
                  : '尚未执行过同步');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: '云黑服务配置',
                footer: syncDesc,
                children: [
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.cloud, size: 19, color: iconInk),
                    title: '启用云端黑名单同步',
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
                    title: '允许上报本地高危黑名单',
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
                    title: '云黑服务地址与密钥',
                    value: _cbUrl.isEmpty ? '默认官方服务' : _cbUrl,
                    valueMono: _cbUrl.isNotEmpty,
                    showChevron: true,
                    onTap: () => nav.openFormEditor(
                      c,
                      title: '云黑服务地址与密钥',
                      description: _cbTokenSet
                          ? '当前密钥尾号：$_cbTokenTail（留空不修改）'
                          : '填写自建或官方云黑地址与访问令牌。',
                      saveLabel: l10n.t('common.save'),
                      cancelLabel: l10n.t('common.cancel'),
                      fields: [
                        StudioFormFieldSpec(
                          key: 'url',
                          label: '云黑服务 URL',
                          initialValue: _cbUrl,
                          hintText: 'https://...',
                          monospace: true,
                          autofocus: true,
                        ),
                        StudioFormFieldSpec(
                          key: 'token',
                          label: 'API Token',
                          hintText: _cbTokenSet ? '已配置（留空不修改）' : '输入访问令牌',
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
                    title: '最低风险同步等级',
                    value: '等级 ≥ $_cbMinDanger',
                    showChevron: true,
                    onTap: () => nav.pushPage(
                      title: '最低风险同步等级',
                      builder: (_) => StudioSettingsChoicePage<int>(
                        selectedValue: _cbMinDanger,
                        options: const [
                          StudioChoiceOption(value: 1, label: '1 · 观察 / 轻微'),
                          StudioChoiceOption(value: 2, label: '2 · 警告（推荐）'),
                          StudioChoiceOption(value: 3, label: '3 · 危险'),
                          StudioChoiceOption(value: 4, label: '4 · 严重'),
                          StudioChoiceOption(value: 5, label: '5 · 极危'),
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
                    title: '自动同步间隔',
                    value: '${(_cbSyncInterval / 3600).toStringAsFixed(1)} 小时',
                    showChevron: true,
                    onTap: () => nav.openFormEditor(
                      c,
                      title: '自动同步间隔（秒）',
                      saveLabel: l10n.t('common.save'),
                      cancelLabel: l10n.t('common.cancel'),
                      fields: [
                        StudioFormFieldSpec(
                          key: 'sec',
                          label: '间隔秒数（如 21600 = 6 小时）',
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
                    title: _cbSyncing ? '正在同步云黑...' : '立即同步云端黑名单',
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

    final isUnofficialLogsite = _logsiteUrl.isNotEmpty &&
        _logsiteOfficialUrl.isNotEmpty &&
        _logsiteUrl != _logsiteOfficialUrl;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. BDC Cloud Keys per adapter (now fully editable!)
        StudioGroupedSection(
          title: l10n.t('cloud.keys_title'),
          footer: '${l10n.t('cloud.keys_desc')} 点击任一账号可设置或清除 BDC 云端密钥（同时支撑云端人物卡与心跳上报）。',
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
                            title: '云端密钥 · ${a.name}',
                            description: a.heartApiKeyConfigured
                                ? '该账号已配置 BDC API Key；输入新密钥以替换，或点击底部清除密钥。'
                                : '请输入在 DiceZone 后台生成的 BDC API Key。',
                            saveLabel: l10n.t('common.save'),
                            cancelLabel: l10n.t('common.cancel'),
                            fields: const [
                              StudioFormFieldSpec(
                                key: 'key',
                                label: 'BDC Heart API Key',
                                hintText: '输入新密钥',
                                isSecret: true,
                                autofocus: true,
                              ),
                            ],
                            destructiveActionLabel:
                                a.heartApiKeyConfigured ? '清除已保存密钥' : null,
                            onDestructiveAction: a.heartApiKeyConfigured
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
          title: '云黑名单 (CloudBan)',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.shieldAlert, size: 19, color: iconInk),
              title: '云端黑名单同步配置',
              value: _cbEnabled ? '已启用 · 等级 ≥ $_cbMinDanger' : '未启用',
              showChevron: true,
              onTap: () => _openCloudBanPage(context, l10n),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // 3. Heartbeat reporting
        StudioGroupedSection(
          title: '状态心跳上报 (Heartbeat)',
          footer: _hbLastError.isNotEmpty
              ? '最近错误：$_hbLastError'
              : (_hbLastReportAt.isNotEmpty
                  ? '最近状态：${_hbLastStatus.isEmpty ? '正常' : _hbLastStatus} · $_hbLastReportAt'
                  : '定期将骰娘在线状态上报至心跳站（间隔 180–480 秒）。'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.heartPulse, size: 19, color: iconInk),
              title: '启用心跳上报',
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
              title: '在公开骰娘列表中展示',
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
              title: '心跳站地址与间隔',
              value: '$_hbUrl · ${_hbInterval}s',
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.openFormEditor(
                        context,
                        title: '心跳站配置',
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
                            label: '上报间隔（180–480 秒）',
                            initialValue: '$_hbInterval',
                            keyboardType: TextInputType.number,
                            monospace: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'master_qq',
                            label: '公开展示骰主 QQ（可选）',
                            initialValue: _hbMasterQq,
                            monospace: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'master_nick',
                            label: '公开展示骰主昵称（可选）',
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
              title: _hbTesting ? '正在测试上报...' : '立即测试心跳上报',
              subtitle: _hbTestStatus,
              showChevron: true,
              onTap: _hbTesting ? null : _testHeartbeat,
            ),
          ],
        ),
        const SizedBox(height: 16),

        // 4. Logsite
        StudioGroupedSection(
          title: '跑团日志站 (Logsite)',
          footer: isUnofficialLogsite
              ? '当前使用的是自定义第三方日志站地址，请确认其接口兼容与隐私策略。'
              : '用于 .log end 自动上传并生成可分享的跑团记录网页链接。',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
              title: '日志站地址',
              value: _logsiteUrl.isEmpty ? '官方默认' : _logsiteUrl,
              valueMono: _logsiteUrl.isNotEmpty,
              valueColor: isUnofficialLogsite ? tokens.warning : null,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.openFormEditor(
                        context,
                        title: '日志站地址',
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'url',
                            label: '日志站 API URL',
                            initialValue: _logsiteUrl,
                            hintText: '留空使用官方默认日志站',
                            monospace: true,
                            autofocus: true,
                          ),
                        ],
                        destructiveActionLabel:
                            _logsiteUrl.isNotEmpty ? '恢复官方默认日志站' : null,
                        onDestructiveAction: _logsiteUrl.isNotEmpty
                            ? () => _saveLogsite('', 'dicenext')
                            : null,
                        onSave: (v) =>
                            _saveLogsite(v['url'] ?? '', _logsiteFormat),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.fileCode, size: 19, color: iconInk),
              title: '上传协议格式',
              value: _logsiteFormat,
              valueMono: true,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: '日志站上传协议',
                        builder: (_) => StudioSettingsChoicePage<String>(
                          selectedValue: _logsiteFormat,
                          options: const [
                            StudioChoiceOption(
                              value: 'dicenext',
                              label: 'Dice!Next 标准协议（推荐）',
                            ),
                            StudioChoiceOption(
                              value: 'sealdice',
                              label: '海豹日志站兼容协议 (SealDice)',
                            ),
                            StudioChoiceOption(
                              value: 'custom',
                              label: '自定义兼容协议',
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

  static const List<(String, String)> _mcpTools = [
    ('roll_dice', '掷骰与检定 (roll_dice)'),
    ('search_help', '检索帮助文档 (search_help)'),
    ('get_status', '查询核心状态 (get_status)'),
    ('get_character_card', '读取授权人物卡 (get_character_card)'),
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
    setState(() => _loading = true);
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
      });
    } catch (e) {
      if (mounted) {
        _bump(() => _loading = false);
        _toast('加载 MCP 配置失败：$e');
      }
    }
  }

  Future<void> _saveConfig({
    bool? enabled,
    bool? allowRemote,
    List<String>? allowedHosts,
    List<String>? allowedOrigins,
  }) async {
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
      _toast('保存 MCP 配置失败：$e');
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
      _toast('MCP 自检失败：$e');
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
          borderRadius: BorderRadius.circular(14),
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
                  '新凭证已签发 · $grantName',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Token 仅在此时展示一次，关闭后无法再次查看，请立即复制保存。',
                  style: TextStyle(fontSize: 13, color: tokens.warning),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(10),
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
                      label: '复制连接 JSON',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: snippet));
                        _toast('已复制 MCP 客户端连接配置');
                      },
                    ),
                    const SizedBox(width: 8),
                    V2Button(
                      size: V2ButtonSize.md,
                      icon: LucideIcons.copy,
                      label: '复制 Token',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: token));
                        Navigator.of(ctx).pop();
                        _toast('已复制 MCP Token');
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
      _toast('保存授权失败：$e');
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
      _toast('轮换密钥失败：$e');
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
      _toast('删除授权失败：$e');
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
                title: '添加一项',
                titleColor: tokens.primary,
                showChevron: true,
                onTap: () => nav.openFormEditor(
                  c,
                  title: '添加到 $title',
                  saveLabel: '添加',
                  cancelLabel: '取消',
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
      title: 'MCP 调用审计日志',
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: '筛选结果（共 $_auditTotal 条）',
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (k, lbl) in const [
                          ('', '全部'),
                          ('success', '成功'),
                          ('denied', '已拒绝'),
                          ('error', '错误'),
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
                      const StudioGroupedRow(title: '暂无审计记录')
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
                      label: '上一页',
                      onPressed: _auditPage > 1
                          ? () => _loadAudit(page: _auditPage - 1)
                          : null,
                    ),
                    Text(
                      '第 $_auditPage 页',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tokens.mutedForeground,
                      ),
                    ),
                    V2Button(
                      variant: V2ButtonVariant.outline,
                      size: V2ButtonSize.sm,
                      label: '下一页',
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
        StudioGroupedSection(
          title: l10n.t('mcp.title'),
          footer: _protocolVersions.isNotEmpty
              ? '支持协议版本：${_protocolVersions.join(', ')}${_auditRetention > 0 ? ' · 审计保留 $_auditRetention 天' : ''}'
              : '通过 Streamable HTTP 向外部 AI 客户端安全暴露掷骰、帮助检索与人物卡工具。',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.plugZap, size: 19, color: iconInk),
              title: '启用 MCP 服务',
              trailing: V2Switch(
                value: _enabled,
                onChanged: _saving ? null : (v) => _saveConfig(enabled: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
              title: '允许非本机远程访问',
              trailing: V2Switch(
                value: _allowRemote,
                onChanged: _saving ? null : (v) => _saveConfig(allowRemote: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.link2, size: 19, color: iconInk),
              title: 'MCP 接入端点',
              value: _localEndpoint,
              valueMono: true,
              trailingIcon: LucideIcons.copy,
              onTap: () {
                Clipboard.setData(ClipboardData(text: _localEndpoint));
                _toast('已复制 MCP 端点地址');
              },
            ),
            if (_allowRemote) ...[
              StudioGroupedRow(
                leading: Icon(LucideIcons.server, size: 19, color: iconInk),
                title: '允许的 Host 白名单',
                value: _allowedHosts.isEmpty ? '无' : '${_allowedHosts.length} 项',
                showChevron: true,
                onTap: () => _openStringListEditor(
                  context,
                  title: '允许的 Host 白名单',
                  hint: 'example.com:18088',
                  read: () => _allowedHosts,
                  save: (next) => _saveConfig(allowedHosts: next),
                ),
              ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.shield, size: 19, color: iconInk),
                title: '允许的 Origin 白名单',
                value:
                    _allowedOrigins.isEmpty ? '无' : '${_allowedOrigins.length} 项',
                showChevron: true,
                onTap: () => _openStringListEditor(
                  context,
                  title: '允许的 Origin 白名单',
                  hint: 'https://client.example.com',
                  read: () => _allowedOrigins,
                  save: (next) => _saveConfig(allowedOrigins: next),
                ),
              ),
            ],
            StudioGroupedRow(
              leading: Icon(LucideIcons.activity, size: 19, color: iconInk),
              title: _checking ? '正在执行自检...' : '运行协议自检',
              value: checks.isEmpty
                  ? null
                  : '${checks.where((c) => c['state'] == 'pass').length}/${checks.length} 通过',
              showChevron: true,
              onTap: _checking ? null : _runSelfCheck,
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.scrollText, size: 19, color: iconInk),
              title: '查看调用审计日志',
              showChevron: true,
              onTap: () => _openAuditPage(context),
            ),
          ],
        ),
        if (checks.isNotEmpty) ...[
          const SizedBox(height: 12),
          StudioGroupedSection(
            title: '最近自检结果',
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
          title: '访问授权凭证 (${_grants.length})',
          children: [
            if (_grants.isEmpty)
              StudioGroupedRow(title: l10n.t('common.none'))
            else
              for (final g in _grants)
                StudioGroupedRow(
                  title: g['name']?.toString() ?? g['id']?.toString() ?? 'Grant',
                  subtitle:
                      '工具：${(g['tools'] is List ? (g['tools'] as List).join(', ') : '—')} · 到期：${_formatEpoch(g['expires_at'])}',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (g['requires_rotation'] == true) ...[
                        const V2Badge(
                          label: '需轮换',
                          variant: V2BadgeVariant.warning,
                        ),
                        const SizedBox(width: 6),
                      ],
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.refreshCw,
                        tooltip: '轮换 Token',
                        onPressed: () => _rotateGrant(g),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: '删除授权',
                        onPressed: () => _deleteGrant(g),
                      ),
                    ],
                  ),
                  onTap: () => _openGrantEditor(context, existing: g),
                ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 19, color: tokens.primary),
              title: '签发新的访问授权',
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
      setState(() => _error = '请输入授权名称');
      return;
    }
    if (_tools.isEmpty) {
      setState(() => _error = '请至少选择一个 MCP 工具');
      return;
    }
    if (_tools.contains('get_character_card') && _cardIds.isEmpty) {
      setState(() => _error = '启用读取人物卡时请至少选择 1 张授权人物卡');
      return;
    }
    final days = int.tryParse(_daysCtrl.text.trim()) ?? 30;
    if (widget.existing == null && (days < 1 || days > 365)) {
      setState(() => _error = '有效期须为 1–365 天');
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
        borderRadius: BorderRadius.circular(14),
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
                      widget.existing == null ? '签发 MCP 访问授权' : '编辑 MCP 访问授权',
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
                        decoration: const InputDecoration(
                          labelText: '授权名称（如 Claude Desktop）',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '启用此授权',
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
                          decoration: const InputDecoration(
                            labelText: '有效期（1–365 天）',
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Text(
                        '允许调用的工具',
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
                          '授权读取的人物卡 (${_cardIds.length} 已选)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (widget.cardOptions.isEmpty)
                          Text(
                            '核心暂无可授权人物卡',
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
                    label: '取消',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.md,
                    label: '保存',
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
