import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../l10n/app_localizations.dart';
import '../skin/skin_theme.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../utils/core_time.dart';
import '../utils/load_tracker.dart';
import '../utils/local_file_io.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/load_failure_banner.dart';
import '../widgets/overflow_text.dart';
import '../widgets/v2_ui.dart';
import 'legacy_import_page.dart';
import 'notice_webhook_editor.dart';
import 'notice_window_codec.dart';

/// Notice Settings (`/api/system/notice/*` + `/api/system/audit`):
/// Full Notice Window CRUD (chat / smtp / webhook with profiles & subscriptions),
/// Test delivery, search & pagination, and System Audit Log!
class NoticeSettingsView extends StatefulWidget {
  const NoticeSettingsView({super.key});

  @override
  State<NoticeSettingsView> createState() => _NoticeSettingsViewState();
}

class _NoticeSettingsViewState extends State<NoticeSettingsView> {
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  bool _loading = true;
  bool _hasLoaded = false;
  Map<String, dynamic> _meta = const {};
  List<Map<String, dynamic>> _windows = const [];
  int _total = 0;
  int _page = 1;
  String _search = '';

  List<Map<String, dynamic>> _auditItems = const [];
  bool _loadingAudit = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _rev.dispose();
    super.dispose();
  }

  void _bump([VoidCallback? fn]) {
    if (!mounted) return;
    setState(fn ?? () {});
    _rev.value++;
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load({int? page, String? q}) async {
    final app = context.read<AppState>();
    final nextPage = page ?? _page;
    final nextQ = q ?? _search;
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final params = <String>['page=$nextPage', 'pageSize=20'];
      if (nextQ.trim().isNotEmpty) {
        params.add('q=${Uri.encodeQueryComponent(nextQ.trim())}');
      }
      final res = await Future.wait<dynamic>([
        app.api.getJson('/api/system/notice/meta').catchError((_) => const {}),
        app.api
            .getJson('/api/system/notice/windows?${params.join('&')}')
            .catchError((_) => const {}),
      ]);
      if (!mounted) return;
      final rawWin = res[1];
      List<Map<String, dynamic>> wins = const [];
      int tot = 0;
      if (rawWin is List) {
        wins = rawWin.whereType<Map<String, dynamic>>().toList();
        tot = wins.length;
      } else if (rawWin is Map<String, dynamic>) {
        final l = rawWin['items'] ?? rawWin['windows'];
        if (l is List) {
          wins = l.whereType<Map<String, dynamic>>().toList();
        }
        tot = (rawWin['total'] as num?)?.toInt() ?? wins.length;
      }
      _bump(() {
        _meta = res[0] is Map<String, dynamic>
            ? res[0] as Map<String, dynamic>
            : const {};
        _windows = wins;
        _total = tot;
        _page = nextPage;
        _search = nextQ;
        _loading = false;
        _hasLoaded = true;
      });
    } catch (_) {
      if (mounted) {
        _bump(() {
          _loading = false;
          _hasLoaded = true;
        });
      }
    }
  }

  Future<void> _loadSystemAudit() async {
    final app = context.read<AppState>();
    _bump(() => _loadingAudit = true);
    try {
      final raw = await app.api.getJson('/api/system/audit?page=1&pageSize=30');
      final list = raw is List
          ? raw
          : (raw is Map && raw['items'] is List ? raw['items'] as List : const []);
      if (mounted) {
        _bump(() {
          _auditItems = list.whereType<Map<String, dynamic>>().toList();
          _loadingAudit = false;
        });
      }
    } catch (_) {
      if (mounted) _bump(() => _loadingAudit = false);
    }
  }

  String _channelSummary(Map<String, dynamic> w) {
    final ch = w['channel'] is Map ? w['channel'] as Map : const {};
    final kind = '${ch['kind'] ?? w['channel'] ?? 'chat'}';
    if (kind == 'smtp') return context.tr('app_native.ui.settings_ops.s001', {'p0': '${ch['to'] ?? ''}'});
    if (kind == 'webhook') {
      // The address may carry the robot's key.
      return '${context.tr('notice_manager.${ch['profile'] ?? 'generic'}')} · ${Uri.tryParse('${ch['url'] ?? ''}')?.host ?? ''}';
    }
    final isGroup = ch['is_group'] != false;
    return '${isGroup ? context.tr('common.group_chat') : context.tr('common.private_chat')} · ${_schedulePlatformLabel('${ch['platform'] ?? ''}')} · ${ch['chat_id'] ?? w['target'] ?? ''}';
  }

  Future<void> _openWindowEditor(
    BuildContext ctx, {
    Map<String, dynamic>? existing,
  }) async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: ctx,
      builder: (_) => _NoticeWindowDialog(
        existing: existing,
        meta: _meta,
      ),
    );
    if (payload == null || !mounted) return;
    final app = context.read<AppState>();
    try {
      if (existing != null && existing['id'] != null) {
        final id = Uri.encodeComponent('${existing['id']}');
        await app.api.putJson('/api/system/notice/windows/$id', body: payload);
      } else {
        await app.api.postJson('/api/system/notice/windows', body: payload);
      }
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s003', {'p0': '$e'}));
    }
  }

  Future<void> _deleteWindow(Map<String, dynamic> w) async {
    final id = w['id']?.toString();
    if (id == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: context.tr('notice_manager.remove'),
      message: '${w['name']?.toString().isNotEmpty == true ? w['name'] : _channelSummary(w)}',
      confirmLabel: context.tr('common.delete'),
      cancelLabel: context.tr('common.cancel'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await context
          .read<AppState>()
          .api
          .deleteJson('/api/system/notice/windows/${Uri.encodeComponent(id)}');
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s004', {'p0': '$e'}));
    }
  }

  Future<void> _testWindow(Map<String, dynamic> w) async {
    final id = w['id']?.toString();
    if (id == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: context.tr('noticeset.push_test'),
      message: context.tr('notice_manager.test_help'),
      confirmLabel: context.tr('common.ok'),
      cancelLabel: context.tr('common.cancel'),
    );
    if (!confirmed || !mounted) return;
    try {
      await context.read<AppState>().api.postJson(
            '/api/system/notice/windows/${Uri.encodeComponent(id)}/test',
            body: const {},
          );
      _toast(appTr('noticeset.push_test_sent'));
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s006', {'p0': '$e'}));
    }
  }

  void _openAuditSubPage(BuildContext ctx) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    _loadSystemAudit();
    nav.pushPage(
      title: context.tr('noticeset.tab_audit'),
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          if (_loadingAudit) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: StudioLoading(),
              ),
            );
          }
          return StudioGroupedSection(
            title: context.tr('app_native.ui.settings_ops.s008', {'p0': '${_auditItems.length}'}),
            children: [
              if (_auditItems.isEmpty)
                StudioGroupedRow(title: context.tr('noticeset.audit_empty'))
              else
                for (final it in _auditItems)
                  StudioGroupedRow(
                    title: _noticeEventLabel('${it['op'] ?? ''}'),
                    subtitle: [
                      '${it['msg'] ?? ''}'.trim(),
                      ['${it['ts'] ?? ''}', '${it['origin'] ?? ''}']
                          .where((s) => s.isNotEmpty)
                          .join(' · '),
                    ].where((s) => s.isNotEmpty).join('\n'),
                    subtitleMaxLines: 3,
                    trailing: it['level'] is num
                        ? V2Badge(
                            label: context.tr('noticeset.area_${_noticeArea((it['level'] as num).toInt())}'),
                            variant: switch (_noticeArea((it['level'] as num).toInt())) {
                              8 => V2BadgeVariant.danger,
                              4 => V2BadgeVariant.warning,
                              2 => V2BadgeVariant.info,
                              _ => V2BadgeVariant.neutral,
                            },
                          )
                        : null,
                    onTap: () => showStudioValueDialog(
                      c,
                      title: _noticeEventLabel('${it['op'] ?? ''}'),
                      value: '${it['msg'] ?? ''}',
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    if (_loading) {
      return const StudioDelayedSpinner();
    }

    final smtpReady = _meta['smtp_ready'] == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: '${l10n.t('nav.notice')} ($_total)',
          footer: smtpReady
              ? context.tr('app_native.ui.settings_ops.s011', {'p0': '${_meta['smtp_host'] ?? ''}'})
              : context.tr('app_native.ui.settings_ops.s012'),
          children: [
            if (_windows.isEmpty)
              StudioGroupedRow(title: l10n.t('common.empty'))
            else
              for (final w in _windows)
                StudioGroupedRow(
                  title: w['name']?.toString().isNotEmpty == true
                      ? w['name'].toString()
                      : _channelSummary(w),
                  subtitle: _channelSummary(w),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.send,
                        tooltip: context.tr('noticeset.push_test'),
                        onPressed: () => _testWindow(w),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: context.tr('app_native.ui.settings_ops.delete_window'),
                        onPressed: () => _deleteWindow(w),
                      ),
                      V2Switch(
                        value: w['enabled'] != false,
                        onChanged: (v) async {
                          final id = w['id']?.toString();
                          if (id == null) return;
                          try {
                            await context.read<AppState>().api.putJson(
                              '/api/system/notice/windows/${Uri.encodeComponent(id)}',
                              body: {...w, 'enabled': v},
                            );
                            await _load();
                          } catch (e) {
                            _toast(appTr('app_native.ui.settings_ops.s015', {'p0': '$e'}));
                          }
                        },
                      ),
                    ],
                  ),
                  onTap: () => _openWindowEditor(context, existing: w),
                ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 19, color: tokens.primary),
              title: context.tr('notice_manager.add'),
              titleColor: tokens.primary,
              showChevron: true,
              onTap: () => _openWindowEditor(context),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('noticeset.tab_audit'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.scrollText, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_ops.s017'),
              showChevron: true,
              onTap: () => _openAuditSubPage(context),
            ),
          ],
        ),
      ],
    );
  }
}

/// The most severe area a level mask names.
int _noticeArea(int level) => level >= 8
    ? 8
    : level >= 4
        ? 4
        : level >= 2
            ? 2
            : 1;

String _noticeEventLabel(String op) {
  final key = 'noticeset.ev_$op';
  final label = appTr(key);
  return label == key ? op : label;
}

class _NoticeWindowDialog extends StatefulWidget {
  const _NoticeWindowDialog({required this.existing, required this.meta});

  final Map<String, dynamic>? existing;
  final Map<String, dynamic> meta;

  @override
  State<_NoticeWindowDialog> createState() => _NoticeWindowDialogState();
}

class _NoticeWindowDialogState extends State<_NoticeWindowDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _chatIdCtrl;
  late final TextEditingController _targetQueryCtrl;
  late final TextEditingController _emailCtrl;
  late final NoticeWebhookDraft _webhook;
  String _emailTransport = 'shared';

  String _kind = 'chat';
  String _platform = 'onebot_v11';
  bool _isGroup = true;
  bool _enabled = true;
  bool _senderModified = false;
  List<String> _senderAdapterIds = [];
  late List<Map<String, dynamic>> _subscriptions;
  int _activePolicy = 0;

  bool _searchingTargets = false;
  List<Map<String, dynamic>> _targetResults = const [];
  String? _targetError;
  String? _error;

  List<Map<String, dynamic>> get _accounts => noticeMetaAccounts(widget.meta);
  List<Map<String, dynamic>> get _catalog => noticeMetaCatalog(widget.meta);

  @override
  void initState() {
    super.initState();
    final w = widget.existing;
    final ch = w?['channel'] is Map ? w!['channel'] as Map : const {};

    _kind = (ch['kind'] ?? 'chat').toString();
    _platform = normalizeNoticePlatform((ch['platform'] ?? 'onebot_v11').toString());
    _isGroup = ch['is_group'] != false;
    _emailTransport = ch['transport'] == 'legacy' ? 'legacy' : 'shared';
    _enabled = w?['enabled'] != false;
    _subscriptions = noticeCloneSubscriptions(w?['subscriptions']);

    if (ch['adapter_ids'] is List && (ch['adapter_ids'] as List).isNotEmpty) {
      _senderAdapterIds =
          (ch['adapter_ids'] as List).map((e) => e.toString()).toList();
    } else if (w == null) {
      _senderAdapterIds = List<String>.from(
        noticeDefaultSendersForPlatform(_platform, _accounts),
      );
    }

    _nameCtrl = TextEditingController(text: '${w?['name'] ?? ''}');
    _chatIdCtrl = TextEditingController(text: '${ch['chat_id'] ?? ''}');
    _targetQueryCtrl = TextEditingController();
    _emailCtrl = TextEditingController(text: '${ch['to'] ?? ''}');
    _webhook = NoticeWebhookDraft(ch);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _chatIdCtrl.dispose();
    _targetQueryCtrl.dispose();
    _emailCtrl.dispose();
    _webhook.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _accountsForPlatform(String platform) {
    final norm = normalizeNoticePlatform(platform);
    return _accounts
        .where((a) => normalizeNoticePlatform('${a['platform'] ?? ''}') == norm)
        .toList();
  }

  String _accountLabel(Map<String, dynamic> a) {
    final name = '${a['name'] ?? a['login_name'] ?? ''}'.trim();
    final id = '${a['login_id'] ?? a['id'] ?? ''}'.trim();
    if (name.isNotEmpty && id.isNotEmpty && name != id) return '$name · $id';
    return name.isNotEmpty ? name : id;
  }

  Future<void> _searchTargets() async {
    final app = context.read<AppState>();
    setState(() {
      _searchingTargets = true;
      _targetError = null;
    });
    try {
      final kind = _isGroup ? 'group' : 'user';
      final q = Uri.encodeQueryComponent(_targetQueryCtrl.text.trim());
      final raw = await app.api.getJson(
        '/api/system/notice/targets?kind=$kind&q=$q&page=1&pageSize=10',
      );
      if (!mounted) return;
      final list = raw is Map && raw['items'] is List
          ? (raw['items'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
          : const <Map<String, dynamic>>[];
      setState(() {
        _targetResults = list;
        _searchingTargets = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searchingTargets = false;
        _targetError = '$e';
      });
    }
  }

  void _selectTarget(Map<String, dynamic> t) {
    final plat = normalizeNoticePlatform('${t['platform'] ?? _platform}');
    final cid = '${t['chat_id'] ?? ''}'.trim();
    final defaults = noticeDefaultSendersForPlatform(plat, _accounts);
    setState(() {
      _platform = plat;
      _isGroup = t['is_group'] != false;
      _chatIdCtrl.text = cid;
      if (_nameCtrl.text.trim().isEmpty) {
        final dn = '${t['display_name'] ?? t['name'] ?? ''}'.trim();
        if (dn.isNotEmpty) _nameCtrl.text = dn;
      }
      if (defaults.isNotEmpty &&
          (_senderAdapterIds.isEmpty ||
              !_accountsForPlatform(plat)
                  .any((a) => _senderAdapterIds.contains('${a['id']}')))) {
        _senderAdapterIds = List<String>.from(defaults);
        _senderModified = true;
      }
      _targetResults = const [];
      _error = null;
    });
  }

  void _updatePolicy(int index, void Function(Map<String, dynamic> p) fn) {
    setState(() {
      fn(_subscriptions[index]);
      _error = null;
    });
  }

  bool get _smtpReady =>
      widget.meta[_emailTransport == 'legacy'
          ? 'legacy_smtp_ready'
          : 'smtp_ready'] ==
      true;

  void _submit() {
    Map<String, dynamic>? webhook;
    String? error;
    if (_kind == 'smtp') {
      if (!RegExp(r'^[^\s@<>]+@[^\s@<>]+$').hasMatch(_emailCtrl.text.trim())) {
        error = 'invalid_email';
      } else if (!_smtpReady) {
        error = 'smtp_missing';
      }
    } else if (_kind == 'webhook') {
      final built = _webhook.build();
      webhook = built.channel;
      error = built.error;
    }
    if (error == null &&
        _subscriptions.any((s) {
          final source = s['source'] as Map;
          final mode = source['mode'];
          return mode != 'all' &&
              (source[mode == 'platforms' ? 'platforms' : 'adapter_ids']
                      as List)
                  .isEmpty;
        })) {
      error = 'need_source';
    }
    if (error != null) {
      setState(() => _error = context.tr('notice_manager.$error'));
      return;
    }
    if (_kind == 'chat') {
      final cid = _chatIdCtrl.text.trim();
      if (cid.isEmpty) {
        setState(() => _error = context.tr('notice_manager.need_target'));
        return;
      }
      final isCreate = widget.existing == null;
      final platAccounts = _accountsForPlatform(_platform);
      if (isCreate && _senderAdapterIds.isEmpty && platAccounts.isNotEmpty) {
        _senderAdapterIds = ['${platAccounts.first['id']}'];
      }
      if ((isCreate || _senderModified) && _senderAdapterIds.isEmpty) {
        setState(() => _error = context.tr('notice_manager.need_sender'));
        return;
      }
    }

    final payload = buildNoticeWindowPayload(
      existing: widget.existing,
      name: _nameCtrl.text,
      enabled: _enabled,
      kind: _kind,
      platform: _platform,
      isGroup: _isGroup,
      chatId: _chatIdCtrl.text,
      senderAdapterIds: _senderAdapterIds,
      senderModified: _senderModified,
      emailTo: _emailCtrl.text,
      emailTransport: _emailTransport,
      webhookChannel: webhook,
      subscriptions: _subscriptions,
    );
    Navigator.of(context).pop(payload);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final platAccounts = _accountsForPlatform(_platform);
    final allPlatforms = <String>{
      for (final a in _accounts)
        normalizeNoticePlatform('${a['platform'] ?? ''}'),
    }..remove('');
    final policyIdx = _activePolicy.clamp(0, _subscriptions.length - 1);
    final policy = _subscriptions[policyIdx];
    final src = policy['source'] as Map<String, dynamic>;
    final srcMode = '${src['mode'] ?? 'all'}';
    final subMode = '${policy['subscription'] ?? 'levels'}';
    final levelMask = (policy['level_mask'] as num?)?.toInt() ?? 15;
    final selectedEvents = (policy['events'] as List).cast<String>();

    return StudioDialog(
      backgroundColor: tokens.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radius2Xl),
        side: BorderSide(color: tokens.hairline),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 700),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.existing == null
                          ? context.tr('notice_manager.add')
                          : context.tr('notice_manager.edit'),
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: LucideIcons.x,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SkinDialogBody(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _nameCtrl,
                          decoration: InputDecoration(
                            labelText: context.tr('notice_manager.name'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          context.tr('notice_manager.kind'),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: tokens.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final (k, lbl) in [
                              ('chat', context.tr('app_native.ui.settings_ops.s025')),
                              ('smtp', context.tr('notice_manager.email')),
                              ('webhook', 'Webhook'),
                            ])
                              V2Button(
                                variant: _kind == k
                                    ? V2ButtonVariant.primary
                                    : V2ButtonVariant.outline,
                                size: V2ButtonSize.sm,
                                label: lbl,
                                onPressed: () => setState(() {
                                  _kind = k;
                                  _error = null;
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (_kind == 'chat') ...[
                          V2Select<String>(
                            value: _platform,
                            options: [
                              const V2SelectOption(value: 'onebot_v11', label: 'QQ / OneBot'),
                              const V2SelectOption(value: 'milky', label: 'Milky'),
                              V2SelectOption(
                                value: 'qq_official',
                                label: context.tr('app_native.ui.settings_ops.s027'),
                              ),
                              const V2SelectOption(value: 'discord', label: 'Discord'),
                              const V2SelectOption(value: 'kook', label: 'KOOK'),
                            ],
                            onChanged: (v) => setState(() {
                              _platform = normalizeNoticePlatform(v);
                              _senderAdapterIds = List<String>.from(
                                noticeDefaultSendersForPlatform(_platform, _accounts),
                              );
                              _senderModified = true;
                            }),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  context.tr('app_native.ui.settings_ops.s029'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: tokens.foreground,
                                  ),
                                ),
                              ),
                              V2Switch(
                                value: _isGroup,
                                onChanged: (v) => setState(() {
                                  _isGroup = v;
                                  _targetResults = const [];
                                }),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('notice-target-search'),
                                  controller: _targetQueryCtrl,
                                  decoration: InputDecoration(
                                    labelText: context.tr('common.search'),
                                    hintText: _isGroup
                                        ? context.tr('app_native.ui.settings_ops.s030')
                                        : context.tr('app_native.ui.settings_ops.s031'),
                                  ),
                                  onSubmitted: (_) => _searchTargets(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              V2Button(
                                key: const ValueKey('notice-target-search-btn'),
                                variant: V2ButtonVariant.outline,
                                size: V2ButtonSize.sm,
                                icon: LucideIcons.search,
                                loading: _searchingTargets,
                                label: context.tr('common.search'),
                                onPressed: _searchTargets,
                              ),
                            ],
                          ),
                          if (_targetError != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              _targetError!,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.destructive,
                              ),
                            ),
                          ],
                          if (_targetResults.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Material(
                              color: tokens.surface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(tokens.radiusLg),
                                side: BorderSide(color: tokens.hairline),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: [
                                  for (final t in _targetResults)
                                    InkWell(
                                      borderRadius: BorderRadius.circular(tokens.radiusLg),
                                      onTap: () => _selectTarget(t),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 8,
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: OverflowText(
                                                '${t['display_name'] ?? t['name'] ?? t['chat_id']} (${t['chat_id']})',
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  color: tokens.foreground,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              _schedulePlatformLabel('${t['platform'] ?? ''}'),
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: tokens.mutedForeground,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          TextField(
                            controller: _chatIdCtrl,
                            decoration: InputDecoration(
                              labelText: _isGroup
                                  ? context.tr('app_native.ui.settings_ops.s030')
                                  : context.tr('app_native.ui.settings_ops.s031'),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            context.tr('notice_manager.sender'),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: tokens.mutedForeground,
                            ),
                          ),
                          const SizedBox(height: 4),
                          if (platAccounts.isEmpty)
                            Text(
                              context.tr('common.empty'),
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.mutedForeground,
                              ),
                            )
                          else
                            for (final acc in platAccounts)
                              CheckboxListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                value: _senderAdapterIds.contains('${acc['id']}'),
                                title: Text(
                                  _accountLabel(acc),
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                onChanged: (v) => setState(() {
                                  final id = '${acc['id']}';
                                  if (v == true) {
                                    if (!_senderAdapterIds.contains(id)) {
                                      _senderAdapterIds.add(id);
                                    }
                                  } else {
                                    _senderAdapterIds.remove(id);
                                  }
                                  _senderModified = true;
                                }),
                              ),
                        ] else if (_kind == 'smtp') ...[
                          TextField(
                            controller: _emailCtrl,
                            decoration: InputDecoration(
                              labelText: context.tr('notice_manager.recipient'),
                              hintText: 'name@example.com',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _emailTransport == 'legacy'
                                ? context.tr('notice_manager.legacy_smtp')
                                : _smtpReady
                                    ? '${widget.meta['smtp_host'] ?? ''} · ${widget.meta['smtp_from'] ?? ''}'
                                    : context.tr('notice_manager.smtp_missing'),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: _smtpReady
                                  ? tokens.mutedForeground
                                  : tokens.warning,
                            ),
                          ),
                          if (_emailTransport == 'legacy') ...[
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: V2Button(
                                variant: V2ButtonVariant.outline,
                                size: V2ButtonSize.sm,
                                label: context.tr('notice_manager.shared'),
                                onPressed: () =>
                                    setState(() => _emailTransport = 'shared'),
                              ),
                            ),
                          ] else ...[
                            const SizedBox(height: 4),
                            Text(
                              context.tr('notice_manager.shared_help'),
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.mutedForeground,
                              ),
                            ),
                          ],
                        ] else ...[
                          NoticeWebhookEditor(draft: _webhook),
                        ],
                        const SizedBox(height: 14),
                        // Multi-subscription policies header
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${context.tr('notice_manager.policies')} (${_subscriptions.length})',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.mutedForeground,
                                ),
                              ),
                            ),
                            V2Button(
                              variant: V2ButtonVariant.outline,
                              size: V2ButtonSize.sm,
                              icon: LucideIcons.plus,
                              label: context.tr('common.add'),
                              onPressed: _subscriptions.length >= 128
                                  ? null
                                  : () => setState(() {
                                        _subscriptions.add(emptyNoticeSubscription());
                                        _activePolicy = _subscriptions.length - 1;
                                      }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (_subscriptions.length > 1) ...[
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (var i = 0; i < _subscriptions.length; i++)
                                V2Button(
                                  variant: i == policyIdx
                                      ? V2ButtonVariant.primary
                                      : V2ButtonVariant.outline,
                                  size: V2ButtonSize.sm,
                                  label: '${_subscriptions[i]['name']}'.trim().isNotEmpty
                                      ? '${_subscriptions[i]['name']}'
                                      : '#${i + 1}',
                                  onPressed: () => setState(() => _activePolicy = i),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                        ],
                        Material(
                          color: tokens.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(tokens.r(10)),
                            side: BorderSide(color: tokens.hairline),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${policy['name']}'.trim().isNotEmpty
                                          ? '${policy['name']}'
                                          : '#${policyIdx + 1}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.foreground,
                                      ),
                                    ),
                                  ),
                                  V2Switch(
                                    value: policy['enabled'] != false,
                                    onChanged: (v) =>
                                        _updatePolicy(policyIdx, (p) => p['enabled'] = v),
                                  ),
                                  if (_subscriptions.length > 1) ...[
                                    const SizedBox(width: 6),
                                    V2Button(
                                      variant: V2ButtonVariant.ghost,
                                      size: V2ButtonSize.icon,
                                      destructiveText: true,
                                      icon: LucideIcons.trash2,
                                      onPressed: () => setState(() {
                                        _subscriptions.removeAt(policyIdx);
                                        _activePolicy = 0;
                                      }),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 8),
                              V2Select<String>(
                                value: srcMode,
                                options: [
                                  V2SelectOption(value: 'all', label: context.tr('notice_manager.all')),
                                  V2SelectOption(value: 'platforms', label: context.tr('notice_manager.platforms')),
                                  V2SelectOption(value: 'accounts', label: context.tr('notice_manager.accounts')),
                                ],
                                onChanged: (v) => _updatePolicy(policyIdx, (p) {
                                  (p['source'] as Map<String, dynamic>)['mode'] = v;
                                }),
                              ),
                              if (srcMode == 'platforms') ...[
                                for (final plat in allPlatforms)
                                  CheckboxListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    value: (src['platforms'] as List).contains(plat),
                                    title: Text(_schedulePlatformLabel(plat), style: const TextStyle(fontSize: 12.5)),
                                    onChanged: (v) => _updatePolicy(policyIdx, (p) {
                                      final list = List<String>.from(
                                        (p['source'] as Map)['platforms'] as List,
                                      );
                                      if (v == true) {
                                        if (!list.contains(plat)) list.add(plat);
                                      } else {
                                        list.remove(plat);
                                      }
                                      (p['source'] as Map)['platforms'] = list;
                                    }),
                                  ),
                              ] else if (srcMode == 'accounts') ...[
                                for (final acc in _accounts)
                                  CheckboxListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    value: (src['adapter_ids'] as List).contains('${acc['id']}'),
                                    title: Text(
                                      _accountLabel(acc),
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                    onChanged: (v) => _updatePolicy(policyIdx, (p) {
                                      final id = '${acc['id']}';
                                      final list = List<String>.from(
                                        (p['source'] as Map)['adapter_ids'] as List,
                                      );
                                      if (v == true) {
                                        if (!list.contains(id)) list.add(id);
                                      } else {
                                        list.remove(id);
                                      }
                                      (p['source'] as Map)['adapter_ids'] = list;
                                    }),
                                  ),
                              ],
                              CheckboxListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                value: src['include_system'] != false,
                                title: Text(
                                  context.tr('notice_manager.system'),
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                onChanged: (v) => _updatePolicy(policyIdx, (p) {
                                  (p['source'] as Map)['include_system'] = v == true;
                                }),
                              ),
                              const SizedBox(height: 6),
                              V2Select<String>(
                                value: subMode,
                                options: [
                                  V2SelectOption(value: 'levels', label: context.tr('notice_manager.levels')),
                                  V2SelectOption(value: 'events', label: context.tr('notice_manager.events')),
                                ],
                                onChanged: (v) => _updatePolicy(policyIdx, (p) {
                                  // Start from what the levels already select.
                                  if (v == 'events' && p['subscription'] != 'events') {
                                    p['events'] = [
                                      for (final e in _catalog)
                                        if (e['default'] != false &&
                                            levelMask &
                                                    ((e['area'] as num?)?.toInt() ?? 0) !=
                                                0)
                                          '${e['op']}',
                                    ];
                                  }
                                  p['subscription'] = v;
                                }),
                              ),
                              if (subMode == 'levels' &&
                                  _catalog.any((e) => e['default'] == false))
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    context.tr('notice_manager.optin_hint', {
                                      'events': _catalog
                                          .where((e) => e['default'] == false)
                                          .map((e) => _noticeEventLabel('${e['op']}'))
                                          .join(context.tr('notice_manager.list_separator')),
                                    }),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: tokens.mutedForeground,
                                    ),
                                  ),
                                ),
                              if (subMode == 'levels'
                                  ? levelMask == 0
                                  : selectedEvents.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    context.tr('notice_manager.no_events'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: tokens.warning,
                                    ),
                                  ),
                                ),
                              if (subMode == 'levels') ...[
                                for (final (bit, label) in [
                                  (1, context.tr('noticeset.area_1')),
                                  (2, context.tr('noticeset.area_2')),
                                  (4, context.tr('noticeset.area_4')),
                                  (8, context.tr('noticeset.area_8')),
                                ])
                                  CheckboxListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    value: (levelMask & bit) != 0,
                                    title: Text(label, style: const TextStyle(fontSize: 12.5)),
                                    onChanged: (v) => _updatePolicy(policyIdx, (p) {
                                      var m = (p['level_mask'] as num?)?.toInt() ?? 15;
                                      if (v == true) {
                                        m |= bit;
                                      } else {
                                        m &= ~bit;
                                      }
                                      p['level_mask'] = m;
                                    }),
                                  ),
                              ] else ...[
                                for (final ev in _catalog)
                                  CheckboxListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    value: selectedEvents.contains('${ev['op']}'),
                                    title: Text(
                                      _noticeEventLabel('${ev['op']}'),
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                    onChanged: (v) => _updatePolicy(policyIdx, (p) {
                                      final op = '${ev['op']}';
                                      final list = List<String>.from(p['events'] as List);
                                      if (v == true) {
                                        if (!list.contains(op)) list.add(op);
                                      } else {
                                        list.remove(op);
                                      }
                                      p['events'] = list;
                                    }),
                                  ),
                              ],
                            ],
                          ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12.5, color: tokens.destructive),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.md,
                    label: context.tr('common.cancel'),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.md,
                    label: context.tr('common.save'),
                    onPressed: _submit,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Schedules (`/api/schedules`): Full Create / Edit / Delete / Search / Run Now!
class SchedulesSettingsView extends StatefulWidget {
  const SchedulesSettingsView({super.key});

  @override
  State<SchedulesSettingsView> createState() => _SchedulesSettingsViewState();
}

class _SchedulesSettingsViewState extends State<SchedulesSettingsView> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _loading = true;
  bool _hasLoaded = false;
  List<Map<String, dynamic>> _tasks = const [];
  List<BotAdapter> _adapters = const [];
  int _tzMinutes = 480;

  /// Ids chosen for a batch operation; null while not selecting.
  Set<int>? _selected;
  bool _batchBusy = false;

  static int _taskId(Map<String, dynamic> t) => (t['id'] as num?)?.toInt() ?? 0;

  void _toggleSelected(Map<String, dynamic> t) {
    if (_batchBusy) return;
    final id = _taskId(t);
    setState(() {
      if (!_selected!.remove(id)) _selected!.add(id);
    });
  }

  /// `enable`, `disable` or `delete`. What failed stays selected.
  Future<void> _batch(String action) async {
    final ids = [...?_selected];
    if (ids.isEmpty || _batchBusy) return;
    if (action == 'delete' &&
        !await showDestructiveConfirm(
          context,
          title: context.tr('workspace.delete'),
          message:
              context.tr('workspace.delete_hint', {'count': '${ids.length}'}),
          confirmLabel: context.tr('common.delete'),
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _batchBusy = true);
    final api = context.read<AppState>().api;
    final failed = <int>{};
    for (final id in ids) {
      try {
        if (action == 'delete') {
          await api.deleteJson('/api/schedules/$id');
        } else {
          await api.putJson(
            '/api/schedules/$id',
            body: {'enabled': action == 'enable'},
          );
        }
      } catch (_) {
        failed.add(id);
      }
    }
    _toast(appTr('workspace.batch_result', {
      'ok': '${ids.length - failed.length}',
      'fail': '${failed.length}',
    }));
    await _load();
    if (!mounted) return;
    setState(() {
      _batchBusy = false;
      _selected = failed.isEmpty ? null : failed;
    });
  }

  Widget _batchBar(BuildContext context, List<Map<String, dynamic>> shown) {
    final selected = _selected!;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(context.tr('workspace.selected', {'count': '${selected.length}'})),
          V2Button(
            variant: V2ButtonVariant.outline,
            size: V2ButtonSize.sm,
            label: context.tr('workspace.select_all'),
            onPressed: _batchBusy
                ? null
                : () => setState(() => selected.addAll(shown.map(_taskId))),
          ),
          for (final action in const ['enable', 'disable', 'delete'])
            V2Button(
              key: ValueKey('schedule-batch-$action'),
              variant: V2ButtonVariant.outline,
              size: V2ButtonSize.sm,
              destructiveText: action == 'delete',
              label: context.tr('workspace.$action'),
              onPressed: _batchBusy || selected.isEmpty
                  ? null
                  : () => _batch(action),
            ),
        ],
      ),
    );
  }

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

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final res = await Future.wait<dynamic>([
        app.api.getJson('/api/schedules').catchError((_) => const []),
        app.api.fetchAdapters().catchError((_) => const <BotAdapter>[]),
        app.api.getJson('/api/system/timezone').catchError((_) => const {}),
      ]);
      if (!mounted) return;
      final list = res[0] is List ? res[0] as List : const [];
      final tz = res[2] is Map ? res[2] as Map : const {};
      setState(() {
        _tasks = list.whereType<Map<String, dynamic>>().toList();
        _adapters = res[1] as List<BotAdapter>;
        _tzMinutes = (tz['effective_offset_minutes'] as num?)?.toInt() ??
            (tz['offset_minutes'] as num?)?.toInt() ??
            480;
        _loading = false;
        _hasLoaded = true;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _hasLoaded = true;
        });
      }
    }
  }

  String _tzLabel() {
    final sign = _tzMinutes >= 0 ? '+' : '-';
    final absM = _tzMinutes.abs();
    return 'UTC$sign${(absM ~/ 60).toString().padLeft(2, '0')}:${(absM % 60).toString().padLeft(2, '0')}';
  }

  String _scheduleSubtitle(Map<String, dynamic> t) {
    final trigger = (t['triggerType'] ?? 'daily').toString();
    final when = switch (trigger) {
      'interval' => context.tr('schedules.every_n_min', {'n': '${t['intervalMin'] ?? 30}'}),
      'once' => context.tr('app_native.ui.settings_ops.s046', {'p0': '${t['onceDate'] ?? ''}', 'p1': '${t['cronTime'] ?? ''}'}).trim(),
      _ => context.tr('app_native.ui.settings_ops.s047', {'p0': '${t['cronTime'] ?? '09:00'}'}),
    };
    final act = switch (t['action']?.toString()) {
      'command' => context.tr('schedules.action_command'),
      'leave' => context.tr('schedules.action_leave'),
      'lua' => context.tr('schedules.action_lua'),
      'silence' => context.tr('schedules.action_silence'),
      'unsilence' => context.tr('schedules.action_unsilence'),
      _ => context.tr('common.send_message'),
    };
    final target = t['action'] == 'lua'
        ? context.tr('schedules.lua_internal_target')
        : t['action'] == 'silence' || t['action'] == 'unsilence'
        ? context.tr('schedules.silence_target')
        : t['targetId'] == '*'
            ? context.tr('common.all_groups')
            : '${context.tr(t['targetType'] == 'private' ? 'common.private_chat' : 'common.group')} ${t['targetId'] ?? ''}';
    final lastRun = '${t['lastRun'] ?? ''}';
    return [
      when,
      act,
      target,
      if (lastRun.isNotEmpty) '${context.tr('schedules.last_run')} $lastRun',
    ].join(' · ');
  }

  Future<void> _openTaskEditor(
    BuildContext ctx, {
    Map<String, dynamic>? existing,
  }) async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: ctx,
      builder: (_) => _ScheduleTaskDialog(
        existing: existing,
        adapters: _adapters,
      ),
    );
    if (payload == null || !mounted) return;
    final app = context.read<AppState>();
    try {
      if (existing != null && existing['id'] != null) {
        await app.api.putJson('/api/schedules/${existing['id']}', body: payload);
      } else {
        await app.api.postJson('/api/schedules', body: payload);
      }
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s050', {'p0': '$e'}));
    }
  }

  Future<void> _runNow(Map<String, dynamic> t) async {
    if (t['action'] == 'leave') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StudioAlertDialog(
          title: Text(context.tr('schedules.run_now')),
          content: Text(context.tr('schedules.run_leave_confirm', {'id': '${t['targetId'] ?? ''}'})),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.tr('common.cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.tr('schedules.action_leave')),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    try {
      final res = await context
          .read<AppState>()
          .api
          .postJson('/api/schedules/${t['id']}/run');
      if (res is Map && res['executed'] == false) {
        _toast(appTr('schedules.run_fail'));
      } else if (res is Map && res['conditionMet'] == false) {
        _toast('${appTr('schedules.run_done')} · ${appTr('schedules.run_cond_miss')}');
      } else {
        _toast(appTr('schedules.run_done'));
      }
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s056', {'p0': '$e'}));
    }
  }

  Future<void> _deleteTask(Map<String, dynamic> t) async {
    if (!await showDestructiveConfirm(
          context,
          title: context.tr('common.confirm_delete'),
          message: '${t['name'] ?? ''}'.isEmpty
              ? '#${t['id']}'
              : '${t['name']}',
          confirmLabel: context.tr('common.delete'),
        ) ||
        !mounted) {
      return;
    }
    try {
      await context.read<AppState>().api.deleteJson('/api/schedules/${t['id']}');
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s004', {'p0': '$e'}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    if (_loading) {
      return const StudioDelayedSpinner();
    }

    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? _tasks
        : _tasks.where((t) {
            return '${t['name'] ?? ''} ${t['targetId'] ?? ''} ${t['content'] ?? ''}'
                .toLowerCase()
                .contains(q);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Expanded(child: TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: context.tr('app_native.ui.settings_ops.s057'),
                  prefixIcon: Icon(
                    LucideIcons.search,
                    size: 16,
                    color: tokens.mutedForeground,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
                  ),
                  V2Button(
                    key: const ValueKey('schedule-select'),
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: _selected == null
                        ? LucideIcons.listChecks
                        : LucideIcons.x,
                    tooltip: context.tr(
                      _selected == null
                          ? 'common.select'
                          : 'common.exit_selection',
                    ),
                    onPressed: _batchBusy
                        ? null
                        : () => setState(
                              () => _selected = _selected == null ? {} : null,
                            ),
                  ),
                ],
              ),
            ),
            if (_selected != null) _batchBar(context, filtered),
          ],
        ),
        const SizedBox(height: 14),
        StudioGroupedSection(
          title: '${l10n.t('nav.schedules')} (${filtered.length})',
          footer: context.tr('app_native.ui.settings_ops.s058', {'p0': _tzLabel()}),
          children: [
            if (filtered.isEmpty)
              StudioGroupedRow(title: l10n.t('common.empty'))
            else
              for (final t in filtered)
                StudioGroupedRow(
                  title: t['name']?.toString().isNotEmpty == true
                      ? t['name'].toString()
                      : context.tr('app_native.ui.settings_ops.s059', {'p0': '${t['id']}'}),
                  subtitle: _scheduleSubtitle(t),
                  leading: _selected == null
                      ? null
                      : Checkbox(
                          value: _selected!.contains(_taskId(t)),
                          onChanged: (_) => _toggleSelected(t),
                        ),
                  trailing: _selected != null ? null : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.play,
                        tooltip: context.tr('schedules.run_now'),
                        onPressed: () => _runNow(t),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: context.tr('app_native.ui.settings_ops.delete_task'),
                        onPressed: () => _deleteTask(t),
                      ),
                      V2Switch(
                        value: t['enabled'] == true,
                        onChanged: (v) async {
                          try {
                            await context.read<AppState>().api.putJson(
                              '/api/schedules/${t['id']}',
                              body: {'enabled': v},
                            );
                            await _load();
                          } catch (e) {
                            _toast(appTr('app_native.ui.settings_ops.s061', {'p0': '$e'}));
                          }
                        },
                      ),
                    ],
                  ),
                  onTap: () => _selected == null
                      ? _openTaskEditor(context, existing: t)
                      : _toggleSelected(t),
                ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 19, color: tokens.primary),
              title: context.tr('schedules.add'),
              titleColor: tokens.primary,
              showChevron: true,
              onTap: () => _openTaskEditor(context),
            ),
          ],
        ),
      ],
    );
  }
}

String _schedulePlatformLabel(String platform) => switch (platform) {
      'onebot_v11' => 'QQ / OneBot',
      'milky' => 'Milky',
      'qq_official' => appTr('app_native.ui.settings_ops.s027'),
      'discord' => 'Discord',
      'kook' => 'KOOK',
      _ => platform,
    };

class _ScheduleTaskDialog extends StatefulWidget {
  const _ScheduleTaskDialog({required this.existing, required this.adapters});

  final Map<String, dynamic>? existing;
  final List<BotAdapter> adapters;

  @override
  State<_ScheduleTaskDialog> createState() => _ScheduleTaskDialogState();
}

class _ScheduleTaskDialogState extends State<_ScheduleTaskDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _targetIdCtrl;
  late final TextEditingController _cronTimeCtrl;
  late final TextEditingController _intervalCtrl;
  late final TextEditingController _onceDateCtrl;
  late final TextEditingController _contentCtrl;
  late final TextEditingController _conditionCtrl;
  late final TextEditingController _idleDaysCtrl;

  /// `none`, `inactive` (`inactive>=N`) or `custom`, for a condition written
  /// in another form by an earlier version.
  String _condition = 'none';

  String _adapterId = '';
  String _platform = 'onebot_v11';
  String _targetType = 'group';
  String _triggerType = 'daily';
  String _action = 'send';

  /// 开关全局静默作用于整个账号，没有目标会话、内容与条件。
  bool get _silence => _action == 'silence' || _action == 'unsilence';
  bool get _silenceSupported => context.read<AppState>().coreSupports(10);
  final Set<int> _days = <int>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    final t = widget.existing;
    _adapterId = '${t?['adapterId'] ?? ''}';
    _platform = '${t?['platform'] ?? 'onebot_v11'}';
    _targetType = '${t?['targetType'] ?? 'group'}';
    final rawTrigger = '${t?['triggerType'] ?? ''}';
    _triggerType = rawTrigger.isEmpty ? 'daily' : rawTrigger;
    _action = '${t?['action'] ?? 'send'}';
    final rawDays = '${t?['days'] ?? ''}';
    for (final part in rawDays.split(',')) {
      final d = int.tryParse(part.trim());
      if (d != null && d >= 0 && d <= 6) _days.add(d);
    }

    _nameCtrl = TextEditingController(text: '${t?['name'] ?? ''}');
    _targetIdCtrl = TextEditingController(text: '${t?['targetId'] ?? ''}');
    _cronTimeCtrl = TextEditingController(text: '${t?['cronTime'] ?? '09:00'}');
    _intervalCtrl =
        TextEditingController(text: '${t?['intervalMin'] ?? 30}');
    _onceDateCtrl = TextEditingController(text: '${t?['onceDate'] ?? ''}');
    _contentCtrl = TextEditingController(text: '${t?['content'] ?? ''}');
    final condition = '${t?['condition'] ?? ''}'.trim();
    final idle = RegExp(r'^inactive\s*>=\s*(\d+)$', caseSensitive: false)
        .firstMatch(condition);
    _condition = condition.isEmpty
        ? 'none'
        : idle != null
            ? 'inactive'
            : 'custom';
    _conditionCtrl = TextEditingController(text: condition);
    _idleDaysCtrl = TextEditingController(text: idle?.group(1) ?? '7');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _targetIdCtrl.dispose();
    _cronTimeCtrl.dispose();
    _intervalCtrl.dispose();
    _onceDateCtrl.dispose();
    _contentCtrl.dispose();
    _conditionCtrl.dispose();
    _idleDaysCtrl.dispose();
    super.dispose();
  }

  /// A task made before accounts existed names a platform only.
  bool get _legacyAccount =>
      widget.existing != null && '${widget.existing?['adapterId'] ?? ''}'.isEmpty;

  Widget _label(String key, {String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr(key),
              style: TextStyle(
                fontSize: 12.5,
                color: AppTokens.of(context).foreground,
              ),
            ),
            if (hint != null) ...[
              const SizedBox(height: 2),
              Text(
                context.tr(hint),
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: AppTokens.of(context).mutedForeground,
                ),
              ),
            ],
          ],
        ),
      );

  void _submit() {
    if (_adapterId.isEmpty && !_legacyAccount) {
      setState(() => _error = context.tr('schedules.need_account'));
      return;
    }
    if (_silence && !_silenceSupported) {
      setState(() => _error = context.tr('app_native.compat.feature_needs_newer_core'));
      return;
    }
    final needsContent = _action == 'send' || _action == 'command';
    if (!_silence &&
        (_targetIdCtrl.text.trim().isEmpty ||
            (needsContent && _contentCtrl.text.trim().isEmpty))) {
      setState(() => _error = context.tr('schedules.need_fields'));
      return;
    }
    if (_triggerType == 'once' && _onceDateCtrl.text.trim().isEmpty) {
      setState(() => _error = context.tr('schedules.need_once_date'));
      return;
    }
    final idleDays = int.tryParse(_idleDaysCtrl.text.trim()) ?? 7;
    final condition = _silence || _targetType == 'private'
        ? ''
        : switch (_condition) {
            'inactive' => 'inactive>=${idleDays < 1 ? 1 : idleDays}',
            'custom' => _conditionCtrl.text.trim(),
            _ => '',
          };
    final sortedDays = _days.toList()..sort();
    Navigator.of(context).pop({
      'name': _nameCtrl.text.trim(),
      'adapterId': _adapterId,
      'platform': _platform,
      'targetType': _targetType,
      'targetId': _targetIdCtrl.text.trim(),
      'triggerType': _triggerType,
      'cronTime': _cronTimeCtrl.text.trim(),
      'days': _triggerType == 'daily' ? sortedDays.join(',') : '',
      'intervalMin': int.tryParse(_intervalCtrl.text.trim()) ?? 30,
      'onceDate': _onceDateCtrl.text.trim(),
      'action': _action,
      'condition': condition,
      'content': _contentCtrl.text,
      'enabled': widget.existing?['enabled'] ?? true,
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return StudioDialog(
      backgroundColor: tokens.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radius2Xl),
        side: BorderSide(color: tokens.hairline),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.existing == null ? context.tr('schedules.add') : context.tr('schedules.editing'),
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: LucideIcons.x,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SkinDialogBody(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _nameCtrl,
                          decoration: InputDecoration(
                            labelText: context.tr('common.name'),
                            hintText: context.tr('schedules.name_ph'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _label('schedules.account'),
                        V2Select<String>(
                          value: _adapterId,
                          options: [
                            if (_legacyAccount)
                              V2SelectOption(
                                value: '',
                                label: context.tr('schedules.account_legacy', {'platform': _schedulePlatformLabel(_platform)}),
                              )
                            else if (_adapterId.isEmpty)
                              V2SelectOption(value: '', label: context.tr('schedules.account_none')),
                            if (_adapterId.isNotEmpty && !widget.adapters.any((a) => a.id == _adapterId))
                              V2SelectOption(
                                value: _adapterId,
                                label: context.tr('schedules.account_legacy', {'platform': _schedulePlatformLabel(_platform)}),
                              ),
                            for (final a in widget.adapters)
                              V2SelectOption(value: a.id, label: a.name),
                          ],
                          onChanged: (v) => setState(() {
                            _adapterId = v;
                            final matched = widget.adapters.where((a) => a.id == v);
                            if (matched.isNotEmpty) {
                              _platform = matched.first.chatPlatform;
                            }
                          }),
                        ),
                        if (!_silence) ...[
                          const SizedBox(height: 10),
                          _label('schedules.target_type'),
                          V2Select<String>(
                            value: _targetType,
                            options: [
                              V2SelectOption(value: 'group', label: context.tr('common.group')),
                              V2SelectOption(value: 'private', label: context.tr('common.private_chat')),
                            ],
                            onChanged: (v) => setState(() => _targetType = v),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _targetIdCtrl,
                            decoration: InputDecoration(
                              labelText: context.tr('schedules.target_id'),
                              hintText: context.tr('schedules.target_id_ph'),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: V2Select<String>(
                                value: _triggerType,
                                options: [
                                  V2SelectOption(value: 'daily', label: context.tr('schedules.trig_daily')),
                                  V2SelectOption(value: 'interval', label: context.tr('schedules.trig_interval')),
                                  V2SelectOption(value: 'once', label: context.tr('schedules.trig_once')),
                                ],
                                onChanged: (v) => setState(() => _triggerType = v),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: V2Select<String>(
                                value: _action,
                                options: [
                                  V2SelectOption(value: 'send', label: context.tr('common.send_message')),
                                  V2SelectOption(value: 'command', label: context.tr('schedules.action_command')),
                                  V2SelectOption(value: 'leave', label: context.tr('schedules.action_leave')),
                                  V2SelectOption(value: 'silence', label: context.tr('schedules.action_silence')),
                                  V2SelectOption(value: 'unsilence', label: context.tr('schedules.action_unsilence')),
                                  if (_action == 'lua')
                                    V2SelectOption(value: 'lua', label: context.tr('schedules.action_lua')),
                                ],
                                onChanged: (v) => setState(() => _action = v),
                              ),
                            ),
                          ],
                        ),
                        if (_silence) ...[
                          const SizedBox(height: 6),
                          Text(
                            context.tr(_silenceSupported
                                ? 'schedules.silence_hint'
                                : 'app_native.compat.feature_needs_newer_core'),
                            style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
                          ),
                        ],
                        const SizedBox(height: 10),
                        if (_triggerType == 'interval')
                          TextField(
                            controller: _intervalCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(labelText: '${context.tr('schedules.interval_label')} (${context.tr('schedules.interval_unit')})'),
                          )
                        else ...[
                          TextField(
                            controller: _cronTimeCtrl,
                            decoration: InputDecoration(
                              labelText: context.tr('schedules.time'),
                              hintText: '09:00',
                            ),
                          ),
                          if (_triggerType == 'daily') ...[
                            const SizedBox(height: 10),
                            Text(
                              _days.isEmpty
                                  ? '${context.tr('schedules.days')} ${context.tr('schedules.everyday')}'
                                  : context.tr('schedules.days'),
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.mutedForeground,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (var d = 0; d < 7; d++)
                                  FilterChip(
                                    label: Text(context.tr('schedules.week_short').split(',')[d]),
                                    selected: _days.contains(d),
                                    onSelected: (sel) => setState(() {
                                      if (sel) {
                                        _days.add(d);
                                      } else {
                                        _days.remove(d);
                                      }
                                    }),
                                  ),
                              ],
                            ),
                          ],
                          if (_triggerType == 'once') ...[
                            const SizedBox(height: 10),
                            TextField(
                              controller: _onceDateCtrl,
                              decoration: InputDecoration(
                                labelText: context.tr('schedules.once_date'),
                                hintText: '2026-12-01',
                              ),
                            ),
                          ],
                        ],
                        if (_action != 'leave' && !_silence) ...[
                          const SizedBox(height: 10),
                          TextField(
                            controller: _contentCtrl,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: _action == 'command' ? context.tr('schedules.plugin_command') : context.tr('schedules.content'),
                              hintText: _action == 'command' ? context.tr('schedules.plugin_command_placeholder') : context.tr('schedules.content_placeholder'),
                              helperText: _action == 'command' ? context.tr('schedules.plugin_command_hint') : null,
                              helperMaxLines: 4,
                            ),
                          ),
                        ],
                        if (_targetType == 'group' && !_silence) ...[
                          const SizedBox(height: 10),
                          _label('schedules.condition', hint: 'schedules.condition_hint'),
                          V2Select<String>(
                            value: _condition,
                            options: [
                              V2SelectOption(value: 'none', label: context.tr('schedules.cond_none')),
                              V2SelectOption(value: 'inactive', label: context.tr('schedules.cond_inactive')),
                              if (_condition == 'custom')
                                V2SelectOption(value: 'custom', label: context.tr('schedules.cond_custom')),
                            ],
                            onChanged: (v) => setState(() => _condition = v),
                          ),
                          if (_condition == 'inactive') ...[
                            const SizedBox(height: 10),
                            TextField(
                              controller: _idleDaysCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: context.tr('schedules.cond_inactive'),
                                suffixText: context.tr('schedules.cond_days_suffix'),
                              ),
                            ),
                          ],
                          if (_condition == 'custom') ...[
                            const SizedBox(height: 10),
                            TextField(
                              controller: _conditionCtrl,
                              decoration: InputDecoration(
                                labelText: context.tr('schedules.cond_custom'),
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12.5, color: tokens.destructive),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.md,
                    label: context.tr('common.cancel'),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.md,
                    label: context.tr('common.save'),
                    onPressed: _submit,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Backup & Restore (`/api/backup/*` + `/api/legacy/import`):
/// Full BackupSelection, complete AutoBackupConfig preservation,
/// Download / Restore Stored / Upload Restore `.zip`, and Legacy Dice! V2 migration!
class BackupSettingsView extends StatefulWidget {
  const BackupSettingsView({super.key});

  @override
  State<BackupSettingsView> createState() => _BackupSettingsViewState();
}

class _BackupSettingsViewState extends State<BackupSettingsView> {
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  bool _loading = true;
  bool _hasLoaded = false;
  final LoadTracker _loads = LoadTracker();
  bool _busy = false;
  List<Map<String, dynamic>> _backups = const [];

  // Full AutoBackupConfig (kept cleanly separate from one-off manual backup scope!)
  bool _autoEnabled = false;
  String _schedule = 'daily'; // daily | interval
  int _intervalHours = 24;
  String _dailyTime = '03:00';
  int _keepDays = 7;
  bool _openopqAvailable = false;
  Map<String, bool> _autoSelection = _defaultSelection();
  Map<String, bool> _manualSelection = _allSelection();
  LegacyTextReport? _upgradeReport;

  /// Everything a backup can hold, grouped as the WebUI groups it.
  static const _selectionGroups = {
    'group_data': ['config', 'coreDatabase', 'openopq', 'characterCards', 'chatHistory'],
    'group_logs': ['gameLogs', 'runtimeLogs', 'auditLogs'],
    'group_resources': [
      'decks', 'rules', 'help', 'cardTemplates', 'jsPlugins', 'luaMods', //
    ],
    'group_media': [
      'uploadedAssets', 'resourceImages', 'gameLogImages', 'chatMedia', //
    ],
  };

  static Iterable<String> get _selectionKeys =>
      _selectionGroups.values.expand((keys) => keys);

  bool _isVisible(String key) => key != 'openopq' || _openopqAvailable;

  Iterable<String> get _visibleKeys => _selectionKeys.where(_isVisible);

  int _selectedCount(Map<String, bool> selection) =>
      _visibleKeys.where((key) => selection[key] == true).length;

  /// What the core backs up automatically unless told otherwise.
  static Map<String, bool> _defaultSelection() => {
        for (final k in _selectionKeys)
          k: k != 'openopq' &&
              k != 'runtimeLogs' &&
              k != 'auditLogs' &&
              !_selectionGroups['group_media']!.contains(k),
      };

  static Map<String, bool> _allSelection() => {
        for (final k in _selectionKeys) k: true,
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _rev.dispose();
    super.dispose();
  }

  void _bump([VoidCallback? fn]) {
    if (!mounted) return;
    setState(fn ?? () {});
    _rev.value++;
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    if (!_hasLoaded) setState(() => _loading = true);
    _loads.reset();
    try {
      final res = await Future.wait<dynamic>([
        _loads.track('/api/backup/list', app.api.getJson('/api/backup/list'), const []),
        _loads.track('/api/backup/config', app.api.getJson('/api/backup/config'), const {}),
        app.api
            .getJson('/api/legacy/texts/upgrade-report')
            .catchError((_) => null),
      ]);
      if (!mounted) return;
      final raw = res[0];
      final list = raw is List
          ? raw
          : (raw is Map && raw['items'] is List ? raw['items'] as List : const []);
      final cfg = res[1] is Map ? res[1] as Map : const {};
      final rawSel = cfg['selection'] is Map ? cfg['selection'] as Map : null;
      final nextSel = _defaultSelection();
      if (rawSel != null) {
        for (final k in _selectionKeys) {
          if (rawSel.containsKey(k)) nextSel[k] = rawSel[k] == true;
        }
      }
      _bump(() {
        _backups = list.whereType<Map<String, dynamic>>().toList();
        _autoEnabled = cfg['enabled'] == true;
        _schedule = (cfg['schedule'] ?? 'daily').toString();
        _intervalHours = (cfg['intervalHours'] as num?)?.toInt() ?? 24;
        _dailyTime = (cfg['dailyTime'] ?? '03:00').toString();
        _keepDays = (cfg['keepDays'] as num?)?.toInt() ?? 7;
        _openopqAvailable = cfg['openopqAvailable'] == true;
        _autoSelection = nextSel;
        _upgradeReport = LegacyTextReport.read(res[2]);
        _loading = false;
        _hasLoaded = true;
      });
    } catch (_) {
      _loads.failAll();
      if (mounted) {
        _bump(() {
          _loading = false;
          _hasLoaded = true;
        });
      }
    }
  }

  Future<void> _saveAutoConfig() async {
    if (refuseUnreadSave(context, _loads, '/api/backup/config')) {
      _load();
      return;
    }
    final app = context.read<AppState>();
    try {
      await app.api.postJson('/api/backup/config', body: {
        'enabled': _autoEnabled,
        'schedule': _schedule,
        'intervalHours': _intervalHours,
        'dailyTime': _dailyTime,
        'keepDays': _keepDays,
        'selection': _autoSelection,
      });
    } catch (e) {
      _toast('${appTr('backup.ui_auto_save_failed')} · $e');
      // Show what is still in effect instead of the refused change.
      await _load();
    }
  }

  Future<bool> _createBackupWithSelection(Map<String, bool> selection) async {
    if (_selectedCount(selection) == 0) {
      _toast(context.tr('app_native.ui.settings_ops.s091'));
      return false;
    }
    final app = context.read<AppState>();
    _bump(() => _busy = true);
    try {
      await app.api
          .postJson('/api/backup/create', body: {'selection': selection});
      await _load();
      _toast(appTr('backup.ui_saved_to_server'));
      return true;
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s093', {'p0': '$e'}));
      return false;
    } finally {
      if (mounted) _bump(() => _busy = false);
    }
  }

  Future<void> _downloadBackup(Map<String, dynamic> b) async {
    final name = b['name']?.toString();
    if (name == null) return;
    final auto = b['automatic'] == true ? '1' : '0';
    try {
      final bytes = await context.read<AppState>().api.getBytes(
            '/api/backup/download?name=${Uri.encodeQueryComponent(name)}&automatic=$auto',
          );
      if (mounted) {
        await saveDownloadedBytes(context, filename: name, bytes: bytes);
      }
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s094', {'p0': '$e'}));
    }
  }

  /// The core reports when a backup was made in Unix seconds.
  static String _createdAt(dynamic seconds) =>
      CoreTime.format(seconds, CoreTimeStyle.minute);

  Future<bool> _confirmRestore(String message) => showConfirmDialog(
        context,
        title: context.tr('backup.backup_restore_title'),
        message: '$message\n${context.tr('mcp.restore_backup_hint')}',
        confirmLabel: context.tr('backup.ui_restore'),
        destructive: true,
      );

  Future<void> _deleteBackup(Map<String, dynamic> b) async {
    final name = b['name']?.toString();
    if (name == null) return;
    if (!await showDestructiveConfirm(
          context,
          title: context.tr('common.confirm_delete'),
          message: context.tr('backup.ui_delete_confirm', {'name': name}),
          confirmLabel: context.tr('common.delete'),
        ) ||
        !mounted) {
      return;
    }
    final auto = b['automatic'] == true ? '1' : '0';
    try {
      await context.read<AppState>().api.deleteJson(
            '/api/backup/${Uri.encodeComponent(name)}?automatic=$auto',
          );
    } catch (e) {
      _toast('${appTr('backup.ui_delete_failed')} · $e');
    }
    await _load();
  }

  Future<void> _restoreStored(Map<String, dynamic> b) async {
    final name = b['name']?.toString();
    if (name == null) return;
    if (!await _confirmRestore(
          context.tr('backup.ui_restore_stored_confirm', {'name': name}),
        ) ||
        !mounted) {
      return;
    }
    _bump(() => _busy = true);
    try {
      await context.read<AppState>().api.postJson(
        '/api/backup/restore-stored',
        body: {'name': name, 'automatic': b['automatic'] == true},
      );
      _toast(appTr('backup.ui_restore_staged_desc'));
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s099', {'p0': '$e'}));
    } finally {
      if (mounted) _bump(() => _busy = false);
    }
  }

  Future<void> _uploadRestoreZip() async {
    final picked = await pickLocalFile(
      context,
      title: context.tr('app_native.ui.settings_ops.s100'),
      extensions: const ['zip'],
    );
    if (picked == null || !mounted) return;
    if (!await _confirmRestore(context.tr('backup.restore_confirm')) ||
        !mounted) {
      return;
    }
    _bump(() => _busy = true);
    try {
      await context.read<AppState>().api.postBytes(
            '/api/backup/restore',
            picked.bytes,
            contentType: 'application/zip',
          );
      _toast(appTr('backup.ui_restore_staged_desc'));
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s102', {'p0': '$e'}));
    } finally {
      if (mounted) _bump(() => _busy = false);
    }
  }

  List<Widget> _selectionSections(
    BuildContext context,
    Map<String, bool> selection,
    String note,
    ValueChanged<Map<String, bool>> onChanged,
  ) =>
      [
        for (final MapEntry(key: group, value: keys)
            in _selectionGroups.entries) ...[
          StudioGroupedSection(
            title: context.tr('backup.$group'),
            footer: group == _selectionGroups.keys.last
                ? context.tr(note)
                : null,
            children: [
              for (final k in keys.where(_isVisible))
                StudioGroupedRow(
                  title: context.tr('backup.sel_$k'),
                  subtitle: context.tr('backup.sel_${k}_desc'),
                  trailing: V2Switch(
                    key: ValueKey('backup-$k'),
                    value: selection[k] == true,
                    onChanged: (v) => onChanged({...selection, k: v}),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ];

  void _openAutoSelectionPage(BuildContext ctx) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: context.tr('feature_help.backup_selection'),
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    label: context.tr('app_native.ui.settings_ops.s104'),
                    onPressed: () async {
                      _bump(() => _autoSelection = {
                            ..._autoSelection,
                            for (final key in _visibleKeys) key: true,
                          });
                      await _saveAutoConfig();
                    },
                  ),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    label: context.tr('app_native.ui.settings_ops.s106'),
                    onPressed: () async {
                      _bump(() => _autoSelection = _defaultSelection());
                      await _saveAutoConfig();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ..._selectionSections(
                c,
                _autoSelection,
                'feature_help.backup_auto_selection',
                (next) async {
                  _bump(() => _autoSelection = next);
                  await _saveAutoConfig();
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _openManualBackupPicker(BuildContext ctx) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) {
      _createBackupWithSelection(_manualSelection);
      return;
    }
    nav.pushPage(
      title: context.tr('backup.ui_backup_now'),
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final count = _selectedCount(_manualSelection);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    label: context.tr('app_native.ui.settings_ops.s104'),
                    onPressed: () =>
                        _bump(() => _manualSelection = _allSelection()),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    label: context.tr('app_native.ui.settings_ops.s110'),
                    onPressed: () => _bump(
                      () => _manualSelection =
                          Map<String, bool>.from(_autoSelection),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ..._selectionSections(
                c,
                _manualSelection,
                'feature_help.backup_selection_note',
                (next) => _bump(() => _manualSelection = next),
              ),
              V2Button(
                fullWidth: true,
                size: V2ButtonSize.md,
                icon: LucideIcons.archive,
                label: _busy ? context.tr('app_native.ui.settings_ops.s113') : context.tr('app_native.ui.settings_ops.s114', {'p0': '$count'}),
                onPressed: _busy || count == 0
                    ? null
                    : () async {
                        final ok =
                            await _createBackupWithSelection(_manualSelection);
                        if (ok && mounted) {
                          nav.popPage();
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  /// One automatic-backup setting. With a [max] it is a whole number from 1,
  /// otherwise a time of day.
  Widget _autoValueRow(
    StudioSettingsNavScope? nav, {
    required IconData icon,
    required String label,
    required String value,
    int? max,
    required ValueChanged<String> onSave,
  }) =>
      StudioGroupedRow(
        key: ValueKey(label),
        leading: Icon(
          icon,
          size: 19,
          color: AppTokens.of(context).foreground.withValues(alpha: 0.82),
        ),
        title: context.tr(label),
        value: value,
        valueMono: true,
        showChevron: true,
        onTap: () => nav?.openFormEditor(
          context,
          title: context.tr(label),
          saveLabel: context.tr('common.save'),
          fields: [
            StudioFormFieldSpec(
              key: 'value',
              label: context.tr(label),
              initialValue: value,
              keyboardType:
                  max == null ? TextInputType.datetime : TextInputType.number,
              monospace: true,
            ),
          ],
          validator: (v) {
            final text = v['value']!.trim();
            if (max == null) {
              return RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(text)
                  ? null
                  : 'HH:MM';
            }
            final n = int.tryParse(text);
            return n == null || n < 1 || n > max ? '1–$max' : null;
          },
          onSave: (v) async {
            _bump(() => onSave(v['value']!.trim()));
            await _saveAutoConfig();
          },
        ),
      );

  void _openLegacyImportPage(BuildContext ctx) {
    StudioSettingsNavScope.maybeOf(ctx)?.pushPage(
      title: context.tr('backup.legacy_title'),
      builder: (_) => LegacyImportPage(onImported: _load),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final nav = StudioSettingsNavScope.maybeOf(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    if (_loading) {
      return const StudioDelayedSpinner();
    }

    final autoCount = _selectedCount(_autoSelection);
    final manualCount = _selectedCount(_manualSelection);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loads.hasFailures) LoadFailureBanner(onRetry: _load),
        StudioGroupedSection(
          title: context.tr('backup.backup_restore_title'),
          footer: context.tr('backup.restore_warning'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.archive, size: 19, color: tokens.primary),
              title: _busy ? context.tr('app_native.ui.settings_ops.s121') : context.tr('backup.ui_backup_now'),
              value: context.tr('app_native.ui.settings_ops.s122', {'p0': '$manualCount', 'p1': '${_visibleKeys.length}'}),
              titleColor: tokens.primary,
              showChevron: true,
              onTap: _busy ? null : () => _openManualBackupPicker(context),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.upload, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_ops.s123'),
              showChevron: true,
              onTap: _busy ? null : _uploadRestoreZip,
            ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: context.tr('feature_help.backup_auto'),
          footer: context.tr('feature_help.backup_retention_note'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.clock, size: 19, color: iconInk),
              title: context.tr('backup.ui_auto_enable'),
              trailing: V2Switch(
                value: _autoEnabled,
                onChanged: (v) async {
                  _bump(() => _autoEnabled = v);
                  await _saveAutoConfig();
                },
              ),
            ),
            StudioGroupedRow(
              key: const ValueKey('backup-schedule'),
              leading: Icon(LucideIcons.calendarClock, size: 19, color: iconInk),
              title: context.tr('backup.ui_schedule'),
              value: context.tr('backup.ui_schedule_$_schedule'),
              showChevron: true,
              onTap: () => nav?.pushPage(
                title: context.tr('backup.ui_schedule'),
                builder: (_) => StudioSettingsChoicePage<String>(
                  selectedValue: _schedule,
                  options: [
                    for (final mode in const ['interval', 'daily'])
                      StudioChoiceOption(
                        value: mode,
                        label: context.tr('backup.ui_schedule_$mode'),
                      ),
                  ],
                  onSelected: (mode) async {
                    _bump(() => _schedule = mode);
                    await _saveAutoConfig();
                  },
                ),
              ),
            ),
            if (_schedule == 'interval')
              _autoValueRow(
                nav,
                icon: LucideIcons.timer,
                label: 'backup.ui_interval_hours',
                value: '$_intervalHours',
                max: 720,
                onSave: (v) => _intervalHours = int.parse(v),
              )
            else
              _autoValueRow(
                nav,
                icon: LucideIcons.timer,
                label: 'backup.ui_daily_time',
                value: _dailyTime,
                onSave: (v) => _dailyTime = v,
              ),
            _autoValueRow(
              nav,
              icon: LucideIcons.calendarDays,
              label: 'backup.ui_keep_days',
              value: '$_keepDays',
              max: 3650,
              onSave: (v) => _keepDays = int.parse(v),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.listChecks, size: 19, color: iconInk),
              title: context.tr('feature_help.backup_selection'),
              value: context.tr('app_native.ui.settings_ops.s134', {'p0': '$autoCount', 'p1': '${_visibleKeys.length}'}),
              showChevron: true,
              onTap: () => _openAutoSelectionPage(context),
            ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: '${context.tr('feature_help.backup_archives')} (${_backups.length})',
          children: [
            if (_backups.isEmpty)
              StudioGroupedRow(title: context.tr('backup.ui_no_archives'))
            else
              for (final b in _backups)
                StudioGroupedRow(
                  title: b['name']?.toString() ?? 'backup.zip',
                  subtitle:
                      '${b['automatic'] == true ? context.tr('backup.ui_source_auto') : context.tr('backup.ui_source_manual')} · ${formatByteSize(b['size'] as num?)} · ${_createdAt(b['createdAt'])}',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.download,
                        tooltip: context.tr('backup.ui_download'),
                        onPressed: _busy ? null : () => _downloadBackup(b),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.rotateCcw,
                        tooltip: context.tr('backup.ui_restore'),
                        onPressed: _busy ? null : () => _restoreStored(b),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: context.tr('app_native.ui.settings_ops.delete_backup'),
                        onPressed: _busy ? null : () => _deleteBackup(b),
                      ),
                    ],
                  ),
                ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: context.tr('backup.legacy_title'),
          footer: context.tr('backup.legacy_desc'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.folderInput, size: 19, color: iconInk),
              title: context.tr('backup.legacy_title'),
              showChevron: true,
              onTap: () => _openLegacyImportPage(context),
            ),
            if (_upgradeReport case final report?)
              StudioGroupedRow(
                key: const ValueKey('legacy-upgrade-report'),
                leading:
                    Icon(LucideIcons.fileText, size: 19, color: iconInk),
                title: context.tr('legacy_text.upgrade_title'),
                showChevron: true,
                onTap: () => nav?.pushPage(
                  title: context.tr('legacy_text.upgrade_title'),
                  builder: (_) => LegacyTextReportView(
                    report: report,
                    filename: 'legacy-text-upgrade-report.json',
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
