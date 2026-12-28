import 'ai_config_codec.dart';

// ── Custom Replies (`reply_definition.h` + `api_service.h:455-499`) ──────────

const List<String> kReplyMatchTypes = [
  'search', 'keyword', 'prefix', 'suffix', 'similar', 'regex', 'exclude', 'length', //
];

/// Match types added with core API level [kReplyMatchTypesApiLevel].
const Set<String> kNewerReplyMatchTypes = {'suffix', 'similar', 'exclude', 'length'};
const int kReplyMatchTypesApiLevel = 9;

/// Core API level that evaluates a reply as a SealDice template.
const int kReplySealTemplateApiLevel = 10;

class ReplyConditionDraft {
  const ReplyConditionDraft({required this.type, required this.content});

  final String type; // one of [kReplyMatchTypes]
  final String content;

  Map<String, dynamic> toJson() => {
        'type': kReplyMatchTypes.contains(type) ? type : 'keyword',
        'content': content,
      };
}

class ReplyResultDraft {
  const ReplyResultDraft({required this.text, required this.weight});

  final String text;
  final int weight;
}

List<ReplyConditionDraft> parseReplyConditions(Map<String, dynamic>? raw) {
  if (raw == null) {
    return const [ReplyConditionDraft(type: 'search', content: '')];
  }
  final out = <ReplyConditionDraft>[];
  final conds = raw['conditions'];
  if (conds is List) {
    for (final c in conds) {
      if (c is! Map) continue;
      final content = '${c['content'] ?? ''}';
      if (content.isEmpty) continue;
      final t = '${c['type'] ?? 'keyword'}';
      out.add(ReplyConditionDraft(
        type: kReplyMatchTypes.contains(t) ? t : 'keyword',
        content: content,
      ));
    }
  }
  if (out.isEmpty) {
    final legacyType = '${raw['matchType'] ?? raw['match_type'] ?? 'keyword'}';
    final legacyContent =
        '${raw['matchContent'] ?? raw['pattern'] ?? raw['keyword'] ?? ''}';
    out.add(ReplyConditionDraft(
      type: kReplyMatchTypes.contains(legacyType) ? legacyType : 'keyword',
      content: legacyContent,
    ));
  }
  return out;
}

List<ReplyResultDraft> parseReplyResults(Map<String, dynamic>? raw) {
  if (raw == null) return const [ReplyResultDraft(text: '', weight: 1)];
  final texts = <String>[];
  final weights = <int>[];

  final rawResults = raw['results'];
  final rawWeights = raw['resultWeights'];
  if (rawResults is List && rawResults.isNotEmpty) {
    for (var i = 0; i < rawResults.length; i++) {
      final item = rawResults[i];
      String text;
      int w = 1;
      if (item is Map) {
        text = '${item['text'] ?? ''}';
        w = ((item['weight'] as num?)?.toInt() ?? 1).clamp(0, 999999);
      } else {
        text = '$item';
        if (rawWeights is List && i < rawWeights.length && rawWeights[i] is num) {
          w = (rawWeights[i] as num).toInt().clamp(0, 999999);
        }
      }
      texts.add(text);
      weights.add(w);
    }
  } else {
    final fallback = '${raw['replyContent'] ?? raw['reply'] ?? ''}';
    if (fallback.isNotEmpty) {
      texts.add(fallback);
      weights.add(1);
    }
  }
  if (texts.isEmpty) return const [ReplyResultDraft(text: '', weight: 1)];
  return [
    for (var i = 0; i < texts.length; i++)
      ReplyResultDraft(text: texts[i], weight: weights[i]),
  ];
}

/// Builds a canonical custom reply JSON body matching `replyRuleFromJson`.
/// Preserves unknown fields from [existing] while removing obsolete client keys.
Map<String, dynamic> buildCustomReplyPayload({
  Map<String, dynamic>? existing,
  required List<ReplyConditionDraft> conditions,
  required String logic,
  required List<ReplyResultDraft> results,
  required int priority,
  required bool enabled,
  required int prob,
  required int cooldownSec,
  required String cooldownNotice,
  required int dayLimit,
  required String dayLimitNotice,
  required String scopeMode,
  required String scopeIds,
  required String scopeUsersMode,
  required String scopeUsers,
  required String channelScope,
  required String channelTarget,
  bool sealTemplate = false,
}) {
  final validConds = conditions
      .where((c) => c.content.trim().isNotEmpty)
      .map((c) => ReplyConditionDraft(type: c.type, content: c.content.trim()))
      .toList();
  final validResults = results
      .where((r) => r.text.isNotEmpty)
      .map((r) => ReplyResultDraft(text: r.text, weight: r.weight.clamp(0, 999999)))
      .toList();

  final out = <String, dynamic>{
    if (existing != null) ...aiDeepCopyMap(existing),
    'conditions': [for (final c in validConds) c.toJson()],
    'logic': logic == 'and' ? 'and' : 'or',
    'matchType': validConds.isNotEmpty ? validConds.first.type : 'keyword',
    'matchContent': validConds.isNotEmpty ? validConds.first.content : '',
    'results': [for (final r in validResults) r.text],
    'resultWeights': [for (final r in validResults) r.weight],
    'replyContent': validResults.isNotEmpty ? validResults.first.text : '',
    'priority': priority,
    'enabled': enabled,
    'prob': prob.clamp(0, 100),
    'cooldownSec': cooldownSec < 0 ? 0 : cooldownSec,
    'cooldownNotice': cooldownNotice,
    'dayLimit': dayLimit < 0 ? 0 : dayLimit,
    'dayLimitNotice': dayLimitNotice,
    'scopeMode': const {'allow', 'deny'}.contains(scopeMode) ? scopeMode : '',
    'scopeIds': scopeIds.trim(),
    'scopeUsersMode':
        const {'allow', 'deny'}.contains(scopeUsersMode) ? scopeUsersMode : '',
    'scopeUsers': scopeUsers.trim(),
    'channelScope': const {'global', 'adapter', 'account'}.contains(channelScope)
        ? channelScope
        : 'global',
    'channelTarget': channelScope == 'global' ? '' : channelTarget.trim(),
    // Older cores do not report the field, so it is only sent once it is known.
    if (sealTemplate || existing?['sealTemplate'] != null)
      'sealTemplate': sealTemplate,
  };
  // Never emit legacy/bogus App-only fields
  out.remove('pattern');
  out.remove('replies');
  out.remove('cooldown');
  out.remove('name');
  out.remove('createdAt');
  out.remove('updatedAt');
  out.remove('deduplicated');
  return out;
}

/// Validates custom reply before submission. Returns null if valid.
String? validateCustomReply({
  required List<ReplyConditionDraft> conditions,
  required List<ReplyResultDraft> results,
  required String scopeMode,
  required String scopeIds,
  required String scopeUsersMode,
  required String scopeUsers,
  bool eventTrigger = false,
}) {
  if (!eventTrigger &&
      !conditions.any((c) => c.content.trim().isNotEmpty)) {
    return 'replies.err_need_cond';
  }
  final hasPositive =
      results.any((r) => r.text.trim().isNotEmpty && r.weight > 0);
  if (!hasPositive) return 'replies.err_weights';
  if (scopeMode.isNotEmpty && scopeIds.trim().isEmpty) {
    return 'replies.err_need_scope_ids';
  }
  if (scopeUsersMode.isNotEmpty && scopeUsers.trim().isEmpty) {
    return 'replies.err_need_scope_users';
  }
  return null;
}

// ── Poke Reply Object (`poke_reply.h` + `api_service.h:4008-4019`) ───────────

Map<String, dynamic> parsePokeReplyObject(dynamic raw) {
  if (raw is Map) return aiDeepCopyMap(raw);
  if (raw is String && raw.trim().isNotEmpty) {
    return {
      'results': [raw.trim()],
      'resultWeights': [1],
      'replyContent': raw.trim(),
      'prob': 100,
      'cooldownSec': 0,
      'cooldownNotice': '',
      'dayLimit': 0,
      'dayLimitNotice': '',
      'scopeMode': '',
      'scopeIds': '',
      'scopeUsersMode': '',
      'scopeUsers': '',
      'command': '',
    };
  }
  return {
    'results': <String>[],
    'resultWeights': <int>[],
    'replyContent': '',
    'prob': 100,
    'cooldownSec': 0,
    'cooldownNotice': '',
    'dayLimit': 0,
    'dayLimitNotice': '',
    'scopeMode': '',
    'scopeIds': '',
    'scopeUsersMode': '',
    'scopeUsers': '',
    'command': '',
  };
}

Map<String, dynamic> buildPokeReplyObject({
  Map<String, dynamic>? existing,
  required List<ReplyResultDraft> results,
  required int prob,
  required int cooldownSec,
  required String cooldownNotice,
  required int dayLimit,
  required String dayLimitNotice,
  required String scopeMode,
  required String scopeIds,
  required String scopeUsersMode,
  required String scopeUsers,
  required String command,
}) {
  final validResults = results
      .where((r) => r.text.isNotEmpty)
      .map((r) => ReplyResultDraft(text: r.text, weight: r.weight.clamp(0, 999999)))
      .toList();
  return <String, dynamic>{
    if (existing != null) ...aiDeepCopyMap(existing),
    'results': [for (final r in validResults) r.text],
    'resultWeights': [for (final r in validResults) r.weight],
    'replyContent': validResults.isNotEmpty ? validResults.first.text : '',
    'prob': prob.clamp(0, 100),
    'cooldownSec': cooldownSec < 0 ? 0 : cooldownSec,
    'cooldownNotice': cooldownNotice,
    'dayLimit': dayLimit < 0 ? 0 : dayLimit,
    'dayLimitNotice': dayLimitNotice,
    'scopeMode': const {'allow', 'deny'}.contains(scopeMode) ? scopeMode : '',
    'scopeIds': scopeIds.trim(),
    'scopeUsersMode':
        const {'allow', 'deny'}.contains(scopeUsersMode) ? scopeUsersMode : '',
    'scopeUsers': scopeUsers.trim(),
    'command': command.trim(),
  };
}

// ── Causal Rules (`causal_rule_manager.cpp:68-174,345-400`) ──────────────────

const List<String> kCausalCondTypes = [
  'search',
  'keyword',
  'prefix',
  'regex',
  'user_filter',
  'group_filter',
  'counter_check',
];

const List<String> kCausalActionTypes = [
  'reply',
  'counter_add',
  'counter_set',
  'counter_reset',
  'api_call',
];

const List<String> kCausalCounterOps = ['>=', '>', '<=', '<', '==', '!='];
const List<String> kCausalScopes = ['global', 'group', 'user'];
const List<String> kCausalCooldownKeys = ['per-user', 'per-group', 'global'];

Map<String, dynamic> normalizeCausalCondition(Map<String, dynamic> raw) {
  final copy = aiDeepCopyMap(raw);
  final type = '${copy['type'] ?? 'search'}';
  copy['type'] = type;
  copy['content'] = '${copy['content'] ?? ''}';
  if (type == 'counter_check') {
    copy['counterName'] =
        '${copy['counterName'] ?? copy['counter_name'] ?? ''}';
    copy.remove('counter_name');
    final op = '${copy['op'] ?? '>='}';
    copy['op'] = kCausalCounterOps.contains(op) ? op : '>=';
    copy['value'] = (copy['value'] as num?)?.toInt() ?? 0;
  }
  return copy;
}

/// Normalizes a causal action. CRITICAL: `reply` actions ALWAYS emit `replies`
/// as `List<String>` — core `CausalRule::fromJSON` skips non-string elements!
Map<String, dynamic> normalizeCausalAction(Map<String, dynamic> raw) {
  final copy = aiDeepCopyMap(raw);
  final type = '${copy['type'] ?? 'reply'}';
  copy['type'] = type;
  if (type == 'reply') {
    final rawList = copy['replies'];
    final strings = <String>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is String) {
          if (item.isNotEmpty) strings.add(item);
        } else if (item is Map) {
          final txt = '${item['text'] ?? item['content'] ?? ''}';
          if (txt.isNotEmpty) strings.add(txt);
        }
      }
    }
    copy['replies'] = strings;
  } else if (type == 'counter_add' || type == 'counter_set') {
    copy['counterName'] =
        '${copy['counterName'] ?? copy['counter_name'] ?? ''}';
    copy['counterScope'] =
        '${copy['counterScope'] ?? copy['counter_scope'] ?? 'per-user'}';
    final delta = (copy['counterDelta'] as num?)?.toInt() ??
        (copy['counter_delta'] as num?)?.toInt() ??
        (copy['counterValue'] as num?)?.toInt() ??
        (copy['counter_value'] as num?)?.toInt() ??
        (type == 'counter_add' ? 1 : 0);
    copy['counterDelta'] = delta;
    if (type == 'counter_set') {
      copy['counterValue'] = delta;
    }
    copy.remove('counter_name');
    copy.remove('counter_scope');
    copy.remove('counter_delta');
    copy.remove('counter_value');
  } else if (type == 'counter_reset') {
    copy['counterName'] =
        '${copy['counterName'] ?? copy['counter_name'] ?? ''}';
    copy['counterScope'] =
        '${copy['counterScope'] ?? copy['counter_scope'] ?? 'per-user'}';
    copy.remove('counter_name');
    copy.remove('counter_scope');
  } else if (type == 'api_call') {
    copy['apiUrl'] = '${copy['apiUrl'] ?? copy['api_url'] ?? ''}';
    copy['apiVar'] = '${copy['apiVar'] ?? copy['api_var'] ?? 'result'}';
    copy.remove('api_url');
    copy.remove('api_var');
  }
  return copy;
}

Map<String, dynamic> buildCausalRulePayload({
  Map<String, dynamic>? existing,
  required String name,
  required bool enabled,
  required String scope,
  required List<String> scopeIds,
  required int priority,
  required int cooldownMs,
  required String cooldownKey,
  required String logic,
  required List<Map<String, dynamic>> conditions,
  required List<Map<String, dynamic>> actions,
}) {
  final out = <String, dynamic>{
    if (existing != null) ...aiDeepCopyMap(existing),
    'name': name.trim(),
    'enabled': enabled,
    'scope': kCausalScopes.contains(scope) ? scope : 'global',
    'scopeIds': scope == 'global'
        ? <String>[]
        : [for (final s in scopeIds) if (s.trim().isNotEmpty) s.trim()],
    'priority': priority,
    'cooldownMs': cooldownMs < 0 ? 0 : cooldownMs,
    'cooldownKey':
        kCausalCooldownKeys.contains(cooldownKey) ? cooldownKey : 'per-user',
    'logic': logic == 'and' ? 'and' : 'or',
    'conditions': [for (final c in conditions) normalizeCausalCondition(c)],
    'actions': [for (final a in actions) normalizeCausalAction(a)],
  };
  out.remove('createdAt');
  out.remove('updatedAt');
  return out;
}

Map<String, dynamic> stripRuleTimestamps(Map<String, dynamic> rule) {
  final copy = aiDeepCopyMap(rule);
  copy.remove('createdAt');
  copy.remove('updatedAt');
  copy.remove('deduplicated');
  return copy;
}
