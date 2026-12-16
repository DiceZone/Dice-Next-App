import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/v2_ui.dart';

/// The core interprets an empty prompt as "use the current default". Showing
/// that default in the editor must not pin a copy to the user's configuration.
class AiPromptController extends TextEditingController {
  String _fallback = '';
  bool _inherited = true;

  String get storedValue => _inherited ? '' : text;
  bool get canRestore =>
      _fallback.isNotEmpty && (!_inherited || text != _fallback);

  void load(Object? saved, Object? fallback) {
    _fallback = fallback?.toString() ?? '';
    final custom = saved?.toString() ?? '';
    _inherited = custom.isEmpty;
    text = _inherited ? _fallback : custom;
  }

  void updateDefault(Object? fallback) {
    final next = fallback?.toString() ?? '';
    if (next == _fallback) return;
    _fallback = next;
    if (_inherited) text = next;
  }

  void edit(String value) {
    _inherited = value.isEmpty;
  }

  void restore() {
    _inherited = true;
    text = _fallback;
  }
}

class AiPromptField extends StatelessWidget {
  const AiPromptField({
    super.key,
    required this.id,
    required this.label,
    required this.controller,
    required this.onEdited,
  });

  final String id;
  final String label;
  final AiPromptController controller;
  final VoidCallback onEdited;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: tokens.mutedForeground,
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, _, _) => V2Button(
                key: ValueKey('ai-reset-$id'),
                variant: V2ButtonVariant.ghost,
                size: V2ButtonSize.sm,
                icon: LucideIcons.rotateCcw,
                label: context.tr('app_native.ai_cfg.restore_prompt'),
                onPressed: controller.canRestore
                    ? () {
                        controller.restore();
                        onEdited();
                      }
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          key: ValueKey('ai-prompt-$id'),
          controller: controller,
          minLines: 3,
          maxLines: 10,
          onChanged: (value) {
            controller.edit(value);
            onEdited();
          },
        ),
      ],
    );
  }
}

/// Preview during the drag. Once released, show the server's confirmed value
/// (which also restores the previous value if the write fails).
class AiSettingSlider extends StatefulWidget {
  const AiSettingSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onCommit,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final Future<bool> Function(double value)? onCommit;

  @override
  State<AiSettingSlider> createState() => _AiSettingSliderState();
}

class _AiSettingSliderState extends State<AiSettingSlider> {
  double? _preview;
  bool _pending = false;

  Future<void> _commit(double value) async {
    final rounded = double.parse(value.toStringAsFixed(2));
    setState(() => _pending = true);
    try {
      if (rounded != widget.value) await widget.onCommit?.call(rounded);
    } finally {
      if (mounted) {
        setState(() {
          _pending = false;
          _preview = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final enabled = !_pending && widget.onCommit != null;
    final value = (_preview ?? widget.value).clamp(widget.min, widget.max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.label,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              value.toStringAsFixed(2),
              style: TextStyle(
                fontSize: 13,
                fontFamily: 'monospace',
                color: tokens.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        Slider(
          value: value,
          min: widget.min,
          max: widget.max,
          divisions: widget.divisions,
          activeColor: tokens.primary,
          onChanged: enabled ? (v) => setState(() => _preview = v) : null,
          onChangeEnd: enabled ? _commit : null,
        ),
      ],
    );
  }
}
