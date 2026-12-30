import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tray_manager/tray_manager.dart';

/// Desktop shell: the tray icon and closing to the tray, on Windows also the
/// local cores: the one that ships next to the App in `core\` and those the
/// user added in `cores\`.
///
/// The Windows runner starts the first one before Dart runs, keeps each core in
/// a job object and stops them when the App quits (see
/// `windows/runner/core_host.cpp`).
class DesktopShell {
  DesktopShell._();

  static final DesktopShell instance = DesktopShell._();

  static const MethodChannel _channel = MethodChannel('dicenext/desktop');

  /// Off under `flutter test`, which has no Windows runner to answer.
  static bool get supported =>
      !kIsWeb &&
      Platform.isWindows &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  /// Where the window can be closed to the tray, the menu bar on macOS.
  static bool get traySupported =>
      !kIsWeb &&
      (Platform.isWindows || Platform.isMacOS || Platform.isLinux) &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  /// The channel of the main window.
  static final MethodChannel _window = Platform.isMacOS
      ? const MethodChannel('zone.dice.dicenext/macos_windows')
      : Platform.isLinux
          ? const MethodChannel('zone.dice.dicenext/linux_windows')
          : _channel;

  TrayIcon? _tray;
  Menu? _menu;
  List<MenuItem> _menuItems = const [];
  MenuItem? _autostartItem;
  bool _autostartShown = false;
  TrayLabels? _labels;
  TrayActions? _actions;

  /// Inspects a core in the Windows runner: whether this App contains one,
  /// whether the process of core [id] is alive, and its directory.
  Future<({bool bundled, bool running, String? root})?> coreInfo(
      [String id = 'main']) async {
    if (!supported) return null;
    try {
      final info = await _channel
          .invokeMapMethod<String, Object?>('coreInfo', {'id': id});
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

  /// Runs `startCore`, `stopCore` or `restartCore` for core [id] in [root]
  /// without closing the App. Completes once the runner has done it.
  Future<bool> controlCore(String method, String id, String root) async {
    if (!supported) return false;
    try {
      return await _channel
              .invokeMethod<bool>(method, {'id': id, 'root': root}) ==
          true;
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

  /// Whether the App starts with Windows; null where it cannot.
  Future<bool?> startsWithWindows() async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<bool>('startsWithWindows');
    } catch (_) {
      return null;
    }
  }

  Future<bool> setStartsWithWindows(bool enabled) async {
    if (!supported) return false;
    var done = false;
    try {
      done = await _channel
              .invokeMethod<bool>('setStartsWithWindows', enabled) ==
          true;
    } catch (_) {}
    await _refreshAutostartItem();
    return done;
  }

  /// Creates the tray icon. Once it exists the close button hides the window
  /// instead of quitting; quitting moves to the tray menu.
  Future<void> initTray(TrayActions actions) async {
    if (!traySupported || _tray != null) return;
    _actions = actions;
    try {
      final tray = TrayManager.instance.isSupported() ? TrayIcon.create() : null;
      if (tray != null) {
        tray.icon = ImageAsset.fromAsset(Platform.isWindows
            ? 'assets/tray/app_icon.ico'
            : 'assets/tray/tray_icon.png');
        tray.setTooltip('Dice!Next');
        // A menu bar icon opens its menu; elsewhere a click opens the window.
        // Opening the menu from Dart would block the App until it closes.
        tray.setContextMenuTrigger(Platform.isMacOS
            ? ContextMenuTrigger.clicked
            : ContextMenuTrigger.rightClicked);
        tray.addListener((event) {
          if (Platform.isMacOS) {
            // The trigger covers one mouse button only.
            if (event is TrayIconRightClickedEvent) unawaited(_openMenu());
            return;
          }
          if (event is TrayIconClickedEvent ||
              event is TrayIconDoubleClickedEvent) {
            unawaited(showWindow());
          }
        });
        if (tray.setVisible(true)) {
          _tray = tray;
          _buildMenu();
        } else {
          tray.dispose();
        }
      }
    } catch (e) {
      debugPrint('Tray icon unavailable: $e');
    }
    try {
      await _window.invokeMethod<void>('setCloseToTray', _tray != null);
    } catch (_) {}
  }

  /// Has the macOS runner open the menu, which does not block the App.
  Future<void> _openMenu() async {
    final (tray, menu) = (_tray, _menu);
    if (tray == null || menu == null) return;
    try {
      await _window.invokeMethod<void>('openTrayMenu',
          [tray.nativeObject.address, menu.nativeObject.address]);
    } catch (_) {}
  }

  /// The menu in the current language; cheap to call on every build.
  void updateTray(TrayLabels labels) {
    if (_labels == labels) return;
    _labels = labels;
    _buildMenu();
  }

  void _buildMenu() {
    final tray = _tray;
    final labels = _labels;
    final actions = _actions;
    if (tray == null || labels == null || actions == null) return;
    final menu = Menu.create();
    if (menu == null) return;
    final items = <MenuItem>[];
    MenuItem? add(String label, void Function() onClick,
        [MenuItemType type = MenuItemType.normal]) {
      final item = MenuItem.createWithLabelAndType(label, type);
      if (item == null) return null;
      item.addListener((event) {
        if (event is MenuItemClickedEvent) onClick();
      });
      menu.addItem(item);
      items.add(item);
      return item;
    }

    add(labels.show, () => unawaited(showWindow()));
    add(labels.web, actions.openWeb);
    MenuItem? autostart;
    if (labels.localCore) {
      add(labels.folder, actions.openFolder);
      if (Platform.isWindows) {
        autostart = add(
            labels.autostart,
            () => unawaited(setStartsWithWindows(!_autostartShown)),
            MenuItemType.checkbox);
        // The entry may have been changed from a core's web panel.
        menu.addListener((event) {
          if (event is MenuOpenedEvent) unawaited(_refreshAutostartItem());
        });
      }
    }
    menu.addSeparator();
    add(labels.quit, () => unawaited(actions.quit()));
    tray.setContextMenu(menu);
    final (oldMenu, oldItems) = (_menu, _menuItems);
    _menu = menu;
    _menuItems = items;
    _autostartItem = autostart;
    if (autostart != null) unawaited(_refreshAutostartItem());
    for (final item in oldItems) {
      item.dispose();
    }
    oldMenu?.dispose();
  }

  Future<void> _refreshAutostartItem() async {
    final enabled = await startsWithWindows() ?? false;
    _autostartShown = enabled;
    _autostartItem?.state =
        enabled ? MenuItemState.checked : MenuItemState.unchecked;
  }

  Future<void> showWindow() async {
    if (!traySupported) return;
    try {
      await _window.invokeMethod<void>('show');
    } catch (_) {}
  }

  /// Removes the tray icon, so that the window closes for good.
  void removeTray() {
    _tray?.setVisible(false);
    _tray?.dispose();
    _menu?.dispose();
    _tray = null;
    _menu = null;
    _menuItems = const [];
    _autostartItem = null;
  }

  /// Closes the Windows App; the runner then stops the bundled cores.
  Future<void> quitApp() async {
    removeTray();
    try {
      await _channel.invokeMethod<void>('quit');
    } catch (_) {
      exit(0);
    }
  }
}

/// What the tray menu does.
class TrayActions {
  const TrayActions({
    required this.openWeb,
    required this.openFolder,
    required this.quit,
  });

  final void Function() openWeb;
  final void Function() openFolder;
  final Future<void> Function() quit;
}

/// The texts of the tray menu. The entries about local cores are left out
/// unless there is a [localCore].
typedef TrayLabels = ({
  String show,
  String web,
  String folder,
  String autostart,
  String quit,
  bool localCore,
});
