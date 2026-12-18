import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../layout/app_nav_catalog.dart';
import '../../widgets/studio_drilldown.dart';

/// A parent route owns the filters, pagination and results of its child views.
abstract class DataSectionPage extends StatefulWidget {
  const DataSectionPage(this.route, {super.key, this.initialPart});

  final String route;
  final String? initialPart;
}

abstract class DataSectionState<T extends DataSectionPage> extends State<T> {
  final _drill = StudioDrillController();
  List<DataDestination> get _parts => dataDestinations[widget.route]!;
  DataDestination? get _linked => _parts.where((e) => e.id == widget.initialPart).firstOrNull;

  late String selectedPart = (_linked ?? _parts.first).id;
  String get sectionTitle => context.tr(_parts.firstWhere((e) => e.id == selectedPart).labelKey);
  String? countFor(String part) => null;

  /// Add / refresh actions of a part: after the filters on wide screens,
  /// icons in the top-right corner on narrow ones.
  List<StudioSettingsAction> actionsFor(String part) => const [];
  bool get detailOpen => false;
  void onPartChanged() {}

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialPart != oldWidget.initialPart) {
      selectedPart = (_linked ?? _parts.first).id;
      onPartChanged();
    }
  }

  @override
  void dispose() {
    _drill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StudioSettingsPageShell(
    drillController: _drill,
    bodyOwnsScroll: true,
    hideDesktopSidebar: detailOpen,
    detailOpen: detailOpen,
    startInMobileDetail: _linked != null,
    pageTitle: context.tr(appDataGroup.children.firstWhere((e) => e.path == widget.route).labelKey),
    categories: [
      for (final part in _parts)
        StudioSettingsCategory(
          id: part.id,
          icon: part.icon,
          title: context.tr(part.labelKey),
          value: countFor(part.id),
          actions: actionsFor(part.id),
        ),
    ],
    activeCategoryId: selectedPart,
    onSelectCategory: (id) {
      if (id == selectedPart) return;
      setState(() {
        selectedPart = id;
        onPartChanged();
      });
    },
    sectionBuilder: (context, _) => buildSection(context),
  );

  Widget buildSection(BuildContext context);
}
