/// Compatibility between this App and the core it is connected to.
///
/// The core reports `api_level` and `min_client_api_level` in
/// `/api/system/status` (see `kApiLevel` in the core's `common/version.h`).
/// Cores before that report neither and count as level 0.
library;

/// The core API level this App was written against. Raise it to the core's
/// `kApiLevel` when the App starts using something that level added.
const int kAppApiLevel = 11;

/// The oldest core API level this App works with in full. Older cores keep
/// working; the App asks the user to update the core.
const int kMinCoreApiLevel = 0;

enum CompatNotice {
  none,

  /// The core no longer serves this App correctly.
  updateApp,

  /// The core lacks something this App uses.
  updateCore,
}

/// [missingEndpoint] is set once the core answered an App request with "no
/// such API". Which side is behind then follows from the API levels.
CompatNotice compatNotice({
  required int? coreApiLevel,
  required int? minClientApiLevel,
  bool missingEndpoint = false,
}) {
  final core = coreApiLevel ?? 0;
  if ((minClientApiLevel ?? 0) > kAppApiLevel) return CompatNotice.updateApp;
  if (core < kMinCoreApiLevel) return CompatNotice.updateCore;
  if (missingEndpoint) {
    return core < kAppApiLevel ? CompatNotice.updateCore : CompatNotice.updateApp;
  }
  return CompatNotice.none;
}
