import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../layout/app_shell.dart';
import '../skin/skin_theme.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/draggable_panel.dart';
import '../widgets/overflow_text.dart';
import '../widgets/v2_ui.dart';
import 'settings_page.dart';

const _defaults = ['/runtime-logs', '/statistics', '/adapters', '/logs'];
final _destinations = StudioShellScope.shortcutDestinations;

List<String> _load(AppState app) {
  final saved = app.dashboardActions;
  if (saved == null) return _defaults;
  return saved
      .where(_destinations.containsKey)
      .toSet()
      .take(AppState.maxDashboardActions)
      .toList();
}

class DashboardActions extends StatelessWidget {
  const DashboardActions({super.key});

  static Future<void> _edit(BuildContext context) async {
    final app = context.read<AppState>();
    final paths = await showDialog<List<String>>(
      context: context,
      builder: (_) => _ActionPicker(initial: _load(app)),
    );
    if (paths == null || !context.mounted) return;
    try {
      if (await app.saveDashboardActions(paths)) return;
    } catch (_) {
      // Storage may be unavailable on this device.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('common.save_fail'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final paths = _load(context.watch<AppState>());
    Widget shortcut(String path) {
      final item = _destinations[path]!;
      final uri = Uri.parse(path);
      return KeyedSubtree(
        key: ValueKey('dashboard-action-$path'),
        child: _QuickDrillCard(
          icon: item.icon,
          title: context.tr(item.label),
          onTap: () {
            if (uri.path == '/settings') {
              showSettingsModal(
                context,
                section: uri.queryParameters['section'],
              );
            } else {
              StudioShellScope.navigate(context, path);
            }
          },
        ),
      );
    }

    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(LucideIcons.zap, size: 16, color: tokens.mutedForeground),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                context.tr('dashboard_shortcuts.title'),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: tokens.foreground,
                ),
              ),
            ),
            V2Button(
              key: const ValueKey('dashboard-customize'),
              icon: LucideIcons.slidersHorizontal,
              label: context.tr('app_native.overview.customize'),
              size: V2ButtonSize.sm,
              variant: V2ButtonVariant.ghost,
              tooltip: context.tr('dashboard_shortcuts.customize'),
              onPressed: () => _edit(context),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            const gap = 12.0;
            final maxColumns = box.maxWidth >= 680
                ? 4
                : box.maxWidth >= 310
                ? 2
                : 1;
            final columns = paths.length.clamp(1, maxColumns);
            final width = (box.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final path in paths)
                  SizedBox(width: width, child: shortcut(path)),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ActionPicker extends StatefulWidget {
  const _ActionPicker({required this.initial});
  final List<String> initial;

  @override
  State<_ActionPicker> createState() => _ActionPickerState();
}

class _ActionPickerState extends State<_ActionPicker> {
  late final selected = [...widget.initial];

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final full = selected.length >= AppState.maxDashboardActions;
    Widget entry(String path) {
      final item = _destinations[path]!;
      final index = selected.indexOf(path);
      void move(int delta) => setState(() {
        selected.removeAt(index);
        selected.insert(index + delta, path);
      });
      return Row(
        key: ValueKey('shortcut-choice-$path'),
        children: [
          Icon(item.icon, size: 16, color: tokens.mutedForeground),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.tr(item.label),
              style: const TextStyle(fontSize: 14),
            ),
          ),
          if (index >= 0) ...[
            V2Button(
              variant: V2ButtonVariant.ghost,
              size: V2ButtonSize.icon,
              tooltip: context.tr('common.move_up'),
              icon: LucideIcons.chevronUp,
              onPressed: index == 0 ? null : () => move(-1),
            ),
            V2Button(
              variant: V2ButtonVariant.ghost,
              size: V2ButtonSize.icon,
              tooltip: context.tr('common.move_down'),
              icon: LucideIcons.chevronDown,
              onPressed: index == selected.length - 1 ? null : () => move(1),
            ),
          ],
          V2Button(
            variant: V2ButtonVariant.ghost,
            size: V2ButtonSize.icon,
            tooltip: context.tr(
              index >= 0
                  ? 'common.remove'
                  : full
                  ? 'app_native.overview.full'
                  : 'common.add',
            ),
            icon: index < 0 ? LucideIcons.plus : LucideIcons.minus,
            onPressed: index < 0 && full
                ? null
                : () => setState(() {
                    if (index < 0) {
                      if (selected.length < AppState.maxDashboardActions &&
                          !selected.contains(path)) {
                        selected.add(path);
                      }
                    } else {
                      selected.remove(path);
                    }
                  }),
          ),
        ],
      );
    }

    return StudioDraggablePanel(
      margin: const EdgeInsets.all(14),
      child: SkinPanel(
        includeBorder: false,
        decoration: tokens.skinned(
          'dialog',
          BoxDecoration(
            color: tokens.card,
            borderRadius: BorderRadius.circular(tokens.r(16)),
          ),
        ),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 410, maxHeight: 540),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioPanelDragHandle(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('dashboard_shortcuts.customize'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${selected.length} / ${AppState.maxDashboardActions}',
                      style: TextStyle(
                        fontSize: 13,
                        color: full ? tokens.primary : tokens.mutedForeground,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (full)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    context.tr('app_native.overview.full'),
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.mutedForeground,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  children: [
                    for (final path in selected) entry(path),
                    if (selected.length < _destinations.length) ...[
                      Divider(color: tokens.border, height: 24),
                      for (final path in _destinations.keys)
                        if (!selected.contains(path)) entry(path),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.sm,
                    label: context.tr('dashboard_shortcuts.restore'),
                    onPressed: () => setState(
                      () => selected
                        ..clear()
                        ..addAll(_defaults),
                    ),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    label: context.tr('common.cancel'),
                    onPressed: () => Navigator.pop(context),
                  ),
                  V2Button(
                    size: V2ButtonSize.sm,
                    label: context.tr('common.save'),
                    onPressed: () => Navigator.pop(context, selected),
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

class _QuickDrillCard extends StatefulWidget {
  const _QuickDrillCard({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  State<_QuickDrillCard> createState() => _QuickDrillCardState();
}

class _QuickDrillCardState extends State<_QuickDrillCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final accent = tokens.primary;
    // Theme colors already interpolate. Only the pointer effect has its own timer.
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: TweenAnimationBuilder<double>(
          duration: const Duration(milliseconds: 120),
          tween: Tween(end: _hovered ? 0.07 : 0.0),
          builder: (context, hover, child) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
            decoration: tokens.skinned(
              'card',
              BoxDecoration(
                color: Color.alphaBlend(
                  accent.withValues(alpha: (tokens.skin == null ? tokens.shortcutTint : 0) + hover),
                  tokens.card,
                ),
                borderRadius: BorderRadius.circular(tokens.r(14)),
              ),
              own: const {'fill'},
            ),
            child: child,
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: tokens.card.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(tokens.r(8)),
                ),
                alignment: Alignment.center,
                child: Icon(widget.icon, size: 15, color: accent),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: OverflowText(
                  widget.title,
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
        ),
      ),
    );
  }
}
