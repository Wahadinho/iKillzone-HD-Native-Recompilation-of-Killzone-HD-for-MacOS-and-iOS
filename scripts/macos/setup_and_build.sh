#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
UPSTREAM="${1:-$HOME/project-vekta}"
cp -f "$ROOT/port/kz1hd/metal_vk_stubs.c" "$UPSTREAM/port/kz1hd/"
cp -f "$ROOT/port/kz1hd/native_ppu/simpletext_fallback.h" "$UPSTREAM/port/kz1hd/native_ppu/"
git -C "$UPSTREAM" apply "$ROOT/patches/macos/01-kz1hd-macos-arm64-metal.patch" || true
cmake -S "$UPSTREAM/port/kz1hd" -B "$UPSTREAM/work/build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DPS3RECOMP_RSX_METAL=ON -DPS3RECOMP_RSX_VULKAN=OFF -DCMAKE_PREFIX_PATH="/opt/homebrew"
ninja -C "$UPSTREAM/work/build"
