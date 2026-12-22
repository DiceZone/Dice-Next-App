import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../platform/macos_edit_bridge.dart';
import '../theme/app_tokens.dart';

/// TextEditingController that masks rendered glyphs with `'•'` while preserving
/// exact 1:1 UTF-16 code-unit length with the underlying text.
///
/// Using this controller with `obscureText: false` on desktop avoids Flutter
/// macOS `NSTextContentTypePassword` + CJK IME duplication and AX crashes
/// (e.g. Flutter 3.50 macOS `obscureText` issues) while maintaining identical
/// masked visuals, caret alignment, selection, and clipboard paste behavior.
class ObscuringTextEditingController extends TextEditingController {
  ObscuringTextEditingController({super.text, this._obscure = true});

  bool _obscure;

  bool get obscure => _obscure;

  set obscure(bool value) {
    if (_obscure == value) return;
    _obscure = value;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (!_obscure) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final display = '•' * value.text.length;
    if (!withComposing || !value.isComposingRangeValid) {
      return TextSpan(style: style, text: display);
    }

    final start = value.composing.start.clamp(0, display.length);
    final end = value.composing.end.clamp(start, display.length);
    final composingStyle = style?.merge(
          const TextStyle(decoration: TextDecoration.underline),
        ) ??
        const TextStyle(decoration: TextDecoration.underline);

    return TextSpan(
      style: style,
      children: [
        if (start > 0) TextSpan(text: display.substring(0, start)),
        if (end > start)
          TextSpan(
            style: composingStyle,
            text: display.substring(start, end),
          ),
        if (end < display.length) TextSpan(text: display.substring(end)),
      ],
    );
  }
}

/// Passwords and keys use printable ASCII only. Anything else (Chinese or
/// full-width characters, emoji, control characters) is not entered, whether
/// it is typed, committed by an input method or pasted.
class AsciiSecretFormatter extends TextInputFormatter {
  const AsciiSecretFormatter({this.onChecked});

  /// Called for every edit, with whether part of it was left out.
  final ValueChanged<bool>? onChecked;
  static final _other = RegExp(r'[^\x20-\x7E]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final rejected = _other.hasMatch(newValue.text);
    onChecked?.call(rejected);
    if (!rejected) return newValue;
    int kept(int offset) => offset < 0
        ? offset
        : newValue.text.substring(0, offset).replaceAll(_other, '').length;
    return TextEditingValue(
      text: newValue.text.replaceAll(_other, ''),
      selection: newValue.selection.copyWith(
        baseOffset: kept(newValue.selection.baseOffset),
        extentOffset: kept(newValue.selection.extentOffset),
      ),
    );
  }
}

/// Cross-platform password / secret input field with:
/// - Printable ASCII only ([AsciiSecretFormatter]), with a note when something
///   else was refused
/// - Desktop custom bullet masking (avoids macOS `obscureText` IME/AX bugs)
/// - macOS temporary Roman/ASCII input source while focused
/// - Reliable clipboard paste (`Cmd+V`, `Cmd+Shift+V`, right-click menu,
///   Edit -> Paste menu, and inline paste button)
/// - Show / hide password visibility toggle
class SecretTextField extends StatefulWidget {
  const SecretTextField({
    super.key,
    required this.controller,
    this.focusNode,
    this.autofocus = false,
    this.maxLength,
    this.hintText,
    this.enabled = true,
    this.asciiOnly = true,
    this.showPasteButton = true,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
  });

  final ObscuringTextEditingController controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final int? maxLength;
  final String? hintText;
  final bool enabled;
  final bool asciiOnly;
  final bool showPasteButton;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<SecretTextField> createState() => _SecretTextFieldState();
}

class _SecretTextFieldState extends State<SecretTextField> {
  FocusNode? _ownedFocusNode;
  bool _obscure = true;
  bool _rejected = false;

  FocusNode get _focusNode => widget.focusNode ?? _ownedFocusNode!;

  bool get _isDesktop {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux;
  }

  @override
  void initState() {
    super.initState();
    if (widget.focusNode == null) {
      _ownedFocusNode = FocusNode();
    }
    _obscure = widget.controller.obscure;
    widget.controller.obscure = _isDesktop ? _obscure : false;
    _focusNode.addListener(_onFocusChanged);
    if (widget.autofocus && widget.asciiOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focusNode.hasFocus) {
          MacOsEditBridge.setAsciiOnlyInput(true);
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant SecretTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownedFocusNode)?.removeListener(_onFocusChanged);
      if (widget.focusNode != null) {
        _ownedFocusNode?.dispose();
        _ownedFocusNode = null;
      } else {
        _ownedFocusNode ??= FocusNode();
      }
      _focusNode.addListener(_onFocusChanged);
    }
    if (oldWidget.controller != widget.controller) {
      widget.controller.obscure = _isDesktop ? _obscure : false;
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    if (widget.asciiOnly && _focusNode.hasFocus) {
      MacOsEditBridge.setAsciiOnlyInput(false);
    }
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!widget.asciiOnly) return;
    MacOsEditBridge.setAsciiOnlyInput(_focusNode.hasFocus);
  }

  void _setRejected(bool value) {
    if (mounted && _rejected != value) setState(() => _rejected = value);
  }

  void _toggleVisibility() {
    setState(() {
      _obscure = !_obscure;
      widget.controller.obscure = _isDesktop ? _obscure : false;
    });
  }

  Future<void> _pasteFromClipboard() async {
    if (!widget.enabled) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final raw = data?.text;
    if (raw == null || raw.isEmpty) return;

    final sanitized = raw.replaceAll(RegExp(r'[\r\n]+'), '');
    if (sanitized.isEmpty) return;

    final current = widget.controller.value;
    final text = current.text;
    final sel = current.selection;
    final int start =
        sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final int end = sel.isValid ? sel.end.clamp(start, text.length) : text.length;

    final merged = text.replaceRange(start, end, sanitized);
    var nextValue = TextEditingValue(
      text: merged,
      selection: TextSelection.collapsed(offset: start + sanitized.length),
    );

    final allFormatters = _buildFormatters();
    for (final formatter in allFormatters) {
      nextValue = formatter.formatEditUpdate(current, nextValue);
    }

    widget.controller.value = nextValue;
    widget.onChanged?.call(nextValue.text);
    if (!_focusNode.hasFocus) {
      _focusNode.requestFocus();
    }
  }

  List<TextInputFormatter> _buildFormatters() {
    return <TextInputFormatter>[
      FilteringTextInputFormatter.singleLineFormatter,
      if (widget.asciiOnly) AsciiSecretFormatter(onChecked: _setRejected),
      ...?widget.inputFormatters,
      if (widget.maxLength != null)
        LengthLimitingTextInputFormatter(widget.maxLength),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final useNativeObscure = !_isDesktop && _obscure;

    final pasteShortcutMap = <ShortcutActivator, Intent>{
      const SingleActivator(LogicalKeyboardKey.keyV, meta: true):
          const PasteTextIntent(SelectionChangedCause.keyboard),
      const SingleActivator(LogicalKeyboardKey.keyV, meta: true, shift: true):
          const PasteTextIntent(SelectionChangedCause.keyboard),
      const SingleActivator(LogicalKeyboardKey.keyV, control: true):
          const PasteTextIntent(SelectionChangedCause.keyboard),
      const SingleActivator(LogicalKeyboardKey.keyV,
              control: true, shift: true):
          const PasteTextIntent(SelectionChangedCause.keyboard),
    };

    return Shortcuts(
      shortcuts: pasteShortcutMap,
      child: Actions(
        actions: <Type, Action<Intent>>{
          PasteTextIntent: CallbackAction<PasteTextIntent>(
            onInvoke: (_) {
              _pasteFromClipboard();
              return null;
            },
          ),
          if (_obscure)
            CopySelectionTextIntent: CallbackAction<CopySelectionTextIntent>(
              onInvoke: (_) => null,
            ),
        },
        child: TextField(
          controller: widget.controller,
          focusNode: _focusNode,
          enabled: widget.enabled,
          obscureText: useNativeObscure,
          autofocus: widget.autofocus,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
          autofillHints: null,
          keyboardType: _isDesktop
              ? TextInputType.text
              : TextInputType.visiblePassword,
          inputFormatters: _buildFormatters(),
          contextMenuBuilder: (ctx, editableTextState) {
            final items = editableTextState.contextMenuButtonItems
                .where((item) =>
                    !_obscure ||
                    (item.type != ContextMenuButtonType.copy &&
                        item.type != ContextMenuButtonType.cut))
                .toList();
            return AdaptiveTextSelectionToolbar.buttonItems(
              anchors: editableTextState.contextMenuAnchors,
              buttonItems: items,
            );
          },
          decoration: InputDecoration(
            hintText: widget.hintText,
            counterText: '',
            errorText: _rejected ? l10n.t('app_native.secret_ascii_only') : null,
            errorMaxLines: 2,
            suffixIcon: Focus(
              canRequestFocus: false,
              descendantsAreFocusable: false,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.showPasteButton)
                    IconButton(
                      tooltip: l10n.t('common.paste'),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        LucideIcons.clipboardPaste,
                        size: 16,
                        color: AppTokens.of(context).mutedForeground,
                      ),
                      onPressed: widget.enabled ? _pasteFromClipboard : null,
                    ),
                  IconButton(
                    tooltip: _obscure
                        ? l10n.t('auth.show_password')
                        : l10n.t('auth.hide_password'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      _obscure ? LucideIcons.eye : LucideIcons.eyeOff,
                      size: 16,
                      color: AppTokens.of(context).mutedForeground,
                    ),
                    onPressed: _toggleVisibility,
                  ),
                  const SizedBox(width: 2),
                ],
              ),
            ),
          ),
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
        ),
      ),
    );
  }
}
