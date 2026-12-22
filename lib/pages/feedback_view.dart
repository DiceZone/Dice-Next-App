import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/core_api_client.dart';
import '../api/feedback_client.dart';
import '../l10n/app_localizations.dart';
import '../platform/device_hardware.dart';
import '../platform/performance_sampler.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../update/app_updater.dart' show appVersion;
import '../utils/client_error_logs.dart';
import '../utils/hardware_fields.dart';
import '../utils/performance_report.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/studio_drilldown.dart';
import '../widgets/v2_ui.dart';

String redactFeedback(String text) => ClientErrorLogs.redactForFeedback(text)
    .replaceAll(RegExp(r'\b\d{5,16}\b'), '[ID]')
    .replaceAll(RegExp(r'\b(?:\d{1,3}\.){3}\d{1,3}\b'), '[IP]')
    .replaceAll(
      RegExp(r'(?:/Users/|/home/|[A-Za-z]:\\Users\\)[^/\\\s]+'),
      '[home]',
    )
    .replaceAll(RegExp(r'\b[A-Za-z0-9_-]{32,}\b'), '[redacted]');

/// The service counts UTF-8 bytes, so input stops at the byte limit instead of
/// failing on submit when the text holds many emoji or other wide characters.
class _Utf8Limit extends TextInputFormatter {
  const _Utf8Limit(this.max);
  final int max;
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => utf8.encode(newValue.text).length <= max ? newValue : oldValue;
}

/// Notices that report success; every other notice is an error.
const _successNotices = {'sent', 'queued', 'done'};

/// Error codes that have their own message.
const _knownErrors = {
  'size',
  'noLogs',
  'invalid',
  'duplicate',
  'limit',
  'pending',
  'rate',
  'missing',
  'disabled',
  'closed',
};

class FeedbackView extends StatefulWidget {
  const FeedbackView({super.key, this.api, this.direct});
  final CoreApiClient? api;
  final FeedbackClient? direct;
  @override
  State<FeedbackView> createState() => _FeedbackViewState();
}

class _FeedbackViewState extends State<FeedbackView> {
  late final direct = widget.direct ?? FeedbackClient();
  late final target = widget.api?.baseUrl;
  final title = TextEditingController(),
      text = TextEditingController(),
      contact = TextEditingController(),
      response = TextEditingController(),
      search = TextEditingController();
  final files = <Ticket>[];
  final records = <Ticket>[];
  bool confirming = false;
  bool busy = false, online = false, enabled = false, env = true;
  String category = 'bug',
      module = 'app',
      filter = 'all',
      screen = 'list',
      notice = '',
      query = '';
  String? attemptId;
  String coreEnvironment = '';

  /// Bots a report can go through; null when the core cannot attach its own
  /// diagnostics to a report yet.
  List<Ticket>? bots;
  String? bot;

  /// A connected core sends the report itself, so the developers also get the
  /// bot, the host and the core log. Otherwise this app sends it directly.
  bool get viaCore => online && enabled && bots != null;
  Ticket? selected, source;
  bool get current => mounted && target == widget.api?.baseUrl;
  /// The WebUI feedback page's copy, except where this page has its own.
  String t(String k) {
    final own = 'app_native.feedback.$k';
    final text = context.tr(own);
    return text == own ? context.tr('feedbackCenter.$k') : text;
  }

  String errorKey(Object? code) =>
      _knownErrors.contains(code) ? code as String : 'unavailable';

  @override
  void initState() {
    super.initState();
    if (widget.api == null) screen = 'new';
    unawaited(guard(refresh));
  }

  @override
  void dispose() {
    for (final c in [title, text, contact, response, search]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> guard(Future<void> Function() action) async {
    if (busy || !current) return;
    setState(() {
      busy = true;
      notice = '';
    });
    try {
      await action();
    } catch (e) {
      notice = errorKey(
        e is ApiException
            ? e.message
            : e is FormatException
            ? e.message
            : null,
      );
    } finally {
      if (current) setState(() => busy = false);
    }
  }

  Future<Ticket> core(Ticket data) async {
    if (!current || widget.api == null) {
      throw const FormatException('unavailable');
    }
    return widget.api!.feedback(data);
  }

  Future<void> refresh({bool syncDirect = false}) async {
    final next = <Ticket>[];
    online = false;
    bots = null;
    if (widget.api != null) {
      try {
        var page = 0;
        while (current) {
          final r = await core({'action': 'list', 'page': page++});
          next.addAll((r['items'] as List).cast<Ticket>());
          enabled = r['enabled'] == true;
          bots = (r['bots'] as List?)?.cast<Ticket>();
          coreEnvironment =
              (r['environment'] as Map?)?.values
                  .whereType<String>()
                  .where((s) => s.isNotEmpty)
                  .join(' · ') ??
              '';
          if (r['more'] != true) break;
        }
        online = true;
      } catch (_) {
        next.clear();
      }
    }
    try {
      var personal = await direct.list();
      if (syncDirect) {
        for (final item in personal) {
          if (!current) return;
          try {
            // A report that never arrived is sent again; the others are read.
            final latest = item['undelivered'] == true
                ? await direct.resend(item['id'])
                : await direct.send(
                    {'action': 'get'},
                    id: item['id'],
                    markRead: false,
                  );
            item.addAll(latest);
          } on FormatException catch (e) {
            notice = errorKey(e.message);
          } catch (_) {
            notice = 'unavailable';
            break;
          }
        }
        personal = await direct.list();
      }
      next.addAll(personal);
    } catch (_) {
      notice = 'unavailable';
    }
    next.sort((a, b) => (b['updated'] as int).compareTo(a['updated'] as int));
    records
      ..clear()
      ..addAll(next);
  }

  Future<void> show(Ticket item) async {
    final id = item['id'] as String;
    Ticket d;
    if (item['direct'] == true && item['undelivered'] == true) {
      // Try once more; if it still cannot be sent, show the local copy.
      try {
        d = await direct.resend(id);
      } catch (e) {
        d = await direct.localView(id);
        notice = errorKey(e is FormatException ? e.message : null);
      }
    } else if (item['direct'] == true) {
      d = await direct.send({'action': 'get'}, id: id);
    } else {
      d = await core({'action': 'detail', 'id': id});
    }
    if (!current) return;
    selected = d;
    response.clear();
    screen = 'detail';
    item.addAll(d);
    item['unread'] = false;
  }

  void compose([Ticket? ticket]) {
    source = ticket;
    title.clear();
    text.clear();
    contact.clear();
    files.clear();
    attemptId = null;
    env = true;
    bot = null;
    category = 'bug';
    module = ticket == null ? 'app' : 'core';
    if (ticket != null) {
      title.text = redactFeedback(ticket['title']);
      text.text = redactFeedback(ticket['messages'][0]['text']);
    }
    setState(() {
      screen = 'new';
      notice = '';
    });
  }

  Future<bool> confirmSend(Widget content) async {
    if (!current) return false;
    setState(() => confirming = true);
    try {
      return await showConfirmDialog(
        context,
        title: t(source == null ? 'new' : 'forward'),
        message: t('privacy'),
        confirmLabel: t('send'),
        cancelLabel: t('cancel'),
        content: content,
        maxWidth: 530,
      );
    } finally {
      if (current) setState(() => confirming = false);
    }
  }

  Future<void> submit() async {
    if (![title, text].every((c) => c.text.trim().isNotEmpty) ||
        utf8.encode(text.text).length > 6000 ||
        utf8.encode(title.text).length > 240 ||
        utf8.encode(contact.text).length > 240) {
      throw const FormatException('invalid');
    }
    final version = context.read<AppState?>()?.coreVersion?.formatted();
    final environment = {
      'app': appVersion,
      'os': Platform.operatingSystem,
      'core': ?version,
    };
    final data = <String, dynamic>{
      'category': category,
      'module': module,
      'title': title.text.trim(),
      'text': text.text.trim(),
      'contact': contact.text.trim(),
      'attachments': files,
      if (env) 'environment': environment,
    };
    final throughCore = source != null || viaCore;
    // Exactly what the core will attach; an older core attaches only versions.
    Ticket? attached;
    if (throughCore && env && bots != null) {
      attached = await core({'action': 'preview', 'bot': ?chosenBot?['id']});
      if (!current) return;
    }
    final coreLogs = attached?['logs']?.toString() ?? '';
    if (!await confirmSend(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${t(category)} · ${moduleLabel(module)}'),
              const SizedBox(height: 6),
              SelectableText(
                '${data['title']}\n${data['text']}\n${contact.text}',
              ),
              if (throughCore && chosenBot != null)
                Text('${t('bot')} ${botLabel(chosenBot!)}'),
              if (env)
                Text(
                  attached != null
                      ? (attached['environment'] as Map).values
                            .where((v) => '$v'.isNotEmpty)
                            .join(' · ')
                      : throughCore
                      ? coreEnvironment
                      : environment.values.join(' · '),
                ),
              if (coreLogs.isNotEmpty) ...[
                const Divider(),
                Text(t('coreLogs')),
                SizedBox(
                  height: 210,
                  child: SingleChildScrollView(
                    child: SelectableText(coreLogs),
                  ),
                ),
              ],
              for (final f in files) preview(f),
            ],
          ),
        ) ||
        !current) {
      return;
    }
    Ticket result;
    if (throughCore) {
      result = await core({
        ...data,
        'action': source == null ? 'submit' : 'forward',
        'id': ?source?['id'],
        'environment': env,
        'diagnostics': env,
        'app': '$appVersion (${Platform.operatingSystem})',
        'bot': ?chosenBot?['id'],
      });
    } else {
      attemptId ??= 'D${feedbackRandom(6)}';
      result = await direct.send({...data, 'action': 'submit'}, id: attemptId);
    }
    if (!current) return;
    attemptId = null;
    screen = 'list';
    filter = 'all';
    query = '';
    search.clear();
    source = null;
    files.clear();
    await refresh();
    notice = result['sync'] == 'queued' ? 'queued' : 'sent';
  }

  Future<void> update(String action, [String? status]) async {
    final d = selected!, id = d['id'] as String;
    if (action == 'reply' && response.text.trim().isEmpty) {
      throw const FormatException('invalid');
    }
    final payload = {
      'action': action,
      'status': ?status,
      if (action == 'reply') 'text': response.text.trim(),
    };
    if (action == 'delete' &&
        !await showDestructiveConfirm(
          context,
          title: t('delete'),
          message: t('deleteHint'),
          confirmLabel: t('confirm'),
        )) {
      return;
    }
    if (!current) return;
    if (d['direct'] == true) {
      if (action == 'delete') {
        await direct.forget(id);
      } else if (action == 'retry') {
        selected = await direct.resend(id);
      } else {
        // The client keeps one nonce per pending reply or close.
        selected = await direct.send(payload, id: id);
      }
    } else {
      final result = await core({...payload, 'id': id});
      if (action != 'delete') selected = result;
    }
    if (!current) return;
    response.clear();
    if (action == 'delete' || action == 'retry') screen = 'list';
    await refresh();
    notice = 'done';
  }

  void attach(String name, String type, List<int> bytes) {
    final size = files.fold<int>(
      0,
      (a, b) => a + (b['data'] as String).length * 3 ~/ 4,
    );
    if (files.length >= 5 || size + bytes.length > 3 * 1024 * 1024) {
      throw const FormatException('size');
    }
    files.add({'name': name, 'type': type, 'data': base64Encode(bytes)});
    attemptId = null;
  }

  Future<void> image() async {
    const type = XTypeGroup(
      label: 'PNG / JPEG',
      extensions: ['png', 'jpeg', 'jpg'],
      mimeTypes: ['image/png', 'image/jpeg'],
      uniformTypeIdentifiers: ['public.png', 'public.jpeg'],
    );
    final file = await openFile(acceptedTypeGroups: [type]);
    if (file == null) return;
    if (await file.length() > 3 * 1024 * 1024) {
      throw const FormatException('size');
    }
    final bytes = await file.readAsBytes();
    if (bytes.length < 8 ||
        !(bytes[0] == 137 && bytes[1] == 80 ||
            bytes[0] == 255 && bytes[1] == 216)) {
      throw const FormatException('size');
    }
    final png = bytes[0] == 137;
    attach(
      'image-${files.length + 1}.${png ? 'png' : 'jpg'}',
      png ? 'image/png' : 'image/jpeg',
      bytes,
    );
  }

  Future<void> logs() async {
    final log = ClientErrorLogs.instance;
    final available = await log.list();
    if (available.isEmpty) throw const FormatException('noLogs');
    final bytes = await log.read(available.first.name);
    attach(
      'errors.txt',
      'text/plain',
      utf8.encode(redactFeedback(utf8.decode(bytes, allowMalformed: true))),
    );
  }

  Future<void> report() async {
    final coreHistory = PerformanceHistory();
    final hw = <HardwareSection>[];
    final l10n = AppLocalizations.of(context);
    final state = context.read<AppState?>();
    final display = View.of(context).display;
    var offline = true;
    if (widget.api != null) {
      final data = await widget.api!.fetchPerformanceWithHardware(since: 0);
      if (!current) return;
      offline = false;
      coreHistory.update(data.snapshot);
      hw.addAll(hostHardware(data.hardware, l10n.t, forExport: true));
    }
    hw.addAll(localHardware(await readDeviceHardware(), display, l10n.t));
    final html = buildPerformanceReport(
      tr: l10n.t,
      language: l10n.languageCode,
      created: DateTime.now().toUtc(),
      appVersion: appVersion,
      coreVersion: state?.coreVersion?.formatted(),
      bundled: state?.isConnectedToBundledCore ?? false,
      offline: offline,
      core: coreHistory.visible(3600),
      app: AppMemorySampler.instance.history.visible(3600),
      hardware: hw,
    );
    final plain = html
        .replaceAll(RegExp(r'<(style|svg)[^>]*>.*?</\1>', dotAll: true), '')
        .replaceAll(RegExp(r'</(tr|p|h\d|li|section)>'), '\n')
        .replaceAll(RegExp('<[^>]*>'), ' ')
        .replaceAll(RegExp('[ \t]+'), ' ');
    attach('performance.txt', 'text/plain', utf8.encode(redactFeedback(plain)));
  }

  Widget preview(Ticket f) {
    final Uint8List bytes = base64Decode(f['data']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Text(f['name']),
        if (f['type'].startsWith('image/'))
          InteractiveViewer(
            child: Image.memory(
              bytes,
              cacheWidth: 1000,
              errorBuilder: (_, _, _) => Text(t('invalid')),
            ),
          )
        else
          SizedBox(
            height: 210,
            child: SingleChildScrollView(
              child: SelectableText(utf8.decode(bytes, allowMalformed: true)),
            ),
          ),
      ],
    );
  }

  /// The bot picked on the form, else the one that received the forwarded
  /// message, else the core's first choice.
  Ticket? get chosenBot {
    final all = bots ?? const <Ticket>[];
    for (final id in [bot, source?['adapter']]) {
      for (final b in all) {
        if (id != null && b['id'] == id) return b;
      }
    }
    return all.isEmpty ? null : all.first;
  }

  String botLabel(Ticket b) {
    final account = '${b['account'] ?? ''}';
    return '${account.isEmpty ? b['id'] : account}'
        '${b['trusted'] == true ? ' · ${t('trusted')}' : ''}';
  }

  String moduleLabel(String m) => m == 'app'
      ? 'APP'
      : m == 'web'
      ? 'WebUI'
      : t(m);
  Widget row(
    String key,
    IconData icon,
    VoidCallback callback, {
    String? subtitle,
    bool destructive = false,
  }) => StudioGroupedRow(
    title: t(key),
    leading: Icon(icon, size: 19),
    subtitle: subtitle,
    destructive: destructive,
    onTap: busy ? null : callback,
  );
  Widget field(
    TextEditingController c,
    String key, {
    int lines = 1,
    int length = 80,
    int bytes = 240,
  }) => Padding(
    padding: const EdgeInsets.all(12),
    child: TextField(
      controller: c,
      minLines: lines,
      maxLines: lines == 1 ? 1 : 12,
      maxLength: length,
      inputFormatters: [_Utf8Limit(bytes)],
      enabled: !busy,
      onChanged: (_) => attemptId = null,
      decoration: InputDecoration(
        labelText: t(key),
        hintText: key == 'details' ? t('hint') : null,
        hintMaxLines: 4,
        alignLabelWithHint: true,
      ),
    ),
  );
  List<V2SelectOption<String>> options(
    List<String> values, {
    bool modules = false,
  }) => [
    for (final v in values)
      V2SelectOption(value: v, label: modules ? moduleLabel(v) : t(v)),
  ];
  List<Widget> form() => [
    StudioGroupedSection(
      title: t(source == null ? 'new' : 'forward'),
      footer: t(source != null ? 'forwardHint' : viaCore ? 'viaCore' : 'direct'),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: StudioSegmentedControl<String>(
            value: category,
            options: options(['bug', 'idea', 'other']),
            onChanged: (v) {
              if (busy) return;
              setState(() {
                attemptId = null;
                category = v;
              });
            },
          ),
        ),
        StudioGroupedRow(
          title: t('module'),
          trailing: V2Select<String>(
            value: module,
            width: 148,
            enabled: !busy,
            options: options([
              'app',
              'web',
              'core',
              'adapter',
              'other',
            ], modules: true),
            onChanged: (v) => setState(() {
              attemptId = null;
              module = v;
            }),
          ),
        ),
        if ((source != null || viaCore) && (bots?.length ?? 0) > 1)
          StudioGroupedRow(
            title: t('bot'),
            trailing: V2Select<String>(
              value: chosenBot!['id'] as String,
              width: 200,
              enabled: !busy,
              options: [
                for (final b in bots!)
                  V2SelectOption(value: b['id'] as String, label: botLabel(b)),
              ],
              onChanged: (v) => setState(() => bot = v),
            ),
          ),
        field(title, 'subject'),
        field(text, 'details', lines: 5, length: 2000, bytes: 6000),
        field(contact, 'contact'),
      ],
    ),
    StudioGroupedSection(
      title: t('attachments'),
      footer: t('privacy'),
      children: [
        StudioGroupedRow(
          title: t(bots != null && (source != null || viaCore) ? 'diagnostics' : 'env'),
          leading: const Icon(LucideIcons.monitor, size: 19),
          trailing: V2Switch(
            value: env,
            onChanged: busy
                ? null
                : (v) => setState(() {
                    env = v;
                    attemptId = null;
                  }),
          ),
        ),
        row('image', LucideIcons.image, () => guard(image)),
        if (!files.any((x) => x['name'] == 'errors.txt'))
          row('logs', LucideIcons.fileWarning, () => guard(logs)),
        if (!files.any((x) => x['name'] == 'performance.txt'))
          row('performance', LucideIcons.activity, () => guard(report)),
        for (final f in files)
          StudioGroupedRow(
            title: f['name'],
            leading: const Icon(LucideIcons.paperclip, size: 18),
            trailing: V2Button(
              variant: V2ButtonVariant.ghost,
              size: V2ButtonSize.sm,
              label: t('remove'),
              onPressed: busy ? null : () => setState(() {
                files.remove(f);
                attemptId = null;
              }),
            ),
          ),
      ],
    ),
    V2Button(
      label: t('preview'),
      icon: LucideIcons.send,
      fullWidth: true,
      onPressed: busy ? null : () => guard(submit),
    ),
  ];
  String stamp(dynamic s) =>
      DateTime.fromMillisecondsSinceEpoch((s as int) * 1000)
          .toLocal()
          .toString()
          .substring(0, 16);
  String state(Ticket d) {
    final sync = d['sync'];
    if (sync == 'rejected') {
      return t('rejected').replaceAll('{reason}', t(errorKey(d['retryError'])));
    }
    if (d['direct'] == true && d['undelivered'] == true) return t('undelivered');
    return t(['failed', 'queued'].contains(sync) ? sync : d['status']);
  }

  /// Who wrote a message. In the user's own report "user" is themself, not a player.
  String author(Ticket d, String role) =>
      role == 'user' && !(d['id'] as String).startsWith('M') ? t('me') : t(role);

  List<Widget> list() {
    final candidates = records.where(
      (d) =>
          (filter == 'all' || d['status'] == filter) &&
          [
            d['title'],
            d['id'],
            d['name'],
            d['uid'],
          ].join(' ').toLowerCase().contains(query.toLowerCase()),
    );
    return [
      StudioGroupedSection(
        footer: t('help'),
        children: [
          row('new', LucideIcons.send, () => compose()),
          if (online)
            StudioGroupedRow(
              title: t('allow'),
              subtitle: t('allowHint'),
              subtitleMaxLines: 4,
              trailing: V2Switch(
                value: enabled,
                onChanged: busy
                    ? null
                    : (v) => guard(() async {
                        await core({'action': 'settings', 'enabled': v});
                        enabled = v;
                      }),
              ),
            ),
          row(
            'refresh',
            LucideIcons.refreshCw,
            () => guard(() => refresh(syncDirect: true)),
          ),
        ],
      ),
      if (widget.api != null && !online && !busy)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Text(
            t('offline'),
            style: TextStyle(color: AppTokens.of(context).mutedForeground),
          ),
        ),
      if (records.isEmpty && !busy)
        V2EmptyState(icon: LucideIcons.messagesSquare, title: t('empty'))
      else if (records.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: StudioSearchField(
                  controller: search,
                  hintText: t('search'),
                  onChanged: (s) => setState(() => query = s),
                  onClear: () => setState(() => query = ''),
                ),
              ),
              const SizedBox(width: 8),
              V2Select<String>(
                value: filter,
                width: 120,
                options: options([
                  'all',
                  'open',
                  'processing',
                  'closed',
                  'ignored',
                ]),
                onChanged: (v) => setState(() => filter = v),
              ),
            ],
          ),
        ),
        for (final kind in [if (online) 'inbox', 'mine'])
          Builder(
            builder: (context) {
              final items = candidates
                  .where(
                    (d) => (d['id'] as String).startsWith(
                      kind == 'inbox' ? 'M' : 'D',
                    ),
                  )
                  .toList();
              final unread = items.where((d) => d['unread'] == true).length;
              return StudioGroupedSection(
                title: t(kind) + (unread > 0 ? ' · $unread' : ''),
                children: [
                  if (items.isEmpty) StudioGroupedRow(title: t('none')),
                  for (final d in items)
                    StudioGroupedRow(
                      title: d['title'],
                      redDot: d['unread'] == true,
                      subtitle:
                          '#${d["id"]} · ${state(d)}\n${d["name"] ?? (d["direct"] == true ? "APP" : "WebUI")} · ${stamp(d["updated"])}',
                      subtitleMaxLines: 3,
                      showChevron: true,
                      onTap: busy ? null : () => guard(() => show(d)),
                    ),
                ],
              );
            },
          ),
      ],
    ];
  }

  List<Widget> detail() {
    final d = selected!, local = (d['id'] as String).startsWith('M');
    final undelivered = d['direct'] == true && d['undelivered'] == true;
    final active = !['closed', 'ignored'].contains(d['status']) && !undelivered;
    final released = (d['messages'] as List).any(
      (m) => m is Map && m['event'] == 'released',
    );
    final canRetry =
        ['failed', 'rejected'].contains(d['sync']) || undelivered;
    return [
      StudioGroupedSection(
        title: '#${d["id"]} · ${state(d)}',
        children: [
          StudioGroupedRow(
            title: d['title'],
            subtitle: local
                ? '${d["name"]} (${d["uid"]}) · ${d["platform"]} ${d["group"]}'
                : d['module'] == null
                ? null
                : moduleLabel(d['module'].toString()),
          ),
          if (d['linked'] != null)
            StudioGroupedRow(title: t('team'), value: '#${d["linked"]}'),
          if ((d['version'] ?? '') != '')
            StudioGroupedRow(
              title: t(released ? 'fixedIn' : 'version'),
              value: d['version'],
            ),
          if ((d['issue'] ?? '') != '')
            Padding(
              padding: const EdgeInsets.all(14),
              child: SelectableText(d['issue']),
            ),
          for (final m in d['messages'])
            Padding(
              padding: const EdgeInsets.all(14),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${author(d, m['role'])} · ${stamp(m['time'])}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      m['event'] == 'released' && (d['version'] ?? '') != ''
                          ? t('released').replaceAll('{version}', d['version'])
                          : m['text'],
                    ),
                  ],
                ),
              ),
            ),
          if (active) ...[
            field(response, 'reply', lines: 2, length: 2000, bytes: 6000),
            row('send', LucideIcons.send, () => guard(() => update('reply'))),
          ],
        ],
      ),
      StudioGroupedSection(
        children: [
          if (!undelivered)
            row('refresh', LucideIcons.refreshCw, () => guard(() => show(d))),
          if (canRetry)
            row(
              'retry',
              LucideIcons.rotateCcw,
              () => guard(() => update('retry')),
            ),
          if (local && enabled && d['linked'] == null)
            row('forward', LucideIcons.forward, () => compose(d)),
          if (local && d['status'] == 'open')
            row(
              'start',
              LucideIcons.clock,
              () => guard(() => update('status', 'processing')),
            ),
          if (active)
            row(
              local ? 'close' : 'closeOwn',
              LucideIcons.check,
              () => guard(() => update('close')),
            ),
          if (local && !active)
            row(
              'reopen',
              LucideIcons.rotateCcw,
              () => guard(() => update('status', 'open')),
            ),
          if (local && active)
            row(
              'ignore',
              LucideIcons.eyeOff,
              () => guard(() => update('status', 'ignored')),
            ),
          row(
            'delete',
            LucideIcons.trash2,
            () => guard(() => update('delete')),
            destructive: true,
          ),
        ],
      ),
    ];
  }

  void back() => guard(() async {
    screen = 'list';
    query = '';
    search.clear();
    await refresh();
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (screen != 'list')
          StudioSubPageBar(
            title: screen == 'new'
                ? t(source == null ? 'new' : 'forward')
                : '#${selected?['id'] ?? ''}',
            centered: false,
            onBack: busy ? null : back,
          ),
        if (busy && !confirming) const LinearProgressIndicator(),
        if (notice.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              t(notice),
              style: TextStyle(
                color: _successNotices.contains(notice)
                    ? tokens.primary
                    : tokens.destructive,
              ),
            ),
          ),
        ...switch (screen) {
          'new' => form(),
          'detail' => detail(),
          _ => list(),
        },
        const SizedBox(height: 24),
      ],
    );
  }
}
