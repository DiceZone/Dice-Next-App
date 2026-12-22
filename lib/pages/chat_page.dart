import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_models.dart';
import '../api/core_api_client.dart';
import '../api/qq_group.dart';
import '../l10n/app_localizations.dart';
import '../layout/app_shell.dart';
import '../state/app_state.dart';
import '../state/conversation_activity.dart';
import '../theme/app_tokens.dart';
import '../theme/dice_logo.dart';
import '../utils/chat_image_io.dart';
import '../utils/qq_face_cache.dart';
import '../utils/local_file_io.dart';
import '../platform/android_bridge.dart';
import '../widgets/adapter_avatar.dart';
import '../widgets/brand_icons.dart';
import '../widgets/chat_composer.dart';
import '../widgets/chat_message_content.dart';
import '../widgets/chat_mobile_tools.dart';
import '../widgets/chat_emoji_picker.dart';
import '../widgets/entity_avatar.dart';
import '../widgets/v2_ui.dart';
import 'data/shared_detail_views.dart';
import 'data/qq_group_view.dart';
import 'settings_page.dart';

enum _RoomKind { simGroup, simPrivate, group, player }

const _composerFontSize = 13.5;
const _composerLineHeight = 1.5;

class _ComposerViewport {
  const _ComposerViewport(this.height);

  final double height;
}

enum _MobileComposerPanel { tools, emoji }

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
    this.platformMessageId = '',
    this.timestamp = '',
    this.recalled = false,
    this.outgoing,
  });

  final String id;
  final bool fromSelf;
  final String senderName;
  final String text;
  final String timeLabel;
  final bool isSystem;
  final String platformMessageId;
  final String timestamp;
  final bool recalled;
  final _OutgoingChatMessage? outgoing;

  /// Platform user ID of the speaker (empty for simulator and local bubbles).
  final String senderId;
}

// confirming: the core accepted the send but the platform has not confirmed
// it yet; the core keeps waiting and the client asks for the outcome.
enum _ChatDelivery { sending, confirming, failed, sent }

class _OutgoingChatMessage {
  _OutgoingChatMessage({
    required this.draft,
    required this.nickname,
    required this.timeLabel,
    required this.imageLabel,
    required this.reply,
  });

  final createdAt = DateTime.now();
  late final id = 'u-${createdAt.microsecondsSinceEpoch}';
  final ChatComposerDraft draft;
  final String nickname;
  final String timeLabel;
  final String imageLabel;
  final _ChatBubble? reply;
  final uploadedImages = <ChatComposerMedia, String>{};
  final knownMessageIds = <String>{};
  _ChatDelivery delivery = _ChatDelivery.sending;
  String? wireText;
  String? error;
  // The platform's message ID once confirmed: matches the history entry even
  // when the core recorded the text differently from what was typed.
  String platformMessageId = '';

  _ChatBubble bubble({bool local = true}) => _ChatBubble(
    id: id,
    fromSelf: true,
    senderName: nickname,
    timeLabel: timeLabel,
    timestamp: createdAt.toIso8601String(),
    text: '${reply == null ? '' : '[CQ:reply,id=${reply!.platformMessageId}]'}'
        '${draft.plainText(imageLabel).trim()}',
    outgoing: local ? this : null,
  );
}

enum _MessageAction {
  sticker,
  saveImage,
  openImageFolder,
  copy,
  forward,
  favorite,
  select,
  quote,
  feature,
  recall,
  delete,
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

class _ChatAdapterState {
  _ChatAdapterState(String? adapterId)
      : _activity = ConversationActivity(adapterId: adapterId);

  final ConversationActivity _activity;
  late final _activityLoaded = _activity.load();
  final _scrollPositions = PageStorageBucket();
  final _messagesByRoom = <String, List<_ChatBubble>>{};
  final _quotePreviewsByRoom = <String, Map<String, _ChatBubble>>{};
  final _timelineCenters = <String, String>{};
  final _historyRequests = <String, Object>{};
  final _historyErrors = <String>{};
  final _cmdHistory = <String>[];
  final _favorites = <String, String>{};
  final _hiddenMessages = <String>{};
  final _recalledMessages = <String>{};
  final _replies = <String, _ChatBubble>{};
  final _drafts = <String, ChatComposerDraft>{};
  final _outgoing = <String, List<_OutgoingChatMessage>>{};
  Future<SharedPreferences?>? _messagePreferences;
  Map<String, _ChatRoom> _rosterRooms = const {};
  Map<String, _ChatRoom> _recentRooms = const {};
  String? _selectedRoomId;
  _ChatRoom? _lastSelectedRoom;
  bool _initialRoomSelected = false;
  bool _mobileInRoom = false;
}

/// In-memory chat state for the current core connection.
class ChatSession {
  final _byAdapter = <String?, _ChatAdapterState>{};
  final _groupRemarks = <String, String>{};
  final _pendingSend = ValueNotifier<Future<void>?>(null);
  List<BotAdapter> _adapters = const [];
  List<_ChatRoom> _groupRooms = const [];
  List<_ChatRoom> _playerRooms = const [];
  Map<String, dynamic> _platformCaps = const {};
  String? _activeBotId;
  bool _botSelected = false;
  String _filterTab = 'active';
  String _search = '';
  String _simPlatform = 'onebot_v11';
  String _replyLang = 'panel';
  String _nickname = '';
  bool _showQuickBar = true;
  String _slashAction = 'commands';

  _ChatAdapterState get _account => _byAdapter.putIfAbsent(
        _activeBotId,
        () => _ChatAdapterState(_activeBotId),
      );
}

/// Native QQ / CatOfficial-style Chat Hub combining:
/// - Top-left Bot Avatar switcher (quick switch bot, open adapters, open scoped basic settings)
/// - Conversation list for live groups and players, with a playground shortcut
/// - Native IM chat room with top-right `...` Group / Player / Simulator settings page!
class ChatPage extends StatefulWidget {
  const ChatPage({super.key, this.initialRoomId, this.session});

  final String? initialRoomId;
  final ChatSession? session;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  late final ChatSession _session = widget.session ?? ChatSession();
  late final TextEditingController _searchCtrl =
      TextEditingController(text: _session._search)
        ..addListener(() => _session._search = _searchCtrl.text);
  late final ChatComposerController _composerCtrl =
      ChatComposerController(_savedDraft)
        ..addListener(() {
          if (_selectedRoomId case final id?) {
            _account._drafts[id] = _composerCtrl.draft;
          }
        });
  late final TextEditingController _nicknameCtrl =
      TextEditingController(text: _session._nickname)
        ..addListener(() => _session._nickname = _nicknameCtrl.text);
  final ScrollController _msgScrollCtrl = ScrollController();
  final FocusNode _composerFocus = FocusNode();

  List<BotAdapter> get _adapters => _session._adapters;
  List<_ChatRoom> get _groupRooms => _session._groupRooms;
  List<_ChatRoom> get _playerRooms => _session._playerRooms;
  String? get _activeBotId => _session._activeBotId;
  _ChatAdapterState get _account => _session._account;
  String? get _selectedRoomId => _account._selectedRoomId;
  ChatComposerDraft get _savedDraft =>
      _account._drafts[_selectedRoomId] ?? const ChatComposerDraft.empty();
  bool get _mobileInRoom => _account._mobileInRoom;
  String get _filterTab => _session._filterTab;
  ConversationActivity get _activity => _account._activity;
  Map<String, List<_ChatBubble>> get _messagesByRoom => _account._messagesByRoom;
  List<String> get _cmdHistory => _account._cmdHistory;
  bool get _sending => _session._pendingSend.value != null;
  String get _simPlatform => _session._simPlatform;
  String get _replyLang => _session._replyLang;
  bool get _showQuickBar => _session._showQuickBar;

  Timer? _recentTimer;
  Timer? _quoteHighlightTimer;
  Object? _quoteJump;
  (_ChatAdapterState, String, String)? _highlightedMessage;
  bool _splitLayout = false;
  bool _showRoomSettings = false;
  bool _mobileNavForward = true;
  bool _loadingRoster = true;

  int _cmdHistoryIdx = -1;
  final _selectedMessageKeys = <String>{};

  // Loaded group/player detail for room settings
  Map<String, dynamic>? _roomDetail;
  List<Map<String, dynamic>> _groupMembers = const [];
  bool _loadingDetail = false;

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
  bool _showSlashCommands = false;
  _MobileComposerPanel? _mobilePanel;
  List<int> _recentQqFaces = const [];
  bool _loadingQqFace = false;
  bool _pickingMobilePhotos = false;
  final _savedImages = <String, String>{};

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
        !_splitLayout &&
        (_mobilePanel != null || _showRoomSettings ||
            (_mobileInRoom && widget.initialRoomId == null)),
    hidesBottomBar: () => !_splitLayout && _mobileInRoom,
    onBack: () {
      if (_mobilePanel != null) {
        _setMobilePanel(null);
        return;
      }
      _composerFocus.unfocus();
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
          _account._mobileInRoom = false;
        });
      }
      _shell?.notifyBackStateChanged();
    },
  );

  @override
  void initState() {
    super.initState();
    _composerFocus.addListener(_onComposerFocusChanged);
    _session._pendingSend.addListener(_onPendingSendChanged);
    unawaited(SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      _session._slashAction = prefs.getString('chat.slashAction') ?? 'commands';
      final recent = (prefs.getStringList('chat.recentQqFaces') ?? const [])
          .map(int.tryParse).whereType<int>().toList();
      if (recent.isNotEmpty) setState(() => _recentQqFaces = recent);
    }));
    WidgetsBinding.instance.addPostFrameCallback((_) => _initializeChat());
  }

  void _onPendingSendChanged() {
    setState(() {});
  }

  void _setMobilePanel(_MobileComposerPanel? panel) {
    if (panel == _mobilePanel) return;
    if (panel != null) _composerFocus.unfocus();
    setState(() => _mobilePanel = panel);
    _shell?.notifyBackStateChanged();
  }

  void _toggleMobilePanel(_MobileComposerPanel panel) {
    _setMobilePanel(_mobilePanel == panel ? null : panel);
  }

  void _onComposerFocusChanged() {
    if (_composerFocus.hasFocus && _mobilePanel != null) _setMobilePanel(null);
  }

  Future<void> _initializeChat() async {
    if (!mounted) return;
    await _loadRoster(refreshRecent: false);
    if (!mounted) return;
    if (widget.initialRoomId case final String roomId) {
      setState(() {
        _account._selectedRoomId = roomId;
        _composerCtrl.restore(_savedDraft);
        _account._initialRoomSelected = true;
        _account._mobileInRoom = true;
      });
      _shell?.notifyBackStateChanged();
    }
    await _restoreAccountRoom();
  }

  Future<void> _restoreAccountRoom() async {
    final account = _account;
    final roomId = _selectedRoomId;
    await account._activityLoaded;
    if (!mounted || _account != account || _selectedRoomId != roomId) return;
    final messagePrefs = _messagePreferences(account);
    unawaited(messagePrefs.then((_) {
      if (mounted && _account == account) setState(() {});
    }));
    final recent = _refreshRecent(updateRoster: true);
    if (roomId == null || _findRoom(roomId, AppLocalizations.of(context)) == null) {
      await recent;
    } else {
      unawaited(recent);
    }
    if (!mounted || _account != account || _selectedRoomId != roomId) return;

    if (!account._initialRoomSelected) {
      final latest = _latestActiveRoom();
      if (latest != null) await _selectRoom(latest);
      return;
    }

    final pendingSend = _session._pendingSend.value;
    if (pendingSend != null) await pendingSend;
    if (!mounted || _account != account || _selectedRoomId != roomId) return;
    final room = _findRoom(roomId, AppLocalizations.of(context));
    if (room == null || !_isLiveRoom(room)) return;
    await Future.wait([
      _loadRoomHistory(
        room,
        preserveScroll: _messagesByRoom.containsKey(room.id),
      ),
      _loadRoomSettingsDetail(room, silent: true),
    ]);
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
    _seedPlaygroundMessages(l10n);
  }

  void _seedPlaygroundMessages(AppLocalizations l10n) {
    if (_messagesByRoom.containsKey('sim:group')) return;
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

  @override
  void dispose() {
    _recentTimer?.cancel();
    _quoteHighlightTimer?.cancel();
    _shell?.unregisterBackHandler(_backReg);
    _session._pendingSend.removeListener(_onPendingSendChanged);
    _searchCtrl.dispose();
    _memberSearchCtrl.dispose();
    _composerCtrl.dispose();
    _nicknameCtrl.dispose();
    _msgScrollCtrl.dispose();
    _composerFocus.removeListener(_onComposerFocusChanged);
    _composerFocus.dispose();
    super.dispose();
  }

  Future<void> _loadRoster({bool refreshRecent = true}) async {
    if (!mounted) return;
    final app = context.read<AppState>();
    final coreUrl = app.coreUrl;
    setState(() => _loadingRoster = true);
    try {
      final results = await Future.wait<dynamic>([
        app.api.fetchAdapters().catchError((_) => _adapters),
        app.api.getJson('/api/groups').catchError(
              (_) => [for (final room in _groupRooms) room.rawData],
            ),
        app.api.getJson('/api/players').catchError(
              (_) => [for (final room in _playerRooms) room.rawData],
            ),
        app.api.getJson('/api/platform-caps').catchError((_) => _session._platformCaps),
      ]);
      if (!mounted || app.coreUrl != coreUrl) return;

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

      setState(() {
        _session._adapters = adapters;
        if (!_session._botSelected || (_activeBotId != null && _activeBot == null)) {
          final connected = adapters.where((a) => a.status == 'connected');
          final nextBot = connected.firstOrNull ?? adapters.firstOrNull;
          if (nextBot != null || _activeBotId != null) _activateBot(nextBot);
        }
        _session._groupRooms = groups;
        _session._playerRooms = players;
        if (results[3] case final Map<String, dynamic> caps) {
          _session._platformCaps = caps;
        }
        _loadingRoster = false;
      });
      if (refreshRecent) unawaited(_refreshRecent(updateRoster: true));
    } catch (_) {
      if (mounted) setState(() => _loadingRoster = false);
    }
  }

  String _recordAdapterId(Map<dynamic, dynamic> record) =>
      '${record['adapterId'] ?? record['adapterAccount'] ?? ''}'.trim();

  bool _matchesAdapter(BotAdapter bot, String id) =>
      id == bot.id || (bot.type == 'qq_official' && id == bot.appId);

  Iterable<Map<String, dynamic>> _roomAdapterRecords(_ChatRoom room) sync* {
    for (final field in ['accounts', 'bindings']) {
      if (room.rawData[field] case final List records) {
        yield* records.whereType<Map<String, dynamic>>().where(
              (record) => _recordAdapterId(record).isNotEmpty,
            );
      }
    }
    if (_recordAdapterId(room.rawData).isNotEmpty) yield room.rawData;
  }

  Map<String, _ChatRoom> _rosterRoomsForBot(BotAdapter? bot) {
    final rooms = [..._groupRooms, ..._playerRooms];
    if (bot == null) return {for (final room in rooms) room.id: room};
    final platform = bot.chatPlatform;
    final onlyBotOnPlatform = !_adapters.any(
      (other) => other.chatPlatform == platform && other.id != bot.id,
    );
    final result = <String, _ChatRoom>{};
    for (final room in rooms) {
      final records = _roomAdapterRecords(room).toList();
      if (records.isEmpty && onlyBotOnPlatform && room.platform == platform) {
        result[room.id] = room;
        continue;
      }
      bool matches(Map<String, dynamic> record) {
        final recordPlatform = record['platform'] ?? record['adapterType'];
        return (recordPlatform == null ||
                recordPlatform == platform ||
                recordPlatform == bot.type) &&
            _matchesAdapter(bot, _recordAdapterId(record));
      }

      final matching = records.where(matches).firstOrNull;
      if (matching == null) continue;
      final group = room.kind == _RoomKind.group;
      final id = room.groupId ?? room.userId!;
      final data = {
        ...room.rawData,
        ...matching,
        'adapterId': bot.id,
        'platform': platform,
        if (group) 'lastCommandAt': matching['lastCommandAt'],
        if (!group && records.any((record) => !matches(record))) 'lastCmdAt': null,
      };
      final scoped = _ChatRoom(
        id: '${group ? 'group' : 'player'}:$platform:$id',
        kind: room.kind,
        title: room.title,
        subtitle: '$id · ${platformDisplayName(platform)}',
        platform: platform,
        groupId: room.groupId,
        userId: room.userId,
        enabled: data['enabled'] != false && data['left'] != true,
        rawData: data,
      );
      result[scoped.id] = scoped;
    }
    return result;
  }

  /// The core applies adapterAccount to its own platform and also returns
  /// other platforms. Keep only the selected adapter's results here.
  Future<void> _refreshRecent({bool updateRoster = false}) async {
    final app = context.read<AppState>();
    final coreUrl = app.coreUrl;
    final account = _account;
    final bot = _activeBot;
    if (_activeBotId != null && bot == null) return;
    try {
      await account._activityLoaded;
      if (!mounted || app.coreUrl != coreUrl || _account != account) return;
      if (updateRoster) {
        final roster = _rosterRoomsForBot(bot);
        setState(() {
          account._rosterRooms = roster;
          for (final room in roster.values) {
            final key =
                room.kind == _RoomKind.group ? 'lastCommandAt' : 'lastCmdAt';
            final time = ConversationActivity.parseTime(room.rawData[key]);
            if (time != null) account._activity.note(room.id, time);
          }
        });
      }
      final query = bot == null
          ? ''
          : '&adapterAccount=${Uri.encodeQueryComponent(bot.id)}';
      final res = await app.api.getJson('/api/chat/recent?limit=200$query');
      if (!mounted || app.coreUrl != coreUrl || _account != account) return;
      final items = res is List
          ? res
          : (res is Map && res['items'] is List ? res['items'] as List : const []);
      final recentRooms = <String, _ChatRoom>{};
      _ChatRoom? roomToRefresh;
      final knownRooms = {
        for (final room in _groupRooms) room.id: room,
        for (final room in _playerRooms) room.id: room,
      };
      for (final it in items) {
        if (it is! Map) continue;
        final plat = '${it['platform'] ?? ''}';
        final id = '${it['id'] ?? it['groupId'] ?? it['userId'] ?? ''}';
        final time = ConversationActivity.parseTime(it['time']);
        if (plat.isEmpty || id.isEmpty || time == null || time <= 0) continue;
        final isPrivate = it['kind'] == 'private';
        final roomId = isPrivate ? 'player:$plat:$id' : 'group:$plat:$id';
        final known = knownRooms[roomId];
        final scoped = account._rosterRooms[roomId];
        final source = _recordAdapterId(it);
        if (bot != null) {
          if (plat != bot.chatPlatform) continue;
          if (source.isNotEmpty && !_matchesAdapter(bot, source)) continue;
          if (source.isEmpty &&
              scoped == null &&
              known != null &&
              _roomAdapterRecords(known).isNotEmpty) {
            continue;
          }
        }
        final sender = '${it['sender'] ?? ''}'.trim();
        final self = it['self'] == true;
        // Private chats can appear here before the sender has a player profile.
        recentRooms[roomId] = scoped ?? _ChatRoom(
          id: roomId,
          kind: isPrivate ? _RoomKind.player : _RoomKind.group,
          title: known?.title ??
              (isPrivate && !self && sender.isNotEmpty ? sender : id),
          subtitle: '$id · ${platformDisplayName(plat)}',
          platform: plat,
          groupId: isPrivate ? null : id,
          userId: isPrivate ? id : null,
          rawData: known?.rawData ?? const {},
        );
        final preview = _previewLine(sender: sender, content: '${it['preview'] ?? ''}', self: self);
        if (!updateRoster && !_sending && _isRoomOpen(roomId) &&
            !account._historyRequests.containsKey(roomId)) {
          final last = account._messagesByRoom[roomId]?.lastOrNull;
          if (last == null || time > (ConversationActivity.parseTime(last.timestamp) ?? 0) ||
              preview != _activity.preview(roomId)) {
            roomToRefresh = recentRooms[roomId];
          }
        }
        _activity.setLatest(roomId, time, preview);
        final times = it['times'];
        _activity.setIncoming(roomId, [
          if (times is List)
            for (final t in times)
              if (ConversationActivity.parseTime(t) case final int v) v,
        ]);
        if (_isRoomOpen(roomId)) unawaited(_activity.markRead(roomId));
      }
      setState(() => account._recentRooms = recentRooms);
      if (roomToRefresh != null) {
        unawaited(_loadRoomHistory(roomToRefresh, preserveScroll: true));
      }
      _recentTimer ??= Timer.periodic(
          const Duration(seconds: 15), (_) => _refreshRecent());
    } catch (_) {
      // Older cores have no recent-chats endpoint; use scoped roster activity.
    }
  }

  /// The selected bot's picture when it serves [platform]: the avatar the
  /// core reports (official bots), else the QQ avatar of its account.
  String _botAvatarUrl(String platform) {
    final bot = _activeBot;
    if (bot == null || bot.chatPlatform != platform) return '';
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
      (_splitLayout || _mobileInRoom) &&
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.isCurrentOf(context) ?? true);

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

  bool _isLiveRoom(_ChatRoom room) =>
      room.kind == _RoomKind.group || room.kind == _RoomKind.player;

  Map<String, _ChatRoom> get _activeRooms => {
        ..._account._rosterRooms,
        ..._account._recentRooms,
      };

  Map<String, _ChatRoom> get _liveRooms {
    final rooms = {
      for (final room in _groupRooms) room.id: room,
      for (final room in _playerRooms) room.id: room,
      ..._account._rosterRooms,
    };
    for (final entry in _account._recentRooms.entries) {
      rooms.putIfAbsent(entry.key, () => entry.value);
    }
    return rooms;
  }

  _ChatRoom? _latestActiveRoom() {
    final rooms = _activeRooms;
    // The core already orders recent chats by message time and sequence.
    for (final id in _account._recentRooms.keys) {
      if (_activity.isActive(id)) return rooms[id];
    }
    _ChatRoom? latest;
    var latestAt = 0;
    for (final room in rooms.values) {
      final at = _activity.lastAt(room.id);
      if (at > latestAt && _activity.isActive(room.id)) {
        latest = room;
        latestAt = at;
      }
    }
    return latest;
  }

  List<_ChatRoom> _playgroundRooms() {
    final l10n = AppLocalizations.of(context);
    return [
      for (final id in const ['sim:group', 'sim:private'])
        ?_findRoom(id, l10n),
    ];
  }

  List<_ChatRoom> _visibleRooms() {
    final q = _searchCtrl.text.trim().toLowerCase();
    bool matches(_ChatRoom room) {
      if (q.isEmpty) return true;
      return _roomDisplayName(room).toLowerCase().contains(q) ||
          room.title.toLowerCase().contains(q) ||
          room.subtitle.toLowerCase().contains(q);
    }

    if (_filterTab == 'playground') {
      return _playgroundRooms().where(matches).toList();
    }

    final rooms = (_filterTab == 'active' ? _activeRooms : _liveRooms).values;
    final combined = switch (_filterTab) {
      'active' => rooms.where((r) => _activity.isActive(r.id)).toList()
        ..sort((a, b) => _activity.compare(a.id, b.id)),
      'groups' => rooms.where((r) => r.kind == _RoomKind.group).toList(),
      'private' => rooms.where((r) => r.kind == _RoomKind.player).toList(),
      _ => rooms.toList(),
    };
    return combined.where(matches).toList();
  }

  String _groupRemark(_ChatRoom room) => room.kind == _RoomKind.group
      ? _session._groupRemarks[room.id] ??
          (room.rawData['remark']?.toString().trim() ?? '')
      : '';

  String _roomDisplayName(_ChatRoom room) {
    final remark = _groupRemark(room);
    return remark.isEmpty ? room.title : remark;
  }

  _ChatRoom? _findRoom(String? id, AppLocalizations l10n) {
    if (id == null) return null;
    if (id == 'sim:group' || id == 'sim:private') {
      final platform = _activeBot?.chatPlatform ?? _simPlatform;
      final group = id == 'sim:group';
      return _ChatRoom(
        id: id,
        kind: group ? _RoomKind.simGroup : _RoomKind.simPrivate,
        title: l10n.t(group ? 'app.chat_test_group' : 'app.chat_test_private'),
        subtitle: platformDisplayName(platform),
        platform: platform,
      );
    }
    final scoped = _account._recentRooms[id] ?? _account._rosterRooms[id];
    if (scoped != null) return scoped;
    for (final r in [..._groupRooms, ..._playerRooms]) {
      if (r.id == id) return r;
    }
    final lastSelected = _account._lastSelectedRoom;
    return lastSelected?.id == id ? lastSelected : null;
  }

  void _resetRoomDetails() {
    _mobilePanel = null;
    _showSlashCommands = false;
    _selectedMessageKeys.clear();
    _showRoomSettings = false;
    _roomSettingsSubPage = null;
    _roomDetail = null;
    _groupMembers = const [];
    _loadingDetail = false;
    _searchingMembers = false;
    _memberSearchCtrl.clear();
  }

  Future<void> _selectRoom(_ChatRoom room) async {
    setState(() {
      _account._selectedRoomId = room.id;
      _composerCtrl.restore(_savedDraft);
      _account._lastSelectedRoom = room;
      _account._initialRoomSelected = true;
      _resetRoomDetails();
      _mobileNavForward = true;
      _account._mobileInRoom = true;
    });
    _shell?.notifyBackStateChanged();
    if (_isLiveRoom(room)) {
      await Future.wait([
        _loadRoomHistory(room),
        _loadRoomSettingsDetail(room, silent: true),
      ]);
    } else {
      _scrollToBottom();
    }
  }

  String _chatHistoryPath(_ChatRoom room) {
    final platform = Uri.encodeComponent(room.platform);
    final group = room.groupId;
    return group != null
        ? '/api/groups/$platform/${Uri.encodeComponent(group)}/messages'
        : '/api/players/$platform/${Uri.encodeComponent(room.userId!)}/messages';
  }

  Future<({List<_ChatBubble> messages, Map<String, _ChatBubble> quotes})>
      _fetchRoomHistory(
    CoreApiClient api,
    _ChatRoom room,
    BotAdapter? bot, {
    String? around,
  }) async {
    final query = Uri(queryParameters: {
      'includeQuotes': '1',
      if (bot != null && bot.chatPlatform == room.platform)
        'adapterAccount': bot.id,
      'aroundMessageId': ?around,
    }).query;
    final data = await api.getJson('${_chatHistoryPath(room)}?$query');
    final items = data is List ? data : data is Map
        ? data['messages'] ?? data['items']
        : null;
    final previews = data is Map ? data['quotes'] : null;

    bool matchesAccount(Map<String, dynamic> item) {
      final source = _recordAdapterId(item);
      return bot == null || bot.chatPlatform != room.platform || source.isEmpty ||
          _matchesAdapter(bot, source);
    }

    _ChatBubble parse(Map<String, dynamic> item, String fallbackId) {
      final role = item['direction']?.toString();
      final isBot = item['self'] == true || item['isBot'] == true ||
          item['is_bot'] == true || role == 'out' || role == 'bot';
      final name = (item['sender'] ?? item['nickname'] ?? item['senderName'] ?? '')
          .toString().trim();
      final time = item['time'] ?? item['timestamp'];
      final id = item['id']?.toString() ?? fallbackId;
      return _ChatBubble(
        id: item['transient'] == true ? 'live-$id' : id,
        fromSelf: isBot,
        senderName: name.isNotEmpty ? name : (isBot ? bot?.name ?? 'Dice!Next' : room.title),
        senderId: '${item['userId'] ?? ''}',
        platformMessageId: '${item['msgId'] ?? item['messageId'] ?? ''}',
        timestamp: '${time ?? ''}',
        recalled: item['recalled'] == true,
        text: (item['content'] ?? item['text'] ?? item['message'] ?? '').toString(),
        timeLabel: _historyTimeLabel(time),
      );
    }

    return (
      messages: [
        if (items is List)
          for (final (index, item) in items.indexed)
            if (item is Map<String, dynamic> && matchesAccount(item))
              parse(item, 'm-$index'),
      ],
      quotes: {
        if (previews is Map<String, dynamic>)
          for (final entry in previews.entries)
            if (entry.value is Map<String, dynamic> && matchesAccount(entry.value))
              entry.key: parse(entry.value, 'quote-${entry.key}'),
      },
    );
  }

  List<_ChatBubble> _mergeHistory(List<_ChatBubble> earlier, List<_ChatBubble> latest) {
    final messages = {for (final msg in [...earlier, ...latest]) msg.id: msg};
    return messages.values.toList()
      ..sort((a, b) {
        final aTime = ConversationActivity.parseTime(a.timestamp) ?? 0;
        final bTime = ConversationActivity.parseTime(b.timestamp) ?? 0;
        if (aTime != bTime) return aTime.compareTo(bTime);
        final aId = int.tryParse(a.id);
        final bId = int.tryParse(b.id);
        if (aId != null && bId != null) return aId.compareTo(bId);
        return a.id.compareTo(b.id);
      });
  }

  Future<void> _loadRoomHistory(
    _ChatRoom room, {
    bool preserveScroll = false,
  }) async {
    final app = context.read<AppState>();
    final coreUrl = app.coreUrl;
    final account = _account;
    final bot = _activeBot;
    final request = Object();
    setState(() => account._historyRequests[room.id] = request);
    try {
      final page = await _fetchRoomHistory(app.api, room, bot);
      if (!mounted ||
          account._historyRequests[room.id] != request ||
          app.coreUrl != coreUrl ||
          _account != account) {
        return;
      }
      final keepAnchor = preserveScroll && account._timelineCenters.containsKey(room.id);
      setState(() {
        account._historyErrors.remove(room.id);
        final outgoing = account._outgoing[room.id];
        if (outgoing != null) {
          for (final message in page.messages.where((message) => message.fromSelf)) {
            final body = (splitChatReply(message.text)?.body ?? message.text).trim();
            final byId = message.platformMessageId.isEmpty
                ? -1
                : outgoing.indexWhere((item) => item.platformMessageId == message.platformMessageId);
            final acknowledged = byId >= 0
                ? byId
                : outgoing.indexWhere((item) =>
                    (item.delivery == _ChatDelivery.sent || item.delivery == _ChatDelivery.confirming) &&
                    !item.knownMessageIds.contains(message.id) &&
                    item.wireText == body);
            if (acknowledged >= 0) outgoing.removeAt(acknowledged);
          }
        }
        _messagesByRoom[room.id] = keepAnchor
            ? _mergeHistory(_messagesByRoom[room.id] ?? [], page.messages)
            : page.messages;
        if (!keepAnchor) account._timelineCenters.remove(room.id);
        account._quotePreviewsByRoom[room.id] = {
          if (keepAnchor) ...?account._quotePreviewsByRoom[room.id],
          ...page.quotes,
        };
        if (page.messages.lastOrNull case final _ChatBubble last) {
          _activity.note(
            room.id,
            ConversationActivity.parseTime(last.timestamp) ?? 0,
            _previewLine(sender: last.senderName, content: last.text, self: last.fromSelf),
          );
        }
      });
      if (_isRoomOpen(room.id)) unawaited(_activity.markRead(room.id));
      if (!preserveScroll && _selectedRoomId == room.id) _scrollToBottom();
    } catch (_) {
      if (mounted && _account == account && app.coreUrl == coreUrl &&
          account._historyRequests[room.id] == request) {
        account._historyErrors.add(room.id);
      }
    } finally {
      if (account._historyRequests[room.id] == request) {
        account._historyRequests.remove(room.id);
        if (mounted && _account == account) setState(() {});
      }
    }
  }

  Future<void> _requestPlatformGroupHistory(_ChatRoom room) async {
    if (room.kind != _RoomKind.group || room.groupId == null) return;
    if (room.platform != 'onebot_v11' && room.platform != 'milky') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
                'app_native.platform_ext.fetch_platform_history_unsupported'),
          ),
        ),
      );
      return;
    }
    final app = context.read<AppState>();
    final plat = Uri.encodeComponent(room.platform);
    final gid = Uri.encodeComponent(room.groupId!);
    final bot = _activeBot;
    final adapterId =
        bot != null && bot.chatPlatform == room.platform ? bot.id : '';
    final samePlatOnline = _adapters
        .where((a) => a.chatPlatform == room.platform && a.status == 'connected')
        .length;
    try {
      await app.api.postJson(
        '/api/groups/$plat/$gid/fetch-history',
        body: {
          if (adapterId.isNotEmpty) 'adapterId': adapterId,
          if (adapterId.isNotEmpty) 'adapterAccount': adapterId,
        },
      );
      if (!mounted) return;
      final msg = StringBuffer(
        context.tr('app_native.platform_ext.fetch_platform_history_sent'),
      );
      if (samePlatOnline > 1) {
        msg.write(
          '\n${context.tr('app_native.platform_ext.fetch_platform_history_multi_warn')}',
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg.toString())),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Future<void> _loadRoomSettingsDetail(
    _ChatRoom room, {
    bool silent = false,
  }) async {
    final app = context.read<AppState>();
    final account = _account;
    if (!silent) {
      setState(() => _loadingDetail = true);
    }
    try {
      if (room.kind == _RoomKind.group && room.groupId != null) {
        final plat = Uri.encodeComponent(room.platform);
        final gid = Uri.encodeComponent(room.groupId!);
        final bot = _activeBot;
        final adapterId = bot != null && bot.chatPlatform == room.platform
            ? bot.id
            : _recordAdapterId(room.rawData);
        final endpointId = '${room.rawData['endpointId'] ?? ''}';
        final query = Uri(queryParameters: {
          if (adapterId.isNotEmpty) 'adapterId': adapterId,
          if (endpointId.isNotEmpty) 'endpointId': endpointId,
        }).query;
        // Group settings already come from the roster. This route only reads
        // members, and the core needs the active account to choose the bot.
        final membersPath = '/api/groups/$plat/$gid/members';
        final rawMembers = await app.api.getJson(
          query.isEmpty ? membersPath : '$membersPath?$query',
        );
        if (!mounted || _account != account || _selectedRoomId != room.id) return;
        final mList = rawMembers is List
            ? rawMembers
            : (rawMembers is Map<String, dynamic> && rawMembers['members'] is List
                ? rawMembers['members'] as List
                : const []);
        setState(() {
          _groupMembers = mList.whereType<Map<String, dynamic>>().toList();
          _loadingDetail = false;
        });
      } else if (room.kind == _RoomKind.player && room.userId != null) {
        final plat = Uri.encodeComponent(room.platform);
        final uid = Uri.encodeComponent(room.userId!);
        final detail = await app.api
            .getJson('/api/players/$plat/$uid/detail')
            .catchError((_) => room.rawData);
        if (!mounted || _account != account || _selectedRoomId != room.id) return;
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
      if (mounted && _account == account && _selectedRoomId == room.id) {
        setState(() => _loadingDetail = false);
      }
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
    final adapterScope = _roomAccountScope(room);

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
              value: 'mute_10m',
              icon: LucideIcons.volumeX,
              label: context.tr('app_native.ui.chat.s043'),
            ),
            StudioPopoverItem<String>(
              value: 'mute_1h',
              icon: LucideIcons.clock,
              label: context.tr('app_native.ui.chat.s044'),
            ),
            StudioPopoverItem<String>(
              value: 'unmute',
              icon: LucideIcons.volume2,
              label: context.tr('app_native.ui.chat.s042'),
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
              '/api/groups/$plat/$gid/poke',
              body: {'userId': uid},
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
          await app.api.postJson(
            '/api/groups/$plat/$gid/member-action',
            body: {
              ...adapterScope,
              'userId': uid,
              'action': 'card',
              'card': vals['card'] ?? '',
            },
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
            '/api/groups/$plat/$gid/member-action',
            body: dur == 0
                ? {...adapterScope, 'userId': uid, 'action': 'unban'}
                : {...adapterScope, 'userId': uid, 'action': 'ban', 'duration': dur},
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
          await app.api.postJson(
            '/api/groups/$plat/$gid/member-action',
            body: {...adapterScope, 'userId': uid, 'action': 'kick'},
          );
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
          // listType 0 is the blacklist; targetType 0 is a user.
          await app.api.postJson(
            '/api/banlist',
            body: {
              'targetType': 0,
              'listType': 0,
              'targetId': uid,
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
          borderRadius: BorderRadius.circular(tokens.radius2Xl),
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
      _composerFocus.unfocus();
      setState(() {
        _mobilePanel = null;
        _mobileNavForward = true;
        _showRoomSettings = true;
        _roomSettingsSubPage = tool;
      });
      _shell?.notifyBackStateChanged();
      return;
    }
    final gid = room.groupId ?? '100001';
    final d = _roomDetail ?? room.rawData;
    final official = room.platform == 'qq_official';
    final roomScope = _roomAccountScope(room);
    final adapterId = official ? _activeBotId ?? '' : '${roomScope['adapterId'] ?? _activeBotId ?? ''}';
    final endpointId = official ? _outboundEndpoint(room, _activeBot) : '${roomScope['endpointId'] ?? ''}';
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

  Map<String, dynamic> _roomAccountScope(_ChatRoom room) {
    final bot = _activeBot;
    // Group records list their bot accounts under `accounts`: prefer the bot
    // being chatted as when it is in the group, else the only one that is.
    final accounts = room.rawData['accounts'] is List
        ? (room.rawData['accounts'] as List)
            .whereType<Map>()
            .where((a) => a['left'] != true && '${a['adapterId'] ?? ''}'.trim().isNotEmpty)
            .toList()
        : const <Map>[];
    if (accounts.isNotEmpty) {
      final account = accounts.where((a) => bot != null && a['adapterId'] == bot.id).firstOrNull ??
          (accounts.length == 1 ? accounts.single : null);
      if (account != null) {
        final endpoint = '${account['endpointId'] ?? ''}'.trim();
        return {
          'adapterId': '${account['adapterId']}'.trim(),
          if (endpoint.isNotEmpty) 'endpointId': endpoint,
        };
      }
    }
    final rawAdapter = '${room.rawData['adapterId'] ?? room.rawData['adapter_id'] ?? ''}'.trim();
    final adapterId = rawAdapter.isNotEmpty
        ? rawAdapter
        : (bot != null && bot.chatPlatform == room.platform ? bot.id : '');
    final rawEndpoint = '${room.rawData['endpointId'] ?? room.rawData['endpoint_id'] ?? ''}'.trim();
    final endpointId = rawEndpoint.isNotEmpty
        ? rawEndpoint
        : (bot != null ? _outboundEndpoint(room, bot) : (room.groupId ?? ''));
    return {
      if (adapterId.isNotEmpty) 'adapterId': adapterId,
      if (endpointId.isNotEmpty) 'endpointId': endpointId,
    };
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
    final scope = _roomAccountScope(room);
    try {
      await app.api.postJson(
        '/api/groups/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.groupId!)}/action',
        body: {
          'action': 'leave',
          ...scope,
          'removeRecord': false,
        },
      );
      if (!mounted) return;
      setState(() {
        _mobileNavForward = false;
        _showRoomSettings = false;
        _roomSettingsSubPage = null;
        _account._selectedRoomId = null;
        _account._lastSelectedRoom = null;
        _account._mobileInRoom = false;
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
    final account = _account;
    final roomId = _selectedRoomId;
    final quoteJump = _quoteJump;
    if (account._timelineCenters.remove(roomId) != null) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _account != account ||
          _selectedRoomId != roomId ||
          _quoteJump != quoteJump ||
          _msgScrollCtrl.positions.length != 1) {
        return;
      }
      final position = _msgScrollCtrl.position;
      if (position.pixels != 0) position.jumpTo(0);
    });
  }

  String get _messagePreferencesKey {
    final app = context.read<AppState>();
    return 'chat.messages.${Uri.encodeComponent(app.coreUrl)}.${Uri.encodeComponent(_activeBotId ?? '')}';
  }

  Future<SharedPreferences?> _messagePreferences(_ChatAdapterState account) {
    final key = _messagePreferencesKey;
    return account._messagePreferences ??= SharedPreferences.getInstance()
        .then<SharedPreferences?>((prefs) {
          account._hiddenMessages.addAll(
            prefs.getStringList('$key.hidden') ?? const [],
          );
          final raw = prefs.getString('$key.favorites');
          if (raw != null) {
            try {
              if (jsonDecode(raw) case final Map<String, dynamic> values) {
                for (final entry in values.entries) {
                  if (entry.value case final String message) {
                    account._favorites[entry.key] = message;
                  }
                }
              }
            } on FormatException {
              // A malformed local snapshot does not affect the live history.
            }
          }
          return prefs;
        })
        .catchError((_) => null);
  }

  String _messageKey(_ChatRoom room, _ChatBubble msg) => jsonEncode([
    room.id,
    if (msg.platformMessageId.isNotEmpty) ...[
      'message',
      msg.platformMessageId,
    ] else ...[
      'row',
      msg.id,
      msg.timestamp,
      msg.senderId,
    ],
  ]);

  bool _messageRecalled(_ChatRoom room, _ChatBubble msg) =>
      msg.recalled ||
      _account._recalledMessages.contains(_messageKey(room, msg));

  String _quoteSummary(_ChatRoom room, _ChatBubble message) =>
      _messageRecalled(room, message)
          ? context.tr('app_native.chat.message_recalled')
          : _plainPreview(message.text);

  Future<void> _jumpToQuotedMessage(_ChatRoom room, String messageId) async {
    final app = context.read<AppState>();
    final coreUrl = app.coreUrl;
    final account = _account;
    final request = _quoteJump = Object();
    bool current() =>
        _account == account &&
        _selectedRoomId == room.id &&
        _quoteJump == request &&
        app.coreUrl == coreUrl;
    bool matches(_ChatBubble msg) => msg.platformMessageId == messageId &&
        !account._hiddenMessages.contains(_messageKey(room, msg));

    var target = _messagesByRoom[room.id]?.where(matches).firstOrNull;
    if (target == null && _isLiveRoom(room)) {
      try {
        final page = await _fetchRoomHistory(app.api, room, _activeBot, around: messageId);
        if (!mounted || !current()) return;
        target = page.messages.where(matches).firstOrNull;
        if (target != null) {
          _messagesByRoom[room.id] = _mergeHistory(page.messages, _messagesByRoom[room.id] ?? []);
          account._quotePreviewsByRoom.putIfAbsent(room.id, () => {}).addAll(page.quotes);
        }
      } catch (_) {
        // A failed lookup falls back to the missing quote notice.
      }
    }
    if (!mounted || !current()) return;
    if (target == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(context.tr('app_native.chat.quote_missing')),
      ));
      return;
    }

    final targetId = target.id;
    setState(() {
      account._timelineCenters[room.id] = targetId;
      _highlightedMessage = (account, room.id, targetId);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && current() && _msgScrollCtrl.positions.length == 1) {
        _msgScrollCtrl.jumpTo(0);
      }
    });
    _quoteHighlightTimer?.cancel();
    _quoteHighlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlightedMessage = null);
    });
  }

  Future<void> _showMessageFavorites() async {
    final account = _account;
    await _messagePreferences(account);
    if (!mounted || _account != account) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.tr('app_native.chat.show_favorites')),
        content: SizedBox(
          width: 460,
          height: 320,
          child: ListView.separated(
            itemCount: account._favorites.length,
            separatorBuilder: (_, _) => const Divider(),
            itemBuilder: (context, index) => ChatMessageContent(
              account._favorites.values.elementAt(index),
              style:
                  Theme.of(context).textTheme.bodyMedium ?? const TextStyle(),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _hideMessages(
    _ChatRoom room,
    Iterable<_ChatBubble> messages,
  ) async {
    final account = _account;
    final storageKey = _messagePreferencesKey;
    final prefs = await _messagePreferences(account);
    if (!mounted || _account != account || _selectedRoomId != room.id) return;
    setState(() {
      account._hiddenMessages.addAll(
        messages.map((msg) => _messageKey(room, msg)),
      );
      _selectedMessageKeys.clear();
    });
    await prefs?.setStringList(
      '$storageKey.hidden',
      account._hiddenMessages.toList(),
    );
  }

  void _toggleMessageSelection(String key) {
    setState(() {
      if (!_selectedMessageKeys.remove(key)) _selectedMessageKeys.add(key);
    });
  }

  /// Sends [text]; returns the platform message ID, or the ref to ask about
  /// when the platform had not confirmed it yet (`pending`).
  Future<({String msgId, String? pendingRef})> _postChatText(
    CoreApiClient api,
    _ChatRoom room,
    String text,
    BotAdapter? bot, {
    String? replyTo,
  }) async {
    final account = bot?.chatPlatform == room.platform ? bot : null;
    final endpointId = _outboundEndpoint(room, account);
    final data = await api.postJson(
      _chatHistoryPath(room),
      timeout: text.contains(chatImageBase64Prefix)
          ? const Duration(seconds: 60)
          : const Duration(seconds: 15),
      body: {
        'text': text,
        'adapterAccount': account?.id ?? '',
        'endpointId': endpointId,
        'replyTo': ?replyTo,
      },
    );
    // Older cores answer null once the message is out.
    if (data is! Map) return (msgId: '', pendingRef: null);
    final ref = '${data['ref'] ?? ''}';
    return (
      msgId: '${data['msgId'] ?? ''}',
      pendingRef: data['pending'] == true && ref.isNotEmpty ? ref : null,
    );
  }

  /// Asks the core how a send it answered as pending ended. The core gives up
  /// after two minutes, so stop a little later.
  Future<void> _awaitDeliveryConfirmation(
    _ChatRoom room,
    _OutgoingChatMessage outgoing,
    String ref,
  ) async {
    final app = context.read<AppState>();
    final api = app.api;
    final coreUrl = app.coreUrl;
    final chatAccount = _account;
    final l10n = AppLocalizations.of(context);
    final deadline = DateTime.now().add(const Duration(minutes: 3));
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!mounted || app.coreUrl != coreUrl || _account != chatAccount) return;
      if (outgoing.delivery != _ChatDelivery.confirming) return;
      dynamic data;
      try {
        data = await api.getJson('/api/chat/outgoing/${Uri.encodeComponent(ref)}');
      } catch (_) {
        continue;
      }
      final state = data is Map ? '${data['state'] ?? ''}' : '';
      if (state == 'pending') continue;
      if (!mounted) return;
      setState(() {
        if (state == 'sent') {
          outgoing.delivery = _ChatDelivery.sent;
          outgoing.platformMessageId = '${data['msgId'] ?? ''}';
        } else {
          outgoing.delivery = _ChatDelivery.failed;
          final error = data is Map ? '${data['error'] ?? ''}' : '';
          outgoing.error = error.isNotEmpty ? error : l10n.t('app_native.chat.message_unconfirmed');
        }
      });
      if (state == 'sent') await _loadRoomHistory(room, preserveScroll: true);
      return;
    }
    if (mounted && outgoing.delivery == _ChatDelivery.confirming) {
      setState(() {
        outgoing.delivery = _ChatDelivery.failed;
        outgoing.error = l10n.t('app_native.chat.message_unconfirmed');
      });
    }
  }

  String _outboundEndpoint(_ChatRoom room, BotAdapter? account) {
    final rosterEndpoint = '${room.rawData['endpointId'] ?? ''}';
    if (room.platform != 'qq_official') return rosterEndpoint;

    // Group settings can contain the public group ID or a stale OpenID.
    // The core can resolve a missing endpoint from the selected bot's AppID.
    final appId = account?.appId;
    final bindings = room.rawData['bindings'];
    if (appId == null || appId.isEmpty || bindings is! List) return '';
    final endpoints = bindings.whereType<Map>().where((binding) {
      return binding['adapterType'] == 'qq_official' &&
          '${binding['adapterAccount']}' == appId;
    }).map((binding) => '${binding['endpointId'] ?? ''}').where(
      (endpoint) => endpoint.isNotEmpty,
    );
    return endpoints.contains(rosterEndpoint)
        ? rosterEndpoint
        : endpoints.firstOrNull ?? '';
  }

  Future<void> _mentionEveryone(_ChatRoom room, String fallback) async {
    final bot = _activeBot;
    if (room.platform != 'qq_official') {
      _insertAtCursor(fallback);
      return;
    }
    if (bot == null || bot.type != 'qq_official' || room.groupId == null) return;
    final api = QQGroupApi(context.read<AppState>().api, room.groupId!,
        bot.id, _outboundEndpoint(room, bot));
    bool? granted;
    try {
      granted = qqGrant(await api.read('botState'), 'at_all_members');
    } catch (_) {
      // A missing state API on an older core does not prove a denial.
    }
    if (!mounted || _selectedRoomId != room.id || _activeBotId != bot.id) return;
    if (granted == false) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
        [context.tr('qq_group.at_all_members'), context.tr('qq_group.no')].join(' · '),
      )));
      return;
    }
    _insertAtCursor('<qqbot-at-everyone /> ');
  }

  bool _supportsNativeReply(_ChatRoom room, BotAdapter? bot) {
    final caps = _session._platformCaps[room.platform];
    return _isLiveRoom(room) && bot?.chatPlatform == room.platform &&
        bot?.status == 'connected' && caps is Map && caps['message_reply'] == true;
  }

  bool _canSendImages(_ChatRoom room) => _isLiveRoom(room) &&
      _activeBot?.chatPlatform == room.platform && _activeBot?.status == 'connected' &&
      (room.platform == 'onebot_v11' || room.platform == 'milky' ||
        (room.platform == 'qq_official' && _session._platformCaps[room.platform]?['rich_media'] == true) ||
        _session._platformCaps[room.platform]?['chat_images'] == true);

  int _photoLimit(_ChatRoom room) => room.platform == 'qq_official' ? 3 : 9;

  int get _draftPhotoCount => _composerCtrl.draft.parts.whereType<ChatComposerMedia>()
      .where((item) => item.attachment != null).length;

  void _showPhotoLimit(_ChatRoom room) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(context.tr('app_native.chat.mobile_photo_limit', {'count': '${_photoLimit(room)}'}))),
  );

  Future<void> _forwardMessage(
    _ChatRoom room,
    _ChatBubble msg,
    BotAdapter bot,
  ) async {
    final account = _account;
    final targets = _activeRooms.values
        .where(
          (target) =>
              target.platform == bot.chatPlatform && target.rawData['left'] != true,
        )
        .toList()
      ..sort((a, b) {
        final recent = _activity.lastAt(b.id).compareTo(_activity.lastAt(a.id));
        return recent != 0 ? recent : a.title.compareTo(b.title);
      });
    final choice = await showDialog<_ForwardChoice>(
      context: context,
      builder: (_) => _ForwardMessageDialog(targets: targets, message: msg),
    );
    if (!mounted ||
        choice == null ||
        _account != account ||
        _selectedRoomId != room.id) {
      return;
    }
    // A forwarded line should not re-trigger an @mention or quote a message
    // whose platform ID belongs to a different conversation.
    final forwarded = msg.text.replaceAllMapped(
      RegExp(r'\[CQ:(at,qq=([^,\]]+)(?:,[^\]]*)?|reply,[^\]]+)\]'),
      (match) => match[2] == null ? '' : '@${match[2]}',
    );
    final sender = msg.senderName.replaceAll('[', '［').replaceAll(']', '］');
    final text = [if (sender.isNotEmpty) sender, forwarded, if (choice.note.isNotEmpty) choice.note].join('\n');
    final app = context.read<AppState>();
    final url = app.coreUrl;
    var sent = 0;
    for (final target in choice.targets) {
      if (!mounted || _account != account || app.coreUrl != url) break;
      try {
        await _postChatText(app.api, target, text, bot);
        sent++;
      } catch (_) {
        // Continue sending to the other independently selected recipients.
      }
    }
    if (!mounted || _account != account || app.coreUrl != url) return;
    final open = choice.targets.where((target) => target.id == _selectedRoomId).firstOrNull;
    if (open != null && sent > 0) unawaited(_loadRoomHistory(open));
    final failed = choice.targets.length - sent;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(failed == 0
          ? context.tr('app_native.chat.message_forwarded')
          : context.tr('app_native.chat.forward_partial', {'sent': '$sent', 'failed': '$failed'})),
    ));
  }

  Future<void> _openMessageMenu(
    _ChatRoom room,
    _ChatBubble msg,
    Offset position, {
    String? imageSource,
  }) async {
    final account = _account;
    final key = _messageKey(room, msg);
    final storageKey = _messagePreferencesKey;
    final prefs = await _messagePreferences(account);
    if (!mounted || _account != account || _selectedRoomId != room.id) return;
    final bot = _activeBot;
    final available = !_messageRecalled(room, msg) &&
        (msg.outgoing?.delivery ?? _ChatDelivery.sent) == _ChatDelivery.sent;
    final connected =
        bot?.status == 'connected' && bot?.chatPlatform == room.platform;
    final canForward =
        available &&
        connected &&
        _isLiveRoom(room) &&
        _activeRooms.values.any(
          (target) =>
              target.platform == bot!.chatPlatform && target.rawData['left'] != true,
        );
    var canRecall = false;
    if (available && connected && bot != null && bot.type == 'qq_official' &&
        msg.platformMessageId.isNotEmpty && room.groupId != null &&
        inQQRecallWindow(msg.timestamp, DateTime.now())) {
      canRecall = msg.fromSelf;
      if (!canRecall) {
        final api = QQGroupApi(context.read<AppState>().api, room.groupId!,
            bot.id, _outboundEndpoint(room, bot));
        try {
          final result = await api.read('recallCheck', messageId: msg.platformMessageId);
          canRecall = result.canRecallMember == true;
        } catch (_) {
          // Keep other menu actions available on older cores and offline bots.
        }
        if (!mounted || _account != account || _selectedRoomId != room.id ||
            _activeBot?.id != bot.id) {
          return;
        }
      }
    }
    final canQuote = available && msg.platformMessageId.isNotEmpty && _supportsNativeReply(room, bot);
    String label(String id) => context.tr('app_native.chat.$id');
    final favorite = account._favorites.containsKey(key);
    final action = await showStudioPopoverMenu<_MessageAction>(
      context: context,
      anchorPosition: position,
      width: 246,
      maxHeight: 360,
      header: imageSource != null ? null : Tooltip(
        message: label('reactions_unavailable'),
        child: Semantics(
          enabled: false,
          label: label('reactions_unavailable'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 5, 6, 7),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final emoji in ['👍', '👌', '❤️', '🐶', '😉', '🤭'])
                  Opacity(
                    opacity: 0.38,
                    child: Text(emoji, style: const TextStyle(fontSize: 18)),
                  ),
                Icon(
                  LucideIcons.smilePlus,
                  size: 17,
                  color: AppTokens.of(context).mutedForeground,
                ),
              ],
            ),
          ),
        ),
      ),
      entries: [
        if (imageSource != null)
          StudioPopoverItem(
            value: _MessageAction.sticker,
            label: label('add_sticker'),
            icon: LucideIcons.smilePlus,
          ),
        StudioPopoverItem(
          value: _MessageAction.copy,
          label: context.tr('common.copy'),
          icon: LucideIcons.copy,
          enabled: available,
        ),
        StudioPopoverItem(
          value: _MessageAction.forward,
          label: label('message_forward'),
          icon: LucideIcons.forward,
          enabled: canForward,
        ),
        StudioPopoverItem(
          value: _MessageAction.favorite,
          label: label(favorite ? 'message_unfavorite' : 'message_favorite'),
          icon: LucideIcons.bookmark,
          selected: favorite,
          enabled: available,
        ),
        StudioPopoverItem(
          value: _MessageAction.select,
          label: label('message_multiselect'),
          icon: LucideIcons.circleCheck,
        ),
        StudioPopoverItem(
          value: _MessageAction.quote,
          label: label('message_quote'),
          icon: LucideIcons.quote,
          enabled: canQuote,
        ),
        if (imageSource != null) ...[
          StudioPopoverItem(
            value: _MessageAction.saveImage,
            label: label('save_as'),
            icon: LucideIcons.save,
          ),
          StudioPopoverItem(
            value: _MessageAction.openImageFolder,
            label: label('open_image_folder'),
            icon: LucideIcons.folderOpen,
            enabled: const {TargetPlatform.windows, TargetPlatform.macOS, TargetPlatform.linux}
                .contains(Theme.of(context).platform),
          ),
        ],
        if (imageSource == null) StudioPopoverItem(
          value: _MessageAction.feature,
          label: label('message_feature'),
          icon: LucideIcons.pin,
          enabled: false,
        ),
        const StudioPopoverDivider<_MessageAction>(),
        if (imageSource == null) StudioPopoverItem(
          value: _MessageAction.recall,
          label: label('message_recall'),
          icon: LucideIcons.undo2,
          enabled: canRecall,
        ),
        StudioPopoverItem(
          value: _MessageAction.delete,
          label: label('message_delete'),
          icon: LucideIcons.trash2,
          destructive: true,
        ),
      ],
    );
    if (!mounted ||
        action == null ||
        _account != account ||
        _selectedRoomId != room.id) {
      return;
    }
    try {
      switch (action) {
        case _MessageAction.copy:
          if (imageSource == null) {
            await Clipboard.setData(ClipboardData(text: msg.text));
          } else {
            await copyChatImage(await loadChatImage(context.read<AppState>().api, imageSource));
          }
        case _MessageAction.sticker:
          await addChatSticker(await loadChatImage(context.read<AppState>().api, imageSource!));
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(label('sticker_added'))),
            );
          }
        case _MessageAction.saveImage:
        case _MessageAction.openImageFolder:
          final source = imageSource!;
          var path = _savedImages[source];
          if (action == _MessageAction.saveImage || path == null) {
            final image = await loadChatImage(context.read<AppState>().api, source);
            if (!mounted) return;
            path = action == _MessageAction.openImageFolder
                ? await cacheChatImage(image)
                : await saveDownloadedBytes(
                    context,
                    filename: 'DiceNext-${DateTime.now().millisecondsSinceEpoch}.${image.extension}',
                    bytes: image.bytes,
                  );
            if (path != null) _savedImages[source] = path;
          }
          if (path != null && action == _MessageAction.openImageFolder) {
            await openChatImageFolder(path);
          }
        case _MessageAction.forward:
          if (canForward) await _forwardMessage(room, msg, bot!);
        case _MessageAction.favorite:
          setState(() {
            if (favorite) {
              account._favorites.remove(key);
            } else {
              account._favorites[key] = msg.senderName.isEmpty
                  ? msg.text
                  : '${msg.senderName}\n${msg.text}';
            }
          });
          await prefs?.setString(
            '$storageKey.favorites',
            jsonEncode(account._favorites),
          );
        case _MessageAction.select:
          _toggleMessageSelection(key);
        case _MessageAction.quote:
          if (!canQuote) return;
          setState(() => account._replies[room.id] = msg);
          _composerFocus.requestFocus();
        case _MessageAction.feature:
          break;
        case _MessageAction.recall:
          if (!canRecall || bot == null || _activeBot?.id != bot.id) return;
          if (!inQQRecallWindow(msg.timestamp, DateTime.now())) {
            throw const ApiException(40064004, 'expired');
          }
          final platform = Uri.encodeComponent(room.platform);
          final group = Uri.encodeComponent(room.groupId!);
          await context.read<AppState>().api.postJson(
            '/api/groups/$platform/$group/qq-official-admin',
            body: {
              'action': msg.fromSelf ? 'recall' : 'recallMember',
              'adapterId': bot.id,
              'endpointId': _outboundEndpoint(room, bot),
              'messageId': msg.platformMessageId,
            },
          );
          account._recalledMessages.add(key);
          if (mounted && _account == account) setState(() {});
        case _MessageAction.delete:
          await _hideMessages(room, [msg]);
      }
    } catch (error) {
      if (mounted && action == _MessageAction.recall && qqGroupError(error) != 'failed') {
        if (qqGroupError(error) == 'recalled') {
          setState(() => account._recalledMessages.add(key));
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('qq_group.${qqGroupError(error)}'))),
        );
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${context.tr('common.operation_fail')}: $error'),
          ),
        );
      }
    }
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
      _composerCtrl.text = _encodeComposerFaces(_cmdHistory[next]);
      _composerCtrl.selection =
          TextSelection.collapsed(offset: _composerCtrl.text.length);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
        _cmdHistoryIdx >= 0) {
      if (_cmdHistoryIdx < _cmdHistory.length - 1) {
        _cmdHistoryIdx++;
        _composerCtrl.text = _encodeComposerFaces(_cmdHistory[_cmdHistoryIdx]);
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
    if (rawText.trim().isEmpty || _sending || _loadingQqFace ||
        _selectedRoomId != room.id) {
      return;
    }
    final draft = rawText == _composerCtrl.text
        ? _composerCtrl.draft
        : ChatComposerDraft(TextEditingValue(text: rawText));
    final reply = _account._replies[room.id];
    if (reply != null && !_supportsNativeReply(room, _activeBot)) return;
    if (draft.media.values.any((item) => item.attachment != null) &&
        !_canSendImages(room)) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    final nick = _nicknameCtrl.text.trim().isEmpty
        ? l10n.t('playground.default_nick')
        : _nicknameCtrl.text.trim();

    final imageLabel = context.tr('app_native.chat.preview_image');
    final historyText = draft.plainText('').trim();
    if (historyText.isNotEmpty) _cmdHistory.add(historyText);
    _cmdHistoryIdx = -1;
    final outgoing = _OutgoingChatMessage(
      draft: draft,
      nickname: nick,
      timeLabel: _nowLabel(),
      imageLabel: imageLabel,
      reply: reply,
    );
    _account._outgoing.putIfAbsent(room.id, () => []).add(outgoing);
    _account._replies.remove(room.id);
    if (!_splitLayout) _setMobilePanel(null);
    _composerCtrl.restore(const ChatComposerDraft.empty());
    _showSlashCommands = false;
    await _deliverChatMessage(room, outgoing);
  }

  Future<void> _deliverChatMessage(_ChatRoom room, _OutgoingChatMessage outgoing) async {
    if (_sending || _selectedRoomId != room.id) return;
    final app = context.read<AppState>();
    final api = app.api;
    final coreUrl = app.coreUrl;
    final chatAccount = _account;
    final bot = _activeBot;
    final l10n = AppLocalizations.of(context);
    final list = _messagesByRoom.putIfAbsent(room.id, () => []);
    final pendingSend = Completer<void>();
    outgoing.delivery = _ChatDelivery.sending;
    outgoing.error = null;
    outgoing.knownMessageIds.addAll(list.map((message) => message.id));
    _session._pendingSend.value = pendingSend.future;
    _scrollToBottom();

    try {
      final parts = <String>[];
      for (final part in outgoing.draft.parts) {
        if (part is String) {
          parts.add(part);
        } else if (part is ChatComposerMedia) {
          final attachment = part.attachment;
          if (attachment == null) {
            parts.add(part.code);
          } else if (room.platform == 'onebot_v11') {
            final data = base64Encode(attachment.bytes);
            parts.add('[CQ:image,file=$chatImageBase64Prefix$data]');
          } else {
            final code = outgoing.uploadedImages[part] ??=
                await uploadChatImage(api, attachment);
            parts.add(code);
          }
        }
      }
      final text = parts.join().trim();
      if (_isLiveRoom(room)) {
        final posted = await _postChatText(
          api, room, text, bot, replyTo: outgoing.reply?.platformMessageId,
        );
        outgoing.wireText = text;
        outgoing.platformMessageId = posted.msgId;
        if (posted.pendingRef case final ref?) {
          outgoing.delivery = _ChatDelivery.confirming;
          unawaited(_awaitDeliveryConfirmation(room, outgoing, ref));
        } else {
          outgoing.delivery = _ChatDelivery.sent;
        }
        if (mounted && app.coreUrl == coreUrl && _account == chatAccount) {
          await _loadRoomHistory(room);
        }
      } else {
        final res = await api.sendPlaygroundMessage(
          text: text,
          platform: room.platform,
          messageType: room.kind == _RoomKind.simPrivate ? 'private' : 'group',
          nickname: outgoing.nickname,
          locale: _resolveLocale(app.languageCode),
          groupId: room.groupId ?? '100001',
          userId: room.userId ?? '10001',
        );
        if (mounted && app.coreUrl == coreUrl) app.markCoreReachable();
        if (res.error case final error? when error.isNotEmpty) {
          throw FormatException(error);
        }
        chatAccount._outgoing[room.id]?.remove(outgoing);
        list.add(outgoing.bubble(local: false));

        final replyTexts = res.segments.isNotEmpty
            ? res.segments
            : (res.reply.isNotEmpty ? [res.reply] : const <String>[]);

        if (replyTexts.isEmpty) {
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
              senderName: bot?.name ?? 'Dice!Next',
              text: replyTexts[i],
              timeLabel: _nowLabel(),
            ));
          }
        }
      }
    } catch (e) {
      outgoing.delivery = _ChatDelivery.failed;
      outgoing.error = e is CoreUnreachableException ? e.message : e.toString();
      if (e is CoreUnreachableException && mounted && app.coreUrl == coreUrl) {
        app.markCoreDisconnected();
      }
    } finally {
      _session._pendingSend.value = null;
      pendingSend.complete();
      if (mounted && _account == chatAccount && _isRoomOpen(room.id)) {
        _scrollToBottom();
        if (_splitLayout) _composerFocus.requestFocus();
      }
    }
  }

  String _encodeComposerFaces(String text) {
    final faces = QqFace.loadedCatalog;
    if (faces == null || !text.contains('[CQ:')) return text;
    return text.replaceAllMapped(RegExp(r'\[CQ:s?face,id=(\d+)\]'), (match) {
      final face = faces[int.tryParse(match[1]!)];
      if (face == null) return match[0]!;
      return _composerCtrl.register(ChatComposerMedia(
        code: match[0]!, preview: (_) => QqFaceImage(face, size: 24),
      ));
    });
  }

  void _insertAtCursor(String snippet, {bool requestFocus = true}) {
    snippet = _encodeComposerFaces(snippet);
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
    if (requestFocus) _composerFocus.requestFocus();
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

  void _attachImage(_ChatRoom room, ChatAttachment image) => _attachImages(room, [image]);

  void _attachImages(_ChatRoom room, List<ChatAttachment> images, {bool requestFocus = true}) {
    if (_selectedRoomId != room.id || !_canSendImages(room)) return;
    if (_draftPhotoCount + images.length > _photoLimit(room)) {
      _showPhotoLimit(room);
      return;
    }
    _insertAtCursor(images.map((image) => _composerCtrl.register(ChatComposerMedia(
      attachment: image, preview: (_) => _composerImage(image),
    ))).join(), requestFocus: requestFocus);
  }

  static Widget _composerImage(ChatAttachment image) => Builder(builder: (context) {
    const maxWidth = 160.0;
    const maxHeight = 96.0;
    final viewport = context.watch<_ComposerViewport?>();
    final textHeight = MediaQuery.textScalerOf(context).scale(_composerFontSize) *
        _composerLineHeight;
    final height = viewport == null
        ? maxHeight
        : (viewport.height - textHeight).clamp(0.0, maxHeight);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 3),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: height),
        child: Image(
          image: ResizeImage(
            MemoryImage(image.bytes),
            width: (maxWidth * 2).round(),
            height: (maxHeight * 2).round(),
            policy: ResizeImagePolicy.fit,
          ),
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const Icon(LucideIcons.imageOff, size: 18),
        ),
      ),
    );
  });

  String _composerPlainText(String text) => ChatComposerDraft(
    TextEditingValue(text: text), _composerCtrl.draft.media,
  ).plainText(context.tr('app_native.chat.preview_image'));

  void _copyComposerSelection({required bool cut}) {
    final value = _composerCtrl.value;
    final selection = value.selection;
    if (!selection.isValid || selection.isCollapsed) return;
    unawaited(Clipboard.setData(ClipboardData(
      text: _composerPlainText(selection.textInside(value.text)),
    )));
    if (cut) _insertAtCursor('');
  }

  Future<void> _pasteComposer(_ChatRoom room) async {
    final account = _account;
    final value = _composerCtrl.value;
    try {
      final image = _canSendImages(room) ? await readClipboardImage() : null;
      final text = image == null ? (await Clipboard.getData(Clipboard.kTextPlain))?.text : null;
      if (text != null && (text.contains('[CQ:face,') || text.contains('[CQ:sface,'))) {
        await QqFace.catalog;
      }
      if (!mounted || _account != account || _selectedRoomId != room.id ||
          _composerCtrl.value != value) {
        return;
      }
      if (image != null) {
        _attachImage(room, image);
      } else if (text != null && text.isNotEmpty) {
        _insertAtCursor(text);
      }
    } on MissingPluginException {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (mounted && _account == account && _selectedRoomId == room.id &&
          _composerCtrl.value == value && data?.text != null) {
        _insertAtCursor(data!.text!);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.tr('common.operation_fail')} · $error')),
        );
      }
    }
  }

  Widget _composerContextMenu(_ChatRoom room, EditableTextState editor) {
    final menuContext = editor.context;
    final tokens = AppTokens.of(menuContext);
    final value = _composerCtrl.value;
    final selected = value.selection.isValid && !value.selection.isCollapsed;
    final anchor = editor.contextMenuAnchors.primaryAnchor;
    String label(String key) => context.tr('app_native.chat.$key');
    Widget action(IconData icon, String label, VoidCallback? callback, {bool submenu = false}) =>
      InkWell(
        borderRadius: BorderRadius.circular(tokens.r(6)),
        onTap: callback == null ? null : () {
          editor.hideToolbar();
          callback();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          child: Row(children: [
            Icon(icon, size: 15, color: callback == null ? tokens.mutedForeground : tokens.foreground),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: TextStyle(
              color: callback == null ? tokens.mutedForeground : tokens.foreground,
              fontSize: 13,
            ))),
            if (submenu) const Icon(LucideIcons.chevronRight, size: 14),
          ]),
        ),
      );
    return CustomSingleChildLayout(
      delegate: DesktopTextSelectionToolbarLayoutDelegate(anchor: anchor),
      child: Material(
        color: tokens.card,
        elevation: 9,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.r(9)),
          side: BorderSide(color: tokens.hairline),
        ),
        child: SizedBox(
          width: 174,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              action(LucideIcons.scissors, label('cut'), selected
                  ? () => _copyComposerSelection(cut: true) : null),
              action(LucideIcons.copy, context.tr('common.copy'), selected
                  ? () => _copyComposerSelection(cut: false) : null),
              action(LucideIcons.clipboardPaste, label('paste'), () => _pasteComposer(room)),
              action(LucideIcons.save, label('save_as'), value.text.isEmpty
                  ? null
                  : () => saveDownloadedBytes(context, filename: 'draft.txt', bytes: utf8.encode(
                      _composerPlainText(selected ? value.selection.textInside(value.text) : value.text)))),
              action(LucideIcons.circleCheck, label('select_all'), value.text.isEmpty
                  ? null : () => editor.selectAll(SelectionChangedCause.toolbar)),
              action(LucideIcons.settings2, label('slash_action'),
                () => _openComposerSlashOptions(anchor + const Offset(166, 105)), submenu: true),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _openComposerSlashOptions(Offset anchor) async {
    final choice = await showStudioPopoverMenu<String>(
      context: context,
      anchorPosition: anchor,
      width: 155,
      entries: [
        for (final (value, label, icon) in [
          ('commands', 'slash_commands', LucideIcons.terminal),
          ('emoji', 'slash_emoji', LucideIcons.smile),
        ])
          StudioPopoverItem(
            value: value,
            label: context.tr('app_native.chat.$label'),
            icon: icon,
            selected: _session._slashAction == value,
          ),
      ],
    );
    if (choice != null && mounted) {
      _session._slashAction = choice;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('chat.slashAction', choice);
    }
  }

  void _onComposerChanged(_ChatRoom room, String value) {
    final slash = value.startsWith('/');
    if (_showSlashCommands != slash && _session._slashAction == 'commands') {
      setState(() => _showSlashCommands = slash);
    }
    if (value == '/' && _session._slashAction == 'emoji') {
      _composerCtrl.clear();
      if (_splitLayout) {
        unawaited(_openEmojiPicker(room));
      } else {
        _setMobilePanel(_MobileComposerPanel.emoji);
      }
    }
  }

  bool _nativeQqFaces(_ChatRoom room) =>
      room.platform == 'onebot_v11' || room.platform == 'milky';

  ChatEmojiPicker _emojiPicker(
    _ChatRoom room, {
    required ValueChanged<Object> onSelect,
    required VoidCallback onClose,
    Offset? position,
    double? height,
  }) {
    final facesAsImages = room.platform == 'qq_official' && _canSendImages(room);
    return ChatEmojiPicker(
      qq: _nativeQqFaces(room) || facesAsImages,
      unicode: _composerEmojis,
      recent: _recentQqFaces,
      allowImages: _canSendImages(room),
      facesAsImages: facesAsImages,
      initialPosition: position,
      embeddedHeight: height,
      onSelect: onSelect,
      onClose: onClose,
    );
  }

  Future<void> _openEmojiPicker(_ChatRoom room, {Offset? position}) async {
    final account = _account;
    final chosen = await showGeneralDialog<Object>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: position == null ? Colors.black38 : Colors.transparent,
      transitionDuration: const Duration(milliseconds: 130),
      pageBuilder: (context, _, _) => _emojiPicker(
        room,
        position: position,
        onSelect: (value) => Navigator.of(context).pop(value),
        onClose: () => Navigator.of(context).pop(),
      ),
    );
    if (!mounted || _account != account || _selectedRoomId != room.id ||
        chosen == null) {
      return;
    }
    await _insertEmoji(room, chosen, requestFocus: true);
  }

  Future<void> _insertEmoji(_ChatRoom room, Object chosen, {
    required bool requestFocus,
  }) async {
    if (_sending) return;
    switch (chosen) {
      case final QqFace face:
        if (_nativeQqFaces(room)) {
          _insertAtCursor(_composerCtrl.register(ChatComposerMedia(
            code: face.code,
            preview: (_) => QqFaceImage(face, size: 24),
          )), requestFocus: requestFocus);
        } else {
          if (_loadingQqFace || !_canSendImages(room)) return;
          if (_draftPhotoCount >= _photoLimit(room)) {
            _showPhotoLimit(room);
            return;
          }
          final account = _account;
          setState(() => _loadingQqFace = true);
          try {
            final bytes = await QqFaceImageProvider(face.url).loadPng();
            if (!mounted || _account != account || !_isRoomOpen(room.id) ||
                _sending) {
              return;
            }
            if (_draftPhotoCount >= _photoLimit(room)) {
              _showPhotoLimit(room);
              return;
            }
            _insertAtCursor(_composerCtrl.register(ChatComposerMedia(
              attachment: (bytes: bytes, extension: 'png'),
              preview: (_) => QqFaceImage(face, size: 24),
            )), requestFocus: requestFocus);
          } catch (error) {
            if (mounted && _account == account && _isRoomOpen(room.id)) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(context.tr('common.operation_fail'))),
              );
            }
            return;
          } finally {
            if (mounted) setState(() => _loadingQqFace = false);
          }
        }
        final recent = [face.id, ..._recentQqFaces.where((id) => id != face.id)]
            .take(20).toList();
        setState(() => _recentQqFaces = recent);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList('chat.recentQqFaces', recent.map((id) => '$id').toList());
      case final String unicode:
        _insertAtCursor(unicode, requestFocus: requestFocus);
      case final ChatAttachment image:
        _attachImages(room, [image], requestFocus: requestFocus);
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

  Future<void> _pickComposerImage(_ChatRoom room) async {
    if (!_canSendImages(room)) return;
    final account = _account;
    try {
      final image = await pickChatImage(context.tr('app_native.ui.chat.s072'));
      if (image != null && mounted && _account == account) {
        _attachImage(room, image);
      }
    } catch (error) {
      if (!mounted || _account != account || _selectedRoomId != room.id) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${context.tr('common.operation_fail')} · $error')),
      );
    }
  }

  Future<void> _pickMobilePhotos(_ChatRoom room, {bool camera = false}) async {
    if (_pickingMobilePhotos || !_canSendImages(room) || _sending) return;
    final remaining = _photoLimit(room) - _draftPhotoCount;
    if (remaining <= 0) {
      _showPhotoLimit(room);
      return;
    }
    final account = _account;
    _setMobilePanel(null);
    _composerFocus.unfocus();
    _pickingMobilePhotos = true;
    try {
      final images = await pickChatImages(context.tr('app_native.chat.mobile_photos'),
        camera: camera, limit: remaining,
      );
      if (images.isNotEmpty && mounted && _account == account && _isRoomOpen(room.id)) {
        _attachImages(room, images, requestFocus: false);
      }
    } catch (error) {
      if (mounted && _account == account && _isRoomOpen(room.id)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.tr('common.operation_fail')} · $error')),
        );
      }
    } finally {
      _pickingMobilePhotos = false;
    }
  }

  String _botSwitcherLabel(BotAdapter bot) {
    final nickname = bot.loginName?.trim() ?? '';
    final adapterName = bot.name;
    return nickname.isEmpty ? adapterName : '$nickname ($adapterName)';
  }

  void _activateBot(BotAdapter? bot) {
    _session._activeBotId = bot?.id;
    _session._botSelected = true;
    if (bot != null) _session._simPlatform = bot.chatPlatform;
    _composerCtrl.restore(_savedDraft);
    _cmdHistoryIdx = -1;
    _resetRoomDetails();
    _seedPlaygroundMessages(AppLocalizations.of(context));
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
          leading: const SizedBox.square(
            dimension: 22,
            child: Center(child: DiceNextLogo(size: 18)),
          ),
          label: l10n.t('app.chat_bot_default'),
          selected: _activeBotId == null,
        ),
        for (final bot in _adapters)
          StudioPopoverItem<String>(
            value: 'bot:${bot.id}',
            leading: AdapterAvatar(adapter: bot, size: 22),
            label: _botSwitcherLabel(bot),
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
        if (_account._favorites.isNotEmpty)
          StudioPopoverItem<String>(
            value: 'nav:favorites',
            icon: LucideIcons.bookmark,
            label: l10n.t('app_native.chat.show_favorites'),
          ),
      ],
    );

    if (chosen == null || !mounted) return;
    if (chosen.startsWith('bot:')) {
      final id = chosen.substring(4);
      final bot = _adapters.where((a) => a.id == id).firstOrNull;
      if (bot == null && id != '__default__') return;
      if (_session._botSelected && _activeBotId == bot?.id) return;
      setState(() => _activateBot(bot));
      _shell?.notifyBackStateChanged();
      await _restoreAccountRoom();
    } else if (chosen == 'nav:/adapters') {
      StudioShellScope.navigate(context, '/adapters');
    } else if (chosen == 'nav:favorites') {
      await _showMessageFavorites();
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
    final payload = {
      ..._roomAccountScope(room),
      ...patch,
    };
    try {
      await app.api.putJson(
        '/api/groups/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.groupId!)}',
        body: payload,
      );
      if (!mounted) return;
      setState(() {
        if (patch['remark'] case final String remark) {
          _session._groupRemarks[room.id] = remark.trim();
        }
        if (_selectedRoomId == room.id) {
          _roomDetail = {...room.rawData, ...?_roomDetail, ...patch};
        }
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
    final hasWallpaper = context.select<AppState, bool>(
      (app) => app.personalization.hasWallpaper,
    );

    final layout = LayoutBuilder(
      builder: (context, constraints) {
        final isSplit = constraints.maxWidth >= 780;
        _splitLayout = isSplit;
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
                _mobilePanel == null &&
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
                  _account._mobileInRoom = false;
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
              child: _buildConversationListPane(
                l10n,
                tokens,
                isSplit: true,
                showWallpaper: hasWallpaper,
              ),
            ),
            VerticalDivider(width: 1, color: tokens.hairline),
            Expanded(
              child: room == null
                  ? Container(
                      color: hasWallpaper
                          ? Colors.transparent
                          : (isDark ? tokens.rail : const Color(0xFFF4F5F7)),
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
                                      showWallpaper: hasWallpaper,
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
    return PageStorage(
      key: ObjectKey(_account),
      bucket: _account._scrollPositions,
      child: layout,
    );
  }

  Widget _buildConversationListPane(
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isSplit,
    bool showWallpaper = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final active = _activeBot;
    final rooms = _visibleRooms();
    final searchFill = StudioSurface.fill(
      context, isDark ? tokens.surface : const Color(0xFFF2F3F5));

    return Container(
      color: showWallpaper
          ? Colors.transparent
          : (isSplit ? tokens.card : StudioSurface.page(context, tokens.background)),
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
                    borderRadius: BorderRadius.circular(tokens.r(8)),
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
                            if (active != null)
                              AdapterAvatar(adapter: active, size: 30)
                            else
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: searchFill,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: tokens.hairline),
                                ),
                                alignment: Alignment.center,
                                child: const DiceNextLogo(size: 18),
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
                                    color: isSplit ? tokens.card : StudioSurface.page(context, tokens.background),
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
                            active == null
                                ? l10n.t('app.chat_bot_default')
                                : _botSwitcherLabel(active),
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
                SizedBox(
                  height: studioControlHeight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: searchFill,
                      borderRadius: BorderRadius.circular(tokens.r(6)),
                    ),
                    child: Row(
                      key: const ValueKey('chat-conversation-search-bar'),
                      children: [
                        const SizedBox(width: 8),
                        Icon(
                          LucideIcons.search,
                          size: 14,
                          color: tokens.mutedForeground,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            key: const ValueKey('chat-conversation-search'),
                            controller: _searchCtrl,
                            textAlignVertical: TextAlignVertical.center,
                            strutStyle: const StrutStyle(
                              fontSize: 13,
                              height: 1.2,
                              forceStrutHeight: true,
                            ),
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.2,
                              color: tokens.foreground,
                            ),
                            decoration: InputDecoration(
                              isCollapsed: true,
                              hintText: l10n.t(
                                'app_native.chat.search_conversations',
                              ),
                              hintStyle: TextStyle(
                                fontSize: 13,
                                height: 1.2,
                                color: tokens.mutedForeground,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding: EdgeInsets.zero,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                StudioSegmentedControl<String>(
                  key: const ValueKey('chat-conversation-filters'),
                  value: _filterTab,
                  segmentPadding: 8,
                  options: [
                    V2SelectOption(
                      value: 'active',
                      label: l10n.t('app_native.chat.tab_active'),
                    ),
                    V2SelectOption(
                      value: 'all',
                      label: l10n.t('app.chat_all'),
                    ),
                    V2SelectOption(
                      value: 'groups',
                      label: l10n.t('app.chat_groups'),
                    ),
                    V2SelectOption(
                      value: 'private',
                      label: l10n.t('app.chat_private'),
                    ),
                    V2SelectOption(
                      value: 'playground',
                      label: l10n.t('app.chat_playground'),
                    ),
                  ],
                  onChanged: (filter) =>
                      setState(() => _session._filterTab = filter),
                ),
              ],
            ),
          ),

          // Conversation list (circular 42px avatars + QQ NT soft gray selection)
          Expanded(
            child: _filterTab != 'playground' &&
                    _loadingRoster &&
                    _groupRooms.isEmpty &&
                    _playerRooms.isEmpty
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
                    key: const PageStorageKey<String>('chat-conversations'),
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
                          displayName: _roomDisplayName(room),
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
    final canvasBg = !isSplit ? StudioSurface.page(context, tokens.background) : isDark ? tokens.rail : const Color(0xFFF4F5F7);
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
                    _account._mobileInRoom = false;
                    _showRoomSettings = false;
                  });
                }
              },
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text.rich(
              TextSpan(
                text: _roomDisplayName(room),
                children: [
                  if (_groupRemark(room).isNotEmpty &&
                      _groupRemark(room) != room.title)
                    TextSpan(
                      text: ' (${room.title})',
                      style: TextStyle(
                        color: tokens.mutedForeground,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                ],
              ),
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
            if (room.platform == 'onebot_v11' || room.platform == 'milky') ...[
              const SizedBox(width: 2),
              _ChatHeaderActionButton(
                icon: LucideIcons.cloudDownload,
                tooltip:
                    context.tr('app_native.platform_ext.fetch_platform_history'),
                onPressed: () => _requestPlatformGroupHistory(room),
              ),
            ],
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

  Widget _buildMessageTimeline(
    _ChatRoom room,
    List<_ChatBubble> messages,
    IndexedWidgetBuilder buildMessage,
  ) {
    final center = _account._timelineCenters[room.id];
    final index = center == null ? -1 : messages.indexWhere((msg) => msg.id == center);
    final count = messages.length;
    final keys = <Key>[
      for (final msg in messages) ValueKey(('message', msg.id)),
    ];
    final indices = {for (final (index, key) in keys.indexed) key: index};
    Widget row(BuildContext context, int index) => KeyedSubtree(
          key: keys[index],
          child: buildMessage(context, index),
        );

    if (index < 0) {
      return ListView.builder(
        key: PageStorageKey<String>('chat-messages:latest:${room.id}'),
        controller: _msgScrollCtrl,
        reverse: true,
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        itemCount: count,
        findChildIndexCallback: (key) {
          final i = indices[key];
          return i == null ? null : count - 1 - i;
        },
        itemBuilder: (context, offset) => row(context, count - 1 - offset),
      );
    }

    // The first row after the center is the target even when it hasn't been laid out yet.
    const target = ValueKey('chat-quoted-message');
    return CustomScrollView(
      key: PageStorageKey(('chat-messages', room.id, center)),
      controller: _msgScrollCtrl,
      center: target,
      anchor: index > 0 ? 0.32 : 0,
      physics: const ClampingScrollPhysics(),
      slivers: [
        if (index > 0)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            sliver: SliverList.builder(
              itemCount: index,
              findChildIndexCallback: (key) {
                final i = indices[key];
                return i != null && i < index ? index - i - 1 : null;
              },
              itemBuilder: (context, offset) => row(context, index - offset - 1),
            ),
          ),
        SliverPadding(
          key: target,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          sliver: SliverList.builder(
            itemCount: count - index,
            findChildIndexCallback: (key) {
              final i = indices[key];
              return i != null && i >= index ? i - index : null;
            },
            itemBuilder: (context, offset) => row(context, index + offset),
          ),
        ),
      ],
    );
  }

  Widget _buildChatRoomMessagesAndComposer(
    _ChatRoom room,
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isSplit,
    bool showWallpaper = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canvasBg = showWallpaper
        ? Colors.transparent
        : StudioSurface.page(
            context, isDark ? tokens.rail : const Color(0xFFF4F5F7));
    final history = _messagesByRoom[room.id] ?? const <_ChatBubble>[];
    final outgoingMessages = <_ChatBubble>[
      for (final outgoing in _account._outgoing[room.id] ?? const [])
        outgoing.bubble(),
    ];
    final timeline = outgoingMessages.isEmpty
        ? history
        : _isLiveRoom(room)
            ? _mergeHistory(history, outgoingMessages)
            : [...history, ...outgoingMessages];
    final messages = timeline
        .where((msg) => !_account._hiddenMessages.contains(_messageKey(room, msg)))
        .toList();
    final selection = messages.where((msg) => _selectedMessageKeys.contains(_messageKey(room, msg))).toList();
    final isSim =
        room.kind == _RoomKind.simGroup || room.kind == _RoomKind.simPrivate;
    final reply = _account._replies[room.id];
    final historyFailed = _account._historyErrors.contains(room.id);
    final quotes = {
      for (final entry in (_account._quotePreviewsByRoom[room.id] ?? const <String, _ChatBubble>{}).entries)
        if (!_account._hiddenMessages.contains(_messageKey(room, entry.value))) entry.key: entry.value,
      for (final message in messages)
        if (message.platformMessageId.isNotEmpty) message.platformMessageId: message,
    };
    final memberNames = {
      for (final member in _groupMembers) _memberId(member): _memberDisplayName(member),
      for (final message in messages)
        if (message.senderId.isNotEmpty && message.senderName.isNotEmpty)
          message.senderId: message.senderName,
    };

    return Container(
      color: canvasBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [

          // QQ NT message canvas (centered timestamps + circular avatars on both left & right)
          Expanded(
            child: _account._historyRequests.containsKey(room.id) && messages.isEmpty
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
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                l10n.t(historyFailed
                                    ? 'app_native.chat.history_load_failed'
                                    : 'app.chat_no_messages'),
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
                              ),
                              if (historyFailed)
                                TextButton(
                                  onPressed: () => _loadRoomHistory(room),
                                  child: Text(l10n.t('common.retry')),
                                ),
                            ],
                          ),
                        ),
                      )
                    : _buildMessageTimeline(room, messages, (ctx, i) {
                          final msg = messages[i];
                          final outgoing = msg.outgoing;
                          final reference = splitChatReply(msg.text);
                          final original = outgoing?.reply ?? quotes[reference?.id];
                          final showTime = i == 0 ||
                              (msg.timeLabel.isNotEmpty &&
                                  messages[i - 1].timeLabel != msg.timeLabel);
                          return _MessageBubbleWidget(
                            msg: msg,
                            room: room,
                            showTime: showTime,
                            botAvatarUrl: _botAvatarUrl(room.platform),
                            recalled: _messageRecalled(room, msg),
                            selected: selection.contains(msg),
                            highlighted: _highlightedMessage == (_account, room.id, msg.id),
                            body: reference?.body ?? msg.text,
                            quote: reference == null ? null : _QuotePreview(
                              author: original?.senderName ?? l10n.t('app_native.chat.quote_original'),
                              summary: original == null
                                  ? l10n.t('app_native.chat.quote_load_original')
                                  : _quoteSummary(room, original),
                              foreground: msg.fromSelf ? tokens.primaryForeground : tokens.foreground,
                              originalText: original == null || original.recalled ? null
                                  : splitChatReply(original.text)?.body ?? original.text,
                              mentionName: (id) => memberNames[id],
                              onTap: () => _jumpToQuotedMessage(room, reference.id),
                            ),
                            onMenu: (position) => _openMessageMenu(room, msg, position),
                            onImageMenu: (source, position) =>
                                _openMessageMenu(room, msg, position, imageSource: source),
                            mentionName: (id) => memberNames[id],
                            onRetry: outgoing?.delivery == _ChatDelivery.failed && !_sending
                                ? () => _deliverChatMessage(room, outgoing!)
                                : null,
                            onSelect: selection.isEmpty ? null : () => _toggleMessageSelection(_messageKey(room, msg)),
                          );
                        }),
          ),

          if (selection.isNotEmpty)
            Material(
              color: isSplit ? tokens.card : StudioSurface.page(context, tokens.background),
              child: Row(
                children: [
                  IconButton(
                    tooltip: l10n.t('common.cancel'),
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => setState(_selectedMessageKeys.clear),
                  ),
                  Expanded(
                    child: Text(
                      l10n.t('app_native.chat.messages_selected', {
                        'count': '${selection.length}',
                      }),
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.t('common.copy'),
                    icon: const Icon(LucideIcons.copy),
                    onPressed: () => Clipboard.setData(
                      ClipboardData(
                        text: selection
                            .where((msg) => !_messageRecalled(room, msg))
                            .map((msg) => msg.text)
                            .join('\n'),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.t('app_native.chat.message_delete'),
                    icon: const Icon(LucideIcons.trash2),
                    onPressed: () async {
                      final account = _account;
                      final confirm = await _confirmDestructive(
                        title: l10n.t('app_native.chat.message_delete'),
                        message: l10n.t(
                          'app_native.chat.message_delete_confirm',
                        ),
                        confirmLabel: l10n.t('app_native.chat.message_delete'),
                      );
                      if (confirm && mounted && _account == account) {
                        await _hideMessages(room, selection);
                      }
                    },
                  ),
                ],
              ),
            ),

          if (reply != null)
            Material(
              color: isSplit ? tokens.card : StudioSurface.page(context, tokens.background),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 7, 14, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _QuotePreview(
                    author: reply.senderName,
                    summary: _quoteSummary(room, reply),
                    originalText: splitChatReply(reply.text)?.body ?? reply.text,
                    mentionName: (id) => memberNames[id],
                    foreground: tokens.foreground,
                    onTap: () => _jumpToQuotedMessage(room, reply.platformMessageId),
                    onDismiss: () => setState(() => _account._replies.remove(room.id)),
                  ),
                ),
              ),
            ),

          if (!isSplit)
            _buildMobileComposer(room, l10n, tokens, isSim: isSim)
          else ...[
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
                              Builder(builder: (anchorContext) => _ComposerToolButton(
                                icon: LucideIcons.smile,
                                tooltip: context.tr('app_native.ui.chat.s071'),
                                onPressed: _sending ? null : () {
                                  final anchor = anchorContext.findRenderObject() as RenderBox?;
                                  _openEmojiPicker(room, position: anchor?.localToGlobal(Offset.zero));
                                },
                              )),
                              _ComposerToolButton(
                                icon: LucideIcons.imagePlus,
                                tooltip: context.tr('app_native.ui.chat.s072'),
                                onPressed: _sending || !_canSendImages(room)
                                    ? null
                                    : () => _pickComposerImage(room),
                              ),
                              if (room.kind == _RoomKind.group ||
                                  room.kind == _RoomKind.simGroup)
                                _ComposerToolButton(
                                  icon: LucideIcons.atSign,
                                  tooltip: context.tr('app_native.ui.chat.s080'),
                                  onPressed: _sending
                                      ? null
                                      : () => _mentionEveryone(room, context.tr('app_native.ui.chat.s081')),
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
                                    () => _session._showQuickBar = !_showQuickBar,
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
                            _account._outgoing.remove(room.id);
                          });
                        },
                      ),
                    ],
                  ),
                  if ((isSim && _showQuickBar) || _showSlashCommands) ...[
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
                                : () {
                                  if (_showSlashCommands) {
                                    _composerCtrl.clear();
                                    _insertAtCursor(cmd);
                                    setState(() => _showSlashCommands = false);
                                  } else {
                                    _sendMessage(room, cmd);
                                  }
                                },
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  // Borderless transparent expanding multi-line editor
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                      child: LayoutBuilder(
                        builder: (context, constraints) => Provider.value(
                          value: _ComposerViewport(constraints.maxHeight),
                          child: _buildComposerEditor(room, l10n, tokens, isSim: isSim),
                        ),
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
        ],
      ),
    );
  }

  Widget _buildComposerEditor(_ChatRoom room, AppLocalizations l10n, AppTokens tokens, {
    required bool isSim,
    bool compact = false,
  }) => ClipRect(
    child: Focus(
      onKeyEvent: _handleComposerKey,
      child: Actions(
        actions: {
          CopySelectionTextIntent: CallbackAction<CopySelectionTextIntent>(onInvoke: (intent) {
            _copyComposerSelection(cut: intent.collapseSelection);
            return null;
          }),
          PasteTextIntent: CallbackAction<PasteTextIntent>(onInvoke: (_) {
            unawaited(_pasteComposer(room));
            return null;
          }),
        },
        child: TextField(
          key: ValueKey(room.id),
          controller: _composerCtrl,
          contextMenuBuilder: (_, editor) => _composerContextMenu(room, editor),
          onChanged: (value) => _onComposerChanged(room, value),
          focusNode: _composerFocus,
          expands: !compact,
          minLines: compact ? 1 : null,
          maxLines: compact ? 4 : null,
          textAlignVertical: compact ? TextAlignVertical.center : TextAlignVertical.top,
          textInputAction: TextInputAction.send,
          strutStyle: const StrutStyle(forceStrutHeight: false),
          style: TextStyle(
            fontSize: _composerFontSize, height: _composerLineHeight, color: tokens.foreground,
          ),
          decoration: InputDecoration(
            hintText: isSim ? l10n.t('playground.input_placeholder') : l10n.t('app.chat_real_send_hint'),
            isCollapsed: true,
            contentPadding: compact ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8) : EdgeInsets.zero,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
          onSubmitted: (value) => _sendMessage(room, value),
        ),
      ),
    ),
  );

  Widget _buildMobileComposer(_ChatRoom room, AppLocalizations l10n, AppTokens tokens, {
    required bool isSim,
  }) {
    final toolHeight = (MediaQuery.sizeOf(context).height * 0.30).clamp(120.0, 252.0);
    final photosEnabled = !_sending && _canSendImages(room);
    final group = room.kind == _RoomKind.group || room.kind == _RoomKind.simGroup;
    String label(String key) => l10n.t('app_native.chat.mobile_$key');
    String tool(String id) => l10n.t('app_native.ui.chat.$id');
    VoidCallback edit(VoidCallback action) => () {
      _setMobilePanel(null);
      action();
    };

    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return Material(
      color: StudioSurface.page(context, tokens.background),
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboardInset),
        child: SafeArea(
          top: false,
          bottom: keyboardInset == 0,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Divider(height: 1, color: tokens.hairline),
            if (_showSlashCommands)
              SizedBox(
                height: 32,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  scrollDirection: Axis.horizontal,
                  itemCount: _quickRollCommands.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, index) => _QuickDiceChip(
                    label: _quickRollCommands[index],
                    onTap: _sending ? null : () {
                      _composerCtrl.clear();
                      _insertAtCursor(_quickRollCommands[index]);
                      setState(() => _showSlashCommands = false);
                    },
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: StudioSurface.fill(context, tokens.muted), borderRadius: BorderRadius.circular(tokens.r(12))),
                      child: Provider.value(
                        value: const _ComposerViewport(80),
                        child: _buildComposerEditor(room, l10n, tokens, isSim: isSim, compact: true),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    key: const ValueKey('chat-mobile-emoji'),
                    tooltip: tool('s071'),
                    isSelected: _mobilePanel == _MobileComposerPanel.emoji,
                    icon: const Icon(LucideIcons.smile, size: 23),
                    onPressed: _sending ? null : () => _toggleMobilePanel(_MobileComposerPanel.emoji),
                  ),
                  IconButton(
                    key: const ValueKey('chat-mobile-more'),
                    tooltip: _mobilePanel == _MobileComposerPanel.tools
                        ? l10n.t('common.close') : label('tools'),
                    icon: Icon(_mobilePanel == _MobileComposerPanel.tools
                        ? LucideIcons.circleX : LucideIcons.circlePlus, size: 23),
                    onPressed: _sending ? null : () => _toggleMobilePanel(_MobileComposerPanel.tools),
                  ),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _composerCtrl,
                    builder: (_, value, _) => value.text.trim().isEmpty
                        ? const SizedBox.shrink()
                        : V2Button(
                            size: V2ButtonSize.md,
                            label: l10n.t('playground.send'),
                            onPressed: _sending || _loadingQqFace ? null : () => _sendMessage(room, value.text),
                          ),
                  ),
                ],
              ),
            ),
            if (_mobilePanel == _MobileComposerPanel.emoji)
              _emojiPicker(
                room,
                height: toolHeight,
                onSelect: (value) => _insertEmoji(room, value, requestFocus: false),
                onClose: () => _setMobilePanel(null),
              ),
            if (_mobilePanel == _MobileComposerPanel.tools)
              ChatMobileTools(
                height: toolHeight,
                pages: [
                  [
                    if (photosEnabled)
                      (LucideIcons.image, label('photos'), () => _pickMobilePhotos(room)),
                    if (photosEnabled && AndroidBridge.isAndroid)
                      (LucideIcons.camera, label('camera'), () => _pickMobilePhotos(room, camera: true)),
                    if (group && (_nativeQqFaces(room) || room.platform == 'qq_official'))
                      (LucideIcons.atSign, tool('s080'), edit(() => _mentionEveryone(room, '[CQ:at,qq=all] '))),
                    (LucideIcons.braces, tool('s082'), edit(_openVariablePicker)),
                    (LucideIcons.dices, tool('s093'), edit(() {
                      _composerFocus.requestFocus();
                      setState(() => _showSlashCommands = true);
                    })),
                  ],
                  [
                    (LucideIcons.bold, tool('s083'), edit(() => _wrapSelection('**', '**', tool('s084')))),
                    (LucideIcons.italic, tool('s085'), edit(() => _wrapSelection('*', '*', tool('s086')))),
                    (LucideIcons.strikethrough, tool('s087'), edit(() => _wrapSelection('~~', '~~', tool('s088')))),
                    (LucideIcons.code, tool('s089'), edit(() => _wrapSelection('`', '`', 'code'))),
                    (LucideIcons.link2, tool('s091'), edit(() => _wrapSelection('[', '](https://)', tool('s092')))),
                  ],
                ],
              ),
          ],
        ),
        ),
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
                height: studioControlHeight,
                decoration: BoxDecoration(
                  color: isDark ? tokens.surface : const Color(0xFFF2F3F5),
                  borderRadius: BorderRadius.circular(tokens.r(7)),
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
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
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
        'official' => context.tr('qq_group.title'),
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
      child: StudioCanvas(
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
                    borderRadius: BorderRadius.circular(tokens.r(10)),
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
                  fontSize: 12,
                  options: [
                    for (final (code, label) in _simPlatforms)
                      V2SelectOption(
                        value: code,
                        label: label,
                        leading: PlatformSvgIcon(platform: code, size: 14),
                      ),
                  ],
                  onChanged: (v) => setState(() => _session._simPlatform = v),
                ),
              ),
              StudioGroupedRow(
                title: l10n.t('playground.reply_lang'),
                trailing: V2Select<String>(
                  value: _replyLang,
                  width: 148,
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
                  onChanged: (v) => setState(() => _session._replyLang = v),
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
                              borderRadius: BorderRadius.circular(tokens.r(10)),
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
                                        borderRadius: BorderRadius.circular(tokens.r(11)),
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
              if (room.platform == 'qq_official' && _activeBot?.type == 'qq_official' && room.groupId != null)
                StudioGroupedRow(
                  title: context.tr('qq_group.title'),
                  value: context.tr('qq_group.announces'),
                  showChevron: true,
                  onTap: () => _openRoomSettingsSubPage('official'),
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
                    await _updateGroupSetting(room, {'card': next});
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
                onTap: () => setState(() {
                  _messagesByRoom[room.id] = [];
                  _account._outgoing.remove(room.id);
                }),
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
          _account._selectedRoomId = null;
          _account._lastSelectedRoom = null;
          _account._mobileInRoom = false;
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
                        borderRadius: BorderRadius.circular(tokens.r(5)),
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
                borderRadius: BorderRadius.circular(tokens.r(6)),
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
      case 'official':
        final bot = _activeBot;
        if (bot == null || bot.type != 'qq_official' || room.groupId == null) {
          return const SizedBox.shrink();
        }
        return QQGroupView(
          key: ValueKey((room.id, bot.id)),
          group: room.groupId!,
          accounts: [{'adapterId': bot.id, 'endpointId': _outboundEndpoint(room, bot)}],
          padding: 14,
        );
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
        final welcomeMsg = (d['welcome'] ?? d['welcome_msg'] ?? '').toString();
        final delay = '${d['welcome_delay'] ?? ''}';
        final cooldown = '${d['welcome_cooldown'] ?? ''}';
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
          children: [
            StudioGroupedSection(
              title: context.tr('app_native.ui.chat.s151'),
              footer: context.tr('app_native.ui.chat.s152'),
              children: [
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
                          key: 'welcome',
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
                        {'welcome': vals['welcome'] ?? ''},
                      );
                    }
                  },
                ),
                StudioGroupedRow(
                  title: context.tr('app_native.ui.chat.s158'),
                  value: '${delay.isEmpty ? '0' : delay}s / ${cooldown.isEmpty ? '0' : cooldown}s',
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
                        'welcome_delay': (vals['welcome_delay'] ?? '').trim(),
                        'welcome_cooldown': (vals['welcome_cooldown'] ?? '').trim(),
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
        final locales = [
          ('', context.tr('app_native.ui.chat.s162')),
          ('zh-Hans', context.tr('language.zh-Hans')),
          ('zh-Hant', context.tr('language.zh-Hant')),
          ('en', 'English'),
          ('ja', context.tr('language.ja')),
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
                  title: context.tr('app_native.ui.chat.s168'),
                  showChevron: true,
                  onTap: () async {
                    final gid = room.groupId;
                    if (gid == null) return;
                    final api = context.read<AppState>().api;
                    final adapterId = _roomAccountScope(room)['adapterId']?.toString() ?? '';
                    try {
                      final res = await Future.wait<dynamic>([
                        api.getJson('/api/personas').catchError((_) => const []),
                        api
                            .getJson(
                              '/api/personas/active?groupId=${Uri.encodeQueryComponent(gid)}&platform=${Uri.encodeQueryComponent(room.platform)}'
                              '${adapterId.isNotEmpty ? '&adapterId=${Uri.encodeQueryComponent(adapterId)}' : ''}',
                            )
                            .catchError((_) => const {}),
                      ]);
                      if (!mounted) return;
                      final rawList = res[0];
                      final personas = rawList is List
                          ? rawList.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
                          : (rawList is Map && rawList['items'] is List
                              ? (rawList['items'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
                              : const <Map<String, dynamic>>[]);
                      final activeMap = res[1] is Map ? res[1] as Map : const {};
                      final activeId = (activeMap['activeId'] as num?)?.toInt() ?? 0;
                      final hasOverride = activeMap['hasGroupOverride'] == true;
                      final chosen = await showStudioPopoverMenu<int>(
                        context: context,
                        minWidth: 220,
                        entries: [
                          StudioPopoverItem<int>(
                            value: -1,
                            label: context.tr('groups.persona_source_global'),
                            selected: !hasOverride,
                          ),
                          const StudioPopoverDivider<int>(),
                          StudioPopoverItem<int>(
                            value: 0,
                            label: context.tr('persona.default_name'),
                            selected: hasOverride && activeId == 0,
                          ),
                          for (final p in personas)
                            if ((p['id'] as num?) != null)
                              StudioPopoverItem<int>(
                                value: (p['id'] as num).toInt(),
                                label: '${p['name'] ?? '#${p['id']}'}',
                                selected: hasOverride && activeId == (p['id'] as num).toInt(),
                              ),
                        ],
                      );
                      if (chosen == null || !mounted) return;
                      if (chosen == -1) {
                        await api.deleteJson(
                          '/api/personas/active?groupId=${Uri.encodeQueryComponent(gid)}&platform=${Uri.encodeQueryComponent(room.platform)}'
                          '${adapterId.isNotEmpty ? '&adapterId=${Uri.encodeQueryComponent(adapterId)}' : ''}',
                        );
                      } else {
                        await api.postJson(
                          '/api/personas/$chosen/activate',
                          body: {'groupId': gid, 'platform': room.platform},
                        );
                      }
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(context.tr('common.save_success'))),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('$e')),
                        );
                      }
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
          borderRadius: BorderRadius.circular(tokens.r(5)),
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
          borderRadius: BorderRadius.circular(tokens.r(5)),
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
    final hoverBg = StudioSurface.hover(
        context, isDark ? tokens.surface : const Color(0xFFF2F3F5));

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
            borderRadius: BorderRadius.circular(tokens.r(7)),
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
                    borderRadius: BorderRadius.circular(tokens.r(4)),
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
                    borderRadius: BorderRadius.circular(tokens.r(4)),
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
    required this.displayName,
    required this.preview,
    required this.timeLabel,
    required this.selected,
    required this.onTap,
    this.pinned = false,
    this.unread = 0,
    this.onMenu,
  });

  final _ChatRoom room;
  final String displayName;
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
                              widget.displayName,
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

typedef _ForwardChoice = ({List<_ChatRoom> targets, String note});

class _ForwardMessageDialog extends StatefulWidget {
  const _ForwardMessageDialog({required this.targets, required this.message});

  final List<_ChatRoom> targets;
  final _ChatBubble message;

  @override
  State<_ForwardMessageDialog> createState() => _ForwardMessageDialogState();
}

class _ForwardMessageDialogState extends State<_ForwardMessageDialog> {
  final _selected = <_ChatRoom>{};
  final _note = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final targets = widget.targets.where((room) => _search.isEmpty ||
        room.title.toLowerCase().contains(_search) || room.subtitle.toLowerCase().contains(_search)).toList();
    final recipients = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            decoration: InputDecoration(
              hintText: context.tr('common.search'),
              prefixIcon: const Icon(LucideIcons.search, size: 16),
            ),
            onChanged: (value) => setState(() => _search = value.trim().toLowerCase()),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.builder(
              itemCount: targets.length,
              itemBuilder: (context, index) {
                final room = targets[index];
                final selected = _selected.contains(room);
                return ListTile(
                  dense: true,
                  selected: selected,
                  leading: _CircularRoomAvatar(room: room, size: 32),
                  title: Text(room.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Icon(selected ? LucideIcons.circleCheck : LucideIcons.circle,
                      size: 17, color: selected ? tokens.primary : tokens.mutedForeground),
                  onTap: () => setState(() {
                    if (!_selected.remove(room)) _selected.add(room);
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
    final confirmation = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.tr('app_native.chat.forward_count', {'count': '${_selected.length}'}),
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              children: [
                for (final room in _selected)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: _CircularRoomAvatar(room: room, size: 28),
                    title: Text(room.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(
                      tooltip: context.tr('app_native.chat.forward_remove'),
                      icon: const Icon(LucideIcons.x, size: 15),
                      onPressed: () => setState(() => _selected.remove(room)),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(color: tokens.surface, borderRadius: BorderRadius.circular(tokens.r(8))),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            constraints: const BoxConstraints(maxHeight: 100),
            child: SingleChildScrollView(
              child: ChatMessageContent(
                [if (widget.message.senderName.isNotEmpty) widget.message.senderName, widget.message.text].join('\n'),
                style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _note,
            minLines: 1,
            maxLines: 2,
            decoration: InputDecoration(isDense: true, hintText: context.tr('app_native.chat.forward_note')),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              V2Button(variant: V2ButtonVariant.ghost, label: context.tr('common.cancel'), onPressed: () => Navigator.of(context).pop()),
              const SizedBox(width: 8),
              V2Button(
                label: context.tr('app_native.chat.message_forward'),
                onPressed: _selected.isEmpty ? null : () => Navigator.of(context).pop<_ForwardChoice>(
                  (targets: _selected.toList(growable: false), note: _note.text.trim()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 650,
        height: 530,
        child: LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth < 500) {
            return Column(children: [Expanded(child: recipients), const Divider(height: 1), Expanded(flex: 2, child: confirmation)]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: recipients),
            VerticalDivider(width: 1, color: tokens.hairline),
            Expanded(flex: 2, child: confirmation),
          ]);
        }),
      ),
    );
  }
}

class _QuotePreview extends StatelessWidget {
  const _QuotePreview({
    required this.author,
    required this.summary,
    required this.foreground,
    required this.onTap,
    this.onDismiss,
    this.originalText,
    this.mentionName,
  });

  final String author;
  final String summary;
  final Color foreground;
  final VoidCallback onTap;
  final VoidCallback? onDismiss;
  final String? originalText;
  final String? Function(String)? mentionName;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: foreground.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(AppTokens.of(context).radiusLg),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Tooltip(
              message: context.tr('app_native.chat.quote_jump'),
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: foreground, fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                            if (originalText case final String text)
                              ChatMessageContent(
                                  text,
                                  compact: true,
                                  mentionName: mentionName,
                                  style: TextStyle(color: foreground.withValues(alpha: 0.82), fontSize: 12),
                              )
                            else if (summary.isNotEmpty)
                              Text(summary,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: foreground.withValues(alpha: 0.82), fontSize: 12),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(LucideIcons.arrowUpRight, color: foreground, size: 14),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              tooltip: context.tr('common.cancel'),
              iconSize: 14,
              padding: const EdgeInsets.all(8),
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              icon: Icon(LucideIcons.x, color: foreground),
              onPressed: onDismiss,
            ),
        ],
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
    this.recalled = false,
    this.selected = false,
    this.highlighted = false,
    required this.body,
    this.quote,
    required this.onMenu,
    this.onImageMenu,
    this.mentionName,
    this.onSelect,
    this.onRetry,
  });

  final _ChatBubble msg;
  final _ChatRoom room;
  final bool showTime;
  final bool recalled;
  final bool selected;
  final bool highlighted;
  final String body;
  final Widget? quote;
  final ValueChanged<Offset> onMenu;
  final void Function(String, Offset)? onImageMenu;
  final String? Function(String)? mentionName;
  final VoidCallback? onSelect;
  final VoidCallback? onRetry;

  /// The selected bot's picture, for its own lines without a usable ID.
  final String botAvatarUrl;

  String _selfAvatarUrl(String id, String platform) {
    final own = id.isEmpty ? '' : _userAvatarUrl(id, platform);
    return own.isNotEmpty ? own : botAvatarUrl;
  }

  Widget _content(BuildContext context, TextStyle style) {
    Offset? imagePress;
    return Listener(
      onPointerDown: (event) {
        if (event.buttons == kSecondaryMouseButton && event.position != imagePress) {
          onMenu(event.position);
        }
        imagePress = null;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onSelect,
        onLongPressStart: (details) => onMenu(details.globalPosition),
        child: IgnorePointer(
          ignoring: onSelect != null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!recalled && quote != null) ...[
                quote!,
                if (body.isNotEmpty) const SizedBox(height: 6),
              ],
              if (msg.outgoing case final outgoing? when !recalled)
                Text.rich(outgoing.draft.span(context, style))
              else if (recalled || body.isNotEmpty)
                ChatMessageContent(
                  recalled ? context.tr('app_native.chat.message_recalled') : body,
                  style: style,
                  onImageMenu: onImageMenu == null ? null : (source, position) {
                    imagePress = position;
                    onImageMenu!(source, position);
                  },
                  mentionName: mentionName,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _deliveryIndicator(BuildContext context, AppTokens tokens) {
    final outgoing = msg.outgoing;
    if (outgoing == null || outgoing.delivery == _ChatDelivery.sent) {
      return const SizedBox.shrink();
    }
    if (outgoing.delivery == _ChatDelivery.sending || outgoing.delivery == _ChatDelivery.confirming) {
      final confirming = outgoing.delivery == _ChatDelivery.confirming;
      final spinner = SizedBox(
        width: 30,
        height: 34,
        child: Center(
          child: SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(
              key: ValueKey(confirming ? 'chat-message-confirming' : 'chat-message-sending'),
              strokeWidth: 2,
              color: tokens.mutedForeground,
              semanticsLabel: context.tr(confirming
                  ? 'app_native.chat.message_confirming'
                  : 'app_native.chat.message_sending'),
            ),
          ),
        ),
      );
      return confirming
          ? Tooltip(message: context.tr('app_native.chat.message_confirming'), child: spinner)
          : spinner;
    }
    final label = context.tr('app_native.chat.message_retry');
    return Tooltip(
      message: outgoing.error == null ? label : '$label\n${outgoing.error}',
      child: SizedBox(
        width: 30,
        height: 34,
        child: IconButton(
          key: const ValueKey('chat-message-retry'),
          onPressed: onRetry,
          padding: EdgeInsets.zero,
          icon: Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: tokens.destructive, shape: BoxShape.circle),
            child: const Text(
              '!',
              style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700, height: 1),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final highlight = highlighted ? Border.all(color: tokens.warning, width: 2) : null;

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
                _deliveryIndicator(context, tokens),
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
                        border: highlight ?? (selected ? Border.all(color: tokens.foreground, width: 2) : null),
                      ),
                    child: _content(
                      context,
                      TextStyle(
                        fontSize: 13.5,
                        fontFamily:
                            body.startsWith('.') ? 'monospace' : null,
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
                        borderRadius: BorderRadius.circular(tokens.r(10)),
                        border: highlight ?? (selected ? Border.all(color: tokens.primary, width: 2) : null),
                      ),
                      child: _content(
                        context,
                        TextStyle(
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
            borderRadius: BorderRadius.circular(tokens.r(6)),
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
              borderRadius: BorderRadius.circular(tokens.r(7)),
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
        borderRadius: BorderRadius.circular(tokens.r(16)),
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
                style: studioCompactInputStyle(fontSize: 13.5, fontFamily: null, color: tokens.foreground),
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
                            borderRadius: BorderRadius.circular(tokens.r(10)),
                            onTap: () => Navigator.of(context).pop(token),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.surface,
                                borderRadius: BorderRadius.circular(tokens.r(10)),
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
    final hoverBg = StudioSurface.hover(context, tokens.tonalFill);
    final bg = widget.active
        ? tokens.railActive
        : (_hovered ? hoverBg : hoverBg.withValues(alpha: 0));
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
