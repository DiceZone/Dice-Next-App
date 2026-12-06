#!/usr/bin/env bash
set -euo pipefail

appdir=$1
output=$2
case "${3:-amd64}" in
  amd64)
    arch=x86_64
    tool_sha=ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
    runtime_sha=2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d
    ;;
  arm64)
    arch=aarch64
    tool_sha=f0837e7448a0c1e4e650a93bb3e85802546e60654ef287576f46c71c126a9158
    runtime_sha=00cbdfcf917cc6c0ff6d3347d59e0ca1f7f45a6df1a428a0d6d8a78664d87444
    ;;
  *) echo 'Unsupported AppImage architecture' >&2; exit 1 ;;
esac
[[ "$(uname -m)" == "$arch" ]] || { echo "AppImage needs a native $arch runner" >&2; exit 1; }
tools=${RUNNER_TEMP:?}/dice-appimage-tools
mkdir -p "$tools"

download() {
  local url=$1 target=$2 sha=$3
  curl -fsSL --retry 3 "$url" -o "$target"
  printf '%s  %s\n' "$sha" "$target" | sha256sum -c -
}

download "https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-${arch}.AppImage" \
  "$tools/appimagetool" "$tool_sha"
download "https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-${arch}" \
  "$tools/runtime" "$runtime_sha"
chmod +x "$tools/appimagetool"
ARCH="$arch" APPIMAGE_EXTRACT_AND_RUN=1 "$tools/appimagetool" \
  --runtime-file "$tools/runtime" --no-appstream "$appdir" "$output"
