import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Single source of truth for modules, sub-items, routes, icons, search
/// keywords, and display order across BOTH narrow (<860dp) and wide (>=860dp)
/// layouts.
class AppNavItem {
  const AppNavItem({
    required this.path,
    required this.labelKey,
    this.shortKey,
    required this.icon,
    this.keywords = const [],
  });

  final String path;
  final String labelKey;
  final String? shortKey;
  final IconData icon;
  final List<String> keywords;
}

class AppNavGroup {
  const AppNavGroup({
    required this.id,
    required this.hubPath,
    required this.labelKey,
    required this.icon,
    required this.children,
    this.defaultChildPath,
  });

  final String id;
  final String hubPath;
  final String labelKey;
  final IconData icon;
  final List<AppNavItem> children;
  final String? defaultChildPath;
}

const _overviewItem = AppNavItem(
  path: '/',
  labelKey: 'nav.dashboard',
  shortKey: 'app.tab_overview',
  icon: LucideIcons.layoutGrid,
  keywords: ['dashboard', 'overview', 'stats', '概览', '状态'],
);

const _chatItem = AppNavItem(
  path: '/chat',
  labelKey: 'app.chat_title',
  shortKey: 'app.tab_chat',
  icon: LucideIcons.messageCircle,
  keywords: ['chat', 'playground', 'dice', 'roll', '聊天', '指令测试', '群聊', '私聊'],
);

const _runtimeLogsItem = AppNavItem(
  path: '/runtime-logs',
  labelKey: 'app.runtime_logs',
  shortKey: 'app.tab_logs',
  icon: LucideIcons.terminal,
  keywords: ['logs', 'console', 'runtime', '日志', '程序日志', '控制台'],
);

/// 4 primary destinations pinned in the mobile floating bottom bar. `/control`
/// lists [appModuleNavItems] and system settings, so it exists only here: the
/// wide rail already shows the same entries.
const List<AppNavItem> appPrimaryNavItems = [
  _overviewItem,
  AppNavItem(
    path: '/control',
    labelKey: 'app.tab_control',
    icon: LucideIcons.slidersVertical,
  ),
  _chatItem,
  _runtimeLogsItem,
];

/// Primary direct items shown at the top of the wide desktop rail.
const List<AppNavItem> appDesktopPrimaryDirectItems = [
  _overviewItem,
  _chatItem,
  _runtimeLogsItem,
];

const List<AppNavItem> appSecondaryDirectItems = [
  AppNavItem(
    path: '/adapters',
    labelKey: 'nav.adapters',
    icon: LucideIcons.plugZap,
    keywords: ['adapters', 'qq', 'onebot', 'discord', 'kook', 'openopq', '平台连接', '适配器'],
  ),
  AppNavItem(
    path: '/statistics',
    labelKey: 'nav.statistics',
    icon: LucideIcons.barChart3,
    keywords: ['statistics', 'charts', '统计', '数据统计'],
  ),
];

/// Top-level standalone tools kept outside collapsible submenus.
const List<AppNavItem> appTopLevelToolItems = [
  AppNavItem(
    path: '/commands',
    labelKey: 'nav.commands',
    icon: LucideIcons.bookText,
    keywords: ['commands', 'personas', 'templates', '指令列表', '文案', '人设'],
  ),
  AppNavItem(
    path: '/help',
    labelKey: 'nav.help',
    icon: LucideIcons.circleHelp,
    keywords: ['help', 'docs', '帮助文档'],
  ),
];

/// Module group 1: Extensions Management (`扩展管理`)
const AppNavGroup appExtensionsGroup = AppNavGroup(
  id: 'extensions',
  hubPath: '/extensions',
  labelKey: 'nav.ext_mgmt',
  icon: LucideIcons.boxes,
  children: [
    AppNavItem(
      path: '/modules',
      labelKey: 'nav.modules',
      icon: LucideIcons.puzzle,
      keywords: ['modules', 'plugins', 'js', 'lua', '插件'],
    ),
    AppNavItem(
      path: '/rules',
      labelKey: 'nav.rules',
      icon: LucideIcons.scroll,
      keywords: ['rules', 'coc', 'dnd', 'rulepacks', '规则', '规则包'],
    ),
    AppNavItem(
      path: '/decks',
      labelKey: 'nav.decks',
      icon: LucideIcons.layers,
      keywords: ['decks', '牌堆'],
    ),
  ],
);

const _customReplies = AppNavItem(
  path: '/replies?section=replies',
  labelKey: 'nav.custom_replies',
  icon: LucideIcons.messageSquareText,
  keywords: ['replies', 'custom', '自定义回复', '关键词'],
);

bool isQqReplySection(String section) =>
    const {'qq_menu', 'qq_panel', 'qq_card', 'qq_materials'}.contains(section);

/// Module group 2: Advanced Replies & QQ Official (`高级回复`)
const AppNavGroup appRepliesGroup = AppNavGroup(
  id: 'replies',
  hubPath: '/replies',
  labelKey: 'nav.replies',
  icon: LucideIcons.messageSquareText,
  defaultChildPath: '/replies?section=replies',
  children: [
    _customReplies,
    AppNavItem(
      path: '/replies?section=qq_menu',
      labelKey: 'qq_editor.title',
      icon: LucideIcons.layoutPanelTop,
    ),
  ],
);

// Keep each section addressable from search and existing dashboard shortcuts.
const _replyDestinations = [
  _customReplies,
  AppNavItem(
    path: '/replies?section=causal',
    labelKey: 'replies.tab_causal',
    icon: LucideIcons.gitBranch,
    keywords: ['causal', '因果规则', '条件动作'],
  ),
  AppNavItem(
    path: '/replies?section=counters',
    labelKey: 'app_native.ui.replies_commands_help.s033',
    icon: LucideIcons.hash,
    keywords: ['counters', '计数器'],
  ),
  AppNavItem(
    path: '/replies?section=qq_menu',
    labelKey: 'qq_editor.menu',
    icon: LucideIcons.menu,
    keywords: ['qq', 'official', 'menu', '官机菜单', 'QQ官方菜单', 'QQ 官方机器人'],
  ),
  AppNavItem(
    path: '/replies?section=qq_panel',
    labelKey: 'qq_editor.panels',
    icon: LucideIcons.layoutPanelTop,
    keywords: ['qq', 'official', 'panel', '指令面板', '按钮面板'],
  ),
  AppNavItem(
    path: '/replies?section=qq_card',
    labelKey: 'qq_editor.message_cards',
    icon: LucideIcons.fileImage,
    keywords: ['qq', 'official', 'card', 'markdown', '消息卡片', '图文', '单聊', '自动建议', '自動建議', 'suggest_prompt', 'suggestions', '自動提案'],
  ),
  AppNavItem(
    path: '/replies?section=poke',
    labelKey: 'replies.poke_title',
    icon: LucideIcons.hand,
    keywords: ['poke', '戳一戳'],
  ),
  AppNavItem(
    path: '/replies?section=broadcast',
    labelKey: 'app_native.ui.replies_commands_help.s024',
    icon: LucideIcons.megaphone,
    keywords: ['broadcast', '广播', '触发式广播'],
  ),
  AppNavItem(
    path: '/replies?section=tester',
    labelKey: 'app_native.ui.replies_commands_help.s041',
    icon: LucideIcons.flaskConical,
    keywords: ['test', 'match', '匹配测试', '触发匹配测试器'],
  ),
];

/// Module group 3: AI & Knowledge (`人工智能`)
const AppNavGroup appAiGroup = AppNavGroup(
  id: 'ai',
  hubPath: '/ai',
  labelKey: 'nav.ai',
  icon: LucideIcons.sparkles,
  defaultChildPath: '/ai?section=models',
  children: [
    AppNavItem(
      path: '/ai?section=models',
      labelKey: 'app_native.ai_cfg.cat_models_routing',
      icon: LucideIcons.cpu,
      keywords: ['ai', 'models', 'providers', 'usages', '模型', '提供商', '路由'],
    ),
    AppNavItem(
      path: '/ai?section=chat',
      labelKey: 'nav.ai_chat',
      icon: LucideIcons.messageSquare,
      keywords: ['ai', 'chat', 'vision', 'speech', '对话设置', '识图', '语音'],
    ),
    AppNavItem(
      path: '/ai?section=npc',
      labelKey: 'nav.ai_npc',
      icon: LucideIcons.userRound,
      keywords: ['ai', 'npc', 'mood', 'NPC', '角色扮演'],
    ),
    AppNavItem(
      path: '/ai?section=tools',
      labelKey: 'app_native.ai_cfg.cat_tools',
      icon: LucideIcons.wrench,
      keywords: ['ai', 'tools', 'whitelist', '工具', '白名单'],
    ),
    AppNavItem(
      path: '/ai?section=memory',
      labelKey: 'app_native.ai_cfg.cat_memory',
      icon: LucideIcons.brain,
      keywords: ['ai', 'memory', 'summary', 'fact', 'alias', '记忆管理'],
    ),
    AppNavItem(
      path: '/ai?section=knowledge',
      labelKey: 'nav.ai_knowledge',
      icon: LucideIcons.bookOpen,
      keywords: ['ai', 'knowledge', 'kb', 'faq', '知识库'],
    ),
    AppNavItem(
      path: '/ai?section=polish_translate',
      labelKey: 'app_native.ai_cfg.cat_polish_translate',
      icon: LucideIcons.languages,
      keywords: ['ai', 'polish', 'translate', '润色', '翻译'],
    ),
  ],
);

// Each leaf keeps its parent in the URL, so the desktop rail highlights
// the same destination for search results and saved dashboard shortcuts.
typedef AiDestination = ({String parent, String id, IconData icon});

const aiDestinations = <AiDestination>[
  (parent: 'models', id: 'providers', icon: LucideIcons.server),
  (parent: 'models', id: 'models', icon: LucideIcons.cpu),
  (parent: 'models', id: 'routing', icon: LucideIcons.route),
  (parent: 'models', id: 'params', icon: LucideIcons.slidersHorizontal),
  (parent: 'chat', id: 'chat', icon: LucideIcons.messageSquare),
  (parent: 'chat', id: 'vision', icon: LucideIcons.image),
  (parent: 'chat', id: 'speech', icon: LucideIcons.mic),
  (parent: 'chat', id: 'memory_settings', icon: LucideIcons.brain),
  (parent: 'npc', id: 'npc', icon: LucideIcons.venetianMask),
  (parent: 'tools', id: 'tools', icon: LucideIcons.wrench),
  (parent: 'tools', id: 'whitelist', icon: LucideIcons.shieldCheck),
  (parent: 'memory', id: 'summary', icon: LucideIcons.notebook),
  (parent: 'memory', id: 'fact', icon: LucideIcons.brain),
  (parent: 'memory', id: 'alias', icon: LucideIcons.tags),
  (parent: 'knowledge', id: 'knowledge', icon: LucideIcons.bookOpen),
  (parent: 'knowledge', id: 'retrieval', icon: LucideIcons.slidersHorizontal),
  (parent: 'knowledge', id: 'search', icon: LucideIcons.search),
  (parent: 'polish_translate', id: 'polish', icon: LucideIcons.wand2),
  (parent: 'polish_translate', id: 'translate', icon: LucideIcons.languages),
];

AiDestination aiDestination(String? section, [String? part]) {
  if (section == 'features') section = 'chat';
  for (final leaf in aiDestinations) {
    if (leaf.parent == section && leaf.id == part) return leaf;
  }
  for (final leaf in aiDestinations) {
    if (leaf.parent == section || leaf.id == section) return leaf;
  }
  return aiDestinations.first;
}

String aiLocation(AiDestination leaf) =>
    '/ai?section=${leaf.parent}&part=${leaf.id}';

/// Module group 4: Data Management (`数据管理`)
const AppNavGroup appDataGroup = AppNavGroup(
  id: 'data',
  hubPath: '/data',
  labelKey: 'nav.data_mgmt',
  icon: LucideIcons.database,
  children: [
    AppNavItem(
      path: '/groups',
      labelKey: 'nav.groups',
      icon: LucideIcons.users,
      keywords: ['groups', '群组', '群组管理'],
    ),
    AppNavItem(
      path: '/players',
      labelKey: 'nav.players',
      icon: LucideIcons.userCog,
      keywords: ['players', 'friends', '玩家', '玩家管理'],
    ),
    AppNavItem(
      path: '/logs',
      labelKey: 'nav.logs',
      icon: LucideIcons.scrollText,
      keywords: ['game logs', 'sessions', '跑团记录', '跨群团务'],
    ),
    AppNavItem(
      path: '/files',
      labelKey: 'image_resources.title',
      icon: LucideIcons.folderOpen,
      keywords: ['files', 'images', '文件管理', '图片资源', '官机图床', '文件'],
    ),
    AppNavItem(
      path: '/permissions',
      labelKey: 'nav.banlist',
      icon: LucideIcons.shieldBan,
      keywords: ['banlist', 'permissions', 'whitelist', '权限设置', '黑名单'],
    ),
  ],
);

/// Shared by the grouped mobile hub, desktop category rail and shortcuts.
typedef DataDestination = ({String id, String labelKey, IconData icon});

const dataDestinations = <String, List<DataDestination>>{
  '/groups': [
    (id: 'active', labelKey: 'groups.tab_active', icon: LucideIcons.users),
    (id: 'archived', labelKey: 'groups.tab_archived', icon: LucideIcons.archive),
  ],
  '/players': [
    (id: 'players', labelKey: 'app_native.sections.players', icon: LucideIcons.users),
    (id: 'friends', labelKey: 'app_native.sections.friends', icon: LucideIcons.contact),
  ],
  '/logs': [
    (id: 'logs', labelKey: 'app_native.sections.logs', icon: LucideIcons.scrollText),
    (id: 'sessions', labelKey: 'logs.tab_sessions', icon: LucideIcons.messagesSquare),
  ],
  '/files': [
    (id: 'images', labelKey: 'image_resources.images', icon: LucideIcons.images),
    (id: 'official', labelKey: 'image_resources.officialHost', icon: LucideIcons.cloud),
  ],
  '/permissions': [
    (id: 'base', labelKey: 'app_native.sections.base', icon: LucideIcons.settings),
    (id: 'all', labelKey: 'app_native.sections.all', icon: LucideIcons.list),
    (id: 'black', labelKey: 'banlist.black', icon: LucideIcons.shieldBan),
    (id: 'white', labelKey: 'banlist.white', icon: LucideIcons.shieldCheck),
    (id: 'bots', labelKey: 'banlist.tab_dicebots', icon: LucideIcons.bot),
    (id: 'trusted', labelKey: 'app_native.sections.trusted', icon: LucideIcons.userCheck),
  ],
};

const List<AppNavGroup> appAllModuleGroups = [
  appExtensionsGroup,
  appRepliesGroup,
  appAiGroup,
  appDataGroup,
];

const _extensionsItem = AppNavItem(
  path: '/extensions',
  labelKey: 'nav.ext_mgmt',
  icon: LucideIcons.boxes,
  keywords: ['extensions', 'plugins', 'rules', 'decks', '扩展', '插件', '规则', '牌堆'],
);

/// First-level modules after the primary destinations, in display order. Shared
/// by the wide rail, the narrow-screen Drawer and the 控制 page.
const List<AppNavItem> appModuleNavItems = [
  AppNavItem(
    path: '/adapters',
    labelKey: 'nav.adapters',
    icon: LucideIcons.plugZap,
    keywords: ['adapters', '平台连接'],
  ),
  AppNavItem(
    path: '/statistics',
    labelKey: 'nav.statistics',
    icon: LucideIcons.barChart3,
    keywords: ['statistics', '数据统计'],
  ),
  AppNavItem(
    path: '/replies',
    labelKey: 'nav.replies',
    icon: LucideIcons.messageSquareText,
    keywords: ['replies', '高级回复'],
  ),
  AppNavItem(
    path: '/commands',
    labelKey: 'nav.commands',
    icon: LucideIcons.bookText,
    keywords: ['commands', '指令列表'],
  ),
  AppNavItem(
    path: '/help',
    labelKey: 'nav.help',
    icon: LucideIcons.circleHelp,
    keywords: ['help', '帮助文档'],
  ),
  _extensionsItem,
  AppNavItem(
    path: '/data',
    labelKey: 'nav.data_mgmt',
    icon: LucideIcons.database,
    keywords: ['data', '数据管理'],
  ),
  AppNavItem(
    path: '/ai',
    labelKey: 'nav.ai',
    icon: LucideIcons.sparkles,
    keywords: ['ai', '人工智能'],
  ),
];

const List<AppNavItem> appSystemNavItems = [
  AppNavItem(
    path: '/settings',
    labelKey: 'nav.system',
    icon: LucideIcons.settings,
    keywords: [
      'settings',
      'webui',
      'password',
      'scope',
      'about',
      'update',
      '设置',
      '基础设置',
      '系统设置',
      '外部',
      '关于项目',
      '检查更新',
    ],
  ),
];

/// Preserves exact original indices of all legacy routes so existing Dashboard
/// shortcuts keep their exact saved colors, while appending granular child
/// routes so Command Palette search can jump directly to any sub-section.
List<AppNavItem> get appAllSearchableItems => [
      ...appDesktopPrimaryDirectItems,
      _extensionsItem,
      ...appSecondaryDirectItems,
      ...appExtensionsGroup.children,
      const AppNavItem(
        path: '/replies',
        labelKey: 'nav.replies',
        icon: LucideIcons.messageSquareText,
        keywords: ['replies', 'custom', '高级回复', '自定义回复'],
      ),
      ...appTopLevelToolItems,
      const AppNavItem(
        path: '/ai',
        labelKey: 'nav.ai',
        icon: LucideIcons.sparkles,
        keywords: ['ai', 'npc', 'knowledge', '人工智能', '知识库'],
      ),
      ...appDataGroup.children,
      ...appSystemNavItems,
      const AppNavItem(
        path: '/settings?section=features',
        labelKey: 'global_opts.event_response',
        icon: LucideIcons.shieldAlert,
        keywords: [
          '事件响应', '事件回應', '拉黑', '被踢', '目击', '禁言', '退群', '邀请人', '黑名单',
          '黑名單', '目擊', '邀請人', 'kick', 'mute', 'blacklist', 'inviter', 'witness',
          'ブラックリスト', 'ミュート', 'キック',
        ],
      ),
      const AppNavItem(
        path: '/settings?section=performance',
        labelKey: 'performance.title',
        icon: LucideIcons.activity,
        keywords: [
          'memory', 'ram', 'swap', 'rss', 'cpu', 'disk', 'io', 'i/o', 'network', 'load average',
          '内存', '交换空间', '硬盘', '磁盘', '读写', '网络流量', '平均负载',
          '交換空間', '記憶體', '硬碟', '網路流量', '平均負載',
          'メモリ', 'ディスク', 'ネットワーク', '平均負荷',
        ],
      ),
      // Granular deep links appended AFTER legacy items to preserve shortcut color indices:
      ..._replyDestinations,
      ...appAiGroup.children,
      const AppNavItem(
        path: '/data',
        labelKey: 'nav.data_mgmt',
        icon: LucideIcons.database,
        keywords: ['data', '数据管理', '群组', '玩家', '文件'],
      ),
      const AppNavItem(
        path: '/replies?section=qq_materials',
        labelKey: 'qq_editor.materials',
        icon: LucideIcons.images,
        keywords: ['qq', '图片素材', '官机图床'],
      ),
      for (final leaf in aiDestinations)
        if (leaf.id != 'npc' && leaf.id != 'chat')
          AppNavItem(
            path: aiLocation(leaf),
            labelKey: 'app_native.sections.${leaf.id}',
            icon: leaf.icon,
            keywords: ['ai', leaf.parent, leaf.id],
          ),
      for (final entry in dataDestinations.entries)
        for (final leaf in entry.value)
          AppNavItem(
            path: '${entry.key}?part=${leaf.id}',
            labelKey: leaf.labelKey,
            icon: leaf.icon,
            keywords: [entry.key.substring(1), leaf.id],
          ),
      const AppNavItem(
        path: '/settings?section=feedback',
        labelKey: 'feedbackCenter.title',
        icon: LucideIcons.messagesSquare,
        keywords: ['feedback', 'bug', '意见反馈', '回饋', 'フィードバック', '问题', '建议'],
      ),
      const AppNavItem(
        path: '/settings?section=storage',
        labelKey: 'storage.title',
        icon: LucideIcons.hardDrive,
        keywords: ['storage', 'cleanup', 'disk', '存储管理', '清理', '垃圾', '儲存空間', '清理快取', 'ストレージ', 'クリーンアップ'],
      ),
    ];

/// Returns true when [itemPath] matches the active [currentLocation] / [currentPath].
bool matchesNavLocation(
  String itemPath,
  String currentLocation,
  String currentPath,
) {
  if (currentLocation == itemPath) return true;
  final itemUri = Uri.tryParse(itemPath);
  final curUri = Uri.tryParse(currentLocation);
  if (itemUri == null || curUri == null) return currentPath == itemPath;

  final itemSec = itemUri.queryParameters['section'];
  if (itemUri.path == '/replies' &&
      (itemSec == 'replies' || itemSec == 'qq_menu') &&
      (curUri.path == '/replies' || curUri.path == '/qq-official')) {
    final section = curUri.queryParameters['section'] ??
        (curUri.path == '/qq-official' ? 'qq_menu' : 'replies');
    return isQqReplySection(section) == (itemSec == 'qq_menu');
  }
  if (itemUri.path != curUri.path) return false;
  if (dataDestinations.containsKey(itemUri.path)) {
    final part = itemUri.queryParameters['part'];
    return part == null || part == curUri.queryParameters['part'];
  }
  if (itemSec == null) {
    return curUri.queryParameters['section'] == null;
  }
  final curSec = curUri.queryParameters['section'];
  if (itemUri.path == '/ai') {
    final active = aiDestination(curSec, curUri.queryParameters['part']);
    final part = itemUri.queryParameters['part'];
    return itemSec == active.parent && (part == null || active.id == part);
  }
  return curSec == itemSec;
}

/// Returns true when [group] owns [currentLocation] / [currentPath].
bool navGroupContainsLocation(
  AppNavGroup group,
  String currentLocation,
  String currentPath,
) {
  if (currentPath == group.hubPath) return true;
  if (group.id == 'replies' && currentPath == '/qq-official') return true;
  return group.children.any(
    (c) => matchesNavLocation(c.path, currentLocation, currentPath),
  );
}

/// The collapsible group behind a first-level [item], if it has one.
AppNavGroup? navGroupForItem(AppNavItem item) {
  for (final group in appAllModuleGroups) {
    if (group.hubPath == item.path) return group;
  }
  return null;
}

/// Returns the owning module group id for [currentLocation], if any.
String? navGroupIdForLocation(String currentLocation, String currentPath) {
  for (final group in appAllModuleGroups) {
    if (navGroupContainsLocation(group, currentLocation, currentPath)) {
      return group.id;
    }
  }
  return null;
}
