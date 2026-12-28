/// The log being viewed: messages, characters, colours and linked accounts.
/// Changes stay in the viewer and are never written back to the saved log.
///
/// Ported from Dice-Next-WebUI `src/lib/log-render/model.ts`, which follows
/// TRPG-LogColorizer (MIT); keep the two in step.
library;

import 'log_message.dart';
import 'log_tex.dart';

typedef CharacterKey = ({String name, String account});

class LogCharacter {
  const LogCharacter({
    required this.name,
    required this.account,
    required this.role,
    required this.color,
  });

  final String name;
  final String account;
  final LogRole role;

  /// 0xRRGGBB.
  final int color;

  CharacterKey get key => (name: name, account: account);

  LogCharacter copyWith({String? name, LogRole? role, int? color}) =>
      LogCharacter(
        name: name ?? this.name,
        account: account,
        role: role ?? this.role,
        color: color ?? this.color,
      );
}

CharacterKey speakerOf(LogItem item) =>
    (name: item.nickname, account: item.account);

/// Same readable colours as the public log renderer.
const logPalette = [
  0xdb2777, 0xea580c, 0xf472b6, 0xc084fc, 0x0284c7, 0x94a3b8, 0x4b5563, //
];

LogRole _defaultRole(LogItem item) => item.isDice
    ? LogRole.dice
    : item.nickname.toLowerCase().startsWith('ob')
    ? LogRole.hidden
    : LogRole.player;

class LogDocument {
  const LogDocument({
    this.head = '',
    this.items = const [],
    this.characters = const [],
    this.links = const {},
  });

  /// Text before the first message that has no known format; kept for editing.
  final String head;
  final List<LogItem> items;
  final List<LogCharacter> characters;

  /// Linked character → the one it is shown as, for a person who changed
  /// account or name.
  final Map<CharacterKey, CharacterKey> links;

  LogDocument copyWith({
    List<LogItem>? items,
    List<LogCharacter>? characters,
    Map<CharacterKey, CharacterKey>? links,
  }) => LogDocument(
    head: head,
    items: items ?? this.items,
    characters: characters ?? this.characters,
    links: links ?? this.links,
  );

  /// Replaces the messages. Characters that still speak keep their role and
  /// colour; [colors] (by name) supplies and collects those of new ones.
  LogDocument withItems(
    List<LogItem> items,
    Map<String, int> colors, {
    String? head,
  }) {
    final next = _collect(items, characters, colors);
    return LogDocument(
      head: head ?? this.head,
      items: items,
      characters: next,
      links: _prune(links, next),
    );
  }

  /// Shows [from] as [to]. Chains are not kept: characters linked to [from]
  /// move along.
  LogDocument link(CharacterKey from, CharacterKey to) {
    final target = links[to] ?? to;
    if (from == target) return this;
    return copyWith(
      links: {
        for (final MapEntry(:key, :value) in links.entries)
          key: value == from ? target : value,
        from: target,
      },
    );
  }

  LogDocument unlink(CharacterKey from) =>
      copyWith(links: {...links}..remove(from));

  bool get hasSameAccount {
    final seen = <String>{};
    return characters.any(
      (who) => who.account.isNotEmpty && !seen.add(who.account),
    );
  }

  /// Links all names one account has used to the first of them.
  LogDocument linkSameAccount() {
    final first = <String, CharacterKey>{};
    var next = this;
    for (final who in characters) {
      if (who.account.isEmpty) continue;
      final target = first.putIfAbsent(who.account, () => who.key);
      if ((next.links[who.key] ?? who.key) != (next.links[target] ?? target)) {
        next = next.link(who.key, target);
      }
    }
    return next;
  }

  /// Renames a character, in the messages' `<name>` too. A name that already
  /// exists for the account merges both.
  LogDocument rename(CharacterKey key, String name) {
    if (name.isEmpty || name == key.name) return this;
    final renamed = (name: name, account: key.account);
    final merged = characters.any((who) => who.key == renamed);
    CharacterKey swap(CharacterKey value) => value == key ? renamed : value;
    return LogDocument(
      head: head,
      items: [
        for (final item in items)
          item.copyWith(
            nickname: speakerOf(item) == key ? name : null,
            message: item.message.replaceAll('<${key.name}>', '<$name>'),
          ),
      ],
      characters: [
        for (final who in characters)
          if (who.key != key) who else if (!merged) who.copyWith(name: name),
      ],
      links: {
        for (final MapEntry(key: from, value: to) in links.entries)
          if (swap(from) != swap(to)) swap(from): swap(to),
      },
    );
  }

  LogDocument removeCharacter(CharacterKey key) {
    final left = [
      for (final who in characters)
        if (who.key != key) who,
    ];
    return LogDocument(
      head: head,
      items: [
        for (final item in items)
          if (speakerOf(item) != key) item,
      ],
      characters: left,
      links: _prune(links, left),
    );
  }

  /// The rows to show, cleaned up and with links applied.
  List<LogRow> rows(Set<LogOption> options) {
    final byKey = {for (final who in characters) who.key: who};
    final names = logAccountNames(characters.map((who) => who.key));
    final resolved = <CharacterKey, LogCharacter?>{};
    final out = <LogRow>[];
    for (final item in items) {
      final who = resolved.putIfAbsent(speakerOf(item), () {
        final own = byKey[speakerOf(item)];
        final shown = byKey[links[speakerOf(item)]] ?? own;
        return own?.role == LogRole.hidden || shown?.role == LogRole.hidden
            ? null
            : shown;
      });
      if (who == null) continue;
      final dice = item.isDice || who.role == LogRole.dice;
      var text = formatLogMessage(
        item.message,
        isDice: dice,
        options: options,
        names: names,
      );
      if (options.contains(LogOption.mathHide)) text = stripMath(text);
      if (text.isNotEmpty) out.add(LogRow(item, who, dice, text));
    }
    return out;
  }
}

/// Dice go after the host; others keep the order they first spoke in.
List<LogCharacter> _collect(
  List<LogItem> items,
  List<LogCharacter> known,
  Map<String, int> colors,
) {
  final present = <CharacterKey, LogItem>{};
  for (final item in items) {
    present.putIfAbsent(speakerOf(item), () => item);
  }
  final out = [
    for (final who in known)
      if (present.remove(who.key) != null) who,
  ];
  var next = out.length;
  for (final item in present.values) {
    final color = colors.putIfAbsent(
      item.nickname,
      () => logPalette[next++ % logPalette.length],
    );
    final who = LogCharacter(
      name: item.nickname,
      account: item.account,
      role: _defaultRole(item),
      color: color,
    );
    var at = out.length;
    if (who.role == LogRole.dice) {
      while (at > 0 &&
          out[at - 1].role != LogRole.host &&
          out[at - 1].role != LogRole.dice) {
        at--;
      }
    }
    out.insert(at, who);
  }
  return out;
}

Map<CharacterKey, CharacterKey> _prune(
  Map<CharacterKey, CharacterKey> links,
  List<LogCharacter> characters,
) {
  final keys = {for (final who in characters) who.key};
  return {
    for (final MapEntry(:key, :value) in links.entries)
      if (keys.contains(key) && keys.contains(value)) key: value,
  };
}

/// One shown message. [who] is the character it counts for, after links.
class LogRow {
  const LogRow(this.item, this.who, this.dice, this.text);

  final LogItem item;
  final LogCharacter who;
  final bool dice;

  /// Cleaned up; may hold image codes.
  final String text;
}

enum LogTimeStyle { full, clock, date }

/// The time of a message in the core's time zone.
String formatLogTime(LogItem item, int offsetMinutes, LogTimeStyle style) {
  if (item.time == 0) {
    return style == LogTimeStyle.date ? '' : item.timeText ?? '';
  }
  final text = logWallClock(item, offsetMinutes).toIso8601String();
  final date = text.substring(0, 10).replaceAll('-', '/');
  final clock = text.substring(11, 19);
  return switch (style) {
    LogTimeStyle.full => '$date $clock',
    LogTimeStyle.clock => clock,
    LogTimeStyle.date => date,
  };
}

DateTime logWallClock(LogItem item, int offsetMinutes) =>
    DateTime.fromMillisecondsSinceEpoch(
      (item.time + offsetMinutes * 60) * 1000,
      isUtc: true,
    );
