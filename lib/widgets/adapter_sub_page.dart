import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import 'studio_drilldown.dart';
import 'v2_ui.dart';

Future<T?> pushAdapterPage<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return Navigator.of(context).push<T>(
    PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 230),
      pageBuilder: (context, _, _) => builder(context),
      transitionsBuilder: (_, animation, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
        child: child,
      ),
    ),
  );
}

class AdapterSubPage extends StatelessWidget {
  const AdapterSubPage({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
    this.busy = false,
  });
  final String title;
  final Widget content;
  final List<Widget> actions;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: AppTokens.of(context).canvasGrouped,
        body: SafeArea(
          child: StudioSurface(
            onCanvas: true,
            child: StudioGroupedStyleScope(
            groupedSheet: true,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StudioSubPageBar(
                      title: title,
                      onBack: () => Navigator.of(context).maybePop(),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            content,
                            if (actions.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              ...actions,
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }
}

class AdapterChoice<T extends Object> extends StatelessWidget {
  const AdapterChoice({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final String title;
  final T value;
  final List<V2SelectOption<T>> options;
  final FutureOr<void> Function(T)? onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = options.where((o) => o.value == value).firstOrNull;
    return StudioGroupedRow(
      title: title,
      value: selected?.label ?? value.toString(),
      leading: selected?.leading,
      showChevron: onChanged != null,
      onTap: onChanged == null
          ? null
          : () async {
              final next = await pushAdapterPage<T>(
                context,
                builder: (ctx) => AdapterSubPage(
                  title: title,
                  content: StudioSettingsChoicePage<T>(
                    selectedValue: value,
                    options: [
                      for (final option in options)
                        StudioChoiceOption(
                          value: option.value,
                          label: option.label,
                          leading: option.leading,
                        ),
                    ],
                    popOnSelect: false,
                    onSelected: (v) async {
                      if (ModalRoute.of(ctx)?.isCurrent == true) {
                        Navigator.of(ctx).pop(v);
                      }
                    },
                  ),
                ),
              );
              if (context.mounted && next != null && next != value) {
                await onChanged?.call(next);
              }
            },
    );
  }
}

Future<bool> confirmAdapterAction(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmLabel,
}) async {
  return await pushAdapterPage<bool>(
        context,
        builder: (ctx) => AdapterSubPage(
          title: title,
          content: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            child: Text(message),
          ),
          actions: [
            StudioGroupedSection(
              children: [
                StudioGroupedRow(
                  title: confirmLabel ?? title,
                  destructive: true,
                  onTap: () => Navigator.of(ctx).pop(true),
                ),
                StudioGroupedRow(
                  title: ctx.tr('common.cancel'),
                  onTap: () => Navigator.of(ctx).pop(false),
                ),
              ],
            ),
          ],
        ),
      ) ??
      false;
}
