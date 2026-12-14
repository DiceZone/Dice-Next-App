import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../layout/app_shell.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/draggable_panel.dart';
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    const colors = [
      (Color(0xFF23243B), Color(0xFFEBEBFF), Color(0xFF5B57E5)),
      (Color(0xFF1E2B3B), Color(0xFFE5F1FE), Color(0xFF0284C7)),
      (Color(0xFF1C3028), Color(0xFFE3F6EE), Color(0xFF0D9488)),
      (Color(0xFF35261E), Color(0xFFFDEEE5), Color(0xFFEA580C)),
    ];
    Widget shortcut(String path) {
      final item = _destinations[path]!;
      final index = _defaults.indexOf(path);
      final palette =
          colors[index >= 0
              ? index
              : _destinations.keys.toList().indexOf(path) % colors.length];
      final uri = Uri.parse(path);
      return KeyedSubtree(
        key: ValueKey('dashboard-action-$path'),
        child: _QuickDrillCard(
          icon: item.icon,
          title: context.tr(item.label),
          cardBg: dark ? palette.$1 : palette.$2,
          accent: palette.$3,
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
                context.tr('app_native.overview.actions'),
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
              tooltip: context.tr('app_native.overview.edit'),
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
              tooltip: context.tr('app_native.overview.up'),
              icon: LucideIcons.chevronUp,
              onPressed: index == 0 ? null : () => move(-1),
            ),
            V2Button(
              variant: V2ButtonVariant.ghost,
              size: V2ButtonSize.icon,
              tooltip: context.tr('app_native.overview.down'),
              icon: LucideIcons.chevronDown,
              onPressed: index == selected.length - 1 ? null : () => move(1),
            ),
          ],
          V2Button(
            variant: V2ButtonVariant.ghost,
            size: V2ButtonSize.icon,
            tooltip: context.tr(
              index >= 0
                  ? 'app_native.overview.remove'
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
      child: Material(
        color: tokens.card,
        borderRadius: BorderRadius.circular(16),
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
                        context.tr('app_native.overview.edit'),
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
                    label: context.tr('app_native.overview.reset'),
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
    required this.cardBg,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final Color cardBg;
  final Color accent;
  final VoidCallback onTap;

  @override
  State<_QuickDrillCard> createState() => _QuickDrillCardState();
}

class _QuickDrillCardState extends State<_QuickDrillCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hoverBg = Color.lerp(
      widget.cardBg,
      widget.accent,
      isDark ? 0.14 : 0.08,
    )!;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
          decoration: BoxDecoration(
            color: _hovered ? hoverBg : widget.cardBg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Icon(widget.icon, size: 15, color: widget.accent),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
