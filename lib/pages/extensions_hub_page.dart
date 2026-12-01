import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../layout/app_shell.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/v2_ui.dart';
import 'extensions/modules_rules_decks_pages.dart' show extractExtMaps;

export 'extensions/ai_page.dart' show AiPage;
export 'extensions/modules_rules_decks_pages.dart'
    show ModulesPage, RulesPage, DecksPage;
export 'extensions/replies_commands_help_pages.dart'
    show RepliesPage, CommandsPage, HelpDocsPage;

// ============================================================================
// Extensions Hub (/extensions)
// ============================================================================

class ExtensionsHubPage extends StatefulWidget {
  const ExtensionsHubPage({super.key});

  @override
  State<ExtensionsHubPage> createState() => _ExtensionsHubPageState();
}

class _ExtensionsHubPageState extends State<ExtensionsHubPage> {
  final Map<String, int> _counts = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCounts());
  }

  Future<void> _loadCounts() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    try {
      final results = await Future.wait<dynamic>([
        api.getJson('/api/plugins/js').catchError((_) => const []),
        api.getJson('/api/mod/lua').catchError((_) => const []),
        api.getJson('/api/rules').catchError((_) => const {}),
        api.getJson('/api/decks').catchError((_) => const []),
        api.getJson('/api/causal/rules').catchError((_) => const []),
        api.getJson('/api/commands').catchError((_) => const []),
        api.getJson('/api/help/files').catchError((_) => const []),
        api.getJson('/api/system/ai').catchError((_) => const {}),
      ]);
      if (!mounted) return;
      final jsCount = extractExtMaps(results[0]).length;
      final luaCount = extractExtMaps(results[1]).length;
      final ruleCount = extractExtMaps(results[2], ['packs']).length;
      final deckCount = extractExtMaps(results[3]).length;
      final replyCount = extractExtMaps(results[4]).length;
      final cmdCount = extractExtMaps(results[5]).length;
      final helpCount = extractExtMaps(results[6]).length;
      final aiMap = results[7] is Map<String, dynamic>
          ? results[7] as Map<String, dynamic>
          : const <String, dynamic>{};
      final aiModels =
          aiMap['models'] is List ? (aiMap['models'] as List).length : 0;

      setState(() {
        _counts['/modules'] = jsCount + luaCount;
        _counts['/rules'] = ruleCount;
        _counts['/decks'] = deckCount;
        _counts['/replies'] = replyCount;
        _counts['/commands'] = cmdCount;
        _counts['/help'] = helpCount;
        _counts['/ai'] = aiModels;
      });
    } catch (_) {
      // ignore transient network errors
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final items = <({
      String path,
      IconData icon,
      Color tint,
      Color cardBg,
      String title,
      String desc,
    })>[
      (
        path: '/modules',
        icon: LucideIcons.puzzle,
        tint: const Color(0xFF5B57E5),
        cardBg: isDark ? const Color(0xFF23243B) : const Color(0xFFEBEBFF),
        title: l10n.t('nav.modules'),
        desc: l10n.t('modules.subtitle'),
      ),
      (
        path: '/rules',
        icon: LucideIcons.scroll,
        tint: const Color(0xFF0284C7),
        cardBg: isDark ? const Color(0xFF1E2B3B) : const Color(0xFFE5F1FE),
        title: l10n.t('nav.rules'),
        desc: l10n.t('rules.desc'),
      ),
      (
        path: '/decks',
        icon: LucideIcons.layers,
        tint: const Color(0xFFD97706),
        cardBg: isDark ? const Color(0xFF332D1D) : const Color(0xFFFEF5DE),
        title: l10n.t('nav.decks'),
        desc: l10n.t('decks.subtitle'),
      ),
      (
        path: '/replies',
        icon: LucideIcons.messageSquareText,
        tint: const Color(0xFF0D9488),
        cardBg: isDark ? const Color(0xFF1C3028) : const Color(0xFFE3F6EE),
        title: l10n.t('nav.replies'),
        desc: l10n.t('replies.subtitle'),
      ),
      (
        path: '/commands',
        icon: LucideIcons.bookText,
        tint: const Color(0xFF8B5CF6),
        cardBg: isDark ? const Color(0xFF2C223B) : const Color(0xFFF2E8FD),
        title: l10n.t('nav.commands'),
        desc: l10n.t('commands.subtitle'),
      ),
      (
        path: '/help',
        icon: LucideIcons.circleHelp,
        tint: const Color(0xFFDB2777),
        cardBg: isDark ? const Color(0xFF36212C) : const Color(0xFFFCEAF1),
        title: l10n.t('nav.help'),
        desc: l10n.t('helpdoc.desc'),
      ),
      (
        path: '/ai',
        icon: LucideIcons.sparkles,
        tint: const Color(0xFFEA580C),
        cardBg: isDark ? const Color(0xFF35261E) : const Color(0xFFFDEEE5),
        title: l10n.t('nav.ai'),
        desc: l10n.t('ai.desc'),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final hPad = w >= 640 ? 28.0 : 16.0;
        final cols = w >= 1020 ? 3 : (w >= 640 ? 2 : 1);

        return RefreshIndicator(
          color: tokens.primary,
          onRefresh: _loadCounts,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                V2PageHeader(title: l10n.t('nav.ext_mgmt')),
                const SizedBox(height: 18),
                if (cols == 1)
                  Column(
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        _ExtensionDopamineCard(
                          icon: items[i].icon,
                          tint: items[i].tint,
                          cardBg: items[i].cardBg,
                          title: items[i].title,
                          desc: items[i].desc.endsWith('.subtitle')
                              ? ''
                              : items[i].desc,
                          count: _counts[items[i].path],
                          compactRow: true,
                          onTap: () => StudioShellScope.navigate(
                            context,
                            items[i].path,
                          ),
                        ),
                      ],
                    ],
                  )
                else
                  Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      for (final item in items)
                        SizedBox(
                          width: (w - hPad * 2 - 14 * (cols - 1)) / cols,
                          height: 140,
                          child: _ExtensionDopamineCard(
                            icon: item.icon,
                            tint: item.tint,
                            cardBg: item.cardBg,
                            title: item.title,
                            desc: item.desc.endsWith('.subtitle')
                                ? item.path
                                : item.desc,
                            count: _counts[item.path],
                            compactRow: false,
                            onTap: () =>
                                StudioShellScope.navigate(context, item.path),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ExtensionDopamineCard extends StatefulWidget {
  const _ExtensionDopamineCard({
    required this.icon,
    required this.tint,
    required this.cardBg,
    required this.title,
    required this.desc,
    required this.count,
    required this.compactRow,
    required this.onTap,
  });

  final IconData icon;
  final Color tint;
  final Color cardBg;
  final String title;
  final String desc;
  final int? count;
  final bool compactRow;
  final VoidCallback onTap;

  @override
  State<_ExtensionDopamineCard> createState() => _ExtensionDopamineCardState();
}

class _ExtensionDopamineCardState extends State<_ExtensionDopamineCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hoverBg = Color.lerp(
      widget.cardBg,
      widget.tint,
      isDark ? 0.14 : 0.08,
    )!;
    final iconBoxBg = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.72);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: EdgeInsets.all(widget.compactRow ? 14 : 18),
          decoration: BoxDecoration(
            color: _hovered ? hoverBg : widget.cardBg,
            borderRadius: BorderRadius.circular(tokens.r(14)),
          ),
          child: widget.compactRow
              ? Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: iconBoxBg,
                        borderRadius: BorderRadius.circular(tokens.r(10)),
                      ),
                      alignment: Alignment.center,
                      child: Icon(widget.icon, size: 18, color: widget.tint),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.foreground,
                            ),
                          ),
                          if (widget.desc.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              widget.desc,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.mutedForeground,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (widget.count != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        '${widget.count}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: widget.tint,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    Icon(
                      LucideIcons.chevronRight,
                      size: 15,
                      color: tokens.mutedForeground,
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: iconBoxBg,
                            borderRadius: BorderRadius.circular(tokens.r(9)),
                          ),
                          alignment: Alignment.center,
                          child: Icon(widget.icon, size: 17, color: widget.tint),
                        ),
                        const Spacer(),
                        if (widget.count != null)
                          Text(
                            '${widget.count}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: widget.tint,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: Text(
                        widget.desc,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: tokens.mutedForeground,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
