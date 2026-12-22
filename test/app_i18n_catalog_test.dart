import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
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

  const languages = ['zh-Hans', 'zh-Hant', 'en', 'ja'];
  final web = {
    for (final lang in languages)
      lang: flatten(jsonDecode(File('assets/i18n/$lang.json').readAsStringSync())
          as Map<String, dynamic>),
  };
  final overlay = AppLocalizations.nativeOverlay;

  bool known(String key, String lang) =>
      web[lang]!.containsKey(key) ||
      overlay[lang]!.containsKey(key) ||
      (key.startsWith('app_native.') &&
          source.containsKey(key.substring('app_native.'.length)));

  final sources = {
    for (final file in Directory('lib').listSync(recursive: true))
      if (file is File && file.path.endsWith('.dart'))
        file.path: file.readAsStringSync(),
  };

  test('every key used in lib/ exists in every language', () {
    final used = RegExp(r"(?:\btr|\bt|appTr)\(\s*'([a-z]\w*(?:\.\w+)+)'");
    final missing = <String>{};
    sources.forEach((path, text) {
      for (final m in used.allMatches(text)) {
        for (final lang in languages) {
          if (!known(m.group(1)!, lang)) missing.add('$lang ${m.group(1)}');
        }
      }
    });
    expect(missing, isEmpty);
  });

  test('keys completed by a local helper exist', () {
    // e.g. String label(String key) => context.tr('app_native.chat.$key');
    final helper = RegExp(
      r"String (\w+)\(String (\w+)[^)]*\)\s*=>\s*(?:context\.tr|l10n\.t|appTr)\(\s*'([\w.]+)\$(\w+)'",
    );
    final missing = <String>{};
    sources.forEach((path, text) {
      final prefixes = <String, Set<String>>{};
      for (final m in helper.allMatches(text)) {
        if (m.group(2) == m.group(4)) {
          prefixes.putIfAbsent(m.group(1)!, () => {}).add(m.group(3)!);
        }
      }
      prefixes.forEach((name, roots) {
        for (final m in RegExp("(?<![.\\w])$name\\('([\\w.]+)'").allMatches(text)) {
          if (!roots.any((root) => known('$root${m.group(1)}', 'zh-Hans'))) {
            missing.add('$path $name(${m.group(1)})');
          }
        }
      });
    });
    expect(missing, isEmpty);
  });

  test('every feedback key exists in one of its two catalogs', () {
    final text = sources.entries
        .firstWhere((e) => e.key.endsWith('feedback_view.dart'))
        .value;
    expect([
      for (final m in RegExp(r"\bt\('(\w+)'").allMatches(text))
        if (!known('app_native.feedback.${m.group(1)}', 'zh-Hans') &&
            !known('feedbackCenter.${m.group(1)}', 'zh-Hans'))
          m.group(1),
    ], isEmpty);
  });

  test('the shared copy is exactly what the WebUI provides', () {
    final expected = jsonDecode(
      File('tool/webui_i18n.sha256.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    for (final lang in languages) {
      final text = File('assets/i18n/$lang.json')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      expect(
        sha256.convert(utf8.encode(text)).toString(),
        expected[lang],
        reason: 'assets/i18n/$lang.json is generated. Change the text in '
            'Dice-Next-WebUI, then run: node tool/sync_webui_i18n.mjs',
      );
      expect(web[lang]!.keys.where((k) => k.startsWith('app_native.')), isEmpty);
    }
  });

  test('the native overlay is complete and never replaces WebUI copy', () {
    for (final lang in languages) {
      expect(overlay[lang]!.keys.toSet(), overlay['zh-Hans']!.keys.toSet(),
          reason: lang);
      expect(
        overlay[lang]!.keys.where(web[lang]!.containsKey),
        isEmpty,
        reason: lang,
      );
    }
  });

  test('App copy uses the WebUI terms', () {
    final banned = RegExp('人设|口令|规则整合包|跑团记录');
    final own = {...source, ...overlay['zh-Hans']!};
    expect(
      [for (final e in own.entries) if (banned.hasMatch(e.value)) e.key],
      isEmpty,
    );
  });
}
