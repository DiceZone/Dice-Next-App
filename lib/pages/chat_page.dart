import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../layout/app_shell.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../theme/dice_logo.dart';
import '../widgets/brand_icons.dart';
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
  });

  final String id;
  final bool fromSelf;
  final String senderName;
  final String text;
  final String timeLabel;
  final bool isSystem;
}

const List<(String, String)> _simPlatforms = [
  ('onebot_v11', 'QQ / OneBot'),
  ('qq_official', 'QQ 官方机器人'),
  ('milky', 'Milky'),
  ('openopq', 'QQ 内置登录'),
  ('discord', 'Discord'),
  ('kook', 'KOOK'),
];

const List<String> _quickRollCommands = [
  '.r',
  '.r3d6+2',
  '.ra 侦查 60',
  '.coc',
  '.dnd',
  '.help',
];

const List<(String, String)> _composerEmojis = [
  ('😀', '微笑'),
  ('😄', '呲牙'),
  ('😆', '偷笑'),
  ('😉', '调皮'),
  ('😍', '色'),
  ('🤔', '疑问'),
  ('😳', '害羞'),
  ('😮', '惊讶'),
  ('😭', '大哭'),
  ('😡', '发怒'),
  ('😴', '睡'),
  ('🤯', '抓狂'),
  ('🎲', '掷骰'),
  ('⚔️', '战斗'),
  ('🛡️', '防御'),
  ('✨', '大成功'),
  ('💀', '大失败'),
  ('📜', '跑团记录'),
  ('🔮', '占卜'),
  ('🐾', '猫爪'),
];

const List<(String, String)> _composerVariables = [
  ('{nick}', '当前发送者昵称'),
  ('{self}', '骰娘自身称呼'),
  ('{group}', '当前群聊名称'),
  ('{uid}', '发送者用户 ID'),
  ('{gid}', '当前群聊 ID'),
  ('{date}', '当前日期'),
  ('{time}', '当前时间'),
  ('{roll:1d100}', '内联掷骰表达式'),
  ('{ran:1~100}', '区间随机整数'),
  ('{sample:A|B|C}', '随机抽取其中一项'),
  ('{draw:牌堆名}', '从指定牌堆抽取条目'),
  ('{at:self}', '@ 当前用户'),
  ('{char.hp}', '当前人物卡 HP'),
  ('{char.mp}', '当前人物卡 MP'),
  ('{char.san}', '当前人物卡 SAN'),
  ('{user.favor}', '用户好感度'),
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

  String _filterTab = 'all'; // all | groups | private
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
    } catch (_) {
      if (mounted) setState(() => _loadingRoster = false);
    }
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

    final combined = <_ChatRoom>[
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
      dynamic data;
      if (room.kind == _RoomKind.group && room.groupId != null) {
        data = await app.api.getJson(
          '/api/groups/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.groupId!)}/messages',
        );
      } else if (room.kind == _RoomKind.player && room.userId != null) {
        data = await app.api.getJson(
          '/api/players/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.userId!)}/messages',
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
          final role = item['direction']?.toString() ??
              item['sender']?.toString() ??
              '';
          final isBot = item['isBot'] == true ||
              item['is_bot'] == true ||
              role == 'out' ||
              role == 'bot';
          parsed.add(_ChatBubble(
            id: item['id']?.toString() ?? 'm-$i',
            fromSelf: isBot,
            senderName: item['nickname']?.toString() ??
                item['senderName']?.toString() ??
                (isBot ? 'Dice!Next' : room.title),
            text: item['content']?.toString() ??
                item['text']?.toString() ??
                item['message']?.toString() ??
                '',
            timeLabel: item['timestamp']?.toString() ??
                item['time']?.toString() ??
                '',
          ));
        }
      }
      setState(() {
        _messagesByRoom[room.id] = parsed;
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
          ? '调查员'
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
          'nickname': 'KP 助手',
          'card': 'KP 助手',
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
        const StudioPopoverItem<String>(
          value: 'mention',
          icon: LucideIcons.atSign,
          label: '@提及',
        ),
        const StudioPopoverItem<String>(
          value: 'dm',
          icon: LucideIcons.messageCircle,
          label: '发送消息',
        ),
        const StudioPopoverItem<String>(
          value: 'poke',
          icon: LucideIcons.hand,
          label: '戳一戳',
        ),
        const StudioPopoverItem<String>(
          value: 'profile',
          icon: LucideIcons.userRound,
          label: '查看资料',
        ),
        if (uid.isNotEmpty)
          const StudioPopoverItem<String>(
            value: 'copy_id',
            icon: LucideIcons.copy,
            label: '复制 ID',
          ),
        if (isRealGroup) ...[
          const StudioPopoverDivider<String>(),
          const StudioPopoverItem<String>(
            value: 'card',
            icon: LucideIcons.pencil,
            label: '修改群昵称',
          ),
          if (!isBot) ...[
            StudioPopoverItem<String>(
              value: isMuted ? 'unmute' : 'mute_10m',
              icon: isMuted ? LucideIcons.volume2 : LucideIcons.volumeX,
              label: isMuted ? '解除禁言' : '禁言 10 分钟',
            ),
            if (!isMuted)
              const StudioPopoverItem<String>(
                value: 'mute_1h',
                icon: LucideIcons.clock,
                label: '禁言 1 小时',
              ),
            const StudioPopoverDivider<String>(),
            const StudioPopoverItem<String>(
              value: 'kick',
              icon: LucideIcons.userMinus,
              label: '移出群聊',
              destructive: true,
            ),
            const StudioPopoverItem<String>(
              value: 'blacklist',
              icon: LucideIcons.shieldBan,
              label: '拉入黑名单',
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
                SnackBar(content: Text('已戳一戳 $name')),
              );
            }
          } catch (e) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('戳一戳失败：$e')),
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
                    text: '你戳了戳 $name',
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
            SnackBar(content: Text('已复制 ID：$uid')),
          );
        }
        return;
      case 'card':
        if (!isRealGroup || uid.isEmpty) return;
        final vals = await showStudioFormDialog(
          context,
          title: '修改群昵称',
          description: '$name ($uid)',
          fields: [
            StudioFormFieldSpec(
              key: 'card',
              label: '群名片 / 昵称',
              initialValue: (member['card']?.toString() ?? name),
              hintText: '留空恢复默认昵称',
              autofocus: true,
            ),
          ],
          cancelLabel: '取消',
          confirmLabel: '保存',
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
              SnackBar(content: Text('修改失败：$e')),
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
              SnackBar(content: Text('操作失败：$e')),
            );
          }
        }
        return;
      case 'kick':
        if (!isRealGroup || uid.isEmpty) return;
        final ok = await _confirmDestructive(
          title: '移出群聊',
          message: '确定将「$name」($uid) 移出当前群聊？',
          confirmLabel: '移出',
        );
        if (!ok || !mounted) return;
        try {
          await app.api.deleteJson('/api/groups/$plat/$gid/members/$encUid');
          await _loadRoomSettingsDetail(room, silent: true);
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('移出失败：$e')),
            );
          }
        }
        return;
      case 'blacklist':
        if (uid.isEmpty) return;
        final ok = await _confirmDestructive(
          title: '拉入黑名单',
          message: '确定将「$name」($uid) 加入黑名单？骰娘将不再响应其消息。',
          confirmLabel: '拉黑',
        );
        if (!ok || !mounted) return;
        try {
          await app.api.postJson(
            '/api/permissions/blacklist',
            body: {
              'type': 'user',
              'platform': room.platform,
              'id': uid,
              'reason': '从群聊「${room.title}」添加',
            },
          );
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('拉黑失败：$e')),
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
                      label: '取消',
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
        avatarUrl: member['avatar']?.toString() ?? '',
        size: 32,
        isBot: _isBotMember(member),
      ),
      maxWidth: 680,
      maxHeight: 620,
      headerTrailing: V2Button(
        variant: V2ButtonVariant.outline,
        size: V2ButtonSize.sm,
        icon: LucideIcons.atSign,
        label: '@提及',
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
          title: '群文件 · ${room.title}',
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
          title: '跑团记录 · ${room.title}',
          subtitle: '$gid · ${platformDisplayName(room.platform)}',
          leading: const Icon(LucideIcons.scrollText, size: 18),
          child: GroupLogsManagerView(groupId: gid),
        );
      case 'plugins':
        showStudioDesktopModal<void>(
          context,
          title: '群插件管理 · ${room.title}',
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
          title: 'AI 对话与记忆 · ${room.title}',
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
          title: '群成员管理 · ${room.title}',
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
      title: '退出群聊',
      message: '确定让骰娘退出群聊「${room.title}」(${room.groupId})？退群后可随时重新拉入。',
      confirmLabel: '退出群聊',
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
          SnackBar(content: Text('退群失败：$e')),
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
      // Simulator rooms (or dot commands in any room) execute via /api/test/message
      final isRealGroup = room.kind == _RoomKind.group && room.groupId != null;
      final isRealPlayer = room.kind == _RoomKind.player && room.userId != null;

      if ((isRealGroup || isRealPlayer) &&
          _activeBot != null &&
          _activeBot!.status == 'connected' &&
          !text.startsWith('.')) {
        // Send real message via active connected adapter
        if (isRealGroup) {
          await app.api.postJson(
            '/api/groups/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.groupId!)}/messages',
            body: {'message': text, 'adapterId': _activeBot!.id},
          );
        } else {
          await app.api.postJson(
            '/api/players/${Uri.encodeComponent(room.platform)}/${Uri.encodeComponent(room.userId!)}/messages',
            body: {'message': text, 'adapterId': _activeBot!.id},
          );
        }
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
                      '插入表情',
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
                      '插入图片资源',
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
                          '暂无已上传图片，可插入标准图片占位语法或前往「文件管理」上传。',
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
                          label: '插入图片语法 {image:...}',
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
    } else if (chosen.startsWith('bot:')) {
      final id = chosen.substring(4);
      final matched = _adapters.where((a) => a.id == id);
      setState(() {
        _activeBotId = id;
        if (matched.isNotEmpty) _simPlatform = matched.first.type;
      });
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
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
                    itemCount: rooms.length,
                    itemBuilder: (ctx, i) {
                      final room = rooms[i];
                      final selected = isSplit && _selectedRoomId == room.id;
                      final roomMsgs = _messagesByRoom[room.id];
                      final lastMsg = (roomMsgs != null && roomMsgs.isNotEmpty)
                          ? roomMsgs.last.text
                          : room.subtitle;
                      final lastTime = (roomMsgs != null && roomMsgs.isNotEmpty)
                          ? roomMsgs.last.timeLabel
                          : '';
                      return _ConversationTile(
                        room: room,
                        preview: lastMsg,
                        timeLabel: lastTime,
                        selected: selected,
                        onTap: () => _selectRoom(room),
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
              tooltip: '返回',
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
                tooltip: '群文件',
                onPressed: () => _openGroupAppTool(room, 'files'),
              ),
              const SizedBox(width: 2),
              _ChatHeaderActionButton(
                icon: LucideIcons.scrollText,
                tooltip: '跑团记录',
                onPressed: () => _openGroupAppTool(room, 'logs'),
              ),
              const SizedBox(width: 2),
              _ChatHeaderActionButton(
                icon: LucideIcons.puzzle,
                tooltip: '群插件',
                onPressed: () => _openGroupAppTool(room, 'plugins'),
              ),
              const SizedBox(width: 2),
              _ChatHeaderActionButton(
                icon: LucideIcons.brain,
                tooltip: 'AI 记忆',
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
              tooltip: '玩家资料与人物卡',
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
              tooltip: isGroupRoom ? '群聊成员' : '玩家信息',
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
                              tooltip: '插入表情',
                              onPressed: _sending ? null : _openEmojiPicker,
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.imagePlus,
                              tooltip: '插入图片资源',
                              onPressed:
                                  _sending ? null : _openImageResourcePicker,
                            ),
                            if (room.kind == _RoomKind.group ||
                                room.kind == _RoomKind.simGroup)
                              _ComposerToolButton(
                                icon: LucideIcons.atSign,
                                tooltip: '@全体成员',
                                onPressed: _sending
                                    ? null
                                    : () => _insertAtCursor(
                                          room.platform == 'qq_official'
                                              ? '<qqbot-at-everyone /> '
                                              : '@全体成员 ',
                                        ),
                              ),
                            _ComposerToolButton(
                              icon: LucideIcons.braces,
                              tooltip: '插入变量 / 模板',
                              onPressed: _sending ? null : _openVariablePicker,
                            ),
                            _composerToolbarDivider(tokens),
                            _ComposerToolButton(
                              icon: LucideIcons.bold,
                              tooltip: '粗体 (**文本**)',
                              onPressed: _sending
                                  ? null
                                  : () => _wrapSelection('**', '**', '粗体文字'),
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.italic,
                              tooltip: '斜体 (*文本*)',
                              onPressed: _sending
                                  ? null
                                  : () => _wrapSelection('*', '*', '斜体文字'),
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.strikethrough,
                              tooltip: '删除线 (~~文本~~)',
                              onPressed: _sending
                                  ? null
                                  : () => _wrapSelection('~~', '~~', '删除文字'),
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.code,
                              tooltip: '行内代码 (`代码`)',
                              onPressed: _sending
                                  ? null
                                  : () => _wrapSelection('`', '`', 'code'),
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.quote,
                              tooltip: '引用 (> )',
                              onPressed: _sending
                                  ? null
                                  : () => _insertAtCursor('> '),
                            ),
                            _ComposerToolButton(
                              icon: LucideIcons.link2,
                              tooltip: '插入链接',
                              onPressed: _sending
                                  ? null
                                  : () => _wrapSelection(
                                        '[',
                                        '](https://)',
                                        '链接文本',
                                      ),
                            ),
                            if (isSim) ...[
                              _composerToolbarDivider(tokens),
                              _ComposerToolButton(
                                icon: LucideIcons.dices,
                                tooltip: '快捷掷骰指令',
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
                            'Enter 发送 · Shift+Enter 换行 · 拖动顶边调整高度',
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
                    '群聊成员 ${members.length}',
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
                  tooltip: _searchingMembers ? '关闭搜索' : '搜索群成员',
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
                    hintText: '搜索昵称或 ID',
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
                        members.isEmpty ? '暂无群成员缓存' : '无匹配成员',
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
                        avatarUrl: m['avatar']?.toString() ?? '',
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
          >= 256 => '骰主 Master',
          > 0 => '信任 T$lv',
          _ => '普通用户',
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
                    isSim ? '模拟私聊信息' : '玩家信息',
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
                            content: Text('已复制 ID：$uid'),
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
                        label: '平台',
                        value: platformDisplayName(room.platform),
                      ),
                      if (!isSim) ...[
                        const SizedBox(height: 7),
                        _PlayerInfoStatRow(
                          label: '权限',
                          value: trustText(trust),
                        ),
                        const SizedBox(height: 7),
                        _PlayerInfoStatRow(
                          label: '好感度',
                          value: '$favor',
                          mono: true,
                        ),
                        const SizedBox(height: 7),
                        _PlayerInfoStatRow(
                          label: '指令数',
                          value: '$cmdCount',
                          mono: true,
                        ),
                      ] else ...[
                        const SizedBox(height: 7),
                        _PlayerInfoStatRow(
                          label: '发送昵称',
                          value: _nicknameCtrl.text.trim().isEmpty
                              ? '调查员'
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
                        '人物卡 (${cards.length})',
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
                              '管理',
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
                        '暂无人物卡',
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
                                      ? '默认人物卡'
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
                    label: '完整资料与人物卡',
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
                  label: isSim ? '模拟参数设置' : '玩家设置',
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
        'members' => '群聊成员',
        'welcome' => '入群欢迎语',
        'rules' => '管理群',
        'files' => '群文件',
        'logs' => '跑团记录',
        'plugins' => '群插件',
        'ai' => 'AI 对话与记忆',
        'player_cards' => '人物卡',
        'player_settings' => '玩家偏好 (.nn / .set)',
        'player_lua' => '插件与 Lua 数据',
        'member_profile' => _profileMember != null
            ? _memberDisplayName(_profileMember!)
            : '玩家资料',
        _ => '聊天信息',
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
            ? '聊天信息'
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
                    const V2SelectOption(value: 'zh-CN', label: '简体中文'),
                    const V2SelectOption(value: 'zh-TW', label: '繁體中文'),
                    const V2SelectOption(value: 'en-US', label: 'English'),
                    const V2SelectOption(value: 'ja-JP', label: '日本語'),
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
                        label: '发送者昵称',
                        initialValue: _nicknameCtrl.text,
                        autofocus: true,
                      ),
                    ],
                    cancelLabel: '取消',
                    confirmLabel: '保存',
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
                title: '清空当前模拟记录',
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
                title: '群聊名称',
                value: room.title,
              ),
              StudioGroupedRow(
                title: '群聊备注',
                value: remark.isEmpty ? '未设置' : remark,
                showChevron: true,
                onTap: () async {
                  final next = await showStudioInputDialog(
                    context,
                    title: '修改群聊备注',
                    fieldLabel: '群聊备注',
                    initialValue: remark,
                    hintText: '输入仅管理员可见的群聊备注',
                    cancelLabel: '取消',
                    confirmLabel: '保存',
                  );
                  if (next != null && mounted) {
                    await _updateGroupSetting(room, {'remark': next});
                  }
                },
              ),
              StudioGroupedRow(
                title: '入群欢迎语',
                subtitle: welcomeOn
                    ? (welcomeMsg.isEmpty ? '已开启（默认欢迎语）' : welcomeMsg)
                    : '未开启，点击编辑欢迎语与延迟冷却',
                showChevron: true,
                onTap: () => _openRoomSettingsSubPage('welcome'),
              ),
              StudioGroupedRow(
                title: '管理群',
                value: locale.isEmpty ? '语言、规则、人设等' : '$locale · 规则与人设',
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
                          '群应用',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: tokens.foreground,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          isDesktopOverlay ? '点击弹窗打开' : '直接管理本群内容',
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
                            '群文件',
                            LucideIcons.folderOpen,
                            const Color(0xFFF59E0B),
                          ),
                          (
                            'logs',
                            '跑团记录',
                            LucideIcons.scrollText,
                            const Color(0xFF5250F5),
                          ),
                          (
                            'plugins',
                            '群插件',
                            LucideIcons.puzzle,
                            const Color(0xFF10B981),
                          ),
                          (
                            'ai',
                            'AI 记忆',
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
                title: '平台作用域功能设置',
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
            title: '骰娘功能开关',
            children: [
              StudioGroupedRow(
                title: '本群启用骰娘',
                trailing: V2Switch(
                  value: enabled,
                  onChanged: (v) => _updateGroupSetting(room, {'enabled': v}),
                ),
              ),
              StudioGroupedRow(
                title: '掷骰与检定',
                trailing: V2Switch(
                  value: rollOn,
                  onChanged: (v) =>
                      _updateGroupSetting(room, {'roll_enabled': v}),
                ),
              ),
              StudioGroupedRow(
                title: '自定义回复',
                trailing: V2Switch(
                  value: replyOn,
                  onChanged: (v) =>
                      _updateGroupSetting(room, {'reply_enabled': v}),
                ),
              ),
              StudioGroupedRow(
                title: '跑团日志记录',
                trailing: V2Switch(
                  value: logOn,
                  onChanged: (v) =>
                      _updateGroupSetting(room, {'log_enabled': v}),
                ),
              ),
              StudioGroupedRow(
                title: '插件与扩展',
                trailing: V2Switch(
                  value: pluginOn,
                  onChanged: (v) =>
                      _updateGroupSetting(room, {'plugin_enabled': v}),
                ),
              ),
              StudioGroupedRow(
                title: 'AI 对话',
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
                title: '骰娘本群昵称',
                value: botNick.isEmpty ? '默认昵称' : botNick,
                showChevron: true,
                onTap: () async {
                  final next = await showStudioInputDialog(
                    context,
                    title: '修改骰娘本群昵称',
                    fieldLabel: '本群昵称',
                    initialValue: botNick,
                    hintText: '留空使用默认昵称',
                    cancelLabel: '取消',
                    confirmLabel: '保存',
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
                title: '清空当前聊天视图',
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
                      '退出群聊',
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
                label: '复制',
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: idLabel));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('已复制 ID：$idLabel')),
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
                        '群成员',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: tokens.foreground,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${members.length} 人',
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
                  '暂无成员缓存，进入群聊或点击右上角查看成员管理。',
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
                                                avatarUrl:
                                                    m['avatar']?.toString() ??
                                                        '',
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
                      hintText: '搜索成员昵称或 ID',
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
              title: '共 ${filtered.length} 人（点击或右键打开操作菜单）',
              children: [
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Center(
                      child: Text(
                        '无匹配成员',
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
                            avatarUrl: m['avatar']?.toString() ?? '',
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
              title: '欢迎语设置',
              footer: '支持 {nick}、{group} 等变量。设置为 0 秒表示立即发送或无冷却限制。',
              children: [
                StudioGroupedRow(
                  title: '启用入群欢迎语',
                  trailing: V2Switch(
                    value: welcomeOn,
                    onChanged: (v) =>
                        _updateGroupSetting(room, {'welcome_enabled': v}),
                  ),
                ),
                StudioGroupedRow(
                  title: '欢迎语内容',
                  value: welcomeMsg.isEmpty ? '默认模板' : welcomeMsg,
                  showChevron: true,
                  onTap: () async {
                    final vals = await showStudioFormDialog(
                      context,
                      title: '编辑入群欢迎语',
                      fields: [
                        StudioFormFieldSpec(
                          key: 'welcome_msg',
                          label: '欢迎语内容',
                          initialValue: welcomeMsg,
                          hintText: '欢迎 {nick} 加入本群！输入 .help 查看指令',
                          maxLines: 4,
                          autofocus: true,
                        ),
                      ],
                      cancelLabel: '取消',
                      confirmLabel: '保存',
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
                  title: '发送延迟与冷却',
                  value: '${delay}s / ${cooldown}s',
                  showChevron: true,
                  onTap: () async {
                    final vals = await showStudioFormDialog(
                      context,
                      title: '欢迎语延迟与冷却',
                      fields: [
                        StudioFormFieldSpec(
                          key: 'welcome_delay',
                          label: '延迟发送（秒）',
                          initialValue: delay,
                          keyboardType: TextInputType.number,
                        ),
                        StudioFormFieldSpec(
                          key: 'welcome_cooldown',
                          label: '触发冷却（秒）',
                          initialValue: cooldown,
                          keyboardType: TextInputType.number,
                        ),
                      ],
                      cancelLabel: '取消',
                      confirmLabel: '保存',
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
        const locales = [
          ('', '跟随全局'),
          ('zh-CN', '简体中文'),
          ('zh-TW', '繁體中文'),
          ('en-US', 'English'),
          ('ja-JP', '日本語'),
        ];
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
          children: [
            StudioGroupedSection(
              title: '回复语言',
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
              title: '默认规则与人设',
              children: [
                StudioGroupedRow(
                  title: '默认掷骰规则',
                  value: defaultRule.isEmpty ? '全局默认' : defaultRule,
                  showChevron: true,
                  onTap: () async {
                    final vals = await showStudioFormDialog(
                      context,
                      title: '设置本群默认规则',
                      fields: [
                        StudioFormFieldSpec(
                          key: 'default_rule',
                          label: '规则标识（如 coc7、dnd5e）',
                          initialValue: defaultRule,
                          hintText: '留空继承全局默认规则',
                          autofocus: true,
                        ),
                      ],
                      cancelLabel: '取消',
                      confirmLabel: '保存',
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
                  title: '本群人设 ID',
                  value: personaId.isEmpty ? '继承全局' : personaId,
                  showChevron: true,
                  onTap: () async {
                    final vals = await showStudioFormDialog(
                      context,
                      title: '设置本群人设覆盖',
                      fields: [
                        StudioFormFieldSpec(
                          key: 'persona_id',
                          label: '人设 ID',
                          initialValue: personaId,
                          hintText: '留空继承全局活跃人设',
                          autofocus: true,
                        ),
                      ],
                      cancelLabel: '取消',
                      confirmLabel: '保存',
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
        child: const Text(
          '群主',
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
          '管理员',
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
                  child: const Text(
                    '群主',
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
                    '管理',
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
    final avatarUrl = room.rawData['avatar']?.toString() ??
        room.rawData['avatarUrl']?.toString() ??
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
  });

  final _ChatRoom room;
  final String preview;
  final String timeLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ConversationTile> createState() => _ConversationTileState();
}

class _ConversationTileState extends State<_ConversationTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isSim = widget.room.kind == _RoomKind.simGroup ||
        widget.room.kind == _RoomKind.simPrivate;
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
                          if (!isSim && widget.room.kind == _RoomKind.group)
                            Container(
                              width: 7,
                              height: 7,
                              margin: const EdgeInsets.only(left: 6),
                              decoration: BoxDecoration(
                                color: widget.room.enabled
                                    ? const Color(0xFF22C55E)
                                    : tokens.mutedForeground,
                                shape: BoxShape.circle,
                              ),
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

class _MessageBubbleWidget extends StatelessWidget {
  const _MessageBubbleWidget({
    required this.msg,
    required this.room,
    this.showTime = false,
  });

  final _ChatBubble msg;
  final _ChatRoom room;
  final bool showTime;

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
                    '插入变量 / 模板',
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
                decoration: const InputDecoration(
                  hintText: '搜索变量名或用途…',
                  prefixIcon: Icon(LucideIcons.search, size: 15),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          '未找到匹配变量',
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
