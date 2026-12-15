import 'core_api_client.dart';
import 'generated/core_wire.g.dart';

bool inQQRecallWindow(String timestamp, DateTime now) {
  final n = int.tryParse(timestamp);
  final ms = n == null
      ? DateTime.tryParse(timestamp)?.millisecondsSinceEpoch
      : (n > 100000000000 ? n : n * 1000);
  if (ms == null) return false;
  final age = now.millisecondsSinceEpoch - ms;
  return age >= 0 && age < 120000;
}

String qqGroupError(Object error) {
  if (error is ApiException) {
    if (error.message.contains('unknown section') || error.code == 404) {
      return 'unsupported';
    }
    return switch (error.code) {
      11253 || 11254 || 40012010 => 'denied',
      40062003 => 'no_recall',
      40064004 => 'expired',
      40064009 || 40064010 => 'recalled',
      _ => 'failed',
    };
  }
  return 'failed';
}

/// Absent permission snapshots on older cores leave authorization to QQ.
bool? qqGrant(QQGroupAdminWire state, String permission) {
  if (state.memberRole == 'member') return false;
  return state.adminPermissions
      ?.where((p) => p.permission == permission)
      .firstOrNull
      ?.groupAuthorized;
}

class QQGroupApi {
  const QQGroupApi(this.client, this.group, this.adapter, this.endpoint);
  final CoreApiClient client;
  final String group;
  final String adapter;
  final String endpoint;

  Future<Map<String, dynamic>> readRaw(
    String section, {
    String cursor = '',
    int? limit,
  }) async {
    final query = Uri(
      queryParameters: {
        'section': section,
        'adapterId': adapter,
        'endpointId': endpoint,
        if (cursor.isNotEmpty) 'cursor': cursor,
        if (limit != null) 'limit': '$limit',
      },
    ).query;
    final platform = Uri.encodeComponent('qq_official');
    final gid = Uri.encodeComponent(group);
    final data = await client.getJson(
      '/api/groups/$platform/$gid/qq-official-admin?$query',
      timeout: const Duration(seconds: 12),
    );
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid QQ response');
    }
    return data;
  }

  Future<dynamic> act(
    String action, {
    Map<String, dynamic> params = const {},
  }) {
    final platform = Uri.encodeComponent('qq_official');
    final gid = Uri.encodeComponent(group);
    return client.postJson(
      '/api/groups/$platform/$gid/qq-official-admin',
      body: {
        'adapterId': adapter,
        'endpointId': endpoint,
        'action': action,
        ...params,
      },
      timeout: const Duration(seconds: 15),
    );
  }

  Future<QQGroupAdminWire> read(
    String section, {
    String cursor = '',
    String messageId = '',
  }) async {
    final query = Uri(
      queryParameters: {
        'section': section,
        'adapterId': adapter,
        'endpointId': endpoint,
        if (cursor.isNotEmpty) 'cursor': cursor,
        if (messageId.isNotEmpty) 'messageId': messageId,
      },
    ).query;
    final platform = Uri.encodeComponent('qq_official');
    final gid = Uri.encodeComponent(group);
    final data = await client.getJson(
      '/api/groups/$platform/$gid/qq-official-admin?$query',
      timeout: Duration(seconds: section == 'recallCheck' ? 3 : 12),
    );
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid QQ response');
    }
    return QQGroupAdminWire.fromJson(data);
  }
}
