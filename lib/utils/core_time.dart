enum CoreTimeStyle { full, minute, clock }

/// Shows times from the core in the time zone chosen in its settings, which
/// may differ from this device's.
abstract final class CoreTime {
  /// Minutes east of UTC; null until the connected core has answered.
  static int? offsetMinutes;

  static final _zoneSuffix = RegExp(r'(?:[zZ]|[+-]\d{2}:?\d{2})$');

  /// Accepts the reply of `/api/system/timezone`; false when nothing changed.
  static bool update(Object? reply) {
    final raw = reply is Map ? reply['effective_offset_minutes'] : null;
    if (raw is! num || !raw.isFinite || raw.toInt() == offsetMinutes) {
      return false;
    }
    offsetMinutes = raw.toInt();
    return true;
  }

  /// The wall clock of the core, as a UTC [DateTime] whose fields are local
  /// to the core. Null when [raw] is no time.
  ///
  /// The core stores UTC and often leaves the zone out, which
  /// [DateTime.parse] would read as local.
  static DateTime? wall(Object? raw) {
    final text = '${raw ?? ''}'.trim();
    final epoch = raw is num ? raw : num.tryParse(text);
    DateTime? time;
    if (epoch != null) {
      if (!epoch.isFinite || epoch <= 0 || epoch > 8640000000000000) {
        return null;
      }
      time = DateTime.fromMillisecondsSinceEpoch(
        (epoch > 100000000000 ? epoch : epoch * 1000).toInt(),
        isUtc: true,
      );
    } else if (text.length >= 16) {
      time = DateTime.tryParse(
        _zoneSuffix.hasMatch(text) ? text : '${text}Z',
      )?.toUtc();
    }
    if (time == null) return null;
    final offset = offsetMinutes ?? time.toLocal().timeZoneOffset.inMinutes;
    return time.add(Duration(minutes: offset));
  }

  static DateTime now() => wall(DateTime.now().millisecondsSinceEpoch)!;

  /// Text that is no time is returned unchanged.
  static String format(
    Object? raw, [
    CoreTimeStyle style = CoreTimeStyle.full,
  ]) {
    final time = wall(raw);
    if (time == null) return '${raw ?? ''}'.trim();
    final text = time.toIso8601String();
    return switch (style) {
      CoreTimeStyle.full => text.substring(0, 19).replaceFirst('T', ' '),
      CoreTimeStyle.minute => text.substring(0, 16).replaceFirst('T', ' '),
      CoreTimeStyle.clock => text.substring(11, 19),
    };
  }
}
