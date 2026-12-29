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

  static final Map<String, Map<String, String?>> _english = {};

  /// 界面文字 [text] 对应的英文；通用文字（`common.*`）与找不到的文字为 null。
  String? englishOf(String text) => (_english[languageCode] ??= () {
        final english = <String, String>{}, found = <String, String?>{};
        void each(Object? value, String key, void Function(String key, String text) add) {
          if (value is String) {
            add(key, value);
          } else if (value is Map<String, dynamic>) {
            value.forEach((name, item) => each(item, key.isEmpty ? name : '$key.$name', add));
          }
        }

        each(_cache['en'], '', (key, text) => english[key] = text);
        each(_catalog, '', (key, text) {
          if (key.startsWith('common.') || key.startsWith('app_native.common.')) {
            found[text] = null;
          } else {
            found.putIfAbsent(text, () => english[key]);
          }
        });
        return found;
      }())[text];

  @visibleForTesting
  static Map<String, Map<String, String>> get nativeOverlay => _nativeOverlay;

  /// Minimal native-app overlay ONLY for keys that do not exist in WebUI JSON
  /// (plus fast fallback for synchronous test construction).
  static const Map<String, Map<String, String>> _nativeOverlay = {
    'zh-Hans': {
      'app.title': 'Dice!Next',
      'app.tab_overview': '概览',
      'app.tab_chat': '聊天',
      'app.tab_logs': '日志',
      'app.tab_control': '控制',
      'app.runtime_logs': '程序日志',
      'app.runtime_logs_desc': '核心实时运行输出与诊断信息',
      'app.chat_title': '聊天',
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
      'header.connecting': '连接中…',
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
      'auth.show_password': '显示密码',
      'auth.hide_password': '隐藏密码',
      'auth.rate_limited': '尝试过于频繁，请稍后再试',
      'adapters.status_connected': '已连接',
      'adapters.status_connecting': '连接中',
      'adapters.status_disconnected': '已断开',
      'adapters.status_timeout': '连接超时',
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
      'settings.master_inherit': '继承全局骰主',
      'dashboard.search_logs': '搜索内容、模块、插件或 msgID',
      'dashboard.diagnostic_details': '诊断详情',
      'dashboard.back_to_latest': '回到最新',
      'settings.network_section': '网络与外部 WebUI 访问',
      'settings.allow_external_webui': '允许外部 WebUI 访问',
      'settings.allow_external_desc': '开启后，其他设备可通过局域网地址在浏览器中使用 WebUI（需要密码）。关闭后立即生效，并断开已有的外部实时连接；本机 App 与机器人协议不受影响。',
      'settings.external_enabled_badge': '已开启',
      'settings.external_disabled_badge': '已关闭',
      'settings.lan_urls': '局域网 WebUI 地址',
      'settings.local_only_hint': '当前仅监听本机（127.0.0.1），局域网其他设备无法访问',
      'settings.external_webui_note': '外部浏览器可通过上述局域网地址使用 WebUI（需要输入管理面板密码）。',
      'settings.external_webui_off_note': '外部 WebUI 已关闭，其他设备无法访问管理面板。重新开启后，原密码继续有效。',
      'settings.app_section': '界面设置',
      'settings.theme': '主题外观',
      'settings.language': '界面语言',
      'settings.core_section': '核心连接',
      'settings.current_core': '当前核心',
      'settings.switch_core': '切换核心',
      'settings.features_title': '功能设置',
      'settings.sec_event_response': '事件响应',
      'settings.sec_auto_cleanup': '自动清理',
      'settings.sec_approval_events': '添加审批',
      'settings.sec_runtime_maint': '运行与维护',
      'settings.sec_network_security': '网络与安全',
      'settings.add_prefix': '添加指令前缀',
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
      'core.bundled_section': '本机核心',
      'core.bundled_section_footer': '本机内置核心独立于客户端界面运行；核心重启或异常退出时不会关闭界面，可在此查看进程状态并直接恢复。',
      'core.bundled_process_status': '进程状态',
      'core.bundled_url': '本机地址',
      'core.status_running': '运行中',
      'core.status_stopped': '已停止',
      'core.status_unknown': '未知',
      'core.bundled_start_action': '启动本机核心',
      'core.bundled_restart_action': '重启本机核心',
      'core.restart_action': '重启核心',
      'core.restart_confirm_desc': '核心将立即重新启动，重启期间连接会短暂中断，客户端界面保持运行并会自动重连。',
      'core.bundled_restart_confirm_title': '确认重启本机核心',
      'core.bundled_restart_confirm_desc': '本机内置核心将重新启动，重启期间客户端界面保持运行，并在核心就绪后自动重连。',
      'core.restarting_wait': '正在重启核心，等待重新连接…',
      'core.restart_done': '核心已重启并重新连接',
      'core.restart_failed': '无法启动或重启本机核心进程',
      'core.restart_timeout': '等待核心重启响应超时，请稍后重试或检查核心日志',
      'core.bundled_stopped_title': '本机内置核心已停止运行',
      'core.bundled_stopped_desc': '本机核心进程意外退出或尚未启动，客户端界面不受影响。您可以直接重新启动本机核心，或切换至其他远程核心。',
      'core.standalone_welcome_desc': '输入正在运行的 Dice!Next 核心地址即可开始使用，支持本机、局域网或公网地址。',
      'core.use_local_default': '填入本机默认地址 (127.0.0.1:18088)',
      'core.err_refused': '连接被拒绝，请确认目标核心已启动且端口已开放。',
      'core.err_dns': '无法解析该主机地址，请检查域名或 IP 拼写。',
      'core.err_timeout': '连接超时，请检查网络连接或防火墙设置。',
      'core.err_tls': 'HTTPS 握手失败，请检查服务器证书和设备时间。',
      'core.err_webpage': '核心接口返回了网页，请检查核心地址或访问限制。',
      'core.err_redirect': '请求被重定向，请填写跳转后的核心地址。',
      'core.err_access': '服务器拒绝访问，请检查访问权限或代理设置。',
      'core.err_missing': '找不到核心接口，请检查地址和代理路径。',
      'core.err_server': '服务器内部错误，请查看服务端日志。',
      'core.err_gateway': '网关未能从核心获取有效响应，请检查核心和反向代理。',
      'core.err_unavailable': '服务暂时不可用，请稍后重试。',
      'core.err_request': '核心请求失败。',
      'core.err_invalid': '核心返回的数据格式不正确，请检查地址和版本。',
      'auth.saved_wrong': '已保存的管理密码错误，请重新输入。',
      'auth.session_missing': '登录后未能保持会话，请检查 Cookie 和反向代理设置。',
      'core.err_network': '无法建立网络连接，请检查核心是否运行及地址是否正确。',
      'banner.restarting_core': '正在重启核心，客户端保持运行，等待恢复连接…',
      'banner.bundled_core_stopped': '本机内置核心已停止运行，客户端界面不受影响，可点击重新启动。',
      'settings.panel_password_title': '管理面板密码',
      'settings.panel_password_placeholder': '输入新密码（8–64 位，含大小写字母、数字与半角符号）',
      'settings.panel_password_hint': '新密码需包含大写、小写字母、数字和半角特殊符号，修改或清除后会令现有会话失效。',
      'settings.password_updated': '管理面板密码已保存',
      'settings.log_level': '日志记录级别',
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
      'about.update_section': '软件更新',
      'about.core_update_section': '核心更新',
      'about.core_target_node': '目标核心',
      'about.package_detail_title': '更新包详情',
      'about.package_staged_section': '已准备好的安装包',
      'about.package_latest_section': '最新可下载安装包',
      'about.package_full_name': '完整文件名',
      'about.package_version': '对应版本',
      'about.package_size': '文件大小',
      'about.package_delete_action': '删除已准备的安装包',
      'about.package_deleted': '已删除准备好的安装包',
      'about.package_none_staged': '当前没有已准备好的安装包',
      'about.package_outdated_badge': '非最新版本',
    },
    'zh-Hant': {
      'app.title': 'Dice!Next',
      'app.tab_overview': '概覽',
      'app.tab_chat': '聊天',
      'app.tab_logs': '日誌',
      'app.tab_control': '控制',
      'app.runtime_logs': '程式日誌',
      'app.runtime_logs_desc': '核心即時執行輸出與診斷資訊',
      'app.chat_title': '聊天',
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
      'app.chat_no_messages': '暫無歷史訊息，可點選右上角拉取歷史或直接傳送',
      'app.chat_fetch_history': '拉取歷史訊息',
      'header.connecting': '連線中…',
      'header.open_browser': '在瀏覽器開啟',
      'header.logout': '登出',
      'header.switch_core': '切換核心位址',
      'header.search_placeholder': '搜尋頁面、功能或設定…',
      'header.search_empty': '沒有符合的結果',
      'header.language': '語言',
      'header.collapse_sidebar': '收合側欄',
      'header.expand_sidebar': '展開側欄',
      'banner.disconnected': '與核心連線中斷，正在等待恢復或請手動重試',
      'core.connect_title': '連線到 Dice!Next 核心',
      'core.connect_desc': '輸入本機或遠端 Dice!Next 核心位址（預設 http://127.0.0.1:18088）',
      'core.url_label': '核心位址',
      'core.url_hint': 'http://127.0.0.1:18088',
      'core.url_invalid': '請輸入有效的 http:// 或 https:// 位址',
      'core.connect_btn': '連線核心',
      'core.unreachable_title': '無法連線到核心',
      'core.unreachable_desc': '請確認 Dice!Next 核心已經啟動，並檢查位址與連接埠是否正確。',
      'auth.show_password': '顯示密碼',
      'auth.hide_password': '隱藏密碼',
      'auth.rate_limited': '嘗試過於頻繁，請稍後再試',
      'adapters.status_connected': '已連線',
      'adapters.status_connecting': '連線中',
      'adapters.status_disconnected': '已中斷',
      'adapters.status_timeout': '連線逾時',
      'adapters.type': '適配器類型',
      'adapters.mode': '連線模式',
      'adapters.detail_mode': '連線模式',
      'adapters.detail_endpoint': '連線位址',
      'adapters.token': 'Access Token（可選）',
      'adapters.app_id': 'AppID',
      'adapters.app_secret': 'AppSecret',
      'adapters.test': '測試連線',
      'adapters.reconnect': '重新連線',
      'adapters.delete_confirm': '確定刪除此平台連線？',
      'settings.master_inherit': '繼承全域骰主',
      'dashboard.search_logs': '搜尋內容、模組、外掛或 msgID',
      'dashboard.diagnostic_details': '診斷詳情',
      'dashboard.back_to_latest': '回到最新',
      'settings.network_section': '網路與外部 WebUI 存取',
      'settings.allow_external_webui': '允許外部 WebUI 存取',
      'settings.allow_external_desc': '開啟後，其他裝置可透過區域網路位址在瀏覽器中使用 WebUI（需要密碼）。關閉後立即生效，並中斷已有的外部即時連線；本機 App 與機器人協定不受影響。',
      'settings.external_enabled_badge': '已開啟',
      'settings.external_disabled_badge': '已關閉',
      'settings.lan_urls': '區域網路 WebUI 位址',
      'settings.local_only_hint': '目前僅監聽本機（127.0.0.1），區域網路內的其他裝置無法存取',
      'settings.external_webui_note': '外部瀏覽器可透過上述區域網路位址使用 WebUI（需要輸入管理面板密碼）。',
      'settings.external_webui_off_note': '外部 WebUI 已關閉，其他裝置無法存取管理面板。重新開啟後，原密碼繼續有效。',
      'settings.app_section': '介面設定',
      'settings.theme': '主題外觀',
      'settings.language': '介面語言',
      'settings.core_section': '核心連線',
      'settings.current_core': '目前核心',
      'settings.switch_core': '切換核心',
      'settings.features_title': '功能設定',
      'settings.sec_event_response': '事件回應',
      'settings.sec_auto_cleanup': '自動清理',
      'settings.sec_approval_events': '新增審批',
      'settings.sec_runtime_maint': '執行與維護',
      'settings.sec_network_security': '網路與安全',
      'settings.add_prefix': '新增指令前綴',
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
      'core.bundled_section': '本機核心',
      'core.bundled_section_footer': '本機內建核心獨立於用戶端介面執行；核心重啟或異常結束時不會關閉介面，可在此檢視程序狀態並直接恢復。',
      'core.bundled_process_status': '程序狀態',
      'core.bundled_url': '本機位址',
      'core.status_running': '執行中',
      'core.status_stopped': '已停止',
      'core.status_unknown': '未知',
      'core.bundled_start_action': '啟動本機核心',
      'core.bundled_restart_action': '重啟本機核心',
      'core.restart_action': '重啟核心',
      'core.restart_confirm_desc': '核心將立即重新啟動，重啟期間連線會短暫中斷，用戶端介面保持執行並會自動重連。',
      'core.bundled_restart_confirm_title': '確認重啟本機核心',
      'core.bundled_restart_confirm_desc': '本機內建核心將重新啟動，重啟期間用戶端介面保持執行，並在核心就緒後自動重連。',
      'core.restarting_wait': '正在重啟核心，等待重新連線…',
      'core.restart_done': '核心已重啟並重新連線',
      'core.restart_failed': '無法啟動或重啟本機核心程序',
      'core.restart_timeout': '等待核心重啟回應逾時，請稍後重試或檢查核心日誌',
      'core.bundled_stopped_title': '本機內建核心已停止執行',
      'core.bundled_stopped_desc': '本機核心程序意外結束或尚未啟動，用戶端介面不受影響。您可以直接重新啟動本機核心，或切換至其他遠端核心。',
      'core.standalone_welcome_desc': '輸入正在執行的 Dice!Next 核心位址即可開始使用，支援本機、區域網路或公網位址。',
      'core.use_local_default': '填入本機預設位址 (127.0.0.1:18088)',
      'core.err_refused': '連線被拒絕，請確認目標核心已啟動且連接埠已開放。',
      'core.err_dns': '無法解析該主機位址，請檢查網域或 IP 拼寫。',
      'core.err_timeout': '連線逾時，請檢查網路連線或防火牆設定。',
      'core.err_tls': 'HTTPS 交握失敗，請檢查伺服器憑證和裝置時間。',
      'core.err_webpage': '核心介面傳回了網頁，請檢查核心位址或存取限制。',
      'core.err_redirect': '請求已重新導向，請填寫重新導向後的核心位址。',
      'core.err_access': '伺服器拒絕存取，請檢查存取權限或代理設定。',
      'core.err_missing': '找不到核心介面，請檢查位址和代理路徑。',
      'core.err_server': '伺服器內部錯誤，請查看伺服器日誌。',
      'core.err_gateway': '閘道未能從核心取得有效回應，請檢查核心和反向代理。',
      'core.err_unavailable': '服務暫時無法使用，請稍後再試。',
      'core.err_request': '核心請求失敗。',
      'core.err_invalid': '核心傳回的資料格式不正確，請檢查位址和版本。',
      'auth.saved_wrong': '已儲存的管理密碼錯誤，請重新輸入。',
      'auth.session_missing': '登入後未能保持工作階段，請檢查 Cookie 和反向代理設定。',
      'core.err_network': '無法建立網路連線，請確認核心是否正在執行及位址是否正確。',
      'banner.restarting_core': '正在重啟核心，用戶端保持執行，等待恢復連線…',
      'banner.bundled_core_stopped': '本機內建核心已停止執行，用戶端介面不受影響，可點擊重新啟動。',
      'settings.panel_password_title': '管理面板密碼',
      'settings.panel_password_placeholder': '輸入新密碼（8–64 位，含大小寫字母、數字與半形符號）',
      'settings.panel_password_hint': '新密碼須包含大寫字母、小寫字母、數字和半形特殊符號。修改或清除後，現有登入會失效。',
      'settings.password_updated': '管理面板密碼已儲存',
      'settings.log_level': '日誌記錄級別',
      'settings.android_keepalive_section': 'Android 本機核心與保活',
      'settings.android_core_running': '本機核心服務執行中',
      'settings.android_core_stopped': '本機核心尚未就緒',
      'settings.android_native_missing': '未偵測到 libdice-next.so，請安裝完整的 Android 安裝檔',
      'settings.android_battery_ignored': '已加入電池最佳化白名單',
      'settings.android_battery_not_ignored': '尚未忽略電池最佳化（背景執行可能被系統清理）',
      'settings.android_battery_btn': '申請背景保活',
      'about.intro_body': '是一個面向桌上角色扮演遊戲（TRPG）的自架骰子機器人。原版 Dice! 由 w4123（溯洄）等開發者為酷Q平台打造。Dice!Next 是基於 C++20 與現代化管理介面從零編寫的致敬重寫版本，保留熟悉的指令與 Lua/JS 生態，並提供多平台接入與跨平台原生用戶端體驗。',
      'about.license_line': '開源協議：AGPL v3.0 ｜ 原版版權歸屬 © Dice-Developer-Team',
      'about.direct_core_notice': '一鍵安裝需要透過完整發行包的啟動器（Windows 的 dice-next.exe，或 Linux/macOS 的 start.sh / dice-next）執行。直接執行核心程式時，僅支援檢查與下載更新。',
      'about.update_section': '軟體更新',
      'about.core_update_section': '核心更新',
      'about.core_target_node': '目標核心',
      'about.package_detail_title': '更新套件詳情',
      'about.package_staged_section': '已準備好的安裝包',
      'about.package_latest_section': '最新可下載安裝包',
      'about.package_full_name': '完整檔案名稱',
      'about.package_version': '對應版本',
      'about.package_size': '檔案大小',
      'about.package_delete_action': '刪除已準備的安裝包',
      'about.package_deleted': '已刪除準備好的安裝包',
      'about.package_none_staged': '目前沒有已準備好的安裝包',
      'about.package_outdated_badge': '非最新版本',
    },
    'en': {
      'app.title': 'Dice!Next',
      'app.tab_overview': 'Overview',
      'app.tab_chat': 'Chat',
      'app.tab_logs': 'Logs',
      'app.tab_control': 'Control',
      'app.runtime_logs': 'Runtime Logs',
      'app.runtime_logs_desc': 'Live core log stream and diagnostics',
      'app.chat_title': 'Chat',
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
      'header.connecting': 'Connecting…',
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
      'auth.show_password': 'Show password',
      'auth.hide_password': 'Hide password',
      'auth.rate_limited': 'Too many attempts, try again later',
      'adapters.status_connected': 'Connected',
      'adapters.status_connecting': 'Connecting',
      'adapters.status_disconnected': 'Disconnected',
      'adapters.status_timeout': 'Timed out',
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
      'dashboard.search_logs': 'Search content, module, plugin or msgID',
      'dashboard.diagnostic_details': 'Diagnostic details',
      'dashboard.back_to_latest': 'Back to latest',
      'settings.network_section': 'Network & External WebUI',
      'settings.allow_external_webui': 'Allow External WebUI',
      'settings.allow_external_desc': 'Allows other devices to open the WebUI over LAN with the panel password. Disabling disconnects external streams immediately without affecting this app or bots.',
      'settings.external_enabled_badge': 'Enabled',
      'settings.external_disabled_badge': 'Disabled',
      'settings.lan_urls': 'LAN WebUI Addresses',
      'settings.local_only_hint': 'Listening on loopback only (127.0.0.1)',
      'settings.external_webui_note': 'Other devices can open the WebUI via these LAN addresses using the panel password.',
      'settings.external_webui_off_note': 'External WebUI is off. Other devices cannot reach the panel.',
      'settings.app_section': 'Interface',
      'settings.theme': 'Theme',
      'settings.language': 'Language',
      'settings.core_section': 'Core Connection',
      'settings.current_core': 'Active Core',
      'settings.switch_core': 'Switch Core',
      'settings.features_title': 'Feature Settings',
      'settings.sec_event_response': 'Event Responses',
      'settings.sec_auto_cleanup': 'Auto Cleanup',
      'settings.sec_approval_events': 'Approvals',
      'settings.sec_runtime_maint': 'Runtime & Maintenance',
      'settings.sec_network_security': 'Network & Security',
      'settings.add_prefix': 'Add Command Prefix',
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
      'core.bundled_section': 'Local Bundled Core',
      'core.bundled_section_footer': 'The bundled core runs independently from the client UI. If it restarts or stops unexpectedly, the UI stays open and you can recover it here.',
      'core.bundled_process_status': 'Process status',
      'core.bundled_url': 'Local address',
      'core.status_running': 'Running',
      'core.status_stopped': 'Stopped',
      'core.status_unknown': 'Unknown',
      'core.bundled_start_action': 'Start local core',
      'core.bundled_restart_action': 'Restart local core',
      'core.restart_action': 'Restart core',
      'core.restart_confirm_desc': 'The core will restart now. Connections will briefly interrupt while the client stays open and reconnects automatically.',
      'core.bundled_restart_confirm_title': 'Restart local bundled core?',
      'core.bundled_restart_confirm_desc': 'The local bundled core will restart. The client UI will stay open and reconnect once the core is ready.',
      'core.restarting_wait': 'Restarting core, waiting to reconnect…',
      'core.restart_done': 'Core restarted and reconnected',
      'core.restart_failed': 'Failed to start or restart the local core process',
      'core.restart_timeout': 'Timed out waiting for the core to come back online',
      'core.bundled_stopped_title': 'Local bundled core has stopped',
      'core.bundled_stopped_desc': 'The local core process exited unexpectedly or has not started yet. The client UI is unaffected — restart the local core below or switch to a remote core.',
      'core.standalone_welcome_desc': 'Enter the address of a running Dice!Next core to sign in — supports local, LAN, or remote servers.',
      'core.use_local_default': 'Fill local default (127.0.0.1:18088)',
      'core.err_refused': 'Connection refused. Make sure the core is running and listening on that port.',
      'core.err_dns': 'Could not resolve host address. Check the hostname or IP spelling.',
      'core.err_timeout': 'Connection timed out. Check your network or firewall settings.',
      'core.err_tls': 'HTTPS handshake failed. Check the server certificate and your device clock.',
      'core.err_webpage': 'The core returned a web page. Check the core URL and access restrictions.',
      'core.err_redirect': 'The request was redirected. Enter the final core URL.',
      'core.err_access': 'Access denied. Check permissions and proxy settings.',
      'core.err_missing': 'Core endpoint not found. Check the URL and proxy path.',
      'core.err_server': 'Server error. Check the server logs.',
      'core.err_gateway': 'The gateway received an invalid response. Check the core and reverse proxy.',
      'core.err_unavailable': 'Service unavailable. Try again later.',
      'core.err_request': 'Core request failed.',
      'core.err_invalid': 'Unexpected response format. Check the core URL and version.',
      'auth.saved_wrong': 'The saved panel password is incorrect. Enter it again.',
      'auth.session_missing': 'The login session was lost. Check cookie and reverse proxy settings.',
      'core.err_network': 'Could not reach the server. Verify the core is running and the URL is correct.',
      'banner.restarting_core': 'Restarting core… The client stays open and will reconnect automatically.',
      'banner.bundled_core_stopped': 'The local bundled core has stopped. The client UI is unaffected — click to restart it.',
      'settings.panel_password_title': 'Admin panel password',
      'settings.panel_password_placeholder': 'New password (8–64 chars with upper/lower/digit/symbol)',
      'settings.panel_password_hint': 'A new password must include uppercase, lowercase, a digit and an ASCII symbol.',
      'settings.password_updated': 'Admin password saved',
      'settings.log_level': 'Recording level',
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
      'about.update_section': 'Software Updates',
      'about.core_update_section': 'Core Update',
      'about.core_target_node': 'Target core',
      'about.package_detail_title': 'Package Details',
      'about.package_staged_section': 'Staged Package',
      'about.package_latest_section': 'Latest Release Package',
      'about.package_full_name': 'Full filename',
      'about.package_version': 'Version',
      'about.package_size': 'File size',
      'about.package_delete_action': 'Delete staged package',
      'about.package_deleted': 'Staged package deleted',
      'about.package_none_staged': 'No staged package on disk',
      'about.package_outdated_badge': 'Outdated',
    },
    'ja': {
      'app.title': 'Dice!Next',
      'app.tab_overview': '概要',
      'app.tab_chat': 'チャット',
      'app.tab_logs': 'ログ',
      'app.tab_control': 'コントロール',
      'app.runtime_logs': 'プログラムログ',
      'app.runtime_logs_desc': 'コアのリアルタイム実行ログと診断情報',
      'app.chat_title': 'チャット',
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
      'app.chat_empty_select': '左側から会話を選択して、チャットまたはコマンドのテストを始めてください',
      'app.chat_real_send_hint': '現在の会話に送信するメッセージを入力…',
      'app.chat_no_messages': 'メッセージ履歴はありません。右上から履歴を取得するか、そのまま送信してください',
      'app.chat_fetch_history': '履歴を取得',
      'header.connecting': '接続中…',
      'header.open_browser': 'ブラウザで開く',
      'header.logout': 'ログアウト',
      'header.switch_core': 'コア URL を変更',
      'header.search_placeholder': 'ページ・機能・設定を検索…',
      'header.search_empty': '一致する結果はありません',
      'header.language': '言語',
      'header.collapse_sidebar': 'サイドバーを閉じる',
      'header.expand_sidebar': 'サイドバーを開く',
      'banner.disconnected': 'コアとの接続が切れました。復旧を待っています。手動で再試行することもできます',
      'core.connect_title': 'Dice!Next コアに接続',
      'core.connect_desc': 'ローカルまたはリモートの Dice!Next コアのアドレスを入力してください（既定は http://127.0.0.1:18088）',
      'core.url_label': 'コアのアドレス',
      'core.url_hint': 'http://127.0.0.1:18088',
      'core.url_invalid': '有効な http:// または https:// アドレスを入力してください',
      'core.connect_btn': 'コアに接続',
      'core.unreachable_title': 'コアに接続できません',
      'core.unreachable_desc': 'Dice!Next コアが起動していること、アドレスとポートが正しいことを確認してください。',
      'auth.show_password': 'パスワードを表示',
      'auth.hide_password': 'パスワードを隠す',
      'auth.rate_limited': '試行回数が多すぎます。しばらくしてから再試行してください',
      'adapters.status_connected': '接続済み',
      'adapters.status_connecting': '接続中',
      'adapters.status_disconnected': '未接続',
      'adapters.status_timeout': 'タイムアウト',
      'adapters.type': 'アダプター種別',
      'adapters.mode': '接続モード',
      'adapters.detail_mode': '接続モード',
      'adapters.detail_endpoint': '接続先',
      'adapters.token': 'Access Token（任意）',
      'adapters.app_id': 'AppID',
      'adapters.app_secret': 'AppSecret',
      'adapters.test': '接続テスト',
      'adapters.reconnect': '再接続',
      'adapters.delete_confirm': 'このプラットフォーム接続を削除しますか？',
      'settings.master_inherit': 'グローバルのマスターを継承',
      'dashboard.search_logs': '内容、モジュール、プラグイン、msgID を検索',
      'dashboard.diagnostic_details': '診断の詳細',
      'dashboard.back_to_latest': '最新に戻る',
      'settings.network_section': 'ネットワークと外部 WebUI',
      'settings.allow_external_webui': '外部 WebUI アクセスを許可',
      'settings.allow_external_desc': '有効にすると、他の端末のブラウザから LAN アドレスで WebUI を利用できます（パスワードが必要です）。無効にするとただちに反映され、既存の外部リアルタイム接続は切断されます。このアプリとボットの通信には影響しません。',
      'settings.external_enabled_badge': '有効',
      'settings.external_disabled_badge': '無効',
      'settings.lan_urls': 'LAN の WebUI アドレス',
      'settings.local_only_hint': '現在はこの端末（127.0.0.1）のみで待ち受けており、LAN 内の他の端末からはアクセスできません',
      'settings.external_webui_note': '外部のブラウザから上記の LAN アドレスで WebUI を利用できます（管理パネルのパスワードが必要です）。',
      'settings.external_webui_off_note': '外部 WebUI は無効です。他の端末から管理パネルにはアクセスできません。再度有効にすると、以前のパスワードをそのまま使用できます。',
      'settings.app_section': '表示設定',
      'settings.theme': 'テーマ',
      'settings.language': '表示言語',
      'settings.core_section': 'コア接続',
      'settings.current_core': '現在のコア',
      'settings.switch_core': 'コアを切替',
      'settings.features_title': '機能設定',
      'settings.sec_event_response': 'イベント応答',
      'settings.sec_auto_cleanup': '自動クリーンアップ',
      'settings.sec_approval_events': '追加承認',
      'settings.sec_runtime_maint': '実行とメンテナンス',
      'settings.sec_network_security': 'ネットワークとセキュリティ',
      'settings.add_prefix': 'コマンド接頭辞を追加',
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
      'core.bundled_section': 'ローカル内蔵コア',
      'core.bundled_section_footer': 'ローカル内蔵コアはクライアントUIと独立して動作します。コアが再起動・異常終了してもUIは閉じられず、ここから状態確認や復旧ができます。',
      'core.bundled_process_status': 'プロセス状態',
      'core.bundled_url': 'ローカルアドレス',
      'core.status_running': '稼働中',
      'core.status_stopped': '停止中',
      'core.status_unknown': '不明',
      'core.bundled_start_action': 'ローカルコアを起動',
      'core.bundled_restart_action': 'ローカルコアを再起動',
      'core.restart_action': 'コアを再起動',
      'core.restart_confirm_desc': 'コアを今すぐ再起動します。接続は一時中断されますが、クライアントUIは開いたまま自動で再接続します。',
      'core.bundled_restart_confirm_title': 'ローカル内蔵コアを再起動しますか？',
      'core.bundled_restart_confirm_desc': 'ローカル内蔵コアを再起動します。クライアントUIは開いたまま起動完了後に自動で再接続します。',
      'core.restarting_wait': 'コアを再起動中、再接続を待機しています…',
      'core.restart_done': 'コアが再起動され再接続しました',
      'core.restart_failed': 'ローカルコアプロセスを起動または再起動できませんでした',
      'core.restart_timeout': 'コアの再起動応答がタイムアウトしました',
      'core.bundled_stopped_title': 'ローカル内蔵コアが停止しています',
      'core.bundled_stopped_desc': 'ローカルコアプロセスが予期せず終了したか未起動です。クライアントUIは影響を受けません。下から再起動するかリモートコアへ切り替えてください。',
      'core.standalone_welcome_desc': '稼働中の Dice!Next コアのアドレスを入力して接続してください（ローカル・LAN・リモート対応）。',
      'core.use_local_default': 'ローカル既定アドレスを入力 (127.0.0.1:18088)',
      'core.err_refused': '接続が拒否されました。コアが起動しポートが開いているか確認してください。',
      'core.err_dns': 'ホスト名を解決できませんでした。ドメインや IP を確認してください。',
      'core.err_timeout': '接続がタイムアウトしました。ネットワークやファイアウォールを確認してください。',
      'core.err_tls': 'HTTPS 接続に失敗しました。サーバー証明書と端末の時刻を確認してください。',
      'core.err_webpage': 'Web ページが返されました。コアのアドレスとアクセス制限を確認してください。',
      'core.err_redirect': 'リダイレクトされました。転送先のコアのアドレスを入力してください。',
      'core.err_access': 'アクセスが拒否されました。権限とプロキシ設定を確認してください。',
      'core.err_missing': 'コアの API が見つかりません。アドレスとプロキシのパスを確認してください。',
      'core.err_server': 'サーバーエラーが発生しました。サーバーのログを確認してください。',
      'core.err_gateway': 'ゲートウェイが正常な応答を受け取れませんでした。コアとリバースプロキシを確認してください。',
      'core.err_unavailable': 'サービスを一時的に利用できません。しばらくしてから再試行してください。',
      'core.err_request': 'コアへのリクエストに失敗しました。',
      'core.err_invalid': '応答の形式が正しくありません。コアのアドレスとバージョンを確認してください。',
      'auth.saved_wrong': '保存された管理パスワードが正しくありません。再入力してください。',
      'auth.session_missing': 'ログイン状態を維持できませんでした。Cookie とリバースプロキシの設定を確認してください。',
      'core.err_network': 'サーバーに接続できませんでした。コアの稼働状態とアドレスを確認してください。',
      'banner.restarting_core': 'コアを再起動中… クライアントは開いたまま自動で再接続します。',
      'banner.bundled_core_stopped': 'ローカル内蔵コアが停止しています。クライアントUIは影響を受けません。クリックして再起動できます。',
      'settings.panel_password_title': '管理パネルのパスワード',
      'settings.panel_password_placeholder': '新しいパスワード（8〜64 文字、大文字・小文字・数字・半角記号を含む）',
      'settings.panel_password_hint': '新しいパスワードには大文字・小文字・数字・半角記号を含めてください。変更または消去すると、現在のログインは無効になります。',
      'settings.password_updated': '管理パネルのパスワードを保存しました',
      'settings.log_level': 'ログの記録レベル',
      'settings.android_keepalive_section': 'Android ローカルコアと常駐',
      'settings.android_core_running': 'ローカルコアサービスは実行中です',
      'settings.android_core_stopped': 'ローカルコアの準備ができていません',
      'settings.android_native_missing': 'libdice-next.so が見つかりません。完全版の Android パッケージをインストールしてください',
      'settings.android_battery_ignored': '電池の最適化の対象外です',
      'settings.android_battery_not_ignored': '電池の最適化の対象です（バックグラウンドで終了される場合があります）',
      'settings.android_battery_btn': 'バックグラウンド実行を許可',
      'about.intro_body': 'は、テーブルトーク RPG（TRPG）向けのセルフホスト型ダイスボットです。オリジナルの Dice! は w4123（溯洄）氏らが酷Q プラットフォーム向けに開発しました。Dice!Next は C++20 とモダンな管理画面でゼロから書き直したオマージュ版で、使い慣れたコマンドと Lua/JS のエコシステムを受け継ぎ、複数プラットフォームへの接続とクロスプラットフォームのネイティブクライアントを提供します。',
      'about.license_line': 'ライセンス：AGPL v3.0 ｜ オリジナル版の著作権 © Dice-Developer-Team',
      'about.direct_core_notice': 'ワンクリックインストールには、完全版パッケージのランチャー（Windows は dice-next.exe、Linux/macOS は start.sh / dice-next）からの起動が必要です。コアを直接実行している場合は、更新の確認とダウンロードのみ利用できます。',
      'about.update_section': 'ソフトウェア更新',
      'about.core_update_section': 'コア更新',
      'about.core_target_node': '対象コア',
      'about.package_detail_title': '更新パッケージ詳細',
      'about.package_staged_section': '準備済みのパッケージ',
      'about.package_latest_section': '最新のダウンロード可能パッケージ',
      'about.package_full_name': '完全なファイル名',
      'about.package_version': '対象バージョン',
      'about.package_size': 'ファイルサイズ',
      'about.package_delete_action': '準備済みのパッケージを削除',
      'about.package_deleted': '準備済みのパッケージを削除しました',
      'about.package_none_staged': '準備済みのパッケージはありません',
      'about.package_outdated_badge': '旧バージョン',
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
