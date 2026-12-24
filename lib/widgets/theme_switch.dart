import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../state/app_state.dart';

/// 皮肤只提供一种明暗时，说明为什么不能切换；没有固定明暗时返回 null。
String? lockedThemeNote(BuildContext context, AppState app) => switch (app.skin?.lockedMode) {
      ThemeMode.light => context.tr('skin.only_light'),
      ThemeMode.dark => context.tr('skin.only_dark'),
      _ => null,
    };

/// 切换明暗；皮肤固定了明暗时显示原因。
Future<void> switchThemeMode(BuildContext context, AppState app) async {
  final note = lockedThemeNote(context, app);
  if (note == null) return app.cycleThemeMode(MediaQuery.platformBrightnessOf(context));
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(note), duration: const Duration(seconds: 4)));
}
