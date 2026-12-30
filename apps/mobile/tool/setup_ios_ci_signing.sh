#!/usr/bin/env bash
# Configures a temporary macOS Keychain, imports the Apple Distribution
# certificate (.p12), installs the App Store Provisioning Profile, updates
# ExportOptions.plist when team/profile env vars are supplied, and stages
# the App Store Connect API private key (.p8) for `xcrun altool`.
set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXPORT_PLIST="$SCRIPT_DIR/../ios/ExportOptions.plist"
WORK_DIR="${RUNNER_TEMP:-$(mktemp -d)}"
KEYCHAIN_PATH="$WORK_DIR/watoto-signing.keychain-db"
KEYCHAIN_PASSWORD="$(uuidgen)"

cleanup_temp_secrets() {
  rm -f "$WORK_DIR/cert.p12" "$WORK_DIR/profile.mobileprovision"
}
trap cleanup_temp_secrets EXIT

printf '%s' "$IOS_DIST_CERT_BASE64" | base64 --decode > "$WORK_DIR/cert.p12"
printf '%s' "$IOS_PROVISIONING_PROFILE_BASE64" | base64 --decode > "$WORK_DIR/profile.mobileprovision"

security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security set-keychain-settings -lut 3600 "$KEYCHAIN_PATH"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security import "$WORK_DIR/cert.p12" \
  -P "$IOS_DIST_CERT_PASSWORD" \
  -A -t cert -f pkcs12 \
  -k "$KEYCHAIN_PATH"
security set-key-partition-list -S apple-tool:,apple: -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
# Preserve login.keychain-db so Apple WWDR intermediate certs stay discoverable.
# shellcheck disable=SC2046
security list-keychain -d user -s "$KEYCHAIN_PATH" $(security list-keychains -d user | tr -d '"')

PROFILE_PLIST="$(security cms -D -i "$WORK_DIR/profile.mobileprovision")"
PROFILE_UUID="$(/usr/libexec/PlistBuddy -c 'Print :UUID' /dev/stdin <<< "$PROFILE_PLIST")"
if [[ ! "$PROFILE_UUID" =~ ^[A-Fa-f0-9-]{36}$ ]]; then
  echo "Invalid provisioning profile UUID" >&2
  exit 1
fi
DETECTED_TEAM_ID="$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' /dev/stdin <<< "$PROFILE_PLIST" 2>/dev/null || true)"
DETECTED_PROFILE_NAME="$(/usr/libexec/PlistBuddy -c 'Print :Name' /dev/stdin <<< "$PROFILE_PLIST" 2>/dev/null || true)"
mkdir -p "$HOME/Library/MobileDevice/Provisioning Profiles"
cp "$WORK_DIR/profile.mobileprovision" "$HOME/Library/MobileDevice/Provisioning Profiles/$PROFILE_UUID.mobileprovision"
echo "Installed provisioning profile UUID: $PROFILE_UUID"

EFFECTIVE_TEAM_ID="${APPLE_TEAM_ID:-$DETECTED_TEAM_ID}"
EFFECTIVE_PROFILE_NAME="${IOS_PROVISIONING_PROFILE_NAME:-$DETECTED_PROFILE_NAME}"
if [[ -f "$EXPORT_PLIST" ]]; then
  if [[ -n "$EFFECTIVE_TEAM_ID" ]]; then
    if [[ ! "$EFFECTIVE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]; then
      echo "Invalid Apple Team ID format" >&2
      exit 1
    fi
    /usr/libexec/PlistBuddy -c "Set :teamID '$EFFECTIVE_TEAM_ID'" "$EXPORT_PLIST"
  fi
  if [[ -n "$EFFECTIVE_PROFILE_NAME" ]]; then
    SAFE_PROFILE_NAME="${EFFECTIVE_PROFILE_NAME//\'/}"
    SAFE_PROFILE_NAME="${SAFE_PROFILE_NAME//\"/}"
    /usr/libexec/PlistBuddy -c "Set :provisioningProfiles:app.watoto.watotoMobile \"$SAFE_PROFILE_NAME\"" "$EXPORT_PLIST"
  fi
fi

ASC_KEY_B64="${APP_STORE_CONNECT_KEY_BASE64:-${APP_STORE_CONNECT_PRIVATE_KEY_BASE64:-}}"
if [[ -n "${APP_STORE_CONNECT_KEY_ID:-}" && -n "$ASC_KEY_B64" ]]; then
  if [[ ! "$APP_STORE_CONNECT_KEY_ID" =~ ^[A-Z0-9]{8,16}$ ]]; then
    echo "Invalid APP_STORE_CONNECT_KEY_ID format" >&2
    exit 1
  fi
  mkdir -p "$HOME/.appstoreconnect/private_keys"
  KEY_DEST="$HOME/.appstoreconnect/private_keys/AuthKey_${APP_STORE_CONNECT_KEY_ID}.p8"
  printf '%s' "$ASC_KEY_B64" | base64 --decode > "$KEY_DEST"
  chmod 600 "$KEY_DEST"
  echo "Staged App Store Connect API key AuthKey_${APP_STORE_CONNECT_KEY_ID}.p8"
fi
