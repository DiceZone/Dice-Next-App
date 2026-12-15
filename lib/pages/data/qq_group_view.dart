import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/generated/core_wire.g.dart';
import '../../api/qq_group.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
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
                    label:
                        [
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
          StudioSegmentedControl<String>(
            value: section,
            options: [
              for (final s in ['status', 'announces'])
                V2SelectOption(value: s, label: context.tr('qq_group.$s')),
            ],
            onChanged: (v) => setState(() => section = v),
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
    super.dispose();
  }

  void refresh() {
    if (widget.section == 'status') {
      load('botState');
      load('info');
    } else {
      load('announces');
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

  @override
  Widget build(BuildContext context) {
    final info = data['info'];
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
        if (data.isEmpty && busy.isNotEmpty) const LinearProgressIndicator(),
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
        ] else ...[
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
        ],
      ],
    );
  }
}
