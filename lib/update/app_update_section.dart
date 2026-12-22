import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/v2_ui.dart';
import 'app_updater.dart';

class BrowserDownloadRow extends StatelessWidget {
  const BrowserDownloadRow({super.key, required this.url});

  final Uri url;

  Future<void> _open(BuildContext context) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // A desktop or device without a browser can still copy the link.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(context.tr('app_native.app_update.browser_failed')),
      action: SnackBarAction(
        label: context.tr('common.copy'),
        onPressed: () => Clipboard.setData(ClipboardData(text: url.toString())),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final color = AppTokens.of(context).primary;
    return StudioGroupedRow(
      leading: Icon(LucideIcons.externalLink, size: 19, color: color),
      title: context.tr('app_native.app_update.browser_download'),
      titleColor: color,
      subtitle: url.host,
      showChevron: true,
      onTap: () => _open(context),
    );
  }
}

/// Client update panel shown at the top of the Software Updates screen.
///
/// On platforms where the client and bundled core ship inseparably in one
/// package (macOS integrated `.app`, Android bundled APK), this lists both
/// client version and local bundled core version separately and updates them
/// together. On standalone or separable platforms (Windows, Linux, remote-only
/// Android), only the client version and client update actions are shown here.
class AppUpdateSection extends StatefulWidget {
  const AppUpdateSection({super.key});

  @override
  State<AppUpdateSection> createState() => _AppUpdateSectionState();
}

class _AppUpdateSectionState extends State<AppUpdateSection> {
  final AppUpdater _updater = AppUpdater.instance;

  @override
  void initState() {
    super.initState();
    _updater.resolveTarget().then((_) async {
      await _updater.refreshStagedAndroidPackage();
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final app = context.read<AppState>();
      if (app.hasBundledCore && app.bundledCoreVersion == null) {
        unawaited(app.refreshBundledCoreStatus(probeVersion: true));
      }
    });
  }

  String _t(AppLocalizations l10n, String key) =>
      l10n.t('app_native.app_update.$key');

  String _size(int bytes) {
    if (bytes <= 0) return '—';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  String _middleEllipsis(String name, {int head = 10, int tail = 9}) {
    if (name.length <= head + tail + 1) return name;
    return '${name.substring(0, head)}…${name.substring(name.length - tail)}';
  }

  void _openPackageDetail(BuildContext context, AppLocalizations l10n) {
    final title = l10n.t('about.package_detail_title');
    final nav = StudioSettingsNavScope.maybeOf(context);
    if (nav != null) {
      nav.pushPage(
        title: title,
        builder: (_) => _AppPackageDetailPage(updater: _updater),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: _AppPackageDetailPage(updater: _updater),
          ),
        ),
      ),
    );
  }

  void _openClientSettings(BuildContext context, AppLocalizations l10n) {
    final title = _t(l10n, 'settings_entry');
    final nav = StudioSettingsNavScope.maybeOf(context);
    if (nav != null) {
      nav.pushPage(
        title: title,
        builder: (_) => _AppUpdateSettingsPage(updater: _updater),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: _AppUpdateSettingsPage(updater: _updater),
          ),
        ),
      ),
    );
  }

  String _settingsSummary(ClientUpdateSettings cfg, AppLocalizations l10n) {
    final src = l10n.t('about.source_${cfg.source}');
    if (!cfg.autoCheck) {
      return '${_t(l10n, 'auto_check_off')} · $src';
    }
    final hours = l10n.t('about.update_hours', {'count': '${cfg.intervalHours}'});
    return '$hours · $src';
  }

  (String, V2BadgeVariant) _badge(AppLocalizations l10n) =>
      switch (_updater.phase) {
        AppUpdatePhase.checking => (_t(l10n, 'checking'), V2BadgeVariant.info),
        AppUpdatePhase.available =>
          (_t(l10n, 'available'), V2BadgeVariant.warning),
        AppUpdatePhase.downloading =>
          (_t(l10n, 'downloading'), V2BadgeVariant.info),
        AppUpdatePhase.installing =>
          (_t(l10n, 'installing'), V2BadgeVariant.info),
        AppUpdatePhase.installerOpened =>
          (_t(l10n, 'installer_opened'), V2BadgeVariant.info),
        AppUpdatePhase.reopenRequired =>
          (_t(l10n, 'reopen_required'), V2BadgeVariant.success),
        AppUpdatePhase.error => (_t(l10n, 'failed'), V2BadgeVariant.danger),
        AppUpdatePhase.upToDate =>
          (_t(l10n, 'up_to_date'), V2BadgeVariant.success),
        AppUpdatePhase.idle =>
          (_t(l10n, 'not_checked'), V2BadgeVariant.neutral),
      };

  String? _footer(AppLocalizations l10n, AppInstallTarget? target) {
    if (_updater.phase == AppUpdatePhase.error && _updater.error != null) {
      return '${_t(l10n, 'failed')}: ${_updater.error}';
    }
    if (_updater.bundledCoreVersionMissing) {
      return _t(l10n, 'bundled_core_version_missing_hint');
    }
    if (_updater.phase == AppUpdatePhase.installerOpened) {
      return _t(l10n, 'installer_opened_hint');
    }
    if (_updater.phase == AppUpdatePhase.reopenRequired) {
      return _t(l10n, 'reopen_required_hint');
    }
    if (target == null) return null;
    return switch (target.kind) {
      AppInstallKind.androidWithCore => _t(l10n, 'with_core_android'),
      AppInstallKind.macBundle when target.coreInside =>
        _t(l10n, 'with_core_macos'),
      AppInstallKind.linuxAppImage when !target.relaunch =>
        _t(l10n, 'with_core_linux'),
      AppInstallKind.manual => _t(l10n, 'manual'),
      _ => null,
    };
  }

  String _bundledCoreVersionLabel(AppState app, AppLocalizations l10n) {
    final ver = app.bundledCoreVersion;
    if (ver != null && ver.version.isNotEmpty) {
      return ver.formatted();
    }
    final build = ver?.build;
    if (build != null) return 'build $build';
    if (app.bundledCoreRunning == false) {
      return _t(l10n, 'bundled_core_stopped');
    }
    return '—';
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
        final kind = target?.kind;
        final isInseparable = target?.isBundledInseparable == true;
        final latest = _updater.latest;
        final asset = _updater.asset;
        final busy = _updater.busy;
        final (badgeLabel, badgeVariant) = _badge(l10n);
        final statusBadge = V2Badge(
          label: badgeLabel,
          variant: badgeVariant,
          dot: true,
        );
        final staged = _updater.stagedAndroidPackage;
        final stagedForUpdate = _updater.updateAvailable &&
            staged != null &&
            asset != null &&
            staged.name == asset.name &&
            (asset.size == 0 || staged.size == asset.size) &&
            (staged.tag.isEmpty || staged.tag == latest?.tag);
        final manual = kind == AppInstallKind.manual;
        final isAndroidApk = kind == AppInstallKind.androidApk ||
            kind == AppInstallKind.androidWithCore;
        final canInstall = !busy &&
            !manual &&
            asset != null &&
            _updater.phase == AppUpdatePhase.available;
        final downloading = _updater.phase == AppUpdatePhase.downloading;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioGroupedSection(
              title: _t(l10n, 'section'),
              footer: _footer(l10n, target),
              children: [
                StudioGroupedRow(
                  leading: Icon(LucideIcons.appWindow, size: 19, color: iconInk),
                  title: _t(l10n, 'current'),
                  badge: isInseparable ? null : statusBadge,
                  value: 'v$appVersion',
                  valueMono: true,
                ),
                if (isInseparable)
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.cpu, size: 19, color: iconInk),
                    title: _t(l10n, 'bundled_core_version'),
                    badge: statusBadge,
                    value: _bundledCoreVersionLabel(app, l10n),
                    valueMono: true,
                  ),
                StudioGroupedRow(
                  leading: Icon(LucideIcons.sparkles, size: 19, color: iconInk),
                  title: _t(l10n, 'latest'),
                  value: latest == null
                      ? '—'
                      : (isInseparable
                          ? '${latest.tag} · ${_size(asset?.size ?? 0)}'
                          : 'v${latest.version} · ${_size(asset?.size ?? 0)}'),
                  valueMono: true,
                ),
                if (_updater.lastSource.isNotEmpty)
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
                    title: l10n.t('about.update_source_used'),
                    value: _updater.lastSource,
                    valueMono: true,
                  ),
                if (asset != null || staged != null)
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.package, size: 19, color: iconInk),
                    title: l10n.t('about.update_asset'),
                    badge: stagedForUpdate
                        ? V2Badge(
                            label: l10n.t('about.phase_staged'),
                            variant: V2BadgeVariant.success,
                            dot: true,
                          )
                        : null,
                    value: _middleEllipsis(asset?.name ?? staged!.name),
                    valueMono: true,
                    showChevron: true,
                    onTap: () => _openPackageDetail(context, l10n),
                  ),
                if (downloading)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: SizedBox(
                            height: 5,
                            child: LinearProgressIndicator(
                              value: _updater.total > 0
                                  ? (_updater.received / _updater.total)
                                      .clamp(0.0, 1.0)
                                  : null,
                              backgroundColor: tokens.hairline,
                              valueColor:
                                  AlwaysStoppedAnimation(tokens.primary),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${_size(_updater.received)} / ${_size(_updater.total)}',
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
            const SizedBox(height: 16),
            StudioGroupedSection(
              children: [
                StudioGroupedRow(
                  leading: Icon(
                    LucideIcons.refreshCw,
                    size: 19,
                    color: busy ? disabledInk : tokens.primary,
                  ),
                  title: _t(l10n, 'check'),
                  titleColor: busy ? disabledInk : tokens.primary,
                  showChevron: !busy,
                  onTap: busy ? null : _updater.check,
                ),
                StudioGroupedRow(
                  leading: Icon(
                    LucideIcons.download,
                    size: 19,
                    color: canInstall ? tokens.primary : disabledInk,
                  ),
                  title: _t(
                    l10n,
                    isAndroidApk ? 'install_android' : 'install',
                  ),
                  titleColor: canInstall ? tokens.primary : disabledInk,
                  showChevron: canInstall,
                  onTap: canInstall ? _updater.install : null,
                ),
                if (_updater.browserDownloadUrl case final url?)
                  BrowserDownloadRow(url: url),
                if (downloading)
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.x,
                      size: 19,
                      color: tokens.destructive,
                    ),
                    title: _t(l10n, 'cancel'),
                    titleColor: tokens.destructive,
                    onTap: _updater.cancel,
                  ),
                StudioGroupedRow(
                  leading: Icon(LucideIcons.slidersHorizontal, size: 19, color: iconInk),
                  title: _t(l10n, 'settings_entry'),
                  value: _settingsSummary(_updater.settings, l10n),
                  showChevron: true,
                  onTap: () => _openClientSettings(context, l10n),
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}

/// Level-2 subpage for configuring client-side automatic update preferences
/// independently from core update settings.
class _AppUpdateSettingsPage extends StatelessWidget {
  const _AppUpdateSettingsPage({required this.updater});

  final AppUpdater updater;

  void _openChoice<T>(
    BuildContext context, {
    required String title,
    String? footer,
    required T selected,
    required List<StudioChoiceOption<T>> options,
    required Future<void> Function(T value) onSelected,
  }) {
    final nav = StudioSettingsNavScope.maybeOf(context);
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
    Navigator.of(context).push(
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

  void _editCustomMirror(
    BuildContext context,
    ClientUpdateSettings cfg,
    AppLocalizations l10n, {
    bool switchSource = false,
  }) {
    final nav = StudioSettingsNavScope.maybeOf(context);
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
      if (uri == null ||
          (uri.scheme != 'https' && uri.scheme != 'http') ||
          uri.host.isEmpty) {
        return l10n.t('about.custom_mirror_desc');
      }
      return null;
    }

    Future<void> onSave(Map<String, String> v) => updater.updateSettings(
          cfg.copyWith(
            customMirror: (v['customMirror'] ?? '').trim(),
            source: switchSource ? 'custom' : cfg.source,
          ),
        );

    if (nav != null) {
      nav.openFormEditor(
        context,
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
      context,
      title: l10n.t('about.update_custom_mirror'),
      description: l10n.t('about.custom_mirror_desc'),
      fields: fields,
      cancelLabel: l10n.t('common.cancel'),
      confirmLabel: l10n.t('common.save'),
      validator: validator,
      onSubmit: onSave,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final disabledInk = tokens.mutedForeground.withValues(alpha: 0.45);
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final cfg = updater.settings;
        final auto = cfg.autoCheck;
        String actionLabel(String a) => l10n.t('about.action_$a');
        String sourceLabel(String s) => l10n.t('about.source_$s');
        return StudioGroupedSection(
          title: l10n.t('app_native.app_update.settings_entry'),
          footer: l10n.t('app_native.app_update.settings_desc'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.refreshCw, size: 19, color: iconInk),
              title: l10n.t('about.update_auto_check'),
              subtitle: l10n.t('about.update_auto_check_desc'),
              trailing: V2Switch(
                value: auto,
                onChanged: (v) => updater.updateSettings(
                  cfg.copyWith(autoCheck: v),
                ),
              ),
            ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.timer,
                size: 19,
                color: auto ? iconInk : disabledInk,
              ),
              title: l10n.t('about.update_interval'),
              titleColor: auto ? null : disabledInk,
              value: l10n.t('about.update_hours', {'count': '${cfg.intervalHours}'}),
              showChevron: auto,
              onTap: !auto
                  ? null
                  : () => _openChoice<int>(
                        context,
                        title: l10n.t('about.update_interval'),
                        selected: cfg.intervalHours,
                        options: [
                          for (final h in const [1, 3, 6, 12, 24, 48, 72, 168])
                            StudioChoiceOption<int>(
                              value: h,
                              label: l10n.t('about.update_hours', {'count': '$h'}),
                            ),
                        ],
                        onSelected: (h) => updater.updateSettings(
                          cfg.copyWith(intervalHours: h),
                        ),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.bellRing,
                size: 19,
                color: auto ? iconInk : disabledInk,
              ),
              title: l10n.t('about.update_auto_action'),
              titleColor: auto ? null : disabledInk,
              value: actionLabel(cfg.autoAction),
              showChevron: auto,
              onTap: !auto
                  ? null
                  : () => _openChoice<String>(
                        context,
                        title: l10n.t('about.update_auto_action'),
                        selected: cfg.autoAction,
                        options: [
                          StudioChoiceOption<String>(
                            value: 'notify',
                            label: actionLabel('notify'),
                            subtitle: l10n.t('about.update_action_notify_desc'),
                          ),
                          StudioChoiceOption<String>(
                            value: 'download',
                            label: actionLabel('download'),
                            subtitle: l10n.t('about.update_action_download_desc'),
                          ),
                        ],
                        onSelected: (a) => updater.updateSettings(
                          cfg.copyWith(autoAction: a),
                        ),
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
              title: l10n.t('about.update_source'),
              value: sourceLabel(cfg.source),
              showChevron: true,
              onTap: () => _openChoice<String>(
                context,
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
                      if (context.mounted) {
                        _editCustomMirror(context, cfg, l10n, switchSource: true);
                      }
                    });
                    return;
                  }
                  await updater.updateSettings(cfg.copyWith(source: s));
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
                onTap: () => _editCustomMirror(context, cfg, l10n),
              ),
          ],
        );
      },
    );
  }
}

class _AppPackageDetailPage extends StatefulWidget {
  const _AppPackageDetailPage({required this.updater});

  final AppUpdater updater;

  @override
  State<_AppPackageDetailPage> createState() => _AppPackageDetailPageState();
}

class _AppPackageDetailPageState extends State<_AppPackageDetailPage> {
  bool _deleting = false;

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '—';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  Future<void> _confirmAndDelete(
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
      final ok = await widget.updater.deleteStagedAndroidPackage();
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.t(ok ? 'about.package_deleted' : 'common.operation_fail'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    return ListenableBuilder(
      listenable: widget.updater,
      builder: (context, _) {
        final staged = widget.updater.stagedAndroidPackage;
        final latest = widget.updater.latest;
        final asset = widget.updater.asset;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (staged != null) ...[
              StudioGroupedSection(
                title: l10n.t('about.package_staged_section'),
                children: [
                  Padding(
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
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                LucideIcons.copy,
                                size: 15,
                                color: tokens.mutedForeground,
                              ),
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: staged.name),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(l10n.t('common.copy_success')),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          staged.name,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontFamily: 'monospace',
                            height: 1.45,
                            color: tokens.foreground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (staged.tag.isNotEmpty)
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.tag,
                        size: 19,
                        color: tokens.foreground.withValues(alpha: 0.82),
                      ),
                      title: l10n.t('about.package_version'),
                      value: staged.tag,
                      valueMono: true,
                    ),
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.hardDrive,
                      size: 19,
                      color: tokens.foreground.withValues(alpha: 0.82),
                    ),
                    title: l10n.t('about.package_size'),
                    value: _formatBytes(staged.size),
                    valueMono: true,
                  ),
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.trash2,
                      size: 19,
                      color: tokens.destructive,
                    ),
                    title: l10n.t('about.package_delete_action'),
                    destructive: true,
                    onTap: _deleting || widget.updater.busy
                        ? null
                        : () => _confirmAndDelete(context, l10n),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            if (asset != null)
              StudioGroupedSection(
                title: l10n.t('about.package_latest_section'),
                children: [
                  Padding(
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
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                LucideIcons.copy,
                                size: 15,
                                color: tokens.mutedForeground,
                              ),
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: asset.name),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(l10n.t('common.copy_success')),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          asset.name,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontFamily: 'monospace',
                            height: 1.45,
                            color: tokens.foreground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (latest != null)
                    StudioGroupedRow(
                      leading: Icon(
                        LucideIcons.sparkles,
                        size: 19,
                        color: tokens.foreground.withValues(alpha: 0.82),
                      ),
                      title: l10n.t('about.package_version'),
                      value: latest.tag,
                      valueMono: true,
                    ),
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.hardDrive,
                      size: 19,
                      color: tokens.foreground.withValues(alpha: 0.82),
                    ),
                    title: l10n.t('about.package_size'),
                    value: _formatBytes(asset.size),
                    valueMono: true,
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}
