import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The App's own copy (assets/i18n/app/) must exist in every language with the
/// same placeholders, or a missing key silently falls back to Simplified Chinese.
void main() {
  Map<String, String> flatten(Map<String, dynamic> map, [String prefix = '']) {
    final out = <String, String>{};
    map.forEach((k, v) {
      final key = prefix.isEmpty ? k : '$prefix.$k';
      if (v is Map<String, dynamic>) {
        out.addAll(flatten(v, key));
      } else if (v is String) {
        out[key] = v;
      }
    });
    return out;
  }

  Map<String, String> load(String lang) => flatten(
        jsonDecode(File('assets/i18n/app/$lang.json').readAsStringSync())
            as Map<String, dynamic>,
      );

  final placeholder = RegExp(r'\{p\d+\}|\{name\}');
  List<String> params(String s) =>
      placeholder.allMatches(s).map((m) => m.group(0)!).toList()..sort();

  final source = load('zh-Hans');

  for (final lang in ['zh-Hant', 'en', 'ja']) {
    test('$lang has every App key with the same placeholders', () {
      final target = load(lang);
      expect(target.keys.toSet().difference(source.keys.toSet()), isEmpty,
          reason: 'keys only in $lang');
      for (final entry in source.entries) {
        final translated = target[entry.key];
        expect(translated, isNotNull, reason: '${entry.key} missing in $lang');
        expect(params(translated!), params(entry.value),
            reason: '${entry.key} placeholders differ in $lang');
      }
    });
  }

  test('every app_native key used in lib/ exists in the catalog', () {
    final used = RegExp(r"""(?:tr|appTr|t)\(\s*'app_native\.([\w.]+)'""");
    final missing = <String>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      for (final m in used.allMatches(file.readAsStringSync())) {
        if (!source.containsKey(m.group(1))) missing.add(m.group(1)!);
      }
    }
    expect(missing, isEmpty);
  });
}
