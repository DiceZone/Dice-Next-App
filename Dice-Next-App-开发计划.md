# Dice-Next-App 开发计划

目标是用一套 Flutter 界面管理 Android、Windows、macOS 和 Linux 上的 Dice-Next。骰子、适配器和插件继续由 C++ 核心运行，浏览器继续用现有 WebUI。四端 App 都提供「允许外部 WebUI」开关，默认开启。

## 从一次掷骰开始

第一步建议用手边的 Mac。手动启动一个本地测试核心，在 Flutter 窗口里输入它的地址，登录，发一条 `.r 1d6`，看到核心的真实回复。这样第一次改动就能得到一个可以亲手玩的东西，桌面启动器和 Android 打包可以接着分别做。

**可以直接交给开发工具的第一条任务**

> 在工作区的 Dice-Next-App 目录建立 Flutter 客户端，目标平台为 Android、Windows、macOS、Linux。这次先跑通 macOS。参考 Dice-Next-WebUI 的 auth-gate.tsx 和 playground-page.tsx，做一个能填本机核心地址、按需设密或登录、发送掷骰指令并显示回复的窗口。核心由我手动启动，使用测试数据。保留 Cookie，断线时能重试。只改 App 目录。完成后给我启动命令，说明你实际验证了哪一步，以及我打开窗口应该看到什么。

鉴权状态在响应的 `data` 里，测试台直接读顶层的 `reply`、`error` 和 `markdown`。让工具对照真实请求写这两个调用，等增加页面时再扩接口表。[鉴权页面](https://github.com/DiceZone/Dice-Next-WebUI/blob/e6df64f0f289b31d445ea94395df7d87feec71df/src/components/auth-gate.tsx) · [测试台](https://github.com/DiceZone/Dice-Next-WebUI/blob/e6df64f0f289b31d445ea94395df7d87feec71df/src/pages/playground-page.tsx#L60-L84)

## 接下来按这个顺序做

每个勾选项可以单独拿给工具。完成一项就用当时的版本试一下，换工具时带上对应的代码和验收结果即可。

- [ ] **让手机自己跑核心。** 从核心仓的 `android` 分支复用 `CoreService`、`Native`、保活代码、原生库和资源。Flutter 读到 `.panel-url` 后请求鉴权状态，成功再打开测试台。验收用手机独立掷骰一次，再切到后台，用聊天账号给测试机器人发指令，回到 App 后还能继续管理它。
- [ ] **做外部 WebUI 开关。** 核心保存设置，Flutter 在「设置 → 网络与访问」显示开关和可复制的局域网地址。验收用电脑浏览器登录手机上的 WebUI，保持页面开着，在手机上关掉开关，再用电脑操作一次。具体行为见下节。
- [ ] **补自己每天用的页面。** 先做仪表盘，再做适配器列表，然后选手里有测试账号的一种协议做编辑和启停，每个页面单独交给工具。验收是改一项配置后，机器人能真实收发，重启核心后配置还在。首版再补亮暗主题、四语和关于／更新。日志、备份、群管理按自己使用频率往后加，已有 WebUI 可以随时补位。
- [ ] **让桌面双击就能用。** 先在 Mac 接上现有核心启动器，再分别做 Windows 和 Linux。已经有核心时连接原实例，关窗口后机器人继续工作。每个平台都试一次双开、关窗再开、核心重启。Windows 多看一眼托盘是否重复。首批桌面包为 macOS Apple Silicon、Windows x64、Linux x64，Windows ARM64 和 Linux ARM64 分开出包验证。
- [ ] **最后做正式覆盖升级。** 用带测试账号、牌堆和插件的旧 Android 签名包，直接升级到 Flutter 包，再通过应用内更新升一次。核对配置、数据和真实回复。桌面逐平台测试整包更新，确认 Flutter 窗口与核心一起更新后还能连接。正式发布前把手机上需要恢复的数据实际从备份恢复一次。

## 外部 WebUI 开关怎么工作

- **默认开启。** 网页资源随核心打包。其他设备通过浏览器输入地址，用面板口令登录。首次安装还没有口令时，在本机 App 引导设密，外部访问只显示设密提示。
- **关闭即生效。** 核心拒绝外部的网页和管理 API，断开已有的面板实时连接。手机 App、本机浏览器和机器人协议各自继续工作。重新打开开关，原口令继续有效。
- **记住用户的选择。** 状态跟着核心实例保存。旧安装若明确配置为只监听本机，升级后保留该范围，在开关旁显示「当前仅监听本机」。验收时再重启核心一次，确认关闭状态仍然有效。

## 做到这一步时留意的坑

| 什么时候 | 容易踩的坑 | 怎么处理 |
| --- | --- | --- |
| 搬 Android 资源时 | 原生包还需要 `libdnexecwrap.so`，漏了它仍可能进面板，却启动不了下载的协议端。现有资源同步还依赖 `web/dist/index.html`。 | 对照原打包清单复用完整运行资源。关 WebUI 只改访问权限，网页文件继续保留。用一个需要辅助程序的协议端验证。[打包清单](https://github.com/DiceZone/Dice-Next/blob/0ddb6ba27611c450dd601fde378ebfcc84f7fc4c/.github/workflows/release.yml#L685-L735) · [资源同步](https://github.com/DiceZone/Dice-Next/blob/0ddb6ba27611c450dd601fde378ebfcc84f7fc4c/android/app/src/main/java/zone/dice/dicenext/AssetPack.kt#L26-L54) |
| 验证 Android 后台时 | 切后台成功只验证了 Activity 生命周期。现有服务和界面共用进程，核心主动重启会终止整个进程。 | 将“界面进程退出后机器人仍应答”单列为下一条 Android 任务。拆出私有核心进程时一并接回前台安装确认，再分别测界面退出和核心重启。[核心重启逻辑](https://github.com/DiceZone/Dice-Next/blob/0ddb6ba27611c450dd601fde378ebfcc84f7fc4c/android/app/src/main/java/zone/dice/dicenext/CoreService.kt#L66-L96) |
| 做外部开关时 | Android 现有核心按回环来源给予本机管理权限。只在 Flutter 隐藏网址，已登录的浏览器仍然可以操作。 | 由核心执行访问控制，本机设置入口验证管理身份。用第二台设备验已登录会话，同时确认聊天端还能收到回复。[现有鉴权](https://github.com/DiceZone/Dice-Next/blob/0ddb6ba27611c450dd601fde378ebfcc84f7fc4c/server/src/main.cpp#L3629-L3651) |
| 做桌面启动时 | 当前核心可能把传入的 `--headless` 当配置路径。数据目录选错还会出现一个看似全新的空实例。 | 复用现有数据目录和实例锁。确实需要无托盘参数时，在启动器和核心一起支持它，并用已有配置启动一次。[参数处理](https://github.com/DiceZone/Dice-Next/blob/5610694f3af1cc4717b13521f578ce995b96c9b3/server/src/main.cpp#L432-L450) |
| 发正式 APK 时 | 新仓的构建序号可能低于旧包。只更新 Flutter 界面时，现有更新器又可能判定核心已经是最新版。 | 沿用包名 `zone.dice.dicenext` 和正式签名，从同一个地方分配递增的 APK 版本码和产品构建号。把“只有界面改动”的版本用于第二次升级验收。[版本码来源](https://github.com/DiceZone/Dice-Next/blob/0ddb6ba27611c450dd601fde378ebfcc84f7fc4c/.github/workflows/release.yml#L740-L756) · [更新判断](https://github.com/DiceZone/Dice-Next/blob/0ddb6ba27611c450dd601fde378ebfcc84f7fc4c/server/src/service/update_service.cpp#L1523-L1525) |
