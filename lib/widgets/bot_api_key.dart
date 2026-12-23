import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import 'v2_ui.dart';

class BotApiKeyHelp extends StatelessWidget {
  const BotApiKeyHelp({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final title = context.tr('adapters.heart_api_key');
    final description = context.tr('adapters.heart_api_key_desc');
    return IconButton(
      key: const ValueKey('bot-api-key-help'),
      tooltip: description,
      icon: const Icon(LucideIcons.circleHelp),
      iconSize: 16,
      color: tokens.mutedForeground,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (dialog) => StudioAlertDialog(
          backgroundColor: tokens.card,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.r(16)),
          ),
          scrollable: true,
          title: Row(
            children: [
              Icon(LucideIcons.circleHelp, size: 19, color: tokens.primary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(title, style: const TextStyle(fontSize: 16)),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Text(
              '$description\n\n${dialog.tr('cloud.key_warning')}',
              style: TextStyle(
                fontSize: 14,
                height: 1.55,
                color: tokens.foreground,
              ),
            ),
          ),
          actions: [
            V2Button(
              label: dialog.tr('common.close'),
              onPressed: () => Navigator.of(dialog).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

class BotApiKeyLink extends StatelessWidget {
  /// Small button placed under a key field.
  const BotApiKeyLink({super.key}) : row = false;

  /// Full-width external-link row for a grouped card.
  const BotApiKeyLink.row({super.key}) : row = true;

  final bool row;

  static final _url = Uri.parse('https://account.dice.zone/dashboard/bindings');

  Future<void> _open(BuildContext context) async {
    try {
      if (await launchUrl(_url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The device may not have a browser registered.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.tr('app_native.ui.adapters.link_failed')),
        action: SnackBarAction(
          label: context.tr('common.copy'),
          onPressed: () =>
              Clipboard.setData(ClipboardData(text: _url.toString())),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => row
      ? StudioGroupedRow(
          title: context.tr('adapters.heart_api_key_link'),
          trailingIcon: LucideIcons.externalLink,
          onTap: () => _open(context),
        )
      : Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: V2Button(
        size: V2ButtonSize.sm,
        variant: V2ButtonVariant.outline,
        label: context.tr('adapters.heart_api_key_link'),
        trailingIcon: LucideIcons.externalLink,
        onPressed: () => _open(context),
      ),
    ),
  );
}
