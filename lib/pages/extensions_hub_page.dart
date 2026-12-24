import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../layout/app_nav_catalog.dart';
import '../layout/app_shell.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/studio_drilldown.dart';
import '../widgets/v2_ui.dart';
import 'settings_page.dart' show showSettingsModal;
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
    return _HubScaffold(
      title: l10n.t('nav.ext_mgmt'),
      pageName: 'EXTENSIONS',
      storageKey: 'extensions-hub-list',
      onRefresh: _loadCounts,
      children: [
        StudioGroupedSection(
          children: [
            for (final item in appExtensionsGroup.children)
              _hubRow(
                context,
                icon: item.icon,
                title: l10n.t(item.labelKey),
                subtitle: _subtitleFor(l10n, item.path),
                count: _counts[item.path],
                location: item.path,
              ),
          ],
        ),
      ],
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
    return _HubScaffold(
      title: l10n.t('nav.data_mgmt'),
      pageName: 'DATA',
      storageKey: 'data-hub-list',
      children: [
        for (final (index, item) in appDataGroup.children.indexed) ...[
          if (index > 0) const SizedBox(height: 16),
          StudioGroupedSection(
            title: dataDestinations.containsKey(item.path)
                ? l10n.t(item.labelKey)
                : null,
            children: [
              if (dataDestinations[item.path] case final parts?)
                for (final part in parts)
                  _hubRow(
                    context,
                    icon: part.icon,
                    title: l10n.t(part.labelKey),
                    location: '${item.path}?part=${part.id}',
                  )
              else
                _hubRow(
                  context,
                  icon: item.icon,
                  title: l10n.t(item.labelKey),
                  location: item.path,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ============================================================================
// Control (/control) — Narrow-screen tab listing every other first-level page
// ============================================================================

class ControlHubPage extends StatelessWidget {
  const ControlHubPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _HubScaffold(
      title: l10n.t('app.tab_control'),
      pageName: 'CONTROL',
      storageKey: 'control-hub-list',
      isTab: true,
      children: [
        for (final (index, items)
            in [appModuleNavItems, appSystemNavItems].indexed) ...[
          if (index > 0) const SizedBox(height: 16),
          StudioGroupedSection(
            children: [
              for (final item in items)
                _hubRow(
                  context,
                  icon: item.icon,
                  title: l10n.t(item.labelKey),
                  location: item.path,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ============================================================================
// Shared hub layout
// ============================================================================

Widget _hubRow(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String location,
  String subtitle = '',
  int? count,
}) =>
    StudioGroupedRow(
      leading: Icon(
        icon,
        size: 19,
        color: AppTokens.of(context).foreground.withValues(alpha: 0.82),
      ),
      title: title,
      subtitle: subtitle.isEmpty ? null : subtitle,
      value: count?.toString(),
      valueMono: count != null,
      showChevron: true,
      onTap: () => location == '/settings' &&
              MediaQuery.sizeOf(context).width >= 860
          ? showSettingsModal(context)
          : StudioShellScope.navigate(context, location),
    );

/// Grouped list on the settings canvas. Narrow secondary pages get the back
/// bar; tabs ([isTab]) and wide layouts get the page heading.
class _HubScaffold extends StatelessWidget {
  const _HubScaffold({
    required this.title,
    required this.pageName,
    required this.storageKey,
    required this.children,
    this.isTab = false,
    this.onRefresh,
  });

  final String title;
  final String pageName;
  final String storageKey;
  final List<Widget> children;
  final bool isTab;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDesktop = MediaQuery.sizeOf(context).width >= 860;
    final showBar = !isDesktop && !isTab;
    final isMac = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
    final topSafe = MediaQuery.paddingOf(context).top + (isMac ? 30 : 0);

    final list = LayoutBuilder(
      builder: (context, constraints) {
        final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
        return SingleChildScrollView(
          key: PageStorageKey<String>(storageKey),
          physics: onRefresh == null
              ? null
              : const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(hPad, showBar ? 12 : 20, hPad, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!showBar) ...[
                    V2PageHeader(title: title, pageName: pageName),
                    const SizedBox(height: 16),
                  ],
                  ...children,
                ],
              ),
            ),
          ),
        );
      },
    );

    return StudioGroupedStyleScope(
      groupedSheet: true,
      child: StudioCanvas(
        color: showBar
            ? tokens.canvasGrouped
            : StudioGroupedStyleScope.areaColor(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showBar) ...[
              SizedBox(height: topSafe),
              StudioSubPageBar(
                title: title,
                onBack: () => StudioShellScope.maybeOf(context)?.goBack(),
              ),
            ],
            Expanded(
              child: onRefresh == null
                  ? list
                  : RefreshIndicator(
                      color: tokens.primary,
                      onRefresh: onRefresh!,
                      child: list,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
