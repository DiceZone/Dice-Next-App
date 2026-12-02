import 'package:dice_next_app/state/conversation_activity.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('unread counts incoming messages after the read mark', () async {
    SharedPreferences.setMockInitialValues({'chat.active.unread_since': 100});
    final a = ConversationActivity();
    await a.load();

    a.setIncoming('group:qq:1', [130, 120, 110, 90]);
    expect(a.unread('group:qq:1'), 3, reason: 'messages before first run are read');

    await a.markRead('group:qq:1');
    expect(a.unread('group:qq:1'), 0);

    a.setIncoming('group:qq:1', [150, 140, 130, 120]);
    expect(a.unread('group:qq:1'), 2);
    expect(a.unread('group:qq:2'), 0);
  });

  test('read marks survive a reload', () async {
    SharedPreferences.setMockInitialValues({'chat.active.unread_since': 100});
    final first = ConversationActivity();
    await first.load();
    first.setIncoming('player:qq:7', [200]);
    await first.markRead('player:qq:7');

    final second = ConversationActivity();
    await second.load();
    second.setIncoming('player:qq:7', [210, 200]);
    expect(second.unread('player:qq:7'), 1);
  });

  test('setLatest replaces the preview at the same time', () async {
    SharedPreferences.setMockInitialValues({});
    final a = ConversationActivity();
    await a.load();
    a.setLatest('group:qq:1', 100, '希亞: .r');
    a.setLatest('group:qq:1', 100, '骰娘回覆');
    expect(a.preview('group:qq:1'), '骰娘回覆');
    expect(a.lastAt('group:qq:1'), 100);
  });
}
