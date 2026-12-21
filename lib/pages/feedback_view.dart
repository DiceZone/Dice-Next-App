import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/core_api_client.dart';
import '../api/feedback_client.dart';
import '../l10n/app_localizations.dart';
import '../platform/device_hardware.dart';
import '../platform/performance_sampler.dart';
import '../state/app_state.dart';
import '../update/app_updater.dart' show appVersion;
import '../utils/client_error_logs.dart';
import '../utils/hardware_fields.dart';
import '../utils/performance_report.dart';
import '../widgets/v2_ui.dart';

String redactFeedback(String text) => ClientErrorLogs.redactForFeedback(text)
    .replaceAll(RegExp(r'\b\d{5,16}\b'), '[ID]')
    .replaceAll(RegExp(r'\b(?:\d{1,3}\.){3}\d{1,3}\b'), '[IP]')
    .replaceAll(
      RegExp(r'(?:/Users/|/home/|[A-Za-z]:\\Users\\)[^/\\\s]+'),
      '[home]',
    )
    .replaceAll(RegExp(r'\b[A-Za-z0-9_-]{32,}\b'), '[redacted]');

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
      response = TextEditingController();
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
  Ticket? selected, source;
  bool get current => mounted && target == widget.api?.baseUrl;
  String t(String k) => context.tr('app_native.feedback.$k');
  @override
  void initState() {
    super.initState();
    if (widget.api == null) screen = 'new';
    unawaited(guard(refresh));
  }

  @override
  void dispose() {
    for (final c in [title, text, contact, response]) {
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
      final key = e is ApiException
          ? e.message
          : e is FormatException
          ? e.message
          : 'unavailable';
      notice =
          const [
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
          ].contains(key)
          ? key
          : 'unavailable';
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
    if (widget.api != null) {
      try {
        var page = 0;
        while (current) {
          final r = await core({'action': 'list', 'page': page++});
          next.addAll((r['items'] as List).cast<Ticket>());
          enabled = r['enabled'] == true;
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
      final personal = await direct.list();
      if (syncDirect) {
        for (final item in personal) {
          if (!current) return;
          try {
            final latest = await direct.send(
              {'action': 'get'},
              id: item['id'],
              markRead: false,
            );
            item.addAll(latest);
          } on FormatException catch (e) {
            notice = 'unavailable';
            if (e.message != 'missing') break;
          } catch (_) {
            notice = 'unavailable';
            break;
          }
        }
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

  Future<void> open(Ticket item) async {
    final id = item['id'] as String;
    final d = item['direct'] == true
        ? await direct.send({'action': 'get'}, id: id)
        : await core({'action': 'detail', 'id': id});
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

  Future<bool> confirm(Widget child, {bool remove = false}) async {
    if (!current) return false;
    setState(() => confirming = true);
    try {
      return await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(t(remove ? 'delete' : 'new')),
              content: SizedBox(
                width: 530,
                child: SingleChildScrollView(child: child),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(t('cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(t(remove ? 'confirm' : 'send')),
                ),
              ],
            ),
          ) ??
          false;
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
    if (!await confirm(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('privacy')),
              const Divider(),
              Text('${t(category)} · ${moduleLabel(module)}'),
              SelectableText(
                '${data['title']}\n${data['text']}\n${contact.text}',
              ),
              if (env)
                Text(
                  source == null
                      ? environment.values.join(' · ')
                      : coreEnvironment,
                ),
              for (final f in files) preview(f),
            ],
          ),
        ) ||
        !current) {
      return;
    }
    Ticket result;
    if (source != null) {
      result = await core({
        ...data,
        'action': 'forward',
        'id': source!['id'],
        'environment': env,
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
        !await confirm(Text(t('deleteHint')), remove: true)) {
      return;
    }
    if (!current) return;
    if (d['direct'] == true) {
      if (action == 'delete') {
        await direct.forget(id);
      } else {
        selected = await direct.send({
          ...payload,
          'nonce': feedbackRandom(12),
        }, id: id);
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
  }) => Padding(
    padding: const EdgeInsets.all(12),
    child: TextField(
      controller: c,
      minLines: lines,
      maxLines: lines == 1 ? 1 : 12,
      maxLength: length,
      enabled: !busy,
      onChanged: (_) => attemptId = null,
      decoration: InputDecoration(
        labelText: t(key),
        hintText: key == 'details' ? t('hint') : null,
        hintMaxLines: 4,
        border: const OutlineInputBorder(),
        alignLabelWithHint: true,
      ),
    ),
  );
  Widget choices(
    List<String> values,
    String active,
    ValueChanged<String> change, {
    bool modules = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: Wrap(
      spacing: 6,
      children: [
        for (final v in values)
          ChoiceChip(
            label: Text(modules ? moduleLabel(v) : t(v)),
            selected: v == active,
            showCheckmark: false,
            onSelected: busy
                ? null
                : (_) => setState(() {
                    attemptId = null;
                    change(v);
                  }),
          ),
      ],
    ),
  );
  List<Widget> form() => [
    StudioGroupedSection(
      title: t(source == null ? 'new' : 'forward'),
      footer: t(source == null ? 'direct' : 'forwardHint'),
      children: [
        choices(['bug', 'idea', 'other'], category, (v) => category = v),
        choices(
          ['app', 'web', 'core', 'adapter', 'other'],
          module,
          (v) => module = v,
          modules: true,
        ),
        field(title, 'subject'),
        field(text, 'details', lines: 5, length: 2000),
        field(contact, 'contact'),
      ],
    ),
    StudioGroupedSection(
      title: t('attachments'),
      footer: t('privacy'),
      children: [
        StudioGroupedRow(
          title: t('env'),
          leading: const Icon(LucideIcons.monitor, size: 19),
          trailing: Switch(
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
            trailing: IconButton(
              tooltip: t('remove'),
              icon: const Icon(LucideIcons.x, size: 18),
              onPressed: busy
                  ? null
                  : () => setState(() {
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
  String state(Ticket d) => t(
    ['failed', 'queued', 'unavailable'].contains(d['sync'])
        ? d['sync']
        : d['status'],
  );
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
              trailing: Switch(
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
      if (widget.api != null && !online && !busy) Text(t('offline')),
      if (records.isNotEmpty) ...[
        TextField(
          decoration: InputDecoration(
            hintText: t('search'),
            prefixIcon: const Icon(LucideIcons.search),
          ),
          onChanged: (s) => setState(() => query = s),
        ),
        choices(
          ['all', 'open', 'processing', 'closed', 'ignored'],
          filter,
          (v) => filter = v,
        ),
      ],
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
                if (items.isEmpty) StudioGroupedRow(title: t('empty')),
                for (final d in items)
                  StudioGroupedRow(
                    title: d['title'],
                    redDot: d['unread'] == true,
                    subtitle:
                        '#${d["id"]} · ${state(d)}\n${d["name"] ?? (d["direct"] == true ? "APP" : "WebUI")} · ${stamp(d["updated"])}',
                    subtitleMaxLines: 3,
                    showChevron: true,
                    onTap: busy ? null : () => guard(() => open(d)),
                    trailing: d['direct'] == true && d['sync'] == 'unavailable'
                        ? IconButton(
                            tooltip: t('delete'),
                            icon: const Icon(LucideIcons.trash2),
                            onPressed: busy
                                ? null
                                : () {
                                    selected = d;
                                    guard(() => update('delete'));
                                  },
                          )
                        : null,
                  ),
              ],
            );
          },
        ),
    ];
  }

  List<Widget> detail() {
    final d = selected!, local = (d['id'] as String).startsWith('M');
    final active = !['closed', 'ignored'].contains(d['status']);
    return [
      StudioGroupedSection(
        title: '#${d["id"]} · ${state(d)}',
        children: [
          StudioGroupedRow(
            title: d['title'],
            subtitle: local
                ? '${d["name"]} (${d["uid"]}) · ${d["platform"]} ${d["group"]}'
                : d['module']?.toString(),
          ),
          if (d['linked'] != null)
            StudioGroupedRow(title: t('team'), value: '#${d["linked"]}'),
          if ((d['version'] ?? '') != '')
            StudioGroupedRow(title: t('version'), value: d['version']),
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
                      '${t(m['role'])} · ${stamp(m['time'])}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    SelectableText(m['text']),
                  ],
                ),
              ),
            ),
          if (active) ...[
            field(response, 'reply', lines: 2, length: 2000),
            row('send', LucideIcons.send, () => guard(() => update('reply'))),
          ],
        ],
      ),
      StudioGroupedSection(
        children: [
          row('refresh', LucideIcons.refreshCw, () => guard(() => open(d))),
          if (d['sync'] == 'failed')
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
            row('close', LucideIcons.check, () => guard(() => update('close'))),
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

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (screen != 'list')
        Align(
          alignment: Alignment.centerLeft,
          child: V2Button(
            label: t(screen == 'new' && widget.api == null ? 'mine' : 'back'),
            icon: LucideIcons.arrowLeft,
            variant: V2ButtonVariant.ghost,
            onPressed: busy
                ? null
                : () => guard(() async {
                    screen = 'list';
                    query = '';
                    await refresh();
                  }),
          ),
        ),
      if (busy && !confirming) const LinearProgressIndicator(),
      if (notice.isNotEmpty)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            t(notice),
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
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
