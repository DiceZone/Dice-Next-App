import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../platform/core_discovery.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../theme/dice_logo.dart';
import '../widgets/secret_text_field.dart';
import '../widgets/v2_ui.dart';

/// Strong password check mirroring Dice-Next core `WebAuth::isValidNewPassword`.
bool isStrongPanelPassword(String pw) {
  if (pw.length < 8 || pw.length > 64) return false;
  var hasUpper = false;
  var hasLower = false;
  var hasDigit = false;
  var hasSymbol = false;
  for (final code in pw.codeUnits) {
    if (code < 0x21 || code > 0x7E) return false;
    if (code >= 0x41 && code <= 0x5A) {
      hasUpper = true;
    } else if (code >= 0x61 && code <= 0x7A) {
      hasLower = true;
    } else if (code >= 0x30 && code <= 0x39) {
      hasDigit = true;
    } else {
      hasSymbol = true;
    }
  }
  return hasUpper && hasLower && hasDigit && hasSymbol;
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.child});

  final Widget child;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _passwordController = ObscuringTextEditingController();
  final _newPasswordController = ObscuringTextEditingController();
  final _confirmController = ObscuringTextEditingController();
  final _coreUrlController = TextEditingController();

  bool _trustDevice = false;
  bool _submitting = false;
  bool _editingCoreUrl = false;
  String? _error;

  @override
  void dispose() {
    _passwordController.dispose();
    _newPasswordController.dispose();
    _confirmController.dispose();
    _coreUrlController.dispose();
    super.dispose();
  }

  Future<void> _handleSetup(AppState app, AppLocalizations l10n) async {
    final pw = _newPasswordController.text;
    final confirm = _confirmController.text;
    if (!isStrongPanelPassword(pw)) {
      setState(() => _error = l10n.t('auth.setup_short'));
      return;
    }
    if (pw != confirm) {
      setState(() => _error = l10n.t('auth.setup_mismatch'));
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final res = await app.setupPassword(
      password: pw,
      trustDevice: _trustDevice,
    );
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (!res.ok) {
        _error = res.errorMessage ?? l10n.t('auth.error');
      } else {
        _newPasswordController.clear();
        _confirmController.clear();
      }
    });
  }

  Future<void> _handleLogin(AppState app, AppLocalizations l10n) async {
    final pw = _passwordController.text;
    if (pw.isEmpty) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final res = await app.login(password: pw, trustDevice: _trustDevice);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (res.mustChangePassword) {
        _error = null;
      } else if (!res.ok) {
        _error = res.rateLimited
            ? l10n.t('auth.rate_limited')
            : l10n.t('auth.wrong');
      } else {
        _passwordController.clear();
      }
    });
  }

  Future<void> _handleChangePassword(
    AppState app,
    AppLocalizations l10n,
  ) async {
    final newPw = _newPasswordController.text;
    final confirm = _confirmController.text;
    if (!isStrongPanelPassword(newPw)) {
      setState(() => _error = l10n.t('auth.setup_short'));
      return;
    }
    if (newPw != confirm) {
      setState(() => _error = l10n.t('auth.setup_mismatch'));
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final res = await app.login(
      password: _passwordController.text,
      trustDevice: _trustDevice,
      newPassword: newPw,
    );
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (!res.ok) {
        _error = res.errorMessage ?? l10n.t('auth.change_failed');
      } else {
        _passwordController.clear();
        _newPasswordController.clear();
        _confirmController.clear();
      }
    });
  }

  Future<void> _applyCoreUrl(AppState app, AppLocalizations l10n) async {
    final raw = _coreUrlController.text.trim();
    if (!CoreDiscovery.isValidCoreUrl(raw)) {
      setState(() => _error = l10n.t('core.url_invalid'));
      return;
    }
    setState(() {
      _error = null;
      _editingCoreUrl = false;
    });
    await app.setCoreUrl(raw);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.authPhase == AuthGatePhase.authenticated) {
      return widget.child;
    }

    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (app.authPhase == AuthGatePhase.loading) {
      return Scaffold(
        backgroundColor: tokens.rail,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const DiceNextLogo(size: 52),
              const SizedBox(height: 16),
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: tokens.primary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.t('header.connecting'),
                style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
              ),
            ],
          ),
        ),
      );
    }

    final Widget cardContent;
    if (_editingCoreUrl) {
      cardContent = _buildCoreUrlEditor(app, l10n, tokens);
    } else {
      cardContent = switch (app.authPhase) {
        AuthGatePhase.unreachable => _buildUnreachable(app, l10n, tokens),
        AuthGatePhase.waitDevice => _buildWaitDevice(app, l10n, tokens),
        AuthGatePhase.setup => _buildSetup(app, l10n, tokens),
        AuthGatePhase.changePassword => _buildChangePassword(app, l10n, tokens),
        AuthGatePhase.login => _buildLogin(app, l10n, tokens),
        _ => const SizedBox.shrink(),
      };
    }

    return Scaffold(
      backgroundColor: tokens.rail,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Subtle Linear-style architectural dot grid backdrop
          IgnorePointer(
            child: CustomPaint(
              painter: _DotGridPainter(
                color: tokens.foreground.withValues(alpha: isDark ? 0.06 : 0.045),
              ),
            ),
          ),
          // Whisper-soft top center radial glow
          Positioned(
            top: -180,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  width: 680,
                  height: 440,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        tokens.primary.withValues(alpha: isDark ? 0.14 : 0.08),
                        tokens.primary.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 376),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(28, 30, 28, 26),
                      decoration: BoxDecoration(
                        color: tokens.card,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: tokens.hairline),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: isDark ? 0.45 : 0.06),
                            blurRadius: 32,
                            spreadRadius: -6,
                            offset: const Offset(0, 18),
                          ),
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: isDark ? 0.25 : 0.03),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: cardContent,
                    ),
                    const SizedBox(height: 18),
                    if (!_editingCoreUrl)
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          _coreUrlController.text = app.coreUrl;
                          setState(() {
                            _error = null;
                            _editingCoreUrl = true;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.card.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: tokens.hairline),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: app.authPhase == AuthGatePhase.unreachable
                                      ? tokens.warning
                                      : tokens.success,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                app.coreUrl,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontFamily: 'monospace',
                                  color: tokens.mutedForeground,
                                ),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                l10n.t('core.change_url'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: tokens.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _brandHeader(String subtitle, AppTokens tokens) {
    return Column(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tokens.hairline),
          ),
          alignment: Alignment.center,
          child: const DiceNextLogo(size: 36),
        ),
        const SizedBox(height: 16),
        const BrandWordmark(fontSize: 21),
        const SizedBox(height: 4),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
        ),
      ],
    );
  }

  Widget _fieldLabel(String text, AppTokens tokens) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: tokens.foreground,
        ),
      ),
    );
  }

  Widget _errorText(AppTokens tokens) {
    if (_error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              LucideIcons.circleAlert,
              size: 14,
              color: tokens.destructive,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _error!,
              style: TextStyle(fontSize: 12.5, color: tokens.destructive),
            ),
          ),
        ],
      ),
    );
  }

  Widget _trustDeviceRow(AppLocalizations l10n, AppTokens tokens) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => setState(() => _trustDevice = !_trustDevice),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: Checkbox(
                value: _trustDevice,
                onChanged: (v) => setState(() => _trustDevice = v ?? false),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.t('auth.trust_device'),
                style: TextStyle(
                  fontSize: 12.5,
                  color: tokens.mutedForeground,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLogin(AppState app, AppLocalizations l10n, AppTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _brandHeader(l10n.t('header.panel_title'), tokens),
        const SizedBox(height: 24),
        _fieldLabel(l10n.t('auth.password'), tokens),
        SecretTextField(
          controller: _passwordController,
          autofocus: true,
          maxLength: 64,
          hintText: l10n.t('auth.prompt'),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _handleLogin(app, l10n),
        ),
        const SizedBox(height: 14),
        _trustDeviceRow(l10n, tokens),
        _errorText(tokens),
        const SizedBox(height: 18),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _passwordController,
          builder: (ctx, val, _) {
            final hasText = val.text.isNotEmpty;
            return AnimatedOpacity(
              duration: const Duration(milliseconds: 120),
              opacity: (!_submitting && hasText) ? 1.0 : 0.55,
              child: V2Button(
                fullWidth: true,
                label: _submitting
                    ? l10n.t('auth.logging_in')
                    : l10n.t('auth.login'),
                onPressed: _submitting ? null : () => _handleLogin(app, l10n),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSetup(AppState app, AppLocalizations l10n, AppTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _brandHeader(l10n.t('auth.setup_title'), tokens),
        const SizedBox(height: 12),
        Text(
          l10n.t('auth.setup_desc'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
        ),
        const SizedBox(height: 20),
        _fieldLabel(l10n.t('auth.password'), tokens),
        SecretTextField(
          controller: _newPasswordController,
          autofocus: true,
          maxLength: 64,
          hintText: l10n.t('auth.setup_password'),
        ),
        const SizedBox(height: 12),
        _fieldLabel(l10n.t('auth.setup_confirm'), tokens),
        SecretTextField(
          controller: _confirmController,
          maxLength: 64,
          hintText: l10n.t('auth.setup_confirm'),
          onSubmitted: (_) => _handleSetup(app, l10n),
        ),
        const SizedBox(height: 14),
        _trustDeviceRow(l10n, tokens),
        _errorText(tokens),
        const SizedBox(height: 18),
        V2Button(
          fullWidth: true,
          label: l10n.t('auth.setup_submit'),
          onPressed: _submitting ? null : () => _handleSetup(app, l10n),
        ),
      ],
    );
  }

  Widget _buildWaitDevice(
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _brandHeader(l10n.t('auth.setup_on_device_title'), tokens),
        const SizedBox(height: 14),
        Text(
          l10n.t('auth.setup_on_device_desc'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: tokens.foreground),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: tokens.hairline),
          ),
          child: Text(
            l10n.t('auth.setup_on_device_hint'),
            style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
          ),
        ),
        const SizedBox(height: 18),
        V2Button(
          fullWidth: true,
          icon: LucideIcons.refreshCw,
          label: l10n.t('auth.setup_on_device_retry'),
          onPressed: () => app.probeCore(),
        ),
      ],
    );
  }

  Widget _buildChangePassword(
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _brandHeader(l10n.t('auth.change_title'), tokens),
        const SizedBox(height: 10),
        Text(
          l10n.t('auth.change_desc'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
        ),
        const SizedBox(height: 20),
        _fieldLabel(l10n.t('auth.password'), tokens),
        SecretTextField(
          controller: _newPasswordController,
          autofocus: true,
          maxLength: 64,
          hintText: l10n.t('auth.setup_password'),
        ),
        const SizedBox(height: 12),
        _fieldLabel(l10n.t('auth.setup_confirm'), tokens),
        SecretTextField(
          controller: _confirmController,
          maxLength: 64,
          hintText: l10n.t('auth.setup_confirm'),
          onSubmitted: (_) => _handleChangePassword(app, l10n),
        ),
        _errorText(tokens),
        const SizedBox(height: 18),
        V2Button(
          fullWidth: true,
          label: l10n.t('auth.change_submit'),
          onPressed:
              _submitting ? null : () => _handleChangePassword(app, l10n),
        ),
      ],
    );
  }

  Widget _buildUnreachable(
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _brandHeader(l10n.t('core.unreachable_title'), tokens),
        const SizedBox(height: 12),
        Text(
          l10n.t('core.unreachable_desc'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
        ),
        if (app.connectionError != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: tokens.hairline),
            ),
            child: Text(
              '${app.coreUrl}\n${app.connectionError}',
              style: TextStyle(
                fontSize: 11.5,
                fontFamily: 'monospace',
                color: tokens.mutedForeground,
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
        V2Button(
          fullWidth: true,
          icon: LucideIcons.refreshCw,
          label: l10n.t('common.retry'),
          onPressed: () => app.probeCore(),
        ),
      ],
    );
  }

  Widget _buildCoreUrlEditor(
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _brandHeader(l10n.t('core.connect_title'), tokens),
        const SizedBox(height: 10),
        Text(
          l10n.t('core.connect_desc'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
        ),
        const SizedBox(height: 20),
        _fieldLabel(l10n.t('core.url_label'), tokens),
        TextField(
          controller: _coreUrlController,
          autofocus: true,
          decoration: InputDecoration(hintText: l10n.t('core.url_hint')),
          onSubmitted: (_) => _applyCoreUrl(app, l10n),
        ),
        _errorText(tokens),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: V2Button(
                variant: V2ButtonVariant.outline,
                label: l10n.t('common.cancel'),
                onPressed: () => setState(() {
                  _error = null;
                  _editingCoreUrl = false;
                }),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: V2Button(
                label: l10n.t('core.connect_btn'),
                onPressed: () => _applyCoreUrl(app, l10n),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DotGridPainter extends CustomPainter {
  _DotGridPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const step = 24.0;
    for (double y = step / 2; y < size.height; y += step) {
      for (double x = step / 2; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 1.0, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter old) => old.color != color;
}
