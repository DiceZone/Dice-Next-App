#!/usr/bin/env bash
set -euo pipefail

umask 077
directory=$(mktemp -d "$RUNNER_TEMP/dice-ios.XXXXXX")
keychain="$directory/signing.keychain-db"
password=$(openssl rand -hex 24)
trap 'security delete-keychain "$keychain" 2>/dev/null || true; rm -rf -- "$directory"' EXIT

printf '%s' "$IOS_CERTIFICATE" | base64 -D > "$directory/signing.p12"
printf '%s' "$IOS_PROFILE" | base64 -D > "$directory/app.mobileprovision"
security create-keychain -p "$password" "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$directory/signing.p12" -k "$keychain" -P "$IOS_CERTIFICATE_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"

security cms -D -i "$directory/app.mobileprovision" -o "$directory/profile.plist"
uuid=$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$directory/profile.plist")
profiles="$HOME/Library/MobileDevice/Provisioning Profiles"
mkdir -p "$profiles"
cp "$directory/app.mobileprovision" "$profiles/$uuid.mobileprovision"
printf '\nCODE_SIGN_STYLE = Manual\nDEVELOPMENT_TEAM = %s\nCODE_SIGN_IDENTITY = Apple Distribution\nPROVISIONING_PROFILE = %s\n' \
  "$IOS_TEAM_ID" "$uuid" >> ios/Flutter/Release.xcconfig

flutter build ios --release --no-pub --build-name "$APP_VERSION" \
  --build-number "$GITHUB_RUN_NUMBER" --dart-define "APP_VERSION=$APP_VERSION"
