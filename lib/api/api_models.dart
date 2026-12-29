import '../l10n/app_localizations.dart';
import 'generated/core_wire.g.dart';
// Typed API models aligned with Dice-Next C++ server responses (beta.992+).

class AuthStatus {
  const AuthStatus({
    required this.required,
    required this.authed,
    required this.needSetup,
    required this.passwordless,
    required this.role,
    this.setupOnDevice = false,
    this.hasPassword = true,
    this.nonstandardPassword,
    this.identityLabel,
    this.ssoProviders = const [],
    this.ssoApp = false,
  });

  final bool required;
  final bool authed;
  final bool needSetup;
  final bool setupOnDevice;
  final bool passwordless;
  final String role;
  final bool hasPassword;

  /// Whether the panel password contains characters the login field refuses:
  /// `yes`, `no`, or `unknown` when the core stores only a hash it has not seen
  /// typed yet. Null from cores that do not report it (3.1.4 and earlier).
  final String? nonstandardPassword;
  final String? identityLabel;

  /// Third-party accounts the login page offers.
  final List<SsoProviderWire> ssoProviders;

  /// Whether the core can hand a third-party sign-in to an App.
  final bool ssoApp;

  factory AuthStatus.fromJson(Map<String, dynamic> json) {
    final w = AuthStatusWire.fromJson(json);
    final needSetup = w.needSetup ?? false;
    final setupOnDevice = w.setupOnDevice ?? false;
    return AuthStatus(
      required: w.required ?? false,
      authed: w.authed ?? false,
      needSetup: needSetup,
      setupOnDevice: setupOnDevice,
      passwordless: w.passwordless ?? false,
      role: w.role ?? 'none',
      // Prefer the core's explicit has_password flag; fall back for older cores.
      hasPassword: w.hasPassword ?? (!needSetup && !setupOnDevice),
      nonstandardPassword: w.nonstandardPassword,
      identityLabel: w.identity?.label,
      ssoProviders: [
        for (final p in w.sso ?? const <SsoProviderWire>[])
          if ((p.id ?? '').isNotEmpty) p,
      ],
      ssoApp: w.ssoApp ?? false,
    );
  }
}

class LoginResult {
  const LoginResult({
    required this.ok,
    this.mustChangePassword = false,
    this.rateLimited = false,
    this.wrongPassword = false,
    this.errorMessage,
  });

  final bool ok;
  final bool mustChangePassword;
  final bool rateLimited;
  final bool wrongPassword;
  final String? errorMessage;
}

/// Response from POST /api/test/message (reads top-level fields, not `data`).
class PlaygroundReply {
  const PlaygroundReply({
    required this.reply,
    required this.markdown,
    required this.matched,
    this.error,
    this.segments = const [],
  });

  final String reply;
  final bool markdown;
  final bool matched;
  final String? error;
  final List<String> segments;

  factory PlaygroundReply.fromJson(Map<String, dynamic> json) {
    final rawSegments = json['segments'];
    final segments = rawSegments is List
        ? rawSegments.map((e) => e.toString()).toList()
        : const <String>[];
    return PlaygroundReply(
      reply: json['reply'] as String? ?? '',
      markdown: json['markdown'] == true,
      matched: json['matched'] == true,
      error: json['error'] as String?,
      segments: segments,
    );
  }
}

class DiskInfo {
  const DiskInfo({
    required this.mount,
    required this.label,
    required this.fs,
    required this.model,
    required this.totalGb,
    required this.usedGb,
    required this.load,
    this.path,
  });

  final String? path;
  final String mount;
  final String label;
  final String fs;
  final String model;
  final double totalGb;
  final double usedGb;
  final double load;

  factory DiskInfo.fromJson(Map<String, dynamic> json) {
    return DiskInfo(
      path: json['path'] as String?,
      mount: json['mount'] as String? ?? '',
      label: json['label'] as String? ?? '',
      fs: json['fs'] as String? ?? '',
      model: json['model'] as String? ?? '',
      totalGb: (json['total_gb'] as num?)?.toDouble() ?? 0,
      usedGb: (json['used_gb'] as num?)?.toDouble() ?? 0,
      load: (json['load'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// One time-series sample from backend `/api/system/sysinfo`: `[unixSec, cpuPct, memPct]`.
class SystemHistorySample {
  const SystemHistorySample({
    required this.timestampSec,
    required this.cpuLoad,
    required this.memLoad,
    this.swapLoad,
  });

  final int timestampSec;
  final double cpuLoad;
  final double memLoad;
  final double? swapLoad;
}

class SystemHistory {
  const SystemHistory({
    required this.interval,
    required this.window,
    required this.samples,
  });

  final int interval;
  final int window;
  final List<SystemHistorySample> samples;

  factory SystemHistory.fromJson(Map<String, dynamic> json) {
    // Swap capacity can grow or shrink, so use the capacity at sample time.
    final swap = <int, double>{};
    if (json['resources'] case final List resources) {
      for (final row in resources) {
        if (row case {'t': int t, 'swap_used_mb': num used, 'swap_total_mb': num total}
            when total > 0 && used >= 0) {
          swap[t] = used * 100 / total;
        }
      }
    }
    final rawSamples = json['samples'];
    final samples = <SystemHistorySample>[];
    if (rawSamples is List) {
      for (final item in rawSamples) {
        if (item is List && item.length >= 3) {
          final t = (item[0] as num?)?.toInt();
          final cpu = (item[1] as num?)?.toDouble();
          final mem = (item[2] as num?)?.toDouble();
          if (t != null && cpu != null && mem != null) {
            samples.add(SystemHistorySample(
              timestampSec: t,
              cpuLoad: cpu,
              memLoad: mem,
              swapLoad: swap[t],
            ));
          }
        }
      }
    }
    return SystemHistory(
      interval: (json['interval'] as num?)?.toInt() ?? 5,
      window: (json['window'] as num?)?.toInt() ?? 600,
      samples: samples,
    );
  }
}

class SystemInfo {
  const SystemInfo({
    required this.os,
    required this.osId,
    required this.cpuModel,
    required this.cpuCores,
    required this.cpuPhysical,
    required this.cpuMhz,
    required this.cpuLoad,
    required this.memTotalMb,
    required this.memUsedMb,
    required this.memLoad,
    required this.procMemMb,
    required this.disks,
    this.memSpeedMhz,
    this.performance,
    this.history,
  });

  final String os;
  final String osId;
  final String cpuModel;
  final int cpuCores;
  final int cpuPhysical;
  final double cpuMhz;
  final double cpuLoad;
  final double memTotalMb;
  final double memUsedMb;
  final double memLoad;
  final double procMemMb;
  final int? memSpeedMhz;
  final List<DiskInfo> disks;
  final SystemHistory? history;
  final PerformanceSnapshotWire? performance;

  factory SystemInfo.fromJson(Map<String, dynamic> json) {
    final rawDisks = json['disks'];
    final disks = rawDisks is List
        ? rawDisks
            .whereType<Map<String, dynamic>>()
            .map(DiskInfo.fromJson)
            .toList()
        : const <DiskInfo>[];
    final rawHistory = json['history'];
    return SystemInfo(
      os: json['os'] as String? ?? '',
      osId: json['os_id'] as String? ?? 'server',
      cpuModel: json['cpu_model'] as String? ?? '',
      cpuCores: (json['cpu_cores'] as num?)?.toInt() ?? 0,
      cpuPhysical: (json['cpu_physical'] as num?)?.toInt() ?? 0,
      cpuMhz: (json['cpu_mhz'] as num?)?.toDouble() ?? 0,
      cpuLoad: (json['cpu_load'] as num?)?.toDouble() ?? -1,
      memTotalMb: (json['mem_total_mb'] as num?)?.toDouble() ?? 0,
      memUsedMb: (json['mem_used_mb'] as num?)?.toDouble() ?? 0,
      memLoad: (json['mem_load'] as num?)?.toDouble() ?? 0,
      procMemMb: (json['proc_mem_mb'] as num?)?.toDouble() ?? 0,
      memSpeedMhz: (json['mem_speed_mhz'] as num?)?.toInt(),
      disks: disks,
      // Only retain the compact dashboard history, not two copies of every point.
      performance: PerformanceSnapshotWire.fromJson({...json, 'history': null}),
      history: rawHistory is Map<String, dynamic>
          ? SystemHistory.fromJson(rawHistory)
          : null,
    );
  }
}

class RecentLogEntry {
  const RecentLogEntry({
    required this.id,
    required this.timestamp,
    required this.level,
    required this.message,
    this.module,
    this.details,
    this.msgId,
  });

  final String id;
  final String timestamp;
  final String level;
  final String? module;
  final String message;
  final Map<String, dynamic>? details;
  final String? msgId;

  String get normalizedLevel {
    final lower = level.toLowerCase();
    return switch (lower) {
      'trace' => 'trace',
      'debug' => 'debug',
      'success' => 'success',
      'warn' || 'warning' => 'warn',
      'error' || 'fatal' => 'error',
      _ => 'info',
    };
  }

  String? get messageId {
    final top = msgId?.trim();
    if (top != null && top.isNotEmpty) return top;
    final d = details;
    if (d == null) return null;
    final raw = d['msg_id'] ?? d['message_id'] ?? d['msgId'];
    final s = raw?.toString().trim();
    return (s != null && s.isNotEmpty) ? s : null;
  }

  factory RecentLogEntry.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['details'];
    final topMsgId = (json['msg_id'] ?? json['msgId'])?.toString().trim();
    return RecentLogEntry(
      id: json['id']?.toString() ?? '',
      timestamp: json['timestamp'] as String? ?? '',
      level: json['level'] as String? ?? 'info',
      module: json['module'] as String?,
      message: json['message'] as String? ?? '',
      details: rawDetails is Map<String, dynamic> && rawDetails.isNotEmpty
          ? rawDetails
          : null,
      msgId: topMsgId != null && topMsgId.isNotEmpty ? topMsgId : null,
    );
  }
}

class DashboardStats {
  const DashboardStats({
    required this.uptimeSeconds,
    required this.activeConnections,
    required this.playerCount,
    required this.groupCount,
    required this.activeLogs,
    required this.totalLogs,
    required this.totalAdapters,
    required this.totalCommands,
    required this.totalRules,
    required this.activeSessions,
    required this.recentLogs,
    this.system,
  });

  final int uptimeSeconds;
  final int activeConnections;
  final int playerCount;
  final int groupCount;
  final int activeLogs;
  final int totalLogs;
  final int totalAdapters;
  final int totalCommands;
  final int totalRules;
  final int activeSessions;
  final SystemInfo? system;
  final List<RecentLogEntry> recentLogs;

  factory DashboardStats.fromJson(Map<String, dynamic> json) {
    final rawLogs = json['recent_logs'];
    final logs = rawLogs is List
        ? rawLogs
            .whereType<Map<String, dynamic>>()
            .map(RecentLogEntry.fromJson)
            .toList()
        : const <RecentLogEntry>[];
    final rawSys = json['system'];
    return DashboardStats(
      uptimeSeconds: (json['uptime_seconds'] as num?)?.toInt() ?? 0,
      activeConnections: (json['active_connections'] as num?)?.toInt() ?? 0,
      playerCount: (json['player_count'] as num?)?.toInt() ?? 0,
      groupCount: (json['group_count'] as num?)?.toInt() ?? 0,
      activeLogs: (json['active_logs'] as num?)?.toInt() ?? 0,
      totalLogs: (json['total_logs'] as num?)?.toInt() ?? 0,
      totalAdapters: (json['total_adapters'] as num?)?.toInt() ?? 0,
      totalCommands: (json['total_commands'] as num?)?.toInt() ?? 0,
      totalRules: (json['total_rules'] as num?)?.toInt() ?? 0,
      activeSessions: (json['active_sessions'] as num?)?.toInt() ?? 0,
      system: rawSys is Map<String, dynamic>
          ? SystemInfo.fromJson(rawSys)
          : null,
      recentLogs: logs,
    );
  }
}

class BotAdapter {
  const BotAdapter({
    required this.id,
    required String name,
    required this.type,
    required this.connectionMode,
    required this.endpoint,
    required this.enabled,
    required this.status,
    required this.createdAt,
    this.eventEndpoint,
    this.accessToken,
    this.appId,
    this.qqNumber,
    this.openopqTransport,
    this.qqReceiveMode = 'gateway',
    this.forceVerifyImageResource = false,
    this.subscribeGroupMemberEvents = false,
    this.autoAcknowledgeInteractions = true,
    this.qqRichReplies = 'off',
    this.qqInteractions = 'links',
    this.loginId,
    this.loginName,
    this.avatarUrl,
    this.lastActive,
    this.heartApiKeyConfigured = false,
    this.heartApiKeyTail,
  }) : rawName = name;

  final String id;

  /// Raw name stored in core DB (may be empty if user left it optional).
  final String rawName;
  final String type;
  final String connectionMode;
  final String endpoint;
  final String? eventEndpoint;
  final String? accessToken;
  final String? appId;
  final String? qqNumber;
  final String? openopqTransport;
  final String qqReceiveMode;
  final bool forceVerifyImageResource;
  final bool subscribeGroupMemberEvents;
  final bool autoAcknowledgeInteractions;
  final String qqRichReplies;
  final String qqInteractions;
  final bool enabled;
  final String status;
  final String? loginId;
  final String? loginName;

  /// Account picture the core reports (official bots).
  final String? avatarUrl;
  final String? lastActive;
  final String createdAt;
  final bool heartApiKeyConfigured;
  final String? heartApiKeyTail;

  /// The platform key the core uses for this adapter's real conversations.
  String get chatPlatform => type == 'openopq' ? 'onebot_v11' : type;

  /// Resolved display name: explicit name -> logged-in username -> BotID -> platform fallback.
  String get name {
    if (rawName.trim().isNotEmpty) return rawName.trim();
    final auto = resolvedAutoName;
    if (auto != null) return auto;
    return switch (type) {
      'onebot_v11' => 'OneBot v11 #$id',
      'milky' => 'Milky #$id',
      'qq_official' => appTr('app_native.ui.api_models.s001', {'p0': id}),
      'discord' => 'Discord #$id',
      'kook' => 'KOOK #$id',
      'openopq' => appTr('app_native.ui.api_models.s002', {'p0': id}),
      _ => 'Adapter #$id',
    };
  }

  /// Auto-resolved name once the adapter connects (username first, else BotID).
  String? get resolvedAutoName {
    if (loginName != null && loginName!.trim().isNotEmpty) {
      return loginName!.trim();
    }
    if (loginId != null && loginId!.trim().isNotEmpty) {
      return loginId!.trim();
    }
    return null;
  }

  bool get needsAutoName => rawName.trim().isEmpty && resolvedAutoName != null;

  String get effectiveStatus {
    if (status == 'connected') return 'connected';
    if (status == 'timeout') return 'timeout';
    if (enabled) return 'connecting';
    return 'disconnected';
  }

  BotAdapter copyWith({
    String? name,
    String? type,
    String? connectionMode,
    String? endpoint,
    String? eventEndpoint,
    String? accessToken,
    String? appId,
    bool? enabled,
    String? status,
  }) {
    return BotAdapter(
      id: id,
      name: name ?? rawName,
      type: type ?? this.type,
      connectionMode: connectionMode ?? this.connectionMode,
      endpoint: endpoint ?? this.endpoint,
      eventEndpoint: eventEndpoint ?? this.eventEndpoint,
      accessToken: accessToken ?? this.accessToken,
      appId: appId ?? this.appId,
      qqNumber: qqNumber,
      openopqTransport: openopqTransport,
      qqReceiveMode: qqReceiveMode,
      forceVerifyImageResource: forceVerifyImageResource,
      subscribeGroupMemberEvents: subscribeGroupMemberEvents,
      autoAcknowledgeInteractions: autoAcknowledgeInteractions,
      qqRichReplies: qqRichReplies,
      qqInteractions: qqInteractions,
      enabled: enabled ?? this.enabled,
      status: status ?? this.status,
      loginId: loginId,
      loginName: loginName,
      avatarUrl: avatarUrl,
      lastActive: lastActive,
      createdAt: createdAt,
      heartApiKeyConfigured: heartApiKeyConfigured,
      heartApiKeyTail: heartApiKeyTail,
    );
  }

  factory BotAdapter.fromJson(Map<String, dynamic> json) {
    return BotAdapter(
      id: json['id']?.toString() ?? '',
      name: json['name'] as String? ?? '',
      type: json['type'] as String? ?? 'onebot_v11',
      connectionMode: json['connectionMode'] as String? ?? 'forward_ws',
      endpoint: json['endpoint'] as String? ?? '',
      eventEndpoint: json['eventEndpoint'] as String?,
      accessToken: json['accessToken'] as String?,
      appId: json['appId'] as String?,
      qqNumber: json['qqNumber'] as String?,
      openopqTransport: json['openopqTransport'] as String?,
      qqReceiveMode: json['qqReceiveMode'] as String? ?? 'gateway',
      forceVerifyImageResource: json['forceVerifyImageResource'] == true,
      subscribeGroupMemberEvents: json['subscribeGroupMemberEvents'] == true,
      autoAcknowledgeInteractions: json['autoAcknowledgeInteractions'] != false,
      qqRichReplies: json['qqRichReplies'] as String? ?? 'off',
      qqInteractions: json['qqInteractions'] as String? ?? 'links',
      enabled: json['enabled'] == true,
      status: json['status'] as String? ?? 'disconnected',
      loginId: json['loginId'] as String?,
      loginName: json['loginName'] as String?,
      avatarUrl: json['avatarUrl'] as String?,
      lastActive: json['lastActive'] as String?,
      createdAt: json['createdAt'] as String? ?? '',
      heartApiKeyConfigured: json['heartApiKeyConfigured'] == true,
      heartApiKeyTail: json['heartApiKeyTail'] as String?,
    );
  }
}

class AdapterTestResult {
  const AdapterTestResult({required this.success, required this.message});

  final bool success;
  final String message;

  factory AdapterTestResult.fromJson(Map<String, dynamic> json) {
    return AdapterTestResult(
      success: json['success'] == true,
      message: json['message'] as String? ?? '',
    );
  }
}

class ServerConfig {
  const ServerConfig({
    required this.host,
    required this.port,
    this.allowExternal = true,
    this.loopbackOnly,
    this.hasPassword,
    this.restartRequired = false,
  });

  final String host;
  final int port;
  final bool allowExternal;
  final bool? loopbackOnly;
  final bool? hasPassword;
  final bool restartRequired;

  bool get isLoopbackOnly => loopbackOnly ?? _loopbackHost(host);

  static bool _loopbackHost(String host) =>
      host == '127.0.0.1' ||
      host.toLowerCase() == 'localhost' ||
      host == '::1' ||
      host == '[::1]';

  factory ServerConfig.fromJson(Map<String, dynamic> json) {
    final w = ServerConfigWire.fromJson(json);
    final host = w.host ?? '0.0.0.0';
    return ServerConfig(
      host: host,
      port: w.port ?? 18088,
      // Older cores omit `allow_external` and expose external access only by
      // listening beyond loopback; newer cores report it explicitly.
      allowExternal: w.allowExternal ?? !_loopbackHost(host),
      loopbackOnly: w.loopbackOnly,
      hasPassword: w.hasPassword,
      restartRequired: w.restartRequired ?? false,
    );
  }
}

class LogModeConfig {
  const LogModeConfig({required this.level, required this.raw});

  final String level;
  final bool raw;

  factory LogModeConfig.fromJson(Map<String, dynamic> json) {
    final w = LogModeWire.fromJson(json);
    return LogModeConfig(
      level: (w.level ?? 'info').toLowerCase(),
      raw: w.raw ?? false,
    );
  }
}

class NetworkInfo {
  const NetworkInfo({
    required this.lanAddresses,
    required this.wanAddresses,
    required this.refreshing,
  });

  final List<String> lanAddresses;
  final List<String> wanAddresses;
  final bool refreshing;

  factory NetworkInfo.fromJson(Map<String, dynamic> json) {
    final w = NetworkInfoWire.fromJson(json);
    return NetworkInfo(
      lanAddresses: w.lan?.addresses ?? const [],
      wanAddresses: w.wan?.addresses ?? const [],
      refreshing: w.refreshing ?? false,
    );
  }
}

class VersionInfo {
  const VersionInfo({
    required this.version,
    this.build,
    this.prerelease,
    this.tag,
    this.buildTime,
    this.assetName,
    this.assetSize,
    this.assetSha256,
    this.apiLevel,
    this.minClientApiLevel,
  });

  final String version;
  final int? build;
  final bool? prerelease;
  final String? tag;
  final String? buildTime;
  final String? assetName;
  final int? assetSize;
  final String? assetSha256;

  /// Reported by `/api/system/status`; null from cores that predate it.
  final int? apiLevel;
  final int? minClientApiLevel;

  String formatted() {
    if (version.isEmpty) return '—';
    final isPre = prerelease ?? (tag?.contains('-beta.') ?? true);
    final b = build != null && build! >= 0 ? '$build' : '?';
    return '${isPre ? 'beta-' : 'v'}$version($b)';
  }

  /// From `/api/system/status`.
  factory VersionInfo.fromStatus(Map<String, dynamic> json) {
    final w = SystemStatusWire.fromJson(json);
    return VersionInfo(
      version: w.version ?? '',
      build: int.tryParse(w.buildNumber ?? ''),
      prerelease: w.prerelease,
      buildTime: w.buildTime,
      apiLevel: w.apiLevel,
      minClientApiLevel: w.minClientApiLevel,
    );
  }

  /// A release inside `/api/system/update` (`current` or `latest`).
  factory VersionInfo.fromRelease(CoreReleaseWire w) {
    return VersionInfo(
      version: w.version ?? '',
      build: w.build,
      prerelease: w.prerelease,
      tag: w.tag,
      assetName: w.asset?.name,
      assetSize: w.asset?.size,
      assetSha256: w.asset?.sha256,
    );
  }
}

class UpdateStatus {
  const UpdateStatus({
    required this.current,
    required this.os,
    required this.arch,
    required this.updateAvailable,
    required this.phase,
    required this.error,
    required this.downloadedBytes,
    required this.totalBytes,
    required this.installSupported,
    required this.downloadSupported,
    this.selfUpdateBlockedReason = '',
    required this.canCancel,
    this.latest,
    this.source,
    this.checkedAt,
    this.pending = false,
    this.pendingTag = '',
    this.pendingAssetName = '',
    this.pendingAssetSize = 0,
    this.pendingMatchesLatest,
    this.scheduledInstallSupported = false,
    this.scheduledInstallAt = 0,
    this.timezoneMinutes = 0,
    this.settings,
  });

  final VersionInfo current;
  final String os;
  final String arch;
  final VersionInfo? latest;
  final bool updateAvailable;
  final String phase;
  final String error;
  final int downloadedBytes;
  final int totalBytes;
  final bool installSupported;
  final bool downloadSupported;
  final String selfUpdateBlockedReason;
  final bool canCancel;
  final String? source;
  final int? checkedAt;

  /// A downloaded and verified package is staged and waiting to be installed.
  final bool pending;
  final String pendingTag;
  final String pendingAssetName;
  final int pendingAssetSize;
  final bool? pendingMatchesLatest;
  final bool scheduledInstallSupported;
  final int scheduledInstallAt;
  final int timezoneMinutes;
  final UpdateSettings? settings;

  bool get isAndroid => os == 'android';

  bool get isContainerBlocked =>
      selfUpdateBlockedReason == 'container' || !downloadSupported;

  /// Whether the staged package appears to match the currently running release
  /// (protects against older cores that left already-installed APKs behind).
  bool get pendingAlreadyInstalled {
    if (!pending || pendingTag.isEmpty) return false;
    if (current.tag != null &&
        current.tag!.isNotEmpty &&
        pendingTag == current.tag) {
      return true;
    }
    if (current.version.isNotEmpty && current.build != null) {
      final expectedBeta = 'v${current.version}-beta.${current.build}';
      final expectedStable = 'v${current.version}';
      if (pendingTag == expectedBeta ||
          (current.prerelease == false && pendingTag == expectedStable)) {
        return true;
      }
    }
    return false;
  }

  /// The staged package is already the latest release.
  bool get latestStaged {
    if (!pending || pendingAlreadyInstalled) return false;
    if (pendingMatchesLatest != null) return pendingMatchesLatest!;
    return pendingTag.isNotEmpty && pendingTag == latest?.tag;
  }

  /// A staged package exists, but a newer release is already known.
  bool get pendingIsOutdated =>
      pending &&
      !pendingAlreadyInstalled &&
      updateAvailable &&
      latest != null &&
      !latestStaged;

  /// Only allow installing when a valid staged package is present, is not
  /// already installed, and matches the latest known release (if one was checked).
  bool get canInstallPending =>
      pending &&
      installSupported &&
      !pendingAlreadyInstalled &&
      (!updateAvailable || latestStaged);

  bool get isBusy => const {
        'checking',
        'connecting',
        'downloading',
        'verifying',
        'preparing',
        'cancelling',
        'installing',
      }.contains(phase);

  factory UpdateStatus.fromJson(Map<String, dynamic> json) {
    final w = UpdateStatusWire.fromJson(json);
    final current = w.current;
    final latest = w.latest;
    return UpdateStatus(
      current: current == null
          ? const VersionInfo(version: '')
          : VersionInfo.fromRelease(current),
      os: w.platform?.os ?? '',
      arch: w.platform?.arch ?? '',
      latest: latest == null ? null : VersionInfo.fromRelease(latest),
      updateAvailable: w.updateAvailable ?? false,
      phase: w.phase ?? 'idle',
      error: w.error ?? '',
      downloadedBytes: w.downloadedBytes ?? 0,
      totalBytes: w.totalBytes ?? 0,
      installSupported: w.installSupported ?? false,
      downloadSupported: w.downloadSupported ?? true,
      selfUpdateBlockedReason: w.selfUpdateBlockedReason ?? '',
      canCancel: w.canCancel ?? false,
      source: w.source,
      checkedAt: w.checkedAt,
      pending: w.pending ?? false,
      pendingTag: w.pendingTag ?? '',
      pendingAssetName: w.pendingAssetName ?? '',
      pendingAssetSize: w.pendingAssetSize ?? 0,
      pendingMatchesLatest: w.pendingMatchesLatest,
      scheduledInstallSupported: w.scheduledInstallSupported ?? false,
      scheduledInstallAt: w.scheduledInstallAt ?? 0,
      timezoneMinutes: w.timezoneMinutes ?? 0,
      settings: w.settings == null ? null : UpdateSettings.fromWire(w.settings!),
    );
  }
}

/// Automatic update settings stored by the core (`settings` in
/// `/api/system/update`, written with PUT).
class UpdateSettings {
  const UpdateSettings({
    this.autoCheck = true,
    this.intervalHours = 6,
    this.autoAction = 'notify',
    this.scheduledInstall = false,
    this.installTime = '04:00',
    this.source = 'auto',
    this.customMirror = '',
  });

  final bool autoCheck;
  final int intervalHours;

  /// notify, download or install.
  final String autoAction;
  final bool scheduledInstall;

  /// HH:MM in the core's time zone.
  final String installTime;

  /// auto, direct, mirror or custom.
  final String source;
  final String customMirror;

  factory UpdateSettings.fromWire(UpdateSettingsWire w) => UpdateSettings(
        autoCheck: w.autoCheck ?? true,
        intervalHours: w.intervalHours ?? 6,
        autoAction: w.autoAction ?? 'notify',
        scheduledInstall: w.scheduledInstall ?? false,
        installTime: w.installTime ?? '04:00',
        source: w.source ?? 'auto',
        customMirror: w.customMirror ?? '',
      );
}
