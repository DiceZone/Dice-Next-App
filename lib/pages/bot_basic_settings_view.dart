import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/brand_icons.dart';
import '../widgets/v2_ui.dart';

const List<(String, String)> _scopePlatforms = [
  ('onebot_v11', 'QQ / OneBot'),
  ('milky', 'Milky'),
  ('qq_official', 'QQ 官方机器人'),
  ('discord', 'Discord'),
  ('kook', 'KOOK'),
  ('openopq', 'QQ 内置登录'),
];

/// Global selectable timezone catalog with UTC offset (minutes) and representative cities.
const List<(int, String, String)> _timezoneCatalog = [
  (-720, 'UTC-12:00', '贝克岛 / 豪兰岛'),
  (-660, 'UTC-11:00', '美属萨摩亚 / 帕果帕果'),
  (-600, 'UTC-10:00', '檀香山 (夏威夷)'),
  (-540, 'UTC-09:00', '安克雷奇 (阿拉斯加)'),
  (-480, 'UTC-08:00', '洛杉矶 / 温哥华 / 旧金山'),
  (-420, 'UTC-07:00', '丹佛 / 凤凰城'),
  (-360, 'UTC-06:00', '芝加哥 / 墨西哥城'),
  (-300, 'UTC-05:00', '纽约 / 多伦多'),
  (-240, 'UTC-04:00', '圣地亚哥 / 哈利法克斯'),
  (-180, 'UTC-03:00', '圣保罗 / 布宜诺斯艾利斯'),
  (-120, 'UTC-02:00', '南乔治亚'),
  (-60, 'UTC-01:00', '亚速尔群岛 / 佛得角'),
  (0, 'UTC+00:00', '伦敦 / 格林威治 / 雷克雅未克'),
  (60, 'UTC+01:00', '巴黎 / 柏林 / 马德里 / 罗马'),
  (120, 'UTC+02:00', '开罗 / 雅典 / 赫尔辛基'),
  (180, 'UTC+03:00', '莫斯科 / 伊斯坦布尔 / 利雅得'),
  (210, 'UTC+03:30', '德黑兰'),
  (240, 'UTC+04:00', '迪拜 / 巴库'),
  (300, 'UTC+05:00', '卡拉奇 / 塔什干'),
  (330, 'UTC+05:30', '新德里 / 孟买 / 科伦坡'),
  (360, 'UTC+06:00', '达卡 / 阿拉木图'),
  (420, 'UTC+07:00', '曼谷 / 雅加达 / 河内'),
  (480, 'UTC+08:00', '北京 / 上海 / 香港 / 台北 / 新加坡'),
  (540, 'UTC+09:00', '东京 / 首尔'),
  (570, 'UTC+09:30', '阿德莱德 / 达尔文'),
  (600, 'UTC+10:00', '悉尼 / 墨尔本 / 布里斯班'),
  (660, 'UTC+11:00', '所罗门群岛 / 努美阿'),
  (720, 'UTC+12:00', '奥克兰 / 斐济'),
  (780, 'UTC+13:00', '努库阿洛法 / 萨摩亚'),
  (840, 'UTC+14:00', '基里巴斯 (圣诞岛)'),
];

String _formatTimezoneShort(int? minutes) {
  if (minutes == null) return '跟随系统';
  for (final (offset, utc, cities) in _timezoneCatalog) {
    if (offset == minutes) {
      final firstCity = cities.split(' / ').first;
      return '$utc · $firstCity';
    }
  }
  final sign = minutes >= 0 ? '+' : '-';
  final absMin = minutes.abs();
  final h = (absMin ~/ 60).toString().padLeft(2, '0');
  final m = (absMin % 60).toString().padLeft(2, '0');
  return 'UTC$sign$h:$m';
}

const List<(int, String)> _censorLevels = [
  (0, '0 · 忽略'),
  (1, '1 · 仅记录'),
  (2, '2 · 温和提醒'),
  (3, '3 · 拦截回复'),
  (4, '4 · 拦截并警告'),
  (5, '5 · 拦截并拉黑'),
];

String _censorLevelLabel(int level) {
  for (final (lv, label) in _censorLevels) {
    if (lv == level) return label;
  }
  return '等级 $level';
}

/// Global System Basic Settings (`基础设置`):
/// Strictly hosts system-wide core settings that CANNOT be scoped per-adapter
/// or per-account: autostart, selectable server timezone (auto + cities),
/// dice random source, system tray text, JS Fetch strict mode, full content
/// censor rules + tester, identity verification SMTP, and plugin verify key.
class SystemBasicSettingsView extends StatefulWidget {
  const SystemBasicSettingsView({super.key});

  @override
  State<SystemBasicSettingsView> createState() =>
      _SystemBasicSettingsViewState();
}

class _SystemBasicSettingsViewState extends State<SystemBasicSettingsView> {
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);

  int? _tzMinutes; // null = follow system
  bool _autostart = false;
  bool _jsFetchStrict = false;
  String _pluginKey = '';

  // Random source (/api/system/random-source)
  String _randomSource = 'system';
  String? _randomActive;
  bool _randomHardwareAvail = false;

  // Content censor (/api/system/censor)
  bool _censorEnabled = false;
  List<Map<String, dynamic>> _censorRules = const [];
  String? _censorTestResult;

  // Identity verification email (/api/system/identity-email)
  bool _smtpEnabled = false;
  String _smtpHost = '';
  int _smtpPort = 465;
  bool _smtpSsl = true;
  String _smtpUser = '';
  String _smtpFrom = '';
  bool _smtpPassConfigured = false;

  // System tray (/api/system/tray)
  bool _traySupported = false;
  String _trayText = '';
  int _trayPort = 18088;

  // Log recording mode (/api/system/log-mode — moved from WebUI Settings)
  LogModeConfig? _logMode;
  bool _savingLogMode = false;

  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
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

  void _errorToast(Object e) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${l10n.t('common.operation_fail')}: $e'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _loadAll() async {
    if (!mounted) return;
    final app = context.read<AppState>();
    setState(() => _loading = true);
    try {
      final results = await Future.wait<dynamic>([
        app.api.getJson('/api/system/timezone').catchError((_) => const {}),
        app.api.getJson('/api/system/autostart').catchError((_) => const {}),
        app.api.getJson('/api/system/js-fetch').catchError((_) => const {}),
        app.api.getJson('/api/system/plugin-verify').catchError((_) => const {}),
        app.api.getJson('/api/system/censor').catchError((_) => const {}),
        app.api.getJson('/api/system/random-source').catchError((_) => const {}),
        app.api
            .getJson('/api/system/identity-email')
            .catchError((_) => const {}),
        app.api.getJson('/api/system/tray').catchError((_) => const {}),
        app.api
            .fetchLogMode()
            .then<LogModeConfig?>((v) => v)
            .catchError((_) => null),
      ]);
      if (!mounted) return;
      final tzData = results[0] is Map<String, dynamic>
          ? results[0] as Map<String, dynamic>
          : const <String, dynamic>{};
      final censorData = results[4] is Map<String, dynamic>
          ? results[4] as Map<String, dynamic>
          : const <String, dynamic>{};
      final rngData = results[5] is Map<String, dynamic>
          ? results[5] as Map<String, dynamic>
          : const <String, dynamic>{};
      final mailData = results[6] is Map<String, dynamic>
          ? results[6] as Map<String, dynamic>
          : const <String, dynamic>{};
      final trayData = results[7] is Map<String, dynamic>
          ? results[7] as Map<String, dynamic>
          : const <String, dynamic>{};
      final logMode = results[8] as LogModeConfig?;

      final rawRules = censorData['rules'];
      final parsedRules = rawRules is List
          ? rawRules
              .whereType<Map>()
              .map((r) => {
                    'word': '${r['word'] ?? ''}',
                    'level': (r['level'] as num?)?.toInt() ?? 3,
                  })
              .where((r) => (r['word'] as String).isNotEmpty)
              .toList()
          : const <Map<String, dynamic>>[];

      _bump(() {
        final offset = tzData['offset_minutes'];
        if (offset == null) {
          _tzMinutes = null;
        } else if (offset is num) {
          _tzMinutes = offset.toInt();
        } else {
          _tzMinutes = int.tryParse(offset.toString());
        }
        _autostart = (results[1] as Map?)?['enabled'] == true;
        _jsFetchStrict = (results[2] as Map?)?['strict'] == true;
        _pluginKey = '${(results[3] as Map?)?['public_key'] ?? ''}';
        _censorEnabled = censorData['enabled'] == true;
        _censorRules = parsedRules;

        _randomSource = rngData['source']?.toString() ?? 'system';
        _randomActive = rngData['active']?.toString();
        _randomHardwareAvail = rngData['hardware_available'] == true;

        _smtpEnabled = mailData['enabled'] == true;
        _smtpHost = '${mailData['host'] ?? ''}';
        _smtpPort = (mailData['port'] as num?)?.toInt() ?? 465;
        _smtpSsl = mailData['ssl'] != false;
        _smtpUser = '${mailData['user'] ?? ''}';
        _smtpFrom = '${mailData['from'] ?? ''}';
        _smtpPassConfigured = mailData['password_configured'] == true;

        _traySupported = trayData['supported'] == true;
        _trayText = '${trayData['text'] ?? ''}';
        _trayPort = (trayData['port'] as num?)?.toInt() ?? 18088;
        _logMode = logMode;
        _loading = false;
      });
    } catch (_) {
      if (mounted) _bump(() => _loading = false);
    }
  }

  Future<void> _updateLogMode({String? level, bool? raw}) async {
    final app = context.read<AppState>();
    _bump(() => _savingLogMode = true);
    try {
      final next = await app.api.updateLogMode(level: level, raw: raw);
      if (mounted) _bump(() => _logMode = next);
    } catch (e) {
      _errorToast(e);
    } finally {
      if (mounted) _bump(() => _savingLogMode = false);
    }
  }

  Future<dynamic> _savePut(String path, Map<String, dynamic> body) async {
    final app = context.read<AppState>();
    _bump(() => _saving = true);
    try {
      return await app.api.putJson(path, body: body);
    } catch (e) {
      _errorToast(e);
      return null;
    } finally {
      if (mounted) _bump(() => _saving = false);
    }
  }

  Future<void> _saveCensor({
    bool? enabled,
    List<Map<String, dynamic>>? rules,
  }) async {
    final nextEn = enabled ?? _censorEnabled;
    final nextRules = rules ?? _censorRules;
    _bump(() {
      _censorEnabled = nextEn;
      _censorRules = nextRules;
    });
    await _savePut('/api/system/censor', {
      'enabled': nextEn,
      'rules': nextRules,
    });
  }

  Future<void> _saveIdentityEmail({
    bool? enabled,
    String? host,
    int? port,
    bool? ssl,
    String? user,
    String? from,
    String pass = '',
  }) async {
    final nextEnabled = enabled ?? _smtpEnabled;
    final nextHost = host ?? _smtpHost;
    final nextPort = port ?? _smtpPort;
    final nextSsl = ssl ?? _smtpSsl;
    final nextUser = user ?? _smtpUser;
    final nextFrom = from ?? _smtpFrom;
    _bump(() {
      _smtpEnabled = nextEnabled;
      _smtpHost = nextHost;
      _smtpPort = nextPort;
      _smtpSsl = nextSsl;
      _smtpUser = nextUser;
      _smtpFrom = nextFrom;
    });
    final res = await _savePut('/api/system/identity-email', {
      'enabled': nextEnabled,
      'host': nextHost.trim(),
      'port': nextPort,
      'ssl': nextSsl,
      'user': nextUser.trim(),
      'from': nextFrom.trim(),
      'pass': pass,
    });
    if (res is Map<String, dynamic> && mounted) {
      _bump(() {
        _smtpPassConfigured = res['password_configured'] == true;
      });
    }
  }

  String _randomSourceLabel(String src) => switch (src) {
        'openssl' => 'OpenSSL 加密随机',
        'hardware' => '硬件真随机 (RDSEED)',
        _ => '系统安全随机 (CSPRNG)',
      };

  void _openCensorPage(BuildContext ctx, AppLocalizations l10n) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: l10n.t('settings.censor_title'),
      builder: (pageCtx) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final loc = AppLocalizations.of(c);
          final iconInk = tokens.foreground.withValues(alpha: 0.82);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioGroupedSection(
                title: '敏感词拦截引擎',
                footer: '开启后将按敏感词等级拦截、警告或自动拉黑触发者；支持即时输入测试文本验证命中等级。',
                children: [
                  StudioGroupedRow(
                    leading:
                        Icon(LucideIcons.shieldAlert, size: 19, color: iconInk),
                    title: '启用敏感词审核',
                    trailing: V2Switch(
                      value: _censorEnabled,
                      onChanged: (v) => _saveCensor(enabled: v),
                    ),
                  ),
                  StudioGroupedRow(
                    leading:
                        Icon(LucideIcons.flaskConical, size: 19, color: iconInk),
                    title: '测试敏感词检测',
                    subtitle: _censorTestResult,
                    showChevron: true,
                    onTap: () => nav.openFormEditor(
                      c,
                      title: '测试敏感词检测',
                      saveLabel: '立即检测',
                      cancelLabel: loc.t('common.cancel'),
                      fields: const [
                        StudioFormFieldSpec(
                          key: 'text',
                          label: '测试文本',
                          hintText: '输入要检测的消息内容...',
                          maxLines: 3,
                          autofocus: true,
                        ),
                      ],
                      onSave: (v) async {
                        final text = (v['text'] ?? '').trim();
                        if (text.isEmpty) return;
                        try {
                          final r = await c.read<AppState>().api.postJson(
                            '/api/system/censor',
                            body: {'text': text},
                          );
                          if (r is Map<String, dynamic>) {
                            final lv = r['level'] ?? r['max_level'] ?? 0;
                            final matched = r['matched'] ?? r['words'] ?? [];
                            _bump(() {
                              _censorTestResult =
                                  '命中等级：$lv · 命中词：${matched is List && matched.isNotEmpty ? matched.join('、') : '无'}';
                            });
                          } else {
                            _bump(() => _censorTestResult = '$r');
                          }
                        } catch (e) {
                          _errorToast(e);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              StudioGroupedSection(
                title: '敏感词规则 (${_censorRules.length})',
                children: [
                  if (_censorRules.isEmpty)
                    StudioGroupedRow(title: loc.t('common.none'))
                  else
                    for (var i = 0; i < _censorRules.length; i++)
                      StudioGroupedRow(
                        leading:
                            Icon(LucideIcons.tag, size: 18, color: iconInk),
                        title: '${_censorRules[i]['word']}',
                        subtitle: _censorLevelLabel(
                          (_censorRules[i]['level'] as num?)?.toInt() ?? 3,
                        ),
                        trailing: V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.icon,
                          destructiveText: true,
                          icon: LucideIcons.trash2,
                          onPressed: _saving
                              ? null
                              : () {
                                  final next = List<Map<String, dynamic>>.from(
                                    _censorRules,
                                  )..removeAt(i);
                                  _saveCensor(rules: next);
                                },
                        ),
                      ),
                  StudioGroupedRow(
                    leading:
                        Icon(LucideIcons.plus, size: 19, color: tokens.primary),
                    title: '添加敏感词规则',
                    titleColor: tokens.primary,
                    showChevron: true,
                    onTap: _saving
                        ? null
                        : () => nav.openFormEditor(
                              c,
                              title: '添加敏感词规则',
                              description:
                                  '等级 0=忽略，1=仅记录，2=提醒，3=拦截，4=拦截+警告，5=拦截+拉黑。',
                              saveLabel: loc.t('common.add'),
                              cancelLabel: loc.t('common.cancel'),
                              fields: const [
                                StudioFormFieldSpec(
                                  key: 'word',
                                  label: '敏感词',
                                  hintText: '输入关键词',
                                  autofocus: true,
                                ),
                                StudioFormFieldSpec(
                                  key: 'level',
                                  label: '处置等级 (0–5)',
                                  initialValue: '3',
                                  keyboardType: TextInputType.number,
                                  monospace: true,
                                ),
                              ],
                              validator: (v) {
                                final w = (v['word'] ?? '').trim();
                                if (w.isEmpty) return '请输入敏感词';
                                final lv = int.tryParse((v['level'] ?? '').trim());
                                if (lv == null || lv < 0 || lv > 5) {
                                  return '等级必须是 0–5 之间的整数';
                                }
                                return null;
                              },
                              onSave: (v) async {
                                final w = v['word']!.trim();
                                final lv = int.parse(v['level']!.trim());
                                final next = [
                                  ..._censorRules
                                      .where((r) => r['word'] != w),
                                  {'word': w, 'level': lv},
                                ];
                                await _saveCensor(rules: next);
                              },
                            ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  void _openIdentityEmailPage(BuildContext ctx, AppLocalizations l10n) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: '身份验证邮箱 (SMTP)',
      builder: (pageCtx) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final loc = AppLocalizations.of(c);
          final iconInk = tokens.foreground.withValues(alpha: 0.82);
          return StudioGroupedSection(
            title: 'SMTP 发信服务',
            footer:
                '用于 QQ 邮箱身份核验与系统邮件通知。465 端口建议开启 SSL/TLS，587 端口可使用 STARTTLS。',
            children: [
              StudioGroupedRow(
                leading: Icon(LucideIcons.mail, size: 19, color: iconInk),
                title: '启用邮箱验证码服务',
                trailing: V2Switch(
                  value: _smtpEnabled,
                  onChanged: (v) => _saveIdentityEmail(enabled: v),
                ),
              ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.lock, size: 19, color: iconInk),
                title: '启用 SSL / TLS 加密',
                trailing: V2Switch(
                  value: _smtpSsl,
                  onChanged: (v) => _saveIdentityEmail(ssl: v),
                ),
              ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.server, size: 19, color: iconInk),
                title: 'SMTP 服务器与发信配置',
                value: _smtpHost.isEmpty
                    ? '未配置'
                    : '$_smtpHost:$_smtpPort',
                valueMono: _smtpHost.isNotEmpty,
                showChevron: true,
                onTap: () => nav.openFormEditor(
                  c,
                  title: 'SMTP 服务器配置',
                  description: _smtpPassConfigured
                      ? '授权码/密码已保存，密码栏留空则保持不变。'
                      : '请输入邮箱 SMTP 服务器信息及授权码。',
                  saveLabel: loc.t('common.save'),
                  cancelLabel: loc.t('common.cancel'),
                  fields: [
                    StudioFormFieldSpec(
                      key: 'host',
                      label: 'SMTP 主机',
                      initialValue: _smtpHost,
                      hintText: 'smtp.qq.com',
                      monospace: true,
                      autofocus: true,
                    ),
                    StudioFormFieldSpec(
                      key: 'port',
                      label: '端口',
                      initialValue: '$_smtpPort',
                      keyboardType: TextInputType.number,
                      monospace: true,
                    ),
                    StudioFormFieldSpec(
                      key: 'user',
                      label: '登录账号',
                      initialValue: _smtpUser,
                      hintText: 'dice@example.com',
                    ),
                    StudioFormFieldSpec(
                      key: 'pass',
                      label: '密码 / 授权码',
                      hintText: _smtpPassConfigured ? '已保存（留空不修改）' : '输入授权码',
                      isSecret: true,
                    ),
                    StudioFormFieldSpec(
                      key: 'from',
                      label: '发件人地址 (From)',
                      initialValue: _smtpFrom,
                      hintText: 'dice@example.com',
                    ),
                  ],
                  validator: (v) {
                    final port = int.tryParse((v['port'] ?? '').trim());
                    if (port == null || port < 1 || port > 65535) {
                      return '端口需为 1–65535 之间的整数';
                    }
                    return null;
                  },
                  onSave: (v) => _saveIdentityEmail(
                    host: v['host'] ?? '',
                    port: int.tryParse(v['port'] ?? '465') ?? 465,
                    user: v['user'] ?? '',
                    from: v['from'] ?? '',
                    pass: v['pass'] ?? '',
                  ),
                ),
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

    final rngFellBack =
        _randomActive != null && _randomActive != _randomSource;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Runtime & Maintenance (Autostart + Timezone + Random Source + Tray)
        StudioGroupedSection(
          title: l10n.t('settings.sec_runtime_maint'),
          footer: rngFellBack
              ? '当前随机源已回退至 ${_randomSourceLabel(_randomActive!)}，请检查系统熵源或硬件支持。'
              : null,
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.power, size: 19, color: iconInk),
              title: l10n.t('settings.autostart_title'),
              trailing: V2Switch(
                value: _autostart,
                onChanged: (v) async {
                  _bump(() => _autostart = v);
                  await _savePut('/api/system/autostart', {'enabled': v});
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.clock, size: 19, color: iconInk),
              title: l10n.t('settings.timezone_title'),
              value: _formatTimezoneShort(_tzMinutes),
              showChevron: true,
              onTap: _saving || nav == null
                  ? null
                  : () => nav.pushPage(
                        title: l10n.t('settings.timezone_title'),
                        builder: (_) => StudioSettingsChoicePage<int?>(
                          sectionTitle: l10n.t('settings.timezone_title'),
                          selectedValue: _tzMinutes,
                          options: [
                            const StudioChoiceOption<int?>(
                              value: null,
                              label: '跟随系统时区 (自动)',
                              subtitle: '使用核心宿主机默认时区',
                            ),
                            for (final (offset, utc, cities)
                                in _timezoneCatalog)
                              StudioChoiceOption<int?>(
                                value: offset,
                                label: cities,
                                subtitle: utc,
                              ),
                          ],
                          onSelected: (mins) async {
                            _bump(() => _tzMinutes = mins);
                            await _savePut('/api/system/timezone', {
                              'offset_minutes': mins,
                            });
                          },
                        ),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.dices, size: 19, color: iconInk),
              title: '骰子随机源',
              value: _randomSourceLabel(_randomSource),
              showChevron: true,
              onTap: _saving || nav == null
                  ? null
                  : () => nav.pushPage(
                        title: '骰子随机源',
                        builder: (_) => StudioSettingsChoicePage<String>(
                          sectionTitle: '随机数生成引擎',
                          footer:
                              '默认使用操作系统加密安全随机源 (CSPRNG)；若硬件真随机不可用时会自动安全回退。',
                          selectedValue: _randomSource,
                          options: [
                            const StudioChoiceOption<String>(
                              value: 'system',
                              label: '系统安全随机 (CSPRNG)',
                              subtitle: '操作系统原生熵池，兼顾性能与安全（推荐）',
                            ),
                            const StudioChoiceOption<String>(
                              value: 'openssl',
                              label: 'OpenSSL 加密随机',
                              subtitle: '由 OpenSSL RAND_bytes 提供密码学随机数',
                            ),
                            StudioChoiceOption<String>(
                              value: 'hardware',
                              label: _randomHardwareAvail
                                  ? '硬件真随机 (RDSEED)'
                                  : '硬件真随机 (当前环境不可用)',
                              subtitle: '直接读取 CPU 硬件指令熵源',
                            ),
                          ],
                          onSelected: (src) async {
                            if (src == 'hardware' && !_randomHardwareAvail) {
                              _errorToast('当前宿主机不支持硬件 RDSEED 随机源');
                              return;
                            }
                            final res = await _savePut(
                              '/api/system/random-source',
                              {'source': src},
                            );
                            if (res is Map<String, dynamic>) {
                              _bump(() {
                                _randomSource =
                                    res['source']?.toString() ?? src;
                                _randomActive = res['active']?.toString();
                              });
                            } else {
                              _bump(() => _randomSource = src);
                            }
                          },
                        ),
                      ),
            ),
            if (_traySupported)
              StudioGroupedRow(
                leading: Icon(LucideIcons.panelTop, size: 19, color: iconInk),
                title: '系统托盘提示文本',
                value: _trayText.isEmpty ? 'Dice!Next($_trayPort)' : _trayText,
                showChevron: true,
                onTap: _saving || nav == null
                    ? null
                    : () => nav.openFormEditor(
                          context,
                          title: '系统托盘提示文本',
                          description:
                              '留空将显示默认文本 Dice!Next($_trayPort)，最多 48 个字符。',
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'text',
                              label: '托盘提示文本',
                              initialValue: _trayText,
                              hintText: 'Dice!Next',
                              autofocus: true,
                            ),
                          ],
                          onSave: (v) async {
                            final next = (v['text'] ?? '').trim();
                            final res = await _savePut(
                              '/api/system/tray',
                              {'text': next},
                            );
                            _bump(() {
                              _trayText = (res is Map && res['text'] != null)
                                  ? '${res['text']}'
                                  : next;
                            });
                          },
                        ),
              ),
          ],
        ),
        const SizedBox(height: 16),

        // 2. Global Network, Security & Identity Verification
        StudioGroupedSection(
          title: l10n.t('settings.sec_network_security'),
          footer: l10n.t('settings.js_fetch_desc'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
              title: l10n.t('settings.js_fetch_title'),
              trailing: V2Switch(
                value: _jsFetchStrict,
                onChanged: (v) async {
                  _bump(() => _jsFetchStrict = v);
                  await _savePut('/api/system/js-fetch', {'strict': v});
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.shieldAlert, size: 19, color: iconInk),
              title: l10n.t('settings.censor_title'),
              value: _censorEnabled
                  ? '已启用 · ${_censorRules.length} 条'
                  : '未启用',
              showChevron: true,
              onTap: () => _openCensorPage(context, l10n),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.mail, size: 19, color: iconInk),
              title: '身份验证邮箱 (SMTP)',
              value: _smtpEnabled
                  ? (_smtpHost.isEmpty ? '已启用' : _smtpHost)
                  : '未启用',
              showChevron: true,
              onTap: () => _openIdentityEmailPage(context, l10n),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.keyRound, size: 19, color: iconInk),
              title: l10n.t('settings.plugin_verify_title'),
              value: _pluginKey.trim().isEmpty
                  ? l10n.t('common.none')
                  : _pluginKey.trim(),
              valueMono: _pluginKey.trim().isNotEmpty,
              showChevron: true,
              onTap: _saving || nav == null
                  ? null
                  : () => nav.openFormEditor(
                        context,
                        title: l10n.t('settings.plugin_verify_title'),
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'key',
                            label: l10n.t('settings.plugin_verify_title'),
                            initialValue: _pluginKey,
                            monospace: true,
                            autofocus: true,
                          ),
                        ],
                        onSave: (v) async {
                          final next = v['key'] ?? '';
                          _bump(() => _pluginKey = next);
                          await _savePut('/api/system/plugin-verify', {
                            'public_key': next,
                          });
                        },
                      ),
            ),
          ],
        ),
        if (_logMode != null) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: l10n.t('settings.log_title'),
            footer: l10n.t('settings.log_raw_desc'),
            children: [
              StudioGroupedRow(
                leading: Icon(LucideIcons.terminal, size: 19, color: iconInk),
                title: l10n.t('settings.log_level'),
                value: _logMode!.level.toUpperCase(),
                valueMono: true,
                showChevron: true,
                onTap: (_savingLogMode || nav == null)
                    ? null
                    : () => nav.pushPage(
                          title: l10n.t('settings.log_level'),
                          builder: (_) => ListenableBuilder(
                            listenable: _rev,
                            builder: (c, _) => StudioSettingsChoicePage<String>(
                              sectionTitle: l10n.t('settings.log_title'),
                              selectedValue: _logMode?.level ?? 'info',
                              options: const [
                                StudioChoiceOption(
                                  value: 'trace',
                                  label: 'TRACE',
                                ),
                                StudioChoiceOption(
                                  value: 'debug',
                                  label: 'DEBUG',
                                ),
                                StudioChoiceOption(
                                  value: 'info',
                                  label: 'INFO',
                                ),
                                StudioChoiceOption(
                                  value: 'warn',
                                  label: 'WARN',
                                ),
                                StudioChoiceOption(
                                  value: 'error',
                                  label: 'ERROR',
                                ),
                              ],
                              onSelected: (v) => _updateLogMode(level: v),
                            ),
                          ),
                        ),
              ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.fileCode2, size: 19, color: iconInk),
                title: l10n.t('settings.log_raw'),
                trailing: V2Switch(
                  value: _logMode!.raw,
                  onChanged:
                      _savingLogMode ? null : (v) => _updateLogMode(raw: v),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Scoped Bot Feature Settings (`功能设置`):
/// Hosts ALL Dicebot-specific features supporting multi-level Scope overrides
/// (`全局` / `分适配器` / `分账号`):
/// - Master（骰主）
/// - 指令前缀（新增制：每行一个独立前缀 + 添加按钮）
/// - 审批与事件响应（覆盖好友/加群审批、欢迎限流、用户群与公开服务）
/// - 回复与显示（表达式引擎 + 回复行为 + 昵称包裹）
/// - 数据与图片（其他 scoped `/api/system/global` 配置）
class BotFeatureSettingsView extends StatefulWidget {
  const BotFeatureSettingsView({
    super.key,
    this.initialScope,
    this.initialTarget,
  });

  final String? initialScope;
  final String? initialTarget;

  @override
  State<BotFeatureSettingsView> createState() => _BotFeatureSettingsViewState();
}

class _BotFeatureSettingsViewState extends State<BotFeatureSettingsView> {
  final ValueNotifier<int> _revision = ValueNotifier<int>(0);

  // Scope state: global | adapter | account
  String _scope = 'global';
  String _target = '';
  List<BotAdapter> _adapters = const [];

  // Masters & Prefixes (now under Feature Settings!)
  List<Map<String, dynamic>> _masters = const [];
  bool _masterInherit = true;
  String _newMasterPlat = 'onebot_v11';
  List<String> _prefixes = const ['.', '。', '!', '！', '/'];

  // Scoped events (Approval & Event Responses)
  String _friendPolicy = 'manual';
  String _friendKeyword = '';
  String _groupInvitePolicy = 'manual';
  bool _groupRejectBlacklist = true;
  bool _groupRejectNonfriend = false;
  String _groupLeaveKeyword = '';
  String _welcomeDelay = '0';
  String _welcomeCooldown = '0';
  Map<String, dynamic> _eventOverrides = const {};

  // Scoped expression engine
  String _exprMode = 'enhanced';
  List<String> _exprOrder = const ['dicenext', 'onedice', 'dicescript'];
  Map<String, dynamic> _exprOverrides = const {};

  // Scoped globals (includes User Group + Data & Image keys)
  Map<String, dynamic> _globals = const {};
  Map<String, dynamic> _globalOverrides = const {};

  // Reply & Display behavior toggles
  bool _quoteReply = true;
  bool _autoCard = true;
  bool _respondSelf = false;
  bool _rollReasonOff = false;
  bool _forwardLong = false;
  String _forwardThreshold = '1200';
  bool _segEnabled = true;
  String _segLen = '600';
  String _nickPre = '<';
  String _nickSuf = '>';

  // Auto cleanup settings (/api/system/friend-clean)
  int _cleanupDays = 0;
  int _cleanupGroupDays = 0;
  int _cleanupUserRecordDays = 0;
  int _cleanupGroupRecordDays = 0;
  int _cleanupGroupLimit = 20;
  int _cleanupMaxGroupSize = 0;

  bool _loading = true;
  bool _saving = false;

  static const Set<String> _userGroupKeys = {
    'user_group',
    'user_group_enforce',
    'user_group_invite',
  };

  @override
  void initState() {
    super.initState();
    if (widget.initialScope == 'adapter' || widget.initialScope == 'account') {
      _scope = widget.initialScope!;
      _target = widget.initialTarget ?? '';
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  @override
  void dispose() {
    _revision.dispose();
    super.dispose();
  }

  BotAdapter? get _selectedAccount {
    for (final a in _adapters) {
      if (a.id == _target) return a;
    }
    return null;
  }

  String get _scopePlatform {
    if (_scope == 'adapter') return _target;
    if (_scope == 'account') return _selectedAccount?.type ?? '';
    return '';
  }

  String _scopedQuery() {
    final q = <String>['scope=${Uri.encodeQueryComponent(_scope)}'];
    if (_target.isNotEmpty) q.add('target=${Uri.encodeQueryComponent(_target)}');
    if (_scopePlatform.isNotEmpty) {
      q.add('platform=${Uri.encodeQueryComponent(_scopePlatform)}');
    }
    return q.join('&');
  }

  Map<String, dynamic> _scopedBody(Map<String, dynamic> extra) => {
        'scope': _scope,
        if (_target.isNotEmpty) 'target': _target,
        if (_scopePlatform.isNotEmpty) 'platform': _scopePlatform,
        ...extra,
      };

  void _errorToast(Object e) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${l10n.t('common.operation_fail')}: $e'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _loadAll() async {
    if (!mounted) return;
    final app = context.read<AppState>();
    setState(() => _loading = true);
    try {
      final results = await Future.wait<dynamic>([
        app.api.fetchAdapters().catchError((_) => const <BotAdapter>[]),
        app.api.getJson('/api/masters').catchError((_) => const {}),
        app.api.getJson('/api/system/prefixes').catchError((_) => const {}),
        app.api.getJson('/api/system/quote-reply').catchError((_) => const {}),
        app.api.getJson('/api/system/auto-card').catchError((_) => const {}),
        app.api.getJson('/api/system/respond-self').catchError((_) => const {}),
        app.api.getJson('/api/system/roll-reason').catchError((_) => const {}),
        app.api.getJson('/api/system/forward-long').catchError((_) => const {}),
        app.api.getJson('/api/system/reply-segment').catchError((_) => const {}),
        app.api.getJson('/api/system/nick-wrap').catchError((_) => const {}),
        app.api.getJson('/api/system/friend-clean').catchError((_) => const {}),
      ]);
      if (!mounted) return;

      final adapters = results[0] as List<BotAdapter>;
      final mastersData = results[1] is Map<String, dynamic>
          ? results[1] as Map<String, dynamic>
          : const <String, dynamic>{};
      final prefixesData = results[2] is Map<String, dynamic>
          ? results[2] as Map<String, dynamic>
          : const <String, dynamic>{};

      setState(() {
        _adapters = adapters;
        if (_scope == 'adapter' && _target.isEmpty) {
          _target = adapters.isNotEmpty ? adapters.first.type : 'onebot_v11';
        } else if (_scope == 'account' && _target.isEmpty && adapters.isNotEmpty) {
          _target = adapters.first.id;
        }
        final rawMasters = mastersData['items'];
        _masters = rawMasters is List
            ? rawMasters.whereType<Map<String, dynamic>>().toList()
            : const [];
        _masterInherit = mastersData['master_inherit'] != false;

        final pList = prefixesData['prefixes'];
        if (pList is List && pList.isNotEmpty) {
          _prefixes = pList
              .map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toList();
        }

        _quoteReply = (results[3] as Map?)?['enabled'] != false;
        _autoCard = (results[4] as Map?)?['enabled'] != false;
        _respondSelf = (results[5] as Map?)?['enabled'] == true;
        _rollReasonOff = (results[6] as Map?)?['disabled'] == true;
        final fwd = results[7] as Map? ?? const {};
        _forwardLong = fwd['enabled'] == true;
        _forwardThreshold = '${fwd['threshold'] ?? 1200}';
        final seg = results[8] as Map? ?? const {};
        _segEnabled = seg['enabled'] != false;
        _segLen = '${seg['len'] ?? 600}';
        final nick = results[9] as Map? ?? const {};
        _nickPre = '${nick['prefix'] ?? '<'}';
        _nickSuf = '${nick['suffix'] ?? '>'}';
        final clean = results[10] as Map? ?? const {};
        _cleanupDays = (clean['days'] as num?)?.toInt() ?? 0;
        _cleanupGroupDays = (clean['groupDays'] as num?)?.toInt() ?? 0;
        _cleanupUserRecordDays = (clean['userRecordDays'] as num?)?.toInt() ?? 0;
        _cleanupGroupRecordDays =
            (clean['groupRecordDays'] as num?)?.toInt() ?? 0;
        _cleanupGroupLimit = (clean['groupLimit'] as num?)?.toInt() ?? 20;
        _cleanupMaxGroupSize = (clean['maxGroupSize'] as num?)?.toInt() ?? 0;
      });
      await _loadScopedData();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadScopedData() async {
    if (!mounted) return;
    final app = context.read<AppState>();
    if (_scope != 'global' && _target.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    final q = _scopedQuery();
    try {
      final res = await Future.wait<dynamic>([
        app.api.getJson('/api/system/events?$q').catchError((_) => const {}),
        app.api
            .getJson('/api/system/expression-engine?$q')
            .catchError((_) => const {}),
        app.api.getJson('/api/system/global?$q').catchError((_) => const {}),
      ]);
      if (!mounted) return;
      final ev = res[0] is Map<String, dynamic>
          ? res[0] as Map<String, dynamic>
          : const <String, dynamic>{};
      final expr = res[1] is Map<String, dynamic>
          ? res[1] as Map<String, dynamic>
          : const <String, dynamic>{};
      final gl = res[2] is Map<String, dynamic>
          ? res[2] as Map<String, dynamic>
          : const <String, dynamic>{};

      setState(() {
        _friendPolicy = ev['friend_policy']?.toString() ?? 'manual';
        _friendKeyword = ev['friend_keyword']?.toString() ?? '';
        _groupInvitePolicy = ev['group_invite_policy']?.toString() ?? 'manual';
        _groupRejectBlacklist = ev['group_invite_reject_blacklist'] != false;
        _groupRejectNonfriend = ev['group_invite_reject_nonfriend'] == true;
        _groupLeaveKeyword = ev['group_name_keyword_leave']?.toString() ?? '';
        _welcomeDelay = '${ev['welcome_min_delay'] ?? 0}';
        _welcomeCooldown = '${ev['welcome_min_cooldown'] ?? 0}';
        _eventOverrides = ev['overrides'] is Map<String, dynamic>
            ? Map<String, dynamic>.from(ev['overrides'] as Map)
            : const {};

        final exprVals = expr['values'] is Map<String, dynamic>
            ? expr['values'] as Map<String, dynamic>
            : expr;
        _exprMode = exprVals['expression_mode']?.toString() ??
            expr['mode']?.toString() ??
            'enhanced';
        final rawOrder =
            exprVals['expression_order'] ?? expr['order'];
        if (rawOrder is List && rawOrder.isNotEmpty) {
          _exprOrder = rawOrder.map((e) => e.toString()).toList();
        } else {
          _exprOrder = const ['dicenext', 'onedice', 'dicescript'];
        }
        _exprOverrides = expr['overrides'] is Map<String, dynamic>
            ? Map<String, dynamic>.from(expr['overrides'] as Map)
            : const {};

        _globals = gl['values'] is Map<String, dynamic>
            ? Map<String, dynamic>.from(gl['values'] as Map)
            : const {};
        _globalOverrides = gl['overrides'] is Map<String, dynamic>
            ? Map<String, dynamic>.from(gl['overrides'] as Map)
            : const {};
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _bump([VoidCallback? fn]) {
    if (!mounted) return;
    setState(fn ?? () {});
    _revision.value++;
  }

  Future<void> _setScopeAndTarget(String nextScope, String nextTarget) async {
    _bump(() {
      _scope = nextScope;
      _target = nextTarget;
      _loading = true;
    });
    await _loadScopedData();
    if (mounted) _revision.value++;
  }

  Future<void> _savePut(String path, Map<String, dynamic> body) async {
    final app = context.read<AppState>();
    _bump(() => _saving = true);
    try {
      await app.api.putJson(path, body: body);
    } catch (e) {
      _errorToast(e);
    } finally {
      if (mounted) _bump(() => _saving = false);
    }
  }

  Future<void> _saveScopedGlobalValues(Map<String, dynamic> values) async {
    _bump(() => _globals = {..._globals, ...values});
    await _savePut('/api/system/global', _scopedBody({'values': values}));
    await _loadScopedData();
    if (mounted) _revision.value++;
  }

  Future<void> _resetScopedKeys(String endpoint, List<String> keys) async {
    if (_scope == 'global') return;
    await _savePut(endpoint, _scopedBody({'values': const {}, 'clear': keys}));
    await _loadScopedData();
    if (mounted) _revision.value++;
  }

  bool _hasAnyOverride(Map<String, dynamic> map, Iterable<String> keys) {
    if (_scope == 'global') return false;
    return keys.any(map.containsKey);
  }

  Future<void> _addMaster(String plat, String id, {String adapterId = ''}) async {
    final uid = id.trim();
    if (uid.isEmpty) return;
    final app = context.read<AppState>();
    try {
      await app.api.postJson('/api/masters', body: {
        'platform': plat,
        'adapter_id': adapterId,
        'id': uid,
        'master_inherit': _masterInherit,
      });
      _newMasterPlat = plat;
      await _loadAll();
      if (mounted) _revision.value++;
    } catch (e) {
      _errorToast(e);
    }
  }

  Future<void> _deleteMaster(Map<String, dynamic> m) async {
    final app = context.read<AppState>();
    final plat = Uri.encodeComponent(
      (m['platform']?.toString().isNotEmpty == true)
          ? m['platform'].toString()
          : '_',
    );
    final adapterId = Uri.encodeComponent(
      (m['adapter_id']?.toString().isNotEmpty == true)
          ? m['adapter_id'].toString()
          : '_',
    );
    final id = Uri.encodeComponent(m['id']?.toString() ?? '');
    try {
      await app.api.deleteJson('/api/masters/$plat/$adapterId/$id');
      await _loadAll();
      if (mounted) _revision.value++;
    } catch (e) {
      _errorToast(e);
    }
  }

  Future<void> _openAddMasterEditor(
    BuildContext ctx,
    AppLocalizations l10n,
  ) async {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    final initPlat =
        _scopePlatform.isNotEmpty ? _scopePlatform : _newMasterPlat;
    final initAdapter = _scope == 'account' ? _target : '';
    if (nav.isDesktop) {
      final result = await showDialog<(String, String, String)>(
        context: ctx,
        builder: (_) => _AddMasterDialog(
          title: '${l10n.t('common.add')} Master',
          initialPlatform: initPlat,
          initialAdapterId: initAdapter,
          adapters: _adapters,
          cancelLabel: l10n.t('common.cancel'),
          confirmLabel: l10n.t('common.add'),
        ),
      );
      if (result != null) {
        await _addMaster(result.$1, result.$2, adapterId: result.$3);
      }
      return;
    }
    nav.pushPage(
      title: '${l10n.t('common.add')} Master',
      builder: (_) => _AddMasterSubPage(
        initialPlatform: initPlat,
        initialAdapterId: initAdapter,
        adapters: _adapters,
        saveLabel: l10n.t('common.add'),
        onSubmit: (p, id, aid) => _addMaster(p, id, adapterId: aid),
      ),
    );
  }

  Future<void> _savePrefixes(List<String> next) async {
    _bump(() => _prefixes = next);
    await _savePut(
      '/api/system/prefixes',
      _scopedBody({'prefixes': next}),
    );
  }

  String _scopeDisplayValue(AppLocalizations l10n) {
    if (_scope == 'global') return l10n.t('settings.scope_global');
    if (_scope == 'adapter') {
      for (final (code, label) in _scopePlatforms) {
        if (code == _target) return '${l10n.t('settings.scope_adapter')} · $label';
      }
      return '${l10n.t('settings.scope_adapter')} · $_target';
    }
    final acct = _selectedAccount;
    return '${l10n.t('settings.scope_account')} · ${acct?.name ?? _target}';
  }

  void _openScopePickerPage(BuildContext ctx, AppLocalizations l10n) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: l10n.t('settings.scope_title'),
      builder: (pageCtx) => ListenableBuilder(
        listenable: _revision,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final loc = AppLocalizations.of(c);
          final iconInk = tokens.foreground.withValues(alpha: 0.82);

          String activePlatformLabel() {
            if (_scope != 'adapter') return '';
            for (final (code, label) in _scopePlatforms) {
              if (code == _target) return label;
            }
            return _target;
          }

          return StudioGroupedSection(
            title: loc.t('settings.scope_title'),
            footer: _scope == 'global'
                ? null
                : '当前正在编辑「${_scopeDisplayValue(loc)}」的局部覆盖配置；返回后作用域入口将保持红色高亮提示。',
            children: [
              StudioGroupedRow(
                leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
                title: loc.t('settings.scope_global'),
                trailing: _scope == 'global'
                    ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                    : const SizedBox(width: 18),
                onTap: () async {
                  await _setScopeAndTarget('global', '');
                  nav.popPage();
                },
              ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.blocks, size: 19, color: iconInk),
                title: loc.t('settings.scope_adapter'),
                value: activePlatformLabel().isEmpty
                    ? null
                    : activePlatformLabel(),
                tintColor: _scope == 'adapter' ? tokens.destructive : null,
                showChevron: true,
                onTap: () => nav.pushPage(
                  title: loc.t('settings.scope_adapter'),
                  builder: (_) => StudioSettingsChoicePage<String>(
                    sectionTitle: loc.t('settings.scope_adapter'),
                    selectedValue: _scope == 'adapter' ? _target : '',
                    popOnSelect: false,
                    options: [
                      for (final (code, label) in _scopePlatforms)
                        StudioChoiceOption<String>(
                          value: code,
                          label: label,
                          leading: PlatformSvgIcon(platform: code, size: 18),
                        ),
                    ],
                    onSelected: (code) async {
                      await _setScopeAndTarget('adapter', code);
                      nav.popCount(2);
                    },
                  ),
                ),
              ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.bot, size: 19, color: iconInk),
                title: loc.t('settings.scope_account'),
                value: _scope == 'account'
                    ? (_selectedAccount?.name ?? _target)
                    : null,
                tintColor: _scope == 'account' ? tokens.destructive : null,
                showChevron: true,
                onTap: () => nav.pushPage(
                  title: loc.t('settings.scope_account'),
                  builder: (_) => _adapters.isEmpty
                      ? StudioGroupedSection(
                          children: [
                            StudioGroupedRow(title: loc.t('common.none')),
                          ],
                        )
                      : StudioSettingsChoicePage<String>(
                          sectionTitle: loc.t('settings.scope_account'),
                          selectedValue: _scope == 'account' ? _target : '',
                          popOnSelect: false,
                          options: [
                            for (final a in _adapters)
                              StudioChoiceOption<String>(
                                value: a.id,
                                label: a.name,
                                subtitle: platformDisplayName(a.type),
                                leading: PlatformSvgIcon(
                                  platform: a.type,
                                  size: 18,
                                ),
                              ),
                          ],
                          onSelected: (id) async {
                            await _setScopeAndTarget('account', id);
                            nav.popCount(2);
                          },
                        ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openCategorySubPage(
    BuildContext ctx,
    String id,
    String title,
  ) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: title,
      builder: (pageCtx) => ListenableBuilder(
        listenable: _revision,
        builder: (c, _) {
          final l10n = AppLocalizations.of(c);
          final tokens = AppTokens.of(c);
          if (_loading) {
            return const StudioDelayedSpinner();
          }
          return switch (id) {
            'masters' => _buildMastersTab(c, l10n, tokens),
            'prefixes' => _buildPrefixesTab(c, l10n, tokens),
            'approval' => _buildApprovalTab(c, l10n, tokens),
            'event_response' => _buildEventResponseTab(c, l10n, tokens),
            'auto_cleanup' => _buildAutoCleanupTab(c, l10n, tokens),
            'reply' => _buildReplyTab(c, l10n, tokens),
            'data' => _buildDataTab(c, l10n, tokens),
            _ => _buildApprovalTab(c, l10n, tokens),
          };
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final isScopedOverride = _scope != 'global';

    final categories = <(String, IconData, String, String?, bool)>[
      (
        'masters',
        LucideIcons.shield,
        l10n.t('settings.master_title'),
        _masters.isEmpty ? null : '${_masters.length}',
        true,
      ),
      (
        'prefixes',
        LucideIcons.tag,
        l10n.t('settings.prefix_title'),
        _prefixes.join(' '),
        true,
      ),
      (
        'approval',
        LucideIcons.userCheck,
        l10n.t('settings.sec_approval'),
        null,
        false,
      ),
      (
        'event_response',
        LucideIcons.zap,
        l10n.t('settings.sec_event_response'),
        null,
        false,
      ),
      (
        'auto_cleanup',
        LucideIcons.trash2,
        l10n.t('settings.sec_auto_cleanup'),
        null,
        false,
      ),
      (
        'reply',
        LucideIcons.messageSquare,
        l10n.t('settings.sec_reply'),
        null,
        false,
      ),
      (
        'data',
        LucideIcons.database,
        l10n.t('settings.sec_data'),
        null,
        false,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Standalone Scope selector row: persistently highlighted in RED when non-global!
        StudioGroupedSection(
          footer: isScopedOverride
              ? '当前为局部作用域覆盖模式，下方修改仅作用于「${_scopeDisplayValue(l10n)}」。'
              : null,
          children: [
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.layers,
                size: 19,
                color: isScopedOverride ? tokens.destructive : iconInk,
              ),
              title: l10n.t('settings.scope_title'),
              value: _scopeDisplayValue(l10n),
              tintColor: isScopedOverride ? tokens.destructive : null,
              showChevron: true,
              onTap: () => _openScopePickerPage(context, l10n),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Dicebot feature groups as crisp QQ-style grouped menu rows
        StudioGroupedSection(
          title: l10n.t('settings.features_title'),
          children: [
            for (final (id, icon, title, val, mono) in categories)
              StudioGroupedRow(
                leading: Icon(icon, size: 19, color: iconInk),
                title: title,
                value: val,
                valueMono: mono,
                showChevron: true,
                onTap: () => _openCategorySubPage(context, id, title),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildMastersTab(
    BuildContext ctx,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    return StudioGroupedSection(
      title: l10n.t('settings.master_title'),
      footer: l10n.t('settings.master_desc'),
      children: [
        StudioGroupedRow(
          leading: Icon(LucideIcons.shield, size: 19, color: iconInk),
          title: l10n.t('settings.master_inherit'),
          trailing: V2Switch(
            value: _masterInherit,
            onChanged: (v) async {
              _bump(() => _masterInherit = v);
              try {
                await context
                    .read<AppState>()
                    .api
                    .postJson('/api/masters', body: {'master_inherit': v});
              } catch (e) {
                _errorToast(e);
              }
            },
          ),
        ),
        for (final m in _masters)
          StudioGroupedRow(
            title: (m['nickname']?.toString().isNotEmpty == true)
                ? '${m['nickname']} (${m['id']})'
                : (m['id']?.toString() ?? ''),
            subtitle: (m['adapter_id']?.toString().isNotEmpty == true)
                ? '仅作用于账号：${_adapters.where((a) => a.id == m['adapter_id']).map((a) => a.name).firstOrNull ?? m['adapter_id']}'
                : null,
            leading: PlatformSvgIcon(
              platform: m['platform']?.toString(),
              size: 16,
            ),
            trailing: V2Button(
              variant: V2ButtonVariant.ghost,
              size: V2ButtonSize.icon,
              destructiveText: true,
              icon: LucideIcons.trash2,
              onPressed: () => _deleteMaster(m),
            ),
          ),
        StudioGroupedRow(
          leading: Icon(LucideIcons.userPlus, size: 19, color: tokens.primary),
          title: '${l10n.t('common.add')} Master',
          tintColor: tokens.primary,
          showChevron: true,
          onTap: () => _openAddMasterEditor(ctx, l10n),
        ),
      ],
    );
  }

  /// Per-row Command Prefixes editor: each prefix occupies its own clean row
  /// with a delete button, plus an "+ 添加指令前缀" action row at the bottom.
  Widget _buildPrefixesTab(
    BuildContext ctx,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    return StudioGroupedSection(
      title: l10n.t('settings.prefix_title'),
      footer: '机器人响应消息时识别的前缀符号；支持按需逐条新增或移除。',
      children: [
        for (var i = 0; i < _prefixes.length; i++)
          StudioGroupedRow(
            leading: Icon(LucideIcons.tag, size: 18, color: iconInk),
            title: _prefixes[i],
            trailing: _prefixes.length > 1
                ? V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    destructiveText: true,
                    icon: LucideIcons.trash2,
                    onPressed: _saving
                        ? null
                        : () async {
                            final next = List<String>.from(_prefixes)
                              ..removeAt(i);
                            await _savePrefixes(next);
                          },
                  )
                : null,
          ),
        StudioGroupedRow(
          leading: Icon(LucideIcons.plus, size: 19, color: tokens.primary),
          title: l10n.t('settings.add_prefix'),
          titleColor: tokens.primary,
          showChevron: true,
          onTap: _saving || nav == null
              ? null
              : () => nav.openFormEditor(
                    ctx,
                    title: l10n.t('settings.add_prefix'),
                    saveLabel: l10n.t('common.add'),
                    cancelLabel: l10n.t('common.cancel'),
                    fields: [
                      StudioFormFieldSpec(
                        key: 'prefix',
                        label: l10n.t('settings.prefix_title'),
                        hintText: l10n.t('settings.prefix_hint'),
                        monospace: true,
                        autofocus: true,
                      ),
                    ],
                    validator: (v) {
                      final p = v['prefix']?.trim() ?? '';
                      if (p.isEmpty) return l10n.t('settings.prefix_hint');
                      if (_prefixes.contains(p)) return '该指令前缀已存在';
                      return null;
                    },
                    onSave: (v) async {
                      final p = v['prefix']!.trim();
                      if (p.isEmpty || _prefixes.contains(p)) return;
                      await _savePrefixes([..._prefixes, p]);
                    },
                  ),
        ),
      ],
    );
  }

  List<String> _parseKeywordList(String raw) {
    return raw
        .split(RegExp(r'[\r\n,，]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  String _keywordSummary(List<String> items, AppLocalizations l10n) {
    if (items.isEmpty) return l10n.t('common.none');
    if (items.length <= 2) return items.join(' · ');
    return '${items.length} 项';
  }

  void _openKeywordListPage(
    BuildContext ctx, {
    required String title,
    required String footer,
    required String addLabel,
    required String hintText,
    required List<String> Function() readItems,
    required Future<void> Function(List<String> next) onChanged,
  }) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: title,
      builder: (pageCtx) => ListenableBuilder(
        listenable: _revision,
        builder: (c, _) {
          final loc = AppLocalizations.of(c);
          final tok = AppTokens.of(c);
          final iconInk = tok.foreground.withValues(alpha: 0.82);
          final items = readItems();
          return StudioGroupedSection(
            title: title,
            footer: footer,
            children: [
              for (var i = 0; i < items.length; i++)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.tag, size: 18, color: iconInk),
                  title: items[i],
                  trailing: V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    destructiveText: true,
                    icon: LucideIcons.trash2,
                    onPressed: _saving
                        ? null
                        : () async {
                            final next = List<String>.from(items)..removeAt(i);
                            await onChanged(next);
                          },
                  ),
                ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.plus, size: 19, color: tok.primary),
                title: addLabel,
                titleColor: tok.primary,
                showChevron: true,
                onTap: _saving
                    ? null
                    : () => nav.openFormEditor(
                          c,
                          title: addLabel,
                          saveLabel: loc.t('common.add'),
                          cancelLabel: loc.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'kw',
                              label: title,
                              hintText: hintText,
                              autofocus: true,
                            ),
                          ],
                          validator: (v) {
                            final kw = v['kw']?.trim() ?? '';
                            if (kw.isEmpty) return '请输入关键词';
                            if (items.contains(kw)) return '该关键词已存在';
                            return null;
                          },
                          onSave: (v) async {
                            final kw = v['kw']!.trim();
                            if (kw.isEmpty || items.contains(kw)) return;
                            await onChanged([...items, kw]);
                          },
                        ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _saveApprovalEvents() async {
    await _savePut(
      '/api/system/events',
      _scopedBody({
        'values': {
          'friend_policy': _friendPolicy,
          'friend_keyword': _friendKeyword.trim(),
          'group_invite_policy': _groupInvitePolicy,
          'group_invite_reject_blacklist': _groupRejectBlacklist,
          'group_invite_reject_nonfriend': _groupRejectNonfriend,
          'group_name_keyword_leave': _groupLeaveKeyword.trim(),
        },
      }),
    );
    await _loadScopedData();
    if (mounted) _revision.value++;
  }

  Future<void> _saveCleanup({
    int? days,
    int? groupDays,
    int? userRecordDays,
    int? groupRecordDays,
    int? groupLimit,
    int? maxGroupSize,
  }) async {
    final nextDays = days ?? _cleanupDays;
    final nextGroupDays = groupDays ?? _cleanupGroupDays;
    final nextUserRec = userRecordDays ?? _cleanupUserRecordDays;
    final nextGroupRec = groupRecordDays ?? _cleanupGroupRecordDays;
    final nextLimit = groupLimit ?? _cleanupGroupLimit;
    final nextMaxSize = maxGroupSize ?? _cleanupMaxGroupSize;
    _bump(() {
      _cleanupDays = nextDays;
      _cleanupGroupDays = nextGroupDays;
      _cleanupUserRecordDays = nextUserRec;
      _cleanupGroupRecordDays = nextGroupRec;
      _cleanupGroupLimit = nextLimit;
      _cleanupMaxGroupSize = nextMaxSize;
    });
    await _savePut('/api/system/friend-clean', {
      'days': nextDays,
      'groupDays': nextGroupDays,
      'userRecordDays': nextUserRec,
      'groupRecordDays': nextGroupRec,
      'groupLimit': nextLimit,
      'maxGroupSize': nextMaxSize,
    });
  }

  /// 添加审批 (Approvals + per-row keyword lists + Public User Group)
  Widget _buildApprovalTab(
    BuildContext ctx,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    String friendPolicyLabel(String val) => switch (val) {
          'all' || 'auto_accept' => l10n.t('settings.policy_accept'),
          'keyword' => l10n.t('settings.policy_keyword'),
          'whitelist' => '仅白名单',
          'group_used' => '共同群聊成员',
          'nonblacklist' => '非黑名单自动同意',
          'reject' || 'auto_reject' => l10n.t('settings.policy_reject'),
          _ => l10n.t('settings.policy_manual'),
        };

    String groupPolicyLabel(String val) => switch (val) {
          'all' || 'auto_accept' => l10n.t('settings.policy_accept'),
          'whitelist' => '仅白名单',
          'ignore' => '忽略邀请',
          'reject' || 'auto_reject' => l10n.t('settings.policy_reject'),
          _ => l10n.t('settings.policy_manual'),
        };

    final friendKwList = _parseKeywordList(_friendKeyword);
    final groupLeaveKwList = _parseKeywordList(_groupLeaveKeyword);
    final userGroup = _globals['user_group']?.toString() ?? '';
    final userGroupEnforce = _globals['user_group_enforce'] == true;
    final userGroupInvite = _globals['user_group_invite'] == true;
    final hasApprovalOverride = _hasAnyOverride(_eventOverrides, const [
      'friend_policy',
      'friend_keyword',
      'group_invite_policy',
      'group_invite_reject_blacklist',
      'group_invite_reject_nonfriend',
      'group_name_keyword_leave',
    ]);
    final hasUserGroupOverride =
        _hasAnyOverride(_globalOverrides, _userGroupKeys);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: l10n.t('settings.sec_approval'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.userCheck, size: 19, color: iconInk),
              title: l10n.t('settings.friend_policy'),
              value: friendPolicyLabel(_friendPolicy),
              valueColor: _scope != 'global' &&
                      _eventOverrides.containsKey('friend_policy')
                  ? tokens.destructive
                  : null,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: l10n.t('settings.friend_policy'),
                        builder: (_) => StudioSettingsChoicePage<String>(
                          sectionTitle: l10n.t('settings.sec_approval'),
                          selectedValue: _friendPolicy,
                          options: [
                            for (final p in const [
                              'manual',
                              'all',
                              'keyword',
                              'whitelist',
                              'group_used',
                              'nonblacklist',
                              'reject',
                            ])
                              StudioChoiceOption<String>(
                                value: p,
                                label: friendPolicyLabel(p),
                              ),
                          ],
                          onSelected: (v) async {
                            _bump(() => _friendPolicy = v);
                            await _saveApprovalEvents();
                          },
                        ),
                      ),
            ),
            if (_friendPolicy == 'keyword')
              StudioGroupedRow(
                leading: Icon(LucideIcons.keyRound, size: 19, color: iconInk),
                title: '好友校验关键词',
                value: _keywordSummary(friendKwList, l10n),
                showChevron: true,
                onTap: () => _openKeywordListPage(
                  ctx,
                  title: '好友校验关键词',
                  footer: '好友验证消息包含任一关键词时自动通过；支持逐条新增或移除。',
                  addLabel: '添加校验关键词',
                  hintText: '例如：跑团、TRPG、骰娘',
                  readItems: () => _parseKeywordList(_friendKeyword),
                  onChanged: (next) async {
                    _bump(() => _friendKeyword = next.join(','));
                    await _saveApprovalEvents();
                  },
                ),
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.users, size: 19, color: iconInk),
              title: l10n.t('settings.group_invite_policy'),
              value: groupPolicyLabel(_groupInvitePolicy),
              valueColor: _scope != 'global' &&
                      _eventOverrides.containsKey('group_invite_policy')
                  ? tokens.destructive
                  : null,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: l10n.t('settings.group_invite_policy'),
                        builder: (_) => StudioSettingsChoicePage<String>(
                          sectionTitle: l10n.t('settings.sec_approval'),
                          selectedValue: _groupInvitePolicy,
                          options: [
                            for (final p in const [
                              'manual',
                              'all',
                              'whitelist',
                              'ignore',
                              'reject',
                            ])
                              StudioChoiceOption<String>(
                                value: p,
                                label: groupPolicyLabel(p),
                              ),
                          ],
                          onSelected: (v) async {
                            _bump(() => _groupInvitePolicy = v);
                            await _saveApprovalEvents();
                          },
                        ),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.ban, size: 19, color: iconInk),
              title: l10n.t('settings.group_reject_blacklist'),
              trailing: V2Switch(
                value: _groupRejectBlacklist,
                onChanged: (v) async {
                  _bump(() => _groupRejectBlacklist = v);
                  await _saveApprovalEvents();
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.userX, size: 19, color: iconInk),
              title: l10n.t('settings.group_reject_nonfriend'),
              trailing: V2Switch(
                value: _groupRejectNonfriend,
                onChanged: (v) async {
                  _bump(() => _groupRejectNonfriend = v);
                  await _saveApprovalEvents();
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.logOut, size: 19, color: iconInk),
              title: '群名触发关键词退群',
              value: _keywordSummary(groupLeaveKwList, l10n),
              showChevron: true,
              onTap: () => _openKeywordListPage(
                ctx,
                title: '群名触发关键词退群',
                footer: '入群后若群名称命中以下任一关键词将自动退出；支持逐条新增或移除。',
                addLabel: '添加退群关键词',
                hintText: '例如：广告、推广',
                readItems: () => _parseKeywordList(_groupLeaveKeyword),
                onChanged: (next) async {
                  _bump(() => _groupLeaveKeyword = next.join(','));
                  await _saveApprovalEvents();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Public Service / User Group
        StudioGroupedSection(
          title: '公开服务与用户群',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.usersRound, size: 19, color: iconInk),
              title: '用户群号',
              value: userGroup.isEmpty ? l10n.t('common.none') : userGroup,
              valueMono: userGroup.isNotEmpty,
              showChevron: true,
              onTap: _saving || nav == null
                  ? null
                  : () => nav.openFormEditor(
                        ctx,
                        title: '用户群号',
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'group',
                            label: '用户群号',
                            initialValue: userGroup,
                            monospace: true,
                            autofocus: true,
                          ),
                        ],
                        onSave: (v) => _saveScopedGlobalValues({
                          'user_group': (v['group'] ?? '').trim(),
                        }),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.shieldCheck, size: 19, color: iconInk),
              title: '强制要求加入用户群',
              trailing: V2Switch(
                value: userGroupEnforce,
                onChanged: (v) =>
                    _saveScopedGlobalValues({'user_group_enforce': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.userPlus, size: 19, color: iconInk),
              title: '加好友后自动邀请加入用户群',
              trailing: V2Switch(
                value: userGroupInvite,
                onChanged: (v) =>
                    _saveScopedGlobalValues({'user_group_invite': v}),
              ),
            ),
            if (hasUserGroupOverride)
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.rotateCcw,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: '重置用户群局部覆盖（恢复继承全局）',
                destructive: true,
                onTap: () => _resetScopedKeys(
                  '/api/system/global',
                  _userGroupKeys.toList(),
                ),
              ),
          ],
        ),
        if (hasApprovalOverride) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.rotateCcw,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: '重置添加审批局部覆盖（恢复继承全局）',
                destructive: true,
                onTap: () => _resetScopedKeys('/api/system/events', const [
                  'friend_policy',
                  'friend_keyword',
                  'group_invite_policy',
                  'group_invite_reject_blacklist',
                  'group_invite_reject_nonfriend',
                  'group_name_keyword_leave',
                ]),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// 事件响应 (Original WebUI V2 Event Response 9 toggles + Welcome Minimums)
  Widget _buildEventResponseTab(
    BuildContext ctx,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    bool gBool(String key, {bool defaultVal = false}) {
      if (!_globals.containsKey(key)) return defaultVal;
      return _globals[key] == true;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: '入群与好友事件',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.userPlus, size: 19, color: iconInk),
              title: '响应加群请求',
              trailing: V2Switch(
                value: gBool('listen_group_request', defaultVal: true),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'listen_group_request': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.sparkles, size: 19, color: iconInk),
              title: '响应入群反馈（欢迎词）',
              trailing: V2Switch(
                value: gBool('listen_group_add', defaultVal: true),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'listen_group_add': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.userCheck, size: 19, color: iconInk),
              title: '响应好友请求',
              trailing: V2Switch(
                value: gBool('listen_friend_request', defaultVal: true),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'listen_friend_request': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.heartHandshake, size: 19, color: iconInk),
              title: '响应好友添加反馈',
              trailing: V2Switch(
                value: gBool('listen_friend_add', defaultVal: true),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'listen_friend_add': v}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: '风控与异常惩罚',
          footer:
              '被踢 / 被禁言惩罚默认关闭，仅针对明确操作者生效；骰主、白名单与高信任用户自动豁免。连带拉黑邀请人需同时开启对应主开关。',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.logOut, size: 19, color: iconInk),
              title: '检测到黑名单用户时自动退群',
              trailing: V2Switch(
                value: gBool('leave_black_qq'),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'leave_black_qq': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.shieldAlert, size: 19, color: iconInk),
              title: '被踢时自动拉黑操作者',
              trailing: V2Switch(
                value: gBool('listen_group_kick'),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'listen_group_kick': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.ban, size: 19, color: iconInk),
              title: '被禁言时自动拉黑操作者并退群',
              trailing: V2Switch(
                value: gBool('listen_group_ban'),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'listen_group_ban': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.userMinus, size: 19, color: iconInk),
              title: '被踢时连带拉黑邀请人',
              trailing: V2Switch(
                value: gBool('kicked_ban_inviter'),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'kicked_ban_inviter': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.userX, size: 19, color: iconInk),
              title: '被禁言时连带拉黑邀请人',
              trailing: V2Switch(
                value: gBool('banned_ban_inviter'),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'banned_ban_inviter': v}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Welcome Delay / Cooldown Minimums
        StudioGroupedSection(
          title: l10n.t('settings.welcome_min_title'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.timer, size: 19, color: iconInk),
              title: l10n.t('settings.welcome_min_delay'),
              value: '$_welcomeDelay s',
              valueMono: true,
              showChevron: true,
              onTap: _saving || nav == null
                  ? null
                  : () => nav.openFormEditor(
                        ctx,
                        title: l10n.t('settings.welcome_min_delay'),
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'delay',
                            label: l10n.t('settings.welcome_min_delay'),
                            initialValue: _welcomeDelay,
                            keyboardType: TextInputType.number,
                            monospace: true,
                            autofocus: true,
                          ),
                        ],
                        onSave: (v) async {
                          final next = v['delay'] ?? '0';
                          _bump(() => _welcomeDelay = next);
                          await _savePut(
                            '/api/system/events',
                            _scopedBody({
                              'values': {
                                'welcome_min_delay': int.tryParse(next) ?? 0,
                                'welcome_min_cooldown':
                                    int.tryParse(_welcomeCooldown) ?? 0,
                              },
                            }),
                          );
                        },
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.hourglass, size: 19, color: iconInk),
              title: l10n.t('settings.welcome_min_cooldown'),
              value: '$_welcomeCooldown s',
              valueMono: true,
              showChevron: true,
              onTap: _saving || nav == null
                  ? null
                  : () => nav.openFormEditor(
                        ctx,
                        title: l10n.t('settings.welcome_min_cooldown'),
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'cooldown',
                            label: l10n.t('settings.welcome_min_cooldown'),
                            initialValue: _welcomeCooldown,
                            keyboardType: TextInputType.number,
                            monospace: true,
                            autofocus: true,
                          ),
                        ],
                        onSave: (v) async {
                          final next = v['cooldown'] ?? '0';
                          _bump(() => _welcomeCooldown = next);
                          await _savePut(
                            '/api/system/events',
                            _scopedBody({
                              'values': {
                                'welcome_min_delay':
                                    int.tryParse(_welcomeDelay) ?? 0,
                                'welcome_min_cooldown': int.tryParse(next) ?? 0,
                              },
                            }),
                          );
                        },
                      ),
            ),
          ],
        ),
      ],
    );
  }

  /// 自动清理 (Original WebUI V2 Automatic friend, group and local record cleanup)
  Widget _buildAutoCleanupTab(
    BuildContext ctx,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    String fmtDays(int n) => n <= 0 ? '不清理 (0)' : '$n 天';
    String fmtCount(int n, {String zeroLabel = '不限制 (0)', String unit = ''}) =>
        n <= 0 ? zeroLabel : '$n$unit';

    void editIntField({
      required String title,
      required String desc,
      required int current,
      required int max,
      required Future<void> Function(int v) onCommit,
    }) {
      if (_saving || nav == null) return;
      nav.openFormEditor(
        ctx,
        title: title,
        description: desc,
        saveLabel: l10n.t('common.save'),
        cancelLabel: l10n.t('common.cancel'),
        fields: [
          StudioFormFieldSpec(
            key: 'val',
            label: title,
            initialValue: '$current',
            keyboardType: TextInputType.number,
            monospace: true,
            autofocus: true,
          ),
        ],
        validator: (v) {
          final parsed = int.tryParse((v['val'] ?? '').trim());
          if (parsed == null || parsed < 0 || parsed > max) {
            return '请输入 0–$max 之间的整数';
          }
          return null;
        },
        onSave: (v) async {
          final parsed = int.tryParse((v['val'] ?? '').trim()) ?? 0;
          await onCommit(parsed);
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: '本地记录清理',
          footer: '仅清理本地数据库中的不活跃好友/群聊基础记录，不影响人物卡与跑团日志；填 0 表示永久保留。',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.clock, size: 19, color: iconInk),
              title: '不活跃玩家记录保留',
              value: fmtDays(_cleanupUserRecordDays),
              showChevron: true,
              onTap: () => editIntField(
                title: '不活跃玩家记录保留（天）',
                desc: '超过指定天数未互动的玩家基础记录将被自动清理；填 0 表示永久保留。',
                current: _cleanupUserRecordDays,
                max: 3650,
                onCommit: (v) => _saveCleanup(userRecordDays: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.database, size: 19, color: iconInk),
              title: '不活跃群聊记录保留',
              value: fmtDays(_cleanupGroupRecordDays),
              showChevron: true,
              onTap: () => editIntField(
                title: '不活跃群聊记录保留（天）',
                desc: '超过指定天数未互动的群聊基础记录将被自动清理；填 0 表示永久保留。',
                current: _cleanupGroupRecordDays,
                max: 3650,
                onCommit: (v) => _saveCleanup(groupRecordDays: v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: '平台自动清理好友与群聊',
          footer: '按周期自动删除长期不活跃好友或退出长期不活跃群聊；填 0 表示关闭对应清理。白名单、骰主与免清群自动豁免。',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.userMinus, size: 19, color: iconInk),
              title: '自动删除不活跃好友',
              value: fmtDays(_cleanupDays),
              showChevron: true,
              onTap: () => editIntField(
                title: '自动删除不活跃好友（天）',
                desc: '超过指定天数无互动的好友将被自动删除；填 0 表示不自动删好友。',
                current: _cleanupDays,
                max: 3650,
                onCommit: (v) => _saveCleanup(days: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.logOut, size: 19, color: iconInk),
              title: '自动退出不活跃群聊',
              value: fmtDays(_cleanupGroupDays),
              showChevron: true,
              onTap: () => editIntField(
                title: '自动退出不活跃群聊（天）',
                desc: '超过指定天数无指令互动的群聊将被自动退出；填 0 表示不自动退群。',
                current: _cleanupGroupDays,
                max: 3650,
                onCommit: (v) => _saveCleanup(groupDays: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.users, size: 19, color: iconInk),
              title: '大群免退人数阈值',
              value: fmtCount(_cleanupMaxGroupSize, unit: ' 人'),
              showChevron: true,
              onTap: () => editIntField(
                title: '大群免退人数阈值',
                desc: '群成员人数达到或超过该数值时不自动退群；填 0 表示不按人数豁免。',
                current: _cleanupMaxGroupSize,
                max: 1000000,
                onCommit: (v) => _saveCleanup(maxGroupSize: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.gauge, size: 19, color: iconInk),
              title: '单次最多清理群数',
              value: fmtCount(
                _cleanupGroupLimit,
                zeroLabel: '不限制 (0)',
                unit: ' 个',
              ),
              showChevron: true,
              onTap: () => editIntField(
                title: '单次最多清理群数',
                desc: '单轮后台任务最多自动退出的群聊数量上限（0–10000），避免短时间批量退群触发平台风控。',
                current: _cleanupGroupLimit,
                max: 10000,
                onCommit: (v) => _saveCleanup(groupLimit: v),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildReplyTab(
    BuildContext ctx,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    const exprModes = [
      ('enhanced', '增强模式 (Enhanced)'),
      ('compatible', '兼容模式 (Compatible)'),
      ('original', '原版模式 (Original)'),
      ('custom', '自定义引擎顺序 (Custom)'),
    ];
    String exprLabel(String m) {
      for (final (k, v) in exprModes) {
        if (k == m) return v;
      }
      return m;
    }

    const msgFormats = [
      ('traditional', '传统纯文本'),
      ('standard', '标准现代排版'),
      ('visual', '视觉增强卡片'),
    ];
    final currentFmt = _globals['message_format']?.toString() ?? 'standard';
    String msgFmtLabel(String m) {
      for (final (k, v) in msgFormats) {
        if (k == m) return v;
      }
      return m;
    }

    bool gBool(String key, {bool def = false}) =>
        _globals.containsKey(key) ? _globals[key] == true : def;

    final botMsg = (_globals['bot_msg'] ?? '').toString();
    final botHeader = (_globals['bot_header'] ?? '').toString();
    final snBanner = gBool('qq_sn_banner');
    final deckHideUnderscore = gBool('deck_hide_underscore');
    final apiEnabled = gBool('api_enabled');
    final apiTimeout = '${_globals['api_timeout'] ?? 10}';
    final directBind = gBool('allow_official_direct_bind');

    const responseSwitchDefs = <(String, String, String)>[
      ('silent_global', '全局静默模式', '除 Master 外不响应任何普通指令'),
      ('disabled_jrrp', '禁用 .jrrp 今日人品', ''),
      ('disabled_me', '禁用 .me 动作指令', ''),
      ('disabled_deck', '禁用 .deck 牌堆列表', ''),
      ('disabled_draw', '禁用 .draw 抽牌指令', ''),
      ('disabled_send', '禁用 .send 留言功能', ''),
      ('disabled_help', '禁用 .help 帮助指令', ''),
      ('listen_at_when_off', '退群/关闭时仍响应 @ 唤醒', ''),
    ];
    final activeSwitchCount =
        responseSwitchDefs.where((d) => gBool(d.$1)).length;

    Future<void> saveExpr(String mode, List<String> order) async {
      _bump(() {
        _exprMode = mode;
        _exprOrder = order;
      });
      await _savePut(
        '/api/system/expression-engine',
        _scopedBody({
          'values': {
            'expression_mode': mode,
            'expression_order': order,
          },
        }),
      );
      await _loadScopedData();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Expression Engine & Core Reply Format
        StudioGroupedSection(
          title: '表达式引擎与消息格式',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.cpu, size: 19, color: iconInk),
              title: l10n.t('settings.expression_title'),
              value: exprLabel(_exprMode),
              valueColor: _hasAnyOverride(_exprOverrides, const [
                'expression_mode',
                'expression_order',
              ])
                  ? tokens.destructive
                  : null,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: l10n.t('settings.expression_title'),
                        builder: (_) => ListenableBuilder(
                          listenable: _revision,
                          builder: (c, _) {
                            final tok = AppTokens.of(c);
                            const allEngines = [
                              ('dicenext', 'Dice!Next 引擎'),
                              ('onedice', 'OneDice 兼容引擎'),
                              ('dicescript', 'DiceScript 引擎'),
                            ];
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                StudioGroupedSection(
                                  title: '解析模式',
                                  children: [
                                    for (final (k, v) in exprModes)
                                      StudioGroupedRow(
                                        title: v,
                                        trailing: _exprMode == k
                                            ? Icon(
                                                LucideIcons.check,
                                                size: 18,
                                                color: tok.primary,
                                              )
                                            : const SizedBox(width: 18),
                                        onTap: () => saveExpr(k, _exprOrder),
                                      ),
                                  ],
                                ),
                                if (_exprMode == 'custom') ...[
                                  const SizedBox(height: 16),
                                  StudioGroupedSection(
                                    title: '自定义引擎优先级（点击调整顺序）',
                                    footer: '按从上到下顺序依次尝试解析掷骰表达式。',
                                    children: [
                                      for (var i = 0; i < _exprOrder.length; i++)
                                        StudioGroupedRow(
                                          title: allEngines
                                                  .where(
                                                    (e) =>
                                                        e.$1 == _exprOrder[i],
                                                  )
                                                  .map((e) => e.$2)
                                                  .firstOrNull ??
                                              _exprOrder[i],
                                          trailing: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (i > 0)
                                                V2Button(
                                                  variant:
                                                      V2ButtonVariant.ghost,
                                                  size: V2ButtonSize.icon,
                                                  icon: LucideIcons.arrowUp,
                                                  onPressed: () {
                                                    final next =
                                                        List<String>.from(
                                                      _exprOrder,
                                                    );
                                                    final tmp = next[i - 1];
                                                    next[i - 1] = next[i];
                                                    next[i] = tmp;
                                                    saveExpr('custom', next);
                                                  },
                                                ),
                                              if (i < _exprOrder.length - 1)
                                                V2Button(
                                                  variant:
                                                      V2ButtonVariant.ghost,
                                                  size: V2ButtonSize.icon,
                                                  icon: LucideIcons.arrowDown,
                                                  onPressed: () {
                                                    final next =
                                                        List<String>.from(
                                                      _exprOrder,
                                                    );
                                                    final tmp = next[i + 1];
                                                    next[i + 1] = next[i];
                                                    next[i] = tmp;
                                                    saveExpr('custom', next);
                                                  },
                                                ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                                if (_hasAnyOverride(_exprOverrides, const [
                                  'expression_mode',
                                  'expression_order',
                                ])) ...[
                                  const SizedBox(height: 16),
                                  StudioGroupedSection(
                                    children: [
                                      StudioGroupedRow(
                                        leading: Icon(
                                          LucideIcons.rotateCcw,
                                          size: 18,
                                          color: tok.destructive,
                                        ),
                                        title: '恢复继承全局表达式引擎',
                                        destructive: true,
                                        onTap: () => _resetScopedKeys(
                                          '/api/system/expression-engine',
                                          const [
                                            'expression_mode',
                                            'expression_order',
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.layoutTemplate, size: 19, color: iconInk),
              title: '消息排版格式',
              value: msgFmtLabel(currentFmt),
              valueColor: _hasAnyOverride(_globalOverrides, ['message_format'])
                  ? tokens.destructive
                  : null,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: '消息排版格式',
                        builder: (_) => StudioSettingsChoicePage<String>(
                          sectionTitle: '默认回复消息风格',
                          selectedValue: currentFmt,
                          options: [
                            for (final (k, v) in msgFormats)
                              StudioChoiceOption<String>(value: k, label: v),
                          ],
                          onSelected: (chosen) => _saveScopedGlobalValues({
                            'message_format': chosen,
                          }),
                        ),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.bot, size: 19, color: iconInk),
              title: '.bot 说明文案与抬头',
              value: botMsg.isEmpty ? '默认文案' : botMsg,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.openFormEditor(
                        ctx,
                        title: '.bot 说明文案',
                        description: '群内发送 .bot 时展示的骰娘介绍与可选头部标识。',
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'bot_header',
                            label: '抬头标识（可选）',
                            initialValue: botHeader,
                            hintText: '留空使用默认版本信息',
                          ),
                          StudioFormFieldSpec(
                            key: 'bot_msg',
                            label: '.bot 介绍内容',
                            initialValue: botMsg,
                            maxLines: 4,
                            autofocus: true,
                          ),
                        ],
                        onSave: (v) => _saveScopedGlobalValues({
                          'bot_header': (v['bot_header'] ?? '').trim(),
                          'bot_msg': (v['bot_msg'] ?? '').trim(),
                        }),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.code, size: 19, color: iconInk),
              title: '昵称包裹符号',
              value: '$_nickPre 昵称 $_nickSuf',
              valueMono: true,
              showChevron: true,
              onTap: _saving || nav == null
                  ? null
                  : () => nav.openFormEditor(
                        ctx,
                        title: '昵称包裹符号',
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'prefix',
                            label: '前缀符号',
                            initialValue: _nickPre,
                            autofocus: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'suffix',
                            label: '后缀符号',
                            initialValue: _nickSuf,
                          ),
                        ],
                        onSave: (v) async {
                          _bump(() {
                            _nickPre = v['prefix'] ?? '';
                            _nickSuf = v['suffix'] ?? '';
                          });
                          await _savePut('/api/system/nick-wrap', {
                            'prefix': _nickPre,
                            'suffix': _nickSuf,
                          });
                        },
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.creditCard, size: 19, color: iconInk),
              title: 'QQ 状态栏名片 Banner',
              value: snBanner ? '已开启' : '未开启',
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: 'QQ 状态栏名片 Banner',
                        builder: (_) => ListenableBuilder(
                          listenable: _revision,
                          builder: (c, _) {
                            final curOn = gBool('qq_sn_banner');
                            final curColor =
                                (_globals['qq_sn_color'] ?? '#5865F2')
                                    .toString();
                            final curTpl =
                                (_globals['qq_sn_template'] ?? '').toString();
                            return StudioGroupedSection(
                              title: '状态栏横幅渲染',
                              footer: '开启 .sn 状态横幅后可在掷骰消息附带人物 HP/SAN 状态卡片。',
                              children: [
                                StudioGroupedRow(
                                  title: '启用状态栏 Banner',
                                  trailing: V2Switch(
                                    value: curOn,
                                    onChanged: (v) => _saveScopedGlobalValues({
                                      'qq_sn_banner': v,
                                    }),
                                  ),
                                ),
                                StudioGroupedRow(
                                  title: '主题色与模板',
                                  value: curColor,
                                  valueMono: true,
                                  showChevron: true,
                                  onTap: () => nav.openFormEditor(
                                    c,
                                    title: '状态栏样式设置',
                                    saveLabel: l10n.t('common.save'),
                                    cancelLabel: l10n.t('common.cancel'),
                                    fields: [
                                      StudioFormFieldSpec(
                                        key: 'color',
                                        label: '主题强调色 (Hex)',
                                        initialValue: curColor,
                                        hintText: '#5865F2',
                                        monospace: true,
                                      ),
                                      StudioFormFieldSpec(
                                        key: 'tpl',
                                        label: '状态条模板',
                                        initialValue: curTpl,
                                        hintText:
                                            '{name} HP:{hp}/{hpmax} SAN:{san}',
                                        maxLines: 2,
                                      ),
                                    ],
                                    onSave: (v) => _saveScopedGlobalValues({
                                      'qq_sn_color':
                                          (v['color'] ?? '#5865F2').trim(),
                                      'qq_sn_template':
                                          (v['tpl'] ?? '').trim(),
                                    }),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // 2. Reply Behavior & Long-Message Controls
        StudioGroupedSection(
          title: '回复行为与长消息处理',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.reply, size: 19, color: iconInk),
              title: l10n.t('settings.quote_reply_title'),
              trailing: V2Switch(
                value: _quoteReply,
                onChanged: (v) async {
                  _bump(() => _quoteReply = v);
                  await _savePut('/api/system/quote-reply', {'enabled': v});
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.idCard, size: 19, color: iconInk),
              title: l10n.t('settings.auto_card_title'),
              trailing: V2Switch(
                value: _autoCard,
                onChanged: (v) async {
                  _bump(() => _autoCard = v);
                  await _savePut('/api/system/auto-card', {'enabled': v});
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.repeat, size: 19, color: iconInk),
              title: l10n.t('settings.respond_self_title'),
              trailing: V2Switch(
                value: _respondSelf,
                onChanged: (v) async {
                  _bump(() => _respondSelf = v);
                  await _savePut('/api/system/respond-self', {'enabled': v});
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.eyeOff, size: 19, color: iconInk),
              title: l10n.t('settings.roll_reason_off_title'),
              trailing: V2Switch(
                value: _rollReasonOff,
                onChanged: (v) async {
                  _bump(() => _rollReasonOff = v);
                  await _savePut('/api/system/roll-reason', {'disabled': v});
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.forward, size: 19, color: iconInk),
              title: l10n.t('settings.forward_long_title'),
              trailing: V2Switch(
                value: _forwardLong,
                onChanged: (v) async {
                  _bump(() => _forwardLong = v);
                  await _savePut('/api/system/forward-long', {
                    'enabled': v,
                    'threshold': int.tryParse(_forwardThreshold) ?? 1200,
                  });
                },
              ),
            ),
            if (_forwardLong)
              StudioGroupedRow(
                leading: Icon(LucideIcons.ruler, size: 19, color: iconInk),
                title: '长消息转发触发字数阈值',
                value: '$_forwardThreshold 字',
                valueMono: true,
                showChevron: true,
                onTap: _saving || nav == null
                    ? null
                    : () => nav.openFormEditor(
                          ctx,
                          title: '长消息转发阈值',
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'threshold',
                              label: '字数阈值',
                              initialValue: _forwardThreshold,
                              keyboardType: TextInputType.number,
                              monospace: true,
                              autofocus: true,
                            ),
                          ],
                          onSave: (v) async {
                            final n = int.tryParse(v['threshold'] ?? '') ?? 1200;
                            _bump(() => _forwardThreshold = '$n');
                            await _savePut('/api/system/forward-long', {
                              'enabled': _forwardLong,
                              'threshold': n,
                            });
                          },
                        ),
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.scissors, size: 19, color: iconInk),
              title: l10n.t('settings.reply_segment_title'),
              trailing: V2Switch(
                value: _segEnabled,
                onChanged: (v) async {
                  _bump(() => _segEnabled = v);
                  await _savePut('/api/system/reply-segment', {
                    'enabled': v,
                    'len': int.tryParse(_segLen) ?? 600,
                  });
                },
              ),
            ),
            if (_segEnabled)
              StudioGroupedRow(
                leading: Icon(LucideIcons.alignLeft, size: 19, color: iconInk),
                title: '单段最大回复长度',
                value: '$_segLen 字',
                valueMono: true,
                showChevron: true,
                onTap: _saving || nav == null
                    ? null
                    : () => nav.openFormEditor(
                          ctx,
                          title: '分段发送长度',
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'len',
                              label: '单段最大字数',
                              initialValue: _segLen,
                              keyboardType: TextInputType.number,
                              monospace: true,
                              autofocus: true,
                            ),
                          ],
                          onSave: (v) async {
                            final n = int.tryParse(v['len'] ?? '') ?? 600;
                            _bump(() => _segLen = '$n');
                            await _savePut('/api/system/reply-segment', {
                              'enabled': _segEnabled,
                              'len': n,
                            });
                          },
                        ),
              ),
          ],
        ),
        const SizedBox(height: 16),

        // 3. Command Switches, Deck Display, External API & Identity Binding
        StudioGroupedSection(
          title: '指令开关与扩展能力',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.toggleRight, size: 19, color: iconInk),
              title: '内置指令响应开关',
              value: activeSwitchCount > 0
                  ? '已开启 $activeSwitchCount 项限制'
                  : '全部默认',
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: '内置指令响应开关',
                        builder: (_) => ListenableBuilder(
                          listenable: _revision,
                          builder: (c, _) => StudioGroupedSection(
                            title: '功能静默与禁用开关',
                            children: [
                              for (final (key, label, sub)
                                  in responseSwitchDefs)
                                StudioGroupedRow(
                                  title: label,
                                  subtitle: sub.isEmpty ? null : sub,
                                  trailing: V2Switch(
                                    value: gBool(key),
                                    onChanged: (v) =>
                                        _saveScopedGlobalValues({key: v}),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.layers, size: 19, color: iconInk),
              title: '隐藏牌堆 _ 元数据键',
              trailing: V2Switch(
                value: deckHideUnderscore,
                onChanged: (v) =>
                    _saveScopedGlobalValues({'deck_hide_underscore': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.webhook, size: 19, color: iconInk),
              title: '启用 {api:URL} 外部请求',
              trailing: V2Switch(
                value: apiEnabled,
                onChanged: (v) => _saveScopedGlobalValues({'api_enabled': v}),
              ),
            ),
            if (apiEnabled)
              StudioGroupedRow(
                leading: Icon(LucideIcons.timer, size: 19, color: iconInk),
                title: '外部 API 请求超时',
                value: '${apiTimeout}s',
                valueMono: true,
                showChevron: true,
                onTap: nav == null
                    ? null
                    : () => nav.openFormEditor(
                          ctx,
                          title: '外部请求超时（秒）',
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'timeout',
                              label: '超时秒数 (1–30)',
                              initialValue: apiTimeout,
                              keyboardType: TextInputType.number,
                              monospace: true,
                              autofocus: true,
                            ),
                          ],
                          validator: (v) {
                            final n = int.tryParse((v['timeout'] ?? '').trim());
                            if (n == null || n < 1 || n > 30) {
                              return '请输入 1–30 之间的整数';
                            }
                            return null;
                          },
                          onSave: (v) => _saveScopedGlobalValues({
                            'api_timeout':
                                int.tryParse(v['timeout'] ?? '10') ?? 10,
                          }),
                        ),
              ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.shieldAlert,
                size: 19,
                color: directBind ? tokens.destructive : iconInk,
              ),
              title: '允许 QQ 官方群号直绑（高风险）',
              trailing: V2Switch(
                value: directBind,
                onChanged: (v) async {
                  if (v) {
                    final confirm = await showDialog<bool>(
                      context: ctx,
                      builder: (dCtx) => Dialog(
                        backgroundColor: tokens.card,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: tokens.hairline),
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 400),
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  '高风险安全提示',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.destructive,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  '开启后允许未核验的 QQ 官方群号直接绑定真实 QQ 群，存在被冒认群号导致群数据错误合并的风险。确定开启吗？',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.5,
                                    color: tokens.mutedForeground,
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    V2Button(
                                      variant: V2ButtonVariant.ghost,
                                      size: V2ButtonSize.md,
                                      label: '取消',
                                      onPressed: () =>
                                          Navigator.of(dCtx).pop(false),
                                    ),
                                    const SizedBox(width: 8),
                                    V2Button(
                                      variant: V2ButtonVariant.destructive,
                                      size: V2ButtonSize.md,
                                      label: '确认开启',
                                      onPressed: () =>
                                          Navigator.of(dCtx).pop(true),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                    if (confirm != true) return;
                  }
                  await _saveScopedGlobalValues({
                    'allow_official_direct_bind': v,
                  });
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDataTab(
    BuildContext ctx,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    final saveLogImages = _globals['save_log_images'] == true;
    final imgSend = _globals['image_send'] is Map
        ? Map<String, dynamic>.from(_globals['image_send'] as Map)
        : <String, dynamic>{};
    final imgSendMode = (imgSend['mode'] ?? 'base64').toString();

    final imgHost = _globals['image_host'] is Map
        ? Map<String, dynamic>.from(_globals['image_host'] as Map)
        : <String, dynamic>{};
    final imgHostMode = (imgHost['mode'] ?? 'qq').toString();
    final imgHostPreset = (imgHost['preset'] ?? 'custom').toString();
    final imgHostUrl = (imgHost['url'] ?? '').toString();

    final chatPersist = _globals['chat_persist'] != false;
    final chatKeepDays = '${_globals['chat_retention_days'] ?? 30}';
    final rollStatsKeep = '${_globals['roll_stats_keep_days'] ?? 0}';
    final perfKeep = '${_globals['performance_keep_days'] ?? 30}';

    String imgSendLabel(String m) =>
        m == 'httpurl' ? 'HTTP URL 外链' : 'Base64 内联（默认）';
    String imgHostLabel(String m) => switch (m) {
          'qq' => 'QQ 原生直传',
          'local' => '本地静态服务',
          'generic' => '第三方图床 ($imgHostPreset)',
          'none' => '禁用上传',
          _ => m,
        };

    final hasDataOverrides = _hasAnyOverride(_globalOverrides, const [
      'save_log_images',
      'image_send',
      'image_host',
      'chat_persist',
      'chat_retention_days',
    ]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: '图片发送与图床',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.image, size: 19, color: iconInk),
              title: '跑团日志自动保存图片附件',
              trailing: V2Switch(
                value: saveLogImages,
                onChanged: (v) =>
                    _saveScopedGlobalValues({'save_log_images': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.send, size: 19, color: iconInk),
              title: '图片发送方式',
              value: imgSendLabel(imgSendMode),
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: '图片发送方式',
                        builder: (_) => ListenableBuilder(
                          listenable: _revision,
                          builder: (c, _) {
                            final cur = _globals['image_send'] is Map
                                ? Map<String, dynamic>.from(
                                    _globals['image_send'] as Map,
                                  )
                                : <String, dynamic>{};
                            final mode = (cur['mode'] ?? 'base64').toString();
                            final host = (cur['host'] ?? '').toString();
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                StudioGroupedSection(
                                  title: '传输模式',
                                  children: [
                                    for (final (k, lbl) in const [
                                      ('base64', 'Base64 内联（默认）'),
                                      ('httpurl', 'HTTP URL 外链'),
                                    ])
                                      StudioGroupedRow(
                                        title: lbl,
                                        trailing: mode == k
                                            ? Icon(
                                                LucideIcons.check,
                                                size: 18,
                                                color: AppTokens.of(c).primary,
                                              )
                                            : const SizedBox(width: 18),
                                        onTap: () => _saveScopedGlobalValues({
                                          'image_send': {...cur, 'mode': k},
                                        }),
                                      ),
                                  ],
                                ),
                                if (mode == 'httpurl') ...[
                                  const SizedBox(height: 16),
                                  StudioGroupedSection(
                                    title: '对外可访问基址',
                                    children: [
                                      StudioGroupedRow(
                                        title: '图片服务 Host',
                                        value: host.isEmpty ? '默认自动推断' : host,
                                        valueMono: host.isNotEmpty,
                                        showChevron: true,
                                        onTap: () => nav.openFormEditor(
                                          c,
                                          title: '图片 HTTP 基址',
                                          saveLabel: l10n.t('common.save'),
                                          cancelLabel: l10n.t('common.cancel'),
                                          fields: [
                                            StudioFormFieldSpec(
                                              key: 'host',
                                              label: '公开基址 URL',
                                              initialValue: host,
                                              hintText:
                                                  'http://192.168.1.10:18088',
                                              monospace: true,
                                              autofocus: true,
                                            ),
                                          ],
                                          onSave: (v) =>
                                              _saveScopedGlobalValues({
                                            'image_send': {
                                              ...cur,
                                              'mode': 'httpurl',
                                              'host': (v['host'] ?? '').trim(),
                                            },
                                          }),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.cloudUpload, size: 19, color: iconInk),
              title: '日志站图片图床',
              value: imgHostLabel(imgHostMode),
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: '日志站图片图床',
                        builder: (_) => ListenableBuilder(
                          listenable: _revision,
                          builder: (c, _) {
                            final cur = _globals['image_host'] is Map
                                ? Map<String, dynamic>.from(
                                    _globals['image_host'] as Map,
                                  )
                                : <String, dynamic>{};
                            final mode = (cur['mode'] ?? 'qq').toString();
                            final preset =
                                (cur['preset'] ?? 'custom').toString();
                            final url = (cur['url'] ?? '').toString();
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                StudioGroupedSection(
                                  title: '图床模式',
                                  children: [
                                    for (final (k, lbl) in const [
                                      ('qq', 'QQ 原生直传'),
                                      ('local', '本地静态服务'),
                                      ('generic', '第三方图床 API'),
                                      ('none', '禁用上传'),
                                    ])
                                      StudioGroupedRow(
                                        title: lbl,
                                        trailing: mode == k
                                            ? Icon(
                                                LucideIcons.check,
                                                size: 18,
                                                color: AppTokens.of(c).primary,
                                              )
                                            : const SizedBox(width: 18),
                                        onTap: () => _saveScopedGlobalValues({
                                          'image_host': {...cur, 'mode': k},
                                        }),
                                      ),
                                  ],
                                ),
                                if (mode == 'generic') ...[
                                  const SizedBox(height: 16),
                                  StudioGroupedSection(
                                    title: '第三方图床接口配置',
                                    children: [
                                      StudioGroupedRow(
                                        title: '图床预设与接口参数',
                                        value: url.isEmpty ? preset : url,
                                        valueMono: url.isNotEmpty,
                                        showChevron: true,
                                        onTap: () => nav.openFormEditor(
                                          c,
                                          title: '第三方图床参数',
                                          saveLabel: l10n.t('common.save'),
                                          cancelLabel: l10n.t('common.cancel'),
                                          fields: [
                                            StudioFormFieldSpec(
                                              key: 'preset',
                                              label:
                                                  '预设类型 (imgbb / lsky / chevereto / custom)',
                                              initialValue: preset,
                                              monospace: true,
                                            ),
                                            StudioFormFieldSpec(
                                              key: 'url',
                                              label: '上传 API 地址',
                                              initialValue: imgHostUrl,
                                              hintText:
                                                  'https://img.example.com/api/v1/upload',
                                              monospace: true,
                                              autofocus: true,
                                            ),
                                            StudioFormFieldSpec(
                                              key: 'api_key',
                                              label: 'API Token / Key（可选）',
                                              initialValue:
                                                  '${cur['api_key'] ?? ''}',
                                              isSecret: true,
                                            ),
                                            StudioFormFieldSpec(
                                              key: 'file_field',
                                              label: '文件表单字段名',
                                              initialValue:
                                                  '${cur['file_field'] ?? 'file'}',
                                              monospace: true,
                                            ),
                                            StudioFormFieldSpec(
                                              key: 'result_path',
                                              label: '返回 URL 的 JSON 路径',
                                              initialValue:
                                                  '${cur['result_path'] ?? 'data.url'}',
                                              monospace: true,
                                            ),
                                          ],
                                          onSave: (v) =>
                                              _saveScopedGlobalValues({
                                            'image_host': {
                                              ...cur,
                                              'mode': 'generic',
                                              'preset':
                                                  (v['preset'] ?? 'custom')
                                                      .trim(),
                                              'url': (v['url'] ?? '').trim(),
                                              if ((v['api_key'] ?? '')
                                                  .isNotEmpty)
                                                'api_key': v['api_key'],
                                              'file_field':
                                                  (v['file_field'] ?? 'file')
                                                      .trim(),
                                              'result_path': (v['result_path'] ??
                                                      'data.url')
                                                  .trim(),
                                            },
                                          }),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                      ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: '聊天记录与统计数据保留期',
          footer: '填 0 表示永久保留不自动过期；统计与性能指标保留期仅在全局作用域下生效。',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.messageSquare, size: 19, color: iconInk),
              title: '持久化保存群/私聊消息历史',
              trailing: V2Switch(
                value: chatPersist,
                onChanged: (v) => _saveScopedGlobalValues({'chat_persist': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.calendarClock, size: 19, color: iconInk),
              title: '聊天记录保留天数',
              value: chatKeepDays == '0' ? '永久保留' : '$chatKeepDays 天',
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.openFormEditor(
                        ctx,
                        title: '聊天记录保留天数',
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'days',
                            label: '保留天数（0 = 永久）',
                            initialValue: chatKeepDays,
                            keyboardType: TextInputType.number,
                            monospace: true,
                            autofocus: true,
                          ),
                        ],
                        onSave: (v) => _saveScopedGlobalValues({
                          'chat_retention_days':
                              int.tryParse(v['days'] ?? '30') ?? 30,
                        }),
                      ),
            ),
            if (_scope == 'global') ...[
              StudioGroupedRow(
                leading: Icon(LucideIcons.barChart3, size: 19, color: iconInk),
                title: '掷骰统计记录保留天数',
                value: rollStatsKeep == '0' ? '永久保留' : '$rollStatsKeep 天',
                showChevron: true,
                onTap: nav == null
                    ? null
                    : () => nav.openFormEditor(
                          ctx,
                          title: '掷骰统计记录保留天数',
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'days',
                              label: '保留天数（0 = 永久）',
                              initialValue: rollStatsKeep,
                              keyboardType: TextInputType.number,
                              monospace: true,
                              autofocus: true,
                            ),
                          ],
                          onSave: (v) => _saveScopedGlobalValues({
                            'roll_stats_keep_days':
                                int.tryParse(v['days'] ?? '0') ?? 0,
                          }),
                        ),
              ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.activity, size: 19, color: iconInk),
                title: '系统性能采样保留天数',
                value: perfKeep == '0' ? '永久保留' : '$perfKeep 天',
                showChevron: true,
                onTap: nav == null
                    ? null
                    : () => nav.openFormEditor(
                          ctx,
                          title: '系统性能采样保留天数',
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'days',
                              label: '保留天数（0 = 永久）',
                              initialValue: perfKeep,
                              keyboardType: TextInputType.number,
                              monospace: true,
                              autofocus: true,
                            ),
                          ],
                          onSave: (v) => _saveScopedGlobalValues({
                            'performance_keep_days':
                                int.tryParse(v['days'] ?? '30') ?? 30,
                          }),
                        ),
              ),
            ],
            if (hasDataOverrides)
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.rotateCcw,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: '重置数据与图片局部覆盖',
                destructive: true,
                onTap: () => _resetScopedKeys('/api/system/global', const [
                  'save_log_images',
                  'image_send',
                  'image_host',
                  'chat_persist',
                  'chat_retention_days',
                ]),
              ),
          ],
        ),
      ],
    );
  }
}

/// Spacious, UI-consistent Desktop modal dialog for adding a Master.
class _AddMasterDialog extends StatefulWidget {
  const _AddMasterDialog({
    required this.title,
    required this.initialPlatform,
    required this.initialAdapterId,
    required this.adapters,
    required this.cancelLabel,
    required this.confirmLabel,
  });

  final String title;
  final String initialPlatform;
  final String initialAdapterId;
  final List<BotAdapter> adapters;
  final String cancelLabel;
  final String confirmLabel;

  @override
  State<_AddMasterDialog> createState() => _AddMasterDialogState();
}

class _AddMasterDialogState extends State<_AddMasterDialog> {
  late String _platform;
  late String _adapterId;
  final TextEditingController _idCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _platform = widget.initialPlatform;
    _adapterId = widget.initialAdapterId;
  }

  @override
  void dispose() {
    _idCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    final id = _idCtrl.text.trim();
    if (id.isEmpty) return;
    Navigator.of(context).pop((_platform, id, _adapterId));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dialogBg =
        isDark ? const Color(0xFF1C1F28) : const Color(0xFFFFFFFF);
    final fieldFill =
        isDark ? const Color(0xFF242834) : const Color(0xFFF6F7F9);
    final fieldBorder =
        isDark ? const Color(0xFF34394A) : const Color(0xFFE3E5EA);
    final matchingAdapters =
        widget.adapters.where((a) => a.type == _platform).toList();

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 420, maxWidth: 480),
        child: Container(
          decoration: BoxDecoration(
            color: dialogBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark
                  ? const Color(0xFF2D3140)
                  : const Color(0xFFE6E8EE),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.52 : 0.14),
                blurRadius: 36,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 17,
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
              const SizedBox(height: 18),
              Text(
                '所属平台',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: tokens.foreground.withValues(alpha: 0.82),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (code, label) in _scopePlatforms)
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() {
                        _platform = code;
                        if (!widget.adapters
                            .any((a) => a.id == _adapterId && a.type == code)) {
                          _adapterId = '';
                        }
                      }),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: _platform == code
                              ? tokens.primary.withValues(alpha: 0.10)
                              : fieldFill,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _platform == code
                                ? tokens.primary
                                : fieldBorder,
                            width: _platform == code ? 1.3 : 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PlatformSvgIcon(platform: code, size: 16),
                            const SizedBox(width: 7),
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: _platform == code
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: _platform == code
                                    ? tokens.primary
                                    : tokens.foreground,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              if (matchingAdapters.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  '限定生效账号（可选）',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: tokens.foreground.withValues(alpha: 0.82),
                  ),
                ),
                const SizedBox(height: 8),
                V2Select<String>(
                  value: matchingAdapters.any((a) => a.id == _adapterId)
                      ? _adapterId
                      : '',
                  options: [
                    const V2SelectOption(value: '', label: '该平台所有账号通用'),
                    for (final a in matchingAdapters)
                      V2SelectOption(value: a.id, label: a.name),
                  ],
                  onChanged: (v) => setState(() => _adapterId = v),
                ),
              ],
              const SizedBox(height: 16),
              Text(
                'Master ID',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: tokens.foreground.withValues(alpha: 0.82),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _idCtrl,
                autofocus: true,
                style: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
                decoration: InputDecoration(
                  hintText: '123456789',
                  filled: true,
                  fillColor: fieldFill,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 13,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: fieldBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: tokens.primary, width: 1.4),
                  ),
                ),
                onSubmitted: (_) => _confirm(),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 86),
                    child: V2Button(
                      variant: V2ButtonVariant.outline,
                      size: V2ButtonSize.md,
                      label: widget.cancelLabel,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 92),
                    child: V2Button(
                      size: V2ButtonSize.md,
                      label: widget.confirmLabel,
                      onPressed: _confirm,
                    ),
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

class _AddMasterSubPage extends StatefulWidget {
  const _AddMasterSubPage({
    required this.initialPlatform,
    required this.initialAdapterId,
    required this.adapters,
    required this.saveLabel,
    required this.onSubmit,
  });

  final String initialPlatform;
  final String initialAdapterId;
  final List<BotAdapter> adapters;
  final String saveLabel;
  final Future<void> Function(String platform, String id, String adapterId)
      onSubmit;

  @override
  State<_AddMasterSubPage> createState() => _AddMasterSubPageState();
}

class _AddMasterSubPageState extends State<_AddMasterSubPage> {
  late String _platform;
  late String _adapterId;
  final TextEditingController _idCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _platform = widget.initialPlatform;
    _adapterId = widget.initialAdapterId;
  }

  @override
  void dispose() {
    _idCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final id = _idCtrl.text.trim();
    if (id.isEmpty || _saving) return;
    final nav = StudioSettingsNavScope.maybeOf(context);
    setState(() => _saving = true);
    try {
      await widget.onSubmit(_platform, id, _adapterId);
      if (mounted) {
        nav?.popPage();
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fieldFill =
        isDark ? const Color(0xFF232631) : const Color(0xFFF6F7F9);
    final fieldBorder =
        isDark ? const Color(0xFF323646) : const Color(0xFFE3E5EA);
    final matchingAdapters =
        widget.adapters.where((a) => a.type == _platform).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: '所属平台',
          children: [
            for (final (code, label) in _scopePlatforms)
              StudioGroupedRow(
                leading: PlatformSvgIcon(platform: code, size: 18),
                title: label,
                trailing: _platform == code
                    ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                    : const SizedBox(width: 18),
                onTap: () => setState(() {
                  _platform = code;
                  if (!widget.adapters
                      .any((a) => a.id == _adapterId && a.type == code)) {
                    _adapterId = '';
                  }
                }),
              ),
          ],
        ),
        if (matchingAdapters.isNotEmpty) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: '限定生效账号（可选）',
            children: [
              StudioGroupedRow(
                title: '该平台所有账号通用',
                trailing: _adapterId.isEmpty
                    ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                    : const SizedBox(width: 18),
                onTap: () => setState(() => _adapterId = ''),
              ),
              for (final a in matchingAdapters)
                StudioGroupedRow(
                  title: a.name,
                  trailing: _adapterId == a.id
                      ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                      : const SizedBox(width: 18),
                  onTap: () => setState(() => _adapterId = a.id),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: 'Master ID',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: TextField(
                controller: _idCtrl,
                autofocus: true,
                style: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
                decoration: InputDecoration(
                  hintText: '123456789',
                  filled: true,
                  fillColor: fieldFill,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: fieldBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: tokens.primary, width: 1.4),
                  ),
                ),
                onSubmitted: (_) => _submit(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        V2Button(
          fullWidth: true,
          label: widget.saveLabel,
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}
