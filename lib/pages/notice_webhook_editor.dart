import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import '../widgets/secret_text_field.dart';
import '../widgets/v2_ui.dart';
import 'extensions/template_variables.dart';
import 'notice_window_codec.dart';

const noticeWebhookVariables = [
  'message', 'title', 'time', 'level', 'level_name', 'event', 'origin', //
  'platform', 'adapter_id', 'account_id', 'group_id', 'group_name', //
  'user_id', 'user_name',
];

/// Request body the core sends for a type that has no saved template.
Map<String, dynamic> noticeWebhookPreset(String profile) => switch (profile) {
      'wecom' || 'dingtalk' => {
          'msgtype': 'text',
          'text': {'content': '{{message}}'},
        },
      'feishu' => {
          'msg_type': 'text',
          'content': {'text': '{{message}}'},
        },
      _ => {
          'ts': '{{time}}',
          'level': '{{level}}',
          'op': '{{event}}',
          'title': '{{title}}',
          'msg': '{{message}}',
          'origin': '{{origin}}',
        },
    };

bool _validTemplate(dynamic value, [int depth = 0]) {
  if (depth > 16) return false;
  if (value is Map) return value.values.every((v) => _validTemplate(v, depth + 1));
  if (value is List) return value.every((v) => _validTemplate(v, depth + 1));
  if (value is! String) return true;
  for (var at = value.indexOf('{{'); at >= 0;) {
    final end = value.indexOf('}}', at + 2);
    if (end < 0 || !noticeWebhookVariables.contains(value.substring(at + 2, end))) {
      return false;
    }
    at = value.indexOf('{{', end + 2);
  }
  return true;
}

/// The body template, or null when it is not one the core accepts.
Map<String, dynamic>? parseNoticeWebhookBody(String text) {
  try {
    final json = jsonDecode(text);
    if (json is Map<String, dynamic> &&
        utf8.encode(text).length <= 64 * 1024 &&
        _validTemplate(json)) {
      return json;
    }
  } catch (_) {}
  return null;
}

/// Request headers, or null when the core would refuse them.
Map<String, String>? parseNoticeWebhookHeaders(String text) {
  if (text.trim().isEmpty) return {};
  try {
    final json = jsonDecode(text);
    if (json is! Map || json.length > 32) return null;
    final out = <String, String>{};
    for (final MapEntry(:key, :value) in json.entries) {
      final name = '$key'.toLowerCase();
      if (!RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]{1,128}$").hasMatch('$key') ||
          value is! String ||
          value.length > 8192 ||
          value.contains(RegExp(r'[\x00-\x1f\x7f]')) ||
          const {'host', 'connection', 'content-length', 'transfer-encoding'}
              .contains(name) ||
          name.startsWith('proxy-')) {
        return null;
      }
      out['$key'] = value;
    }
    return out;
  } catch (_) {
    return null;
  }
}

bool validNoticeWebhookUrl(String url) {
  final uri = Uri.tryParse(url);
  return uri != null &&
      const {'http', 'https'}.contains(uri.scheme) &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      !url.contains(RegExp(r'[\s<>"{}#\\]'));
}

dynamic renderNoticeWebhook(dynamic value, Map<String, dynamic> variables) {
  if (value is Map) {
    return {
      for (final e in value.entries) e.key: renderNoticeWebhook(e.value, variables),
    };
  }
  if (value is List) {
    return [for (final v in value) renderNoticeWebhook(v, variables)];
  }
  if (value is! String) return value;
  final exact = RegExp(r'^\{\{([a-z_]+)\}\}$').firstMatch(value);
  if (exact != null) return variables[exact.group(1)] ?? '';
  return value.replaceAllMapped(
    RegExp(r'\{\{([a-z_]+)\}\}'),
    (m) => '${variables[m.group(1)] ?? ''}',
  );
}

/// Unsaved webhook settings of one notice window.
class NoticeWebhookDraft {
  NoticeWebhookDraft(Map<dynamic, dynamic> channel)
      : _original = noticeDeepCopyMap(channel['kind'] == 'webhook' ? channel : const {}) {
    profile = '${_original['profile'] ?? 'generic'}';
    method = '${_original['method'] ?? 'POST'}';
    url.text = '${_original['url'] ?? ''}';
    secret.text = '${_original['sign_secret'] ?? ''}';
    body.text = _pretty(_original['body_template'] ?? noticeWebhookPreset(profile));
    final saved = _original['headers'];
    headers.text = saved is Map && saved.isNotEmpty ? _pretty(saved) : '';
  }

  static String _pretty(dynamic json) =>
      const JsonEncoder.withIndent('  ').convert(json);

  final Map<String, dynamic> _original;
  late String profile;
  late String method;
  final url = TextEditingController();
  final secret = ObscuringTextEditingController();
  final body = TextEditingController();
  final headers = TextEditingController();

  bool get signed => profile == 'dingtalk' || profile == 'feishu';

  /// A type change restores that type's request, as in the WebUI.
  void selectProfile(String value) {
    profile = value;
    method = 'POST';
    secret.clear();
    headers.clear();
    body.text = _pretty(noticeWebhookPreset(value));
  }

  /// The channel to save, or the `notice_manager` key of what is wrong.
  ({Map<String, dynamic>? channel, String? error}) build() {
    final address = url.text.trim();
    if (!validNoticeWebhookUrl(address)) {
      return (channel: null, error: 'invalid_webhook');
    }
    final template = parseNoticeWebhookBody(body.text);
    if (template == null) return (channel: null, error: 'invalid_body');
    final head = parseNoticeWebhookHeaders(headers.text);
    if (head == null) return (channel: null, error: 'invalid_headers');
    final preset = jsonEncode(noticeWebhookPreset(profile));
    final channel = {
      ..._original,
      'kind': 'webhook',
      'url': address,
      'profile': profile,
      'method': method,
      'headers': head,
    }
      ..remove('body_template')
      ..remove('sign_secret');
    if (profile == 'custom' || jsonEncode(template) != preset) {
      channel['body_template'] = template;
    }
    if (signed && secret.text.trim().isNotEmpty) {
      channel['sign_secret'] = secret.text.trim();
    }
    return (channel: channel, error: null);
  }

  void dispose() {
    url.dispose();
    secret.dispose();
    body.dispose();
    headers.dispose();
  }
}

class NoticeWebhookEditor extends StatefulWidget {
  const NoticeWebhookEditor({super.key, required this.draft});

  final NoticeWebhookDraft draft;

  @override
  State<NoticeWebhookEditor> createState() => _NoticeWebhookEditorState();
}

class _NoticeWebhookEditorState extends State<NoticeWebhookEditor> {
  bool _preview = false;

  String _nm(String key) => context.tr('notice_manager.$key');

  Map<String, String> _variables() => {
        for (final name in noticeWebhookVariables)
          '{{$name}}': context.tr(
            'visual_editor.variables.${name == 'time' ? 'noticeTime' : name}',
          ),
      };

  String _rendered() {
    final template = parseNoticeWebhookBody(widget.draft.body.text);
    if (template == null) return _nm('invalid_body');
    return const JsonEncoder.withIndent('  ').convert(
      renderNoticeWebhook(template, {
        'message': context.tr('noticeset.ev_test'),
        'title': context.tr('noticeset.ev_test'),
        'time': '2026-10-25 04:00:00',
        'level': 2,
        'level_name': context.tr('noticeset.area_2'),
        'event': 'test',
        'origin': 'onebot_v11:10000',
        'platform': 'onebot_v11',
        'adapter_id': 'demo-adapter',
        'account_id': '10001',
        'group_id': '10000',
        'group_name': 'DiceNext',
        'user_id': '10002',
        'user_name': context.tr('ruleed.test_nick'),
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final draft = widget.draft;
    final mono = TextStyle(
      fontSize: 12.5,
      fontFamily: 'monospace',
      height: 1.45,
      color: tokens.foreground,
    );
    final hint = TextStyle(
      fontSize: 12,
      height: 1.45,
      color: tokens.mutedForeground,
    );
    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 6),
          child: Text(
            text,
            style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label(_nm('provider')),
        V2Select<String>(
          key: const ValueKey('notice-webhook-profile'),
          value: draft.profile,
          options: [
            for (final p in const [
              'generic', 'wecom', 'dingtalk', 'feishu', 'custom', //
            ])
              V2SelectOption(value: p, label: _nm(p)),
          ],
          onChanged: (v) => setState(() => draft.selectProfile(v)),
        ),
        label('Webhook URL'),
        TextField(
          key: const ValueKey('notice-webhook-url'),
          controller: draft.url,
          decoration: const InputDecoration(
            hintText: 'https://example.com/webhook',
          ),
        ),
        if (draft.signed) ...[
          label(_nm('secret')),
          SecretTextField(
            key: const ValueKey('notice-webhook-secret'),
            controller: draft.secret,
          ),
          const SizedBox(height: 4),
          Text(_nm('signing_help'), style: hint),
        ],
        const SizedBox(height: 18),
        Text(
          _nm('advanced'),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: tokens.foreground,
          ),
        ),
        const SizedBox(height: 4),
        Text(_nm('advanced_help'), style: hint),
        label(_nm('method')),
        V2Select<String>(
          key: const ValueKey('notice-webhook-method'),
          value: draft.method,
          options: const [
            V2SelectOption(value: 'POST', label: 'POST'),
            V2SelectOption(value: 'PUT', label: 'PUT'),
            V2SelectOption(value: 'PATCH', label: 'PATCH'),
          ],
          onChanged: (v) => setState(() => draft.method = v),
        ),
        label(_nm('body')),
        TextField(
          key: const ValueKey('notice-webhook-body'),
          controller: draft.body,
          minLines: 5,
          maxLines: 12,
          style: mono,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: InsertVariableButton(
            controller: draft.body,
            options: _variables,
            onChanged: () => setState(() {}),
          ),
        ),
        label(_nm('headers')),
        TextField(
          key: const ValueKey('notice-webhook-headers'),
          controller: draft.headers,
          minLines: 2,
          maxLines: 8,
          style: mono,
          decoration: const InputDecoration(hintText: '{}'),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: V2Button(
            variant: V2ButtonVariant.ghost,
            size: V2ButtonSize.sm,
            label: _nm('request_preview'),
            onPressed: () => setState(() => _preview = !_preview),
          ),
        ),
        if (_preview)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(tokens.radiusLg),
              border: Border.all(color: tokens.hairline),
            ),
            child: SelectableText(_rendered(), style: mono),
          ),
      ],
    );
  }
}
