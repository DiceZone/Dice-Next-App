/// Remembers which reads failed while a page loaded its settings.
///
/// Pages fill their form from many independent requests and fall back to
/// default values when one of them fails. Saving such a form would write those
/// defaults over the real configuration on the core, so every save first asks
/// [failed] whether the data it writes back was actually read.
class LoadTracker {
  static const String _everything = '*';

  final Set<String> _failed = <String>{};

  bool get hasFailures => _failed.isNotEmpty;

  /// Whether [source] (an API path; any query string is ignored) failed to load.
  bool failed(String source) =>
      _failed.contains(_everything) || _failed.contains(_key(source));

  /// Runs [future]; on error records [source] as failed and yields [fallback].
  Future<T> track<T>(String source, Future<T> future, T fallback) {
    final key = _key(source);
    return future.then<T>(
      (value) {
        _failed.remove(key);
        return value;
      },
      onError: (Object _) {
        _failed.add(key);
        return fallback;
      },
    );
  }

  /// Marks every source as failed, for a load that broke before it finished.
  void failAll() => _failed.add(_everything);

  /// Clears the failures of [sources], or of everything when omitted.
  void reset([Iterable<String>? sources]) {
    if (sources == null) {
      _failed.clear();
      return;
    }
    _failed.remove(_everything);
    for (final s in sources) {
      _failed.remove(_key(s));
    }
  }

  static String _key(String source) {
    final q = source.indexOf('?');
    return q < 0 ? source : source.substring(0, q);
  }
}
