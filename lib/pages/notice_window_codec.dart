import 'dart:convert';

/// Pure lossless codec for Dice-Next Notice Windows
/// (`/api/system/notice/windows` & `notice_windows.h`).
///
/// Editing any field of a Notice Window MUST preserve:
/// - All `subscriptions[]` policies (not just the first)
/// - Event-level subscriptions (`subscription: 'events'`, `events[]`)
/// - Source filters (`mode: all|platforms|accounts`, `platforms[]`, `adapter_ids[]`, `include_system`)
/// - Per-policy `sender` (`delivery`, `adapter_ids`, `preferred_adapter`) when `mixed_delivery`
/// - Channel extras (`preferred_adapter`, `transport`, `method`, `headers`, `body_template`)
Map<String, dynamic> noticeDeepCopyMap(Map<dynamic, dynamic> src) =>
    jsonDecode(jsonEncode(src)) as Map<String, dynamic>;

List<dynamic> noticeDeepCopyList(List<dynamic> src) =>
    jsonDecode(jsonEncode(src)) as List<dynamic>;

String normalizeNoticePlatform(String raw) =>
    raw == 'openopq' ? 'onebot_v11' : raw;

Map<String, dynamic> emptyNoticeSubscription() => {
      'name': '',
      'enabled': true,
      'subscription': 'levels',
      'level_mask': 15,
      'events': <String>[],
      'source': {
        'mode': 'all',
        'platforms': <String>[],
        'adapter_ids': <String>[],
        'include_system': true,
      },
    };

List<Map<String, dynamic>> noticeCloneSubscriptions(dynamic raw) {
  if (raw is List && raw.isNotEmpty) {
    final out = <Map<String, dynamic>>[];
    for (final item in raw) {
      if (item is Map) {
        final copy = noticeDeepCopyMap(item);
        copy['name'] = '${copy['name'] ?? ''}';
        copy['enabled'] = copy['enabled'] != false;
        copy['subscription'] =
            copy['subscription'] == 'events' ? 'events' : 'levels';
        copy['level_mask'] = (copy['level_mask'] as num?)?.toInt() ?? 15;
        copy['events'] = (copy['events'] is List)
            ? (copy['events'] as List).map((e) => e.toString()).toList()
            : <String>[];
        final rawSrc = copy['source'] is Map
            ? Map<String, dynamic>.from(copy['source'] as Map)
            : <String, dynamic>{};
        final mode = '${rawSrc['mode'] ?? 'all'}';
        copy['source'] = {
          ...rawSrc,
          'mode': (mode == 'platforms' || mode == 'accounts') ? mode : 'all',
          'platforms': (rawSrc['platforms'] is List)
              ? (rawSrc['platforms'] as List).map((e) => e.toString()).toList()
              : <String>[],
          'adapter_ids': (rawSrc['adapter_ids'] is List)
              ? (rawSrc['adapter_ids'] as List)
                  .map((e) => e.toString())
                  .toList()
              : <String>[],
          'include_system': rawSrc['include_system'] != false,
        };
        out.add(copy);
      }
    }
    if (out.isNotEmpty) return out;
  }
  return [emptyNoticeSubscription()];
}

List<Map<String, dynamic>> noticeMetaAccounts(Map<String, dynamic> meta) {
  final raw = meta['accounts'];
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((m) => Map<String, dynamic>.from(m))
      .toList();
}

List<Map<String, dynamic>> noticeMetaCatalog(Map<String, dynamic> meta) {
  final raw = meta['catalog'];
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((m) => Map<String, dynamic>.from(m))
      .toList();
}

List<String> noticeDefaultSendersForPlatform(
  String platform,
  List<Map<String, dynamic>> accounts,
) {
  final norm = normalizeNoticePlatform(platform);
  for (final a in accounts) {
    if (normalizeNoticePlatform('${a['platform'] ?? ''}') == norm) {
      final id = '${a['id'] ?? ''}'.trim();
      if (id.isNotEmpty) return [id];
    }
  }
  return const [];
}

Map<String, dynamic> buildNoticeWindowPayload({
  required Map<String, dynamic>? existing,
  required String name,
  required bool enabled,
  required String kind,
  required String platform,
  required bool isGroup,
  required String chatId,
  required List<String> senderAdapterIds,
  required bool senderModified,
  required String emailTo,
  required String webhookUrl,
  required String webhookProfile,
  Map<String, dynamic>? webhookBodyTemplate,
  Map<String, dynamic>? webhookHeaders,
  required List<Map<String, dynamic>> subscriptions,
}) {
  final existingCh = existing?['channel'] is Map
      ? noticeDeepCopyMap(existing!['channel'] as Map)
      : <String, dynamic>{};
  final sameKind = existingCh['kind'] == kind;

  Map<String, dynamic> channel;
  if (kind == 'smtp') {
    channel = {
      if (sameKind) ...existingCh,
      'kind': 'smtp',
      'to': emailTo.trim(),
      'transport': sameKind && existingCh['transport'] != null
          ? existingCh['transport']
          : 'shared',
    };
  } else if (kind == 'webhook') {
    channel = {
      if (sameKind) ...existingCh,
      'kind': 'webhook',
      'url': webhookUrl.trim(),
      'profile': webhookProfile,
      'method': sameKind && existingCh['method'] != null
          ? existingCh['method']
          : 'POST',
    };
    if (webhookHeaders != null) {
      channel['headers'] = webhookHeaders;
    }
    if (webhookProfile == 'custom') {
      if (webhookBodyTemplate != null) {
        channel['body_template'] = webhookBodyTemplate;
      }
    } else {
      channel.remove('body_template');
    }
  } else {
    final normPlatform = normalizeNoticePlatform(platform);
    final preserveLegacySender =
        existing != null && sameKind && !senderModified;
    channel = {
      if (sameKind) ...existingCh,
      'kind': 'chat',
      'platform': normPlatform,
      'chat_id': chatId.trim(),
      'is_group': isGroup,
    };
    if (!preserveLegacySender) {
      channel['delivery'] = 'selected';
      channel['adapter_ids'] = List<String>.from(senderAdapterIds);
    } else {
      channel['delivery'] = existingCh['delivery'] ?? 'selected';
      if (existingCh['adapter_ids'] is List) {
        channel['adapter_ids'] = List<String>.from(
          (existingCh['adapter_ids'] as List).map((e) => e.toString()),
        );
      } else {
        channel['adapter_ids'] = List<String>.from(senderAdapterIds);
      }
    }
    channel.remove('display_name');
  }

  final outSubs = subscriptions.map((sub) {
    final copy = noticeDeepCopyMap(sub);
    if (kind == 'chat') {
      if (senderModified || existing == null || !sameKind) {
        copy['sender'] = {
          'delivery': 'selected',
          'adapter_ids': List<String>.from(senderAdapterIds),
        };
      }
    } else {
      copy.remove('sender');
    }
    return copy;
  }).toList();

  return {
    'name': name.trim(),
    'enabled': enabled,
    'channel': channel,
    'subscriptions': outSubs,
  };
}
