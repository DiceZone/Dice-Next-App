<p align="center">
  <img src="assets/tray/app_icon.png" width="88" alt="Dice!Next App 标志" />
</p>

<h1 align="center">Dice!Next App</h1>

<p align="center">
  <a href="https://github.com/DiceZone/Dice-Next-App/releases">下载</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="https://docs.dice.zone/guide/app.html">App 使用指南</a> ·
  <a href="https://github.com/DiceZone/Dice-Next-App/issues">问题反馈</a>
</p>

<p align="center">
  <a href="https://github.com/DiceZone/Dice-Next-App/actions/workflows/build.yml"><img src="https://github.com/DiceZone/Dice-Next-App/actions/workflows/build.yml/badge.svg?branch=main" alt="App 构建状态" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0--or--later-64748b?style=flat-square" alt="AGPL-3.0-or-later" /></a>
</p>

Dice!Next App 是自托管 TRPG 骰娘的原生管理客户端，使用 Flutter 构建，支持 Windows、macOS、Linux 和 Android。掷骰、平台连接、插件及数据存储由核心负责。App 可以连接本机或其他设备上运行的核心。[Dice!Next 主项目](https://github.com/DiceZone/Dice-Next)

## 快速开始

### 下载和运行

在 [App Releases](https://github.com/DiceZone/Dice-Next-App/releases) 下载独立客户端。内置核心的桌面整合包和 Android 整合版由 [Dice!Next 主项目](https://github.com/DiceZone/Dice-Next/releases) 发布。

| 平台 | 使用方式 |
| --- | --- |
| Windows x64 / ARM64 `*-windows-amd64.exe` / `*-windows-arm64.exe` | 直接运行，首次启动释放 Flutter 运行资源，连接已有核心。 |
| macOS Apple Silicon / Intel `*-macos-arm64.dmg` / `*-macos-amd64.dmg` | 打开 DMG，将 `Dice!Next.app` 拖到「应用程序」，运行后连接已有核心。发布包采用临时签名，尚未经过 Apple 公证。 |
| Linux x64 / ARM64 `*-linux-amd64.AppImage` / `*-linux-arm64.AppImage` | 赋予执行权限后运行，连接已有核心。缺少 FUSE 时可用 `--appimage-extract-and-run` 启动。运行环境需要 GTK 3。 |
| Android 远程版 `*-android-arm64-remote.apk` / `*-android-armv7-remote.apk` / `*-android-amd64-remote.apk` | 从 App 仓库下载，启动后填写已有核心的地址。 |
| Android 整合版 `DiceNext-App-*-arm64.apk` / `DiceNext-App-*-armv7.apk` / `DiceNext-App-*-x86_64.apk` | 从主项目下载，自带核心。可与 WebView 版和远程版共存。 |

Android 最低支持 7.0。手机和平板请下载 arm64 版；armv7 版用于 32 位系统的电视盒子等设备；amd64（x86_64）版用于电脑上的安卓模拟器和 x86 Chromebook。

主项目的整合包：

- Windows：解压后运行 `DiceNext-App.exe`。关闭窗口会收起到系统托盘，通过托盘退出时会停止 App 启动的核心。
- macOS：打开 DMG，将 `Dice!Next.app` 拖到「应用程序」。核心位于 App 内部，打开 App 时自动启动，关闭窗口后 App 保留在菜单栏，退出 App 时核心停止。数据保存在 `~/Library/Application Support/DiceNext/Core`。首次打开会被系统拦截，请在「系统设置 › 隐私与安全性」中选择「仍要打开」。
- Linux：解压后运行 `Launch DiceNext App.sh`，App 会连接它启动的核心。桌面有系统托盘时，关闭窗口会收起到托盘；没有托盘时退出 App。

### 连接已有核心

1. 按核心的安装指南启动服务，并确认可以访问管理面板。[核心安装部署](https://docs.dice.zone/guide/install.html)
2. 在 App 的连接页面填入核心面板地址。同一台电脑上的默认地址是 `http://127.0.0.1:18088`。从手机或其他电脑连接时，填写该设备能够访问的核心地址。
3. 使用核心的管理密码登录，首次使用可按引导设置密码。登录后可在「系统设置 → 核心连接」管理和切换连接。

## 主要功能

| 功能 | 内容 |
| --- | --- |
| 运行概览 | 查看服务器资源、核心与本机 App 占用、适配器状态。自定义最多 8 个常用操作，支持排序和恢复默认 |
| 日志与统计 | 查看程序日志和数据统计，按问题发生的时间对照性能曲线 |
| 聊天与测试 | 查看群聊和私聊，使用独立的指令测试台。QQ 官方机器人可按权限查看群公告、撤回成员消息 |
| 数据管理 | 管理群组、玩家、好友、角色卡、权限、核心图片资源与 QQ 官机图床 |
| 跑团记录 | 按角色染色预览日志，查看聊天视图或编辑文本，导出和上传日志，管理跨群团务。上传成功后自动复制链接，也可以在弹窗中再次复制 |
| 扩展与高级回复 | 管理插件、规则、牌堆、自定义回复、QQ 官方机器人的菜单、指令面板和图文卡片 |
| 人工智能 | 配置模型与用途路由、对话、图像和语音识别、NPC、工具权限、记忆、知识库、润色与翻译 |
| 系统设置 | 切换核心，配置备份、通知、定时任务和软件更新，下载性能报告、错误日志与诊断包 |

平台能力取决于已连接的核心、适配器及账号权限。界面支持简体中文、繁體中文、English 和日本語。[Dice!Next 功能与配置文档](https://docs.dice.zone/)

### 操作与保存

以上说明以主分支为准，已发布版本的功能可能有所不同。手机从侧栏进入模块，再从列表打开具体设置。宽屏从左侧二级菜单进入页面，在页面内切换分类。展开一个模块时会自动收起上一组。详见 [App 使用指南](https://docs.dice.zone/guide/app.html)。

独立开关通常即时生效。编辑提示词、密钥等内容后，请在当前页面保存。要重新使用核心提供的默认提示词，点「恢复默认提示词」后保存。详见[人工智能设置](https://docs.dice.zone/manage/ai.html)。

### 软件更新

打开「系统设置 → 关于项目 → 软件更新」。Android 和 macOS 一体包按内置核心版本判断更新，客户端和核心一起升级。独立客户端以及 Windows、Linux 的 App 按客户端版本检查，单独运行的核心另行更新。连接远程核心时，「核心更新」操作的是当前服务器。

如果下载失败后出现「在浏览器中下载」，点击即可用本次下载源打开安装包地址。下载完成后按系统提示安装。详见[安装与升级](https://docs.dice.zone/guide/install.html)。

### 存储管理

在「系统设置 → 关于项目 → 性能统计」查看核心程序和数据文件的大小。「存储管理」会分项列出可清理的文件，勾选后可查看预计释放空间。清理前请核对核心地址，连接远程核心时会清理远程主机上的文件。

### 排查卡顿或闪退

在「系统设置 → 关于项目 → 性能统计」底部查看硬件信息，或点「下载性能记录」保存可离线打开的 HTML 自检报告。报告包含最近 60 分钟内已有的采样、趋势、峰值和硬件信息。重启会清空对应进程的历史，遇到卡顿请先导出。闪退后可在「系统设置 → 关于项目 → 错误日志」下载或删除错误日志。详见[性能统计](https://docs.dice.zone/manage/performance.html)。

## 源码构建

使用与 CI 一致的 Flutter 3.50.1。在仓库根目录安装依赖并运行检查。

```sh
flutter doctor
flutter pub get
flutter analyze
flutter test
```

| 目标平台 | 构建环境 | 本地调试 |
| --- | --- | --- |
| Windows | Visual Studio 的 C++ 桌面开发工具链 | `flutter run -d windows` |
| macOS | Xcode，插件依赖由 Swift Package Manager 管理 | `flutter run -d macos` |
| Linux | Flutter Linux 桌面工具链和 GTK 3 开发库 | `flutter run -d linux` |
| Android | Android SDK、JDK 21 和 NDK 27.2，默认目标架构为 `arm64-v8a`，可用环境变量 `DICENEXT_ANDROID_ABI` 改为 `x86_64` 或 `armeabi-v7a` | 通过 `flutter devices` 查找设备 ID，再运行 `flutter run -d <设备 ID>` |
| iOS | Xcode | 保留远程客户端工程。CI 在配置签名后运行构建检查。 |

Windows 可通过 `flutter build windows --release` 构建，用 Go 和[打包脚本](tool/package_windows.ps1)的 `-Portable` 参数生成单文件 EXE。在 Windows ARM64 上构建后传入 `-Architecture arm64`。为 Android 打包内置核心时，主项目的发布流程使用同一运行中的核心 APK 准备原生核心库和 WebUI。[Android 核心资源准备脚本](tool/stage_android_core_from_apk.py)

## 发布

在 [Build and release App](https://github.com/DiceZone/Dice-Next-App/actions/workflows/build.yml) 中选择 **Run workflow**。默认在打包通过后发布纯客户端预发布版。关闭 `prerelease` 可发布正式版，关闭 `publish` 可只构建。推送 `vX.Y.Z` 标签会发布预发布版，普通的 `main` 推送和 PR 只生成构建产物。

`version` 留空时，从最大的 `vX.Y.Z` 标签递增，首版为 `1.0.0`。补丁号到 `9` 后，次版本加一、补丁回到 `0`，例如 `1.9.9 → 1.10.0`。主版本由维护者手动指定。发布附件中的 `app-release-manifest.json` 记录客户端源码提交和 SHA-256 摘要，供主项目构建整合包。

Android 远程客户端使用 `zone.dice.dicenext.app.remote`。App 仓库配置了 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS` 和 `ANDROID_KEY_PASSWORD` 时，发布附带签名 APK。签名未配齐时仍检查编译，Release 只附带桌面客户端。主项目的 Android 整合版使用 `zone.dice.dicenext.app`，与 WebView 版共享主仓库的签名配置。编译整合版时设置 `DICENEXT_ANDROID_TEST=true` 可得到测试版 `zone.dice.dicenext.app.beta`（应用名 Dice!Next App Beta），与正式版并存，数据互不影响。

macOS arm64 包的构建机型由仓库变量 `MACOS_ARM64_RUNNER` 决定，未设置时使用 `macos-15`，也可以设为 Intel 机型。任务因 GitHub 没有空闲机器而取消时，会自动重跑。

iOS 签名未配置时，CI 跳过 iOS 构建。配置 `IOS_CERTIFICATE_P12_BASE64`、`IOS_CERTIFICATE_PASSWORD`、`IOS_PROVISIONING_PROFILE_BASE64` 和 `IOS_TEAM_ID` 后，可在发布运行中执行签名构建检查，iOS 仍暂不发布。

## 反馈与贡献

新增或调整界面时，请参阅[设计语言与开发规范](DESIGN_GUIDELINES.md)，并按文末清单检查控件尺寸、分组设置、导航和无障碍交互。

提交 App 问题时，请附上客户端和核心版本、操作系统及复现步骤，并从日志中移除口令、密钥和会话信息。涉及掷骰逻辑、适配器或插件运行的问题可在核心仓库反馈。[App Issues](https://github.com/DiceZone/Dice-Next-App/issues) · [核心 Issues](https://github.com/DiceZone/Dice-Next/issues)

感谢 Dice!Next 核心、WebUI 和文档项目的贡献者。[Dice-Next-WebUI](https://github.com/DiceZone/Dice-Next-WebUI) · [Dice-Next-Doc](https://github.com/DiceZone/Dice-Next-Doc)

## 开源协议

本项目采用 **AGPL-3.0-or-later**。[LICENSE](LICENSE)
