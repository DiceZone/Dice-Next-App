import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tray_manager/tray_manager.dart';

import 'core_discovery.dart';

/// Windows desktop shell: the tray icon, closing to the tray, and the core
/// that ships next to the App in `core\`.
///
/// The Windows runner starts that core before Dart runs, keeps it in a job
/// object and stops it when the App quits (see `windows/runner/core_host.cpp`).
class DesktopShell {
  DesktopShell._();

  static final DesktopShell instance = DesktopShell._();

  static const MethodChannel _channel = MethodChannel('dicenext/desktop');

  /// Off under `flutter test`, which has no Windows runner to answer.
  static bool get supported =>
      !kIsWeb &&
      Platform.isWindows &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  TrayIcon? _tray;
  Menu? _menu;
  MenuItem? _showItem;
  MenuItem? _webItem;
  MenuItem? _quitItem;
  String Function() _webUrl = () => CoreDiscovery.defaultCoreUrl;

  /// Inspects the Windows bundled core host (whether bundled, whether the
  /// core process is currently alive, and its root directory).
  Future<({bool bundled, bool running, String? root})?> coreInfo() async {
    if (!supported) return null;
    try {
      final info = await _channel.invokeMapMethod<String, Object?>('coreInfo');
      if (info == null) return null;
      final root = info['root'];
      return (
        bundled: info['bundled'] == true,
        running: info['running'] == true,
        root: root is String && root.isNotEmpty ? root : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// Stops any lingering bundled core instance and launches a fresh one in
  /// the Windows runner's job object without closing the App.
  Future<bool> restartBundledCore() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('restartCore') == true;
    } catch (_) {
      return false;
    }
  }

  /// Directory of the bundled core, or null when this App ships without one.
  Future<String?> bundledCoreRoot() async {
    final info = await coreInfo();
    if (info == null || !info.bundled) return null;
    return info.root;
  }

  /// Waits for the bundled core to write its address (`core\.panel-url`).
  Future<String?> waitForBundledCoreUrl({
    Duration timeout = const Duration(seconds: 20),
    Duration pollInterval = const Duration(milliseconds: 250),
  }) async {
    final root = await bundledCoreRoot();
    if (root == null) return null;
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final url = await CoreDiscovery.readPanelUrlFile(root);
      if (url != null) return url;
      await Future<void>.delayed(pollInterval);
    }
    return null;
  }

  /// Creates the tray icon. Once it exists the close button hides the window
  /// instead of quitting; quitting moves to the tray menu.
  Future<void> initTray({required String Function() webUrl}) async {
    if (!supported || _tray != null) return;
    _webUrl = webUrl;
    try {
      final tray = TrayIcon.create();
      final menu = Menu.create();
      final show = MenuItem.createWithLabelAndType('Dice!Next', MenuItemType.normal);
      final web = MenuItem.createWithLabelAndType('Web', MenuItemType.normal);
      final quit = MenuItem.createWithLabelAndType('Quit', MenuItemType.normal);
      if (tray == null || menu == null || show == null || web == null || quit == null) {
        return;
      }
      show.addListener((event) {
        if (event is MenuItemClickedEvent) unawaited(showWindow());
      });
      web.addListener((event) {
        if (event is MenuItemClickedEvent) {
          unawaited(CoreDiscovery.openInExternalBrowser(_webUrl()));
        }
      });
      quit.addListener((event) {
        if (event is MenuItemClickedEvent) unawaited(quitApp());
      });
      menu.addItem(show);
      menu.addItem(web);
      menu.addSeparator();
      menu.addItem(quit);

      tray.icon = ImageAsset.fromAsset('assets/tray/app_icon.ico');
      tray.setTooltip('Dice!Next');
      tray.setContextMenu(menu);
      tray.setContextMenuTrigger(ContextMenuTrigger.rightClicked);
      tray.addListener((event) {
        if (event is TrayIconClickedEvent || event is TrayIconDoubleClickedEvent) {
          unawaited(showWindow());
        }
      });
      if (!tray.setVisible(true)) {
        tray.dispose();
        return;
      }
      _tray = tray;
      _menu = menu;
      _showItem = show;
      _webItem = web;
      _quitItem = quit;
      await _channel.invokeMethod<void>('setCloseToTray', true);
    } catch (e) {
      debugPrint('Tray icon unavailable: $e');
    }
  }

  /// Menu labels in the current language; cheap to call on every build.
  void updateLabels({
    required String show,
    required String web,
    required String quit,
  }) {
    if (_tray == null) return;
    if (_showItem?.label != show) _showItem?.label = show;
    if (_webItem?.label != web) _webItem?.label = web;
    if (_quitItem?.label != quit) _quitItem?.label = quit;
  }

  Future<void> showWindow() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('show');
    } catch (_) {}
  }

  /// Removes the tray icon and closes the App; the runner then stops the
  /// bundled core.
  Future<void> quitApp() async {
    _tray?.setVisible(false);
    _tray?.dispose();
    _menu?.dispose();
    _tray = null;
    try {
      await _channel.invokeMethod<void>('quit');
    } catch (_) {
      exit(0);
    }
  }
}
