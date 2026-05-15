#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="${ROOT_DIR}/TVViewer.app"

pkill -f "TVViewer.app/Contents/MacOS/TVViewer" 2>/dev/null || true
pkill -x "TVViewer" 2>/dev/null || true

SIGNING_MODE=adhoc "${ROOT_DIR}/Scripts/package_app.sh" debug
open "${APP_BUNDLE}"
