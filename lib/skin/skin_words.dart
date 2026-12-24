import 'dart:ui' show Path;

import '../l10n/app_localizations.dart';
import 'skin_assets.dart';
import 'skin_glyphs.dart';

/// 主按钮底纹里循环的英文。[period] 为重复一次的宽度，[path] 从基线以上 30 像素画起。
typedef SkinWords = ({double period, Path path});

/// 字高与最多的字数，与 WebUI 的 words.ts 相同。
const double skinWordsSize = 30;
const int _longest = 24;

final Map<(String, Object), SkinWords> _drawn = {};

/// 按钮文字对应的英文。通用文字（`common.*`）与没有对应英文的文字返回空字符串，底纹沿用箭头。
String skinButtonWords(AppLocalizations l10n, String label) {
  final english = (l10n.englishOf(label) ?? '').replaceFirst(RegExp(r'\s*[(（].*$'), '');
  final text = skinDrawable(english, 200).replaceFirst(RegExp(r'[.:!?]+$'), '');
  if (text.length <= _longest) return text;
  final cut = text.lastIndexOf(' ', _longest);
  return cut < 0 ? '' : text.substring(0, cut).trim();
}

/// [face] 为皮肤自带的字体。
SkinWords? skinWordsOf(AppLocalizations l10n, String label, [SkinGlyphs? face]) {
  final text = skinButtonWords(l10n, label);
  if (text.isEmpty) return null;
  if (_drawn.length > 64) _drawn.clear();
  return _drawn[(text, face ?? 'bold')] ??= () {
    final (area, path) = skinLetters(text, skinWordsSize, face: face ?? 'bold', spacing: .01, italic: true);
    // 宽度包含斜体伸出的部分，重复时可以与下一段重叠。
    return (period: (area.width - skinWordsSize * .18 + skinWordsSize * .45).ceilToDouble(), path: path);
  }();
}
