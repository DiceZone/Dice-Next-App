/// How a log message is cleaned up for display: images, mentions, commands and
/// out-of-character lines.
///
/// Ported from Dice-Next-WebUI `src/lib/log-render/message.ts`, which follows
/// TRPG-LogColorizer (MIT); keep the two in step.
library;

enum LogRole { host, player, dice, hidden }

/// Display options, named as in the WebUI (`log_viewer.opt_<name>`).
enum LogOption {
  commandHide(false),
  imageHide(false),
  facePrefixHide(true),
  offTopicHide(false),
  mathHide(false),
  timeHide(false),
  userIdHide(true),
  yearHide(true),
  textIndent(true);

  const LogOption(this.initial);
  final bool initial;

  static final Set<LogOption> defaults = {
    for (final option in values)
      if (option.initial) option,
  };
}

class LogItem {
  const LogItem({
    required this.id,
    required this.nickname,
    required this.account,
    required this.time,
    required this.message,
    this.timeText,
    this.isDice = false,
  });

  factory LogItem.fromJson(Map<dynamic, dynamic> json) => LogItem(
    id: (json['id'] as num).toInt(),
    nickname: '${json['nickname'] ?? ''}',
    account: '${json['IMUserId'] ?? ''}',
    time: (json['time'] as num?)?.toInt() ?? 0,
    message: '${json['message'] ?? ''}',
    isDice: json['isDice'] == true,
  );

  /// Messages the core does not know (imported or typed in) are negative.
  final int id;
  final String nickname;

  /// With the platform in front, such as `QQ:10001`.
  final String account;

  /// Unix seconds; 0 when the time could not be read, see [timeText].
  final int time;
  final String? timeText;
  final String message;
  final bool isDice;

  LogItem copyWith({int? id, String? nickname, String? message}) => LogItem(
    id: id ?? this.id,
    nickname: nickname ?? this.nickname,
    account: account,
    time: time,
    timeText: timeText,
    message: message ?? this.message,
    isDice: isDice,
  );
}

/// CQ codes (a summary may hold another pair of brackets), mirai codes and
/// `[图:address]`.
final _imageCode = RegExp(
  r'\[CQ:image,(?:[^[\]]|\[[^\]]*\])*\]|\[mirai:image:[^\]]+\]|\[(?:image|图):[^\]]+\]',
);

/// Codes other than images and mentions (faces, replies, files) are not shown.
final _otherCode = RegExp(
  r'\[CQ:(?!image,|at,)[^\]]*\]|\[mirai:(?!image:)[^\]]*\]',
);

/// Tag that official QQ bots put before images and stickers.
final _facePrefix = RegExp(r'<faceType\s*=\s*\d+\b[^<>]*>');

String _unescapeCq(String text) => text
    .replaceAll('&#44;', ',')
    .replaceAll('&#91;', '[')
    .replaceAll('&#93;', ']')
    .replaceAll('&amp;', '&');

String _qpic(String id) =>
    'https://gchat.qpic.cn/gchatpic_new/0/0-0-${id.replaceAll('-', '').toUpperCase()}/0?term=2';

final _unique = RegExp(r'(?:^|,)file_unique=([a-zA-Z0-9]{32})(?:,|$)');
final _file = RegExp(r'(?:^|,)file=(.*?)(?=,[A-Za-z_]+=|$)', dotAll: true);
final _url = RegExp(r'(?:^|,)url=(.*?)(?=,[A-Za-z_]+=|$)', dotAll: true);
final _guidFile = RegExp(r'^\{([A-Z0-9]+(?:-[A-Z0-9]+){4})\}');
final _hashFile = RegExp(r'([A-Za-z0-9]{32,64})\.[a-zA-Z]+$');
final _miraiId = RegExp(r'\{([A-Z0-9]+(?:-[A-Z0-9]+){4})\}');
final _webAddress = RegExp(r'^https?:\/\/[^\s]+$', caseSensitive: false);
final _coreAddress = RegExp(r'^\/api\/[^\s]+$');

/// Where an image code points: a web address or one of the core's own paths,
/// null for anything else.
String? logImageAddress(String code) {
  final body = code.substring(1, code.length - 1);
  String url;
  if (body.startsWith('CQ:image,')) {
    final unique = _unique.firstMatch(body);
    final file = _file.firstMatch(body)?[1] ?? '';
    final linked = _url.firstMatch(body)?[1] ?? '';
    final id = _guidFile.firstMatch(file) ?? _hashFile.firstMatch(file);
    url = linked.isNotEmpty
        ? linked
        : file.startsWith(RegExp('https?:'))
        ? file
        : unique != null
        ? _qpic(unique[1]!)
        : id != null
        ? _qpic(id[1]!)
        : '';
  } else if (body.startsWith('mirai:')) {
    final id = _miraiId.firstMatch(body);
    url = id == null ? '' : _qpic(id[1]!);
  } else {
    url = body.substring(body.indexOf(':') + 1);
  }
  url = _unescapeCq(url).replaceAll(RegExp(r'[\t\r\n]+'), '');
  return _webAddress.hasMatch(url) || _coreAddress.hasMatch(url) ? url : null;
}

/// Part of a cleaned-up message: text, or an image whose [image] is null when
/// its address cannot be used.
class LogSegment {
  const LogSegment.text(String this.text) : image = null;
  const LogSegment.image(this.image) : text = null;

  final String? text;
  final String? image;
}

List<LogSegment> splitLogImages(String message) {
  final out = <LogSegment>[];
  var last = 0;
  for (final match in _imageCode.allMatches(message)) {
    if (match.start > last) {
      out.add(LogSegment.text(message.substring(last, match.start)));
    }
    out.add(LogSegment.image(logImageAddress(match[0]!)));
    last = match.end;
  }
  if (last < message.length) out.add(LogSegment.text(message.substring(last)));
  return out;
}

String replaceLogImages(String text, String Function(String code) replace) =>
    text.replaceAllMapped(_imageCode, (match) => replace(match[0]!));

/// Account → name. Logs write accounts with the platform (`QQ:123`), mentions
/// only the number, so both are listed.
Map<String, String> logAccountNames(
  Iterable<({String name, String account})> characters,
) {
  final names = <String, String>{};
  for (final (:name, :account) in characters) {
    if (account.isEmpty) continue;
    names.putIfAbsent(account, () => name);
    names.putIfAbsent(
      account.replaceFirst(RegExp(r'^[A-Za-z-]+:'), ''),
      () => name,
    );
  }
  return names;
}

final _doubleMention = RegExp(
  r'(\[CQ:at,[^\]]*qq=(\w+)[^\]]*\]) \[CQ:at,[^\]]*qq=\2[^\]]*\]',
);
final _mention = RegExp(r'\[CQ:at,([^\]]+)\]');
final _discordMention = RegExp(r'<@!?(\w+)>');
final _kookMention = RegExp(r'\(met\)(\w+)\(met\)');

String _showMentions(String message, Map<String, String> names) {
  var text = message;
  if (text.contains('[CQ:at,')) {
    // A QQ reply mentions the same account twice in a row.
    text = text.replaceAllMapped(_doubleMention, (match) => match[1]!);
    text = text.replaceAllMapped(_mention, (match) {
      final fields = <String, String>{};
      for (final part in match[1]!.split(',')) {
        final at = part.indexOf('=');
        if (at > 0) {
          fields[part.substring(0, at).trim()] = _unescapeCq(
            part.substring(at + 1),
          );
        }
      }
      final id = fields['qq'] ?? '';
      final written = fields['name'] ?? '';
      return '@${names[id] ?? (written.isEmpty ? id : written).replaceFirst(RegExp('^@'), '')}';
    });
  }
  String named(Match match) =>
      names.containsKey(match[1]) ? '@${names[match[1]]}' : match[0]!;
  if (text.contains('<@')) text = text.replaceAllMapped(_discordMention, named);
  if (text.contains('(met)')) text = text.replaceAllMapped(_kookMention, named);
  return text;
}

final _offTopic = RegExp(r'^\s*(?:@\S+\s+)*[（(].*', multiLine: true);
final _command = RegExp(r'^[.。/](?![.。/])[\s\S]*$');

/// Cleans up one message. The result may still hold image codes, for
/// [splitLogImages]; an empty one is not shown.
String formatLogMessage(
  String raw, {
  required bool isDice,
  required Set<LogOption> options,
  required Map<String, String> names,
}) {
  var text = raw;
  if (options.contains(LogOption.facePrefixHide) &&
      text.contains('<faceType')) {
    text = text.replaceAll(_facePrefix, '');
  }
  if (text.contains('[')) {
    if (options.contains(LogOption.imageHide)) {
      text = text.replaceAll(_imageCode, '');
    }
    text = text.replaceAll(_otherCode, '');
  }
  text = _showMentions(text, names);
  if (options.contains(LogOption.offTopicHide) && !isDice) {
    text = text.replaceAll(_offTopic, '');
  }
  if (options.contains(LogOption.commandHide)) {
    text = text.replaceFirst(_command, '');
  }
  // Dice replies write names as <希亚>; the brackets are not shown.
  if (isDice && text.contains('<')) {
    for (final name in names.values.toSet()) {
      text = text.replaceAll('<$name>', name);
    }
  }
  return text.trim();
}

const _newQqHost = 'multimedia.nt.qq.com.cn';
final _keyedQpic = RegExp(r'gchat\.qpic\.cn.*[?&]appid=140[67]\b');

/// Whether [url] opens only with a key; the one saved in the log lasts about
/// an hour.
bool logImageNeedsKey(String url) =>
    url.contains(_newQqHost) || _keyedQpic.hasMatch(url);

/// Puts the current key, from `/api/logs/image-keys`, into an address that
/// needs one.
String withLogImageKey(String url, Map<dynamic, dynamic>? keys) {
  if (keys == null || !logImageNeedsKey(url)) return url;
  final target = Uri.tryParse(url);
  if (target == null) return url;
  String bare(String name) =>
      '${keys[name] ?? ''}'.trim().replaceFirst(RegExp('^&rkey='), '');
  final group = target.queryParameters['appid'] == '1407';
  final first = bare(group ? 'group_rkey' : 'private_rkey');
  final key = first.isNotEmpty
      ? first
      : bare(group ? 'private_rkey' : 'group_rkey');
  if (key.isEmpty) return url;
  return target
      .replace(
        scheme: 'https',
        host: _newQqHost,
        queryParameters: {...target.queryParameters, 'rkey': key},
      )
      .toString();
}
