/// Strong password check mirroring Dice-Next core `WebAuth::isValidNewPassword`.
bool isStrongPanelPassword(String pw) {
  if (pw.length < 8 || pw.length > 64) return false;
  var hasUpper = false;
  var hasLower = false;
  var hasDigit = false;
  var hasSymbol = false;
  for (final code in pw.codeUnits) {
    if (code < 0x21 || code > 0x7E) return false;
    if (code >= 0x41 && code <= 0x5A) {
      hasUpper = true;
    } else if (code >= 0x61 && code <= 0x7A) {
      hasLower = true;
    } else if (code >= 0x30 && code <= 0x39) {
      hasDigit = true;
    } else {
      hasSymbol = true;
    }
  }
  return hasUpper && hasLower && hasDigit && hasSymbol;
}
