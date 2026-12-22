import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/generated/core_wire.g.dart';
import '../auth/sso_login.dart';
import '../auth/sso_widgets.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/confirm_dialog.dart';
import '../utils/local_file_io.dart';
import '../widgets/v2_ui.dart';

const _maxLogoBytes = 256 * 1024;

/// Third-party sign-in: DiceZone accounts and other OpenID Connect providers.
class SsoSettingsPage extends StatefulWidget {
  const SsoSettingsPage({super.key});

  @override
  State<SsoSettingsPage> createState() => _SsoSettingsPageState();
}

class _SsoSettingsPageState extends State<SsoSettingsPage> {
  /// Rebuilds the provider page pushed on top of this one.
  final _rev = ValueNotifier(0);
  SsoConfigWire? _config;
  Object? _error;
  bool _busy = false;
  SsoAttempt? _attempt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _attempt?.cancel();
    _rev.dispose();
    super.dispose();
  }

  void _bump(VoidCallback fn) {
    if (!mounted) return;
    setState(fn);
    _rev.value++;
  }

  void _toast(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _load() async {
    try {
      final raw =
          await context.read<AppState>().api.getJson('/api/auth/sso/config');
      if (raw is! Map<String, dynamic>) throw const FormatException();
      _bump(() {
        _config = SsoConfigWire.fromJson(raw);
        _error = null;
      });
    } catch (e) {
      _bump(() => _error = e);
    }
  }

  Future<bool> _run(Future<void> Function() action, [String? done]) async {
    if (_busy) return false;
    _bump(() => _busy = true);
    var ok = false;
    try {
      await action();
      ok = true;
      if (done != null) _toast(done);
    } catch (e) {
      _toast('${appTr('common.save_fail')} · $e');
    }
    if (mounted) await _load();
    _bump(() => _busy = false);
    return ok;
  }

  String get _callback =>
      '${context.read<AppState>().api.baseUrl}'
      '${_config?.callbackPath ?? '/api/auth/sso/callback'}';

  Future<void> _setBdc(bool enabled, {bool register = false}) {
    final api = context.read<AppState>().api;
    return _run(
      () => api.putJson(
        '/api/auth/sso/bdc',
        body: {
          'enabled': enabled,
          if (enabled && api.supportsSso) 'base': api.baseUrl,
        },
      ),
      context.tr(
        register
            ? 'sso.bdc_registered'
            : enabled
                ? 'sso.bdc_enabled'
                : 'sso.bdc_disabled',
      ),
    );
  }

  Future<void> _removeUri(String uri) async {
    final api = context.read<AppState>().api;
    if (!await showDestructiveConfirm(
      context,
      title: context.tr('sso.remove_uri'),
      message: uri,
      confirmLabel: context.tr('common.delete'),
    )) {
      return;
    }
    await _run(
      () => api.deleteJson(
        '/api/auth/sso/bdc/redirect-uris',
        body: {'redirect_uri': uri},
      ),
    );
  }

  /// The core replaces the whole provider, so every field goes along.
  Map<String, dynamic> _body(
    SsoCustomProviderWire? p, [
    Map<String, dynamic> changes = const {},
  ]) =>
      {
        'name': p?.name ?? '',
        'issuer': p?.issuer ?? '',
        'client_id': p?.clientId ?? '',
        'scopes': p?.scopes ?? 'openid profile email',
        'logo_url': p?.logoUrl ?? '',
        'enabled': p?.enabled ?? true,
        ...changes,
      };

  String _path(String id) =>
      '/api/auth/sso/providers/${Uri.encodeComponent(id)}';

  void _edit(BuildContext ctx, [SsoCustomProviderWire? p]) {
    final api = context.read<AppState>().api;
    StudioSettingsNavScope.maybeOf(ctx)?.openFormEditor(
      ctx,
      title: context.tr(p == null ? 'sso.add_provider' : 'sso.edit_provider'),
      description: context.tr('sso.callback_hint', {'url': _callback}),
      saveLabel: context.tr('common.save'),
      fields: [
        if (p == null)
          StudioFormFieldSpec(
            key: 'id',
            label: context.tr('sso.field_id'),
            hintText: 'github',
            maxLength: 32,
            monospace: true,
            autofocus: true,
          ),
        StudioFormFieldSpec(
          key: 'name',
          label: context.tr('common.display_name'),
          initialValue: p?.name ?? '',
          maxLength: 60,
        ),
        StudioFormFieldSpec(
          key: 'issuer',
          label: context.tr('sso.field_issuer'),
          initialValue: p?.issuer ?? '',
          hintText: 'https://accounts.example.com',
          keyboardType: TextInputType.url,
          monospace: true,
        ),
        StudioFormFieldSpec(
          key: 'client_id',
          label: 'client_id',
          initialValue: p?.clientId ?? '',
          monospace: true,
        ),
        StudioFormFieldSpec(
          key: 'client_secret',
          label: 'client_secret',
          hintText: p?.hasSecret == true ? context.tr('sso.secret_keep') : null,
          isSecret: true,
        ),
        StudioFormFieldSpec(
          key: 'scopes',
          label: context.tr('sso.field_scopes'),
          initialValue: p?.scopes ?? 'openid profile email',
          monospace: true,
        ),
        StudioFormFieldSpec(
          key: 'logo_url',
          label: context.tr('sso.field_logo_url'),
          initialValue: p?.logoUrl ?? '',
          hintText: 'https://',
          keyboardType: TextInputType.url,
        ),
      ],
      validator: (v) {
        final id = p?.id ?? v['id']!.trim();
        if (!RegExp(r'^[A-Za-z0-9_-]{2,32}$').hasMatch(id) || id == 'bdc') {
          return context.tr('app_native.sso.invalid_id');
        }
        if (p == null &&
            (_config?.providers ?? const []).any((e) => e.id == id)) {
          return context.tr('app_native.sso.duplicate_id');
        }
        return ['name', 'issuer', 'client_id'].any((k) => v[k]!.trim().isEmpty)
            ? context.tr('app_native.sso.missing_fields')
            : null;
      },
      onSave: (v) async {
        await _run(
          () => api.putJson(
            _path(p?.id ?? v['id']!.trim()),
            body: _body(p, {
              for (final k in ['name', 'issuer', 'client_id', 'scopes', 'logo_url'])
                k: v[k]!.trim(),
              'client_secret': v['client_secret'],
            }),
          ),
          appTr('common.save_success'),
        );
      },
    );
  }

  Future<void> _uploadLogo(SsoCustomProviderWire p) async {
    final api = context.read<AppState>().api;
    final picked = await pickLocalFile(
      context,
      title: context.tr('sso.field_logo_file'),
      extensions: const ['png', 'jpg', 'jpeg', 'gif', 'webp'],
    );
    if (picked == null || !mounted) return;
    if (picked.bytes.length > _maxLogoBytes) {
      _toast(context.tr('sso.logo_hint'));
      return;
    }
    await _run(
      () => api.postJson(
        '/api/auth/sso/providers/${Uri.encodeComponent(p.id!)}/logo',
        body: {'content': base64Encode(picked.bytes)},
      ),
      context.tr('common.save_success'),
    );
  }

  Future<void> _bind(SsoCustomProviderWire p) async {
    final api = context.read<AppState>().api;
    final attempt = SsoAttempt();
    _bump(() => _attempt = attempt);
    try {
      final done = await attempt.run(
        (port, challenge) => api.ssoBindUrl(p.id!, port, challenge),
      );
      if (done != null) {
        _toast(appTr('app_native.sso.bound'));
        await _load();
      }
    } catch (e) {
      _toast('$e');
    } finally {
      _bump(() => _attempt = null);
    }
  }

  Future<void> _unbind(SsoCustomProviderWire p, SsoBindingWire binding) async {
    final api = context.read<AppState>().api;
    if (!await showDestructiveConfirm(
      context,
      title: context.tr('sso.unbind'),
      message: context.tr('sso.unbind_desc', {'label': binding.label ?? ''}),
      confirmLabel: context.tr('sso.unbind'),
    )) {
      return;
    }
    await _run(
      () => api.deleteJson('/api/auth/sso/providers/${Uri.encodeComponent(p.id!)}/bindings', body: {'sub': binding.sub}),
    );
  }

  Future<void> _delete(BuildContext ctx, SsoCustomProviderWire p) async {
    final api = context.read<AppState>().api;
    final nav = StudioSettingsNavScope.maybeOf(ctx);
    if (!await showDestructiveConfirm(
      ctx,
      title: context.tr('sso.delete_provider'),
      message: context.tr('sso.delete_provider_desc', {'name': p.name ?? ''}),
      confirmLabel: context.tr('common.delete'),
    )) {
      return;
    }
    if (await _run(() => api.deleteJson(_path(p.id!)))) nav?.popPage();
  }

  void _openProvider(BuildContext ctx, String id, String name) =>
      StudioSettingsNavScope.maybeOf(ctx)?.pushPage(
        title: name,
        builder: (_) => ListenableBuilder(
          listenable: _rev,
          builder: (c, _) => _provider(c, id),
        ),
      );

  Widget _provider(BuildContext ctx, String id) {
    final p = (_config?.providers ?? const <SsoCustomProviderWire>[])
        .where((e) => e.id == id)
        .firstOrNull;
    if (p == null) return const SizedBox.shrink();
    final tokens = AppTokens.of(ctx);
    final app = context.read<AppState>();
    final locked = _busy || _attempt != null || app.authStatus?.role == 'admin';
    final bindings = p.bindings ?? const <SsoBindingWire>[];
    final canBind = app.api.supportsSso && (app.authStatus?.ssoApp ?? false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          children: [
            StudioGroupedRow(
              title: context.tr('sso.field_enabled'),
              trailing: V2Switch(
                value: p.enabled ?? false,
                onChanged: locked
                    ? null
                    : (v) => _run(
                          () => app.api.putJson(
                            _path(id),
                            body: _body(p, {'enabled': v}),
                          ),
                        ),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('sso.edit_provider'),
              value: p.issuer,
              showChevron: true,
              onTap: locked ? null : () => _edit(ctx, p),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.sso.bindings'),
          footer: !app.api.supportsSso
              ? context.tr('sso.https_required')
              : canBind
                  ? context.tr('sso.custom_desc')
                  : context.tr('app_native.compat.feature_needs_newer_core'),
          children: [
            for (final b in bindings)
              StudioGroupedRow(
                title: b.label ?? b.sub ?? '',
                subtitle: b.boundAt,
                trailing: V2Button(
                  variant: V2ButtonVariant.ghost,
                  size: V2ButtonSize.sm,
                  destructiveText: true,
                  label: context.tr('sso.unbind'),
                  onPressed: locked ? null : () => _unbind(p, b),
                ),
              ),
            if (bindings.isEmpty)
              StudioGroupedRow(title: context.tr('sso.no_bindings')),
            if (_attempt != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                child: SsoWaiting(onCancel: _attempt!.cancel),
              )
            else
              StudioGroupedRow(
                key: const ValueKey('sso-bind'),
                leading: Icon(LucideIcons.link2, size: 18, color: tokens.primary),
                title: context.tr('sso.bind_me'),
                titleColor: tokens.primary,
                onTap: locked || !canBind ? null : () => _bind(p),
              ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          footer: context.tr('sso.logo_hint'),
          children: [
            StudioGroupedRow(
              leading: SsoProviderLogo(kind: 'oidc', logo: p.logo ?? ''),
              title: context.tr('sso.field_logo_file'),
              showChevron: true,
              onTap: locked ? null : () => _uploadLogo(p),
            ),
            if (p.hasLogoFile == true)
              StudioGroupedRow(
                title: context.tr('sso.remove_logo'),
                destructive: true,
                onTap: locked
                    ? null
                    : () => _run(() => app.api.deleteJson('/api/auth/sso/providers/${Uri.encodeComponent(p.id!)}/logo')),
              ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          children: [
            StudioGroupedRow(
              title: context.tr('sso.delete_provider'),
              destructive: true,
              onTap: locked ? null : () => _delete(ctx, p),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) {
      return _error == null
          ? const StudioDelayedSpinner()
          : V2EmptyState(
              icon: LucideIcons.circleAlert,
              title: '${context.tr('common.load_fail')}\n$_error',
              action: V2Button(
                label: context.tr('common.retry'),
                onPressed: _load,
              ),
            );
    }
    final tokens = AppTokens.of(context);
    final app = context.watch<AppState>();
    final https = app.api.supportsSso;
    final readOnly = app.authStatus?.role == 'admin';
    final locked = _busy || readOnly;
    final bdc = config.bdc;
    final uris = bdc?.redirectUris ?? const <String>[];
    final bdcOn = bdc?.enabled ?? false;
    final hasKey = bdc?.hasKey ?? false;
    final providers = config.providers ?? const <SsoCustomProviderWire>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!https || readOnly) ...[
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.triangleAlert,
                  size: 18,
                  color: tokens.warning,
                ),
                title: context.tr(readOnly ? 'sso.readonly' : 'sso.https_required'),
                titleMaxLines: 3,
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        StudioGroupedSection(
          title: context.tr('sso.bdc_title'),
          footer: [
            context.tr(hasKey ? 'sso.bdc_desc' : 'sso.bdc_no_key'),
            context.tr('sso.admin_hint'),
          ].join('\n'),
          children: [
            StudioGroupedRow(
              leading: const SsoProviderLogo(kind: 'bdc', logo: ''),
              title: context.tr('sso.bdc_name'),
              trailing: V2Switch(
                key: const ValueKey('sso-bdc'),
                value: bdcOn,
                // Enabling needs an address the provider may return to.
                onChanged: locked ||
                        !hasKey ||
                        (!bdcOn && !https && uris.isEmpty)
                    ? null
                    : _setBdc,
              ),
            ),
            for (final uri in uris)
              StudioGroupedRow(
                title: uri,
                titleMaxLines: 3,
                trailing: V2Button(
                  variant: V2ButtonVariant.ghost,
                  size: V2ButtonSize.icon,
                  destructiveText: true,
                  icon: LucideIcons.trash2,
                  tooltip: context.tr('sso.remove_uri'),
                  onPressed: locked ? null : () => _removeUri(uri),
                ),
              ),
            if (https && hasKey && !uris.contains(_callback))
              StudioGroupedRow(
                leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
                title: context.tr('sso.register_current'),
                titleColor: tokens.primary,
                onTap: locked ? null : () => _setBdc(true, register: true),
              ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('sso.custom_title'),
          footer: context.tr('sso.custom_desc'),
          children: [
            for (final p in providers)
              StudioGroupedRow(
                leading: SsoProviderLogo(kind: 'oidc', logo: p.logo ?? ''),
                title: p.name ?? p.id ?? '',
                subtitle: p.issuer,
                value: p.enabled == false ? context.tr('common.inactive') : null,
                showChevron: true,
                onTap: () => _openProvider(context, p.id ?? '', p.name ?? ''),
              ),
            if (providers.isEmpty)
              StudioGroupedRow(title: context.tr('sso.no_providers')),
            StudioGroupedRow(
              key: const ValueKey('sso-add'),
              leading: Icon(LucideIcons.plus, size: 18, color: tokens.primary),
              title: context.tr('sso.add_provider'),
              titleColor: tokens.primary,
              onTap: locked ? null : () => _edit(context),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('common.callback_url'),
          footer: context.tr(
            'sso.session_hint',
            {'hours': '${config.sessionHours ?? 24}'},
          ),
          children: [
            StudioGroupedRow(
              title: _callback,
              titleMaxLines: 3,
              trailingIcon: LucideIcons.copy,
              onTap: () {
                Clipboard.setData(ClipboardData(text: _callback));
                _toast(context.tr('common.copied'));
              },
            ),
          ],
        ),
      ],
    );
  }
}
