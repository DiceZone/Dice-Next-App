import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/brand_icons.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/v2_ui.dart';
import 'groups_players_pages.dart';

export 'statistics_page.dart';

// ============================================================================
// 5. Permissions / Banlist & Trusted Users (/permissions) — Full V2 Parity
// ============================================================================

class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key});

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _entries = const [];
  List<Map<String, dynamic>> _trustedPlayers = const [];
  List<Map<String, dynamic>> _masters = const [];
  bool _whitelistOnly = false;
  int _listFilter = -1; // -1 all, 0 blacklist, 1 whitelist, 2 bot, 3 trusted/masters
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
        _whitelistOnly = wl['enabled'] == true;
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
    try {
      await context
          .read<AppState>()
          .api
          .putJson('/api/banlist/whitelist-only', body: {'enabled': v});
      if (mounted) setState(() => _whitelistOnly = v);
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.permissions_stats.s001', {'p0': '$e'}));
    }
  }

  Future<void> _addEntryDialog() async {
    final l10n = AppLocalizations.of(context);
    final res = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _AddBanlistEntryDialog(l10n: l10n),
    );
    if (res == null || !mounted) return;
    try {
      await context.read<AppState>().api.postJson('/api/banlist', body: res);
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.permissions_stats.s002', {'p0': '$e'}));
    }
  }

  Future<void> _addTrustedUserDialog() async {
    final vals = await showStudioFormDialog(
      context,
      title: context.tr('app_native.ui.permissions_stats.s003'),
      description: context.tr('app_native.ui.permissions_stats.s004'),
      fields: [
        StudioFormFieldSpec(
          key: 'platform',
          label: context.tr('app_native.ui.permissions_stats.s005'),
          initialValue: 'onebot_v11',
          monospace: true,
        ),
        StudioFormFieldSpec(
          key: 'userId',
          label: context.tr('players.col_id'),
          hintText: '123456789',
          monospace: true,
          autofocus: true,
        ),
        StudioFormFieldSpec(
          key: 'adapter_id',
          label: context.tr('app_native.ui.permissions_stats.s005'),
          hintText: 'Adapter ID (QQ Official Master)',
          initialValue: '',
          monospace: true,
        ),
        StudioFormFieldSpec(
          key: 'trust',
          label: context.tr('app_native.ui.permissions_stats.s006'),
          initialValue: '1',
          keyboardType: TextInputType.number,
          monospace: true,
        ),
      ],
      cancelLabel: context.tr('app_native.ui.permissions_stats.s007'),
      confirmLabel: context.tr('common.save'),
      validator: (v) =>
          (v['userId'] ?? '').trim().isEmpty ? context.tr('app_native.ui.permissions_stats.s008') : null,
    );
    if (vals == null || !mounted) return;
    final plat = (vals['platform'] ?? 'onebot_v11').trim();
    final uid = vals['userId']!.trim();
    final adapterId = (vals['adapter_id'] ?? '').trim();
    final trust = int.tryParse((vals['trust'] ?? '1').trim()) ?? 1;
    try {
      if (trust >= 256) {
        await context.read<AppState>().api.postJson(
          '/api/masters',
          body: {'platform': plat, 'adapter_id': adapterId, 'id': uid},
        );
      } else {
        await context.read<AppState>().api.putJson(
          '/api/players/${Uri.encodeComponent(plat)}/${Uri.encodeComponent(uid)}',
          body: {'trustLevel': trust, 'trust': trust},
        );
      }
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.permissions_stats.s009', {'p0': '$e'}));
    }
  }

  @override
  Widget build(BuildContext context) {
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
                constraints: const BoxConstraints(maxWidth: 1040),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    V2PageHeader(
                      title: l10n.t('nav.banlist'),
                      actions: Wrap(
                        spacing: 8,
                        children: [
                          if (_listFilter == 3)
                            V2Button(
                              size: V2ButtonSize.md,
                              icon: LucideIcons.userPlus,
                              label: context.tr('app_native.ui.permissions_stats.s010'),
                              onPressed: _addTrustedUserDialog,
                            )
                          else
                            V2Button(
                              size: V2ButtonSize.md,
                              icon: LucideIcons.plus,
                              label: l10n.t('common.add'),
                              onPressed: _addEntryDialog,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    StudioGroupedSection(
                      children: [
                        StudioGroupedRow(
                          title: context.tr('banlist.whitelist_only'),
                          subtitle: context.tr('app_native.ui.permissions_stats.s011'),
                          trailing: V2Switch(
                            value: _whitelistOnly,
                            onChanged: _setWhitelistOnly,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    StudioFilterToolbar(
                      tabs: StudioSegmentedControl<int>(
                        value: _listFilter,
                        options: [
                          V2SelectOption(
                            value: -1,
                            label: context.tr('app_native.ui.permissions_stats.s012', {'p0': '${_entries.length}'}),
                          ),
                          V2SelectOption(value: 0, label: context.tr('banlist.black')),
                          V2SelectOption(value: 1, label: context.tr('banlist.white')),
                          V2SelectOption(value: 2, label: context.tr('banlist.tab_dicebots')),
                          V2SelectOption(
                            value: 3,
                            label:
                                context.tr('app_native.ui.permissions_stats.s013', {'p0': '${_masters.length + _trustedPlayers.length}'}),
                          ),
                        ],
                        onChanged: (v) => setState(() => _listFilter = v),
                      ),
                      search: StudioSearchField(
                        controller: _searchCtrl,
                        hintText: context.tr('app_native.ui.permissions_stats.s014'),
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
                    title: context.tr('app_native.ui.permissions_stats.s015', {'p0': '${_masters.length}'}),
                    children: [
                      if (_masters.isEmpty)
                        StudioGroupedRow(title: l10n.t('common.none'))
                      else
                        for (final m in _masters)
                          StudioGroupedRow(
                            leading: PlatformSvgIcon(
                              platform: m['platform']?.toString(),
                              size: 17,
                            ),
                            title: '${m['nickname'] ?? ''}'.isNotEmpty
                                ? '${m['nickname']} (${m['id']})'
                                : '${m['id'] ?? ''}',
                            badge: const V2Badge(
                              label: 'Master',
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
                                  confirmLabel: l10n.t('app_native.master.remove'),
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
                    title: context.tr('app_native.ui.permissions_stats.s016', {'p0': '${_trustedPlayers.length}'}),
                    children: [
                      if (_trustedPlayers.isEmpty)
                        StudioGroupedRow(title: l10n.t('common.none'))
                      else
                        for (final p in _trustedPlayers)
                          StudioGroupedRow(
                            leading: PlatformSvgIcon(
                              platform: p['platform']?.toString(),
                              size: 17,
                            ),
                            title: '${p['nickname'] ?? p['userId'] ?? ''}',
                            subtitle: '${p['userId'] ?? ''}',
                            badge: V2Badge(
                              label: context.tr('app_native.ui.permissions_stats.s017', {'p0': '${p['trustLevel'] ?? p['trust'] ?? 0}'}),
                              variant: V2BadgeVariant.success,
                            ),
                            trailing: V2Button(
                              variant: V2ButtonVariant.ghost,
                              size: V2ButtonSize.icon,
                              destructiveText: true,
                              icon: LucideIcons.trash2,
                              tooltip: context.tr('app_native.ui.permissions_stats.s018'),
                              onPressed: () async {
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
                    title: l10n.t('common.none'),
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
                            e['targetType'] == 1 ? context.tr('playground.group') : context.tr('decks.user'),
                            if ('${e['reason'] ?? ''}'.isNotEmpty)
                              '${e['reason']}',
                            if ('${e['createdAt'] ?? ''}'.isNotEmpty)
                              '${e['createdAt']}',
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
                              await context
                                  .read<AppState>()
                                  .api
                                  .deleteJson('/api/banlist/${e['id']}');
                              await _load();
                            },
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
    );
  }
}

class _AddBanlistEntryDialog extends StatefulWidget {
  const _AddBanlistEntryDialog({required this.l10n});

  final AppLocalizations l10n;

  @override
  State<_AddBanlistEntryDialog> createState() => _AddBanlistEntryDialogState();
}

class _AddBanlistEntryDialogState extends State<_AddBanlistEntryDialog> {
  final _idCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  int _targetType = 0;
  int _listType = 0;

  @override
  void dispose() {
    _idCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return AlertDialog(
      title: Text(l10n.t('common.add')),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioSegmentedControl<int>(
              value: _targetType,
              options: [
                V2SelectOption(value: 0, label: context.tr('decks.user')),
                V2SelectOption(value: 1, label: context.tr('playground.group')),
              ],
              onChanged: (v) => setState(() => _targetType = v),
            ),
            const SizedBox(height: 10),
            StudioSegmentedControl<int>(
              value: _listType,
              options: [
                V2SelectOption(value: 0, label: context.tr('banlist.black')),
                V2SelectOption(value: 1, label: context.tr('banlist.white')),
                V2SelectOption(value: 2, label: context.tr('app_native.ui.permissions_stats.s019')),
              ],
              onChanged: (v) => setState(() => _listType = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _idCtrl,
              autofocus: true,
              decoration: InputDecoration(labelText: context.tr('app_native.ui.permissions_stats.s020')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _reasonCtrl,
              decoration: InputDecoration(labelText: context.tr('app_native.ui.permissions_stats.s021')),
            ),
          ],
        ),
      ),
      actions: [
        V2Button(
          variant: V2ButtonVariant.outline,
          size: V2ButtonSize.sm,
          label: l10n.t('common.cancel'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        V2Button(
          size: V2ButtonSize.sm,
          label: l10n.t('common.save'),
          onPressed: () {
            final tid = _idCtrl.text.trim();
            if (tid.isEmpty) return;
            Navigator.of(context).pop(<String, dynamic>{
              'targetType': _targetType,
              'listType': _listType,
              'targetId': tid,
              'reason': _reasonCtrl.text.trim(),
            });
          },
        ),
      ],
    );
  }
}
