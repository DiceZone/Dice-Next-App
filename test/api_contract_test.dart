// The App may only call core endpoints listed in api/app-contract.json, with
// the methods listed there; the core's CI checks the same file against the
// routes it registers. The generated wire models must match the contract.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/api_contract/generate.dart';
import '../tool/api_contract/scan_calls.dart';

void main() {
  final contract =
      jsonDecode(File(contractPath).readAsStringSync()) as Map<String, dynamic>;
  final endpoints = <String, Set<String>>{};
  for (final e in contract['endpoints'] as List) {
    final map = e as Map<String, dynamic>;
    endpoints[normalizeTemplate(map['path'] as String)] =
        (map['methods'] as List).cast<String>().toSet();
  }
  final calls = scanApiCalls(Directory('lib'));

  test('every core call the App makes is in the contract', () {
    final problems = <String>[];
    for (final call in calls) {
      final methods = endpoints[normalizeTemplate(call.path)];
      if (methods == null) {
        problems.add('$call: not in $contractPath');
      } else if (call.method != null && !methods.contains(call.method)) {
        problems.add('$call: the contract allows only $methods');
      }
    }
    expect(problems, isEmpty,
        reason: 'Add the endpoint to server/api/app-contract.json in Dice-Next '
            'first (its CI checks the core has it), then copy it here.');
  });

  test('the contract lists no endpoint the App no longer calls', () {
    final used = {for (final c in calls) normalizeTemplate(c.path)};
    final unused = endpoints.keys.where((p) => !used.contains(p)).toList();
    expect(unused, isEmpty,
        reason: 'Remove these from server/api/app-contract.json so the core '
            'is free to change them.');
  });

  test('generated wire models match the contract', () {
    String lf(String s) => s.replaceAll('\r\n', '\n');
    expect(lf(File(outputPath).readAsStringSync()), lf(generateWireModels(contract)),
        reason: 'Run: dart run tool/api_contract/generate.dart');
  });
}
