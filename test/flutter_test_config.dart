import 'dart:async';

import 'package:dice_next_app/widgets/overflow_text.dart';

/// Runs before every test file. The test font is wide enough to overflow in
/// many places, and `pumpAndSettle` never settles while text keeps scrolling.
/// overflow_text_test.dart turns it on again.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  OverflowText.debugScroll = false;
  await testMain();
}
