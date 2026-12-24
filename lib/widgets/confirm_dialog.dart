import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../skin/skin_theme.dart';
import '../theme/app_tokens.dart';
import 'v2_ui.dart';

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmLabel,
  String? cancelLabel,
  bool destructive = false,
  // Optional detail below the message, e.g. what is about to be sent.
  Widget? content,
  double maxWidth = 380,
}) async {
  final tokens = AppTokens.of(context);
  final l10n = AppLocalizations.of(context);
  final res = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (ctx) => StudioDialog(
      backgroundColor: tokens.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radius2Xl),
        side: BorderSide(color: tokens.hairline),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth,
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.foreground,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: SkinDialogBody(
                  margin: const EdgeInsets.only(top: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        message,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.5,
                          color: tokens.mutedForeground,
                        ),
                      ),
                      if (content != null) ...[
                        const SizedBox(height: 12),
                        Flexible(child: SingleChildScrollView(child: content)),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.md,
                    label: cancelLabel ?? l10n.t('common.cancel'),
                    onPressed: () => Navigator.of(ctx).pop(false),
                  ),
                  const SizedBox(width: 8),
                  V2Button(
                    variant: destructive
                        ? V2ButtonVariant.destructive
                        : V2ButtonVariant.primary,
                    size: V2ButtonSize.md,
                    label: confirmLabel ?? l10n.t('common.ok'),
                    onPressed: () => Navigator.of(ctx).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return res == true;
}

/// Asks before an action that cannot be undone. The confirm button uses the
/// destructive style so it reads as dangerous. Returns true only on confirm.
Future<bool> showDestructiveConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) =>
    showConfirmDialog(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      destructive: true,
    );
