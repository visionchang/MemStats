#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

APP_NAME="MemStats"
APP_PATH="$ROOT/build/Build/Products/Debug/MemStats.app"

if pgrep -xq "$APP_NAME"; then
  osascript -e "quit app \"$APP_NAME\"" >/dev/null 2>&1 || true
  for _ in $(seq 1 30); do
    pgrep -xq "$APP_NAME" || break
    sleep 0.1
  done
fi

if pgrep -xq "$APP_NAME"; then
  killall "$APP_NAME" >/dev/null 2>&1 || true
fi

xcodebuild \
  -project MemStats.xcodeproj \
  -scheme MemStats \
  -configuration Debug \
  -sdk macosx \
  -derivedDataPath ./build \
  build

open "$APP_PATH"
