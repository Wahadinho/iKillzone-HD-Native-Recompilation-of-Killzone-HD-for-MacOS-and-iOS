# iKillZone HD — Native Recompilation for macOS & iOS

Native static recompilation port of Killzone HD for Apple Silicon (ARM64) and iOS/iPadOS using Apple Metal, SDL2, and FFmpeg.

> No copyrighted game files, keys, or binaries are included. Supply your own legally dumped copy of the game.

## Status
- [x] **macOS (Apple Silicon ARM64 + Metal)** — Working baseline (graphics, audio, menus, AVI movies, controllers)
- [ ] **iOS / iPadOS Port** — UIKit Metal view, touch overlay, and bundle VFS

## macOS Setup
1. Install dependencies: `brew install cmake ninja sdl2 ffmpeg llvm python@3.11`
2. Place decrypted `EBOOT.elf`, `data_ps3.psarc`, `PARAM.SFO`, and `TROPDIR/` in `Game/`. (For `.edat` + `.rap` copies, decrypt with `rpcs3 --decrypt` first and extract `.avi` files into `work/vfs/PS3_GAME/USRDIR/`.)
3. Apply patches and build: `./scripts/macos/setup_and_build.sh /path/to/project-vekta`
4. Launch: `./scripts/macos/play.sh`
