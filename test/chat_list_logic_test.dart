import 'package:dice_next_app/state/conversation_activity.dart';
import 'package:dice_next_app/widgets/entity_avatar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('entityAvatarUrl matches the WebUI rule', () {
    test('QQ groups and users get qlogo pictures', () {
      expect(entityAvatarUrl(group: true, id: '123456', platform: 'onebot_v11'),
          'https://p.qlogo.cn/gh/123456/123456/100');
      expect(entityAvatarUrl(group: false, id: '10001', platform: 'qq'),
          'https://q1.qlogo.cn/g?b=qq&nk=10001&s=100');
    });

    test('an explicit avatar URL wins', () {
      expect(
          entityAvatarUrl(
              group: false,
              id: '10001',
              platform: 'onebot_v11',
              avatarUrl: 'https://example.test/a.png'),
          'https://example.test/a.png');
    });

    test('official bot users use their binding, OpenIDs get nothing', () {
      expect(
          entityAvatarUrl(
            group: false,
            id: 'ABCDEF',
            platform: 'qq_official',
            bindings: [
              {
                'adapterType': 'qq_official',
                'adapterAccount': '102000001',
                'endpointId': '0123456789abcdef0123456789abcdef',
              }
            ],
          ),
          'https://q.qlogo.cn/qqapp/102000001/0123456789abcdef0123456789abcdef/100');
      expect(entityAvatarUrl(group: true, id: '123456', platform: 'qq_official'),
          isNull);
      expect(
          entityAvatarUrl(
              group: false, id: '10001', platform: 'onebot_v11', virtualId: true),
          isNull);
    });
  });

  group('ConversationActivity', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('newest activity first, pinned above everything', () async {
      final a = ConversationActivity();
      await a.load();
      a.note('group:qq:1', 100);
      a.note('group:qq:2', 300);
      a.note('player:qq:3', 200);
      final ids = ['group:qq:1', 'group:qq:2', 'player:qq:3']
        ..sort(a.compare);
      expect(ids, ['group:qq:2', 'player:qq:3', 'group:qq:1']);
      await a.togglePin('group:qq:1');
      ids.sort(a.compare);
      expect(ids.first, 'group:qq:1');
    });

    test('a removed chat comes back only with a newer message', () async {
      final a = ConversationActivity();
      await a.load();
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      a.note('group:qq:1', now - 60);
      expect(a.isActive('group:qq:1'), isTrue);
      await a.dismiss('group:qq:1');
      expect(a.isActive('group:qq:1'), isFalse);
      a.note('group:qq:1', now + 5);
      expect(a.isActive('group:qq:1'), isTrue);
    });

    test('pins and removals survive a reload', () async {
      final a = ConversationActivity();
      await a.load();
      await a.togglePin('group:qq:7');
      a.note('player:qq:8', 10);
      await a.dismiss('player:qq:8');
      final b = ConversationActivity();
      await b.load();
      b.note('player:qq:8', 10);
      expect(b.isPinned('group:qq:7'), isTrue);
      expect(b.isActive('player:qq:8'), isFalse);
    });

    test('times parse from seconds, milliseconds and date strings', () {
      expect(ConversationActivity.parseTime(1700000000), 1700000000);
      expect(ConversationActivity.parseTime(1700000000123), 1700000000);
      expect(ConversationActivity.parseTime('2026-12-02 08:30:00'), isNotNull);
      expect(ConversationActivity.parseTime('2026-12-02'), isNotNull);
      expect(ConversationActivity.parseTime(''), isNull);
      expect(ConversationActivity.parseTime(null), isNull);
    });
  });
}
