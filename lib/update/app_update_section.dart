import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import '../widgets/v2_ui.dart';
import 'app_updater.dart';

/// "App update" block at the top of the Updates settings panel.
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
    _updater.resolveTarget().then((_) {
      if (mounted) setState(() {});
    });
  }

  String _t(AppLocalizations l10n, String key) => l10n.t('app_native.app_update.$key');

  String _size(int bytes) {
    if (bytes <= 0) return '—';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  (String, V2BadgeVariant) _badge(AppLocalizations l10n) => switch (_updater.phase) {
        AppUpdatePhase.checking => (_t(l10n, 'checking'), V2BadgeVariant.info),
        AppUpdatePhase.available => (_t(l10n, 'available'), V2BadgeVariant.warning),
        AppUpdatePhase.downloading => (_t(l10n, 'downloading'), V2BadgeVariant.info),
        AppUpdatePhase.installing => (_t(l10n, 'installing'), V2BadgeVariant.info),
        AppUpdatePhase.installerOpened => (_t(l10n, 'installer_opened'), V2BadgeVariant.info),
        AppUpdatePhase.reopenRequired => (_t(l10n, 'reopen_required'), V2BadgeVariant.success),
        AppUpdatePhase.error => (_t(l10n, 'failed'), V2BadgeVariant.danger),
        AppUpdatePhase.upToDate => (_t(l10n, 'up_to_date'), V2BadgeVariant.success),
        AppUpdatePhase.idle => (_t(l10n, 'not_checked'), V2BadgeVariant.neutral),
      };

  String? _footer(AppLocalizations l10n, AppInstallTarget? target) {
    if (_updater.phase == AppUpdatePhase.error && _updater.error != null) {
      return '${_t(l10n, 'failed')}: ${_updater.error}';
    }
    if (_updater.phase == AppUpdatePhase.installerOpened) return _t(l10n, 'installer_opened_hint');
    if (_updater.phase == AppUpdatePhase.reopenRequired) return _t(l10n, 'reopen_required_hint');
    if (target == null) return null;
    return switch (target.kind) {
      AppInstallKind.androidWithCore => _t(l10n, 'with_core_android'),
      AppInstallKind.macBundle when target.coreInside => _t(l10n, 'with_core_macos'),
      AppInstallKind.linuxAppImage when !target.relaunch => _t(l10n, 'with_core_linux'),
      AppInstallKind.manual => _t(l10n, 'manual'),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final disabledInk = tokens.mutedForeground.withValues(alpha: 0.45);
    return ListenableBuilder(
      listenable: _updater,
      builder: (context, _) {
        final target = _updater.target;
        final kind = target?.kind;
        final latest = _updater.latest;
        final asset = _updater.asset;
        final busy = _updater.busy;
        final (badgeLabel, badgeVariant) = _badge(l10n);
        final selfManaged = kind == AppInstallKind.androidWithCore;
        final manual = kind == AppInstallKind.manual;
        final canInstall = !busy && !manual && _updater.phase == AppUpdatePhase.available;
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
                  badge: selfManaged
                      ? null
                      : V2Badge(label: badgeLabel, variant: badgeVariant, dot: true),
                  value: _updater.currentLabel(),
                  valueMono: true,
                ),
                if (!selfManaged)
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.sparkles, size: 19, color: iconInk),
                    title: _t(l10n, 'latest'),
                    value: latest == null
                        ? '—'
                        : (target?.coreInside == true
                            ? '${latest.tag} · ${_size(asset?.size ?? 0)}'
                            : 'v${latest.version} · ${_size(asset?.size ?? 0)}'),
                    valueMono: true,
                  ),
                if (downloading)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: SizedBox(
                            height: 5,
                            child: LinearProgressIndicator(
                              value: _updater.total > 0
                                  ? (_updater.received / _updater.total).clamp(0.0, 1.0)
                                  : null,
                              backgroundColor: tokens.hairline,
                              valueColor: AlwaysStoppedAnimation(tokens.primary),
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
            if (!selfManaged) ...[
              const SizedBox(height: 16),
              StudioGroupedSection(
                children: [
                  StudioGroupedRow(
                    leading: Icon(LucideIcons.refreshCw,
                        size: 19, color: busy ? disabledInk : tokens.primary),
                    title: _t(l10n, 'check'),
                    titleColor: busy ? disabledInk : tokens.primary,
                    showChevron: !busy,
                    onTap: busy ? null : _updater.check,
                  ),
                  if (manual)
                    StudioGroupedRow(
                      leading: Icon(LucideIcons.externalLink, size: 19, color: tokens.primary),
                      title: _t(l10n, 'open_page'),
                      titleColor: tokens.primary,
                      showChevron: true,
                      onTap: () => launchUrl(
                        Uri.parse(latest?.pageUrl ??
                            'https://github.com/DiceZone/Dice-Next-App/releases/latest'),
                        mode: LaunchMode.externalApplication,
                      ),
                    )
                  else
                    StudioGroupedRow(
                      leading: Icon(LucideIcons.download,
                          size: 19, color: canInstall ? tokens.primary : disabledInk),
                      title: _t(l10n, kind == AppInstallKind.androidApk ? 'install_android' : 'install'),
                      titleColor: canInstall ? tokens.primary : disabledInk,
                      showChevron: canInstall,
                      onTap: canInstall ? _updater.install : null,
                    ),
                  if (downloading)
                    StudioGroupedRow(
                      leading: Icon(LucideIcons.x, size: 19, color: tokens.destructive),
                      title: _t(l10n, 'cancel'),
                      titleColor: tokens.destructive,
                      onTap: _updater.cancel,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}
