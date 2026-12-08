import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class AppLanguage {
  const AppLanguage({
    required this.code,
    required this.label,
    required this.locale,
  });

  final String code;
  final String label;
  final Locale locale;
}

const List<AppLanguage> supportedAppLanguages = [
  AppLanguage(
    code: 'zh-Hans',
    label: '简体中文',
    locale: Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
  ),
  AppLanguage(
    code: 'zh-Hant',
    label: '繁體中文',
    locale: Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  ),
  AppLanguage(
    code: 'en',
    label: 'English',
    locale: Locale('en'),
  ),
  AppLanguage(
    code: 'ja',
    label: '日本語',
    locale: Locale('ja'),
  ),
];

AppLanguage languageFromCode(String? code) {
  for (final lang in supportedAppLanguages) {
    if (lang.code == code) return lang;
  }
  return supportedAppLanguages.first;
}

String languageCodeFromLocale(Locale locale) {
  if (locale.languageCode == 'zh') {
    if (locale.scriptCode == 'Hant' ||
        locale.countryCode == 'TW' ||
        locale.countryCode == 'HK' ||
        locale.countryCode == 'MO') {
      return 'zh-Hant';
    }
    return 'zh-Hans';
  }
  if (locale.languageCode == 'ja') return 'ja';
  if (locale.languageCode == 'en') return 'en';
  return 'zh-Hans';
}

/// Shared i18n engine backed directly by `Dice-Next-WebUI/src/i18n/locales/*.json`
/// synced into `assets/i18n/`, plus a thin native-app overlay ONLY for native
/// client features (e.g. external WebUI switch, Android keep-alive, chat tab).
class AppLocalizations {
  AppLocalizations(
    this.locale, {
    Map<String, dynamic>? catalog,
    Map<String, dynamic>? fallbackCatalog,
  })  : languageCode = languageCodeFromLocale(locale),
        _catalog = catalog ?? const {},
        _fallbackCatalog = fallbackCatalog ?? const {};

  final Locale locale;
  final String languageCode;
  final Map<String, dynamic> _catalog;
  final Map<String, dynamic> _fallbackCatalog;

  static final Map<String, Map<String, dynamic>> _cache = {};

  /// The catalog the app most recently loaded; read by [appTr].
  static AppLocalizations? current;

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        AppLocalizations(
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
          catalog: _cache['zh-Hans'],
          fallbackCatalog: _cache['zh-Hans'],
        );
  }

  static Future<Map<String, dynamic>> _loadCatalog(String code) async {
    final existing = _cache[code];
    if (existing != null) return existing;
    try {
      final raw = await rootBundle.loadString('assets/i18n/$code.json');
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        // App-only copy lives in assets/i18n/app/ so syncing the WebUI
        // catalogs never overwrites it; it is read as `app_native.*`.
        try {
          final own = jsonDecode(
              await rootBundle.loadString('assets/i18n/app/$code.json'));
          if (own is Map<String, dynamic>) decoded['app_native'] = own;
        } catch (_) {}
        _cache[code] = decoded;
        return decoded;
      }
    } catch (_) {}
    return const {};
  }

  /// Preloads all 4 official WebUI JSON catalogs into memory so app startup
  /// and language switching render instantaneously with zero blank frames.
  static Future<void> preloadAll() async {
    await Future.wait([
      for (final lang in supportedAppLanguages) _loadCatalog(lang.code),
    ]);
  }

  static String? _lookupNested(Map<String, dynamic> map, String key) {
    if (map.isEmpty) return null;
    final direct = map[key];
    if (direct is String) return direct;
    final parts = key.split('.');
    dynamic cur = map;
    for (final p in parts) {
      if (cur is Map<String, dynamic> && cur.containsKey(p)) {
        cur = cur[p];
      } else {
        return null;
      }
    }
    return cur is String ? cur : null;
  }

  String t(String key, [Map<String, String>? params]) {
    final overlay = _nativeOverlay[languageCode] ?? const {};
    final overlayZh = _nativeOverlay['zh-Hans']!;

    String? value = overlay[key] ??
        _lookupNested(_catalog, key) ??
        _lookupNested(_fallbackCatalog, key) ??
        overlayZh[key];

    value ??= key;
    if (params != null) {
      params.forEach((k, v) {
        value = value!
            .replaceAll('{{$k}}', v)
            .replaceAll('{$k}', v);
      });
    }
    return value!;
  }

  /// Minimal native-app overlay ONLY for keys that do not exist in WebUI JSON
  /// (plus fast fallback for synchronous test construction).
  static const Map<String, Map<String, String>> _nativeOverlay = {
    'zh-Hans': {
      'app.title': 'Dice!Next',
      'app.tab_overview': '概览',
      'app.tab_chat': '聊天',
      'app.tab_logs': '日志',
      'app.tab_extensions': '扩展',
      'app.runtime_logs': '程序日志',
      'app.runtime_logs_desc': '核心实时运行输出与诊断信息',
      'app.chat_title': '聊天',
      'app.chat_all': '全部',
      'app.chat_groups': '群聊',
      'app.chat_private': '私聊',
      'app.chat_ai': 'AI',
      'app.chat_bot_switch': '切换当前机器人',
      'app.chat_bot_default': '默认测试模式',
      'app.chat_bot_scoped_settings': '基础设置（当前账号作用域）',
      'app.chat_open_adapters': '平台连接设置',
      'app.chat_room_settings': '会话设置',
      'app.chat_group_settings': '群组设置',
      'app.chat_player_settings': '玩家详情与设置',
      'app.chat_playground': '测试台',
      'app.chat_test_group': '群测试',
      'app.chat_test_private': '用户测试',
      'app_native.chat.search_conversations': '搜索群聊或用户…',
      'app.chat_empty_select': '从左侧选择会话开始聊天或测试指令',
      'app.chat_real_send_hint': '输入消息发送到当前群聊 / 私聊…',
      'app.chat_no_messages': '暂无历史消息，可点右上角拉取历史或直接发送',
      'app.chat_fetch_history': '拉取历史消息',
      'app.drawer_core_status': '核心实例',
      'header.panel_title': '管理面板',
      'header.connected': '已连接',
      'header.disconnected': '未连接',
      'header.connecting': '连接中…',
      'header.toggle_theme': '切换主题',
      'header.theme_auto': '自动',
      'header.theme_light': '浅色',
      'header.theme_dark': '深色',
      'header.open_browser': '在浏览器打开',
      'header.logout': '退出登录',
      'header.switch_core': '切换核心地址',
      'header.search_placeholder': '搜索页面、功能或设置…',
      'header.search_empty': '没有匹配的结果',
      'header.language': '语言',
      'header.collapse_sidebar': '收起侧栏',
      'header.expand_sidebar': '展开侧栏',
      'banner.disconnected': '与核心连接中断，正在等待恢复或请手动重试',
      'core.connect_title': '连接到 Dice!Next 核心',
      'core.connect_desc': '输入本地或远程 Dice!Next 核心地址（默认 http://127.0.0.1:18088）',
      'core.url_label': '核心地址',
      'core.url_hint': 'http://127.0.0.1:18088',
      'core.url_invalid': '请输入有效的 http:// 或 https:// 地址',
      'core.connect_btn': '连接核心',
      'core.unreachable_title': '无法连接到核心',
      'core.unreachable_desc': '请确认 Dice!Next 核心已经启动，并检查地址与端口是否正确。',
      'core.change_url': '修改地址',
      'auth.show_password': '显示密码',
      'auth.hide_password': '隐藏密码',
      'auth.setup_on_device_title': '请先在本机完成初始口令设置',
      'auth.setup_on_device_desc': '当前实例尚未设置管理口令。出于安全要求，首次设置必须先在运行核心的本机完成。',
      'auth.setup_on_device_hint': '在本机打开 Dice!Next 或访问 http://127.0.0.1:18088 完成设置后，点击下方按钮重试。',
      'auth.setup_on_device_retry': '重新检查',
      'common.paste': '粘贴',
      'common.copy': '复制',
      'common.copied': '已复制到剪贴板',
      'common.none': '暂无',
      'common.name': '名称',
      'common.reload': '重载',
      'common.saved': '已保存',
      'common.search': '搜索…',
      'common.load_fail': '加载失败',
      'common.operation_fail': '操作失败',
      'common.test_success': '测试成功',
      'common.test_fail': '测试失败',
      'auth.rate_limited': '尝试过于频繁，请稍后再试',
      'image_resources.title': '文件管理',
      'image_resources.images': '图片资源',
      'image_resources.official_host': '官机图床',
      'mcp.title': 'MCP 服务',
      'backup.create_btn': '创建备份',
      'adapters.status_connected': '已连接',
      'adapters.status_connecting': '连接中',
      'adapters.status_disconnected': '已断开',
      'adapters.status_timeout': '连接超时',
      'adapters.enabled': '启用状态',
      'adapters.type': '适配器类型',
      'adapters.mode': '连接模式',
      'adapters.detail_mode': '连接模式',
      'adapters.detail_endpoint': '连接地址',
      'adapters.token': 'Access Token（可选）',
      'adapters.app_id': 'AppID',
      'adapters.app_secret': 'AppSecret',
      'adapters.test': '测试连接',
      'adapters.reconnect': '重新连接',
      'adapters.delete_confirm': '确定删除此平台连接？',
      'settings.master_inherit': '继承全局管理员',
      'settings.friend_policy': '好友申请处理',
      'settings.group_invite_policy': '加群邀请处理',
      'settings.policy_manual': '人工处理',
      'settings.policy_accept': '全部同意',
      'settings.policy_keyword': '关键词校验',
      'settings.policy_reject': '全部拒绝',
      'settings.group_reject_blacklist': '拒绝黑名单邀请',
      'settings.group_reject_nonfriend': '拒绝非好友邀群',
      'settings.quote_reply_title': '引用投掷对象发言',
      'settings.auto_card_title': '自动卡面（HP/SAN 摘要）',
      'settings.respond_self_title': '响应自身发言',
      'settings.roll_reason_off_title': '关闭掷骰原因提示',
      'settings.forward_long_title': '长消息合并转发',
      'settings.reply_segment_title': '长回复分段发送',
      'settings.autostart_title': '开机自启动',
      'dashboard.min_level': '最低显示级别',
      'dashboard.search_logs': '搜索内容、模块、插件或 msgID',
      'dashboard.diagnostic_details': '诊断详情',
      'dashboard.back_to_latest': '回到最新',
      'dashboard.physical': '物理核心',
      'dashboard.logical': '逻辑核心',
      'settings.network_section': '网络与外部 WebUI 访问',
      'settings.network_desc': '控制监听地址、端口以及是否允许局域网/外部浏览器访问内置 WebUI。',
      'settings.allow_external_webui': '允许外部 WebUI 访问',
      'settings.allow_external_desc': '开启后其他设备可通过局域网地址在浏览器中使用现有 WebUI（需口令）；关闭立即生效并断开已有外部实时连接，本机 App 与机器人协议不受影响。',
      'settings.external_enabled_badge': '已开启',
      'settings.external_disabled_badge': '已关闭',
      'settings.external_need_password_hint': '尚未设置管理口令：请先在面板密码中设置口令，外部浏览器才可登录访问。',
      'settings.listen_host': '监听地址',
      'settings.listen_port': '监听端口',
      'settings.lan_urls': '局域网 WebUI 地址',
      'settings.local_only_hint': '当前仅监听本机（127.0.0.1），局域网其他设备无法访问',
      'settings.external_webui_note': '外部浏览器可通过上述局域网地址使用现有 WebUI（需输入管理口令）。',
      'settings.external_webui_off_note': '外部 WebUI 已关闭，其他设备无法访问管理面板。重新打开后原口令继续有效。',
      'settings.restart_required': '已保存，重启核心后生效。',
      'settings.restart_now': '立即重启核心',
      'settings.restarting': '正在重启核心…',
      'settings.app_section': '外观与语言',
      'settings.app_desc': '调整主题配色与界面语言，立即生效。',
      'settings.theme': '主题外观',
      'settings.theme_system': '跟随系统',
      'settings.theme_light': '浅色',
      'settings.theme_dark': '深色',
      'settings.language': '界面语言',
      'settings.core_section': '核心连接',
      'settings.core_desc': '管理多个 Dice!Next 核心连接与备注，支持一键切换。',
      'settings.current_core': '当前核心',
      'settings.client_group': '客户端与面板',
      'settings.switch_core': '切换核心',
      'settings.features_title': '功能设置',
      'settings.sec_approval': '添加审批',
      'settings.sec_event_response': '事件响应',
      'settings.sec_auto_cleanup': '自动清理',
      'settings.sec_approval_events': '添加审批',
      'settings.sec_runtime_maint': '运行与维护',
      'settings.sec_network_security': '网络与安全',
      'settings.add_prefix': '添加指令前缀',
      'settings.prefix_hint': '输入单个指令前缀，例如 . 或 !',
      'core.saved_connections': '已保存的核心连接',
      'core.add_connection': '添加核心连接',
      'core.edit_connection': '编辑核心连接',
      'core.delete_connection': '删除此连接',
      'core.remark_label': '连接备注',
      'core.remark_hint': '例如：本机核心、云服务器、测试服',
      'core.password_optional_label': '管理面板密码（可选）',
      'core.password_optional_hint': '留空则切换后手动输入；填写后切换时自动登录',
      'core.connections_footer': '点击连接会先检查核心是否可用，检查通过后切换。点击右侧图标可编辑连接。',
      'core.switch_failed': '无法连接目标核心，已保留当前连接。',
      'settings.panel_password_title': '管理面板密码',
      'settings.panel_password_desc': '设置后，登录管理面板需要验证此密码；留空保存可关闭登录验证。',
      'settings.panel_password_status': '当前状态',
      'settings.panel_password_on': '已启用',
      'settings.panel_password_off': '未设置',
      'settings.panel_password_placeholder': '输入新密码（8–64 位，含大小写字母、数字与半角符号）',
      'settings.panel_password_hint': '新密码需包含大写、小写字母、数字和半角特殊符号，修改或清除后会令现有会话失效。',
      'settings.password_updated': '管理口令已保存',
      'settings.log_title': '日志记录模式',
      'settings.log_desc': '调整后端日志输出级别与原始协议报文日志开关。',
      'settings.log_level': '日志记录级别',
      'settings.log_raw': '记录原始协议报文（Raw）',
      'settings.log_raw_desc': '开启后会输出完整的底层平台事件与接口报文，便于排查适配器问题。',
      'settings.android_keepalive_section': 'Android 本地核心与保活',
      'settings.android_core_running': '本地核心服务运行中',
      'settings.android_core_stopped': '本地核心尚未就绪',
      'settings.android_native_missing': '未检测到 libdice-next.so，请安装完整 Android 包',
      'settings.android_battery_ignored': '已加入电池优化白名单',
      'settings.android_battery_not_ignored': '尚未忽略电池优化（后台可能被系统清理）',
      'settings.android_battery_btn': '申请后台保活',
      'about.intro_body': '是一个面向桌面角色扮演游戏（TRPG）的自托管骰子机器人。原版 Dice! 由 w4123（溯洄）等开发者为酷Q平台打造。Dice!Next 是基于 C++20 与现代化管理界面从零编写的致敬重写版本，保留熟悉的指令与 Lua/JS 生态，并提供多平台接入与跨平台原生客户端体验。',
      'about.license_line': '开源协议：AGPL v3.0 ｜ 原版版权归属 © Dice-Developer-Team',
      'about.direct_core_notice': '一键安装需要通过完整发行包启动器（Windows 的 dice-next.exe 或 Linux/macOS 的 start.sh / dice-next）运行。直接运行核心二进制时仅支持检查与下载更新。',
      'about.app_version': '客户端版本',
      'about.core_version': '核心版本',
      'about.version_title': '版本信息',
      'about.backend_framework': '后端框架',
      'about.frontend_framework': '客户端框架',
      'about.update_section': '核心更新',
      'about.current_version': '当前版本',
      'about.latest_version': '最新版本',
      'about.update_target': '更新目标',
      'about.update_source': '当前更新源',
      'about.last_checked': '上次检查',
      'about.not_checked': '尚未检查',
      'about.package': '更新包',
      'about.update_available': '发现新版本',
      'about.up_to_date': '已是最新',
      'about.check_update': '立即检查',
      'about.download_update': '下载更新',
      'about.update_install': '安装并重启',
      'about.cancel_update': '取消',
      'about.phase_checking': '正在检查更新…',
      'about.phase_connecting': '正在连接下载源…',
      'about.phase_downloading': '正在下载更新…',
      'about.phase_verifying': '正在校验完整性…',
      'about.phase_preparing': '正在准备安装…',
      'about.phase_ready': '已下载就绪',
      'about.phase_installing': '正在安装并重启…',
      'about.phase_cancelling': '正在取消…',
      'about.phase_error': '更新出错',
    },
    'zh-Hant': {
      'app.tab_overview': '概覽',
      'app.tab_chat': '聊天',
      'app.tab_logs': '日誌',
      'app.tab_extensions': '擴充',
      'app.runtime_logs': '程式日誌',
      'app.runtime_logs_desc': '核心即時執行輸出與診斷資訊',
      'app.chat_title': '聊天',
      'app.chat_all': '全部',
      'app.chat_groups': '群聊',
      'app.chat_private': '私聊',
      'app.chat_ai': 'AI',
      'app.chat_bot_switch': '切換目前機器人',
      'app.chat_bot_default': '預設測試模式',
      'app.chat_bot_scoped_settings': '基礎設定（目前帳號作用域）',
      'app.chat_open_adapters': '平台連線設定',
      'app.chat_room_settings': '工作階段設定',
      'app.chat_group_settings': '群組設定',
      'app.chat_player_settings': '玩家詳情與設定',
      'app.chat_playground': '測試台',
      'app.chat_test_group': '群測試',
      'app.chat_test_private': '使用者測試',
      'app_native.chat.search_conversations': '搜尋群聊或使用者…',
      'app.chat_empty_select': '從左側選擇會話開始聊天或測試指令',
      'app.chat_real_send_hint': '輸入訊息傳送到目前群聊 / 私聊…',
      'app.chat_no_messages': '暫無歷史訊息',
      'app.chat_fetch_history': '拉取歷史訊息',
      'header.theme_auto': '自動',
      'header.theme_light': '淺色',
      'header.theme_dark': '深色',
      'header.open_browser': '在瀏覽器開啟',
      'header.switch_core': '切換核心位址',
      'header.search_placeholder': '搜尋頁面、功能或設定…',
      'header.search_empty': '沒有符合的結果',
      'header.language': '語言',
      'header.collapse_sidebar': '收合側欄',
      'header.expand_sidebar': '展開側欄',
      'settings.network_section': '網路與外部 WebUI 存取',
      'settings.allow_external_webui': '允許外部 WebUI 存取',
      'settings.external_enabled_badge': '已開啟',
      'settings.external_disabled_badge': '已關閉',
      'settings.app_section': '外觀與語言',
      'settings.theme': '主題外觀',
      'settings.theme_system': '跟隨系統',
      'settings.theme_light': '淺色',
      'settings.theme_dark': '深色',
      'settings.language': '介面語言',
      'settings.core_section': '核心連線',
      'settings.client_group': '用戶端與面板',
      'settings.switch_core': '切換核心',
      'settings.features_title': '功能設定',
      'settings.sec_approval': '新增審批',
      'settings.sec_event_response': '事件回應',
      'settings.sec_auto_cleanup': '自動清理',
      'settings.sec_approval_events': '新增審批',
      'settings.sec_runtime_maint': '執行與維護',
      'settings.sec_network_security': '網路與安全',
      'settings.add_prefix': '新增指令前綴',
      'settings.prefix_hint': '輸入單個指令前綴，例如 . 或 !',
      'core.saved_connections': '已儲存的核心連線',
      'core.add_connection': '新增核心連線',
      'core.edit_connection': '編輯核心連線',
      'core.delete_connection': '刪除此連線',
      'core.remark_label': '連線備註',
      'core.remark_hint': '例如：本機核心、雲端伺服器',
      'core.password_optional_label': '管理面板密碼（可選）',
      'core.password_optional_hint': '留空則切換後手動登入；填寫後自動登入',
      'core.connections_footer': '點選連線後會先檢查核心是否可用，檢查通過後切換。點選右側圖示可編輯連線。',
      'core.switch_failed': '無法連線到目標核心，已保留目前的連線。',
      'settings.panel_password_title': '管理面板密碼',
      'settings.log_title': '日誌記錄模式',
      'image_resources.title': '檔案管理',
      'image_resources.images': '圖片資源',
      'image_resources.official_host': '官機圖床',
      'mcp.title': 'MCP 服務',
      'backup.create_btn': '建立備份',
      'common.copy': '複製',
      'common.name': '名稱',
      'common.reload': '重新載入',
      'common.saved': '已儲存',
      'common.search': '搜尋…',
      'adapters.status_connected': '已連線',
      'adapters.status_connecting': '連線中',
      'adapters.status_disconnected': '已中斷',
      'adapters.status_timeout': '連線逾時',
      'adapters.enabled': '啟用狀態',
      'adapters.type': '適配器類型',
      'adapters.mode': '連線模式',
      'adapters.detail_mode': '連線模式',
      'adapters.detail_endpoint': '連線位址',
      'adapters.test': '測試連線',
      'adapters.reconnect': '重新連線',
    },
    'en': {
      'app.title': 'Dice!Next',
      'app.tab_overview': 'Overview',
      'app.tab_chat': 'Chat',
      'app.tab_logs': 'Logs',
      'app.tab_extensions': 'Extensions',
      'app.runtime_logs': 'Runtime Logs',
      'app.runtime_logs_desc': 'Live core log stream and diagnostics',
      'app.chat_title': 'Chat',
      'app.chat_all': 'All',
      'app.chat_groups': 'Groups',
      'app.chat_private': 'Direct',
      'app.chat_ai': 'AI',
      'app.chat_bot_switch': 'Switch Active Bot',
      'app.chat_bot_default': 'Simulator Mode',
      'app.chat_bot_scoped_settings': 'Settings (This Bot Scope)',
      'app.chat_open_adapters': 'Adapter Connections',
      'app.chat_room_settings': 'Chat Settings',
      'app.chat_group_settings': 'Group Settings',
      'app.chat_player_settings': 'Player Settings',
      'app.chat_playground': 'Playground',
      'app.chat_test_group': 'Group test',
      'app.chat_test_private': 'User test',
      'app_native.chat.search_conversations': 'Search groups or users…',
      'app.chat_empty_select': 'Select a conversation on the left to chat or test commands',
      'app.chat_real_send_hint': 'Send a message to this chat…',
      'app.chat_no_messages': 'No messages yet. Pull history or send a message below.',
      'app.chat_fetch_history': 'Fetch History',
      'app.drawer_core_status': 'Core Instance',
      'header.panel_title': 'Admin Panel',
      'header.connected': 'Connected',
      'header.disconnected': 'Disconnected',
      'header.connecting': 'Connecting…',
      'header.toggle_theme': 'Toggle theme',
      'header.theme_auto': 'Auto',
      'header.theme_light': 'Light',
      'header.theme_dark': 'Dark',
      'header.open_browser': 'Open in Browser',
      'header.logout': 'Log out',
      'header.switch_core': 'Change Core URL',
      'header.search_placeholder': 'Search pages, features, or settings...',
      'header.search_empty': 'No matching results',
      'header.language': 'Language',
      'header.collapse_sidebar': 'Collapse sidebar',
      'header.expand_sidebar': 'Expand sidebar',
      'banner.disconnected': 'Connection to core lost. Waiting to reconnect or retry manually.',
      'core.connect_title': 'Connect to Dice!Next Core',
      'core.connect_desc': 'Enter local or remote Dice!Next core URL (default http://127.0.0.1:18088)',
      'core.url_label': 'Core URL',
      'core.url_hint': 'http://127.0.0.1:18088',
      'core.url_invalid': 'Enter a valid http:// or https:// URL',
      'core.connect_btn': 'Connect',
      'core.unreachable_title': 'Cannot reach Dice!Next core',
      'core.unreachable_desc': 'Make sure the Dice!Next core process is running and check the address and port.',
      'core.change_url': 'Change URL',
      'auth.show_password': 'Show password',
      'auth.hide_password': 'Hide password',
      'auth.setup_on_device_title': 'Finish Initial Setup on Host Device',
      'auth.setup_on_device_desc': 'No admin password is set yet. First-time setup must be completed on the device running the core.',
      'auth.setup_on_device_hint': 'Open Dice!Next locally on the host or visit http://127.0.0.1:18088, then retry below.',
      'auth.setup_on_device_retry': 'Check again',
      'common.paste': 'Paste',
      'common.copy': 'Copy',
      'common.copied': 'Copied to clipboard',
      'common.none': 'None',
      'common.name': 'Name',
      'common.reload': 'Reload',
      'common.saved': 'Saved',
      'common.search': 'Search...',
      'common.load_fail': 'Load failed',
      'common.operation_fail': 'Operation failed',
      'common.test_success': 'Test succeeded',
      'common.test_fail': 'Test failed',
      'auth.rate_limited': 'Too many attempts, try again later',
      'image_resources.title': 'File Management',
      'image_resources.images': 'Image Resources',
      'image_resources.official_host': 'Official bot images',
      'mcp.title': 'MCP Service',
      'backup.create_btn': 'Create Backup',
      'adapters.status_connected': 'Connected',
      'adapters.status_connecting': 'Connecting',
      'adapters.status_disconnected': 'Disconnected',
      'adapters.status_timeout': 'Timed out',
      'adapters.enabled': 'Enabled',
      'adapters.type': 'Adapter Type',
      'adapters.mode': 'Connection Mode',
      'adapters.detail_mode': 'Connection Mode',
      'adapters.detail_endpoint': 'Endpoint',
      'adapters.token': 'Access Token (optional)',
      'adapters.app_id': 'App ID',
      'adapters.app_secret': 'App Secret',
      'adapters.test': 'Test Connection',
      'adapters.reconnect': 'Reconnect',
      'adapters.delete_confirm': 'Delete this adapter?',
      'settings.master_inherit': 'Inherit global masters',
      'settings.friend_policy': 'Friend requests',
      'settings.group_invite_policy': 'Group invitations',
      'settings.policy_manual': 'Manual',
      'settings.policy_accept': 'Accept all',
      'settings.policy_keyword': 'Keyword check',
      'settings.policy_reject': 'Reject all',
      'settings.group_reject_blacklist': 'Reject blacklisted invites',
      'settings.group_reject_nonfriend': 'Reject non-friend group invites',
      'settings.quote_reply_title': 'Quote trigger message',
      'settings.auto_card_title': 'Auto character card summary',
      'settings.respond_self_title': 'Respond to self messages',
      'settings.roll_reason_off_title': 'Hide roll reason',
      'settings.forward_long_title': 'Forward long replies',
      'settings.reply_segment_title': 'Split long replies',
      'settings.autostart_title': 'Launch at login',
      'dashboard.min_level': 'Minimum display level',
      'dashboard.search_logs': 'Search content, module, plugin or msgID',
      'dashboard.diagnostic_details': 'Diagnostic details',
      'dashboard.back_to_latest': 'Back to latest',
      'dashboard.physical': 'physical',
      'dashboard.logical': 'logical',
      'settings.network_section': 'Network & External WebUI',
      'settings.network_desc': 'Configure listening address, port, and external browser WebUI access.',
      'settings.allow_external_webui': 'Allow External WebUI',
      'settings.allow_external_desc': 'Allows other devices to open the WebUI over LAN with the panel password. Disabling disconnects external streams immediately without affecting this app or bots.',
      'settings.external_enabled_badge': 'Enabled',
      'settings.external_disabled_badge': 'Disabled',
      'settings.external_need_password_hint': 'No admin password is set yet. Set one in Panel Password before logging in externally.',
      'settings.listen_host': 'Listen Host',
      'settings.listen_port': 'Listen Port',
      'settings.lan_urls': 'LAN WebUI Addresses',
      'settings.local_only_hint': 'Listening on loopback only (127.0.0.1)',
      'settings.external_webui_note': 'Other devices can open the WebUI via these LAN addresses using the panel password.',
      'settings.external_webui_off_note': 'External WebUI is off. Other devices cannot reach the panel.',
      'settings.restart_required': 'Saved. Restart core to apply.',
      'settings.restart_now': 'Restart core now',
      'settings.restarting': 'Restarting core…',
      'settings.app_section': 'Appearance & Language',
      'settings.app_desc': 'Customize theme and display language immediately.',
      'settings.theme': 'Theme',
      'settings.theme_system': 'System',
      'settings.theme_light': 'Light',
      'settings.theme_dark': 'Dark',
      'settings.language': 'Language',
      'settings.core_section': 'Core Connection',
      'settings.core_desc': 'Manage multiple Dice!Next core connections with custom names.',
      'settings.current_core': 'Active Core',
      'settings.client_group': 'Client & Panel',
      'settings.switch_core': 'Switch Core',
      'settings.features_title': 'Feature Settings',
      'settings.sec_approval': 'Approvals',
      'settings.sec_event_response': 'Event Responses',
      'settings.sec_auto_cleanup': 'Auto Cleanup',
      'settings.sec_approval_events': 'Approvals',
      'settings.sec_runtime_maint': 'Runtime & Maintenance',
      'settings.sec_network_security': 'Network & Security',
      'settings.add_prefix': 'Add Command Prefix',
      'settings.prefix_hint': 'Enter a single prefix symbol, e.g. . or !',
      'core.saved_connections': 'Saved Connections',
      'core.add_connection': 'Add Core Connection',
      'core.edit_connection': 'Edit Core Connection',
      'core.delete_connection': 'Delete Connection',
      'core.remark_label': 'Remark / Name',
      'core.remark_hint': 'e.g. Local Core, Cloud Server',
      'core.password_optional_label': 'Panel Password (Optional)',
      'core.password_optional_hint': 'Leave blank to sign in manually after switching',
      'core.connections_footer': 'Select a connection to check the core before switching. Use the edit icon to change the connection.',
      'core.switch_failed': 'Cannot reach the selected core. Your current connection is still selected.',
      'settings.panel_password_title': 'Admin panel password',
      'settings.panel_password_desc': 'Once set, opening the admin panel requires this password. Save an empty value to disable login.',
      'settings.panel_password_status': 'Status',
      'settings.panel_password_on': 'Enabled',
      'settings.panel_password_off': 'Disabled',
      'settings.panel_password_placeholder': 'New password (8–64 chars with upper/lower/digit/symbol)',
      'settings.panel_password_hint': 'A new password must include uppercase, lowercase, a digit and an ASCII symbol.',
      'settings.password_updated': 'Admin password saved',
      'settings.log_title': 'Log Recording Mode',
      'settings.log_desc': 'Configure backend log level and raw protocol payload logging.',
      'settings.log_level': 'Recording level',
      'settings.log_raw': 'Log raw protocol frames',
      'settings.log_raw_desc': 'Outputs raw platform packets for adapter diagnostics.',
      'settings.android_keepalive_section': 'Android Local Core & Keep-Alive',
      'settings.android_core_running': 'Local core service is running',
      'settings.android_core_stopped': 'Local core is starting or stopped',
      'settings.android_native_missing': 'libdice-next.so not found; install the full Android package',
      'settings.android_battery_ignored': 'Exempt from battery optimizations',
      'settings.android_battery_not_ignored': 'Battery optimization is active',
      'settings.android_battery_btn': 'Allow Background Running',
      'about.intro_body': 'is a self-hosted dice bot for tabletop RPGs. Built from scratch in C++20 with a modern management panel and native cross-platform client.',
      'about.license_line': 'License: AGPL v3.0 | Original Copyright © Dice-Developer-Team',
      'about.direct_core_notice': 'One-click installation requires the package launcher (dice-next.exe on Windows, start.sh / dice-next on Linux/macOS).',
      'about.app_version': 'Client Version',
      'about.core_version': 'Core Version',
      'about.version_title': 'Version Info',
      'about.backend_framework': 'Backend Framework',
      'about.frontend_framework': 'Client Framework',
      'about.update_section': 'Updates',
      'about.current_version': 'Current Version',
      'about.latest_version': 'Latest version',
      'about.update_target': 'Update target',
      'about.update_source': 'Current source',
      'about.last_checked': 'Last checked',
      'about.not_checked': 'Not checked',
      'about.package': 'Package',
      'about.update_available': 'Update available',
      'about.up_to_date': 'Up to date',
      'about.check_update': 'Check now',
      'about.download_update': 'Download update',
      'about.update_install': 'Install and restart',
      'about.cancel_update': 'Cancel',
      'about.phase_checking': 'Checking…',
      'about.phase_connecting': 'Connecting…',
      'about.phase_downloading': 'Downloading…',
      'about.phase_verifying': 'Verifying…',
      'about.phase_preparing': 'Preparing…',
      'about.phase_ready': 'Ready to install',
      'about.phase_installing': 'Installing…',
      'about.phase_cancelling': 'Cancelling…',
      'about.phase_error': 'Error',
    },
    'ja': {
      'app.tab_overview': '概要',
      'app.tab_chat': 'チャット',
      'app.tab_logs': 'ログ',
      'app.tab_extensions': '拡張',
      'app.runtime_logs': 'プログラムログ',
      'app.runtime_logs_desc': 'コアのリアルタイム実行ログと診断情報',
      'app.chat_title': 'チャット',
      'app.chat_all': 'すべて',
      'app.chat_groups': 'グループ',
      'app.chat_private': '個別',
      'app.chat_ai': 'AI',
      'app.chat_bot_switch': 'ボットを切替',
      'app.chat_bot_default': 'テストモード',
      'app.chat_bot_scoped_settings': '基本設定（このボットの範囲）',
      'app.chat_open_adapters': 'プラットフォーム接続',
      'app.chat_room_settings': 'チャット設定',
      'app.chat_group_settings': 'グループ設定',
      'app.chat_player_settings': 'プレイヤー設定',
      'app.chat_playground': 'プレイグラウンド',
      'app.chat_test_group': 'グループテスト',
      'app.chat_test_private': 'ユーザーテスト',
      'app_native.chat.search_conversations': 'グループまたはユーザーを検索…',
      'header.theme_auto': '自動',
      'header.theme_light': 'ライト',
      'header.theme_dark': 'ダーク',
      'header.open_browser': 'ブラウザで開く',
      'header.switch_core': 'コア URL を変更',
      'header.search_placeholder': 'ページ・機能・設定を検索…',
      'settings.network_section': 'ネットワークと外部 WebUI',
      'settings.allow_external_webui': '外部 WebUI アクセスを許可',
      'settings.external_enabled_badge': '有効',
      'settings.external_disabled_badge': '無効',
      'settings.app_section': '外観と言語',
      'settings.core_section': 'コア接続',
      'settings.client_group': 'クライアントとパネル',
      'settings.switch_core': 'コアを切替',
      'settings.features_title': '機能設定',
      'settings.sec_approval': '追加承認',
      'settings.sec_event_response': 'イベント応答',
      'settings.sec_auto_cleanup': '自動クリーンアップ',
      'settings.sec_approval_events': '追加承認',
      'settings.sec_runtime_maint': '実行とメンテナンス',
      'settings.sec_network_security': 'ネットワークとセキュリティ',
      'settings.add_prefix': 'コマンド接頭辞を追加',
      'settings.prefix_hint': '単一の接頭辞を入力（例：. や !）',
      'core.saved_connections': '保存済みの接続',
      'core.add_connection': 'コア接続を追加',
      'core.edit_connection': 'コア接続を編集',
      'core.delete_connection': 'この接続を削除',
      'core.remark_label': '接続メモ',
      'core.remark_hint': '例：ローカルコア、クラウド',
      'core.password_optional_label': 'パネルパスワード（任意）',
      'core.password_optional_hint': '空欄の場合は切替後に手動ログイン',
      'core.connections_footer': '接続を選択すると、コアに接続できることを確認してから切り替えます。右のアイコンで接続設定を編集できます。',
      'core.switch_failed': '選択したコアに接続できません。現在の接続を維持します。',
      'settings.panel_password_title': '管理パネルのパスワード',
      'settings.log_title': 'ログ記録モード',
      'image_resources.title': 'ファイル管理',
      'image_resources.images': '画像リソース',
      'image_resources.official_host': '公式ボット画像',
      'mcp.title': 'MCP サービス',
      'backup.create_btn': 'バックアップ作成',
      'common.copy': 'コピー',
      'common.name': '名前',
      'common.reload': '再読み込み',
      'common.saved': '保存しました',
      'common.search': '検索…',
      'adapters.status_connected': '接続済み',
      'adapters.status_connecting': '接続中',
      'adapters.status_disconnected': '未接続',
      'adapters.status_timeout': 'タイムアウト',
      'adapters.enabled': '有効',
      'adapters.type': 'アダプター種別',
      'adapters.mode': '接続モード',
      'adapters.detail_mode': '接続モード',
      'adapters.detail_endpoint': '接続先',
      'adapters.test': '接続テスト',
      'adapters.reconnect': '再接続',
    },
  };
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return ['zh', 'en', 'ja'].contains(locale.languageCode);
  }

  @override
  Future<AppLocalizations> load(Locale locale) {
    final code = languageCodeFromLocale(locale);
    final cached = AppLocalizations._cache[code];
    final cachedZh = AppLocalizations._cache['zh-Hans'];
    if (cached != null && cachedZh != null) {
      return SynchronousFuture(
        AppLocalizations.current = AppLocalizations(
          locale,
          catalog: cached,
          fallbackCatalog: cachedZh,
        ),
      );
    }
    return Future.wait([
      AppLocalizations._loadCatalog(code),
      AppLocalizations._loadCatalog('zh-Hans'),
    ]).then(
      (results) => AppLocalizations.current = AppLocalizations(
        locale,
        catalog: results[0],
        fallbackCatalog: results[1],
      ),
    );
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

/// `context.tr('key')` for widget code: looks up the active language and
/// rebuilds the caller when the language changes.
extension AppLocalizationsContext on BuildContext {
  String tr(String key, [Map<String, String>? params]) =>
      AppLocalizations.of(this).t(key, params);
}

/// For code without a BuildContext (models, utilities): uses the language the
/// app most recently loaded. Widgets should prefer `context.tr`.
String appTr(String key, [Map<String, String>? params]) =>
    (AppLocalizations.current ??
            AppLocalizations(
              const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
              catalog: AppLocalizations._cache['zh-Hans'],
              fallbackCatalog: AppLocalizations._cache['zh-Hans'],
            ))
        .t(key, params);
