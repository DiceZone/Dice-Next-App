/// Matches Dice-Next-WebUI/src/lib/admin-password.ts and
/// Dice-Next WebAuth::isValidNewPassword.
const int adminPasswordMaxLength = 64;

final _nonPrintableAscii = RegExp(r'[^\x21-\x7E]');
final _fullValidAscii = RegExp(r'^[\x21-\x7E]{8,64}$');
final _hasUpper = RegExp(r'[A-Z]');
final _hasLower = RegExp(r'[a-z]');
final _hasDigit = RegExp(r'[0-9]');
final _hasSpecial = RegExp(r'[^A-Za-z0-9]');

String sanitizeAdminPassword(String value) {
  final cleaned = value.replaceAll(_nonPrintableAscii, '');
  if (cleaned.length <= adminPasswordMaxLength) return cleaned;
  return cleaned.substring(0, adminPasswordMaxLength);
}

bool isValidAdminPassword(String value, {bool allowEmpty = false}) {
  if (value.isEmpty) return allowEmpty;
  return _fullValidAscii.hasMatch(value) &&
      _hasUpper.hasMatch(value) &&
      _hasLower.hasMatch(value) &&
      _hasDigit.hasMatch(value) &&
      _hasSpecial.hasMatch(value);
}
