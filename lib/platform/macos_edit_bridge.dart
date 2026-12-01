import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Bridges macOS native Edit menu commands (Cut/Copy/Paste/Select All) and
/// ASCII-only input source hints for password fields to Flutter.
///
/// On macOS, `MainMenu.xib` menu actions targeting First Responder hit
/// `FlutterTextInputPlugin` (an `NSTextView` subclass that does not override
/// `paste:`), silently dumping pasted text into AppKit's hidden `NSTextStorage`
/// instead of Flutter's focused `EditableText`. Routing menu actions through
/// this channel dispatches standard Flutter text-editing intents instead.
class MacOsEditBridge {
  MacOsEditBridge._();

  static const MethodChannel _channel =
      MethodChannel('zone.dice.dicenext/macos_edit');

  static bool _initialized = false;

  static bool get _isMacOs =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  static void initialize() {
    if (_initialized || !_isMacOs) return;
    _initialized = true;
    _channel.setMethodCallHandler(_handleCall);
  }

  static Future<dynamic> _handleCall(MethodCall call) async {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null || !focusContext.mounted) return false;

    final Intent? intent = switch (call.method) {
      'paste' => const PasteTextIntent(SelectionChangedCause.keyboard),
      'copy' => CopySelectionTextIntent.copy,
      'cut' =>
        const CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
      'selectAll' => const SelectAllTextIntent(SelectionChangedCause.keyboard),
      _ => null,
    };
    if (intent == null) return false;

    Actions.maybeInvoke(focusContext, intent);
    return true;
  }

  /// Requests macOS AppKit (`NSTextInputContext.allowedInputSourceLocales`) to
  /// temporarily restrict the active input method to Roman/ASCII layouts while
  /// a password field has focus, restoring the user's IME when blurred.
  static Future<void> setAsciiOnlyInput(bool enabled) async {
    if (!_isMacOs) return;
    try {
      await _channel.invokeMethod<void>('setAsciiOnlyInput', enabled);
    } catch (_) {
      // Safe no-op in widget tests or when channel is unavailable.
    }
  }
}
