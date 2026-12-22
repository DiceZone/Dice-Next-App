import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../widgets/v2_ui.dart';

/// Persona names a group menu needs, resolved the way the core does: the
/// group's own choice, then its account's default, then the weighted pool,
/// then the global persona.
class GroupPersonaState {
  GroupPersonaState(this.personas, Map<dynamic, dynamic> info)
      : overridden = info['hasGroupOverride'] == true,
        activeId = (info['activeId'] as num?)?.toInt() ?? 0,
        _inheritedId = ((info['adapterDefaultId'] ?? info['globalId']) as num?)
                ?.toInt() ??
            0,
        _pooled = info['adapterDefaultId'] == null &&
            info['pool'] is List &&
            (info['pool'] as List)
                .any((p) => p is Map && ((p['weight'] as num?) ?? 0) > 0);

  final List<Map<String, dynamic>> personas;
  final bool overridden;
  final int activeId;
  final int _inheritedId;
  final bool _pooled;

  /// What the group uses while it has no choice of its own.
  String inheritedName(BuildContext context) => _pooled
      ? context.tr('weighted.pool_name')
      : _inheritedId <= 0
          ? context.tr('persona.global_base_name')
          : personas
                  .where((p) => (p['id'] as num?)?.toInt() == _inheritedId)
                  .map((p) => '${p['name'] ?? '#$_inheritedId'}')
                  .firstOrNull ??
              context.tr('persona.global_unknown_name');
}

/// Lets a group inherit, turn off, or override its persona.
Future<void> pickGroupPersona(
  BuildContext context, {
  required String platform,
  required String groupId,
  required String adapterId,
}) async {
  final api = context.read<AppState>().api;
  void toast(String text) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  final query = 'groupId=${Uri.encodeQueryComponent(groupId)}'
      '&platform=${Uri.encodeQueryComponent(platform)}'
      '${adapterId.isEmpty ? '' : '&adapterId=${Uri.encodeQueryComponent(adapterId)}'}';
  final GroupPersonaState state;
  try {
    final res = await Future.wait<dynamic>([
      api.getJson('/api/personas'),
      api.getJson('/api/personas/active?$query'),
    ]);
    final raw = res[0] is Map ? (res[0] as Map)['items'] : res[0];
    state = GroupPersonaState(
      [
        if (raw is List)
          for (final p in raw)
            if (p is Map && p['id'] is num) Map<String, dynamic>.from(p),
      ],
      res[1] is Map ? res[1] as Map : const {},
    );
  } catch (e) {
    if (context.mounted) {
      toast('${context.tr('groups.persona_load_fail')} · $e');
    }
    return;
  }
  if (!context.mounted) return;
  final chosen = await showStudioPopoverMenu<int>(
    context: context,
    minWidth: 220,
    entries: [
      StudioPopoverItem<int>(
        value: -1,
        label: context.tr(
          'groups.persona_inherit',
          {'name': state.inheritedName(context)},
        ),
        selected: !state.overridden,
      ),
      const StudioPopoverDivider<int>(),
      StudioPopoverItem<int>(
        value: 0,
        label: context.tr('groups.persona_off'),
        selected: state.overridden && state.activeId == 0,
      ),
      for (final p in state.personas)
        StudioPopoverItem<int>(
          value: (p['id'] as num).toInt(),
          label: '${p['name'] ?? '#${p['id']}'}',
          selected:
              state.overridden && state.activeId == (p['id'] as num).toInt(),
        ),
    ],
  );
  if (chosen == null || !context.mounted) return;
  try {
    if (chosen == -1) {
      await api.deleteJson('/api/personas/active?$query');
    } else {
      await api.postJson(
        '/api/personas/$chosen/activate',
        body: {'groupId': groupId, 'platform': platform},
      );
    }
    if (context.mounted) toast(context.tr('groups.persona_saved'));
  } catch (e) {
    if (context.mounted) toast('${context.tr('common.save_fail')} · $e');
  }
}
