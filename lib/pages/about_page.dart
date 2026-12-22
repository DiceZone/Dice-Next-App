import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_models.dart';
import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../update/app_update_section.dart';
import '../update/app_updater.dart';
import '../update/release_feed.dart';
import '../widgets/about_badge.dart';
import '../widgets/draggable_panel.dart';
import '../widgets/v2_ui.dart';

const String _kAppVersion = appVersion;

const List<(String, String)> _acknowledgments = [
  ('CatOfficial', 'https://github.com/CatOfficial'),
  ('Dice!', 'https://github.com/Dice-Developer-Team/Dice'),
  ('LLOneBot', 'https://github.com/LLOneBot/LLOneBot'),
  ('MaiBot', 'https://github.com/MaiM-with-u/MaiBot'),
  ('NapCat', 'https://github.com/NapNeko/NapCatQQ'),
  ('OlivOS', 'https://github.com/OlivOS-Team/OlivOS'),
  ('SealDice', 'https://github.com/sealdice/sealdice-core'),
  ('SnowLuma', 'https://github.com/SnowLuma'),
];

String _clientPlatformLabel() {
  if (kIsWeb) return 'Web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'Android',
    TargetPlatform.macOS => 'macOS',
    TargetPlatform.windows => 'Windows',
    TargetPlatform.linux => 'Linux',
    TargetPlatform.iOS => 'iOS',
    TargetPlatform.fuchsia => 'Fuchsia',
  };
}

/// Software Updates settings panel (`软件更新` / `Software Updates`).
///
/// Opens directly to the Client Update view, followed by a "Core Update" entry
/// card below. When connected to an inseparable local bundled core (macOS `.app`
/// with embedded core or Android bundled APK), the Core Update entry is disabled
/// with an explanation that the core updates together with the client above.
/// When connected to a remote core, a standalone core, or a separable bundled
/// core (Windows / Linux), tapping the Core Update entry opens [CoreUpdatePage].
class UpdateSettingsView extends StatefulWidget {
  const UpdateSettingsView({super.key});

  @override
  State<UpdateSettingsView> createState() => _UpdateSettingsViewState();
}

class _UpdateSettingsViewState extends State<UpdateSettingsView> {
  final AppUpdater _updater = AppUpdater.instance;

  @override
  void initState() {
    super.initState();
    _updater.resolveTarget().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _openCoreUpdates(BuildContext context, AppLocalizations l10n) {
    final title = l10n.t('about.core_update_section');
    final nav = StudioSettingsNavScope.maybeOf(context);
    if (nav != null) {
      nav.pushPage(
        title: title,
        builder: (_) => const CoreUpdatePage(),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: const SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: CoreUpdatePage(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final app = context.watch<AppState>();
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final disabledInk = tokens.mutedForeground.withValues(alpha: 0.45);

    return ListenableBuilder(
      listenable: _updater,
      builder: (context, _) {
        final target = _updater.target;
        final coreLockedInApp = app.isConnectedToBundledCore &&
            (target?.isBundledInseparable == true);
        final activeName = app.activeConnection?.name.trim() ?? '';
        final targetSubtitle = activeName.isNotEmpty && activeName != app.coreUrl
            ? '$activeName · ${app.coreUrl}'
            : app.coreUrl;
        final coreFooter = coreLockedInApp
            ? l10n.t('app_native.app_update.core_in_app')
            : (app.isConnectedToRemoteCore
                ? l10n.t('app_native.app_update.core_remote_entry_hint')
                : l10n.t('app_native.app_update.core_separable_entry_hint'));

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppUpdateSection(),
            StudioGroupedSection(
              title: l10n.t('about.core_update_section'),
              footer: coreFooter,
              children: [
                StudioGroupedRow(
                  leading: Icon(
                    LucideIcons.server,
                    size: 19,
                    color: coreLockedInApp ? disabledInk : iconInk,
                  ),
                  title: l10n.t('about.core_update_section'),
                  titleColor: coreLockedInApp ? disabledInk : null,
                  subtitle: coreLockedInApp ? null : targetSubtitle,
                  badge: !coreLockedInApp && app.coreUpdateAvailable
                      ? V2Badge(
                          label: l10n.t('about.update_available'),
                          variant: V2BadgeVariant.warning,
                          dot: true,
                        )
                      : null,
                  value: coreLockedInApp
                      ? l10n.t('app_native.app_update.core_follows_client')
                      : (app.coreVersion?.formatted() ?? ''),
                  valueMono: !coreLockedInApp,
                  showChevron: !coreLockedInApp,
                  onTap: coreLockedInApp
                      ? null
                      : () => _openCoreUpdates(context, l10n),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Core Update subpage targeting the currently connected core (remote core,
/// standalone core, or separable desktop bundled core).
class CoreUpdatePage extends StatefulWidget {
  const CoreUpdatePage({super.key});

  @override
  State<CoreUpdatePage> createState() => _CoreUpdatePageState();
}

class _CoreUpdatePageState extends State<CoreUpdatePage> {
  VersionInfo? _status;
  UpdateStatus? _update;
  final ValueNotifier<UpdateStatus?> _updateNotifier =
      ValueNotifier<UpdateStatus?>(null);
  String? _loadedCoreUrl;
  String? _loadError;
  bool _loading = true;
  bool _actionBusy = false;
  Timer? _pollTimer;
  Future<Uri?>? _browserDownload;

  void _setUpdate(UpdateStatus? next) {
    final downloadAttempted = const {'connecting', 'downloading'}.contains(_update?.phase) ||
        (next?.totalBytes ?? 0) > 0;
    _browserDownload = null;
    if (next != null && next.phase == 'error' && downloadAttempted &&
        !next.error.toLowerCase().contains('mismatch')) {
      _browserDownload = ReleaseFeed().coreBrowserDownload(
        tag: next.latest?.tag ?? '',
        name: next.latest?.assetName ?? '',
        source: next.settings?.source ?? 'auto',
        customMirror: next.settings?.customMirror ?? '',
      );
    }
    _update = next;
    _updateNotifier.value = next;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final currentUrl = context.watch<AppState>().coreUrl;
    if (_loadedCoreUrl != currentUrl) {
      _loadedCoreUrl = currentUrl;
      _pollTimer?.cancel();
      _pollTimer = null;
      _status = null;
      _setUpdate(null);
      _loadError = null;
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _loadedCoreUrl == currentUrl) {
          unawaited(_load());
        }
      });
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _updateNotifier.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final app = context.read<AppState>();
    final requestUrl = app.coreUrl;
    final initialLoad = _status == null && _update == null;
    setState(() {
      if (initialLoad) _loading = true;
      _loadError = null;
    });
    String? updateErr;
    try {
      final results = await Future.wait<dynamic>([
        app.api
            .fetchSystemStatus()
            .then<VersionInfo?>((v) => v)
            .catchError((_) => null),
        app.api
            .fetchUpdateStatus()
            .then<UpdateStatus?>((v) => v)
            .catchError((Object e) {
          updateErr = '$e';
          return null;
        }),
      ]);
      if (!mounted || requestUrl != app.coreUrl) return;
      final st = results[0] as VersionInfo?;
      final upd = results[1] as UpdateStatus?;
      setState(() {
        _status = st;
        _setUpdate(upd);
        _loadError = upd == null ? updateErr : null;
        _loading = false;
      });
      _syncPoll(upd, requestUrl);
    } catch (e) {
      if (mounted && requestUrl == app.coreUrl) {
        setState(() {
          _loadError = '$e';
          _loading = false;
        });
      }
    }
  }

  void _syncPoll(UpdateStatus? upd, String targetUrl) {
    final app = context.read<AppState>();
    if (!app.enableWs) return;
    if (upd != null && upd.isBusy) {
      _pollTimer ??= Timer.periodic(const Duration(seconds: 2), (_) async {
        if (!mounted || app.coreUrl != targetUrl) {
          _pollTimer?.cancel();
          _pollTimer = null;
          return;
        }
        try {
          final next = await app.api.fetchUpdateStatus();
          if (!mounted || app.coreUrl != targetUrl) return;
          setState(() {
            _setUpdate(next);
            _loadError = null;
          });
          if (!next.isBusy) {
            _pollTimer?.cancel();
            _pollTimer = null;
          }
        } catch (_) {}
      });
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _runUpdateAction(String action) async {
    final app = context.read<AppState>();
    final requestUrl = app.coreUrl;
    final l10n = AppLocalizations.of(context);
    if (action == 'check' && _update?.isBusy == true) {
      await _load();
      return;
    }
    setState(() => _actionBusy = true);
    try {
      final next = await app.api.runUpdateAction(action);
      if (!mounted || requestUrl != app.coreUrl) return;
      setState(() {
        _setUpdate(next);
        _loadError = null;
      });
      _syncPoll(next, requestUrl);
    } on ApiException catch (e) {
      if (!mounted || requestUrl != app.coreUrl) return;
      if (e.message.toLowerCase().contains('already running')) {
        await _load();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${l10n.t('common.operation_fail')}: ${e.message}'),
          ),
        );
      }
    } catch (e) {
      if (mounted && requestUrl == app.coreUrl) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${l10n.t('common.operation_fail')}: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  /// Writes changed automatic-update settings to the core. Success is silent;
  /// a rejected value is reported and the panel reloads the stored settings.
  Future<void> _saveSettings(
    Map<String, Object> values, {
    AppState? appOverride,
    AppLocalizations? l10nOverride,
    ScaffoldMessengerState? messengerOverride,
  }) async {
    final app = appOverride ?? (mounted ? context.read<AppState>() : null);
    if (app == null) return;
    final requestUrl = app.coreUrl;
    final l10n = l10nOverride ?? (mounted ? AppLocalizations.of(context) : null);
    final messenger =
        messengerOverride ?? (mounted ? ScaffoldMessenger.maybeOf(context) : null);
    try {
      final next = await app.api.saveUpdateSettings(values);
      if (!mounted || requestUrl != app.coreUrl) return;
      setState(() => _setUpdate(next));
      _syncPoll(next, requestUrl);
    } catch (e) {
      if (messenger != null) {
        final prefix = l10n?.t('common.operation_fail') ?? 'Operation failed';
        messenger.showSnackBar(
          SnackBar(content: Text('$prefix: $e')),
        );
      }
      if (mounted && requestUrl == app.coreUrl) {
        await _load();
      }
    }
  }

  Future<bool> _deletePendingPackage({
    AppState? appOverride,
    AppLocalizations? l10nOverride,
    ScaffoldMessengerState? messengerOverride,
  }) async {
    final app = appOverride ?? (mounted ? context.read<AppState>() : null);
    if (app == null) return false;
    final requestUrl = app.coreUrl;
    final l10n = l10nOverride ?? (mounted ? AppLocalizations.of(context) : null);
    final messenger =
        messengerOverride ?? (mounted ? ScaffoldMessenger.maybeOf(context) : null);
    try {
      final next = await app.api.deletePendingUpdate();
      if (mounted && requestUrl == app.coreUrl) {
        setState(() {
          _setUpdate(next);
          _loadError = null;
        });
        _syncPoll(next, requestUrl);
      }
      if (messenger != null) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(l10n?.t('about.package_deleted') ?? 'Deleted'),
          ),
        );
      }
      return true;
    } catch (e) {
      if (messenger != null) {
        final prefix = l10n?.t('common.operation_fail') ?? 'Operation failed';
        messenger.showSnackBar(
          SnackBar(content: Text('$prefix: $e')),
        );
      }
      return false;
    }
  }

  void _openPackageDetail(BuildContext context, AppLocalizations l10n) {
    final title = l10n.t('about.package_detail_title');
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final nav = StudioSettingsNavScope.maybeOf(context);
    Widget buildDetail(BuildContext ctx) => ValueListenableBuilder<UpdateStatus?>(
          valueListenable: _updateNotifier,
          builder: (_, latest, _) => _CoreUpdatePackagePage(
            initialStatus: latest ?? _update,
            onDeletePending: () => _deletePendingPackage(
              appOverride: app,
              l10nOverride: l10n,
              messengerOverride: messenger,
            ),
            readLatestStatus: () => _updateNotifier.value ?? _update,
          ),
        );
    if (nav != null) {
      nav.pushPage(title: title, builder: buildDetail);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: buildDetail(ctx),
          ),
        ),
      ),
    );
  }

  void _openCoreUpdateSettings(BuildContext context, AppLocalizations l10n) {
    final title = l10n.t('about.update_settings');
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final nav = StudioSettingsNavScope.maybeOf(context);
    Future<void> save(Map<String, Object> values) => _saveSettings(
          values,
          appOverride: app,
          l10nOverride: l10n,
          messengerOverride: messenger,
        );
    Widget buildSettingsPage(BuildContext ctx) =>
        ValueListenableBuilder<UpdateStatus?>(
          valueListenable: _updateNotifier,
          builder: (pageCtx, latest, _) {
            final upd = latest ?? _update;
            final cfg = upd?.settings;
            if (upd == null || cfg == null) {
              return const SizedBox.shrink();
            }
            return _buildSettingsSection(
              pageCtx,
              upd,
              cfg,
              l10n,
              save,
            );
          },
        );
    if (nav != null) {
      nav.pushPage(title: title, builder: buildSettingsPage);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: buildSettingsPage(ctx),
          ),
        ),
      ),
    );
  }

  String _coreSettingsSummary(UpdateSettings cfg, AppLocalizations l10n) {
    final src = l10n.t('about.source_${cfg.source}');
    if (!cfg.autoCheck) {
      return '${l10n.t('app_native.app_update.auto_check_off')} · $src';
    }
    final hours = l10n.t('about.update_hours', {'count': '${cfg.intervalHours}'});
    return '$hours · $src';
  }

  void _openChoice<T>(
    BuildContext hostContext, {
    required String title,
    String? footer,
    required T selected,
    required List<StudioChoiceOption<T>> options,
    required Future<void> Function(T value) onSelected,
  }) {
    final nav = StudioSettingsNavScope.maybeOf(hostContext);
    if (nav != null) {
      nav.pushPage(
        title: title,
        builder: (_) => StudioSettingsChoicePage<T>(
          sectionTitle: title,
          footer: footer,
          selectedValue: selected,
          options: options,
          onSelected: onSelected,
        ),
      );
      return;
    }
    Navigator.of(hostContext).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: StudioSettingsChoicePage<T>(
              sectionTitle: title,
              footer: footer,
              selectedValue: selected,
              options: options,
              popOnSelect: false,
              onSelected: (value) async {
                await onSelected(value);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
          ),
        ),
      ),
    );
  }

  void _editMirror(
    BuildContext hostContext,
    UpdateSettings cfg,
    Future<void> Function(Map<String, Object>) save, {
    bool switchSource = false,
  }) {
    final nav = StudioSettingsNavScope.maybeOf(hostContext);
    final l10n = AppLocalizations.of(hostContext);
    final fields = [
      StudioFormFieldSpec(
        key: 'customMirror',
        label: l10n.t('about.update_custom_mirror'),
        initialValue: cfg.customMirror,
        hintText: l10n.t('about.custom_mirror_placeholder'),
        keyboardType: TextInputType.url,
        monospace: true,
      ),
    ];
    String? validator(Map<String, String> v) {
      final url = (v['customMirror'] ?? '').trim();
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        return l10n.t('about.custom_mirror_desc');
      }
      return null;
    }

    Future<void> onSave(Map<String, String> v) => save({
          'customMirror': (v['customMirror'] ?? '').trim(),
          if (switchSource) 'source': 'custom',
        });

    if (nav != null) {
      nav.openFormEditor(
        hostContext,
        title: l10n.t('about.update_custom_mirror'),
        description: l10n.t('about.custom_mirror_desc'),
        saveLabel: l10n.t('common.save'),
        fields: fields,
        validator: validator,
        onSave: onSave,
      );
      return;
    }
    showStudioFormDialog(
      hostContext,
      title: l10n.t('about.update_custom_mirror'),
      description: l10n.t('about.custom_mirror_desc'),
      fields: fields,
      cancelLabel: l10n.t('common.cancel'),
      confirmLabel: l10n.t('common.save'),
      validator: validator,
      onSubmit: onSave,
    );
  }

  void _editInstallTime(
    BuildContext hostContext,
    UpdateSettings cfg,
    String timezone,
    Future<void> Function(Map<String, Object>) save,
  ) {
    final nav = StudioSettingsNavScope.maybeOf(hostContext);
    final l10n = AppLocalizations.of(hostContext);
    final pattern = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
    final fields = [
      StudioFormFieldSpec(
        key: 'installTime',
        label: l10n.t('about.update_install_time'),
        initialValue: cfg.installTime,
        hintText: '04:00',
        keyboardType: TextInputType.datetime,
        monospace: true,
      ),
    ];
    String? validator(Map<String, String> v) =>
        pattern.hasMatch((v['installTime'] ?? '').trim()) ? null : '00:00 – 23:59';
    Future<void> onSave(Map<String, String> v) =>
        save({'installTime': (v['installTime'] ?? '').trim()});

    if (nav != null) {
      nav.openFormEditor(
        hostContext,
        title: l10n.t('about.update_install_time'),
        description:
            l10n.t('about.update_install_timezone', {'timezone': timezone}),
        saveLabel: l10n.t('common.save'),
        fields: fields,
        validator: validator,
        onSave: onSave,
      );
      return;
    }
    showStudioFormDialog(
      hostContext,
      title: l10n.t('about.update_install_time'),
      description:
          l10n.t('about.update_install_timezone', {'timezone': timezone}),
      fields: fields,
      cancelLabel: l10n.t('common.cancel'),
      confirmLabel: l10n.t('common.save'),
      validator: validator,
      onSubmit: onSave,
    );
  }

  static String _timezoneLabel(int offsetMinutes) {
    final m = offsetMinutes.abs();
    String p2(int n) => n.toString().padLeft(2, '0');
    return 'UTC${offsetMinutes >= 0 ? '+' : '-'}${p2(m ~/ 60)}:${p2(m % 60)}';
  }

  /// The core's installation deadline in the core's own time zone, never the
  /// device's.
  static String _formatScheduledAt(int seconds, int offsetMinutes) {
    if (seconds <= 0) return '—';
    final dt = DateTime.fromMillisecondsSinceEpoch(
      (seconds + offsetMinutes * 60) * 1000,
      isUtc: true,
    );
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${p2(dt.month)}-${p2(dt.day)} ${p2(dt.hour)}:${p2(dt.minute)} (${_timezoneLabel(offsetMinutes)})';
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var idx = 0;
    while (value >= 1024 && idx < units.length - 1) {
      value /= 1024;
      idx++;
    }
    return '${value.toStringAsFixed(idx == 0 ? 0 : 1)} ${units[idx]}';
  }

  String _middleEllipsis(String name, {int head = 11, int tail = 10}) {
    if (name.length <= head + tail + 1) return name;
    return '${name.substring(0, head)}…${name.substring(name.length - tail)}';
  }

  String _formatCheckedAt(int? ts, AppLocalizations l10n) {
    if (ts == null || ts <= 0) return l10n.t('about.not_checked');
    final dt = DateTime.fromMillisecondsSinceEpoch(
      ts > 100000000000 ? ts : ts * 1000,
    ).toLocal();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${p2(dt.month)}-${p2(dt.day)} ${p2(dt.hour)}:${p2(dt.minute)}:${p2(dt.second)}';
  }

  (String, V2BadgeVariant) _updateBadge(
    UpdateStatus? upd,
    AppLocalizations l10n,
  ) {
    if (upd == null) {
      if (_loadError != null) {
        return (l10n.t('about.phase_error'), V2BadgeVariant.danger);
      }
      return (l10n.t('common.loading'), V2BadgeVariant.neutral);
    }
    return switch (upd.phase) {
      'checking' => (l10n.t('about.phase_checking'), V2BadgeVariant.info),
      'connecting' => (l10n.t('about.phase_connecting'), V2BadgeVariant.info),
      'downloading' => (l10n.t('about.phase_downloading'), V2BadgeVariant.info),
      'verifying' => (l10n.t('about.phase_verifying'), V2BadgeVariant.info),
      'preparing' => (l10n.t('about.phase_preparing'), V2BadgeVariant.info),
      'staged' => upd.pendingIsOutdated
          ? (l10n.t('about.update_available'), V2BadgeVariant.warning)
          : (upd.scheduledInstallAt > 0
              ? (l10n.t('about.phase_scheduled'), V2BadgeVariant.success)
              : (l10n.t('about.phase_staged'), V2BadgeVariant.success)),
      'scheduled' => upd.pendingIsOutdated
          ? (l10n.t('about.update_available'), V2BadgeVariant.warning)
          : (l10n.t('about.phase_scheduled'), V2BadgeVariant.success),
      'downloaded' => (l10n.t('about.phase_downloaded'), V2BadgeVariant.success),
      'cancelled' => (l10n.t('about.phase_cancelled'), V2BadgeVariant.neutral),
      'installing' => (l10n.t('about.phase_installing'), V2BadgeVariant.info),
      'cancelling' => (l10n.t('about.phase_cancelling'), V2BadgeVariant.warning),
      'error' => (l10n.t('about.phase_error'), V2BadgeVariant.danger),
      _ when upd.canInstallPending =>
        (l10n.t('about.phase_staged'), V2BadgeVariant.success),
      _ => upd.updateAvailable
          ? (l10n.t('about.update_available'), V2BadgeVariant.warning)
          : (l10n.t('about.up_to_date'), V2BadgeVariant.success),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final app = context.watch<AppState>();

    if (_loading && _status == null && _update == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 48),
          child:
              CircularProgressIndicator(strokeWidth: 2, color: tokens.primary),
        ),
      );
    }

    final upd = _update;
    final currentVer = upd?.current ?? _status ?? app.coreVersion;
    final (badgeLabel, badgeVar) = _updateBadge(upd, l10n);
    final busy = _actionBusy || (upd?.isBusy ?? false);
    final canDownload = upd != null &&
        !busy &&
        upd.updateAvailable &&
        upd.downloadSupported &&
        !upd.latestStaged;
    // Only enable Install when a valid staged package is ready AND matches the
    // latest known release (prevents installing a stale/already-installed package).
    final canInstall = upd != null && !busy && upd.canInstallPending;

    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final disabledInk = tokens.mutedForeground.withValues(alpha: 0.45);
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final hasStagedPkg = upd?.pending == true;
    final stagedName = upd?.pendingAssetName.isNotEmpty == true
        ? upd!.pendingAssetName
        : (upd?.pendingTag.isNotEmpty == true ? upd!.pendingTag : '');
    final assetName = upd?.latest?.assetName;
    final assetSize = upd?.latest?.assetSize;
    final displayPkgName = hasStagedPkg && stagedName.isNotEmpty
        ? stagedName
        : (assetName ?? '');
    final displayPkgSize = hasStagedPkg && (upd?.pendingAssetSize ?? 0) > 0
        ? upd!.pendingAssetSize
        : (assetSize ?? 0);
    final hasPkg = displayPkgName.isNotEmpty || hasStagedPkg;
    final pkgShortName = displayPkgName.isNotEmpty
        ? _middleEllipsis(
            displayPkgName,
            head: isWide ? 14 : 7,
            tail: isWide ? 12 : 9,
          )
        : '—';
    final pkgSizeText =
        displayPkgSize > 0 ? ' (${_formatBytes(displayPkgSize)})' : '';
    final activeName = app.activeConnection?.name.trim() ?? '';
    final errorDetail = (upd?.error.isNotEmpty == true)
        ? upd!.error
        : (_loadError ?? '');
    final statusFooter = (upd != null && upd.isContainerBlocked)
        ? l10n.t('about.update_container_hint')
        : (upd != null && upd.pendingIsOutdated)
            ? l10n.t('about.package_outdated_hint', {
                'staged': upd.pendingTag,
                'latest': upd.latest?.tag ?? '',
              })
            : (upd != null && upd.isAndroid)
                ? l10n.t('about.update_android_hint')
                : (upd != null && !upd.installSupported)
                    ? l10n.t('about.direct_core_notice')
                    : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: l10n.t('about.core_update_section'),
          footer: statusFooter,
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.server, size: 19, color: iconInk),
              title: l10n.t('about.core_target_node'),
              subtitle: app.coreUrl,
              value: activeName.isNotEmpty ? activeName : '',
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.tag, size: 19, color: iconInk),
              title: l10n.t('about.current_version'),
              badge: V2Badge(label: badgeLabel, variant: badgeVar, dot: true),
              value: currentVer?.formatted() ?? '—',
              valueMono: true,
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.sparkles, size: 19, color: iconInk),
              title: l10n.t('about.latest_version'),
              value: upd?.latest?.tag ?? upd?.latest?.formatted() ?? '—',
              valueMono: true,
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.cpu, size: 19, color: iconInk),
              title: l10n.t('about.update_target'),
              value: (upd != null && upd.os.isNotEmpty)
                  ? '${upd.os}/${upd.arch}'
                  : '—',
              valueMono: true,
            ),
            if (upd?.source != null && upd!.source!.isNotEmpty)
              StudioGroupedRow(
                leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
                title: l10n.t('about.update_source_used'),
                value: upd.source!,
                valueMono: true,
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.clock, size: 19, color: iconInk),
              title: l10n.t('about.last_checked'),
              value: _formatCheckedAt(upd?.checkedAt, l10n),
            ),
            if (hasPkg)
              StudioGroupedRow(
                leading: Icon(LucideIcons.package, size: 19, color: iconInk),
                title: l10n.t('about.package'),
                badge: hasStagedPkg
                    ? V2Badge(
                        label: l10n.t(
                          upd!.pendingIsOutdated
                              ? 'about.package_outdated_badge'
                              : 'about.phase_downloaded',
                        ),
                        variant: upd.pendingIsOutdated
                            ? V2BadgeVariant.warning
                            : V2BadgeVariant.success,
                        dot: true,
                      )
                    : null,
                value: '$pkgShortName$pkgSizeText',
                valueMono: true,
                showChevron: true,
                onTap: () => _openPackageDetail(context, l10n),
              ),
            if (errorDetail.isNotEmpty)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: tokens.destructive.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(tokens.r(10)),
                    border: Border.all(
                      color: tokens.destructive.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        LucideIcons.circleAlert,
                        size: 16,
                        color: tokens.destructive,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          errorDetail,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.45,
                            color: tokens.destructive,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.t('common.copy'),
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          LucideIcons.copy,
                          size: 14,
                          color: tokens.destructive,
                        ),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: errorDetail));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(l10n.t('common.copied'))),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (upd != null && upd.phase == 'downloading') ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        height: 5,
                        child: LinearProgressIndicator(
                          value: upd.totalBytes > 0
                              ? (upd.downloadedBytes / upd.totalBytes)
                                  .clamp(0.0, 1.0)
                              : null,
                          backgroundColor: tokens.hairline,
                          valueColor: AlwaysStoppedAnimation(tokens.primary),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${_formatBytes(upd.downloadedBytes)} / ${_formatBytes(upd.totalBytes)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        color: tokens.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        StudioGroupedSection(
          footer: (upd != null && upd.pending && upd.scheduledInstallAt > 0)
              ? l10n.t('about.update_scheduled_pending', {
                  'tag': upd.pendingTag,
                  'time': _formatScheduledAt(
                      upd.scheduledInstallAt, upd.timezoneMinutes),
                })
              : null,
          children: [
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.refreshCw,
                size: 19,
                color: busy ? disabledInk : tokens.primary,
              ),
              title: l10n.t('about.check_update'),
              titleColor: busy ? disabledInk : tokens.primary,
              showChevron: !busy,
              onTap: busy ? null : () => _runUpdateAction('check'),
            ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.download,
                size: 19,
                color: canDownload ? tokens.primary : disabledInk,
              ),
              title: l10n.t('about.download_update'),
              titleColor: canDownload ? tokens.primary : disabledInk,
              showChevron: canDownload,
              onTap: canDownload ? () => _runUpdateAction('download') : null,
            ),
            if (canDownload && _browserDownload != null)
              FutureBuilder<Uri?>(
                future: _browserDownload,
                builder: (_, result) => result.data == null
                    ? const SizedBox.shrink()
                    : BrowserDownloadRow(url: result.data!),
              ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.shieldCheck,
                size: 19,
                color: canInstall ? tokens.success : disabledInk,
              ),
              title: l10n.t(upd?.isAndroid == true
                  ? 'about.update_install_android'
                  : 'about.update_install'),
              titleColor: canInstall ? tokens.success : disabledInk,
              showChevron: canInstall,
              onTap: canInstall ? () => _runUpdateAction('install') : null,
            ),
            if (upd != null && upd.canCancel)
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.x,
                  size: 19,
                  color: tokens.destructive,
                ),
                title: l10n.t('about.cancel_update'),
                titleColor: tokens.destructive,
                onTap: () => _runUpdateAction('cancel'),
              ),
            if (upd?.settings != null)
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.slidersHorizontal,
                  size: 19,
                  color: iconInk,
                ),
                title: l10n.t('about.update_settings'),
                value: _coreSettingsSummary(upd!.settings!, l10n),
                showChevron: true,
                onTap: () => _openCoreUpdateSettings(context, l10n),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildSettingsSection(
    BuildContext pageContext,
    UpdateStatus upd,
    UpdateSettings cfg,
    AppLocalizations l10n,
    Future<void> Function(Map<String, Object>) save,
  ) {
    final tokens = AppTokens.of(pageContext);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final disabledInk = tokens.mutedForeground.withValues(alpha: 0.45);
    final auto = cfg.autoCheck;
    // Android cannot install silently: the core stores install as download.
    final canAutoInstall = upd.installSupported && !upd.isAndroid;
    final action = cfg.autoAction == 'install' && !canAutoInstall
        ? 'download'
        : cfg.autoAction;
    final scheduleEnabled =
        auto && action == 'install' && upd.scheduledInstallSupported;
    final timezone = _timezoneLabel(upd.timezoneMinutes);
    String actionLabel(String a) => l10n.t('about.action_$a');
    String sourceLabel(String s) => l10n.t('about.source_$s');
    return StudioGroupedSection(
      title: l10n.t('about.update_settings'),
      footer: l10n.t('about.update_settings_desc'),
      children: [
        StudioGroupedRow(
          leading: Icon(LucideIcons.refreshCw, size: 19, color: iconInk),
          title: l10n.t('about.update_auto_check'),
          subtitle: l10n.t('about.update_auto_check_desc'),
          trailing: V2Switch(
            value: auto,
            onChanged: (v) => save({'autoCheck': v}),
          ),
        ),
        StudioGroupedRow(
          leading: Icon(LucideIcons.timer,
              size: 19, color: auto ? iconInk : disabledInk),
          title: l10n.t('about.update_interval'),
          titleColor: auto ? null : disabledInk,
          value: l10n.t('about.update_hours', {'count': '${cfg.intervalHours}'}),
          showChevron: auto,
          onTap: !auto
              ? null
              : () => _openChoice<int>(
                    pageContext,
                    title: l10n.t('about.update_interval'),
                    selected: cfg.intervalHours,
                    options: [
                      for (final h in const [1, 3, 6, 12, 24, 48, 72, 168])
                        StudioChoiceOption<int>(
                          value: h,
                          label: l10n.t('about.update_hours', {'count': '$h'}),
                        ),
                    ],
                    onSelected: (h) => save({'intervalHours': h}),
                  ),
        ),
        StudioGroupedRow(
          leading: Icon(LucideIcons.bellRing,
              size: 19, color: auto ? iconInk : disabledInk),
          title: l10n.t('about.update_auto_action'),
          titleColor: auto ? null : disabledInk,
          value: actionLabel(action),
          showChevron: auto,
          onTap: !auto
              ? null
              : () => _openChoice<String>(
                    pageContext,
                    title: l10n.t('about.update_auto_action'),
                    footer: upd.isAndroid
                        ? l10n.t('about.update_android_hint')
                        : null,
                    selected: action,
                    options: [
                      StudioChoiceOption<String>(
                        value: 'notify',
                        label: actionLabel('notify'),
                        subtitle: l10n.t('about.update_action_notify_desc'),
                      ),
                      if (upd.downloadSupported)
                        StudioChoiceOption<String>(
                          value: 'download',
                          label: actionLabel('download'),
                          subtitle: l10n.t('about.update_action_download_desc'),
                        ),
                      if (canAutoInstall)
                        StudioChoiceOption<String>(
                          value: 'install',
                          label: actionLabel('install'),
                          subtitle: l10n.t('about.update_action_install_desc'),
                        ),
                    ],
                    onSelected: (a) => save({'autoAction': a}),
                  ),
        ),
        if (canAutoInstall) ...[
          StudioGroupedRow(
            leading: Icon(LucideIcons.calendarClock,
                size: 19, color: scheduleEnabled ? iconInk : disabledInk),
            title: l10n.t('about.update_scheduled_install'),
            titleColor: scheduleEnabled ? null : disabledInk,
            subtitle: upd.scheduledInstallSupported
                ? l10n.t('about.update_scheduled_install_desc')
                : l10n.t('about.update_schedule_unsupported'),
            trailing: V2Switch(
              value: cfg.scheduledInstall,
              onChanged: scheduleEnabled
                  ? (v) => save({'scheduledInstall': v})
                  : null,
            ),
          ),
          if (cfg.scheduledInstall)
            StudioGroupedRow(
              leading: Icon(LucideIcons.clock,
                  size: 19, color: scheduleEnabled ? iconInk : disabledInk),
              title: l10n.t('about.update_install_time'),
              titleColor: scheduleEnabled ? null : disabledInk,
              value: '${cfg.installTime} ($timezone)',
              valueMono: true,
              showChevron: scheduleEnabled,
              onTap: scheduleEnabled
                  ? () => _editInstallTime(pageContext, cfg, timezone, save)
                  : null,
            ),
        ],
        StudioGroupedRow(
          leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
          title: l10n.t('about.update_source'),
          value: sourceLabel(cfg.source),
          showChevron: true,
          onTap: () => _openChoice<String>(
            pageContext,
            title: l10n.t('about.update_source'),
            footer: l10n.t('about.update_source_desc'),
            selected: cfg.source,
            options: [
              for (final s in const ['auto', 'direct', 'mirror', 'custom'])
                StudioChoiceOption<String>(value: s, label: sourceLabel(s)),
            ],
            onSelected: (s) async {
              if (s == 'custom' && cfg.customMirror.isEmpty) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (pageContext.mounted) {
                    _editMirror(pageContext, cfg, save, switchSource: true);
                  }
                });
                return;
              }
              await save({'source': s});
            },
          ),
        ),
        if (cfg.source == 'custom')
          StudioGroupedRow(
            leading: Icon(LucideIcons.link, size: 19, color: iconInk),
            title: l10n.t('about.update_custom_mirror'),
            value: cfg.customMirror,
            valueMono: true,
            showChevron: true,
            onTap: () => _editMirror(pageContext, cfg, save),
          ),
      ],
    );
  }
}

/// Detail subpage for viewing the full filename of the staged / latest core
/// update package and deleting a staged package on disk.
class _CoreUpdatePackagePage extends StatefulWidget {
  const _CoreUpdatePackagePage({
    required this.initialStatus,
    required this.onDeletePending,
    required this.readLatestStatus,
  });

  final UpdateStatus? initialStatus;
  final Future<bool> Function() onDeletePending;
  final UpdateStatus? Function() readLatestStatus;

  @override
  State<_CoreUpdatePackagePage> createState() => _CoreUpdatePackagePageState();
}

class _CoreUpdatePackagePageState extends State<_CoreUpdatePackagePage> {
  bool _deleting = false;

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '—';
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var idx = 0;
    while (value >= 1024 && idx < units.length - 1) {
      value /= 1024;
      idx++;
    }
    return '${value.toStringAsFixed(idx == 0 ? 0 : 1)} ${units[idx]}';
  }

  Future<void> _confirmDelete(
    BuildContext context,
    AppLocalizations l10n,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final tokens = AppTokens.of(ctx);
        return AlertDialog(
          backgroundColor: tokens.card,
          title: Text(
            l10n.t('about.package_delete_confirm_title'),
            style: TextStyle(fontSize: 16, color: tokens.foreground),
          ),
          content: Text(
            l10n.t('about.package_delete_confirm_desc'),
            style: TextStyle(fontSize: 13.5, color: tokens.mutedForeground),
          ),
          actions: [
            V2Button(
              variant: V2ButtonVariant.ghost,
              size: V2ButtonSize.sm,
              label: l10n.t('common.cancel'),
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
            V2Button(
              variant: V2ButtonVariant.destructive,
              size: V2ButtonSize.sm,
              label: l10n.t('about.package_delete_action'),
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      await widget.onDeletePending();
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Widget _fullNameTile(
    BuildContext context,
    AppLocalizations l10n,
    AppTokens tokens,
    String fullName,
  ) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.t('about.package_full_name'),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.mutedForeground,
                  ),
                ),
              ),
              IconButton(
                tooltip: l10n.t('common.copy'),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                icon: Icon(
                  LucideIcons.copy,
                  size: 15,
                  color: tokens.mutedForeground,
                ),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: fullName));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.t('common.copied'))),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          SelectableText(
            fullName,
            style: TextStyle(
              fontSize: 13.5,
              fontFamily: 'monospace',
              height: 1.45,
              color: tokens.foreground,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final upd = widget.readLatestStatus() ?? widget.initialStatus;
    final hasStaged = upd?.pending == true;
    final stagedName = (upd?.pendingAssetName.isNotEmpty == true)
        ? upd!.pendingAssetName
        : (upd?.pendingTag.isNotEmpty == true ? upd!.pendingTag : '—');
    final latestAssetName = upd?.latest?.assetName ?? '';
    final latestAssetSize = upd?.latest?.assetSize ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasStaged) ...[
          StudioGroupedSection(
            title: l10n.t('about.package_staged_section'),
            footer: upd!.pendingIsOutdated
                ? l10n.t('about.package_outdated_hint', {
                    'staged': upd.pendingTag,
                    'latest': upd.latest?.tag ?? '',
                  })
                : null,
            children: [
              _fullNameTile(context, l10n, tokens, stagedName),
              if (upd.pendingTag.isNotEmpty)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.tag, size: 19, color: iconInk),
                  title: l10n.t('about.package_version'),
                  badge: upd.pendingIsOutdated
                      ? V2Badge(
                          label: l10n.t('about.package_outdated_badge'),
                          variant: V2BadgeVariant.warning,
                          dot: true,
                        )
                      : V2Badge(
                          label: l10n.t('about.phase_staged'),
                          variant: V2BadgeVariant.success,
                          dot: true,
                        ),
                  value: upd.pendingTag,
                  valueMono: true,
                ),
              if (upd.pendingAssetSize > 0)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.hardDrive, size: 19, color: iconInk),
                  title: l10n.t('about.package_size'),
                  value: _formatBytes(upd.pendingAssetSize),
                  valueMono: true,
                ),
              StudioGroupedRow(
                leading: _deleting
                    ? SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: tokens.destructive,
                        ),
                      )
                    : Icon(
                        LucideIcons.trash2,
                        size: 19,
                        color: tokens.destructive,
                      ),
                title: l10n.t('about.package_delete_action'),
                destructive: true,
                onTap: _deleting || upd.isBusy
                    ? null
                    : () => _confirmDelete(context, l10n),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ] else ...[
          StudioGroupedSection(
            title: l10n.t('about.package_staged_section'),
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.package,
                  size: 19,
                  color: tokens.mutedForeground,
                ),
                title: l10n.t('about.package_none_staged'),
                titleColor: tokens.mutedForeground,
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (latestAssetName.isNotEmpty)
          StudioGroupedSection(
            title: l10n.t('about.package_latest_section'),
            children: [
              _fullNameTile(context, l10n, tokens, latestAssetName),
              if (upd?.latest?.tag != null && upd!.latest!.tag!.isNotEmpty)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.sparkles, size: 19, color: iconInk),
                  title: l10n.t('about.package_version'),
                  value: upd.latest!.tag!,
                  valueMono: true,
                ),
              if (latestAssetSize > 0)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.hardDrive, size: 19, color: iconInk),
                  title: l10n.t('about.package_size'),
                  value: _formatBytes(latestAssetSize),
                  valueMono: true,
                ),
            ],
          ),
      ],
    );
  }
}

/// Standalone About project panel styled after modern QQ NT About screen:
/// full-bleed top pastel aura (extending all the way to the top edge of the
/// screen/modal) + centered big logo + crisp white borderless grouped rows +
/// per-row Acknowledgments menu + clean DiceZone copyright footer.
class AboutSettingsView extends StatefulWidget {
  const AboutSettingsView({
    super.key,
    this.onOpenUpdates,
    this.topInset = 0,
    this.horizontalPadding = 16,
  });

  final VoidCallback? onOpenUpdates;

  /// Extra top padding inside the radiant hero glow so the aura itself bleeds
  /// seamlessly behind the status bar / macOS traffic lights / back bar.
  final double topInset;
  final double horizontalPadding;

  @override
  State<AboutSettingsView> createState() => _AboutSettingsViewState();
}

class _AboutSettingsViewState extends State<AboutSettingsView>
    with SingleTickerProviderStateMixin {
  VersionInfo? _status;
  bool _loading = true;
  late final AnimationController _auraCtrl;

  @override
  void initState() {
    super.initState();
    _auraCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (context.read<AppState>().enableWs) {
        _auraCtrl.repeat();
      }
      _load();
    });
  }

  @override
  void dispose() {
    _auraCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final app = context.read<AppState>();
    setState(() => _loading = true);
    try {
      final st = await app.api
          .fetchSystemStatus()
          .then<VersionInfo?>((v) => v)
          .catchError((_) => null);
      if (!mounted) return;
      setState(() {
        _status = st ?? app.coreVersion;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final app = context.watch<AppState>();
    final currentVer = _status ?? app.coreVersion;

    if (_loading && currentVer == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 48),
          child: CircularProgressIndicator(strokeWidth: 2, color: tokens.primary),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconColor = tokens.foreground.withValues(alpha: 0.82);
    final chevronColor = tokens.mutedForeground.withValues(alpha: 0.55);
    final canvasBg = StudioGroupedStyleScope.canvasColor(context);
    final hPad = widget.horizontalPadding;

    String shortHost(String url) {
      final uri = Uri.tryParse(url);
      if (uri == null) return '';
      final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (uri.host == 'github.com' && segs.isNotEmpty) {
        return segs.length >= 2 ? '${segs[0]}/${segs[1]}' : segs[0];
      }
      return uri.host;
    }

    return AnimatedBuilder(
      animation: _auraCtrl,
      builder: (context, child) {
        final phase = _auraCtrl.value * 2 * math.pi;
        final hueBase = (_auraCtrl.value * 360.0) % 360.0;
        Color rainbowColor(double hueOffset, double sat, double val, double a) {
          return HSVColor.fromAHSV(
            a,
            (hueBase + hueOffset) % 360.0,
            sat,
            val,
          ).toColor();
        }

        final dx1 = math.cos(phase) * 0.20;
        final dy1 = -0.44 + math.sin(phase) * 0.05;
        final dx2 = math.cos(phase + 2.1) * 0.24;
        final dy2 = -0.34 + math.sin(phase + 2.1) * 0.06;
        final dx3 = math.cos(phase + 4.2) * 0.20;
        final dy3 = -0.38 + math.sin(phase + 4.2) * 0.05;

        // Compact, luminous pastel rainbow glow:
        // - Constrained inside card width on desktop so it never spills out.
        // - Sits over a pearlescent white radial base under the Logo (no muddy gray).
        // - Strictly fades to 0 well before the bottom & edges (zero hard cutoff).
        return LayoutBuilder(
          builder: (context, constraints) {
            final availW = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
            final isNarrow = availW < 520;
            final glowW = isNarrow ? availW : math.min(availW - 24, 520.0);
            final glowH = widget.topInset + 430.0;

            return Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: glowH,
                  child: IgnorePointer(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: glowW,
                        height: glowH,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // 1. Pearlescent pure-white base bloom beneath the Logo
                            if (!isDark)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: RadialGradient(
                                    center: const Alignment(0, -0.36),
                                    radius: 0.78,
                                    stops: const [0.0, 0.45, 0.78, 1.0],
                                    colors: [
                                      Colors.white.withValues(alpha: 0.96),
                                      Colors.white.withValues(alpha: 0.62),
                                      Colors.white.withValues(alpha: 0.14),
                                      Colors.white.withValues(alpha: 0),
                                    ],
                                  ),
                                ),
                              ),
                            // 2. Three compact, softly orbiting pastel rainbow lobes
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: Alignment(dx1, dy1),
                                  radius: isNarrow ? 0.72 : 0.62,
                                  stops: const [0.0, 0.36, 0.70, 1.0],
                                  colors: isDark
                                      ? [
                                          rainbowColor(206, 0.62, 0.54, 0.46),
                                          rainbowColor(268, 0.50, 0.44, 0.22),
                                          rainbowColor(268, 0.44, 0.38, 0.05),
                                          canvasBg.withValues(alpha: 0),
                                        ]
                                      : [
                                          rainbowColor(202, 0.40, 1.0, 0.56),
                                          rainbowColor(264, 0.30, 1.0, 0.28),
                                          rainbowColor(264, 0.24, 1.0, 0.06),
                                          Colors.white.withValues(alpha: 0),
                                        ],
                                ),
                              ),
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: Alignment(dx2, dy2),
                                  radius: isNarrow ? 0.66 : 0.56,
                                  stops: const [0.0, 0.38, 0.72, 1.0],
                                  colors: isDark
                                      ? [
                                          rainbowColor(328, 0.58, 0.52, 0.38),
                                          rainbowColor(32, 0.50, 0.46, 0.16),
                                          rainbowColor(32, 0.44, 0.40, 0.04),
                                          canvasBg.withValues(alpha: 0),
                                        ]
                                      : [
                                          rainbowColor(332, 0.36, 1.0, 0.48),
                                          rainbowColor(36, 0.32, 1.0, 0.22),
                                          rainbowColor(36, 0.24, 1.0, 0.04),
                                          Colors.white.withValues(alpha: 0),
                                        ],
                                ),
                              ),
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: Alignment(dx3, dy3),
                                  radius: isNarrow ? 0.62 : 0.52,
                                  stops: const [0.0, 0.40, 0.74, 1.0],
                                  colors: isDark
                                      ? [
                                          rainbowColor(152, 0.54, 0.48, 0.30),
                                          rainbowColor(186, 0.44, 0.42, 0.12),
                                          canvasBg.withValues(alpha: 0),
                                          canvasBg.withValues(alpha: 0),
                                        ]
                                      : [
                                          rainbowColor(152, 0.34, 0.99, 0.38),
                                          rainbowColor(184, 0.26, 1.0, 0.16),
                                          Colors.white.withValues(alpha: 0),
                                          Colors.white.withValues(alpha: 0),
                                        ],
                                ),
                              ),
                            ),
                            // 3. Soft pure-white core halo directly behind the Logo
                            if (!isDark)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: RadialGradient(
                                    center: const Alignment(0, -0.44),
                                    radius: 0.42,
                                    stops: const [0.0, 0.55, 1.0],
                                    colors: [
                                      Colors.white.withValues(alpha: 0.55),
                                      Colors.white.withValues(alpha: 0.16),
                                      Colors.white.withValues(alpha: 0),
                                    ],
                                  ),
                                ),
                              ),
                            // 4. Bottom vertical feather veil into canvasBg (guarantees zero sharp edge)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  stops: const [0.0, 0.56, 0.84, 1.0],
                                  colors: [
                                    canvasBg.withValues(alpha: 0),
                                    canvasBg.withValues(alpha: 0),
                                    canvasBg.withValues(alpha: 0.72),
                                    canvasBg,
                                  ],
                                ),
                              ),
                            ),
                            // 5. Desktop side feather masks so left/right borders stay invisible
                            if (!isNarrow)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                    stops: const [0.0, 0.18, 0.82, 1.0],
                                    colors: [
                                      canvasBg,
                                      canvasBg.withValues(alpha: 0),
                                      canvasBg.withValues(alpha: 0),
                                      canvasBg,
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                child!,
              ],
            );
          },
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              hPad,
              widget.topInset + 24,
              hPad,
              28,
            ),
            child: Column(
              children: [
                const AboutBadgeTrigger(),
                const SizedBox(height: 12),
                const BrandWordmark(fontSize: 26),
                const SizedBox(height: 4),
                Text(
                  'v$_kAppVersion (${_clientPlatformLabel()})',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontFamily: 'monospace',
                    color: tokens.mutedForeground,
                  ),
                ),
              ],
            ),
          ),

          // Main pure-white borderless grouped cards
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 34),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioGroupedSection(
                children: [
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.tag, size: 19, color: iconColor),
                    title: l10n.t('about.current_version'),
                    value: currentVer?.formatted() ?? '—',
                    valueMono: true,
                  ),
                  if (widget.onOpenUpdates != null)
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.circleArrowUp,
                        size: 19,
                        color: iconColor,
                      ),
                      title: l10n.t('about.update_section'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            app.updateAvailable
                                ? l10n.t('about.update_available')
                                : l10n.t('about.up_to_date'),
                            style: TextStyle(
                              fontSize: 13,
                              color: tokens.mutedForeground,
                            ),
                          ),
                          if (app.updateAvailable) ...[
                            const SizedBox(width: 6),
                            Container(
                              width: 7.5,
                              height: 7.5,
                              decoration: const BoxDecoration(
                                color: Color(0xFFFF4D4F),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                          const SizedBox(width: 4),
                          Icon(
                            LucideIcons.chevronRight,
                            size: 16,
                            color: chevronColor,
                          ),
                        ],
                      ),
                      onTap: widget.onOpenUpdates,
                    ),
                  if (currentVer?.buildTime != null &&
                      currentVer!.buildTime!.isNotEmpty)
                    StudioGroupedRow(
                      leading:
                          Icon(LucideIcons.clock, size: 19, color: iconColor),
                      title: l10n.t('about.build_time'),
                      value: currentVer.buildTime!,
                      valueMono: true,
                    ),
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.cpu, size: 19, color: iconColor),
                    title: l10n.t('about.backend_framework'),
                    value: 'Drogon (C++20)',
                  ),
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.smartphone,
                      size: 19,
                      color: iconColor,
                    ),
                    title: l10n.t('about.frontend_framework'),
                    value: 'Flutter (Native)',
                  ),
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.bookMarked,
                      size: 19,
                      color: iconColor,
                    ),
                    title: context.tr('app_native.ui.about.project_docs'),
                    value: 'docs.dice.zone',
                    showChevron: true,
                    onTap: () => launchUrl(
                      Uri.parse('https://docs.dice.zone/'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                  StudioGroupedRow(
                    leading:
                        Icon(LucideIcons.bookOpen, size: 19, color: iconColor),
                    title: l10n.t('about.intro_title'),
                    showChevron: true,
                    onTap: () {
                      final nav = StudioSettingsNavScope.maybeOf(context);
                      if (nav != null) {
                        nav.pushPage(
                          title: l10n.t('about.intro_title'),
                          builder: (ctx) {
                            final t = AppTokens.of(ctx);
                            final loc = AppLocalizations.of(ctx);
                            return StudioGroupedSection(
                              footer: loc.t('about.license_line'),
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Text.rich(
                                    TextSpan(
                                      style: TextStyle(
                                        fontSize: 14,
                                        height: 1.65,
                                        color: t.mutedForeground,
                                      ),
                                      children: [
                                        TextSpan(
                                          text: 'Dice!Next ',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w600,
                                            color: t.foreground,
                                          ),
                                        ),
                                        TextSpan(
                                          text: loc.t('about.intro_body'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Per-row menu style Acknowledgments (matching Settings menu rows!)
              StudioGroupedSection(
                title: l10n.t('about.thanks_title'),
                children: [
                  for (final (name, url) in _acknowledgments)
                    StudioGroupedRow(
                      leading:
                          Icon(LucideIcons.heart, size: 18, color: iconColor),
                      title: name,
                      value: shortHost(url),
                      showChevron: true,
                      onTap: () => launchUrl(
                        Uri.parse(url),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 24),

              // Clean DiceZone copyright footer (no repeated tech-stack line!)
              Column(
                children: [
                  Text(
                    'Copyright © 2025-2026 DiceZone. All Rights Reserved.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.mutedForeground.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr('app_native.ui.about.s001'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: tokens.mutedForeground.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
      ),
    );
  }
}

/// Scrollable wrapper for [AboutSettingsView] that preserves the full-bleed
/// top pastel glow at scroll offset 0, and smoothly reveals a solid top bar
/// with the page title (`关于项目`) as the user scrolls down so content never
/// collides with the `<` back button, macOS traffic lights, or modal `×` button.
class AboutScrollHost extends StatefulWidget {
  const AboutScrollHost({
    super.key,
    required this.mobileMode,
    this.topSafeInset = 0,
    this.onBack,
    this.onCloseModal,
    this.onNativeDrag,
    this.onOpenUpdates,
  });

  final bool mobileMode;
  final double topSafeInset;
  final VoidCallback? onBack;
  final VoidCallback? onCloseModal;
  final ValueChanged<PointerEvent>? onNativeDrag;
  final VoidCallback? onOpenUpdates;

  @override
  State<AboutScrollHost> createState() => _AboutScrollHostState();
}

class _AboutScrollHostState extends State<AboutScrollHost> {
  final ScrollController _scrollCtrl = ScrollController();
  double _headerAlpha = 0.0;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final next = ((_scrollCtrl.offset - 44.0) / 56.0).clamp(0.0, 1.0);
    if ((next - _headerAlpha).abs() > 0.01) {
      setState(() => _headerAlpha = next);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canvasBg = StudioGroupedStyleScope.canvasColor(context);
    final hairline =
        isDark ? const Color(0xFF242732) : const Color(0xFFE4E6EC);
    final t = _headerAlpha;

    final content = AboutSettingsView(
      topInset: widget.mobileMode ? (widget.topSafeInset + 48) : 18,
      horizontalPadding: widget.mobileMode ? 16 : 24,
      onOpenUpdates: widget.onOpenUpdates,
    );

    return Stack(
      children: [
        Positioned.fill(
          child: SingleChildScrollView(
            key: PageStorageKey<String>(
              'settings-about:${widget.mobileMode ? 'm' : 'd'}',
            ),
            controller: _scrollCtrl,
            child: widget.mobileMode
                ? content
                : Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: content,
                    ),
                  ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            padding: EdgeInsets.only(
              top: widget.mobileMode ? widget.topSafeInset : 0,
            ),
            decoration: BoxDecoration(
              color: canvasBg.withValues(alpha: t),
              border: Border(
                bottom: BorderSide(
                  color: hairline.withValues(alpha: t),
                  width: 0.5,
                ),
              ),
            ),
            child: widget.mobileMode
                ? SizedBox(
                    height: 52,
                    child: Row(
                      children: [
                        const SizedBox(width: 4),
                        InkWell(
                          borderRadius: BorderRadius.circular(tokens.r(10)),
                          onTap: widget.onBack,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Center(
                              child: Icon(
                                LucideIcons.chevronLeft,
                                size: 22,
                                color: tokens.foreground,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Opacity(
                            opacity: t,
                            child: Text(
                              l10n.t('nav.about'),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: tokens.foreground,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 48),
                      ],
                    ),
                  )
                : SizedBox(
                    height: 54,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(26, 0, 14, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: StudioPanelDragHandle(
                              cursor: SystemMouseCursors.basic,
                              onNativeDrag: widget.onNativeDrag,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Opacity(
                                  opacity: t,
                                  child: Text(
                                    l10n.t('nav.about'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.foreground,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (widget.onCloseModal != null)
                            V2Button(
                              variant: V2ButtonVariant.ghost,
                              size: V2ButtonSize.icon,
                              icon: LucideIcons.x,
                              tooltip: l10n.t('common.close'),
                              onPressed: widget.onCloseModal,
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Legacy route fallback wrapper for `/about`.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                V2PageHeader(title: l10n.t('nav.about')),
                const SizedBox(height: 20),
                const AboutSettingsView(),
              ],
            ),
          ),
        );
      },
    );
  }
}
