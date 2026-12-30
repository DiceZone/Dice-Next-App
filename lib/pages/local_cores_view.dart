import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../platform/bundled_core_host.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../utils/local_file_io.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/v2_ui.dart';

/// Shows [text] in the page's snack bar; the pages below may be gone by the
/// time a core has started.
typedef CoreNotice = void Function(String text);

/// Asks whether to restart the core at hand.
typedef ConfirmCoreRestart = Future<bool> Function(BuildContext context);

V2Badge localCoreBadge(LocalCore core, AppLocalizations l10n) {
  final (key, variant) = switch (core.task) {
    LocalCoreTask.starting => ('app_native.local_core.starting', V2BadgeVariant.info),
    LocalCoreTask.restarting => ('settings.restarting_short', V2BadgeVariant.info),
    LocalCoreTask.stopping => ('app_native.local_core.stopping', V2BadgeVariant.info),
    LocalCoreTask.deleting => ('app_native.local_core.deleting', V2BadgeVariant.info),
    LocalCoreTask.none => switch (core.running) {
        true => ('core.status_running', V2BadgeVariant.success),
        false when core.closed => ('core.status_stopped', V2BadgeVariant.neutral),
        false => ('core.status_stopped', V2BadgeVariant.danger),
        null => ('core.status_unknown', V2BadgeVariant.neutral),
      },
  };
  return V2Badge(label: l10n.t(key), variant: variant, dot: true);
}

/// Starts, stops and restarts one core from the pages below, asking first
/// where a running bot would go offline.
class _CoreActions {
  const _CoreActions(this.context, this.core, this.notice);

  final BuildContext context;
  final LocalCore core;
  final CoreNotice notice;

  Future<void> start() async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    _report(l10n, await app.startLocalCore(core.id),
        l10n.t('app_native.local_core.started'));
  }

  Future<void> stop() async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    final ok = await showDestructiveConfirm(
      context,
      title: l10n.t('app_native.local_core.stop_title'),
      message: l10n.t('app_native.local_core.stop_desc',
          {'name': app.localCoreName(core)}),
      confirmLabel: l10n.t('app_native.local_core.stop'),
    );
    if (!ok) return;
    _report(l10n, await app.stopLocalCore(core.id),
        l10n.t('app_native.local_core.stopped'));
  }

  Future<void> restart(ConfirmCoreRestart confirm) async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    if (!await confirm(context)) return;
    final connected = app.isConnectedToBundledCore && app.activeLocalCore == core;
    _report(
      l10n,
      await app.restartLocalCore(core.id),
      l10n.t(connected ? 'core.restart_done' : 'app_native.local_core.started'),
    );
  }

  void _report(
    AppLocalizations l10n,
    ({bool ok, String? error}) result,
    String done,
  ) {
    if (result.ok) {
      notice(done);
    } else if (result.error != null) {
      notice('${l10n.t('common.operation_fail')}: ${result.error}');
    }
  }
}

/// The cores on this device in the settings' connection page.
class LocalCoresSection extends StatelessWidget {
  const LocalCoresSection({
    super.key,
    required this.notice,
    required this.confirmRestart,
    required this.onReconnected,
  });

  final CoreNotice notice;
  final ConfirmCoreRestart confirmRestart;

  /// Called when the App may be connected to another core, or to a freshly
  /// started one.
  final VoidCallback onReconnected;

  Future<void> _add(BuildContext context) async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    await StudioSettingsNavScope.maybeOf(context)?.openFormEditor(
      context,
      title: l10n.t('app_native.local_core.add'),
      description: l10n.t('app_native.local_core.add_desc'),
      saveLabel: l10n.t('common.create'),
      saveInDialog: true,
      fields: [
        StudioFormFieldSpec(
          key: 'name',
          label: l10n.t('common.name'),
          hintText: l10n.t('app_native.local_core.name_hint'),
          maxLength: 32,
          autofocus: true,
        ),
      ],
      validator: (v) => (v['name'] ?? '').trim().isEmpty
          ? l10n.t('app_native.local_core.name_required')
          : null,
      onSave: (v) async {
        final id = await app.createLocalCore(v['name']!);
        // The core is in the list from now on and shows how its start goes.
        unawaited(app.startLocalCore(id).then((result) {
          if (result.ok) {
            notice(l10n.t('app_native.local_core.started'));
          } else if (result.error != null) {
            notice('${l10n.t('common.operation_fail')}: ${result.error}');
          }
        }));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final host = BundledCoreHost.instance;
    final limit = host.maxCores;
    final full = limit != null && app.localCores.length >= limit;
    final canAdd = host.canManageCores && !full;
    return StudioGroupedSection(
      title: l10n.t('core.bundled_section'),
      footer: !host.canManageCores
          ? l10n.t('app_native.local_core.old_launcher')
          : full
              ? '${l10n.t('app_native.local_core.footer')}\n'
                  '${l10n.t('app_native.local_core.limit', {'n': '$limit'})}'
              : l10n.t('app_native.local_core.footer'),
      children: [
        for (final core in app.localCores) _row(context, app, core, l10n, tokens),
        StudioGroupedRow(
          key: const Key('local-core-add'),
          leading: Icon(
            LucideIcons.plus,
            size: 19,
            color: canAdd
                ? tokens.primary
                : tokens.mutedForeground.withValues(alpha: 0.45),
          ),
          title: l10n.t('app_native.local_core.add'),
          tintColor: canAdd ? tokens.primary : null,
          titleColor:
              canAdd ? null : tokens.mutedForeground.withValues(alpha: 0.45),
          showChevron: canAdd,
          onTap: canAdd ? () => _add(context) : null,
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    AppState app,
    LocalCore core,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final actions = _CoreActions(context, core, notice);
    final running = core.running == true;
    final current = app.isConnectedToBundledCore && app.activeLocalCore == core;
    // A phone has no room for it beside the name; the core's page shows it.
    final showVersion = running && MediaQuery.sizeOf(context).width >= 860;
    return StudioGroupedRow(
      key: Key('local-core-${core.id}'),
      leading: Icon(
        LucideIcons.cpu,
        size: 19,
        color: current ? tokens.primary : tokens.foreground.withValues(alpha: 0.82),
      ),
      title: app.localCoreName(core),
      badge: localCoreBadge(core, l10n),
      value: showVersion ? core.version?.formatted() ?? '' : '',
      valueMono: true,
      showChevron: true,
      // Closing a core is left to its page, a closed one can be started here.
      trailing: running || core.busy
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                V2Button(
                  key: Key('local-core-start-${core.id}'),
                  variant: V2ButtonVariant.outline,
                  size: V2ButtonSize.sm,
                  label: l10n.t('app_native.local_core.start_short'),
                  onPressed: () async {
                    await actions.start();
                    if (current) onReconnected();
                  },
                ),
                const SizedBox(width: 8),
                Icon(
                  LucideIcons.chevronRight,
                  size: 16,
                  color: tokens.mutedForeground.withValues(alpha: 0.52),
                ),
              ],
            ),
      onTap: () => StudioSettingsNavScope.maybeOf(context)?.pushPage(
        title: app.localCoreName(core),
        builder: (_) => LocalCoreView(
          id: core.id,
          notice: notice,
          confirmRestart: confirmRestart,
          onReconnected: onReconnected,
        ),
      ),
    );
  }
}

/// Everything about one local core.
class LocalCoreView extends StatelessWidget {
  const LocalCoreView({
    super.key,
    required this.id,
    required this.notice,
    required this.confirmRestart,
    required this.onReconnected,
  });

  final String id;
  final CoreNotice notice;
  final ConfirmCoreRestart confirmRestart;
  final VoidCallback onReconnected;

  Future<void> _rename(BuildContext context, AppState app, LocalCore core) async {
    final l10n = AppLocalizations.of(context);
    await StudioSettingsNavScope.maybeOf(context)?.openFormEditor(
      context,
      title: l10n.t('common.name'),
      saveLabel: l10n.t('common.save'),
      saveInDialog: true,
      fields: [
        StudioFormFieldSpec(
          key: 'name',
          label: l10n.t('common.name'),
          initialValue: app.localCoreName(core),
          maxLength: 32,
          autofocus: true,
        ),
      ],
      validator: (v) => (v['name'] ?? '').trim().isEmpty
          ? l10n.t('app_native.local_core.name_required')
          : null,
      onSave: (v) => app.renameLocalCore(core.id, v['name']!),
    );
  }

  Future<void> _delete(BuildContext context, AppState app, LocalCore core) async {
    final l10n = AppLocalizations.of(context);
    final nav = StudioSettingsNavScope.maybeOf(context);
    final ok = await showDestructiveConfirm(
      context,
      title: l10n.t('app_native.local_core.delete_title'),
      message: l10n.t('app_native.local_core.delete_desc', {
        'name': app.localCoreName(core),
        'path': core.dataDir ?? '',
      }),
      confirmLabel: l10n.t('app_native.local_core.delete'),
    );
    if (!ok) return;
    final wasActive = app.activeLocalCore == core;
    try {
      await app.deleteLocalCore(core.id);
      notice(l10n.t('app_native.local_core.deleted'));
      nav?.popPage();
      if (wasActive) onReconnected();
    } catch (e) {
      notice('${l10n.t('common.delete_fail')}: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final core = app.localCore(id);
    if (core == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final disabledInk = tokens.mutedForeground.withValues(alpha: 0.45);
    final actions = _CoreActions(context, core, notice);
    final running = core.running == true;
    final current = app.isConnectedToBundledCore && app.activeLocalCore == core;
    final canManage = BundledCoreHost.instance.canManageCores;
    final canOpenFolder = !kIsWeb &&
        (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

    Widget action(String key, IconData icon, Color color, VoidCallback onTap) =>
        StudioGroupedRow(
          leading: Icon(icon, size: 19, color: core.busy ? disabledInk : color),
          title: l10n.t(key),
          titleColor: core.busy ? disabledInk : color,
          onTap: core.busy ? null : onTap,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.cpu, size: 19, color: iconInk),
              title: l10n.t('common.status'),
              badge: localCoreBadge(core, l10n),
              value: running ? core.version?.formatted() ?? '' : '',
              valueMono: true,
            ),
            if (core.url != null)
              StudioGroupedRow(
                leading: Icon(LucideIcons.link, size: 19, color: iconInk),
                title: l10n.t('core.bundled_url'),
                value: core.url!,
                valueMono: true,
              ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          children: [
            if (running && !current)
              action('app_native.local_core.switch_to', LucideIcons.arrowLeftRight,
                  tokens.primary, () async {
                final profile = app.connections
                    .where((c) => app.localCoreOf(c) == core)
                    .firstOrNull;
                if (profile == null) return;
                try {
                  await app.selectConnection(profile.id);
                  onReconnected();
                } catch (e) {
                  notice(e.toString());
                }
              }),
            if (running) ...[
              action('core.restart_action', LucideIcons.rotateCw, tokens.primary,
                  () async {
                await actions.restart(confirmRestart);
                if (current) onReconnected();
              }),
              action('app_native.local_core.stop', LucideIcons.power,
                  tokens.destructive, actions.stop),
            ] else
              action('app_native.local_core.start', LucideIcons.play,
                  tokens.success, () async {
                await actions.start();
                if (current) onReconnected();
              }),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          footer: l10n.t(!canManage
              ? 'app_native.local_core.old_launcher'
              : !kIsWeb && Platform.isAndroid
                  ? 'app_native.local_core.autostart_hint_android'
                  : 'app_native.local_core.autostart_hint'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.rocket, size: 19, color: iconInk),
              title: l10n.t('app_native.local_core.autostart'),
              trailing: V2Switch(
                key: const Key('local-core-autostart'),
                value: core.autostart,
                onChanged: canManage ? (on) => _setAutostart(app, l10n, on) : null,
              ),
              onTap: canManage
                  ? () => _setAutostart(app, l10n, !core.autostart)
                  : null,
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.pencil, size: 19, color: iconInk),
              title: l10n.t('common.name'),
              value: app.localCoreName(core),
              showChevron: true,
              onTap: core.busy ? null : () => _rename(context, app, core),
            ),
            if (core.dataDir != null)
              StudioGroupedRow(
                leading: Icon(LucideIcons.folder, size: 19, color: iconInk),
                title: l10n.t('app_native.local_core.data_dir'),
                value: core.dataDir!,
                valueMono: true,
                trailingIcon: canOpenFolder ? LucideIcons.externalLink : null,
                onTap: canOpenFolder
                    ? () => unawaited(openLocalFolder(core.dataDir!))
                    : null,
              ),
          ],
        ),
        if (!core.isMain) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                key: const Key('local-core-delete'),
                leading: Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: core.busy ? disabledInk : tokens.destructive,
                ),
                title: l10n.t('app_native.local_core.delete'),
                tintColor: core.busy ? null : tokens.destructive,
                titleColor: core.busy ? disabledInk : null,
                onTap: core.busy ? null : () => _delete(context, app, core),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _setAutostart(AppState app, AppLocalizations l10n, bool on) async {
    try {
      await app.setLocalCoreAutostart(id, on);
    } catch (e) {
      notice('${l10n.t('common.save_fail')}: $e');
    }
  }
}
