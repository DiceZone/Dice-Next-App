import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'v2_ui.dart' show StudioDialog;
import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../utils/chat_image_io.dart';
import 'chat_emoji_picker.dart';

final _messageCode = RegExp(
  r'''\[(?:CQ:([a-zA-Z_]+)(?:,([^\]]*))?|img,([^\]]*)|图片?:([^\]]*))\]|<emoji:(\d+)>|<faceType\s*=\s*["']?1["']?\s*,[^<>]*?\bfaceId\s*=\s*["']?(\d+)["']?(?=\s*[,>])[^<>]*>''',
);

String? _qqStickerAsset(String? id) {
  if (id == null || !RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(id)) return null;
  final hash = id.toLowerCase();
  return 'https://gxh.vip.qq.com/club/item/parcel/item/${hash.substring(0, 2)}/$hash/raw300.gif';
}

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
      attributes[parameter.substring(0, split).trim()] = parameter.substring(
        split + 1,
      );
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
  if (path == '/api/resources/images/content' &&
      uri.queryParameters.containsKey('id')) {
    return Uri(
      path: path,
      queryParameters: {'id': uri.queryParameters['id']},
    ).toString();
  }
  if (path.startsWith('/data/chat/images/') ||
      path.startsWith('/data/images/cache/chat/') ||
      path.startsWith('/data/chat_images/')) {
    return '/api/chat/images/${path.split('/').last}';
  }
  if (path.startsWith('/data/images/')) {
    return Uri(
      path: '/api/resources/images/content',
      queryParameters: {'id': path.substring(1)},
    ).toString();
  }
  return null;
}

/// Resolves cached references against the connected core, including old URLs
/// recorded with a different local core address. Remote URLs receive no cookie.
String? chatImageSource(Iterable<String> references) {
  String? inline;
  String? remote;
  for (final value in references) {
    final reference = _unescapeCq(value.trim());
    if (reference.startsWith(chatImageBase64Prefix)) {
      inline ??= reference;
      continue;
    }
    final uri = Uri.tryParse(reference.replaceAll('\\', '/'));
    if (uri == null || uri.path.isEmpty || uri.path.endsWith('/')) continue;
    final cached = _cachedImagePath(uri);
    if (cached != null) return cached;
    if ((uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty) {
      remote ??= uri.toString();
    }
  }
  return inline ?? remote;
}

class ChatMessageContent extends StatelessWidget {
  const ChatMessageContent(
    this.text, {
    super.key,
    required this.style,
    this.onImageMenu,
    this.mentionName,
    this.compact = false,
  });

  final String text;
  final TextStyle style;
  final void Function(String source, Offset position)? onImageMenu;
  final String? Function(String id)? mentionName;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    var inline = <InlineSpan>[];
    var end = 0;
    void addText(String text) {
      if (text.isNotEmpty) {
        inline.add(TextSpan(text: _unescapeCq(text)));
      }
    }

    void flushText() {
      if (inline.isEmpty) return;
      final maxLines = compact ? 2 : null;
      final overflow = compact ? TextOverflow.ellipsis : null;
      final first = inline.first;
      children.add(
        inline.length == 1 && first is TextSpan && first.style == null
            ? Text(
                first.text ?? '',
                style: style,
                maxLines: maxLines,
                overflow: overflow,
              )
            : Text.rich(
                TextSpan(children: inline),
                style: style,
                maxLines: maxLines,
                overflow: overflow,
              ),
      );
      inline = [];
    }

    for (final match in _messageCode.allMatches(text)) {
      addText(text.substring(end, match.start));
      final attrs = _codeAttributes(match[2] ?? match[3]);
      final embeddedFace = match[5] ?? match[6];
      final type = match[1] ?? (embeddedFace == null ? 'image' : 'face');
      switch (type) {
        case 'image' || 'mface' || 'marketface' || 'bface':
          final label = context.tr('app_native.chat.preview_image');
          if (compact) {
            addText(label);
            break;
          }
          final source = chatImageSource([
            if (attrs['file'] case final String file) file,
            if (attrs['url'] case final String url) url,
            if (match[4] case final String image) image,
            if (type != 'image')
              if (_qqStickerAsset(attrs['emoji_id']) case final String sticker)
                sticker,
          ]);
          if (source == null) {
            final name = attrs['summary'] ?? attrs['name'] ?? '';
            addText(name.isEmpty ? label : _unescapeCq(name));
          } else {
            flushText();
            children.add(
              ChatImage(
                key: ValueKey((match.start, source)),
                source: source,
                label: label,
                style: style,
                onMenu: onImageMenu,
              ),
            );
          }
        case 'at':
          final id = attrs['qq'] ?? '';
          inline.add(
            TextSpan(
              text: '@${mentionName?.call(id) ?? id}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          );
        case 'face' || 'sface':
          final id = int.tryParse(
            embeddedFace ?? attrs['id'] ?? attrs['face_id'] ?? '',
          );
          inline.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: FutureBuilder(
                future: QqFace.catalog,
                initialData: QqFace.loadedCatalog,
                builder: (context, snapshot) {
                  final face = snapshot.data?[id];
                  return face == null
                      ? Text(
                          context.tr('app_native.chat.preview_face'),
                          style: style,
                        )
                      : SizedBox.square(
                          dimension: compact ? 19 : 25,
                          child: QqFaceImage(face, size: compact ? 19 : 25),
                        );
                },
              ),
            ),
          );
        case 'reply':
          addText(context.tr('common.quote'));
        case 'record':
          addText(context.tr('app_native.chat.preview_voice'));
        default:
          addText(context.tr('app_native.chat.preview_file'));
      }
      end = match.end;
    }
    addText(text.substring(end));
    flushText();
    if (children.isEmpty) return const SizedBox.shrink();
    if (compact) return children.single;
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

/// A picture in a message: a web address, or a path on the core.
class ChatImage extends StatefulWidget {
  const ChatImage({
    super.key,
    required this.source,
    required this.label,
    required this.style,
    this.onMenu,
  });

  final String source;
  final String label;
  final TextStyle style;
  final void Function(String source, Offset position)? onMenu;

  @override
  State<ChatImage> createState() => _ChatImageState();
}

class _ChatImageState extends State<ChatImage> {
  CoreApiClient? _api;
  String? _baseUrl;
  Future<Uint8List>? _bytes;

  @override
  void initState() {
    super.initState();
    if (widget.source.startsWith(chatImageBase64Prefix)) {
      _bytes = Future.sync(() => decodeInlineChatImage(widget.source));
    }
  }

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
    Widget fallback() => Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      heightFactor: 1,
      child: Text(widget.label, style: widget.style),
    );
    Widget image(ImageProvider provider) => MouseRegion(
      cursor: SystemMouseCursors.zoomIn,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (event.buttons == kSecondaryMouseButton) {
            widget.onMenu?.call(widget.source, event.position);
          }
        },
        child: GestureDetector(
          onTap: () => _preview(provider),
          onLongPressStart: widget.onMenu == null
              ? null
              : (event) => widget.onMenu!(widget.source, event.globalPosition),
          child: Image(
            image: provider,
            semanticLabel: widget.label,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => fallback(),
          ),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTokens.of(context).r(6)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: 32,
          minHeight: 32,
          maxWidth: 280,
          maxHeight: 240,
        ),
        child: _bytes != null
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

  Future<void> _preview(ImageProvider provider) => showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (dialogContext) => StudioDialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(14),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              maxScale: 8,
              child: Center(
                child: Image(image: provider, semanticLabel: widget.label),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            child: IconButton.filledTonal(
              tooltip: dialogContext.tr('common.close'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              icon: const Icon(LucideIcons.x),
            ),
          ),
        ],
      ),
    ),
  );
}
