import 'package:flutter/services.dart';

import '../utils/platform_caps.dart';

/// The launcher icons the user can pick. The ids are permanent: each is the
/// saved setting, the Android alias (`.LauncherIcon_<id>`; the default icon
/// is `.MainActivity`, the launcher entry's old name), the iOS icon set
/// (`AppIcon-<id>`), the macOS Dock image (`DockIcon-<id>`) and the preview
/// asset (`assets/app_icons/<id>.png`). Built by `tool/icons/themes.py`.
const appIconIds = <String>[
  defaultAppIcon,
  'disco',
  'melting',
  'midnight',
  'winter',
  'summer',
  'breaking_news',
  'pastel',
  'retro_8bit',
];

const defaultAppIcon = 'default';

/// Switches the launcher icon through the `io.devopen.dondurma/app_icon`
/// channel: iOS alternate icons, Android launcher aliases (switched by
/// `AppActivity`), and on macOS the Dock icon of the running app only.
class AppIconService {
  AppIconService();

  static final instance = AppIconService();

  static const _channel = MethodChannel('io.devopen.dondurma/app_icon');

  /// Whether the picker is offered: Android, macOS, and iOS devices that
  /// allow alternate icons. Windows, Linux and web keep one icon.
  Future<bool> isSupported() async {
    if (PlatformCaps.isAndroid || PlatformCaps.isMacOS) return true;
    if (!PlatformCaps.isIOS) return false;
    try {
      return await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Shows the icon [id]. Android only records it and swaps the launcher
  /// entry when the app leaves the screen, since disabling the entry that
  /// started the task would end it. Throws [PlatformException] or
  /// [MissingPluginException] when the platform refuses.
  Future<void> setIcon(String id) =>
      _channel.invokeMethod<void>('setIcon', {'id': id, 'ids': appIconIds});

  /// The icon the system shows now on Android and iOS; null on other
  /// platforms, when unknown, or on an error.
  Future<String?> currentIcon() async {
    if (!PlatformCaps.isAndroid && !PlatformCaps.isIOS) return null;
    try {
      final id = await _channel.invokeMethod<String>('currentIcon', {
        'ids': appIconIds,
      });
      return appIconIds.contains(id) ? id : null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
