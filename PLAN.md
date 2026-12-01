# Dice-Next-App 计划

本地原生客户端：用 Flutter 画管理面板，继续调用现有 Dice-Next C++ 核心的 HTTP / WebSocket。WebUI 保留，给浏览器、Docker、远程管理用。本文是产品与工程计划，不是开工指令。

仓库名：**Dice-Next-App**。不要叫 Desktop——发布目标含 Android。

---

## 1. 一句话结论

另做一个 Flutter 客户端，**不复制核心、不内嵌浏览器**。安卓包从「Firefox + 核心」变成「Flutter 引擎 + 核心」；卡顿会明显下降，体积相对当前 Gecko 包会下降，但不会小于系统 WebView 那份约 33 MB 的包。桌面安装包若改用 Flutter 窗口，体积会比「托盘 + 系统浏览器」略增。

| 要 | 不要 |
| --- | --- |
| 新仓只放 UI、壳、平台集成 | 新仓再编一份 C++ 核心 |
| 同一套 `/api` 与 `/ws` | 在 Dart 里重写骰子、适配器、插件 |
| Android 丢掉 GeckoView | Gecko 与 Flutter 叠在一个 APK |
| WebUI 继续全量维护 | 停更 WebUI 或指望像素级复刻 |
| 安卓沿用 `zone.dice.dicenext` 与现有签名 | 换包名逼用户卸旧装新 |

---

## 2. 动机与可量化目标

动机只有两条：**减小安卓包体**，**减轻 WebView / Gecko 造成的卡顿**。

当前 Gecko debug APK（`DiceNext-android-gecko-debug.apk`，约 118 MB）实测：

| 一块 | 打进 APK | 解开后 |
| --- | ---: | ---: |
| 整包 | 118 MB | — |
| Gecko 原生库（`libxul` 等） | ~70 MB | ~154 MB |
| `assets/omni.ja` | 12.5 MB | 13 MB |
| `libdice-next.so` | 16 MB | 45 MB |
| 系统 WebView 签名包（对照） | 33 MB | 无内置浏览器 |

Gecko 那约 80 MB（库 + `omni.ja`）是包体膨胀和旧机卡顿的主因。`libdice-next.so` 不论换什么 UI 都还在。

### 2.1 体积（Android arm64，正式包）

- 去掉 GeckoView、`omni.ja`、WebUI `web/dist`。
- 保留 `libdice-next.so`、帮助文档与核心资源。
- 预算：正式 APK **小于 70 MB**（争取 55 MB）。下限大约是核心 16 MB + Flutter 引擎与 AOT 十几 MB + 资源。
- 不追求小于 33 MB 的系统 WebView 包：系统浏览器不占 APK，Flutter 必须自带引擎。
- 禁止：debug 的 `.js.map`、未 strip 的 Gecko、Flutter debug 引擎进正式包。

### 2.2 运行

- 8 Gen+ / Android 14：主页滑动稳定；从最近任务回来 **1 秒内可点**；核心进程不被 UI 壳带崩；机器人指令在前后台都继续应答。
- Android 11 旧机：可完成设密、仪表盘、测试台、适配器；允许比旗舰顿，不允许长时间 ANR、大黑屏、点不动。
- 内存：丢掉 Firefox 内容进程。空闲仪表盘时，Flutter 引擎常见几十 MB 量级，外加核心映射约 45 MB；合计应明显低于「Gecko + 核心」。
- 桌面：流畅不是目标。目标是窗口即面板，不必先开浏览器。

### 2.3 非目标

- 不替代 Docker / 无界面服务器上的 WebUI。
- 不把 iOS 列入第一期（Flutter 能编，产品未要求）。
- 不把「和 WebUI 像素级一样」写成验收项。
- 不把 Gecko 生命周期 bug 当作本仓的开工理由；那条线仍在 `feat/android-geckoview` 上单独收。

---

## 3. 仓与职责

现有布局已经是「核心 / 面板」分仓，客户端用同一模式。

```
Dice-Next            C++ 核心、REST/WS、桌面无界面/托盘进程、libdice-next.so
Dice-Next-WebUI      浏览器面板（全量功能、四语、远程/Docker）
Dice-Next-App        Flutter 面板 + Android/桌面壳（本仓）
```

核心仍是唯一业务源。两种面板都是皮肤。

Dice-Next 需要为客户端增加的，只限于契约与进程形态，例如：

- 机器可读的 OpenAPI（或从现有路由导出）。
- 桌面 `--headless` / `--no-tray`：由 App 拉起时不要第二套托盘。
- 本机回环鉴权、端口文件（Android 已有 `.panel-url` 一类约定）写清楚，供 Dart 读取。

不要把 Flutter 放进 Dice-Next 主仓。Dart CI、引擎缓存、各平台打包会把核心仓拖脏。App 仓用 **预编译的 `libdice-next.so` / 桌面二进制**，版本与 Dice-Next Release 对齐。

---

## 4. 技术栈

| 层 | 选择 | 理由 |
| --- | --- | --- |
| UI | Flutter stable（Dart 3） | Win / macOS / Linux / Android 同一套界面 |
| 状态 | 官方方案即可（`provider` 或 `riverpod`，仓内只留一种） | 对标 WebUI 的轻量 store，避免第三套架构 |
| 路由 | `go_router` | 与现有路径表对齐，方便「未实现页」跳转策略 |
| HTTP | `package:http` 或 `dio`，**由 OpenAPI 生成客户端** | 禁止手抄 200 个路径却无类型 |
| WebSocket | 独立小封装，对标 WebUI `ws-client.ts` | 心跳、指数退避、事件名与核心一致 |
| i18n | `flutter_localizations` + 与 WebUI 相同的四语（简中/繁中/英/日） | 面板文案从 WebUI 词条迁移，不在 Dart 里另起一套语义 |
| 设计 | 自建组件，主题对齐 v2 色板与密度；**不用 Material 3 默认紫** | 「看起来差不多」靠 token，不靠套组件库撞车 |
| Android 壳 | 现有 Kotlin：`CoreService`、`Native`、`AssetPack`、`KeepAlive`、更新安装 | Flutter 只替换 `MainActivity` 里的 GeckoView |
| 桌面壳 | Flutter 窗口 + 子进程拉起 `dice-next` | 不在 Dart 里链 C++ |

明确否决：

- Electron / Tauri / Capacitor：还是 WebView，体积和旧机问题还在。
- React Native：Linux 不是一等公民，现有 React DOM 也不能复用。
- 在 Flutter 里再嵌 `webview_flutter` 当「未完成页」：**Android 禁止**。那是把系统 WebView 和 Gecko 问题请回来。桌面可以用系统浏览器打开 `http://127.0.0.1:<port>/...` 作为过渡。
- Qt 重做面板：能碰 C++，但对齐现有 shadcn 面板和四端发布都更贵。
- Dart FFI 直接调骰子引擎：第一期不做。回环 HTTP 与 WebUI 行为一致，出了问题好对照。

---

## 5. 运行时

### 5.1 Android（产品形态：本仓打出的 APK 就是现在的应用）

```
┌─────────────────────────────────────────┐
│  Flutter Activity（仪表盘等）              │
│         HTTP / WS → 127.0.0.1:<port>     │
└──────────────────┬──────────────────────┘
                   │ 同进程
┌──────────────────▼──────────────────────┐
│  CoreService（FGS specialUse）            │
│  Native.preload → libdice-next.so         │
│  面板只绑 127.0.0.1                       │
└─────────────────────────────────────────┘
```

- `applicationId` 保持 `zone.dice.dicenext`，正式签名与现网 APK 同一把钥匙，覆盖安装保留 `filesDir`。
- `minSdk` 26、仅 `arm64-v8a`，与现在一致。
- 启动顺序：`Application` 里 `Native.preload` → 拉起 `CoreService` → 等端口就绪 → Flutter 连回环。不要等 Flutter 第一帧才加载 `.so`。
- GeckoView、`bridge@dice.zone`、`dn_splash.html` 全部删除。启动动画用 Flutter。
- 保活、电池优化、开机启动、更新 APK 安装器：迁现有 Kotlin，不在 Dart 重写系统设置跳转。
- 核心与 UI **同进程**（现状如此）。不要把 Gecko 那种「内容进程被杀导致父进程 abort」的模式再引入一遍。Flutter 引擎崩溃不应 `exit()` 核心；Activity 销毁时 Service 继续。
- 回环访问带面板管理员权限（与现 Android WebUI 相同）。LAN 上其他应用能连该端口的风险写进说明，不在第一期改绑定模型。

### 5.2 桌面（Windows / macOS / Linux）

```
┌─────────────────────────────────────────┐
│  Flutter 窗口 +（可选）托盘                │
└──────────────────┬──────────────────────┘
                   │ spawn / attach
┌──────────────────▼──────────────────────┐
│  dice-next（--headless）                  │
│  仍提供 WebUI，浏览器随时可开               │
└─────────────────────────────────────────┘
```

- App 先查本机是否已有实例（端口文件 / 单实例锁）。有则只连，不要第二份核心。
- 没有则启动同目录（或官方安装布局）里的 `dice-next` / `dice-next-server`，参数 `--headless`，工作目录仍是配置与 `data/` 所在处。
- 现有 Windows 托盘逐步让给 Flutter，避免两个托盘。核心侧加开关，默认行为保持「双击 exe 仍可用」直到 App 成为官方入口。
- 发布矩阵与核心对齐：Windows x64 / ARM64，Linux x64 / ARM64，macOS Apple Silicon。Linux 桌面依赖 GTK，打包 AppImage 或与现有 `.tar.gz` 同目录放置 Flutter 可执行文件。
- 桌面用户可以继续只用浏览器。App 是可选壳，直到产品决定把它设为默认入口。

### 5.3 不覆盖的环境

容器、SSH 远程、只跑核心的机器：继续 WebUI。App 不进 Docker 镜像。

---

## 6. 与 WebUI 并存

| 场景 | 用谁 |
| --- | --- |
| 浏览器、反代、Docker | WebUI（全量） |
| Android 应用 | 仅 App，不内嵌 WebUI |
| 桌面本机 | App 窗口优先；「在浏览器打开」始终可用 |
| 新功能 | 先做核心 API + WebUI，再移植到 App；App 未跟上的页在 Android 上隐藏或显示「仅浏览器」，在桌面提供打开浏览器 |

双前端的税必须写进流程：核心 PR 若改面板 API，WebUI 与 App 的客户端都要跟上，或先标 deprecated。没有 OpenAPI 变更的功能，不准只改一边的私有路径。

「看起来差不多」的定义：

- 同一套导航信息架构（见第 7 节），同一套四语。
- 色板、圆角、字号阶梯、侧栏+内容、卡片密度向 v2 看齐。
- 不验收：字体渲染、模糊、滚动条、每一个间距的像素差。

WebUI 的「外观 / WebUI 设置」在 App 里改成 **App 设置**（主题、语言、字体缩放、是否开机启动）。不要做一套假的 CSS 设置页。

---

## 7. 页面分期

对照 WebUI 侧栏。Android **没有**「未完成页嵌 WebView」这条退路。

### P0 — 能当日常壳用（Android 可替换 Gecko 包的最低集）

- 启动与核心未就绪 / 加载失败（对标「无法加载本地核心库」）
- 设管理员口令、登录、登出（`/api/auth/status|setup|login`，Cookie 会话与 WebUI 一致；回环无口令则直接进）
- 仪表盘 `/`
- 测试台 `/playground`
- 适配器列表与编辑 `/adapters`
- 系统设置子集 `/settings`（语言、端口只读或有限项、Android 保活入口）
- 关于与检查更新 `/about`
- 全局：侧栏/抽屉、主题亮暗、四语、连接断开横幅、打开系统浏览器（桌面）

P0 验收：卸掉 Gecko 包、装 App 正式或 debug APK，能设密、看仪表盘、在测试台掷骰、加一条适配器；切后台再回来可点；指令有回复。

### P1 — 运营常用

- 统计 `/statistics`
- 自定义回复 `/replies`
- 群 `/groups`、玩家 `/players`
- 日志 `/logs`
- 权限 `/permissions`
- 备份 `/backup`
- 指令速查 `/commands`（只读为主）

### P2 — 资料与扩展

- QQ 官方消息编辑 `/qq-official`
- 帮助文档 `/help`
- 模组 `/modules`、规则 `/rules`（含编辑器）、牌堆 `/decks`
- 图片资源 `/files`
- 定时 `/schedules`、通知 `/notice-settings`
- 云服务 `/cloud-services`、MCP `/mcp`

### P3 — 可滞后

- AI：`/ai`、`/ai/chat`、`/ai/npc`、`/ai/knowledge`、`/ai/polish`、`/ai/translate`
- 路线图 `/roadmap`
- 规则编辑器的全部高级能力、帮助文档的完整检索体验

未实现路由：Android 不进该页；桌面可「在浏览器打开同一路径」。

---

## 8. API 契约

WebUI 约定（须在 App 复现）：

- REST 前缀 `/api`，路径 kebab-case、复数名词。
- 响应信封 `{ "code": 0, "message": "success", "data": ... }`，`code != 0` 当错误。
- 鉴权：会话 Cookie（登录门）与 `X-API-Key`（现 `api-client.ts` 仍支持）。App 用 Cookie 罐，跟浏览器同一套 `/api/auth/*`。
- WebSocket：`{ "type", "timestamp", "payload" }`，心跳与重连参数与 `ws-client.ts` 同量级（基准 1s，最大 30s，心跳 30s）。
- 时间戳 ISO 8601 UTC；ID 为 UUID。

落地步骤：

1. 在 Dice-Next 导出 OpenAPI 3（可先从现有 handler 与 WebUI 调用集手工冻结一版 `openapi.yaml`，再改为构建生成）。
2. App 用 `openapi-generator` 或 Dart 生成器出 `lib/api/`，生成物可提交，禁止改生成物来修 bug——修核心或模板。
3. 合同测：对同一核心，WebUI 与 App 的黄金路径（登录、仪表盘、测试台、适配器 CRUD）响应字段一致。

平台能力不走 REST：存文件、保活开关、主题跟随系统、打开外部 URL。对标 `app-bridge.ts` 的 `window.DiceNext`，在 Flutter 用 `MethodChannel` 接到现有 Kotlin。不要为这些去扩核心 HTTP。

---

## 9. 建议目录

```
Dice-Next-App/
  PLAN.md                 本文
  README.md               之后补：如何编、如何接核心产物
  pubspec.yaml
  lib/
    main.dart
    api/                  生成的客户端 + 薄封装
    ws/
    theme/                色板、字号、圆角（从 WebUI CSS 变量抄一份 token 表）
    l10n/
    auth/
    layout/               侧栏 / 抽屉，导航表与 WebUI 同源注释
    pages/                按 P0/P1… 分子目录
    platform/             端口发现、核心就绪、MethodChannel
  android/                Flutter 嵌入；迁入 CoreService 等 Kotlin
  windows/ macos/ linux/
  test/
  tool/                   拉 Dice-Next 的 so / 桌面二进制、生成 API
```

Kotlin 包名保持 `zone.dice.dicenext`。从 Dice-Next 的 `android/` 迁代码时删 Gecko 依赖、Mozilla Maven、`gecko-assets`。

---

## 10. 构建与发布

### 10.1 Android

- CI：Dice-Next 先产出 `libdice-next.so` + `libc++_shared.so`（现有 `build-android`），App 再 `flutter build apk --release --target-platform android-arm64`。
- `useLegacyPackaging` 等 JNI 细节跟现仓，避免再踩「无法加载本地核心库」。
- 正式包：沿用 `ANDROID_KEYSTORE_*`。debug 本地可 `flutter build apk`。
- 产物名建议 `DiceNext-<version>-<build>.apk`，与现 GitHub Release 习惯一致，避免用户以为要装两个应用。
- 在 App 取代 Gecko 包成为官方安卓之前，Release 仍可继续发旧壳；两套 APK 不得混用包名 unless 就是覆盖升级。

### 10.2 桌面

- 各桌面 job：把对应平台的 `dice-next` 二进制放进 Flutter 发布目录，或文档写明「先装核心包，再装 App」。
- 第一期推荐 **同目录捆绑**（用户只解压一份），与现在 zip/tar 体验接近。
- 自动更新：Android 继续走现有「下 APK → 系统安装器」；桌面继续核心自己的更新通道，App 只负责重启/拉起。不要第一期做两套更新器。

### 10.3 版本号

App 界面展示的产品版本 = 所捆绑核心的版本与构建号，另附 App 自己的提交短哈希，避免「界面是新的、核心是旧的」说不清。

---

## 11. 体积与性能预算（工程约束）

写入 CI 或发布检查，超标要先改打包再发：

| 项 | 约束 |
| --- | --- |
| 正式 Android APK | < 70 MB |
| APK 内不得含 | Gecko / `libxul` / `omni.ja` / WebUI `web/dist` / JS source map |
| `libdice-next.so` | 仍由核心仓 strip；App 不二次塞 debug 符号 |
| Flutter | release / Impeller；禁止把 `--split-debug-info` 的符号打进 APK |
| 启动 | 核心 `preload` 不放在 Dart 首帧之后 |
| 后台 | Activity `onStop` 不得 `stop` 核心；勿在 UI 销毁时 `Native.stop()` |

性能对比以同一台 8 Gen+ 和同一台 Android 11 旧机为准，记录：冷启动到仪表盘、RSS、切后台 30 秒再回来、测试台往返。Gecko 包作基线，不把桌面浏览器当安卓基线。

---

## 12. 里程碑

| 阶段 | 内容 | 完成标准 |
| --- | --- | --- |
| M0 立仓 | 本仓、许可 AGPL-3.0-or-later、Flutter 骨架、主题 token、空壳连不上核心时的错误页 | 四端 `flutter run` 能起（桌面可先 Win） |
| M1 接通核心 | OpenAPI 冻结、Dart 客户端、Android 迁入 `CoreService`（无 Gecko）、端口发现、AuthGate | 真机进到「已登录的空壳」 |
| M2 P0 页面 | 第 7 节 P0 | 可替换日常使用的 Gecko debug 包做主路径 |
| M3 体积达标 | 正式包 < 70 MB，无 Gecko 残留 | `apkanalyzer` / zip 清单检查 |
| M4 桌面壳 | Win 拉起 `--headless`、单实例、托盘不双开 | 不解压两份核心也能用 |
| M5 P1 | 运营常用页 | 不打开浏览器能完成日常管理 |
| M6 官方安卓 | 签名 APK 进 Dice-Next Release，文档改「界面为 App」 | 覆盖安装；WebUI 仍随核心提供给浏览器 |
| 之后 | P2 / P3 按使用频率 | 允许长期双前端，不设「删 WebUI」的日期 |

Gecko 分支：M2 之前仍是安卓可用的后备。M6 之后 Gecko 壳停更。互不合并进对方的主线，除非另有明确指令。

---

## 13. 风险

| 风险 | 处理 |
| --- | --- |
| 两套 UI 功能落后 | API 先于 UI；Android 隐藏未做页；桌面用浏览器补 |
| 看起来不像 v2 | 先做 token 表和侧栏，再铺页面；禁止默认 Material 紫 |
| Flutter 引擎把包又做大 | M3 卡体积；不加 Gecko、不打 WebUI、不打 x86 |
| 旧机仍卡 | 多半是核心 + 厂商杀后台；UI 侧禁止启动期双引擎、禁止大图全解码进内存 |
| 同进程 UI 崩带核心 | Activity 与 Service 生命周期分离；不在 Flutter 错误里杀进程 |
| 回环鉴权与 Cookie | 跟 WebUI 同一套，对真实核心做登录回归，不自造 token 头 |
| 桌面两份托盘 / 两份核心 | 单实例锁 + `--headless` |
| 帮助文档、牌堆资源体积 | 资源属于核心，不因换 UI 复制进 Flutter assets |
| 人力 | P0 就够开一个独立仓的理由；P3 可以数年达不到与 WebUI 打平 |

---

## 14. 当前安卓工作怎么排

| 线 | 状态 | 关系 |
| --- | --- | --- |
| `feat/android-geckoview` | 为旧 WebView 保样式的现行壳 | 继续修生命周期，直到 App M2 能日常用 |
| 系统 WebView 包 | 体积最小，AOSP 11 样式差 | 不作为长期 UI |
| CSS 降级分支 | 已放弃 | 不重启 |
| Dice-Next-App | 本文 | 并行，不阻塞 Gecko 修 bug |
| 合入 `android` / `main` | 需另指令 | 本文不授权合并或发版 |

---

## 15. 开工时的第一批任务（仍需单独指令）

1. 建 Git 仓 `Dice-Next-App`，AGPL，身份与核心仓相同；不提交密钥。
2. Flutter 骨架 + 从 WebUI CSS 变量抽出一份 theme token。
3. Dice-Next：冻结一份 `openapi.yaml`（可先手工覆盖 P0 路径）与 `--headless`。
4. 把 `CoreService` / `Native` / `AssetPack` / `KeepAlive` 迁进 App 的 `android/`，删除 Gecko。
5. 实现端口等待、Auth、仪表盘、测试台。
6. 在 8 Gen+ 与 Android 11 旧机按第 2 节指标打基线，再谈打正式包。

未完成第 4 步之前，不要把 App 标成「安卓正式方案」。
