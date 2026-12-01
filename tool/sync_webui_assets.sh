#!/usr/bin/env bash
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WEBUI_DIR="${WEBUI_DIR:-$APP_DIR/../Dice-Next-WebUI}"

if [[ ! -d "$WEBUI_DIR/src/i18n/locales" ]]; then
  echo "ERROR: Dice-Next-WebUI not found at $WEBUI_DIR" >&2
  exit 1
fi

mkdir -p \
  "$APP_DIR/assets/i18n" \
  "$APP_DIR/assets/svg/platform-icons" \
  "$APP_DIR/assets/svg/os" \
  "$APP_DIR/assets/svg/theme-icons" \
  "$APP_DIR/assets/svg/icons"

cp "$WEBUI_DIR/src/i18n/locales/zh-Hans.json" "$APP_DIR/assets/i18n/"
cp "$WEBUI_DIR/src/i18n/locales/zh-Hant.json" "$APP_DIR/assets/i18n/"
cp "$WEBUI_DIR/src/i18n/locales/en.json" "$APP_DIR/assets/i18n/"
cp "$WEBUI_DIR/src/i18n/locales/ja.json" "$APP_DIR/assets/i18n/"

cp "$WEBUI_DIR/public/platform-icons/"*.svg "$APP_DIR/assets/svg/platform-icons/"
cp "$WEBUI_DIR/public/os/"*.svg "$APP_DIR/assets/svg/os/"
cp "$WEBUI_DIR/public/theme-icons/"*.svg "$APP_DIR/assets/svg/theme-icons/"
cp "$WEBUI_DIR/public/icons/"*.svg "$APP_DIR/assets/svg/icons/"
cp "$WEBUI_DIR/public/QQ.svg" "$APP_DIR/assets/svg/QQ.svg"
cp "$WEBUI_DIR/public/favicon.svg" "$APP_DIR/assets/svg/favicon.svg"

echo "Synced WebUI i18n JSONs and handcrafted SVGs into $APP_DIR/assets/"
