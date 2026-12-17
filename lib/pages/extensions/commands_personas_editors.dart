import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/adapter_sub_page.dart';
import '../../widgets/studio_drilldown.dart';
import '../../widgets/v2_ui.dart';
import 'modules_rules_decks_pages.dart';
import 'template_variables.dart';
import 'template_simulation.dart';
import 'template_preview.dart';

// ============================================================================
// Pure Weighted Template Codec (`@dicenext:weighted:v1\n`) & Persona Policy
// ============================================================================

const String kWeightedTemplatePrefix = '@dicenext:weighted:v1\n';
const int kMaxTemplateWeight = 999999;

class WeightedTemplateVariant {
  WeightedTemplateVariant({required this.text, this.weight = 1});

  String text;
  int weight;

  Map<String, dynamic> toJson() => {'text': text, 'weight': weight};

  WeightedTemplateVariant copy() =>
      WeightedTemplateVariant(text: text, weight: weight);
}

List<WeightedTemplateVariant> readTemplateVariants(String value) {
  if (value.startsWith(kWeightedTemplatePrefix)) {
    try {
      final decoded =
          jsonDecode(value.substring(kWeightedTemplatePrefix.length));
      if (decoded is List && decoded.isNotEmpty && decoded.length <= 256) {
        final out = <WeightedTemplateVariant>[];
        var valid = true;
        for (final entry in decoded) {
          if (entry is Map &&
              entry['text'] is String &&
              entry['weight'] is num) {
            out.add(WeightedTemplateVariant(
              text: entry['text'] as String,
              weight: (entry['weight'] as num).toInt(),
            ));
          } else {
            valid = false;
            break;
          }
        }
        if (valid && out.isNotEmpty) return out;
      }
    } catch (_) {
      // Malformed container falls back to literal plain text.
    }
  }
  return [WeightedTemplateVariant(text: value, weight: 1)];
}

/// Preserves single plain string when there is one variant of weight 1;
/// otherwise writes `@dicenext:weighted:v1\n[...]`.
String writeTemplateVariants(List<WeightedTemplateVariant> items) {
  if (items.isEmpty) return '';
  if (items.length == 1 && items.first.weight == 1) {
    return items.first.text;
  }
  return '$kWeightedTemplatePrefix${jsonEncode([for (final v in items) v.toJson()])}';
}

String templateDisplaySummary(String value) =>
    readTemplateVariants(value).map((e) => e.text).join(' / ');

bool validTemplateWeights(List<WeightedTemplateVariant> items) {
  if (items.isEmpty || items.length > 256) return false;
  var hasPositive = false;
  for (final item in items) {
    if (item.weight < 0 || item.weight > kMaxTemplateWeight) return false;
    if (item.weight > 0) hasPositive = true;
  }
  return hasPositive;
}

List<double> templateVariantProbabilities(
    List<WeightedTemplateVariant> items) {
  final total =
      items.fold<int>(0, (sum, e) => sum + (e.weight > 0 ? e.weight : 0));
  if (total <= 0) return List<double>.filled(items.length, 0);
  return [
    for (final e in items) e.weight > 0 ? (e.weight / total) * 100.0 : 0.0,
  ];
}

class AdapterPersonaPolicy {
  const AdapterPersonaPolicy({
    this.defaultPersonaId = 0,
    this.personaSelection = 'all',
    this.selectablePersonaIds = const [],
  });

  final int defaultPersonaId;
  final String personaSelection; // 'all' | 'selected' | 'none'
  final List<int> selectablePersonaIds;

  AdapterPersonaPolicy copyWith({
    int? defaultPersonaId,
    String? personaSelection,
    List<int>? selectablePersonaIds,
  }) =>
      AdapterPersonaPolicy(
        defaultPersonaId: defaultPersonaId ?? this.defaultPersonaId,
        personaSelection: personaSelection ?? this.personaSelection,
        selectablePersonaIds:
            selectablePersonaIds ?? List<int>.from(this.selectablePersonaIds),
      );

  bool equals(AdapterPersonaPolicy other) {
    if (defaultPersonaId != other.defaultPersonaId ||
        personaSelection != other.personaSelection) {
      return false;
    }
    final a = List<int>.from(selectablePersonaIds)..sort();
    final b = List<int>.from(other.selectablePersonaIds)..sort();
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

AdapterPersonaPolicy readAdapterPersonaPolicy(Map<String, dynamic> adapter) {
  final defaultId = (adapter['defaultPersonaId'] as num?)?.toInt() ?? 0;
  final rawSel = '${adapter['personaSelection'] ?? 'all'}';
  final sel = const {'all', 'selected', 'none'}.contains(rawSel) ? rawSel : 'all';
  final rawIds = adapter['selectablePersonaIds'];
  final ids = <int>[];
  if (rawIds is List) {
    for (final e in rawIds) {
      final n = int.tryParse('$e');
      if (n != null && n > 0 && !ids.contains(n)) ids.add(n);
    }
  }
  return AdapterPersonaPolicy(
    defaultPersonaId: defaultId > 0 ? defaultId : 0,
    personaSelection: sel,
    selectablePersonaIds: ids,
  );
}

Map<String, dynamic> serializeAdapterPersonaPolicy(
  AdapterPersonaPolicy policy,
) =>
    {
      'defaultPersonaId': policy.defaultPersonaId,
      'personaSelection': policy.personaSelection,
      'selectablePersonaIds': List<int>.from(policy.selectablePersonaIds),
    };

// ============================================================================
// Weighted Template Editor + Single Markdown Convert + Render Preview
// ============================================================================

class TemplateKeyEditorSubPage extends StatefulWidget {
  const TemplateKeyEditorSubPage({
    super.key,
    required this.templateKey,
    this.metadata = const {},
    this.inherited,
    required this.lang,
    required this.personaId,
    required this.format,
    required this.initialText,
    required this.canReset,
    required this.onSaved,
  });

  final String templateKey;
  final Map<String, dynamic> metadata;
  final TemplateSource? inherited;
  final String lang;
  final int? personaId;
  final String format;
  final String initialText;
  final bool canReset;
  final Future<void> Function() onSaved;

  @override
  State<TemplateKeyEditorSubPage> createState() =>
      _TemplateKeyEditorSubPageState();
}

class _TemplateKeyEditorSubPageState extends State<TemplateKeyEditorSubPage> {
  late List<WeightedTemplateVariant> _variants;
  late List<TextEditingController> _textCtrls;
  late List<TextEditingController> _weightCtrls;
  late String _format;
  bool _saving = false;
  bool _convertingMd = false;
  // The preview may be in its own route. Keep the async result in the
  // editor so reopening it or changing width does not lose the response.
  Timer? _debounce;
  int _revision = 0;
  int _seed = math.Random().nextInt(1 << 31);
  bool _forcePlain = false;
  bool _edited = false;
  final _preview = ValueNotifier<AsyncSnapshot<TemplateSimulation>>(
    const AsyncSnapshot.nothing(),
  );
  String _previewPlatform = 'qq_group';
  String _previewStyle = 'visual';

  @override
  void initState() {
    super.initState();
    final style = widget.metadata['presetStyle'];
    if (style is String &&
        const ['traditional', 'standard', 'visual'].contains(style)) {
      _previewStyle = style;
    }
    _format = widget.format == 'markdown' ? 'markdown' : 'plain';
    _initVariants(readTemplateVariants(widget.initialText));
    _schedulePreview();
  }

  void _initVariants(List<WeightedTemplateVariant> list) {
    _variants = list.isEmpty
        ? [WeightedTemplateVariant(text: '', weight: 1)]
        : [for (final v in list) v.copy()];
    _textCtrls = [
      for (final v in _variants) TextEditingController(text: v.text),
    ];
    _weightCtrls = [
      for (final v in _variants) TextEditingController(text: '${v.weight}'),
    ];
  }

  void _disposeControllers() {
    for (final c in _textCtrls) {
      c.dispose();
    }
    for (final c in _weightCtrls) {
      c.dispose();
    }
  }

  @override
  void dispose() {
    _disposeControllers();
    _debounce?.cancel();
    _preview.dispose();
    super.dispose();
  }

  void _syncFromControllers() {
    for (var i = 0; i < _variants.length; i++) {
      _variants[i].text = _textCtrls[i].text;
      _variants[i].weight = int.tryParse(_weightCtrls[i].text.trim()) ?? -1;
    }
  }

  void _addVariant() {
    setState(() {
      _variants.add(WeightedTemplateVariant(text: '', weight: 1));
      _textCtrls.add(TextEditingController());
      _weightCtrls.add(TextEditingController(text: '1'));
    });
    _schedulePreview(edited: true);
  }

  void _removeVariant(int index) {
    if (_variants.length <= 1) return;
    setState(() {
      _variants.removeAt(index);
      _textCtrls.removeAt(index).dispose();
      _weightCtrls.removeAt(index).dispose();
    });
    _schedulePreview(edited: true);
  }

  Future<void> _convertToMarkdown() async {
    _syncFromControllers();
    if (!validTemplateWeights(_variants)) return;
    setState(() => _convertingMd = true);
    try {
      final raw = await context.read<AppState>().api.postJson(
        '/api/templates/markdown-source',
        body: {'value': writeTemplateVariants(_variants)},
      );
      if (!mounted) return;
      final converted = raw is Map ? raw['value']?.toString() : null;
      if (converted != null) {
        _disposeControllers();
        setState(() {
          _initVariants(readTemplateVariants(converted));
          _format = 'markdown';
        });
        _schedulePreview(edited: true);
      }
    } catch (e) {
      if (mounted) showExtToast(context, '$e');
    } finally {
      if (mounted) setState(() => _convertingMd = false);
    }
  }

  void _schedulePreview({bool edited = false}) {
    _edited |= edited;
    _revision++;
    _debounce?.cancel();
    _preview.value = const AsyncSnapshot.waiting();
    _debounce = Timer(const Duration(milliseconds: 250), _runPreview);
  }

  Future<void> _runPreview({bool resample = false}) async {
    _debounce?.cancel();
    if (!mounted) return;
    final request = ++_revision;
    _syncFromControllers();
    if (!validTemplateWeights(_variants)) {
      _preview.value = const AsyncSnapshot.nothing();
      return;
    }
    if (resample) _seed = (_seed + 1) & 0xffffffff;
    final inherited = _edited ? null : widget.inherited;
    final items = inherited == null
        ? _variants
        : readTemplateVariants(inherited.value);
    if (inherited?.detail != null) {
      for (final item in items) {
        if (item.text.isNotEmpty) item.text += '\n{text:${inherited!.detail}}';
      }
    }
    _preview.value = const AsyncSnapshot.waiting();
    try {
      final raw = await context.read<AppState>().api.postJson(
        '/api/templates/preview',
        body: {
          'variants': [for (final v in items) v.toJson()],
          'format': inherited?.format ?? _format,
          'locale': widget.lang,
          'personaId': widget.personaId ?? 0,
          'platform': _previewPlatform,
          'style': _previewStyle,
          'forcePlain': _forcePlain,
          'simulation': {
            'version': 1,
            'key': widget.templateKey,
            'sourceKey': inherited?.key ?? widget.templateKey,
            'seed': _seed,
            if (widget.metadata['outcome'] is Map)
              'outcome': widget.metadata['outcome'],
          },
        },
      );
      if (!mounted || request != _revision) return;
      final result = TemplateSimulation.parse(raw);
      if (result == null) throw const FormatException();
      _preview.value = AsyncSnapshot.withData(ConnectionState.done, result);
    } catch (e) {
      if (mounted && request == _revision) {
        _preview.value = AsyncSnapshot.withError(ConnectionState.done, e);
      }
    }
  }

  Future<void> _save({bool reset = false}) async {
    if (_saving) return;
    _syncFromControllers();
    if (!reset && !validTemplateWeights(_variants)) {
      showExtToast(
        context,
        context.tr('app_native.template_tools.invalid_weights'),
      );
      return;
    }
    setState(() => _saving = true);
    final api = context.read<AppState>().api;
    final personaId = widget.personaId;
    final target = {'locale': widget.lang, 'key': widget.templateKey};
    try {
      if (reset) {
        if (personaId == null) {
          await api.deleteJson(
            '/api/templates/${Uri.encodeComponent(widget.lang)}/${Uri.encodeComponent(widget.templateKey)}',
          );
        } else {
          await api.deleteJson('/api/personas/$personaId/entries', body: target);
        }
      } else {
        final encoded = writeTemplateVariants(_variants);
        if (personaId == null) {
          await api.putJson(
            '/api/templates',
            body: {...target, 'value': encoded, 'format': _format},
          );
        } else {
          await api.putJson(
            '/api/personas/$personaId/entries',
            body: {...target, 'value': encoded, 'format': _format},
          );
        }
      }
      if (mounted) await widget.onSaved();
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

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    _syncFromControllers();
    final probs = templateVariantProbabilities(_variants);
    final weightsOk = validTemplateWeights(_variants);

    final editorColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.cmd_ext.weighted_variants'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < _variants.length; i++)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tokens.card,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: tokens.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Text(
                                '#${i + 1} · ${probs[i].toStringAsFixed(1)}%',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.mutedForeground,
                                ),
                              ),
                              const Spacer(),
                              SizedBox(
                                width: 96,
                                child: TextField(
                                  key: ValueKey('template-variant-weight-$i'),
                                  controller: _weightCtrls[i],
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'app_native.cmd_ext.weight',
                                    ),
                                    isDense: true,
                                    border: const OutlineInputBorder(),
                                  ),
                                  onChanged: (_) {
                                    setState(() {});
                                    _schedulePreview(edited: true);
                                  },
                                ),
                              ),
                              if (_variants.length > 1) ...[
                                const SizedBox(width: 4),
                                IconButton(
                                  icon: Icon(
                                    LucideIcons.trash2,
                                    size: 16,
                                    color: tokens.destructive,
                                  ),
                                  onPressed: () => _removeVariant(i),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: InsertVariableButton(
                              key: ValueKey('template-variable-$i'),
                              controller: _textCtrls[i],
                              options: () => templateVariables(
                                AppLocalizations.of(context),
                                widget.metadata,
                                draft: _textCtrls.map((v) => v.text).join('\n'),
                              ),
                              onChanged: () => _schedulePreview(edited: true),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            onChanged: (_) => _schedulePreview(edited: true),
                            key: ValueKey('template-variant-text-$i'),
                            controller: _textCtrls[i],
                            minLines: 3,
                            maxLines: 12,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: tokens.foreground,
                            ),
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: V2Button(
                      key: const ValueKey('template-add-variant-btn'),
                      label: context.tr('app_native.cmd_ext.add_variant'),
                      icon: LucideIcons.plus,
                      variant: V2ButtonVariant.secondary,
                      onPressed: _variants.length >= 256 ? null : _addVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          key: const ValueKey('template-save-btn'),
          label: _saving
              ? context.tr('app_native.ui.replies_commands_help.s058')
              : context.tr('app_native.ui.replies_commands_help.s116'),
          icon: LucideIcons.check,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving || !weightsOk ? null : _save,
        ),
        if (widget.canReset) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.rotateCcw,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: context.tr(
                  widget.personaId == null
                      ? 'app_native.ui.replies_commands_help.s117'
                      : 'app_native.ui.replies_commands_help.persona_reset',
                ),
                destructive: true,
                onTap: _saving ? null : () => _save(reset: true),
              ),
            ],
          ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('app_native.ui.replies_commands_help.s114'),
          footer: context.tr('app_native.ui.replies_commands_help.s115'),
          children: [
            StudioGroupedRow(
              title: 'Template Key',
              value: widget.templateKey,
              valueMono: true,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<String>(
                      key: const ValueKey('template-format-selector'),
                      isExpanded: true,
                      initialValue: _format,
                      decoration: InputDecoration(
                        labelText: context.tr('app_native.cmd_ext.format_label'),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'plain',
                          child: Text(
                            context.tr('app_native.cmd_ext.format_plain'),
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'markdown',
                          child: Text(
                            context.tr('app_native.cmd_ext.format_markdown'),
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _format = v);
                          _schedulePreview(edited: true);
                        }
                      },
                    ),
                  ),
                  if (_format == 'plain')
                    V2Button(
                      key: const ValueKey('template-convert-single-md-btn'),
                      label: context.tr('app_native.cmd_ext.convert_single_md'),
                      icon: LucideIcons.wandSparkles,
                      variant: V2ButtonVariant.secondary,
                      loading: _convertingMd,
                      onPressed: _convertingMd ? null : _convertToMarkdown,
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        StudioEditorPreview(
          minWidth: 680,
          editor: editorColumn,
          separatePreviewOnCompact: true,
          previewTitle: context.tr('app_native.ui.game_logs.preview'),
          preview: ValueListenableBuilder<AsyncSnapshot<TemplateSimulation>>(
            valueListenable: _preview,
            builder: (context, result, _) =>
                _buildPreview(context, weightsOk, result),
          ),
        ),
      ],
    );
  }

  Widget _buildPreview(
    BuildContext context,
    bool weightsOk,
    AsyncSnapshot<TemplateSimulation> result,
  ) {
    final tokens = AppTokens.of(context);
    final running =
        weightsOk && result.connectionState == ConnectionState.waiting;
    return StudioGroupedSection(
      title: context.tr('app_native.cmd_ext.preview_title'),
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 184,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _previewPlatform,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'app_native.cmd_ext.preview_platform',
                        ),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        for (final platform in [
                          'qq_group',
                          'qq_private',
                          'qq_channel',
                          'kook',
                          'discord',
                          'plain',
                        ])
                          DropdownMenuItem(
                            value: platform,
                            child: Text(
                              context.tr('commands.preview_platform_$platform'),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          _previewPlatform = v;
                          _runPreview();
                        }
                      },
                    ),
                  ),
                  SizedBox(
                    width: 184,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _previewStyle,
                      decoration: InputDecoration(
                        labelText: context.tr('settings.message_style_label'),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        for (final style in [
                          'visual',
                          'standard',
                          'traditional',
                        ])
                          DropdownMenuItem(
                            value: style,
                            child: Text(
                              context.tr('settings.message_style_$style'),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          _previewStyle = v;
                          _runPreview();
                        }
                      },
                    ),
                  ),
                  V2Button(
                    key: const ValueKey('template-preview-btn'),
                    label: context.tr('app_native.template_tools.resample'),
                    icon: LucideIcons.refreshCw,
                    variant: V2ButtonVariant.secondary,
                    onPressed: !weightsOk
                        ? null
                        : () => _runPreview(resample: true),
                  ),
                ],
              ),
              StudioGroupedRow(
                title: context.tr('commands.preview_force_plain'),
                trailing: V2Switch(
                  value: _forcePlain,
                  onChanged: (v) {
                    _forcePlain = v;
                    _runPreview();
                  },
                ),
              ),
              if (!_edited && widget.inherited != null)
                Text(
                  context.tr('app_native.template_tools.source', {
                    'key': widget.inherited!.key,
                  }),
                ),
              if (!weightsOk)
                Text(
                  context.tr('app_native.template_tools.invalid_weights'),
                  style: TextStyle(color: tokens.destructive),
                )
              else if (running)
                const LinearProgressIndicator()
              else if (result.hasError)
                Text(
                  context.tr('commands.preview_unavailable'),
                  style: TextStyle(color: tokens.destructive),
                )
              else if (result.hasData)
                TemplatePreview(result: result.requireData),
            ],
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// Batch Markdown Conversion Dialog (Mandatory Dry-Run Preview First!)
// ============================================================================

Future<bool> showBatchMarkdownConvertDialog(
  BuildContext context, {
  required int personaId,
  required String scopeLabel,
  required String lang,
}) async {
  final api = context.read<AppState>().api;
  var loading = true;
  var applying = false;
  var total = 0;
  var escaped = 0;
  String? error;
  var initialized = false;
  var applied = false;

  Future<void> runDryRun(StateSetter setDlg) async {
    setDlg(() {
      loading = true;
      error = null;
    });
    try {
      final raw = await api.postJson(
        '/api/templates/convert-markdown',
        body: {'personaId': personaId, 'locale': lang, 'dryRun': true},
      );
      final map = raw is Map ? raw : const {};
      setDlg(() {
        total = (map['total'] as num?)?.toInt() ?? 0;
        escaped = (map['escaped'] as num?)?.toInt() ?? 0;
        loading = false;
      });
    } catch (e) {
      setDlg(() {
        error = '$e';
        loading = false;
      });
    }
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        if (!initialized) {
          initialized = true;
          Future.microtask(() => runDryRun(setDlg));
        }
        return AlertDialog(
          title: Text(context.tr('app_native.cmd_ext.batch_md_title')),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.tr('app_native.cmd_ext.batch_md_scope', {
                    'scope': scopeLabel,
                    'lang': lang,
                  }),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                if (loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (error != null)
                  Text(
                    error!,
                    style: TextStyle(color: AppTokens.of(ctx).destructive),
                  )
                else if (total == 0)
                  Text(context.tr('app_native.cmd_ext.batch_md_empty'))
                else ...[
                  Text(
                    context.tr('app_native.cmd_ext.batch_md_summary', {
                      'total': '$total',
                      'escaped': '$escaped',
                    }),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.tr('app_native.cmd_ext.batch_md_warn'),
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTokens.of(ctx).warning,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: applying ? null : () => Navigator.of(ctx).pop(),
              child: Text(context.tr('common.cancel')),
            ),
            V2Button(
              key: const ValueKey('batch-md-confirm-btn'),
              label: context.tr(
                'app_native.cmd_ext.batch_md_confirm',
                {'count': '$total'},
              ),
              loading: applying,
              onPressed: loading || applying || total <= 0 || error != null
                  ? null
                  : () async {
                      setDlg(() {
                        applying = true;
                        error = null;
                      });
                      try {
                        final res = await api.postJson(
                          '/api/templates/convert-markdown',
                          body: {
                            'personaId': personaId,
                            'locale': lang,
                            'dryRun': false,
                          },
                        );
                        final count = res is Map
                            ? (res['converted'] as num?)?.toInt() ?? total
                            : total;
                        applied = true;
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (context.mounted) {
                          showExtToast(
                            context,
                            context.tr(
                              'app_native.cmd_ext.batch_md_done',
                              {'count': '$count'},
                            ),
                          );
                        }
                      } catch (e) {
                        setDlg(() {
                          applying = false;
                          error = '$e';
                        });
                      }
                    },
            ),
          ],
        );
      },
    ),
  );
  return applied;
}

// ============================================================================
// Account Persona Access Policy Dialog (`PUT /api/adapters/{id}` partial patch)
// ============================================================================

Future<void> showPersonaAccessPolicyPage(
  BuildContext context, {
  String? initialAdapterId,
}) async {
  final api = context.read<AppState>().api;
  var loading = true;
  var saving = false;
  String? error;
  var adapters = <Map<String, dynamic>>[];
  var personas = <Map<String, dynamic>>[];
  var adapterId = initialAdapterId ?? '';
  var draft = const AdapterPersonaPolicy();
  var baseline = const AdapterPersonaPolicy();
  var initialized = false;

  Future<void> loadAll(BuildContext ctx, StateSetter setDlg) async {
    setDlg(() {
      loading = true;
      error = null;
    });
    try {
      final res = await Future.wait<dynamic>([
        api.getJson('/api/adapters'),
        api.getJson('/api/personas'),
      ]);
      if (!ctx.mounted) return;
      adapters = extractExtMaps(res[0])
          .where(
            (a) => initialAdapterId == null || '${a['id']}' == initialAdapterId,
          )
          .toList();
      personas = extractExtMaps(res[1]);
      if (adapters.isNotEmpty) {
        final found = adapters.firstWhere(
          (a) => '${a['id'] ?? ''}' == adapterId,
          orElse: () => adapters.first,
        );
        adapterId = '${found['id'] ?? ''}';
        draft = readAdapterPersonaPolicy(found);
        baseline = draft.copyWith();
      }
      setDlg(() => loading = false);
    } catch (e) {
      if (!ctx.mounted) return;
      setDlg(() {
        error = '$e';
        loading = false;
      });
    }
  }

  await pushAdapterPage<void>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        if (!initialized) {
          initialized = true;
          Future.microtask(() {
            if (ctx.mounted) loadAll(ctx, setDlg);
          });
        }
        final dirty = !draft.equals(baseline);
        return AdapterSubPage(
          title: ctx.tr('app_native.cmd_ext.persona_access'),
          busy: saving,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr('app_native.cmd_ext.persona_access_desc'),
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTokens.of(ctx).mutedForeground,
                ),
              ),
              const SizedBox(height: 12),
              if (loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (adapters.isEmpty)
                Text(context.tr('common.empty'))
              else ...[
                StudioGroupedSection(
                  children: [
                    if (initialAdapterId == null)
                      AdapterChoice<String>(
                        key: const ValueKey('persona-policy-adapter-selector'),
                        title: ctx.tr('nav.adapters'),
                        value: adapterId,
                        options: [
                          for (final a in adapters)
                            V2SelectOption(
                              value: '${a['id']}',
                              label:
                                  '${a['name'] ?? a['id']} (${a['type'] ?? ''})',
                            ),
                        ],
                        onChanged: saving
                            ? null
                            : (v) async {
                                if (dirty) {
                                  final discard = await confirmAdapterAction(
                                    ctx,
                                    title: ctx.tr(
                                      'app_native.ai_cfg.discard_title',
                                    ),
                                    message: ctx.tr(
                                      'app_native.ai_cfg.discard_desc',
                                    ),
                                    confirmLabel: ctx.tr(
                                      'app_native.ai_cfg.discard_leave',
                                    ),
                                  );
                                  if (!ctx.mounted || !discard) return;
                                }
                                setDlg(() {
                                  adapterId = v;
                                  draft = readAdapterPersonaPolicy(
                                    adapters.firstWhere(
                                      (a) => '${a['id']}' == v,
                                    ),
                                  );
                                  baseline = draft.copyWith();
                                  error = null;
                                });
                              },
                      )
                    else
                      StudioGroupedRow(
                        title: ctx.tr('nav.adapters'),
                        value: '${adapters.first['name'] ?? adapterId}',
                      ),
                    AdapterChoice<int>(
                      key: const ValueKey('persona-policy-default-selector'),
                      title: ctx.tr('app_native.cmd_ext.persona_bot_default'),
                      value: draft.defaultPersonaId,
                      options: [
                        V2SelectOption(
                          value: 0,
                          label: ctx.tr(
                            'app_native.cmd_ext.persona_follow_global',
                          ),
                        ),
                        for (final p in personas)
                          if (int.tryParse('${p['id']}') case final int pid
                              when pid > 0)
                            V2SelectOption(
                              value: pid,
                              label: '${p['name'] ?? '#$pid'}',
                            ),
                      ],
                      onChanged: saving
                          ? null
                          : (v) => setDlg(
                              () => draft = draft.copyWith(defaultPersonaId: v),
                            ),
                    ),
                    AdapterChoice<String>(
                      key: const ValueKey('persona-policy-selection-selector'),
                      title: ctx.tr('app_native.cmd_ext.persona_selection'),
                      value: draft.personaSelection,
                      options: [
                        for (final value in ['all', 'selected', 'none'])
                          V2SelectOption(
                            value: value,
                            label: ctx.tr(
                              'app_native.cmd_ext.persona_sel_$value',
                            ),
                          ),
                      ],
                      onChanged: saving
                          ? null
                          : (v) => setDlg(
                              () => draft = draft.copyWith(personaSelection: v),
                            ),
                    ),
                  ],
                ),
                if (draft.personaSelection == 'selected') ...[
                  const SizedBox(height: 10),
                  StudioGroupedSection(
                    children: [
                      for (final p in personas)
                        if (int.tryParse('${p['id']}') case final int pid
                            when pid > 0)
                          StudioGroupedRow(
                            title: '${p['name'] ?? '#$pid'}',
                            trailing: draft.selectablePersonaIds.contains(pid)
                                ? Icon(
                                    LucideIcons.check,
                                    size: 18,
                                    color: AppTokens.of(ctx).primary,
                                  )
                                : const SizedBox(width: 18),
                            onTap: saving
                                ? null
                                : () {
                                    final next = List<int>.from(
                                      draft.selectablePersonaIds,
                                    );
                                    if (!next.remove(pid)) next.add(pid);
                                    setDlg(
                                      () => draft = draft.copyWith(
                                        selectablePersonaIds: next,
                                      ),
                                    );
                                  },
                          ),
                    ],
                  ),
                ],
              ],
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTokens.of(ctx).destructive,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            V2Button(
              key: const ValueKey('persona-policy-save-btn'),
              label: context.tr('common.save'),
              loading: saving,
              onPressed: loading || saving || !dirty || adapterId.isEmpty
                  ? null
                  : () async {
                      setDlg(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        final body = serializeAdapterPersonaPolicy(draft);
                        await api.putJson(
                          '/api/adapters/${Uri.encodeComponent(adapterId)}',
                          body: body,
                        );
                        if (!ctx.mounted) return;
                        for (final a in adapters) {
                          if ('${a['id'] ?? ''}' == adapterId) {
                            a.addAll(body);
                          }
                        }
                        baseline = draft.copyWith();
                        setDlg(() => saving = false);
                        showExtToast(ctx, ctx.tr('common.saved'));
                        Navigator.of(ctx).pop();
                      } catch (e) {
                        if (!ctx.mounted) return;
                        setDlg(() {
                          saving = false;
                          error = '$e';
                        });
                      }
                    },
            ),
          ],
        );
      },
    ),
  );
}
