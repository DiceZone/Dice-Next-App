import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../layout/app_shell.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/adapter_avatar.dart';
import '../widgets/openopq_login_view.dart';
import '../widgets/secret_text_field.dart';
import '../widgets/v2_ui.dart';
import '../widgets/official_qr_login.dart';
import 'extensions/commands_personas_editors.dart';

List<(String, String)> get _adapterTypes =>
    [
  ('onebot_v11', 'OneBot v11'),
  ('milky', 'Milky'),
  ('qq_official', appTr('app_native.ui.adapters.s001')),
  ('discord', 'Discord'),
  ('kook', 'KOOK'),
  ('openopq', appTr('app_native.ui.adapters.s002')),
];

const List<String> _onebotConnectionModes = [
  'forward_ws',
  'reverse_ws',
  'http',
];

String _normalizeWsUrl(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return t;
  if (RegExp(r'^wss?://', caseSensitive: false).hasMatch(t)) return t;
  if (RegExp(r'^https://', caseSensitive: false).hasMatch(t)) {
    return t.replaceFirst(RegExp(r'^https', caseSensitive: false), 'wss');
  }
  if (RegExp(r'^http://', caseSensitive: false).hasMatch(t)) {
    return t.replaceFirst(RegExp(r'^http', caseSensitive: false), 'ws');
  }
  return 'ws://$t';
}

String _platformLabel(String type) {
  for (final (code, name) in _adapterTypes) {
    if (code == type) return name;
  }
  return type;
}

String _modeLabel(String mode, AppLocalizations l10n) {
  final isZh = l10n.languageCode.startsWith('zh');
  return switch (mode) {
    'forward_ws' => isZh ? appTr('adapters.mode_forward_ws') : 'Forward WebSocket',
    'reverse_ws' => isZh ? appTr('adapters.openopq_transport_reverse') : 'Reverse WebSocket',
    'http' => 'HTTP',
    'webhook' => 'Webhook',
    'gateway' => 'WebSocket',
    _ => mode,
  };
}

String _adapterTransportLabel(BotAdapter adapter, AppLocalizations l10n) {
  final mode = switch (adapter.type) {
    'qq_official' => adapter.qqReceiveMode,
    'discord' || 'kook' => 'gateway',
    'openopq' when adapter.openopqTransport?.isNotEmpty == true =>
      adapter.openopqTransport!,
    _ => adapter.connectionMode,
  };
  return _modeLabel(mode, l10n);
}

enum _InspectorMode { none, detail, create, edit }

class AdaptersPage extends StatefulWidget {
  const AdaptersPage({super.key});

  @override
  State<AdaptersPage> createState() => _AdaptersPageState();
}

class _AdaptersPageState extends State<AdaptersPage> {
  List<BotAdapter> _adapters = const [];
  bool _loading = true;
  String? _error;
  final Set<String> _busyIds = {};
  final Set<String> _autoNamedIds = {};
  late final AppLifecycleListener _lifecycle;
  Timer? _statusTimer;
  int _loadRevision = 0;
  bool _refreshInFlight = false;

  _InspectorMode _inspectorMode = _InspectorMode.none;
  String? _selectedId;

  // Inline inspector form controllers aligned 1:1 with Dice-Next core API & WebUI V2
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _endpointCtrl = TextEditingController();
  final TextEditingController _eventEndpointCtrl = TextEditingController();
  final TextEditingController _appIdCtrl = TextEditingController();
  final TextEditingController _qqNumberCtrl = TextEditingController();
  final ObscuringTextEditingController _tokenCtrl =
      ObscuringTextEditingController();
  final ObscuringTextEditingController _appSecretCtrl =
      ObscuringTextEditingController();
  final ObscuringTextEditingController _heartKeyCtrl =
      ObscuringTextEditingController();
  String _formType = 'onebot_v11';
  String _formMode = 'forward_ws';
  String _openopqTransport = 'forward_ws';
  String _qqReceiveMode = 'gateway';
  bool _qqForceVerifyImage = false;
  bool _qqSubscribeGroupMembers = true;
  bool _qqAutoAckInteractions = true;
  String _qqRichReplies = 'markdown';
  String _qqInteractions = 'buttons';
  bool _showOfficialAdvanced = false;

  /// Official bot: show AppID / AppSecret fields instead of the QR login.
  bool _officialManual = false;
  bool _clearHeartApiKey = false;
  bool _clearAccessToken = false;
  bool _formEnabled = true;
  bool _savingForm = false;
  String? _formError;

  BotAdapter? get _selectedAdapter {
    if (_selectedId == null) return null;
    for (final a in _adapters) {
      if (a.id == _selectedId) return a;
    }
    return null;
  }

  StudioShellScope? _shell;
  late final StudioBackRegistration _backReg = StudioBackRegistration(
    canBack: () =>
        mounted &&
        MediaQuery.sizeOf(context).width < 860 &&
        _inspectorMode != _InspectorMode.none,
    onBack: () => setState(() => _inspectorMode = _InspectorMode.none),
  );

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_load(background: true)),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_load());
      _statusTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        if (lifecycle != AppLifecycleState.hidden && lifecycle != AppLifecycleState.paused) {
          unawaited(_load(background: true));
        }
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextShell = StudioShellScope.maybeOf(context);
    if (nextShell != _shell) {
      _shell?.unregisterBackHandler(_backReg);
      _shell = nextShell;
      _shell?.registerBackHandler(_backReg);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _statusTimer?.cancel();
    _shell?.unregisterBackHandler(_backReg);
    _nameCtrl.dispose();
    _endpointCtrl.dispose();
    _eventEndpointCtrl.dispose();
    _appIdCtrl.dispose();
    _qqNumberCtrl.dispose();
    _tokenCtrl.dispose();
    _appSecretCtrl.dispose();
    _heartKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool background = false}) async {
    if (!mounted || (background && _refreshInFlight)) return;
    final app = context.read<AppState>();
    final coreUrl = app.coreUrl;
    final revision = ++_loadRevision;
    _refreshInFlight = true;
    bool isCurrent() => mounted && revision == _loadRevision && app.coreUrl == coreUrl;
    if (!background) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      var list = await app.api.fetchAdapters();
      if (!isCurrent()) return;
      // Auto-populate empty adapter names once the bot connects:
      // prefer logged-in username (`loginName`), falling back to BotID (`loginId`).
      final toAutoName = list
          .where((a) => a.needsAutoName && !_autoNamedIds.contains(a.id))
          .toList();
      if (toAutoName.isNotEmpty) {
        final updated = <BotAdapter>[];
        for (final a in list) {
          if (a.needsAutoName && !_autoNamedIds.contains(a.id)) {
            final resolved = a.resolvedAutoName!;
            _autoNamedIds.add(a.id);
            try {
              await app.api.updateAdapter(a.id, {'name': resolved});
              if (!isCurrent()) return;
              updated.add(a.copyWith(name: resolved));
              continue;
            } catch (_) {
              // Keep live resolved display name even if core write fails
            }
          }
          updated.add(a);
        }
        list = updated;
      }
      if (!isCurrent()) return;
      app.markCoreReachable();
      setState(() {
        _adapters = list;
        _loading = false;
        _error = null;
        if (_selectedId != null && !list.any((a) => a.id == _selectedId)) {
          _selectedId = null;
          if (_inspectorMode != _InspectorMode.create) {
            _inspectorMode = _InspectorMode.none;
          }
        }
      });
    } on CoreUnreachableException catch (e) {
      if (!isCurrent() || background) return;
      app.markCoreDisconnected();
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!isCurrent() || background) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    } finally {
      if (revision == _loadRevision) _refreshInFlight = false;
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  void _openCreate(bool isDesktop) {
    _nameCtrl.clear();
    _endpointCtrl.clear();
    _eventEndpointCtrl.clear();
    _appIdCtrl.clear();
    _qqNumberCtrl.clear();
    _tokenCtrl.clear();
    _appSecretCtrl.clear();
    _heartKeyCtrl.clear();
    _officialManual = false;
    _formType = 'onebot_v11';
    _formMode = 'forward_ws';
    _openopqTransport = 'forward_ws';
    _qqReceiveMode = 'gateway';
    _qqForceVerifyImage = false;
    _qqSubscribeGroupMembers = true;
    _qqAutoAckInteractions = true;
    _qqRichReplies = 'markdown';
    _qqInteractions = 'buttons';
    _showOfficialAdvanced = false;
    _clearHeartApiKey = false;
    _clearAccessToken = false;
    _formEnabled = true;
    _formError = null;

    setState(() {
      _selectedId = null;
      _inspectorMode = _InspectorMode.create;
    });
    _shell?.notifyBackStateChanged();
  }

  void _openEdit(BotAdapter adapter, bool isDesktop) {
    _nameCtrl.text = adapter.rawName;
    _endpointCtrl.text = adapter.endpoint;
    _eventEndpointCtrl.text = adapter.eventEndpoint ?? '';
    _appIdCtrl.text = adapter.appId ?? '';
    _qqNumberCtrl.text = adapter.type == 'openopq' ? (adapter.qqNumber ?? '') : '';
    _tokenCtrl.clear();
    _appSecretCtrl.clear();
    _heartKeyCtrl.clear();
    _officialManual = true;
    _formType = adapter.type;
    _formMode = adapter.type == 'milky'
        ? 'forward_ws'
        : switch (adapter.connectionMode) {
            'reverse_ws' => 'reverse_ws',
            'http' => 'http',
            _ => 'forward_ws',
          };
    _openopqTransport =
        adapter.openopqTransport == 'reverse_ws' ? 'reverse_ws' : 'forward_ws';
    _qqReceiveMode =
        adapter.qqReceiveMode == 'webhook' ? 'webhook' : 'gateway';
    _qqForceVerifyImage = adapter.forceVerifyImageResource;
    _qqSubscribeGroupMembers = adapter.subscribeGroupMemberEvents;
    _qqAutoAckInteractions = adapter.autoAcknowledgeInteractions;
    _qqRichReplies = adapter.qqRichReplies;
    _qqInteractions = adapter.qqInteractions;
    _showOfficialAdvanced = false;
    _clearHeartApiKey = false;
    _clearAccessToken = false;
    _formEnabled = adapter.enabled;
    _formError = null;

    setState(() {
      _selectedId = adapter.id;
      _inspectorMode = _InspectorMode.edit;
    });
    _shell?.notifyBackStateChanged();
  }

  void _openDetail(BotAdapter adapter, bool isDesktop) {
    setState(() {
      _selectedId = adapter.id;
      _inspectorMode = _InspectorMode.detail;
    });
    _shell?.notifyBackStateChanged();
  }

  Future<void> _submitForm({BotAdapter? existing, VoidCallback? onDone}) async {
    final app = context.read<AppState>();
    final isEdit = existing != null;
    final name = _nameCtrl.text.trim(); // Optional for ALL adapter types!
    final heartKey = _heartKeyCtrl.text.trim();

    final payload = <String, dynamic>{
      'name': name,
      'type': _formType,
      'enabled': _formEnabled,
    };

    if (_clearHeartApiKey) {
      payload['heartApiKey'] = '';
    } else if (!isEdit || heartKey.isNotEmpty) {
      if (heartKey.isNotEmpty) payload['heartApiKey'] = heartKey;
    }

    // Strict per-type validation matching Dice-Next core API (`api_service.h`)
    if (_formType == 'openopq') {
      final qq = _qqNumberCtrl.text.trim();
      if (!RegExp(r'^[1-9]\d{4,11}$').hasMatch(qq)) {
        setState(() => _formError = context.tr('app_native.ui.adapters.s003'));
        return;
      }
      if ((!isEdit || heartKey.isNotEmpty) &&
          !RegExp(r'^bdc_[A-Za-z0-9_-]{8,252}$').hasMatch(heartKey)) {
        setState(() => _formError = context.tr('app_native.ui.adapters.s004'));
        return;
      }
      payload['qqNumber'] = qq;
      payload['openopqTransport'] = _openopqTransport;
      payload['connectionMode'] = 'reverse_ws';
      payload['endpoint'] = '';
    } else if (_formType == 'milky') {
      final endpoint = _endpointCtrl.text.trim();
      final eventEndpoint = _eventEndpointCtrl.text.trim();
      if (endpoint.isEmpty || !RegExp(r'^https?://', caseSensitive: false).hasMatch(endpoint)) {
        setState(() => _formError = context.tr('app_native.ui.adapters.s005'));
        return;
      }
      final normalizedEvent = _normalizeWsUrl(eventEndpoint);
      if (eventEndpoint.isEmpty ||
          !RegExp(r'^wss?://', caseSensitive: false).hasMatch(normalizedEvent)) {
        setState(() => _formError = context.tr('app_native.ui.adapters.s006'));
        return;
      }
      payload['connectionMode'] = 'forward_ws';
      payload['endpoint'] = endpoint;
      payload['eventEndpoint'] = normalizedEvent;
      final token = _tokenCtrl.text.trim();
      if (_clearAccessToken) {
        payload['accessToken'] = '';
      } else if (token.isNotEmpty) {
        payload['accessToken'] = token;
      }
    } else if (_formType == 'discord' || _formType == 'kook') {
      final token = _tokenCtrl.text.trim();
      if (!isEdit && token.isEmpty) {
        setState(() => _formError = context.tr('app_native.ui.adapters.s007'));
        return;
      }
      payload['connectionMode'] = 'forward_ws';
      payload['endpoint'] = '';
      if (token.isNotEmpty) payload['accessToken'] = token;
    } else if (_formType == 'qq_official') {
      final appId = _appIdCtrl.text.trim();
      final appSecret = _appSecretCtrl.text.trim();
      if (appId.isEmpty || (!isEdit && appSecret.isEmpty)) {
        setState(() => _formError = context.tr('app_native.ui.adapters.s008'));
        return;
      }
      payload['connectionMode'] = 'forward_ws';
      payload['endpoint'] = '';
      payload['appId'] = appId;
      if (appSecret.isNotEmpty) payload['appSecret'] = appSecret;
      payload['qqReceiveMode'] = _qqReceiveMode;
      payload['forceVerifyImageResource'] = _qqForceVerifyImage;
      payload['subscribeGroupMemberEvents'] = _qqSubscribeGroupMembers;
      payload['autoAcknowledgeInteractions'] = _qqAutoAckInteractions;
      payload['qqRichReplies'] = _qqRichReplies;
      payload['qqInteractions'] = _qqInteractions;
    } else {
      // OneBot v11: forward_ws, reverse_ws, or legacy http
      final raw = _endpointCtrl.text.trim();
      if (_formMode == 'reverse_ws') {
        final port = int.tryParse(raw);
        if (port == null || port < 1 || port > 65535 || !RegExp(r'^\d+$').hasMatch(raw)) {
          setState(() => _formError = context.tr('app_native.ui.adapters.s009'));
          return;
        }
        payload['endpoint'] = '$port';
      } else if (_formMode == 'http') {
        final uri = Uri.tryParse(raw);
        if (raw.isEmpty || uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
          setState(() => _formError = context.tr('app_native.ui.adapters.s005'));
          return;
        }
        payload['endpoint'] = raw;
      } else {
        final normalized = _normalizeWsUrl(raw);
        final uri = Uri.tryParse(normalized);
        if (raw.isEmpty || uri == null || (uri.scheme != 'ws' && uri.scheme != 'wss') || uri.host.isEmpty) {
          setState(() => _formError = context.tr('app_native.ui.adapters.s010'));
          return;
        }
        payload['endpoint'] = normalized;
      }
      payload['connectionMode'] = _formMode;
      final token = _tokenCtrl.text.trim();
      if (_clearAccessToken) {
        payload['accessToken'] = '';
      } else if (token.isNotEmpty) {
        payload['accessToken'] = token;
      }
    }

    setState(() {
      _savingForm = true;
      _formError = null;
    });
    try {
      BotAdapter saved;
      if (existing == null) {
        saved = await app.api.createAdapter(payload);
      } else {
        saved = await app.api.updateAdapter(existing.id, payload);
      }
      if (!mounted) return;
      setState(() {
        _savingForm = false;
        _selectedId = saved.id;
        _inspectorMode = _InspectorMode.detail;
      });
      onDone?.call();
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savingForm = false;
        _formError = e.toString();
      });
    }
  }

  Future<void> _toggleEnabled(BotAdapter adapter) async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    setState(() => _busyIds.add(adapter.id));
    try {
      await app.api.setAdapterEnabled(adapter.id, !adapter.enabled);
      await _load();
    } catch (e) {
      _toast('${l10n.t('common.operation_fail')}: $e');
    } finally {
      if (mounted) setState(() => _busyIds.remove(adapter.id));
    }
  }

  Future<void> _testAdapter(BotAdapter adapter) async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    setState(() => _busyIds.add(adapter.id));
    try {
      final res = await app.api.testAdapter(adapter.id);
      _toast(
        res.success
            ? '${l10n.t('common.test_success')}${res.message.isNotEmpty ? ': ${res.message}' : ''}'
            : '${l10n.t('common.test_fail')}${res.message.isNotEmpty ? ': ${res.message}' : ''}',
      );
    } catch (e) {
      _toast('${l10n.t('common.test_fail')}: $e');
    } finally {
      if (mounted) setState(() => _busyIds.remove(adapter.id));
    }
  }

  Future<void> _reconnectAdapter(BotAdapter adapter) async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    setState(() => _busyIds.add(adapter.id));
    try {
      await app.api.reconnectAdapter(adapter.id);
      await _load();
    } catch (e) {
      _toast('${l10n.t('common.operation_fail')}: $e');
    } finally {
      if (mounted) setState(() => _busyIds.remove(adapter.id));
    }
  }

  Future<void> _deleteAdapter(BotAdapter adapter) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.t('common.delete')),
        content:
            Text(l10n.t('adapters.delete_confirm', {'name': adapter.name})),
        actions: [
          V2Button(
            variant: V2ButtonVariant.outline,
            size: V2ButtonSize.sm,
            label: l10n.t('common.cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          V2Button(
            variant: V2ButtonVariant.destructive,
            size: V2ButtonSize.sm,
            label: l10n.t('common.delete'),
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final app = context.read<AppState>();
    setState(() => _busyIds.add(adapter.id));
    try {
      await app.api.deleteAdapter(adapter.id);
      if (_selectedId == adapter.id) {
        _selectedId = null;
        _inspectorMode = _InspectorMode.none;
      }
      await _load();
    } catch (e) {
      _toast('${l10n.t('common.operation_fail')}: $e');
    } finally {
      if (mounted) setState(() => _busyIds.remove(adapter.id));
    }
  }

  Widget _buildMobileSubPage(AppLocalizations l10n, AppTokens tokens) {
    final selected = _selectedAdapter;
    final title = switch (_inspectorMode) {
      _InspectorMode.create => l10n.t('adapters.add'),
      _InspectorMode.edit => l10n.t('adapters.edit_title'),
      _ => selected?.name ?? l10n.t('adapters.title'),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: tokens.hairline)),
          ),
          child: Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() => _inspectorMode = _InspectorMode.none),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.chevronLeft, size: 18, color: tokens.primary),
                      Text(
                        l10n.t('adapters.title'),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: tokens.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (_inspectorMode == _InspectorMode.detail && selected != null) ...[
                AdapterAvatar(adapter: selected, size: 28),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            child: _inspectorMode == _InspectorMode.detail && selected != null
                ? _buildDetailInspectorBody(
                    selected,
                    l10n,
                    tokens,
                    isDesktop: false,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildFormFields(
                        l10n,
                        tokens,
                        isEdit: _inspectorMode == _InspectorMode.edit,
                        editing: _inspectorMode == _InspectorMode.edit
                            ? selected
                            : null,
                        onUpdate: () => setState(() {}),
                        onSubmit: () => _submitForm(
                          existing: _inspectorMode == _InspectorMode.edit
                              ? selected
                              : null,
                          onDone: () {
                            if (mounted) {
                              setState(
                                  () => _inspectorMode = _InspectorMode.none);
                            }
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                      V2Button(
                        fullWidth: true,
                        label: l10n.t('common.save'),
                        onPressed: _savingForm
                            ? null
                            : () => _submitForm(
                                  existing: _inspectorMode == _InspectorMode.edit
                                      ? selected
                                      : null,
                                  onDone: () {
                                    if (mounted) {
                                      setState(() =>
                                          _inspectorMode = _InspectorMode.none);
                                    }
                                  },
                                ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    if (_loading && _adapters.isEmpty) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: tokens.primary,
        ),
      );
    }

    if (_error != null && _adapters.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.circleAlert,
                  size: 30, color: tokens.destructive),
              const SizedBox(height: 10),
              Text(l10n.t('common.load_fail')),
              const SizedBox(height: 6),
              Text(
                _error!,
                style:
                    TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
              ),
              const SizedBox(height: 14),
              V2Button(
                size: V2ButtonSize.sm,
                icon: LucideIcons.refreshCw,
                label: l10n.t('common.retry'),
                onPressed: _load,
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final isDesktop = w >= 860;
        final hPad = w >= 640 ? 28.0 : 16.0;
        final showInspector = isDesktop && _inspectorMode != _InspectorMode.none;

        final mainPane = RefreshIndicator(
          color: tokens.primary,
          onRefresh: _load,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                V2PageHeader(
                  title: l10n.t('adapters.title'),
                  description: l10n.t('adapters.subtitle'),
                  badge: _adapters.isNotEmpty
                      ? V2Badge(
                          label: '${_adapters.length}',
                          variant: V2BadgeVariant.neutral,
                          mono: true,
                        )
                      : null,
                  actions: _adapters.isEmpty
                      ? null
                      : V2Button(
                          icon: LucideIcons.plus,
                          label: l10n.t('adapters.add'),
                          onPressed: () => _openCreate(isDesktop),
                        ),
                ),
                const SizedBox(height: 22),
                if (_adapters.isEmpty)
                  _buildEmptyState(l10n, tokens, isDesktop)
                else
                  _buildAdapterList(
                    showInspector ? (w - 360 - hPad * 2) : (w - hPad * 2),
                    l10n,
                    tokens,
                    isDesktop: isDesktop,
                  ),
              ],
            ),
          ),
        );

        if (!isDesktop) {
          final inSub = _inspectorMode != _InspectorMode.none;
          return StudioDirectionalSwitcher(
            forward: inSub,
            canSwipeBack: inSub,
            underlyingChild: inSub ? mainPane : null,
            onSwipeBack: () {
              setState(() => _inspectorMode = _InspectorMode.none);
              _shell?.notifyBackStateChanged();
            },
            child: inSub
                ? KeyedSubtree(
                    key: ValueKey('adapter-sub:${_inspectorMode.name}:$_selectedId'),
                    child: _buildMobileSubPage(l10n, tokens),
                  )
                : KeyedSubtree(
                    key: const ValueKey('adapter-list'),
                    child: mainPane,
                  ),
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: mainPane),
            StudioAnimatedSidePanel(
              visible: showInspector,
              width: 420,
              child: showInspector ? _buildDesktopInspector(l10n, tokens) : null,
            ),
          ],
        );
      },
    );
  }

  Widget _buildEmptyState(
    AppLocalizations l10n,
    AppTokens tokens,
    bool isDesktop,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 72),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: tokens.hairline),
              ),
              alignment: Alignment.center,
              child: Icon(
                LucideIcons.plugZap,
                size: 24,
                color: tokens.mutedForeground,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.t('adapters.no_adapters'),
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: tokens.foreground,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              l10n.t('adapters.no_adapters_hint'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
            ),
            const SizedBox(height: 18),
            V2Button(
              icon: LucideIcons.plus,
              label: l10n.t('adapters.add'),
              onPressed: () => _openCreate(isDesktop),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdapterList(
    double availableWidth,
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isDesktop,
  }) {
    const gap = 12.0;
    final cols = availableWidth >= 780 ? 2 : 1;
    final cardWidth =
        cols == 1 ? availableWidth : (availableWidth - gap) / 2;

    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final adapter in _adapters)
          SizedBox(
            width: cardWidth,
            child: _StudioAdapterCard(
              adapter: adapter,
              selected: isDesktop && _selectedId == adapter.id,
              busy: _busyIds.contains(adapter.id),
              onTap: () => _openDetail(adapter, isDesktop),
              onToggle: () => _toggleEnabled(adapter),
            ),
          ),
      ],
    );
  }

  Widget _buildDesktopInspector(AppLocalizations l10n, AppTokens tokens) {
    final adapter = _selectedAdapter;

    if (_inspectorMode == _InspectorMode.create ||
        _inspectorMode == _InspectorMode.edit) {
      final editing = _inspectorMode == _InspectorMode.edit ? adapter : null;
      return StudioInspectorPanel(
        width: 420,
        title: editing == null
            ? l10n.t('adapters.add')
            : l10n.t('adapters.edit_title'),
        subtitle: editing?.name,
        leading: Icon(LucideIcons.plugZap, size: 16, color: tokens.primary),
        onClose: () => setState(() => _inspectorMode = _InspectorMode.none),
        footer: Row(
          children: [
            Expanded(
              child: V2Button(
                variant: V2ButtonVariant.outline,
                fullWidth: true,
                label: l10n.t('common.cancel'),
                onPressed: () => setState(() {
                  _inspectorMode = editing != null
                      ? _InspectorMode.detail
                      : _InspectorMode.none;
                }),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: V2Button(
                fullWidth: true,
                label: l10n.t('common.save'),
                onPressed: _savingForm
                    ? null
                    : () => _submitForm(existing: editing),
              ),
            ),
          ],
        ),
        child: StudioGroupedStyleScope(
          groupedSheet: true,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: _buildFormFields(
              l10n,
              tokens,
              isEdit: editing != null,
              editing: editing,
              onUpdate: () => setState(() {}),
              onSubmit: () => _submitForm(existing: editing),
            ),
          ),
        ),
      );
    }

    if (adapter == null) return const SizedBox.shrink();

    return StudioInspectorPanel(
      width: 420,
      title: adapter.name,
      subtitle: _platformLabel(adapter.type),
      leading: AdapterAvatar(adapter: adapter, size: 36),
      onClose: () => setState(() {
        _selectedId = null;
        _inspectorMode = _InspectorMode.none;
      }),
      footer: Row(
        children: [
          Expanded(
            child: V2Button(
              variant: V2ButtonVariant.outline,
              size: V2ButtonSize.sm,
              fullWidth: true,
              icon: LucideIcons.pencil,
              label: l10n.t('common.edit'),
              onPressed: () => _openEdit(adapter, true),
            ),
          ),
          const SizedBox(width: 8),
          V2Button(
            variant: V2ButtonVariant.outline,
            size: V2ButtonSize.sm,
            destructiveText: true,
            icon: LucideIcons.trash2,
            tooltip: l10n.t('common.delete'),
            onPressed: () => _deleteAdapter(adapter),
          ),
        ],
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: _buildDetailInspectorBody(
          adapter,
          l10n,
          tokens,
          isDesktop: true,
        ),
      ),
    );
  }

  Widget _buildDetailInspectorBody(
    BotAdapter adapter,
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isDesktop,
    VoidCallback? onPopSheet,
  }) {
    final busy = _busyIds.contains(adapter.id);
    final st = adapter.effectiveStatus;
    final (V2BadgeVariant badgeVar, String statusLabel) = switch (st) {
      'connected' => (
          V2BadgeVariant.success,
          l10n.t('adapters.status_connected'),
        ),
      'connecting' => (
          V2BadgeVariant.warning,
          l10n.t('adapters.status_connecting'),
        ),
      'timeout' => (
          V2BadgeVariant.danger,
          l10n.t('adapters.status_timeout'),
        ),
      _ => (
          V2BadgeVariant.neutral,
          l10n.t('adapters.status_disconnected'),
        ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          children: [
            StudioGroupedRow(
              title: l10n.t('adapters.enabled'),
              badge: V2Badge(label: statusLabel, variant: badgeVar, dot: true),
              trailing: V2Switch(
                value: adapter.enabled,
                onChanged: busy ? null : (_) => _toggleEnabled(adapter),
              ),
            ),
            StudioGroupedRow(
              title: l10n.t('adapters.detail_platform'),
              trailing: Text(
                _platformLabel(adapter.type),
                style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
              ),
            ),
            StudioGroupedRow(
              title: l10n.t('adapters.detail_mode'),
              trailing: Text(
                _adapterTransportLabel(adapter, l10n),
                style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
              ),
            ),
            StudioGroupedRow(
              title: l10n.t('adapters.detail_endpoint'),
              subtitle: adapter.endpoint.isNotEmpty ? adapter.endpoint : '—',
            ),
            if (adapter.loginId != null && adapter.loginId!.isNotEmpty)
              StudioGroupedRow(
                title: l10n.t('adapters.detail_bot_id'),
                trailing: Text(
                  adapter.loginId!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontFamily: 'monospace',
                    color: tokens.mutedForeground,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: V2Button(
                variant: V2ButtonVariant.outline,
                size: V2ButtonSize.sm,
                fullWidth: true,
                icon: LucideIcons.activity,
                label: l10n.t('adapters.test'),
                onPressed: busy
                    ? null
                    : () {
                        onPopSheet?.call();
                        _testAdapter(adapter);
                      },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: V2Button(
                variant: V2ButtonVariant.outline,
                size: V2ButtonSize.sm,
                fullWidth: true,
                icon: LucideIcons.refreshCw,
                label: l10n.t('adapters.reconnect'),
                onPressed: busy
                    ? null
                    : () {
                        onPopSheet?.call();
                        _reconnectAdapter(adapter);
                      },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        StudioGroupedSection(
          children: [
            if (adapter.type == 'openopq')
              StudioGroupedRow(
                leading: Icon(LucideIcons.qrCode, size: 18, color: tokens.primary),
                title: l10n.t('app_native.platform_ext.openopq_login_title'),
                showChevron: true,
                onTap: () {
                  onPopSheet?.call();
                  showOpenOpqLoginDialog(
                    context,
                    adapterId: adapter.id,
                    adapterName: adapter.name,
                  );
                },
              ),
            if (adapter.connectionMode == 'reverse_ws')
              StudioGroupedRow(
                leading: Icon(LucideIcons.network, size: 18, color: tokens.primary),
                title: l10n.t('app_native.platform_ext.reverse_ws_info'),
                showChevron: true,
                onTap: () {
                  onPopSheet?.call();
                  showReverseWsInfoDialog(context, port: adapter.endpoint);
                },
              ),
            if (adapter.type == 'qq_official' && adapter.qqReceiveMode == 'webhook')
              StudioGroupedRow(
                leading: Icon(LucideIcons.webhook, size: 18, color: tokens.warning),
                title: l10n.t('app_native.platform_ext.webhook_info'),
                showChevron: true,
                onTap: () {
                  onPopSheet?.call();
                  showOfficialWebhookInfoDialog(
                    context,
                    adapterName: adapter.name,
                    coreBaseUrl: context.read<AppState>().api.baseUrl,
                  );
                },
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.shield, size: 18, color: tokens.mutedForeground),
              title: l10n.t('app_native.cmd_ext.persona_access'),
              showChevron: true,
              onTap: () {
                onPopSheet?.call();
                showPersonaAccessPolicyDialog(
                  context,
                  initialAdapterId: adapter.id,
                );
              },
            ),
          ],
        ),
        if (!isDesktop) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: V2Button(
                  variant: V2ButtonVariant.outline,
                  size: V2ButtonSize.sm,
                  fullWidth: true,
                  icon: LucideIcons.pencil,
                  label: l10n.t('common.edit'),
                  onPressed: () {
                    onPopSheet?.call();
                    _openEdit(adapter, false);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: V2Button(
                  variant: V2ButtonVariant.outline,
                  size: V2ButtonSize.sm,
                  fullWidth: true,
                  destructiveText: true,
                  icon: LucideIcons.trash2,
                  label: l10n.t('common.delete'),
                  onPressed: () {
                    onPopSheet?.call();
                    _deleteAdapter(adapter);
                  },
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildFormFields(
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isEdit,
    BotAdapter? editing,
    required VoidCallback onUpdate,
    VoidCallback? onSubmit,
  }) {
    final isOneBot = _formType == 'onebot_v11';
    final isMilky = _formType == 'milky';
    final isOfficial = _formType == 'qq_official';
    final isTokenBot = _formType == 'discord' || _formType == 'kook';
    final isOpenOpq = _formType == 'openopq';
    final isReverse = _formMode == 'reverse_ws';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: l10n.t('adapters.title'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _FieldLabel(context.tr('app_native.ui.adapters.s011', {'p0': l10n.t('adapters.name')})),
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(
                      hintText: context.tr('app_native.ui.adapters.s012'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _FieldLabel(l10n.t('adapters.type')),
                  IgnorePointer(
                    ignoring: isEdit,
                    child: Opacity(
                      opacity: isEdit ? 0.6 : 1.0,
                      child: V2Select<String>(
                        value: _formType,
                        options: [
                          for (final (code, label) in _adapterTypes)
                            V2SelectOption(
                              value: code,
                              label: label,
                              leading: PlatformBadgeIcon(platform: code),
                            ),
                        ],
                        onChanged: (v) {
                          _formType = v;
                          _formError = null;
                          if (v == 'milky') _formMode = 'forward_ws';
                          onUpdate();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        StudioGroupedSection(
          title: _platformLabel(_formType),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
        // ── OneBot v11 ────────────────────────────────────────────────────
        if (isOneBot) ...[
          _FieldLabel(l10n.t('adapters.mode')),
          V2Select<String>(
            value: _formMode,
            options: [
              for (final code in _onebotConnectionModes)
                V2SelectOption(value: code, label: _modeLabel(code, l10n)),
            ],
            onChanged: (v) {
              _formMode = v;
              _formError = null;
              onUpdate();
            },
          ),
          const SizedBox(height: 14),
          _FieldLabel(isReverse ? context.tr('app_native.ui.adapters.s013') : context.tr('adapters.address')),
          TextField(
            controller: _endpointCtrl,
            keyboardType: isReverse ? TextInputType.number : TextInputType.url,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: InputDecoration(
              hintText: isReverse ? '8080' : 'ws://127.0.0.1:3001',
            ),
          ),
          if (isReverse) ...[
            const SizedBox(height: 5),
            Text(
              context.tr('app_native.ui.adapters.s014'),
              style: TextStyle(fontSize: 11.5, color: tokens.mutedForeground),
            ),
          ],
          const SizedBox(height: 14),
          _FieldLabel(l10n.t('adapters.token')),
          SecretTextField(
            controller: _tokenCtrl,
            asciiOnly: false,
            hintText: isEdit ? context.tr('adapters.token_keep') : context.tr('app_native.ui.adapters.s015'),
          ),
          if (isEdit) ...[
            const SizedBox(height: 8),
            _SwitchFormRow(
              key: const ValueKey('adapter-clear-token-toggle'),
              label: context.tr('app_native.nav_ext.clear_access_token'),
              value: _clearAccessToken,
              onChanged: (v) {
                _clearAccessToken = v;
                if (v) _tokenCtrl.clear();
                onUpdate();
              },
            ),
          ],
        ]
        // ── Milky ─────────────────────────────────────────────────────────
        else if (isMilky) ...[
          _FieldLabel(context.tr('adapters.milky_endpoint')),
          TextField(
            controller: _endpointCtrl,
            keyboardType: TextInputType.url,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: const InputDecoration(hintText: 'http://127.0.0.1:8080'),
          ),
          const SizedBox(height: 14),
          _FieldLabel(context.tr('app_native.ui.adapters.s016')),
          TextField(
            controller: _eventEndpointCtrl,
            keyboardType: TextInputType.url,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration:
                const InputDecoration(hintText: 'ws://127.0.0.1:8080/event'),
          ),
          const SizedBox(height: 14),
          _FieldLabel(l10n.t('adapters.token')),
          SecretTextField(
            controller: _tokenCtrl,
            asciiOnly: false,
            hintText: isEdit ? context.tr('app_native.ui.adapters.s017') : context.tr('app_native.ui.adapters.s018'),
          ),
          if (isEdit) ...[
            const SizedBox(height: 8),
            _SwitchFormRow(
              key: const ValueKey('adapter-clear-token-toggle'),
              label: context.tr('app_native.nav_ext.clear_access_token'),
              value: _clearAccessToken,
              onChanged: (v) {
                _clearAccessToken = v;
                if (v) _tokenCtrl.clear();
                onUpdate();
              },
            ),
          ],
        ]
        // ── Discord / KOOK ────────────────────────────────────────────────
        else if (isTokenBot) ...[
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: tokens.hairline),
            ),
            child: Text(
              _formType == 'discord'
                  ? context.tr('app_native.ui.adapters.s019')
                  : context.tr('app_native.ui.adapters.s020'),
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: tokens.mutedForeground,
              ),
            ),
          ),
          const SizedBox(height: 14),
          _FieldLabel(isEdit ? context.tr('app_native.ui.adapters.s021') : 'Bot Token'),
          SecretTextField(
            controller: _tokenCtrl,
            asciiOnly: false,
            hintText: isEdit ? context.tr('app_native.ui.adapters.s022') : context.tr('app_native.ui.adapters.s023'),
          ),
        ]
        // ── QQ 官方机器人 2.0 ─────────────────────────────────────────────
        else if (isOfficial) ...[
          _FieldLabel(context.tr('adapters.receive_mode')),
          V2Select<String>(
            value: _qqReceiveMode,
            options: const [
              V2SelectOption(value: 'gateway', label: 'WebSocket'),
              V2SelectOption(value: 'webhook', label: 'Webhook'),
            ],
            onChanged: (v) {
              _qqReceiveMode = v;
              onUpdate();
            },
          ),
          const SizedBox(height: 14),
          Center(
            child: OfficialQrLogin(
              manual: _officialManual,
              onManualChanged: (manual) {
                _officialManual = manual;
                onUpdate();
              },
              onCompleted: (appId, appSecret) {
                _appIdCtrl.text = appId;
                _appSecretCtrl.text = appSecret;
                onUpdate();
                onSubmit?.call();
              },
            ),
          ),
          if (_officialManual) ...[
            const SizedBox(height: 6),
            _FieldLabel(l10n.t('adapters.app_id')),
            TextField(
              controller: _appIdCtrl,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              decoration: InputDecoration(hintText: context.tr('app_native.ui.adapters.s024')),
            ),
            const SizedBox(height: 14),
            _FieldLabel(
              isEdit
                  ? context.tr('app_native.ui.adapters.s025', {'p0': l10n.t('adapters.app_secret')})
                  : l10n.t('adapters.app_secret'),
            ),
            SecretTextField(
              controller: _appSecretCtrl,
              asciiOnly: false,
              hintText: isEdit ? context.tr('app_native.ui.adapters.s026') : context.tr('app_native.ui.adapters.s027'),
            ),
          ],
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              _showOfficialAdvanced = !_showOfficialAdvanced;
              onUpdate();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Row(
                children: [
                  Text(
                    context.tr('adapters.advanced_options'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: tokens.primary,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    _showOfficialAdvanced
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                    size: 15,
                    color: tokens.primary,
                  ),
                ],
              ),
            ),
          ),
          if (_showOfficialAdvanced) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: tokens.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SwitchFormRow(
                    label: context.tr('app_native.ui.adapters.s028'),
                    value: _qqForceVerifyImage,
                    onChanged: (v) {
                      _qqForceVerifyImage = v;
                      onUpdate();
                    },
                  ),
                  const SizedBox(height: 10),
                  _SwitchFormRow(
                    label: context.tr('app_native.ui.adapters.s029'),
                    value: _qqSubscribeGroupMembers,
                    onChanged: (v) {
                      _qqSubscribeGroupMembers = v;
                      onUpdate();
                    },
                  ),
                  const SizedBox(height: 10),
                  _SwitchFormRow(
                    label: context.tr('app_native.ui.adapters.s030'),
                    value: _qqAutoAckInteractions,
                    onChanged: (v) {
                      _qqAutoAckInteractions = v;
                      onUpdate();
                    },
                  ),
                  const SizedBox(height: 12),
                  _FieldLabel(context.tr('app_native.ui.adapters.s031')),
                  V2Select<String>(
                    value: _qqRichReplies,
                    options: [
                      V2SelectOption(value: 'off', label: context.tr('app_native.ui.adapters.s032')),
                      V2SelectOption(value: 'markdown', label: 'Markdown'),
                      V2SelectOption(value: 'math', label: context.tr('app_native.ui.adapters.s033')),
                    ],
                    onChanged: (v) {
                      _qqRichReplies = v;
                      onUpdate();
                    },
                  ),
                  const SizedBox(height: 12),
                  _FieldLabel(context.tr('app_native.ui.adapters.s034')),
                  IgnorePointer(
                    ignoring: _qqRichReplies == 'off',
                    child: Opacity(
                      opacity: _qqRichReplies == 'off' ? 0.5 : 1.0,
                      child: V2Select<String>(
                        value: _qqInteractions,
                        options: [
                          V2SelectOption(value: 'off', label: context.tr('commands.v2_none')),
                          V2SelectOption(value: 'links', label: context.tr('app_native.ui.adapters.s035')),
                          V2SelectOption(value: 'buttons', label: context.tr('app_native.ui.adapters.s036')),
                        ],
                        onChanged: (v) {
                          _qqInteractions = v;
                          onUpdate();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ]
        // ── 内置登录（OpenOPQ 实验性） ───────────────────────────────────
        else if (isOpenOpq) ...[
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: tokens.warning.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: tokens.warning.withValues(alpha: 0.30)),
            ),
            child: Text(
              context.tr('app_native.ui.adapters.s037'),
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: tokens.foreground,
              ),
            ),
          ),
          const SizedBox(height: 14),
          _FieldLabel(context.tr('app_native.ui.adapters.s038')),
          TextField(
            controller: _qqNumberCtrl,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: const InputDecoration(hintText: '123456789'),
          ),
          const SizedBox(height: 14),
          _FieldLabel(context.tr('app_native.ui.adapters.s039')),
          V2Select<String>(
            value: _openopqTransport,
            options: [
              V2SelectOption(value: 'forward_ws', label: context.tr('adapters.mode_forward_ws')),
              V2SelectOption(value: 'reverse_ws', label: context.tr('adapters.openopq_transport_reverse')),
            ],
            onChanged: (v) {
              _openopqTransport = v;
              onUpdate();
            },
          ),
        ],
                ],
              ),
            ),
          ],
        ),

        // ── 骰子之心 API Key（内置登录必填，其余平台可选） & 启用开关 ────
        const SizedBox(height: 14),
        StudioGroupedSection(
          title: context.tr('adapters.advanced_options'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _FieldLabel(
                    isOpenOpq && !isEdit
                        ? context.tr('app_native.ui.adapters.s040')
                        : context.tr('app_native.ui.adapters.s041'),
                  ),
                  SecretTextField(
                    controller: _heartKeyCtrl,
                    asciiOnly: true,
                    hintText: (editing?.heartApiKeyConfigured == true)
                        ? context.tr('app_native.ui.adapters.s042', {'p0': editing?.heartApiKeyTail ?? '****'})
                        : 'bdc_...',
                  ),
                  if (isEdit && editing?.heartApiKeyConfigured == true && !isOpenOpq) ...[
                    const SizedBox(height: 8),
                    _SwitchFormRow(
                      label: context.tr('app_native.ui.adapters.s043'),
                      value: _clearHeartApiKey,
                      onChanged: (v) {
                        _clearHeartApiKey = v;
                        onUpdate();
                      },
                    ),
                  ],
                ],
              ),
            ),
            StudioGroupedRow(
              title: l10n.t('adapters.enabled'),
              trailing: V2Switch(
                value: _formEnabled,
                onChanged: (v) {
                  _formEnabled = v;
                  onUpdate();
                },
              ),
            ),
          ],
        ),
        if (_formError != null) ...[
          const SizedBox(height: 10),
          Text(
            _formError!,
            style: TextStyle(fontSize: 12.5, color: tokens.destructive),
          ),
        ],
      ],
    );
  }
}

class _SwitchFormRow extends StatelessWidget {
  const _SwitchFormRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => onChanged(!value),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: tokens.foreground,
              ),
            ),
          ),
          V2Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _StudioAdapterCard extends StatefulWidget {
  const _StudioAdapterCard({
    required this.adapter,
    required this.selected,
    required this.busy,
    required this.onTap,
    required this.onToggle,
  });

  final BotAdapter adapter;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onToggle;

  @override
  State<_StudioAdapterCard> createState() => _StudioAdapterCardState();
}

class _StudioAdapterCardState extends State<_StudioAdapterCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final adapter = widget.adapter;
    final st = adapter.effectiveStatus;
    final loginName = adapter.loginName?.trim() ?? '';
    final platform = adapter.type == 'openopq' ? 'OpenOPQ' : _platformLabel(adapter.type);
    final deployment = switch (adapter.type) {
      'openopq' => l10n.t('adapters.openopq_title'),
      'onebot_v11' || 'milky' => l10n.t('app_native.ui.adapters.separate_connection'),
      _ => null,
    };
    final transport = _adapterTransportLabel(adapter, l10n);

    final (V2BadgeVariant badgeVar, String statusLabel, Color dotColor) =
        switch (st) {
      'connected' => (
          V2BadgeVariant.success,
          l10n.t('adapters.status_connected'),
          tokens.success,
        ),
      'connecting' => (
          V2BadgeVariant.warning,
          l10n.t('adapters.status_connecting'),
          tokens.warning,
        ),
      'timeout' => (
          V2BadgeVariant.danger,
          l10n.t('adapters.status_timeout'),
          tokens.destructive,
        ),
      _ => (
          V2BadgeVariant.neutral,
          l10n.t('adapters.status_disconnected'),
          tokens.mutedForeground,
        ),
    };

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: widget.selected
                ? tokens.primary.withValues(alpha: 0.06)
                : (_hovered ? tokens.surfaceHover : tokens.surface),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.selected
                  ? tokens.primary.withValues(alpha: 0.55)
                  : tokens.hairline,
              width: widget.selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      AdapterAvatar(adapter: adapter, size: 40),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                            border: Border.all(color: tokens.surface, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          adapter.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.foreground,
                          ),
                        ),
                        if (loginName.isNotEmpty && loginName != adapter.name) ...[
                          const SizedBox(height: 2),
                          Text(
                            loginName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.mutedForeground,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  V2Switch(
                    value: adapter.enabled,
                    onChanged: widget.busy ? null : (_) => widget.onToggle(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                adapter.endpoint.isNotEmpty ? adapter.endpoint : transport,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  color: tokens.mutedForeground,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        V2Badge(label: platform, variant: V2BadgeVariant.secondary),
                        if (deployment != null)
                          V2Badge(label: deployment, variant: V2BadgeVariant.outline),
                        V2Badge(
                          label: statusLabel,
                          variant: badgeVar,
                          dot: true,
                        ),
                        if (adapter.endpoint.isNotEmpty)
                          V2Badge(label: transport, variant: V2BadgeVariant.outline),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 14,
                    color: tokens.mutedForeground,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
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
}
