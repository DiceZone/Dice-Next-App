import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../layout/app_nav_catalog.dart';
import '../layout/app_shell.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/studio_drilldown.dart';
import '../widgets/v2_ui.dart';
import 'extensions/modules_rules_decks_pages.dart' show extractExtMaps;

export 'extensions/ai_page.dart' show AiPage;
export 'extensions/modules_rules_decks_pages.dart'
    show ModulesPage, RulesPage, DecksPage;
export 'extensions/replies_commands_help_pages.dart'
    show RepliesPage, CommandsPage, HelpDocsPage;

// ============================================================================
// Extensions Hub (/extensions) — Settings-style grouped list (no big cards!)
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

  /// Loads only the 3 extension item counts (JS/Lua plugins, rules, decks) —
  /// intentionally NEVER requests replies/commands/help/ai here.
  Future<void> _loadCounts() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    try {
      final results = await Future.wait<dynamic>([
        api.getJson('/api/plugins/js').catchError((_) => const []),
        api.getJson('/api/mod/lua').catchError((_) => const []),
        api.getJson('/api/rules').catchError((_) => const {}),
        api.getJson('/api/decks').catchError((_) => const []),
      ]);
      if (!mounted) return;
      final jsCount = extractExtMaps(results[0]).length;
      final luaCount = extractExtMaps(results[1]).length;
      final ruleCount = extractExtMaps(results[2], ['packs']).length;
      final deckCount = extractExtMaps(results[3]).length;

      setState(() {
        _counts['/modules'] = jsCount + luaCount;
        _counts['/rules'] = ruleCount;
        _counts['/decks'] = deckCount;
      });
    } catch (_) {
      // Ignore transient network errors; list stays usable without counts.
    }
  }

  String _subtitleFor(AppLocalizations l10n, String path) {
    final key = switch (path) {
      '/modules' => 'modules.subtitle',
      '/rules' => 'rules.desc',
      '/decks' => 'decks.subtitle',
      _ => '',
    };
    if (key.isEmpty) return '';
    final v = l10n.t(key);
    return v == key || v.endsWith('.subtitle') ? '' : v;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final isDesktop = MediaQuery.sizeOf(context).width >= 860;
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    return StudioGroupedStyleScope(
      groupedSheet: true,
      child: StudioCanvas(
        color: isDesktop
            ? StudioGroupedStyleScope.areaColor(context)
            : tokens.canvasGrouped,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final hPad = w >= 640 ? 28.0 : 16.0;

            return RefreshIndicator(
              color: tokens.primary,
              onRefresh: _loadCounts,
              child: SingleChildScrollView(
                key: const PageStorageKey<String>('extensions-hub-list'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(hPad, 20, hPad, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        V2PageHeader(title: l10n.t('nav.ext_mgmt')),
                        const SizedBox(height: 16),
                        StudioGroupedSection(
                          children: [
                            for (final item in appExtensionsGroup.children)
                              StudioGroupedRow(
                                leading: Icon(
                                  item.icon,
                                  size: 19,
                                  color: iconInk,
                                ),
                                title: l10n.t(item.labelKey),
                                subtitle: _subtitleFor(l10n, item.path).isEmpty
                                    ? null
                                    : _subtitleFor(l10n, item.path),
                                value: _counts[item.path] != null
                                    ? '${_counts[item.path]}'
                                    : null,
                                valueMono: _counts[item.path] != null,
                                showChevron: true,
                                onTap: () => StudioShellScope.navigate(
                                  context,
                                  item.path,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// ============================================================================
// Data Management Hub (/data) — Narrow-screen Settings-style grouped list
// ============================================================================

class DataHubPage extends StatelessWidget {
  const DataHubPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final isDesktop = MediaQuery.sizeOf(context).width >= 860;
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    return StudioGroupedStyleScope(
      groupedSheet: true,
      child: StudioCanvas(
        color: isDesktop
            ? StudioGroupedStyleScope.areaColor(context)
            : tokens.canvasGrouped,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isDesktop)
              StudioSubPageBar(
                title: l10n.t('nav.data_mgmt'),
                onBack: () => StudioShellScope.maybeOf(context)?.goBack(),
              ),
            Expanded(
              child: SingleChildScrollView(
                key: const PageStorageKey<String>('data-hub-list'),
                padding: EdgeInsets.fromLTRB(
                  isDesktop ? 28 : 16,
                  isDesktop ? 22 : 12,
                  isDesktop ? 28 : 16,
                  32,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (isDesktop) ...[
                          V2PageHeader(title: l10n.t('nav.data_mgmt')),
                          const SizedBox(height: 16),
                        ],
                        for (final item in appDataGroup.children) ...[
                          StudioGroupedSection(
                            title: dataDestinations.containsKey(item.path)
                                ? l10n.t(item.labelKey)
                                : null,
                            children: [
                              if (dataDestinations[item.path] case final parts?)
                                for (final part in parts)
                                  StudioGroupedRow(
                                    leading: Icon(part.icon, size: 19, color: iconInk),
                                    title: l10n.t(part.labelKey),
                                    showChevron: true,
                                    onTap: () => StudioShellScope.navigate(
                                      context, '${item.path}?part=${part.id}',
                                    ),
                                  )
                              else
                                StudioGroupedRow(
                                  leading: Icon(item.icon, size: 19, color: iconInk),
                                  title: l10n.t(item.labelKey),
                                  showChevron: true,
                                  onTap: () => StudioShellScope.navigate(context, item.path),
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
