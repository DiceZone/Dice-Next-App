#!/usr/bin/env bash
# Stages prebuilt Android arm64-v8a native core libraries and bundled runtime
# assets (including external WebUI dist and libdnexecwrap.so) into Dice-Next-App.
#
# Usage:
#   ./tool/stage_android_core.sh \
#     --jni-dir /path/to/arm64-v8a-libs \
#     [--core-root ../Dice-Next] \
#     [--web-root ../Dice-Next-WebUI] \
#     [--doc-root ../Dice-Next-Doc] \
#     [--cacert /path/to/cacert.pem]
set -euo pipefail

APP_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CORE_ROOT="${DICENEXT_CORE_ROOT:-$APP_ROOT/../Dice-Next}"
WEB_ROOT="${DICENEXT_WEB_ROOT:-$APP_ROOT/../Dice-Next-WebUI}"
DOC_ROOT="${DICENEXT_DOC_ROOT:-$APP_ROOT/../Dice-Next-Doc}"
JNI_SRC=""
CACERT_SRC=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --jni-dir) JNI_SRC="$2"; shift 2 ;;
    --core-root) CORE_ROOT="$2"; shift 2 ;;
    --web-root) WEB_ROOT="$2"; shift 2 ;;
    --doc-root) DOC_ROOT="$2"; shift 2 ;;
    --cacert) CACERT_SRC="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

JNI_DST="$APP_ROOT/android/app/src/main/jniLibs/arm64-v8a"
ASSETS_DST="$APP_ROOT/android/app/src/main/assets"

if [[ -n "$JNI_SRC" ]]; then
  mkdir -p "$JNI_DST"
  for lib in libdice-next.so libdnexecwrap.so libc++_shared.so; do
    if [[ ! -f "$JNI_SRC/$lib" ]]; then
      echo "ERROR: Required native library missing: $JNI_SRC/$lib" >&2
      echo "Hint: libdnexecwrap.so is required so downloaded protocol adapters can execute on Android." >&2
      exit 1
    fi
    cp -f "$JNI_SRC/$lib" "$JNI_DST/$lib"
  done
  echo "[OK] Staged arm64-v8a native libs into $JNI_DST"
else
  echo "[INFO] --jni-dir not passed; skipping .so copy (stage libdice-next.so, libdnexecwrap.so, libc++_shared.so before building release APK)."
fi

rm -rf "$ASSETS_DST"
mkdir -p "$ASSETS_DST/web/dist" "$ASSETS_DST/data" "$ASSETS_DST/docs"

if [[ -f "$WEB_ROOT/dist/index.html" ]]; then
  cp -a "$WEB_ROOT/dist/." "$ASSETS_DST/web/dist/"
  echo "[OK] Staged external WebUI dist from $WEB_ROOT/dist"
else
  echo "ERROR: Missing $WEB_ROOT/dist/index.html (build Dice-Next-WebUI first; AssetPack & External WebUI rely on web/dist/index.html)." >&2
  exit 1
fi

cp -a "$CORE_ROOT/server/i18n" "$ASSETS_DST/i18n"
cp -a "$CORE_ROOT/server/resources/default-data/decks" "$ASSETS_DST/decks"
cp -a "$CORE_ROOT/server/card-templates" "$ASSETS_DST/card-templates"
cp -a "$CORE_ROOT/server/resources/default-data/helpdoc" "$ASSETS_DST/data/helpdoc"
cp -a "$CORE_ROOT/server/resources/default-data/plugins" "$ASSETS_DST/data/plugins"
if [[ -d "$CORE_ROOT/server/resources/default-data/rules" ]]; then
  mkdir -p "$ASSETS_DST/i18n/rules"
  cp -a "$CORE_ROOT/server/resources/default-data/rules/." "$ASSETS_DST/i18n/rules/"
fi
cp -a "$CORE_ROOT/server/resources/update-mirrors.json" "$ASSETS_DST/update-mirrors.json"

for doc in roadmap.md commands.json; do
  if [[ -f "$DOC_ROOT/$doc" ]]; then
    cp -a "$DOC_ROOT/$doc" "$ASSETS_DST/docs/$doc"
  fi
done

if [[ -n "$CACERT_SRC" && -f "$CACERT_SRC" ]]; then
  cp -f "$CACERT_SRC" "$ASSETS_DST/cacert.pem"
elif command -v curl >/dev/null 2>&1; then
  curl -fsSL "https://curl.se/ca/cacert.pem" -o "$ASSETS_DST/cacert.pem"
fi

echo "[OK] Android core assets staged into $ASSETS_DST"
