import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import '../utils/chat_image_io.dart';
import '../utils/local_file_io.dart';
import '../utils/qq_face_cache.dart';

class QqFace {
  const QqFace(this.id, this.name, this.superFace, this.asset);

  final int id;
  final String name;
  final bool superFace;
  final String asset;

  String get code => '[CQ:face,id=$id]';
  String get url => 'https://koishi.js.org/QFace/$asset';

  static Map<int, QqFace>? _loadedCatalog;
  static Future<Map<int, QqFace>>? _catalogRequest;
  static Map<int, QqFace>? get loadedCatalog => _loadedCatalog;

  /// The index contains OneBot-compatible numeric IDs from QFace's QQNT list.
  static Future<Map<int, QqFace>> get catalog => _catalogRequest ??=
      rootBundle.loadString('assets/qq-faces.json').then((json) {
        return _loadedCatalog = Map.unmodifiable({
          for (final row in jsonDecode(json) as List<dynamic>)
            row[0] as int: QqFace(
              row[0] as int,
              row[1] as String,
              row[2] as bool,
              row[3] as String,
            ),
        });
      });
}

class QqFaceImage extends StatelessWidget {
  const QqFaceImage(this.face, {super.key, this.size = 28});

  final QqFace face;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: Text(face.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    return face.asset.isEmpty
        ? fallback
        : Image(
            image: QqFaceImageProvider(face.url),
            width: size,
            height: size,
            fit: BoxFit.contain,
            semanticLabel: face.name,
            errorBuilder: (_, _, _) => fallback,
          );
  }
}

class ChatEmojiPicker extends StatefulWidget {
  const ChatEmojiPicker({
    super.key,
    required this.qq,
    required this.unicode,
    required this.recent,
    required this.allowImages,
    this.initialPosition,
  });

  final bool qq;
  final List<(String, String)> unicode;
  final List<int> recent;
  final bool allowImages;
  final Offset? initialPosition;

  @override
  State<ChatEmojiPicker> createState() => _ChatEmojiPickerState();
}

class _ChatEmojiPickerState extends State<ChatEmojiPicker> {
  Future<List<File>>? _stickers;
  bool _custom = false;
  bool _searching = false;
  String _query = '';

  Widget _tile(String name, Widget child, VoidCallback onTap) => Tooltip(
    message: name,
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Center(child: child),
    ),
  );

  SliverGrid _grid(List<Widget> tiles) => SliverGrid(
    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 42,
      mainAxisExtent: 36,
    ),
    delegate: SliverChildListDelegate(tiles),
  );

  Widget _heading(String key) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 5),
      child: Text(
        context.tr('app_native.chat.$key'),
        style: TextStyle(
          fontSize: 12,
          color: AppTokens.of(context).mutedForeground,
        ),
      ),
    ),
  );

  Widget _face(QqFace face) => _tile(
    face.name,
    QqFaceImage(face),
    () => Navigator.of(context).pop(face),
  );

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final size = MediaQuery.sizeOf(context);
    final width = (size.width - 24).clamp(0.0, 446.0);
    final height = (size.height - 44).clamp(0.0, 355.0);
    final anchor = widget.initialPosition;
    return SafeArea(
      child: Stack(
        children: [
          Positioned(
            left: anchor == null
                ? (size.width - width) / 2
                : anchor.dx.clamp(8.0, size.width - width - 8),
            top: anchor == null
                ? (size.height - height) / 2
                : (anchor.dy - height - 10).clamp(
                    8.0,
                    size.height - height - 8,
                  ),
            child: Material(
              elevation: 10,
              color: tokens.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: tokens.hairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: width,
                height: height,
                child: Column(
                  children: [
                    if (_searching && !_custom)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                        child: TextField(
                          autofocus: true,
                          onChanged: (value) => setState(
                            () => _query = value.trim().toLowerCase(),
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: const Icon(
                              LucideIcons.search,
                              size: 16,
                            ),
                            hintText: context.tr(
                              'app_native.chat.emoji_search',
                            ),
                          ),
                        ),
                      ),
                    Expanded(child: _custom ? _buildCustom() : _buildFaces()),
                    Divider(height: 1, color: tokens.hairline),
                    Row(
                      children: [
                        IconButton(
                          tooltip: context.tr('app_native.chat.emoji_search'),
                          onPressed: () => setState(() {
                            _custom = false;
                            _searching = !_searching;
                            if (!_searching) _query = '';
                          }),
                          icon: const Icon(LucideIcons.search, size: 20),
                        ),
                        IconButton(
                          tooltip: context.tr('app_native.ui.chat.s071'),
                          isSelected: !_custom,
                          onPressed: () => setState(() => _custom = false),
                          icon: const Icon(LucideIcons.smile, size: 20),
                        ),
                        IconButton(
                          tooltip: context.tr(
                            'app_native.chat.custom_stickers',
                          ),
                          isSelected: _custom,
                          onPressed: () => setState(() {
                            _custom = true;
                            _stickers = listChatStickers();
                          }),
                          icon: const Icon(LucideIcons.heart, size: 20),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          tooltip: context.tr('common.close'),
                          icon: const Icon(LucideIcons.x, size: 18),
                        ),
                      ],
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

  Widget _buildFaces() {
    if (!widget.qq) {
      return CustomScrollView(
        slivers: [
          _grid([
            for (final (emoji, name) in widget.unicode)
              if (_query.isEmpty ||
                  name.toLowerCase().contains(_query) ||
                  emoji.contains(_query))
                _tile(
                  name,
                  Text(emoji, style: const TextStyle(fontSize: 23)),
                  () => Navigator.of(context).pop(emoji),
                ),
          ]),
        ],
      );
    }
    return FutureBuilder(
      future: QqFace.catalog,
      initialData: QqFace.loadedCatalog,
      builder: (context, snapshot) {
        final catalog = snapshot.data;
        if (catalog == null) {
          return Center(
            child: snapshot.hasError
                ? Text(context.tr('common.operation_fail'))
                : const CircularProgressIndicator(),
          );
        }
        final faces = catalog.values.where(
          (face) =>
              _query.isEmpty ||
              face.name.toLowerCase().contains(_query) ||
              '${face.id}' == _query,
        );
        return CustomScrollView(
          slivers: [
            if (_query.isEmpty && widget.recent.any(catalog.containsKey)) ...[
              _heading('recent_emoji'),
              _grid([
                for (final id in widget.recent)
                  if (catalog[id] case final QqFace face) _face(face),
              ]),
            ],
            if (faces.any((face) => face.superFace)) ...[
              _heading('super_emoji'),
              _grid([
                for (final face in faces)
                  if (face.superFace) _face(face),
              ]),
            ],
            if (faces.any((face) => !face.superFace)) ...[
              _heading('classic_emoji'),
              _grid([
                for (final face in faces)
                  if (!face.superFace) _face(face),
              ]),
            ],
          ],
        );
      },
    );
  }

  Widget _buildCustom() => FutureBuilder(
    future: _stickers,
    builder: (context, snapshot) => CustomScrollView(
      slivers: [
        _heading('custom_stickers'),
        _grid([
          _tile(
            context.tr('app_native.chat.add_sticker'),
            const Icon(LucideIcons.plus, size: 20),
            () async {
              final picked = await pickLocalFile(
                context,
                title: context.tr('app_native.chat.add_sticker'),
                extensions: const ['png', 'jpg', 'jpeg', 'gif', 'webp'],
              );
              if (picked == null || !context.mounted) return;
              try {
                await addChatSticker((
                  bytes: picked.bytes,
                  extension: chatImageExtension(picked.bytes),
                ));
                if (mounted) setState(() => _stickers = listChatStickers());
              } catch (error) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '${context.tr('common.operation_fail')} · $error',
                      ),
                    ),
                  );
                }
              }
            },
          ),
          for (final file in snapshot.data ?? const <File>[])
            _tile(
              context.tr('app_native.chat.custom_stickers'),
              Image.file(
                file,
                width: 32,
                height: 32,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Icon(LucideIcons.imageOff, size: 18),
              ),
              () async {
                if (!widget.allowImages) return;
                try {
                  final bytes = await file.readAsBytes();
                  if (context.mounted) {
                    Navigator.of(
                      context,
                    ).pop((bytes: bytes, extension: chatImageExtension(bytes)));
                  }
                } on FileSystemException {
                  if (mounted) setState(() => _stickers = listChatStickers());
                }
              },
            ),
        ]),
      ],
    ),
  );
}
