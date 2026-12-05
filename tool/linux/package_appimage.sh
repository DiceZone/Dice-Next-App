#!/usr/bin/env bash
set -euo pipefail

appdir=$1
output=$2
tools=${RUNNER_TEMP:?}/dice-appimage-tools
mkdir -p "$tools"

download() {
  local url=$1 target=$2 sha=$3
  curl -fsSL --retry 3 "$url" -o "$target"
  printf '%s  %s\n' "$sha" "$target" | sha256sum -c -
}

download 'https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage' \
  "$tools/appimagetool" 'ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0'
download 'https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64' \
  "$tools/runtime" '2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d'
chmod +x "$tools/appimagetool"
ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$tools/appimagetool" \
  --runtime-file "$tools/runtime" --no-appstream "$appdir" "$output"
