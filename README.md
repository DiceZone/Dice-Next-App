<p align="center">
  <img src="assets/svg/favicon.svg" width="88" alt="Dice!Next 标志" />
</p>

<h1 align="center">Dice!Next App</h1>

<p align="center">
  <a href="https://github.com/DiceZone/Dice-Next-App/releases">下载</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="https://docs.dice.zone/">使用文档</a> ·
  <a href="https://github.com/DiceZone/Dice-Next-App/issues">问题反馈</a>
</p>

<p align="center">
  <a href="https://github.com/DiceZone/Dice-Next-App/actions/workflows/build.yml"><img src="https://github.com/DiceZone/Dice-Next-App/actions/workflows/build.yml/badge.svg?branch=main" alt="Windows 构建状态" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0--or--later-64748b?style=flat-square" alt="AGPL-3.0-or-later" /></a>
</p>

Dice!Next App 是自托管 TRPG 骰娘的原生管理客户端，使用 Flutter 构建，支持 Windows、macOS、Linux 和 Android。掷骰、平台连接、插件及数据存储由核心负责。App 可以连接本机或其他设备上运行的核心。[Dice!Next 主项目](https://github.com/DiceZone/Dice-Next)

## 快速开始

### Windows

Windows x64 提供两种 ZIP 包。版本发布后可在 [Releases](https://github.com/DiceZone/Dice-Next-App/releases) 的 Assets 下载，也可以从 [构建工作流](https://github.com/DiceZone/Dice-Next-App/actions/workflows/build.yml) 获取 CI 产物。

| 压缩包 | 使用方式 |
| --- | --- |
| `DiceNext-App-with-core-*-windows-amd64.zip` | 内置核心。启动 App 后会自动启动并连接解压目录内的核心。 |
| `DiceNext-App-*-windows-amd64.zip` | 仅含客户端。先启动自己的核心，再在 App 中连接。 |

将 ZIP 完整解压到固定目录，运行 `dice_next_app.exe`。关闭窗口会将 App 收起到系统托盘。通过托盘菜单退出时，App 会一并停止由它启动的内置核心。

### 连接已有核心

1. 按核心的安装指南启动服务，并确认可以访问管理面板。[核心安装部署](https://docs.dice.zone/guide/install.html)
2. 在 App 的连接页面填入核心面板地址。同一台电脑上的默认地址是 `http://127.0.0.1:18088`。从手机或其他电脑连接时，填写该设备能够访问的核心地址。
3. 使用核心的管理密码登录，首次使用可按引导设置密码。登录后可在「系统设置 → 核心连接」管理和切换连接。

运行 macOS、Linux 或 Android 客户端可参见下方的[源码构建](#源码构建)。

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
| Android | Android SDK、JDK 17 和 NDK 27.2，目标架构为 `arm64-v8a` | 通过 `flutter devices` 查找设备 ID，再运行 `flutter run -d <设备 ID>` |

Windows Release 可通过 `flutter build windows --release` 构建，ZIP 由[打包脚本](tool/package_windows.ps1)生成至 `dist/`。为 Android 打包内置核心前，需准备原生核心库、WebUI 和运行资源。[Android 核心资源准备脚本](tool/stage_android_core.sh)

## 反馈与贡献

提交 App 问题时，请附上客户端和核心版本、操作系统及复现步骤，并从日志中移除口令、密钥和会话信息。涉及掷骰逻辑、适配器或插件运行的问题可在核心仓库反馈。[App Issues](https://github.com/DiceZone/Dice-Next-App/issues) · [核心 Issues](https://github.com/DiceZone/Dice-Next/issues)

感谢 Dice!Next 核心、WebUI 和文档项目的贡献者。[Dice-Next-WebUI](https://github.com/DiceZone/Dice-Next-WebUI) · [Dice-Next-Doc](https://github.com/DiceZone/Dice-Next-Doc)

## 开源协议

本项目采用 **AGPL-3.0-or-later**。[LICENSE](LICENSE)
