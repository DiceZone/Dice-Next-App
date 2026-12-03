import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const windowsSettingsChannel = MethodChannel('zone.dice.dicenext/windows_settings');
const windowsSettingsArgument = '--settings-window';

bool get supportsWindowsSettingsWindow =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
