import 'dart:convert';
import 'dart:io';

import 'package:dice_next_app/skin/skin_parser.dart';
import 'package:dice_next_app/skin/skin_spec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final vectors = jsonDecode(File('test/skin_vectors.json').readAsStringSync()) as Map<String, dynamic>;

  test('part list and default colors match the WebUI', () {
    expect({
      'states': [for (final state in SkinState.values) state.name],
      'colors': {for (final MapEntry(:key, :value) in skinDefaultColors.entries) key.name: value},
      'parts': {
        for (final MapEntry(:key, :value) in skinParts.entries)
          key: {'allows': value.allows, 'states': [for (final state in value.states) state.name]},
      },
    }, vectors['spec']);
  });

  for (final item in vectors['cases'] as List) {
    test('parses like the WebUI: ${item['name']}', () {
      final (:skin, :issues) = parseSkin(item['input']);
      expect(skin?.toJson(), item['output']['skin']);
      expect([for (final issue in issues) jsonEncode(issue.toJson())]..sort(),
          [for (final issue in item['output']['issues'] as List) jsonEncode(issue)]..sort());
    });
  }
}
