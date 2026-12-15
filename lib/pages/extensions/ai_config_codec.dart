import 'dart:convert';

/// Exact metadata for each of the 11 core AI usage routing slots (`ai_usage.h`).
class AiUsageDef {
  const AiUsageDef({
    required this.key,
    required this.labelKey,
    required this.descKey,
    required this.requiredKind,
    this.needVision = false,
    this.noFallback = false,
    this.fallbackKey,
    this.maxModels,
    this.primary = false,
  });

  final String key;
  final String labelKey;
  final String descKey;
  final String requiredKind; // 'chat' or 'embedding'
  final bool needVision;
  final bool noFallback;
  final String? fallbackKey;
  final int? maxModels;
  final bool primary;
}

/// Canonical 11 usage keys matching `Dice-Next/server/src/core/ai/ai_usage.h`.
const List<AiUsageDef> kAiUsageDefs = [
  AiUsageDef(
    key: 'reply',
    labelKey: 'ai.usage_reply',
    descKey: 'ai.usage_reply_desc',
    requiredKind: 'chat',
    primary: true,
  ),
  AiUsageDef(
    key: 'decision',
    labelKey: 'ai.usage_decision',
    descKey: 'ai.usage_decision_desc',
    requiredKind: 'chat',
    fallbackKey: 'reply',
    primary: true,
  ),
  AiUsageDef(
    key: 'vision',
    labelKey: 'ai.usage_vision',
    descKey: 'ai.usage_vision_desc',
    requiredKind: 'chat',
    needVision: true,
    fallbackKey: 'reply',
    primary: true,
  ),
  AiUsageDef(
    key: 'speech',
    labelKey: 'ai.usage_speech',
    descKey: 'ai.usage_speech_desc',
    requiredKind: 'chat',
    noFallback: true,
    primary: true,
  ),
  AiUsageDef(
    key: 'embed',
    labelKey: 'ai.usage_embed',
    descKey: 'ai.usage_embed_desc',
    requiredKind: 'embedding',
    noFallback: true,
    maxModels: 1,
    primary: true,
  ),
  AiUsageDef(
    key: 'polish',
    labelKey: 'ai.usage_polish',
    descKey: 'ai.usage_polish_desc',
    requiredKind: 'chat',
    fallbackKey: 'reply',
  ),
  AiUsageDef(
    key: 'translate',
    labelKey: 'ai.usage_translate',
    descKey: 'ai.usage_translate_desc',
    requiredKind: 'chat',
    fallbackKey: 'reply',
  ),
  AiUsageDef(
    key: 'summary',
    labelKey: 'ai.usage_summary',
    descKey: 'ai.usage_summary_desc',
    requiredKind: 'chat',
    fallbackKey: 'reply',
  ),
  AiUsageDef(
    key: 'extract',
    labelKey: 'ai.usage_extract',
    descKey: 'ai.usage_extract_desc',
    requiredKind: 'chat',
    fallbackKey: 'reply',
  ),
  AiUsageDef(
    key: 'npc',
    labelKey: 'ai.usage_npc',
    descKey: 'ai.usage_npc_desc',
    requiredKind: 'chat',
    fallbackKey: 'reply',
  ),
  AiUsageDef(
    key: 'mood',
    labelKey: 'ai.usage_mood',
    descKey: 'ai.usage_mood_desc',
    requiredKind: 'chat',
    fallbackKey: 'npc',
  ),
];

AiUsageDef? aiUsageDefByKey(String key) {
  for (final d in kAiUsageDefs) {
    if (d.key == key) return d;
  }
  return null;
}

const List<String> kAiUsageStrategies = [
  'balance',
  'random',
  'priority',
  'weight',
];

class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.name,
    required this.baseUrl,
  });

  final String id;
  final String name;
  final String baseUrl;
}

const List<AiProviderPreset> kAiProviderPresets = [
  AiProviderPreset(
    id: 'deepseek',
    name: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com/v1',
  ),
  AiProviderPreset(
    id: 'openai',
    name: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
  ),
  AiProviderPreset(
    id: 'claude',
    name: 'Claude',
    baseUrl: 'https://api.anthropic.com/v1',
  ),
  AiProviderPreset(
    id: 'volcengine',
    name: 'Volcengine',
    baseUrl: 'https://ark.cn-beijing.volces.com/api/v3',
  ),
  AiProviderPreset(
    id: 'siliconflow',
    name: 'SiliconFlow',
    baseUrl: 'https://api.siliconflow.cn/v1',
  ),
];

class AiModelPreset {
  const AiModelPreset({
    required this.providerId,
    required this.name,
    required this.model,
    required this.kind,
    required this.vision,
    required this.priceIn,
    required this.priceOut,
  });

  final String providerId;
  final String name;
  final String model;
  final String kind;
  final bool vision;
  final double priceIn;
  final double priceOut;
}

const List<AiModelPreset> kAiModelPresets = [
  AiModelPreset(
    providerId: 'deepseek',
    name: 'DeepSeek Flash',
    model: 'deepseek-flash',
    kind: 'chat',
    vision: true,
    priceIn: 0.3,
    priceOut: 1.2,
  ),
  AiModelPreset(
    providerId: 'deepseek',
    name: 'DeepSeek V4 Pro',
    model: 'deepseek-v4-pro',
    kind: 'chat',
    vision: false,
    priceIn: 1.32,
    priceOut: 3.96,
  ),
  AiModelPreset(
    providerId: 'siliconflow',
    name: 'BAAI/bge-m3',
    model: 'BAAI/bge-m3',
    kind: 'embedding',
    vision: false,
    priceIn: 0,
    priceOut: 0,
  ),
];

String? aiProviderPresetIdForUrl(String baseUrl) {
  final parsed = Uri.tryParse(baseUrl.trim());
  if (parsed == null || !parsed.hasScheme || parsed.host.isEmpty) return null;
  for (final preset in kAiProviderPresets) {
    final p = Uri.parse(preset.baseUrl);
    if (p.scheme == parsed.scheme &&
        p.host == parsed.host &&
        p.port == parsed.port) {
      return preset.id;
    }
  }
  return null;
}

Map<String, dynamic> aiDeepCopyMap(Map<dynamic, dynamic> src) {
  final out = <String, dynamic>{};
  for (final e in src.entries) {
    out['${e.key}'] = _deepCopyValue(e.value);
  }
  return out;
}

List<dynamic> aiDeepCopyList(List<dynamic> src) =>
    [for (final v in src) _deepCopyValue(v)];

dynamic _deepCopyValue(dynamic value) {
  if (value is Map) return aiDeepCopyMap(value);
  if (value is List) return aiDeepCopyList(value);
  return value;
}

bool aiDeepEquals(dynamic a, dynamic b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  if (a is num && b is num) return a == b;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key)) return false;
      if (!aiDeepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!aiDeepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// Computes a minimal RFC 7396 merge patch from [before] to [after].
///
/// - Only includes changed keys.
/// - Nested Maps are diffed recursively (preserving untouched sibling fields).
/// - Lists are included verbatim only if structurally changed.
/// - Returns an empty map when nothing changed.
Map<String, dynamic> aiDiffPatch(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) {
  final patch = <String, dynamic>{};
  for (final entry in after.entries) {
    final k = entry.key;
    final nextVal = entry.value;
    final hasBefore = before.containsKey(k);
    final prevVal = before[k];
    if (hasBefore && aiDeepEquals(prevVal, nextVal)) continue;
    if (nextVal is Map && prevVal is Map) {
      final sub = aiDiffPatch(
        aiDeepCopyMap(prevVal),
        aiDeepCopyMap(nextVal),
      );
      if (sub.isNotEmpty) patch[k] = sub;
    } else if (nextVal != null) {
      patch[k] = _deepCopyValue(nextVal);
    }
  }
  return patch;
}

class AiArrayMergeResult {
  const AiArrayMergeResult({
    required this.merged,
    this.conflict = false,
    this.conflictReason,
  });

  final List<Map<String, dynamic>> merged;
  final bool conflict;
  final String? conflictReason;
}

/// Re-read & merge helper for core array sections (`providers`, `models`,
/// `npc.list`, `whitelist.list`, `translate.langs`).
///
/// Preserves concurrent additions/edits to other items by matching [keyOf].
/// Detects concurrent modifications to the same edited/deleted item by
/// comparing the fresh server entry against [baselineItem].
AiArrayMergeResult aiMergeArrayItem({
  required List<Map<String, dynamic>> freshList,
  required String Function(Map<String, dynamic> item) keyOf,
  Map<String, dynamic>? baselineItem,
  Map<String, dynamic>? editedItem,
  bool delete = false,
  Set<String> ignoreServerFields = const {},
}) {
  Map<String, dynamic> stripIgnored(Map<String, dynamic> m) {
    if (ignoreServerFields.isEmpty) return m;
    final copy = aiDeepCopyMap(m);
    for (final f in ignoreServerFields) {
      copy.remove(f);
    }
    return copy;
  }

  final out = [for (final item in freshList) aiDeepCopyMap(item)];

  if (delete) {
    if (baselineItem == null) return AiArrayMergeResult(merged: out);
    final key = keyOf(baselineItem);
    final idx = out.indexWhere((e) => keyOf(e) == key);
    if (idx < 0) return AiArrayMergeResult(merged: out);
    if (!aiDeepEquals(stripIgnored(out[idx]), stripIgnored(baselineItem))) {
      return AiArrayMergeResult(
        merged: out,
        conflict: true,
        conflictReason: 'Item was modified remotely before deletion.',
      );
    }
    out.removeAt(idx);
    return AiArrayMergeResult(merged: out);
  }

  if (editedItem == null) return AiArrayMergeResult(merged: out);

  if (baselineItem == null) {
    final newKey = keyOf(editedItem);
    final dupIdx = out.indexWhere((e) => keyOf(e) == newKey);
    if (dupIdx >= 0) {
      return AiArrayMergeResult(
        merged: out,
        conflict: true,
        conflictReason: 'An item with the same key already exists remotely.',
      );
    }
    out.add(aiDeepCopyMap(editedItem));
    return AiArrayMergeResult(merged: out);
  }

  final baseKey = keyOf(baselineItem);
  final idx = out.indexWhere((e) => keyOf(e) == baseKey);
  if (idx < 0) {
    return AiArrayMergeResult(
      merged: out,
      conflict: true,
      conflictReason: 'Item was removed remotely while editing.',
    );
  }
  if (!aiDeepEquals(stripIgnored(out[idx]), stripIgnored(baselineItem))) {
    return AiArrayMergeResult(
      merged: out,
      conflict: true,
      conflictReason: 'Item was modified remotely while editing.',
    );
  }
  // Preserve read-only server-maintained counters (e.g. used_tokens, used_cost).
  final mergedEntry = aiDeepCopyMap(editedItem);
  for (final f in ignoreServerFields) {
    if (out[idx].containsKey(f)) mergedEntry[f] = out[idx][f];
  }
  out[idx] = mergedEntry;
  return AiArrayMergeResult(merged: out);
}

bool aiIsValidHttpUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

/// Normalizes a provider payload while preserving unknown keys and supporting
/// explicit API key clearing vs keeping the existing key untouched.
Map<String, dynamic> aiBuildProviderEntry({
  Map<String, dynamic>? existing,
  required String id,
  required String name,
  required String baseUrl,
  required String apiKey,
  required bool clearApiKey,
  required bool enabled,
}) {
  final entry = <String, dynamic>{
    if (existing != null) ...aiDeepCopyMap(existing),
    'id': id,
    'name': name.trim(),
    'base_url': baseUrl.trim(),
    'enabled': enabled,
  };
  if (clearApiKey) {
    entry['api_key'] = '';
  } else if (apiKey.isNotEmpty) {
    entry['api_key'] = apiKey;
  } else if (existing == null) {
    entry['api_key'] = '';
  }
  return entry;
}

/// Normalizes a model entry matching `api_service.h` & `ai_model_options.h`.
///
/// - Enforces `kind` in `{'chat', 'embedding'}`.
/// - Forces `vision: false` for `embedding`.
/// - Defaults `max_tokens` to `0` (follow caller default, clamped 0..393216).
/// - Preserves read-only `used_tokens`/`used_cost` and any unknown fields.
Map<String, dynamic> aiBuildModelEntry({
  Map<String, dynamic>? existing,
  required String id,
  required String name,
  required String providerId,
  required String model,
  required String kind,
  required bool vision,
  required bool enabled,
  String thinking = 'auto',
  String thinkingProtocol = 'auto',
  String reasoningEffort = 'high',
  int maxTokens = 0,
  double priceIn = 0.0,
  double priceOut = 0.0,
  double priceCachedIn = 0.0,
  Map<String, dynamic>? offPeak,
  int tokenLimit = 0,
  double costLimit = 0.0,
}) {
  final normalizedKind = kind == 'embedding' ? 'embedding' : 'chat';
  final normalizedVision = normalizedKind == 'embedding' ? false : vision;
  final clampedMaxTokens = maxTokens.clamp(0, 393216);
  final clampedPriceIn = priceIn.clamp(0.0, 1e6).toDouble();
  final clampedPriceOut = priceOut.clamp(0.0, 1e6).toDouble();
  final clampedPriceCached = priceCachedIn.clamp(0.0, 1e6).toDouble();

  final entry = <String, dynamic>{
    if (existing != null) ...aiDeepCopyMap(existing),
    'id': id,
    'name': name.trim().isEmpty ? model.trim() : name.trim(),
    'provider_id': providerId,
    'model': model.trim(),
    'kind': normalizedKind,
    'vision': normalizedVision,
    'enabled': enabled,
    'thinking': const {'auto', 'enabled', 'disabled'}.contains(thinking)
        ? thinking
        : 'auto',
    'thinking_protocol':
        const {'auto', 'deepseek', 'reasoning_effort'}.contains(thinkingProtocol)
            ? thinkingProtocol
            : 'auto',
    'reasoning_effort':
        const {'low', 'medium', 'high'}.contains(reasoningEffort)
            ? reasoningEffort
            : 'high',
    'max_tokens': clampedMaxTokens,
    'price_in': clampedPriceIn,
    'price_out': clampedPriceOut,
    'price_cached_in': clampedPriceCached,
    'token_limit': tokenLimit < 0 ? 0 : tokenLimit,
    'cost_limit': costLimit < 0 ? 0.0 : costLimit,
  };
  if (offPeak != null) {
    entry['off_peak'] = {
      'enabled': offPeak['enabled'] == true,
      'start': '${offPeak['start'] ?? '00:00'}',
      'end': '${offPeak['end'] ?? '08:00'}',
      'utc_offset_minutes':
          ((offPeak['utc_offset_minutes'] as num?)?.toInt() ?? 480)
              .clamp(-720, 840),
      'price_in': ((offPeak['price_in'] as num?)?.toDouble() ?? clampedPriceIn)
          .clamp(0.0, 1e6)
          .toDouble(),
      'price_out':
          ((offPeak['price_out'] as num?)?.toDouble() ?? clampedPriceOut)
              .clamp(0.0, 1e6)
              .toDouble(),
      'price_cached_in':
          ((offPeak['price_cached_in'] as num?)?.toDouble() ?? clampedPriceCached)
              .clamp(0.0, 1e6)
              .toDouble(),
    };
  }
  return entry;
}

bool aiModelFitsUsage(Map<String, dynamic> model, AiUsageDef def) {
  final kind = model['kind'] == 'embedding' ? 'embedding' : 'chat';
  if (kind != def.requiredKind) return false;
  if (def.needVision && model['vision'] != true) return false;
  return true;
}

List<Map<String, dynamic>> aiEligibleModelsForUsage(
  String usageKey,
  List<Map<String, dynamic>> models,
) {
  final def = aiUsageDefByKey(usageKey);
  if (def == null) return const [];
  return [
    for (final m in models)
      if (aiModelFitsUsage(m, def)) m,
  ];
}

/// Parses a usage slot's ordered model list while preserving every model's weight.
List<({String id, int weight})> aiParseUsageModels(Map<String, dynamic> slot) {
  final raw = slot['models'];
  if (raw is! List) return [];
  final out = <({String id, int weight})>[];
  final seen = <String>{};
  for (final item in raw) {
    String id;
    int weight = 1;
    if (item is Map) {
      id = '${item['id'] ?? ''}'.trim();
      weight = ((item['weight'] as num?)?.toInt() ?? 1).clamp(1, 100);
    } else {
      id = '$item'.trim();
    }
    if (id.isEmpty || !seen.add(id)) continue;
    out.add((id: id, weight: weight));
  }
  return out;
}

/// Builds a canonical usage slot preserving weights, order, embed single-model
/// constraint, and any unknown keys.
Map<String, dynamic> aiBuildUsageSlot({
  required String usageKey,
  required String strategy,
  required List<({String id, int weight})> entries,
  Map<String, dynamic>? existing,
}) {
  final def = aiUsageDefByKey(usageKey);
  final maxCount = def?.maxModels;
  final effectiveStrategy = def?.maxModels == 1
      ? 'priority'
      : (kAiUsageStrategies.contains(strategy) ? strategy : 'balance');
  final capped = maxCount != null && entries.length > maxCount
      ? entries.take(maxCount).toList()
      : entries;

  return <String, dynamic>{
    if (existing != null) ...aiDeepCopyMap(existing),
    'strategy': effectiveStrategy,
    'models': [
      for (final e in capped)
        {'id': e.id, 'weight': e.weight.clamp(1, 100)},
    ],
  };
}

/// Removes model references from `usages` that no longer exist or no longer fit
/// after editing/deleting a model.
Map<String, dynamic>? aiPruneInvalidUsages(
  Map<String, dynamic> usages,
  List<Map<String, dynamic>> models,
) {
  final byId = <String, Map<String, dynamic>>{
    for (final m in models)
      if (m['id'] != null) '${m['id']}': m,
  };
  final patch = <String, dynamic>{};
  for (final def in kAiUsageDefs) {
    final rawSlot = usages[def.key];
    if (rawSlot is! Map) continue;
    final slot = aiDeepCopyMap(rawSlot);
    final entries = aiParseUsageModels(slot);
    final kept = [
      for (final e in entries)
        if (byId[e.id] != null && aiModelFitsUsage(byId[e.id]!, def)) e,
    ];
    if (kept.length != entries.length) {
      patch[def.key] = aiBuildUsageSlot(
        usageKey: def.key,
        strategy: '${slot['strategy'] ?? 'balance'}',
        entries: kept,
        existing: slot,
      );
    }
  }
  return patch.isEmpty ? null : patch;
}

class AiModelTestOutcome {
  const AiModelTestOutcome({
    required this.ok,
    required this.reply,
    required this.error,
    this.latencyMs,
    this.totalTokens,
    this.cost,
  });

  final bool ok;
  final String reply;
  final String error;
  final int? latencyMs;
  final int? totalTokens;
  final double? cost;
}

AiModelTestOutcome aiParseModelTestResult(dynamic raw) {
  if (raw is! Map) {
    return const AiModelTestOutcome(
      ok: false,
      reply: '',
      error: 'Invalid response from core',
    );
  }
  final ok = raw['ok'] == true;
  final latency =
      (raw['latencyMs'] as num?)?.toInt() ?? (raw['latency_ms'] as num?)?.toInt();
  final totalTokens = (raw['totalTokens'] as num?)?.toInt();
  final cost = (raw['cost'] as num?)?.toDouble();
  return AiModelTestOutcome(
    ok: ok,
    reply: '${raw['reply'] ?? ''}',
    error: '${raw['error'] ?? ''}',
    latencyMs: latency,
    totalTokens: totalTokens,
    cost: cost,
  );
}

/// Builds a canonical KB settings map using exact core keys (`knowledge_base.h`).
Map<String, dynamic> aiBuildKbSettings({
  Map<String, dynamic>? existing,
  required bool enabled,
  required bool sourceHelp,
  required bool sourceDocs,
  required bool sourceCustom,
  required int topK,
  required double minScore,
  required int maxChars,
  required bool faqDirect,
  required double faqThreshold,
  required bool semantic,
}) {
  final out = <String, dynamic>{
    if (existing != null) ...aiDeepCopyMap(existing),
    'enabled': enabled,
    'sources': {
      'help': sourceHelp,
      'docs': sourceDocs,
      'custom': sourceCustom,
    },
    'top_k': topK.clamp(1, 8),
    'min_score': double.parse(minScore.clamp(0.05, 1.0).toStringAsFixed(2)),
    'max_chars': maxChars.clamp(200, 6000),
    'faq_direct': faqDirect,
    'faq_threshold':
        double.parse(faqThreshold.clamp(0.3, 1.0).toStringAsFixed(2)),
    'semantic': semantic,
  };
  // Strip legacy wrong keys if they ever lingered in memory.
  out.remove('topK');
  out.remove('threshold');
  return out;
}

/// Builds a lossless KB entry payload preserving `questions`, `direct`, `enabled`,
/// `tags`, `title`, `content`, and unknown fields (core `POST` replaces whole entry).
Map<String, dynamic> aiBuildKbEntryPayload({
  Map<String, dynamic>? existing,
  required String title,
  required String content,
  required List<String> tags,
  required List<String> questions,
  required bool direct,
  required bool enabled,
}) {
  final out = <String, dynamic>{
    if (existing != null) ...aiDeepCopyMap(existing),
    'title': title.trim(),
    'content': content.trim(),
    'tags': tags,
    'questions': questions,
    'direct': direct,
    'enabled': enabled,
  };
  return out;
}

List<String> aiSplitCommaList(String text) => text
    .split(RegExp(r'[,，]+'))
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toList();

List<String> aiSplitLineList(String text) => text
    .split(RegExp(r'\r?\n'))
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toList();

String aiPrettyJson(dynamic value) =>
    const JsonEncoder.withIndent('  ').convert(value);
