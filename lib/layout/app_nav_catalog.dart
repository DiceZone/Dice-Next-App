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

/// 4 primary destinations pinned in the mobile floating bottom bar.
const List<AppNavItem> appPrimaryNavItems = [
  AppNavItem(
    path: '/',
    labelKey: 'nav.dashboard',
    shortKey: 'app.tab_overview',
    icon: LucideIcons.layoutGrid,
    keywords: ['dashboard', 'overview', 'stats', '概览', '状态'],
  ),
  AppNavItem(
    path: '/chat',
    labelKey: 'app.chat_title',
    shortKey: 'app.tab_chat',
    icon: LucideIcons.messageCircle,
    keywords: ['chat', 'playground', 'dice', 'roll', '聊天', '指令测试', '群聊', '私聊'],
  ),
  AppNavItem(
    path: '/runtime-logs',
    labelKey: 'app.runtime_logs',
    shortKey: 'app.tab_logs',
    icon: LucideIcons.terminal,
    keywords: ['logs', 'console', 'runtime', '日志', '程序日志', '控制台'],
  ),
  AppNavItem(
    path: '/extensions',
    labelKey: 'nav.ext_mgmt',
    shortKey: 'app.tab_extensions',
    icon: LucideIcons.boxes,
    keywords: ['extensions', 'plugins', 'rules', 'decks', '扩展', '插件', '规则', '牌堆'],
  ),
];

/// Primary direct items shown at the top of the wide desktop rail (above the
/// collapsible `扩展管理` group).
const List<AppNavItem> appDesktopPrimaryDirectItems = [
  AppNavItem(
    path: '/',
    labelKey: 'nav.dashboard',
    shortKey: 'app.tab_overview',
    icon: LucideIcons.layoutGrid,
    keywords: ['dashboard', 'overview', 'stats', '概览', '状态'],
  ),
  AppNavItem(
    path: '/chat',
    labelKey: 'app.chat_title',
    shortKey: 'app.tab_chat',
    icon: LucideIcons.messageCircle,
    keywords: ['chat', 'playground', 'dice', 'roll', '聊天', '指令测试', '群聊', '私聊'],
  ),
  AppNavItem(
    path: '/runtime-logs',
    labelKey: 'app.runtime_logs',
    shortKey: 'app.tab_logs',
    icon: LucideIcons.terminal,
    keywords: ['logs', 'console', 'runtime', '日志', '程序日志', '控制台'],
  ),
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

/// Module group 2: Advanced Replies & QQ Official (`高级回复`)
const AppNavGroup appRepliesGroup = AppNavGroup(
  id: 'replies',
  hubPath: '/replies',
  labelKey: 'nav.replies',
  icon: LucideIcons.messageSquareText,
  defaultChildPath: '/replies?section=replies',
  children: [
    AppNavItem(
      path: '/replies?section=replies',
      labelKey: 'nav.custom_replies',
      icon: LucideIcons.messageSquareText,
      keywords: ['replies', 'custom', '自定义回复', '关键词'],
    ),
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
      labelKey: 'app_native.nav_ext.qq_menu',
      icon: LucideIcons.menu,
      keywords: ['qq', 'official', 'menu', '官机菜单', 'QQ官方菜单'],
    ),
    AppNavItem(
      path: '/replies?section=qq_panel',
      labelKey: 'app_native.nav_ext.qq_panel',
      icon: LucideIcons.layoutPanelTop,
      keywords: ['qq', 'official', 'panel', '指令面板', '按钮面板'],
    ),
    AppNavItem(
      path: '/replies?section=qq_card',
      labelKey: 'app_native.nav_ext.qq_card',
      icon: LucideIcons.fileImage,
      keywords: ['qq', 'official', 'card', 'markdown', '消息卡片', '图文'],
    ),
    AppNavItem(
      path: '/replies?section=poke',
      labelKey: 'commands.text_labels.poke',
      icon: LucideIcons.hand,
      keywords: ['poke', '戳一戳'],
    ),
    AppNavItem(
      path: '/replies?section=broadcast',
      labelKey: 'app_native.ui.replies_commands_help.s037',
      icon: LucideIcons.megaphone,
      keywords: ['broadcast', '广播', '触发式广播'],
    ),
    AppNavItem(
      path: '/replies?section=tester',
      labelKey: 'app_native.ui.replies_commands_help.s041',
      icon: LucideIcons.flaskConical,
      keywords: ['test', 'match', '匹配测试', '触发匹配测试器'],
    ),
  ],
);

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
      labelKey: 'app_native.ai_cfg.cat_chat',
      icon: LucideIcons.messageSquare,
      keywords: ['ai', 'chat', 'vision', 'speech', '对话设置', '识图', '语音'],
    ),
    AppNavItem(
      path: '/ai?section=npc',
      labelKey: 'app_native.ai_cfg.cat_npc',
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
      labelKey: 'app_native.ai_cfg.cat_knowledge',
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
      keywords: ['game logs', 'sessions', '跑团记录'],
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

const List<AppNavGroup> appAllModuleGroups = [
  appExtensionsGroup,
  appRepliesGroup,
  appAiGroup,
  appDataGroup,
];

/// Flat list of module entries shown in the narrow-screen Drawer.
const List<AppNavItem> appDrawerModuleItems = [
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
  AppNavItem(
    path: '/ai',
    labelKey: 'nav.ai',
    icon: LucideIcons.sparkles,
    keywords: ['ai', '人工智能'],
  ),
  AppNavItem(
    path: '/data',
    labelKey: 'nav.data_mgmt',
    icon: LucideIcons.database,
    keywords: ['data', '数据管理'],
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
      ...appPrimaryNavItems,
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
      ...appRepliesGroup.children,
      ...appAiGroup.children,
      const AppNavItem(
        path: '/data',
        labelKey: 'nav.data_mgmt',
        icon: LucideIcons.database,
        keywords: ['data', '数据管理', '群组', '玩家', '文件'],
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

  if (itemUri.path != curUri.path) {
    // `/qq-official` maps to `/replies?section=qq_menu`.
    if (curUri.path == '/qq-official' && itemPath == '/replies?section=qq_menu') {
      return true;
    }
    return false;
  }
  final itemSec = itemUri.queryParameters['section'];
  if (itemSec == null) {
    return curUri.queryParameters['section'] == null;
  }
  final curSec = curUri.queryParameters['section'];
  if (curSec != null) return curSec == itemSec;
  // Plain `/ai` defaults to `models`; plain `/replies` defaults to `replies`.
  if (itemUri.path == '/ai' && itemSec == 'models') return true;
  if (itemUri.path == '/replies' && itemSec == 'replies') return true;
  return false;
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

/// Returns the owning module group id for [currentLocation], if any.
String? navGroupIdForLocation(String currentLocation, String currentPath) {
  for (final group in appAllModuleGroups) {
    if (navGroupContainsLocation(group, currentLocation, currentPath)) {
      return group.id;
    }
  }
  return null;
}
