import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../l10n/app_localizations.dart';
import '../skin/skin_theme.dart';
import '../platform/desktop_shell.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../utils/core_time.dart';
import '../widgets/brand_icons.dart';
import '../utils/load_tracker.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/load_failure_banner.dart';
import '../widgets/studio_form_sheet.dart';
import '../widgets/v2_ui.dart';
import 'data/account_picker.dart';
import 'image_host_settings_page.dart';
import 'sn_banner_settings_page.dart';

const _groupLicenseKeys = [
  'group_license_command',
  'group_license_inviter',
  'group_license_admin',
];

List<(String, String)> get _scopePlatforms =>
    [
  ('onebot_v11', 'QQ / OneBot'),
  ('milky', 'Milky'),
  ('qq_official', appTr('platforms.qq_official')),
  ('discord', 'Discord'),
  ('kook', 'KOOK'),
];

/// Global selectable timezone catalog with UTC offset (minutes) and representative cities.
List<(int, String, String)> get _timezoneCatalog =>
    [
  (-720, 'UTC-12:00', appTr('app_native.ui.bot_basic_settings.s003')),
  (-660, 'UTC-11:00', appTr('app_native.ui.bot_basic_settings.s004')),
  (-600, 'UTC-10:00', appTr('app_native.ui.bot_basic_settings.s005')),
  (-540, 'UTC-09:00', appTr('app_native.ui.bot_basic_settings.s006')),
  (-480, 'UTC-08:00', appTr('app_native.ui.bot_basic_settings.s007')),
  (-420, 'UTC-07:00', appTr('app_native.ui.bot_basic_settings.s008')),
  (-360, 'UTC-06:00', appTr('app_native.ui.bot_basic_settings.s009')),
  (-300, 'UTC-05:00', appTr('app_native.ui.bot_basic_settings.s010')),
  (-240, 'UTC-04:00', appTr('app_native.ui.bot_basic_settings.s011')),
  (-180, 'UTC-03:00', appTr('app_native.ui.bot_basic_settings.s012')),
  (-120, 'UTC-02:00', appTr('app_native.ui.bot_basic_settings.s013')),
  (-60, 'UTC-01:00', appTr('app_native.ui.bot_basic_settings.s014')),
  (0, 'UTC+00:00', appTr('app_native.ui.bot_basic_settings.s015')),
  (60, 'UTC+01:00', appTr('app_native.ui.bot_basic_settings.s016')),
  (120, 'UTC+02:00', appTr('app_native.ui.bot_basic_settings.s017')),
  (180, 'UTC+03:00', appTr('app_native.ui.bot_basic_settings.s018')),
  (210, 'UTC+03:30', appTr('app_native.ui.bot_basic_settings.s019')),
  (240, 'UTC+04:00', appTr('app_native.ui.bot_basic_settings.s020')),
  (300, 'UTC+05:00', appTr('app_native.ui.bot_basic_settings.s021')),
  (330, 'UTC+05:30', appTr('app_native.ui.bot_basic_settings.s022')),
  (360, 'UTC+06:00', appTr('app_native.ui.bot_basic_settings.s023')),
  (420, 'UTC+07:00', appTr('app_native.ui.bot_basic_settings.s024')),
  (480, 'UTC+08:00', appTr('app_native.ui.bot_basic_settings.s025')),
  (540, 'UTC+09:00', appTr('app_native.ui.bot_basic_settings.s026')),
  (570, 'UTC+09:30', appTr('app_native.ui.bot_basic_settings.s027')),
  (600, 'UTC+10:00', appTr('app_native.ui.bot_basic_settings.s028')),
  (660, 'UTC+11:00', appTr('app_native.ui.bot_basic_settings.s029')),
  (720, 'UTC+12:00', appTr('app_native.ui.bot_basic_settings.s030')),
  (780, 'UTC+13:00', appTr('app_native.ui.bot_basic_settings.s031')),
  (840, 'UTC+14:00', appTr('app_native.ui.bot_basic_settings.s032')),
];

String _formatTimezoneShort(int? minutes) {
  if (minutes == null) return appTr('settings.timezone_auto');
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

List<(int, String)> get _censorLevels =>
    [
  (0, appTr('settings.censor_level_0')),
  (1, appTr('settings.censor_level_1')),
  (2, appTr('settings.censor_level_2')),
  (3, appTr('settings.censor_level_3')),
  (4, appTr('settings.censor_level_4')),
  (5, appTr('settings.censor_level_5')),
];

String _censorLevelLabel(int level) {
  for (final (lv, label) in _censorLevels) {
    if (lv == level) return label;
  }
  return appTr('app_native.ui.bot_basic_settings.s039', {'p0': '$level'});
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
  final LoadTracker _loads = LoadTracker();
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

  Future<void> _loadAll({bool silent = false}) async {
    if (!mounted) return;
    final app = context.read<AppState>();
    _loads.reset();
    if (!silent) setState(() => _loading = true);
    try {
      final results = await Future.wait<dynamic>([
        _loads.track('/api/system/timezone', app.api.getJson('/api/system/timezone'), const {}),
        // The App starts its cores, so with Windows it is the App that starts.
        app.isConnectedToBundledCore
            ? DesktopShell.instance
                .startsWithWindows()
                .then((on) => {'enabled': on == true})
            : _loads.track('/api/system/autostart', app.api.getJson('/api/system/autostart'), const {}),
        _loads.track('/api/system/js-fetch', app.api.getJson('/api/system/js-fetch'), const {}),
        _loads.track('/api/system/plugin-verify', app.api.getJson('/api/system/plugin-verify'), const {}),
        _loads.track('/api/system/censor', app.api.getJson('/api/system/censor'), const {}),
        _loads.track('/api/system/random-source', app.api.getJson('/api/system/random-source'), const {}),
        _loads.track('/api/system/identity-email', app.api.getJson('/api/system/identity-email'), const {}),
        _loads.track('/api/system/tray', app.api.getJson('/api/system/tray'), const {}),
        _loads.track(
          'log-mode',
          app.api.fetchLogMode().then<LogModeConfig?>((v) => v),
          null,
        ),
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
      _loads.failAll();
      if (mounted) _bump(() => _loading = false);
    }
  }

  Future<void> _updateLogMode({String? level, bool? raw}) async {
    if (refuseUnreadSave(context, _loads, 'log-mode')) return;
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
    // The form already shows the new value; reload so it shows what is saved.
    if (refuseUnreadSave(context, _loads, path)) {
      _loadAll(silent: true);
      return null;
    }
    final app = context.read<AppState>();
    _bump(() => _saving = true);
    try {
      return await app.api.putJson(path, body: body);
    } catch (e) {
      _errorToast(e);
      _loadAll(silent: true);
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
        'openssl' => context.tr('dice.random_provider_openssl'),
        'hardware' => context.tr('dice.random_provider_hardware'),
        _ => context.tr('dice.random_provider_system'),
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
                title: context.tr('settings.censor_title'),
                footer: context.tr('settings.censor_desc'),
                children: [
                  StudioGroupedRow(
                    leading:
                        Icon(LucideIcons.shieldAlert, size: 19, color: iconInk),
                    title: context.tr('app_native.ui.bot_basic_settings.s045'),
                    trailing: V2Switch(
                      value: _censorEnabled,
                      onChanged: (v) => _saveCensor(enabled: v),
                    ),
                  ),
                  StudioGroupedRow(
                    leading:
                        Icon(LucideIcons.flaskConical, size: 19, color: iconInk),
                    title: context.tr('settings.censor_test_title'),
                    subtitle: _censorTestResult,
                    showChevron: true,
                    onTap: () => nav.openFormEditor(
                      c,
                      title: context.tr('settings.censor_test_title'),
                      saveLabel: context.tr('common.test'),
                      cancelLabel: loc.t('common.cancel'),
                      fields: [
                        StudioFormFieldSpec(
                          key: 'text',
                          label: context.tr('settings.censor_test_title'),
                          hintText: context.tr('settings.censor_test_placeholder'),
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
                          if (!mounted) return;
                          if (r is Map<String, dynamic>) {
                            _bump(() {
                              _censorTestResult = r['matched'] == true
                                  ? appTr('settings.censor_test_hit', {
                                      'count': '${r['count'] ?? 1}',
                                      'level': '${r['level_name'] ?? r['level']}',
                                    })
                                  : appTr('settings.censor_test_clear');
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
                title: context.tr('app_native.ui.bot_basic_settings.s051', {'p0': '${_censorRules.length}'}),
                children: [
                  if (_censorRules.isEmpty)
                    StudioGroupedRow(title: loc.t('common.empty'))
                  else
                    for (var i = 0; i < _censorRules.length; i++)
                      StudioGroupedRow(
                        leading:
                            Icon(LucideIcons.tag, size: 18, color: iconInk),
                        title: '${_censorRules[i]['word']}',
                        subtitle: _censorLevelLabel(
                          (_censorRules[i]['level'] as num?)?.toInt() ?? 3,
                        ),
                        onTap: _saving
                            ? null
                            : () => _openCensorLevelPage(
                                  nav,
                                  '${_censorRules[i]['word']}',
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
                    title: context.tr('settings.censor_add'),
                    titleColor: tokens.primary,
                    showChevron: true,
                    onTap: _saving
                        ? null
                        : () => nav.openFormEditor(
                              c,
                              title: context.tr('settings.censor_add'),
                              description:
                                  context.tr('settings.censor_behavior'),
                              saveLabel: loc.t('common.add'),
                              cancelLabel: loc.t('common.cancel'),
                              fields: [
                                StudioFormFieldSpec(
                                  key: 'word',
                                  label: context.tr('app_native.ui.bot_basic_settings.s054'),
                                  hintText: context.tr('settings.censor_word_placeholder'),
                                  autofocus: true,
                                ),
                              ],
                              validator: (v) {
                                final w = (v['word'] ?? '').trim();
                                if (w.isEmpty) return context.tr('settings.censor_word_placeholder');
                                return null;
                              },
                              onSave: (v) async {
                                final w = v['word']!.trim();
                                final next = [
                                  ..._censorRules
                                      .where((r) => r['word'] != w),
                                  {'word': w, 'level': 3},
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

  void _openCensorLevelPage(StudioSettingsNavScope nav, String word) {
    nav.pushPage(
      title: word,
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) => StudioSettingsChoicePage<int>(
          footer: c.tr('settings.censor_behavior'),
          selectedValue: _censorRules
                  .where((r) => r['word'] == word)
                  .map((r) => (r['level'] as num?)?.toInt() ?? 3)
                  .firstOrNull ??
              3,
          options: [
            for (final (level, label) in _censorLevels)
              StudioChoiceOption<int>(value: level, label: label),
          ],
          onSelected: (level) => _saveCensor(
            rules: [
              for (final r in _censorRules)
                r['word'] == word ? {...r, 'level': level} : r,
            ],
          ),
        ),
      ),
    );
  }

  void _openIdentityEmailPage(BuildContext ctx, AppLocalizations l10n) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: context.tr('identitymail.title'),
      builder: (pageCtx) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final tokens = AppTokens.of(c);
          final loc = AppLocalizations.of(c);
          final iconInk = tokens.foreground.withValues(alpha: 0.82);
          return StudioGroupedSection(
            title: context.tr('identitymail.title'),
            footer:
                context.tr('identitymail.desc'),
            children: [
              StudioGroupedRow(
                leading: Icon(LucideIcons.mail, size: 19, color: iconInk),
                title: context.tr('identitymail.enabled'),
                trailing: V2Switch(
                  value: _smtpEnabled,
                  onChanged: (v) => _saveIdentityEmail(enabled: v),
                ),
              ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.lock, size: 19, color: iconInk),
                title: context.tr('identitymail.ssl'),
                trailing: V2Switch(
                  value: _smtpSsl,
                  onChanged: (v) => _saveIdentityEmail(ssl: v),
                ),
              ),
              StudioGroupedRow(
                leading: Icon(LucideIcons.server, size: 19, color: iconInk),
                title: context.tr('identitymail.host'),
                value: _smtpHost.isEmpty
                    ? context.tr('common.not_configured')
                    : '$_smtpHost:$_smtpPort',
                valueMono: _smtpHost.isNotEmpty,
                showChevron: true,
                onTap: () => nav.openFormEditor(
                  c,
                  title: context.tr('identitymail.host'),
                  description: _smtpPassConfigured
                      ? context.tr('identitymail.password_saved')
                      : context.tr('identitymail.tls_hint'),
                  saveLabel: loc.t('common.save'),
                  cancelLabel: loc.t('common.cancel'),
                  fields: [
                    StudioFormFieldSpec(
                      key: 'host',
                      label: context.tr('identitymail.host'),
                      initialValue: _smtpHost,
                      hintText: 'smtp.qq.com',
                      monospace: true,
                      autofocus: true,
                    ),
                    StudioFormFieldSpec(
                      key: 'port',
                      label: context.tr('common.port'),
                      initialValue: '$_smtpPort',
                      keyboardType: TextInputType.number,
                      monospace: true,
                    ),
                    StudioFormFieldSpec(
                      key: 'user',
                      label: context.tr('identitymail.user'),
                      initialValue: _smtpUser,
                      hintText: 'dice@example.com',
                    ),
                    StudioFormFieldSpec(
                      key: 'pass',
                      label: context.tr('identitymail.password'),
                      hintText: _smtpPassConfigured ? context.tr('identitymail.password_saved') : context.tr('app_native.ui.bot_basic_settings.s071'),
                      isSecret: true,
                    ),
                    StudioFormFieldSpec(
                      key: 'from',
                      label: context.tr('identitymail.from'),
                      initialValue: _smtpFrom,
                      hintText: 'dice@example.com',
                    ),
                  ],
                  validator: (v) {
                    final port = int.tryParse((v['port'] ?? '').trim());
                    if (port == null || port < 1 || port > 65535) {
                      return context.tr('app_native.ui.bot_basic_settings.s073');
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
    final ownCore = context
        .select<AppState, bool>((app) => app.isConnectedToBundledCore);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loads.hasFailures) LoadFailureBanner(onRetry: _loadAll),
        // 1. Runtime & Maintenance (Autostart + Timezone + Random Source + Tray)
        StudioGroupedSection(
          title: l10n.t('settings.sec_runtime_maint'),
          footer: rngFellBack
              ? context.tr('dice.random_fallback_active', {'provider': _randomSourceLabel(_randomActive!)})
              : null,
          children: [
            if (!ownCore || DesktopShell.supported)
              StudioGroupedRow(
                leading: Icon(LucideIcons.power, size: 19, color: iconInk),
                title: l10n.t('settings.autostart'),
                subtitle: ownCore
                    ? context.tr('settings.autostart_app_desc')
                    : null,
                trailing: V2Switch(
                  value: _autostart,
                  onChanged: (v) async {
                    _bump(() => _autostart = v);
                    if (!ownCore) {
                      await _savePut('/api/system/autostart', {'enabled': v});
                    } else if (!await DesktopShell.instance
                        .setStartsWithWindows(v)) {
                      _errorToast(l10n.t('common.operation_fail'));
                      _loadAll(silent: true);
                    }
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
                            StudioChoiceOption<int?>(
                              value: null,
                              label: context.tr('settings.timezone_auto'),
                              subtitle: context.tr('settings.timezone_hint'),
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
                            CoreTime.update(
                              await _savePut('/api/system/timezone', {
                                'offset_minutes': mins,
                              }),
                            );
                          },
                        ),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.dices, size: 19, color: iconInk),
              title: context.tr('dice.random_title'),
              value: _randomSourceLabel(_randomSource),
              showChevron: true,
              onTap: _saving || nav == null
                  ? null
                  : () => nav.pushPage(
                        title: context.tr('dice.random_title'),
                        builder: (_) => StudioSettingsChoicePage<String>(
                          sectionTitle: context.tr('dice.random_title'),
                          footer:
                              context.tr('dice.random_hint'),
                          selectedValue: _randomSource,
                          options: [
                            StudioChoiceOption<String>(
                              value: 'system',
                              label: context.tr('dice.random_system'),
                              subtitle: context.tr('dice.random_system_desc'),
                            ),
                            StudioChoiceOption<String>(
                              value: 'openssl',
                              label: context.tr('dice.random_openssl'),
                              subtitle: context.tr('dice.random_openssl_desc'),
                            ),
                            StudioChoiceOption<String>(
                              value: 'hardware',
                              label: context.tr('dice.random_hardware'),
                              subtitle: _randomHardwareAvail
                                  ? context.tr('dice.random_hardware_desc')
                                  : context.tr('dice.random_hardware_unavailable'),
                            ),
                          ],
                          onSelected: (src) async {
                            if (src == 'hardware' && !_randomHardwareAvail) {
                              _errorToast(context.tr('dice.random_hardware_unavailable'));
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
            // The cores of this App have no tray icon of their own.
            if (_traySupported && !ownCore)
              StudioGroupedRow(
                leading: Icon(LucideIcons.panelTop, size: 19, color: iconInk),
                title: context.tr('settings.tray_title'),
                value: _trayText.isEmpty ? 'Dice!Next($_trayPort)' : _trayText,
                showChevron: true,
                onTap: _saving || nav == null
                    ? null
                    : () => nav.openFormEditor(
                          context,
                          title: context.tr('settings.tray_title'),
                          description:
                              context.tr('settings.tray_hint', {'p0': '$_trayPort'}),
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'text',
                              label: context.tr('common.display_name'),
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
          footer: '${l10n.t('settings.js_fetch_desc')}'
              '${l10n.t('settings.js_fetch_strict_desc')}',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
              title: l10n.t('app_native.ui.bot_basic_settings.js_strict'),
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
                  ? context.tr('app_native.ui.bot_basic_settings.s088', {'p0': '${_censorRules.length}'})
                  : context.tr('common.not_enabled'),
              showChevron: true,
              onTap: () => _openCensorPage(context, l10n),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.mail, size: 19, color: iconInk),
              title: context.tr('identitymail.title'),
              value: _smtpEnabled
                  ? (_smtpHost.isEmpty ? context.tr('common.enabled') : _smtpHost)
                  : context.tr('common.not_enabled'),
              showChevron: true,
              onTap: () => _openIdentityEmailPage(context, l10n),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.keyRound, size: 19, color: iconInk),
              title: l10n.t('settings.plugin_verify_title'),
              value: _pluginKey.trim().isEmpty
                  ? l10n.t('common.empty')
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
            footer: [
              l10n.t('runtime_logs.recording_note'),
              if (const {'debug', 'trace'}.contains(_logMode!.level))
                l10n.t('runtime_logs.debug_content_note'),
            ].join('\n'),
            children: [
              StudioGroupedRow(
                leading: Icon(LucideIcons.terminal, size: 19, color: iconInk),
                title: l10n.t('runtime_logs.recording_level'),
                value: _logMode!.level.toUpperCase(),
                valueMono: true,
                showChevron: true,
                onTap: (_savingLogMode || nav == null)
                    ? null
                    : () => nav.pushPage(
                          title: l10n.t('runtime_logs.recording_level'),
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
                                  value: 'success',
                                  label: 'SUCCESS',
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
                title: l10n.t('runtime_logs.protocol'),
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
  List<String> _prefixes = ['.', '。', '!', '！', '/'];

  // Scoped events (Approval & Event Responses)
  String _friendPolicy = 'manual';
  String _friendKeyword = '';
  String _groupInvitePolicy = 'manual';
  bool _groupRejectBlacklist = true;
  bool _groupRejectNonfriend = false;

  /// `group_license_*`; null on a core without group licences.
  Map<String, bool>? _groupLicenses;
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
  bool _snAuto = false;
  bool _snAutoSupported = true;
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
  final LoadTracker _loads = LoadTracker();
  bool _saving = false;

  static const _snKeys = ['qq_sn_banner', 'qq_sn_template', 'qq_sn_color'];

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
    if (_scope == 'account') return _selectedAccount?.chatPlatform ?? '';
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

  Future<void> _loadAll({bool silent = false}) async {
    if (!mounted) return;
    final app = context.read<AppState>();
    _loads.reset();
    if (!silent) setState(() => _loading = true);
    try {
      final results = await Future.wait<dynamic>([
        app.api.fetchAdapters().catchError((_) => const <BotAdapter>[]),
        _loads.track('/api/masters', app.api.getJson('/api/masters'), const {}),
        _loads.track('/api/system/prefixes', app.api.getJson('/api/system/prefixes'), const {}),
        _loads.track('/api/system/quote-reply', app.api.getJson('/api/system/quote-reply'), const {}),
        _loads.track('/api/system/auto-card', app.api.getJson('/api/system/auto-card'), const {}),
        _loads.track('/api/system/respond-self', app.api.getJson('/api/system/respond-self'), const {}),
        _loads.track('/api/system/roll-reason', app.api.getJson('/api/system/roll-reason'), const {}),
        _loads.track('/api/system/forward-long', app.api.getJson('/api/system/forward-long'), const {}),
        _loads.track('/api/system/reply-segment', app.api.getJson('/api/system/reply-segment'), const {}),
        _loads.track('/api/system/nick-wrap', app.api.getJson('/api/system/nick-wrap'), const {}),
        _loads.track('/api/system/friend-clean', app.api.getJson('/api/system/friend-clean'), const {}),
        _loads.track('/api/system/sn-auto', app.api.getJsonIfPresent('/api/system/sn-auto'), const {}),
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
          _target = adapters.isNotEmpty ? adapters.first.chatPlatform : 'onebot_v11';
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
        _snAutoSupported = results[11] != null;
        _snAuto = (results[11] as Map?)?['enabled'] == true;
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
      _loads.failAll();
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
        _loads.track('/api/system/events?$q', app.api.getJson('/api/system/events?$q'), const {}),
        _loads.track('/api/system/expression-engine?$q', app.api.getJson('/api/system/expression-engine?$q'), const {}),
        _loads.track('/api/system/global?$q', app.api.getJson('/api/system/global?$q'), const {}),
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
        _groupLicenses = ev.containsKey('group_license_command')
            ? {
                for (final key in _groupLicenseKeys) key: ev[key] == true,
              }
            : null;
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
      _loads.failAll();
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
    // The form already shows the new value; reload so it shows what is saved.
    if (refuseUnreadSave(context, _loads, path)) {
      _loadAll(silent: true);
      return;
    }
    final app = context.read<AppState>();
    _bump(() => _saving = true);
    try {
      await app.api.putJson(path, body: body);
    } catch (e) {
      _errorToast(e);
      _loadAll(silent: true);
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

  /// An account inherits the adapter type first, then the global value.
  String _scopeResetLabel(BuildContext context) => context.tr(
        _scope == 'account'
            ? 'settings.scope_reset_account'
            : 'settings.scope_reset',
      );

  bool _hasAnyOverride(Map<String, dynamic> map, Iterable<String> keys) {
    if (_scope == 'global') return false;
    return keys.any(map.containsKey);
  }

  Future<bool> _addMaster(String plat, String id, {String adapterId = ''}) async {
    final uid = id.trim();
    if (uid.isEmpty) return false;
    final app = context.read<AppState>();
    try {
      await app.api.postJson('/api/masters', body: {
        'platform': plat,
        'adapter_id': adapterId,
        'id': uid,
        'master_inherit': _masterInherit,
      });
      _newMasterPlat = plat;
      await _loadAll(silent: true);
      if (mounted) _revision.value++;
      return true;
    } catch (e) {
      _errorToast(e);
      return false;
    }
  }

  Future<void> _deleteMaster(Map<String, dynamic> m) async {
    final l10n = AppLocalizations.of(context);
    final nick = m['nickname']?.toString() ?? '';
    final shown = nick.isNotEmpty ? '$nick (${m['id']})' : '${m['id'] ?? ''}';
    final confirmed = await showDestructiveConfirm(
      context,
      title: l10n.t('app_native.master.remove_title'),
      message: l10n.t('app_native.master.remove_confirm', {'name': shown}),
      confirmLabel: l10n.t('common.remove'),
    );
    if (!confirmed || !mounted) return;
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
      await _loadAll(silent: true);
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
    // Desktop: dialog over the settings window; mobile: settings sub-page
    // saved from the bar icon (DESIGN_GUIDELINES §6 新增表单).
    await showStudioSettingsForm(
      ctx,
      title: l10n.t('app_native.ui.bot_basic_settings.add_master'),
      saveLabel: l10n.t('common.add'),
      body: (key) => _AddMasterSubPage(
        key: key,
        initialPlatform: initPlat,
        initialAdapterId: initAdapter,
        adapters: _adapters,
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
                : context.tr('app_native.ui.bot_basic_settings.s092', {'p0': _scopeDisplayValue(loc)}),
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
                            StudioGroupedRow(title: loc.t('common.empty')),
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
          final tab = switch (id) {
            'masters' => _buildMastersTab(c, l10n, tokens),
            'prefixes' => _buildPrefixesTab(c, l10n, tokens),
            'approval' => _buildApprovalTab(c, l10n, tokens),
            'event_response' => _buildEventResponseTab(c, l10n, tokens),
            'auto_cleanup' => _buildAutoCleanupTab(c, l10n, tokens),
            'reply' => _buildReplyTab(c, l10n, tokens),
            'data' => _buildDataTab(c, l10n, tokens),
            _ => _buildApprovalTab(c, l10n, tokens),
          };
          if (!_loads.hasFailures) return tab;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [LoadFailureBanner(onRetry: _loadAll), tab],
          );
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
        l10n.t('settings.sec_approval_events'),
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
        if (_loads.hasFailures) LoadFailureBanner(onRetry: _loadAll),
        // Standalone Scope selector row: persistently highlighted in RED when non-global!
        StudioGroupedSection(
          footer: isScopedOverride
              ? context.tr('app_native.ui.bot_basic_settings.s093', {'p0': _scopeDisplayValue(l10n)})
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
              final prev = _masterInherit;
              _bump(() => _masterInherit = v);
              try {
                await context
                    .read<AppState>()
                    .api
                    .postJson('/api/masters', body: {'master_inherit': v});
              } catch (e) {
                _bump(() => _masterInherit = prev);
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
                ? context.tr('app_native.ui.bot_basic_settings.s094', {'p0': '${_adapters.where((a) => a.id == m['adapter_id']).map((a) => a.name).firstOrNull ?? m['adapter_id']}'})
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
          title: l10n.t('app_native.ui.bot_basic_settings.add_master'),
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
      footer: context.tr('settings.prefix_desc'),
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
                        hintText: l10n.t('app_native.ui.bot_basic_settings.prefix_ph'),
                        monospace: true,
                        autofocus: true,
                      ),
                    ],
                    validator: (v) {
                      final p = v['prefix']?.trim() ?? '';
                      if (p.isEmpty) return l10n.t('app_native.ui.bot_basic_settings.prefix_ph');
                      if (_prefixes.contains(p)) return context.tr('app_native.ui.bot_basic_settings.s096');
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
    if (items.isEmpty) return l10n.t('common.empty');
    if (items.length <= 2) return items.join(' · ');
    return context.tr('app_native.ui.bot_basic_settings.s097', {'p0': '${items.length}'});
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
                            if (kw.isEmpty) return context.tr('app_native.ui.bot_basic_settings.s098');
                            if (items.contains(kw)) return context.tr('app_native.ui.bot_basic_settings.s099');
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
          ...?_groupLicenses,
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

    String friendPolicyLabel(String val) => l10n.t(switch (val) {
          'all' || 'auto_accept' => 'settings.approval_friend_all',
          'keyword' => 'settings.approval_friend_keyword',
          'whitelist' => 'settings.approval_friend_whitelist',
          'group_used' => 'settings.approval_friend_group_used',
          'nonblacklist' => 'settings.approval_friend_nonblacklist',
          'reject' || 'auto_reject' => 'settings.approval_friend_reject',
          _ => 'settings.approval_friend_manual',
        });

    String groupPolicyLabel(String val) => l10n.t(switch (val) {
          'all' || 'auto_accept' => 'settings.approval_group_all',
          'whitelist' => 'settings.approval_group_whitelist',
          'ignore' => 'settings.approval_group_ignore',
          'reject' || 'auto_reject' => 'settings.approval_group_reject',
          _ => 'settings.approval_group_manual',
        });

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
      ..._groupLicenseKeys,
      'group_name_keyword_leave',
    ]);
    final hasUserGroupOverride =
        _hasAnyOverride(_globalOverrides, _userGroupKeys);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: l10n.t('settings.sec_approval_events'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.userCheck, size: 19, color: iconInk),
              title: l10n.t('settings.approval_friend'),
              value: friendPolicyLabel(_friendPolicy),
              valueColor: _scope != 'global' &&
                      _eventOverrides.containsKey('friend_policy')
                  ? tokens.destructive
                  : null,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: l10n.t('settings.approval_friend'),
                        builder: (_) => StudioSettingsChoicePage<String>(
                          sectionTitle: l10n.t('settings.sec_approval_events'),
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
                title: context.tr('settings.approval_keyword_ph'),
                value: _keywordSummary(friendKwList, l10n),
                showChevron: true,
                onTap: () => _openKeywordListPage(
                  ctx,
                  title: context.tr('settings.approval_keyword_ph'),
                  footer: context.tr('app_native.ui.bot_basic_settings.s105'),
                  addLabel: context.tr('app_native.ui.bot_basic_settings.s106'),
                  hintText: context.tr('app_native.ui.bot_basic_settings.s107'),
                  readItems: () => _parseKeywordList(_friendKeyword),
                  onChanged: (next) async {
                    _bump(() => _friendKeyword = next.join(','));
                    await _saveApprovalEvents();
                  },
                ),
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.users, size: 19, color: iconInk),
              title: l10n.t('settings.approval_group'),
              value: groupPolicyLabel(_groupInvitePolicy),
              valueColor: _scope != 'global' &&
                      _eventOverrides.containsKey('group_invite_policy')
                  ? tokens.destructive
                  : null,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: l10n.t('settings.approval_group'),
                        builder: (_) => StudioSettingsChoicePage<String>(
                          sectionTitle: l10n.t('settings.sec_approval_events'),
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
              title: l10n.t('settings.approval_group_reject_blacklist'),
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
              title: l10n.t('settings.approval_group_reject_nonfriend'),
              subtitle: l10n.t('settings.approval_group_reject_nonfriend_hint'),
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
              title: context.tr('settings.approval_group_name_keyword'),
              value: _keywordSummary(groupLeaveKwList, l10n),
              showChevron: true,
              onTap: () => _openKeywordListPage(
                ctx,
                title: context.tr('settings.approval_group_name_keyword'),
                footer: context.tr('settings.approval_group_name_keyword_hint'),
                addLabel: context.tr('app_native.ui.bot_basic_settings.s110'),
                hintText: context.tr('app_native.ui.bot_basic_settings.s111'),
                readItems: () => _parseKeywordList(_groupLeaveKeyword),
                onChanged: (next) async {
                  _bump(() => _groupLeaveKeyword = next.join(','));
                  await _saveApprovalEvents();
                },
              ),
            ),
          ],
        ),
        if (_groupLicenses case final licenses?) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: context.tr('settings.group_license'),
            children: [
              for (final key in _groupLicenseKeys)
                StudioGroupedRow(
                  key: ValueKey(key),
                  leading: Icon(
                    switch (key) {
                      'group_license_command' => LucideIcons.terminal,
                      'group_license_inviter' => LucideIcons.userPlus,
                      _ => LucideIcons.shieldCheck,
                    },
                    size: 19,
                    color: iconInk,
                  ),
                  title: context.tr('settings.$key'),
                  titleColor: _scope != 'global' && _eventOverrides.containsKey(key)
                      ? tokens.destructive
                      : null,
                  trailing: V2Switch(
                    value: licenses[key] ?? false,
                    onChanged: (v) async {
                      _bump(() => _groupLicenses = {...licenses, key: v});
                      await _saveApprovalEvents();
                    },
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),

        // Public Service / User Group
        StudioGroupedSection(
          title: context.tr('usergroup.title'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.usersRound, size: 19, color: iconInk),
              title: context.tr('usergroup.group'),
              value: userGroup.isEmpty ? l10n.t('common.empty') : userGroup,
              valueMono: userGroup.isNotEmpty,
              showChevron: true,
              onTap: _saving || nav == null
                  ? null
                  : () => nav.openFormEditor(
                        ctx,
                        title: context.tr('usergroup.group'),
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'group',
                            label: context.tr('usergroup.group'),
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
              title: context.tr('usergroup.enforce'),
              trailing: V2Switch(
                value: userGroupEnforce,
                onChanged: (v) =>
                    _saveScopedGlobalValues({'user_group_enforce': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.userPlus, size: 19, color: iconInk),
              title: context.tr('usergroup.invite'),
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
                title: _scopeResetLabel(context),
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
                title: _scopeResetLabel(context),
                destructive: true,
                onTap: () => _resetScopedKeys('/api/system/events', const [
                  'friend_policy',
                  'friend_keyword',
                  'group_invite_policy',
                  'group_invite_reject_blacklist',
                  'group_invite_reject_nonfriend',
                  ..._groupLicenseKeys,
                  'group_name_keyword_leave',
                ]),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// 事件响应、自动拉黑与退群、欢迎限流。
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

    final legacyRules = _globals.containsKey('listen_group_kick') &&
        (!_globals.containsKey('listen_other_dice_kick') ||
            !_globals.containsKey('leave_on_mute'));
    Widget rule(String key, IconData icon) {
      final title = context.tr('global_opts.$key');
      return StudioGroupedRow(
        leading: Icon(icon, size: 19, color: iconInk),
        title: title,
        titleMaxLines: 3,
        subtitle: legacyRules ? null : context.tr('global_opts.${key}_hint'),
        subtitleMaxLines: 5,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_hasAnyOverride(_globalOverrides, [key]))
              IconButton(
                tooltip: '${_scopeResetLabel(ctx)} · $title',
                icon: Icon(LucideIcons.rotateCcw, size: 16, color: iconInk),
                onPressed: _saving
                    ? null
                    : () => _resetScopedKeys('/api/system/global', [key]),
              ),
            V2Switch(
              key: ValueKey('group-rule-$key'),
              value: gBool(key),
              onChanged: _saving
                  ? null
                  : (v) => _saveScopedGlobalValues({key: v}),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('global_opts.event_response'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.userPlus, size: 19, color: iconInk),
              title: context.tr('global_opts.listen_group_request'),
              trailing: V2Switch(
                value: gBool('listen_group_request', defaultVal: true),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'listen_group_request': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.sparkles, size: 19, color: iconInk),
              title: context.tr('global_opts.listen_group_add'),
              trailing: V2Switch(
                value: gBool('listen_group_add', defaultVal: true),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'listen_group_add': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.userCheck, size: 19, color: iconInk),
              title: context.tr('global_opts.listen_friend_request'),
              trailing: V2Switch(
                value: gBool('listen_friend_request', defaultVal: true),
                onChanged: (v) =>
                    _saveScopedGlobalValues({'listen_friend_request': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.heartHandshake, size: 19, color: iconInk),
              title: context.tr('global_opts.listen_friend_add'),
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
          title: context.tr('app_native.ui.bot_basic_settings.s123'),
          footer: context.tr(legacyRules
              ? 'global_opts.legacy_group_rules'
              : 'global_opts.group_rule_info'),
          children: [
            rule('listen_group_kick', LucideIcons.shieldAlert),
            if (!legacyRules) rule('listen_other_dice_kick', LucideIcons.eye),
            rule('kicked_ban_inviter', LucideIcons.userX),
            rule('listen_group_ban', LucideIcons.volumeX),
            if (!legacyRules) rule('leave_on_mute', LucideIcons.logOut),
            rule('banned_ban_inviter', LucideIcons.userX),
            rule('leave_black_qq', LucideIcons.users),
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

    String fmtDays(int n) => n <= 0 ? context.tr('app_native.ui.bot_basic_settings.s130') : context.tr('app_native.ui.bot_basic_settings.s131', {'p0': '$n'});
    String fmtCount(int n, {String? zeroLabel, String unit = ''}) => n <= 0
        ? (zeroLabel ?? context.tr('app_native.ui.bot_basic_settings.s132'))
        : '$n$unit';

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
            return context.tr('app_native.ui.bot_basic_settings.s133', {'p0': '$max'});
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
          title: context.tr('friendclean.records'),
          footer: context.tr('friendclean.records_hint'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.clock, size: 19, color: iconInk),
              title: context.tr('friendclean.user_record_days'),
              value: fmtDays(_cleanupUserRecordDays),
              showChevron: true,
              onTap: () => editIntField(
                title: context.tr('friendclean.user_record_days'),
                desc: context.tr('friendclean.user_record_hint'),
                current: _cleanupUserRecordDays,
                max: 3650,
                onCommit: (v) => _saveCleanup(userRecordDays: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.database, size: 19, color: iconInk),
              title: context.tr('friendclean.group_record_days'),
              value: fmtDays(_cleanupGroupRecordDays),
              showChevron: true,
              onTap: () => editIntField(
                title: context.tr('friendclean.group_record_days'),
                desc: context.tr('friendclean.group_record_hint'),
                current: _cleanupGroupRecordDays,
                max: 3650,
                onCommit: (v) => _saveCleanup(groupRecordDays: v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: context.tr('friendclean.platform_actions'),
          footer: '${context.tr('friendclean.actions_hint')}\n${context.tr('friendclean.hint')}',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.userMinus, size: 19, color: iconInk),
              title: context.tr('friendclean.days'),
              value: fmtDays(_cleanupDays),
              showChevron: true,
              onTap: () => editIntField(
                title: context.tr('friendclean.days'),
                desc: context.tr('friendclean.days_hint'),
                current: _cleanupDays,
                max: 3650,
                onCommit: (v) => _saveCleanup(days: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.logOut, size: 19, color: iconInk),
              title: context.tr('friendclean.group_days'),
              value: fmtDays(_cleanupGroupDays),
              showChevron: true,
              onTap: () => editIntField(
                title: context.tr('friendclean.group_days'),
                desc: context.tr('friendclean.group_days_hint'),
                current: _cleanupGroupDays,
                max: 3650,
                onCommit: (v) => _saveCleanup(groupDays: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.users, size: 19, color: iconInk),
              title: context.tr('friendclean.max_group_size'),
              value: fmtCount(_cleanupMaxGroupSize, unit: context.tr('common.people_unit')),
              showChevron: true,
              onTap: () => editIntField(
                title: context.tr('friendclean.max_group_size'),
                desc: context.tr('friendclean.max_size_hint'),
                current: _cleanupMaxGroupSize,
                max: 1000000,
                onCommit: (v) => _saveCleanup(maxGroupSize: v),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.gauge, size: 19, color: iconInk),
              title: context.tr('friendclean.group_limit'),
              value: fmtCount(
                _cleanupGroupLimit,
                zeroLabel: context.tr('app_native.ui.bot_basic_settings.s132'),
                unit: context.tr('app_native.ui.bot_basic_settings.s154'),
              ),
              showChevron: true,
              onTap: () => editIntField(
                title: context.tr('friendclean.group_limit'),
                desc: context.tr('friendclean.group_limit_hint'),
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

    final exprModes = [
      ('enhanced', context.tr('settings.expression_enhanced')),
      ('compatible', context.tr('settings.expression_compatible')),
      ('original', context.tr('settings.expression_original')),
      ('custom', context.tr('settings.expression_custom')),
    ];
    String exprLabel(String m) {
      for (final (k, v) in exprModes) {
        if (k == m) return v;
      }
      return m;
    }

    final msgFormats = [
      ('traditional', context.tr('settings.message_style_traditional')),
      ('standard', context.tr('settings.message_style_standard')),
      ('visual', context.tr('settings.message_style_visual')),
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
    final snBanner = normalizeSnStyle(_globals['qq_sn_banner']);
    final deckHideUnderscore = gBool('deck_hide_underscore');
    final apiEnabled = gBool('api_enabled');
    final apiTimeout = '${_globals['api_timeout'] ?? 10}';
    final directBind = gBool('allow_official_direct_bind');

    final responseSwitchDefs = <(String, String, String)>[
      ('silent_global', context.tr('global_opts.silent_global'), context.tr('global_opts.silent_global_hint')),
      ('disabled_jrrp', context.tr('global_opts.disabled_jrrp'), ''),
      ('disabled_me', context.tr('global_opts.disabled_me'), ''),
      ('disabled_deck', context.tr('global_opts.disabled_deck'), ''),
      ('disabled_draw', context.tr('global_opts.disabled_draw'), ''),
      ('disabled_send', context.tr('global_opts.disabled_send'), ''),
      ('disabled_help', context.tr('global_opts.disabled_help'), ''),
      ('listen_at_when_off', context.tr('global_opts.listen_at_when_off'), context.tr('global_opts.listen_at_when_off_hint')),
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
          title: context.tr('app_native.ui.bot_basic_settings.s172'),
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
                            final allEngines = [
                              ('dicenext', context.tr('settings.expression_engine_dicenext')),
                              ('onedice', context.tr('settings.expression_engine_onedice')),
                              ('dicescript', context.tr('settings.expression_engine_dicescript')),
                            ];
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                StudioGroupedSection(
                                  title: context.tr('settings.expression_mode'),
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
                                    title: context.tr('settings.expression_order'),
                                    footer: context.tr('app_native.ui.bot_basic_settings.s178'),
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
                                        title: _scopeResetLabel(context),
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
              title: context.tr('settings.message_format_title'),
              value: msgFmtLabel(currentFmt),
              valueColor: _hasAnyOverride(_globalOverrides, ['message_format'])
                  ? tokens.destructive
                  : null,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: context.tr('settings.message_format_title'),
                        builder: (_) => StudioSettingsChoicePage<String>(
                          sectionTitle: context.tr('settings.message_style_label'),
                          footer: [
                            context.tr(_scope == 'global'
                                ? 'settings.message_format_desc_global'
                                : 'settings.message_format_desc_scoped'),
                            context.tr('settings.message_style_fallback'),
                          ].join('\n\n'),
                          selectedValue: currentFmt,
                          options: [
                            for (final (k, v) in msgFormats)
                              StudioChoiceOption<String>(
                                value: k,
                                label: v,
                                subtitle: context.tr('settings.message_style_${k}_desc'),
                              ),
                          ],
                          onSelected: (chosen) => _saveScopedGlobalValues({
                            'message_format': chosen,
                          }),
                        ),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.bot, size: 19, color: iconInk),
              title: context.tr('bot_message.title'),
              value: botMsg.isEmpty ? context.tr('visual_editor.default_text') : botMsg,
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.openFormEditor(
                        ctx,
                        title: context.tr('bot_message.title'),
                        description: '${context.tr('bot_message.description')}\n${context.tr('bot_message.migration_help')}',
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'bot_header',
                            label: context.tr('bot_message.header'),
                            initialValue: botHeader,
                          ),
                          StudioFormFieldSpec(
                            key: 'bot_msg',
                            label: context.tr('bot_message.message'),
                            initialValue: botMsg,
                            maxLines: 4,
                            autofocus: true,
                          ),
                        ],
                        validator: (v) => v.values.any(
                          (text) => utf8.encode(text).length > 65536,
                        )
                            ? context.tr('bot_message.too_long')
                            : null,
                        onSave: (v) => _saveScopedGlobalValues({
                          'bot_header': (v['bot_header'] ?? '').trim(),
                          'bot_msg': (v['bot_msg'] ?? '').trim(),
                        }),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.code, size: 19, color: iconInk),
              title: context.tr('settings.nick_wrap'),
              value: context.tr('app_native.ui.bot_basic_settings.s190', {'p0': _nickPre, 'p1': _nickSuf}),
              valueMono: true,
              showChevron: true,
              onTap: _saving || nav == null
                  ? null
                  : () => nav.openFormEditor(
                        ctx,
                        title: context.tr('settings.nick_wrap'),
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'prefix',
                            label: context.tr('app_native.ui.bot_basic_settings.s191'),
                            initialValue: _nickPre,
                            autofocus: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'suffix',
                            label: context.tr('app_native.ui.bot_basic_settings.s192'),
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
              key: const ValueKey('bot-sn-banner-row'),
              leading: Icon(LucideIcons.creditCard, size: 19, color: iconInk),
              title: context.tr('qq_sn.title'),
              value: context.tr('qq_sn.$snBanner'),
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: context.tr('qq_sn.title'),
                        builder: (_) => ListenableBuilder(
                          listenable: _revision,
                          builder: (_, _) => SnBannerSettingsPage(
                            resetLabel: _scopeResetLabel(context),
                            values: _globals,
                            onSave: _saveScopedGlobalValues,
                            onReset: _hasAnyOverride(_globalOverrides, _snKeys)
                                ? () => _resetScopedKeys(
                                      '/api/system/global',
                                      _snKeys,
                                    )
                                : null,
                          ),
                        ),
                      ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // 2. Reply Behavior & Long-Message Controls
        StudioGroupedSection(
          title: context.tr('app_native.ui.bot_basic_settings.s202'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.reply, size: 19, color: iconInk),
              title: l10n.t('settings.quote_reply'),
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
              title: l10n.t('settings.auto_card'),
              trailing: V2Switch(
                value: _autoCard,
                onChanged: (v) async {
                  _bump(() => _autoCard = v);
                  await _savePut('/api/system/auto-card', {'enabled': v});
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.refreshCw, size: 19, color: iconInk),
              title: l10n.t('settings.sn_auto'),
              subtitle: _snAutoSupported
                  ? null
                  : l10n.t('app_native.compat.feature_needs_newer_core'),
              trailing: V2Switch(
                value: _snAuto,
                onChanged: _snAutoSupported
                    ? (v) async {
                        _bump(() => _snAuto = v);
                        await _savePut('/api/system/sn-auto', {'enabled': v});
                      }
                    : null,
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.repeat, size: 19, color: iconInk),
              title: l10n.t('settings.respond_self'),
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
              title: l10n.t('settings.roll_reason_off'),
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
              title: l10n.t('settings.forward_long'),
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
                title: context.tr('settings.forward_threshold'),
                value: context.tr('app_native.ui.bot_basic_settings.s204', {'p0': _forwardThreshold}),
                valueMono: true,
                showChevron: true,
                onTap: _saving || nav == null
                    ? null
                    : () => nav.openFormEditor(
                          ctx,
                          title: context.tr('settings.forward_threshold'),
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'threshold',
                              label: context.tr('settings.forward_threshold'),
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
              title: l10n.t('settings.seg_enabled'),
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
                title: context.tr('settings.seg_len'),
                value: context.tr('app_native.ui.bot_basic_settings.s204', {'p0': _segLen}),
                valueMono: true,
                showChevron: true,
                onTap: _saving || nav == null
                    ? null
                    : () => nav.openFormEditor(
                          ctx,
                          title: context.tr('settings.seg_len'),
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'len',
                              label: context.tr('settings.seg_len'),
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
          title: context.tr('app_native.ui.bot_basic_settings.s209'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.toggleRight, size: 19, color: iconInk),
              title: context.tr('global_opts.response_switches'),
              value: activeSwitchCount > 0
                  ? context.tr('app_native.ui.bot_basic_settings.s211', {'p0': '$activeSwitchCount'})
                  : context.tr('app_native.ui.bot_basic_settings.s212'),
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: context.tr('global_opts.response_switches'),
                        builder: (_) => ListenableBuilder(
                          listenable: _revision,
                          builder: (c, _) => StudioGroupedSection(
                            title: context.tr('global_opts.response_switches'),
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
              title: context.tr('global_opts.deck_hide_underscore'),
              subtitle: context.tr('global_opts.deck_hide_underscore_hint'),
              trailing: V2Switch(
                value: deckHideUnderscore,
                onChanged: (v) =>
                    _saveScopedGlobalValues({'deck_hide_underscore': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.webhook, size: 19, color: iconInk),
              title: context.tr('global_opts.api_enabled'),
              subtitle: context.tr('global_opts.api_enabled_hint'),
              trailing: V2Switch(
                value: apiEnabled,
                onChanged: (v) => _saveScopedGlobalValues({'api_enabled': v}),
              ),
            ),
            if (apiEnabled)
              StudioGroupedRow(
                leading: Icon(LucideIcons.timer, size: 19, color: iconInk),
                title: context.tr('app_native.ui.bot_basic_settings.s216'),
                value: '${apiTimeout}s',
                valueMono: true,
                showChevron: true,
                onTap: nav == null
                    ? null
                    : () => nav.openFormEditor(
                          ctx,
                          title: context.tr('global_opts.api_timeout'),
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'timeout',
                              label: context.tr('app_native.ui.bot_basic_settings.s218'),
                              initialValue: apiTimeout,
                              keyboardType: TextInputType.number,
                              monospace: true,
                              autofocus: true,
                            ),
                          ],
                          validator: (v) {
                            final n = int.tryParse((v['timeout'] ?? '').trim());
                            if (n == null || n < 1 || n > 30) {
                              return context.tr('app_native.ui.bot_basic_settings.s219');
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
              title: context.tr('global_opts.official_direct_bind'),
              subtitle: context.tr('global_opts.official_direct_bind_hint'),
              trailing: V2Switch(
                value: directBind,
                onChanged: (v) async {
                  if (v) {
                    final confirm = await showDialog<bool>(
                      context: ctx,
                      builder: (dCtx) => StudioDialog(
                        backgroundColor: tokens.card,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(tokens.radius2Xl),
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
                                  context.tr('global_opts.high_risk'),
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.destructive,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                SkinDialogBody(
                                  margin: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    context.tr('global_opts.official_direct_bind_confirm'),
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      height: 1.5,
                                      color: tokens.mutedForeground,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    V2Button(
                                      variant: V2ButtonVariant.ghost,
                                      size: V2ButtonSize.md,
                                      label: context.tr('common.cancel'),
                                      onPressed: () =>
                                          Navigator.of(dCtx).pop(false),
                                    ),
                                    const SizedBox(width: 8),
                                    V2Button(
                                      variant: V2ButtonVariant.destructive,
                                      size: V2ButtonSize.md,
                                      label: context.tr('global_opts.enable_anyway'),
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

    final chatPersist = _globals['chat_persist'] == true;
    final chatKeepDays = '${_globals['chat_retention_days'] ?? 7}';
    final rollStatsKeep = '${_globals['roll_stats_keep_days'] ?? 0}';
    final perfKeep = '${_globals['performance_keep_days'] ?? 30}';

    String imgSendLabel(String m) =>
        m == 'httpurl' ? context.tr('settings.imgsend_httpurl') : context.tr('settings.imgsend_base64');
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
          title: context.tr('app_native.ui.bot_basic_settings.s231'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.image, size: 19, color: iconInk),
              title: context.tr('settings.save_images'),
              trailing: V2Switch(
                value: saveLogImages,
                onChanged: (v) =>
                    _saveScopedGlobalValues({'save_log_images': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.send, size: 19, color: iconInk),
              title: context.tr('settings.imgsend_title'),
              value: imgSendLabel(imgSendMode),
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: context.tr('settings.imgsend_title'),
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
                                  title: context.tr('app_native.ui.bot_basic_settings.s233'),
                                  children: [
                                    for (final (k, lbl) in [
                                      ('base64', context.tr('settings.imgsend_base64')),
                                      ('httpurl', context.tr('settings.imgsend_httpurl')),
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
                                    title: context.tr('settings.imgsend_host'),
                                    children: [
                                      StudioGroupedRow(
                                        title: context.tr('settings.imgsend_host'),
                                        value: host.isEmpty ? 'localhost' : host,
                                        valueMono: host.isNotEmpty,
                                        showChevron: true,
                                        onTap: () => nav.openFormEditor(
                                          c,
                                          title: context.tr('settings.imgsend_host'),
                                          description: context.tr('settings.imgsend_host_hint'),
                                          saveLabel: l10n.t('common.save'),
                                          cancelLabel: l10n.t('common.cancel'),
                                          fields: [
                                            StudioFormFieldSpec(
                                              key: 'host',
                                              label: context.tr('settings.imgsend_host'),
                                              initialValue: host,
                                              hintText:
                                                  '192.168.1.5:18088',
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
              title: context.tr('settings.imghost_title'),
              value: imageHostModeLabel(context, imgHost),
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.pushPage(
                        title: context.tr('settings.imghost_title'),
                        builder: (_) => ListenableBuilder(
                          listenable: _revision,
                          builder: (c, _) => ImageHostSettingsPage(
                            resetLabel: _scopeResetLabel(context),
                            host: _globals['image_host'] is Map
                                ? Map<String, dynamic>.from(
                                    _globals['image_host'] as Map,
                                  )
                                : const {},
                            onSave: (host) =>
                                _saveScopedGlobalValues({'image_host': host}),
                            onReset: _hasAnyOverride(
                              _globalOverrides,
                              const ['image_host'],
                            )
                                ? () => _resetScopedKeys(
                                      '/api/system/global',
                                      const ['image_host'],
                                    )
                                : null,
                          ),
                        ),
                      ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: context.tr('app_native.ui.bot_basic_settings.s250'),
          footer: context.tr('app_native.ui.bot_basic_settings.s251'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.messageSquare, size: 19, color: iconInk),
              title: context.tr('chatcfg.persist'),
              trailing: V2Switch(
                value: chatPersist,
                onChanged: (v) => _saveScopedGlobalValues({'chat_persist': v}),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.calendarClock, size: 19, color: iconInk),
              title: context.tr('chatcfg.days'),
              value: chatKeepDays == '0' ? context.tr('app_native.ui.bot_basic_settings.s254') : context.tr('app_native.ui.bot_basic_settings.s131', {'p0': chatKeepDays}),
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.openFormEditor(
                        ctx,
                        title: context.tr('chatcfg.days'),
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'days',
                            label: context.tr('app_native.ui.bot_basic_settings.s255'),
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
                title: context.tr('statistics.roll_retention'),
                value: rollStatsKeep == '0' ? context.tr('app_native.ui.bot_basic_settings.s254') : context.tr('app_native.ui.bot_basic_settings.s131', {'p0': rollStatsKeep}),
                showChevron: true,
                onTap: nav == null
                    ? null
                    : () => nav.openFormEditor(
                          ctx,
                          title: context.tr('statistics.roll_retention'),
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'days',
                              label: context.tr('app_native.ui.bot_basic_settings.s255'),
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
                title: context.tr('statistics.perf_retention'),
                value: perfKeep == '0' ? context.tr('app_native.ui.bot_basic_settings.s254') : context.tr('app_native.ui.bot_basic_settings.s131', {'p0': perfKeep}),
                showChevron: true,
                onTap: nav == null
                    ? null
                    : () => nav.openFormEditor(
                          ctx,
                          title: context.tr('statistics.perf_retention'),
                          saveLabel: l10n.t('common.save'),
                          cancelLabel: l10n.t('common.cancel'),
                          fields: [
                            StudioFormFieldSpec(
                              key: 'days',
                              label: context.tr('app_native.ui.bot_basic_settings.s255'),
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
                title: _scopeResetLabel(context),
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

class _AddMasterSubPage extends StatefulWidget {
  const _AddMasterSubPage({
    super.key,
    required this.initialPlatform,
    required this.initialAdapterId,
    required this.adapters,
    required this.onSubmit,
  });

  final String initialPlatform;
  final String initialAdapterId;
  final List<BotAdapter> adapters;
  final Future<bool> Function(String platform, String id, String adapterId)
      onSubmit;

  @override
  State<_AddMasterSubPage> createState() => _AddMasterSubPageState();
}

class _AddMasterSubPageState extends State<_AddMasterSubPage>
    with StudioFormBodyState<_AddMasterSubPage> {
  late String _platform;
  late String _adapterId;
  final TextEditingController _idCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _platform = widget.initialPlatform;
    _adapterId = widget.initialAdapterId;
    _idCtrl.addListener(formChanged);
  }

  void _setPlatform(String code) {
    _platform = code;
    if (!widget.adapters
        .any((a) => a.id == _adapterId && a.chatPlatform == code)) {
      _adapterId = '';
    }
  }

  @override
  void dispose() {
    _idCtrl.dispose();
    super.dispose();
  }

  @override
  bool get canSubmit => _idCtrl.text.trim().isNotEmpty;

  @override
  Future<bool> submit() =>
      widget.onSubmit(_platform, _idCtrl.text.trim(), _adapterId);

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final matchingAdapters =
        widget.adapters.where((a) => a.chatPlatform == _platform).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('adapters.detail_platform'),
          children: [
            for (final (code, label) in _scopePlatforms)
              StudioGroupedRow(
                leading: PlatformSvgIcon(platform: code, size: 18),
                title: label,
                trailing: _platform == code
                    ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                    : const SizedBox(width: 18),
                onTap: () => setState(() => _setPlatform(code)),
              ),
          ],
        ),
        if (matchingAdapters.isNotEmpty) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: context.tr('app_native.ui.bot_basic_settings.s259'),
            children: [
              StudioGroupedRow(
                title: context.tr('app_native.ui.bot_basic_settings.s260'),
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
          title: context.tr('settings.heartbeat_master_qq'),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: StudioAccountField(
                controller: _idCtrl,
                kind: StudioAccountKind.user,
                autofocus: true,
                hintText: '123456789',
                onPicked: (a) {
                  if (_scopePlatforms.any((p) => p.$1 == a.platform)) {
                    setState(() => _setPlatform(a.platform));
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}
