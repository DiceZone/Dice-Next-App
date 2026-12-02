# Dice-Next-App

Native Flutter client for [Dice!Next](https://github.com/DiceZone/Dice-Next) targeting **Android, Windows, macOS, and Linux**.

All dice rolling, platform adapters, and plugins continue to run in the Dice-Next C++ core. This app communicates with the core over its existing `/api` REST endpoints and `/ws` WebSocket push stream, using the same Cookie session authentication as `Dice-Next-WebUI`.

## Current Scope (P0 Base Shell)

- **Core connection & session persistence**: editable core URL (defaults to `http://127.0.0.1:18088`), persistent per-origin CookieJar across restarts, WebSocket live connection with heartbeat & backoff reconnect, and disconnect retry banner.
- **AuthGate** (`/api/auth/status`, `/api/auth/setup`, `/api/auth/login`, `/api/auth/logout`): first-time password setup, login, forced legacy password upgrade (`409` + `must_change_password`), and 30-day trusted device sessions.
- **v2 Theme & 4 Languages**: color tokens mirrored from `Dice-Next-WebUI/src/index.css` (Light / Dark / System) and full UI copy in `zh-Hans`, `zh-Hant`, `en`, and `ja`.
- **P0 Pages**:
  - `/` Dashboard (metrics, server CPU/Memory/Disk, quick actions, recent logs)
  - `/playground` Playground (`.r 1d6`, quick commands, scene/platform/language/nickname controls)
  - `/adapters` Adapters (live status polling, enable/disable, test, reconnect, create/edit/delete)
  - `/settings` Settings (theme, language, core URL, server host/port & copyable LAN WebUI URLs)
  - `/about` About & core update checker

## Development

```bash
cd Dice-Next-App
flutter pub get
flutter analyze
flutter test
```

### Run on Desktop / Android

Start a local Dice-Next core first (default listening on `http://127.0.0.1:18088`), then run:

```bash
# macOS (requires Xcode + CocoaPods)
flutter run -d macos

# Windows
flutter run -d windows

# Linux
flutter run -d linux

# Android
flutter run -d android
```

### Windows packages

CI (`.github/workflows/build.yml`) builds two zips on every push to `main`; a `v*` tag publishes them as a pre-release:

- `DiceNext-App-*-windows-amd64.zip`: the App alone. It connects to a core you run yourself.
- `DiceNext-App-with-core-*-windows-amd64.zip`: the App with the latest Dice!Next Windows release in `core\`. The App starts that core and connects to it. Closing the window keeps both running in the tray; **Quit** in the tray menu stops the core, then the App.

To build them locally (the second zip needs a Dice!Next Windows release zip):

```powershell
flutter build windows --release
powershell -ExecutionPolicy Bypass -File tool/package_windows.ps1 -CoreZip <DiceNext-beta-...-windows-amd64-....zip>
```

The zips go to `dist/`.

## License

AGPL-3.0-or-later — see [LICENSE](./LICENSE).
