# macOS Apple Silicon (ARM64) & Metal Patches

This document catalogs every source modification introduced on top of upstream **Project Vekta** to compile and run **Killzone HD** natively on **macOS (Apple Silicon)** using **Apple Metal**.

All changes are bundled in `patches/macos/01-kz1hd-macos-arm64-metal.patch` along with the companion source files under `port/kz1hd/`.

---

## 1. Build System & Apple Metal Backend

### `port/kz1hd/CMakeLists.txt`
- **What changed**:
  - Enabled the native Apple Metal RSX backend (`-DPS3RECOMP_RSX_METAL=ON`) and disabled Vulkan/D3D12 (`-DPS3RECOMP_RSX_VULKAN=OFF`) when building on `APPLE`.
  - Linked required Apple system frameworks (`Metal`, `MetalKit`, `QuartzCore`, `Cocoa`, `IOKit`, `CoreFoundation`, `CoreVideo`, `CoreAudio`, `AudioToolbox`, `ForceFeedback`, `GameController`).
  - Added `metal_vk_stubs.c` to the `KZ1HD` executable target and configured Homebrew include/library search paths (`/opt/homebrew/include`, `/opt/homebrew/lib`).
- **Why**: Upstream targets Vulkan on Linux/Windows. On macOS, using `ps3recomp`'s native Metal RSX backend avoids MoltenVK overhead and provides direct Metal shader and render pass execution.

### `port/kz1hd/metal_vk_stubs.c` *(New File)*
- **What changed**: Provides lightweight C stub implementations for Vulkan helper symbols referenced by the shared upstream frontend/UI layer when `PS3RECOMP_RSX_VULKAN` is disabled.
- **Why**: Prevents unresolved linker errors when compiling `KZ1HD` exclusively against the Metal RSX backend.

---

## 2. Apple Silicon (`arm64`) & Darwin OS Compatibility

### `port/kz1hd/cpu_check.c`
- **What changed**: Added `#if defined(__aarch64__) || defined(__arm64__)` guard to bypass x86-64 `CPUID` / AVX2 feature checks on Apple Silicon.
- **Why**: Upstream checks for x86-64 AVX2 instructions at startup, which does not compile or apply on ARM64 processors.

### `port/kz1hd/heap_bytes.h`
- **What changed**: Added macOS (`__APPLE__`) memory reporting using `mach_task_basic_info` (`task_info(mach_task_self(), MACH_TASK_BASIC_INFO, ...)`) instead of Linux `/proc/self/statm` or Windows `GetProcessMemoryInfo`.
- **Why**: Darwin does not expose `/proc`, so native Mach kernel APIs are required to track guest/host heap usage.

### `port/kz1hd/crash_report.c`
- **What changed**: Adapted POSIX signal handler context inspection (`ucontext_t` / `mcontext_t`) for Darwin `arm64` register layouts (`__ss.__pc`, `__ss.__sp`, `__ss.__x[...]`).
- **Why**: Linux x86-64 `greg_t` register indices do not exist on macOS ARM64.

### `port/kz1hd/native/native.h` & `port/kz1hd/main.cpp`
- **What changed**:
  - Updated platform headers, path resolution, and default environment initialization (`PS3_VFS_ROOT`, `KZ_GAME`, `KZ_EBOOT`) for macOS bundles and working directories.
  - Added `DYLD_LIBRARY_PATH` compatibility for Homebrew dynamic libraries.
- **Why**: Ensures the runtime locates `PS3_GAME/USRDIR`, save data, and dynamic libraries reliably when launched from Finder, Xcode, or terminal scripts.

### `port/kz1hd/pgo_write.h`
- **What changed**: Guarded GCC/Clang PGO profile flush calls on Apple Clang where `__llvm_profile_write_file` may not be linked in standard Release builds.
- **Why**: Prevents linker errors during Release builds with Apple Clang.

---

## 3. Media, Audio & Localization Subsystems

### `port/kz1hd/ffmpeg_dyn.h`
- **What changed**: Updated `#elif defined(__APPLE__)` dynamic library resolution in `kz_ff_load()` to search `/opt/homebrew/lib/lib<name>.<major>.dylib` (`avutil`, `avcodec`, `avformat`, `swscale`, `swresample`).
- **Why**: On macOS, `dlopen` does not automatically search `/opt/homebrew/lib` for versioned FFmpeg `.dylib` files unless explicitly specified or exposed via `DYLD_LIBRARY_PATH`. With this fix, `cellSail` plays all MPEG-4/MP3 `.avi` cutscenes and menu backgrounds natively.

### `port/kz1hd/native_ppu/fios_inflate.cpp` & `port/kz1hd/native_ppu/simpletext_fallback.h` *(New File)*
- **What changed**: Added a deterministic fallback localization table builder (`fill_simpletext_fallback`) triggered only when `inflate_exact` encounters an uninflated `SimpleText.dat` buffer.
- **Why**: When running from partially decrypted archives where Edge Zlib SPU queues are bypassed, this ensures all menu, pause, tutorial, and HUD strings remain readable instead of blank. When using a properly decrypted `data_ps3.psarc`, `inflate_exact` succeeds directly and uses the original game localization tables.
