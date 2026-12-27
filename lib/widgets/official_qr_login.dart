import 'dart:async';
import 'dart:io';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../platform/android_bridge.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import 'v2_ui.dart';

/// QQ Official Bot binding by QR code, same flow as the WebUI adapter form:
/// start a session, show the QR (desktop) or open QQ (phone), poll every two
/// seconds, and hand the AppID / AppSecret to [onCompleted] once scanned.
///
/// Leaving the form disposes this widget, which stops the polling.
class OfficialQrLogin extends StatefulWidget {
  const OfficialQrLogin({
    super.key,
    required this.manual,
    required this.onManualChanged,
    required this.onCompleted,
  });

  /// Whether the AppID / AppSecret fields are shown instead of the QR.
  final bool manual;
  final ValueChanged<bool> onManualChanged;
  final void Function(String appId, String appSecret) onCompleted;

  @override
  State<OfficialQrLogin> createState() => _OfficialQrLoginState();
}

class _OfficialQrLoginState extends State<OfficialQrLogin> {
  /// Phones open QQ directly; desktops show a code to scan.
  static final bool _jumpLogin = Platform.isAndroid || Platform.isIOS;

  String? _url;
  bool _busy = false;
  bool _showCode = false;
  int _generation = 0;
  Timer? _timer;

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  void _stop() {
    _generation++;
    _timer?.cancel();
    _url = null;
    _busy = false;
  }

  Future<void> _start() async {
    final api = context.read<AppState>().api;
    final generation = ++_generation;
    setState(() => _busy = true);
    try {
      final res = await api.postJson('/api/adapters/qq-official/qr/start');
      if (!mounted || generation != _generation) return;
      final data = res is Map ? res : const {};
      final sessionId = '${data['sessionId'] ?? ''}';
      final url = '${data['url'] ?? ''}';
      if (sessionId.isEmpty || url.isEmpty) {
        throw Exception(context.tr('adapters.qr_error'));
      }
      setState(() => _url = url);
      if (_jumpLogin) await _openQq(url);
      _schedulePoll(sessionId, generation);
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(_stop);
      _toast('${context.tr('adapters.qr_failed')}: $e');
    }
  }

  void _schedulePoll(String sessionId, int generation) {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), () => _poll(sessionId, generation));
  }

  Future<void> _poll(String sessionId, int generation) async {
    if (!mounted || generation != _generation) return;
    final api = context.read<AppState>().api;
    try {
      final res = await api.getJson(
          '/api/adapters/qq-official/qr/${Uri.encodeComponent(sessionId)}');
      if (!mounted || generation != _generation) return;
      final data = res is Map ? res : const {};
      final status = '${data['status'] ?? ''}';
      final appId = '${data['appId'] ?? ''}';
      final appSecret = '${data['appSecret'] ?? ''}';
      if (status == 'completed' && appId.isNotEmpty && appSecret.isNotEmpty) {
        setState(_stop);
        widget.onCompleted(appId, appSecret);
        return;
      }
      if (status == 'expired') {
        setState(_stop);
        return;
      }
    } catch (_) {
      // A missed poll is retried; the session expiry ends the loop.
    }
    _schedulePoll(sessionId, generation);
  }

  Future<void> _openQq(String url) async {
    if (AndroidBridge.isAndroid) {
      await AndroidBridge.openExternalUrl(url);
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final muted = TextStyle(fontSize: 12.5, color: tokens.mutedForeground);

    Widget link(String text, VoidCallback onTap) => InkWell(
          borderRadius: BorderRadius.circular(tokens.radiusMd),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(text, textAlign: TextAlign.center, style: muted),
          ),
        );

    final manualToggle = link(
      widget.manual
          ? context.tr('adapters.qr_switch')
          : '${context.tr('adapters.manual_input')} AppID${context.tr('adapters.and')}AppSecret',
      () {
        setState(() {
          _stop();
          _showCode = false;
        });
        widget.onManualChanged(!widget.manual);
      },
    );

    if (widget.manual) return manualToggle;

    final Widget body;
    if (_jumpLogin && !_showCode) {
      body = Column(
        children: [
          Text(
            context.tr(_url != null ? 'adapters.qr_waiting_app' : 'adapters.qr_hint_app'),
            textAlign: TextAlign.center,
            style: muted,
          ),
          const SizedBox(height: 12),
          V2Button(
            icon: LucideIcons.externalLink,
            label: context.tr(_busy && _url == null ? 'adapters.qr_loading' : 'adapters.qr_open_qq'),
            onPressed: _busy && _url == null
                ? null
                : () => _url != null ? _openQq(_url!) : _start(),
          ),
        ],
      );
    } else {
      body = Center(
        child: Container(
          // 取得二维码后放大，方便手机识别。
          width: _url != null ? 240 : 176,
          height: _url != null ? 240 : 176,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(tokens.r(12)),
            border: Border.all(color: tokens.hairline),
          ),
          padding: const EdgeInsets.all(8),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Opacity(
                opacity: _url != null ? 1 : 0.25,
                child: Semantics(
                  label: context.tr('adapters.qr_label'),
                  child: QrImageView(
                    data: _url ?? 'DiceNext-QQOfficial-Login',
                    backgroundColor: Colors.white,
                  ),
                ),
              ),
              if (_url == null)
                V2Button(
                  size: V2ButtonSize.sm,
                  icon: LucideIcons.scanLine,
                  label: context.tr(_busy ? 'adapters.qr_loading' : 'adapters.qr_start'),
                  onPressed: _busy ? null : _start,
                ),
            ],
          ),
        ),
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          body,
          if (_url != null && (_showCode || !_jumpLogin)) ...[
            const SizedBox(height: 8),
            Text(context.tr('adapters.qr_hint'), textAlign: TextAlign.center, style: muted),
          ],
          if (_jumpLogin)
            link(
              context.tr(_showCode ? 'adapters.qr_open_qq' : 'adapters.qr_show_code'),
              () => setState(() => _showCode = !_showCode),
            ),
          manualToggle,
        ],
      ),
    );
  }
}
