#!/usr/bin/env bash
# Cross-platform POSIX preflight check for macOS & Linux developers/CI.
# Runs Cloud Functions tests, content & visual validators, layer guards,
# Flutter static analysis, and the full mobile unit/widget test suite.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
echo "==> [1/5] Cloud Functions build & unit tests..."
npm --prefix "$REPO_ROOT/backend/functions" test

echo "==> [2/5] Content & localization validators..."
(cd "$REPO_ROOT/content" && python3 validate_content.py --strict-visuals && python3 check_i18n.py)
python3 "$REPO_ROOT/content/author_visuals.py" --check
node "$REPO_ROOT/content/worklist.js" --check

echo "==> [3/5] Architecture layer dependency guard..."
python3 "$REPO_ROOT/apps/mobile/tool/check_layer_deps.py"

echo "==> [4/5] Flutter analyze..."
(cd "$REPO_ROOT/apps/mobile" && flutter pub get && flutter gen-l10n && flutter analyze --no-fatal-infos)

echo "==> [5/5] Flutter test..."
(cd "$REPO_ROOT/apps/mobile" && flutter test)

echo "✅ Preflight checks passed!"
