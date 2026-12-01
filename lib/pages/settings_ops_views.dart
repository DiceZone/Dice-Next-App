import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../utils/local_file_io.dart';
import '../widgets/v2_ui.dart';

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
    setState(() => _loading = true);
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
      });
    } catch (_) {
      if (mounted) _bump(() => _loading = false);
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
    if (kind == 'smtp') return '邮件 · ${ch['to'] ?? ''}';
    if (kind == 'webhook') {
      return 'Webhook (${ch['profile'] ?? 'generic'}) · ${ch['url'] ?? ''}';
    }
    final isGroup = ch['is_group'] != false;
    return '${isGroup ? '群聊' : '私聊'} · ${ch['platform'] ?? ''} · ${ch['chat_id'] ?? w['target'] ?? ''}';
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
      _toast('保存通知窗口失败：$e');
    }
  }

  Future<void> _deleteWindow(Map<String, dynamic> w) async {
    final id = w['id']?.toString();
    if (id == null) return;
    try {
      await context
          .read<AppState>()
          .api
          .deleteJson('/api/system/notice/windows/${Uri.encodeComponent(id)}');
      await _load();
    } catch (e) {
      _toast('删除失败：$e');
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
      _toast('已发送测试通知');
    } catch (e) {
      _toast('测试通知发送失败：$e');
    }
  }

  void _openAuditSubPage(BuildContext ctx) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    _loadSystemAudit();
    nav.pushPage(
      title: '系统操作审计记录',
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
            title: '最近审计事件 (${_auditItems.length})',
            children: [
              if (_auditItems.isEmpty)
                const StudioGroupedRow(title: '暂无审计记录')
              else
                for (final it in _auditItems)
                  StudioGroupedRow(
                    title: '${it['op'] ?? it['action'] ?? it['event'] ?? '事件'}',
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
              ? 'SMTP 邮件发信就绪 (${_meta['smtp_host'] ?? ''})；支持群聊、私聊、邮件及企微/钉钉/飞书 Webhook 推送。'
              : '如需邮件推送，请先在「基础设置 -> 身份验证邮箱 (SMTP)」配置发信服务器。',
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
                        tooltip: '发送测试',
                        onPressed: () => _testWindow(w),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: '删除窗口',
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
                            _toast('更新失败：$e');
                          }
                        },
                      ),
                    ],
                  ),
                  onTap: () => _openWindowEditor(context, existing: w),
                ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 19, color: tokens.primary),
              title: '新增通知窗口',
              titleColor: tokens.primary,
              showChevron: true,
              onTap: () => _openWindowEditor(context),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: '审计日志',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.scrollText, size: 19, color: iconInk),
              title: '查看系统通知与操作审计记录',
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
  late final TextEditingController _emailCtrl;
  late final TextEditingController _webhookUrlCtrl;
  late final TextEditingController _webhookBodyCtrl;

  String _kind = 'chat';
  String _platform = 'onebot_v11';
  bool _isGroup = true;
  String _webhookProfile = 'generic';
  int _levelMask = 15;
  bool _enabled = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final w = widget.existing;
    final ch = w?['channel'] is Map ? w!['channel'] as Map : const {};
    final subs = w?['subscriptions'] is List && (w!['subscriptions'] as List).isNotEmpty
        ? (w['subscriptions'] as List).first as Map
        : const {};

    _kind = (ch['kind'] ?? 'chat').toString();
    _platform = (ch['platform'] ?? 'onebot_v11').toString();
    _isGroup = ch['is_group'] != false;
    _webhookProfile = (ch['profile'] ?? 'generic').toString();
    _levelMask = (subs['level_mask'] as num?)?.toInt() ?? 15;
    _enabled = w?['enabled'] != false;

    _nameCtrl = TextEditingController(text: '${w?['name'] ?? ''}');
    _chatIdCtrl = TextEditingController(text: '${ch['chat_id'] ?? ''}');
    _emailCtrl = TextEditingController(text: '${ch['to'] ?? ''}');
    _webhookUrlCtrl = TextEditingController(text: '${ch['url'] ?? ''}');
    _webhookBodyCtrl = TextEditingController(
      text: ch['body_template'] != null
          ? const JsonEncoder.withIndent('  ').convert(ch['body_template'])
          : '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _chatIdCtrl.dispose();
    _emailCtrl.dispose();
    _webhookUrlCtrl.dispose();
    _webhookBodyCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Map<String, dynamic> channel;
    if (_kind == 'smtp') {
      final to = _emailCtrl.text.trim();
      if (!to.contains('@')) {
        setState(() => _error = '请输入有效的收件邮箱地址');
        return;
      }
      channel = {'kind': 'smtp', 'to': to, 'transport': 'shared'};
    } else if (_kind == 'webhook') {
      final url = _webhookUrlCtrl.text.trim();
      if (!url.startsWith('http://') && !url.startsWith('https://')) {
        setState(() => _error = 'Webhook 地址必须以 http:// 或 https:// 开头');
        return;
      }
      Map<String, dynamic>? bodyTpl;
      if (_webhookProfile == 'custom' && _webhookBodyCtrl.text.trim().isNotEmpty) {
        try {
          final parsed = jsonDecode(_webhookBodyCtrl.text.trim());
          if (parsed is Map<String, dynamic>) bodyTpl = parsed;
        } catch (_) {
          setState(() => _error = '自定义 Webhook Body 必须是合法 JSON 对象');
          return;
        }
      }
      channel = {
        'kind': 'webhook',
        'url': url,
        'profile': _webhookProfile,
        'method': 'POST',
        'body_template': ?bodyTpl,
      };
    } else {
      final cid = _chatIdCtrl.text.trim();
      if (cid.isEmpty) {
        setState(() => _error = '请输入目标群号或用户 ID');
        return;
      }
      channel = {
        'kind': 'chat',
        'platform': _platform,
        'chat_id': cid,
        'is_group': _isGroup,
        'delivery': 'auto',
      };
    }

    Navigator.of(context).pop({
      'name': _nameCtrl.text.trim(),
      'enabled': _enabled,
      'channel': channel,
      'subscriptions': [
        {
          'name': '',
          'enabled': true,
          'subscription': 'levels',
          'level_mask': _levelMask,
          'events': const [],
          'source': {
            'mode': 'all',
            'platforms': const [],
            'adapter_ids': const [],
            'include_system': true,
          },
        },
      ],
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
                      widget.existing == null ? '新增通知窗口' : '编辑通知窗口',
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
                        decoration: const InputDecoration(labelText: '窗口名称（可选）'),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '推送通道类型',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: tokens.mutedForeground,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final (k, lbl) in const [
                            ('chat', '群聊 / 私聊'),
                            ('smtp', '邮件 (SMTP)'),
                            ('webhook', 'Webhook'),
                          ])
                            V2Button(
                              variant: _kind == k
                                  ? V2ButtonVariant.primary
                                  : V2ButtonVariant.outline,
                              size: V2ButtonSize.sm,
                              label: lbl,
                              onPressed: () => setState(() => _kind = k),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (_kind == 'chat') ...[
                        V2Select<String>(
                          value: _platform,
                          options: const [
                            V2SelectOption(value: 'onebot_v11', label: 'QQ / OneBot'),
                            V2SelectOption(value: 'milky', label: 'Milky'),
                            V2SelectOption(value: 'qq_official', label: 'QQ 官方'),
                            V2SelectOption(value: 'discord', label: 'Discord'),
                            V2SelectOption(value: 'kook', label: 'KOOK'),
                            V2SelectOption(value: 'openopq', label: 'QQ 内置登录'),
                          ],
                          onChanged: (v) => setState(() => _platform = v),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '发送到群聊（关闭为私聊）',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: tokens.foreground,
                                ),
                              ),
                            ),
                            V2Switch(
                              value: _isGroup,
                              onChanged: (v) => setState(() => _isGroup = v),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _chatIdCtrl,
                          decoration: InputDecoration(
                            labelText: _isGroup ? '目标群号' : '目标用户 ID',
                          ),
                        ),
                      ] else if (_kind == 'smtp') ...[
                        TextField(
                          controller: _emailCtrl,
                          decoration: const InputDecoration(
                            labelText: '收件人邮箱',
                            hintText: 'admin@example.com',
                          ),
                        ),
                      ] else ...[
                        V2Select<String>(
                          value: _webhookProfile,
                          options: const [
                            V2SelectOption(value: 'generic', label: '通用 JSON'),
                            V2SelectOption(value: 'wecom', label: '企业微信机器人'),
                            V2SelectOption(value: 'dingtalk', label: '钉钉机器人'),
                            V2SelectOption(value: 'feishu', label: '飞书机器人'),
                            V2SelectOption(value: 'custom', label: '自定义模板'),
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
                            decoration: const InputDecoration(
                              labelText: 'Body JSON 模板（支持 {{message}} 等变量）',
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 14),
                      Text(
                        '订阅通知等级',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.mutedForeground,
                        ),
                      ),
                      for (final (bit, label) in const [
                        (1, '核心异常 / 严重告警'),
                        (2, '审批事件（加群 / 加好友）'),
                        (4, '风控事件（被踢 / 被禁言 / 黑名单）'),
                        (8, '常规运维（更新 / 备份 / 连接变更）'),
                      ])
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: (_levelMask & bit) != 0,
                          title: Text(label, style: const TextStyle(fontSize: 13)),
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              _levelMask |= bit;
                            } else {
                              _levelMask &= ~bit;
                            }
                          }),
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
                    label: '取消',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.md,
                    label: '保存',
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
    setState(() => _loading = true);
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
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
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
      'interval' => '每 ${t['intervalMin'] ?? 30} 分钟',
      'once' => '单次 ${t['onceDate'] ?? ''} ${t['cronTime'] ?? ''}'.trim(),
      _ => '每天 ${t['cronTime'] ?? '09:00'}',
    };
    final act = switch (t['action']?.toString()) {
      'command' => '执行指令',
      'leave' => '退出群聊',
      _ => '发送消息',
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
      _toast('保存定时任务失败：$e');
    }
  }

  Future<void> _runNow(Map<String, dynamic> t) async {
    if (t['action'] == 'leave') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('确认立即执行退群任务'),
          content: Text('任务「${t['name'] ?? t['id']}」将执行退群操作，确定立即运行吗？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('确认执行'),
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
        _toast('任务条件未满足，已跳过执行');
      } else {
        _toast('定时任务已触发执行');
      }
      await _load();
    } catch (e) {
      _toast('执行失败：$e');
    }
  }

  Future<void> _deleteTask(Map<String, dynamic> t) async {
    try {
      await context.read<AppState>().api.deleteJson('/api/schedules/${t['id']}');
      await _load();
    } catch (e) {
      _toast('删除失败：$e');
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
                  hintText: '搜索任务名称、目标群号或内容',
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
          footer: '所有定时任务按核心服务器时区 ${_tzLabel()} 调度执行。',
          children: [
            if (filtered.isEmpty)
              StudioGroupedRow(title: l10n.t('common.none'))
            else
              for (final t in filtered)
                StudioGroupedRow(
                  title: t['name']?.toString().isNotEmpty == true
                      ? t['name'].toString()
                      : '任务 #${t['id']}',
                  subtitle: _scheduleSubtitle(t),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.play,
                        tooltip: '立即运行',
                        onPressed: () => _runNow(t),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: '删除',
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
                            _toast('更新状态失败：$e');
                          }
                        },
                      ),
                    ],
                  ),
                  onTap: () => _openTaskEditor(context, existing: t),
                ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 19, color: tokens.primary),
              title: '新建定时任务',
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
  String? _error;

  @override
  void initState() {
    super.initState();
    final t = widget.existing;
    _adapterId = '${t?['adapterId'] ?? ''}';
    _platform = '${t?['platform'] ?? 'onebot_v11'}';
    _targetType = '${t?['targetType'] ?? 'group'}';
    _triggerType = '${t?['triggerType'] ?? 'daily'}';
    _action = '${t?['action'] ?? 'send'}';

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
      setState(() => _error = '请输入任务名称');
      return;
    }
    if (_targetIdCtrl.text.trim().isEmpty) {
      setState(() => _error = '请输入目标群号或用户 ID');
      return;
    }
    Navigator.of(context).pop({
      'name': _nameCtrl.text.trim(),
      'adapterId': _adapterId,
      'platform': _platform,
      'targetType': _targetType,
      'targetId': _targetIdCtrl.text.trim(),
      'triggerType': _triggerType,
      'cronTime': _cronTimeCtrl.text.trim(),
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
                      widget.existing == null ? '新建定时任务' : '编辑定时任务',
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
                        decoration: const InputDecoration(labelText: '任务名称'),
                      ),
                      const SizedBox(height: 10),
                      if (widget.adapters.isNotEmpty) ...[
                        V2Select<String>(
                          value: widget.adapters.any((a) => a.id == _adapterId)
                              ? _adapterId
                              : '',
                          options: [
                            const V2SelectOption(value: '', label: '自动选择账号'),
                            for (final a in widget.adapters)
                              V2SelectOption(value: a.id, label: a.name),
                          ],
                          onChanged: (v) => setState(() {
                            _adapterId = v;
                            final matched = widget.adapters.where((a) => a.id == v);
                            if (matched.isNotEmpty) {
                              _platform = matched.first.type;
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
                              options: const [
                                V2SelectOption(value: 'onebot_v11', label: 'QQ / OneBot'),
                                V2SelectOption(value: 'milky', label: 'Milky'),
                                V2SelectOption(value: 'qq_official', label: 'QQ 官方'),
                                V2SelectOption(value: 'discord', label: 'Discord'),
                                V2SelectOption(value: 'kook', label: 'KOOK'),
                                V2SelectOption(value: 'openopq', label: 'QQ 内置'),
                              ],
                              onChanged: (v) => setState(() => _platform = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: V2Select<String>(
                              value: _targetType,
                              options: const [
                                V2SelectOption(value: 'group', label: '群聊'),
                                V2SelectOption(value: 'private', label: '私聊'),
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
                          labelText: _targetType == 'group' ? '目标群号' : '目标用户 ID',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: V2Select<String>(
                              value: _triggerType,
                              options: const [
                                V2SelectOption(value: 'daily', label: '每日定时'),
                                V2SelectOption(value: 'interval', label: '固定间隔'),
                                V2SelectOption(value: 'once', label: '单次执行'),
                              ],
                              onChanged: (v) => setState(() => _triggerType = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: V2Select<String>(
                              value: _action,
                              options: const [
                                V2SelectOption(value: 'send', label: '发送消息'),
                                V2SelectOption(value: 'command', label: '执行指令'),
                                V2SelectOption(value: 'leave', label: '退出群聊'),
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
                          decoration: const InputDecoration(labelText: '间隔分钟数'),
                        )
                      else ...[
                        TextField(
                          controller: _cronTimeCtrl,
                          decoration: const InputDecoration(
                            labelText: '触发时间 (HH:MM)',
                            hintText: '09:00',
                          ),
                        ),
                        if (_triggerType == 'once') ...[
                          const SizedBox(height: 10),
                          TextField(
                            controller: _onceDateCtrl,
                            decoration: const InputDecoration(
                              labelText: '执行日期 (YYYY-MM-DD)',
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
                            labelText: _action == 'command' ? '执行指令内容' : '发送消息内容',
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        controller: _conditionCtrl,
                        decoration: const InputDecoration(
                          labelText: '触发条件表达式（可选，如 inactive:7d）',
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
                    label: '取消',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.md,
                    label: '保存',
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

  static const List<(String, String)> _selectionDefs = [
    ('config', '核心系统配置 (config)'),
    ('coreDatabase', '主数据库 (群聊/玩家/权限/统计)'),
    ('characterCards', '人物卡数据库'),
    ('chatHistory', '聊天历史记录'),
    ('gameLogs', '跑团日志记录'),
    ('runtimeLogs', '程序运行日志'),
    ('auditLogs', '操作审计日志'),
    ('decks', '牌堆文件 (decks)'),
    ('rules', '规则包文件 (rules)'),
    ('help', '帮助文档 (help)'),
    ('cardTemplates', '人物卡模板'),
    ('jsPlugins', 'JS 扩展插件'),
    ('luaMods', 'Lua 扩展模组'),
    ('uploadedAssets', '上传素材资源'),
    ('resourceImages', '文件管理 / 图片资源'),
    ('gameLogImages', '跑团日志附图'),
    ('chatMedia', '聊天媒体缓存'),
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
    setState(() => _loading = true);
    try {
      final res = await Future.wait<dynamic>([
        app.api.getJson('/api/backup/list').catchError((_) => const []),
        app.api.getJson('/api/backup/config').catchError((_) => const {}),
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
      });
    } catch (_) {
      if (mounted) _bump(() => _loading = false);
    }
  }

  Future<void> _saveAutoConfig() async {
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
      _toast('保存自动备份配置失败：$e');
    }
  }

  Future<bool> _createBackupWithSelection(Map<String, bool> selection) async {
    if (!selection.values.any((v) => v)) {
      _toast('请至少选择一项要备份的数据');
      return false;
    }
    final app = context.read<AppState>();
    _bump(() => _busy = true);
    try {
      await app.api
          .postJson('/api/backup/create', body: {'selection': selection});
      await _load();
      _toast('备份已创建');
      return true;
    } catch (e) {
      _toast('创建备份失败：$e');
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
            '/api/backup/download/${Uri.encodeComponent(name)}?automatic=$auto',
          );
      if (mounted) {
        await saveDownloadedBytes(context, filename: name, bytes: bytes);
      }
    } catch (e) {
      _toast('下载备份失败：$e');
    }
  }

  Future<void> _restoreStored(Map<String, dynamic> b) async {
    final name = b['name']?.toString();
    if (name == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('恢复历史备份'),
        content: Text('确定从「$name」恢复数据？现有覆盖项将被替换，恢复后建议重启核心。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认恢复'),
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
      _toast('备份恢复成功，请重启核心生效');
    } catch (e) {
      _toast('恢复失败：$e');
    } finally {
      if (mounted) _bump(() => _busy = false);
    }
  }

  Future<void> _uploadRestoreZip() async {
    final picked = await pickLocalFile(
      context,
      title: '选择备份压缩包 (.zip)',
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
      _toast('已上传并恢复「${picked.name}」，请重启核心生效');
      await _load();
    } catch (e) {
      _toast('上传恢复失败：$e');
    } finally {
      if (mounted) _bump(() => _busy = false);
    }
  }

  void _openAutoSelectionPage(BuildContext ctx) {
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (nav == null) return;
    nav.pushPage(
      title: '自动备份范围',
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
                    label: '全选',
                    onPressed: () async {
                      _bump(() => _autoSelection = _allSelection());
                      await _saveAutoConfig();
                    },
                  ),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    label: '核心数据',
                    onPressed: () async {
                      _bump(() => _autoSelection = _coreOnlySelection());
                      await _saveAutoConfig();
                    },
                  ),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    label: '默认推荐',
                    onPressed: () async {
                      _bump(() => _autoSelection = _defaultSelection());
                      await _saveAutoConfig();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              StudioGroupedSection(
                title: '定时自动备份包含的数据项 ($count / ${_selectionDefs.length})',
                footer: '仅影响定时自动备份；手动立即备份时可单独选择本次备份范围。',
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
      title: '立即创建备份',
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
                    label: '全选',
                    onPressed: () =>
                        _bump(() => _manualSelection = _allSelection()),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    label: '核心数据',
                    onPressed: () =>
                        _bump(() => _manualSelection = _coreOnlySelection()),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    label: '同自动备份范围',
                    onPressed: () => _bump(
                      () => _manualSelection =
                          Map<String, bool>.from(_autoSelection),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              StudioGroupedSection(
                title: '本次手动备份范围 ($count / ${_selectionDefs.length})',
                footer: '此处仅用于本次手动备份，不会修改定时自动备份范围配置。',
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
                label: _busy ? '正在创建备份…' : '开始备份（已选 $count 项）',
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
    nav.openFormEditor(
      ctx,
      title: '从旧版 Dice! V2 导入数据',
      description: '填写旧版 Dice! 数据目录绝对路径（例如 /path/to/Dice/Public），核心将自动迁移配置、人物卡、文案与牌堆。',
      saveLabel: '开始导入',
      cancelLabel: l10n.t('common.cancel'),
      fields: const [
        StudioFormFieldSpec(
          key: 'dir',
          label: '旧版 Dice! 目录路径',
          hintText: '/path/to/Dice',
          monospace: true,
          autofocus: true,
        ),
      ],
      validator: (v) =>
          (v['dir'] ?? '').trim().isEmpty ? '请输入旧版目录路径' : null,
      onSave: (v) async {
        final res = await context.read<AppState>().api.postJson(
          '/api/legacy/import',
          body: {
            'dir': v['dir']!.trim(),
            'overwrite': false,
            'overwrite_data': false,
          },
        );
        _toast('导入任务完成：${res is Map ? (res['summary'] ?? '成功') : '成功'}');
        await _load();
      },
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
        StudioGroupedSection(
          title: '手动备份与恢复',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.archive, size: 19, color: tokens.primary),
              title: _busy ? '正在处理…' : '立即创建备份',
              value: '选择本次范围 ($manualCount/${_selectionDefs.length})',
              titleColor: tokens.primary,
              showChevron: true,
              onTap: _busy ? null : () => _openManualBackupPicker(context),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.upload, size: 19, color: iconInk),
              title: '上传本地 .zip 备份并恢复',
              showChevron: true,
              onTap: _busy ? null : _uploadRestoreZip,
            ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: '自动备份计划与范围',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.clock, size: 19, color: iconInk),
              title: '启用定时自动备份',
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
              title: '自动备份周期与保留期',
              value: _schedule == 'daily'
                  ? '每天 $_dailyTime · 保留 $_keepDays 天'
                  : '每 $_intervalHours 小时 · 保留 $_keepDays 天',
              showChevron: true,
              onTap: nav == null
                  ? null
                  : () => nav.openFormEditor(
                        context,
                        title: '自动备份计划',
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'schedule',
                            label: '周期模式 (daily 或 interval)',
                            initialValue: _schedule,
                            monospace: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'dailyTime',
                            label: '每日执行时间 (HH:MM)',
                            initialValue: _dailyTime,
                            monospace: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'intervalHours',
                            label: '间隔小时数 (interval 模式)',
                            initialValue: '$_intervalHours',
                            keyboardType: TextInputType.number,
                            monospace: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'keepDays',
                            label: '自动备份保留天数',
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
              title: '自动备份范围',
              value: '已选 $autoCount / ${_selectionDefs.length} 项',
              showChevron: true,
              onTap: () => _openAutoSelectionPage(context),
            ),
          ],
        ),
        const SizedBox(height: 16),

        StudioGroupedSection(
          title: '已有备份归档 (${_backups.length})',
          children: [
            if (_backups.isEmpty)
              StudioGroupedRow(title: l10n.t('common.none'))
            else
              for (final b in _backups)
                StudioGroupedRow(
                  title: b['name']?.toString() ?? 'backup.zip',
                  subtitle:
                      '${b['automatic'] == true ? '自动' : '手动'} · ${formatByteSize(b['size'] as num?)} · ${b['createdAt'] ?? ''}',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.download,
                        tooltip: '下载到本地',
                        onPressed: _busy ? null : () => _downloadBackup(b),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.rotateCcw,
                        tooltip: '恢复此备份',
                        onPressed: _busy ? null : () => _restoreStored(b),
                      ),
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        destructiveText: true,
                        icon: LucideIcons.trash2,
                        tooltip: '删除',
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
          title: '旧版 Dice! V2 数据迁移',
          footer: _upgradeReport != null
              ? '检测到旧版文案升级报告，可在「指令与回复」查看详细变更。'
              : '支持直接从旧版 Dice! 数据目录导入配置、自定义文案与人物卡。',
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.folderInput, size: 19, color: iconInk),
              title: '从旧版 Dice! V2 目录导入',
              showChevron: true,
              onTap: () => _openLegacyImportPage(context, l10n),
            ),
          ],
        ),
      ],
    );
  }
}
