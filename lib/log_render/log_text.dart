/// Logs as text: what the Edit view shows, and log files of other programs.
///
/// Ported from Dice-Next-WebUI `src/lib/log-render/text.ts`, which follows
/// TRPG-LogColorizer (MIT); keep the two in step.
library;

import 'dart:convert';

import 'log_message.dart';
import 'log_model.dart';

typedef ParsedLog = ({String head, List<LogItem> items});

/// `名字(账号) 日期 时间`. The name may hold brackets and may be wrapped in
/// <>, the account may be written as <…> or left out, and so may the date.
final _header = RegExp(
  r'^(<[^<>\r\n]+>|[^<\r\n]+?)(\([^()\r\n]+\)|<[^<>\r\n]+>)?[ \t]+(\d{4}[/-]\d{1,2}[/-]\d{1,2} )?(\d{1,2}:\d{1,2}:\d{2})(?: #\d+)?[ \t]*\r?$',
  multiLine: true,
);
final _qqExport = RegExp(
  r'^(\d{4}-\d{2}-\d{2} \d{1,2}:\d{1,2}:\d{1,2})\s+(.+?)(\([^)]+\)|<[^>]+>)$',
  multiLine: true,
);
final _sinaNya = RegExp(
  r'^<(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\.\d>\s+\[?([^\]]+)\]?:\s+([^\n]+)$',
  multiLine: true,
);
final _rendered = RegExp(
  r'^((?:\d{4}\/\d{2}\/\d{2}\s)?\d{2}:\d{2}:\d{2})?<(.+?)(\([^)]+\))?>:(.*)$',
  multiLine: true,
);
final _fvtt = RegExp(
  r'^\[(\d+)\/(\d+)\/(\d+), (\d+):(\d+):(\d+) ([AP])M\] ([^\n]+)\n([\s\S]*)',
);
final _fvttRule = RegExp(r'^-{27,}$', multiLine: true);
final _painted = RegExp(
  r'^(?:(\d{4}\/\d{2}\/\d{2} \d{2}:\d{2}:\d{2})?<([^>]+)>|\[([^\]:]+)\])(.*)$',
);
final _fullTime = RegExp(
  r'^\s*(\d{4})[/-](\d{1,2})[/-](\d{1,2}) (\d{1,2}):(\d{1,2}):(\d{1,2})',
);

int _epoch(List<int> parts, int offsetMinutes) =>
    DateTime.utc(
          parts[0],
          parts[1],
          parts[2],
          parts[3],
          parts[4],
          parts[5], //
        ).millisecondsSinceEpoch ~/
        1000 -
    offsetMinutes * 60;

/// Unix seconds, or the original text when it has no date.
({int time, String? text}) _readTime(String text, int offsetMinutes) {
  final match = _fullTime.firstMatch(text);
  if (match == null) return (time: 0, text: text.trim());
  final parts = [for (var i = 1; i <= 6; i++) int.parse(match[i]!)];
  return (time: _epoch(parts, offsetMinutes), text: null);
}

/// Numbers speakers without an account, the same name getting the same one.
String Function(String name) _accountNumbers() {
  final ids = <String, String>{};
  return (name) => ids.putIfAbsent(name, () => '${1001 + ids.length}');
}

String _bare(String text) => text.substring(1, text.length - 1);

typedef _Speaker = ({
  String name,
  String account,
  ({int time, String? text}) at,
  String message,
});

/// Splits [text] at its header lines; what stands between two of them belongs
/// to the first.
ParsedLog? _splitBy(
  String text,
  RegExp header,
  _Speaker Function(RegExpMatch match) read,
) {
  final matches = header.allMatches(text).toList();
  if (matches.isEmpty) return null;
  final items = <LogItem>[];
  for (final (index, match) in matches.indexed) {
    final end = index + 1 < matches.length
        ? matches[index + 1].start
        : text.length;
    final speaker = read(match);
    items.add(
      LogItem(
        id: -(index + 1),
        nickname: speaker.name,
        account: speaker.account,
        time: speaker.at.time,
        timeText: speaker.at.text,
        message: '${speaker.message}${text.substring(match.end, end)}'
            .replaceFirst(RegExp(r'^\n'), '')
            .trimRight(),
      ),
    );
  }
  final head = text.substring(0, matches.first.start);
  return (head: head.trim().isEmpty ? '' : head, items: items);
}

ParsedLog? _readJson(String text) {
  if (!text.trimLeft().startsWith('{')) return null;
  try {
    final items = (jsonDecode(text) as Map)['items'];
    if (items is! List || items.isEmpty) return null;
    final first = items.first;
    if (first is! Map ||
        first['message'] is! String ||
        !first.containsKey('isDice')) {
      return null;
    }
    return (
      head: '',
      items: [
        for (final (index, item) in items.whereType<Map>().indexed)
          LogItem(
            id: -(index + 1),
            nickname: '${item['nickname'] ?? ''}',
            account: '${item['IMUserId'] ?? ''}',
            time: num.tryParse('${item['time']}')?.toInt() ?? 0,
            message: '${item['message'] ?? ''}'
                .replaceAll('\r\n', '\n')
                .trimRight(),
            isDice: item['isDice'] == true,
          ),
      ],
    );
  } on FormatException {
    return null;
  }
}

ParsedLog? _readFvtt(String text, int offsetMinutes) {
  final account = _accountNumbers();
  final items = <LogItem>[];
  for (final block in text.split(_fvttRule)) {
    final match = _fvtt.firstMatch(block.trim());
    if (match == null || match[9]!.trim().isEmpty) continue;
    final parts = [for (var i = 1; i <= 6; i++) int.parse(match[i]!)];
    final [month, day, year, hour, minute, second] = parts;
    final hour24 = hour % 12 + (match[7] == 'P' ? 12 : 0);
    items.add(
      LogItem(
        id: -(items.length + 1),
        nickname: match[8]!,
        account: account(match[8]!),
        time: _epoch([year, month, day, hour24, minute, second], offsetMinutes),
        message: match[9]!.trim(),
      ),
    );
  }
  return items.isEmpty ? null : (head: '', items: items);
}

ParsedLog? _readPainted(String text, int offsetMinutes) {
  final account = _accountNumbers();
  final items = <LogItem>[];
  final messages = <StringBuffer>[];
  final head = StringBuffer();
  for (final line in text.split('\n')) {
    final match = _painted.firstMatch(line);
    final name = match?[2] ?? match?[3];
    if (match != null && name != null) {
      final at = match[1] == null
          ? (time: DateTime.now().millisecondsSinceEpoch ~/ 1000, text: null)
          : _readTime(match[1]!, offsetMinutes);
      items.add(
        LogItem(
          id: -(items.length + 1),
          nickname: name,
          account: account(name),
          time: at.time,
          timeText: at.text,
          message: '',
        ),
      );
      messages.add(StringBuffer(match[4]!.trimLeft()));
    } else if (messages.isNotEmpty) {
      messages.last.write('\n$line');
    } else if (line.trim().isNotEmpty) {
      head.writeln(line);
    }
  }
  if (items.isEmpty) return null;
  return (
    head: '$head',
    items: [
      for (final (index, item) in items.indexed)
        item.copyWith(message: '${messages[index]}'.trimRight()),
    ],
  );
}

/// Recognises the format of a log and splits it into messages; null when it is
/// none of the known ones. Times are read in the core's time zone.
ParsedLog? parseLogText(String raw, int offsetMinutes) {
  final text = raw
      .replaceFirst('\uFEFF', '')
      .replaceAll(RegExp(r'\r\n?'), '\n');
  final account = _accountNumbers();
  return _readJson(text) ??
      _splitBy(text, _header, (match) {
        var name = match[1]!;
        var id = match[2];
        // Only "(账号) 时间": the account doubles as the name.
        if (id == null && RegExp(r'^\([^()]+\)$').hasMatch(name)) id = name;
        if (RegExp(r'^<.+>$').hasMatch(name) || id == name) name = _bare(name);
        return (
          name: name,
          account: id == null ? account(name) : _bare(id),
          at: _readTime('${match[3] ?? ''}${match[4]}', offsetMinutes),
          message: '',
        );
      }) ??
      _splitBy(
        text,
        _qqExport,
        (match) => (
          name: match[2]!,
          account: 'QQ:${_bare(match[3]!)}',
          at: _readTime(match[1]!, offsetMinutes),
          message: '',
        ),
      ) ??
      _splitBy(
        text,
        _sinaNya,
        (match) => (
          name: match[2]!,
          account: account(match[2]!),
          at: _readTime(match[1]!, offsetMinutes),
          message: match[3]!,
        ),
      ) ??
      _splitBy(
        text,
        _rendered,
        (match) => (
          name: match[2]!,
          account: match[3] == null
              ? account(match[2]!)
              : 'QQ:${_bare(match[3]!)}',
          at: _readTime(match[1] ?? '', offsetMinutes),
          message: match[4]!,
        ),
      ) ??
      _readFvtt(text, offsetMinutes) ??
      _readPainted(text, offsetMinutes);
}

String logText(String head, Iterable<LogItem> items, int offsetMinutes) {
  final out = StringBuffer(head);
  for (final item in items) {
    out
      ..write(item.nickname)
      ..write(item.account.isEmpty ? '' : '(${item.account})')
      ..write(' ${formatLogTime(item, offsetMinutes, LogTimeStyle.full)}\n')
      ..write('${item.message}\n\n');
  }
  return '$out';
}

/// The text does not say who is a dice bot. After an edit, this takes that
/// from the messages before it: first where the start and the end are
/// unchanged, then one by one in between. Added messages get ids below
/// [lowestId], and below those of [before].
List<LogItem> carryOver(
  List<LogItem> before,
  List<LogItem> after, {
  int lowestId = 0,
}) {
  (String, String, int, String?) header(LogItem item) =>
      (item.nickname, item.account, item.time, item.timeText);
  LogItem restore(LogItem old, LogItem item) =>
      old.message == item.message ? old : old.copyWith(message: item.message);

  final out = [...after];
  final shorter = before.length < after.length ? before.length : after.length;
  var start = 0;
  while (start < shorter && header(before[start]) == header(after[start])) {
    out[start] = restore(before[start], after[start]);
    start++;
  }
  var end = 0;
  while (end < shorter - start &&
      header(before[before.length - 1 - end]) ==
          header(after[after.length - 1 - end])) {
    end++;
    out[after.length - end] = restore(
      before[before.length - end],
      after[after.length - end],
    );
  }
  final left = <(String, String, int, String?), List<LogItem>>{};
  for (final item in before.sublist(start, before.length - end)) {
    (left[header(item)] ??= []).add(item);
  }
  var fresh = before.fold(
    lowestId,
    (low, item) => item.id < low ? item.id : low,
  );
  for (var i = start; i < after.length - end; i++) {
    final same = left[header(after[i])];
    out[i] = same == null || same.isEmpty
        ? after[i].copyWith(id: --fresh)
        : restore(same.removeAt(0), after[i]);
  }
  return out;
}

/// For a file: image paths on the core mean nothing to other programs.
String portableLogText(String text) => replaceLogImages(
  text,
  (code) =>
      code.startsWith('[图:') &&
          (logImageAddress(code)?.startsWith('/') ?? false)
      ? '[图片]'
      : code,
);

String logTextFileName(String name) {
  final safe = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001F]'), '_')
      .trim();
  return '${safe.isEmpty ? 'log' : safe}.txt';
}
