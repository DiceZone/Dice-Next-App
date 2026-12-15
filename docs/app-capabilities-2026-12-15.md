# Dice!Next App 菜单调整与后续能力核对

2026-12-15 · 核对基准为 App `f04a997`、核心 `faa08d4`、WebUI `feat/qq-group-capabilities` 分支的 `a8ea2ab`。本次调整了菜单，修复了概览在窄屏下的显示问题。后续候选仅核对源码、请求方法、操作参数和已有替代路径，未连接真实 QQ 账号执行管理操作。

## 本次调整

桌面侧栏和手机抽屉中的顺序为「平台连接 → 数据统计 → 高级回复 → 指令列表 → 帮助文档 → 人工智能 → 数据管理」。四个入口保留原路径、图标和搜索词。首页保存的捷径仍可用，候选顺序与配色保持不变。扩展管理只保留插件、规则、牌堆，首次加载和下拉刷新时只查询 JS 插件、Lua 模组、规则与牌堆。

原来扩展页还会请求下列数据来计算四个入口旁的数量。现在打开扩展页或下拉刷新时，每次少发 4 个 GET 请求。各功能页仍可按需读取数据，核心接口保持不变。

| 原入口 | 扩展页移除的请求 | 原用途 |
| --- | --- | --- |
| 高级回复 | `/api/causal/rules` | 统计回复规则数 |
| 指令列表 | `/api/commands` | 统计指令数 |
| 帮助文档 | `/api/help/files` | 统计帮助文件数 |
| 人工智能 | `/api/system/ai` | 读取配置并统计模型数 |

## 回归结果

- Flutter 静态分析及 134 项常规测试通过。另有 1 项端到端测试在隔离数据目录中连接本地已有的核心程序运行，也已通过。
- [导航回归测试](../test/app_widget_test.dart) 覆盖侧栏选中状态、抽屉与侧滑返回、搜索与原有捷径、扩展页请求范围，以及「关于 → 软件更新 → 核心更新」逐级返回。聊天覆盖最新会话、测试台入口、同平台切换 Bot 后的会话隔离、草稿和滚动位置。
- 移动端通过 Flutter 组件测试验证。Windows 标题栏的前进和后退在临时副本中模拟启用后验证，未在 Windows 或手机真机上操作。

## 后续候选

App 和核心在上述提交的 API 等级均为 4。下面的接口均省略 `/api` 前缀。旧核心能否完成某项操作还需按实际支持的方法、适配器与账号权限判断。

| 模块 | 已能在 App 完成 | 核对结果与验收重点 |
| --- | --- | --- |
| OpenOPQ | 配置账号、正向或反向 WebSocket。QQ 官方适配器另有扫码流程。 | 缺内置登录控制。核心可用 `GET /adapters/{id}/openopq` 读取进度、状态与二维码，登录、取消和断开分别 POST 到其子路径 `login`、`cancel`、`disconnect`。按核心与账号隔离结果，离页停止轮询，验证过期重新登录。Android 端还要检查核心能否启动适用于本机的运行包。 |
| QQ 官方群管 | 按账号查询群信息、权限与公告，按权限撤回消息。成员菜单已有通用禁言、解禁和移出操作。 | `/groups/{平台}/{群}/qq-official-admin` 的 GET 还提供 `requests`、`mute`、`strategies`。App 缺申请同意与拒绝、官方禁言状态与管理、自动审批策略和白名单操作。写入走同路径的 POST，需带 `adapterId`、`endpointId`，切换 Bot 后重取权限，失权时解释原因，操作后重新读取状态。 |
| QQ 官方编辑器 | 文件管理可列出、上传、固定和删除官方素材。 | `/adapters/{id}/qq-official-actions` 可按账号查询支持的动作。App 缺菜单、面板和图文卡片编辑与发布。可复用素材入口，草稿按核心和账号隔离，切页保留，发布前确认账号和目标，失败保留草稿。 |
| 指令与人设 | 切换语言和人设、编辑条目、激活人设、导出人设与模板。复制指令示例只复制文本。 | 缺 `/personas/{id}/copy`、`/personas/import` 与 `/templates/import`。模板导入会更新同语言同键的已有内容，须先检查格式和冲突，取消时不写入。验收应覆盖导出再导入、同名和无效文件。 |
| Markdown 转换与预览 | 可编辑模板并保留已有格式。 | 核心支持单条转换 `/templates/markdown-source`、批量转换 `/templates/convert-markdown` 和渲染预览 `/templates/preview`。批量操作先使用 `dryRun: true`，确认人设和语言范围后才写入。预览不发送真实消息。 |
| AI 记忆 | AI 页可查看、删除条目，群详情可查看摘要和事实并按范围清理。 | App 仅接入 `/system/ai/memory` 的 GET、DELETE。PUT 支持编辑摘要、事实与别名，审核状态针对别名。按群过滤，提交时带 `previous_content`，审核别名还需带 `previous_approved`。发生冲突后保留草稿并提示重新读取。 |
| 群历史消息 | 聊天的历史按钮读取核心已存的 `/messages`，可带 `adapterAccount`。 | WebUI 通过 POST `/groups/{平台}/{群}/fetch-history` 请求平台补拉。当前核心按平台选择首个在线适配器并请求 50 条，无法指定同平台的某个 Bot。应先补齐核心的账号选择与能力判断，再验证去重和切核心时丢弃过期结果。 |
| 玩家 Lua 角色卡 | 玩家详情可查看作用域和 Lua 角色卡内容，另有普通角色卡与 Lua 变量操作。 | 缺 Lua 角色卡编辑和删除。POST `/players/{平台}/{玩家}/luacard` 接受 `scope` 和 JSON 对象数据。省略 `data` 或传 null 会删除，保存前须校验对象，删除单独确认。 |
| 通知目标 | 可搜索通知窗口、手填目标并测试发送。 | 缺按群或玩家搜索投递对象。可用 `GET /system/notice/targets` 的 `kind`、`q`、`page`、`pageSize` 查询。切换类型或核心时忽略旧响应，保存前展示目标及平台。 |

群文件上传下载、通用成员操作和跑团记录导出已在 App 中实现，无需另建入口。平台历史补拉中，适配器基类的默认实现为空，OneBot V11 和 Milky 有具体实现，OpenOPQ 继承 OneBot V11。接口返回 `requested` 只能说明核心已受理，不能证明消息已入库。

## 代码定位

- App 菜单与路由见 [app_shell.dart](../lib/layout/app_shell.dart)、[app_router.dart](../lib/layout/app_router.dart)、[extensions_hub_page.dart](../lib/pages/extensions_hub_page.dart)。首页捷径映射见 [dashboard_actions.dart](../lib/pages/dashboard_actions.dart)。
- App 请求与已有操作见 [接口契约](../api/app-contract.json)、[群管](../lib/pages/data/qq_group_view.dart)、[群与玩家详情](../lib/pages/data/shared_detail_views.dart)、[聊天](../lib/pages/chat_page.dart)、[指令与人设](../lib/pages/extensions/replies_commands_help_pages.dart)、[通知](../lib/pages/settings_ops_views.dart)。
- 核心处理逻辑见 [api_service.h](https://github.com/DiceZone/Dice-Next/blob/faa08d4a3eb5adf945ab84cf9879b003a9e92d1d/server/src/service/api_service.h)、[notice_api.cpp](https://github.com/DiceZone/Dice-Next/blob/faa08d4a3eb5adf945ab84cf9879b003a9e92d1d/server/src/service/notice_api.cpp)、[QQ 官方适配器](https://github.com/DiceZone/Dice-Next/blob/faa08d4a3eb5adf945ab84cf9879b003a9e92d1d/server/src/adapter/qq_official_adapter.h)。网页操作可按 [计划指定的 WebUI 快照](https://github.com/DiceZone/Dice-Next-WebUI/tree/a8ea2abc572c6bf4c32e245204f314028594f04b/src) 复核。

## 窄屏回归

在 320 × 568 的 Flutter 测试视口中，字体放大到 130% 后，概览磁盘容量行曾向右溢出 49 像素。[dashboard_page.dart](../lib/pages/dashboard_page.dart) 的 `_buildDiskBar` 现可按可用宽度换行。回归测试确认容量和百分比完整显示，在 1920 × 1080 下仍与磁盘名称并排显示。窄屏大字号下，抽屉可滚动到系统设置。
