# Dice!Next App 全量能力核对、配置保护与缺口审计表

2026-12-15 · 基线：`Dice-Next-App@b05d7ff`（含本地 4 笔提交）、`Dice-Next@faa08d4`、`Dice-Next-WebUI@a8ea2ab`（`origin/feat/qq-group-capabilities`，经 `git show a8ea2ab:...` 核对；已确认 `a8ea2ab..main` 为空）。

状态说明：`已完整`、`等效入口`、`部分支持`、`缺失`、`读写错误`、`受核心或平台限制`、`待验证`。本表随每批修复同步更新；未经实测的项目不标为完成。

## 模块覆盖清单

- [x] 模块 1：登录、首次设置、核心连接与切换、内置核心启动和恢复、账号与权限
- [x] 模块 2：运行概览、快捷操作、数据统计、性能与硬件、诊断报告、程序日志与错误日志
- [x] 模块 3：聊天、会话与适配器筛选、历史、测试台、群操作及消息操作
- [x] 模块 4：平台连接（OneBot v11、Milky、QQ 官方、Discord、KOOK、OpenOPQ，共 6 种核心适配器）
- [x] 模块 5：扩展管理（JS 插件、Lua 模组、规则包与整合包、牌堆）
- [x] 模块 6：高级回复、QQ 官方机器人、指令及人设、帮助目录和文件
- [x] 模块 7：人工智能的全部设置、模型与路由、测试、对话/润色/翻译/NPC/工具/白名单/视觉/语音、记忆管理与知识库
- [x] 模块 8：数据管理（群组、玩家、角色卡含 Lua 卡、跑团记录、文件与素材、权限和黑白名单）
- [x] 模块 9：系统设置全部分类（基础、功能、云服务、MCP、通知、定时任务、备份恢复、WebUI/原生替代、外观语言、软件更新、关于与退出）
- [x] 核心路由反向审计（`Dice-Next@faa08d4` 全量 253 个注册路由）

---

## 一、全量功能与读写字段对照表

### 模块 1：登录、首次设置、核心连接与切换、内置核心启动和恢复、账号与权限

| 模块与具体操作 | WebUI 入口及源码 | 核心方法、路径、动作、字段 | App 入口及读写字段 | 状态与风险 | 测试或证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1.1 鉴权状态探测与免密模式 | `AuthGate` (`src/components/auth-gate.tsx`)、`Header`、`WebuiSettingsPage` | `GET /api/auth/status` (`main.cpp:3959-3999`)：`{required, authed, need_setup, setup_on_device, has_password, passwordless, role("full"\|"admin"), identity?({kind, label, qq?, provider?})}` | `AppState.probeCore` (`app_state.dart:996-1047`) → `AuthStatusWire` (`core_wire.g.dart:477-501`) / `AuthStatus.fromJson` (`api_models.dart:28-55`) | `读写错误`：`AuthStatusWire` 漏 `has_password`，`AuthStatus.fromJson` 硬算 `!needSetup && !setupOnDevice`，Android 本机免密无密码时误判 `hasPassword=true`；未展示 `identity.label` | 源码核对 `main.cpp:3959-3999`、`app-contract.json`、`api_models.dart:28-55` |
| 1.2 首次设置管理员口令 | `AuthGate` setup/wait_device (`auth-gate.tsx:50-165`)，`setup_on_device` 态每 4s 自动轮询 | `POST /api/auth/setup` (`main.cpp:4054-4105`)：`{password, trust_device?:bool}`；限速 5次/60s；下发 `dice_session_*` Cookie | `AuthGate` (`lib/auth/auth_gate.dart:123-138,448-565`) → `setupPassword(password, trustDevice)`；`PersistentCookieJar` (`cookie_jar.dart:17-55`) | `部分支持`：① `wait_device` 缺 4s 自动轮询；② `PersistentCookieJar` 把 `expiresAt==null` 的非信任会话 Cookie 也落盘到 `SharedPreferences`，取消“信任此设备”失效 | 源码核对 `auth_gate.dart:448-493`、`cookie_jar.dart:17-55` |
| 1.3 口令登录与旧版弱口令 409 强制改密 | `AuthGate` login/change (`auth-gate.tsx:73-220`)，支持 `trust_device`、`new_password` 与 `Retry-After` | `POST /api/auth/login` (`main.cpp:4001-4052`)：`{password, new_password?, trust_device?:bool}`；弱口令未带 `new_password` 返回 409 `{must_change_password:true}` | `AuthGate` (`auth_gate.dart:100-156`) + `AppState.probeCore` 自动登录 (`app_state.dart:1013-1025`) | `读写错误`：**死胡同缺陷**：已存密码自动登录触发 409 后切到改密页，`_passwordController` 为空导致提交 `{password:""}` 必 401 且无返回登录按钮；非 429 忽略服务端错误文案；改密页缺 `trust_device` | 源码核对 `auth_gate.dart:142-146`、`app_state.dart:1013-1025` |
| 1.4 退出登录 | `Header` & `WebuiSettingsPage` → `usePanelLogout` | `POST /api/auth/logout` (`main.cpp:4107-4116`)：撤销会话并清 Cookie (`Max-Age=0`) | `AppState.logout` (`app_state.dart:1088-1097`) 清 Cookie 后立即 `probeCore()` | `读写错误`：`probeCore()` 默认 `allowAutoLogin:true`，若 Profile 存有 `password` 会**立刻重新登录**导致无法退出 | 源码核对 `app_state.dart:1088-1097` |
| 1.5 托管模式免密跳转 | 透明跳转 `/api/managed/bootstrap?ticket=...` | `GET /api/managed/bootstrap` (`main.cpp:3933-3957`)，仅 `DICEFLATS_MANAGED=1` | 无入口 | `受核心或平台限制`：云托管浏览器单点入口，不适用于独立 App | 源码核对 `main.cpp:3933-3957` |
| 1.6 第三方登录 SSO（BDC + 自定义 OIDC） | `AuthGate` 登录按钮 + `SsoSettingsCard` (`sso-settings-card.tsx`) | `sso_routes.h` 12 个路由（`/api/auth/sso/{providers,start,callback,config,bdc,bdc/sync,providers/{id},logo,bind,bindings}`） | 无登录与配置管理入口 | `缺失`：App 未实现 SSO 登录与配置（`app-contract.json` 未收录） | 源码核对 `sso_routes.h`、`app-contract.json` |
| 1.7 后台角色权限 (`full` vs `admin`) | `SsoSettingsCard`、`NoticeSettingsPage` 按 `role==='admin'` 只读；其余由 Core 403 拦截 | `main.cpp:3824-3931`、`sso_auth.h`：`admin` 仅放行日常写操作，PostHandling 脱敏敏感字段为 `"********"` | `AuthStatus.role`/`identityLabel` 已解析但 0 处读取 | `部分支持`：缺 `role=='admin'` UI 只读门控与身份展示 | 源码核对 `api_models.dart:32-49` |
| 1.8 WebUI 面板口令修改与清除 | `WebuiSettingsPage` (`webui-settings-page.tsx:76-115`) | `PUT /api/system/webui-auth` (`main.cpp:4118-4176`)：`{password, current_password?}` | `SettingsPage._savePanelPassword` (`settings_page.dart:700-750`) | `部分支持`：改密后未更新/清除本地 Profile 中已存旧明文 `password`，下次会话失效会自动用旧密尝试消耗限速 | 源码核对 `settings_page.dart:739` |
| 1.9 `X-API-Key` 客户端认证 | `WebuiSettingsPage` 写 `localStorage` + `api-client.ts` | `main.cpp:3824-3846` 常量时间校验 `X-API-Key` | 无配置与请求头支持 | `缺失` | 源码核对 `core_api_client.dart` |
| 1.10 外部 WebUI 访问热开关 | 无 UI（防远端锁死） | `PUT /api/system/external-webui` (`main.cpp:4243-4323`)：`{allow_external:bool}` | `SettingsPage` (`settings_page.dart:610-698`) + 旧核心 404 回退 | `已完整` | `app_widget_test.dart:655` |
| 1.11 监听地址/端口与核心重启 | `WebuiSettingsPage` (`webui-settings-page.tsx:55-65,130-190`) | `GET/PUT /api/system/server-config` (`{host, port}` → `restart_required`)；`POST /api/system/restart` | `SettingsPage` (`settings_page.dart:575-608`) + `AppState.restartConnectedCore` | `部分支持`：`settings_page.dart:596` 写死 `_restartRequired = updated.restartRequired \|\| true`，未改配置也恒弹重启提示 | 源码核对 `settings_page.dart:596`；`bundled_core_recovery_test.dart:275` |
| 1.12 身份邮箱 SMTP 配置 | `IdentityEmailSettings` (`identity-email-settings.tsx`) | `GET/PUT /api/system/identity-email` (`{enabled,host,port,ssl,user,from,pass}`，`pass=""` 保留原密码) | `BotBasicSettingsView` (`bot_basic_settings_view.dart:187,315-350,540-620`) | `部分支持`：读写对齐、空 `pass` 保留原密；`app-contract.json` 漏登记 `PUT`；三端均不支持清空已存 SMTP 密码 | 源码核对 `identity_email_service.cpp:101-140`、`app-contract.json` |
| 1.13 骰主管理与 `master_inherit` | `SettingsPage` (`settings-page.tsx:1005-1060`) + `PlayersPage` (`players-page.tsx:466-505`) | `GET/POST /api/masters`、`DELETE /api/masters/{p}/{a}/{id}`、旧 `DELETE /api/masters/{p}/{id}` (`api_service.h:1847-2044`) | `BotBasicSettingsView:1277-1696` + `PermissionsStatsPages:130-335` | `读写错误`：**高危**：① Core `POST /api/masters` 返回改前 `master_inherit` 旧值；② Core 旧 2 段 `DELETE` 擦除所有剩余骰主的 `adapter_id`；③ App 权限页增骰主硬传空 `adapter_id:''`（QQ 官机必败）且删骰主遇 `null` 拼字面 `'null'`；④ 改 `master_inherit` 失败不回滚 UI | 源码核对 `api_service.h:1851,1904-1908,2030-2044`、`permissions_stats_pages.dart:148-152,309-325` |
| 1.14 多核心连接切换与预检 | 无（单核心） | 目标核心 `GET /api/auth/status` 预检 | `SettingsPage:1840-2050`、`AppShell`、`AuthGate`、`AppState` | `部分支持`：切核心先预检安全，但 `settings_page.dart:1902,1948` 与 `app_shell.dart:692` 校验 URL 未调 `normalizeUserCoreUrl` 拒收裸 `host:port` | `app_widget_test.dart:737` |
| 1.15 局域网核心发现 & 访问地址列表 | `reverse-ws-info.tsx` / `official-connection-info.tsx` 展示全部 LAN/WAN、`stale` 与刷新 | `GET /api/system/network-info`、`POST /api/system/network-info/refresh`；**无 mDNS/UDP 核心广播** | `CoreDiscovery` 仅读本机 `.panel-url`/默认端口；`SettingsPage:1568-1578` 仅取 `lanUrls.first` | `受核心或平台限制`（无 LAN 广播）+ `部分支持`（App 丢弃多网卡 LAN/WAN、`stale` 标记且缺刷新按钮） | 源码核对 `network_info_service.cpp`、`settings_page.dart:1568-1578` |
| 1.16 内置核心启动、监控与崩溃恢复 | 桌面内嵌桥 `app-bridge.ts` | `GET /api/system/status`、`.panel-url`、桌面/Android 宿主 | `BundledCoreHost`、`AndroidBridge`、`AppState` 25s 动态端口跟随、`AuthGate` 恢复页 | `已完整` | `bundled_core_recovery_test.dart` (7 tests) |
| 1.17 首次引导欢迎页与交互式导览 | `OnboardingGate` + `PageTour` (`localStorage`) | 无后端 API | 无（仅独立客户端连接欢迎页） | `缺失` | 源码核对 `src/components/onboarding/*` |

---

### 模块 2：运行概览、快捷操作、数据统计、性能与硬件、诊断报告、程序日志与错误日志

| 模块与具体操作 | WebUI 入口及源码 | 核心方法、路径、动作、字段 | App 入口及读写字段 | 状态与风险 | 测试或证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 2.1 运行概览 KPI 与适配器状态 | `DashboardPage` (`dashboard-page.tsx`) 15s 轮询 `GET /api/dashboard/stats?logs=0` | `GET /api/dashboard/stats?logs=0` (`api_service.h:2804-2947`) | `DashboardPage` (`dashboard_page.dart:105,159`) 每 15s 轮询未带 `?logs=0` | `部分支持`：未带 `?logs=0` 与 SSE 重复拉取丢弃 500 条日志 | 源码核对 `dashboard_page.dart:105,159` |
| 2.2 服务器实时信息卡片 | `ServerInfo` (`server-info.tsx`) | `GET /api/system/sysinfo?minutes=` | `DashboardPage` + `PerformanceSampler` | `已完整` | `performance_test.dart`、`app_widget_test.dart:4170` |
| 2.3 概览快捷操作与自定义 | `QuickActions` (`quick-actions.tsx`, `localStorage`) | 无后端 API | `DashboardActions` (`dashboard_actions.dart`, `SharedPreferences`) | `等效入口` | `app_widget_test.dart:4170` |
| 2.4 数据统计 — KPI、筛选、时区与自定义日期 | `StatisticsPage` (`statistics-page.tsx:1-380`) 读 `filters.platforms/adapters`、`summary.adapter_online/adapter_total`、`effective_offset_minutes` | `GET /api/statistics/overview` (`api_service.h:5474-5820`)；`GET /api/system/timezone` (`offset_minutes`, `effective_offset_minutes`) | `StatisticsPage` (`statistics_page.dart:100-620`) | `读写错误`：**4 处错配**：① 筛选读 `available_platforms`/`available_adapters` 而非 `filters.*` 且混入 `openopq`；② KPI 读 `online_adapters`/`total_adapters` 而非 `adapter_online`/`adapter_total`；③ 时区漏回退 `effective_offset_minutes`；④ 自定义日期允许选明天导致 Core 拒单后 `.catchError((_)=>const {})` 静默清空整页 | 源码核对 `api_service.h:5474-5820`、`statistics_page.dart:117,130-152,234-242,588-591` |
| 2.5 数据统计 — 可用性历史时间线 | `AvailabilityHistory` (`availability-history.tsx`) 读 `online_history[{sampled_at,online_count,total_count}]` | `GET /api/statistics/overview` 返回 `online_history` (`api_service.h:5790-5816`) | `StatisticsPage` (`statistics_page.dart:215-216,969-1037`) | `读写错误`：**100% 失效**：读不存在的 `availability_history`/`availability_daily` 与错误槽位键，真实核心下永远为空 | 源码核对 `api_service.h:5790-5816`、`statistics_page.dart:215-216,969-1037` |
| 2.6 数据统计 — 适配器列表与热门排行 | `StatisticsPage` (`statistics-page.tsx:380-580`) 读 `a.connected`、`last_command_at` | `adapters[{connected}]`、`top_groups[{last_command_at}]`、`top_users[{last_command_at}]`（无 `roll_count`） | `StatisticsPage` (`statistics_page.dart:1631-1632,1966,2149,2165`) | `读写错误`：**3 处错配**：① 适配器在线灯读 `online`/`status=='connected'`（恒灰）；② 热门群/用户活跃读 `last_used_at`/`last_active`（恒 `—`）；③ 热门用户渲染不存在的 `roll_count`（恒 `0`） | 源码核对 `api_service.h:5614,5629,5735`、`statistics_page.dart:1631-2165` |
| 2.7 性能监控趋势与时间窗口 | `PerformancePage` 支持 `10/30/60 min` 切换 | `GET /api/system/sysinfo?minutes=<1..60>` | `PerformanceView` (`performance_view.dart:48`) 固定 60 min（注：曾按用户需求移除 3 个时间范围按钮） | `已完整`（按用户此前明确要求简化为 60 分钟，保留离线自检报告） | 源码核对 `performance_view.dart:48`、`performance_test.dart` |
| 2.8 硬件清单 & 2.9 离线诊断报告 | `HardwareInfo`（仅核心宿主，无离线报告） | `GET /api/system/sysinfo` + `status` | `HardwareView`（核心宿主+本机硬件）+ `buildPerformanceReport` 离线 HTML | `已完整`（App 独有增强） | `performance_report_test.dart` |
| 2.10 运行日志实时流 (SSE) 与僵尸 `/ws` | `useDashboardLogs`（SSE 25s 看门狗 + 401 回调 + 轮询降级） | `GET /api/dashboard/logs`（SSE + `?after=` 轮询）；**Core 无 `/ws` 路由** | `DashboardLogFeed` (`dashboard_log_feed.dart:1-183`) + `CoreWsClient` (`app_state.dart:1008,1034`) | `部分支持`：① `CoreWsClient` 每 30s 永续重连不存在的 `/ws`；② `DashboardLogFeed` 缺 25s 读超时看门狗且 401 未回调重新鉴权 | 源码核对 `dashboard_log_stream.h`、`dashboard_log_feed.dart:136`、`app_state.dart:1008` |
| 2.11 运行日志查看、筛选、搜索与 `msgID` 关联 | `RecentLogs` 6 级筛选（`trace..error` 持久化）+ 点击 `msgID` 弹窗查关联链 | `logger.cpp` 6 级日志 `{seq,ts,level,tag,msg,detail?,msg_id?}` | `RuntimeLogsPage` (`runtime_logs_page.dart:325-331,514`)、`RecentLogEntry` | `部分支持`：① 缺 `TRACE` 筛选档；② 设置按钮跳错至 `section:'webui'`（应在 `basic`）；③ 未读顶层 `msg_id` 且无关联弹窗；④ 筛选未持久化 | 源码核对 `runtime_logs_page.dart:325-331,514`、`api_models.dart:284-290` |
| 2.12 日志记录级别与 Raw 模式 | `WebuiSettingsPage` 6 级下拉 (`trace/debug/info/success/warn/error`) + `raw` | `GET/PUT /api/system/log-mode` (`{level, raw}`) | `BotBasicSettingsView` (`bot_basic_settings_view.dart:864-926`) | `部分支持`：下拉列表仅 5 档，**缺 `success`**；日志页快捷入口跳错页 | 源码核对 `bot_basic_settings_view.dart:885-906` |
| 2.13 运行日志批量导出/清空 | 无 | 无导出/清空运行日志 HTTP API | 仅单条复制诊断 JSON | `受核心或平台限制` | 源码核对 `api_service.h` |
| 2.14 客户端错误日志 | 无 | 纯 App 本地文件 | `ClientErrorLogsView` + `client_error_logs.dart` | `部分支持`（App 独有，缺一键清空全部与关键字筛选） | `client_error_logs_test.dart` (4 tests) |
| 2.15 系统审计日志 | `NoticeSettingsPage` `GET /api/system/audit` | `GET /api/system/audit` 返回最近 200 条 `{items}` | `SettingsOpsViews:113-130` | `已完整`（小瑕疵：多传被忽略的 `page/pageSize` 且吞错） | 源码核对 `settings_ops_views.dart:113-130` |

---

### 模块 3：聊天、会话与适配器筛选、历史、测试台、群操作及消息操作

| 模块与具体操作 | WebUI 入口及源码 | 核心方法、路径、动作、字段 | App 入口及读写字段 | 状态与风险 | 测试或证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 3.1 统一聊天会话列表与账号筛选 | 分散在 `GroupsPage`/`PlayersPage` `ChatTab` | `GET /api/chat/recent?limit=&adapterAccount=`、`GET /api/{groups,players,friends,adapters}` | `ChatPage` (`chat_page.dart`) 独立聊天页、5 分栏、Bot 切换、15s 轮询、置顶/未读/隐藏 | `已完整`（App 强于 WebUI） | `chat_list_logic_test.dart`、`conversation_activity_test.dart` |
| 3.2 本地历史、引用解析与清空记录 | `ChatTab` 轮询 `GET .../messages`（不传 `includeQuotes`/`aroundMessageId`） | `GET/POST /api/{groups,players}/{p}/{id}/messages`；**Core Bug**：`POST /players/.../messages` (`api_service.h:6735-6739`) 漏写 `r.msgId = id;` | `ChatPage._loadRoomHistory` 完整传 `adapterAccount`/`includeQuotes=1`/`aroundMessageId`；清空仅清内存 | `部分支持`（本地历史+引用跳转完整；Core 私聊发送漏 `msgId`；清空仅清内存） | `chat_message_content_test.dart`；Core `api_service.h:6653-6750` |
| 3.3 平台补拉历史 (`/fetch-history`) | `GroupsPage` `ChatTab:1872-1875` `POST /api/groups/{p}/{g}/fetch-history` | `POST /api/groups/{p}/{g}/fetch-history` (`api_service.h:6767-6773`)：**核心限制**—忽略 body 硬调 `pickAdapter` + `count=50`，仅 OneBot/OpenOPQ/Milky 实现；返回 `requested` 异步入库 | `chat_page.dart:3708-3712` 顶栏“拉取历史”按钮仅重读本地 `GET /messages`；未接 `/fetch-history` | `缺失` + `受核心或平台限制`（App 缺失平台补拉调用，需先补核心账号选择与能力判定） | 源码核对 `api_service.h:6767-6773`、`chat_page.dart:3708-3712` |
| 3.4 聊天记录保留天数 | `GET/PUT /api/system/chat-config` | `GET/PUT /api/system/chat-config` (`retention_days`) | `settings_ops_views.dart` | `已完整` | 源码核对 `api_service.h:6842-6855` |
| 3.5 测试台 (`/api/test/message`) | `PlaygroundPage`（含语言、平台、渲染 Markdown 卡片） | `POST /api/test/message` (`main.cpp:4449-4656`) 返回 `{reply, markdown, matched, segments, error}` | `PlaygroundPage` 包装 `ChatPage` (`chat_page.dart:989,2582-2590,3017`) | `读写错误` + `部分支持`：① 选中 `openopq` 时发 `platform:"openopq"`（核心为 `"onebot_v11"`）；② 忽略响应 `markdown` 字段；③ 缺 `locale`/`role` 选择 | 源码核对 `main.cpp:4449-4656`、`chat_page.dart:989,2582-2590,3017` |
| 3.6 群基础设置（开关/锁定/欢迎语/语言/名片/人设） | `GroupsPage` `FunctionTab` (`groups-page.tsx:550-730`) 传 `adapterId`/`endpointId`，人设走 `/api/personas/*` | `PUT /api/groups/{p}/{g}` (`api_service.h:6183-6239`)：`enabled`, `locked`, `welcome`, `welcome_delay`(强字符串!), `welcome_cooldown`(强字符串!), `card`, `locale`(`zh-Hans`/`zh-Hant`/`en`/`ja`), `ai_enabled`, `adapterId`, `endpointId` | `groups_players_pages.dart:266-287,883-1013` & `chat_page.dart:3091-3120,5503-6086` | `读写错误`：**多项严重故障**：① `chat_page.dart:5980-5985` 发 `welcome_delay`/`welcome_cooldown` 为 `int` 致核心抛 JSON `type_error`；② 两处发核心不识别的 `welcome_enabled`/`welcome_msg`/`persona_id`/`default_rule`/`bot_nickname`；③ 漏传 `adapterId`/`endpointId` 被账号行遮蔽；④ `locale` 发 `zh-CN`/`en-US` 回显错位；⑤ 缺 `locked` 开关；⑥ 群列表筛选混入 `openopq`、排序读 `lastActiveAt` 而非 `lastCommandAt` | 源码核对 `api_service.h:6183-6239`、`chat_page.dart:5980-6086`、`groups_players_pages.dart:398,407,883-1013` |
| 3.7 退群与删本地记录 | `GroupsPage:899-917`：`POST .../action {action:'leave', adapterId, endpointId, removeRecord}` / `DELETE /api/groups/{p}/{g}` | `POST /api/groups/{p}/{g}/action` (`api_service.h:6242-6272`) 真退群；`DELETE /api/groups/{p}/{g}` 仅删记录忽略 `leave` 且缺 `adapterId` 报错 | `chat_page.dart:1829-1832` & `groups_players_pages.dart:319-353` 调 `DELETE` 传 `{'leave':true}` 且漏账号参数 | `读写错误`：**App 退群完全失效**：不会向平台退群，有账号行时直接报错失败 | 源码核对 `api_service.h:6168-6272`、`chat_page.dart:1829-1832`、`groups_players_pages.dart:319-353` |
| 3.8 群成员管理（禁言/解禁/踢人/名片/头衔/戳一戳） | `GroupsPage` `MembersTab`：分页、空重试、`card`/`title`/`ban`(自选时长)/`unban`/`kick`/`poke` | `GET .../members`（不含 `muted`/`shutUpTimestamp`）；`POST .../member-action`（含 `adapterId`/`endpointId`）；`POST .../poke`（核心用 `pickAdapter`） | `GroupMembersManagerView` (`shared_detail_views.dart:1201-1348`) + `chat_page.dart:1307-1565` | `读写错误` + `部分支持`：① 聊天页成员菜单漏传 `adapterId`/`endpointId`、不验 `botRole`、按不存在的 `muted`/`shutUpTimestamp` 判断导致**永远无法显示解禁**；② 管理页禁言硬编码 600s、缺专属头衔 `title`、无分页 | 源码核对 `api_service.h:6275-6487`、`chat_page.dart:1307-1565`、`shared_detail_views.dart:1201-1348` |
| 3.9 QQ 官方群管理（状态/公告/审批/禁言/策略/白名单） | `GroupsPage` + `qq-group-panel.tsx`：全覆盖 `status`/`announces`/`requests`/`mute`/`strategies`（含白名单与立即执行） | `GET/POST /api/groups/{p}/{g}/qq-official-admin` (`api_service.h:6515-6613`) | `QQGroupAdminView` (`qq_group_view.dart`) 仅覆盖 `botState`/`info`/`announces`/`recall` | `部分支持`：App **缺失** `requests`（入群审批）、`mute`（禁言列表与管理）、`strategies`（自动审批策略 CRUD/执行/白名单）；`blacklist`/`removeMembers` 双端均未接入 | `test/qq_group_test.dart`；Core `api_service.h:6515-6613` |
| 3.10 群文件（列表/子目录/上传/下载/直链） | `GroupsPage` `FilesTab` 支持 `folder`/`folderId` 子目录、上传、下载、直链 | `GET .../files?folder=`, `file-url`, `file-download`, `POST .../file-upload`（核心用 `pickAdapter`） | `GroupFilesManagerView` (`shared_detail_views.dart:944-1107`) | `部分支持` + `受核心或平台限制`：App 忽略 `folders` 无法进子目录，缺 `file-url` 直链复制；多账号受核心 `pickAdapter` 限制 | 源码核对 `api_service.h:6303-6458`、`shared_detail_views.dart:944-1107` |
| 3.11 普通平台好友/加群申请 | 自动策略 `/api/system/events` | 无人工待审队列 REST 接口 | `BotBasicSettingsView` 配置自动策略 | `受核心或平台限制` | 源码核对 `main.cpp` |
| 3.12 消息发送、引用回复、撤回与转发 | `ChatTab` 文字/图片/贴纸/文件（无引用回复、无转发、无 QQ 表情） | `POST .../messages {text,adapterId,endpointId,replyTo}`；仅 QQ 官方支持撤回 REST；无合并转发 REST | `ChatPage` 完整文字/图片/剪贴板/拍照/QQ 表情/贴纸/`@全体`/Markdown/引用回复/QQ 官机撤回/客户端多目标转发 | `部分支持` + `读写错误`：App 整体强于 WebUI，但 `chat_page.dart:2206` `canForward` 比对 `bot!.type` 而非 `chatPlatform` 导致 **OpenOPQ 转发永远禁用**；其他平台撤回与合并转发受核心限制 | 源码核对 `chat_page.dart:2206` |

---

### 模块 4：平台连接（6 种适配器全核对）

| 模块与具体操作 | WebUI 入口及源码 | 核心方法、路径、动作、字段 | App 入口及读写字段 | 状态与风险 | 测试或证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 4.1 适配器列表、CRUD、启停、重连、测试 | `AdaptersPage` + `AdapterCard` | `GET/POST /api/adapters`、`PUT/PATCH/DELETE /api/adapters/{id}`、`reconnect`、`test` (`api_service.h:2987-3317`) | `AdaptersPage` (`adapters_page.dart`) | `部分支持`：CRUD/启停/重连/测试完整；详情抽屉漏显 `appId`/`qqNumber`/`eventEndpoint`/`heartApiKeyConfigured`/`lastActive` 及各专属操作入口 | 源码核对 `adapters_page.dart:1022-1063` |
| 4.2 OneBot v11 配置与编辑 | `AdapterForm` (`adapter-form.tsx`) | `PUT /api/adapters/{id}` 局部合并：`connectionMode(forward_ws\|reverse_ws\|http)`, `endpoint`, `accessToken`(存在即覆写,`""`清空), `heartApiKey`, `enabled` | `AdaptersPage` (`adapters_page.dart:306-313,438-445,1228`) | `读写错误`：**严重配置破坏**：① 编辑既有 `http` 模式静默改为 `forward_ws`；② 预填明文 Token 却提示“留空保持不变”，清空提交 `accessToken:""` **直接抹除原 Token** | 源码核对 `adapters_page.dart:306-313,442,1228` |
| 4.3 OneBot 反向 WS 连接信息弹窗 | `ReverseWsInfo` (`reverse-ws-info.tsx`) 调 `network-info` + 刷新 + 一键复制 | `GET /api/system/network-info`、`POST .../refresh` | 无入口 | `缺失` | 源码核对 `reverse-ws-info.tsx`、`adapters_page.dart` |
| 4.4 Milky 配置与编辑 | `AdapterForm` (`adapter-form.tsx:199`) | `endpoint`, `eventEndpoint`, `accessToken`, `heartApiKey`, `enabled` | `AdaptersPage` (`adapters_page.dart:394`) | `读写错误`：编辑时清空 `accessToken` 不发该键，已配置 Token 无法清空（WebUI 同有此问题） | 源码核对 `adapters_page.dart:394`、`api_service.h:3167-3177` |
| 4.5 Discord / KOOK 配置与编辑 | `AdapterForm` | `accessToken`, `heartApiKey`, `enabled` | `AdaptersPage` (`adapters_page.dart:400-416`) | `已完整`（编辑留空省略不覆写，无丢失风险；仅预填圆点与提示略歧义） | 源码核对 `adapters_page.dart:400-416` |
| 4.6 QQ 官方配置、扫码登录与高级选项 | `AdapterForm` + `OfficialBotAccount` | `appId`, `appSecret`(GET 不返,非空才更), `qqReceiveMode(gateway\|webhook)`, 5 项高级开关；`POST/GET /api/adapters/qq-official/qr/*` | `AdaptersPage` + `OfficialQrLogin` (`official_qr_login.dart`) | `已完整`（无脱敏密钥回写，不覆写 `qqNumber`） | 源码核对 `adapters_page.dart:317-360`、`official_qr_login.dart` |
| 4.7 QQ 官方 Webhook 回调地址与公网告警 | `OfficialConnectionInfo` + `OfficialWebhookWarning` | `POST /qq-official/webhook` (`api_service.h:2962-2984`) | 无入口 | `缺失` | 源码核对 `official-connection-info.tsx`、`adapters_page.dart` |
| 4.8 OpenOPQ 配置与内置登录流程 | `AdapterForm` + `OpenOpqLogin` (`openopq-login.tsx`, 2s 轮询进度/二维码/取消/断开) | `GET /api/adapters/{id}/openopq`、`POST /api/adapters/{id}/openopq/{login\|cancel\|disconnect}` (`api_service.h:3273-3296`) | 表单已配 `name`/`qqNumber`/`openopqTransport`/`heartApiKey`；**内置登录 0 实现** | `缺失`（高严重度：OpenOPQ“能配不能登”，且 `settings_cloud_mcp_views.dart:512-523` 对 OpenOPQ 暴露非法清空 `heartApiKey` 按钮） | 源码核对 `api_service.h:3273-3296`、`openopq-login.tsx`、`settings_cloud_mcp_views.dart:512-523` |
| 4.9 账号级/平台级作用域设置与账号人设策略 | `SettingsPage` 作用域 + `PersonaAccessDialog` (`PUT /api/adapters/{id}` 读写 `personaSelection`/`selectablePersonaIds`/`defaultPersonaId`) | `scoped_settings.h`（OpenOPQ 平台为 `onebot_v11`）；`adapterToJson` + `updateAdapterPersonaPolicy` (`api_service.h:287-289,342-369`) | `BotBasicSettingsView:22,1041,1106` 误把 `openopq` 列为平台作用域；账号级人设策略完全无 UI | `读写错误` + `缺失`：① `adapter.openopq` 写入死配置永不生效；② 缺失账号级人设选择策略（编辑适配器本身不会覆盖核心既有策略） | 源码核对 `bot_basic_settings_view.dart:22,1041,1106`、`api_service.h:342-369` |

---

### 模块 5：扩展管理（JS 插件、Lua 模组、规则、牌堆）

| 模块与具体操作 | WebUI 入口及源码 | 核心方法、路径、动作、字段 | App 入口及读写字段 | 状态与风险 | 测试或证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 5.1 JS 插件：列表/详情/启停/删除/重载/上传 | `/modules` (`modules-page.tsx`) | `GET /api/plugins/js`、`POST /api/plugins/js/{toggle,delete,reload,upload}` (`api_service.h:636-806`) | `modules_rules_decks_pages.dart:87-374` | `部分支持`：基础流程对齐；详情缺 `homepage`/`license`/`updateUrl`/`commandList`/`superseded`/`ruleCompat`，未禁用 `superseded` 开关；双端上传均未提供 `signature` 字段 | 源码核对 `api_service.h:636-806`、`modules_rules_decks_pages.dart:87-374` |
| 5.2 JS 插件：配置编辑与 KV 存储 | `ConfigDialog`（分类型控件）+ `StoragePanel`（表格/导出/确认清空） | `POST /api/plugins/js/config` (`{items:[{ext,key,value}]}`)；`GET /api/plugins/js/storage?file=`、`POST .../clear` | `modules_rules_decks_pages.dart:445-505,1604-1693`（纯 JSON 编辑、无确认清空） | `部分支持`：单文件多 `ext` 同名 `key` 会互相覆盖；存储缺导出且清空无二次确认 | 源码核对 `modules_rules_decks_pages.dart:453-489,1624-1687` |
| 5.3 JS 插件：检查更新与在线更新 | 批量「检查全部更新」+ 单插件更新 | `POST /api/plugins/js/check-update` (`{ok,hasUpdate,current,latest,updateUrl,error}`)、`update` | `modules_rules_decks_pages.dart:218-262` 读 `latestVersion`/`changelog` | `读写错误`：响应字段读错导致永远看不到新版本号与错误原因；缺批量检查入口 | 源码核对 `api_service.h:719-721`、`modules_rules_decks_pages.dart:238` |
| 5.4 Lua 模组：列表/启停/删除/重载/上传预检 | `/modules` Lua 选项卡（`.lua,.zip,.json` Base64 + `dry_run:true` 展示 `permissions`/`risks`） | `GET /api/mod/lua`（描述为 `brief`）；`POST /api/mod/lua/{toggle,delete,reload,upload}`（`upload` 强制 `base64Decode(content)`，`dry_run` 返回 `permissions`/`risks`） | `modules_rules_decks_pages.dart:134-189,323,516` 仅选 `.lua`、发 UTF-8 明文、预检读 `warnings`、详情读 `desc` | `读写错误`：**致命**：未 Base64 编码致上传解码失败/乱码；预检读 `warnings` 致风险权限提示完全失效；不支持 `.zip`/`.json` | 源码核对 `main.cpp:4692-4792`、`modules_rules_decks_pages.dart:138-188` |
| 5.5 规则包 (JSON)：列表/新建/编辑/启停/导出/删除/测试 | `/rules` (`rules-page.tsx` + `rule-editor.tsx` 可视化表单含 COC7R 选项 + 实时测试 `{content,command,attrs,nick}`) | `GET /api/rules`、`GET /api/rules/file`、`POST /api/rules/{upload,toggle,delete,test}`、`PUT /api/rules/save` | `modules_rules_decks_pages.dart:661-883,1695-1801` (`_RuleTesterSubPage`) | `读写错误` + `部分支持`：**实时测试双致命 Bug**：① `_ctrl` 写成 getter 每次重建丢输入且泄漏；② 漏传 `content` 与 `command` 永不命中；另未过滤 `ownerBundle` 子规则，缺新建/导出/可视化编辑/删除确认 | 源码核对 `main.cpp:4659-4682`、`modules_rules_decks_pages.dart:671,1705-1725` |
| 5.6 规则整合包 (Bundle ZIP)：列表/导入/启停/删除 | `/rules` 整合包区（JSON+Base64 上传，按 `folder` 启停/删除） | `GET /api/rulepacks`（以 `folder` 为标识，无 `id`）；`POST /api/rulepacks/{upload(JSON Base64),toggle({folder,enabled}),delete({folder})}` | `modules_rules_decks_pages.dart:714-733,892-1044`：上传用 multipart；启停/删除传 `id`（为 `null`） | `读写错误`：**整合包写操作全线失效**（上传必报 JSON 解析错，启停/删除必拒目录标识无效） | 源码核对 `main.cpp:4875-5172`、`modules_rules_decks_pages.dart:722-727,938-962,1034` |
| 5.7 牌堆：编辑、导入 (`.json`/`.deck`)、导出、内置复制、重载 | `/decks` (`decks-page.tsx` + `deck-editor.tsx`)：`.deck` 先 `inspect=1`+409 覆盖；导出按响应头保留 `.deck`/`.json`；内置复制选词条传 `{filename,entry,targetFilename}` | `GET /api/decks`、`GET/PUT /api/decks/file`、`DELETE /api/decks/file/{name}`、`POST /api/decks/{reload,upload,package,copy}`、`GET /api/decks/export` | `modules_rules_decks_pages.dart:1129-1471,1803-2086` | `读写错误` + `部分支持`：① 内置复制漏传 `entry` 与 `targetFilename` **100% 失败**；② 导出带图/跨依赖 `.deck` ZIP 强存为 `.json` 损坏文件；③ `.deck` 导入缺 `inspect=1` 与 409 覆盖；④ 缺可视化词条编辑与删除确认 | 源码核对 `main.cpp:5337-5388`、`deck_package.cpp:35-147`、`modules_rules_decks_pages.dart:1203-1256` |

---

### 模块 6：高级回复、QQ 官方机器人、指令及人设、帮助目录和文件

| 模块与具体操作 | WebUI 入口及源码 | 核心方法、路径、动作、字段 | App 入口及读写字段 | 状态与风险 | 测试或证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 6.1 自定义回复：CRUD、多条件、多回复加权、作用域与限制 | `/replies` (`replies-page.tsx` + `reply-form.tsx`) | `GET/POST /api/replies`、`PUT/PATCH/DELETE /api/replies/{id}` (`reply_definition.h:18-114`)：`matchType(keyword\|prefix\|regex\|search)`, `matchContent`, `replyContent`, `conditions:[{type,content}]`, `logic(and\|or)`, `results:string[]`, `resultWeights:int[]`, `priority`, `enabled`, `prob`, `cooldownSec`, `cooldownNotice`, `dayLimit`, `dayLimitNotice`, `scopeMode`, `scopeIds`, `scopeUsersMode`, `scopeUsers`, `channelScope`, `channelTarget` | `replies_commands_help_pages.dart:198-213,426-669` 读写 `name`/`pattern`/`reply`/`replies`/`cooldown`/`exact` | `读写错误`：**高危全字段错配**：列表读空、新建必被核心拒单、编辑修改被静默忽略、`exact`/`keyword`/`search` 语义错乱；缺失多条件、逻辑、权重、通道/账号、优先级、日限、冷却/日限提示与群/用户范围 | 源码核对 `reply_definition.h:18-114`、`api_service.h:455-499,4576-4642`、`replies_commands_help_pages.dart:198-213,452-514` |
| 6.2 因果规则：多条件/多动作/计数器/API/冷却 | `/replies` (`causal-rule-table.tsx` + `causal-rule-editor.tsx`) | `GET/POST /api/causal/rules`、`PUT/DELETE /api/causal/rules/{id}` (**全量替换**)、`toggle`、`cooldowns/clear` (`causal_rule_manager.cpp:68-174,345-400`)；回复动作 `replies` 仅认 `string[]` | `replies_commands_help_pages.dart:219-285,671-869` 仅单条件单动作，发 `replies:[{text,weight:1}]` | `读写错误`：**灾难性数据丢失**：① 发对象数组被核心跳过导致回复恒清空为 `[]`；② `PUT` 全量替换保存即**永久清除**第 2+ 条件/动作、计数器/API 动作、`logic`/`scope`/`scopeIds`/`priority`/`cooldownMs`/`cooldownKey` | 源码核对 `causal_rule_manager.cpp:120-174,345-400`、`replies_commands_help_pages.dart:706-761` |
| 6.3 计数器管理 | `CounterManager` (`counter-manager.tsx`) | `GET /api/counters`、`PUT/DELETE /api/counters/{key}` | `replies_commands_help_pages.dart:147-168,287-304,871-991` | `部分支持`：读写正常，但列表不显 `ruleId`/`scope`/`scopeId`/`key` 同名难区分，删除无确认 | 源码核对 `replies_commands_help_pages.dart:148-167,295-302` |
| 6.4 戳一戳回复设置 | `PokeReplyButton` (`poke-reply-button.tsx`) | `GET/PUT /api/system/events` (`values:{poke_reply:Object, poke_enabled:bool}`, `api_service.h:4008-4019`) | `replies_commands_help_pages.dart:66,76,306-322` 把 `poke_reply` 当纯字符串发送 | `读写错误`：**100% 保存失败**（核心强校验 `poke_reply must be an object`）；读取时把对象强转字符串；缺作用域/启停/多加权回复/映射指令 | 源码核对 `api_service.h:4008-4019`、`replies_commands_help_pages.dart:76,315-318` |
| 6.5 触发式广播 | `BroadcastBar` (`broadcast-bar.tsx`) | `GET/POST/DELETE /api/broadcast` (`{active,content,pushed,total}`，POST 仅读 `content`) | `replies_commands_help_pages.dart:67,77-78,324-353` 读写 `message`/`text` | `读写错误`：**读/写全故障**：读回显恒空、发布必报 `empty` 失败（仅删除可用） | 源码核对 `api_service.h:2047-2073`、`replies_commands_help_pages.dart:77,345-348` |
| 6.6 回复/因果匹配测试与富文本编辑工具 | `ReplyMatchPreview` + `CausalRuleEditor` 草稿测试 + `VariablePicker`/`FormulaPicker`/`PresentationTemplateEditor`/`MarkdownToolbar` | `POST /api/replies/test` (`nickname`, `scope`, `platform`, `adapterId`...)、`POST /api/causal/rules/test` (`msg`, `rule?`...) | `replies_commands_help_pages.dart:1104-1235`（回复测试传 `nick` 而非 `nickname`，因果不支持草稿 `rule`，输出原始 JSON）；无变量/公式/展示组件工具栏 | `部分支持`（测试）+ `缺失`（变量/公式/展示组件编辑辅助） | 源码核对 `main.cpp:4390-4447`、`api_service.h:6909-6939`、`replies_commands_help_pages.dart:1130-1143` |
| 6.7 QQ 官方机器人：菜单、指令面板、消息卡片/Markdown 与素材 | `/qq-official` (`qq-official-page.tsx`, `qq-menu-editor.tsx`, `qq-panel-editor.tsx`, `qq-media-editor.tsx`) | `GET/POST /api/adapters/{id}/qq-official-actions`（`qq_get/set_menu`、`qq_*_panel*`、`qq_send_message`、`qq_material_*`）；**自动触发 `tuwen` 卡片核心不支持**（骰点富文本卡片走 `message_format="card"`） | 仅 `/files` 有简版官机素材库；菜单/面板/卡片与 Markdown 发送器 **0 实现** | `缺失`（菜单/面板/消息卡片与 Markdown 发送器）+ `受核心或平台限制`（无自动触发 `tuwen` 图文卡片） | 源码核对 `qq_official_adapter.h:282-498,2398-2558`、`qq-official-page.tsx` |
| 6.8 指令目录、人设 CRUD/复制/导入导出/随机池、模板编辑与导入 | `/commands` (`commands-page.tsx`, `persona-manager.tsx`, `weighted-template-editor.tsx`, `persona-access-dialog.tsx`) | `/api/commands`、`/api/i18n/{all,locales}`、`/api/personas/*` (`copy`, `import`, `export`, `activate`, `active`, `pool`)、`/api/templates/*` (`PUT`, `DELETE`, `export`, `import`, `@dicenext:weighted:v1`) | `replies_commands_help_pages.dart:1241-2254` | `读写错误` + `缺失`：① 人设/模板导出用 `getBytes` 存下 `{code,message,data}` 外层包络致**无法再导入**；② 缺失复制人设、导入人设、导入模板、切回默认 `id=0`、随机池自定义权重、多变体权重编辑器（裸露 `@dicenext:weighted:v1` 易改坏）；③ 全部文案硬截断 150 条且硬编码 4 语种 | 源码核对 `persona_manager.cpp:616-620`、`weighted_templates.h`、`replies_commands_help_pages.dart:1439,1663-1865,2056` |
| 6.9 模板 Markdown 单条/批量转换（含 `dryRun`）与渲染预览 | `commands-page.tsx:279-305,653-766,899-920` | `POST /api/templates/{markdown-source,convert-markdown,preview}` (`api_service.h:2262-2309`) | 0 实现 | `缺失` | 源码核对 `api_service.h:2262-2309` |
| 6.10 帮助目录与帮助文件 CRUD / 导入导出 | `/help` (`help-docs-page.tsx`) | `GET /api/help?lang&q&kind&source&page&size&management=1`（`i18nKey`）、`GET /api/help/groups`；`GET/POST/DELETE /api/help/file*` | `replies_commands_help_pages.dart:2288-2822` | `读写错误` + `部分支持`：① 帮助目录传 `pageSize=80` 而非 `size` 且无翻页；② 读 `templateKey` 而非 `i18nKey` 致所有目录项不可编辑，且保存漏 `locale`/`format`；③ 帮助文件新建占位误写 `my_help.json`（会存成 `.json.md`）、缺导入导出与重名/删除确认 | 源码核对 `api_service.h:4117-4243`、`replies_commands_help_pages.dart:2296,2328-2339,2648-2651` |

---

### 模块 7：人工智能与知识库（全量字段级核对）

| 模块与具体操作 | WebUI 入口及源码 | 核心方法、路径、动作、字段 | App 入口及读写字段 | 状态与风险 | 测试或证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 7.1 AI 总开关与 Patch 合并策略 | `/ai` (`ai-page.tsx`) 分段局部提交，总开关关时警示 | `GET/PUT /api/system/ai` (`ai_settings_patch.h` RFC 7396 **对象递归合并、8 个数组整块替换**；`GET` 含只读 `defaults`) | `ai_page.dart:139-161` `_saveAi` 全量提交 `{..._aiCfg, ...patch}` | `部分支持`：全量回传在并发修改其他段时会用陈旧副本覆盖；缺总开关关闭警示 | Core `test_ai_settings.cpp:654-664`；`ai_page.dart:139-161` |
| 7.2 提供商管理 (CRUD/预设/Key/删除防护) | `ai-page.tsx:266-376` 5 预设、`http(s)://` 校验、引用拦截 | `providers[]`: `{id, name, base_url, api_key, enabled}`（GET 明文返、PUT 原样写） | `_AiProviderEditorSubPage` (`ai_page.dart:794-964`) | `部分支持`：① 预填旧明文但留空分支保旧值导致**无法清空 Key**；② 缺删除引用拦截（直接令绑定模型失效）；③ 缺预设与 URL 协议校验 | 源码核对 `api_service.h:896-899`、`ai_page.dart:824-856` |
| 7.3 模型管理（基础 `kind`/`vision` + 调优/计费/配额） | `ai-page.tsx` + `AiModelOptions` (`ai-model-options.tsx`)：完整 `kind(chat\|embedding)`、`vision`、`thinking*`/`reasoning_effort`/`max_tokens(0..393216,def 0)`/`price_*`/`off_peak`/`token_limit`/`cost_limit`/`used_*` | `models[]` (`api_service.h:903-928`, `ai_model_options.h:34-93`)：非 `"embedding"` 强转 `"chat"`；`max_tokens=0` 跟随调用方；`used_*` 只读自动回填 | `_AiModelEditorSubPage` (`ai_page.dart:966-1196`)：`_kinds=['chat','embed','vision','speech','rerank']`、`max_tokens` 默认写 `2048` | `读写错误`：**高危**：① 写 `kind:"embed"` 被核心静默强转为 `"chat"`，**App 无法创建嵌入模型**；② 缺 `vision` 布尔开关，**无法启用任何视觉模型**；③ 默认写 `max_tokens:2048` 强行覆盖调用方预算；④ 缺失全部 thinking、定价、谷时定价、配额与用量展示 | Core `ai_model_options.h:34-93`；App `ai_page.dart:994-1045` |
| 7.4 模型连通性测试与诊断 | `ai-page.tsx:319-325,513-522` 传未保存草稿、展示 `ok`/`latencyMs`/`totalTokens`/`cost`/`reply`/`error` | `POST /api/system/ai/test` (`api_service.h:1287-1321`) 失败仍返 `code:0, data:{ok:false,error,...}`，超时 30s | `_testModel` (`ai_page.dart:163-185`) 不验 `res['ok']`、读 `latency_ms`、15s 超时、编辑页测旧对象 | `读写错误`：**假阳性误报**：测试失败也提示“测试通过”，延迟恒空，不显示错误/回复/Token/费用 | 源码核对 `api_service.h:1307-1319`、`ai_page.dart:168-184` |
| 7.5 全局请求参数 (`params`) | `ai-page.tsx:455-467` 完整 5 字段 | `params`: `{temperature(0.7), top_p(1.0), max_tokens(1024), frequency_penalty(0.0), presence_penalty(0.0)}` | `_AiGlobalParamsSection` (`ai_page.dart:1329-1483`) 写 `temperature`/`top_p(def 0.95)`/`timeout_sec`(幽灵) | `读写错误`：`timeout_sec` 被核心静默丢弃；缺 `max_tokens`/`frequency_penalty`/`presence_penalty`；`top_p` 默认值错；缺 `didUpdateWidget` | 源码核对 `api_service.h:943-950`、`ai_page.dart:1352-1477` |
| 7.6 用途路由 (`usages`) | `ai-page.tsx:44-58,528-586` 11 用途、4 策略、排序、权重 1..100、`embed` 限 1 个、按 `kind`+`vision` 过滤 | `ai_usage.h:20-83` 精确 11 键：`reply, decision, polish, translate, summary, extract, npc, mood, vision(needVision), speech(无回退), embed(embedding,限1,priority)`；4 策略 `balance\|random\|priority\|weight` | `_usageDefs` (`ai_page.dart:45-58,1198-1327`) 用错键 `memory`/`tools`/`rerank`、缺 `decision`/`extract`/`mood`、仅 2 策略、保存硬写 `weight:1` | `读写错误`：**高危数据破坏**：① 3 伪键写入被丢弃，3 真实键缺失；② **保存将所有非 1 权重覆写为 `1`**，且列表误把 `random`/`weight` 显成均衡；③ 缺排序、缺 `kind`/`vision`/`embed` 数量校验 | Core `ai_usage.h:20-83`、`test_ai_settings.cpp:531-588`；App `ai_page.dart:45-58,1286-1313` |
| 7.7 对话 (`chat`)、润色 (`polish`)、翻译 (`translate`)、NPC (`npc`)、语音 (`speech`) | `/ai/{chat,polish,translate,npc}` 各独立完整表单 + “载入默认” | `chat` 14 字段(`prompt`)、`polish`(`mode`/`cov`/`persona`/`prompt`)、`translate`(`cov`/`langs[]`/`prompt`)、`npc`(`enabled`/`list[]`含 `mood_enabled`)、`speech`(`enabled`) | 共用 `_AiFeatureEditorSubPage` (`ai_page.dart:1485-1583`) 全部写 `system_prompt` | `读写错误`：**高危**：① 5 功能提示词全部误写 `system_prompt`（核心读 `prompt`，`npc`/`speech` 无提示词）导致**保存全部丢失**；② 缺失对话 12 字段、润色 `mode`/`cov`/`persona`、翻译 `langs[]`/`cov`、NPC 角色列表 `npc.list[]` 全部 CRUD | 源码核对 `api_service.h:933-1073`、`ai_page.dart:62-66,1512-1574` |
| 7.8 工具权限 (`tools`)、白名单 (`whitelist`)、图像识别 (`vision`)、短长期记忆设置 (`memory`) | `/ai/chat` 四张独立配置卡片 | `tools`(7项+`max_rounds`), `whitelist`(`enabled`+`list[]`), `vision`(7项, `pass_url` 强 `false`), `memory.{short,long}` | 0 入口 | `缺失`（4 大模块设置均完全缺失） | 源码核对 `api_service.h:1011-1089`、`ai-page.tsx:812-1069` |
| 7.9 全局 AI 记忆管理（摘要/事实/别名编辑与审批） | `<AiMemoryDialog>` (`ai-memory-dialog.tsx`) 分 `summary`/`fact`/`alias`、群筛、分页、详情/溯源/历史、`PUT` 乐观锁冲突检测、别名审批 | `GET/PUT/POST/DELETE /api/system/ai/memory` (`api_service.h:1155-1283`)：`?kind=summary\|fact\|alias[&scope_id=][&id=]`；`PUT` 校验 `previous_content`/`previous_approved` | `ai_page.dart:115,561-613` 无参 `GET`（仅拉 `summary`）、读 `type`/`groupId`、无确认直接 `DELETE` | `读写错误`：**高危**：① 无 `?kind=` 永远看不到 `fact`/`alias`；② 读错字段致全部摘要误标 `fact · group`；③ 缺失 `PUT` 编辑、乐观锁冲突处理、别名审批、群筛、详情与 `POST` 立即折叠 | Core `test_chat_persistence.cpp:135-189`；App `ai_page.dart:115,567-606` |
| 7.10 分群 AI 开关与记忆 | `GroupsPage` 人工智能 Tab | `PUT /api/groups/{p}/{g}` (`ai_enabled`, def `true`) + `/api/system/ai/memory` | `GroupAiMemoryManagerView` (`shared_detail_views.dart:338-556`) | `等效入口`（小问题：调用方判 `ai_enabled == true` 而非 `!== false`，缺手动刷新） | 源码核对 `shared_detail_views.dart:385-449` |
| 7.11 知识库设置、自定义条目 CRUD、导入与检索测试 | `/ai/knowledge` (`knowledge-page.tsx`) 全部设置 + FAQ 问法/直答/启停 + 检索测试详情 | `GET /api/knowledge/status`、`GET/PUT /api/knowledge/settings` (`enabled,sources,top_k,min_score,max_chars,faq_direct,faq_threshold,semantic`)、`GET/POST/DELETE /api/knowledge/entries` (`questions,direct,enabled` 整条替换)、`import`、`search` | `ai_page.dart:187-206,620-691,1585-1967` | `读写错误`：**双重高危**：① 设置错写 `topK`/`threshold`（应为 `top_k`/`min_score`）**保存完全失效**，且把 `embedModel` 布尔渲染成 `"true"/"false"`；② 编辑自定义条目不传 `questions`/`direct`/`enabled`（核心整条替换）**直接清空 FAQ 问法与直答开关**；③ 检索测试缺 `faq` 直答卡、`below` 明细与耗时/来源/覆盖度 | Core `knowledge_base.h:137-206,321-342`；App `ai_page.dart:633-643,1694-1698,1935-1941` |

---

### 模块 8：数据管理（群组、玩家、角色卡、跑团记录、文件素材、权限与黑白名单）

| 模块与具体操作 | WebUI 入口及源码 | 核心方法、路径、动作、字段 | App 入口及读写字段 | 状态与风险 | 测试或证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 8.1 玩家列表、信任等级/骰主、拉黑与删好友 | `PlayersPage` (`players-page.tsx:1-540`) | `GET/PUT /api/players*`、`POST/DELETE /api/masters*`、`POST /api/players/{p}/{u}/delete-friend` | `groups_players_pages.dart:1084-1561` + `shared_detail_views.dart:1592-2065` | `读写错误`：选 Master(256) 仅 `PUT /api/players` 不写 `/api/masters`，核心不认其骰主身份；删好友未校验实际好友列表 | 源码核对 `command_router.h:2112-2119`、`shared_detail_views.dart:1592-1602` |
| 8.2 普通角色卡与玩家设置 | `PlayersPage:540-820`（删除属性发 `value:null`，删玩家设置省略 `value`） | `GET .../detail`、`POST .../card-attr` (`value:null`删键)、`POST .../card-del`、`POST .../setting` (`{groupId,key,value?}`) | `shared_detail_views.dart:1468-2275` | `读写错误`：① 编辑角色卡删除属性未发 `value:null`，刷新后全部复活；② 玩家设置读 `s['scope']`（应为 `groupId`）导致群范围恒空且无法删除 | 源码核对 `api_service.h:5994-6069`、`shared_detail_views.dart:1666-1677` |
| 8.3 玩家 Lua 角色卡与 Lua 变量 | `PlayersPage:820-950` | `POST /api/players/{p}/{u}/luacard` (`{groupId,cardName,data?}`，省略/`null` 删除)；`POST .../luavar` | `shared_detail_views.dart:2240-2292`（Lua 变量完整，Lua 卡只读） | `缺失`（Lua 角色卡编辑与删除 0 实现） | 源码核对 `api_service.h:6070-6097`、`shared_detail_views.dart:2279-2290` |
| 8.4 跑团记录与跨群跑团 | `LogsPage` 双标签 | `GET/DELETE /api/logs*`、`export`、`upload`；`GET/PUT/DELETE /api/game-sessions*`（`status: 0=录制中, 1=暂停, 2=已结束`） | 顶层 `GameLogsPage`（完整）；群详情 `GroupLogsManagerView:907` | `已完整`（顶层）/ `读写错误`（群详情误判 `status==1` 为录制中） | 源码核对 `game_logs_page.dart`、`shared_detail_views.dart:907` |
| 8.5 图片素材库与回收站 | `FilesPage` + `ImageResourceBrowser` | `/api/resources/images/{,file,upload,directories,operation,usages,scan,migration,archive,extract}`（回收站 `restore`/`purge` 按 `id` 查 `WHERE id=? AND trashed=1`） | `logs_files_pages.dart:641-644,1374-1389` | `读写错误`：**高危**：回收站 `restore`/`purge` 传 `path` 而非核心要求的 `id`，**恢复和彻底删除必败** | Core `image_resource_service.cpp:439-444`；App `logs_files_pages.dart:641-644,1374-1389` |
| 8.6 权限管理、白名单模式与黑白名单 | `BanlistPage` + `CloudBanCard` | `/api/masters*`、`/api/banlist*`、`/api/cloudban/*` | `permissions_stats_pages.dart:73-75,151,357` | `读写错误`：**高危**：① 过滤并展示 `p['trust']`（核心为 `trustLevel`）致**信任用户列表恒空**；② 加骰主硬编码 `adapter_id:''` 致 QQ 官机必败 | 源码核对 `api_service.h:5864`、`permissions_stats_pages.dart:73-75,151,357` |

---

### 模块 9：系统设置全部分类

| 模块与具体操作 | WebUI 入口及源码 | 核心方法、路径、动作、字段 | App 入口及读写字段 | 状态与风险 | 测试或证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 9.1 系统基础设置（9 项含敏感词测试） | `SettingsPage` + `RandomSourceCard` + `TraySettings` + `IdentityEmailSettings` | `GET/PUT /api/system/{autostart,timezone,random-source,tray,js-fetch,censor,identity-email,plugin-verify,log-mode}`；`POST /api/system/censor` 返回 `{matched:bool,...}` | `SystemBasicSettingsView` (`bot_basic_settings_view.dart`) | `读写错误`（局部）：敏感词测试 (`bot_basic_settings_view.dart:414-419`) 把布尔 `matched` 当 `List` 解析，**命中敏感词恒报未命中** | 源码核对 `api_service.h:2691-2694`、`bot_basic_settings_view.dart:414-419` |
| 9.2 骰娘功能设置（作用域/引擎/SN/前缀/审批/清理/图床） | `SettingsPage` + `ExpressionEngineOrder` + `SnAutoSetting` + `CleanupSettingsCard` | `GET/PUT /api/system/global`（`qq_sn_banner` 为字符串枚举 `small_red\|quote\|plain\|custom\|off`、`image_host.provider`）；`events` 等 | `BotFeatureSettingsView` (`bot_basic_settings_view.dart:2590-3549`) | `读写错误`：**高危**：① `qq_sn_banner` 当布尔读写，写回 `true/false` 必被核心拒绝；② `image_host` 错写 `preset` 而非 `provider` 且缺 `headers`/`extra_fields`/`public_base` UI；③ 缺 `group_license_*` 审批策略；④ 表达引擎自定义不可逐项开关；⑤ 作用域含无效 `openopq` | 源码核对 `api_service.h:3407`、`image_host.h:107-117`、`bot_basic_settings_view.dart:2590,3532-3549` |
| 9.3 云服务（云日志站/云黑名单/心跳 Key） | `CloudSettingsPage` + `CloudServices` | `/api/log-sites*`、`/api/cloudban/*` (`min_danger:1-3`, `sync_interval>=600`)、`PUT /api/adapters/{id}` | `settings_cloud_mcp_views.dart:1-734` | `部分支持`：云黑名单范围超限（选 1–5/300s 会被核心截断）；对 OpenOPQ 暴露非法清空 Key 按钮；缺云角色卡 `.pc cloud` 说明卡 | 源码核对 `settings_cloud_mcp_views.dart:377-413,512-523` |
| 9.4 MCP 服务 | `McpPage` (`mcp-page.tsx`) | `/api/system/mcp*`（含 `grants`, `rotate`, `self-check`, `audit`, `card-options`, `card-details`, `operations/{id}`） | `settings_cloud_mcp_views.dart:735-1716` | `部分支持`：缺已有凭据续期 `expires_days`、缺带 `token`/`tool` 自检、未调 `card-details` 与 `operations/{id}`、审计缺 `client_id` 筛选 | 源码核对 `mcp_service.cpp:408-625`、`settings_cloud_mcp_views.dart:735-1716` |
| 9.5 通知设置（通知窗口、目标搜索与测试） | `NoticeSettingsPage` + `NoticeWindowEditor`（多策略/事件级/来源过滤/显式发送账号/目标搜索 `/targets`） | `GET/POST/PUT/DELETE /api/system/notice/windows*`、`test`、`GET /api/system/notice/targets` (`notice_api.cpp:114-320`) | `settings_ops_views.dart:1-685` | `读写错误`：**严重配置丢失**：① 新建 chat 窗口硬编码 `delivery:'auto'` 无发送账号必被核心拒绝；② **编辑已有窗口会将全部多策略、事件级订阅、来源过滤及独立发送账号覆盖抹平为单条 `levels+all`**；③ 未接 `GET /api/system/notice/targets` | 源码核对 `notice_api.cpp:114-157,288-320`、`settings_ops_views.dart:396-463` |
| 9.6 定时任务 | `SchedulesPage`（含星期 `days`、批量操作、下次触发预估） | `GET/POST/PUT/DELETE /api/schedules*`（PUT 省略 `days` 不清空）、`POST .../run` | `settings_ops_views.dart:686-1244` | `部分支持`：无数据丢失，但缺失星期 `days` 编辑、批量启停/删除与下次触发预估 | 源码核对 `api_service.h:4522-4538`、`settings_ops_views.dart:710-1031` |
| 9.7 备份恢复与旧版迁移 | `BackupPage`（17 项手动/自动、保留 1–3650 天、旧版迁移高级项+报告） | `/api/backup/*`、`/api/legacy/import`、`/api/legacy/texts/upgrade-report` | `settings_ops_views.dart:1246-1894` | `部分支持`：17 项备份恢复完整（仅保留天数 App 上限 365 vs 核心 3650）；旧版迁移硬编码 `overwrite:false`，缺目标适配器、覆盖开关、`session_mappings` 与报告 | 源码核对 `settings_ops_views.dart:1246-1894` |
| 9.8 WebUI、网络、外观语言、软件更新、关于与退出 | `WebuiSettingsPage`、`AboutPage`（纯网页含 PWA 安装、API Key；无退出程序） | `/api/system/{webui-auth,server-config,external-webui,restart,network-info,update*}` | `settings_page.dart`、`personalization_settings_view.dart`、`about_page.dart`、`app_update_section.dart`、`bundled_core_host.dart` | `已完整` / `等效入口`（原生多核心、托盘、Android 保活、深度个性化、退出程序；小缺口：CoreUpdatePage 立即安装缺二次确认框；缺 SSO 11 路由见 1.6） | `core_update_settings_test.dart`、`app_bundle_update_test.dart` |

---

## 二、核心 253 路由反向审计摘要

- **核心已有、WebUI 已接、App 缺失（优先按阶段补齐）**：
  - 群组：`POST /api/groups/{p}/{g}/action`（真退群）、`POST /api/groups/{p}/{g}/fetch-history`（需配合核心账号选择改造）、`GET /api/groups/{p}/{g}/file-url`、`GET /api/i18n/locales`
  - 玩家：`POST /api/players/{p}/{u}/luacard`
  - 适配器：`GET /api/adapters/{id}/openopq`、`POST /api/adapters/{id}/openopq/{login,cancel,disconnect}`
  - 人设与模板：`POST /api/personas/{id}/copy`、`POST /api/personas/import`、`POST /api/templates/{import,markdown-source,convert-markdown,preview}`、`DELETE /api/templates/{lang}/{key}`
  - 帮助：`GET /api/help/groups`
  - AI 记忆：`PUT /api/system/ai/memory`、`POST /api/system/ai/memory`
  - 通知与 MCP：`GET /api/system/notice/targets`、`POST /api/system/mcp/card-details`、`GET /api/system/mcp/operations/{id}`
  - SSO（10+ 路由）：`/api/auth/sso/*`
- **核心已有、WebUI 与 App 均未接**：`GET /api/backup/export`、`POST /api/resources/images/share` + `GET /media/images/{id}`、`POST /api/dice/roll`、`GET/PUT /api/dice/rules`、`POST /api/logs`、`qq-official-admin` 的 `members`/`blacklist`/`setBlacklist`/`removeMembers`。

---

## 三、第二阶段优先修复清单（高危配置丢失 / 读写错误）

按配置破坏严重度排序，先写复现测试再修实现：

1. **AI 全量配置保护与字段修正（`ai_page.dart`）**：改最小 Merge Patch 提交（停止全量回传 `_aiCfg`）；拆 5 项功能为专用表单（`prompt` 取代 `system_prompt`）；修正 11 个精确 `usages` 键、4 种策略、保留权重与排序、`kind`/`vision`/`embed` 校验；修正模型 `kind: embedding`、`vision` 开关、`max_tokens` 默认 `0`、调优与计费配额；修正模型测试检查 `ok` 和 `latencyMs`；修正 `params` 5 字段（去除幽灵 `timeout_sec`）；修正知识库设置键名 `top_k`/`min_score` 全字段与自定义条目编辑保留 `questions`/`direct`/`enabled`；修正 AI 记忆按 `?kind=` 拉取与 `kind`/`scope_id` 字段。
2. **自定义回复与因果规则（`replies_commands_help_pages.dart`）**：自定义回复对齐 `conditions`/`logic`/`results`/`resultWeights`/`cooldownSec`/`matchContent`/`replyContent`/`search` vs `keyword`、渠道/账号、优先级/概率/日限/提示/群用户范围；因果规则完整支持多条件/多动作、回复动作发 `string[]`（非对象数组）、保留全部 `logic`/`scope`/`scopeIds`/`priority`/`cooldownMs`/`cooldownKey`/计数器/API 动作；修复戳一戳 `poke_reply` 对象协议与触发式广播 `content` 字段。
3. **通知窗口配置保护（`settings_ops_views.dart`）**：编辑通知窗口无损保留全部 `subscriptions` 策略、细粒度 `events`、来源筛选与发送账号，chat 渠道选择发送账号（停止硬编码 `delivery:'auto'`）。
4. **群设置、退群、成员菜单、角色卡、权限与回收站（`groups_players_pages.dart`, `chat_page.dart`, `shared_detail_views.dart`, `logs_files_pages.dart`, `permissions_stats_pages.dart`）**：退群改调 `POST /api/groups/{p}/{g}/action`；群设置修复 `welcome_delay`/`welcome_cooldown` 字符串类型、去除死字段、`locale` 对齐 `zh-Hans`/`en`、补 `locked` 与 `adapterId`/`endpointId`、群人设改走 `/api/personas/*`；聊天成员菜单传 `adapterId`/`endpointId` 并支持解禁；普通角色卡删除属性发 `value:null`；玩家设置读 `groupId` 支持删除；权限页读 `trustLevel`、骰主支持 `adapter_id`、玩家设 256 同步 `/api/masters`；回收站 `restore`/`purge` 传 `id`；群详情日志状态修正 `0=录制中, 1=暂停`。
5. **适配器、基础设置、扩展、统计与认证高危读写错误**：OneBot 编辑保 `http` 模式、修复 Token 留空误清空；Milky 支持显式清空 Token；OpenOPQ 5 处 `platform` 统一用 `chatPlatform`（`onebot_v11`）；`qq_sn_banner` 改字符串枚举、`image_host` 写 `provider`、敏感词测试按布尔解析 `matched`；Lua 模组上传 Base64 + `permissions`/`risks` + `.zip`/`.json`；规则整合包 JSON+Base64 + `folder`；规则测试修 `_ctrl` getter 与 `content`/`command`；内置牌堆复制传 `entry`/`targetFilename`、导出保留 `.deck` 扩展名；JS 插件更新读 `latest`/`current`/`error`；人设/模板导出解包 `data`；帮助目录修 `size` 与 `i18nKey`；统计页修复 `online_history`/`filters`/`adapter_online`/`connected`/`last_command_at`/`effective_offset_minutes`；修复退出登录自动重登、409 自动登录死胡同、`AuthStatus.has_password`、日志页跳错分区与缺少 `TRACE`/`success`。
6. **核心配合项（如确认本轮一并修补，需核验测试）**：`api_service.h` `POST /api/masters` 返回新 `master_inherit`、2 段 `DELETE /api/masters` 不擦除 `adapter_id`、`POST /api/players/.../messages` 落库 `msgId`、`POST /api/groups/{p}/{g}/fetch-history` 支持 `adapterId`/`endpointId` 与能力检测、`server/api/app-contract.json` 补齐新增端点与模型字段。


---

## 四、实施进展、变更清单与实测验证记录（2026-12-15 终版）

### 4.1 四阶段完成状态总览

| 阶段 | 目标与范围 | 最终状态 | 关键证据 / 测试 |
| --- | --- | --- | --- |
| **第一阶段** | 全 9 模块 + 核心 253 路由逐项反向核对 | `已完成` | 本文档第 一、二、三 节 |
| **第二阶段** | 全部配置丢失与高危读写错误 TDD 修复（AI/知识库、自定义回复、因果规则、通知窗口、认证/CookieJar、群组/聊天/玩家/Lua 卡/回收站/权限、适配器/基础功能、插件/规则/牌堆/统计） | `已完成（已验证）` | `ai_config_protection_test.dart` (7)、`replies_causal_protection_test.dart` (4)、`config_protection_batch2c_test.dart`、`config_protection_batch2c2_test.dart` (13)、`config_protection_batch2c3_test.dart` + 隔离真实核心 7 项往返检查全部通过 |
| **第三阶段** | 统一导航（860dp 分界，窄屏模块抽屉 + 设置风格分组列表，宽屏主侧栏 4 折叠分组 + 零重复内侧栏 + 图标态弹窗 + 前进后退 + 缩放保位） | `已完成（已验证）` | `unified_navigation_test.dart` (5)、`app_widget_test.dart` (全部通过，含窄屏 320×568 / 390×844、1280 宽屏、130% 字号、独立设置窗与聊天保位) |
| **第四阶段 4.1** | AI 与知识库全字段补齐 + `PUT /api/system/ai/memory` 冲突保护 | `已完成（已验证）` | `ai_config_protection_test.dart` + 隔离真实核心往返 PASS A |
| **第四阶段 4.2** | 高级回复 + QQ 官方机器人（全局菜单、指令面板 CRUD 与目标管理、图文卡片/Markdown 预览与发送、素材库复用、分账号草稿隔离、发送前确认、失败保留草稿） | `已完成（已验证）` | `qq_official_editors_test.dart` (6) + 隔离真实核心往返 PASS B/C |
| **第四阶段 4.3** | 指令、人设、帮助（加权模板 `@dicenext:weighted:v1` 编辑器、单条与批量 Markdown 转换先 `dryRun:true`、渲染预览、人设复制/导入/编辑/恢复默认/池权重、账号人设权限、动态语言 `/api/i18n/locales`、帮助来源分组/分页/重置/文件导入导出与删除确认） | `已完成（已验证）` | `commands_personas_help_test.dart` (6) + 隔离真实核心往返 PASS E/G |
| **第四阶段 4.4** | OpenOPQ 内置登录（2s 轮询状态/下载进度/自动拉取与刷新二维码/取消/断开/退出即停轮询）、`ReverseWsInfo`、`OfficialWebhookWarning`、QQ 官方群管（入群申请/禁言/自动审批策略/白名单，严传 `adapterId`/`endpointId` 并操作后重读） | `已完成（已验证）` | `openopq_and_qq_group_admin_test.dart` (5) |
| **第四阶段 4.5–4.6** | Lua 角色卡编辑与删除、群文件子目录与直链复制、平台补拉历史独立入口、定时任务星期 `days` 保护与 `lua` 动作保留、云黑名单范围钳位、备份保留天数上限与旧版导入覆盖开关、4 语言（`zh-Hans`/`zh-Hant`/`en`/`ja`）全同步 | `已完成（已验证）` | `app_i18n_catalog_test.dart`、`api_contract_test.dart`、`test_app_contract.py` + 隔离真实核心往返 PASS D/F/G |

### 4.2 受核心或平台限制项（如实记录，未伪造成功）

1. **QQ 官方机器人自动触发图文卡片 (`tuwen`)**：
   - 阻塞原因：核心 `qq_official_adapter.h` 与 `reply_definition.h` 当前仅支持通过 `qq_send_message` 手动发送 `msg_type: 8` (`tuwen`) 图文卡片，自动回复引擎尚不支持在规则触发时直接渲染发送图文卡片。
   - 安全回退：App 在消息卡片编辑器底部给出明确提示，不在自定义回复规则中伪造不支持的卡片选项。
2. **群聊天从平台补拉历史 (`POST /api/groups/{p}/{g}/fetch-history`)**：
   - 阻塞原因：核心 `api_service.h:6767-6773` 当前调用 `pickAdapter(adapterMgr, plat)` 忽略 `adapterId`/`adapterAccount`，对未覆写 `requestGroupHistory` 的适配器（如 `qq_official`/`discord`/`kook`）会静默空操作却返回 `{requested: true}`；且 `main.cpp:2839-2842` 入库去重键缺少 `adapterId`。
   - 安全回退：App 将“从平台补拉历史”与“刷新本地记录 (`GET /messages`)”严格分离，仅对核心实际支持的 `onebot_v11`/`milky` 群显示该入口，前向兼容地携带 `adapterId`/`adapterAccount`，同平台多账号在线时给出提示，并明确告知“已发起异步请求（不保证立即入库）”，绝不伪造已入库。
3. **SSO 单点登录（`/api/auth/sso/*`）与核心未接入实验接口**：
   - 未纳入本轮 App 变更（SSO 强依赖浏览器 OAuth 回调）；`GET /api/backup/export`、`POST /api/dice/roll` 等 WebUI 亦未接入的核心路由保持只读记录。
4. **真机与模拟测试边界**：
   - **已实测**：
     - 核心契约检查：`python3 -m unittest test_app_contract.py -v`（2/2 PASS）
     - 静态分析：`flutter analyze --no-pub`（0 issues）
     - 全量自动化单元测试与组件测试：`flutter test --no-pub --reporter expanded`（**186/186 PASS**，基线 134 → 新增 52 项回归与配置保护测试；含 4 语言 i18n 占位符校验与全契约双向扫描）
     - 隔离真实核心端到端测试（临时目录 `/tmp/dicenext-verify-*`，回环独立端口 `18931`，关闭自动更新，无真实适配器）：`test/live_core_e2e_test.dart`（**1/1 PASS**）+ 7 组真实核心读写往返验证（AI 多模型权重 `[3,7]`/NPC/独立提示词、自定义回复多条件加权结果、因果规则多条件字符串数组回复、Lua 角色卡读写删、加权模板+预览+`dryRun` 批量 Markdown+人设全生命周期、定时任务 `days="1,3,5"`、通知目标/帮助分组/动态语言列表，**7/7 PASS**）
   - **未执行（需真机/真实外部平台人工复核）**：
     - 向真实 QQ / OneBot / OpenOPQ 外部账号发送消息或扫码登录（按本轮安全红线禁止向真实账号发消息）
     - Android / iOS / Windows / macOS 真机触摸手势、系统输入法弹窗与物理旋转目视验收

### 4.3 变更文件汇总（未提交，待用户授权）

- **Dice-Next**（仅契约清单，不改核心二进制与构建号）：
  - `server/api/app-contract.json`
- **Dice-Next-App**：
  - 契约与生成文件：`api/app-contract.json`、`lib/api/generated/core_wire.g.dart`
  - 导航与外壳：`lib/layout/app_nav_catalog.dart`、`lib/layout/app_shell.dart`、`lib/layout/app_router.dart`、`lib/widgets/studio_drilldown.dart`、`lib/pages/extensions_hub_page.dart`
  - AI 与回复/QQ 官方/指令/人设/帮助：`lib/pages/extensions/{ai_config_codec,ai_sections,ai_page,replies_config_codec,replies_editors,qq_official_editors,commands_personas_editors,replies_commands_help_pages,modules_rules_decks_pages}.dart`
  - 认证/API/状态：`lib/api/{api_models,cookie_jar,core_api_client,qq_group}.dart`、`lib/state/app_state.dart`、`lib/auth/auth_gate.dart`、`lib/widgets/openopq_login_view.dart`
  - 数据、聊天、适配器与设置：`lib/pages/{adapters_page,bot_basic_settings_view,chat_page,dashboard_page,notice_window_codec,runtime_logs_page,settings_cloud_mcp_views,settings_ops_views,settings_page}.dart`、`lib/pages/data/{groups_players_pages,logs_files_pages,permissions_stats_pages,qq_group_view,shared_detail_views,statistics_page}.dart`
  - 四语言国际化：`assets/i18n/app/{zh-Hans,zh-Hant,en,ja}.json`
  - 测试套件：`test/{ai_config_protection_test,replies_causal_protection_test,config_protection_batch2c_test,config_protection_batch2c2_test,config_protection_batch2c3_test,unified_navigation_test,qq_official_editors_test,commands_personas_help_test,openopq_and_qq_group_admin_test,app_widget_test}.dart`
  - 核对文档：`docs/app-full-audit-2026-12-15.md`
