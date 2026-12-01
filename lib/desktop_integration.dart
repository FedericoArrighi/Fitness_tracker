import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'db.dart';

/// Windows: the close button only hides the window. The app keeps running
/// with an icon in the tray (the hidden icons next to the clock). Click the
/// icon to open the window again; right-click it for "Open" and "Quit".
///
/// If the tray cannot be set up, nothing changes: the close button then
/// closes the app as usual.
class DesktopIntegration with TrayListener, WindowListener {
  static final DesktopIntegration _instance = DesktopIntegration._();
  DesktopIntegration._();
  static bool _ready = false;

  /// True when the tray icon was set up (so the switch in Data can be shown).
  static bool get available => _ready;

  static bool get minimizeToTray =>
      AppDb.instance.getSetting('tray_on_close') != '0';

  static ServerSocket? _lock;
  static const _port = 48271;
  static const _hello = 'macro_tracker';

  /// Only one copy of the app may run, because two copies would open the same
  /// database. A second start asks the first one to show its window and
  /// returns false (the caller then quits). Only in the finished (release)
  /// program, so that `flutter run` always starts.
  static Future<bool> claimSingleInstance() async {
    if (!Platform.isWindows || !kReleaseMode) return true;
    try {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, _port);
      _lock = server;
      server.listen((client) async {
        try {
          client.write(_hello);
          await client.flush();
          await client.close();
        } catch (_) {}
        try {
          await _show();
        } catch (_) {}
      });
      return true;
    } on SocketException {
      // the port is taken: by our own app (then it answers) or by something else
      try {
        final socket = await Socket.connect(InternetAddress.loopbackIPv4, _port,
            timeout: const Duration(seconds: 2));
        final answer = await utf8
            .decodeStream(socket)
            .timeout(const Duration(seconds: 2), onTimeout: () => '');
        socket.destroy();
        return !answer.contains(_hello);
      } catch (_) {
        return true;
      }
    } catch (_) {
      return true;
    }
  }

  /// Called once at the start of the app.
  static Future<void> init() async {
    if (!Platform.isWindows || _ready) return;
    try {
      await windowManager.ensureInitialized();
      await trayManager.setIcon('assets/tray_icon.ico');
      await trayManager.setToolTip('Macro Tracker');
      await trayManager.setContextMenu(Menu(items: [
        MenuItem(key: 'show', label: 'Open Macro Tracker'),
        MenuItem.separator(),
        MenuItem(key: 'quit', label: 'Quit'),
      ]));
      windowManager.addListener(_instance);
      trayManager.addListener(_instance);
      _ready = true;
      // only now the close button is taken over, after everything worked
      await windowManager.setPreventClose(minimizeToTray);
    } catch (e) {
      debugPrint('The tray icon is not available: $e');
    }
  }

  /// The switch in Data: closing hides the window (true) or quits (false).
  static Future<void> setMinimizeToTray(bool on) async {
    AppDb.instance.setSetting('tray_on_close', on ? '1' : '0');
    if (!_ready) return;
    await windowManager.setPreventClose(on);
  }

  static Future<void> _show() async {
    await windowManager.show();
    await windowManager.focus();
  }

  static Future<void> _quit() async {
    try {
      await _lock?.close();
    } catch (_) {}
    try {
      await trayManager.destroy();
    } catch (_) {}
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  @override
  void onWindowClose() async {
    // only reported while the close button is taken over
    await windowManager.hide();
  }

  @override
  void onTrayIconMouseDown() {
    _show();
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'show') _show();
    if (menuItem.key == 'quit') _quit();
  }
}
