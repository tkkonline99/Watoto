#!/usr/bin/env bash
# POSIX release build helper for macOS and Linux (mirrors tool/build-all.ps1).
#
# Usage:
#   ./tool/build-all.sh                # preflight + Android AAB + Web (+ iOS on macOS)
#   ./tool/build-all.sh --skip-tests   # skip preflight unit tests
#   ./tool/build-all.sh --paid         # build with PUBLISH_FREE_ONLY=false

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MOBILE_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${MOBILE_DIR}"

SKIP_TESTS=false
FREE_ONLY=true

for arg in "$@"; do
  case "${arg}" in
    --skip-tests) SKIP_TESTS=true ;;
    --paid) FREE_ONLY=false ;;
    *)
      echo "Unknown argument: ${arg}" >&2
      exit 2
      ;;
  esac
done

if [[ "${SKIP_TESTS}" == "false" ]]; then
  echo "==> Running preflight release checks..."
  "${SCRIPT_DIR}/preflight-release.sh"
fi

DART_DEFINES=(--dart-define="PUBLISH_FREE_ONLY=${FREE_ONLY}")

echo "==> Building Android App Bundle (AAB)..."
flutter build appbundle --release "${DART_DEFINES[@]}"

echo "==> Building Web release..."
flutter build web --release "${DART_DEFINES[@]}"

if [[ "$(uname -s)" == "Darwin" ]]; then
  echo "==> Building iOS release archive (--no-codesign check if unprovisioned)..."
  if [[ -f "${HOME}/.appstoreconnect/private_keys/"* ]] || security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Distribution"; then
    flutter build ipa --release "${DART_DEFINES[@]}"
  else
    flutter build ios --release --no-codesign "${DART_DEFINES[@]}"
  fi
fi

echo "Release artifacts built successfully."
