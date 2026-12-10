#!/usr/bin/env bash
set -e

ROOT="/Users/wahad/project-vekta"
cd "$ROOT"

if [[ "$1" == "--build" ]] || [ ! -x "$ROOT/work/build/KZ1HD" ]; then
    echo "==> Kompajliranje KZ1HD (Apple Metal + ARM64)..."
    ninja -C "$ROOT/work/build"
fi

echo "==> Pokretanje Killzone HD (log: /tmp/kz1hd.log)..."
cd "$ROOT/work/vfs"
export PS3_VFS_ROOT="$ROOT/work/vfs"
export KZ_GAME="$ROOT/Game/NPEA00418"
export KZ_EBOOT="$ROOT/Game/EBOOT.elf"
export DYLD_LIBRARY_PATH="/opt/homebrew/lib:${DYLD_LIBRARY_PATH}"

exec "$ROOT/work/build/KZ1HD" "$ROOT/Game/EBOOT.elf" > /tmp/kz1hd.log 2>&1
