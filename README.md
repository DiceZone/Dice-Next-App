<p align="center">
  <img src="assets/tray/app_icon.png" width="88" alt="Dice!Next App 标志" />
</p>

<h1 align="center">Dice!Next App</h1>

<p align="center">
  <a href="https://github.com/DiceZone/Dice-Next-App/releases">下载</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="https://docs.dice.zone/">使用文档</a> ·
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
- macOS：打开 DMG，将 `Dice!Next.app` 拖到「应用程序」。核心位于 App 内部，打开 App 时自动启动，退出 App 时停止。数据保存在 `~/Library/Application Support/DiceNext/Core`。首次打开会被系统拦截，请在「系统设置 › 隐私与安全性」中选择「仍要打开」。
- Linux：解压后运行 `Launch DiceNext App.sh`，App 会连接它启动的核心。

### 连接已有核心

1. 按核心的安装指南启动服务，并确认可以访问管理面板。[核心安装部署](https://docs.dice.zone/guide/install.html)
2. 在 App 的连接页面填入核心面板地址。同一台电脑上的默认地址是 `http://127.0.0.1:18088`。从手机或其他电脑连接时，填写该设备能够访问的核心地址。
3. 使用核心的管理密码登录，首次使用可按引导设置密码。登录后可在「系统设置 → 核心连接」管理和切换连接。

## 主要功能

| 功能 | 内容 |
| --- | --- |
| 运行与连接 | 查看核心与适配器状态、运行日志和统计，管理多个核心连接 |
| 聊天与测试 | 查看群聊和私聊，使用独立的指令测试台 |
| 群组与玩家 | 搜索、筛选群组和玩家，查看好友及详情，管理群组配置和权限 |
| 跑团记录 | 查看、导出和上传跑团记录，管理跑团会话 |
| 扩展与设置 | 管理插件、规则、牌堆及回复，配置备份、通知和定时任务 |

平台能力取决于已连接的核心、适配器及账号权限。界面支持简体中文、繁體中文、English 和日本語。[Dice!Next 功能与配置文档](https://docs.dice.zone/)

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

`version` 留空时，从最大的 `vX.Y.Z` 标签递增，首版为 `1.0.0`。补丁号到 `9` 后，次版本加一、补丁回到 `1`，例如 `1.9.9 → 1.10.1`。主版本由维护者手动指定。发布附件中的 `app-release-manifest.json` 记录客户端源码提交和 SHA-256 摘要，供主项目构建整合包。

Android 远程客户端使用 `zone.dice.dicenext.app.remote`。App 仓库配置了 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS` 和 `ANDROID_KEY_PASSWORD` 时，发布附带签名 APK。签名未配齐时仍检查编译，Release 只附带桌面客户端。主项目的 Android 整合版使用 `zone.dice.dicenext.app`，与 WebView 版共享主仓库的签名配置。

iOS 签名未配置时，CI 跳过 iOS 构建。配置 `IOS_CERTIFICATE_P12_BASE64`、`IOS_CERTIFICATE_PASSWORD`、`IOS_PROVISIONING_PROFILE_BASE64` 和 `IOS_TEAM_ID` 后，可在发布运行中执行签名构建检查，iOS 仍暂不发布。

## 反馈与贡献

提交 App 问题时，请附上客户端和核心版本、操作系统及复现步骤，并从日志中移除口令、密钥和会话信息。涉及掷骰逻辑、适配器或插件运行的问题可在核心仓库反馈。[App Issues](https://github.com/DiceZone/Dice-Next-App/issues) · [核心 Issues](https://github.com/DiceZone/Dice-Next/issues)

感谢 Dice!Next 核心、WebUI 和文档项目的贡献者。[Dice-Next-WebUI](https://github.com/DiceZone/Dice-Next-WebUI) · [Dice-Next-Doc](https://github.com/DiceZone/Dice-Next-Doc)

## 开源协议

本项目采用 **AGPL-3.0-or-later**。[LICENSE](LICENSE)
