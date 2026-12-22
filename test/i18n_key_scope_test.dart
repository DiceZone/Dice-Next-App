import 'dart:convert';
import 'dart:io';

import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Generic words (create, confirm, cancel…) live in `common.*` and are used
/// from there. A page must not reuse another page's word: editing it there
/// would silently change this page.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, String> load(String path, [String prefix = '']) {
    final out = <String, String>{};
    void walk(Map<String, dynamic> map, String at) => map.forEach((k, v) {
          if (v is Map<String, dynamic>) walk(v, '$at$k.');
          if (v is String) out['$at$k'] = v;
        });
    walk(jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>,
        prefix);
    return out;
  }

  Map<String, String> copy(String lang) => {
        ...load('assets/i18n/$lang.json'),
        ...load('assets/i18n/app/$lang.json', 'app_native.'),
      };

  // Same characters as a generic word, but a different meaning (the other
  // languages translate them differently).
  const distinct = {
    'about.phase_error', // one step of the update progress
    'ai.npc_on', // state, not the action
    'ai.term_active',
    'app_native.overview.customize', // the action, not "custom"
    'app_native.ui.logs_files.f02', // clipboard state
    'replies.enabled_label',
    'ruleed.success_builtin',
    'settings.scope_global', // one of the settings scopes
    'sso.field_enabled',
    'visual_editor.markdown.quote',
  };

  final sources = {
    for (final f in Directory('lib').listSync(recursive: true))
      if (f is File && f.path.endsWith('.dart') && !f.path.contains('l10n'))
        f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
  };

  test('generic words come from common.*', () {
    final text = copy('zh-Hans');
    final generic = {
      for (final e in text.entries)
        if (e.key.startsWith('common.')) e.value,
    };
    final wrong = [
      for (final f in sources.entries)
        for (final m in RegExp(r"'([a-z]\w*(?:\.\w+)+)'").allMatches(f.value))
          if (!m[1]!.startsWith('common.') &&
              (generic.contains(text[m[1]]) && !distinct.contains(m[1]) ||
                  // Names of bot replies and of the WebUI's tour steps.
                  m[1]!.startsWith('commands.text_labels.') ||
                  m[1]!.startsWith('onboarding.')))
            '${f.key}: ${m[1]}',
    ];
    expect(wrong, isEmpty);
  });

  test('every key the pages ask for exists', () async {
    final l10n =
        await AppLocalizations.delegate.load(const Locale('zh', 'Hans'));
    final missing = [
      for (final f in sources.entries)
        for (final m in RegExp(
                r"(?:\btr|\bappTr|l10n\.t|loc\.t)\(\s*'([a-z]\w*(?:\.\w+)+)'\s*[,)]")
            .allMatches(f.value))
          if (l10n.t(m[1]!) == m[1]) '${f.key}: ${m[1]}',
    ];
    expect(missing, isEmpty);
  });

  test('copy does not name a particular OneBot implementation', () {
    final names =
        RegExp('napcat|llonebot|lagrange|go-cqhttp', caseSensitive: false);
    for (final lang in ['zh-Hans', 'zh-Hant', 'en', 'ja']) {
      expect(copy(lang).entries.where((e) => names.hasMatch(e.value)), isEmpty,
          reason: lang);
    }
  });
}
