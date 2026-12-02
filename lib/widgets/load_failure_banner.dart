import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import '../utils/load_tracker.dart';
import 'v2_ui.dart';

/// Shown above a settings form when part of it could not be read. The affected
/// rows still display placeholders, but saving them is refused by
/// [refuseUnreadSave] until a retry succeeds.
class LoadFailureBanner extends StatelessWidget {
  const LoadFailureBanner({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: tokens.destructive.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(tokens.r(12)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.circleAlert, size: 18, color: tokens.destructive),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              l10n.t('app_native.load_guard.banner'),
              style: TextStyle(fontSize: 13, color: tokens.foreground),
            ),
          ),
          const SizedBox(width: 8),
          V2Button(
            size: V2ButtonSize.sm,
            variant: V2ButtonVariant.outline,
            icon: LucideIcons.refreshCw,
            label: l10n.t('common.retry'),
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

/// Returns true and tells the user when [source] was never read, so the caller
/// must not save: the form would write placeholders over the real setting.
bool refuseUnreadSave(BuildContext context, LoadTracker loads, String source) {
  if (!loads.failed(source)) return false;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(AppLocalizations.of(context).t('app_native.load_guard.blocked')),
      duration: const Duration(seconds: 3),
    ),
  );
  return true;
}
