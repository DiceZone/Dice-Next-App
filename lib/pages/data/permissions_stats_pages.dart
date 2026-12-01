import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/brand_icons.dart';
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
        _trustedPlayers = players
            .where((p) => ((p['trust'] as num?)?.toInt() ?? 0) > 0)
            .toList();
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
      if (mounted) showDataToast(context, '切换失败：$e');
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
      if (mounted) showDataToast(context, '添加失败：$e');
    }
  }

  Future<void> _addTrustedUserDialog() async {
    final vals = await showStudioFormDialog(
      context,
      title: '添加信任用户',
      description: '可设置信任等级 1–4，或填 256 赋予骰主 (Master) 权限。',
      fields: const [
        StudioFormFieldSpec(
          key: 'platform',
          label: '平台标识 (onebot_v11 / qq_official / discord / kook)',
          initialValue: 'onebot_v11',
          monospace: true,
        ),
        StudioFormFieldSpec(
          key: 'userId',
          label: '用户 ID',
          hintText: '123456789',
          monospace: true,
          autofocus: true,
        ),
        StudioFormFieldSpec(
          key: 'trust',
          label: '信任等级 (1–4 或 256)',
          initialValue: '1',
          keyboardType: TextInputType.number,
          monospace: true,
        ),
      ],
      cancelLabel: '取消',
      confirmLabel: '保存',
      validator: (v) =>
          (v['userId'] ?? '').trim().isEmpty ? '请输入用户 ID' : null,
    );
    if (vals == null || !mounted) return;
    final plat = (vals['platform'] ?? 'onebot_v11').trim();
    final uid = vals['userId']!.trim();
    final trust = int.tryParse((vals['trust'] ?? '1').trim()) ?? 1;
    try {
      if (trust >= 256) {
        await context.read<AppState>().api.postJson(
          '/api/masters',
          body: {'platform': plat, 'adapter_id': '', 'id': uid},
        );
      } else {
        await context.read<AppState>().api.putJson(
          '/api/players/${Uri.encodeComponent(plat)}/${Uri.encodeComponent(uid)}',
          body: {'trustLevel': trust, 'trust': trust},
        );
      }
      await _load();
    } catch (e) {
      if (mounted) showDataToast(context, '保存失败：$e');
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
                              label: '添加信任/骰主',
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
                          title: '仅白名单模式',
                          subtitle: '开启后仅响应显式加入白名单的群聊与用户',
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
                            label: '全部 (${_entries.length})',
                          ),
                          const V2SelectOption(value: 0, label: '黑名单'),
                          const V2SelectOption(value: 1, label: '白名单'),
                          const V2SelectOption(value: 2, label: '骰娘名单'),
                          V2SelectOption(
                            value: 3,
                            label:
                                '信任与骰主 (${_masters.length + _trustedPlayers.length})',
                          ),
                        ],
                        onChanged: (v) => setState(() => _listFilter = v),
                      ),
                      search: StudioSearchField(
                        controller: _searchCtrl,
                        hintText: '搜索 ID、名称或原因',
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
                    title: '骰主 Master (${_masters.length})',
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
                                final plat = Uri.encodeComponent(
                                  '${m['platform'] ?? '_'}'.isEmpty
                                      ? '_'
                                      : '${m['platform']}',
                                );
                                final aid = Uri.encodeComponent(
                                  '${m['adapter_id'] ?? '_'}'.isEmpty
                                      ? '_'
                                      : '${m['adapter_id']}',
                                );
                                final id = Uri.encodeComponent('${m['id'] ?? ''}');
                                await context
                                    .read<AppState>()
                                    .api
                                    .deleteJson('/api/masters/$plat/$aid/$id');
                                await _load();
                              },
                            ),
                          ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  StudioGroupedSection(
                    title: '信任玩家 (${_trustedPlayers.length})',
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
                              label: '信任 T${p['trust']}',
                              variant: V2BadgeVariant.success,
                            ),
                            trailing: V2Button(
                              variant: V2ButtonVariant.ghost,
                              size: V2ButtonSize.icon,
                              destructiveText: true,
                              icon: LucideIcons.trash2,
                              tooltip: '降为普通用户',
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
                            e['targetType'] == 1 ? '群聊' : '用户',
                            if ('${e['reason'] ?? ''}'.isNotEmpty)
                              '${e['reason']}',
                            if ('${e['createdAt'] ?? ''}'.isNotEmpty)
                              '${e['createdAt']}',
                          ].join(' · '),
                          badge: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if ('${e['reason'] ?? ''}'.contains('[云黑#')) ...[
                                const V2Badge(
                                  label: '云黑',
                                  variant: V2BadgeVariant.warning,
                                ),
                                const SizedBox(width: 4),
                              ],
                              switch (e['listType']) {
                                1 => const V2Badge(
                                    label: '白名单',
                                    variant: V2BadgeVariant.success,
                                  ),
                                2 => const V2Badge(
                                    label: '骰娘',
                                    variant: V2BadgeVariant.info,
                                  ),
                                _ => const V2Badge(
                                    label: '黑名单',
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
              options: const [
                V2SelectOption(value: 0, label: '用户'),
                V2SelectOption(value: 1, label: '群聊'),
              ],
              onChanged: (v) => setState(() => _targetType = v),
            ),
            const SizedBox(height: 10),
            StudioSegmentedControl<int>(
              value: _listType,
              options: const [
                V2SelectOption(value: 0, label: '黑名单'),
                V2SelectOption(value: 1, label: '白名单'),
                V2SelectOption(value: 2, label: '骰娘'),
              ],
              onChanged: (v) => setState(() => _listType = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _idCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: '目标 ID'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _reasonCtrl,
              decoration: const InputDecoration(labelText: '备注 / 原因'),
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
