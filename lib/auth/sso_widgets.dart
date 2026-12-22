import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';

/// Icon of a sign-in provider. DiceZone uses the bundled mark; uploaded icons
/// are served by the core.
class SsoProviderLogo extends StatelessWidget {
  const SsoProviderLogo({
    super.key,
    required this.kind,
    required this.logo,
    this.size = 18,
  });

  final String kind;
  final String logo;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (kind == 'bdc') {
      return SvgPicture.asset(
        'assets/svg/dicezone-account.svg',
        width: size,
        height: size,
      );
    }
    final fallback = Icon(
      LucideIcons.logIn,
      size: size,
      color: AppTokens.of(context).mutedForeground,
    );
    if (logo.isEmpty) return fallback;
    return Image.network(
      logo.startsWith('/') ? '${context.read<AppState>().api.baseUrl}$logo' : logo,
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

/// Shown while the browser has the word: what to do there, and a way out.
class SsoWaiting extends StatelessWidget {
  const SsoWaiting({super.key, required this.onCancel});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Row(
      children: [
        SizedBox(
          width: 15,
          height: 15,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: tokens.primary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            context.tr('app_native.sso.waiting'),
            style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
          ),
        ),
        TextButton(
          onPressed: onCancel,
          child: Text(context.tr('common.cancel')),
        ),
      ],
    );
  }
}
