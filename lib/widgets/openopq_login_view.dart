import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import 'confirm_dialog.dart';
import 'v2_ui.dart';

// ============================================================================
// Pure Helpers: OpenOPQ Status, QR Decoding, Reverse WS & Webhook URL Checks
// ============================================================================

Uint8List? decodeOpenOpqQrBytes(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  var payload = raw.trim();
  final comma = payload.indexOf(',');
  if (payload.startsWith('data:') && comma >= 0) {
    payload = payload.substring(comma + 1);
  }
  try {
    final bytes = base64Decode(payload);
    return bytes.isEmpty ? null : bytes;
  } catch (_) {
    return null;
  }
}

/// Returns true if the core URL is local/private or non-HTTPS, meaning QQ
/// Official Webhook callbacks will NOT reach it from the public internet.
bool isLocalOrPrivateCoreUrl(String baseUrl) {
  final uri = Uri.tryParse(baseUrl.trim());
  if (uri == null || uri.host.isEmpty) return true;
  if (uri.scheme != 'https') return true;
  final h = uri.host.toLowerCase();
  if (h == 'localhost' || h == '127.0.0.1' || h == '::1' || h == '0.0.0.0') {
    return true;
  }
  if (h.startsWith('10.') ||
      h.startsWith('192.168.') ||
      h.endsWith('.local') ||
      h.endsWith('.lan')) {
    return true;
  }
  final m172 = RegExp(r'^172\.(\d+)\.').firstMatch(h);
  if (m172 != null) {
    final second = int.tryParse(m172.group(1)!) ?? 0;
    if (second >= 16 && second <= 31) return true;
  }
  return false;
}

String buildOfficialWebhookCallbackUrl(String baseUrl) {
  final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  return '$trimmed/api/qq-official/webhook';
}

// ============================================================================
// 1. OpenOPQ Built-in Login Dialog (2s polling, stops immediately on dispose!)
// ============================================================================

Future<void> showOpenOpqLoginDialog(
  BuildContext context, {
  required String adapterId,
  required String adapterName,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => OpenOpqLoginDialog(
      adapterId: adapterId,
      adapterName: adapterName,
    ),
  );
}

class OpenOpqLoginDialog extends StatefulWidget {
  const OpenOpqLoginDialog({
    super.key,
    required this.adapterId,
    required this.adapterName,
    this.pollInterval = const Duration(seconds: 2),
  });

  final String adapterId;
  final String adapterName;
  final Duration pollInterval;

  @override
  State<OpenOpqLoginDialog> createState() => _OpenOpqLoginDialogState();
}

class _OpenOpqLoginDialogState extends State<OpenOpqLoginDialog> {
  static const _scannedPhases = {'authenticating', 'securing', 'registering'};
  static const _freshPhases = {'idle', 'ready'};

  Timer? _timer;
  Map<String, dynamic>? _status;
  String? _loadError;
  bool _busy = false;
  bool _autoRequested = false;
  int _reqEpoch = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refresh();
      _timer = Timer.periodic(widget.pollInterval, (_) {
        if (mounted) _refresh();
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    final id = Uri.encodeComponent(widget.adapterId);
    final epoch = ++_reqEpoch;
    try {
      final raw = await api.getJson('/api/adapters/$id/openopq');
      if (!mounted || epoch != _reqEpoch) return;
      final map = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{};
      setState(() {
        _status = map;
        _loadError = null;
      });
      _maybeAutoRequestQr(map);
    } catch (e) {
      if (!mounted || epoch != _reqEpoch) return;
      setState(() => _loadError = '$e');
    }
  }

  void _maybeAutoRequestQr(Map<String, dynamic> map) {
    if (_busy || _autoRequested) return;
    final stage = '${map['stage'] ?? ''}';
    final console = map['console'] is Map
        ? Map<String, dynamic>.from(map['console'] as Map)
        : null;
    final phase = '${console?['phase'] ?? ''}';
    if (stage == 'running' && console != null && _freshPhases.contains(phase)) {
      _autoRequested = true;
      _act('login');
    }
  }

  Future<void> _act(String action) async {
    if (_busy || !mounted) return;
    if (action == 'disconnect') {
      final confirmed = await showConfirmDialog(
        context,
        title: context.tr('app_native.platform_ext.openopq_disconnect'),
        message:
            context.tr('app_native.platform_ext.openopq_disconnect_confirm'),
        destructive: true,
      );
      if (!confirmed || !mounted) return;
    }
    final api = context.read<AppState>().api;
    final id = Uri.encodeComponent(widget.adapterId);
    setState(() {
      _busy = true;
      _loadError = null;
    });
    try {
      final raw = await api.postJson('/api/adapters/$id/openopq/$action');
      if (!mounted) return;
      setState(() {
        if (raw is Map) _status = Map<String, dynamic>.from(raw);
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = '$e';
        _busy = false;
      });
    }
  }

  String _stageLabel(BuildContext context, String stage, bool hasConsole) {
    if (stage == 'running' && !hasConsole) {
      return context.tr('app_native.platform_ext.openopq_stage_starting');
    }
    return switch (stage) {
      'idle' => context.tr('app_native.platform_ext.openopq_stage_idle'),
      'preparing' =>
        context.tr('app_native.platform_ext.openopq_stage_preparing'),
      'downloading' =>
        context.tr('app_native.platform_ext.openopq_stage_downloading'),
      'running' => context.tr('app_native.platform_ext.openopq_stage_running'),
      'backoff' => context.tr('app_native.platform_ext.openopq_stage_backoff'),
      'key_rejected' =>
        context.tr('app_native.platform_ext.openopq_stage_key_rejected'),
      'failed' => context.tr('app_native.platform_ext.openopq_stage_failed'),
      'stopped' => context.tr('app_native.platform_ext.openopq_stage_stopped'),
      _ => stage.isEmpty ? context.tr('common.loading') : stage,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final status = _status;
    final stage = '${status?['stage'] ?? ''}';
    final console = status?['console'] is Map
        ? Map<String, dynamic>.from(status!['console'] as Map)
        : null;
    final phase = '${console?['phase'] ?? ''}';
    final online = phase == 'online' && console?['online'] == true;
    final scanned = _scannedPhases.contains(phase);
    final qrBytes = decodeOpenOpqQrBytes(console?['qr']?.toString());
    final qrExpired = phase == 'waiting' && qrBytes == null;
    final download = status?['download'] is Map
        ? Map<String, dynamic>.from(status!['download'] as Map)
        : null;
    final dlBytes = (download?['bytes'] as num?)?.toDouble() ?? 0;
    final dlTotal = (download?['total'] as num?)?.toDouble() ?? 0;
    final dlProgress =
        stage == 'downloading' && dlTotal > 0 ? (dlBytes / dlTotal).clamp(0.0, 1.0) : null;
    final errMsg = '${console?['error'] ?? status?['error'] ?? ''}'.trim();
    final noticeMsg = '${console?['notice'] ?? ''}'.trim();

    return AlertDialog(
      title: Row(
        children: [
          const Icon(LucideIcons.qrCode, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${context.tr('app_native.platform_ext.openopq_login_title')} · ${widget.adapterName}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  V2Badge(
                    label: online
                        ? context.tr('app_native.platform_ext.openopq_online')
                        : _stageLabel(context, stage, console != null),
                    variant: online
                        ? V2BadgeVariant.success
                        : (stage == 'failed' || stage == 'key_rejected')
                            ? V2BadgeVariant.danger
                            : V2BadgeVariant.info,
                  ),
                  if ('${status?['version'] ?? ''}'.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      'v${status!['version']}',
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        color: tokens.mutedForeground,
                      ),
                    ),
                  ],
                  const Spacer(),
                  IconButton(
                    tooltip: context.tr('common.refresh'),
                    icon: const Icon(LucideIcons.refreshCw, size: 16),
                    onPressed: _busy ? null : _refresh,
                  ),
                ],
              ),
              if (dlProgress != null) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: dlProgress),
                const SizedBox(height: 6),
                Text(
                  '${(dlBytes / 1024 / 1024).toStringAsFixed(1)} MB / ${(dlTotal / 1024 / 1024).toStringAsFixed(1)} MB (${(dlProgress * 100).round()}%)',
                  style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
                ),
              ],
              if (online) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: tokens.success.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: tokens.success.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.circleCheck, color: tokens.success),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${console?['nickname'] ?? ''} (${console?['account'] ?? status?['account'] ?? ''})',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (qrBytes != null) ...[
                const SizedBox(height: 14),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tokens.border),
                    ),
                    child: Image.memory(
                      qrBytes,
                      width: 200,
                      height: 200,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const SizedBox(
                        width: 200,
                        height: 200,
                        child: Center(child: Icon(LucideIcons.qrCode, size: 48)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  scanned
                      ? context
                          .tr('app_native.platform_ext.openopq_scanned_hint')
                      : context.tr('app_native.platform_ext.openopq_scan_hint'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
                ),
              ] else if (qrExpired) ...[
                const SizedBox(height: 14),
                Text(
                  context.tr('app_native.platform_ext.openopq_qr_expired'),
                  style: TextStyle(fontSize: 13, color: tokens.warning),
                ),
              ],
              if (noticeMsg.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  noticeMsg,
                  style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
                ),
              ],
              if (errMsg.isNotEmpty || _loadError != null) ...[
                const SizedBox(height: 8),
                Text(
                  errMsg.isNotEmpty ? errMsg : _loadError!,
                  style: TextStyle(fontSize: 12.5, color: tokens.destructive),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!online && stage == 'running')
                    V2Button(
                      key: const ValueKey('openopq-get-qr-btn'),
                      label:
                          context.tr('app_native.platform_ext.openopq_get_qr'),
                      icon: LucideIcons.qrCode,
                      loading: _busy,
                      onPressed: _busy ? null : () => _act('login'),
                    ),
                  if (!online &&
                      (phase == 'waiting' ||
                          phase == 'requesting' ||
                          scanned))
                    V2Button(
                      key: const ValueKey('openopq-cancel-btn'),
                      label: context
                          .tr('app_native.platform_ext.openopq_cancel_login'),
                      variant: V2ButtonVariant.secondary,
                      onPressed: _busy ? null : () => _act('cancel'),
                    ),
                  if (online)
                    V2Button(
                      key: const ValueKey('openopq-disconnect-btn'),
                      label: context
                          .tr('app_native.platform_ext.openopq_disconnect'),
                      icon: LucideIcons.logOut,
                      variant: V2ButtonVariant.destructive,
                      onPressed: _busy ? null : () => _act('disconnect'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('common.close')),
        ),
      ],
    );
  }
}

// ============================================================================
// 2. Reverse WS Info Dialog (LAN/WAN from /api/system/network-info{/refresh})
// ============================================================================

Future<void> showReverseWsInfoDialog(
  BuildContext context, {
  required String port,
}) async {
  final api = context.read<AppState>().api;
  final cleanPort = port.trim().replaceAll(RegExp(r'[^0-9]'), '');
  final wsPort = cleanPort.isEmpty ? '8081' : cleanPort;
  var loading = true;
  var refreshing = false;
  String? lanIp;
  String? wanIp;
  var lanStale = false;
  var wanStale = false;
  String? error;
  var initialized = false;

  void applySnapshot(dynamic raw) {
    if (raw is! Map) return;
    final lan = raw['lan'] is Map ? raw['lan'] as Map : const {};
    final wan = raw['wan'] is Map ? raw['wan'] as Map : const {};
    lanIp = lan['ip']?.toString();
    wanIp = wan['ip']?.toString();
    lanStale = lan['stale'] == true;
    wanStale = wan['stale'] == true;
  }

  Future<void> fetch(StateSetter setDlg, {bool forceRefresh = false}) async {
    setDlg(() {
      if (forceRefresh) {
        refreshing = true;
      } else {
        loading = true;
      }
      error = null;
    });
    try {
      final raw = forceRefresh
          ? await api.postJson('/api/system/network-info/refresh')
          : await api.getJson('/api/system/network-info');
      applySnapshot(raw);
      setDlg(() {
        loading = false;
        refreshing = false;
      });
    } catch (e) {
      setDlg(() {
        error = '$e';
        loading = false;
        refreshing = false;
      });
    }
  }

  Widget row(BuildContext ctx, String label, String? url, {bool stale = false}) {
    final tokens = AppTokens.of(ctx);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 58,
            child: Text(
              stale ? '$label*' : label,
              style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
            ),
          ),
          Expanded(
            child: SelectableText(
              url ?? '—',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
            ),
          ),
          IconButton(
            tooltip: context.tr('about.update_error_copy'),
            icon: const Icon(LucideIcons.copy, size: 15),
            onPressed: url == null
                ? null
                : () => Clipboard.setData(ClipboardData(text: url)),
          ),
        ],
      ),
    );
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        if (!initialized) {
          initialized = true;
          Future.microtask(() => fetch(setDlg));
        }
        return AlertDialog(
          title: Text(context.tr('app_native.platform_ext.reverse_ws_info')),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.tr('app_native.platform_ext.reverse_ws_hint'),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTokens.of(ctx).mutedForeground,
                  ),
                ),
                const SizedBox(height: 12),
                if (loading)
                  const Center(child: CircularProgressIndicator())
                else ...[
                  row(
                    ctx,
                    context.tr('app_native.platform_ext.reverse_ws_local'),
                    'ws://127.0.0.1:$wsPort',
                  ),
                  row(
                    ctx,
                    context.tr('app_native.platform_ext.reverse_ws_lan'),
                    (lanIp != null && lanIp!.isNotEmpty)
                        ? 'ws://$lanIp:$wsPort'
                        : null,
                    stale: lanStale,
                  ),
                  row(
                    ctx,
                    context.tr('app_native.platform_ext.reverse_ws_wan'),
                    (wanIp != null && wanIp!.isNotEmpty)
                        ? 'ws://$wanIp:$wsPort'
                        : null,
                    stale: wanStale,
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 6),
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
          ),
          actions: [
            V2Button(
              key: const ValueKey('reverse-ws-refresh-btn'),
              label: context.tr('common.refresh'),
              icon: LucideIcons.refreshCw,
              variant: V2ButtonVariant.secondary,
              loading: refreshing,
              onPressed: loading || refreshing
                  ? null
                  : () => fetch(setDlg, forceRefresh: true),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(context.tr('common.close')),
            ),
          ],
        );
      },
    ),
  );
}

// ============================================================================
// 3. Official Webhook Info & Warning Dialog
// ============================================================================

Future<void> showOfficialWebhookInfoDialog(
  BuildContext context, {
  required String adapterName,
  required String coreBaseUrl,
}) {
  final callbackUrl = buildOfficialWebhookCallbackUrl(coreBaseUrl);
  final needsPublicWarning = isLocalOrPrivateCoreUrl(coreBaseUrl);

  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final tokens = AppTokens.of(ctx);
      return AlertDialog(
        title: Text(
          '${context.tr('app_native.platform_ext.webhook_info')} · $adapterName',
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (needsPublicWarning) ...[
                Container(
                  key: const ValueKey('official-webhook-warning'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: tokens.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: tokens.warning.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(LucideIcons.triangleAlert,
                          size: 16, color: tokens.warning),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.tr(
                              'app_native.platform_ext.webhook_public_warn'),
                          style: TextStyle(fontSize: 12.5, color: tokens.warning),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Text(
                context.tr('app_native.platform_ext.webhook_callback_url'),
                style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      callbackUrl,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: context.tr('about.update_error_copy'),
                    icon: const Icon(LucideIcons.copy, size: 16),
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: callbackUrl)),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.tr('common.cancel')),
          ),
        ],
      );
    },
  );
}
