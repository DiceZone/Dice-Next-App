import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../platform/desktop_windows.dart';

import '../widgets/v2_ui.dart';
import '../l10n/app_localizations.dart';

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

/// Shows [dir] in the desktop's file manager.
Future<void> openLocalFolder(String dir) async {
  if (Platform.isWindows) {
    await Process.start('explorer.exe', [dir]);
  } else if (Platform.isMacOS) {
    await Process.start('open', [dir]);
  } else if (Platform.isLinux) {
    await Process.start('xdg-open', [dir]);
  }
}

/// Opens the system file chooser (file_selector). Only when the plugin is not
/// available falls back to the macOS AppleScript chooser and then to typing a
/// path, so uploads keep working everywhere.
Future<PickedLocalFile?> pickLocalFile(
  BuildContext context, {
  required String title,
  String? description,
  List<String> extensions = const [],
}) async {
  final file = await pickLocalSourceFile(
    context, title: title, description: description, extensions: extensions,
  );
  if (file == null) return null;
  return PickedLocalFile(name: file.name, path: file.path, bytes: await file.readAsBytes());
}

/// Let large-file uploads read the selected file in bounded chunks.
Future<XFile?> pickLocalSourceFile(
  BuildContext context, {
  required String title,
  String? description,
  List<String> extensions = const [],
}) async {
  String? selectedPath;

  if (!Platform.environment.containsKey('FLUTTER_TEST')) {
    try {
      final fileExtensions = [for (final e in extensions) e.replaceAll('.', '')];
      final group = XTypeGroup(
        label: title,
        extensions: fileExtensions,
        // iOS rejects extension-only groups before showing the document picker.
        uniformTypeIdentifiers: fileExtensions.length == 1 && fileExtensions.single == 'zip'
            ? const ['public.zip-archive']
            : null,
      );
      final windows = Platform.isWindows ? context.read<DesktopWindows?>() : null;
      final viewId = View.maybeOf(context)?.viewId;
      final XFile? file;
      if (windows != null && viewId != null && windows.settingsViewId == viewId) {
        final path = await windows.pickSettingsFile(
          viewId: viewId,
          title: title,
          extensions: fileExtensions,
        );
        file = path == null ? null : XFile(path);
      } else {
        file = await openFile(
          acceptedTypeGroups: extensions.isEmpty ? const [] : [group],
        );
      }
      return file;
    } catch (_) {
      // Plugin unavailable on this platform: use the fallbacks below.
    }
  }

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
      description: description ?? appTr('app_native.ui.local_file_io.s001'),
      fields: [
        StudioFormFieldSpec(
          key: 'path',
          label: appTr('app_native.ui.local_file_io.s002'),
          hintText: extHint,
          monospace: true,
          autofocus: true,
        ),
      ],
      cancelLabel: appTr('common.cancel'),
      confirmLabel: appTr('app_native.ui.local_file_io.s004'),
      validator: (v) {
        final p = (v['path'] ?? '').trim();
        if (p.isEmpty) return appTr('app_native.ui.local_file_io.s005');
        if (!File(p).existsSync()) return appTr('app_native.ui.local_file_io.s006', {'p0': p});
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
        SnackBar(content: Text(appTr('app_native.ui.local_file_io.s007', {'p0': selectedPath}))),
      );
    }
    return null;
  }
  return XFile(selectedPath);
}

/// Asks where to save with the system Save dialog, then writes the bytes.
/// Where the platform has no Save dialog (Android) it writes to Downloads,
/// or the temp folder, as before. Returns the path, or null if cancelled.
Future<String?> saveDownloadedBytes(
  BuildContext context, {
  required String filename,
  required List<int> bytes,
  Future<String?> Function(String filename)? choosePath,
}) async {
  try {
    final safeName = filename.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
    if (choosePath != null ||
        (!Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST'))) {
      final dot = safeName.lastIndexOf('.');
      final ext = dot > 0 ? safeName.substring(dot + 1) : '';
      final path = choosePath != null
          ? await choosePath(safeName)
          : (await getSaveLocation(
              suggestedName: safeName,
              acceptedTypeGroups: ext.isEmpty
                  ? const []
                  : [XTypeGroup(label: ext.toUpperCase(), extensions: [ext])],
            ))?.path;
      if (path == null) return null; // cancelled
      await File(path).writeAsBytes(bytes, flush: true);
      if (context.mounted) _showSavedNotice(context, path);
      return path;
    }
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
    if (context.mounted) _showSavedNotice(context, outFile.path);
    return outFile.path;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(appTr('app_native.ui.local_file_io.s010', {'p0': '$e'}))),
      );
    }
    return null;
  }
}

/// "Saved to …" with a copy-path button. Action SnackBars stay on screen until
/// dismissed by default, so this one is told to close by itself.
void _showSavedNotice(BuildContext context, String path) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(appTr('app_native.ui.local_file_io.s008', {'p0': path})),
      persist: false,
      duration: const Duration(seconds: 4),
      action: SnackBarAction(
        label: appTr('common.copy_path'),
        onPressed: () => Clipboard.setData(ClipboardData(text: path)),
      ),
    ),
  );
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
