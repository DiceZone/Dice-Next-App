import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../utils/load_tracker.dart';
import '../utils/local_file_io.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/load_failure_banner.dart';
import '../widgets/v2_ui.dart';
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
      return 'Webhook (${ch['profile'] ?? 'generic'}) · ${ch['url'] ?? ''}';
    }
    final isGroup = ch['is_group'] != false;
    return '${isGroup ? context.tr('app_native.ui.settings_ops.f01') : context.tr('app_native.ui.settings_ops.f02')} · ${ch['platform'] ?? ''} · ${ch['chat_id'] ?? w['target'] ?? ''}';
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
      title: context.tr('app_native.ui.settings_ops.s014'),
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
    try {
      await context.read<AppState>().api.postJson(
            '/api/system/notice/windows/${Uri.encodeComponent(id)}/test',
            body: const {},
          );
      _toast(appTr('app_native.ui.settings_ops.s005'));
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s006', {'p0': '$e'}));
    }
  }

  void _openAuditSubPage(BuildContext ctx) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    _loadSystemAudit();
    nav.pushPage(
      title: context.tr('app_native.ui.settings_ops.s007'),
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          if (_loadingAudit) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          return StudioGroupedSection(
            title: context.tr('app_native.ui.settings_ops.s008', {'p0': '${_auditItems.length}'}),
            children: [
              if (_auditItems.isEmpty)
                StudioGroupedRow(title: context.tr('app_native.ui.settings_ops.s009'))
              else
                for (final it in _auditItems)
                  StudioGroupedRow(
                    title: '${it['op'] ?? it['action'] ?? it['event'] ?? context.tr('app_native.ui.settings_ops.f03')}',
                    subtitle:
                        '${it['detail'] ?? it['message'] ?? ''} ${it['created_at'] ?? it['time'] ?? ''}'
                            .trim(),
                    trailing: it['level'] != null
                        ? V2Badge(
                            label: '${it['level']}',
                            variant: V2BadgeVariant.neutral,
                          )
                        : null,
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
              StudioGroupedRow(title: l10n.t('common.none'))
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
                        tooltip: context.tr('app_native.ui.settings_ops.s013'),
                        onPressed: () => _testWindow(w),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: context.tr('app_native.ui.settings_ops.s014'),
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
              title: context.tr('app_native.ui.settings_ops.s016'),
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
  late final TextEditingController _webhookUrlCtrl;
  late final TextEditingController _webhookBodyCtrl;
  late final TextEditingController _webhookHeadersCtrl;

  String _kind = 'chat';
  String _platform = 'onebot_v11';
  bool _isGroup = true;
  String _webhookProfile = 'generic';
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
    _webhookProfile = (ch['profile'] ?? 'generic').toString();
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
    _webhookUrlCtrl = TextEditingController(text: '${ch['url'] ?? ''}');
    _webhookBodyCtrl = TextEditingController(
      text: ch['body_template'] != null
          ? const JsonEncoder.withIndent('  ').convert(ch['body_template'])
          : '',
    );
    _webhookHeadersCtrl = TextEditingController(
      text: ch['headers'] is Map && (ch['headers'] as Map).isNotEmpty
          ? const JsonEncoder.withIndent('  ').convert(ch['headers'])
          : '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _chatIdCtrl.dispose();
    _targetQueryCtrl.dispose();
    _emailCtrl.dispose();
    _webhookUrlCtrl.dispose();
    _webhookBodyCtrl.dispose();
    _webhookHeadersCtrl.dispose();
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

  void _submit() {
    Map<String, dynamic>? bodyTpl;
    Map<String, dynamic>? headersMap;
    if (_kind == 'smtp') {
      final to = _emailCtrl.text.trim();
      if (!to.contains('@')) {
        setState(() => _error = context.tr('app_native.ui.settings_ops.s018'));
        return;
      }
    } else if (_kind == 'webhook') {
      final url = _webhookUrlCtrl.text.trim();
      if (!url.startsWith('http://') && !url.startsWith('https://')) {
        setState(() => _error = context.tr('app_native.ui.settings_ops.s019'));
        return;
      }
      if (_webhookProfile == 'custom' && _webhookBodyCtrl.text.trim().isNotEmpty) {
        try {
          final parsed = jsonDecode(_webhookBodyCtrl.text.trim());
          if (parsed is Map<String, dynamic>) {
            bodyTpl = parsed;
          } else {
            setState(() => _error = context.tr('app_native.ui.settings_ops.s020'));
            return;
          }
        } catch (_) {
          setState(() => _error = context.tr('app_native.ui.settings_ops.s020'));
          return;
        }
      }
      if (_webhookHeadersCtrl.text.trim().isNotEmpty) {
        try {
          final parsed = jsonDecode(_webhookHeadersCtrl.text.trim());
          if (parsed is Map<String, dynamic>) {
            headersMap = parsed;
          } else {
            setState(() => _error = context.tr('app_native.ui.settings_ops.s020'));
            return;
          }
        } catch (_) {
          setState(() => _error = context.tr('app_native.ui.settings_ops.s020'));
          return;
        }
      }
    } else {
      final cid = _chatIdCtrl.text.trim();
      if (cid.isEmpty) {
        setState(() => _error = context.tr('app_native.ui.settings_ops.s021'));
        return;
      }
      final isCreate = widget.existing == null;
      final platAccounts = _accountsForPlatform(_platform);
      if (isCreate && _senderAdapterIds.isEmpty && platAccounts.isNotEmpty) {
        _senderAdapterIds = ['${platAccounts.first['id']}'];
      }
      if ((isCreate || _senderModified) && _senderAdapterIds.isEmpty) {
        setState(() => _error = context.tr('app_native.notice_cfg.select_sender_required'));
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
      webhookUrl: _webhookUrlCtrl.text,
      webhookProfile: _webhookProfile,
      webhookBodyTemplate: bodyTpl,
      webhookHeaders: headersMap,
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

    return Dialog(
      backgroundColor: tokens.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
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
                          ? context.tr('app_native.ui.settings_ops.s016')
                          : context.tr('app_native.ui.settings_ops.s022'),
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
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _nameCtrl,
                        decoration: InputDecoration(
                          labelText: context.tr('app_native.ui.settings_ops.s023'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        context.tr('app_native.ui.settings_ops.s024'),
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
                            ('smtp', context.tr('app_native.ui.settings_ops.s026')),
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
                                            child: Text(
                                              '${t['display_name'] ?? t['name'] ?? t['chat_id']} (${t['chat_id']})',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: tokens.foreground,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          Text(
                                            '${t['platform'] ?? ''}',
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
                          context.tr('app_native.notice_cfg.sender_accounts'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: tokens.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (platAccounts.isEmpty)
                          Text(
                            context.tr('common.none'),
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
                            labelText: context.tr('app_native.ui.settings_ops.s032'),
                            hintText: 'admin@example.com',
                          ),
                        ),
                      ] else ...[
                        V2Select<String>(
                          value: _webhookProfile,
                          options: [
                            V2SelectOption(value: 'generic', label: context.tr('app_native.ui.settings_ops.s033')),
                            V2SelectOption(value: 'wecom', label: context.tr('app_native.ui.settings_ops.s034')),
                            V2SelectOption(value: 'dingtalk', label: context.tr('app_native.ui.settings_ops.s035')),
                            V2SelectOption(value: 'feishu', label: context.tr('app_native.ui.settings_ops.s036')),
                            V2SelectOption(value: 'custom', label: context.tr('app_native.ui.settings_ops.s037')),
                          ],
                          onChanged: (v) => setState(() => _webhookProfile = v),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _webhookUrlCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Webhook URL',
                            hintText: 'https://...',
                          ),
                        ),
                        if (_webhookProfile == 'custom') ...[
                          const SizedBox(height: 10),
                          TextField(
                            controller: _webhookBodyCtrl,
                            maxLines: 4,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontFamily: 'monospace',
                            ),
                            decoration: InputDecoration(
                              labelText: context.tr('app_native.ui.settings_ops.s038'),
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 14),
                      // Multi-subscription policies header
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${context.tr('app_native.ui.settings_ops.s039')} (${_subscriptions.length})',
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
                          borderRadius: BorderRadius.circular(10),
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
                                V2SelectOption(value: 'all', label: context.tr('common.all')),
                                V2SelectOption(value: 'platforms', label: context.tr('app_native.notice_cfg.source_platforms')),
                                V2SelectOption(value: 'accounts', label: context.tr('app_native.notice_cfg.source_accounts')),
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
                                  title: Text(plat, style: const TextStyle(fontSize: 12.5)),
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
                                context.tr('app_native.notice_cfg.include_system'),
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
                                V2SelectOption(value: 'levels', label: context.tr('app_native.notice_cfg.sub_levels')),
                                V2SelectOption(value: 'events', label: context.tr('app_native.notice_cfg.sub_events')),
                              ],
                              onChanged: (v) => _updatePolicy(policyIdx, (p) {
                                p['subscription'] = v;
                              }),
                            ),
                            if (subMode == 'levels') ...[
                              for (final (bit, label) in [
                                (1, context.tr('app_native.ui.settings_ops.s040')),
                                (2, context.tr('app_native.ui.settings_ops.s041')),
                                (4, context.tr('app_native.ui.settings_ops.s042')),
                                (8, context.tr('app_native.ui.settings_ops.s043')),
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
                                    '${ev['op']}',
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
                    label: context.tr('app_native.ui.settings_ops.s044'),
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
      'interval' => context.tr('app_native.ui.settings_ops.s045', {'p0': '${t['intervalMin'] ?? 30}'}),
      'once' => context.tr('app_native.ui.settings_ops.s046', {'p0': '${t['onceDate'] ?? ''}', 'p1': '${t['cronTime'] ?? ''}'}).trim(),
      _ => context.tr('app_native.ui.settings_ops.s047', {'p0': '${t['cronTime'] ?? '09:00'}'}),
    };
    final act = switch (t['action']?.toString()) {
      'command' => context.tr('app_native.ui.settings_ops.s048'),
      'leave' => context.tr('app_native.ui.settings_ops.s049'),
      _ => context.tr('schedules.action_send'),
    };
    return '$when · $act · ${t['targetType'] ?? 'group'}:${t['targetId'] ?? ''}';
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
        builder: (ctx) => AlertDialog(
          title: Text(context.tr('app_native.ui.settings_ops.s051')),
          content: Text(context.tr('app_native.ui.settings_ops.s052', {'p0': '${t['name'] ?? t['id']}'})),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.tr('app_native.ui.settings_ops.s044')),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.tr('app_native.ui.settings_ops.s053')),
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
        _toast(appTr('app_native.ui.settings_ops.s054'));
      } else {
        _toast(appTr('app_native.ui.settings_ops.s055'));
      }
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s056', {'p0': '$e'}));
    }
  }

  Future<void> _deleteTask(Map<String, dynamic> t) async {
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
              child: TextField(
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
          ],
        ),
        const SizedBox(height: 14),
        StudioGroupedSection(
          title: '${l10n.t('nav.schedules')} (${filtered.length})',
          footer: context.tr('app_native.ui.settings_ops.s058', {'p0': _tzLabel()}),
          children: [
            if (filtered.isEmpty)
              StudioGroupedRow(title: l10n.t('common.none'))
            else
              for (final t in filtered)
                StudioGroupedRow(
                  title: t['name']?.toString().isNotEmpty == true
                      ? t['name'].toString()
                      : context.tr('app_native.ui.settings_ops.s059', {'p0': '${t['id']}'}),
                  subtitle: _scheduleSubtitle(t),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.play,
                        tooltip: context.tr('app_native.ui.settings_ops.s060'),
                        onPressed: () => _runNow(t),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: context.tr('common.delete'),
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
                  onTap: () => _openTaskEditor(context, existing: t),
                ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 19, color: tokens.primary),
              title: context.tr('app_native.ui.settings_ops.s062'),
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

  String _adapterId = '';
  String _platform = 'onebot_v11';
  String _targetType = 'group';
  String _triggerType = 'daily';
  String _action = 'send';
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
    _conditionCtrl = TextEditingController(text: '${t?['condition'] ?? ''}');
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
    super.dispose();
  }

  void _submit() {
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _error = context.tr('app_native.ui.settings_ops.s063'));
      return;
    }
    if (_targetIdCtrl.text.trim().isEmpty) {
      setState(() => _error = context.tr('app_native.ui.settings_ops.s021'));
      return;
    }
    final sortedDays = _days.toList()..sort();
    Navigator.of(context).pop({
      'name': _nameCtrl.text.trim(),
      'adapterId': _adapterId,
      'platform': _platform,
      'targetType': _targetType,
      'targetId': _targetIdCtrl.text.trim(),
      'triggerType': _triggerType,
      'cronTime': _cronTimeCtrl.text.trim(),
      'days': sortedDays.join(','),
      'intervalMin': int.tryParse(_intervalCtrl.text.trim()) ?? 30,
      'onceDate': _onceDateCtrl.text.trim(),
      'action': _action,
      'condition': _conditionCtrl.text.trim(),
      'content': _contentCtrl.text,
      'enabled': widget.existing?['enabled'] ?? true,
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Dialog(
      backgroundColor: tokens.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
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
                      widget.existing == null ? context.tr('app_native.ui.settings_ops.s062') : context.tr('app_native.ui.settings_ops.s064'),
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
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _nameCtrl,
                        decoration: InputDecoration(labelText: context.tr('app_native.ui.settings_ops.s065')),
                      ),
                      const SizedBox(height: 10),
                      if (widget.adapters.isNotEmpty) ...[
                        V2Select<String>(
                          value: widget.adapters.any((a) => a.id == _adapterId)
                              ? _adapterId
                              : '',
                          options: [
                            V2SelectOption(value: '', label: context.tr('app_native.ui.settings_ops.s066')),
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
                        const SizedBox(height: 10),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: V2Select<String>(
                              value: _platform,
                              options: [
                                V2SelectOption(value: 'onebot_v11', label: 'QQ / OneBot'),
                                V2SelectOption(value: 'milky', label: 'Milky'),
                                V2SelectOption(value: 'qq_official', label: context.tr('app_native.ui.settings_ops.s027')),
                                V2SelectOption(value: 'discord', label: 'Discord'),
                                V2SelectOption(value: 'kook', label: 'KOOK'),
                                V2SelectOption(value: 'openopq', label: context.tr('app_native.ui.settings_ops.s067')),
                              ],
                              onChanged: (v) => setState(() => _platform = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: V2Select<String>(
                              value: _targetType,
                              options: [
                                V2SelectOption(value: 'group', label: context.tr('playground.group')),
                                V2SelectOption(value: 'private', label: context.tr('playground.private')),
                              ],
                              onChanged: (v) => setState(() => _targetType = v),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _targetIdCtrl,
                        decoration: InputDecoration(
                          labelText: _targetType == 'group' ? context.tr('app_native.ui.settings_ops.s030') : context.tr('app_native.ui.settings_ops.s031'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: V2Select<String>(
                              value: _triggerType,
                              options: [
                                V2SelectOption(value: 'daily', label: context.tr('backup.ui_schedule_daily')),
                                V2SelectOption(value: 'interval', label: context.tr('app_native.ui.settings_ops.s068')),
                                V2SelectOption(value: 'once', label: context.tr('app_native.ui.settings_ops.s069')),
                              ],
                              onChanged: (v) => setState(() => _triggerType = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: V2Select<String>(
                              value: _action,
                              options: [
                                V2SelectOption(value: 'send', label: context.tr('schedules.action_send')),
                                V2SelectOption(value: 'command', label: context.tr('app_native.ui.settings_ops.s048')),
                                V2SelectOption(value: 'leave', label: context.tr('app_native.ui.settings_ops.s049')),
                                const V2SelectOption(value: 'lua', label: 'Lua'),
                              ],
                              onChanged: (v) => setState(() => _action = v),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_triggerType == 'interval')
                        TextField(
                          controller: _intervalCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: context.tr('app_native.ui.settings_ops.s070')),
                        )
                      else ...[
                        TextField(
                          controller: _cronTimeCtrl,
                          decoration: InputDecoration(
                            labelText: context.tr('app_native.ui.settings_ops.s071'),
                            hintText: '09:00',
                          ),
                        ),
                        if (_triggerType == 'daily') ...[
                          const SizedBox(height: 10),
                          Text(
                            context.tr('app_native.platform_ext.sched_days'),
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
                                  label: Text(context
                                      .tr('app_native.platform_ext.day_$d')),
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
                              labelText: context.tr('app_native.ui.settings_ops.s072'),
                              hintText: '2026-12-01',
                            ),
                          ),
                        ],
                      ],
                      if (_action != 'leave') ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: _contentCtrl,
                          maxLines: 3,
                          decoration: InputDecoration(
                            labelText: _action == 'command' ? context.tr('app_native.ui.settings_ops.s073') : context.tr('app_native.ui.settings_ops.s074'),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        controller: _conditionCtrl,
                        decoration: InputDecoration(
                          labelText: context.tr('app_native.ui.settings_ops.s075'),
                        ),
                      ),
                    ],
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
                    label: context.tr('app_native.ui.settings_ops.s044'),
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
/// Full 17-boolean BackupSelection, complete AutoBackupConfig preservation,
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
  Map<String, bool> _autoSelection = _defaultSelection();
  Map<String, bool> _manualSelection = _defaultSelection();
  Map<String, dynamic>? _upgradeReport;

  static List<(String, String)> get _selectionDefs =>
      [
    ('config', appTr('app_native.ui.settings_ops.s076')),
    ('coreDatabase', appTr('app_native.ui.settings_ops.s077')),
    ('characterCards', appTr('backup.sel_characterCards')),
    ('chatHistory', appTr('app_native.ui.settings_ops.s078')),
    ('gameLogs', appTr('app_native.ui.settings_ops.s079')),
    ('runtimeLogs', appTr('backup.sel_runtimeLogs')),
    ('auditLogs', appTr('app_native.ui.settings_ops.s080')),
    ('decks', appTr('app_native.ui.settings_ops.s081')),
    ('rules', appTr('app_native.ui.settings_ops.s082')),
    ('help', appTr('app_native.ui.settings_ops.s083')),
    ('cardTemplates', appTr('backup.sel_cardTemplates')),
    ('jsPlugins', appTr('app_native.ui.settings_ops.s084')),
    ('luaMods', appTr('app_native.ui.settings_ops.s085')),
    ('uploadedAssets', appTr('app_native.ui.settings_ops.s086')),
    ('resourceImages', appTr('app_native.ui.settings_ops.s087')),
    ('gameLogImages', appTr('app_native.ui.settings_ops.s088')),
    ('chatMedia', appTr('app_native.ui.settings_ops.s089')),
  ];

  static Map<String, bool> _defaultSelection() => {
        for (final (k, _) in _selectionDefs)
          k: k != 'runtimeLogs' && k != 'chatMedia',
      };

  static Map<String, bool> _allSelection() => {
        for (final (k, _) in _selectionDefs) k: true,
      };

  static Map<String, bool> _coreOnlySelection() => {
        for (final (k, _) in _selectionDefs)
          k: const {
            'config',
            'coreDatabase',
            'characterCards',
            'decks',
            'rules',
            'help',
            'cardTemplates',
            'jsPlugins',
            'luaMods',
          }.contains(k),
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
        app.api.getJson('/api/backup/list').catchError((_) => const []),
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
        for (final (k, _) in _selectionDefs) {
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
        _autoSelection = nextSel;
        _upgradeReport = res[2] is Map<String, dynamic>
            ? res[2] as Map<String, dynamic>
            : null;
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
        'keepDays': _keepDays.clamp(1, 3650),
        'selection': _autoSelection,
      });
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s090', {'p0': '$e'}));
    }
  }

  Future<bool> _createBackupWithSelection(Map<String, bool> selection) async {
    if (!selection.values.any((v) => v)) {
      _toast(context.tr('app_native.ui.settings_ops.s091'));
      return false;
    }
    final app = context.read<AppState>();
    _bump(() => _busy = true);
    try {
      await app.api
          .postJson('/api/backup/create', body: {'selection': selection});
      await _load();
      _toast(appTr('app_native.ui.settings_ops.s092'));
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

  Future<void> _restoreStored(Map<String, dynamic> b) async {
    final name = b['name']?.toString();
    if (name == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.tr('app_native.ui.settings_ops.s095')),
        content: Text(context.tr('app_native.ui.settings_ops.s096', {'p0': name})),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.tr('app_native.ui.settings_ops.s044')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.tr('app_native.ui.settings_ops.s097')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _bump(() => _busy = true);
    try {
      await context.read<AppState>().api.postJson(
        '/api/backup/restore-stored',
        body: {'name': name, 'automatic': b['automatic'] == true},
      );
      _toast(appTr('app_native.ui.settings_ops.s098'));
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
    _bump(() => _busy = true);
    try {
      await context.read<AppState>().api.postBytes(
            '/api/backup/restore',
            picked.bytes,
            contentType: 'application/zip',
          );
      _toast(appTr('app_native.ui.settings_ops.s101', {'p0': picked.name}));
      await _load();
    } catch (e) {
      _toast(appTr('app_native.ui.settings_ops.s102', {'p0': '$e'}));
    } finally {
      if (mounted) _bump(() => _busy = false);
    }
  }

  void _openAutoSelectionPage(BuildContext ctx) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: context.tr('app_native.ui.settings_ops.s103'),
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final count = _autoSelection.values.where((v) => v).length;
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
                      _bump(() => _autoSelection = _allSelection());
                      await _saveAutoConfig();
                    },
                  ),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    label: context.tr('app_native.ui.settings_ops.s105'),
                    onPressed: () async {
                      _bump(() => _autoSelection = _coreOnlySelection());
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
              StudioGroupedSection(
                title: context.tr('app_native.ui.settings_ops.s107', {'p0': '$count', 'p1': '${_selectionDefs.length}'}),
                footer: context.tr('app_native.ui.settings_ops.s108'),
                children: [
                  for (final (k, label) in _selectionDefs)
                    StudioGroupedRow(
                      title: label,
                      trailing: V2Switch(
                        value: _autoSelection[k] == true,
                        onChanged: (v) async {
                          _bump(
                            () => _autoSelection = {..._autoSelection, k: v},
                          );
                          await _saveAutoConfig();
                        },
                      ),
                    ),
                ],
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
      title: context.tr('app_native.ui.settings_ops.s109'),
      builder: (_) => ListenableBuilder(
        listenable: _rev,
        builder: (c, _) {
          final count = _manualSelection.values.where((v) => v).length;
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
                    label: context.tr('app_native.ui.settings_ops.s105'),
                    onPressed: () =>
                        _bump(() => _manualSelection = _coreOnlySelection()),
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
              StudioGroupedSection(
                title: context.tr('app_native.ui.settings_ops.s111', {'p0': '$count', 'p1': '${_selectionDefs.length}'}),
                footer: context.tr('app_native.ui.settings_ops.s112'),
                children: [
                  for (final (k, label) in _selectionDefs)
                    StudioGroupedRow(
                      title: label,
                      trailing: V2Switch(
                        value: _manualSelection[k] == true,
                        onChanged: (v) => _bump(
                          () => _manualSelection = {..._manualSelection, k: v},
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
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

  void _openLegacyImportPage(BuildContext ctx, AppLocalizations l10n) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    final dirCtrl = TextEditingController();
    var overwrite = false;
    var overwriteData = false;
    var busy = false;
    String? err;
    nav.pushPage(
      title: context.tr('app_native.ui.settings_ops.s115'),
      builder: (pageCtx) => StatefulBuilder(
        builder: (pageCtx, setPage) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioGroupedSection(
              footer: context.tr('app_native.ui.settings_ops.s116'),
              children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: TextField(
                    controller: dirCtrl,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: InputDecoration(
                      labelText: context.tr('app_native.ui.settings_ops.s117'),
                      hintText: '/path/to/Dice',
                      errorText: err,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                StudioGroupedRow(
                  title:
                      context.tr('app_native.platform_ext.legacy_overwrite'),
                  trailing: V2Switch(
                    value: overwrite,
                    onChanged: busy
                        ? null
                        : (v) => setPage(() => overwrite = v),
                  ),
                ),
                StudioGroupedRow(
                  title: context
                      .tr('app_native.platform_ext.legacy_overwrite_data'),
                  trailing: V2Switch(
                    value: overwriteData,
                    onChanged: busy
                        ? null
                        : (v) => setPage(() => overwriteData = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            V2Button(
              label: context.tr('backup.legacy_import'),
              loading: busy,
              fullWidth: true,
              onPressed: busy
                  ? null
                  : () async {
                      final dir = dirCtrl.text.trim();
                      if (dir.isEmpty) {
                        setPage(() => err =
                            context.tr('app_native.ui.settings_ops.s118'));
                        return;
                      }
                      setPage(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        final res = await context.read<AppState>().api.postJson(
                          '/api/legacy/import',
                          body: {
                            'dir': dir,
                            'overwrite': overwrite,
                            'overwrite_data': overwriteData,
                          },
                        );
                        _toast(appTr('app_native.ui.settings_ops.s119', {
                          'p0':
                              '${res is Map ? (res['summary'] ?? appTr('app_native.ui.settings_ops.f04')) : appTr('app_native.ui.settings_ops.f04')}',
                        }));
                        await _load();
                        if (mounted) nav.popPage();
                      } catch (e) {
                        setPage(() {
                          busy = false;
                          err = '$e';
                        });
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final nav = StudioSettingsNavScope.maybeOf(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    if (_loading) {
      return const StudioDelayedSpinner();
    }

    final autoCount = _autoSelection.values.where((v) => v).length;
    final manualCount = _manualSelection.values.where((v) => v).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loads.hasFailures) LoadFailureBanner(onRetry: _load),
        StudioGroupedSection(
          title: context.tr('app_native.ui.settings_ops.s120'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.archive, size: 19, color: tokens.primary),
              title: _busy ? context.tr('app_native.ui.settings_ops.s121') : context.tr('app_native.ui.settings_ops.s109'),
              value: context.tr('app_native.ui.settings_ops.s122', {'p0': '$manualCount', 'p1': '${_selectionDefs.length}'}),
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
          title: context.tr('app_native.ui.settings_ops.s124'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.clock, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_ops.s125'),
              trailing: V2Switch(
                value: _autoEnabled,
                onChanged: (v) async {
                  _bump(() => _autoEnabled = v);
                  await _saveAutoConfig();
                },
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.calendarClock, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_ops.s126'),
              value: _schedule == 'daily'
                  ? context.tr('app_native.ui.settings_ops.s127', {'p0': _dailyTime, 'p1': '$_keepDays'})
                  : context.tr('app_native.ui.settings_ops.s128', {'p0': '$_intervalHours', 'p1': '$_keepDays'}),
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.openFormEditor(
                        context,
                        title: context.tr('app_native.ui.settings_ops.s129'),
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'schedule',
                            label: context.tr('app_native.ui.settings_ops.s130'),
                            initialValue: _schedule,
                            monospace: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'dailyTime',
                            label: context.tr('app_native.ui.settings_ops.s131'),
                            initialValue: _dailyTime,
                            monospace: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'intervalHours',
                            label: context.tr('app_native.ui.settings_ops.s132'),
                            initialValue: '$_intervalHours',
                            keyboardType: TextInputType.number,
                            monospace: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'keepDays',
                            label: context.tr('app_native.ui.settings_ops.s133'),
                            initialValue: '$_keepDays',
                            keyboardType: TextInputType.number,
                            monospace: true,
                          ),
                        ],
                        onSave: (v) async {
                          _bump(() {
                            final s = (v['schedule'] ?? 'daily').trim();
                            _schedule = s == 'interval' ? 'interval' : 'daily';
                            _dailyTime = (v['dailyTime'] ?? '03:00').trim();
                            _intervalHours =
                                (int.tryParse(v['intervalHours'] ?? '24') ?? 24)
                                    .clamp(1, 720);
                            _keepDays =
                                (int.tryParse(v['keepDays'] ?? '7') ?? 7)
                                    .clamp(1, 365);
                          });
                          await _saveAutoConfig();
                        },
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.listChecks, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_ops.s103'),
              value: context.tr('app_native.ui.settings_ops.s134', {'p0': '$autoCount', 'p1': '${_selectionDefs.length}'}),
              showChevron: true,
              onTap: () => _openAutoSelectionPage(context),
            ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: context.tr('app_native.ui.settings_ops.s135', {'p0': '${_backups.length}'}),
          children: [
            if (_backups.isEmpty)
              StudioGroupedRow(title: l10n.t('common.none'))
            else
              for (final b in _backups)
                StudioGroupedRow(
                  title: b['name']?.toString() ?? 'backup.zip',
                  subtitle:
                      '${b['automatic'] == true ? context.tr('app_native.ui.settings_ops.f05') : context.tr('app_native.ui.settings_ops.f06')} · ${formatByteSize(b['size'] as num?)} · ${b['createdAt'] ?? ''}',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.download,
                        tooltip: context.tr('app_native.ui.settings_ops.s136'),
                        onPressed: _busy ? null : () => _downloadBackup(b),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.rotateCcw,
                        tooltip: context.tr('app_native.ui.settings_ops.s137'),
                        onPressed: _busy ? null : () => _restoreStored(b),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: context.tr('common.delete'),
                        onPressed: _busy
                            ? null
                            : () async {
                                final name = b['name']?.toString();
                                if (name == null) return;
                                final auto = b['automatic'] == true ? '1' : '0';
                                await context
                                    .read<AppState>()
                                    .api
                                    .deleteJson(
                                      '/api/backup/${Uri.encodeComponent(name)}?automatic=$auto',
                                    )
                                    .catchError((_) => null);
                                await _load();
                              },
                      ),
                    ],
                  ),
                ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: context.tr('app_native.ui.settings_ops.s138'),
          footer: _upgradeReport != null
              ? context.tr('app_native.ui.settings_ops.s139')
              : context.tr('app_native.ui.settings_ops.s140'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.folderInput, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings_ops.s141'),
              showChevron: true,
              onTap: () => _openLegacyImportPage(context, l10n),
            ),
          ],
        ),
      ],
    );
  }
}
