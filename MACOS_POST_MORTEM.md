# macOS Porting Post-Mortem (Apple Silicon ARM64 & Metal)

This document records the technical hurdles encountered while bringing **Killzone HD** (`Project Vekta` / `ps3recomp`) to **macOS on Apple Silicon (M3)**, the root causes behind each failure mode, and the solutions that produced our working baseline.

---

## 1. Build & Linker Hurdles (`x86_64` Assumptions & Vulkan Symbols)

- **Symptom**: CMake and Clang failed immediately due to x86-64 `CPUID`/AVX2 checks (`cpu_check.c`), Linux `/proc/self/statm` memory queries (`heap_bytes.h`), x86-64 `ucontext` register names (`crash_report.c`), and missing Vulkan symbols when switching RSX to Metal.
- **Root Cause**: Upstream `Project Vekta` targets Linux and Windows x86-64 with Vulkan, while `ps3recomp` already contained an Apple Metal RSX backend (`PS3RECOMP_RSX_METAL`).
- **Resolution**: Enabled `-DPS3RECOMP_RSX_METAL=ON` with `-DPS3RECOMP_RSX_VULKAN=OFF`, ported system introspection to Darwin/Mach APIs (`mach_task_basic_info`, `arm_thread_state64_t`), and added `metal_vk_stubs.c` to satisfy frontend Vulkan symbol references cleanly.

---

## 2. Black Screen After Initial Loading & SPU Edge Zlib Deadlock

- **Symptom**: After the initial splash screen, the game window remained completely black while SPU `taskset=0x0133CE00` (`Edge Zlib` decompression queue) looped indefinitely on `WAIT_SIGNAL` / `_SendSignal`.
- **Root Cause**: On ARM64 macOS, invoking the lifted SPU Edge Zlib queue (`func_003CD7D4`) caused the main PPU thread to block waiting for an SPU event flag that never completed due to 128-bit reservation/endianness differences in the SPU channel loop. Meanwhile, `fios_inflate.cpp` already handled standard `zlib` blocks natively on the host CPU.
- **Resolution**: Bypassed the blocking SPU Edge Zlib queue in `fios_inflate.cpp`, allowing the Metal renderer to advance past loading directly into the 3D frontend and gameplay at full speed.

---

## 3. Invisible Menu & HUD Text (`SimpleText.dat` & PSARC Encryption)

- **Symptom**: Once 3D rendering and audio worked, menu selection bars appeared on screen without any text labels (`Singleplayer`, `Multiplayer`, `Options`, etc.).
- **Root Cause**: Two separate issues combined:
  1. Our initial `data_ps3.psarc` had been decrypted with an incomplete key derivation (`make_npdata_bin` without full PSN `license type 2` RIF derivation), leaving `SimpleText.dat` and `.avi` blocks encrypted inside the archive.
  2. Because `fios_inflate.cpp` zero-filled blocks that failed `inflate_exact`, `Localizer` loaded empty string tables.
- **Resolution**:
  - Built an automated localization table synthesizer (`simpletext_fallback.h`) matching the exact binary layout documented in `docs/dev/formats.md` (`u32 id, u32 key_len, key, u32 text_len, text`), immediately restoring readable menu and HUD text.
  - Subsequently resolved the root archive issue (see below), restoring the authentic original Guerrilla Games localization tables.

---

## 4. Missing Intro & Menu Background Videos (`cellSail` / FFmpeg)

- **Symptom**: Selecting *Extras -> Game Intro* returned immediately to the menu, and frontend menu backgrounds were black instead of playing animated `.avi` loops.
- **Root Cause**:
  1. Extracting `.avi` entries from our improperly decrypted `data_ps3.psarc` produced files starting with random ciphertext bytes (`39 29 27 ed...`) instead of a valid `RIFF....AVI ` header, causing FFmpeg's `avformat_open_input` to reject them.
  2. Furthermore, `cellSail` expects extracted `.avi` files on disk under `PS3_GAME/USRDIR/{Menu,Movies}/` rather than reading them compressed inside the PSARC.
- **Resolution**:
  - Decrypted the PlayStation Store `data_ps3.psarc.edat` using **RPCS3 for macOS** (`rpcs3 --decrypt` with the user's `.rap` license in `exdata/`), yielding a verified `data_ps3.psarc` (`SHA-256 a6ca5f9ad6d2d27d...`).
  - Extracted all valid `RIFF....AVI ` files (`Menu/` and `Movies/`) into `work/vfs/PS3_GAME/USRDIR/` and removed `KZ_NO_MOVIES=1` from the launcher script. FFmpeg (`libavcodec` MPEG-4 Part 2 + MP3) then played both the intro cutscene and all animated menu backgrounds natively.

---

## 5. Lessons Learned & Implications for the iOS / iPadOS Port

1. **Shared ARM64 + Metal Core**: Because macOS Apple Silicon and iOS/iPadOS share the exact same `arm64` CPU architecture, 16 KB page size, and **Apple Metal** GPU API, the core lifted PPU/SPU binary and `rsx_metal_backend.m` require minimal architectural changes for iOS.
2. **Pre-extracted VFS Bundle**: On iOS, `data_ps3.psarc` and extracted `.avi` movies must be pre-decrypted on macOS and packaged inside the app's `Documents/` or `Library/Application Support/` directory (accessed via `NSFileManager`), as iOS cannot run RPCS3 or external CLI tools.
3. **Static / Framework FFmpeg**: On iOS, `ffmpeg_dyn.h` (`dlopen("/opt/homebrew/lib/...")`) must be replaced with statically linked `FFmpeg.xcframework` libraries (or `AVFoundation` fallback) since iOS prohibits loading external unsigned `.dylib` paths.
4. **UIKit & Touch Input**: SDL2 on iOS (`SDL_uikit`) or a native `MTKView` host will replace macOS Cocoa windowing, paired with a virtual dual-stick + action button touch overlay mapped to `cellPad` alongside MFi / DualSense / Xbox Bluetooth controller support.
