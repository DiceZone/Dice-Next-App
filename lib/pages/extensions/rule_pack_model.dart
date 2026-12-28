import 'dart:convert';

/// API level of the core that introduced the current rule format, share codes,
/// previewed imports and the default rule.
const kRulePackApiLevel = 10;

/// An editable `key: value` row.
class RulePair {
  RulePair([this.key = '', this.value = '']);

  String key;
  String value;
}

/// One row of the attribute table; [value] is a number or a formula.
class RuleAttribute {
  RuleAttribute({this.name = '', this.group = ''});

  String name;
  String alias = '';
  String group;
  String value = '';
  String max = '';
  String create = '';
  String show = '';
  bool hidden = false;
  Map<String, dynamic> extra = {};

  RuleAttribute copy() => RuleAttribute(name: name, group: group)
    ..alias = alias
    ..value = value
    ..max = max
    ..create = create
    ..show = show
    ..hidden = hidden
    ..extra = extra;
}

/// Success level; the first one whose [when] holds applies, an empty condition
/// covers the rest.
class RuleLevel {
  RuleLevel({this.name = '', this.when = '', this.grade = 'success'});

  String name;
  String when;
  String grade;
  String text = '';
  Map<String, dynamic> extra = {};
}

/// A custom command; [legacy] uses the old `{expression}` template.
class RuleCommand {
  RuleCommand({this.name = '', this.text = '', this.legacy = false});

  String name;
  String text;
  String help = '';
  bool legacy;
  Map<String, dynamic> extra = {};
}

const ruleGrades = [
  'critical', 'extreme', 'hard', 'success', 'failure', 'fumble', //
];

/// Keeper Companion switches and the default each has when a pack predates it.
const keeperCompanionOptions = {
  'creation': true,
  'skills': true,
  'movement': true,
  'sanity': true,
  'bases': false,
  'specialties': false,
  'take5': false,
};

String _str(dynamic value) => value is String || value is num ? '$value' : '';

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? {for (final e in value.entries) '${e.key}': e.value} : {};

List<String> _list(dynamic value) => value is List
    ? [for (final item in value) if (_str(item).isNotEmpty) _str(item)]
    : _str(value).isEmpty
        ? []
        : [_str(value)];

List<RulePair> _pairs(dynamic value) => [
      for (final e in _map(value).entries)
        RulePair(e.key, e.value is List ? _list(e.value).join('\n') : _str(e.value)),
    ];

List<String> splitRuleList(String text) => [
      for (final part in text.split(RegExp('[,，、\n]')))
        if (part.trim().isNotEmpty) part.trim(),
    ];

bool _same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

Map<String, dynamic> _rest(Map<String, dynamic> value, List<String> known) => {
      for (final e in value.entries)
        if (!known.contains(e.key)) e.key: e.value,
    };

/// Leaves out fields that were not filled in.
Map<String, dynamic> _compact(Map<String, dynamic> value) => {
      for (final MapEntry(:key, value: v) in value.entries)
        if (!(v == null || v == '' || v == false || (v is List && v.isEmpty) || (v is Map && v.isEmpty))) key: v,
    };

/// Editable form of a rule, converted to and from its JSON the same way as the
/// WebUI (`src/lib/rule-pack-form.ts`). Fields without a control are kept in
/// [original] and the rows' `extra`.
class RulePackForm {
  RulePackForm();

  factory RulePackForm.fromJson(Map<String, dynamic> json) {
    final set = _map(json['set']), check = _map(json['check']);
    final commands = _map(json['commands']);
    final f = RulePackForm()
      ..original = jsonDecode(jsonEncode(json)) as Map<String, dynamic>
      ..mechanics = _str(json['mechanics'])
      ..name = _str(json['name'])
      ..fullName = _str(json['fullName'])
      ..version = _str(json['version'])
      ..author = _str(json['author'])
      ..description = _str(json['description'])
      ..base = _str(json['extends'])
      ..script = _str(json['script'])
      ..diceSides = _str(set['diceSides']).isEmpty ? '100' : _str(set['diceSides'])
      ..setKeys = _list(set['keys']).join(', ')
      ..tip = _str(set['tip'])
      ..disabled = _list(commands['disable']).join(', ')
      ..commandAlias = _pairs(commands['alias'])
      ..entries = _pairs(json['entries'])
      ..help = _pairs(json['help'])
      ..decks = _pairs(json['decks'])
      ..texts = _pairs(json['texts'])
      ..nameCards = json['sn'] is String
          ? [if ('${json['sn']}'.isNotEmpty) RulePair('', '${json['sn']}')]
          : _pairs(json['sn']);
    _map(json['options']).forEach((k, v) {
      if (v is bool) f.options[k] = v;
    });
    if (json['attributes'] is List) {
      for (final raw in (json['attributes'] as List).whereType<Map>()) {
        final item = _map(raw);
        f.attributes.add(RuleAttribute(name: _str(item['name']), group: _str(item['group']))
          ..alias = _list(item['alias']).join(', ')
          ..value = _str(item['value'])
          ..max = _str(item['max'])
          ..create = _str(item['create'])
          ..show = _str(item['show'])
          ..hidden = item['hidden'] == true
          ..extra = _rest(item, const ['name', 'alias', 'group', 'value', 'max', 'create', 'show', 'hidden']));
      }
    }
    f._foldLegacyAttributes(json);
    final levels = check['levels'] is List ? check['levels'] as List : const [];
    f
      ..customCheck = _str(check['dice']).isNotEmpty || levels.isNotEmpty
      ..checkExtra = _rest(check, const ['dice', 'bonus', 'penalty', 'total', 'dc', 'reply', 'commands', 'levels'])
      ..checkCommands = _list(check['commands']).join(', ');
    for (final key in f.check.keys.toList()) {
      f.check[key] = _str(check[key]);
    }
    for (final raw in levels.whereType<Map>()) {
      final item = _map(raw);
      f.levels.add(RuleLevel(name: _str(item['name']), when: _str(item['when']), grade: _str(item['grade']))
        ..text = _str(item['text'])
        ..extra = _rest(item, const ['name', 'when', 'grade', 'text']));
    }
    _map(commands['add']).forEach((name, raw) {
      if (raw is! Map) {
        f.commands.add(RuleCommand(name: name, text: _str(raw), legacy: true));
        return;
      }
      final item = _map(raw), script = _str(item['script']);
      f.commands.add(RuleCommand(name: name, text: script.isEmpty ? _str(item['output']) : script, legacy: script.isEmpty)
        ..help = _str(item['help'])
        ..extra = _rest(item, const ['script', 'output', 'help']));
    });
    return f;
  }

  Map<String, dynamic> original = {};
  String mechanics = '';
  Map<String, bool> options = {};
  String name = '';
  String fullName = '';
  String version = '1.0.0';
  String author = '';
  String description = '';

  /// Rule this one inherits from; empty lets the core decide.
  String base = '';
  String setKeys = '';
  String diceSides = '100';
  String tip = '';
  List<RuleAttribute> attributes = [];
  bool customCheck = false;
  Map<String, String> check = {'dice': '', 'total': '', 'dc': '', 'bonus': '', 'penalty': '', 'reply': ''};
  String checkCommands = '';
  Map<String, dynamic> checkExtra = {};
  List<RuleLevel> levels = [];
  List<RuleCommand> commands = [];
  List<RulePair> commandAlias = [];
  String disabled = '';
  List<RulePair> entries = [];
  List<RulePair> help = [];
  List<RulePair> decks = [];
  List<RulePair> texts = [];
  List<RulePair> nameCards = [];
  String script = '';

  static const _vitals = {'生命值', '生命', 'hp', '理智', 'san', '魔法值', '魔法', 'mp'};

  /// Old packs keep synonyms, defaults and formulas apart; the form has one table.
  void _foldLegacyAttributes(Map<String, dynamic> pack) {
    final stated = {for (final row in attributes) if (row.value.isNotEmpty) row};
    RuleAttribute row(String name) {
      for (final each in attributes) {
        if (_same(each.name, name)) return each;
      }
      for (final each in attributes) {
        if (splitRuleList(each.alias).any((alias) => _same(alias, name))) return each;
      }
      final created = RuleAttribute(name: name.trim());
      attributes.add(created);
      return created;
    }

    _map(pack['alias']).forEach((name, names) {
      final target = row(name), known = splitRuleList(target.alias);
      target.alias = [
        ...known,
        for (final alias in _list(names))
          if (!known.any((each) => _same(each, alias))) alias,
      ].join(', ');
    });
    void put(String name, String value) {
      final target = row(name);
      if (!stated.contains(target) && target.value.isEmpty) target.value = value;
    }

    // A formula takes precedence over a default value.
    _map(pack['derived']).forEach((name, formula) => put(name, _str(formula)));
    _map(pack['computed']).forEach((name, formula) {
      if (_vitals.contains(name.toLowerCase())) {
        final target = row(name);
        if (target.max.isEmpty) target.max = _str(formula);
      } else {
        put(name, _str(formula));
      }
    });
    _map(pack['defaults']).forEach((name, value) => put(name, _str(value)));
  }

  static dynamic _number(String value) =>
      RegExp(r'^[+-]?\d+$').hasMatch(value.trim()) ? int.parse(value.trim()) : value.trim();

  static Map<String, dynamic> _record(List<RulePair> rows, [dynamic Function(String value)? convert]) => {
        for (final row in rows)
          if (row.key.trim().isNotEmpty && row.value.trim().isNotEmpty)
            row.key.trim(): convert == null ? row.value : convert(row.value),
      };

  Map<String, dynamic> toJson() {
    final old = jsonDecode(jsonEncode(original)) as Map<String, dynamic>;
    final cards = [for (final card in nameCards) if (card.value.trim().isNotEmpty) card];
    return {
      ..._compact({
        'name': name.trim(),
        'fullName': fullName.trim(),
        'version': version.trim(),
        'author': author.trim(),
        'description': description.trim(),
        'extends': base.trim(),
        'set': {
          ..._rest(_map(old['set']), const ['keys', 'diceSides', 'tip']),
          'keys': splitRuleList(setKeys),
          'diceSides': int.tryParse(diceSides.trim()) ?? 100,
          if (tip.trim().isNotEmpty) 'tip': tip.trim(),
        },
        'mechanics': mechanics,
        'options': {..._map(old['options']), if (mechanics.isNotEmpty) ...options},
        'script': script.trim(),
        'attributes': [
          for (final row in attributes)
            if (row.name.trim().isNotEmpty)
              {
                'name': row.name.trim(),
                ..._compact({
                  'alias': splitRuleList(row.alias),
                  'group': row.group.trim(),
                  'value': _number(row.value),
                  'max': row.max.trim(),
                  'create': row.create.trim(),
                  'show': row.show,
                  'hidden': row.hidden,
                }),
                ...row.extra,
              },
        ],
        'check': _compact({
          if (customCheck) ...{
            for (final key in const ['dice', 'bonus', 'penalty', 'total', 'dc']) key: check[key]!.trim(),
            'levels': [
              for (final level in levels)
                if (level.name.trim().isNotEmpty || level.text.trim().isNotEmpty)
                  {
                    'name': level.name.trim(),
                    ..._compact({'when': level.when.trim(), 'grade': level.grade, 'text': level.text}),
                    ...level.extra,
                  },
            ],
            'reply': check['reply'],
          },
          'commands': splitRuleList(checkCommands),
          ...checkExtra,
        }),
        'sn': cards.length == 1 && cards.single.key.trim().isEmpty
            ? cards.single.value.trim()
            : {
                for (final (index, card) in cards.indexed)
                  card.key.trim().isEmpty ? '${index + 1}' : card.key.trim(): card.value.trim(),
              },
        'commands': _compact({
          ..._rest(_map(old['commands']), const ['add', 'alias', 'disable']),
          'add': {
            for (final row in commands)
              if (row.name.trim().isNotEmpty && row.text.trim().isNotEmpty) row.name.trim(): _command(row),
          },
          'alias': _record(commandAlias, (value) => value.trim()),
          'disable': splitRuleList(disabled),
        }),
        'entries': _record(entries),
        'help': _record(help),
        'texts': _record(texts),
        'decks': _record(decks, (value) => [
              for (final line in value.split('\n'))
                if (line.trim().isNotEmpty) line.trim(),
            ]),
      }),
      ..._rest(old, const [
        'name', 'fullName', 'version', 'author', 'description', 'extends', 'set', 'mechanics', 'options', //
        'script', 'attributes', 'alias', 'defaults', 'derived', 'computed', 'successLevels', 'check', 'sn',
        'commands', 'entries', 'help', 'decks', 'texts',
      ]),
    };
  }

  static dynamic _command(RuleCommand row) {
    final extra = {if (row.help.trim().isNotEmpty) 'help': row.help.trim(), ...row.extra};
    if (!row.legacy) return {'script': row.text, ...extra};
    return extra.isEmpty ? row.text : {'output': row.text, ...extra};
  }

  /// Commands worth trying with the current contents.
  List<String> get samples {
    // Attributes with a maximum are usually resources such as hit points; prefer the others.
    final usable = attributes.where((row) => row.name.trim().isNotEmpty && !row.hidden).toList();
    final skills = [...usable.where((row) => row.max.trim().isNotEmpty), ...usable.where((row) => row.max.trim().isEmpty)].map((row) => row.name.trim());
    final needsTarget = customCheck &&
        check['dc']!.trim().isEmpty &&
        levels.any((level) => RegExp(r'难度|難度|\bdc\b', caseSensitive: false).hasMatch(level.when));
    return [
      if (skills.isNotEmpty) '.ra ${skills.last}${needsTarget ? ' 12' : ''}',
      for (final row in commands.where((row) => row.name.trim().isNotEmpty).take(4)) '.${row.name.trim()}',
      if (attributes.isNotEmpty) '.st show',
      if (attributes.any((row) => row.create.trim().isNotEmpty)) '.pc build',
      if (nameCards.any((card) => card.value.trim().isNotEmpty)) '.sn',
    ];
  }
}

/// The attribute table as text: a `[group]` line, then `name = value | synonyms`.
String ruleAttributesToText(List<RuleAttribute> rows) {
  final lines = <String>[];
  var group = '';
  for (final row in rows) {
    if (row.group.trim() != group) {
      group = row.group.trim();
      lines.addAll([if (lines.isNotEmpty) '', '[$group]']);
    }
    lines.add(row.name +
        (row.value.trim().isEmpty ? '' : ' = ${row.value.trim()}') +
        (row.alias.trim().isEmpty ? '' : ' | ${splitRuleList(row.alias).join(', ')}'));
  }
  return lines.join('\n');
}

/// Reads [ruleAttributesToText] back; other settings come from [previous].
List<RuleAttribute> ruleAttributesFromText(String source, List<RuleAttribute> previous) {
  final rows = <RuleAttribute>[];
  var group = '';
  for (final raw in source.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final heading = RegExp(r'^[\[【](.*)[\]】]$').firstMatch(line);
    if (heading != null) {
      group = heading[1]!.trim();
      continue;
    }
    final parts = line.split(RegExp('[|｜]'));
    final equals = parts.first.indexOf(RegExp('[=＝]'));
    final name = (equals < 0 ? parts.first : parts.first.substring(0, equals)).trim();
    if (name.isEmpty || rows.any((row) => _same(row.name, name))) continue;
    final old = previous.where((row) => _same(row.name, name));
    rows.add((old.isEmpty ? RuleAttribute() : old.first.copy())
      ..name = name
      ..group = group
      ..value = equals < 0 ? '' : parts.first.substring(equals + 1).trim()
      ..alias = splitRuleList(parts.skip(1).join(',')).join(', '));
  }
  return rows;
}

/// "力量50, 敏捷=60" as the card used by the live test.
Map<String, int> ruleTestAttributes(String text) => {
      for (final match in RegExp(
        r'([^\s\d,，;；=＝:：+-][^\s,，;；=＝:：]*?)\s*[=＝:：]?\s*(-?\d+)(?=$|[\s,，;；])',
      ).allMatches(text))
        match[1]!: int.parse(match[2]!),
    };
