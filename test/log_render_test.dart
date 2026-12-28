import 'dart:convert';

import 'package:dice_next_app/log_render/log_message.dart';
import 'package:dice_next_app/log_render/log_model.dart';
import 'package:dice_next_app/log_render/log_tex.dart';
import 'package:dice_next_app/log_render/log_text.dart';
import 'package:flutter_test/flutter_test.dart';

// The WebUI has the same cases in tests/unit/log-render.test.ts.
const _offset = 480;
const _noon = 1798430400; // 2026-12-28 12:00:00 (UTC+8)

LogItem _item(
  int id,
  String nickname,
  String account,
  String message, [
  bool isDice = false,
]) => LogItem.fromJson({
  'id': id,
  'nickname': nickname,
  'IMUserId': account,
  'time': _noon + id,
  'message': message,
  'isDice': isDice,
});

String _shown(
  String text, {
  Set<LogOption> add = const {},
  bool dice = false,
  Map<String, String> names = const {},
}) => formatLogMessage(
  text,
  isDice: dice,
  options: {...LogOption.defaults, ...add},
  names: names,
);

List<Object?> _parts(String text) => [
  for (final part in splitLogImages(text)) part.text ?? (image: part.image),
];

List<(String, String, int, String)> _plain(Iterable<LogItem> items) => [
  for (final item in items)
    (item.nickname, item.account, item.time, item.message),
];

void main() {
  group('messages', () {
    test('only web and panel addresses are accepted for images', () {
      expect(
        logImageAddress(
          '[CQ:image,file=https://example.com/a.png?x=1&amp;y=2]',
        ),
        'https://example.com/a.png?x=1&y=2',
      );
      expect(
        logImageAddress(
          '[CQ:image,file=a.png,url=https://example.com/b.png,subType=0]',
        ),
        'https://example.com/b.png',
      );
      expect(
        logImageAddress('[图:/api/logs/images/log1_a%20b.png]'),
        '/api/logs/images/log1_a%20b.png',
      );
      for (final code in [
        '[图:javascript:alert(1)]',
        '[图:data:text/html,x]',
        '[图:../../config.json]',
        '[图://evil.example/a.png]',
        '[图:file:///C:/a.png]',
      ]) {
        expect(logImageAddress(code), isNull, reason: code);
      }
    });

    test('text and images are split, also with brackets in the summary', () {
      expect(
        _parts('看[CQ:image,summary=[动画表情],file=https://example.com/a.png]完'),
        ['看', (image: 'https://example.com/a.png'), '完'],
      );
      expect(_parts('[图片]'), ['[图片]']);
    });

    test('mentions are replaced and names in dice replies lose brackets', () {
      final names = logAccountNames([(name: '阿澈', account: 'QQ:10001')]);
      expect(
        _shown(
          '[CQ:reply,id=5][CQ:at,qq=10001] [CQ:at,qq=10001] 过来[CQ:face,id=1]',
          names: names,
        ),
        '@阿澈 过来',
      );
      expect(_shown('[CQ:at,qq=2,name=@路人]', names: names), '@路人');
      expect(_shown('<阿澈>掷出了 35', dice: true, names: names), '阿澈掷出了 35');
      expect(_shown('<阿澈>掷出了 35', names: names), '<阿澈>掷出了 35');
    });

    test('display options apply', () {
      const commands = {LogOption.commandHide};
      const offTopic = {LogOption.offTopicHide};
      expect(_shown('.ra侦查', add: commands), '');
      expect(_shown('……沉默', add: commands), '……沉默');
      expect(_shown('。。。', add: commands), '。。。');
      expect(_shown('（等我）\n推开门', add: offTopic), '推开门');
      expect(_shown('（骰娘说明）', add: offTopic, dice: true), '（骰娘说明）');
      expect(
        _shown('看[图:/api/logs/images/a.png]', add: {LogOption.imageHide}),
        '看',
      );
      expect(_shown('<faceType=1,faceId="",ext="a">你好'), '你好');
    });

    test('only QQ images that need a key get the current one', () {
      const keys = {'private_rkey': '&rkey=P', 'group_rkey': '&rkey=G'};
      expect(
        withLogImageKey(
          'https://multimedia.nt.qq.com.cn/download?appid=1407&fileid=x&rkey=old',
          keys,
        ),
        contains('rkey=G'),
      );
      expect(
        withLogImageKey(
          'https://gchat.qpic.cn/download?appid=1406&fileid=x',
          keys,
        ),
        matches(r'^https://multimedia\.nt\.qq\.com\.cn/.*rkey=P$'),
      );
      expect(
        withLogImageKey('https://example.com/a.png', keys),
        'https://example.com/a.png',
      );
    });
  });

  group('characters', () {
    final doc = const LogDocument().withItems([
      _item(1, '希亚', 'QQ:1', '开始'),
      _item(2, '阿澈', 'QQ:2', '<阿澈>来了'),
      _item(3, '阿澈二号', 'QQ:2', '换名字'),
      _item(4, '骰娘', 'QQ:9', '<阿澈>成功', true),
      _item(5, 'ob路人', 'QQ:3', '围观'),
    ], {});
    List<String> names(LogDocument doc) => [
      for (final row in doc.rows(LogOption.defaults)) row.who.name,
    ];

    test('dice come first, observers are hidden, colours go by name', () {
      expect(
        [for (final who in doc.characters) (who.name, who.role)],
        [
          ('骰娘', LogRole.dice),
          ('希亚', LogRole.player),
          ('阿澈', LogRole.player),
          ('阿澈二号', LogRole.player),
          ('ob路人', LogRole.hidden),
        ],
      );
      expect(names(doc), ['希亚', '阿澈', '阿澈二号', '骰娘']);
      final colors = {'希亚': 0x123456};
      final again = const LogDocument().withItems(doc.items, colors);
      expect(
        again.characters.firstWhere((who) => who.name == '希亚').color,
        0x123456,
      );
      expect(colors, hasLength(5));
    });

    test('linked accounts are one character, without chains', () {
      final [_, host, first, second, _] = [
        for (final who in doc.characters) who.key,
      ];
      expect(doc.hasSameAccount, isTrue);
      expect(names(doc.linkSameAccount()), ['希亚', '阿澈', '阿澈', '骰娘']);
      final chained = doc.link(second, first).link(first, host);
      expect(chained.links, {second: host, first: host});
      expect(chained.link(host, second).links, chained.links);
      expect(chained.unlink(second).links, {first: host});
    });

    test('renaming changes mentions; removing takes the messages along', () {
      final key = doc.characters[2].key;
      final renamed = doc.rename(key, '阿澄');
      expect(
        [for (final item in renamed.items) item.message],
        ['开始', '<阿澄>来了', '换名字', '<阿澄>成功', '围观'],
      );
      expect(names(renamed), ['希亚', '阿澄', '阿澈二号', '骰娘']);
      expect(doc.rename(key, '阿澈二号').characters, hasLength(4));
      expect(doc.removeCharacter(key).items, hasLength(4));
    });
  });

  test('formulas are found and can be shown as text', () {
    final found = findMath(r'花费 $5 和 $6，结果 $a+b$ 与 $$\boxed{35}$$');
    expect(
      [for (final math in found) (math.tex, math.display)],
      [('a+b', false), (r'\boxed{35}', true)],
    );
    expect(stripMath(r'结果 $\boxed{35 \le 60}$'), '结果 35≤60');
  });

  group('text', () {
    test('times use the panel time zone and are read back unchanged', () {
      final items = [
        _item(1, '希亚(KP)', 'QQ:1', '第一行\n第二行'),
        _item(2, '骰娘', 'QQ:9', '35/60 成功', true),
      ];
      expect(
        formatLogTime(items.first, _offset, LogTimeStyle.full),
        '2026/12/28 12:00:01',
      );
      final parsed = parseLogText(logText('', items, _offset), _offset)!;
      expect(_plain(parsed.items), _plain(items));
      final kept = carryOver(items, parsed.items);
      expect(
        [for (final item in kept) (item.id, item.isDice)],
        [(1, false), (2, true)],
      );
    });

    test('dice marks survive an edit; added messages get unused ids', () {
      final items = [
        _item(1, '希亚', 'QQ:1', '一'),
        _item(2, '骰娘', 'QQ:9', '二', true),
        _item(3, '希亚', 'QQ:1', '三'),
      ];
      final edited = parseLogText(
        '${logText('', [items[0]], _offset)}'
        '小满(QQ:5) 2026/12/28 12:30:00\n插一句\n\n'
        '${logText('', [items[1].copyWith(message: '改过')], _offset)}',
        _offset,
      )!;
      List<(int, String, bool)> result({int lowestId = 0}) => [
        for (final item in carryOver(items, edited.items, lowestId: lowestId))
          (item.id, item.message, item.isDice),
      ];
      expect(result(), [(1, '一', false), (-1, '插一句', false), (2, '改过', true)]);
      expect(result(lowestId: -7)[1].$1, -8);
    });

    for (final (format, text, speakers) in [
      (
        'QQ export',
        '2026-12-28 12:00:00 希亚(10001)\n你好\n\n'
            '2026-12-28 12:00:05 阿澈<a@example.com>\n在',
        ['希亚', '阿澈'],
      ),
      (
        'SealDice JSON',
        jsonEncode({
          'version': 105,
          'items': [
            {
              'nickname': '希亚',
              'IMUserId': 'QQ:1',
              'time': _noon,
              'message': '你好',
              'isDice': false,
            },
          ],
        }),
        ['希亚'],
      ),
      (
        'SinaNya',
        '<2026-12-28 12:00:00.0>  [希亚]:  你好\n'
            '<2026-12-28 12:00:05.0>  [阿澈]:  在',
        ['希亚', '阿澈'],
      ),
      (
        'rendered text',
        '2026/12/28 12:00:00<希亚(10001)>:你好\n2026/12/28 12:00:05<阿澈>:在',
        ['希亚', '阿澈'],
      ),
      (
        'Foundry VTT',
        '[12/28/2026, 12:00:00 PM] 希亚\n你好\n---------------------------\n'
            '[12/28/2026, 12:00:05 PM] 阿澈\n在',
        ['希亚', '阿澈'],
      ),
    ]) {
      test('$format is read', () {
        final items = parseLogText(text, _offset)!.items;
        expect([for (final item in items) item.nickname], speakers);
        expect((items.first.message, items.first.time), ('你好', _noon));
      });
    }

    test('text without speakers is refused; files are portable', () {
      expect(parseLogText('只是一段普通的文字', _offset), isNull);
      expect(
        portableLogText(
          '[图:/api/logs/images/a.png][图:https://example.com/a.png]',
        ),
        '[图片][图:https://example.com/a.png]',
      );
      expect(logTextFileName('第一幕: 港口/灯塔'), '第一幕_ 港口_灯塔.txt');
    });
  });
}
