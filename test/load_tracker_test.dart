import 'package:dice_next_app/utils/load_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a failed read is remembered and yields the fallback', () async {
    final loads = LoadTracker();
    final value = await loads.track<Map<String, dynamic>>(
      '/api/system/censor',
      Future<Map<String, dynamic>>.error(Exception('offline')),
      const {},
    );
    expect(value, isEmpty);
    expect(loads.hasFailures, isTrue);
    expect(loads.failed('/api/system/censor'), isTrue);
    expect(loads.failed('/api/system/autostart'), isFalse);
  });

  test('a query string does not hide a failure from the save path', () async {
    final loads = LoadTracker();
    await loads.track('/api/system/events?scope=global',
        Future<Object>.error(Exception('500')), const {});
    expect(loads.failed('/api/system/events'), isTrue);
    expect(loads.failed('/api/system/events?scope=adapter&target=x'), isTrue);
  });

  test('a later successful read clears the failure', () async {
    final loads = LoadTracker();
    await loads.track('/api/system/ai', Future<Object>.error(Exception()), const {});
    await loads.track('/api/system/ai', Future<Object>.value({'models': []}), const {});
    expect(loads.failed('/api/system/ai'), isFalse);
    expect(loads.hasFailures, isFalse);
  });

  test('a load that broke before finishing blocks every save until reset', () {
    final loads = LoadTracker()..failAll();
    expect(loads.failed('/api/anything'), isTrue);
    loads.reset();
    expect(loads.hasFailures, isFalse);
  });
}
