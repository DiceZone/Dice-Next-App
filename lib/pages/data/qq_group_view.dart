import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/generated/core_wire.g.dart';
import '../../api/qq_group.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/v2_ui.dart';

class QQGroupView extends StatefulWidget {
  const QQGroupView({
    super.key,
    required this.group,
    required this.accounts,
    required this.padding,
    this.selectedId,
    this.onSelected,
  });
  final String group;
  final String? selectedId;
  final ValueChanged<String>? onSelected;
  final List<Map<String, dynamic>> accounts;
  final double padding;

  @override
  State<QQGroupView> createState() => _QQGroupViewState();
}

class _QQGroupViewState extends State<QQGroupView> {
  String section = 'status';

  String _sectionLabel(BuildContext context, String s) => switch (s) {
        'status' => context.tr('qq_group.status'),
        'announces' => context.tr('qq_group.announces'),
        'requests' => context.tr('app_native.platform_ext.qq_admin_requests'),
        'mute' => context.tr('app_native.platform_ext.qq_admin_mute'),
        'strategies' =>
          context.tr('app_native.platform_ext.qq_admin_strategies'),
        _ => s,
      };

  @override
  Widget build(BuildContext context) {
    final selected = widget.accounts.firstWhere(
      (a) => a['adapterId'] == widget.selectedId,
      orElse: () => widget.accounts.first,
    );
    final id = selected['adapterId'].toString();
    final endpoint = selected['endpointId']?.toString() ?? '';
    final client = context.select((AppState state) => state.api);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: widget.padding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          if (widget.accounts.length > 1) ...[
            V2Select<String>(
              value: id,
              options: [
                for (final a in widget.accounts)
                  V2SelectOption(
                    value: a['adapterId'].toString(),
                    label: [
                      a['loginName'],
                      a['adapterName'],
                      a['appId'] ?? a['adapterId'],
                    ]
                        .where((s) => s != null && s.toString().isNotEmpty)
                        .join(' · '),
                  ),
              ],
              onChanged: widget.onSelected,
            ),
            const SizedBox(height: 12),
          ],
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: StudioSegmentedControl<String>(
              value: section,
              options: [
                for (final s in const [
                  'status',
                  'announces',
                  'requests',
                  'mute',
                  'strategies',
                ])
                  V2SelectOption(value: s, label: _sectionLabel(context, s)),
              ],
              onChanged: (v) => setState(() => section = v),
            ),
          ),
          Expanded(
            child: QQGroupPanel(
              key: ValueKey((
                client,
                client.baseUrl,
                widget.group,
                id,
                endpoint,
                section,
              )),
              api: QQGroupApi(client, widget.group, id, endpoint),
              section: section,
            ),
          ),
        ],
      ),
    );
  }
}

class QQGroupPanel extends StatefulWidget {
  const QQGroupPanel({super.key, required this.api, required this.section});
  final QQGroupApi api;
  final String section;

  @override
  State<QQGroupPanel> createState() => _QQGroupPanelState();
}

class _QQGroupPanelState extends State<QQGroupPanel> {
  final data = <String, QQGroupAdminWire>{};
  final errors = <String, String>{};
  final busy = <String>{};
  final items = <QQAnnouncementWire>[];
  final cursors = <String>{};
  Timer? timer;
  String next = '';

  // Admin sections state (requests, mute, strategies)
  List<Map<String, dynamic>> _requests = const [];
  String _globalMuteMode = 'none';
  List<Map<String, dynamic>> _mutedMembers = const [];
  List<Map<String, dynamic>> _strategies = const [];
  String? _actionError;
  bool _acting = false;

  final TextEditingController _muteMemberCtrl = TextEditingController();
  final TextEditingController _muteMinCtrl = TextEditingController(text: '10');

  @override
  void initState() {
    super.initState();
    refresh();
    if (widget.section == 'status') {
      timer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted &&
            TickerMode.valuesOf(context).enabled &&
            !errors.containsKey('botState')) {
          load('botState', silent: true);
        }
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    _muteMemberCtrl.dispose();
    _muteMinCtrl.dispose();
    super.dispose();
  }

  void refresh() {
    if (widget.section == 'status') {
      load('botState');
      load('info');
    } else if (widget.section == 'announces') {
      load('announces');
    } else {
      _loadAdminSection(widget.section);
    }
  }

  Future<void> _loadAdminSection(String section) async {
    if (!busy.add(section)) return;
    setState(() {
      errors.remove(section);
      _actionError = null;
    });
    try {
      final raw = await widget.api.readRaw(
        section,
        limit: section == 'requests' ? 50 : 100,
      );
      if (!mounted) return;
      if (section == 'requests') {
        final rawList = raw['list'] is List ? raw['list'] as List : const [];
        _requests = rawList
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } else if (section == 'mute') {
        final gr = raw['global_rule'] is Map ? raw['global_rule'] as Map : const {};
        _globalMuteMode = '${gr['mode'] ?? 'none'}';
        final rawMembers =
            raw['members'] is List ? raw['members'] as List : const [];
        _mutedMembers = rawMembers
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } else if (section == 'strategies') {
        final rawStrategies =
            raw['strategies'] is List ? raw['strategies'] as List : const [];
        _strategies = rawStrategies
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      errors.remove(section);
    } catch (e) {
      if (mounted) errors[section] = qqGroupError(e);
    } finally {
      busy.remove(section);
      if (mounted) setState(() {});
    }
  }

  Future<bool> _runAdminAction(
    String action,
    Map<String, dynamic> params,
  ) async {
    if (_acting) return false;
    setState(() {
      _acting = true;
      _actionError = null;
    });
    try {
      await widget.api.act(action, params: params);
      if (!mounted) return false;
      setState(() => _acting = false);
      await _loadAdminSection(widget.section);
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _acting = false;
          _actionError = '$e';
        });
      }
      return false;
    }
  }

  Future<void> load(
    String section, {
    String cursor = '',
    bool silent = false,
  }) async {
    if (!busy.add(section)) return;
    if (!silent) {
      setState(() {
        errors.remove(section);
      });
    }
    try {
      final result = await widget.api.read(section, cursor: cursor);
      if (!mounted) return;
      if (section == 'announces') {
        if (result.announces == null) {
          throw const FormatException('Missing announcements');
        }
        if (cursor.isEmpty) {
          items.clear();
          cursors.clear();
        }
        cursors.add(cursor);
        items.addAll(
          result.announces!.where(
            (row) => cursor.isEmpty || row.type != 'instruction',
          ),
        );
        final candidate = result.nextCursor ?? '';
        next = cursors.contains(candidate) ? '' : candidate;
      }
      data[section] = result;
      errors.remove(section);
    } catch (e) {
      errors[section] = qqGroupError(e);
      if (section != 'announces') data.remove(section);
    } finally {
      busy.remove(section);
      if (mounted) setState(() {});
    }
  }

  String tr(String key) => context.tr('qq_group.$key');
  String flag(bool? value, {bool grant = false}) => tr(
        value == null
            ? 'unknown'
            : value
                ? (grant ? 'yes' : 'on')
                : (grant ? 'no' : 'off'),
      );

  Widget notice(String section) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(tr(errors[section]!), textAlign: TextAlign.center),
      );

  Widget status(QQGroupAdminWire state) {
    final role = state.memberRole;
    final scope = state.recvMsgSetting;
    final permissions = {
      for (final p in state.adminPermissions ?? <QQGroupPermissionWire>[])
        p.permission: p.groupAuthorized,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          footer: tr('tips'),
          children: [
            StudioGroupedRow(
              title: tr('role'),
              value: tr(
                ['admin', 'member', 'owner'].contains(role) ? role! : 'unknown',
              ),
            ),
            StudioGroupedRow(
              title: tr('proactive'),
              value: flag(state.allowProactiveMsg),
            ),
            StudioGroupedRow(
              title: tr('scope'),
              value: tr(
                ['all', 'only_mention', 'mention_and_context'].contains(scope)
                    ? scope!
                    : 'unknown',
              ),
            ),
          ],
        ),
        StudioGroupedSection(
          title: tr('grants'),
          children: [
            for (final key in [
              'remove_member',
              'recall_others_message',
              'at_all_members',
            ])
              StudioGroupedRow(
                title: tr(key),
                value: flag(permissions[key], grant: true),
              ),
          ],
        ),
      ],
    );
  }

  Widget announcement(QQAnnouncementWire item) {
    final instruction = item.type == 'instruction';
    final time = DateTime.tryParse(item.publishTime ?? '')?.toLocal();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: V2Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                if (instruction)
                  tr('instruction')
                else if (item.pinned == true)
                  tr('pinned'),
                if ((item.publisherName ?? '').isNotEmpty)
                  item.publisherName!
                else if (item.publisherOpenid != null)
                  item.publisherOpenid!,
                if (time != null) time.toString().substring(0, 16),
              ].join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if ((item.content ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: SelectableText(item.content!),
              ),
            for (final url in item.images ?? <String>[])
              if (Uri.tryParse(url)?.scheme == 'https')
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Image.network(
                    url,
                    fit: BoxFit.contain,
                    semanticLabel: tr('image'),
                    errorBuilder: (_, _, _) => Text(tr('failed')),
                  ),
                ),
            if (!instruction && item.readCount != null)
              Text(
                [tr('reads'), item.readCount].join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }

  Future<String?> _promptText(String title, {String initial = '', String? hint}) async {
    final ctrl = TextEditingController(text: initial);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.tr('common.cancel')),
          ),
          V2Button(
            label: context.tr('common.save'),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return res;
  }

  Widget _buildRequestsSection() {
    if (errors.containsKey('requests')) return notice('requests');
    if (_requests.isEmpty && !busy.contains('requests')) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(context.tr('app_native.platform_ext.qq_admin_no_requests')),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final r in _requests)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: V2Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${r['username'] ?? '—'} · ${r['member_openid'] ?? ''}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    r['verify_info'] is Map
                        ? '${(r['verify_info'] as Map)['verify_message'] ?? (r['verify_info'] as Map)['answer'] ?? ''}'
                        : '',
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      V2Button(
                        key: ValueKey('qq-req-approve-${r['join_request_id']}'),
                        label:
                            context.tr('app_native.platform_ext.qq_admin_approve'),
                        size: V2ButtonSize.sm,
                        onPressed: _acting
                            ? null
                            : () => _runAdminAction('approveJoin', {
                                  'memberOpenId': '${r['member_openid'] ?? ''}',
                                  'joinRequestId': '${r['join_request_id'] ?? ''}',
                                  'op': 'approve',
                                }),
                      ),
                      const SizedBox(width: 8),
                      V2Button(
                        key: ValueKey('qq-req-decline-${r['join_request_id']}'),
                        label:
                            context.tr('app_native.platform_ext.qq_admin_decline'),
                        variant: V2ButtonVariant.destructive,
                        size: V2ButtonSize.sm,
                        onPressed: _acting
                            ? null
                            : () async {
                                final reason = await _promptText(
                                  context.tr(
                                      'app_native.platform_ext.qq_admin_decline'),
                                  hint: context.tr(
                                      'app_native.platform_ext.qq_admin_decline_reason'),
                                );
                                if (reason == null || !mounted) return;
                                await _runAdminAction('approveJoin', {
                                  'memberOpenId': '${r['member_openid'] ?? ''}',
                                  'joinRequestId': '${r['join_request_id'] ?? ''}',
                                  'op': 'decline',
                                  'rejectReason': reason,
                                });
                              },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMuteSection() {
    if (errors.containsKey('mute')) return notice('mute');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        V2Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('qq-mute-member-input'),
                controller: _muteMemberCtrl,
                decoration: InputDecoration(
                  labelText: context
                      .tr('app_native.platform_ext.qq_admin_member_openid'),
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('qq-mute-minutes-input'),
                      controller: _muteMinCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: context.tr(
                            'app_native.platform_ext.qq_admin_mute_minutes'),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    key: const ValueKey('qq-mute-submit-btn'),
                    label:
                        context.tr('app_native.platform_ext.qq_admin_set_mute'),
                    loading: _acting,
                    onPressed: _acting
                        ? null
                        : () async {
                            final mid = _muteMemberCtrl.text.trim();
                            if (mid.isEmpty) return;
                            final mins = (int.tryParse(_muteMinCtrl.text.trim()) ?? 10)
                                .clamp(1, 43200);
                            final expire = DateTime.now()
                                .toUtc()
                                .add(Duration(minutes: mins))
                                .toIso8601String();
                            final ok = await _runAdminAction('setMute', {
                              'members': [
                                {
                                  'op': 'add',
                                  'member_openid': mid,
                                  'mute_expire_at': expire,
                                },
                              ],
                            });
                            if (ok) _muteMemberCtrl.clear();
                          },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          context.tr(
            'app_native.platform_ext.qq_admin_global_mute',
            {'mode': _globalMuteMode},
          ),
        ),
        const SizedBox(height: 10),
        if (_mutedMembers.isEmpty && !busy.contains('mute'))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              context.tr('app_native.platform_ext.qq_admin_no_muted'),
              textAlign: TextAlign.center,
            ),
          )
        else
          StudioGroupedSection(
            children: [
              for (final m in _mutedMembers)
                StudioGroupedRow(
                  title: '${m['username'] ?? m['member_openid'] ?? '—'}',
                  subtitle:
                      '${m['member_openid'] ?? ''} · ${m['mute_expire_at'] ?? ''}',
                  trailing: V2Button(
                    key: ValueKey('qq-unmute-${m['member_openid']}'),
                    label:
                        context.tr('app_native.platform_ext.qq_admin_unmute'),
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    onPressed: _acting
                        ? null
                        : () => _runAdminAction('setMute', {
                              'members': [
                                {
                                  'op': 'del',
                                  'member_openid': '${m['member_openid'] ?? ''}',
                                  'mute_expire_at': '',
                                },
                              ],
                            }),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildStrategiesSection() {
    if (errors.containsKey('strategies')) return notice('strategies');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: V2Button(
            key: const ValueKey('qq-strategy-create-btn'),
            label:
                context.tr('app_native.platform_ext.qq_admin_create_strategy'),
            icon: LucideIcons.plus,
            size: V2ButtonSize.sm,
            onPressed: _acting
                ? null
                : () async {
                    final remark = await _promptText(
                      context.tr(
                          'app_native.platform_ext.qq_admin_create_strategy'),
                      hint: context.tr(
                          'app_native.platform_ext.qq_admin_strategy_remark'),
                    );
                    if (remark == null || !mounted) return;
                    await _runAdminAction('createStrategy', {
                      'body': {
                        'group_openids': [widget.api.endpoint],
                        'is_enable': 'on',
                        'remark': remark,
                      },
                    });
                  },
          ),
        ),
        const SizedBox(height: 10),
        if (_strategies.isEmpty && !busy.contains('strategies'))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(tr('empty'), textAlign: TextAlign.center),
          )
        else
          for (final s in _strategies)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: V2Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${s['remark'] ?? s['strategy_id'] ?? '—'}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        V2Badge(
                          label: '${s['is_enable'] ?? 'off'}' == 'on'
                              ? 'ON'
                              : 'OFF',
                          variant: '${s['is_enable'] ?? 'off'}' == 'on'
                              ? V2BadgeVariant.success
                              : V2BadgeVariant.neutral,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'ID: ${s['strategy_id'] ?? ''} · Whitelist: ${s['whitelist_user_count'] ?? 0}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        V2Button(
                          label: '${s['is_enable'] ?? 'off'}' == 'on'
                              ? context.tr('common.disable')
                              : context.tr('common.enable'),
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.sm,
                          onPressed: _acting
                              ? null
                              : () => _runAdminAction('updateStrategy', {
                                    'strategyId': '${s['strategy_id'] ?? ''}',
                                    'body': {
                                      'is_enable':
                                          '${s['is_enable'] ?? 'off'}' == 'on'
                                              ? 'off'
                                              : 'on',
                                    },
                                  }),
                        ),
                        V2Button(
                          label: context.tr(
                              'app_native.platform_ext.qq_admin_add_whitelist'),
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.sm,
                          onPressed: _acting
                              ? null
                              : () async {
                                  final raw = await _promptText(
                                    context.tr(
                                        'app_native.platform_ext.qq_admin_add_whitelist'),
                                    hint: context.tr(
                                        'app_native.platform_ext.qq_admin_whitelist_hint'),
                                  );
                                  if (raw == null || !mounted) return;
                                  final users = raw
                                      .split(RegExp(r'[\s,，]+'))
                                      .map((v) => v.trim())
                                      .where((v) => RegExp(r'^\d+$').hasMatch(v))
                                      .toList();
                                  if (users.isEmpty) return;
                                  await _runAdminAction('updateWhitelist', {
                                    'strategyId': '${s['strategy_id'] ?? ''}',
                                    'op': 'add',
                                    'whitelistUsers': users,
                                  });
                                },
                        ),
                        V2Button(
                          label: context.tr(
                              'app_native.platform_ext.qq_admin_del_whitelist'),
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.sm,
                          onPressed: _acting
                              ? null
                              : () async {
                                  final raw = await _promptText(
                                    context.tr(
                                        'app_native.platform_ext.qq_admin_del_whitelist'),
                                    hint: context.tr(
                                        'app_native.platform_ext.qq_admin_whitelist_hint'),
                                  );
                                  if (raw == null || !mounted) return;
                                  final users = raw
                                      .split(RegExp(r'[\s,，]+'))
                                      .map((v) => v.trim())
                                      .where((v) => RegExp(r'^\d+$').hasMatch(v))
                                      .toList();
                                  if (users.isEmpty) return;
                                  await _runAdminAction('updateWhitelist', {
                                    'strategyId': '${s['strategy_id'] ?? ''}',
                                    'op': 'del',
                                    'whitelistUsers': users,
                                  });
                                },
                        ),
                        V2Button(
                          key: ValueKey('qq-strategy-exec-${s['strategy_id']}'),
                          label: context.tr(
                              'app_native.platform_ext.qq_admin_execute_strategy'),
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.sm,
                          onPressed: _acting
                              ? null
                              : () => _runAdminAction('executeStrategy', {
                                    'strategyId': '${s['strategy_id'] ?? ''}',
                                  }),
                        ),
                        V2Button(
                          key: ValueKey('qq-strategy-del-${s['strategy_id']}'),
                          label: context.tr('common.delete'),
                          variant: V2ButtonVariant.destructive,
                          size: V2ButtonSize.sm,
                          onPressed: _acting
                              ? null
                              : () async {
                                  final confirmed = await showConfirmDialog(
                                    context,
                                    title: context.tr('common.delete'),
                                    message: context.tr(
                                      'app_native.platform_ext.qq_admin_delete_strategy_confirm',
                                      {
                                        'name':
                                            '${s['remark'] ?? s['strategy_id'] ?? ''}',
                                      },
                                    ),
                                    destructive: true,
                                  );
                                  if (!confirmed || !mounted) return;
                                  await _runAdminAction('deleteStrategy', {
                                    'strategyId': '${s['strategy_id'] ?? ''}',
                                  });
                                },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = data['info'];
    final tokens = AppTokens.of(context);
    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 32),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: V2Button(
            variant: V2ButtonVariant.ghost,
            label: tr('refresh'),
            onPressed: busy.isEmpty ? refresh : null,
          ),
        ),
        if (_actionError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _actionError!,
              style: TextStyle(fontSize: 12.5, color: tokens.destructive),
            ),
          ),
        if (busy.isNotEmpty) const LinearProgressIndicator(),
        if (widget.section == 'status') ...[
          if (errors.containsKey('botState')) notice('botState'),
          if (data['botState'] case final state?) status(state),
          if (errors.containsKey('info')) notice('info'),
          if (info != null)
            StudioGroupedSection(
              title: tr('owner'),
              children: [
                StudioGroupedRow(
                  title: tr('owner_id'),
                  subtitle: info.ownerOpenid ?? tr('unknown'),
                ),
                if ((info.ownerUnionOpenid ?? '').isNotEmpty)
                  StudioGroupedRow(
                    title: tr('owner_union'),
                    subtitle: info.ownerUnionOpenid,
                  ),
              ],
            ),
        ] else if (widget.section == 'announces') ...[
          for (final item in items) announcement(item),
          if (errors.containsKey('announces'))
            notice('announces')
          else if (items.isEmpty && busy.isEmpty)
            Center(child: Text(tr('empty'))),
          if (next.isNotEmpty)
            V2Button(
              variant: V2ButtonVariant.outline,
              label: tr('more'),
              onPressed: busy.isEmpty
                  ? () => load('announces', cursor: next)
                  : null,
            ),
        ] else if (widget.section == 'requests')
          _buildRequestsSection()
        else if (widget.section == 'mute')
          _buildMuteSection()
        else
          _buildStrategiesSection(),
      ],
    );
  }
}
