import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/adapter_sub_page.dart';
import '../../widgets/v2_ui.dart';
import 'groups_players_pages.dart';

enum StudioAccountKind { user, group }

/// One user or group the core already knows about.
class StudioAccountChoice {
  const StudioAccountChoice({
    required this.platform,
    required this.id,
    required this.name,
  });

  final String platform;
  final String id;
  final String name;

  bool matches(String q) =>
      q.isEmpty ||
      id.toLowerCase().contains(q) ||
      name.toLowerCase().contains(q);
}

/// Users (players plus friends) or groups known to the core.
Future<List<StudioAccountChoice>> loadStudioAccounts(
  BuildContext context,
  StudioAccountKind kind,
) async {
  final api = context.read<AppState>().api;
  if (kind == StudioAccountKind.group) {
    final raw = await api.getJson('/api/groups').catchError((_) => const []);
    return [
      for (final g in extractDataMaps(raw, ['groups']))
        if ('${g['groupId'] ?? g['id'] ?? ''}'.isNotEmpty)
          StudioAccountChoice(
            platform: '${g['platform'] ?? ''}',
            id: '${g['groupId'] ?? g['id']}',
            name: '${g['groupName'] ?? g['name'] ?? ''}',
          ),
    ];
  }
  final res = await Future.wait<dynamic>([
    api.getJson('/api/players').catchError((_) => const []),
    api.getJson('/api/friends').catchError((_) => const {}),
  ]);
  final out = <String, StudioAccountChoice>{};
  for (final p in extractDataMaps(res[0], ['players'])) {
    final id = '${p['userId'] ?? p['id'] ?? ''}';
    if (id.isEmpty) continue;
    final plat = '${p['platform'] ?? ''}';
    out['$plat:$id'] = StudioAccountChoice(
      platform: plat,
      id: id,
      name: '${p['nickname'] ?? p['name'] ?? ''}',
    );
  }
  final friends = res[1];
  final lists = friends is Map ? friends['lists'] : null;
  if (lists is Map) {
    lists.forEach((plat, uids) {
      if (uids is! List) return;
      for (final uid in uids) {
        out.putIfAbsent(
          '$plat:$uid',
          () => StudioAccountChoice(platform: '$plat', id: '$uid', name: ''),
        );
      }
    });
  }
  return out.values.toList();
}

/// Opens the search page and resolves to the tapped entry.
Future<StudioAccountChoice?> pickStudioAccount(
  BuildContext context, {
  required StudioAccountKind kind,
  String? platform,
}) {
  final title = context.tr(kind == StudioAccountKind.group
      ? 'app_native.account_picker.pick_group'
      : 'app_native.account_picker.pick_user');
  // Inside settings the picker is one more settings sub-page; a full-window
  // route there would cover the window caption bar.
  final settings =
      context.getInheritedWidgetOfExactType<StudioSettingsNavScope>();
  if (settings != null) {
    final picked = Completer<StudioAccountChoice?>();
    settings.pushPage(
      title: title,
      builder: (_) => _AccountPickerBody(
        kind: kind,
        platform: platform,
        onPicked: (a) {
          if (!picked.isCompleted) picked.complete(a);
          settings.popPage();
        },
        onClosed: () {
          if (!picked.isCompleted) picked.complete(null);
        },
      ),
    );
    return picked.future;
  }
  return pushAdapterPage<StudioAccountChoice>(
    context,
    builder: (_) => AdapterSubPage(
      title: title,
      content: _AccountPickerBody(kind: kind, platform: platform),
    ),
  );
}

/// An ID input with a `>` at its right edge that opens [pickStudioAccount]
/// and fills the field with the chosen ID.
class StudioAccountField extends StatelessWidget {
  const StudioAccountField({
    super.key,
    required this.controller,
    required this.kind,
    this.platform,
    this.hintText,
    this.autofocus = false,
    this.compactStyle = true,
    this.onPicked,
  });

  final TextEditingController controller;
  final StudioAccountKind kind;

  /// Limits the list to one platform when the form already fixed it.
  final String? platform;
  final String? hintText;
  final bool autofocus;

  /// Form fields use the compact input text; false keeps the theme's.
  final bool compactStyle;
  final ValueChanged<StudioAccountChoice>? onPicked;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return TextField(
      controller: controller,
      autofocus: autofocus,
      style: compactStyle ? studioCompactInputStyle() : null,
      decoration: InputDecoration(
        hintText: hintText,
        suffixIcon: IconButton(
          tooltip: context.tr('app_native.account_picker.pick_from_list'),
          icon: Icon(
            LucideIcons.chevronRight,
            size: 18,
            color: tokens.mutedForeground,
          ),
          onPressed: () async {
            final picked = await pickStudioAccount(
              context,
              kind: kind,
              platform: platform,
            );
            if (picked == null) return;
            controller.text = picked.id;
            onPicked?.call(picked);
          },
        ),
      ),
    );
  }
}

class _AccountPickerBody extends StatefulWidget {
  const _AccountPickerBody({
    required this.kind,
    this.platform,
    this.onPicked,
    this.onClosed,
  });

  final StudioAccountKind kind;
  final String? platform;

  /// Defaults to popping the route with the choice.
  final ValueChanged<StudioAccountChoice>? onPicked;
  final VoidCallback? onClosed;

  @override
  State<_AccountPickerBody> createState() => _AccountPickerBodyState();
}

class _AccountPickerBodyState extends State<_AccountPickerBody> {
  final TextEditingController _search = TextEditingController();
  List<StudioAccountChoice>? _all;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final all = await loadStudioAccounts(context, widget.kind);
      if (mounted) setState(() => _all = all);
    });
  }

  @override
  void dispose() {
    widget.onClosed?.call();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final q = _search.text.trim().toLowerCase();
    final plat = widget.platform ?? '';
    final all = _all;
    final matched = all == null
        ? const <StudioAccountChoice>[]
        : [
            for (final a in all)
              if ((plat.isEmpty || a.platform == plat) && a.matches(q)) a,
          ];
    Widget note(String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioSearchField(
          controller: _search,
          autofocus: true,
          hintText: context.tr('app_native.account_picker.search_ph'),
          onChanged: (_) => setState(() {}),
          onClear: () => setState(() {}),
        ),
        const SizedBox(height: 12),
        if (all == null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: tokens.primary,
              ),
            ),
          )
        else if (matched.isEmpty)
          note(context.tr(all.isEmpty
              ? 'app_native.account_picker.empty'
              : 'app_native.account_picker.none'))
        else
          StudioGroupedSection(
            children: [
              for (final a in matched.take(200))
                StudioGroupedRow(
                  title: a.name.isEmpty ? a.id : a.name,
                  subtitle: a.name.isEmpty
                      ? a.platform
                      : '${a.id} · ${a.platform}',
                  onTap: () => widget.onPicked != null
                      ? widget.onPicked!(a)
                      : Navigator.of(context).pop(a),
                ),
            ],
          ),
      ],
    );
  }
}
