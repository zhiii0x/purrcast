#!/bin/bash
# Relaunch the EXISTING bundle without rebuilding, so the code signature (and
# therefore any granted Screen Recording permission) stays identical.
# Use this after granting permission instead of run.sh (which rebuilds).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
pkill -x Purrcast 2>/dev/null || true
sleep 0.6
open -n "${ROOT}/build/Purrcast.app"
echo "Relaunched Purrcast (no rebuild — permission preserved)."
