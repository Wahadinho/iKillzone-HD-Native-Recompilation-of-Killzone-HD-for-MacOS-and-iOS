#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
UPSTREAM="${1:-$HOME/project-vekta}"
GAME_DIR="${2:-$UPSTREAM/work/vfs/PS3_GAME}"

if [ ! -d "$GAME_DIR/USRDIR" ]; then
    echo "Error: Could not find PS3_GAME/USRDIR at: $GAME_DIR"
    echo "Usage: $0 [path-to-project-vekta] [path-to-PS3_GAME]"
    exit 1
fi

rm -rf "$UPSTREAM/work/build-ios/KZ1HD.app/PS3_GAME"
exec "$ROOT/scripts/ios/build_ios.sh" "$UPSTREAM" "$GAME_DIR"
