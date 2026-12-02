/// Avatar URL for a group or user, ported from the WebUI's
/// `components/entity-avatar.tsx` so both panels show the same pictures.
///
/// Returns null when no picture can be derived; callers then show their own
/// fallback (initials, platform icon).
String? entityAvatarUrl({
  required bool group,
  required String id,
  required String platform,
  String? avatarUrl,
  Object? bindings,
  bool virtualId = false,
}) {
  final explicit = (avatarUrl ?? '').trim();
  if (RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(explicit)) {
    return explicit;
  }
  if (!group && bindings is List) {
    for (final b in bindings) {
      if (b is! Map) continue;
      final account = '${b['adapterAccount'] ?? ''}';
      final endpoint = '${b['endpointId'] ?? ''}';
      if (b['adapterType'] == 'qq_official' &&
          RegExp(r'^[1-9]\d{0,19}$').hasMatch(account) &&
          RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(endpoint)) {
        return 'https://q.qlogo.cn/qqapp/$account/$endpoint/100';
      }
    }
  }
  // OpenIDs and generated identity IDs are not QQ numbers, even if numeric.
  if (virtualId ||
      !const {'onebot_v11', 'milky'}.contains(normalizePlatformId(platform)) ||
      !RegExp(r'^[1-9]\d{0,19}$').hasMatch(id)) {
    return null;
  }
  return group
      ? 'https://p.qlogo.cn/gh/$id/$id/100'
      : 'https://q1.qlogo.cn/g?b=qq&nk=$id&s=100';
}

/// Same aliases as the WebUI's `normalizePlatform`.
String normalizePlatformId(String? platform) {
  final value = (platform ?? '').trim().toLowerCase();
  const aliases = {
    'qq': 'onebot_v11',
    'onebot': 'onebot_v11',
    'onebot11': 'onebot_v11',
    'onebot-v11': 'onebot_v11',
    'qqofficial': 'qq_official',
    'qq-official': 'qq_official',
  };
  return aliases[value] ?? value;
}
