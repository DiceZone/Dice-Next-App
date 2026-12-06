import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Shares Flutter's decoded images between the picker and chat messages.
class QqFaceImageProvider extends ImageProvider<QqFaceImageProvider> {
  const QqFaceImageProvider(this.url);

  static final _cache = QqFaceCache();
  final String url;

  /// QQ Official can send the first frame as an ordinary PNG attachment.
  Future<Uint8List> loadPng() async {
    final codec = await _cache.load(
      Uri.parse(url),
      ui.instantiateImageCodecWithSize,
    );
    try {
      final frame = await codec.getNextFrame();
      try {
        final data = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (data == null) throw const FormatException('PNG');
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  @override
  Future<QqFaceImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    QqFaceImageProvider key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _load(key, decode), scale: 1);

  Future<ui.Codec> _load(
    QqFaceImageProvider key,
    ImageDecoderCallback decode,
  ) async {
    try {
      return await _cache.load(Uri.parse(key.url), decode);
    } catch (_) {
      // A later visit can retry after a failed download.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is QqFaceImageProvider && other.url == url;

  @override
  int get hashCode => Object.hash(QqFaceImageProvider, url);
}

class QqFaceCache {
  QqFaceCache({
    this._cacheRoot = getApplicationCacheDirectory,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final Future<Directory> Function() _cacheRoot;
  final http.Client _client;
  Future<Directory?>? _directory;

  Future<Directory?> _openDirectory() async {
    try {
      final root = await _cacheRoot();
      return await Directory('${root.path}/qq-faces-v1')
          .create(recursive: true);
    } catch (_) {
      // An unavailable disk cache must not prevent the face from displaying.
      return null;
    }
  }

  Future<ui.Codec> load(Uri url, ImageDecoderCallback decode) async {
    final directory = await (_directory ??= _openDirectory());
    final name = base64Url.encode(utf8.encode(url.toString()));
    final file = directory == null ? null : File('${directory.path}/$name');
    if (file != null) {
      try {
        return await decode(await ui.ImmutableBuffer.fromFilePath(file.path));
      } on Exception {
        // Missing or corrupt entries can be replaced by a successful download.
      }
    }

    final response = await _client
        .get(url)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != HttpStatus.ok) {
      throw NetworkImageLoadException(
        statusCode: response.statusCode,
        uri: url,
      );
    }
    final bytes = response.bodyBytes;
    final codec = await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    if (file != null) {
      final nonce = DateTime.now().microsecondsSinceEpoch;
      final temporary = File('${file.path}.$pid.$nonce.tmp');
      try {
        await temporary.writeAsBytes(bytes);
        await temporary.rename(file.path);
      } on FileSystemException {
        _directory = null;
        try {
          await temporary.delete();
        } on FileSystemException {
          // The image still has a valid in-memory codec.
        }
      }
    }
    return codec;
  }
}
