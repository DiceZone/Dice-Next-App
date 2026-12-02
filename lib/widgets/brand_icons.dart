import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../l10n/app_localizations.dart';

String normalizePlatformKey(String? raw) {
  final value = (raw ?? '').trim().toLowerCase();
  return switch (value) {
    'qq' || 'onebot' || 'onebot11' || 'onebot-v11' => 'onebot_v11',
    'qqofficial' || 'qq-official' => 'qq_official',
    _ => value,
  };
}

String platformDisplayName(String? raw) {
  return switch (normalizePlatformKey(raw)) {
    'onebot_v11' => 'QQ / OneBot',
    'milky' => 'Milky',
    'qq_official' => appTr('app_native.ui.brand_icons.s001'),
    'discord' => 'Discord',
    'kook' => 'KOOK',
    'openopq' => appTr('app_native.ui.brand_icons.s002'),
    _ => (raw != null && raw.isNotEmpty) ? raw : appTr('app_native.ui.brand_icons.s003'),
  };
}

/// Official handcrafted platform SVGs synced from `Dice-Next-WebUI/public/platform-icons/`.
class PlatformSvgIcon extends StatelessWidget {
  const PlatformSvgIcon({
    super.key,
    required this.platform,
    this.size = 16,
  });

  final String? platform;
  final double size;

  static const Map<String, String> _assetMap = {
    'onebot_v11': 'assets/svg/platform-icons/onebot.svg',
    'openopq': 'assets/svg/platform-icons/onebot.svg',
    'milky': 'assets/svg/platform-icons/milky.svg',
    'qq_official': 'assets/svg/platform-icons/qq-official.svg',
    'discord': 'assets/svg/platform-icons/discord.svg',
    'kook': 'assets/svg/platform-icons/kook.svg',
  };

  @override
  Widget build(BuildContext context) {
    final key = normalizePlatformKey(platform);
    final asset = _assetMap[key];
    if (asset == null) {
      return Icon(
        LucideIcons.plugZap,
        size: size,
        color: AppTokens.of(context).mutedForeground,
      );
    }
    return SvgPicture.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }
}

/// Official handcrafted OS logos synced from `Dice-Next-WebUI/public/os/`.
class OsSvgIcon extends StatelessWidget {
  const OsSvgIcon({
    super.key,
    required this.osId,
    this.size = 16,
  });

  final String? osId;
  final double size;

  static const Set<String> _knownOs = {
    'android',
    'centos',
    'debian',
    'macos',
    'rocky',
    'server',
    'ubuntu',
    'windows',
  };

  @override
  Widget build(BuildContext context) {
    final normalized = (osId ?? '').trim().toLowerCase();
    final id = _knownOs.contains(normalized) ? normalized : 'server';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = AppTokens.of(context);
    final monochrome = id == 'macos' || id == 'server';

    return SvgPicture.asset(
      'assets/svg/os/$id.svg',
      width: size,
      height: size,
      fit: BoxFit.contain,
      colorFilter: monochrome
          ? ColorFilter.mode(
              isDark ? tokens.foreground.withValues(alpha: 0.82) : const Color(0xFF5A5D6A),
              BlendMode.srcIn,
            )
          : null,
    );
  }
}

/// Official handcrafted theme mode SVGs synced from `Dice-Next-WebUI/public/theme-icons/`.
class ThemeSvgIcon extends StatelessWidget {
  const ThemeSvgIcon({
    super.key,
    required this.mode,
    this.size = 16,
    this.color,
  });

  final ThemeMode mode;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    final suffix = isDark ? '-white' : '';
    final asset = 'assets/svg/theme-icons/$base$suffix.svg';

    return SvgPicture.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      colorFilter: color != null
          ? ColorFilter.mode(color!, BlendMode.srcIn)
          : null,
    );
  }
}

/// Official DiceZone account SVG synced from `Dice-Next-WebUI/public/icons/dicezone-account.svg`.
class DiceZoneAccountSvg extends StatelessWidget {
  const DiceZoneAccountSvg({super.key, this.size = 18});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/svg/icons/dicezone-account.svg',
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }
}
