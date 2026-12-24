import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/core_time.dart';
import '../../widgets/adapter_sub_page.dart';
import '../../widgets/brand_icons.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/studio_drilldown.dart';
import '../../widgets/studio_form_sheet.dart';
import '../../widgets/v2_ui.dart';
import 'account_picker.dart';
import 'data_section_page.dart';
import 'groups_players_pages.dart';

export 'statistics_page.dart';

// ============================================================================
// 5. Permissions / Banlist & Trusted Users (/permissions) — Full V2 Parity
// ============================================================================

class PermissionsPage extends DataSectionPage {
  const PermissionsPage({super.key, super.initialPart}) : super('/permissions');

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends DataSectionState<PermissionsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _entries = const [];
  List<Map<String, dynamic>> _trustedPlayers = const [];
  List<Map<String, dynamic>> _masters = const [];
  bool _whitelistOnly = false;
  int get _listFilter => switch (selectedPart) {
    'black' => 0,
    'white' => 1,
    'bots' => 2,
    'trusted' => 3,
    _ => -1,
  };

  @override
  String? countFor(String part) => switch (part) {
    'all' => '${_entries.length}',
    'black' => '${_entries.where((e) => e['listType'] == 0).length}',
    'white' => '${_entries.where((e) => e['listType'] == 1).length}',
    'bots' => '${_entries.where((e) => e['listType'] == 2).length}',
    'trusted' => '${_masters.length + _trustedPlayers.length}',
    _ => null,
  };

  @override
  List<StudioSettingsAction> actionsFor(String part) => switch (part) {
    'base' => const [],
    'trusted' => [
      StudioSettingsAction(
        icon: LucideIcons.userPlus,
        label: context.tr('banlist.perm_add'),
        onPressed: _addTrustedUserDialog,
      ),
    ],
    _ => [
      StudioSettingsAction(
        icon: LucideIcons.plus,
        label: context.tr('common.add'),
        onPressed: _addEntryDialog,
      ),
    ],
  };

  bool _whitelistReady = false;
  bool _updatingWhitelist = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    setState(() => _loading = true);
    try {
      final res = await Future.wait<dynamic>([
        api.getJson('/api/banlist').catchError((_) => const {}),
        api.getJson('/api/banlist/whitelist-only').catchError((_) => const {}),
        api.getJson('/api/players').catchError((_) => const []),
        api.getJson('/api/masters').catchError((_) => const {}),
      ]);
      if (!mounted) return;
      final wl = res[1] is Map<String, dynamic>
          ? res[1] as Map<String, dynamic>
          : const {};
      final players = extractDataMaps(res[2], ['players']);
      final mastersData = res[3] is Map ? res[3] as Map : const {};
      final mastersList = mastersData['items'] is List
          ? (mastersData['items'] as List)
              .whereType<Map<String, dynamic>>()
              .toList()
          : const <Map<String, dynamic>>[];

      setState(() {
        _entries = extractDataMaps(res[0], ['entries']);
        _whitelistReady = wl['enabled'] is bool;
        if (_whitelistReady) _whitelistOnly = wl['enabled'] == true;
        _trustedPlayers = players.where((p) {
          final lv = ((p['trustLevel'] ?? p['trust']) as num?)?.toInt() ?? 0;
          return lv > 0;
        }).toList();
        _masters = mastersList;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setWhitelistOnly(bool v) async {
    if (_updatingWhitelist || !_whitelistReady) return;
    setState(() => _updatingWhitelist = true);
    try {
      await context
          .read<AppState>()
          .api
          .putJson('/api/banlist/whitelist-only', body: {'enabled': v});
      if (mounted) setState(() => _whitelistOnly = v);
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.permissions_stats.s001', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _updatingWhitelist = false);
    }
  }

  Future<void> _addEntryDialog() async {
    final saved = await showStudioFormSheet(
      context,
      title: context.tr('banlist.add'),
      icon: LucideIcons.shieldPlus,
      body: (key) => _AddBanlistEntryForm(
        key: key,
        initialType: _listFilter < 0 || _listFilter > 2 ? 0 : _listFilter,
      ),
    );
    if (saved && mounted) await _load();
  }

  Future<void> _addTrustedUserDialog() async {
    final saved = await showStudioFormSheet(
      context,
      title: context.tr('banlist.perm_add'),
      icon: LucideIcons.userPlus,
      body: (key) => _AddTrustedUserForm(key: key),
    );
    if (saved && mounted) await _load();
  }

  @override
  Widget buildSection(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final q = _searchCtrl.text.trim().toLowerCase();

    final filtered = _entries.where((e) {
      if (_listFilter >= 0 && _listFilter <= 2 && e['listType'] != _listFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return '${e['targetId'] ?? ''} ${e['targetName'] ?? ''} ${e['reason'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    final filteredMasters = q.isEmpty
        ? _masters
        : _masters.where((m) {
            return '${m['nickname'] ?? ''} ${m['id'] ?? ''} ${m['platform'] ?? ''}'
                .toLowerCase()
                .contains(q);
          }).toList();
    final filteredTrusted = q.isEmpty
        ? _trustedPlayers
        : _trustedPlayers.where((p) {
            return '${p['nickname'] ?? ''} ${p['userId'] ?? ''} ${p['platform'] ?? ''}'
                .toLowerCase()
                .contains(q);
          }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = constraints.maxWidth >= 640 ? 28.0 : 16.0;
        return RefreshIndicator(
          color: tokens.primary,
          onRefresh: _load,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 32),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: selectedPart == 'base' ? 660 : 1040),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (MediaQuery.sizeOf(context).width >= 860) ...[
                      V2PageHeader(title: sectionTitle, pageName: 'PERMISSIONS'),
                      const SizedBox(height: 16),
                    ],
                    if (selectedPart == 'base')
                      StudioGroupedSection(children: [
                        if (_loading)
                          const Padding(
                            padding: EdgeInsets.all(20),
                            child: Center(
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        else if (!_whitelistReady)
                          StudioGroupedRow(
                            key: const ValueKey('whitelist-only-retry'),
                            leading: Icon(
                              LucideIcons.circleAlert,
                              size: 19,
                              color: tokens.warning,
                            ),
                            title: context.tr('banlist.whitelist_only'),
                            subtitle: context.tr('common.load_fail'),
                            trailing: V2Button(
                              variant: V2ButtonVariant.outline,
                              size: V2ButtonSize.sm,
                              icon: LucideIcons.refreshCw,
                              label: context.tr('common.retry'),
                              onPressed: _load,
                            ),
                            onTap: _load,
                          )
                        else
                          StudioGroupedRow(
                            title: context.tr('banlist.whitelist_only'),
                            subtitle: context.tr('banlist.whitelist_only_desc'),
                            trailing: V2Switch(
                              value: _whitelistOnly,
                              onChanged: _updatingWhitelist ? null : _setWhitelistOnly,
                            ),
                          ),
                      ])
                    else ...[
                    StudioFilterToolbar(
                      search: StudioSearchField(
                        controller: _searchCtrl,
                        hintText: context.tr('banlist.black_search_ph'),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(height: 16),
                if (_loading)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.primary,
                      ),
                    ),
                  )
                else if (_listFilter == 3) ...[
                  StudioGroupedSection(
                    title: context.tr('app_native.ui.permissions_stats.s015', {'p0': '${filteredMasters.length}'}),
                    children: [
                      if (filteredMasters.isEmpty)
                        StudioGroupedRow(title: l10n.t('common.empty'))
                      else
                        for (final m in filteredMasters)
                          StudioGroupedRow(
                            leading: PlatformSvgIcon(
                              platform: m['platform']?.toString(),
                              size: 17,
                            ),
                            title: '${m['nickname'] ?? ''}'.isNotEmpty
                                ? '${m['nickname']} (${m['id']})'
                                : '${m['id'] ?? ''}',
                            badge: V2Badge(
                              label: context.tr('banlist.perm_master'),
                              variant: V2BadgeVariant.info,
                            ),
                            trailing: V2Button(
                              variant: V2ButtonVariant.ghost,
                              size: V2ButtonSize.icon,
                              destructiveText: true,
                              icon: LucideIcons.trash2,
                              onPressed: () async {
                                final nick = '${m['nickname'] ?? ''}';
                                final ok = await showDestructiveConfirm(
                                  context,
                                  title: l10n.t('app_native.master.remove_title'),
                                  message: l10n.t(
                                    'app_native.master.remove_confirm',
                                    {
                                      'name': nick.isNotEmpty
                                          ? '$nick (${m['id']})'
                                          : '${m['id'] ?? ''}',
                                    },
                                  ),
                                  confirmLabel: l10n.t('common.remove'),
                                );
                                if (!ok || !context.mounted) return;
                                final rawPlat =
                                    (m['platform']?.toString() ?? '').trim();
                                final plat = Uri.encodeComponent(
                                  rawPlat.isEmpty ? '_' : rawPlat,
                                );
                                final rawAid =
                                    (m['adapter_id']?.toString() ?? '').trim();
                                final aid = Uri.encodeComponent(
                                  rawAid.isEmpty ? '_' : rawAid,
                                );
                                final id = Uri.encodeComponent('${m['id'] ?? ''}');
                                try {
                                  await context
                                      .read<AppState>()
                                      .api
                                      .deleteJson('/api/masters/$plat/$aid/$id');
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                            '${l10n.t('common.operation_fail')}: $e'),
                                      ),
                                    );
                                  }
                                }
                                await _load();
                              },
                            ),
                          ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  StudioGroupedSection(
                    title: context.tr('app_native.ui.permissions_stats.s016', {'p0': '${filteredTrusted.length}'}),
                    children: [
                      if (filteredTrusted.isEmpty)
                        StudioGroupedRow(title: l10n.t('common.empty'))
                      else
                        for (final p in filteredTrusted)
                          StudioGroupedRow(
                            leading: PlatformSvgIcon(
                              platform: p['platform']?.toString(),
                              size: 17,
                            ),
                            title: '${p['nickname'] ?? p['userId'] ?? ''}',
                            subtitle: '${p['userId'] ?? ''}',
                            badge: V2Badge(
                              label: context.tr('banlist.perm_trust_n', {'n': '${p['trustLevel'] ?? p['trust'] ?? 0}'}),
                              variant: V2BadgeVariant.success,
                            ),
                            trailing: V2Button(
                              variant: V2ButtonVariant.ghost,
                              size: V2ButtonSize.icon,
                              destructiveText: true,
                              icon: LucideIcons.trash2,
                              tooltip: context.tr('app_native.ui.permissions_stats.s018'),
                              onPressed: () async {
                                final ok = await showDestructiveConfirm(
                                  context,
                                  title: context.tr('app_native.ui.permissions_stats.s018'),
                                  message: '${p['nickname'] ?? p['userId'] ?? ''}',
                                  confirmLabel: l10n.t('common.delete'),
                                );
                                if (!ok || !context.mounted) return;
                                final plat = Uri.encodeComponent(
                                  '${p['platform'] ?? 'onebot_v11'}',
                                );
                                final uid = Uri.encodeComponent(
                                  '${p['userId'] ?? p['id'] ?? ''}',
                                );
                                await context.read<AppState>().api.putJson(
                                  '/api/players/$plat/$uid',
                                  body: {'trustLevel': 0, 'trust': 0},
                                );
                                await _load();
                              },
                            ),
                          ),
                    ],
                  ),
                ] else if (filtered.isEmpty)
                  V2EmptyState(
                    icon: LucideIcons.shieldBan,
                    title: l10n.t('common.empty'),
                  )
                else
                  StudioGroupedSection(
                    children: [
                      for (final e in filtered)
                        StudioGroupedRow(
                          title: '${e['targetName'] ?? ''}'.isNotEmpty
                              ? '${e['targetName']} (${e['targetId']})'
                              : '${e['targetId'] ?? '—'}',
                          subtitle: [
                            e['targetType'] == 1 ? context.tr('common.group_chat') : context.tr('common.custom'),
                            if ('${e['reason'] ?? ''}'.isNotEmpty)
                              '${e['reason']}',
                            if ('${e['createdAt'] ?? ''}'.isNotEmpty)
                              CoreTime.format(e['createdAt']),
                          ].join(' · '),
                          badge: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if ('${e['reason'] ?? ''}'.contains('[云黑#')) ...[
                                V2Badge(
                                  label: context.tr('banlist.cloudban_badge'),
                                  variant: V2BadgeVariant.warning,
                                ),
                                const SizedBox(width: 4),
                              ],
                              switch (e['listType']) {
                                1 => V2Badge(
                                    label: context.tr('banlist.white'),
                                    variant: V2BadgeVariant.success,
                                  ),
                                2 => V2Badge(
                                    label: context.tr('app_native.ui.permissions_stats.s019'),
                                    variant: V2BadgeVariant.info,
                                  ),
                                _ => V2Badge(
                                    label: context.tr('banlist.black'),
                                    variant: V2BadgeVariant.danger,
                                  ),
                              },
                            ],
                          ),
                          trailing: V2Button(
                            variant: V2ButtonVariant.ghost,
                            size: V2ButtonSize.icon,
                            destructiveText: true,
                            icon: LucideIcons.trash2,
                            onPressed: () async {
                              final ok = await showDestructiveConfirm(
                                context,
                                title: l10n.t('common.delete'),
                                message: '${e['targetName'] ?? ''}'.isNotEmpty
                                    ? '${e['targetName']} (${e['targetId']})'
                                    : '${e['targetId'] ?? ''}',
                                confirmLabel: l10n.t('common.delete'),
                              );
                              if (!ok || !context.mounted) return;
                              try {
                                await context
                                    .read<AppState>()
                                    .api
                                    .deleteJson('/api/banlist/${e['id']}');
                              } catch (err) {
                                if (context.mounted) {
                                  showDataToast(context, '$err');
                                }
                              }
                              await _load();
                            },
                          ),
                        ),
                    ],
                  ),
                    ],
              ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

Widget _formLabel(BuildContext context, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: AppTokens.of(context).foreground,
        ),
      ),
    );

/// 新增名单: target kind and list are choice rows, then ID and reason.
class _AddBanlistEntryForm extends StatefulWidget {
  const _AddBanlistEntryForm({super.key, required this.initialType});

  final int initialType;

  @override
  State<_AddBanlistEntryForm> createState() => _AddBanlistEntryFormState();
}

class _AddBanlistEntryFormState extends State<_AddBanlistEntryForm>
    with StudioFormBodyState<_AddBanlistEntryForm> {
  final _idCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  int _targetType = 0;
  late int _listType = widget.initialType;

  @override
  void initState() {
    super.initState();
    _idCtrl.addListener(formChanged);
  }

  @override
  void dispose() {
    _idCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  bool get canSubmit => _idCtrl.text.trim().isNotEmpty;

  @override
  Future<bool> submit() async {
    try {
      await context.read<AppState>().api.postJson('/api/banlist', body: {
        'targetType': _targetType,
        'listType': _listType,
        'targetId': _idCtrl.text.trim(),
        'reason': _reasonCtrl.text.trim(),
      });
      return true;
    } catch (e) {
      if (mounted) {
        showDataToast(context, context.tr('app_native.ui.permissions_stats.s002', {'p0': '$e'}));
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StudioGroupedSection(
      children: [
        AdapterChoice<int>(
          title: context.tr('common.target'),
          value: _targetType,
          options: [
            V2SelectOption(value: 0, label: context.tr('common.user')),
            V2SelectOption(value: 1, label: context.tr('common.group')),
          ],
          onChanged: (v) => setState(() => _targetType = v),
        ),
        AdapterChoice<int>(
          title: context.tr('banlist.list'),
          value: _listType,
          options: [
            V2SelectOption(value: 0, label: context.tr('banlist.black')),
            V2SelectOption(value: 1, label: context.tr('banlist.white')),
            V2SelectOption(value: 2, label: context.tr('app_native.ui.permissions_stats.s019')),
          ],
          onChanged: (v) => setState(() => _listType = v),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _formLabel(context, context.tr('schedules.target_id')),
              StudioAccountField(
                controller: _idCtrl,
                kind: _targetType == 1
                    ? StudioAccountKind.group
                    : StudioAccountKind.user,
                autofocus: true,
                hintText: context.tr('banlist.id_ph'),
              ),
              const SizedBox(height: 16),
              _formLabel(context, context.tr('banlist.reason')),
              TextField(
                controller: _reasonCtrl,
                style: studioCompactInputStyle(),
                decoration: InputDecoration(hintText: context.tr('banlist.reason_ph')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 添加信任用户: level is a choice row; the adapter field only applies to
/// a master (256).
class _AddTrustedUserForm extends StatefulWidget {
  const _AddTrustedUserForm({super.key});

  @override
  State<_AddTrustedUserForm> createState() => _AddTrustedUserFormState();
}

class _AddTrustedUserFormState extends State<_AddTrustedUserForm>
    with StudioFormBodyState<_AddTrustedUserForm> {
  final _platformCtrl = TextEditingController(text: 'onebot_v11');
  final _userCtrl = TextEditingController();
  final _adapterCtrl = TextEditingController();
  int _trust = 1;

  @override
  void initState() {
    super.initState();
    _userCtrl.addListener(formChanged);
  }

  @override
  void dispose() {
    _platformCtrl.dispose();
    _userCtrl.dispose();
    _adapterCtrl.dispose();
    super.dispose();
  }

  @override
  bool get canSubmit => _userCtrl.text.trim().isNotEmpty;

  @override
  Future<bool> submit() async {
    final plat = _platformCtrl.text.trim().isEmpty
        ? 'onebot_v11'
        : _platformCtrl.text.trim();
    final uid = _userCtrl.text.trim();
    final api = context.read<AppState>().api;
    try {
      if (_trust >= 256) {
        await api.postJson(
          '/api/masters',
          body: {'platform': plat, 'adapter_id': _adapterCtrl.text.trim(), 'id': uid},
        );
      } else {
        await api.putJson(
          '/api/players/${Uri.encodeComponent(plat)}/${Uri.encodeComponent(uid)}',
          body: {'trustLevel': _trust, 'trust': _trust},
        );
      }
      return true;
    } catch (e) {
      if (mounted) {
        showDataToast(context, context.tr('app_native.ui.permissions_stats.s009', {'p0': '$e'}));
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return StudioGroupedSection(
      footer: context.tr('app_native.ui.permissions_stats.s004'),
      children: [
        AdapterChoice<int>(
          title: context.tr('banlist.perm_add_level'),
          value: _trust,
          options: [
            for (var lv = 1; lv <= 3; lv++)
              V2SelectOption(value: lv, label: context.tr('banlist.perm_lv$lv')),
            V2SelectOption(value: 4, label: context.tr('banlist.perm_lv4')),
            V2SelectOption(value: 256, label: context.tr('banlist.perm_master')),
          ],
          onChanged: (v) => setState(() => _trust = v),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _formLabel(context, context.tr('common.user_id')),
              StudioAccountField(
                controller: _userCtrl,
                kind: StudioAccountKind.user,
                autofocus: true,
                hintText: '123456789',
                onPicked: (a) {
                  if (a.platform.isNotEmpty) _platformCtrl.text = a.platform;
                },
              ),
              const SizedBox(height: 16),
              _formLabel(context, context.tr('common.platform')),
              TextField(
                controller: _platformCtrl,
                style: studioCompactInputStyle(),
              ),
              if (_trust >= 256) ...[
                const SizedBox(height: 16),
                _formLabel(context, context.tr('app_native.permissions.adapter_id')),
                TextField(
                  controller: _adapterCtrl,
                  style: studioCompactInputStyle(),
                  decoration: InputDecoration(
                    hintText:
                        context.tr('app_native.permissions.adapter_id_hint'),
                    hintStyle: TextStyle(color: tokens.mutedForeground),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
