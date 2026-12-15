import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/core_api_client.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/secret_text_field.dart';
import '../../widgets/v2_ui.dart';
import 'ai_config_codec.dart';
import 'modules_rules_decks_pages.dart';

Future<bool> confirmDiscardAiChanges(
  BuildContext context,
  ValueNotifier<bool> dirty,
) async {
  if (!dirty.value) return true;
  return showConfirmDialog(
    context,
    title: context.tr('app_native.ai_cfg.discard_title'),
    message: context.tr('app_native.ai_cfg.discard_desc'),
    confirmLabel: context.tr('app_native.ai_cfg.discard_leave'),
    cancelLabel: context.tr('app_native.ai_cfg.keep_editing'),
    destructive: true,
  );
}

Widget _fieldLabel(BuildContext context, String text, {String? helper}) {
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

// ── 1. Provider Editor ───────────────────────────────────────────────────────

class AiProviderEditorSubPage extends StatefulWidget {
  const AiProviderEditorSubPage({
    super.key,
    required this.existing,
    required this.dirty,
    required this.inUseModelCount,
    required this.onSave,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final ValueNotifier<bool> dirty;
  final int inUseModelCount;
  final Future<bool> Function(Map<String, dynamic> entry) onSave;
  final Future<bool> Function()? onDelete;

  @override
  State<AiProviderEditorSubPage> createState() =>
      _AiProviderEditorSubPageState();
}

class _AiProviderEditorSubPageState extends State<AiProviderEditorSubPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final ObscuringTextEditingController _keyCtrl;
  late bool _enabled;
  bool _clearKey = false;
  bool _saving = false;
  late final String _initialName;
  late final String _initialUrl;
  late final bool _initialEnabled;
  late final bool _hasExistingKey;

  @override
  void initState() {
    super.initState();
    _initialName = '${widget.existing?['name'] ?? ''}';
    _initialUrl =
        '${widget.existing?['base_url'] ?? 'https://api.openai.com/v1'}';
    _initialEnabled = widget.existing?['enabled'] != false;
    _hasExistingKey = '${widget.existing?['api_key'] ?? ''}'.isNotEmpty;

    _nameCtrl = TextEditingController(text: _initialName)
      ..addListener(_syncDirty);
    _urlCtrl = TextEditingController(text: _initialUrl)
      ..addListener(_syncDirty);
    // Do not prefill existing secret into the field so "leave blank to keep"
    // has unambiguous semantics; clearing requires the explicit toggle.
    _keyCtrl = ObscuringTextEditingController()..addListener(_syncDirty);
    _enabled = _initialEnabled;
    widget.dirty.value = false;
  }

  void _syncDirty() {
    widget.dirty.value = _nameCtrl.text != _initialName ||
        _urlCtrl.text != _initialUrl ||
        _keyCtrl.text.isNotEmpty ||
        _clearKey ||
        _enabled != _initialEnabled;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final url = _urlCtrl.text.trim();
    if (name.isEmpty || url.isEmpty) {
      showExtToast(context, context.tr('app_native.ui.ai.s085'));
      return;
    }
    if (!aiIsValidHttpUrl(url)) {
      showExtToast(context, context.tr('app_native.ai_cfg.invalid_url'));
      return;
    }
    if (widget.existing != null && !widget.dirty.value) {
      showExtToast(context, context.tr('app_native.ai_cfg.no_changes'));
      return;
    }
    setState(() => _saving = true);
    try {
      final id = widget.existing?['id']?.toString() ??
          'p${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
      final entry = aiBuildProviderEntry(
        existing: widget.existing,
        id: id,
        name: name,
        baseUrl: url,
        apiKey: _keyCtrl.text.trim(),
        clearApiKey: _clearKey,
        enabled: _enabled,
      );
      final ok = await widget.onSave(entry);
      if (ok) widget.dirty.value = false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete() async {
    if (widget.inUseModelCount > 0) {
      showExtToast(
        context,
        context.tr('ai.provider_in_use', {'count': '${widget.inUseModelCount}'}),
      );
      return;
    }
    final confirmed = await showConfirmDialog(
      context,
      title: context.tr('app_native.ui.ai.s094'),
      message: context.tr('common.delete_confirm'),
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
        if (widget.existing == null) ...[
          StudioGroupedSection(
            title: context.tr('ai.preset'),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in kAiProviderPresets)
                      V2Button(
                        variant: V2ButtonVariant.outline,
                        size: V2ButtonSize.sm,
                        label: preset.name,
                        onPressed: () {
                          setState(() {
                            _nameCtrl.text = preset.name;
                            _urlCtrl.text = preset.baseUrl;
                            _syncDirty();
                          });
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s086'),
          footer: context.tr('ai.providers_desc'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _fieldLabel(context, context.tr('app_native.ui.ai.s088')),
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(
                      hintText: context.tr('ai.provider_name_ph'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _fieldLabel(context, context.tr('ai.base_url')),
                  TextField(
                    controller: _urlCtrl,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'https://api.openai.com/v1',
                    ),
                  ),
                  const SizedBox(height: 14),
                  _fieldLabel(context, context.tr('ai.api_key')),
                  SecretTextField(
                    controller: _keyCtrl,
                    hintText: _hasExistingKey && !_clearKey
                        ? context.tr('app_native.ui.ai.s090')
                        : context.tr('ai.api_key_ph'),
                  ),
                ],
              ),
            ),
            if (_hasExistingKey)
              StudioGroupedRow(
                title: context.tr('app_native.ai_cfg.clear_api_key'),
                trailing: V2Switch(
                  value: _clearKey,
                  onChanged: (v) {
                    setState(() {
                      _clearKey = v;
                      if (v) _keyCtrl.clear();
                      _syncDirty();
                    });
                  },
                ),
              ),
            StudioGroupedRow(
              title: context.tr('app_native.ui.ai.s091'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() {
                  _enabled = v;
                  _syncDirty();
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving
              ? context.tr('app_native.ui.ai.s092')
              : context.tr('app_native.ui.ai.s093'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
        if (widget.onDelete != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            footer: widget.inUseModelCount > 0
                ? context.tr('ai.provider_in_use',
                    {'count': '${widget.inUseModelCount}'})
                : null,
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: widget.inUseModelCount > 0
                      ? tokens.mutedForeground
                      : tokens.destructive,
                ),
                title: context.tr('app_native.ui.ai.s094'),
                destructive: widget.inUseModelCount == 0,
                onTap: _saving ? null : _confirmDelete,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// ── 2. Model Editor (with Tuning, Pricing, Off-Peak, Limits & Draft Test) ────

class AiModelEditorSubPage extends StatefulWidget {
  const AiModelEditorSubPage({
    super.key,
    required this.existing,
    required this.providers,
    required this.dirty,
    required this.onTestDraft,
    required this.onSave,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final List<Map<String, dynamic>> providers;
  final ValueNotifier<bool> dirty;
  final Future<AiModelTestOutcome> Function(Map<String, dynamic> draft)
      onTestDraft;
  final Future<bool> Function(Map<String, dynamic> entry) onSave;
  final Future<bool> Function()? onDelete;

  @override
  State<AiModelEditorSubPage> createState() => _AiModelEditorSubPageState();
}

class _AiModelEditorSubPageState extends State<AiModelEditorSubPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _maxTokensCtrl;
  late final TextEditingController _priceInCtrl;
  late final TextEditingController _priceOutCtrl;
  late final TextEditingController _priceCachedCtrl;
  late final TextEditingController _tokenLimitCtrl;
  late final TextEditingController _costLimitCtrl;
  late final TextEditingController _offStartCtrl;
  late final TextEditingController _offEndCtrl;
  late final TextEditingController _offUtcCtrl;
  late final TextEditingController _offPriceInCtrl;
  late final TextEditingController _offPriceOutCtrl;
  late final TextEditingController _offPriceCachedCtrl;

  late String _providerId;
  late String _kind;
  late bool _vision;
  late bool _enabled;
  late String _thinking;
  late String _thinkingProtocol;
  late String _reasoningEffort;
  late bool _offPeakEnabled;

  bool _saving = false;
  bool _testing = false;
  AiModelTestOutcome? _testOutcome;
  late Map<String, dynamic> _initialDraft;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    final off = ex?['off_peak'] is Map
        ? Map<String, dynamic>.from(ex!['off_peak'] as Map)
        : const <String, dynamic>{};

    _providerId = ex?['provider_id']?.toString().isNotEmpty == true
        ? '${ex!['provider_id']}'
        : '${widget.providers.first['id']}';
    _kind = ex?['kind'] == 'embedding' ? 'embedding' : 'chat';
    _vision = _kind == 'chat' && ex?['vision'] == true;
    _enabled = ex?['enabled'] != false;
    _thinking = '${ex?['thinking'] ?? 'auto'}';
    _thinkingProtocol = '${ex?['thinking_protocol'] ?? 'auto'}';
    _reasoningEffort = '${ex?['reasoning_effort'] ?? 'high'}';
    _offPeakEnabled = off['enabled'] == true;

    final pIn = (ex?['price_in'] as num?)?.toDouble() ?? 0.0;
    final pOut = (ex?['price_out'] as num?)?.toDouble() ?? 0.0;
    final pCached = (ex?['price_cached_in'] as num?)?.toDouble() ?? pIn;

    _nameCtrl = TextEditingController(text: '${ex?['name'] ?? ''}');
    _modelCtrl = TextEditingController(text: '${ex?['model'] ?? ''}');
    // Core default is 0 (follow caller budget), NOT 2048!
    _maxTokensCtrl =
        TextEditingController(text: '${(ex?['max_tokens'] as num?)?.toInt() ?? 0}');
    _priceInCtrl = TextEditingController(text: '$pIn');
    _priceOutCtrl = TextEditingController(text: '$pOut');
    _priceCachedCtrl = TextEditingController(text: '$pCached');
    _tokenLimitCtrl = TextEditingController(
        text: '${(ex?['token_limit'] as num?)?.toInt() ?? 0}');
    _costLimitCtrl = TextEditingController(
        text: '${(ex?['cost_limit'] as num?)?.toDouble() ?? 0.0}');
    _offStartCtrl = TextEditingController(text: '${off['start'] ?? '00:00'}');
    _offEndCtrl = TextEditingController(text: '${off['end'] ?? '08:00'}');
    _offUtcCtrl = TextEditingController(
        text: '${(off['utc_offset_minutes'] as num?)?.toInt() ?? 480}');
    _offPriceInCtrl = TextEditingController(
        text: '${(off['price_in'] as num?)?.toDouble() ?? pIn}');
    _offPriceOutCtrl = TextEditingController(
        text: '${(off['price_out'] as num?)?.toDouble() ?? pOut}');
    _offPriceCachedCtrl = TextEditingController(
        text: '${(off['price_cached_in'] as num?)?.toDouble() ?? pCached}');

    _initialDraft = _buildDraft(id: ex?['id']?.toString() ?? '__new__');
    for (final c in _allControllers) {
      c.addListener(_syncDirty);
    }
    widget.dirty.value = false;
  }

  List<TextEditingController> get _allControllers => [
        _nameCtrl,
        _modelCtrl,
        _maxTokensCtrl,
        _priceInCtrl,
        _priceOutCtrl,
        _priceCachedCtrl,
        _tokenLimitCtrl,
        _costLimitCtrl,
        _offStartCtrl,
        _offEndCtrl,
        _offUtcCtrl,
        _offPriceInCtrl,
        _offPriceOutCtrl,
        _offPriceCachedCtrl,
      ];

  @override
  void dispose() {
    for (final c in _allControllers) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _buildDraft({required String id}) {
    final pIn = double.tryParse(_priceInCtrl.text.trim()) ?? 0.0;
    final pOut = double.tryParse(_priceOutCtrl.text.trim()) ?? 0.0;
    final pCached = double.tryParse(_priceCachedCtrl.text.trim()) ?? pIn;
    final hasExistingOffPeak = widget.existing?['off_peak'] is Map;
    final offPeak = (_offPeakEnabled || hasExistingOffPeak)
        ? {
            'enabled': _offPeakEnabled,
            'start': _offStartCtrl.text.trim().isEmpty
                ? '00:00'
                : _offStartCtrl.text.trim(),
            'end': _offEndCtrl.text.trim().isEmpty
                ? '08:00'
                : _offEndCtrl.text.trim(),
            'utc_offset_minutes': int.tryParse(_offUtcCtrl.text.trim()) ?? 480,
            'price_in': double.tryParse(_offPriceInCtrl.text.trim()) ?? pIn,
            'price_out': double.tryParse(_offPriceOutCtrl.text.trim()) ?? pOut,
            'price_cached_in':
                double.tryParse(_offPriceCachedCtrl.text.trim()) ?? pCached,
          }
        : null;

    return aiBuildModelEntry(
      existing: widget.existing,
      id: id,
      name: _nameCtrl.text,
      providerId: _providerId,
      model: _modelCtrl.text,
      kind: _kind,
      vision: _vision,
      enabled: _enabled,
      thinking: _thinking,
      thinkingProtocol: _thinkingProtocol,
      reasoningEffort: _reasoningEffort,
      maxTokens: int.tryParse(_maxTokensCtrl.text.trim()) ?? 0,
      priceIn: pIn,
      priceOut: pOut,
      priceCachedIn: pCached,
      offPeak: offPeak,
      tokenLimit: int.tryParse(_tokenLimitCtrl.text.trim()) ?? 0,
      costLimit: double.tryParse(_costLimitCtrl.text.trim()) ?? 0.0,
    );
  }

  void _syncDirty() {
    final cur =
        _buildDraft(id: widget.existing?['id']?.toString() ?? '__new__');
    widget.dirty.value = !aiDeepEquals(_initialDraft, cur);
  }

  Future<void> _runDraftTest() async {
    if (_modelCtrl.text.trim().isEmpty) {
      showExtToast(context, context.tr('app_native.ui.ai.s100'));
      return;
    }
    setState(() => _testing = true);
    try {
      final draft = _buildDraft(
        id: widget.existing?['id']?.toString() ?? 'draft_test',
      );
      final outcome = await widget.onTestDraft(draft);
      if (mounted) setState(() => _testOutcome = outcome);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _submit() async {
    final model = _modelCtrl.text.trim();
    if (model.isEmpty) {
      showExtToast(context, context.tr('app_native.ui.ai.s100'));
      return;
    }
    if (widget.existing != null && !widget.dirty.value) {
      showExtToast(context, context.tr('app_native.ai_cfg.no_changes'));
      return;
    }
    setState(() => _saving = true);
    try {
      final id = widget.existing?['id']?.toString() ??
          'm${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
      final ok = await widget.onSave(_buildDraft(id: id));
      if (ok) widget.dirty.value = false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showConfirmDialog(
      context,
      title: context.tr('app_native.ui.ai.s110'),
      message: context.tr('common.delete_confirm'),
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
    final selectedProvider = widget.providers
        .where((p) => '${p['id']}' == _providerId)
        .firstOrNull;
    final presetProviderId = selectedProvider == null
        ? null
        : aiProviderPresetIdForUrl('${selectedProvider['base_url'] ?? ''}');
    final matchingPresets = kAiModelPresets
        .where(
            (p) => presetProviderId == null || p.providerId == presetProviderId)
        .toList();
    final usedTokens = (widget.existing?['used_tokens'] as num?)?.toInt() ?? 0;
    final usedCost = (widget.existing?['used_cost'] as num?)?.toDouble() ?? 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.existing == null && matchingPresets.isNotEmpty) ...[
          StudioGroupedSection(
            title: context.tr('ai.preset'),
            footer: context.tr('ai.preset_pricing_note'),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in matchingPresets)
                      V2Button(
                        variant: V2ButtonVariant.outline,
                        size: V2ButtonSize.sm,
                        label: preset.name,
                        onPressed: () {
                          setState(() {
                            _nameCtrl.text = preset.name;
                            _modelCtrl.text = preset.model;
                            _kind = preset.kind;
                            _vision = preset.vision;
                            _priceInCtrl.text = '${preset.priceIn}';
                            _priceOutCtrl.text = '${preset.priceOut}';
                            _priceCachedCtrl.text = '${preset.priceIn}';
                            _syncDirty();
                          });
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s101'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _fieldLabel(context, context.tr('ruleed.full_name')),
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(
                      hintText: context.tr('ai.name_ph'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _fieldLabel(context, context.tr('ai.model_id')),
                  TextField(
                    controller: _modelCtrl,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'deepseek-chat / gpt-4o-mini / BAAI/bge-m3',
                    ),
                  ),
                ],
              ),
            ),
            StudioGroupedRow(
              title: context.tr('app_native.ui.ai.s105'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() {
                  _enabled = v;
                  _syncDirty();
                }),
              ),
            ),
            if (widget.existing != null)
              StudioGroupedRow(
                title: context.tr('ai.usage', {
                  'tokens': '$usedTokens',
                  'cost': usedCost.toStringAsFixed(4),
                }),
                subtitle: context.tr('ai.pricing_estimate'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s106'),
          children: [
            for (final p in widget.providers)
              StudioGroupedRow(
                title: '${p['name'] ?? p['id']}',
                subtitle: p['base_url']?.toString(),
                trailing: '${p['id']}' == _providerId
                    ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                    : null,
                onTap: () => setState(() {
                  _providerId = '${p['id']}';
                  _syncDirty();
                }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('ai.model_kind'),
          footer: context.tr('ai.model_kind_desc'),
          children: [
            StudioGroupedRow(
              title: context.tr('ai.kind_chat'),
              subtitle: 'chat',
              trailing: _kind == 'chat'
                  ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                  : null,
              onTap: () => setState(() {
                _kind = 'chat';
                _syncDirty();
              }),
            ),
            StudioGroupedRow(
              title: context.tr('ai.kind_embedding'),
              subtitle: 'embedding',
              trailing: _kind == 'embedding'
                  ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                  : null,
              onTap: () => setState(() {
                _kind = 'embedding';
                _vision = false;
                _syncDirty();
              }),
            ),
            if (_kind == 'chat')
              StudioGroupedRow(
                title: context.tr('ai.model_vision'),
                subtitle: context.tr('ai.model_vision_desc'),
                trailing: V2Switch(
                  value: _vision,
                  onChanged: (v) => setState(() {
                    _vision = v;
                    _syncDirty();
                  }),
                ),
              ),
          ],
        ),
        if (_kind == 'chat') ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: context.tr('ai.thinking'),
            footer: context.tr('ai.thinking_help'),
            children: [
              for (final mode in const ['auto', 'enabled', 'disabled'])
                StudioGroupedRow(
                  title: context.tr('ai.thinking_$mode'),
                  trailing: _thinking == mode
                      ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                      : null,
                  onTap: () => setState(() {
                    _thinking = mode;
                    _syncDirty();
                  }),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _fieldLabel(
                      context,
                      context.tr('ai.model_max_tokens'),
                      helper: context.tr('ai.model_max_tokens_help'),
                    ),
                    TextField(
                      controller: _maxTokensCtrl,
                      keyboardType: TextInputType.number,
                      style:
                          const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    ),
                  ],
                ),
              ),
              StudioGroupedRow(
                title: context.tr('ai.thinking_protocol'),
                value: _thinkingProtocol,
                onTap: () {
                  const vals = ['auto', 'deepseek', 'reasoning_effort'];
                  final next =
                      vals[(vals.indexOf(_thinkingProtocol) + 1) % vals.length];
                  setState(() {
                    _thinkingProtocol = next;
                    _syncDirty();
                  });
                },
              ),
              StudioGroupedRow(
                title: context.tr('ai.reasoning_effort'),
                value: context.tr('ai.effort_$_reasoningEffort'),
                onTap: () {
                  const vals = ['low', 'medium', 'high'];
                  final next =
                      vals[(vals.indexOf(_reasoningEffort) + 1) % vals.length];
                  setState(() {
                    _reasoningEffort = next;
                    _syncDirty();
                  });
                },
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('ai.price_in'),
          footer: context.tr('ai.pricing_estimate'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _fieldLabel(context, context.tr('ai.price_in')),
                  TextField(
                    controller: _priceInCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  ),
                  if (_kind == 'chat') ...[
                    const SizedBox(height: 12),
                    _fieldLabel(context, context.tr('ai.price_out')),
                    TextField(
                      controller: _priceOutCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style:
                          const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _fieldLabel(context, context.tr('ai.price_cached_in')),
                  TextField(
                    controller: _priceCachedCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel(context, context.tr('ai.token_limit')),
                  TextField(
                    controller: _tokenLimitCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel(context, context.tr('ai.cost_limit')),
                  TextField(
                    controller: _costLimitCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  ),
                ],
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.off_peak'),
              subtitle: context.tr('ai.off_peak_help'),
              trailing: V2Switch(
                value: _offPeakEnabled,
                onChanged: (v) => setState(() {
                  _offPeakEnabled = v;
                  _syncDirty();
                }),
              ),
            ),
            if (_offPeakEnabled)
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
                              _fieldLabel(
                                  context, context.tr('ai.off_peak_start')),
                              TextField(
                                controller: _offStartCtrl,
                                style: const TextStyle(
                                    fontFamily: 'monospace', fontSize: 13),
                                decoration:
                                    const InputDecoration(hintText: '00:00'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _fieldLabel(
                                  context, context.tr('ai.off_peak_end')),
                              TextField(
                                controller: _offEndCtrl,
                                style: const TextStyle(
                                    fontFamily: 'monospace', fontSize: 13),
                                decoration:
                                    const InputDecoration(hintText: '08:00'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _fieldLabel(
                      context,
                      '${context.tr('ai.pricing_timezone')} (UTC min, e.g. 480)',
                    ),
                    TextField(
                      controller: _offUtcCtrl,
                      keyboardType: TextInputType.number,
                      style:
                          const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    _fieldLabel(context, context.tr('ai.off_price_in')),
                    TextField(
                      controller: _offPriceInCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style:
                          const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    ),
                    if (_kind == 'chat') ...[
                      const SizedBox(height: 10),
                      _fieldLabel(context, context.tr('ai.off_price_out')),
                      TextField(
                        controller: _offPriceOutCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        style: const TextStyle(
                            fontFamily: 'monospace', fontSize: 13),
                      ),
                    ],
                    const SizedBox(height: 10),
                    _fieldLabel(context, context.tr('ai.off_price_cached_in')),
                    TextField(
                      controller: _offPriceCachedCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style:
                          const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (_testOutcome != null) ...[
          const SizedBox(height: 12),
          AiTestOutcomeBanner(outcome: _testOutcome!),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: V2Button(
                variant: V2ButtonVariant.outline,
                icon: LucideIcons.activity,
                label: context.tr('ai.test'),
                loading: _testing,
                onPressed: _testing ? null : _runDraftTest,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: V2Button(
                label: _saving
                    ? context.tr('app_native.ui.ai.s092')
                    : context.tr('app_native.ui.ai.s109'),
                icon: LucideIcons.check,
                loading: _saving,
                onPressed: _saving ? null : _submit,
              ),
            ),
          ],
        ),
        if (widget.onDelete != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: context.tr('app_native.ui.ai.s110'),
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

class AiTestOutcomeBanner extends StatelessWidget {
  const AiTestOutcomeBanner({super.key, required this.outcome});

  final AiModelTestOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final accent = outcome.ok ? tokens.success : tokens.destructive;
    final header = outcome.ok
        ? context.tr('ai.test_ok', {
            'ms': '${outcome.latencyMs ?? 0}',
            'tokens': '${outcome.totalTokens ?? 0}',
            'cost': (outcome.cost ?? 0.0).toStringAsFixed(5),
          })
        : '${context.tr('ai.test_fail')}: ${outcome.error.isNotEmpty ? outcome.error : 'Unknown error'}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(tokens.r(10)),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            header,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: accent,
            ),
          ),
          if (outcome.ok && outcome.reply.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              outcome.reply,
              style: TextStyle(fontSize: 12.5, color: tokens.foreground),
            ),
          ],
        ],
      ),
    );
  }
}

// ── 3. Usage Routing Editor (11 keys, 4 strategies, weights, priority order) ─

class AiUsageEditorSubPage extends StatefulWidget {
  const AiUsageEditorSubPage({
    super.key,
    required this.def,
    required this.models,
    required this.current,
    required this.dirty,
    required this.onSave,
  });

  final AiUsageDef def;
  final List<Map<String, dynamic>> models;
  final Map<String, dynamic> current;
  final ValueNotifier<bool> dirty;
  final Future<bool> Function(Map<String, dynamic> slot) onSave;

  @override
  State<AiUsageEditorSubPage> createState() => _AiUsageEditorSubPageState();
}

class _AiUsageEditorSubPageState extends State<AiUsageEditorSubPage> {
  late String _strategy;
  late List<({String id, int weight})> _entries;
  late Map<String, dynamic> _initialSlot;
  final Map<String, TextEditingController> _weightCtrls = {};
  bool _saving = false;

  bool get _isSingleEmbed => widget.def.maxModels == 1;

  @override
  void initState() {
    super.initState();
    final rawStrat = '${widget.current['strategy'] ?? 'balance'}';
    _strategy = _isSingleEmbed
        ? 'priority'
        : (kAiUsageStrategies.contains(rawStrat) ? rawStrat : 'balance');
    _entries = aiParseUsageModels(widget.current);
    for (final e in _entries) {
      _weightCtrls[e.id] = TextEditingController(text: '${e.weight}');
    }
    _initialSlot = _currentSlot();
    widget.dirty.value = false;
  }

  @override
  void dispose() {
    for (final c in _weightCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _currentSlot() => aiBuildUsageSlot(
        usageKey: widget.def.key,
        strategy: _strategy,
        entries: _entries,
        existing: widget.current,
      );

  void _syncDirty() {
    widget.dirty.value = !aiDeepEquals(_initialSlot, _currentSlot());
  }

  void _toggleModel(String id) {
    setState(() {
      final idx = _entries.indexWhere((e) => e.id == id);
      if (idx >= 0) {
        _entries.removeAt(idx);
        _weightCtrls.remove(id)?.dispose();
      } else {
        if (_isSingleEmbed) {
          for (final c in _weightCtrls.values) {
            c.dispose();
          }
          _weightCtrls.clear();
          _entries = [(id: id, weight: 1)];
        } else {
          _entries.add((id: id, weight: 1));
        }
        _weightCtrls[id] = TextEditingController(text: '1');
      }
      _syncDirty();
    });
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _entries.length) return;
    setState(() {
      final item = _entries.removeAt(index);
      _entries.insert(target, item);
      _syncDirty();
    });
  }

  void _updateWeight(int index, String raw) {
    final parsed = int.tryParse(raw.trim());
    if (parsed == null) return;
    final clamped = parsed.clamp(1, 100);
    setState(() {
      final old = _entries[index];
      _entries[index] = (id: old.id, weight: clamped);
      _syncDirty();
    });
  }

  Future<void> _submit() async {
    final nextSlot = _currentSlot();
    if (aiDeepEquals(_initialSlot, nextSlot)) {
      widget.dirty.value = false;
      showExtToast(context, context.tr('app_native.ai_cfg.no_changes'));
      return;
    }
    setState(() => _saving = true);
    try {
      final ok = await widget.onSave(nextSlot);
      if (ok) widget.dirty.value = false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final eligible = aiEligibleModelsForUsage(widget.def.key, widget.models);
    final byId = {for (final m in widget.models) '${m['id']}': m};

    final fallbackHint = widget.def.noFallback
        ? context.tr('ai.usage_fallback_none')
        : widget.def.fallbackKey == 'npc'
            ? context.tr('ai.usage_fallback_npc')
            : widget.def.fallbackKey == 'reply'
                ? context.tr('ai.usage_fallback_reply')
                : context.tr('ai.usage_fallback_first');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr(widget.def.labelKey),
          footer: '${context.tr(widget.def.descKey)}\n$fallbackHint',
          children: [
            if (_isSingleEmbed)
              StudioGroupedRow(
                title: context.tr('ai.usage_embed_single'),
              )
            else
              for (final strat in kAiUsageStrategies)
                StudioGroupedRow(
                  title: context.tr('ai.strategy_$strat'),
                  subtitle: context.tr('ai.strategy_${strat}_desc'),
                  trailing: _strategy == strat
                      ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                      : null,
                  onTap: () => setState(() {
                    _strategy = strat;
                    _syncDirty();
                  }),
                ),
          ],
        ),
        if (_entries.isNotEmpty) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: context.tr('app_native.ui.ai.s116', {'p0': '${_entries.length}'}),
            children: [
              for (var i = 0; i < _entries.length; i++)
                Builder(
                  builder: (_) {
                    final e = _entries[i];
                    final m = byId[e.id];
                    final label = m != null
                        ? '${m['name'] ?? m['model'] ?? e.id}'
                        : e.id;
                    return StudioGroupedRow(
                      title: label,
                      subtitle: m != null ? '${m['model'] ?? ''}' : e.id,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!_isSingleEmbed && _strategy == 'weight') ...[
                            SizedBox(
                              width: 58,
                              child: TextField(
                                controller: _weightCtrls[e.id],
                                keyboardType: TextInputType.number,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 13,
                                ),
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: context.tr('ai.weight'),
                                ),
                                onChanged: (v) => _updateWeight(i, v),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (!_isSingleEmbed && _entries.length > 1) ...[
                            IconButton(
                              tooltip: context.tr('ai.move_up'),
                              icon: const Icon(LucideIcons.chevronUp, size: 16),
                              onPressed: i > 0 ? () => _move(i, -1) : null,
                            ),
                            IconButton(
                              tooltip: context.tr('ai.move_down'),
                              icon:
                                  const Icon(LucideIcons.chevronDown, size: 16),
                              onPressed: i < _entries.length - 1
                                  ? () => _move(i, 1)
                                  : null,
                            ),
                          ],
                          IconButton(
                            icon: Icon(LucideIcons.x,
                                size: 16, color: tokens.destructive),
                            onPressed: () => _toggleModel(e.id),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('ai.models'),
          children: [
            if (eligible.isEmpty)
              StudioGroupedRow(
                title: widget.def.requiredKind == 'embedding'
                    ? context.tr('ai.usage_no_embedding')
                    : widget.def.needVision
                        ? context.tr('ai.usage_no_vision')
                        : context.tr('ai.usage_no_chat'),
              )
            else
              for (final m in eligible)
                StudioGroupedRow(
                  leading: StudioCheckbox(
                    value: _entries.any((e) => e.id == '${m['id']}'),
                    onChanged: (_) => _toggleModel('${m['id']}'),
                  ),
                  title: '${m['name'] ?? m['model']}',
                  subtitle:
                      '${m['model'] ?? ''} · ${m['kind'] ?? 'chat'}${m['vision'] == true ? ' · vision' : ''}',
                  onTap: () => _toggleModel('${m['id']}'),
                ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving
              ? context.tr('app_native.ui.ai.s092')
              : context.tr('app_native.ui.ai.s120'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}

// ── 4. Global Params Section (exact 5 core fields, NO ghost timeout_sec!) ────

class AiGlobalParamsSection extends StatefulWidget {
  const AiGlobalParamsSection({
    super.key,
    required this.params,
    required this.saving,
    required this.onSave,
  });

  final Map<String, dynamic> params;
  final bool saving;
  final Future<bool> Function(Map<String, dynamic> patch) onSave;

  @override
  State<AiGlobalParamsSection> createState() => _AiGlobalParamsSectionState();
}

class _AiGlobalParamsSectionState extends State<AiGlobalParamsSection> {
  late double _temperature;
  late double _topP;
  late TextEditingController _maxTokensCtrl;
  late double _freqPenalty;
  late double _presPenalty;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _maxTokensCtrl = TextEditingController();
    _loadFromProps();
  }

  @override
  void didUpdateWidget(covariant AiGlobalParamsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dirty && !aiDeepEquals(oldWidget.params, widget.params)) {
      _loadFromProps();
    }
  }

  void _loadFromProps() {
    _temperature =
        ((widget.params['temperature'] as num?)?.toDouble() ?? 0.7)
            .clamp(0.0, 2.0);
    _topP =
        ((widget.params['top_p'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0);
    _maxTokensCtrl.text =
        '${(widget.params['max_tokens'] as num?)?.toInt() ?? 1024}';
    _freqPenalty =
        ((widget.params['frequency_penalty'] as num?)?.toDouble() ?? 0.0)
            .clamp(-2.0, 2.0);
    _presPenalty =
        ((widget.params['presence_penalty'] as num?)?.toDouble() ?? 0.0)
            .clamp(-2.0, 2.0);
    _dirty = false;
  }

  @override
  void dispose() {
    _maxTokensCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _currentMap() => {
        'temperature': double.parse(_temperature.toStringAsFixed(2)),
        'top_p': double.parse(_topP.toStringAsFixed(2)),
        'max_tokens':
            (int.tryParse(_maxTokensCtrl.text.trim()) ?? 1024).clamp(1, 393216),
        'frequency_penalty': double.parse(_freqPenalty.toStringAsFixed(2)),
        'presence_penalty': double.parse(_presPenalty.toStringAsFixed(2)),
      };

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('ai.params'),
          footer: context.tr('ai.params_desc'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sliderRow(
                    context,
                    tokens,
                    label: context.tr('ai.temperature'),
                    value: _temperature,
                    min: 0.0,
                    max: 2.0,
                    divisions: 40,
                    onChanged: (v) => setState(() {
                      _temperature = v;
                      _dirty = true;
                    }),
                  ),
                  _sliderRow(
                    context,
                    tokens,
                    label: context.tr('ai.top_p'),
                    value: _topP,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    onChanged: (v) => setState(() {
                      _topP = v;
                      _dirty = true;
                    }),
                  ),
                  const SizedBox(height: 6),
                  _fieldLabel(context, context.tr('ai.max_tokens')),
                  TextField(
                    controller: _maxTokensCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    onChanged: (_) => _dirty = true,
                  ),
                  const SizedBox(height: 12),
                  _sliderRow(
                    context,
                    tokens,
                    label: context.tr('ai.freq_penalty'),
                    value: _freqPenalty,
                    min: -2.0,
                    max: 2.0,
                    divisions: 40,
                    onChanged: (v) => setState(() {
                      _freqPenalty = v;
                      _dirty = true;
                    }),
                  ),
                  _sliderRow(
                    context,
                    tokens,
                    label: context.tr('ai.pres_penalty'),
                    value: _presPenalty,
                    min: -2.0,
                    max: 2.0,
                    divisions: 40,
                    onChanged: (v) => setState(() {
                      _presPenalty = v;
                      _dirty = true;
                    }),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        V2Button(
          label: widget.saving
              ? context.tr('app_native.ui.ai.s092')
              : context.tr('app_native.ui.ai.s126'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: widget.saving,
          onPressed: widget.saving
              ? null
              : () async {
                  final diff = aiDiffPatch(widget.params, _currentMap());
                  if (diff.isEmpty) {
                    showExtToast(
                        context, context.tr('app_native.ai_cfg.no_changes'));
                    return;
                  }
                  final ok = await widget.onSave(diff);
                  if (ok && mounted) setState(() => _dirty = false);
                },
        ),
      ],
    );
  }
}

Widget _sliderRow(
  BuildContext context,
  AppTokens tokens, {
  required String label,
  required double value,
  required double min,
  required double max,
  required int divisions,
  required ValueChanged<double> onChanged,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
            ),
          ),
          Text(
            value.toStringAsFixed(2),
            style: TextStyle(
              fontSize: 13,
              fontFamily: 'monospace',
              color: tokens.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        activeColor: tokens.primary,
        onChanged: onChanged,
      ),
    ],
  );
}

// ── 5. Chat, Vision, Speech & Short/Long Memory Settings Section ─────────────

class AiChatSettingsSection extends StatefulWidget {
  const AiChatSettingsSection({
    super.key,
    required this.chat,
    required this.vision,
    required this.speech,
    required this.memory,
    required this.defaults,
    required this.saving,
    required this.onPatchAi,
    required this.onOpenUsage,
    required this.onOpenMemoryKind,
  });

  final Map<String, dynamic> chat;
  final Map<String, dynamic> vision;
  final Map<String, dynamic> speech;
  final Map<String, dynamic> memory;
  final Map<String, dynamic> defaults;
  final bool saving;
  final Future<bool> Function(Map<String, dynamic> patch) onPatchAi;
  final void Function(String usageKey) onOpenUsage;
  final void Function(String kind) onOpenMemoryKind;

  @override
  State<AiChatSettingsSection> createState() => _AiChatSettingsSectionState();
}

class _AiChatSettingsSectionState extends State<AiChatSettingsSection> {
  // Chat
  late bool _chatEnabled;
  late bool _atBot;
  late bool _decision;
  late bool _replyAt;
  late bool _reactionEnabled;
  late bool _noEmoji;
  late TextEditingController _keywordsCtrl;
  late TextEditingController _standbyCtrl;
  late TextEditingController _roundsCtrl;
  late TextEditingController _maxCharsCtrl;
  late TextEditingController _cooldownCtrl;
  late TextEditingController _filtersCtrl;
  late TextEditingController _personaCtrl;
  late TextEditingController _promptCtrl;

  // Vision
  late bool _visionEnabled;
  late String _visionThinking;
  late TextEditingController _visionMaxImagesCtrl;
  late TextEditingController _visionMaxKbCtrl;
  late TextEditingController _visionMaxTokensCtrl;
  late TextEditingController _visionTimeoutCtrl;
  late TextEditingController _visionPromptCtrl;

  // Speech
  late bool _speechEnabled;

  // Memory short + long
  late bool _shortEnabled;
  late TextEditingController _shortRoundsCtrl;
  late TextEditingController _shortMaxCharsCtrl;
  late TextEditingController _shortPromptCtrl;
  late bool _longEnabled;
  late TextEditingController _longTopKCtrl;
  late TextEditingController _longMinSimCtrl;
  late TextEditingController _longMaxFactsCtrl;
  late TextEditingController _longPromptCtrl;

  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _keywordsCtrl = TextEditingController();
    _standbyCtrl = TextEditingController();
    _roundsCtrl = TextEditingController();
    _maxCharsCtrl = TextEditingController();
    _cooldownCtrl = TextEditingController();
    _filtersCtrl = TextEditingController();
    _personaCtrl = TextEditingController();
    _promptCtrl = TextEditingController();
    _visionMaxImagesCtrl = TextEditingController();
    _visionMaxKbCtrl = TextEditingController();
    _visionMaxTokensCtrl = TextEditingController();
    _visionTimeoutCtrl = TextEditingController();
    _visionPromptCtrl = TextEditingController();
    _shortRoundsCtrl = TextEditingController();
    _shortMaxCharsCtrl = TextEditingController();
    _shortPromptCtrl = TextEditingController();
    _longTopKCtrl = TextEditingController();
    _longMinSimCtrl = TextEditingController();
    _longMaxFactsCtrl = TextEditingController();
    _longPromptCtrl = TextEditingController();
    _loadFromProps();
  }

  @override
  void didUpdateWidget(covariant AiChatSettingsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dirty &&
        (!aiDeepEquals(oldWidget.chat, widget.chat) ||
            !aiDeepEquals(oldWidget.vision, widget.vision) ||
            !aiDeepEquals(oldWidget.speech, widget.speech) ||
            !aiDeepEquals(oldWidget.memory, widget.memory))) {
      _loadFromProps();
    }
  }

  void _loadFromProps() {
    final c = widget.chat;
    _chatEnabled = c['enabled'] == true;
    _atBot = c['at_bot'] != false;
    _decision = c['decision'] == true;
    _replyAt = c['reply_at'] == true;
    _reactionEnabled = c['reaction_enabled'] == true;
    _noEmoji = c['no_emoji'] != false;
    _keywordsCtrl.text = c['keywords'] is List
        ? (c['keywords'] as List).map((e) => '$e').join(', ')
        : '';
    _standbyCtrl.text = '${(c['standby_prob'] as num?)?.toInt() ?? 0}';
    _roundsCtrl.text = '${(c['context_rounds'] as num?)?.toInt() ?? 10}';
    _maxCharsCtrl.text = '${(c['max_chars'] as num?)?.toInt() ?? 200}';
    _cooldownCtrl.text = '${(c['cooldown_sec'] as num?)?.toInt() ?? 5}';
    _filtersCtrl.text = c['filters'] is List
        ? (c['filters'] as List).map((e) => '$e').join('\n')
        : '';
    _personaCtrl.text = '${c['persona'] ?? ''}';
    _promptCtrl.text = '${c['prompt'] ?? ''}';

    final v = widget.vision;
    _visionEnabled = v['enabled'] == true;
    _visionThinking = '${v['thinking'] ?? 'auto'}';
    _visionMaxImagesCtrl.text = '${(v['max_images'] as num?)?.toInt() ?? 2}';
    _visionMaxKbCtrl.text = '${(v['max_image_kb'] as num?)?.toInt() ?? 1024}';
    _visionMaxTokensCtrl.text =
        '${(v['max_tokens'] as num?)?.toInt() ?? 2048}';
    _visionTimeoutCtrl.text = '${(v['timeout_sec'] as num?)?.toInt() ?? 60}';
    _visionPromptCtrl.text = '${v['prompt'] ?? ''}';

    _speechEnabled = widget.speech['enabled'] == true;

    final ms = widget.memory['short'] is Map
        ? Map<String, dynamic>.from(widget.memory['short'] as Map)
        : const <String, dynamic>{};
    _shortEnabled = ms['enabled'] == true;
    _shortRoundsCtrl.text = '${(ms['rounds'] as num?)?.toInt() ?? 20}';
    _shortMaxCharsCtrl.text = '${(ms['max_chars'] as num?)?.toInt() ?? 400}';
    _shortPromptCtrl.text = '${ms['summary_prompt'] ?? ''}';

    final ml = widget.memory['long'] is Map
        ? Map<String, dynamic>.from(widget.memory['long'] as Map)
        : const <String, dynamic>{};
    _longEnabled = ml['enabled'] == true;
    _longTopKCtrl.text = '${(ml['top_k'] as num?)?.toInt() ?? 4}';
    _longMinSimCtrl.text =
        '${(ml['min_similarity'] as num?)?.toDouble() ?? 0.75}';
    _longMaxFactsCtrl.text = '${(ml['max_facts'] as num?)?.toInt() ?? 300}';
    _longPromptCtrl.text = '${ml['extract_prompt'] ?? ''}';

    _dirty = false;
  }

  @override
  void dispose() {
    for (final c in [
      _keywordsCtrl,
      _standbyCtrl,
      _roundsCtrl,
      _maxCharsCtrl,
      _cooldownCtrl,
      _filtersCtrl,
      _personaCtrl,
      _promptCtrl,
      _visionMaxImagesCtrl,
      _visionMaxKbCtrl,
      _visionMaxTokensCtrl,
      _visionTimeoutCtrl,
      _visionPromptCtrl,
      _shortRoundsCtrl,
      _shortMaxCharsCtrl,
      _shortPromptCtrl,
      _longTopKCtrl,
      _longMinSimCtrl,
      _longMaxFactsCtrl,
      _longPromptCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _buildChatNext() => {
        'enabled': _chatEnabled,
        'persona': _personaCtrl.text,
        'prompt': _promptCtrl.text,
        'at_bot': _atBot,
        'keywords': aiSplitCommaList(_keywordsCtrl.text),
        'standby_prob':
            (int.tryParse(_standbyCtrl.text.trim()) ?? 0).clamp(0, 100),
        'decision': _decision,
        'context_rounds':
            (int.tryParse(_roundsCtrl.text.trim()) ?? 10).clamp(0, 40),
        'max_chars': (int.tryParse(_maxCharsCtrl.text.trim()) ?? 200).clamp(1, 20000),
        'cooldown_sec':
            (int.tryParse(_cooldownCtrl.text.trim()) ?? 5).clamp(0, 86400),
        'reply_at': _replyAt,
        'reaction_enabled': _reactionEnabled,
        'no_emoji': _noEmoji,
        'filters': aiSplitLineList(_filtersCtrl.text),
      };

  Map<String, dynamic> _buildVisionNext() => {
        'enabled': _visionEnabled,
        'prompt': _visionPromptCtrl.text,
        'max_images':
            (int.tryParse(_visionMaxImagesCtrl.text.trim()) ?? 2).clamp(1, 4),
        'max_image_kb': (int.tryParse(_visionMaxKbCtrl.text.trim()) ?? 1024)
            .clamp(1, 8192),
        'max_tokens': (int.tryParse(_visionMaxTokensCtrl.text.trim()) ?? 2048)
            .clamp(1, 393216),
        'timeout_sec':
            (int.tryParse(_visionTimeoutCtrl.text.trim()) ?? 60).clamp(5, 300),
        'thinking': _visionThinking,
      };

  Map<String, dynamic> _buildMemoryNext() => {
        'short': {
          'enabled': _shortEnabled,
          'rounds':
              (int.tryParse(_shortRoundsCtrl.text.trim()) ?? 20).clamp(4, 200),
          'max_chars': (int.tryParse(_shortMaxCharsCtrl.text.trim()) ?? 400)
              .clamp(80, 2000),
          'summary_prompt': _shortPromptCtrl.text,
        },
        'long': {
          'enabled': _longEnabled,
          'top_k': (int.tryParse(_longTopKCtrl.text.trim()) ?? 4).clamp(1, 20),
          'min_similarity':
              (double.tryParse(_longMinSimCtrl.text.trim()) ?? 0.75)
                  .clamp(0.0, 1.0),
          'max_facts': (int.tryParse(_longMaxFactsCtrl.text.trim()) ?? 300)
              .clamp(20, 5000),
          'extract_prompt': _longPromptCtrl.text,
        },
      };

  Future<void> _saveAll() async {
    final patch = <String, dynamic>{};
    final chatDiff = aiDiffPatch(widget.chat, _buildChatNext());
    if (chatDiff.isNotEmpty) patch['chat'] = chatDiff;
    final visionDiff = aiDiffPatch(widget.vision, _buildVisionNext());
    if (visionDiff.isNotEmpty) patch['vision'] = visionDiff;
    final speechDiff =
        aiDiffPatch(widget.speech, {'enabled': _speechEnabled});
    if (speechDiff.isNotEmpty) patch['speech'] = speechDiff;
    final memDiff = aiDiffPatch(widget.memory, _buildMemoryNext());
    if (memDiff.isNotEmpty) patch['memory'] = memDiff;

    if (patch.isEmpty) {
      showExtToast(context, context.tr('app_native.ai_cfg.no_changes'));
      return;
    }
    final ok = await widget.onPatchAi(patch);
    if (ok && mounted) {
      setState(() => _dirty = false);
      showExtToast(context, context.tr('app_native.ai_cfg.saved'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('ai.chat'),
          footer: context.tr('ai.chat_desc'),
          children: [
            StudioGroupedRow(
              title: context.tr('ai.chat'),
              trailing: V2Switch(
                value: _chatEnabled,
                onChanged: (v) => setState(() {
                  _chatEnabled = v;
                  _dirty = true;
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.usage_reply'),
              value: context.tr('ai.usage_goto'),
              showChevron: true,
              onTap: () => widget.onOpenUsage('reply'),
            ),
            StudioGroupedRow(
              title: context.tr('ai.chat_at_bot'),
              trailing: V2Switch(
                value: _atBot,
                onChanged: (v) => setState(() {
                  _atBot = v;
                  _dirty = true;
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.chat_decision'),
              subtitle: context.tr('ai.chat_decision_desc'),
              trailing: V2Switch(
                value: _decision,
                onChanged: (v) => setState(() {
                  _decision = v;
                  _dirty = true;
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.chat_reply_at'),
              trailing: V2Switch(
                value: _replyAt,
                onChanged: (v) => setState(() {
                  _replyAt = v;
                  _dirty = true;
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.chat_reaction'),
              trailing: V2Switch(
                value: _reactionEnabled,
                onChanged: (v) => setState(() {
                  _reactionEnabled = v;
                  _dirty = true;
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.chat_no_emoji'),
              trailing: V2Switch(
                value: _noEmoji,
                onChanged: (v) => setState(() {
                  _noEmoji = v;
                  _dirty = true;
                }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _fieldLabel(context, context.tr('ai.chat_keywords')),
                  TextField(
                    controller: _keywordsCtrl,
                    decoration:
                        InputDecoration(hintText: context.tr('ai.chat_keywords_ph')),
                    onChanged: (_) => _dirty = true,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _fieldLabel(context, context.tr('ai.chat_standby')),
                            TextField(
                              controller: _standbyCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _dirty = true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _fieldLabel(context, context.tr('ai.chat_rounds')),
                            TextField(
                              controller: _roundsCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _dirty = true,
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
                            _fieldLabel(context, context.tr('ai.chat_maxchars')),
                            TextField(
                              controller: _maxCharsCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _dirty = true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _fieldLabel(context, context.tr('ai.chat_cooldown')),
                            TextField(
                              controller: _cooldownCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _dirty = true,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel(
                    context,
                    context.tr('ai.chat_filters'),
                    helper: context.tr('ai.chat_filters_note'),
                  ),
                  TextField(
                    controller: _filtersCtrl,
                    minLines: 2,
                    maxLines: 5,
                    decoration:
                        InputDecoration(hintText: context.tr('ai.chat_filters_ph')),
                    onChanged: (_) => _dirty = true,
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel(context, context.tr('ai.chat_persona')),
                  TextField(
                    controller: _personaCtrl,
                    minLines: 2,
                    maxLines: 5,
                    decoration:
                        InputDecoration(hintText: context.tr('ai.chat_persona_ph')),
                    onChanged: (_) => _dirty = true,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.tr('ai.chat_prompt'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ),
                      if ('${widget.defaults['chat'] ?? ''}'.isNotEmpty)
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.sm,
                          label: context.tr('ai.load_default'),
                          onPressed: () {
                            setState(() {
                              _promptCtrl.text = '${widget.defaults['chat']}';
                              _dirty = true;
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _promptCtrl,
                    minLines: 4,
                    maxLines: 10,
                    decoration:
                        InputDecoration(hintText: context.tr('ai.chat_prompt_ph')),
                    onChanged: (_) => _dirty = true,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('ai.vision'),
          footer: context.tr('ai.vision_desc'),
          children: [
            StudioGroupedRow(
              title: context.tr('ai.vision'),
              trailing: V2Switch(
                value: _visionEnabled,
                onChanged: (v) => setState(() {
                  _visionEnabled = v;
                  _dirty = true;
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.usage_vision'),
              value: context.tr('ai.usage_goto'),
              showChevron: true,
              onTap: () => widget.onOpenUsage('vision'),
            ),
            StudioGroupedRow(
              title: context.tr('ai.vision_thinking'),
              value: context.tr('ai.thinking_$_visionThinking'),
              onTap: () {
                const modes = ['auto', 'enabled', 'disabled'];
                final next =
                    modes[(modes.indexOf(_visionThinking) + 1) % modes.length];
                setState(() {
                  _visionThinking = next;
                  _dirty = true;
                });
              },
            ),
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
                            _fieldLabel(
                                context, context.tr('ai.vision_max_images')),
                            TextField(
                              controller: _visionMaxImagesCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _dirty = true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _fieldLabel(
                                context, context.tr('ai.vision_size_limit')),
                            TextField(
                              controller: _visionMaxKbCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _dirty = true,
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
                            _fieldLabel(
                                context, context.tr('ai.vision_max_tokens')),
                            TextField(
                              controller: _visionMaxTokensCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _dirty = true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _fieldLabel(
                                context, context.tr('ai.vision_timeout')),
                            TextField(
                              controller: _visionTimeoutCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _dirty = true,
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
                        child: Text(
                          context.tr('ai.vision_prompt'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ),
                      if ('${widget.defaults['vision'] ?? ''}'.isNotEmpty)
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.sm,
                          label: context.tr('ai.load_default'),
                          onPressed: () {
                            setState(() {
                              _visionPromptCtrl.text =
                                  '${widget.defaults['vision']}';
                              _dirty = true;
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _visionPromptCtrl,
                    minLines: 2,
                    maxLines: 6,
                    decoration: InputDecoration(
                        hintText: context.tr('ai.vision_prompt_ph')),
                    onChanged: (_) => _dirty = true,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('ai.speech'),
          footer: '${context.tr('ai.speech_desc')}\n${context.tr('ai.speech_note')}',
          children: [
            StudioGroupedRow(
              title: context.tr('ai.speech'),
              trailing: V2Switch(
                value: _speechEnabled,
                onChanged: (v) => setState(() {
                  _speechEnabled = v;
                  _dirty = true;
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.usage_speech'),
              value: context.tr('ai.usage_goto'),
              showChevron: true,
              onTap: () => widget.onOpenUsage('speech'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('ai.mem'),
          footer: context.tr('ai.mem_desc'),
          children: [
            StudioGroupedRow(
              title: context.tr('ai.mem'),
              trailing: V2Switch(
                value: _shortEnabled,
                onChanged: (v) => setState(() {
                  _shortEnabled = v;
                  _dirty = true;
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.mem_stored'),
              value: context.tr('ai.mem_view'),
              showChevron: true,
              onTap: () => widget.onOpenMemoryKind('summary'),
            ),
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
                            _fieldLabel(context, context.tr('ai.mem_rounds')),
                            TextField(
                              controller: _shortRoundsCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _dirty = true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _fieldLabel(context, context.tr('ai.mem_maxchars')),
                            TextField(
                              controller: _shortMaxCharsCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _dirty = true,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.tr('ai.mem_prompt'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ),
                      if ('${widget.defaults['summary'] ?? ''}'.isNotEmpty)
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.sm,
                          label: context.tr('ai.load_default'),
                          onPressed: () {
                            setState(() {
                              _shortPromptCtrl.text =
                                  '${widget.defaults['summary']}';
                              _dirty = true;
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _shortPromptCtrl,
                    minLines: 2,
                    maxLines: 6,
                    decoration:
                        InputDecoration(hintText: context.tr('ai.mem_prompt_ph')),
                    onChanged: (_) => _dirty = true,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('ai.mlong'),
          footer: context.tr('ai.mlong_desc'),
          children: [
            StudioGroupedRow(
              title: context.tr('ai.mlong'),
              trailing: V2Switch(
                value: _longEnabled,
                onChanged: (v) => setState(() {
                  _longEnabled = v;
                  _dirty = true;
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.mlong_stored'),
              value: context.tr('ai.mem_view'),
              showChevron: true,
              onTap: () => widget.onOpenMemoryKind('fact'),
            ),
            StudioGroupedRow(
              title: context.tr('ai.group_terms'),
              value: context.tr('ai.mem_view'),
              showChevron: true,
              onTap: () => widget.onOpenMemoryKind('alias'),
            ),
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
                            _fieldLabel(context, context.tr('ai.mlong_topk')),
                            TextField(
                              controller: _longTopKCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _dirty = true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _fieldLabel(context, context.tr('ai.mlong_minsim')),
                            TextField(
                              controller: _longMinSimCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              onChanged: (_) => _dirty = true,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _fieldLabel(context, context.tr('ai.mlong_maxfacts')),
                  TextField(
                    controller: _longMaxFactsCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => _dirty = true,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.tr('ai.mlong_prompt'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ),
                      if ('${widget.defaults['extract'] ?? ''}'.isNotEmpty)
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.sm,
                          label: context.tr('ai.load_default'),
                          onPressed: () {
                            setState(() {
                              _longPromptCtrl.text =
                                  '${widget.defaults['extract']}';
                              _dirty = true;
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _longPromptCtrl,
                    minLines: 2,
                    maxLines: 6,
                    decoration: InputDecoration(
                        hintText: context.tr('ai.mlong_prompt_ph')),
                    onChanged: (_) => _dirty = true,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: widget.saving
              ? context.tr('app_native.ui.ai.s092')
              : context.tr('app_native.ui.ai.s130'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: widget.saving,
          onPressed: widget.saving ? null : _saveAll,
        ),
      ],
    );
  }
}

// ── 6. NPC Editor ────────────────────────────────────────────────────────────

class AiNpcEditorSubPage extends StatefulWidget {
  const AiNpcEditorSubPage({
    super.key,
    required this.existing,
    required this.chatModels,
    required this.dirty,
    required this.onSave,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final List<Map<String, dynamic>> chatModels;
  final ValueNotifier<bool> dirty;
  final Future<bool> Function(Map<String, dynamic> entry) onSave;
  final Future<bool> Function()? onDelete;

  @override
  State<AiNpcEditorSubPage> createState() => _AiNpcEditorSubPageState();
}

class _AiNpcEditorSubPageState extends State<AiNpcEditorSubPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _triggersCtrl;
  late final TextEditingController _groupCtrl;
  late final TextEditingController _personaCtrl;
  late final TextEditingController _knowledgeCtrl;
  late String _modelId;
  late bool _enabled;
  late bool _moodEnabled;
  late Map<String, dynamic> _initialDraft;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _nameCtrl = TextEditingController(text: '${ex?['name'] ?? ''}');
    _triggersCtrl = TextEditingController(
      text: ex?['triggers'] is List
          ? (ex!['triggers'] as List).map((e) => '$e').join(', ')
          : '',
    );
    _groupCtrl = TextEditingController(text: '${ex?['group'] ?? ''}');
    _personaCtrl = TextEditingController(text: '${ex?['persona'] ?? ''}');
    _knowledgeCtrl = TextEditingController(text: '${ex?['knowledge'] ?? ''}');
    _modelId = '${ex?['model_id'] ?? ''}';
    _enabled = ex?['enabled'] != false;
    _moodEnabled = ex?['mood_enabled'] == true;
    _initialDraft = _buildDraft(id: ex?['id']?.toString() ?? '__new__');
    for (final c in [
      _nameCtrl,
      _triggersCtrl,
      _groupCtrl,
      _personaCtrl,
      _knowledgeCtrl,
    ]) {
      c.addListener(_syncDirty);
    }
    widget.dirty.value = false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _triggersCtrl.dispose();
    _groupCtrl.dispose();
    _personaCtrl.dispose();
    _knowledgeCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _buildDraft({required String id}) => {
        if (widget.existing != null) ...aiDeepCopyMap(widget.existing!),
        'id': id,
        'name': _nameCtrl.text.trim(),
        'triggers': aiSplitCommaList(_triggersCtrl.text),
        'group': _groupCtrl.text.trim(),
        'model_id': _modelId,
        'persona': _personaCtrl.text,
        'knowledge': _knowledgeCtrl.text,
        'enabled': _enabled,
        'mood_enabled': _moodEnabled,
      };

  void _syncDirty() {
    final cur =
        _buildDraft(id: widget.existing?['id']?.toString() ?? '__new__');
    widget.dirty.value = !aiDeepEquals(_initialDraft, cur);
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty) {
      showExtToast(context, context.tr('ai.npc_name_required'));
      return;
    }
    if (widget.existing != null && !widget.dirty.value) {
      showExtToast(context, context.tr('app_native.ai_cfg.no_changes'));
      return;
    }
    setState(() => _saving = true);
    try {
      final id = widget.existing?['id']?.toString() ??
          'npc${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
      final ok = await widget.onSave(_buildDraft(id: id));
      if (ok) widget.dirty.value = false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showConfirmDialog(
      context,
      title: context.tr('common.delete'),
      message: context.tr('common.delete_confirm'),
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
          title: context.tr('ai.npc'),
          footer: context.tr('ai.npc_note'),
          children: [
            StudioGroupedRow(
              title: context.tr('ai.npc_on'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() {
                  _enabled = v;
                  _syncDirty();
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.npc_mood'),
              subtitle: context.tr('ai.npc_mood_tip'),
              trailing: V2Switch(
                value: _moodEnabled,
                onChanged: (v) => setState(() {
                  _moodEnabled = v;
                  _syncDirty();
                }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _fieldLabel(context, context.tr('ai.npc_name')),
                  TextField(controller: _nameCtrl),
                  const SizedBox(height: 12),
                  _fieldLabel(context, context.tr('ai.npc_triggers')),
                  TextField(
                    controller: _triggersCtrl,
                    decoration: InputDecoration(
                        hintText: context.tr('ai.npc_triggers_ph')),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel(context, context.tr('ai.npc_group')),
                  TextField(
                    controller: _groupCtrl,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    decoration:
                        InputDecoration(hintText: context.tr('ai.npc_group_ph')),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel(context, context.tr('ai.npc_persona')),
                  TextField(
                    controller: _personaCtrl,
                    minLines: 3,
                    maxLines: 8,
                    decoration: InputDecoration(
                        hintText: context.tr('ai.npc_persona_ph')),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel(context, context.tr('ai.npc_knowledge')),
                  TextField(
                    controller: _knowledgeCtrl,
                    minLines: 3,
                    maxLines: 8,
                    decoration: InputDecoration(
                        hintText: context.tr('ai.npc_knowledge_ph')),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('ai.npc_model'),
          children: [
            StudioGroupedRow(
              title: context.tr('ai.npc_model_default'),
              trailing: _modelId.isEmpty
                  ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                  : null,
              onTap: () => setState(() {
                _modelId = '';
                _syncDirty();
              }),
            ),
            for (final m in widget.chatModels)
              StudioGroupedRow(
                title: '${m['name'] ?? m['model']}',
                subtitle: '${m['model'] ?? ''}',
                trailing: '${m['id']}' == _modelId
                    ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                    : null,
                onTap: () => setState(() {
                  _modelId = '${m['id']}';
                  _syncDirty();
                }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving
              ? context.tr('app_native.ui.ai.s092')
              : context.tr('app_native.ui.ai.s130'),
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
                title: context.tr('common.delete'),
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

// ── 7. Tools & Whitelist Section ─────────────────────────────────────────────

class AiToolsWhitelistSection extends StatefulWidget {
  const AiToolsWhitelistSection({
    super.key,
    required this.tools,
    required this.whitelist,
    required this.saving,
    required this.onPatchTools,
    required this.onToggleWhitelistEnabled,
    required this.onAddWhitelistItem,
    required this.onRemoveWhitelistItem,
    required this.onFetchGroupsAndPlayers,
  });

  final Map<String, dynamic> tools;
  final Map<String, dynamic> whitelist;
  final bool saving;
  final Future<bool> Function(Map<String, dynamic> diff) onPatchTools;
  final Future<bool> Function(bool enabled) onToggleWhitelistEnabled;
  final Future<bool> Function(Map<String, dynamic> item) onAddWhitelistItem;
  final Future<bool> Function(Map<String, dynamic> item) onRemoveWhitelistItem;
  final Future<({List<Map<String, dynamic>> groups, List<Map<String, dynamic>> players})>
      Function() onFetchGroupsAndPlayers;

  @override
  State<AiToolsWhitelistSection> createState() =>
      _AiToolsWhitelistSectionState();
}

class _AiToolsWhitelistSectionState extends State<AiToolsWhitelistSection> {
  late TextEditingController _maxRoundsCtrl;
  final TextEditingController _pickSearchCtrl = TextEditingController();
  final TextEditingController _manualPlatCtrl =
      TextEditingController(text: 'onebot_v11');
  final TextEditingController _manualIdCtrl = TextEditingController();
  final TextEditingController _manualNameCtrl = TextEditingController();
  bool _manualIsGroup = true;
  bool _pickerOpen = false;
  bool _loadingTargets = false;
  List<Map<String, dynamic>> _groups = const [];
  List<Map<String, dynamic>> _players = const [];

  @override
  void initState() {
    super.initState();
    _maxRoundsCtrl = TextEditingController(
      text: '${(widget.tools['max_rounds'] as num?)?.toInt() ?? 3}',
    );
  }

  @override
  void didUpdateWidget(covariant AiToolsWhitelistSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextR = '${(widget.tools['max_rounds'] as num?)?.toInt() ?? 3}';
    if (oldWidget.tools['max_rounds'] != widget.tools['max_rounds'] &&
        _maxRoundsCtrl.text != nextR) {
      _maxRoundsCtrl.text = nextR;
    }
  }

  @override
  void dispose() {
    _maxRoundsCtrl.dispose();
    _pickSearchCtrl.dispose();
    _manualPlatCtrl.dispose();
    _manualIdCtrl.dispose();
    _manualNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _openPicker() async {
    setState(() {
      _pickerOpen = !_pickerOpen;
      if (_pickerOpen) _loadingTargets = true;
    });
    if (!_pickerOpen) return;
    try {
      final res = await widget.onFetchGroupsAndPlayers();
      if (!mounted) return;
      setState(() {
        _groups = res.groups;
        _players = res.players;
      });
    } finally {
      if (mounted) setState(() => _loadingTargets = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final t = widget.tools;
    final wl = widget.whitelist;
    final wlEnabled = wl['enabled'] == true;
    final wlList = wl['list'] is List
        ? (wl['list'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    final q = _pickSearchCtrl.text.trim().toLowerCase();
    final matchedGroups = _groups
        .where((g) =>
            q.isEmpty ||
            '${g['name'] ?? ''} ${g['groupId'] ?? g['id'] ?? ''} ${g['platform'] ?? ''}'
                .toLowerCase()
                .contains(q))
        .take(20)
        .toList();
    final matchedPlayers = _players
        .where((p) =>
            q.isEmpty ||
            '${p['nickname'] ?? p['name'] ?? ''} ${p['userId'] ?? p['id'] ?? ''} ${p['platform'] ?? ''}'
                .toLowerCase()
                .contains(q))
        .take(20)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('ai.tools'),
          footer: '${context.tr('ai.tools_desc')}\n${context.tr('ai.tools_note')}',
          children: [
            StudioGroupedRow(
              title: context.tr('ai.tools'),
              trailing: V2Switch(
                value: t['enabled'] == true,
                onChanged: widget.saving
                    ? null
                    : (v) => widget.onPatchTools({'enabled': v}),
              ),
            ),
            for (final (key, labelKey, defVal) in const [
              ('roll_dice', 'ai.tools_roll_dice', true),
              ('draw_deck', 'ai.tools_draw_deck', true),
              ('get_attr', 'ai.tools_get_attr', true),
              ('set_attr', 'ai.tools_set_attr', false),
              ('run_command', 'ai.tools_run_command', true),
              ('search_help', 'ai.tools_search_help', true),
            ])
              StudioGroupedRow(
                title: context.tr(labelKey),
                trailing: V2Switch(
                  value: t.containsKey(key) ? t[key] == true : defVal,
                  onChanged: widget.saving
                      ? null
                      : (v) => widget.onPatchTools({key: v}),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _fieldLabel(
                            context, '${context.tr('ai.tools_max_rounds')} (1-6)'),
                        TextField(
                          controller: _maxRoundsCtrl,
                          keyboardType: TextInputType.number,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  V2Button(
                    size: V2ButtonSize.sm,
                    label: context.tr('common.save'),
                    onPressed: widget.saving
                        ? null
                        : () {
                            final r =
                                (int.tryParse(_maxRoundsCtrl.text.trim()) ?? 3)
                                    .clamp(1, 6);
                            widget.onPatchTools({'max_rounds': r});
                          },
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('ai.wl'),
          footer: wlEnabled && wlList.isEmpty
              ? context.tr('ai.wl_empty')
              : '${context.tr('ai.wl_desc')}\n${context.tr('ai.wl_note')}',
          children: [
            StudioGroupedRow(
              title: context.tr('ai.wl'),
              trailing: V2Switch(
                value: wlEnabled,
                onChanged: widget.saving ? null : widget.onToggleWhitelistEnabled,
              ),
            ),
            for (final item in wlList)
              StudioGroupedRow(
                title:
                    '${item['name']?.toString().isNotEmpty == true ? item['name'] : item['id']}',
                subtitle:
                    '${item['is_group'] == false ? context.tr('ai.wl_user') : context.tr('ai.wl_group')} · ${item['platform'] ?? ''}:${item['id'] ?? ''}',
                trailing: IconButton(
                  icon: Icon(LucideIcons.trash2,
                      size: 16, color: tokens.destructive),
                  onPressed: widget.saving
                      ? null
                      : () => widget.onRemoveWhitelistItem(item),
                ),
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
              title: context.tr('ai.wl_add'),
              titleColor: tokens.primary,
              showChevron: true,
              onTap: _openPicker,
            ),
            if (_pickerOpen)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StudioSearchField(
                      controller: _pickSearchCtrl,
                      hintText: context.tr('ai.wl_pick_ph'),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (_loadingTargets)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else ...[
                      const SizedBox(height: 8),
                      for (final g in matchedGroups)
                        StudioGroupedRow(
                          title: '${g['name'] ?? g['groupId'] ?? g['id']}',
                          subtitle:
                              '${context.tr('ai.wl_group')} · ${g['platform'] ?? ''}:${g['groupId'] ?? g['id'] ?? ''}',
                          trailing: Icon(LucideIcons.plus,
                              size: 16, color: tokens.primary),
                          onTap: () => widget.onAddWhitelistItem({
                            'platform': '${g['platform'] ?? ''}',
                            'id': '${g['groupId'] ?? g['id'] ?? ''}',
                            'is_group': true,
                            'name': '${g['name'] ?? ''}',
                          }),
                        ),
                      for (final p in matchedPlayers)
                        StudioGroupedRow(
                          title:
                              '${p['nickname'] ?? p['name'] ?? p['userId'] ?? p['id']}',
                          subtitle:
                              '${context.tr('ai.wl_user')} · ${p['platform'] ?? ''}:${p['userId'] ?? p['id'] ?? ''}',
                          trailing: Icon(LucideIcons.plus,
                              size: 16, color: tokens.primary),
                          onTap: () => widget.onAddWhitelistItem({
                            'platform': '${p['platform'] ?? ''}',
                            'id': '${p['userId'] ?? p['id'] ?? ''}',
                            'is_group': false,
                            'name': '${p['nickname'] ?? p['name'] ?? ''}',
                          }),
                        ),
                      if (matchedGroups.isEmpty && matchedPlayers.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            context.tr('ai.wl_pick_none'),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: tokens.mutedForeground,
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 12),
                    _fieldLabel(
                        context, context.tr('app_native.ai_cfg.add_whitelist_manual')),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _manualPlatCtrl,
                            decoration: InputDecoration(
                              hintText: context.tr('app_native.ai_cfg.platform_label'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _manualIdCtrl,
                            decoration: InputDecoration(
                              hintText: context.tr('app_native.ai_cfg.target_id_label'),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _manualNameCtrl,
                      decoration: InputDecoration(
                        hintText: context.tr('app_native.ai_cfg.display_name_label'),
                      ),
                    ),
                    StudioGroupedRow(
                      title: context.tr('app_native.ai_cfg.is_group_label'),
                      trailing: V2Switch(
                        value: _manualIsGroup,
                        onChanged: (v) => setState(() => _manualIsGroup = v),
                      ),
                    ),
                    const SizedBox(height: 8),
                    V2Button(
                      size: V2ButtonSize.sm,
                      label: context.tr('ai.wl_add'),
                      onPressed: () async {
                        final id = _manualIdCtrl.text.trim();
                        if (id.isEmpty) return;
                        final ok = await widget.onAddWhitelistItem({
                          'platform': _manualPlatCtrl.text.trim(),
                          'id': id,
                          'is_group': _manualIsGroup,
                          'name': _manualNameCtrl.text.trim(),
                        });
                        if (ok && mounted) {
                          _manualIdCtrl.clear();
                          _manualNameCtrl.clear();
                        }
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// ── 8. Polish & Translate Section (Dedicated Forms with `prompt`!) ───────────

class AiPolishTranslateSection extends StatefulWidget {
  const AiPolishTranslateSection({
    super.key,
    required this.polish,
    required this.translate,
    required this.defaults,
    required this.saving,
    required this.onPatchAi,
    required this.onOpenUsage,
  });

  final Map<String, dynamic> polish;
  final Map<String, dynamic> translate;
  final Map<String, dynamic> defaults;
  final bool saving;
  final Future<bool> Function(Map<String, dynamic> patch) onPatchAi;
  final void Function(String usageKey) onOpenUsage;

  @override
  State<AiPolishTranslateSection> createState() =>
      _AiPolishTranslateSectionState();
}

class _AiPolishTranslateSectionState extends State<AiPolishTranslateSection> {
  // Polish
  late bool _polishEnabled;
  late String _polishMode;
  late Map<String, bool> _polishCov;
  late TextEditingController _polishPersonaCtrl;
  late TextEditingController _polishPromptCtrl;

  // Translate
  late bool _transEnabled;
  late Map<String, bool> _transCov;
  late TextEditingController _transPromptCtrl;
  late List<Map<String, dynamic>> _langs;
  final TextEditingController _newLangNameCtrl = TextEditingController();
  final TextEditingController _newLangKwCtrl = TextEditingController();

  bool _dirty = false;

  static const _covKeys = ['roll', 'deck', 'fun', 'custom', 'plugin'];

  @override
  void initState() {
    super.initState();
    _polishPersonaCtrl = TextEditingController();
    _polishPromptCtrl = TextEditingController();
    _transPromptCtrl = TextEditingController();
    _loadFromProps();
  }

  @override
  void didUpdateWidget(covariant AiPolishTranslateSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dirty &&
        (!aiDeepEquals(oldWidget.polish, widget.polish) ||
            !aiDeepEquals(oldWidget.translate, widget.translate))) {
      _loadFromProps();
    }
  }

  void _loadFromProps() {
    final p = widget.polish;
    _polishEnabled = p['enabled'] == true;
    _polishMode = p['mode'] == 'rp' ? 'rp' : 'text';
    final pCov = p['cov'] is Map ? p['cov'] as Map : const {};
    _polishCov = {
      'roll': pCov['roll'] != false,
      'deck': pCov['deck'] == true,
      'fun': pCov['fun'] == true,
      'custom': pCov['custom'] == true,
      'plugin': pCov['plugin'] == true,
    };
    _polishPersonaCtrl.text = '${p['persona'] ?? ''}';
    _polishPromptCtrl.text = '${p['prompt'] ?? ''}';

    final tr = widget.translate;
    _transEnabled = tr['enabled'] == true;
    final tCov = tr['cov'] is Map ? tr['cov'] as Map : const {};
    _transCov = {
      for (final k in _covKeys) k: tCov[k] != false,
    };
    _transPromptCtrl.text = '${tr['prompt'] ?? ''}';
    _langs = tr['langs'] is List
        ? (tr['langs'] as List)
            .whereType<Map>()
            .map((e) => aiDeepCopyMap(e))
            .toList()
        : <Map<String, dynamic>>[];
    _dirty = false;
  }

  @override
  void dispose() {
    _polishPersonaCtrl.dispose();
    _polishPromptCtrl.dispose();
    _transPromptCtrl.dispose();
    _newLangNameCtrl.dispose();
    _newLangKwCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final nextPolish = {
      'enabled': _polishEnabled,
      'mode': _polishMode,
      'persona': _polishPersonaCtrl.text,
      'prompt': _polishPromptCtrl.text,
      'cov': Map<String, dynamic>.from(_polishCov),
    };
    final nextTrans = {
      'enabled': _transEnabled,
      'prompt': _transPromptCtrl.text,
      'cov': Map<String, dynamic>.from(_transCov),
      'langs': _langs,
    };
    final patch = <String, dynamic>{};
    final pDiff = aiDiffPatch(widget.polish, nextPolish);
    if (pDiff.isNotEmpty) patch['polish'] = pDiff;
    final tDiff = aiDiffPatch(widget.translate, nextTrans);
    if (tDiff.isNotEmpty) patch['translate'] = tDiff;
    if (patch.isEmpty) {
      showExtToast(context, context.tr('app_native.ai_cfg.no_changes'));
      return;
    }
    final ok = await widget.onPatchAi(patch);
    if (ok && mounted) {
      setState(() => _dirty = false);
      showExtToast(context, context.tr('app_native.ai_cfg.saved'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final defaultPolishKey =
        _polishMode == 'rp' ? 'polish_rp' : 'polish_text';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('ai.polish'),
          footer: '${context.tr('ai.polish_desc')}\n${context.tr('ai.polish_note')}',
          children: [
            StudioGroupedRow(
              title: context.tr('ai.polish'),
              trailing: V2Switch(
                value: _polishEnabled,
                onChanged: (v) => setState(() {
                  _polishEnabled = v;
                  _dirty = true;
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.usage_polish'),
              value: context.tr('ai.usage_goto'),
              showChevron: true,
              onTap: () => widget.onOpenUsage('polish'),
            ),
            StudioGroupedRow(
              title: context.tr('ai.polish_mode_text'),
              trailing: _polishMode == 'text'
                  ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                  : null,
              onTap: () => setState(() {
                _polishMode = 'text';
                _dirty = true;
              }),
            ),
            StudioGroupedRow(
              title: context.tr('ai.polish_mode_rp'),
              trailing: _polishMode == 'rp'
                  ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                  : null,
              onTap: () => setState(() {
                _polishMode = 'rp';
                _dirty = true;
              }),
            ),
            for (final k in _covKeys)
              StudioGroupedRow(
                title: context.tr('ai.cov_$k'),
                trailing: V2Switch(
                  value: _polishCov[k] == true,
                  onChanged: (v) => setState(() {
                    _polishCov[k] = v;
                    _dirty = true;
                  }),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _fieldLabel(context, context.tr('ai.polish_persona')),
                  TextField(
                    controller: _polishPersonaCtrl,
                    decoration: InputDecoration(
                        hintText: context.tr('ai.polish_persona_ph')),
                    onChanged: (_) => _dirty = true,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.tr('ai.polish_prompt'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ),
                      if ('${widget.defaults[defaultPolishKey] ?? ''}'.isNotEmpty)
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.sm,
                          label: context.tr('ai.load_default'),
                          onPressed: () {
                            setState(() {
                              _polishPromptCtrl.text =
                                  '${widget.defaults[defaultPolishKey]}';
                              _dirty = true;
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _polishPromptCtrl,
                    minLines: 3,
                    maxLines: 8,
                    decoration: InputDecoration(
                        hintText: context.tr('ai.polish_prompt_ph')),
                    onChanged: (_) => _dirty = true,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('ai.trans'),
          footer: '${context.tr('ai.trans_desc')}\n${context.tr('ai.trans_note')}',
          children: [
            StudioGroupedRow(
              title: context.tr('ai.trans'),
              trailing: V2Switch(
                value: _transEnabled,
                onChanged: (v) => setState(() {
                  _transEnabled = v;
                  _dirty = true;
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('ai.usage_translate'),
              value: context.tr('ai.usage_goto'),
              showChevron: true,
              onTap: () => widget.onOpenUsage('translate'),
            ),
            for (final k in _covKeys)
              StudioGroupedRow(
                title: context.tr('ai.cov_$k'),
                trailing: V2Switch(
                  value: _transCov[k] == true,
                  onChanged: (v) => setState(() {
                    _transCov[k] = v;
                    _dirty = true;
                  }),
                ),
              ),
            if (_langs.isEmpty)
              StudioGroupedRow(title: context.tr('ai.trans_no_langs'))
            else
              for (var i = 0; i < _langs.length; i++)
                StudioGroupedRow(
                  title: '${_langs[i]['name'] ?? ''}',
                  subtitle: _langs[i]['keywords'] is List
                      ? (_langs[i]['keywords'] as List).join(', ')
                      : '',
                  trailing: IconButton(
                    icon: Icon(LucideIcons.trash2,
                        size: 16, color: tokens.destructive),
                    onPressed: () => setState(() {
                      _langs.removeAt(i);
                      _dirty = true;
                    }),
                  ),
                ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _fieldLabel(context, context.tr('ai.trans_langs')),
                  TextField(
                    controller: _newLangNameCtrl,
                    decoration: InputDecoration(
                        hintText: context.tr('ai.trans_lang_name')),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _newLangKwCtrl,
                    decoration: InputDecoration(
                        hintText: context.tr('ai.trans_lang_kw')),
                  ),
                  const SizedBox(height: 8),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    icon: LucideIcons.plus,
                    label: context.tr('common.add'),
                    onPressed: () {
                      final name = _newLangNameCtrl.text.trim();
                      if (name.isEmpty) return;
                      setState(() {
                        _langs.add({
                          'name': name,
                          'keywords': aiSplitCommaList(_newLangKwCtrl.text),
                        });
                        _newLangNameCtrl.clear();
                        _newLangKwCtrl.clear();
                        _dirty = true;
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.tr('ai.trans_prompt'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ),
                      if ('${widget.defaults['translate'] ?? ''}'.isNotEmpty)
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.sm,
                          label: context.tr('ai.load_default'),
                          onPressed: () {
                            setState(() {
                              _transPromptCtrl.text =
                                  '${widget.defaults['translate']}';
                              _dirty = true;
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _transPromptCtrl,
                    minLines: 3,
                    maxLines: 8,
                    decoration: InputDecoration(
                        hintText: context.tr('ai.trans_prompt_ph')),
                    onChanged: (_) => _dirty = true,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: widget.saving
              ? context.tr('app_native.ui.ai.s092')
              : context.tr('app_native.ui.ai.s130'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: widget.saving,
          onPressed: widget.saving ? null : _save,
        ),
      ],
    );
  }
}

// ── 9. AI Memory Detail & Optimistic-Lock Editor ─────────────────────────────

class AiMemoryEditorSubPage extends StatefulWidget {
  const AiMemoryEditorSubPage({
    super.key,
    required this.api,
    required this.kind,
    required this.item,
    required this.dirty,
    required this.onChanged,
  });

  final CoreApiClient api;
  final String kind;
  final Map<String, dynamic> item;
  final ValueNotifier<bool> dirty;
  final Future<void> Function() onChanged;

  @override
  State<AiMemoryEditorSubPage> createState() => _AiMemoryEditorSubPageState();
}

class _AiMemoryEditorSubPageState extends State<AiMemoryEditorSubPage> {
  late Map<String, dynamic> _detail;
  late TextEditingController _contentCtrl;
  late String _baselineContent;
  bool? _baselineApproved;
  bool? _approved;
  bool _loadingDetail = false;
  bool _saving = false;
  String? _conflictMessage;

  bool get _isAlias => widget.kind == 'alias';

  @override
  void initState() {
    super.initState();
    _detail = aiDeepCopyMap(widget.item);
    _baselineContent = '${_detail['content'] ?? ''}';
    final meta = _detail['meta'] is Map ? _detail['meta'] as Map : null;
    _baselineApproved = _isAlias ? (meta?['approved'] == true) : null;
    _approved = _baselineApproved;
    _contentCtrl = TextEditingController(text: _baselineContent)
      ..addListener(_syncDirty);
    widget.dirty.value = false;
    _fetchDetail();
  }

  @override
  void dispose() {
    _contentCtrl.dispose();
    super.dispose();
  }

  void _syncDirty() {
    widget.dirty.value =
        _contentCtrl.text != _baselineContent || _approved != _baselineApproved;
  }

  Future<void> _fetchDetail({bool resetDraft = false}) async {
    final id = _detail['id'];
    if (id == null) return;
    setState(() => _loadingDetail = true);
    try {
      final res = await widget.api.getJson(
        '/api/system/ai/memory?kind=${Uri.encodeQueryComponent(widget.kind)}&id=${Uri.encodeQueryComponent('$id')}',
      );
      if (!mounted) return;
      final items = extractExtMaps(res, ['items', 'memories']);
      if (items.isNotEmpty) {
        final fresh = items.first;
        final freshMeta = fresh['meta'] is Map ? fresh['meta'] as Map : null;
        setState(() {
          _detail = fresh;
          if (resetDraft || !widget.dirty.value) {
            _baselineContent = '${fresh['content'] ?? ''}';
            _contentCtrl.text = _baselineContent;
            if (_isAlias) {
              _baselineApproved = freshMeta?['approved'] == true;
              _approved = _baselineApproved;
            }
            _conflictMessage = null;
            widget.dirty.value = false;
          }
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingDetail = false);
    }
  }

  Future<void> _save({bool? overrideApproved}) async {
    final nextApproved = overrideApproved ?? _approved;
    final contentChanged = _contentCtrl.text != _baselineContent;
    final approvedChanged = _isAlias && nextApproved != _baselineApproved;
    if (!contentChanged && !approvedChanged) {
      showExtToast(context, context.tr('app_native.ai_cfg.no_changes'));
      return;
    }
    setState(() {
      _saving = true;
      _conflictMessage = null;
    });
    try {
      final body = <String, dynamic>{
        'id': _detail['id'],
        'content': _contentCtrl.text,
        'previous_content': _baselineContent,
        if (_isAlias && nextApproved != null) 'approved': nextApproved,
        if (_isAlias && _baselineApproved != null)
          'previous_approved': _baselineApproved,
      };
      await widget.api.putJson('/api/system/ai/memory', body: body);
      if (!mounted) return;
      _baselineContent = _contentCtrl.text;
      if (_isAlias) {
        _baselineApproved = nextApproved;
        _approved = nextApproved;
      }
      widget.dirty.value = false;
      await widget.onChanged();
      if (mounted) {
        showExtToast(context, context.tr('app_native.ai_cfg.saved'));
      }
    } catch (e) {
      if (!mounted) return;
      final msg = '$e';
      if (msg.contains('changed') || msg.contains('reload')) {
        // Keep user draft intact!
        setState(() {
          _conflictMessage = context.tr('app_native.ai_cfg.memory_conflict');
        });
      } else {
        showExtToast(context, msg);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showConfirmDialog(
      context,
      title: context.tr('ai.memory_delete'),
      message: context.tr('ai.memory_delete_desc'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.api.deleteJson(
        '/api/system/ai/memory?id=${Uri.encodeQueryComponent('${_detail['id']}')}',
      );
      widget.dirty.value = false;
      await widget.onChanged();
    } catch (e) {
      if (mounted) showExtToast(context, '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final meta = _detail['meta'] is Map
        ? Map<String, dynamic>.from(_detail['meta'] as Map)
        : const <String, dynamic>{};
    final source = _detail['source'] is Map
        ? Map<String, dynamic>.from(_detail['source'] as Map)
        : null;
    final revisions = meta['previous'] is List
        ? (meta['previous'] as List).whereType<Map>().toList()
        : const <Map>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_conflictMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tokens.warning.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(tokens.r(10)),
              border: Border.all(color: tokens.warning.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _conflictMessage!,
                    style: TextStyle(fontSize: 13, color: tokens.foreground),
                  ),
                ),
                const SizedBox(width: 8),
                V2Button(
                  size: V2ButtonSize.sm,
                  variant: V2ButtonVariant.outline,
                  label: context.tr('app_native.ai_cfg.reload_latest'),
                  onPressed: () => _fetchDetail(resetDraft: true),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        StudioGroupedSection(
          title: '${_detail['scope_id'] ?? context.tr('app_native.ui.ai.f01')}',
          footer: widget.kind == 'fact'
              ? context.tr('ai.memory_embed_edit')
              : null,
          children: [
            StudioGroupedRow(
              title: context.tr('ai.memory_hits', {'count': '${_detail['hits'] ?? 0}'}),
              value: _loadingDetail ? '...' : '${_detail['kind'] ?? widget.kind}',
            ),
            if (_isAlias)
              StudioGroupedRow(
                title: '${meta['term'] ?? ''}',
                value: _approved == true
                    ? context.tr('ai.term_active')
                    : context.tr('ai.term_pending'),
                trailing: V2Button(
                  size: V2ButtonSize.sm,
                  variant: _approved == true
                      ? V2ButtonVariant.outline
                      : V2ButtonVariant.primary,
                  label: _approved == true
                      ? context.tr('ai.term_disable')
                      : context.tr('ai.term_approve'),
                  onPressed: _saving
                      ? null
                      : () => _save(overrideApproved: _approved != true),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _fieldLabel(context, context.tr('ai.memory_content')),
                  TextField(
                    controller: _contentCtrl,
                    minLines: 4,
                    maxLines: 12,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (source != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            title: context.tr('ai.memory_source'),
            children: [
              StudioGroupedRow(
                title: '${source['sender'] ?? ''}',
                subtitle: '${source['text'] ?? ''}',
              ),
            ],
          ),
        ],
        if (revisions.isNotEmpty) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            title: context.tr('ai.memory_revisions'),
            children: [
              for (final rev in revisions)
                StudioGroupedRow(
                  title: '${rev['text'] ?? ''}',
                  subtitle: '${rev['source'] ?? ''}',
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        V2Button(
          label: _saving
              ? context.tr('app_native.ui.ai.s092')
              : context.tr('common.save'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : () => _save(),
        ),
        const SizedBox(height: 14),
        StudioGroupedSection(
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.trash2,
                  size: 18, color: tokens.destructive),
              title: context.tr('common.delete'),
              destructive: true,
              onTap: _saving ? null : _delete,
            ),
          ],
        ),
      ],
    );
  }
}

// ── 10. Knowledge Base Settings, Search & Entry Editors ──────────────────────

class AiKbSettingsSubPage extends StatefulWidget {
  const AiKbSettingsSubPage({
    super.key,
    required this.initial,
    required this.hasEmbedModel,
    required this.dirty,
    required this.onSave,
  });

  final Map<String, dynamic> initial;
  final bool hasEmbedModel;
  final ValueNotifier<bool> dirty;
  final Future<bool> Function(Map<String, dynamic> patch) onSave;

  @override
  State<AiKbSettingsSubPage> createState() => _AiKbSettingsSubPageState();
}

class _AiKbSettingsSubPageState extends State<AiKbSettingsSubPage> {
  late bool _enabled;
  late bool _sourceHelp;
  late bool _sourceDocs;
  late bool _sourceCustom;
  late final TextEditingController _topKCtrl;
  late final TextEditingController _maxCharsCtrl;
  late double _minScore;
  late bool _faqDirect;
  late double _faqThreshold;
  late bool _semantic;
  late Map<String, dynamic> _initialNorm;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ini = widget.initial;
    final src = ini['sources'] is Map ? ini['sources'] as Map : const {};
    _enabled = ini['enabled'] != false;
    _sourceHelp = src['help'] != false;
    _sourceDocs = src['docs'] != false;
    _sourceCustom = src['custom'] != false;
    _topKCtrl = TextEditingController(
      text: '${(ini['top_k'] as num?)?.toInt() ?? 3}',
    );
    _maxCharsCtrl = TextEditingController(
      text: '${(ini['max_chars'] as num?)?.toInt() ?? 1200}',
    );
    _minScore = ((ini['min_score'] as num?)?.toDouble() ?? 0.45)
        .clamp(0.05, 1.0);
    _faqDirect = ini['faq_direct'] != false;
    _faqThreshold = ((ini['faq_threshold'] as num?)?.toDouble() ?? 0.6)
        .clamp(0.3, 1.0);
    _semantic = ini['semantic'] == true;
    _initialNorm = _currentMap();
    _topKCtrl.addListener(_syncDirty);
    _maxCharsCtrl.addListener(_syncDirty);
    widget.dirty.value = false;
  }

  @override
  void dispose() {
    _topKCtrl.dispose();
    _maxCharsCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _currentMap() => aiBuildKbSettings(
        existing: widget.initial,
        enabled: _enabled,
        sourceHelp: _sourceHelp,
        sourceDocs: _sourceDocs,
        sourceCustom: _sourceCustom,
        topK: int.tryParse(_topKCtrl.text.trim()) ?? 3,
        minScore: _minScore,
        maxChars: int.tryParse(_maxCharsCtrl.text.trim()) ?? 1200,
        faqDirect: _faqDirect,
        faqThreshold: _faqThreshold,
        semantic: _semantic,
      );

  void _syncDirty() {
    widget.dirty.value = !aiDeepEquals(_initialNorm, _currentMap());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('knowledge.enable'),
          footer: context.tr('knowledge.enable_desc'),
          children: [
            StudioGroupedRow(
              title: context.tr('knowledge.enable'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() {
                  _enabled = v;
                  _syncDirty();
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('knowledge.sources'),
          footer: context.tr('knowledge.sources_desc'),
          children: [
            StudioGroupedRow(
              title: context.tr('knowledge.source_help'),
              trailing: V2Switch(
                value: _sourceHelp,
                onChanged: (v) => setState(() {
                  _sourceHelp = v;
                  _syncDirty();
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('knowledge.source_docs'),
              trailing: V2Switch(
                value: _sourceDocs,
                onChanged: (v) => setState(() {
                  _sourceDocs = v;
                  _syncDirty();
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('knowledge.source_custom'),
              trailing: V2Switch(
                value: _sourceCustom,
                onChanged: (v) => setState(() {
                  _sourceCustom = v;
                  _syncDirty();
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.ai.s131'),
          footer: context.tr('knowledge.cost_note'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _fieldLabel(
                    context,
                    context.tr('knowledge.top_k'),
                    helper: context.tr('knowledge.top_k_desc'),
                  ),
                  TextField(
                    controller: _topKCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel(
                    context,
                    context.tr('knowledge.max_chars'),
                    helper: context.tr('knowledge.max_chars_desc'),
                  ),
                  TextField(
                    controller: _maxCharsCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  _sliderRow(
                    context,
                    tokens,
                    label: context.tr('knowledge.min_score'),
                    value: _minScore,
                    min: 0.05,
                    max: 1.0,
                    divisions: 19,
                    onChanged: (v) => setState(() {
                      _minScore = v;
                      _syncDirty();
                    }),
                  ),
                ],
              ),
            ),
            StudioGroupedRow(
              title: context.tr('knowledge.faq_direct'),
              subtitle: context.tr('knowledge.faq_direct_desc'),
              trailing: V2Switch(
                value: _faqDirect,
                onChanged: (v) => setState(() {
                  _faqDirect = v;
                  _syncDirty();
                }),
              ),
            ),
            if (_faqDirect)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: _sliderRow(
                  context,
                  tokens,
                  label: context.tr('knowledge.faq_threshold'),
                  value: _faqThreshold,
                  min: 0.3,
                  max: 1.0,
                  divisions: 14,
                  onChanged: (v) => setState(() {
                    _faqThreshold = v;
                    _syncDirty();
                  }),
                ),
              ),
            StudioGroupedRow(
              title: context.tr('knowledge.semantic'),
              subtitle: widget.hasEmbedModel
                  ? context.tr('knowledge.semantic_desc')
                  : context.tr('knowledge.semantic_need_model'),
              trailing: V2Switch(
                value: _semantic,
                onChanged: widget.hasEmbedModel
                    ? (v) => setState(() {
                          _semantic = v;
                          _syncDirty();
                        })
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving
              ? context.tr('app_native.ui.ai.s092')
              : context.tr('app_native.ui.ai.s134'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving
              ? null
              : () async {
                  final next = _currentMap();
                  final diff = aiDiffPatch(_initialNorm, next);
                  if (diff.isEmpty) {
                    widget.dirty.value = false;
                    showExtToast(
                        context, context.tr('app_native.ai_cfg.no_changes'));
                    return;
                  }
                  setState(() => _saving = true);
                  try {
                    final ok = await widget.onSave(diff);
                    if (ok) widget.dirty.value = false;
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
        ),
      ],
    );
  }
}

class AiKbSearchSubPage extends StatefulWidget {
  const AiKbSearchSubPage({
    super.key,
    required this.api,
    required this.settings,
  });

  final CoreApiClient api;
  final Map<String, dynamic> settings;

  @override
  State<AiKbSearchSubPage> createState() => _AiKbSearchSubPageState();
}

class _AiKbSearchSubPageState extends State<AiKbSearchSubPage> {
  final TextEditingController _ctrl = TextEditingController();
  Map<String, dynamic>? _result;
  bool _showBelow = false;
  bool _searching = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final q = _ctrl.text.trim();
    if (q.isEmpty) return;
    setState(() => _searching = true);
    try {
      final cleanSettings = aiDeepCopyMap(widget.settings)
        ..remove('topK')
        ..remove('threshold');
      final res = await widget.api.postJson(
        '/api/knowledge/search',
        body: {'query': q, 'settings': cleanSettings},
      );
      if (!mounted) return;
      setState(() {
        _result = res is Map ? Map<String, dynamic>.from(res) : {};
        _showBelow = false;
      });
    } catch (e) {
      if (mounted) {
        showExtToast(context, context.tr('app_native.ui.ai.s135', {'p0': '$e'}));
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final res = _result;
    final hits = res == null ? const <Map<String, dynamic>>[] : extractExtMaps(res, ['hits', 'results']);
    final below = res != null && res['below'] is List
        ? (res['below'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];
    final faq = res?['faq'] is Map
        ? Map<String, dynamic>.from(res!['faq'] as Map)
        : null;
    final faqSim = (res?['faqSimilarity'] as num?)?.toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('knowledge.test_title'),
          footer: context.tr('knowledge.test_desc'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: StudioSearchField(
                      controller: _ctrl,
                      hintText: context.tr('knowledge.test_ph'),
                      onSubmitted: (_) => _run(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    size: V2ButtonSize.sm,
                    label: _searching
                        ? context.tr('app_native.ui.ai.s138')
                        : context.tr('knowledge.test_run'),
                    loading: _searching,
                    onPressed: _searching ? null : _run,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (res != null) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '${context.tr('knowledge.test_stats', {
                'scanned': '${res['scanned'] ?? 0}',
                'ms': '${res['elapsedMs'] ?? 0}',
                'hits': '${hits.length}',
              })} ${res['injectedChars'] != null ? context.tr('knowledge.test_injected', {'count': '${res['injectedChars']}'}) : ''}',
              style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
            ),
          ),
          if (faq != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.success.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(tokens.r(10)),
                border: Border.all(color: tokens.success.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.tr('knowledge.faq_hit', {
                      'title': '${faq['title'] ?? ''}',
                      'value': (faqSim ?? 0).toStringAsFixed(2),
                    }),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: tokens.success,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('${faq['text'] ?? ''}'),
                ],
              ),
            ),
          ] else if (faqSim != null && faqSim > 0) ...[
            const SizedBox(height: 6),
            Text(
              context.tr('knowledge.faq_miss', {'value': faqSim.toStringAsFixed(2)}),
              style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
            ),
          ],
          const SizedBox(height: 12),
          if (hits.isEmpty)
            V2EmptyState(
              icon: LucideIcons.searchX,
              title: context.tr('knowledge.test_none'),
            )
          else
            StudioGroupedSection(
              title: '${hits.length}',
              children: [
                for (final h in hits) _buildHitRow(context, h),
              ],
            ),
          if (below.isNotEmpty) ...[
            const SizedBox(height: 12),
            StudioGroupedSection(
              children: [
                StudioGroupedRow(
                  title: context.tr('knowledge.test_below',
                      {'count': '${below.length}'}),
                  showChevron: true,
                  onTap: () => setState(() => _showBelow = !_showBelow),
                ),
                if (_showBelow)
                  for (final h in below) _buildHitRow(context, h),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildHitRow(BuildContext context, Map<String, dynamic> h) {
    final cov = (h['coverage'] as num?)?.toDouble();
    final sem = (h['semantic'] as num?)?.toDouble();
    final score = (h['score'] as num?)?.toDouble();
    final meta = <String>[
      if (h['source'] != null) '${h['source']}',
      if (score != null) score.toStringAsFixed(2),
      if (cov != null)
        context.tr('knowledge.coverage', {'value': '${(cov * 100).round()}%'}),
      if (sem != null && sem > 0)
        context.tr('knowledge.semantic_value', {'value': sem.toStringAsFixed(2)}),
    ].join(' · ');
    return StudioGroupedRow(
      title: '${h['title'] ?? context.tr('knowledge.untitled')}',
      subtitle: '$meta\n${h['text'] ?? ''}',
    );
  }
}

class AiKbEntryEditorSubPage extends StatefulWidget {
  const AiKbEntryEditorSubPage({
    super.key,
    required this.existing,
    required this.dirty,
    required this.onSave,
    this.onDelete,
  });

  final Map<String, dynamic>? existing;
  final ValueNotifier<bool> dirty;
  final Future<bool> Function(Map<String, dynamic> body) onSave;
  final Future<bool> Function()? onDelete;

  @override
  State<AiKbEntryEditorSubPage> createState() => _AiKbEntryEditorSubPageState();
}

class _AiKbEntryEditorSubPageState extends State<AiKbEntryEditorSubPage> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _tagsCtrl;
  late final TextEditingController _questionsCtrl;
  late final TextEditingController _contentCtrl;
  late bool _direct;
  late bool _enabled;
  late Map<String, dynamic> _initialPayload;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _titleCtrl = TextEditingController(
      text: '${ex?['title'] ?? ex?['topic'] ?? ''}',
    );
    _tagsCtrl = TextEditingController(
      text: ex?['tags'] is List
          ? (ex!['tags'] as List).join(', ')
          : '${ex?['tags'] ?? ''}',
    );
    _questionsCtrl = TextEditingController(
      text: ex?['questions'] is List
          ? (ex!['questions'] as List).join('\n')
          : '',
    );
    _contentCtrl = TextEditingController(
      text: '${ex?['content'] ?? ex?['text'] ?? ''}',
    );
    _direct = ex?['direct'] == true;
    _enabled = ex?['enabled'] != false;
    _initialPayload = _buildPayload();
    for (final c in [_titleCtrl, _tagsCtrl, _questionsCtrl, _contentCtrl]) {
      c.addListener(_syncDirty);
    }
    widget.dirty.value = false;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _tagsCtrl.dispose();
    _questionsCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _buildPayload() => aiBuildKbEntryPayload(
        existing: widget.existing,
        title: _titleCtrl.text,
        content: _contentCtrl.text,
        tags: aiSplitCommaList(_tagsCtrl.text),
        questions: aiSplitLineList(_questionsCtrl.text),
        direct: _direct,
        enabled: _enabled,
      );

  void _syncDirty() {
    widget.dirty.value = !aiDeepEquals(_initialPayload, _buildPayload());
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showConfirmDialog(
      context,
      title: context.tr('knowledge.delete_title'),
      message: context.tr('knowledge.delete_confirm', {
        'title': _titleCtrl.text.trim().isEmpty
            ? context.tr('knowledge.untitled')
            : _titleCtrl.text.trim(),
      }),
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
          title: widget.existing == null
              ? context.tr('knowledge.add')
              : context.tr('knowledge.edit'),
          children: [
            StudioGroupedRow(
              title: context.tr('common.enabled'),
              trailing: V2Switch(
                value: _enabled,
                onChanged: (v) => setState(() {
                  _enabled = v;
                  _syncDirty();
                }),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('knowledge.direct'),
              subtitle: context.tr('knowledge.direct_desc'),
              trailing: V2Switch(
                value: _direct,
                onChanged: (v) => setState(() {
                  _direct = v;
                  _syncDirty();
                }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _fieldLabel(context, context.tr('knowledge.title')),
                  TextField(
                    controller: _titleCtrl,
                    decoration:
                        InputDecoration(hintText: context.tr('knowledge.title_ph')),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel(context, context.tr('knowledge.tags')),
                  TextField(
                    controller: _tagsCtrl,
                    decoration:
                        InputDecoration(hintText: context.tr('knowledge.tags_ph')),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel(
                    context,
                    context.tr('knowledge.questions'),
                    helper: context.tr('knowledge.questions_desc'),
                  ),
                  TextField(
                    controller: _questionsCtrl,
                    minLines: 2,
                    maxLines: 6,
                    decoration: InputDecoration(
                        hintText: context.tr('knowledge.questions_ph')),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel(context, context.tr('knowledge.content')),
                  TextField(
                    controller: _contentCtrl,
                    minLines: 6,
                    maxLines: 14,
                    decoration: InputDecoration(
                        hintText: context.tr('knowledge.content_ph')),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          label: _saving
              ? context.tr('app_native.ui.ai.s092')
              : context.tr('app_native.ui.ai.s150'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving
              ? null
              : () async {
                  if (_titleCtrl.text.trim().isEmpty &&
                      _contentCtrl.text.trim().isEmpty) {
                    showExtToast(context, context.tr('knowledge.entry_empty'));
                    return;
                  }
                  if (widget.existing != null && !widget.dirty.value) {
                    showExtToast(
                        context, context.tr('app_native.ai_cfg.no_changes'));
                    return;
                  }
                  setState(() => _saving = true);
                  try {
                    final ok = await widget.onSave(_buildPayload());
                    if (ok) widget.dirty.value = false;
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
        ),
        if (widget.onDelete != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(LucideIcons.trash2,
                    size: 18, color: tokens.destructive),
                title: context.tr('app_native.ui.ai.s152'),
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
