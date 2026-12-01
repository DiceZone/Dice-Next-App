import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/v2_ui.dart';

class PickedLocalFile {
  const PickedLocalFile({
    required this.name,
    required this.path,
    required this.bytes,
  });

  final String name;
  final String path;
  final Uint8List bytes;
}

/// Pure-Dart cross-platform file picker helper.
/// Uses native macOS file chooser when available (falling back to a spacious
/// path-input dialog on other platforms or when declined) so every upload flow
/// works reliably across desktop & mobile without adding fragile native plugins.
Future<PickedLocalFile?> pickLocalFile(
  BuildContext context, {
  required String title,
  String? description,
  List<String> extensions = const [],
}) async {
  String? selectedPath;

  if (Platform.isMacOS && !Platform.environment.containsKey('FLUTTER_TEST')) {
    try {
      final typeClause = extensions.isEmpty
          ? ''
          : ' of type {${extensions.map((e) => '"${e.replaceAll('.', '')}"').join(', ')}}';
      final res = await Process.run('osascript', [
        '-e',
        'POSIX path of (choose file with prompt "${title.replaceAll('"', '\\"')}"$typeClause)',
      ]);
      if (res.exitCode == 0) {
        final out = (res.stdout as String).trim();
        if (out.isNotEmpty) selectedPath = out;
      } else {
        // User clicked Cancel in native picker.
        return null;
      }
    } catch (_) {
      // Fall back to path dialog below.
    }
  }

  if (selectedPath == null) {
    if (!context.mounted) return null;
    final extHint = extensions.isEmpty
        ? '/path/to/file'
        : '/path/to/file.${extensions.first.replaceAll('.', '')}';
    final vals = await showStudioFormDialog(
      context,
      title: title,
      description: description ?? '请输入本机文件的完整路径进行导入或上传。',
      fields: [
        StudioFormFieldSpec(
          key: 'path',
          label: '本地文件路径',
          hintText: extHint,
          monospace: true,
          autofocus: true,
        ),
      ],
      cancelLabel: '取消',
      confirmLabel: '读取文件',
      validator: (v) {
        final p = (v['path'] ?? '').trim();
        if (p.isEmpty) return '请输入文件路径';
        if (!File(p).existsSync()) return '文件不存在：$p';
        return null;
      },
    );
    if (vals == null) return null;
    selectedPath = vals['path']!.trim();
  }

  final file = File(selectedPath);
  if (!file.existsSync()) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('找不到文件：$selectedPath')),
      );
    }
    return null;
  }
  final bytes = await file.readAsBytes();
  final name = selectedPath.split(Platform.pathSeparator).last;
  return PickedLocalFile(name: name, path: selectedPath, bytes: bytes);
}

/// Saves downloaded bytes cleanly into `~/Downloads` (or temp dir fallback)
/// and notifies the user with a one-tap copy-path action.
Future<String?> saveDownloadedBytes(
  BuildContext context, {
  required String filename,
  required List<int> bytes,
}) async {
  try {
    final safeName = filename.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    Directory dir;
    if (home != null && Directory('$home${Platform.pathSeparator}Downloads').existsSync()) {
      dir = Directory('$home${Platform.pathSeparator}Downloads');
    } else {
      dir = Directory.systemTemp;
    }
    var outFile = File('${dir.path}${Platform.pathSeparator}$safeName');
    if (outFile.existsSync()) {
      final dot = safeName.lastIndexOf('.');
      final stem = dot > 0 ? safeName.substring(0, dot) : safeName;
      final ext = dot > 0 ? safeName.substring(dot) : '';
      final ts = DateTime.now().millisecondsSinceEpoch;
      outFile = File('${dir.path}${Platform.pathSeparator}${stem}_$ts$ext');
    }
    await outFile.writeAsBytes(bytes, flush: true);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已保存到：${outFile.path}'),
          action: SnackBarAction(
            label: '复制路径',
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: outFile.path)),
          ),
        ),
      );
    }
    return outFile.path;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('保存文件失败：$e')),
      );
    }
    return null;
  }
}

String formatByteSize(num? bytes) {
  if (bytes == null || bytes < 0) return '0 B';
  final b = bytes.toDouble();
  if (b < 1024) return '${b.toInt()} B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  if (b < 1024 * 1024 * 1024) {
    return '${(b / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
  return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
