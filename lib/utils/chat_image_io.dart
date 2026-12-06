import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:xue_hua_navite_clipboard/xue_hua_navite_clipboard.dart';

import '../api/core_api_client.dart';
import '../platform/android_bridge.dart';

const _maxImageSize = 20 * 1024 * 1024;
const chatImageBase64Prefix = 'base64://';

typedef ChatAttachment = ({Uint8List bytes, String extension});

XTypeGroup _imageTypes(String label) => XTypeGroup(
  label: label,
  extensions: const ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'],
  mimeTypes: const ['image/png', 'image/jpeg', 'image/gif', 'image/webp', 'image/bmp'],
  uniformTypeIdentifiers: const [
    'public.png', 'public.jpeg', 'com.compuserve.gif', 'org.webmproject.webp', 'com.microsoft.bmp',
  ],
);

Future<ChatAttachment?> pickChatImage(String label) async {
  final file = await openFile(acceptedTypeGroups: [_imageTypes(label)]);
  return file == null ? null : _readChatImage(file);
}

Future<List<ChatAttachment>> pickChatImages(String label, {required int limit, bool camera = false}) async {
  if (AndroidBridge.isAndroid) {
    final paths = await AndroidBridge.pickChatPhotos(camera: camera, limit: limit);
    try {
      return [for (final path in paths) await _readChatImage(XFile(path))];
    } finally {
      for (final path in paths) {
        try {
          await File(path).delete();
        } on FileSystemException {
          // The system may already have cleared the temporary cache.
        }
      }
    }
  }
  final files = await openFiles(acceptedTypeGroups: [_imageTypes(label)]);
  if (files.length > limit) throw FormatException('$limit images');
  return [for (final file in files) await _readChatImage(file)];
}

Future<ChatAttachment> _readChatImage(XFile file) async {
  if (await file.length() > _maxImageSize) throw const FormatException('20 MB');
  final bytes = await file.readAsBytes();
  if (bytes.length > _maxImageSize) throw const FormatException('20 MB');
  final extension = _recognizeImageExtension(bytes);
  if (extension == null) {
    throw const FormatException('PNG, JPEG, GIF, WebP, BMP');
  }
  return (bytes: bytes, extension: extension);
}

Future<ChatAttachment?> readClipboardImage() async {
  final bytes = await XueHuaNaviteClipboard.instance.readImage();
  if (bytes == null || bytes.isEmpty) return null;
  if (bytes.length > _maxImageSize) throw const FormatException('20 MB');
  return (bytes: bytes, extension: chatImageExtension(bytes));
}

String chatImageExtension(Uint8List bytes) =>
    _recognizeImageExtension(bytes) ?? 'png';

String? _recognizeImageExtension(Uint8List bytes) {
  if (bytes.length < 12) return null;
  if (bytes[0] == 0xff && bytes[1] == 0xd8) return 'jpg';
  final header = String.fromCharCodes(bytes.take(12));
  if (header.startsWith('\u0089PNG\r\n\u001a\n')) return 'png';
  if (header.startsWith('GIF87a') || header.startsWith('GIF89a')) return 'gif';
  if (header.startsWith('RIFF') && header.endsWith('WEBP')) return 'webp';
  if (header.startsWith('BM')) return 'bmp';
  return null;
}

Uint8List decodeInlineChatImage(String source) {
  final offset = chatImageBase64Prefix.length;
  const maxEncodedSize = ((_maxImageSize + 2) ~/ 3) * 4;
  if (source.length - offset > maxEncodedSize) {
    throw const FormatException('20 MB');
  }
  final bytes = base64.decode(source.substring(offset));
  if (bytes.isEmpty || bytes.length > _maxImageSize) {
    throw const FormatException('Invalid image size');
  }
  return bytes;
}

Future<ChatAttachment> loadChatImage(CoreApiClient api, String source) async {
  final Uint8List bytes;
  if (source.startsWith(chatImageBase64Prefix)) {
    bytes = decodeInlineChatImage(source);
  } else if (source.startsWith('/')) {
    bytes = await api.getBytes(source);
  } else {
    final response = await http
        .get(Uri.parse(source))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    bytes = response.bodyBytes;
  }
  if (bytes.isEmpty || bytes.length > _maxImageSize) {
    throw const FormatException('20 MB');
  }
  return (bytes: bytes, extension: chatImageExtension(bytes));
}

Future<void> copyChatImage(ChatAttachment image) async {
  final mime = image.extension == 'jpg'
      ? 'image/jpeg'
      : 'image/${image.extension}';
  final copied = await XueHuaNaviteClipboard.instance.writeImage(
    image.bytes,
    mimeType: mime,
  );
  if (!copied) throw UnsupportedError('Image clipboard');
}

Future<Directory> _stickerDirectory() async {
  final root = await getApplicationSupportDirectory();
  return Directory('${root.path}/chat-stickers').create(recursive: true);
}

Future<List<File>> listChatStickers() async {
  final dir = await _stickerDirectory();
  final files = await dir
      .list(followLinks: false)
      .where((entry) => entry is File)
      .cast<File>()
      .toList();
  files.sort((a, b) => b.path.compareTo(a.path));
  return files;
}

Future<void> addChatSticker(ChatAttachment image) async {
  if (image.bytes.isEmpty || image.bytes.length > _maxImageSize) {
    throw const FormatException('20 MB');
  }
  final dir = await _stickerDirectory();
  final file = File(
    '${dir.path}/${DateTime.now().microsecondsSinceEpoch}.${image.extension}',
  );
  await file.writeAsBytes(image.bytes, flush: true);
}

Future<String> cacheChatImage(ChatAttachment image) async {
  final root = await getApplicationCacheDirectory();
  final directory = await Directory('${root.path}/chat-images')
      .create(recursive: true);
  final file = File(
    '${directory.path}/DiceNext-${DateTime.now().microsecondsSinceEpoch}.${image.extension}',
  );
  await file.writeAsBytes(image.bytes, flush: true);
  return file.path;
}

Future<String> uploadChatImage(CoreApiClient api, ChatAttachment image) async {
  final name =
      'chat-${DateTime.now().microsecondsSinceEpoch}.${image.extension}';
  final query = Uri(queryParameters: {'directory': 'shared', 'filename': name})
      .query;
  final response = await api.postBytes(
    '/api/resources/images/upload?$query',
    image.bytes,
    contentType: 'application/octet-stream',
    timeout: const Duration(seconds: 60),
  );
  if (response is! Map ||
      response['code'] is! String ||
      (response['code'] as String).isEmpty) {
    throw const FormatException('Missing image reference');
  }
  return response['code'] as String;
}

Future<void> openChatImageFolder(String imagePath) async {
  final dir = File(imagePath).parent.absolute.path;
  if (Platform.isWindows) {
    await Process.start('explorer.exe', [dir]);
  } else if (Platform.isMacOS) {
    await Process.start('open', [dir]);
  } else if (Platform.isLinux) {
    await Process.start('xdg-open', [dir]);
  }
}
