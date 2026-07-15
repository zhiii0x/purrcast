#!/bin/bash
# Rebuild the bundle and (re)launch it.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/Scripts/bundle.sh"
pkill -x ScreenMac 2>/dev/null || true
open "$ROOT/build/ScreenMac.app"
echo "▶ ScreenMac launched — look for the ⏺ icon in your menu bar."
