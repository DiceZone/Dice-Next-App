import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/core_api_client.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/studio_drilldown.dart';
import '../../widgets/v2_ui.dart';
import '../data/account_picker.dart';
import 'ai_config_codec.dart';
import 'modules_rules_decks_pages.dart';
import 'replies_config_codec.dart';
import 'template_variables.dart';

Widget _rLabel(BuildContext context, String text, {String? helper}) {
  final tokens = AppTokens.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: tokens.mutedForeground,
        ),
      ),
      if (helper != null && helper.isNotEmpty) ...[
        const SizedBox(height: 2),
        Text(
          helper,
          style: TextStyle(
            fontSize: 11.5,
            color: tokens.mutedForeground.withValues(alpha: 0.8),
          ),
        ),
      ],
      const SizedBox(height: 6),
    ],
  );
}

Widget _replyVariables(
  BuildContext context,
  TextEditingController ctrl, {
  Iterable<(String, String)> Function()? conditions,
  Iterable<String> Function()? counters,
  ValueChanged<String>? onChanged,
  bool seal = false,
}) => Align(
  alignment: Alignment.centerLeft,
  child: InsertVariableButton(
    controller: ctrl,
    onChanged: () => onChanged?.call(ctrl.text),
    options: () => seal ? {
      for (final e in _sealVariables.entries)
        e.key: context.tr('visual_editor.variables.${e.value}'),
    } : {
      ...templateVariables(
        AppLocalizations.of(context),
        const {},
        draft: ctrl.text,
        customReply: true,
        captures: conditions == null ? 0 : replyCaptureSlots(conditions()),
      ),
      if (counters != null)
        for (final name in {'名字', ...counters()})
          if (name.isNotEmpty)
            '{counter:$name}': context.tr('visual_editor.variables.counter'),
    },
  ),
);

/// What a reply evaluated as a SealDice template can use, with the key that
/// describes it. The WebUI offers the same list.
const _sealVariables = {
  '{\$t玩家}': 'sealPlayer',
  '{\$t玩家_RAW}': 'sealPlayerRaw',
  '{\$t帐号昵称}': 'sealNick',
  '{\$t帐号ID_RAW}': 'uid',
  '{\$t群号_RAW}': 'gid',
  '{\$t群名}': 'group_name',
  '{\$t骰子昵称}': 'selfName',
  '{\$t人品}': 'sealLuck',
  '{\$t0}': 'capture0',
  '{\$t1}': 'capture',
  '{\$m变量名}': 'sealPersonal',
  '{\$g变量名}': 'sealGroup',
  '{1d100}': 'roll',
  '#{DRAW-牌堆名}': 'deck',
};

List<String> _replyShortcuts(BuildContext context) => [
      '[[action:${context.tr('app_native.replies.shortcut_action')}]]',
      '[[bar:${context.tr('common.status')}|50|100]]',
    ];

/// `name: old → new`, one entry per changed counter.
String _counterChangesText(dynamic changes) => [
      for (final c in changes as List)
        c is Map ? '${c['name']}: ${c['oldValue']} → ${c['newValue']}' : '$c',
    ].join('\n');

void _insertAtCursor(TextEditingController ctrl, String snippet) {
  final sel = ctrl.selection;
  final text = ctrl.text;
  final start = sel.isValid && sel.start >= 0 ? sel.start : text.length;
  final end = sel.isValid && sel.end >= 0 ? sel.end : text.length;
  final next = text.replaceRange(start, end, snippet);
  ctrl.value = TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: start + snippet.length),
  );
}

// ── 1. Custom Reply Editor (Lossless, Multi-Condition, Weighted Results) ─────

class CustomReplyEditorSubPage extends StatefulWidget {
  const CustomReplyEditorSubPage({
    super.key,
    required this.existing,
    required this.adapters,
    required this.dirty,
    required this.onSave,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final List<Map<String, dynamic>> adapters;
  final ValueNotifier<bool> dirty;
  final Future<bool> Function(Map<String, dynamic> body) onSave;
  final Future<bool> Function()? onDelete;

  @override
  State<CustomReplyEditorSubPage> createState() =>
      _CustomReplyEditorSubPageState();
}

class _CondRowState {
  _CondRowState({required this.type, required String content})
      : ctrl = TextEditingController(text: content);
  String type;
  final TextEditingController ctrl;
  void dispose() => ctrl.dispose();
}

class _ResultRowState {
  _ResultRowState({required String text, required int weight})
      : textCtrl = TextEditingController(text: text),
        weightCtrl = TextEditingController(text: '$weight');
  final TextEditingController textCtrl;
  final TextEditingController weightCtrl;
  void dispose() {
    textCtrl.dispose();
    weightCtrl.dispose();
  }
}

class _CustomReplyEditorSubPageState extends State<CustomReplyEditorSubPage> {
  late final List<_CondRowState> _conds;
  late final List<_ResultRowState> _results;
  late String _logic;
  late bool _enabled;
  late String _channelScope;
  late TextEditingController _channelTargetCtrl;
  late TextEditingController _priorityCtrl;
  late TextEditingController _probCtrl;
  late TextEditingController _cooldownCtrl;
  late TextEditingController _cooldownNoticeCtrl;
  late TextEditingController _dayLimitCtrl;
  late TextEditingController _dayLimitNoticeCtrl;
  late String _scopeMode;
  late TextEditingController _scopeIdsCtrl;
  late String _scopeUsersMode;
  late TextEditingController _scopeUsersCtrl;

  late bool _sealTemplate;

  late Map<String, dynamic> _initialPayload;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _sealTemplate = ex?['sealTemplate'] == true;
    _conds = [
      for (final c in parseReplyConditions(ex))
        _CondRowState(type: c.type, content: c.content),
    ];
    _results = [
      for (final r in parseReplyResults(ex))
        _ResultRowState(text: r.text, weight: r.weight),
    ];
    _logic = '${ex?['logic'] ?? 'or'}' == 'and' ? 'and' : 'or';
    _enabled = ex?['enabled'] != false;
    _channelScope = '${ex?['channelScope'] ?? 'global'}';
    _channelTargetCtrl =
        TextEditingController(text: '${ex?['channelTarget'] ?? ''}');
    _priorityCtrl =
        TextEditingController(text: '${(ex?['priority'] as num?)?.toInt() ?? 100}');
    _probCtrl =
        TextEditingController(text: '${(ex?['prob'] as num?)?.toInt() ?? 100}');
    _cooldownCtrl = TextEditingController(
      text: '${(ex?['cooldownSec'] as num?)?.toInt() ?? 0}',
    );
    _cooldownNoticeCtrl =
        TextEditingController(text: '${ex?['cooldownNotice'] ?? ''}');
    _dayLimitCtrl = TextEditingController(
      text: '${(ex?['dayLimit'] as num?)?.toInt() ?? 0}',
    );
    _dayLimitNoticeCtrl =
        TextEditingController(text: '${ex?['dayLimitNotice'] ?? ''}');
    _scopeMode = '${ex?['scopeMode'] ?? ''}';
    _scopeIdsCtrl = TextEditingController(text: '${ex?['scopeIds'] ?? ''}');
    _scopeUsersMode = '${ex?['scopeUsersMode'] ?? ''}';
    _scopeUsersCtrl = TextEditingController(text: '${ex?['scopeUsers'] ?? ''}');

    _initialPayload = _buildPayload();
    _attachListeners();
    widget.dirty.value = false;
  }

  void _attachListeners() {
    for (final c in _conds) {
      c.ctrl.addListener(_syncDirty);
    }
    for (final r in _results) {
      r.textCtrl.addListener(_syncDirty);
      r.weightCtrl.addListener(_syncDirty);
    }
    for (final c in [
      _channelTargetCtrl,
      _priorityCtrl,
      _probCtrl,
      _cooldownCtrl,
      _cooldownNoticeCtrl,
      _dayLimitCtrl,
      _dayLimitNoticeCtrl,
      _scopeIdsCtrl,
      _scopeUsersCtrl,
    ]) {
      c.addListener(_syncDirty);
    }
  }

  @override
  void dispose() {
    for (final c in _conds) {
      c.dispose();
    }
    for (final r in _results) {
      r.dispose();
    }
    _channelTargetCtrl.dispose();
    _priorityCtrl.dispose();
    _probCtrl.dispose();
    _cooldownCtrl.dispose();
    _cooldownNoticeCtrl.dispose();
    _dayLimitCtrl.dispose();
    _dayLimitNoticeCtrl.dispose();
    _scopeIdsCtrl.dispose();
    _scopeUsersCtrl.dispose();
    super.dispose();
  }

  List<ReplyConditionDraft> _currentConds() => [
        for (final c in _conds)
          ReplyConditionDraft(type: c.type, content: c.ctrl.text),
      ];

  List<ReplyResultDraft> _currentResults() => [
        for (final r in _results)
          ReplyResultDraft(
            text: r.textCtrl.text,
            weight: int.tryParse(r.weightCtrl.text.trim()) ?? 1,
          ),
      ];

  Map<String, dynamic> _buildPayload() => buildCustomReplyPayload(
        existing: widget.existing,
        conditions: _currentConds(),
        logic: _logic,
        results: _currentResults(),
        priority: int.tryParse(_priorityCtrl.text.trim()) ?? 100,
        enabled: _enabled,
        prob: int.tryParse(_probCtrl.text.trim()) ?? 100,
        cooldownSec: int.tryParse(_cooldownCtrl.text.trim()) ?? 0,
        cooldownNotice: _cooldownNoticeCtrl.text,
        dayLimit: int.tryParse(_dayLimitCtrl.text.trim()) ?? 0,
        dayLimitNotice: _dayLimitNoticeCtrl.text,
        scopeMode: _scopeMode,
        scopeIds: _scopeIdsCtrl.text,
        scopeUsersMode: _scopeUsersMode,
        scopeUsers: _scopeUsersCtrl.text,
        channelScope: _channelScope,
        channelTarget: _channelTargetCtrl.text,
        sealTemplate: _sealTemplate,
      );

  void _syncDirty() {
    widget.dirty.value = !aiDeepEquals(_initialPayload, _buildPayload());
  }

  Future<void> _submit() async {
    final errKey = validateCustomReply(
      conditions: _currentConds(),
      results: _currentResults(),
      scopeMode: _scopeMode,
      scopeIds: _scopeIdsCtrl.text,
      scopeUsersMode: _scopeUsersMode,
      scopeUsers: _scopeUsersCtrl.text,
    );
    if (errKey != null) {
      showExtToast(context, context.tr(errKey));
      return;
    }
    if (widget.existing != null && !widget.dirty.value) {
      showExtToast(context, context.tr('app_native.ai_cfg.no_changes'));
      return;
    }
    setState(() => _saving = true);
    try {
      final ok = await widget.onSave(_buildPayload());
      if (ok) widget.dirty.value = false;
    } catch (e) {
      if (mounted) {
        showExtToast(
          context,
          context.tr('app_native.ui.replies_commands_help.s047', {'p0': '$e'}),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showConfirmDialog(
      context,
      title: context.tr('app_native.ui.replies_commands_help.s060'),
      message: context.tr('common.confirm_delete'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    try {
      final ok = await widget.onDelete!.call();
      if (ok) widget.dirty.value = false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final newerTypes = context.select<AppState, bool>((app) => app.coreSupports(kReplyMatchTypesApiLevel));
    final sealSupported = context.select<AppState, bool>((app) => app.coreSupports(kReplySealTemplateApiLevel));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('replies.cond_label'),
          footer: [
            context.tr('replies.form_desc'),
            context.tr('replies.restriction_hint'),
            if (!newerTypes) context.tr('app_native.compat.feature_needs_newer_core'),
          ].join('\n'),
          children: [
            StudioGroupedRow(
              title: context.tr('replies.enabled_label'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() {
                  _enabled = v;
                  _syncDirty();
                }),
              ),
            ),
            if (_conds.length > 1)
              StudioGroupedRow(
                title: context.tr('causal.ed.logic'),
                value: _logic == 'and'
                    ? context.tr('replies.logic_and')
                    : context.tr('replies.logic_or'),
                onTap: () => setState(() {
                  _logic = _logic == 'and' ? 'or' : 'and';
                  _syncDirty();
                }),
              ),
            for (var i = 0; i < _conds.length; i++)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final mt in kReplyMatchTypes)
                                V2Button(
                                  size: V2ButtonSize.sm,
                                  variant: _conds[i].type == mt
                                      ? V2ButtonVariant.primary
                                      : V2ButtonVariant.outline,
                                  label: context.tr('replies.mt_$mt'),
                                  onPressed: !newerTypes && kNewerReplyMatchTypes.contains(mt)
                                      ? null
                                      : () => setState(() {
                                            _conds[i].type = mt;
                                            _syncDirty();
                                          }),
                                ),
                            ],
                          ),
                        ),
                        if (_conds.length > 1)
                          IconButton(
                            icon: Icon(LucideIcons.trash2,
                                size: 16, color: tokens.destructive),
                            onPressed: () => setState(() {
                              _conds.removeAt(i).dispose();
                              _syncDirty();
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _conds[i].ctrl,
                      decoration: InputDecoration(
                        hintText: context.tr('replies.ph_${_conds[i].type}'),
                      ),
                    ),
                  ],
                ),
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
              title: context.tr('replies.add_cond'),
              titleColor: tokens.primary,
              onTap: () => setState(() {
                final row = _CondRowState(type: 'search', content: '');
                row.ctrl.addListener(_syncDirty);
                _conds.add(row);
                _syncDirty();
              }),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('replies.result_label'),
          footer: context.tr('replies.more_results_hint'),
          children: [
            for (var i = 0; i < _results.length; i++)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '#${i + 1}',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.mutedForeground,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 72,
                          child: TextField(
                            controller: _results[i].weightCtrl,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            style: studioCompactInputStyle(),
                            decoration: InputDecoration(
                              hintText: context.tr('common.weight'),
                            ),
                          ),
                        ),
                        if (_results.length > 1)
                          IconButton(
                            icon: Icon(LucideIcons.trash2,
                                size: 16, color: tokens.destructive),
                            onPressed: () => setState(() {
                              _results.removeAt(i).dispose();
                              _syncDirty();
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _replyVariables(
                      context,
                      _results[i].textCtrl,
                      seal: _sealTemplate,
                      conditions: () =>
                          _conds.map((c) => (c.type, c.ctrl.text)),
                    ),
                    TextField(
                      controller: _results[i].textCtrl,
                      minLines: 2,
                      maxLines: 6,
                      decoration: InputDecoration(
                        hintText: context.tr('replies.reply_content'),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final v in _replyShortcuts(context))
                          InkWell(
                            onTap: () =>
                                _insertAtCursor(_results[i].textCtrl, v),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.muted,
                                borderRadius: BorderRadius.circular(tokens.r(6)),
                              ),
                              child: Text(
                                v,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            StudioGroupedRow(
              title: context.tr('replies.seal_template'),
              subtitle: context.tr(sealSupported
                  ? 'replies.seal_template_hint'
                  : 'app_native.compat.feature_needs_newer_core'),
              trailing: V2Switch(
                key: const ValueKey('reply-seal-template'),
                value: _sealTemplate,
                onChanged: sealSupported
                    ? (v) => setState(() {
                          _sealTemplate = v;
                          _syncDirty();
                        })
                    : null,
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
              title: context.tr('replies.add_result'),
              titleColor: tokens.primary,
              onTap: () => setState(() {
                final row = _ResultRowState(text: '', weight: 1);
                row.textCtrl.addListener(_syncDirty);
                row.weightCtrl.addListener(_syncDirty);
                _results.add(row);
                _syncDirty();
              }),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('replies.limits_label'),
          footer: context.tr('replies.limits_hint'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _rLabel(context, context.tr('replies.priority')),
                            TextField(
                              controller: _priorityCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(fontFamily: 'monospace'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _rLabel(context, context.tr('replies.limit_prob')),
                            TextField(
                              controller: _probCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(fontFamily: 'monospace'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _rLabel(context,
                                '${context.tr('replies.limit_cd')} (${context.tr('replies.limit_cd_unit')})'),
                            TextField(
                              controller: _cooldownCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(fontFamily: 'monospace'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _rLabel(context,
                                '${context.tr('replies.limit_daylimit')} (${context.tr('replies.limit_daylimit_unit')})'),
                            TextField(
                              controller: _dayLimitCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(fontFamily: 'monospace'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _replyVariables(context, _cooldownNoticeCtrl),
                  TextField(
                    controller: _cooldownNoticeCtrl,
                    decoration: InputDecoration(
                      hintText: context.tr('replies.limit_cd_notice_ph'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _replyVariables(context, _dayLimitNoticeCtrl),
                  TextField(
                    controller: _dayLimitNoticeCtrl,
                    decoration: InputDecoration(
                      hintText: context.tr('replies.limit_daylimit_notice_ph'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _rLabel(context, context.tr('causal.ed.scope')),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final sc in const ['global', 'adapter', 'account'])
                        V2Button(
                          size: V2ButtonSize.sm,
                          variant: _channelScope == sc
                              ? V2ButtonVariant.primary
                              : V2ButtonVariant.outline,
                          label: sc,
                          onPressed: () => setState(() {
                            _channelScope = sc;
                            if (sc == 'global') _channelTargetCtrl.clear();
                            _syncDirty();
                          }),
                        ),
                    ],
                  ),
                  if (_channelScope != 'global') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _channelTargetCtrl,
                      style: studioCompactInputStyle(),
                      decoration: InputDecoration(
                        hintText: _channelScope == 'adapter'
                            ? 'onebot_v11 / milky / qq_official / discord / kook'
                            : widget.adapters
                                .map((a) => '${a['id']}')
                                .take(3)
                                .join(' / '),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: V2Button(
                          size: V2ButtonSize.sm,
                          variant: V2ButtonVariant.outline,
                          label: context.tr(
                            'replies.scope_${_scopeMode.isEmpty ? 'all' : _scopeMode}',
                          ),
                          onPressed: () {
                            const modes = ['', 'allow', 'deny'];
                            setState(() {
                              _scopeMode =
                                  modes[(modes.indexOf(_scopeMode) + 1) % modes.length];
                              _syncDirty();
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: V2Button(
                          size: V2ButtonSize.sm,
                          variant: V2ButtonVariant.outline,
                          label: context.tr(
                            'replies.scope_users_${_scopeUsersMode.isEmpty ? 'all' : _scopeUsersMode}',
                          ),
                          onPressed: () {
                            const modes = ['', 'allow', 'deny'];
                            setState(() {
                              _scopeUsersMode = modes[
                                  (modes.indexOf(_scopeUsersMode) + 1) %
                                      modes.length];
                              _syncDirty();
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_scopeMode.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _scopeIdsCtrl,
                      decoration: InputDecoration(
                        hintText: context.tr('causal.v2.ph_in_groups'),
                      ),
                    ),
                  ],
                  if (_scopeUsersMode.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _scopeUsersCtrl,
                      decoration: InputDecoration(
                        hintText: context.tr('causal.v2.ph_sender_is'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving
              ? context.tr('common.saving')
              : context.tr('app_native.ui.replies_commands_help.s059'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
        if (widget.onDelete != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(LucideIcons.trash2,
                    size: 18, color: tokens.destructive),
                title: context.tr('app_native.ui.replies_commands_help.s060'),
                destructive: true,
                onTap: _saving ? null : _confirmDelete,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// ── 2. Causal Rule Editor (Full Multi-Condition, Multi-Action, String[] Reply)

class CausalRuleEditorSubPage extends StatefulWidget {
  const CausalRuleEditorSubPage({
    super.key,
    required this.existing,
    required this.api,
    required this.dirty,
    required this.onSave,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final CoreApiClient api;
  final ValueNotifier<bool> dirty;
  final Future<bool> Function(Map<String, dynamic> body) onSave;
  final Future<bool> Function()? onDelete;

  @override
  State<CausalRuleEditorSubPage> createState() =>
      _CausalRuleEditorSubPageState();
}

class _CausalRuleEditorSubPageState extends State<CausalRuleEditorSubPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _scopeIdsCtrl;
  late final TextEditingController _priorityCtrl;
  late final TextEditingController _cooldownMsCtrl;
  final TextEditingController _draftTestMsgCtrl = TextEditingController();

  late bool _enabled;
  late String _scope;
  late String _cooldownKey;
  late String _logic;
  late List<Map<String, dynamic>> _conditions;
  late List<Map<String, dynamic>> _actions;

  late Map<String, dynamic> _initialPayload;
  bool _saving = false;
  bool _testing = false;
  Map<String, dynamic>? _testResult;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _nameCtrl = TextEditingController(text: '${ex?['name'] ?? ''}');
    _scope = '${ex?['scope'] ?? 'global'}';
    final rawScopeIds = ex?['scopeIds'];
    _scopeIdsCtrl = TextEditingController(
      text: rawScopeIds is List ? rawScopeIds.join(', ') : '',
    );
    _priorityCtrl =
        TextEditingController(text: '${(ex?['priority'] as num?)?.toInt() ?? 100}');
    _cooldownMsCtrl =
        TextEditingController(text: '${(ex?['cooldownMs'] as num?)?.toInt() ?? 0}');
    _cooldownKey = '${ex?['cooldownKey'] ?? 'per-user'}';
    _logic = '${ex?['logic'] ?? 'or'}' == 'and' ? 'and' : 'or';
    _enabled = ex?['enabled'] != false;

    final rawConds = ex?['conditions'];
    _conditions = rawConds is List && rawConds.isNotEmpty
        ? [
            for (final c in rawConds.whereType<Map>())
              normalizeCausalCondition(aiDeepCopyMap(c)),
          ]
        : [
            {'type': 'search', 'content': ''},
          ];

    final rawActs = ex?['actions'];
    _actions = rawActs is List && rawActs.isNotEmpty
        ? [
            for (final a in rawActs.whereType<Map>())
              normalizeCausalAction(aiDeepCopyMap(a)),
          ]
        : [
            {'type': 'reply', 'replies': <String>[]},
          ];

    _initialPayload = _buildPayload();
    for (final c in [_nameCtrl, _scopeIdsCtrl, _priorityCtrl, _cooldownMsCtrl]) {
      c.addListener(_syncDirty);
    }
    widget.dirty.value = false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _scopeIdsCtrl.dispose();
    _priorityCtrl.dispose();
    _cooldownMsCtrl.dispose();
    _draftTestMsgCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _buildPayload() => buildCausalRulePayload(
        existing: widget.existing,
        name: _nameCtrl.text,
        enabled: _enabled,
        scope: _scope,
        scopeIds: aiSplitCommaList(_scopeIdsCtrl.text),
        priority: int.tryParse(_priorityCtrl.text.trim()) ?? 100,
        cooldownMs: int.tryParse(_cooldownMsCtrl.text.trim()) ?? 0,
        cooldownKey: _cooldownKey,
        logic: _logic,
        conditions: _conditions,
        actions: _actions,
      );

  void _syncDirty() {
    widget.dirty.value = !aiDeepEquals(_initialPayload, _buildPayload());
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty) {
      showExtToast(context, context.tr('causal.ed.need_name'));
      return;
    }
    if (widget.existing != null && !widget.dirty.value) {
      showExtToast(context, context.tr('app_native.ai_cfg.no_changes'));
      return;
    }
    setState(() => _saving = true);
    try {
      final ok = await widget.onSave(_buildPayload());
      if (ok) widget.dirty.value = false;
    } catch (e) {
      if (mounted) {
        showExtToast(
          context,
          context.tr('app_native.ui.replies_commands_help.s047', {'p0': '$e'}),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _runDraftTest() async {
    final msg = _draftTestMsgCtrl.text.trim();
    if (msg.isEmpty) return;
    setState(() => _testing = true);
    try {
      final res = await widget.api.postJson(
        '/api/causal/rules/test',
        body: {
          'msg': msg,
          'userId': '10001',
          'groupId': _scope == 'group' && aiSplitCommaList(_scopeIdsCtrl.text).isNotEmpty
              ? aiSplitCommaList(_scopeIdsCtrl.text).first
              : '100001',
          'nick': 'Tester',
          'rule': _buildPayload(),
        },
      );
      if (mounted && !(res is Map && res['draftTested'] == true)) {
        // This core tested the saved rules, not the draft.
        showExtToast(context, context.tr('ui_audit.draft_requires_server'));
        return;
      }
      if (mounted) {
        setState(() {
          _testResult = res is Map ? Map<String, dynamic>.from(res) : {};
        });
      }
    } catch (e) {
      if (mounted) showExtToast(context, '$e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showConfirmDialog(
      context,
      title: context.tr('app_native.ui.replies_commands_help.s074'),
      message: context.tr('common.confirm_delete'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    try {
      final ok = await widget.onDelete!.call();
      if (ok) widget.dirty.value = false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s065'),
          children: [
            StudioGroupedRow(
              title: context.tr('app_native.ui.replies_commands_help.s069'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() {
                  _enabled = v;
                  _syncDirty();
                }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _rLabel(context, context.tr('causal.ed.name')),
                  TextField(
                    controller: _nameCtrl,
                    decoration:
                        InputDecoration(hintText: context.tr('causal.ed.name_ph')),
                  ),
                  const SizedBox(height: 12),
                  _rLabel(context, context.tr('causal.ed.scope')),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final sc in kCausalScopes)
                        V2Button(
                          size: V2ButtonSize.sm,
                          variant: _scope == sc
                              ? V2ButtonVariant.primary
                              : V2ButtonVariant.outline,
                          label: context.tr('causal.scope_$sc'),
                          onPressed: () => setState(() {
                            _scope = sc;
                            _syncDirty();
                          }),
                        ),
                    ],
                  ),
                  if (_scope != 'global') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _scopeIdsCtrl,
                      decoration: InputDecoration(
                        hintText: _scope == 'group'
                            ? context.tr('causal.v2.ph_in_groups')
                            : context.tr('causal.v2.ph_sender_is'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _rLabel(context, context.tr('causal.priority')),
                            TextField(
                              controller: _priorityCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(fontFamily: 'monospace'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _rLabel(context, context.tr('causal.ed.cooldown_ms')),
                            TextField(
                              controller: _cooldownMsCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(fontFamily: 'monospace'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final ck in kCausalCooldownKeys)
                        V2Button(
                          size: V2ButtonSize.sm,
                          variant: _cooldownKey == ck
                              ? V2ButtonVariant.primary
                              : V2ButtonVariant.outline,
                          label: ck,
                          onPressed: () => setState(() {
                            _cooldownKey = ck;
                            _syncDirty();
                          }),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: '${context.tr('causal.ed.conditions')} (${_conditions.length})',
          children: [
            StudioGroupedRow(
              title: context.tr('causal.ed.logic'),
              value: _logic == 'and'
                  ? context.tr('causal.ed.logic_and')
                  : context.tr('causal.ed.logic_or'),
              onTap: () => setState(() {
                _logic = _logic == 'and' ? 'or' : 'and';
                _syncDirty();
              }),
            ),
            for (var i = 0; i < _conditions.length; i++)
              _buildConditionCard(context, tokens, i),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
              title: context.tr('causal.ed.add_cond'),
              titleColor: tokens.primary,
              onTap: () => setState(() {
                _conditions.add({'type': 'search', 'content': ''});
                _syncDirty();
              }),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: '${context.tr('causal.ed.actions')} (${_actions.length})',
          children: [
            for (var i = 0; i < _actions.length; i++)
              _buildActionCard(context, tokens, i),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
              title: context.tr('causal.ed.add_action'),
              titleColor: tokens.primary,
              onTap: () => setState(() {
                _actions.add({'type': 'reply', 'replies': <String>[]});
                _syncDirty();
              }),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('causal.ed.test'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _draftTestMsgCtrl,
                          decoration: InputDecoration(
                            hintText: context.tr('causal.ed.test_ph'),
                          ),
                          onSubmitted: (_) => _runDraftTest(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      V2Button(
                        size: V2ButtonSize.sm,
                        label: context.tr('common.test'),
                        loading: _testing,
                        onPressed: _testing ? null : _runDraftTest,
                      ),
                    ],
                  ),
                  if (_testResult != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _testResult!['matched'] == true
                          ? '${context.tr('causal.ed.matched')} → ${_testResult!['reply'] ?? context.tr('causal.ed.no_reply')}'
                          : context.tr('causal.ed.unmatched'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: _testResult!['matched'] == true
                            ? tokens.success
                            : tokens.mutedForeground,
                      ),
                    ),
                    if (_testResult!['counterChanges'] is List &&
                        (_testResult!['counterChanges'] as List).isNotEmpty)
                      Text(
                        _counterChangesText(_testResult!['counterChanges']),
                        style: TextStyle(
                          fontSize: 12,
                          fontFamily: 'monospace',
                          color: tokens.mutedForeground,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving
              ? context.tr('common.saving')
              : context.tr('app_native.ui.replies_commands_help.s073'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
        if (widget.onDelete != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(LucideIcons.trash2,
                    size: 18, color: tokens.destructive),
                title: context.tr('app_native.ui.replies_commands_help.s074'),
                destructive: true,
                onTap: _saving ? null : _confirmDelete,
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildConditionCard(
      BuildContext context, AppTokens tokens, int index) {
    final c = _conditions[index];
    final type = '${c['type'] ?? 'search'}';
    return Padding(
      key: ValueKey('cond-$index-$type'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final ct in kCausalCondTypes)
                      V2Button(
                        size: V2ButtonSize.sm,
                        variant: type == ct
                            ? V2ButtonVariant.primary
                            : V2ButtonVariant.outline,
                        label: context.tr('causal.cond_$ct'),
                        onPressed: () => setState(() {
                          c['type'] = ct;
                          if (ct == 'counter_check') {
                            c['op'] ??= '>=';
                            c['value'] ??= 0;
                            c['counterName'] ??= '';
                          }
                          _syncDirty();
                        }),
                      ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(LucideIcons.trash2,
                    size: 16, color: tokens.destructive),
                onPressed: () => setState(() {
                  _conditions.removeAt(index);
                  _syncDirty();
                }),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (type == 'counter_check') ...[
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: '${c['counterName'] ?? ''}',
                    decoration: InputDecoration(
                      hintText: context.tr('causal.ed.counter_name'),
                    ),
                    onChanged: (v) {
                      c['counterName'] = v;
                      _syncDirty();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                V2Button(
                  size: V2ButtonSize.sm,
                  variant: V2ButtonVariant.outline,
                  label: '${c['op'] ?? '>='}',
                  onPressed: () => setState(() {
                    final cur = '${c['op'] ?? '>='}';
                    final next = kCausalCounterOps[
                        (kCausalCounterOps.indexOf(cur) + 1) %
                            kCausalCounterOps.length];
                    c['op'] = next;
                    _syncDirty();
                  }),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 72,
                  child: TextFormField(
                    initialValue: '${c['value'] ?? 0}',
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontFamily: 'monospace'),
                    onChanged: (v) {
                      c['value'] = int.tryParse(v.trim()) ?? 0;
                      _syncDirty();
                    },
                  ),
                ),
              ],
            ),
          ] else ...[
            TextFormField(
              initialValue: '${c['content'] ?? ''}',
              decoration:
                  InputDecoration(hintText: context.tr('causal.ed.cond_ph')),
              onChanged: (v) {
                c['content'] = v;
                _syncDirty();
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActionCard(BuildContext context, AppTokens tokens, int index) {
    final a = _actions[index];
    final type = '${a['type'] ?? 'reply'}';
    return Padding(
      key: ObjectKey(a),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final at in kCausalActionTypes)
                      V2Button(
                        size: V2ButtonSize.sm,
                        variant: type == at
                            ? V2ButtonVariant.primary
                            : V2ButtonVariant.outline,
                        label: context.tr('causal.act_$at'),
                        onPressed: () => setState(() {
                          a['type'] = at;
                          if (at == 'reply') {
                            a['replies'] ??= <String>[];
                          } else if (at == 'counter_add' || at == 'counter_set') {
                            a['counterName'] ??= '';
                            a['counterScope'] ??= 'per-user';
                            a['counterDelta'] ??= at == 'counter_add' ? 1 : 0;
                          } else if (at == 'counter_reset') {
                            a['counterName'] ??= '';
                            a['counterScope'] ??= 'per-user';
                          } else if (at == 'api_call') {
                            a['apiUrl'] ??= '';
                            a['apiVar'] ??= 'result';
                          }
                          _syncDirty();
                        }),
                      ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(LucideIcons.trash2,
                    size: 16, color: tokens.destructive),
                onPressed: () => setState(() {
                  _actions.removeAt(index);
                  _syncDirty();
                }),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (type == 'reply')
            _CausalText(
              conditions: () => _conditions.map(
                (c) => ('${c['type']}', '${c['content'] ?? ''}'),
              ),
              counters: () => _actions.map((a) => '${a['counterName'] ?? ''}'),
              initialValue: a['replies'] is List
                  ? (a['replies'] as List)
                        .map((e) => e is Map ? '${e['text'] ?? ''}' : '$e')
                        .join('\n')
                  : '',
              onChanged: (v) {
                a['replies'] = aiSplitLineList(v);
                _syncDirty();
              },
            )
          else if (type == 'counter_add' ||
              type == 'counter_set' ||
              type == 'counter_reset')
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: '${a['counterName'] ?? ''}',
                        decoration: InputDecoration(
                          hintText: context.tr('causal.ed.counter_name'),
                        ),
                        onChanged: (v) {
                          a['counterName'] = v;
                          _syncDirty();
                        },
                      ),
                    ),
                    if (type != 'counter_reset') ...[
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 78,
                        child: TextFormField(
                          initialValue: '${a['counterDelta'] ?? 1}',
                          keyboardType: TextInputType.number,
                          style: const TextStyle(fontFamily: 'monospace'),
                          decoration: InputDecoration(
                            hintText: context.tr('common.value'),
                          ),
                          onChanged: (v) {
                            a['counterDelta'] = int.tryParse(v.trim()) ?? 0;
                            _syncDirty();
                          },
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final cs in kCausalCooldownKeys)
                      V2Button(
                        size: V2ButtonSize.sm,
                        variant: '${a['counterScope'] ?? 'per-user'}' == cs
                            ? V2ButtonVariant.primary
                            : V2ButtonVariant.outline,
                        label: cs,
                        onPressed: () => setState(() {
                          a['counterScope'] = cs;
                          _syncDirty();
                        }),
                      ),
                  ],
                ),
              ],
            )
          else if (type == 'api_call')
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    initialValue: '${a['apiUrl'] ?? ''}',
                    style: studioCompactInputStyle(),
                    decoration: const InputDecoration(hintText: 'https://...'),
                    onChanged: (v) {
                      a['apiUrl'] = v;
                      _syncDirty();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    initialValue: '${a['apiVar'] ?? 'result'}',
                    style: studioCompactInputStyle(),
                    decoration: InputDecoration(
                      hintText: context.tr('causal.ed.var_name'),
                    ),
                    onChanged: (v) {
                      a['apiVar'] = v;
                      _syncDirty();
                    },
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// ── 3. Structured Poke Reply Section (`poke_reply` JSON Object!) ─────────────

class PokeReplySection extends StatefulWidget {
  const PokeReplySection({
    super.key,
    required this.pokeEnabled,
    required this.pokeReplyObject,
    required this.onPatch,
  });

  final bool pokeEnabled;
  final Map<String, dynamic> pokeReplyObject;
  final Future<bool> Function(Map<String, dynamic> values) onPatch;

  @override
  State<PokeReplySection> createState() => _PokeReplySectionState();
}

class _PokeReplySectionState extends State<PokeReplySection> {
  bool _toggling = false;
  late List<_ResultRowState> _results;
  late TextEditingController _probCtrl;
  late TextEditingController _cdCtrl;
  late TextEditingController _cdNoticeCtrl;
  late TextEditingController _dayLimitCtrl;
  late TextEditingController _dayLimitNoticeCtrl;
  late TextEditingController _commandCtrl;
  bool _saving = false;
  int _revision = 0;
  int _savedRevision = 0;
  bool get _dirty => _revision != _savedRevision;

  void _markEdited(String _) {
    final wasDirty = _dirty;
    _revision++;
    if (!wasDirty) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _results = [];
    _probCtrl = TextEditingController();
    _cdCtrl = TextEditingController();
    _cdNoticeCtrl = TextEditingController();
    _dayLimitCtrl = TextEditingController();
    _dayLimitNoticeCtrl = TextEditingController();
    _commandCtrl = TextEditingController();
    _loadFromProps();
  }

  @override
  void didUpdateWidget(covariant PokeReplySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dirty &&
        !aiDeepEquals(oldWidget.pokeReplyObject, widget.pokeReplyObject)) {
      _loadFromProps();
    }
  }

  void _loadFromProps() {
    for (final r in _results) {
      r.dispose();
    }
    final obj = widget.pokeReplyObject;
    _results = [
      for (final r in parseReplyResults(obj))
        _ResultRowState(text: r.text, weight: r.weight),
    ];
    _probCtrl.text = '${(obj['prob'] as num?)?.toInt() ?? 100}';
    _cdCtrl.text = '${(obj['cooldownSec'] as num?)?.toInt() ?? 0}';
    _cdNoticeCtrl.text = '${obj['cooldownNotice'] ?? ''}';
    _dayLimitCtrl.text = '${(obj['dayLimit'] as num?)?.toInt() ?? 0}';
    _dayLimitNoticeCtrl.text = '${obj['dayLimitNotice'] ?? ''}';
    _commandCtrl.text = '${obj['command'] ?? ''}';
    _savedRevision = _revision;
  }

  @override
  void dispose() {
    for (final r in _results) {
      r.dispose();
    }
    _probCtrl.dispose();
    _cdCtrl.dispose();
    _cdNoticeCtrl.dispose();
    _dayLimitCtrl.dispose();
    _dayLimitNoticeCtrl.dispose();
    _commandCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final drafts = [
      for (final r in _results)
        ReplyResultDraft(
          text: r.textCtrl.text,
          weight: int.tryParse(r.weightCtrl.text.trim()) ?? 1,
        ),
    ];
    final err = validateCustomReply(
      conditions: const [],
      results: drafts,
      scopeMode: '${widget.pokeReplyObject['scopeMode'] ?? ''}',
      scopeIds: '${widget.pokeReplyObject['scopeIds'] ?? ''}',
      scopeUsersMode: '${widget.pokeReplyObject['scopeUsersMode'] ?? ''}',
      scopeUsers: '${widget.pokeReplyObject['scopeUsers'] ?? ''}',
      eventTrigger: true,
    );
    if (err != null && _commandCtrl.text.trim().isEmpty) {
      showExtToast(context, context.tr(err));
      return;
    }
    final payload = buildPokeReplyObject(
      existing: widget.pokeReplyObject,
      results: drafts,
      prob: int.tryParse(_probCtrl.text.trim()) ?? 100,
      cooldownSec: int.tryParse(_cdCtrl.text.trim()) ?? 0,
      cooldownNotice: _cdNoticeCtrl.text,
      dayLimit: int.tryParse(_dayLimitCtrl.text.trim()) ?? 0,
      dayLimitNotice: _dayLimitNoticeCtrl.text,
      scopeMode: '${widget.pokeReplyObject['scopeMode'] ?? ''}',
      scopeIds: '${widget.pokeReplyObject['scopeIds'] ?? ''}',
      scopeUsersMode: '${widget.pokeReplyObject['scopeUsersMode'] ?? ''}',
      scopeUsers: '${widget.pokeReplyObject['scopeUsers'] ?? ''}',
      command: _commandCtrl.text,
    );
    final submitted = _revision;
    setState(() => _saving = true);
    try {
      final ok = await widget.onPatch({'poke_reply': payload});
      if (ok && mounted) setState(() => _savedRevision = submitted);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('replies.poke_title'),
          footer: context.tr('replies.poke_desc'),
          children: [
            StudioGroupedRow(
              title: context.tr('replies.enabled_label'),
              trailing: V2Switch(
                value: widget.pokeEnabled,
                onChanged: _toggling || _saving
                    ? null
                    : (v) async {
                        setState(() => _toggling = true);
                        try {
                          await widget.onPatch({'poke_enabled': v});
                        } finally {
                          if (mounted) setState(() => _toggling = false);
                        }
                      },
              ),
            ),
            for (var i = 0; i < _results.length; i++)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('#${i + 1}',
                              style: TextStyle(
                                  fontSize: 12, color: tokens.mutedForeground)),
                        ),
                        SizedBox(
                          width: 68,
                          child: TextField(
                            controller: _results[i].weightCtrl,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            decoration: InputDecoration(
                              hintText: context.tr('common.weight'),
                            ),
                            onChanged: _markEdited,
                          ),
                        ),
                        if (_results.length > 1)
                          IconButton(
                            icon: Icon(LucideIcons.trash2,
                                size: 16, color: tokens.destructive),
                            onPressed: () => setState(() {
                              _results.removeAt(i).dispose();
                              _revision++;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _replyVariables(
                      context,
                      _results[i].textCtrl,
                      onChanged: _markEdited,
                    ),
                    TextField(
                      controller: _results[i].textCtrl,
                      minLines: 2,
                      maxLines: 5,
                      onChanged: _markEdited,
                    ),
                  ],
                ),
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
              title: context.tr('replies.add_result'),
              titleColor: tokens.primary,
              onTap: () => setState(() {
                _results.add(_ResultRowState(text: '', weight: 1));
                _revision++;
              }),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _rLabel(context, context.tr('replies.limit_prob')),
                            TextField(
                              controller: _probCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: _markEdited,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _rLabel(context, context.tr('replies.limit_cd')),
                            TextField(
                              controller: _cdCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: _markEdited,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _replyVariables(
                    context,
                    _cdNoticeCtrl,
                    onChanged: _markEdited,
                  ),
                  TextField(
                    controller: _cdNoticeCtrl,
                    decoration: InputDecoration(
                      hintText: context.tr('replies.limit_cd_notice_ph'),
                    ),
                    onChanged: _markEdited,
                  ),
                  const SizedBox(height: 10),
                  _rLabel(context, context.tr('replies.limit_daylimit')),
                  TextField(
                    controller: _dayLimitCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: _markEdited,
                  ),
                  const SizedBox(height: 8),
                  _replyVariables(
                    context,
                    _dayLimitNoticeCtrl,
                    onChanged: _markEdited,
                  ),
                  TextField(
                    controller: _dayLimitNoticeCtrl,
                    decoration: InputDecoration(
                      hintText: context.tr('replies.limit_daylimit_notice_ph'),
                    ),
                    onChanged: _markEdited,
                  ),
                  const SizedBox(height: 12),
                  _rLabel(
                    context,
                    context.tr('replies.poke_command'),
                    helper: context.tr('replies.poke_command_hint'),
                  ),
                  TextField(
                    controller: _commandCtrl,
                    onChanged: _markEdited,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_dirty || _saving) ...[
          const SizedBox(height: 16),
          V2Button(
            label: _saving
                ? context.tr('common.saving')
                : context.tr('common.save'),
            icon: LucideIcons.check,
            fullWidth: true,
            loading: _saving,
            onPressed: _saving || _toggling ? null : _submit,
          ),
        ],
      ],
    );
  }
}

// ── 4. Broadcast Section (canonical `content` + `pushed/total`) ──────────────

class BroadcastSection extends StatefulWidget {
  const BroadcastSection({
    super.key,
    required this.active,
    required this.content,
    required this.pushed,
    required this.total,
    required this.onPublish,
    required this.onCancel,
  });

  final bool active;
  final String content;
  final int pushed;
  final int total;
  final Future<void> Function(String content) onPublish;
  final Future<void> Function() onCancel;

  @override
  State<BroadcastSection> createState() => _BroadcastSectionState();
}

class _BroadcastSectionState extends State<BroadcastSection> {
  late TextEditingController _ctrl;
  bool _saving = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.content);
  }

  @override
  void didUpdateWidget(covariant BroadcastSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dirty && oldWidget.content != widget.content) {
      _ctrl.text = widget.content;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final runes = _ctrl.text.runes.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s024'),
          footer: context.tr('broadcast.rules'),
          children: [
            if (widget.active)
              StudioGroupedRow(
                title: context.tr('broadcast.pending'),
                value: '${widget.pushed} / ${widget.total}',
                valueMono: true,
              ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _ctrl,
                    minLines: 4,
                    maxLines: 8,
                    decoration: InputDecoration(
                      hintText:
                          context.tr('broadcast.placeholder'),
                    ),
                    onChanged: (_) => setState(() => _dirty = true),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '$runes / 200',
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        color: runes > 200
                            ? tokens.destructive
                            : tokens.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving
              ? context.tr('common.saving')
              : context.tr('broadcast.new'),
          icon: LucideIcons.send,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving || runes > 200
              ? null
              : () async {
                  setState(() => _saving = true);
                  try {
                    await widget.onPublish(_ctrl.text.trim());
                    if (mounted) setState(() => _dirty = false);
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
        ),
        if (widget.active) ...[
          const SizedBox(height: 12),
          V2Button(
            variant: V2ButtonVariant.destructive,
            label: context.tr('broadcast.cancel'),
            fullWidth: true,
            onPressed: _saving
                ? null
                : () async {
                    final ok = await showConfirmDialog(
                      context,
                      title: context
                          .tr('broadcast.cancel'),
                      message: context.tr('common.confirm_delete'),
                      destructive: true,
                    );
                    if (!ok || !mounted) return;
                    setState(() => _saving = true);
                    try {
                      await widget.onCancel();
                      if (mounted) {
                        setState(() {
                          _ctrl.clear();
                          _dirty = false;
                        });
                      }
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                  },
          ),
        ],
      ],
    );
  }
}

// ── 5. Structured Reply & Causal Match Tester (`nickname`, `scope`, `groupId`)

class StructuredReplyMatchTester extends StatefulWidget {
  const StructuredReplyMatchTester({super.key});

  @override
  State<StructuredReplyMatchTester> createState() =>
      _StructuredReplyMatchTesterState();
}

class _StructuredReplyMatchTesterState
    extends State<StructuredReplyMatchTester> {
  final TextEditingController _msgCtrl = TextEditingController();
  final TextEditingController _groupCtrl = TextEditingController();
  final TextEditingController _userCtrl = TextEditingController(text: '10001');
  final TextEditingController _nickCtrl = TextEditingController(text: 'Tester');
  String _mode = 'replies';
  bool _running = false;
  Map<String, dynamic>? _result;

  @override
  void dispose() {
    _msgCtrl.dispose();
    _groupCtrl.dispose();
    _userCtrl.dispose();
    _nickCtrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() => _running = true);
    try {
      final api = context.read<AppState>().api;
      final gid = _groupCtrl.text.trim();
      final uid = _userCtrl.text.trim().isEmpty ? '10001' : _userCtrl.text.trim();
      final nick = _nickCtrl.text.trim().isEmpty ? 'Tester' : _nickCtrl.text.trim();
      final dynamic res;
      if (_mode == 'replies') {
        res = await api.postJson('/api/replies/test', body: {
          'text': text,
          'platform': 'onebot_v11',
          'userId': uid,
          'nickname': nick,
          'groupId': gid,
          'scope': 'global',
        });
      } else {
        res = await api.postJson('/api/causal/rules/test', body: {
          'msg': text,
          'userId': uid,
          'groupId': gid.isEmpty ? '100001' : gid,
          'nick': nick,
        });
      }
      if (!mounted) return;
      setState(() {
        _result = res is Map ? Map<String, dynamic>.from(res) : {'raw': res};
      });
    } catch (e) {
      if (mounted) showExtToast(context, '$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = _result;
    final tokens = AppTokens.of(context);
    final inputSection = StudioGroupedSection(
      title: context.tr('replies.preview_title'),
      footer: context.tr('replies.preview_hint'),
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  V2Button(
                    size: V2ButtonSize.sm,
                    variant: _mode == 'replies'
                        ? V2ButtonVariant.primary
                        : V2ButtonVariant.outline,
                    label: context.tr('nav.custom_replies'),
                    onPressed: () => setState(() {
                      _mode = 'replies';
                      _result = null;
                    }),
                  ),
                  V2Button(
                    size: V2ButtonSize.sm,
                    variant: _mode == 'causal'
                        ? V2ButtonVariant.primary
                        : V2ButtonVariant.outline,
                    label: context.tr('replies.tab_causal'),
                    onPressed: () => setState(() {
                      _mode = 'causal';
                      _result = null;
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _msgCtrl,
                decoration: InputDecoration(
                  hintText: context.tr('replies.preview_ph'),
                ),
                onSubmitted: (_) => _run(),
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, box) {
                  final groupField = StudioAccountField(
                    controller: _groupCtrl,
                    kind: StudioAccountKind.group,
                    compactStyle: false,
                    hintText: context.tr('replies.preview_group_ph'),
                  );
                  final userField = StudioAccountField(
                    controller: _userCtrl,
                    kind: StudioAccountKind.user,
                    compactStyle: false,
                    hintText: context.tr('common.user_id'),
                    // Picking a user also fills the nickname to test with.
                    onPicked: (a) {
                      if (a.name.isNotEmpty) _nickCtrl.text = a.name;
                    },
                  );
                  final nickField = TextField(
                    controller: _nickCtrl,
                    decoration: InputDecoration(
                      hintText: context.tr('common.nickname'),
                    ),
                  );
                  if (box.maxWidth < 380) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        groupField,
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: userField),
                            const SizedBox(width: 8),
                            Expanded(child: nickField),
                          ],
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: groupField),
                      const SizedBox(width: 8),
                      Expanded(child: userField),
                      const SizedBox(width: 8),
                      Expanded(child: nickField),
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              V2Button(
                icon: LucideIcons.play,
                label: context.tr('common.test'),
                loading: _running,
                onPressed: _running ? null : _run,
              ),
            ],
          ),
        ),
      ],
    );

    final resultSection = res == null
        ? StudioGroupedSection(
            title: context.tr('replies.preview_title'),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  context.tr('replies.preview_hint'),
                  style: TextStyle(
                    fontSize: 13,
                    color: tokens.mutedForeground,
                  ),
                ),
              ),
            ],
          )
        : StudioGroupedSection(
            title: res['matched'] == true
                ? context.tr('causal.ed.matched')
                : context.tr('causal.ed.unmatched'),
            children: [
              if (res['ruleId'] != null && res['matched'] == true)
                StudioGroupedRow(
                  title:
                      '${context.tr('causal.ed.rule_label')}#${res['ruleId']} ${res['ruleName'] ?? ''}',
                  subtitle: '${res['reply'] ?? context.tr('causal.ed.no_reply')}',
                ),
              if (res['notice'] == true)
                StudioGroupedRow(
                  title: context.tr('replies.preview_notice', {
                    'id': '${res['noticeRuleId'] ?? ''}',
                  }),
                  subtitle: '${res['reply'] ?? ''}',
                ),
              if (res['candidates'] is List &&
                  (res['candidates'] as List).isNotEmpty)
                for (final c in (res['candidates'] as List).whereType<Map>())
                  StudioGroupedRow(
                    title: '#${c['ruleId'] ?? c['id'] ?? ''} ${c['matchContent'] ?? ''}',
                    subtitle: [
                      if (c['matchType'] != null)
                        context.tr('replies.mt_${c['matchType']}'),
                      if (c['priority'] != null)
                        '${context.tr('replies.priority')} ${c['priority']}',
                      if (c['prob'] is num && c['prob'] < 100) '${c['prob']}%',
                      if (c['cooldownSec'] is num && c['cooldownSec'] > 0)
                        'CD ${c['cooldownSec']}s',
                    ].join(' · '),
                    badge: switch (_skipReason(res, c)) {
                      final String reason => V2Badge(
                          label: context.tr('replies.skip_$reason'),
                          variant: V2BadgeVariant.warning,
                        ),
                      null when res['matched'] == true &&
                            res['ruleId'] == (c['ruleId'] ?? c['id']) =>
                        V2Badge(
                          label: context.tr('replies.preview_win_badge'),
                          variant: V2BadgeVariant.success,
                        ),
                      null => null,
                    },
                  ),
              if (res['counterChanges'] is List &&
                  (res['counterChanges'] as List).isNotEmpty)
                StudioGroupedRow(
                  title: context.tr('replies.tab_counters'),
                  subtitle: _counterChangesText(res['counterChanges']),
                ),
              if (res['matched'] != true &&
                  res['notice'] != true &&
                  (res['candidates'] is! List ||
                      (res['candidates'] as List).isEmpty))
                StudioGroupedRow(
                  title: context.tr('replies.no_match'),
                ),
            ],
          );

    return StudioEditorPreview(
      minWidth: 700,
      editor: inputSection,
      preview: resultSection,
      compactPreview: res == null ? null : resultSection,
    );
  }
}

/// Why the match test passed a candidate over, or null.
String? _skipReason(Map<dynamic, dynamic> result, Map<dynamic, dynamic> rule) {
  final skipped = result['skipped'];
  if (skipped is! List) return null;
  for (final entry in skipped) {
    if (entry is Map && entry['id'] == (rule['ruleId'] ?? rule['id'])) {
      return '${entry['reason']}';
    }
  }
  return null;
}

class _CausalText extends StatefulWidget {
  const _CausalText({
    required this.initialValue,
    required this.conditions,
    required this.counters,
    required this.onChanged,
  });
  final String initialValue;
  final Iterable<(String, String)> Function() conditions;
  final Iterable<String> Function() counters;
  final ValueChanged<String> onChanged;

  @override
  State<_CausalText> createState() => _CausalTextState();
}

class _CausalTextState extends State<_CausalText> {
  late final ctrl = TextEditingController(text: widget.initialValue);
  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _replyVariables(
        context,
        ctrl,
        conditions: widget.conditions,
        counters: widget.counters,
        onChanged: widget.onChanged,
      ),
      TextField(
        controller: ctrl,
        minLines: 3,
        maxLines: 8,
        decoration: InputDecoration(hintText: context.tr('causal.ed.reply_ph')),
        onChanged: widget.onChanged,
      ),
    ],
  );
}
