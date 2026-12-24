import 'dart:async';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../pages/feedback_view.dart';
import '../widgets/adapter_sub_page.dart';
import '../platform/core_discovery.dart';
import '../skin/skin_frame.dart';
import '../skin/skin_theme.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../theme/dice_logo.dart';
import '../widgets/brand_icons.dart';
import '../widgets/overflow_text.dart';
import '../widgets/secret_text_field.dart';
import '../widgets/theme_switch.dart';
import '../widgets/v2_ui.dart';
import 'panel_password.dart';
import 'sso_login.dart';
import 'sso_widgets.dart';

export 'panel_password.dart';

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
  bool _showSavedCores = false;
  String? _error;
  String? _coreSwitchError;
  String? _pendingOldPassword;
  Timer? _waitDeviceTimer;
  SsoAttempt? _sso;

  void _syncWaitDevicePolling(AppState app) {
    if (app.authPhase == AuthGatePhase.waitDevice) {
      _waitDeviceTimer ??= Timer.periodic(const Duration(seconds: 4), (_) {
        if (!mounted) return;
        unawaited(app.probeCore());
      });
    } else {
      _waitDeviceTimer?.cancel();
      _waitDeviceTimer = null;
    }
  }

  @override
  void dispose() {
    _sso?.cancel();
    _waitDeviceTimer?.cancel();
    _passwordController.dispose();
    _newPasswordController.dispose();
    _confirmController.dispose();
    _coreUrlController.dispose();
    super.dispose();
  }

  Future<void> _handleSetup(AppState app, AppLocalizations l10n) async {
    if (_submitting || app.changingCoreConnection) return;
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
    if (_submitting || app.changingCoreConnection) return;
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
            : (res.errorMessage != null && res.errorMessage!.trim().isNotEmpty
                ? res.errorMessage
                : l10n.t('auth.wrong'));
      } else {
        _passwordController.clear();
      }
    });
  }

  Future<void> _handleChangePassword(
    AppState app,
    AppLocalizations l10n,
  ) async {
    if (_submitting || app.changingCoreConnection) return;
    final oldPassword = _passwordController.text;
    final newPw = _newPasswordController.text;
    if (oldPassword.isEmpty) return;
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
      password: oldPassword,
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

  Future<void> _handleSso(AppState app, String provider) async {
    if (_submitting || _sso != null || app.changingCoreConnection) return;
    final attempt = SsoAttempt();
    setState(() {
      _sso = attempt;
      _error = null;
    });
    String? error;
    try {
      await app.loginWithSso(provider, attempt);
    } catch (e) {
      error = '$e';
    }
    if (!mounted) return;
    setState(() {
      _sso = null;
      _error = error;
    });
  }

  Widget _ssoLogin(AppState app, AppLocalizations l10n, AppTokens tokens) {
    final status = app.authStatus;
    final providers = status?.ssoProviders ?? const [];
    if (providers.isEmpty) return const SizedBox.shrink();
    final unavailable = !app.api.supportsSso
        ? l10n.t('sso.https_required')
        : status!.ssoApp
            ? null
            : l10n.t('app_native.compat.feature_needs_newer_core');
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Divider(color: tokens.hairline)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  l10n.t('sso.login_divider'),
                  style:
                      TextStyle(fontSize: 12, color: tokens.mutedForeground),
                ),
              ),
              Expanded(child: Divider(color: tokens.hairline)),
            ],
          ),
          const SizedBox(height: 10),
          if (_sso != null)
            SsoWaiting(onCancel: _sso!.cancel)
          else
            for (final p in providers)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: V2Button(
                  key: ValueKey('sso-login-${p.id}'),
                  fullWidth: true,
                  variant: V2ButtonVariant.outline,
                  onPressed: unavailable != null ||
                          _submitting ||
                          app.changingCoreConnection
                      ? null
                      : () => _handleSso(app, p.id!),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SsoProviderLogo(kind: p.kind ?? '', logo: p.logo ?? ''),
                      const SizedBox(width: 8),
                      Flexible(
                        child: OverflowText(
                          l10n.t('sso.login_with', {
                            'name': p.kind == 'bdc'
                                ? l10n.t('sso.bdc_name')
                                : p.name ?? p.id!,
                          }),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          if (unavailable != null)
            Text(
              unavailable,
              style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
            ),
        ],
      ),
    );
  }

  void _switchPasswordForm(VoidCallback open) {
    _passwordController.clear();
    _newPasswordController.clear();
    _confirmController.clear();
    setState(() => _error = null);
    open();
  }

  Future<void> _applyCoreUrl(AppState app, AppLocalizations l10n) async {
    if (app.changingCoreConnection) return;
    final normalized = CoreDiscovery.normalizeUserCoreUrl(_coreUrlController.text);
    if (!CoreDiscovery.isValidCoreUrl(normalized)) {
      setState(() => _coreSwitchError = l10n.t('core.url_invalid'));
      return;
    }
    if (await _tryCoreSwitch(app, () => app.setCoreUrl(normalized)) && mounted) {
      setState(() {
        _editingCoreUrl = false;
        _showSavedCores = false;
      });
    }
  }

  Future<bool> _tryCoreSwitch(
    AppState app,
    Future<void> Function() connect,
  ) async {
    final previousConnection = app.activeConnectionId;
    setState(() => _coreSwitchError = null);
    try {
      await connect();
      if (mounted && app.activeConnectionId != previousConnection) {
        _sso?.cancel();
        _passwordController.clear();
        _newPasswordController.clear();
        _confirmController.clear();
        setState(() {
          _trustDevice = false;
          _error = null;
        });
      }
      return true;
    } catch (e) {
      if (mounted) setState(() => _coreSwitchError = e.toString());
      return false;
    }
  }

  void _editCoreUrl(AppState app) {
    _coreUrlController.text = app.coreUrl;
    setState(() {
      _coreSwitchError = null;
      _editingCoreUrl = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    _syncWaitDevicePolling(app);
    // The core refused the saved password as too weak: show it as the old one.
    final pending = app.pendingChangePasswordOldPassword;
    if (pending != _pendingOldPassword) {
      _pendingOldPassword = pending;
      if (pending != null && _passwordController.text.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _passwordController.text.isEmpty) {
            _passwordController.text = pending;
          }
        });
      }
    }
    if (app.authPhase == AuthGatePhase.authenticated) {
      return widget.child;
    }

    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (app.authPhase == AuthGatePhase.loading || app.restartingCore) {
      return Scaffold(
        backgroundColor: tokens.rail,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const DiceNextLogo(size: 52),
              const SizedBox(height: 16),
              const StudioLoading(size: 20, showLabel: false),
              const SizedBox(height: 12),
              Text(
                app.restartingCore
                    ? l10n.t('core.restarting_wait')
                    : app.startingBundledCore
                        ? l10n.t('app_native.startup.wait')
                        : l10n.t('header.connecting'),
                style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
              ),
            ],
          ),
        ),
      );
    }

    final Widget cardContent;
    final showStandaloneWelcome =
        !_editingCoreUrl &&
        app.authPhase == AuthGatePhase.unreachable &&
        !app.hasBundledCore &&
        !app.hasConfiguredCore;
    if (_editingCoreUrl) {
      cardContent = _buildCoreUrlEditor(app, l10n, tokens);
    } else if (showStandaloneWelcome) {
      cardContent = _buildStandaloneWelcome(app, l10n, tokens);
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

    final login = tokens.skinBox('login');
    final frame = tokens.skinBox('login.card')?.frame;
    final width = MediaQuery.sizeOf(context).width;
    final place = login == null || width < 960 ? 'center' : login.place;

    return Scaffold(
      backgroundColor: tokens.rail,
      body: SkinSurface(
        decoration: tokens.skinned('login', const BoxDecoration(), pageName: skinLoginName),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Subtle Linear-style architectural dot grid backdrop
            if (login == null) IgnorePointer(
              child: CustomPaint(
                painter: _DotGridPainter(
                  color: tokens.foreground.withValues(
                    alpha: isDark ? 0.06 : 0.045,
                  ),
                ),
              ),
            ),
            // Whisper-soft top center radial glow
            if (login == null) Positioned(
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

            Align(
              alignment: switch (place) {
                'left' => Alignment.centerLeft,
                'right' => Alignment.centerRight,
                _ => Alignment.center,
              },
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: place == 'center' ? 20 : math.max(64, width * 0.12),
                  vertical: 36,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: frame?.width ?? 376),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (frame != null) cardContent else Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(28, 30, 28, 26),
                        decoration: tokens.skinned(
                          'login.card',
                          BoxDecoration(
                            color: tokens.card,
                            borderRadius: BorderRadius.circular(tokens.r(16)),
                            border: Border.all(color: tokens.hairline),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.45 : 0.06,
                                ),
                                blurRadius: 32,
                                spreadRadius: -6,
                                offset: const Offset(0, 18),
                              ),
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.25 : 0.03,
                                ),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                        ),
                        child: cardContent,
                      ),
                      const SizedBox(height: 18),
                      if (!_editingCoreUrl &&
                          app.authPhase != AuthGatePhase.unreachable)
                        InkWell(
                          borderRadius: BorderRadius.circular(tokens.r(15)),
                          onTap: _submitting || app.changingCoreConnection
                              ? null
                              : () {
                                  setState(() {
                                    _coreSwitchError = null;
                                    _showSavedCores = !_showSavedCores;
                                  });
                                },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.card.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(tokens.r(15)),
                              border: Border.all(color: tokens.hairline),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: tokens.success,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Flexible(
                                  child: OverflowText(
                                    app.coreUrl,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontFamily: 'monospace',
                                      color: tokens.mutedForeground,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  l10n.t('settings.switch_core'),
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
                      if (_showSavedCores &&
                          !_editingCoreUrl &&
                          app.authPhase != AuthGatePhase.unreachable) ...[
                        const SizedBox(height: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 376),
                          child: _buildCoreSwitcher(app, l10n, tokens),
                        ),
                      ],
                      const SizedBox(height: 14),
                      _buildQuickPreferencesBar(context, app, l10n, tokens),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _friendlyConnectionError(String raw, AppLocalizations l10n) {
    final lower = raw.toLowerCase();
    if (lower.contains('connection refused') || lower.contains('errno = 61') || lower.contains('errno = 111')) {
      return l10n.t('core.err_refused');
    }
    if (lower.contains('failed host lookup') || lower.contains('nodename nor servname')) {
      return l10n.t('core.err_dns');
    }
    if (lower.contains('timed out') || lower.contains('timeout')) {
      return l10n.t('core.err_timeout');
    }
    if (lower.contains('handshake') || lower.contains('certificate')) {
      return l10n.t('core.err_tls');
    }
    if (lower.contains('socketexception') || lower.contains('clientexception')) {
      return l10n.t('core.err_network');
    }
    return raw;
  }

  Widget _buildQuickPreferencesBar(
    BuildContext context,
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final currentLang = languageFromCode(app.languageCode);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupMenuButton<String>(
          tooltip: l10n.t('header.language'),
          onSelected: (code) => app.setLanguageCode(code),
          itemBuilder: (_) => [
            for (final lang in supportedAppLanguages)
              PopupMenuItem<String>(
                value: lang.code,
                child: Row(
                  children: [
                    Expanded(child: Text(lang.label)),
                    if (lang.code == currentLang.code)
                      Icon(LucideIcons.check, size: 15, color: tokens.primary),
                  ],
                ),
              ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tokens.card.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(tokens.r(15)),
              border: Border.all(color: tokens.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.languages, size: 13.5, color: tokens.mutedForeground),
                const SizedBox(width: 6),
                Text(
                  currentLang.label,
                  style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        InkWell(
          borderRadius: BorderRadius.circular(tokens.r(15)),
          onTap: () => switchThemeMode(context, app),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tokens.card.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(tokens.r(15)),
              border: Border.all(color: tokens.hairline),
            ),
            child: ThemeSvgIcon(
              mode: app.shownThemeMode,
              size: 14,
              color: tokens.mutedForeground,
            ),
          ),
        ),
        if (skinMotionToggle(context, app) case final motion?) ...[
          const SizedBox(width: 8),
          Tooltip(
            message: motion.label,
            child: InkWell(
              borderRadius: BorderRadius.circular(tokens.r(15)),
              onTap: motion.toggle,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: tokens.card.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(tokens.r(15)),
                  border: Border.all(color: tokens.hairline),
                ),
                child: Icon(motion.icon, size: 14, color: tokens.mutedForeground),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// First-launch welcome & connect screen for standalone clients that do not
  /// ship a bundled core and have not configured any core address yet.
  Widget _buildStandaloneWelcome(
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final busy = app.changingCoreConnection;
    return _form(
      l10n.t('core.connect_title'),
      tokens,
      gap: 10,
      children: [
        Text(
          l10n.t('core.standalone_welcome_desc'),
          textAlign: _descAlign(tokens),
          style: TextStyle(
            fontSize: 12.5,
            height: 1.45,
            color: tokens.mutedForeground,
          ),
        ),
        const SizedBox(height: 22),
        _fieldLabel(l10n.t('core.url_label'), tokens),
        TextField(
          controller: _coreUrlController,
          autofocus: true,
          readOnly: busy,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            prefixIcon: Icon(
              LucideIcons.globe,
              size: 16,
              color: tokens.mutedForeground,
            ),
            hintText: l10n.t('core.url_hint'),
          ),
          onChanged: (_) {
            if (_coreSwitchError != null) {
              setState(() => _coreSwitchError = null);
            }
          },
          onSubmitted: (_) => _applyCoreUrl(app, l10n),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: InkWell(
            borderRadius: BorderRadius.circular(tokens.r(6)),
            onTap: busy
                ? null
                : () {
                    _coreUrlController.text = CoreDiscovery.defaultCoreUrl;
                    _coreUrlController.selection = TextSelection.collapsed(
                      offset: _coreUrlController.text.length,
                    );
                    if (_coreSwitchError != null) {
                      setState(() => _coreSwitchError = null);
                    }
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.sparkles,
                    size: 13,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: OverflowText(
                      l10n.t('core.use_local_default'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: tokens.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _errorText(tokens, coreSwitch: true),
        const SizedBox(height: 18),
        V2Button(
          fullWidth: true,
          icon: LucideIcons.arrowRight,
          label: l10n.t('core.connect_btn'),
          loading: busy,
          onPressed: busy ? null : () => _applyCoreUrl(app, l10n),
        ),
      ],
    );
  }

  /// 标题与表单的内容。皮肤为登录卡片设置了外框时，标题移到图案右侧，大标题为 [heading]，没有时为 [subtitle]。
  Widget _form(
    String subtitle,
    AppTokens tokens, {
    String? heading,
    required double gap,
    required List<Widget> children,
  }) {
    if (tokens.skinBox('login.card')?.frame case final frame?) {
      return SkinLoginCard(
        frame: frame,
        decoration: tokens.skinned('login.card', const BoxDecoration()),
        heading: heading ?? subtitle,
        subtitle: heading == null ? 'Dice!Next' : subtitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _brandHeader(subtitle, tokens),
        SizedBox(height: gap),
        ...children,
      ],
    );
  }

  /// 说明文字在默认的卡片里居中，有外框时与标题一同靠左。
  TextAlign _descAlign(AppTokens tokens) =>
      tokens.skinBox('login.card')?.frame == null
          ? TextAlign.center
          : TextAlign.start;

  Widget _brandHeader(String subtitle, AppTokens tokens) {
    return Column(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(tokens.r(14)),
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

  Widget _errorText(AppTokens tokens, {bool coreSwitch = false}) {
    final error = coreSwitch ? _coreSwitchError : _error;
    if (error == null) return const SizedBox.shrink();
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
              error,
              style: TextStyle(fontSize: 12.5, color: tokens.destructive),
            ),
          ),
        ],
      ),
    );
  }

  Widget _trustDeviceRow(AppLocalizations l10n, AppTokens tokens) {
    return InkWell(
      borderRadius: BorderRadius.circular(tokens.r(6)),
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
    return _form(
      l10n.t('header.panel_title'),
      tokens,
      heading: l10n.t('auth.login_dn'),
      gap: 24,
      children: [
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
                onPressed: _submitting || app.changingCoreConnection
                    ? null
                    : () => _handleLogin(app, l10n),
              ),
            );
          },
        ),
        if (app.authStatus?.nonstandardPassword != 'no') ...[
          const SizedBox(height: 8),
          V2Button(
            fullWidth: true,
            variant: V2ButtonVariant.ghost,
            label: l10n.t('auth.change_entry'),
            onPressed: _submitting || app.changingCoreConnection
                ? null
                : () => _switchPasswordForm(app.openChangePassword),
          ),
        ],
        _ssoLogin(app, l10n, tokens),
      ],
    );
  }

  Widget _buildSetup(AppState app, AppLocalizations l10n, AppTokens tokens) {
    return _form(
      l10n.t('auth.setup_title'),
      tokens,
      gap: 12,
      children: [
        Text(
          l10n.t('auth.setup_desc'),
          textAlign: _descAlign(tokens),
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
          onPressed: _submitting || app.changingCoreConnection
              ? null
              : () => _handleSetup(app, l10n),
        ),
      ],
    );
  }

  Widget _buildWaitDevice(
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    return _form(
      l10n.t('auth.setup_on_device_title'),
      tokens,
      gap: 14,
      children: [
        Text(
          l10n.t('auth.setup_on_device_desc'),
          textAlign: _descAlign(tokens),
          style: TextStyle(fontSize: 13, color: tokens.foreground),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(tokens.r(10)),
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
    return _form(
      l10n.t('auth.change_title'),
      tokens,
      gap: 10,
      children: [
        Text(
          l10n.t('auth.change_desc'),
          textAlign: _descAlign(tokens),
          style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
        ),
        const SizedBox(height: 20),
        _fieldLabel(l10n.t('auth.change_old'), tokens),
        SecretTextField(
          key: const ValueKey('change-old-password'),
          controller: _passwordController,
          autofocus: _passwordController.text.isEmpty,
          asciiOnly: false,
          hintText: l10n.t('auth.change_old'),
        ),
        const SizedBox(height: 12),
        _fieldLabel(l10n.t('auth.password'), tokens),
        SecretTextField(
          controller: _newPasswordController,
          autofocus: _passwordController.text.isNotEmpty,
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
        const SizedBox(height: 14),
        _trustDeviceRow(l10n, tokens),
        _errorText(tokens),
        const SizedBox(height: 18),
        V2Button(
          fullWidth: true,
          label: l10n.t('auth.change_submit'),
          onPressed: _submitting || app.changingCoreConnection
              ? null
              : () => _handleChangePassword(app, l10n),
        ),
        if (app.authStatus?.nonstandardPassword != 'yes') ...[
          const SizedBox(height: 8),
          V2Button(
            fullWidth: true,
            variant: V2ButtonVariant.ghost,
            label: l10n.t('common.back'),
            onPressed: _submitting || app.changingCoreConnection
                ? null
                : () => _switchPasswordForm(app.returnToLogin),
          ),
        ],
      ],
    );
  }

  Widget _buildUnreachable(
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final bundledStopped =
        app.hasBundledCore &&
        app.bundledCoreRunning == false &&
        (app.isConnectedToBundledCore || app.bundledCoreUrl == null);
    return _form(
      l10n.t(
            bundledStopped
                ? 'core.bundled_stopped_title'
                : 'core.unreachable_title',
          ),
      tokens,
      gap: 12,
      children: [
        Text(
          l10n.t(
            bundledStopped
                ? 'core.bundled_stopped_desc'
                : 'core.unreachable_desc',
          ),
          textAlign: _descAlign(tokens),
          style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
        ),
        if (app.connectionError != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(tokens.r(10)),
              border: Border.all(color: tokens.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  app.coreUrl,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _friendlyConnectionError(app.connectionError!, l10n),
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: tokens.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        if (bundledStopped) ...[
          V2Button(
            fullWidth: true,
            icon: LucideIcons.rotateCw,
            label: l10n.t('core.bundled_restart_action'),
            loading: app.restartingCore,
            onPressed: app.changingCoreConnection || app.restartingCore
                ? null
                : () async {
                    setState(() => _coreSwitchError = null);
                    final res = await app.restartBundledCore();
                    if (!res.ok && res.error != null && mounted) {
                      setState(() => _coreSwitchError = res.error);
                    }
                  },
          ),
          const SizedBox(height: 10),
        ],
        V2Button(
          fullWidth: true,
          variant: V2ButtonVariant.outline,
          icon: LucideIcons.refreshCw,
          label: l10n.t('common.retry'),
          onPressed: app.changingCoreConnection || app.restartingCore
              ? null
              : () {
                  setState(() => _coreSwitchError = null);
                  app.probeCore();
                },
        ),
        const SizedBox(height: 12),
        _buildCoreSwitcher(app, l10n, tokens),
        const SizedBox(height: 12),
        V2Button(
          fullWidth: true,
          variant: V2ButtonVariant.outline,
          icon: LucideIcons.messagesSquare,
          label: l10n.t('feedbackCenter.new'),
          onPressed: () => pushAdapterPage<void>(
            context,
            builder: (context) => AdapterSubPage(
              title: l10n.t('feedbackCenter.title'),
              content: const FeedbackView(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCoreSwitcher(
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final busy = _submitting || app.changingCoreConnection;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        V2Button(
          fullWidth: true,
          icon: LucideIcons.arrowLeftRight,
          label: l10n.t('header.switch_core'),
          loading: app.changingCoreConnection,
          onPressed: busy ? null : () => _editCoreUrl(app),
        ),
        if (app.connections.isNotEmpty) ...[
          const SizedBox(height: 16),
          StudioGroupedStyleScope(
            groupedSheet: true,
            child: StudioGroupedSection(
              title: l10n.t('core.saved_connections'),
              children: [
                for (final profile in app.connections)
                  StudioGroupedRow(
                    leading: Icon(
                      LucideIcons.server,
                      size: 19,
                      color: tokens.mutedForeground,
                    ),
                    title: profile.name.isEmpty ? profile.url : profile.name,
                    subtitle: profile.url,
                    subtitleMaxLines: 1,
                    trailing: profile.id == app.activeConnectionId
                        ? Icon(
                            LucideIcons.check,
                            size: 18,
                            color: tokens.primary,
                          )
                        : null,
                    showChevron: true,
                    onTap: busy || profile.id == app.activeConnectionId
                        ? null
                        : () async {
                            if (await _tryCoreSwitch(
                                  app,
                                  () => app.selectConnection(profile.id),
                                ) &&
                                mounted) {
                              setState(() => _showSavedCores = false);
                            }
                          },
                  ),
              ],
            ),
          ),
        ],
        _errorText(tokens, coreSwitch: true),
      ],
    );
  }

  Widget _buildCoreUrlEditor(
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    return _form(
      l10n.t('core.connect_title'),
      tokens,
      gap: 10,
      children: [
        Text(
          l10n.t('core.connect_desc'),
          textAlign: _descAlign(tokens),
          style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
        ),
        const SizedBox(height: 20),
        _fieldLabel(l10n.t('core.url_label'), tokens),
        TextField(
          controller: _coreUrlController,
          autofocus: true,
          readOnly: app.changingCoreConnection,
          decoration: InputDecoration(hintText: l10n.t('core.url_hint')),
          onSubmitted: (_) => _applyCoreUrl(app, l10n),
        ),
        _errorText(tokens, coreSwitch: true),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: V2Button(
                variant: V2ButtonVariant.outline,
                label: l10n.t('common.cancel'),
                onPressed: app.changingCoreConnection
                    ? null
                    : () => setState(() {
                        _coreSwitchError = null;
                        _editingCoreUrl = false;
                      }),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: V2Button(
                label: l10n.t('core.connect_btn'),
                loading: app.changingCoreConnection,
                onPressed: app.changingCoreConnection
                    ? null
                    : () => _applyCoreUrl(app, l10n),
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
