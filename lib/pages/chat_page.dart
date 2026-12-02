import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../layout/app_shell.dart';
import '../state/app_state.dart';
import '../state/conversation_activity.dart';
import '../theme/app_tokens.dart';
import '../theme/dice_logo.dart';
import '../widgets/brand_icons.dart';
import '../widgets/entity_avatar.dart';
import '../widgets/v2_ui.dart';
import 'data/shared_detail_views.dart';
import 'settings_page.dart';

enum _RoomKind { simGroup, simPrivate, group, player }

class _ChatRoom {
  const _ChatRoom({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.platform,
    this.groupId,
    this.userId,
    this.enabled = true,
    this.rawData = const {},
  });

  final String id;
  final _RoomKind kind;
  final String title;
  final String subtitle;
  final String platform;
  final String? groupId;
  final String? userId;
  final bool enabled;
  final Map<String, dynamic> rawData;
}

class _ChatBubble {
  const _ChatBubble({
    required this.id,
    required this.fromSelf,
    required this.senderName,
    required this.text,
    required this.timeLabel,
    this.isSystem = false,
    this.senderId = '',
  });

  final String id;
  final bool fromSelf;
  final String senderName;
  final String text;
  final String timeLabel;
  final bool isSystem;

  /// Platform user ID of the speaker (empty for simulator and local bubbles).
  final String senderId;
}

List<(String, String)> get _simPlatforms =>
    [
  ('onebot_v11', 'QQ / OneBot'),
  ('qq_official', appTr('app_native.ui.chat.s001')),
  ('milky', 'Milky'),
  ('openopq', appTr('app_native.ui.chat.s002')),
  ('discord', 'Discord'),
  ('kook', 'KOOK'),
];

final List<String> _quickRollCommands = [
  '.r',
  '.r3d6+2',
  appTr('app_native.ui.chat.s003'),
  '.coc',
  '.dnd',
  '.help',
];

List<(String, String)> get _composerEmojis =>
    [
  ('😀', appTr('app_native.ui.chat.s004')),
  ('😄', appTr('app_native.ui.chat.s005')),
  ('😆', appTr('app_native.ui.chat.s006')),
  ('😉', appTr('app_native.ui.chat.s007')),
  ('😍', appTr('app_native.ui.chat.s008')),
  ('🤔', appTr('app_native.ui.chat.s009')),
  ('😳', appTr('app_native.ui.chat.s010')),
  ('😮', appTr('app_native.ui.chat.s011')),
  ('😭', appTr('app_native.ui.chat.s012')),
  ('😡', appTr('app_native.ui.chat.s013')),
  ('😴', appTr('app_native.ui.chat.s014')),
  ('🤯', appTr('app_native.ui.chat.s015')),
  ('🎲', appTr('commands.categories.掷骰')),
  ('⚔️', appTr('app_native.ui.chat.s016')),
  ('🛡️', appTr('app_native.ui.chat.s017')),
  ('✨', appTr('statistics.result_crit')),
  ('💀', appTr('statistics.result_fumble')),
  ('📜', appTr('nav.logs')),
  ('🔮', appTr('app_native.ui.chat.s018')),
  ('🐾', appTr('app_native.ui.chat.s019')),
];

List<(String, String)> get _composerVariables =>
    [
  ('{nick}', appTr('app_native.ui.chat.s020')),
  ('{self}', appTr('app_native.ui.chat.s021')),
  ('{group}', appTr('app_native.ui.chat.s022')),
  ('{uid}', appTr('app_native.ui.chat.s023')),
  ('{gid}', appTr('app_native.ui.chat.s024')),
  ('{date}', appTr('app_native.ui.chat.s025')),
  ('{time}', appTr('app_native.ui.chat.s026')),
  ('{roll:1d100}', appTr('app_native.ui.chat.s027')),
  ('{ran:1~100}', appTr('app_native.ui.chat.s028')),
  ('{sample:A|B|C}', appTr('app_native.ui.chat.s029')),
  (appTr('app_native.ui.chat.s030'), appTr('app_native.ui.chat.s031')),
  ('{at:self}', appTr('app_native.ui.chat.s032')),
  ('{char.hp}', appTr('app_native.ui.chat.s033')),
  ('{char.mp}', appTr('app_native.ui.chat.s034')),
  ('{char.san}', appTr('app_native.ui.chat.s035')),
  ('{user.favor}', appTr('app_native.ui.chat.s036')),
];

/// Native QQ / CatOfficial-style Chat Hub combining:
/// - Top-left Bot Avatar switcher (quick switch bot, open adapters, open scoped basic settings)
/// - Unified conversation list (Playground Group/Private + live Groups + live Players + AI entry)
/// - Native IM chat room with top-right `...` Group / Player / Simulator settings page!
class ChatPage extends StatefulWidget {
  const ChatPage({super.key, this.initialRoomId});

  final String? initialRoomId;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _composerCtrl = TextEditingController();
  final TextEditingController _nicknameCtrl = TextEditingController();
  final ScrollController _msgScrollCtrl = ScrollController();
  final FocusNode _composerFocus = FocusNode();

  List<BotAdapter> _adapters = const [];
  String? _activeBotId; // null = simulator default
  List<_ChatRoom> _groupRooms = const [];
  List<_ChatRoom> _playerRooms = const [];

  String _filterTab = 'active'; // active | all | groups | private
  final ConversationActivity _activity = ConversationActivity();
  Timer? _recentTimer;
  String? _selectedRoomId;
  bool _mobileInRoom = false;
  bool _showRoomSettings = false;
  bool _mobileNavForward = true;
  bool _loadingRoster = true;

  // Per-room chat messages
  final Map<String, List<_ChatBubble>> _messagesByRoom = {};
  final List<String> _cmdHistory = [];
  int _cmdHistoryIdx = -1;
  bool _sending = false;
  bool _loadingMessages = false;

  // Simulator parameters
  String _simPlatform = 'onebot_v11';
  String _replyLang = 'panel';

  // Loaded group/player detail for room settings
  Map<String, dynamic>? _roomDetail;
  List<Map<String, dynamic>> _groupMembers = const [];
  bool _loadingDetail = false;
  bool _welcomeSeeded = false;

  // Desktop right-side Group Members rail & multi-level QQ NT Session Settings
  bool _showMembersSidebar = true;
  bool _searchingMembers = false;
  final TextEditingController _memberSearchCtrl = TextEditingController();
  String? _roomSettingsSubPage; // null | members | welcome | rules | files | logs | plugins | ai | member_profile
  Map<String, dynamic>? _profileMember;

  // Resizable composer state & quick-dice strip toggle
  double _composerHeight = 192.0;
  bool _resizingComposer = false;
  bool _hoverResizeHandle = false;
  bool _showQuickBar = true;

  BotAdapter? get _activeBot {
    if (_activeBotId == null) return null;
    for (final a in _adapters) {
      if (a.id == _activeBotId) return a;
    }
    return null;
  }

  /// Core history stores unix seconds; show HH:mm today, M/d HH:mm otherwise.
  String _historyTimeLabel(Object? raw) {
    final n = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
    if (n == null || n <= 0) return raw?.toString() ?? '';
    final t = DateTime.fromMillisecondsSinceEpoch(
        n > 100000000000 ? n : n * 1000);
    final now = DateTime.now();
    String p2(int v) => v.toString().padLeft(2, '0');
    final hm = '${p2(t.hour)}:${p2(t.minute)}';
    return t.year == now.year && t.month == now.month && t.day == now.day
        ? hm
        : '${t.month}/${t.day} $hm';
  }

  String _nowLabel() {
    final now = DateTime.now();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${p2(now.hour)}:${p2(now.minute)}';
  }

  StudioShellScope? _shell;
  late final StudioBackRegistration _backReg = StudioBackRegistration(
    canBack: () =>
        mounted &&
        MediaQuery.sizeOf(context).width < 780 &&
        (_showRoomSettings ||
            (_mobileInRoom && widget.initialRoomId == null)),
    onBack: () {
      if (_showRoomSettings && _roomSettingsSubPage != null) {
        setState(() {
          _mobileNavForward = false;
          _roomSettingsSubPage = null;
        });
      } else if (_showRoomSettings) {
        setState(() {
          _mobileNavForward = false;
          _showRoomSettings = false;
        });
      } else if (_mobileInRoom) {
        setState(() {
          _mobileNavForward = false;
          _mobileInRoom = false;
        });
      }
      _shell?.notifyBackStateChanged();
    },
  );

  @override
  void initState() {
    super.initState();
    _selectedRoomId = widget.initialRoomId ?? 'sim:group';
    if (widget.initialRoomId != null) {
      _mobileInRoom = true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadRoster());
    _activity.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextShell = StudioShellScope.maybeOf(context);
    if (nextShell != _shell) {
      _shell?.unregisterBackHandler(_backReg);
      _shell = nextShell;
      _shell?.registerBackHandler(_backReg);
    }
    final l10n = AppLocalizations.of(context);
    if (_nicknameCtrl.text.isEmpty) {
      _nicknameCtrl.text = l10n.t('playground.default_nick');
    }
    if (!_welcomeSeeded) {
      _welcomeSeeded = true;
      final welcome = _ChatBubble(
        id: 'welcome',
        fromSelf: false,
        senderName: 'Dice!Next',
        text: l10n.t('playground.welcome'),
        timeLabel: _nowLabel(),
      );
      _messagesByRoom['sim:group'] = [welcome];
      _messagesByRoom['sim:private'] = [welcome];
    }
  }

  @override
  void dispose() {
    _recentTimer?.cancel();
    _shell?.unregisterBackHandler(_backReg);
    _searchCtrl.dispose();
    _memberSearchCtrl.dispose();
    _composerCtrl.dispose();
    _nicknameCtrl.dispose();
    _msgScrollCtrl.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  Future<void> _loadRoster() async {
    if (!mounted) return;
    final app = context.read<AppState>();
    setState(() => _loadingRoster = true);
    try {
      final results = await Future.wait<dynamic>([
        app.api.fetchAdapters().catchError((_) => const <BotAdapter>[]),
        app.api.getJson('/api/groups').catchError((_) => const []),
        app.api.getJson('/api/players').catchError((_) => const []),
      ]);
      if (!mounted) return;

      final adapters = results[0] as List<BotAdapter>;
      final rawGroups = results[1];
      final rawPlayers = results[2];

      final groups = <_ChatRoom>[];
      final groupList = rawGroups is List
          ? rawGroups
          : (rawGroups is Map<String, dynamic> && rawGroups['items'] is List
              ? rawGroups['items'] as List
              : const []);
      for (final item in groupList) {
        if (item is Map<String, dynamic>) {
          final plat = item['platform']?.toString() ?? 'onebot_v11';
          final gid = item['groupId']?.toString() ?? item['id']?.toString() ?? '';
          if (gid.isEmpty) continue;
          final name = item['name']?.toString().trim();
          final enabled = item['enabled'] != false && item['left'] != true;
          groups.add(_ChatRoom(
            id: 'group:$plat:$gid',
            kind: _RoomKind.group,
            title: (name != null && name.isNotEmpty) ? name : gid,
            subtitle: '$gid · ${platformDisplayName(plat)}',
            platform: plat,
            groupId: gid,
            enabled: enabled,
            rawData: item,
          ));
        }
      }

      final players = <_ChatRoom>[];
      final playerList = rawPlayers is List
          ? rawPlayers
          : (rawPlayers is Map<String, dynamic> && rawPlayers['items'] is List
              ? rawPlayers['items'] as List
              : const []);
      for (final item in playerList) {
        if (item is Map<String, dynamic>) {
          final plat = item['platform']?.toString() ?? 'onebot_v11';
          final uid = item['userId']?.toString() ?? item['id']?.toString() ?? '';
          if (uid.isEmpty) continue;
          final nick = item['nickname']?.toString().trim();
          players.add(_ChatRoom(
            id: 'player:$plat:$uid',
            kind: _RoomKind.player,
            title: (nick != null && nick.isNotEmpty) ? nick : uid,
            subtitle: '$uid · ${platformDisplayName(plat)}',
            platform: plat,
            userId: uid,
            rawData: item,
          ));
        }
      }

      _knownAvatars
        ..clear()
        ..addAll(_avatarDirectory(playerList));

      // Fallback activity: the last command seen in each group / private chat.
      for (final g in groups) {
        _activity.note(g.id,
            ConversationActivity.parseTime(g.rawData['lastCommandAt']) ?? 0);
      }
      for (final pl in players) {
        _activity.note(pl.id,
            ConversationActivity.parseTime(pl.rawData['lastCmdAt']) ?? 0);
      }

      setState(() {
        _adapters = adapters;
        if (_activeBotId == null && adapters.isNotEmpty) {
          final connected = adapters.where((a) => a.status == 'connected');
          _activeBotId =
              connected.isNotEmpty ? connected.first.id : adapters.first.id;
          _simPlatform = _activeBot?.type ?? _simPlatform;
        }
        _groupRooms = groups;
        _playerRooms = players;
        _loadingRoster = false;
      });
      unawaited(_refreshRecent());
    } catch (_) {
      if (mounted) setState(() => _loadingRoster = false);
    }
  }

  /// Latest message per conversation from the core, when it offers
  /// `/api/chat/recent`; refreshed every 15 seconds so new messages move
  /// their conversation to the top of the Active tab. Without that endpoint
  /// the Active tab falls back to last-command times.
  Future<void> _refreshRecent() async {
    final app = context.read<AppState>();
    try {
      final bot = _activeBot;
      final account = bot == null
          ? ''
          : '&adapterAccount=${Uri.encodeQueryComponent(bot.id)}';
      final res = await app.api.getJson('/api/chat/recent?limit=200$account');
      if (!mounted) return;
      final items = res is List
          ? res
          : (res is Map && res['items'] is List ? res['items'] as List : const []);
      for (final it in items) {
        if (it is! Map) continue;
        final plat = '${it['platform'] ?? ''}';
        final id = '${it['id'] ?? it['groupId'] ?? it['userId'] ?? ''}';
        if (plat.isEmpty || id.isEmpty) continue;
        final roomId =
            it['kind'] == 'private' ? 'player:$plat:$id' : 'group:$plat:$id';
        _activity.setLatest(
            roomId,
            ConversationActivity.parseTime(it['time']) ?? 0,
            _previewLine(
              sender: '${it['sender'] ?? ''}',
              content: '${it['preview'] ?? ''}',
              self: it['self'] == true,
            ));
        final times = it['times'];
        _activity.setIncoming(roomId, [
          if (times is List)
            for (final t in times)
              if (ConversationActivity.parseTime(t) case final int v) v,
        ]);
        if (_isRoomOpen(roomId)) unawaited(_activity.markRead(roomId));
      }
      setState(() {});
      _recentTimer ??= Timer.periodic(
          const Duration(seconds: 15), (_) => _refreshRecent());
    } catch (_) {
      // Older cores have no recent-chats endpoint; keep the fallback order.
    }
  }

  void _reloadOpenRoom() {
    final room = _findRoom(_selectedRoomId, AppLocalizations.of(context));
    if (room != null &&
        (room.kind == _RoomKind.group || room.kind == _RoomKind.player)) {
      unawaited(_loadRoomHistory(room));
    }
    unawaited(_refreshRecent());
  }

  /// The selected bot's picture when it serves [platform]: the avatar the
  /// core reports (official bots), else the QQ avatar of its account.
  String _botAvatarUrl(String platform) {
    final bot = _activeBot;
    if (bot == null || bot.type != platform) return '';
    return entityAvatarUrl(
          group: false,
          id: bot.loginId ?? bot.qqNumber ?? '',
          platform: platform,
          avatarUrl: bot.avatarUrl,
        ) ??
        '';
  }

  /// The conversation is on screen: selected, and in the narrow layout also
  /// entered (not just highlighted behind the list).
  bool _isRoomOpen(String roomId) =>
      roomId == _selectedRoomId &&
      (MediaQuery.sizeOf(context).width >= 780 || _mobileInRoom);

  /// Conversation-list preview: "sender: text", or just the text for the
  /// bot's own messages.
  String _previewLine({
    required String sender,
    required String content,
    required bool self,
  }) {
    final text = _plainPreview(content);
    final name = sender.trim();
    return self || name.isEmpty ? text : '$name: $text';
  }

  /// CQ codes in a one-line preview: media as a short label, mentions as
  /// @id, quotes and the rest dropped.
  String _plainPreview(String content) {
    final out = content.replaceAllMapped(
      RegExp(r'\[CQ:([a-zA-Z_]+)([^\]]*)\]'),
      (m) {
        switch (m.group(1)) {
          case 'image':
          case 'mface':
            return context.tr('app_native.chat.preview_image');
          case 'face':
            return context.tr('app_native.chat.preview_face');
          case 'record':
            return context.tr('app_native.chat.preview_voice');
          case 'file':
          case 'video':
            return context.tr('app_native.chat.preview_file');
          case 'at':
            final qq = RegExp(r'qq=([^,\]]+)').firstMatch(m.group(2) ?? '');
            return qq == null ? '' : '@${qq.group(1)} ';
          default:
            return '';
        }
      },
    );
    return out.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<void> _openRoomMenu(
    _ChatRoom room,
    BuildContext anchorCtx,
    Offset globalPosition,
  ) async {
    final isSim =
        room.kind == _RoomKind.simGroup || room.kind == _RoomKind.simPrivate;
    if (isSim) return;
    final pinned = _activity.isPinned(room.id);
    final chosen = await showStudioPopoverMenu<String>(
      context: anchorCtx,
      anchorPosition: globalPosition,
      width: 180,
      entries: [
        StudioPopoverItem<String>(
          value: 'pin',
          icon: pinned ? LucideIcons.pinOff : LucideIcons.pin,
          label: context.tr(pinned
              ? 'app_native.chat.unpin'
              : 'app_native.chat.pin'),
        ),
        if (_filterTab == 'active')
          StudioPopoverItem<String>(
            value: 'remove',
            icon: LucideIcons.x,
            label: context.tr('app_native.chat.remove'),
          ),
      ],
    );
    if (!mounted || chosen == null) return;
    if (chosen == 'pin') await _activity.togglePin(room.id);
    if (chosen == 'remove') await _activity.dismiss(room.id);
    if (mounted) setState(() {});
  }

  String _activityTimeLabel(String roomId) {
    final at = _activity.lastAt(roomId);
    return at > 0 ? _historyTimeLabel(at) : '';
  }

  List<_ChatRoom> _visibleRooms(AppLocalizations l10n) {
    final activePlat = _activeBot?.type ?? _simPlatform;
    final builtIns = <_ChatRoom>[
      _ChatRoom(
        id: 'sim:group',
        kind: _RoomKind.simGroup,
        title: l10n.t('app.chat_test_group'),
        subtitle: platformDisplayName(activePlat),
        platform: activePlat,
      ),
      _ChatRoom(
        id: 'sim:private',
        kind: _RoomKind.simPrivate,
        title: l10n.t('app.chat_test_private'),
        subtitle: platformDisplayName(activePlat),
        platform: activePlat,
      ),
    ];

    final combined = _filterTab == 'active'
        ? ([..._groupRooms, ..._playerRooms]
            .where((r) => _activity.isActive(r.id))
            .toList()
          ..sort((a, b) => _activity.compare(a.id, b.id)))
        : <_ChatRoom>[
      if (_filterTab == 'all' || _filterTab == 'groups') builtIns[0],
      if (_filterTab == 'all' || _filterTab == 'private') builtIns[1],
      if (_filterTab == 'all' || _filterTab == 'groups') ..._groupRooms,
      if (_filterTab == 'all' || _filterTab == 'private') ..._playerRooms,
    ];

    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return combined;
    return combined
        .where((r) =>
            r.title.toLowerCase().contains(q) ||
            r.subtitle.toLowerCase().contains(q))
        .toList();
  }

  _ChatRoom? _findRoom(String? id, AppLocalizations l10n) {
    if (id == null) return null;
    for (final r in _visibleRooms(l10n)) {
      if (r.id == id) return r;
    }
    final activePlat = _activeBot?.type ?? _simPlatform;
    if (id == 'sim:group') {
      return _ChatRoom(
        id: 'sim:group',
        kind: _RoomKind.simGroup,
        title: l10n.t('app.chat_test_group'),
        subtitle: platformDisplayName(activePlat),
        platform: activePlat,
      );
    }
    if (id == 'sim:private') {
      return _ChatRoom(
        id: 'sim:private',
        kind: _RoomKind.simPrivate,
        title: l10n.t('app.chat_test_private'),
        subtitle: platformDisplayName(activePlat),
        platform: activePlat,
      );
    }
    for (final r in [..._groupRooms, ..._playerRooms]) {
      if (r.id == id) return r;
    }
    return null;
  }

  Future<void> _selectRoom(_ChatRoom room, {bool enterMobileRoom = true}) async {
    setState(() {
      _selectedRoomId = room.id;
      _showRoomSettings = false;
      _roomSettingsSubPage = null;
      _roomDetail = null;
      _groupMembers = const [];
      _searchingMembers = false;
      _memberSearchCtrl.clear();
      if (enterMobileRoom) {
        _mobileNavForward = true;
        _mobileInRoom = true;
      }
    });
    _shell?.notifyBackStateChanged();
    if (room.kind == _RoomKind.group) {
      await Future.wait([
        _loadRoomHistory(room),
        _loadRoomSettingsDetail(room, silent: true),
      ]);
    } else if (room.kind == _RoomKind.player) {
      await Future.wait([
        _loadRoomHistory(room),
        _loadRoomSettingsDetail(room, silent: true),
      ]);
    }
    _scrollToBottom();
  }

  Future<void> _loadRoomHistory(_ChatRoom room) async {
    final app = context.read<AppState>();
    setState(() => _loadingMessages = true);
    try {
      // Two bots in one group both record every message; show only what the
      // selected bot received or sent.
      final bot = _activeBot;
      final query = bot != null && bot.type == room.platform
          ? '?adapterAccount=${Uri.encodeQueryComponent(bot.id)}'
          : '';
      dynamic data;
      if (room.kind == _RoomKind.group && room.groupId != null) {
        data = await app.api.getJson(
          '/api/groups/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.groupId!)}/messages$query',
        );
      } else if (room.kind == _RoomKind.player && room.userId != null) {
        data = await app.api.getJson(
          '/api/players/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.userId!)}/messages$query',
        );
      }
      if (!mounted) return;
      final list = data is List
          ? data
          : (data is Map<String, dynamic> && data['messages'] is List
              ? data['messages'] as List
              : (data is Map<String, dynamic> && data['items'] is List
                  ? data['items'] as List
                  : const []));
      final parsed = <_ChatBubble>[];
      for (var i = 0; i < list.length; i++) {
        final item = list[i];
        if (item is Map<String, dynamic>) {
          // Core rows: {sender: display name, userId, content, self, time}.
          final role = item['direction']?.toString() ?? '';
          final isBot = item['self'] == true ||
              item['isBot'] == true ||
              item['is_bot'] == true ||
              role == 'out' ||
              role == 'bot';
          final name = (item['sender'] ??
                  item['nickname'] ??
                  item['senderName'] ??
                  '')
              .toString()
              .trim();
          parsed.add(_ChatBubble(
            id: item['id']?.toString() ?? 'm-$i',
            fromSelf: isBot,
            senderName: name.isNotEmpty
                ? name
                : (isBot ? (_activeBot?.name ?? 'Dice!Next') : room.title),
            senderId: '${item['userId'] ?? ''}',
            text: item['content']?.toString() ??
                item['text']?.toString() ??
                item['message']?.toString() ??
                '',
            timeLabel: _historyTimeLabel(item['time'] ?? item['timestamp']),
          ));
        }
      }
      if (_isRoomOpen(room.id)) unawaited(_activity.markRead(room.id));
      setState(() {
        _messagesByRoom[room.id] = parsed;
        if (list.isNotEmpty && list.last is Map) {
          final last = list.last as Map;
          _activity.note(
            room.id,
            ConversationActivity.parseTime(last['time'] ?? last['timestamp']) ?? 0,
            _previewLine(
              sender: '${last['sender'] ?? ''}',
              content: '${last['content'] ?? ''}',
              self: last['self'] == true,
            ),
          );
        }
        _loadingMessages = false;
      });
      _scrollToBottom();
    } catch (_) {
      if (mounted) setState(() => _loadingMessages = false);
    }
  }

  Future<void> _loadRoomSettingsDetail(
    _ChatRoom room, {
    bool silent = false,
  }) async {
    final app = context.read<AppState>();
    if (!silent) {
      setState(() => _loadingDetail = true);
    }
    try {
      if (room.kind == _RoomKind.group && room.groupId != null) {
        final plat = Uri.encodeComponent(room.platform);
        final gid = Uri.encodeComponent(room.groupId!);
        final res = await Future.wait<dynamic>([
          app.api.getJson('/api/groups/$plat/$gid').catchError((_) => room.rawData),
          app.api.getJson('/api/groups/$plat/$gid/members').catchError((_) => const []),
        ]);
        if (!mounted || _selectedRoomId != room.id) return;
        final rawMembers = res[1];
        final mList = rawMembers is List
            ? rawMembers
            : (rawMembers is Map<String, dynamic> && rawMembers['members'] is List
                ? rawMembers['members'] as List
                : const []);
        setState(() {
          _roomDetail = res[0] is Map<String, dynamic>
              ? Map<String, dynamic>.from(res[0] as Map<String, dynamic>)
              : Map<String, dynamic>.from(room.rawData);
          _groupMembers = mList.whereType<Map<String, dynamic>>().toList();
          _loadingDetail = false;
        });
      } else if (room.kind == _RoomKind.player && room.userId != null) {
        final plat = Uri.encodeComponent(room.platform);
        final uid = Uri.encodeComponent(room.userId!);
        final detail = await app.api
            .getJson('/api/players/$plat/$uid/detail')
            .catchError((_) => room.rawData);
        if (!mounted || _selectedRoomId != room.id) return;
        setState(() {
          _roomDetail = detail is Map<String, dynamic>
              ? Map<String, dynamic>.from(detail)
              : Map<String, dynamic>.from(room.rawData);
          _loadingDetail = false;
        });
      } else {
        if (mounted) setState(() => _loadingDetail = false);
      }
    } catch (_) {
      if (mounted) setState(() => _loadingDetail = false);
    }
  }

  List<Map<String, dynamic>> _effectiveMembers(_ChatRoom room) {
    if (room.kind == _RoomKind.group) {
      return _groupMembers;
    }
    if (room.kind == _RoomKind.simGroup) {
      final botName = _activeBot?.name ?? 'Dice!Next';
      final userNick = _nicknameCtrl.text.trim().isEmpty
          ? context.tr('app_native.ui.chat.s037')
          : _nicknameCtrl.text.trim();
      return [
        {
          'userId': '10001',
          'nickname': userNick,
          'card': userNick,
          'role': 'owner',
        },
        {
          'userId': (_activeBot?.loginId ?? '').isNotEmpty
              ? _activeBot!.loginId!
              : '10000',
          'nickname': botName,
          'card': botName,
          'role': 'bot',
          'isBot': true,
        },
        {
          'userId': '10002',
          'nickname': context.tr('app_native.ui.chat.s038'),
          'card': context.tr('app_native.ui.chat.s038'),
          'role': 'admin',
        },
      ];
    }
    return const [];
  }

  String _memberDisplayName(Map<String, dynamic> m) {
    final card = m['card']?.toString().trim() ?? '';
    if (card.isNotEmpty) return card;
    final nick = m['nickname']?.toString().trim() ?? '';
    if (nick.isNotEmpty) return nick;
    return _memberId(m);
  }

  String _memberId(Map<String, dynamic> m) {
    return (m['userId'] ?? m['user_id'] ?? m['id'] ?? '').toString();
  }

  bool _isBotMember(Map<String, dynamic> m) {
    if (m['isBot'] == true || m['is_bot'] == true || m['role'] == 'bot') {
      return true;
    }
    final uid = _memberId(m);
    if (uid.isNotEmpty && _activeBot?.loginId == uid) return true;
    return false;
  }

  Future<void> _showMemberActionMenu(
    BuildContext anchorCtx,
    _ChatRoom room,
    Map<String, dynamic> member, {
    Offset? globalPosition,
  }) async {
    final uid = _memberId(member);
    final name = _memberDisplayName(member);
    final isRealGroup = room.kind == _RoomKind.group && room.groupId != null;
    final isBot = _isBotMember(member);
    final isMuted = (member['muted'] == true) ||
        ((member['shutUpTimestamp'] as num?) ?? 0) > 0;

    final chosen = await showStudioPopoverMenu<String>(
      context: anchorCtx,
      anchorPosition: globalPosition,
      width: 196,
      entries: [
        StudioPopoverHeader<String>(
          title: name,
          subtitle: uid.isNotEmpty ? 'ID: $uid' : null,
        ),
        const StudioPopoverDivider<String>(),
        StudioPopoverItem<String>(
          value: 'mention',
          icon: LucideIcons.atSign,
          label: context.tr('groups.var_at'),
        ),
        StudioPopoverItem<String>(
          value: 'dm',
          icon: LucideIcons.messageCircle,
          label: context.tr('schedules.action_send'),
        ),
        StudioPopoverItem<String>(
          value: 'poke',
          icon: LucideIcons.hand,
          label: context.tr('replies.poke_title'),
        ),
        StudioPopoverItem<String>(
          value: 'profile',
          icon: LucideIcons.userRound,
          label: context.tr('app_native.ui.chat.s039'),
        ),
        if (uid.isNotEmpty)
          StudioPopoverItem<String>(
            value: 'copy_id',
            icon: LucideIcons.copy,
            label: context.tr('app_native.ui.chat.s040'),
          ),
        if (isRealGroup) ...[
          const StudioPopoverDivider<String>(),
          StudioPopoverItem<String>(
            value: 'card',
            icon: LucideIcons.pencil,
            label: context.tr('app_native.ui.chat.s041'),
          ),
          if (!isBot) ...[
            StudioPopoverItem<String>(
              value: isMuted ? 'unmute' : 'mute_10m',
              icon: isMuted ? LucideIcons.volume2 : LucideIcons.volumeX,
              label: isMuted ? context.tr('app_native.ui.chat.s042') : context.tr('app_native.ui.chat.s043'),
            ),
            if (!isMuted)
              StudioPopoverItem<String>(
                value: 'mute_1h',
                icon: LucideIcons.clock,
                label: context.tr('app_native.ui.chat.s044'),
              ),
            const StudioPopoverDivider<String>(),
            StudioPopoverItem<String>(
              value: 'kick',
              icon: LucideIcons.userMinus,
              label: context.tr('app_native.ui.chat.s045'),
              destructive: true,
            ),
            StudioPopoverItem<String>(
              value: 'blacklist',
              icon: LucideIcons.shieldBan,
              label: context.tr('app_native.ui.chat.s046'),
              destructive: true,
            ),
          ],
        ],
      ],
    );

    if (chosen == null || !mounted) return;
    final app = context.read<AppState>();
    final plat = Uri.encodeComponent(room.platform);
    final gid = room.groupId != null ? Uri.encodeComponent(room.groupId!) : '';
    final encUid = Uri.encodeComponent(uid);

    switch (chosen) {
      case 'mention':
        _insertAtCursor('@$name ');
        return;
      case 'dm':
        final existing = _playerRooms.where(
          (r) => r.userId == uid && r.platform == room.platform,
        );
        if (existing.isNotEmpty) {
          await _selectRoom(existing.first);
        } else if (room.kind == _RoomKind.simGroup) {
          final simPriv = _findRoom('sim:private', AppLocalizations.of(context));
          if (simPriv != null) await _selectRoom(simPriv);
        } else {
          StudioShellScope.navigate(context, '/players');
        }
        return;
      case 'poke':
        if (isRealGroup && uid.isNotEmpty) {
          try {
            await app.api.postJson(
              '/api/groups/$plat/$gid/members/$encUid/poke',
              body: const {},
            );
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(context.tr('app_native.ui.chat.s047', {'p0': name}))),
              );
            }
          } catch (e) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(context.tr('app_native.ui.chat.s048', {'p0': '$e'}))),
              );
            }
          }
        } else {
          setState(() {
            _messagesByRoom.putIfAbsent(room.id, () => []).add(
                  _ChatBubble(
                    id: 'poke-${DateTime.now().microsecondsSinceEpoch}',
                    fromSelf: false,
                    senderName: 'System',
                    text: context.tr('app_native.ui.chat.s049', {'p0': name}),
                    timeLabel: _nowLabel(),
                    isSystem: true,
                  ),
                );
          });
          _scrollToBottom();
        }
        return;
      case 'profile':
        await _openMemberProfileDialog(room, member);
        return;
      case 'copy_id':
        await Clipboard.setData(ClipboardData(text: uid));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.tr('app_native.ui.chat.s050', {'p0': uid}))),
          );
        }
        return;
      case 'card':
        if (!isRealGroup || uid.isEmpty) return;
        final vals = await showStudioFormDialog(
          context,
          title: context.tr('app_native.ui.chat.s041'),
          description: '$name ($uid)',
          fields: [
            StudioFormFieldSpec(
              key: 'card',
              label: context.tr('app_native.ui.chat.s051'),
              initialValue: (member['card']?.toString() ?? name),
              hintText: context.tr('app_native.ui.chat.s052'),
              autofocus: true,
            ),
          ],
          cancelLabel: context.tr('app_native.ui.chat.s053'),
          confirmLabel: context.tr('common.save'),
        );
        if (vals == null || !mounted) return;
        try {
          await app.api.putJson(
            '/api/groups/$plat/$gid/members/$encUid/card',
            body: {'card': vals['card'] ?? ''},
          );
          await _loadRoomSettingsDetail(room, silent: true);
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.tr('app_native.ui.chat.s054', {'p0': '$e'}))),
            );
          }
        }
        return;
      case 'mute_10m':
      case 'mute_1h':
      case 'unmute':
        if (!isRealGroup || uid.isEmpty) return;
        final dur = chosen == 'unmute' ? 0 : (chosen == 'mute_1h' ? 3600 : 600);
        try {
          await app.api.postJson(
            '/api/groups/$plat/$gid/members/$encUid/ban',
            body: {'duration': dur},
          );
          await _loadRoomSettingsDetail(room, silent: true);
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.tr('app_native.ui.chat.s055', {'p0': '$e'}))),
            );
          }
        }
        return;
      case 'kick':
        if (!isRealGroup || uid.isEmpty) return;
        final ok = await _confirmDestructive(
          title: context.tr('app_native.ui.chat.s045'),
          message: context.tr('app_native.ui.chat.s056', {'p0': name, 'p1': uid}),
          confirmLabel: context.tr('app_native.ui.chat.s057'),
        );
        if (!ok || !mounted) return;
        try {
          await app.api.deleteJson('/api/groups/$plat/$gid/members/$encUid');
          await _loadRoomSettingsDetail(room, silent: true);
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.tr('app_native.ui.chat.s058', {'p0': '$e'}))),
            );
          }
        }
        return;
      case 'blacklist':
        if (uid.isEmpty) return;
        final ok = await _confirmDestructive(
          title: context.tr('app_native.ui.chat.s046'),
          message: context.tr('app_native.ui.chat.s059', {'p0': name, 'p1': uid}),
          confirmLabel: context.tr('app_native.ui.chat.s060'),
        );
        if (!ok || !mounted) return;
        try {
          await app.api.postJson(
            '/api/permissions/blacklist',
            body: {
              'type': 'user',
              'platform': room.platform,
              'id': uid,
              'reason': context.tr('app_native.ui.chat.s061', {'p0': room.title}),
            },
          );
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.tr('app_native.ui.chat.s062', {'p0': '$e'}))),
            );
          }
        }
        return;
    }
  }

  Future<bool> _confirmDestructive({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final tokens = AppTokens.of(context);
    final res = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.28),
      builder: (ctx) => Dialog(
        backgroundColor: tokens.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: tokens.hairline),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: tokens.mutedForeground,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    V2Button(
                      variant: V2ButtonVariant.ghost,
                      size: V2ButtonSize.md,
                      label: context.tr('app_native.ui.chat.s053'),
                      onPressed: () => Navigator.of(ctx).pop(false),
                    ),
                    const SizedBox(width: 8),
                    V2Button(
                      variant: V2ButtonVariant.destructive,
                      size: V2ButtonSize.md,
                      label: confirmLabel,
                      onPressed: () => Navigator.of(ctx).pop(true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return res == true;
  }

  Future<void> _openMemberProfileDialog(
    _ChatRoom room,
    Map<String, dynamic> member,
  ) async {
    final uid = _memberId(member);
    final name = _memberDisplayName(member);
    final isDesktop = MediaQuery.sizeOf(context).width >= 780;

    if (!isDesktop) {
      setState(() {
        _mobileNavForward = true;
        _profileMember = member;
        _showRoomSettings = true;
        _roomSettingsSubPage = 'member_profile';
      });
      _shell?.notifyBackStateChanged();
      return;
    }

    await showStudioDesktopModal<void>(
      context,
      title: name,
      subtitle: uid.isNotEmpty
          ? '${platformDisplayName(room.platform)} · $uid'
          : platformDisplayName(room.platform),
      leading: _MemberCircleAvatar(
        name: name,
        avatarUrl: _memberAvatarUrl(member, room.platform),
        size: 32,
        isBot: _isBotMember(member),
      ),
      maxWidth: 680,
      maxHeight: 620,
      headerTrailing: V2Button(
        variant: V2ButtonVariant.outline,
        size: V2ButtonSize.sm,
        icon: LucideIcons.atSign,
        label: context.tr('groups.var_at'),
        onPressed: () {
          Navigator.of(context).pop();
          _insertAtCursor('@$name ');
        },
      ),
      child: PlayerDetailView(
        platform: room.platform,
        userId: uid.isNotEmpty ? uid : name,
        initialData: member,
        showOpenChatButton: uid.isNotEmpty,
        onOpenChat: () {
          Navigator.of(context).pop();
          final targetId = 'player:${room.platform}:$uid';
          final existing = _playerRooms.where((r) => r.id == targetId);
          if (existing.isNotEmpty) {
            _selectRoom(existing.first);
          } else {
            _selectRoom(
              _ChatRoom(
                id: targetId,
                kind: _RoomKind.player,
                title: name,
                subtitle: uid,
                platform: room.platform,
                userId: uid,
                rawData: member,
              ),
            );
          }
        },
        onChanged: _loadRoster,
        onDeleted: () {
          Navigator.of(context).pop();
          _loadRoster();
        },
      ),
    );
  }

  /// Opens a spacious Desktop Modal on desktop (`width >= 780`) or pushes the
  /// corresponding full sub-page inside Chat Settings on mobile (`width < 780`).
  void _openGroupAppTool(_ChatRoom room, String tool) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 780;
    if (!isDesktop) {
      setState(() {
        _mobileNavForward = true;
        _showRoomSettings = true;
        _roomSettingsSubPage = tool;
      });
      _shell?.notifyBackStateChanged();
      return;
    }
    final gid = room.groupId ?? '100001';
    final d = _roomDetail ?? room.rawData;
    final adapterId = '${d['adapterId'] ?? _activeBotId ?? ''}';
    final endpointId = '${d['endpointId'] ?? ''}';
    final features = d['features'] is Map<String, dynamic>
        ? d['features'] as Map<String, dynamic>
        : d;

    switch (tool) {
      case 'files':
        showStudioDesktopModal<void>(
          context,
          title: context.tr('app_native.ui.chat.s063', {'p0': room.title}),
          subtitle: '$gid · ${platformDisplayName(room.platform)}',
          leading: const Icon(LucideIcons.folderOpen, size: 18),
          child: GroupFilesManagerView(
            platform: room.platform,
            groupId: gid,
          ),
        );
      case 'logs':
        showStudioDesktopModal<void>(
          context,
          title: context.tr('app_native.ui.chat.s064', {'p0': room.title}),
          subtitle: '$gid · ${platformDisplayName(room.platform)}',
          leading: const Icon(LucideIcons.scrollText, size: 18),
          child: GroupLogsManagerView(groupId: gid),
        );
      case 'plugins':
        showStudioDesktopModal<void>(
          context,
          title: context.tr('app_native.ui.chat.s065', {'p0': room.title}),
          subtitle: '$gid · ${platformDisplayName(room.platform)}',
          leading: const Icon(LucideIcons.puzzle, size: 18),
          child: GroupPluginsManagerView(
            platform: room.platform,
            groupId: gid,
            adapterId: adapterId,
          ),
        );
      case 'ai':
        showStudioDesktopModal<void>(
          context,
          title: context.tr('app_native.ui.chat.s066', {'p0': room.title}),
          subtitle: '$gid · ${platformDisplayName(room.platform)}',
          leading: const Icon(LucideIcons.brain, size: 18),
          child: GroupAiMemoryManagerView(
            platform: room.platform,
            groupId: gid,
            groupName: room.title,
            aiEnabled:
                d['ai_enabled'] == true || features['ai_enabled'] == true,
            onToggleAi: (v) => _updateGroupSetting(room, {'ai_enabled': v}),
          ),
        );
      case 'members':
        showStudioDesktopModal<void>(
          context,
          title: context.tr('app_native.ui.chat.s067', {'p0': room.title}),
          subtitle: '$gid · ${platformDisplayName(room.platform)}',
          leading: const Icon(LucideIcons.users, size: 18),
          child: GroupMembersManagerView(
            platform: room.platform,
            groupId: gid,
            adapterId: adapterId,
            endpointId: endpointId,
            onOpenPlayer: (m) {
              Navigator.of(context).pop();
              _openMemberProfileDialog(room, m);
            },
            onSendDm: (m) {
              Navigator.of(context).pop();
              final uid = '${m['userId'] ?? m['id'] ?? ''}';
              if (uid.isEmpty) return;
              _selectRoom(
                _ChatRoom(
                  id: 'player:${room.platform}:$uid',
                  kind: _RoomKind.player,
                  title: _memberDisplayName(m),
                  subtitle: uid,
                  platform: room.platform,
                  userId: uid,
                  rawData: m,
                ),
              );
            },
          ),
        );
    }
  }

  Future<void> _leaveGroupRoom(_ChatRoom room) async {
    if (room.groupId == null) return;
    final ok = await _confirmDestructive(
      title: context.tr('app_native.ui.chat.s068'),
      message: context.tr('app_native.ui.chat.s069', {'p0': room.title, 'p1': '${room.groupId}'}),
      confirmLabel: context.tr('app_native.ui.chat.s068'),
    );
    if (!ok || !mounted) return;
    final app = context.read<AppState>();
    try {
      await app.api.deleteJson(
        '/api/groups/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.groupId!)}',
        body: {'leave': true},
      );
      if (!mounted) return;
      setState(() {
        _mobileNavForward = false;
        _showRoomSettings = false;
        _roomSettingsSubPage = null;
        _selectedRoomId = 'sim:group';
        _mobileInRoom = false;
      });
      _shell?.notifyBackStateChanged();
      await _loadRoster();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('app_native.ui.chat.s070', {'p0': '$e'}))),
        );
      }
    }
  }

  String _resolveLocale(String appLangCode) {
    if (_replyLang == 'panel') {
      return switch (appLangCode) {
        'zh-Hant' => 'zh-TW',
        'en' => 'en-US',
        'ja' => 'ja-JP',
        _ => 'zh-CN',
      };
    }
    return _replyLang;
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_msgScrollCtrl.hasClients) return;
      _msgScrollCtrl.animateTo(
        _msgScrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 190),
        curve: Curves.easeOutCubic,
      );
    });
  }

  KeyEventResult _handleComposerKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _cmdHistory.isEmpty) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final next = _cmdHistoryIdx < 0
          ? _cmdHistory.length - 1
          : (_cmdHistoryIdx > 0 ? _cmdHistoryIdx - 1 : 0);
      _cmdHistoryIdx = next;
      _composerCtrl.text = _cmdHistory[next];
      _composerCtrl.selection =
          TextSelection.collapsed(offset: _composerCtrl.text.length);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
        _cmdHistoryIdx >= 0) {
      if (_cmdHistoryIdx < _cmdHistory.length - 1) {
        _cmdHistoryIdx++;
        _composerCtrl.text = _cmdHistory[_cmdHistoryIdx];
      } else {
        _cmdHistoryIdx = -1;
        _composerCtrl.clear();
      }
      _composerCtrl.selection =
          TextSelection.collapsed(offset: _composerCtrl.text.length);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _sendMessage(_ChatRoom room, String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || _sending) return;

    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    final nick = _nicknameCtrl.text.trim().isEmpty
        ? l10n.t('playground.default_nick')
        : _nicknameCtrl.text.trim();

    _cmdHistory.add(text);
    _cmdHistoryIdx = -1;

    final list = _messagesByRoom.putIfAbsent(room.id, () => []);
    setState(() {
      _sending = true;
      _composerCtrl.clear();
      list.add(_ChatBubble(
        id: 'u-${DateTime.now().microsecondsSinceEpoch}',
        fromSelf: true,
        senderName: nick,
        text: text,
        timeLabel: _nowLabel(),
      ));
    });
    _scrollToBottom();

    try {
      // Real group / private rooms always send through the bot, exactly like the
      // WebUI chat tab; only simulator rooms go to the command test bench.
      final isRealGroup = room.kind == _RoomKind.group && room.groupId != null;
      final isRealPlayer = room.kind == _RoomKind.player && room.userId != null;

      if (isRealGroup || isRealPlayer) {
        // Empty account lets the core pick any connected adapter of the
        // room's platform; the selected bot is only used when it matches.
        final bot = _activeBot;
        final account =
            bot != null && bot.type == room.platform ? bot.id : '';
        final base = isRealGroup
            ? '/api/groups/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.groupId!)}'
            : '/api/players/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.userId!)}';
        await app.api.postJson(
          '$base/messages',
          body: {
            'text': text,
            'adapterAccount': account,
            'endpointId': '${room.rawData['endpointId'] ?? ''}',
          },
        );
        if (!mounted) return;
        // Show what the platform actually recorded (the bot's own message and
        // any reply) instead of the optimistic bubble.
        await _loadRoomHistory(room);
      } else {
        final res = await app.api.sendPlaygroundMessage(
          text: text,
          platform: room.platform,
          messageType: (room.kind == _RoomKind.simPrivate || isRealPlayer)
              ? 'private'
              : 'group',
          nickname: nick,
          locale: _resolveLocale(app.languageCode),
          groupId: room.groupId ?? '100001',
          userId: room.userId ?? '10001',
        );
        if (!mounted) return;
        app.markCoreReachable();

        final replyTexts = res.segments.isNotEmpty
            ? res.segments
            : (res.reply.isNotEmpty ? [res.reply] : const <String>[]);

        setState(() {
          if (res.error != null && res.error!.isNotEmpty) {
            list.add(_ChatBubble(
              id: 'e-${DateTime.now().microsecondsSinceEpoch}',
              fromSelf: false,
              senderName: 'Dice!Next',
              text: res.error!,
              timeLabel: _nowLabel(),
              isSystem: true,
            ));
          } else if (replyTexts.isEmpty) {
            list.add(_ChatBubble(
              id: 'n-${DateTime.now().microsecondsSinceEpoch}',
              fromSelf: false,
              senderName: 'Dice!Next',
              text: l10n.t('playground.no_reply'),
              timeLabel: _nowLabel(),
              isSystem: true,
            ));
          } else {
            for (var i = 0; i < replyTexts.length; i++) {
              list.add(_ChatBubble(
                id: 'b-${DateTime.now().microsecondsSinceEpoch}-$i',
                fromSelf: false,
                senderName: _activeBot?.name ?? 'Dice!Next',
                text: replyTexts[i],
                timeLabel: _nowLabel(),
              ));
            }
          }
        });
      }
    } on CoreUnreachableException catch (e) {
      if (!mounted) return;
      app.markCoreDisconnected();
      setState(() {
        list.add(_ChatBubble(
          id: 'err-${DateTime.now().microsecondsSinceEpoch}',
          fromSelf: false,
          senderName: 'System',
          text: e.message,
          timeLabel: _nowLabel(),
          isSystem: true,
        ));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        list.add(_ChatBubble(
          id: 'err-${DateTime.now().microsecondsSinceEpoch}',
          fromSelf: false,
          senderName: 'System',
          text: e.toString(),
          timeLabel: _nowLabel(),
          isSystem: true,
        ));
      });
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollToBottom();
        _composerFocus.requestFocus();
      }
    }
  }

  void _insertAtCursor(String snippet) {
    final val = _composerCtrl.value;
    final text = val.text;
    final sel = val.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : text.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : text.length;
    final nextText = text.replaceRange(start, end, snippet);
    _composerCtrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
    _composerFocus.requestFocus();
  }

  void _wrapSelection(String prefix, String suffix, String placeholder) {
    final val = _composerCtrl.value;
    final text = val.text;
    final sel = val.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : text.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : text.length;
    final selected = start < end ? text.substring(start, end) : placeholder;
    final inserted = '$prefix$selected$suffix';
    final nextText = text.replaceRange(start, end, inserted);
    _composerCtrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: start + prefix.length,
        extentOffset: start + prefix.length + selected.length,
      ),
    );
    _composerFocus.requestFocus();
  }

  Widget _composerToolbarDivider(AppTokens tokens) => Container(
        width: 1,
        height: 16,
        margin: const EdgeInsets.symmetric(horizontal: 5),
        color: tokens.hairline,
      );

  Future<void> _openEmojiPicker() async {
    final tokens = AppTokens.of(context);
    final chosen = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.28),
      builder: (ctx) => Dialog(
        backgroundColor: tokens.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: tokens.hairline),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      context.tr('app_native.ui.chat.s071'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                    const Spacer(),
                    V2Button(
                      variant: V2ButtonVariant.ghost,
                      size: V2ButtonSize.icon,
                      icon: LucideIcons.x,
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (emoji, label) in _composerEmojis)
                      Tooltip(
                        message: label,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => Navigator.of(ctx).pop(emoji),
                          child: Container(
                            width: 44,
                            height: 44,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: tokens.surface,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              emoji,
                              style: const TextStyle(fontSize: 22),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (chosen != null && mounted) {
      _insertAtCursor(chosen);
    }
  }

  Future<void> _openVariablePicker() async {
    final chosen = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.28),
      builder: (_) => const _VariablePickerDialog(),
    );
    if (chosen != null && mounted) {
      _insertAtCursor(chosen);
    }
  }

  Future<void> _openImageResourcePicker() async {
    final app = context.read<AppState>();
    final tokens = AppTokens.of(context);
    List<Map<String, dynamic>> images = const [];
    try {
      final raw = await app.api.getJson(
        '/api/resources/images?directory=&page=1&size=60&sort=modified&dir=desc&trash=0',
      );
      if (raw is List) {
        images = raw
            .whereType<Map<String, dynamic>>()
            .where((e) => e['isDirectory'] != true)
            .toList();
      } else if (raw is Map<String, dynamic>) {
        final list = raw['items'] ?? raw['files'] ?? raw['images'];
        if (list is List) {
          images = list
              .whereType<Map<String, dynamic>>()
              .where((e) => e['isDirectory'] != true)
              .toList();
        }
      }
    } catch (_) {
      images = const [];
    }
    if (!mounted) return;
    final chosen = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.28),
      builder: (ctx) => Dialog(
        backgroundColor: tokens.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: tokens.hairline),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, maxHeight: 420),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.imagePlus, size: 17, color: tokens.primary),
                    const SizedBox(width: 8),
                    Text(
                      context.tr('app_native.ui.chat.s072'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                    const Spacer(),
                    V2Button(
                      variant: V2ButtonVariant.ghost,
                      size: V2ButtonSize.icon,
                      icon: LucideIcons.x,
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (images.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Column(
                      children: [
                        Text(
                          context.tr('app_native.ui.chat.s073'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: tokens.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 14),
                        V2Button(
                          variant: V2ButtonVariant.outline,
                          size: V2ButtonSize.md,
                          icon: LucideIcons.code,
                          label: context.tr('app_native.ui.chat.s074'),
                          onPressed: () =>
                              Navigator.of(ctx).pop('{image:example.png}'),
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: images.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: tokens.hairline),
                      itemBuilder: (_, idx) {
                        final img = images[idx];
                        final name =
                            (img['name'] ?? img['path'] ?? img['id'] ?? '')
                                .toString();
                        final code =
                            (img['code'] ?? '{image:$name}').toString();
                        return InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => Navigator.of(ctx).pop(code),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons.image,
                                  size: 16,
                                  color: tokens.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: tokens.foreground,
                                    ),
                                  ),
                                ),
                                Text(
                                  code,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontFamily: 'monospace',
                                    color: tokens.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (chosen != null && mounted) {
      _insertAtCursor(chosen);
    }
  }

  Future<void> _openBotSwitcherPopover(BuildContext anchorContext) async {
    final l10n = AppLocalizations.of(context);
    final active = _activeBot;

    final chosen = await showStudioPopoverMenu<String>(
      context: anchorContext,
      width: 244,
      entries: [
        StudioPopoverItem<String>(
          value: 'bot:__default__',
          leading: const DiceNextLogo(size: 18),
          label: l10n.t('app.chat_bot_default'),
          selected: _activeBotId == null,
        ),
        for (final bot in _adapters)
          StudioPopoverItem<String>(
            value: 'bot:${bot.id}',
            leading: PlatformSvgIcon(platform: bot.type, size: 17),
            label: bot.name,
            selected: _activeBotId == bot.id,
          ),
        const StudioPopoverDivider<String>(),
        StudioPopoverItem<String>(
          value: 'nav:/adapters',
          icon: LucideIcons.plugZap,
          label: l10n.t('app.chat_open_adapters'),
        ),
        StudioPopoverItem<String>(
          value: 'nav:scoped-settings',
          icon: LucideIcons.slidersHorizontal,
          label: l10n.t('app.chat_bot_scoped_settings'),
        ),
      ],
    );

    if (chosen == null || !mounted) return;
    if (chosen == 'bot:__default__') {
      setState(() => _activeBotId = null);
      _reloadOpenRoom();
    } else if (chosen.startsWith('bot:')) {
      final id = chosen.substring(4);
      final matched = _adapters.where((a) => a.id == id);
      setState(() {
        _activeBotId = id;
        if (matched.isNotEmpty) _simPlatform = matched.first.type;
      });
      _reloadOpenRoom();
    } else if (chosen == 'nav:/adapters') {
      StudioShellScope.navigate(context, '/adapters');
    } else if (chosen == 'nav:scoped-settings') {
      await showSettingsModal(
        context,
        section: 'features',
        scope: active != null ? 'account' : 'global',
        target: active?.id,
      );
    }
  }

  Future<void> _updateGroupSetting(
    _ChatRoom room,
    Map<String, dynamic> patch,
  ) async {
    if (room.groupId == null) return;
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    try {
      await app.api.putJson(
        '/api/groups/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.groupId!)}',
        body: patch,
      );
      if (!mounted) return;
      setState(() {
        _roomDetail = {...?_roomDetail, ...patch};
      });
      await _loadRoster();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${l10n.t('common.operation_fail')}: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isSplit = constraints.maxWidth >= 780;
        final canShowMembersRail = constraints.maxWidth >= 960;
        final room = _findRoom(_selectedRoomId, l10n);
        final isGroupRoom = room != null &&
            (room.kind == _RoomKind.group || room.kind == _RoomKind.simGroup);

        if (!isSplit) {
          final Widget mobileChild;
          Widget? underlying;
          if (_mobileInRoom && room != null) {
            if (_showRoomSettings && _roomSettingsSubPage != null) {
              mobileChild = KeyedSubtree(
                key: ValueKey('chat-settings-sub:${room.id}:$_roomSettingsSubPage'),
                child: _buildMobileSettingsPage(room, l10n, tokens),
              );
              underlying = _buildMobileSettingsPage(
                room,
                l10n,
                tokens,
                forceSubPage: null,
                useForceSubPage: true,
              );
            } else if (_showRoomSettings) {
              mobileChild = KeyedSubtree(
                key: ValueKey('chat-settings:${room.id}'),
                child: _buildMobileSettingsPage(room, l10n, tokens),
              );
              underlying = _buildChatRoomPane(
                room,
                l10n,
                tokens,
                isSplit: false,
                canShowMembersRail: false,
              );
            } else {
              mobileChild = KeyedSubtree(
                key: ValueKey('chat-room:${room.id}'),
                child: _buildChatRoomPane(
                  room,
                  l10n,
                  tokens,
                  isSplit: false,
                  canShowMembersRail: false,
                ),
              );
              underlying = _buildConversationListPane(l10n, tokens, isSplit: false);
            }
          } else {
            mobileChild = KeyedSubtree(
              key: const ValueKey('chat-list'),
              child: _buildConversationListPane(l10n, tokens, isSplit: false),
            );
          }

          return StudioDirectionalSwitcher(
            forward: _mobileNavForward,
            canSwipeBack: _mobileInRoom &&
                room != null &&
                (_showRoomSettings || widget.initialRoomId == null),
            underlyingChild: underlying,
            onSwipeBack: () {
              if (_showRoomSettings && _roomSettingsSubPage != null) {
                setState(() {
                  _mobileNavForward = false;
                  _roomSettingsSubPage = null;
                });
              } else if (_showRoomSettings) {
                setState(() {
                  _mobileNavForward = false;
                  _showRoomSettings = false;
                });
              } else if (_mobileInRoom) {
                setState(() {
                  _mobileNavForward = false;
                  _mobileInRoom = false;
                });
              }
              _shell?.notifyBackStateChanged();
            },
            child: mobileChild,
          );
        }

        final showRightRail = canShowMembersRail && _showMembersSidebar;
        final isDark = Theme.of(context).brightness == Brightness.dark;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 268,
              child: _buildConversationListPane(l10n, tokens, isSplit: true),
            ),
            VerticalDivider(width: 1, color: tokens.hairline),
            Expanded(
              child: room == null
                  ? Container(
                      color: isDark ? tokens.rail : const Color(0xFFF4F5F7),
                      alignment: Alignment.center,
                      child: Text(
                        l10n.t('app.chat_empty_select'),
                        style: TextStyle(
                          fontSize: 13.5,
                          color: tokens.mutedForeground,
                        ),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Fixed full-width top action bar spanning ABOVE both
                        // the message area and the right-side rail.
                        _buildChatRoomHeader(
                          room,
                          l10n,
                          tokens,
                          isSplit: true,
                          canShowMembersRail: canShowMembersRail,
                        ),
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: _buildChatRoomMessagesAndComposer(
                                      room,
                                      l10n,
                                      tokens,
                                      isSplit: true,
                                    ),
                                  ),
                                  StudioAnimatedSidePanel(
                                    visible: showRightRail,
                                    width: 232,
                                    child: isGroupRoom
                                        ? _buildGroupMembersSidebar(
                                            room,
                                            tokens,
                                          )
                                        : _buildPlayerInfoSidebar(room, tokens),
                                  ),
                                ],
                              ),
                              // Smoothly animated floating QQ NT Session Settings
                              // overlay card stacked ON TOP OF the right rail!
                              StudioAnimatedOverlayDrawer(
                                visible: _showRoomSettings,
                                onDismiss: () {
                                  setState(() {
                                    _showRoomSettings = false;
                                    _roomSettingsSubPage = null;
                                  });
                                  _shell?.notifyBackStateChanged();
                                },
                                child: _buildDesktopRoomSettingsPanel(
                                  room,
                                  l10n,
                                  tokens,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildConversationListPane(
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isSplit,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final active = _activeBot;
    final rooms = _visibleRooms(l10n);
    final searchFill = isDark ? tokens.surface : const Color(0xFFF2F3F5);

    return Container(
      color: isDark ? tokens.card : Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // QQ NT-style compact top bar: circular active Bot avatar + search box + '+' action
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Compact Bot Avatar bar (drops down AppFlowy popover right under button)
                Builder(
                  builder: (btnCtx) => InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _openBotSwitcherPopover(btnCtx),
                    child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 3,
                    ),
                    child: Row(
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: searchFill,
                                shape: BoxShape.circle,
                                border: Border.all(color: tokens.hairline),
                              ),
                              alignment: Alignment.center,
                              child: active != null
                                  ? PlatformSvgIcon(
                                      platform: active.type,
                                      size: 16,
                                    )
                                  : const DiceNextLogo(size: 18),
                            ),
                            Positioned(
                              right: -1,
                              bottom: -1,
                              child: Container(
                                width: 9.5,
                                height: 9.5,
                                decoration: BoxDecoration(
                                  color: active == null ||
                                          active.status == 'connected'
                                      ? tokens.success
                                      : tokens.mutedForeground,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: isDark ? tokens.card : Colors.white,
                                    width: 1.8,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            active?.name ?? l10n.t('app.chat_bot_default'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.foreground,
                            ),
                          ),
                        ),
                        Icon(
                          LucideIcons.chevronDown,
                          size: 13.5,
                          color: tokens.mutedForeground,
                        ),
                      ],
                    ),
                  ),
                  ),
                ),
                const SizedBox(height: 8),
                // QQ NT borderless soft-gray search bar + compact square '+' button
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 30,
                        decoration: BoxDecoration(
                          color: searchFill,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        alignment: Alignment.center,
                        child: TextField(
                          controller: _searchCtrl,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: tokens.foreground,
                          ),
                          decoration: InputDecoration(
                            hintText: l10n.t('common.search'),
                            hintStyle: TextStyle(
                              fontSize: 12.5,
                              color: tokens.mutedForeground,
                            ),
                            prefixIcon: Icon(
                              LucideIcons.search,
                              size: 13.5,
                              color: tokens.mutedForeground,
                            ),
                            prefixIconConstraints:
                                const BoxConstraints(minWidth: 30),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 7,
                            ),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // Compact filter strip
                Row(
                  children: [
                    for (final (key, label) in [
                      ('active', l10n.t('app_native.chat.tab_active')),
                      ('all', l10n.t('app.chat_all')),
                      ('groups', l10n.t('app.chat_groups')),
                      ('private', l10n.t('app.chat_private')),
                    ]) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => setState(() => _filterTab = key),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _filterTab == key
                                ? searchFill
                                : searchFill.withValues(alpha: 0),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: _filterTab == key
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: _filterTab == key
                                  ? tokens.foreground
                                  : tokens.mutedForeground,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ],
                ),
              ],
            ),
          ),

          // Conversation list (circular 42px avatars + QQ NT soft gray selection)
          Expanded(
            child: _loadingRoster && _groupRooms.isEmpty && _playerRooms.isEmpty
                ? Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: tokens.primary,
                    ),
                  )
                : rooms.isEmpty && _filterTab == 'active'
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        l10n.t('app_native.chat.active_empty'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: tokens.mutedForeground,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
                    itemCount: rooms.length,
                    itemBuilder: (ctx, i) {
                      final room = rooms[i];
                      final selected = isSplit && _selectedRoomId == room.id;
                      final roomMsgs = _messagesByRoom[room.id];
                      final lastMsg = (roomMsgs != null && roomMsgs.isNotEmpty)
                          ? _previewLine(
                              sender: roomMsgs.last.senderName,
                              content: roomMsgs.last.text,
                              self: roomMsgs.last.fromSelf,
                            )
                          : (_activity.preview(room.id) ??
                              (_filterTab == 'active' ? '' : room.subtitle));
                      final lastTime = (roomMsgs != null && roomMsgs.isNotEmpty)
                          ? roomMsgs.last.timeLabel
                          : _activityTimeLabel(room.id);
                      return Builder(
                        builder: (tileCtx) => _ConversationTile(
                          room: room,
                          preview: lastMsg,
                          timeLabel: lastTime,
                          selected: selected,
                          pinned: _activity.isPinned(room.id),
                          unread: _isRoomOpen(room.id)
                              ? 0
                              : _activity.unread(room.id),
                          onTap: () => _selectRoom(room),
                          onMenu: (pos) => _openRoomMenu(room, tileCtx, pos),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatRoomPane(
    _ChatRoom room,
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isSplit,
    required bool canShowMembersRail,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildChatRoomHeader(
          room,
          l10n,
          tokens,
          isSplit: isSplit,
          canShowMembersRail: canShowMembersRail,
        ),
        Expanded(
          child: _buildChatRoomMessagesAndComposer(
            room,
            l10n,
            tokens,
            isSplit: isSplit,
          ),
        ),
      ],
    );
  }

  /// Fixed full-width top action bar for the active chat room.
  /// - Clean room title (no redundant online dot).
  /// - Generous 36×36 rounded-rectangle action buttons matching the collapsed
  ///   left sidebar style (`radius: tokens.r(10)`, `18px` icons).
  Widget _buildChatRoomHeader(
    _ChatRoom room,
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isSplit,
    required bool canShowMembersRail,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canvasBg = isDark ? tokens.rail : const Color(0xFFF4F5F7);
    final isSim =
        room.kind == _RoomKind.simGroup || room.kind == _RoomKind.simPrivate;
    final isGroupRoom =
        room.kind == _RoomKind.group || room.kind == _RoomKind.simGroup;

    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: canvasBg,
        border: Border(bottom: BorderSide(color: tokens.hairline)),
      ),
      child: Row(
        children: [
          if (!isSplit) ...[
            _ChatHeaderActionButton(
              icon: LucideIcons.chevronLeft,
              tooltip: context.tr('common.back'),
              onPressed: () {
                if (_shell != null) {
                  _shell!.goBack();
                } else {
                  setState(() {
                    _mobileNavForward = false;
                    _mobileInRoom = false;
                    _showRoomSettings = false;
                  });
                }
              },
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              room.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: tokens.foreground,
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (!isSim && room.kind == _RoomKind.group) ...[
            if (isSplit) ...[
              _ChatHeaderActionButton(
                icon: LucideIcons.folderOpen,
                tooltip: context.tr('groups.tab_files'),
                onPressed: () => _openGroupAppTool(room, 'files'),
              ),
              const SizedBox(width: 2),
              _ChatHeaderActionButton(
                icon: LucideIcons.scrollText,
                tooltip: context.tr('nav.logs'),
                onPressed: () => _openGroupAppTool(room, 'logs'),
              ),
              const SizedBox(width: 2),
              _ChatHeaderActionButton(
                icon: LucideIcons.puzzle,
                tooltip: context.tr('app_native.ui.chat.s075'),
                onPressed: () => _openGroupAppTool(room, 'plugins'),
              ),
              const SizedBox(width: 2),
              _ChatHeaderActionButton(
                icon: LucideIcons.brain,
                tooltip: context.tr('app_native.ui.chat.s076'),
                onPressed: () => _openGroupAppTool(room, 'ai'),
              ),
              const SizedBox(width: 2),
            ],
            _ChatHeaderActionButton(
              icon: LucideIcons.history,
              tooltip: l10n.t('app.chat_fetch_history'),
              onPressed: () => _loadRoomHistory(room),
            ),
            const SizedBox(width: 2),
          ],
          if (isSplit &&
              room.kind == _RoomKind.player &&
              room.userId != null) ...[
            _ChatHeaderActionButton(
              icon: LucideIcons.idCard,
              tooltip: context.tr('app_native.ui.chat.s077'),
              onPressed: () => _openMemberProfileDialog(room, {
                'userId': room.userId,
                'nickname': room.title,
                ...room.rawData,
              }),
            ),
            const SizedBox(width: 2),
          ],
          _ChatHeaderActionButton(
            icon: LucideIcons.slidersHorizontal,
            tooltip: l10n.t('app.chat_bot_scoped_settings'),
            onPressed: () => showSettingsModal(
              context,
              section: 'features',
              scope: _activeBot != null ? 'account' : 'adapter',
              target: _activeBot?.id ?? room.platform,
            ),
          ),
          if (canShowMembersRail) ...[
            const SizedBox(width: 2),
            _ChatHeaderActionButton(
              icon: isGroupRoom ? LucideIcons.users : LucideIcons.userRound,
              tooltip: isGroupRoom ? context.tr('app_native.ui.chat.s078') : context.tr('app_native.ui.chat.s079'),
              active: _showMembersSidebar,
              onPressed: () {
                setState(() {
                  _showMembersSidebar = !_showMembersSidebar;
                });
              },
            ),
          ],
          const SizedBox(width: 2),
          _ChatHeaderActionButton(
            icon: LucideIcons.ellipsis,
            tooltip: l10n.t('app.chat_room_settings'),
            active: _showRoomSettings,
            onPressed: () {
              final next = !_showRoomSettings;
              setState(() {
                _mobileNavForward = next;
                _showRoomSettings = next;
                if (!next) _roomSettingsSubPage = null;
              });
              _shell?.notifyBackStateChanged();
              if (next) _loadRoomSettingsDetail(room);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildChatRoomMessagesAndComposer(
    _ChatRoom room,
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isSplit,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canvasBg = isDark ? tokens.rail : const Color(0xFFF4F5F7);
    final messages = _messagesByRoom[room.id] ?? const [];
    final isSim =
        room.kind == _RoomKind.simGroup || room.kind == _RoomKind.simPrivate;

    return Container(
      color: canvasBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [

          // QQ NT message canvas (centered timestamps + circular avatars on both left & right)
          Expanded(
            child: _loadingMessages && messages.isEmpty
                ? Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: tokens.primary,
                    ),
                  )
                : messages.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            l10n.t('app.chat_no_messages'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: tokens.mutedForeground,
                            ),
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _msgScrollCtrl,
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                        itemCount: messages.length + (_sending ? 1 : 0),
                        itemBuilder: (ctx, i) {
                          if (i == messages.length) {
                            return Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Row(
                                children: [
                                  _CircularRoomAvatar(
                                    room: room,
                                    size: 34,
                                  ),
                                  const SizedBox(width: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? tokens.card
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: tokens.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }
                          final msg = messages[i];
                          final showTime = i == 0 ||
                              (msg.timeLabel.isNotEmpty &&
                                  messages[i - 1].timeLabel != msg.timeLabel);
                          return _MessageBubbleWidget(
                            msg: msg,
                            room: room,
                            showTime: showTime,
                            botAvatarUrl: _botAvatarUrl(room.platform),
                          );
                        },
                      ),
          ),

          // Resizable QQ NT / CatOfficial rich composer:
          // - Top vertical drag handle lets the user pull upward to expand input space
          // - Rich toolbar (Emoji, Image, @Mention, Variable Picker, Markdown, Quick Dice, Clear)
          // - Expanding borderless multiline editor
          // - Unified generous V2ButtonSize.md Send button with comfortable inset
          MouseRegion(
            cursor: SystemMouseCursors.resizeRow,
            onEnter: (_) => setState(() => _hoverResizeHandle = true),
            onExit: (_) => setState(() => _hoverResizeHandle = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) =>
                  setState(() => _resizingComposer = true),
              onVerticalDragUpdate: (details) {
                final maxH = (MediaQuery.sizeOf(context).height * 0.52)
                    .clamp(220.0, 460.0);
                setState(() {
                  _composerHeight =
                      (_composerHeight - details.delta.dy).clamp(156.0, maxH);
                });
              },
              onVerticalDragEnd: (_) =>
                  setState(() => _resizingComposer = false),
              onVerticalDragCancel: () =>
                  setState(() => _resizingComposer = false),
              child: SizedBox(
                height: 10,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Divider(height: 1, color: tokens.hairline),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      width: _resizingComposer || _hoverResizeHandle ? 42 : 28,
                      height: 3.5,
                      decoration: BoxDecoration(
                        color: _resizingComposer
                            ? tokens.primary
                            : (_hoverResizeHandle
                                ? tokens.mutedForeground.withValues(alpha: 0.45)
                                : tokens.hairline),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Container(
            height: _composerHeight,
            color: canvasBg,
            padding: const EdgeInsets.fromLTRB(16, 2, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Rich Editing Toolbar (CatOfficial + V2 WebUI Replies + Playground)
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _ComposerToolButton(
                              icon: LucideIcons.smile,
                              tooltip: context.tr('app_native.ui.chat.s071'),
                              onPressed: _sending ? null : _openEmojiPicker,
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.imagePlus,
                              tooltip: context.tr('app_native.ui.chat.s072'),
                              onPressed:
                                  _sending ? null : _openImageResourcePicker,
                            ),
                            if (room.kind == _RoomKind.group ||
                                room.kind == _RoomKind.simGroup)
                              _ComposerToolButton(
                                icon: LucideIcons.atSign,
                                tooltip: context.tr('app_native.ui.chat.s080'),
                                onPressed: _sending
                                    ? null
                                    : () => _insertAtCursor(
                                          room.platform == 'qq_official'
                                              ? '<qqbot-at-everyone /> '
                                              : context.tr('app_native.ui.chat.s081'),
                                        ),
                              ),
                            _ComposerToolButton(
                              icon: LucideIcons.braces,
                              tooltip: context.tr('app_native.ui.chat.s082'),
                              onPressed: _sending ? null : _openVariablePicker,
                            ),
                            _composerToolbarDivider(tokens),
                            _ComposerToolButton(
                              icon: LucideIcons.bold,
                              tooltip: context.tr('app_native.ui.chat.s083'),
                              onPressed: _sending
                                  ? null
                                  : () => _wrapSelection('**', '**', context.tr('app_native.ui.chat.s084')),
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.italic,
                              tooltip: context.tr('app_native.ui.chat.s085'),
                              onPressed: _sending
                                  ? null
                                  : () => _wrapSelection('*', '*', context.tr('app_native.ui.chat.s086')),
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.strikethrough,
                              tooltip: context.tr('app_native.ui.chat.s087'),
                              onPressed: _sending
                                  ? null
                                  : () => _wrapSelection('~~', '~~', context.tr('app_native.ui.chat.s088')),
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.code,
                              tooltip: context.tr('app_native.ui.chat.s089'),
                              onPressed: _sending
                                  ? null
                                  : () => _wrapSelection('`', '`', 'code'),
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.quote,
                              tooltip: context.tr('app_native.ui.chat.s090'),
                              onPressed: _sending
                                  ? null
                                  : () => _insertAtCursor('> '),
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.link2,
                              tooltip: context.tr('app_native.ui.chat.s091'),
                              onPressed: _sending
                                  ? null
                                  : () => _wrapSelection(
                                        '[',
                                        '](https://)',
                                        context.tr('app_native.ui.chat.s092'),
                                      ),
                            ),
                            if (isSim) ...[
                              _composerToolbarDivider(tokens),
                              _ComposerToolButton(
                                icon: LucideIcons.dices,
                                tooltip: context.tr('app_native.ui.chat.s093'),
                                active: _showQuickBar,
                                onPressed: () => setState(
                                  () => _showQuickBar = !_showQuickBar,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _ComposerToolButton(
                      icon: LucideIcons.trash2,
                      tooltip: l10n.t('playground.clear'),
                      onPressed: () {
                        setState(() {
                          _messagesByRoom[room.id] = [];
                        });
                      },
                    ),
                  ],
                ),
                if (isSim && _showQuickBar) ...[
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 26,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _quickRollCommands.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (_, idx) {
                        final cmd = _quickRollCommands[idx];
                        return _QuickDiceChip(
                          label: cmd,
                          onTap: _sending
                              ? null
                              : () => _sendMessage(room, cmd),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                // Borderless transparent expanding multi-line editor
                Expanded(
                  child: Focus(
                    onKeyEvent: _handleComposerKey,
                    child: TextField(
                      controller: _composerCtrl,
                      focusNode: _composerFocus,
                      expands: true,
                      minLines: null,
                      maxLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      textInputAction: TextInputAction.send,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.5,
                        color: tokens.foreground,
                      ),
                      decoration: InputDecoration(
                        hintText: isSim
                            ? l10n.t('playground.input_placeholder')
                            : l10n.t('app.chat_real_send_hint'),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 4,
                        ),
                      ),
                      onSubmitted: (v) => _sendMessage(room, v),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 4, bottom: 2),
                  child: Row(
                    children: [
                      if (isSplit)
                        Expanded(
                          child: Text(
                            context.tr('app_native.ui.chat.s094'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color:
                                  tokens.mutedForeground.withValues(alpha: 0.72),
                            ),
                          ),
                        )
                      else
                        const Spacer(),
                      const SizedBox(width: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 96),
                        child: V2Button(
                          size: V2ButtonSize.md,
                          icon: LucideIcons.send,
                          label: l10n.t('playground.send'),
                          onPressed: _sending
                              ? null
                              : () => _sendMessage(room, _composerCtrl.text),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Desktop right-side Group Members rail (QQ NT / CatOfficial reference).
  Widget _buildGroupMembersSidebar(_ChatRoom room, AppTokens tokens) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final members = _effectiveMembers(room);
    final q = _memberSearchCtrl.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? members
        : members.where((m) {
            final name = _memberDisplayName(m).toLowerCase();
            final id = _memberId(m).toLowerCase();
            return name.contains(q) || id.contains(q);
          }).toList();

    return Container(
      width: 232,
      decoration: BoxDecoration(
        color: isDark ? tokens.card : Colors.white,
        border: Border(left: BorderSide(color: tokens.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    context.tr('app_native.ui.chat.s095', {'p0': '${members.length}'}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.foreground,
                    ),
                  ),
                ),
                V2Button(
                  variant: _searchingMembers
                      ? V2ButtonVariant.secondary
                      : V2ButtonVariant.ghost,
                  size: V2ButtonSize.icon,
                  icon: _searchingMembers ? LucideIcons.x : LucideIcons.search,
                  tooltip: _searchingMembers ? context.tr('app_native.ui.chat.s096') : context.tr('app_native.ui.chat.s097'),
                  onPressed: () {
                    setState(() {
                      _searchingMembers = !_searchingMembers;
                      if (!_searchingMembers) _memberSearchCtrl.clear();
                    });
                  },
                ),
              ],
            ),
          ),
          if (_searchingMembers)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Container(
                height: 30,
                decoration: BoxDecoration(
                  color: isDark ? tokens.surface : const Color(0xFFF2F3F5),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: TextField(
                  controller: _memberSearchCtrl,
                  autofocus: true,
                  style: TextStyle(fontSize: 12.5, color: tokens.foreground),
                  decoration: InputDecoration(
                    hintText: context.tr('app_native.ui.chat.s098'),
                    hintStyle: TextStyle(
                      fontSize: 12,
                      color: tokens.mutedForeground,
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        members.isEmpty ? context.tr('app_native.ui.chat.s099') : context.tr('app_native.ui.chat.s100'),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: tokens.mutedForeground,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(6, 2, 6, 12),
                    itemCount: filtered.length,
                    itemBuilder: (ctx, i) {
                      final m = filtered[i];
                      return _GroupMemberRailTile(
                        name: _memberDisplayName(m),
                        avatarUrl: _memberAvatarUrl(m, room.platform),
                        role: m['role']?.toString(),
                        isBot: _isBotMember(m),
                        onOpenMenu: (tileCtx, pos) => _showMemberActionMenu(
                          tileCtx,
                          room,
                          m,
                          globalPosition: pos,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  /// Desktop right-side persistent Player Info sidebar (`width: 232`).
  /// Keeps the right rail width rock-steady when switching between Group chat
  /// and Private/Player chat instead of collapsing and expanding jarring space.
  Widget _buildPlayerInfoSidebar(_ChatRoom room, AppTokens tokens) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final d = _roomDetail ?? room.rawData;
    final isSim = room.kind == _RoomKind.simPrivate;
    final uid = room.userId ?? (isSim ? '10001' : '');
    final trust =
        (d['trustLevel'] as num?)?.toInt() ?? (d['trust'] as num?)?.toInt() ?? 0;
    final favor = (d['favor'] as num?)?.toInt() ?? 0;
    final cmdCount = d['cmdCount'] ?? d['commandCount'] ?? 0;
    final rawCards = d['cards'];
    final cards = rawCards is List
        ? rawCards.whereType<Map<String, dynamic>>().toList()
        : const <Map<String, dynamic>>[];

    String trustText(int lv) => switch (lv) {
          >= 256 => context.tr('app_native.ui.chat.s101'),
          > 0 => context.tr('app_native.ui.chat.s102', {'p0': '$lv'}),
          _ => context.tr('app_native.ui.chat.s103'),
        };

    return Container(
      width: 232,
      decoration: BoxDecoration(
        color: isDark ? tokens.card : Colors.white,
        border: Border(left: BorderSide(color: tokens.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isSim ? context.tr('app_native.ui.chat.s104') : context.tr('app_native.ui.chat.s079'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.foreground,
                    ),
                  ),
                ),
                PlatformSvgIcon(platform: room.platform, size: 14),
              ],
            ),
          ),
          Divider(height: 1, color: tokens.hairline),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 18),
              children: [
                Center(child: _CircularRoomAvatar(room: room, size: 54)),
                const SizedBox(height: 10),
                Text(
                  room.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
                if (uid.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Center(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(tokens.r(6)),
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: uid));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(context.tr('app_native.ui.chat.s050', {'p0': uid})),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          uid,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontFamily: 'monospace',
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(tokens.r(10)),
                    border: Border.all(color: tokens.hairline),
                  ),
                  child: Column(
                    children: [
                      _PlayerInfoStatRow(
                        label: context.tr('playground.platform'),
                        value: platformDisplayName(room.platform),
                      ),
                      if (!isSim) ...[
                        const SizedBox(height: 7),
                        _PlayerInfoStatRow(
                          label: context.tr('groups.perm_label'),
                          value: trustText(trust),
                        ),
                        const SizedBox(height: 7),
                        _PlayerInfoStatRow(
                          label: context.tr('players.col_favor'),
                          value: '$favor',
                          mono: true,
                        ),
                        const SizedBox(height: 7),
                        _PlayerInfoStatRow(
                          label: context.tr('players.col_count'),
                          value: '$cmdCount',
                          mono: true,
                        ),
                      ] else ...[
                        const SizedBox(height: 7),
                        _PlayerInfoStatRow(
                          label: context.tr('app_native.ui.chat.s105'),
                          value: _nicknameCtrl.text.trim().isEmpty
                              ? context.tr('app_native.ui.chat.s037')
                              : _nicknameCtrl.text.trim(),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!isSim) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(
                        context.tr('app_native.ui.chat.s106', {'p0': '${cards.length}'}),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: tokens.mutedForeground,
                        ),
                      ),
                      const Spacer(),
                      if (uid.isNotEmpty)
                        InkWell(
                          borderRadius: BorderRadius.circular(tokens.r(6)),
                          onTap: () => _openMemberProfileDialog(room, {
                            'userId': uid,
                            'nickname': room.title,
                            ...d,
                          }),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            child: Text(
                              context.tr('groups.manage'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: tokens.primary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (cards.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tokens.surface,
                        borderRadius: BorderRadius.circular(tokens.r(9)),
                        border: Border.all(color: tokens.hairline),
                      ),
                      child: Text(
                        context.tr('app_native.ui.chat.s107'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.mutedForeground,
                        ),
                      ),
                    )
                  else
                    for (final c in cards.take(4))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.surface,
                            borderRadius: BorderRadius.circular(tokens.r(8)),
                            border: Border.all(color: tokens.hairline),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                LucideIcons.idCard,
                                size: 14,
                                color: tokens.primary,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  '${c['name'] ?? ''}'.isEmpty
                                      ? context.tr('app_native.ui.chat.s108')
                                      : '${c['name']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: tokens.foreground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  const SizedBox(height: 12),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    size: V2ButtonSize.sm,
                    fullWidth: true,
                    icon: LucideIcons.idCard,
                    label: context.tr('app_native.ui.chat.s109'),
                    onPressed: uid.isEmpty
                        ? null
                        : () => _openMemberProfileDialog(room, {
                              'userId': uid,
                              'nickname': room.title,
                              ...d,
                            }),
                  ),
                ],
                const SizedBox(height: 8),
                V2Button(
                  variant: V2ButtonVariant.ghost,
                  size: V2ButtonSize.sm,
                  fullWidth: true,
                  icon: LucideIcons.slidersHorizontal,
                  label: isSim ? context.tr('app_native.ui.chat.s110') : context.tr('app_native.ui.chat.s111'),
                  onPressed: () {
                    setState(() {
                      _showRoomSettings = true;
                      _roomSettingsSubPage = null;
                    });
                    _shell?.notifyBackStateChanged();
                    _loadRoomSettingsDetail(room);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _roomSettingsSubPageTitle(String sub) => switch (sub) {
        'members' => context.tr('app_native.ui.chat.s078'),
        'welcome' => context.tr('app_native.ui.chat.s112'),
        'rules' => context.tr('app_native.ui.chat.s113'),
        'files' => context.tr('groups.tab_files'),
        'logs' => context.tr('nav.logs'),
        'plugins' => context.tr('app_native.ui.chat.s075'),
        'ai' => context.tr('app_native.ui.chat.s114'),
        'player_cards' => context.tr('players.detail_cards'),
        'player_settings' => context.tr('app_native.ui.chat.s115'),
        'player_lua' => context.tr('app_native.ui.chat.s116'),
        'member_profile' => _profileMember != null
            ? _memberDisplayName(_profileMember!)
            : context.tr('app_native.ui.chat.s117'),
        _ => context.tr('app_native.ui.chat.s118'),
      };

  /// Desktop floating QQ NT-style grouped Session Settings overlay card
  /// stacked smoothly ON TOP OF the Group Members rail (with true `#F2F3F5`
  /// canvas behind pure-white `#FFFFFF` 12px cards and soft elevation shadow!).
  Widget _buildDesktopRoomSettingsPanel(
    _ChatRoom room,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canvasBg = StudioGroupedStyleScope.canvasColor(context);
    final sub = _roomSettingsSubPage;
    final headerTitle = sub != null
        ? _roomSettingsSubPageTitle(sub)
        : (room.kind == _RoomKind.group || room.kind == _RoomKind.simGroup
            ? l10n.t('app.chat_group_settings')
            : l10n.t('app.chat_player_settings'));

    return StudioGroupedStyleScope(
      groupedSheet: true,
      child: Container(
        width: 348,
        decoration: BoxDecoration(
          color: canvasBg,
          borderRadius: BorderRadius.circular(tokens.r(14)),
          border: Border.all(
            color: isDark ? const Color(0xFF282C38) : tokens.hairline,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.14),
              blurRadius: 28,
              offset: const Offset(-4, 6),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    if (sub != null)
                      V2Button(
                        variant: V2ButtonVariant.ghost,
                        size: V2ButtonSize.icon,
                        icon: LucideIcons.chevronLeft,
                        onPressed: () =>
                            setState(() => _roomSettingsSubPage = null),
                      )
                    else
                      const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        headerTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: tokens.foreground,
                        ),
                      ),
                    ),
                    V2Button(
                      variant: V2ButtonVariant.ghost,
                      size: V2ButtonSize.icon,
                      icon: LucideIcons.x,
                      onPressed: () => setState(() {
                        _showRoomSettings = false;
                        _roomSettingsSubPage = null;
                      }),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: StudioDirectionalSwitcher(
                forward: sub != null,
                surfaceColor: canvasBg,
                canSwipeBack: sub != null,
                onSwipeBack: () => setState(() => _roomSettingsSubPage = null),
                underlyingChild: sub != null
                    ? _buildRoomSettingsBody(
                        room,
                        l10n,
                        tokens,
                        subPage: null,
                        isDesktopOverlay: true,
                      )
                    : null,
                child: KeyedSubtree(
                  key: ValueKey('desk-rs:${room.id}:${sub ?? 'root'}'),
                  child: _buildRoomSettingsBody(
                    room,
                    l10n,
                    tokens,
                    subPage: sub,
                    isDesktopOverlay: true,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileSettingsPage(
    _ChatRoom room,
    AppLocalizations l10n,
    AppTokens tokens, {
    String? forceSubPage,
    bool useForceSubPage = false,
  }) {
    final canvasBg = StudioGroupedStyleScope.canvasColor(context);
    final sub = useForceSubPage ? forceSubPage : _roomSettingsSubPage;
    final title = sub != null
        ? _roomSettingsSubPageTitle(sub)
        : (room.kind == _RoomKind.group || room.kind == _RoomKind.simGroup
            ? context.tr('app_native.ui.chat.s118')
            : (room.kind == _RoomKind.player
                ? l10n.t('app.chat_player_settings')
                : l10n.t('app.chat_room_settings')));

    return StudioGroupedStyleScope(
      groupedSheet: true,
      child: ColoredBox(
        color: canvasBg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 52,
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      if (sub != null) {
                        setState(() {
                          _mobileNavForward = false;
                          _roomSettingsSubPage = null;
                        });
                      } else {
                        setState(() {
                          _mobileNavForward = false;
                          _showRoomSettings = false;
                        });
                      }
                      _shell?.notifyBackStateChanged();
                    },
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: Icon(
                          LucideIcons.chevronLeft,
                          size: 22,
                          color: tokens.foreground,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            Expanded(
              child: _buildRoomSettingsBody(room, l10n, tokens, subPage: sub),
            ),
          ],
        ),
      ),
    );
  }

  void _openRoomSettingsSubPage(String sub) {
    setState(() {
      _mobileNavForward = true;
      _roomSettingsSubPage = sub;
    });
    _shell?.notifyBackStateChanged();
  }

  /// Room Settings content: QQ NT grouped layout (Screenshot 3 desktop overlay
  /// + Screenshot 4 mobile long-screenshot `聊天信息`) with full in-chat reuse of
  /// Group & Player management components.
  Widget _buildRoomSettingsBody(
    _ChatRoom room,
    AppLocalizations l10n,
    AppTokens tokens, {
    String? subPage,
    bool isDesktopOverlay = false,
  }) {
    if (_loadingDetail && subPage == null) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: tokens.primary,
        ),
      );
    }

    if (subPage != null) {
      return _buildRoomSettingsSubPage(room, subPage, l10n, tokens);
    }

    if (room.kind == _RoomKind.simGroup || room.kind == _RoomKind.simPrivate) {
      final simMembers = _effectiveMembers(room);
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
        children: [
          _buildRoomIdentityCard(
            room: room,
            idLabel: room.kind == _RoomKind.simGroup ? '100001' : '10001',
            tokens: tokens,
          ),
          if (room.kind == _RoomKind.simGroup) ...[
            const SizedBox(height: 12),
            _buildMemberPreviewCard(
              room,
              simMembers,
              tokens,
              columns: isDesktopOverlay ? 4 : 5,
            ),
          ],
          const SizedBox(height: 12),
          StudioGroupedSection(
            title: l10n.t('nav.playground'),
            children: [
              StudioGroupedRow(
                title: l10n.t('playground.platform'),
                trailing: V2Select<String>(
                  value: _simPlatform,
                  width: 148,
                  height: 32,
                  fontSize: 12,
                  options: [
                    for (final (code, label) in _simPlatforms)
                      V2SelectOption(
                        value: code,
                        label: label,
                        leading: PlatformSvgIcon(platform: code, size: 14),
                      ),
                  ],
                  onChanged: (v) => setState(() => _simPlatform = v),
                ),
              ),
              StudioGroupedRow(
                title: l10n.t('playground.reply_lang'),
                trailing: V2Select<String>(
                  value: _replyLang,
                  width: 148,
                  height: 32,
                  fontSize: 12,
                  options: [
                    V2SelectOption(
                      value: 'panel',
                      label: l10n.t('playground.lang_panel'),
                    ),
                    V2SelectOption(
                      value: '',
                      label: l10n.t('playground.lang_default'),
                    ),
                    V2SelectOption(value: 'zh-CN', label: context.tr('language.zh-Hans')),
                    V2SelectOption(value: 'zh-TW', label: context.tr('language.zh-Hant')),
                    const V2SelectOption(value: 'en-US', label: 'English'),
                    V2SelectOption(value: 'ja-JP', label: context.tr('language.ja')),
                  ],
                  onChanged: (v) => setState(() => _replyLang = v),
                ),
              ),
              StudioGroupedRow(
                title: l10n.t('playground.nickname'),
                value: _nicknameCtrl.text.trim().isEmpty
                    ? l10n.t('playground.default_nick')
                    : _nicknameCtrl.text.trim(),
                showChevron: true,
                onTap: () async {
                  final vals = await showStudioFormDialog(
                    context,
                    title: l10n.t('playground.nickname'),
                    fields: [
                      StudioFormFieldSpec(
                        key: 'nick',
                        label: context.tr('app_native.ui.chat.s119'),
                        initialValue: _nicknameCtrl.text,
                        autofocus: true,
                      ),
                    ],
                    cancelLabel: context.tr('app_native.ui.chat.s053'),
                    confirmLabel: context.tr('common.save'),
                  );
                  if (vals != null && mounted) {
                    setState(() => _nicknameCtrl.text = vals['nick'] ?? '');
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s120'),
                destructive: true,
                onTap: () {
                  setState(() {
                    _messagesByRoom[room.id] = [
                      _ChatBubble(
                        id: 'welcome-${DateTime.now().millisecondsSinceEpoch}',
                        fromSelf: false,
                        senderName: 'Dice!Next',
                        text: l10n.t('playground.welcome'),
                        timeLabel: _nowLabel(),
                      ),
                    ];
                  });
                },
              ),
            ],
          ),
        ],
      );
    }

    if (room.kind == _RoomKind.group) {
      final d = _roomDetail ?? room.rawData;
      final enabled = d['enabled'] != false;
      final features = d['features'] is Map<String, dynamic>
          ? d['features'] as Map<String, dynamic>
          : d;
      final rollOn = features['roll_enabled'] != false;
      final replyOn = features['reply_enabled'] != false;
      final logOn = features['log_enabled'] != false;
      final pluginOn = features['plugin_enabled'] != false;
      final aiOn = d['ai_enabled'] == true || features['ai_enabled'] == true;
      final welcomeOn = d['welcome_enabled'] == true;
      final welcomeMsg = (d['welcome_msg'] ?? d['welcome'] ?? '').toString();
      final botNick =
          (d['card'] ?? d['bot_nickname'] ?? d['botName'] ?? '').toString();
      final remark = (d['remark'] ?? '').toString();
      final locale = (d['locale'] ?? '').toString();
      final members = _effectiveMembers(room);

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
        children: [
          _buildRoomIdentityCard(
            room: room,
            idLabel: room.groupId ?? '—',
            tokens: tokens,
          ),
          const SizedBox(height: 12),
          _buildMemberPreviewCard(
            room,
            members,
            tokens,
            columns: isDesktopOverlay ? 4 : 5,
            maxRows: isDesktopOverlay ? 1 : 2,
          ),
          const SizedBox(height: 12),

          // QQ Screenshot 4 Card 1: 群资料与管理 (群名称 / 群备注 / 入群欢迎语 / 管理群)
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s121'),
                value: room.title,
              ),
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s122'),
                value: remark.isEmpty ? context.tr('app_native.ui.chat.s123') : remark,
                showChevron: true,
                onTap: () async {
                  final next = await showStudioInputDialog(
                    context,
                    title: context.tr('app_native.ui.chat.s124'),
                    fieldLabel: context.tr('app_native.ui.chat.s122'),
                    initialValue: remark,
                    hintText: context.tr('app_native.ui.chat.s125'),
                    cancelLabel: context.tr('app_native.ui.chat.s053'),
                    confirmLabel: context.tr('common.save'),
                  );
                  if (next != null && mounted) {
                    await _updateGroupSetting(room, {'remark': next});
                  }
                },
              ),
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s112'),
                subtitle: welcomeOn
                    ? (welcomeMsg.isEmpty ? context.tr('app_native.ui.chat.s126') : welcomeMsg)
                    : context.tr('app_native.ui.chat.s127'),
                showChevron: true,
                onTap: () => _openRoomSettingsSubPage('welcome'),
              ),
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s113'),
                value: locale.isEmpty ? context.tr('app_native.ui.chat.s128') : context.tr('app_native.ui.chat.s129', {'p0': locale}),
                showChevron: true,
                onTap: () => _openRoomSettingsSubPage('rules'),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // QQ Screenshot 4 Card 2: 群应用 (桌面端开弹窗，手机端收进多级子页面!)
          StudioGroupedSection(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          context.tr('app_native.ui.chat.s130'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: tokens.foreground,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          isDesktopOverlay ? context.tr('app_native.ui.chat.s131') : context.tr('app_native.ui.chat.s132'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        for (final (key, label, icon, color) in [
                          (
                            'files',
                            context.tr('groups.tab_files'),
                            LucideIcons.folderOpen,
                            const Color(0xFFF59E0B),
                          ),
                          (
                            'logs',
                            context.tr('nav.logs'),
                            LucideIcons.scrollText,
                            const Color(0xFF5250F5),
                          ),
                          (
                            'plugins',
                            context.tr('app_native.ui.chat.s075'),
                            LucideIcons.puzzle,
                            const Color(0xFF10B981),
                          ),
                          (
                            'ai',
                            context.tr('app_native.ui.chat.s076'),
                            LucideIcons.brain,
                            const Color(0xFF8B5CF6),
                          ),
                        ])
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _openGroupAppTool(room, key),
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 4),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.13),
                                        borderRadius: BorderRadius.circular(11),
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(icon, size: 19, color: color),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: tokens.foreground,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s133'),
                value: platformDisplayName(room.platform),
                showChevron: true,
                onTap: () => showSettingsModal(
                  context,
                  section: 'features',
                  scope: 'adapter',
                  target: room.platform,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // QQ Screenshot 4 Card 3: 骰娘功能开关
          StudioGroupedSection(
            title: context.tr('app_native.ui.chat.s134'),
            children: [
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s135'),
                trailing: V2Switch(
                  value: enabled,
                  onChanged: (v) => _updateGroupSetting(room, {'enabled': v}),
                ),
              ),
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s136'),
                trailing: V2Switch(
                  value: rollOn,
                  onChanged: (v) =>
                      _updateGroupSetting(room, {'roll_enabled': v}),
                ),
              ),
              StudioGroupedRow(
                title: context.tr('nav.custom_replies'),
                trailing: V2Switch(
                  value: replyOn,
                  onChanged: (v) =>
                      _updateGroupSetting(room, {'reply_enabled': v}),
                ),
              ),
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s137'),
                trailing: V2Switch(
                  value: logOn,
                  onChanged: (v) =>
                      _updateGroupSetting(room, {'log_enabled': v}),
                ),
              ),
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s138'),
                trailing: V2Switch(
                  value: pluginOn,
                  onChanged: (v) =>
                      _updateGroupSetting(room, {'plugin_enabled': v}),
                ),
              ),
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s139'),
                trailing: V2Switch(
                  value: aiOn,
                  onChanged: (v) =>
                      _updateGroupSetting(room, {'ai_enabled': v}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // QQ Screenshot 4 Card 4: 骰娘本群昵称
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s140'),
                value: botNick.isEmpty ? context.tr('app_native.ui.chat.s141') : botNick,
                showChevron: true,
                onTap: () async {
                  final next = await showStudioInputDialog(
                    context,
                    title: context.tr('app_native.ui.chat.s142'),
                    fieldLabel: context.tr('app_native.ui.chat.s143'),
                    initialValue: botNick,
                    hintText: context.tr('app_native.ui.chat.s144'),
                    cancelLabel: context.tr('app_native.ui.chat.s053'),
                    confirmLabel: context.tr('common.save'),
                  );
                  if (next != null && mounted) {
                    await _updateGroupSetting(room, {
                      'card': next,
                      'bot_nickname': next,
                    });
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),

          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                title: context.tr('app_native.ui.chat.s145'),
                onTap: () => setState(() => _messagesByRoom[room.id] = []),
              ),
            ],
          ),
          const SizedBox(height: 12),
          StudioGroupedSection(
            children: [
              InkWell(
                onTap: () => _leaveGroupRoom(room),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Center(
                    child: Text(
                      context.tr('app_native.ui.chat.s068'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: tokens.destructive,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    }

    // Player room settings: multi-level QQ NT menu rows (ZERO horizontal tabs!)
    return PlayerDetailView(
      key: ValueKey('chat-player-settings:${room.platform}:${room.userId}'),
      platform: room.platform,
      userId: room.userId ?? room.id,
      initialData: {
        'nickname': room.title,
        ...room.rawData,
        ...?_roomDetail,
      },
      compactMenu: true,
      onOpenSection: (sec) => _openRoomSettingsSubPage('player_$sec'),
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
      onChanged: _loadRoster,
      onDeleted: () {
        setState(() {
          _showRoomSettings = false;
          _roomSettingsSubPage = null;
          _selectedRoomId = 'sim:group';
          _mobileInRoom = false;
        });
        _loadRoster();
      },
    );
  }

  Widget _buildRoomIdentityCard({
    required _ChatRoom room,
    required String idLabel,
    required AppTokens tokens,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return StudioGroupedSection(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Row(
            children: [
              _CircularRoomAvatar(room: room, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      room.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color:
                            isDark ? tokens.surface : const Color(0xFFF2F3F5),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.hash,
                            size: 11,
                            color: tokens.mutedForeground,
                          ),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              idLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontFamily: 'monospace',
                                color: tokens.mutedForeground,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              V2Button(
                variant: V2ButtonVariant.outline,
                size: V2ButtonSize.sm,
                icon: LucideIcons.copy,
                label: context.tr('about.update_error_copy'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: idLabel));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(context.tr('app_native.ui.chat.s050', {'p0': idLabel}))),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMemberPreviewCard(
    _ChatRoom room,
    List<Map<String, dynamic>> members,
    AppTokens tokens, {
    int columns = 5,
    int maxRows = 2,
  }) {
    final limit = columns * maxRows;
    final preview = members.take(limit).toList();
    final rowCount = (preview.length / columns).ceil();
    return StudioGroupedSection(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => _openGroupAppTool(room, 'members'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Text(
                        context.tr('app_native.ui.chat.s146'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: tokens.foreground,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        context.tr('app_native.ui.chat.s147', {'p0': '${members.length}'}),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: tokens.mutedForeground,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 14,
                        color: tokens.mutedForeground,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (preview.isEmpty)
                Text(
                  context.tr('app_native.ui.chat.s148'),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.mutedForeground,
                  ),
                )
              else
                Column(
                  children: [
                    for (var r = 0; r < rowCount; r++) ...[
                      if (r > 0) const SizedBox(height: 12),
                      Row(
                        children: [
                          for (var c = 0; c < columns; c++)
                            Expanded(
                              child: (r * columns + c < preview.length)
                                  ? Builder(
                                      builder: (itemCtx) {
                                        final m = preview[r * columns + c];
                                        return GestureDetector(
                                          onTap: () => _showMemberActionMenu(
                                            itemCtx,
                                            room,
                                            m,
                                          ),
                                          onSecondaryTapDown: (d) =>
                                              _showMemberActionMenu(
                                            itemCtx,
                                            room,
                                            m,
                                            globalPosition: d.globalPosition,
                                          ),
                                          child: Column(
                                            children: [
                                              _MemberCircleAvatar(
                                                name: _memberDisplayName(m),
                                                avatarUrl: _memberAvatarUrl(m, room.platform),
                                                size: columns >= 5 ? 38 : 40,
                                                isBot: _isBotMember(m),
                                              ),
                                              const SizedBox(height: 5),
                                              Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 2,
                                                ),
                                                child: Text(
                                                  _memberDisplayName(m),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color:
                                                        tokens.mutedForeground,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    )
                                  : const SizedBox(),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRoomSettingsSubPage(
    _ChatRoom room,
    String sub,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final d = _roomDetail ?? room.rawData;
    switch (sub) {
      case 'members':
        final members = _effectiveMembers(room);
        final q = _memberSearchCtrl.text.trim().toLowerCase();
        final filtered = q.isEmpty
            ? members
            : members
                .where((m) =>
                    _memberDisplayName(m).toLowerCase().contains(q) ||
                    _memberId(m).toLowerCase().contains(q))
                .toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
          children: [
            StudioGroupedSection(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: TextField(
                    controller: _memberSearchCtrl,
                    decoration: InputDecoration(
                      hintText: context.tr('app_native.ui.chat.s149'),
                      prefixIcon: Icon(
                        LucideIcons.search,
                        size: 15,
                        color: tokens.mutedForeground,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            StudioGroupedSection(
              title: context.tr('app_native.ui.chat.s150', {'p0': '${filtered.length}'}),
              children: [
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Center(
                      child: Text(
                        context.tr('app_native.ui.chat.s100'),
                        style: TextStyle(
                          fontSize: 13,
                          color: tokens.mutedForeground,
                        ),
                      ),
                    ),
                  )
                else
                  for (final m in filtered)
                    Builder(
                      builder: (rowCtx) => GestureDetector(
                        onSecondaryTapDown: (details) => _showMemberActionMenu(
                          rowCtx,
                          room,
                          m,
                          globalPosition: details.globalPosition,
                        ),
                        child: StudioGroupedRow(
                          leading: _MemberCircleAvatar(
                            name: _memberDisplayName(m),
                            avatarUrl: _memberAvatarUrl(m, room.platform),
                            size: 32,
                            isBot: _isBotMember(m),
                          ),
                          title: _memberDisplayName(m),
                          subtitle: _memberId(m),
                          trailing: _buildRoleTag(
                            m['role']?.toString(),
                            _isBotMember(m),
                            tokens,
                          ),
                          onTap: () => _showMemberActionMenu(rowCtx, room, m),
                        ),
                      ),
                    ),
              ],
            ),
          ],
        );

      case 'welcome':
        final welcomeOn = d['welcome_enabled'] == true;
        final welcomeMsg = (d['welcome_msg'] ?? '').toString();
        final delay = '${d['welcome_delay'] ?? 0}';
        final cooldown = '${d['welcome_cooldown'] ?? 0}';
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
          children: [
            StudioGroupedSection(
              title: context.tr('app_native.ui.chat.s151'),
              footer: context.tr('app_native.ui.chat.s152'),
              children: [
                StudioGroupedRow(
                  title: context.tr('app_native.ui.chat.s153'),
                  trailing: V2Switch(
                    value: welcomeOn,
                    onChanged: (v) =>
                        _updateGroupSetting(room, {'welcome_enabled': v}),
                  ),
                ),
                StudioGroupedRow(
                  title: context.tr('app_native.ui.chat.s154'),
                  value: welcomeMsg.isEmpty ? context.tr('app_native.ui.chat.s155') : welcomeMsg,
                  showChevron: true,
                  onTap: () async {
                    final vals = await showStudioFormDialog(
                      context,
                      title: context.tr('app_native.ui.chat.s156'),
                      fields: [
                        StudioFormFieldSpec(
                          key: 'welcome_msg',
                          label: context.tr('app_native.ui.chat.s154'),
                          initialValue: welcomeMsg,
                          hintText: context.tr('app_native.ui.chat.s157'),
                          maxLines: 4,
                          autofocus: true,
                        ),
                      ],
                      cancelLabel: context.tr('app_native.ui.chat.s053'),
                      confirmLabel: context.tr('common.save'),
                    );
                    if (vals != null && mounted) {
                      await _updateGroupSetting(
                        room,
                        {'welcome_msg': vals['welcome_msg'] ?? ''},
                      );
                    }
                  },
                ),
                StudioGroupedRow(
                  title: context.tr('app_native.ui.chat.s158'),
                  value: '${delay}s / ${cooldown}s',
                  showChevron: true,
                  onTap: () async {
                    final vals = await showStudioFormDialog(
                      context,
                      title: context.tr('app_native.ui.chat.s159'),
                      fields: [
                        StudioFormFieldSpec(
                          key: 'welcome_delay',
                          label: context.tr('app_native.ui.chat.s160'),
                          initialValue: delay,
                          keyboardType: TextInputType.number,
                        ),
                        StudioFormFieldSpec(
                          key: 'welcome_cooldown',
                          label: context.tr('app_native.ui.chat.s161'),
                          initialValue: cooldown,
                          keyboardType: TextInputType.number,
                        ),
                      ],
                      cancelLabel: context.tr('app_native.ui.chat.s053'),
                      confirmLabel: context.tr('common.save'),
                    );
                    if (vals != null && mounted) {
                      await _updateGroupSetting(room, {
                        'welcome_delay':
                            int.tryParse(vals['welcome_delay'] ?? '0') ?? 0,
                        'welcome_cooldown':
                            int.tryParse(vals['welcome_cooldown'] ?? '0') ?? 0,
                      });
                    }
                  },
                ),
              ],
            ),
          ],
        );

      case 'rules':
        final locale = (d['locale'] ?? '').toString();
        final defaultRule = (d['default_rule'] ?? d['rule'] ?? '').toString();
        final personaId = (d['persona_id'] ?? d['personaId'] ?? '').toString();
        final locales = [
          ('', context.tr('app_native.ui.chat.s162')),
          ('zh-CN', context.tr('language.zh-Hans')),
          ('zh-TW', context.tr('language.zh-Hant')),
          ('en-US', 'English'),
          ('ja-JP', context.tr('language.ja')),
        ];
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
          children: [
            StudioGroupedSection(
              title: context.tr('playground.reply_lang'),
              children: [
                for (final (code, label) in locales)
                  StudioGroupedRow(
                    title: label,
                    trailing: locale == code
                        ? Icon(
                            LucideIcons.check,
                            size: 17,
                            color: tokens.primary,
                          )
                        : const SizedBox(width: 17),
                    onTap: () => _updateGroupSetting(room, {'locale': code}),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            StudioGroupedSection(
              title: context.tr('app_native.ui.chat.s163'),
              children: [
                StudioGroupedRow(
                  title: context.tr('app_native.ui.chat.s164'),
                  value: defaultRule.isEmpty ? context.tr('persona.current_badge') : defaultRule,
                  showChevron: true,
                  onTap: () async {
                    final vals = await showStudioFormDialog(
                      context,
                      title: context.tr('app_native.ui.chat.s165'),
                      fields: [
                        StudioFormFieldSpec(
                          key: 'default_rule',
                          label: context.tr('app_native.ui.chat.s166'),
                          initialValue: defaultRule,
                          hintText: context.tr('app_native.ui.chat.s167'),
                          autofocus: true,
                        ),
                      ],
                      cancelLabel: context.tr('app_native.ui.chat.s053'),
                      confirmLabel: context.tr('common.save'),
                    );
                    if (vals != null && mounted) {
                      await _updateGroupSetting(
                        room,
                        {'default_rule': vals['default_rule'] ?? ''},
                      );
                    }
                  },
                ),
                StudioGroupedRow(
                  title: context.tr('app_native.ui.chat.s168'),
                  value: personaId.isEmpty ? context.tr('groups.persona_source_global') : personaId,
                  showChevron: true,
                  onTap: () async {
                    final vals = await showStudioFormDialog(
                      context,
                      title: context.tr('app_native.ui.chat.s169'),
                      fields: [
                        StudioFormFieldSpec(
                          key: 'persona_id',
                          label: context.tr('app_native.ui.chat.s170'),
                          initialValue: personaId,
                          hintText: context.tr('app_native.ui.chat.s171'),
                          autofocus: true,
                        ),
                      ],
                      cancelLabel: context.tr('app_native.ui.chat.s053'),
                      confirmLabel: context.tr('common.save'),
                    );
                    if (vals != null && mounted) {
                      await _updateGroupSetting(
                        room,
                        {'persona_id': vals['persona_id'] ?? ''},
                      );
                    }
                  },
                ),
              ],
            ),
          ],
        );

      case 'files':
        return GroupFilesManagerView(
          platform: room.platform,
          groupId: room.groupId ?? '100001',
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        );

      case 'logs':
        return GroupLogsManagerView(
          groupId: room.groupId ?? '100001',
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        );

      case 'plugins':
        return GroupPluginsManagerView(
          platform: room.platform,
          groupId: room.groupId ?? '100001',
          adapterId: '${d['adapterId'] ?? _activeBotId ?? ''}',
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        );

      case 'ai':
        final features = d['features'] is Map<String, dynamic>
            ? d['features'] as Map<String, dynamic>
            : d;
        return GroupAiMemoryManagerView(
          platform: room.platform,
          groupId: room.groupId ?? '100001',
          groupName: room.title,
          aiEnabled:
              d['ai_enabled'] == true || features['ai_enabled'] == true,
          onToggleAi: (v) => _updateGroupSetting(room, {'ai_enabled': v}),
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        );

      case 'player_cards':
      case 'player_settings':
      case 'player_lua':
        final section = sub.substring('player_'.length);
        final targetUid = room.kind == _RoomKind.player
            ? (room.userId ?? room.id)
            : (_profileMember != null ? _memberId(_profileMember!) : room.id);
        final initial = room.kind == _RoomKind.player
            ? {'nickname': room.title, ...room.rawData, ...?_roomDetail}
            : (_profileMember ?? const <String, dynamic>{});
        return PlayerDetailView(
          key: ValueKey('chat-player-sub:${room.platform}:$targetUid:$section'),
          platform: room.platform,
          userId: targetUid,
          initialData: initial,
          compactMenu: true,
          section: section,
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
          onChanged: _loadRoster,
        );

      case 'member_profile':
        final m = _profileMember ?? const <String, dynamic>{};
        final uid = _memberId(m);
        return PlayerDetailView(
          key: ValueKey('mobile-mp:${room.platform}:$uid'),
          platform: room.platform,
          userId: uid.isNotEmpty ? uid : _memberDisplayName(m),
          initialData: m,
          compactMenu: true,
          onOpenSection: (sec) => _openRoomSettingsSubPage('player_$sec'),
          showOpenChatButton: uid.isNotEmpty,
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
          onOpenChat: () {
            setState(() {
              _showRoomSettings = false;
              _roomSettingsSubPage = null;
            });
            _selectRoom(
              _ChatRoom(
                id: 'player:${room.platform}:$uid',
                kind: _RoomKind.player,
                title: _memberDisplayName(m),
                subtitle: uid,
                platform: room.platform,
                userId: uid,
                rawData: m,
              ),
            );
          },
          onChanged: _loadRoster,
          onDeleted: () {
            setState(() => _roomSettingsSubPage = null);
            _loadRoster();
          },
        );

      default:
        return GroupFilesManagerView(
          platform: room.platform,
          groupId: room.groupId ?? '100001',
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        );
    }
  }

  Widget? _buildRoleTag(String? role, bool isBot, AppTokens tokens) {
    if (isBot) {
      return Icon(LucideIcons.bot, size: 15, color: tokens.primary);
    }
    if (role == 'owner') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF1E2),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          context.tr('groups.role_owner'),
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFFD97706),
          ),
        ),
      );
    }
    if (role == 'admin') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: tokens.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          context.tr('banlist.perm_lv4'),
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: tokens.primary,
          ),
        ),
      );
    }
    return null;
  }
}

/// Avatars the players list knows (official bots report cached avatar URLs
/// there), by user ID and by bound OpenID.
final Map<String, String> _knownAvatars = {};

Map<String, String> _avatarDirectory(List<dynamic> players) {
  final out = <String, String>{};
  for (final p in players) {
    if (p is! Map) continue;
    final url = entityAvatarUrl(
      group: false,
      id: '${p['userId'] ?? ''}',
      platform: '${p['platform'] ?? ''}',
      avatarUrl: p['avatarUrl']?.toString(),
      bindings: p['bindings'],
      virtualId: p['virtualId'] == true,
    );
    if (url == null) continue;
    final uid = '${p['userId'] ?? ''}';
    if (uid.isNotEmpty) out[uid] = url;
    final bindings = p['bindings'];
    if (bindings is List) {
      for (final b in bindings) {
        if (b is Map && '${b['endpointId'] ?? ''}'.isNotEmpty) {
          out['${b['endpointId']}'] = url;
        }
      }
    }
  }
  return out;
}

/// A user's picture: the QQ avatar derived from the ID (same rule as the
/// WebUI), else the one the players list reported.
String _userAvatarUrl(String id, String platform, {String? avatarUrl, Object? bindings}) =>
    entityAvatarUrl(
      group: false,
      id: id,
      platform: platform,
      avatarUrl: avatarUrl,
      bindings: bindings,
    ) ??
    _knownAvatars[id] ??
    '';

/// A member's picture: explicit avatar URL, else derived from the user ID.
String _memberAvatarUrl(Map<String, dynamic> m, String platform) =>
    _userAvatarUrl(
      '${m['userId'] ?? m['user_id'] ?? m['id'] ?? ''}',
      platform,
      avatarUrl: (m['avatar'] ?? m['avatarUrl'])?.toString(),
      bindings: m['bindings'],
    );

class _MemberCircleAvatar extends StatelessWidget {
  const _MemberCircleAvatar({
    required this.name,
    required this.avatarUrl,
    this.size = 28,
    this.isBot = false,
  });

  final String name;
  final String avatarUrl;
  final double size;
  final bool isBot;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first;
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isBot
            ? tokens.primary.withValues(alpha: 0.12)
            : tokens.surface,
        shape: BoxShape.circle,
        border: Border.all(color: tokens.hairline),
      ),
      alignment: Alignment.center,
      child: isBot
          ? DiceNextLogo(size: size * 0.58)
          : Text(
              initial.toUpperCase(),
              style: TextStyle(
                fontSize: size * 0.42,
                fontWeight: FontWeight.w600,
                color: tokens.foreground,
              ),
            ),
    );
    if (avatarUrl.startsWith('http://') || avatarUrl.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          avatarUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }
    return fallback;
  }
}

class _GroupMemberRailTile extends StatefulWidget {
  const _GroupMemberRailTile({
    required this.name,
    required this.avatarUrl,
    required this.role,
    required this.isBot,
    required this.onOpenMenu,
  });

  final String name;
  final String avatarUrl;
  final String? role;
  final bool isBot;
  final void Function(BuildContext ctx, Offset? pos) onOpenMenu;

  @override
  State<_GroupMemberRailTile> createState() => _GroupMemberRailTileState();
}

class _GroupMemberRailTileState extends State<_GroupMemberRailTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hoverBg = isDark ? tokens.surface : const Color(0xFFF2F3F5);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onOpenMenu(context, null),
        onSecondaryTapDown: (d) =>
            widget.onOpenMenu(context, d.globalPosition),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: _hovered ? hoverBg : hoverBg.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            children: [
              _MemberCircleAvatar(
                name: widget.name,
                avatarUrl: widget.avatarUrl,
                size: 28,
                isBot: widget.isBot,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.foreground,
                  ),
                ),
              ),
              if (widget.isBot) ...[
                const SizedBox(width: 4),
                Icon(LucideIcons.bot, size: 15, color: tokens.primary),
              ] else if (widget.role == 'owner') ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1E2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    context.tr('groups.role_owner'),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFD97706),
                    ),
                  ),
                ),
              ] else if (widget.role == 'admin') ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    context.tr('groups.manage'),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: tokens.primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Circular QQ NT-style avatar widget with clean platform fallback.
class _CircularRoomAvatar extends StatelessWidget {
  const _CircularRoomAvatar({
    required this.room,
    this.size = 42,
  });

  final _ChatRoom room;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isSim =
        room.kind == _RoomKind.simGroup || room.kind == _RoomKind.simPrivate;
    final avatarUrl = isSim
        ? ''
        : entityAvatarUrl(
              group: room.kind == _RoomKind.group,
              id: room.groupId ?? room.userId ?? '',
              platform: room.platform,
              avatarUrl: room.rawData['avatar']?.toString() ??
                  room.rawData['avatarUrl']?.toString(),
              bindings: room.rawData['bindings'],
              virtualId: room.rawData['virtualId'] == true,
            ) ??
            '';

    Widget fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tokens.surface,
        shape: BoxShape.circle,
        border: Border.all(color: tokens.hairline),
      ),
      alignment: Alignment.center,
      child: isSim
          ? DiceNextLogo(size: size * 0.56)
          : PlatformSvgIcon(platform: room.platform, size: size * 0.50),
    );

    if (avatarUrl.startsWith('http://') || avatarUrl.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          avatarUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }
    return fallback;
  }
}

class _ConversationTile extends StatefulWidget {
  const _ConversationTile({
    required this.room,
    required this.preview,
    required this.timeLabel,
    required this.selected,
    required this.onTap,
    this.pinned = false,
    this.unread = 0,
    this.onMenu,
  });

  final _ChatRoom room;
  final String preview;
  final String timeLabel;
  final bool selected;
  final VoidCallback onTap;
  final bool pinned;

  /// Incoming messages not read yet; shown as a badge, capped at "99+".
  final int unread;

  /// Right-click (desktop) or long-press (touch) at a global position.
  final ValueChanged<Offset>? onMenu;

  @override
  State<_ConversationTile> createState() => _ConversationTileState();
}

class _ConversationTileState extends State<_ConversationTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final bg = widget.selected
        ? tokens.listSelected
        : (_hovered ? tokens.surface : tokens.surface.withValues(alpha: 0));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onSecondaryTapUp: widget.onMenu == null
              ? null
              : (d) => widget.onMenu!(d.globalPosition),
          onLongPressStart: widget.onMenu == null
              ? null
              : (d) => widget.onMenu!(d.globalPosition),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(tokens.r(8)),
            ),
            child: Row(
              children: [
                _CircularRoomAvatar(room: widget.room, size: 42),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.room.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: tokens.foreground,
                              ),
                            ),
                          ),
                          if (widget.pinned) ...[
                            const SizedBox(width: 4),
                            Icon(LucideIcons.pin,
                                size: 11, color: tokens.mutedForeground),
                          ],
                          if (widget.timeLabel.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(
                              widget.timeLabel,
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.mutedForeground
                                    .withValues(alpha: 0.78),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.preview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.mutedForeground,
                              ),
                            ),
                          ),
                          if (widget.unread > 0)
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: _UnreadBadge(count: widget.unread),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Red pill with the unread count, "99+" above 99.
class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tokens.destructive,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          fontSize: 11,
          height: 1,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _MessageBubbleWidget extends StatelessWidget {
  const _MessageBubbleWidget({
    required this.msg,
    required this.room,
    this.showTime = false,
    this.botAvatarUrl = '',
  });

  final _ChatBubble msg;
  final _ChatRoom room;
  final bool showTime;

  /// The selected bot's picture, for its own lines without a usable ID.
  final String botAvatarUrl;

  String _selfAvatarUrl(String id, String platform) {
    final own = id.isEmpty ? '' : _userAvatarUrl(id, platform);
    return own.isNotEmpty ? own : botAvatarUrl;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Centered QQ NT timestamp + system event pill
    final timeHeader = (showTime && msg.timeLabel.isNotEmpty)
        ? Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: Center(
              child: Text(
                msg.timeLabel,
                style: TextStyle(
                  fontSize: 11.5,
                  color: tokens.mutedForeground.withValues(alpha: 0.8),
                ),
              ),
            ),
          )
        : const SizedBox.shrink();

    if (msg.isSystem) {
      return Column(
        children: [
          timeHeader,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Center(
              child: Text(
                msg.text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: tokens.mutedForeground,
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (msg.fromSelf) {
      return Column(
        children: [
          timeHeader,
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: Container(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.56,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 9,
                    ),
                      decoration: BoxDecoration(
                        color: tokens.primary,
                        borderRadius: BorderRadius.circular(tokens.r(10)),
                      ),
                    child: SelectableText(
                      msg.text,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontFamily:
                            msg.text.startsWith('.') ? 'monospace' : null,
                        fontWeight: FontWeight.w400,
                        color: tokens.primaryForeground,
                        height: 1.45,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // Circular self avatar on the right (matching macOS QQ NT!)
                if (msg.senderId.isNotEmpty ||
                    _selfAvatarUrl('', room.platform).isNotEmpty)
                  _MemberCircleAvatar(
                    name: msg.senderName,
                    avatarUrl: _selfAvatarUrl(msg.senderId, room.platform),
                    size: 34,
                    isBot: true,
                  )
                else
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: tokens.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                    border: Border.all(color: tokens.hairline),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    LucideIcons.user,
                    size: 16,
                    color: tokens.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        timeHeader,
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (msg.senderId.isNotEmpty)
                _MemberCircleAvatar(
                  name: msg.senderName,
                  avatarUrl: _userAvatarUrl(msg.senderId, room.platform),
                  size: 34,
                )
              else
                _CircularRoomAvatar(room: room, size: 34),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (msg.senderName.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 2, bottom: 3),
                        child: Text(
                          msg.senderName,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ),
                    Container(
                      constraints: const BoxConstraints(maxWidth: 560),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? tokens.card : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: SelectableText(
                        msg.text,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.5,
                          color: tokens.foreground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _QuickDiceChip extends StatefulWidget {
  const _QuickDiceChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  State<_QuickDiceChip> createState() => _QuickDiceChipState();
}

class _QuickDiceChipState extends State<_QuickDiceChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final enabled = widget.onTap != null;
    final hoverBg = tokens.surfaceHover;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          height: 25,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: (_hovered && enabled)
                ? hoverBg
                : hoverBg.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: tokens.input.withValues(alpha: 0.7)),
          ),
          alignment: Alignment.center,
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: 'monospace',
              color: enabled ? tokens.mutedForeground : tokens.border,
            ),
          ),
        ),
      ),
    );
  }
}

class _ComposerToolButton extends StatefulWidget {
  const _ComposerToolButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;

  @override
  State<_ComposerToolButton> createState() => _ComposerToolButtonState();
}

class _ComposerToolButtonState extends State<_ComposerToolButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final enabled = widget.onPressed != null;
    final bg = widget.active
        ? tokens.primary.withValues(alpha: 0.12)
        : (_hovered && enabled
            ? tokens.surfaceHover
            : tokens.surfaceHover.withValues(alpha: 0));
    final fg = widget.active
        ? tokens.primary
        : (enabled
            ? (_hovered ? tokens.foreground : tokens.mutedForeground)
            : tokens.mutedForeground.withValues(alpha: 0.4));
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: 30,
            height: 30,
            margin: const EdgeInsets.only(right: 2),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(7),
            ),
            alignment: Alignment.center,
            child: Icon(widget.icon, size: 16, color: fg),
          ),
        ),
      ),
    );
  }
}

class _VariablePickerDialog extends StatefulWidget {
  const _VariablePickerDialog();

  @override
  State<_VariablePickerDialog> createState() => _VariablePickerDialogState();
}

class _VariablePickerDialogState extends State<_VariablePickerDialog> {
  final TextEditingController _queryCtrl = TextEditingController();

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final q = _queryCtrl.text.trim().toLowerCase();
    final filtered = _composerVariables.where((pair) {
      if (q.isEmpty) return true;
      return pair.$1.toLowerCase().contains(q) ||
          pair.$2.toLowerCase().contains(q);
    }).toList();

    return Dialog(
      backgroundColor: tokens.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: tokens.hairline),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 460),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.braces, size: 17, color: tokens.primary),
                  const SizedBox(width: 8),
                  Text(
                    context.tr('app_native.ui.chat.s082'),
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.foreground,
                    ),
                  ),
                  const Spacer(),
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: LucideIcons.x,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _queryCtrl,
                autofocus: true,
                style: TextStyle(fontSize: 13.5, color: tokens.foreground),
                decoration: InputDecoration(
                  hintText: context.tr('app_native.ui.chat.s172'),
                  prefixIcon: Icon(LucideIcons.search, size: 15),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          context.tr('app_native.ui.chat.s173'),
                          style: TextStyle(
                            fontSize: 13,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (_, idx) {
                          final (token, desc) = filtered[idx];
                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => Navigator.of(context).pop(token),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.surface,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  Text(
                                    token,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontFamily: 'monospace',
                                      fontWeight: FontWeight.w600,
                                      color: tokens.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      desc,
                                      textAlign: TextAlign.right,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: tokens.mutedForeground,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Generous rounded-rectangle top-bar icon button matching the collapsed left
/// navigation rail (`36×36`, `radius: tokens.r(10)`, `18px` icon).
class _ChatHeaderActionButton extends StatefulWidget {
  const _ChatHeaderActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool active;

  @override
  State<_ChatHeaderActionButton> createState() =>
      _ChatHeaderActionButtonState();
}

class _ChatHeaderActionButtonState extends State<_ChatHeaderActionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final bg = widget.active
        ? tokens.railActive
        : (_hovered ? tokens.tonalFill : tokens.tonalFill.withValues(alpha: 0));
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(tokens.r(10)),
            ),
            child: Icon(
              widget.icon,
              size: 18,
              color: widget.active
                  ? tokens.primary
                  : tokens.foreground.withValues(alpha: 0.78),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerInfoStatRow extends StatelessWidget {
  const _PlayerInfoStatRow({
    required this.label,
    required this.value,
    this.mono = false,
  });

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontFamily: mono ? 'monospace' : null,
              fontWeight: FontWeight.w500,
              color: tokens.foreground,
            ),
          ),
        ),
      ],
    );
  }
}
