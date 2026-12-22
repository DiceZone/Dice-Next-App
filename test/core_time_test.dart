import 'package:dice_next_app/utils/core_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => CoreTime.offsetMinutes = null);

  test('stored times are UTC, shown at the offset chosen in the core', () {
    CoreTime.offsetMinutes = 480;
    for (final value in [
      '2026-12-22T18:24:14',
      '2026-12-22 18:24:14',
      '2026-12-22T18:24:14.200Z',
      '2026-12-22T19:24:14+01:00',
      1797963854,
      1797963854000,
      '1797963854',
    ]) {
      expect(CoreTime.format(value), '2026-12-23 02:24:14', reason: '$value');
    }
    CoreTime.offsetMinutes = -210;
    expect(
      CoreTime.format('2026-12-22T18:24:14', CoreTimeStyle.minute),
      '2026-12-22 14:54',
    );
    expect(CoreTime.format(1797963854, CoreTimeStyle.clock), '14:54:14');
  });

  test('text that is no time stays as it is', () {
    CoreTime.offsetMinutes = 480;
    expect(CoreTime.format(null), '');
    expect(CoreTime.format('2026-12-22'), '2026-12-22');
    expect(CoreTime.format('unknown but long text'), 'unknown but long text');
    expect(CoreTime.wall(0), isNull);
  });

  test('only a changed, readable reply counts as an update', () {
    expect(CoreTime.update({'effective_offset_minutes': 540}), isTrue);
    expect(CoreTime.update({'effective_offset_minutes': 540}), isFalse);
    expect(CoreTime.update({'offset_minutes': null}), isFalse);
    expect(CoreTime.update(null), isFalse);
    expect(CoreTime.offsetMinutes, 540);
  });

  test('without a reply the device time zone is used', () {
    final time = DateTime.utc(2026, 12, 22, 18, 24, 14);
    expect(
      CoreTime.format(time.toIso8601String()),
      time.toLocal().toString().substring(0, 19),
    );
  });
}
