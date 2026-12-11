# iOS & iPadOS (`arm64`) Technical Patches & Architecture

This document catalogs every source file, build configuration, Metal shader enhancement, and runtime patch created to run **iKillZone HD** natively on **iOS and iPadOS (`arm64`)**.

---

## 1. Native UIKit Application & Lifecycle (`ios/src/`)

### `ios/src/KZAppDelegate.mm`
- **UIKit Scene & Entry Lifecycle**: Implements `UIApplicationDelegate` and `UIWindowSceneDelegate`, initializes `UIWindow` with `KZMetalViewController`, and launches `kz_desktop_main` on a detached background worker thread with `QOS_CLASS_USER_INTERACTIVE`.
- **Sandbox VFS & Missing-Asset Guard**: Resolves `NSDocumentDirectory`, creates `PS3_GAME/USRDIR`, verifies the presence of `EBOOT.elf` and `data_ps3.psarc`, and configures `PS3_VFS_ROOT`, `KZ_GAME`, and `KZ_EBOOT`.
- **Low-Overhead Pipe Log Filter (`kz_start_filtered_logger`)**: Redirects `stdout`/`stderr` through a 16 KB buffered POSIX `pipe` + `dup2` reader thread into `Documents/kz1hd_ios.log`, discarding high-frequency `[WAIT]`, `[WAKE]`, `[cellSpurs]`, `[spu-put]`, `[LWM-]`, `[mfc-list]`, `[FIFOSTEP]`, and `[kz-ios-pad]` spam while preserving boot events, GPU/MetalFX telemetry, and `[kz-perf]` metrics.

### `ios/src/KZMainThreadGuard.mm`
- **UIKit Main-Thread Safety**: Ensures window/layer lifecycle calls initiated from background emulation threads are safely marshaled onto the iOS main thread.

### `ios/src/KZMetalLayerBridge.mm` & `ios/src/KZMetalViewController.mm`
- **Native `CAMetalLayer` Host (`KZMetalHostView`)**: Exposes a full-screen `CAMetalLayer` directly to `rsx_metal_backend.m` without SDL2 windowing overhead.
- **Persistent Resolution & Orientation Lock**: Locks supported interface orientations to `UIInterfaceOrientationMaskLandscape` and ensures `viewDidLayoutSubviews` respects user-selected display resolutions (`kz_ios_get_display_cfg`) without resetting `drawableSize`.
- **Multi-Touch FPS Overlay (`KZControlsOverlayView`)**:
  - Enables `multipleTouchEnabled = YES` across root view, overlay container, virtual D-Pad, and glass buttons so movement, camera drag, and firing work simultaneously.
  - Implements floating left virtual stick with `0.5s` forward-hold **Auto-Sprint (`L3`)** lock, 1:1 right-screen touch-drag look, simultaneous **Fire (`R1`) + Drag Aim**, pinch-to-resize HUD buttons, drag-to-reposition layout editing, and persistent `NSUserDefaults` profiles.

---

## 2. Sub-Pixel Touch Input & PS3 Pad Bridge (`ios/src/KZInputBridge.c` & `cellPad.c`)

### `ios/src/KZInputBridge.c` / `KZInputBridge.h`
- **Lock-Free Atomic State**: Stores button bitmasks (`g_buttons`), left/right analog axes (`g_lx`, `g_ly`, `g_rx`, `g_ry`), triggers, and raw camera deltas (`g_raw_dx`, `g_raw_dy`) using C11 atomics for thread-safe communication between UIKit touch handlers (main thread) and `cellPad` / `pcoptions` (PPU thread).
- **Sub-Pixel Aim Accumulation**: Retains fractional remainder (`s_rem_x`, `s_rem_y`) in `kz_ios_add_raw_aim` so slow, fine finger movements are never truncated to `0` when cast to integer mouse counts.

### `libs/input/cellPad.c` (via `build_ios.sh`)
- **Analog Stick Isolation**: Removed D-Pad digital bit mirroring (`0x10/0x20/0x40/0x80`) from left analog stick deflection (`tp.lx`, `tp.ly`) and ensured `ANALOG_LEFT_X/Y` always writes center (`128`) upon stick release.

---

## 3. Apple MetalFX Spatial, Anti-Aliasing, Glow & Aspect Ratio

### `port/kz1hd/metal_vk_stubs.c`
- **ARM64 ABI Fixes**: Fixed `int rsx_vulkan_output_size(int* w, int* h)` (returning `1` on valid dimensions) and `void rsx_vulkan_set_stretch(int v)` to match `pcoptions.cpp` call signatures on ARM64.
- **iOS Resolution & Feature State**: Exposes iOS/iPadOS display modes (`2732x2048`, `2556x1179`, `2360x1640`, `1770x1230`, `1280x720`, `1180x820`) and stores live state for `MetalFX Spatial`, `Anti-Aliasing` (`0..3`), `Anisotropic Filtering` (`2x..16x`), `Glow Strength` (`0..256`), `Internal Resolution Scale` (`0.5..2.0`), and `Aspect Ratio`.

### `work/ps3recomp-patched/libs/video/rsx_metal_backend.m` & `ios/KZ1HD_iOS.cmake`
- **Hardware `MetalFX.framework` Integration (`MTLFXSpatialScaler`)**:
  - Linked `-framework MetalFX` in `KZ1HD_iOS.cmake`.
  - Implemented `kz_ios_run_metalfx` in `eng_blit_to_display` to upscale lower-resolution frames (e.g., `1280x720` or `640x360` at `50%` internal scale) into the target viewport using Apple's perceptual spatial upscaler before final presentation.
- **Internal Resolution Downsample Pipeline (`eng_scale_fs`)**:
  - Added a dedicated, gamma-neutral `eng_scale_fs` render pass when `Internal Resolution < 100%` so `MetalFX Spatial` receives a clean scaled input texture without double-gamma corruption.
- **Multi-Mode GPU Post-Processing (`eng_present_fs`)**:
  - Added **FXAA** (`mode 1`), **SMAA-Edge** (`mode 2`), and **CAS-AA** (`mode 3`, contrast-adaptive edge smoothing + sharpening) alongside **GPU Bloom/Glow** (`buffer(2)`) in a single fragment pass.
- **Hardware Anisotropic Filtering**:
  - Bound `kz_ios_get_aniso()` (`2x`–`16x`) into `MTLSamplerDescriptor.maxAnisotropy` and the sampler cache key.
- **2D Menu vs. 3D Gameplay Viewport Fit (`eng_blit_to_display`)**:
  - Uses `kz_view_update`'s `stretch` signal (`cfg_stretch`): keeps 2D menus and `Campaign.avi` in clean `16:9` (`cfg_stretch == 0`) with zero vertical stretching, while expanding 3D gameplay (`cfg_stretch == 1`) to fill the selected aspect box (`Auto`, `iPad 1.43:1`, `iPad mini 3:2`, `iPhone 19.5:9`, `16:9`, `21:9`, `32:9`).
- **Tile-Based GPU Optimization**:
  - Uses `MTLLoadActionDontCare` instead of `MTLLoadActionClear` whenever `vw >= dw && vh >= dh`, saving memory bandwidth on Apple Silicon TBDR GPUs.

---

## 4. iOS Settings UI & Compiler Optimizations

### `port/kz1hd/pcoptions.cpp` & `port/kz1hd/view_aspect.h`
- **Compact iOS Settings Menu**: Hidden unsupported desktop rows (`Display Mode`, `V-Sync`, `Apple Game Mode / Reflex`, `FSR Sharpness`, `Temporal Upscaler`) under `#ifndef KZ_IOS` and compacted Lua row indices (`KZPCI`) so there are zero empty gaps in the UI list.
- **Apple Aspect Ratios**: Added `iPad (1.43:1)`, `iPad mini (3:2)`, and `iPhone (19.5:9)` to `view_aspect.h` and `PC settings.Aspect`.

### `runtime/spu/spu_raw.c`, `runtime/spu/spu_workload.c` & `scripts/ios/build_ios.sh`
- **Apple Silicon Big.LITTLE Scheduling**: Assigned `QOS_CLASS_DEFAULT` (relative priority `-5`) to SPU worker threads (`raw_spu_thread`, `spu_async_thread`) while running main PPU and RSX/Metal threads at `QOS_CLASS_USER_INTERACTIVE`, preventing 5 SPU workers from starving the 2 Performance cores on A16 devices.
- **ThinLTO & Release Flags**: Enabled `-O3 -DNDEBUG -flto=thin -fno-math-errno -fno-trapping-math -fomit-frame-pointer` across C/C++ targets and `-DKZ_PPU_OPT="-O3"` for lifted PPU translation units.
