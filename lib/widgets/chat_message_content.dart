import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';

final _messageCode = RegExp(
  r'\[(?:CQ:([a-zA-Z_]+)(?:,([^\]]*))?|img,([^\]]*)|图片?:([^\]]*))\]',
);

String _unescapeCq(String text) => text
    .replaceAll('&#91;', '[')
    .replaceAll('&#93;', ']')
    .replaceAll('&#44;', ',')
    .replaceAll('&amp;', '&');

Map<String, String> _codeAttributes(String? data) {
  final attributes = <String, String>{};
  for (final parameter in (data ?? '').split(',')) {
    final split = parameter.indexOf('=');
    if (split > 0) {
      attributes[parameter.substring(0, split).trim()] =
          parameter.substring(split + 1);
    }
  }
  return attributes;
}

/// Extracts the native reference from the display text stored by the core.
({String id, String body})? splitChatReply(String text) {
  for (final code in _messageCode.allMatches(text)) {
    if (code[1] != 'reply') continue;
    final id = _unescapeCq(_codeAttributes(code[2])['id']?.trim() ?? '');
    if (id.isEmpty) continue;
    return (
      id: id,
      body: '${text.substring(0, code.start)}${text.substring(code.end)}'
          .trim(),
    );
  }
  return null;
}

String? _cachedImagePath(Uri uri) {
  final path = uri.path.startsWith('/') ? uri.path : '/${uri.path}';
  if (path.startsWith('/api/chat/images/') || path.startsWith('/api/assets/')) {
    return path;
  }
  if (path.startsWith('/data/chat/images/') ||
      path.startsWith('/data/images/cache/chat/') ||
      path.startsWith('/data/chat_images/')) {
    return '/api/chat/images/${path.split('/').last}';
  }
  return null;
}

/// Resolves cached references against the connected core, including old URLs
/// recorded with a different local core address. Remote URLs receive no cookie.
String? chatImageSource(Iterable<String> references) {
  String? remote;
  for (final value in references) {
    final uri = Uri.tryParse(_unescapeCq(value.trim()).replaceAll('\\', '/'));
    if (uri == null || uri.path.isEmpty || uri.path.endsWith('/')) continue;
    final cached = _cachedImagePath(uri);
    if (cached != null) return cached;
    if ((uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty) {
      remote ??= uri.toString();
    }
  }
  return remote;
}

class ChatMessageContent extends StatelessWidget {
  const ChatMessageContent(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    var end = 0;
    void addText(String text) {
      if (text.isNotEmpty) {
        children.add(Text(_unescapeCq(text), style: style));
      }
    }

    for (final match in _messageCode.allMatches(text)) {
      addText(text.substring(end, match.start));
      final attrs = _codeAttributes(match[2] ?? match[3]);
      switch (match[1] ?? 'image') {
        case 'image' || 'mface':
          final label = context.tr('app_native.chat.preview_image');
          final source = chatImageSource([
            if (attrs['file'] case final String file) file,
            if (attrs['url'] case final String url) url,
            if (match[4] case final String image) image,
          ]);
          children.add(
            source == null
                ? Text(label, style: style)
                : _ChatImage(
                    key: ValueKey((match.start, source)),
                    source: source,
                    label: label,
                    style: style,
                  ),
          );
        case 'at':
          addText('@${attrs['qq'] ?? ''}');
        case 'face':
          addText(context.tr('app_native.chat.preview_face'));
        case 'reply':
          addText(context.tr('app_native.chat.message_quote'));
        case 'record':
          addText(context.tr('app_native.chat.preview_voice'));
        default:
          addText(context.tr('app_native.chat.preview_file'));
      }
      end = match.end;
    }
    addText(text.substring(end));
    if (children.isEmpty) return const SizedBox.shrink();
    // Reuse paragraph rendering during scroll while preserving text selection.
    return SelectionArea(
      contextMenuBuilder: (_, _) => const SizedBox.shrink(),
      child: children.length == 1
          ? children.single
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: children,
            ),
    );
  }
}

class _ChatImage extends StatefulWidget {
  const _ChatImage({
    super.key,
    required this.source,
    required this.label,
    required this.style,
  });

  final String source;
  final String label;
  final TextStyle style;

  @override
  State<_ChatImage> createState() => _ChatImageState();
}

class _ChatImageState extends State<_ChatImage> {
  CoreApiClient? _api;
  String? _baseUrl;
  Future<Uint8List>? _bytes;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.source.startsWith('/')) return;
    final app = context.watch<AppState>();
    if (_api == app.api && _baseUrl == app.coreUrl) return;
    _api = app.api;
    _baseUrl = app.coreUrl;
    _bytes = app.api.getBytes(widget.source);
  }

  @override
  Widget build(BuildContext context) {
    Widget fallback() => Text(widget.label, style: widget.style);
    Widget image(ImageProvider provider) => Image(
      image: provider,
      semanticLabel: widget.label,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => fallback(),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280, maxHeight: 240),
        child: widget.source.startsWith('/')
            ? FutureBuilder<Uint8List>(
                future: _bytes,
                builder: (context, snapshot) => snapshot.hasData
                    ? image(MemoryImage(snapshot.data!))
                    : fallback(),
              )
            : image(NetworkImage(widget.source)),
      ),
    );
  }
}
