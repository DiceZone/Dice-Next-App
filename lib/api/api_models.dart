import '../l10n/app_localizations.dart';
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
    this.allowExternal = true,
    this.externalSetupBlocked = false,
    this.identityLabel,
  });

  final bool required;
  final bool authed;
  final bool needSetup;
  final bool setupOnDevice;
  final bool passwordless;
  final String role;
  final bool hasPassword;
  final bool allowExternal;
  final bool externalSetupBlocked;
  final String? identityLabel;

  factory AuthStatus.fromJson(Map<String, dynamic> json) {
    final identity = json['identity'];
    String? label;
    if (identity is Map<String, dynamic>) {
      label = identity['label'] as String?;
    }
    final needSetup = json['need_setup'] == true;
    return AuthStatus(
      required: json['required'] == true,
      authed: json['authed'] == true,
      needSetup: needSetup,
      setupOnDevice: json['setup_on_device'] == true,
      passwordless: json['passwordless'] == true,
      role: json['role'] as String? ?? 'none',
      hasPassword: json.containsKey('has_password')
          ? json['has_password'] == true
          : !needSetup && json['setup_on_device'] != true,
      allowExternal: json.containsKey('allow_external')
          ? json['allow_external'] == true
          : true,
      externalSetupBlocked: json['external_setup_blocked'] == true,
      identityLabel: label,
    );
  }
}

class LoginResult {
  const LoginResult({
    required this.ok,
    this.mustChangePassword = false,
    this.rateLimited = false,
    this.errorMessage,
  });

  final bool ok;
  final bool mustChangePassword;
  final bool rateLimited;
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
  });

  final int timestampSec;
  final double cpuLoad;
  final double memLoad;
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
  });

  final String id;
  final String timestamp;
  final String level;
  final String? module;
  final String message;
  final Map<String, dynamic>? details;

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
    final d = details;
    if (d == null) return null;
    final raw = d['msg_id'] ?? d['message_id'] ?? d['msgId'];
    final s = raw?.toString().trim();
    return (s != null && s.isNotEmpty) ? s : null;
  }

  factory RecentLogEntry.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['details'];
    return RecentLogEntry(
      id: json['id']?.toString() ?? '',
      timestamp: json['timestamp'] as String? ?? '',
      level: json['level'] as String? ?? 'info',
      module: json['module'] as String?,
      message: json['message'] as String? ?? '',
      details: rawDetails is Map<String, dynamic> && rawDetails.isNotEmpty
          ? rawDetails
          : null,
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

  bool get isLoopbackOnly =>
      loopbackOnly ??
      (host == '127.0.0.1' ||
          host.toLowerCase() == 'localhost' ||
          host == '::1' ||
          host == '[::1]');

  factory ServerConfig.fromJson(Map<String, dynamic> json) {
    return ServerConfig(
      host: json['host'] as String? ?? '0.0.0.0',
      port: (json['port'] as num?)?.toInt() ?? 18088,
      allowExternal: json.containsKey('allow_external')
          ? json['allow_external'] == true
          : true,
      loopbackOnly: json['loopback_only'] as bool?,
      hasPassword: json['has_password'] as bool?,
      restartRequired: json['restart_required'] == true,
    );
  }
}

class LogModeConfig {
  const LogModeConfig({required this.level, required this.raw});

  final String level;
  final bool raw;

  factory LogModeConfig.fromJson(Map<String, dynamic> json) {
    return LogModeConfig(
      level: (json['level'] as String? ?? 'info').toLowerCase(),
      raw: json['raw'] == true,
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
    List<String> parseAddresses(dynamic block) {
      if (block is Map<String, dynamic> && block['addresses'] is List) {
        return (block['addresses'] as List).map((e) => e.toString()).toList();
      }
      return const [];
    }

    return NetworkInfo(
      lanAddresses: parseAddresses(json['lan']),
      wanAddresses: parseAddresses(json['wan']),
      refreshing: json['refreshing'] == true,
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
  });

  final String version;
  final int? build;
  final bool? prerelease;
  final String? tag;
  final String? buildTime;
  final String? assetName;
  final int? assetSize;
  final String? assetSha256;

  String formatted() {
    if (version.isEmpty) return '—';
    final isPre = prerelease ?? (tag?.contains('-beta.') ?? true);
    final b = build != null && build! >= 0 ? '$build' : '?';
    return '${isPre ? 'beta-' : 'v'}$version($b)';
  }

  factory VersionInfo.fromJson(Map<String, dynamic> json) {
    final rawBuild = json['build'] ?? json['buildNumber'];
    int? parsedBuild;
    if (rawBuild is num) {
      parsedBuild = rawBuild.toInt();
    } else if (rawBuild is String) {
      parsedBuild = int.tryParse(rawBuild);
    }
    final asset = json['asset'] as Map<String, dynamic>?;
    return VersionInfo(
      version: json['version'] as String? ?? '',
      build: parsedBuild,
      prerelease: json['prerelease'] as bool?,
      tag: json['tag'] as String?,
      buildTime: json['buildTime'] as String?,
      assetName: asset?['name'] as String?,
      assetSize: (asset?['size'] as num?)?.toInt(),
      assetSha256: asset?['sha256'] as String?,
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
    required this.canCancel,
    this.latest,
    this.source,
    this.checkedAt,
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
  final bool canCancel;
  final String? source;
  final int? checkedAt;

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
    final platform = json['platform'] as Map<String, dynamic>? ?? const {};
    final latestMap = json['latest'];
    return UpdateStatus(
      current: VersionInfo.fromJson(
        json['current'] as Map<String, dynamic>? ?? const {},
      ),
      os: platform['os'] as String? ?? '',
      arch: platform['arch'] as String? ?? '',
      latest: latestMap is Map<String, dynamic>
          ? VersionInfo.fromJson(latestMap)
          : null,
      updateAvailable: json['updateAvailable'] == true,
      phase: json['phase'] as String? ?? 'idle',
      error: json['error'] as String? ?? '',
      downloadedBytes: (json['downloadedBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      installSupported: json['installSupported'] == true,
      downloadSupported: json['downloadSupported'] != false,
      canCancel: json['canCancel'] == true,
      source: json['source'] as String?,
      checkedAt: (json['checkedAt'] as num?)?.toInt(),
    );
  }
}
