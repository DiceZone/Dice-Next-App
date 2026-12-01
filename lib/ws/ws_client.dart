import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../api/cookie_jar.dart';

class WsEvent {
  const WsEvent({
    required this.type,
    required this.timestamp,
    this.payload,
  });

  final String type;
  final String timestamp;
  final dynamic payload;
}

typedef WsEventHandler = void Function(dynamic payload, WsEvent event);

/// WebSocket client aligned with Dice-Next-WebUI/src/lib/ws-client.ts:
/// - `{ "type", "timestamp", "payload" }` envelope
/// - 30s heartbeat (`ws:ping` / `ws:pong`)
/// - Exponential backoff reconnect (1s base, 30s max)
class CoreWsClient {
  CoreWsClient({
    required this.cookieJar,
    this.reconnectBaseDelay = const Duration(seconds: 1),
    this.reconnectMaxDelay = const Duration(seconds: 30),
    this.heartbeatInterval = const Duration(seconds: 30),
    this.onConnectionChanged,
  });

  final PersistentCookieJar cookieJar;
  final Duration reconnectBaseDelay;
  final Duration reconnectMaxDelay;
  final Duration heartbeatInterval;
  final void Function(bool connected)? onConnectionChanged;

  Uri? _wsUri;
  WebSocket? _socket;
  StreamSubscription<dynamic>? _sub;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;
  int _reconnectAttempts = 0;
  bool _connected = false;
  bool _manuallyClosed = false;

  final Map<String, Set<WsEventHandler>> _handlers = {};

  bool get isConnected => _connected;

  static Uri wsUriFromBaseUrl(String baseUrl) {
    final httpUri = Uri.parse(baseUrl);
    final wsScheme = httpUri.scheme == 'https' ? 'wss' : 'ws';
    return httpUri.replace(scheme: wsScheme, path: '/ws');
  }

  Future<void> connect(String baseUrl) async {
    _wsUri = wsUriFromBaseUrl(baseUrl);
    _manuallyClosed = false;
    _reconnectAttempts = 0;
    await _openSocket();
  }

  Future<void> _openSocket() async {
    final uri = _wsUri;
    if (uri == null || _manuallyClosed) return;

    await _cleanupSocket();

    try {
      final httpOrigin = uri.replace(
        scheme: uri.scheme == 'wss' ? 'https' : 'http',
        path: '/',
      );
      final cookie = cookieJar.cookieHeaderFor(httpOrigin);
      final headers = <String, dynamic>{
        'Cookie': ?cookie,
      };
      final socket = await WebSocket.connect(
        uri.toString(),
        headers: headers,
      ).timeout(const Duration(seconds: 8));

      if (_manuallyClosed) {
        await socket.close(WebSocketStatus.normalClosure);
        return;
      }

      _socket = socket;
      _connected = true;
      _reconnectAttempts = 0;
      onConnectionChanged?.call(true);
      _startHeartbeat();
      _dispatch('ws:connected', null);

      _sub = socket.listen(
        _handleMessage,
        onError: (_) {},
        onDone: _handleDone,
        cancelOnError: false,
      );
    } catch (_) {
      _setDisconnected();
      _scheduleReconnect();
    }
  }

  void _handleMessage(dynamic raw) {
    if (raw is! String) return;
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return;
      final type = map['type'] as String?;
      if (type == null || type.isEmpty) return;
      if (type == 'ws:pong') return;
      final event = WsEvent(
        type: type,
        timestamp: map['timestamp'] as String? ?? DateTime.now().toUtc().toIso8601String(),
        payload: map['payload'],
      );
      _dispatch(type, event.payload, event);
    } catch (_) {
      // Ignore malformed frames.
    }
  }

  void _handleDone() {
    _setDisconnected();
    _dispatch('ws:disconnected', null);
    if (!_manuallyClosed) {
      _scheduleReconnect();
    }
  }

  void _setDisconnected() {
    _stopHeartbeat();
    if (_connected) {
      _connected = false;
      onConnectionChanged?.call(false);
    }
  }

  void _startHeartbeat() {
    _stopHeartbeat();
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      final socket = _socket;
      if (socket != null && socket.readyState == WebSocket.open) {
        try {
          socket.add(jsonEncode({
            'type': 'ws:ping',
            'timestamp': DateTime.now().toUtc().toIso8601String(),
          }));
        } catch (_) {}
      }
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  void _scheduleReconnect() {
    if (_manuallyClosed) return;
    _reconnectTimer?.cancel();
    final factor = pow(2, _reconnectAttempts).toInt();
    final delayMs = min(
      reconnectBaseDelay.inMilliseconds * factor,
      reconnectMaxDelay.inMilliseconds,
    );
    _reconnectAttempts++;
    _reconnectTimer = Timer(Duration(milliseconds: delayMs), () {
      _openSocket();
    });
  }

  void Function() on(String eventType, WsEventHandler handler) {
    _handlers.putIfAbsent(eventType, () => <WsEventHandler>{}).add(handler);
    return () => off(eventType, handler);
  }

  void off(String eventType, WsEventHandler handler) {
    final set = _handlers[eventType];
    if (set == null) return;
    set.remove(handler);
    if (set.isEmpty) _handlers.remove(eventType);
  }

  void _dispatch(String type, dynamic payload, [WsEvent? fullEvent]) {
    final handlers = _handlers[type];
    if (handlers == null || handlers.isEmpty) return;
    final event = fullEvent ??
        WsEvent(
          type: type,
          timestamp: DateTime.now().toUtc().toIso8601String(),
          payload: payload,
        );
    for (final handler in List<WsEventHandler>.from(handlers)) {
      try {
        handler(payload, event);
      } catch (_) {}
    }
  }

  Future<void> _cleanupSocket() async {
    _stopHeartbeat();
    await _sub?.cancel();
    _sub = null;
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      try {
        await socket.close(WebSocketStatus.normalClosure);
      } catch (_) {}
    }
  }

  Future<void> disconnect() async {
    _manuallyClosed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _cleanupSocket();
    _setDisconnected();
  }

  Future<void> dispose() async {
    await disconnect();
    _handlers.clear();
  }
}
