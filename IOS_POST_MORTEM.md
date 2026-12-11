# iOS & iPadOS Porting Post-Mortem (Bug Analysis, Profiling & Fixes)

This report documents every technical bug, rendering artifact, input conflict, and CPU/GPU bottleneck encountered while porting **iKillZone HD** to **iOS / iPadOS (`arm64`)** and verifying it on real hardware (**iPad 10th Gen — Apple A16 Bionic, `2360x1640`**).

---

## 1. Black Screen on Launch & SDL2 Windowing Deadlock on iOS

- **Symptom**: Launching the initial iOS build resulted in a black screen or immediate freeze before any Metal drawable was presented.
- **Root Cause**: Desktop SDL2 window creation and `main()` entry assumptions conflicted with UIKit's `UIWindowScene` lifecycle and main-thread requirements.
- **Resolution**: Replaced SDL2 window ownership on iOS with a native `UIWindow` + `KZMetalViewController` hosting a `CAMetalLayer` (`KZMetalLayerBridge.mm`), renamed desktop `main` to `kz_desktop_main`, and launched the PS3 runtime on a dedicated background thread after UIKit presented the root view controller.

---

## 2. Multi-Megabyte Log Files (`2.5+ MB` in Minutes)

- **Symptom**: `Documents/kz1hd_ios.log` grew to several megabytes within two minutes of gameplay, making diagnostics slow and noisy.
- **Root Cause**: `ps3recomp` emitted high-frequency synchronization and scheduler traces (`[WAIT]`, `[WAKE]`, `[cellSpurs]`, `[spu-put]`, `[LWM-BLOCK]`, `[mfc-list]`, `[FIFOSTEP]`) on every frame/task.
- **Resolution**: Replaced direct `freopen` logging in `KZAppDelegate.mm` with a 16 KB buffered POSIX `pipe` + `dup2` filter thread that drops repetitive scheduler/FIFO spam while retaining boot diagnostics, MetalFX status, and 5-second `[kz-perf]` summaries (< 15 KB per session).

---

## 3. Touch Controls: Simultaneous Movement + Aiming, Button Mapping & Sub-Pixel Truncation

- **Bug 3A — Cannot Aim While Moving (UIKit Single-Touch Hijack)**:
  - **Symptom**: Moving with the left virtual analog stick worked, and dragging on the right side to look worked alone, but touching the right side while holding the left stick was completely ignored.
  - **Root Cause**: `UIView.multipleTouchEnabled` defaults to `NO` on iOS. `_controlsContainer` had `userInteractionEnabled = YES` without `multipleTouchEnabled = YES`, so UIKit locked all touch delivery to the first active finger.
  - **Resolution**: Set `multipleTouchEnabled = YES` on `_controlsContainer`, `KZGlassButton`, and `KZDpadClusterView`, and tracked `_leftStickTouch` and `_rightDragTouch` independently by `UITouch*` pointer.
- **Bug 3B — Aim Button Threw Grenades & Grenade Button Did Nothing**:
  - **Symptom**: Pressing **AIM** triggered an empty grenade click (`L1`), while **GREN** (`R2`) had no effect.
  - **Root Cause**: In *Killzone HD*'s native PS3 control layout, **Zoom / Aim Down Sights** is mapped to **`R3` (`0x0004`)**, **Primary Fire** is **`R1` (`0x0800`)**, and **Hand Grenade** is **`L1` (`0x0400`)**.
  - **Resolution**: Remapped **AIM** to `KZ_PAD_R3` and **GREN** to `KZ_PAD_L1`, and forwarded `touchesMoved` deltas from the **FIRE (`R1`)** button into `kz_ios_add_raw_aim` so players can fire and track moving targets with one thumb.
- **Bug 3C — Slow Camera Drag Ignored & Left Stick D-Pad Conflict**:
  - **Symptom**: Gentle finger drags on the right screen failed to turn the camera, and moving the left stick triggered erratic menu/action inputs.
  - **Root Cause**: `kz_ios_add_raw_aim` cast `(int)(dx * sens * 2.2f)` directly to integers, truncating any sub-pixel movement `< 1.0` to zero; meanwhile `cellPad.c` mirrored left stick deflection onto D-Pad digital bits and skipped writing center (`128`) on release.
  - **Resolution**: Added fractional remainder accumulation (`s_rem_x`, `s_rem_y`) in `KZInputBridge.c`, removed D-Pad bit mirroring from the left stick in `cellPad.c`, and ensured `ANALOG_LEFT_X/Y` always resets to `128`.

---

## 4. Aspect Ratio Stretching, Letterboxing & Menu Gaps

- **Bug 4A — ARM64 ABI Mismatch in `metal_vk_stubs.c`**:
  - **Symptom**: `Widescreen On/Off` and `Aspect Ratio` changes behaved erratically or were ignored.
  - **Root Cause**: `rsx_vulkan_output_size` was declared `void` instead of `int` (leaving garbage in ARM64 return register `w0`), and `rsx_vulkan_set_stretch` took `float` (`s0`) instead of `int` (`w0`).
  - **Resolution**: Corrected both C function signatures to match `pcoptions.cpp` and wired `cfg_stretch` into `eng_blit_to_display`.
- **Bug 4B — Vertically Stretched 2D Menus vs. Letterboxed 3D Gameplay**:
  - **Symptom**: Forcing fullscreen fill (`fill = 1`) stretched 2D menus vertically on 4:3/1.43:1 iPad screens, while forcing `16:9` fit (`fill = 0`) left black letterbox bars above and below 3D gameplay.
  - **Resolution**: Used `kz_view_update`'s `cfg_stretch` signal (`view_flat_update`): 2D menus and `Campaign.avi` render in clean `16:9` (`cfg_stretch == 0`) with zero distortion, while 3D gameplay (`cfg_stretch == 1`) expands to fill the device screen (`Auto`, `iPad 1.43:1`, `iPad mini 3:2`, `iPhone 19.5:9`) with proper camera aspect compensation.
- **Bug 4C — Blank Rows in `iOS Settings` Menu**:
  - **Symptom**: Hiding desktop-only rows (`Display Mode`, `V-Sync`, `Reflex`, `FSR Sharpness`, `Temporal`) left blank gaps in the Lua settings list.
  - **Resolution**: Added a sequential `KZPCI` display index in `KZPCR` while preserving original `KZPCW[i]` indices for dependency greying (`KZPCDEP`).

---

## 5. Resolution Resetting, White Screen on Downscale & Anti-Aliasing

- **Bug 5A — Selected Resolution Reverted Every Frame**:
  - **Symptom**: Changing `Resolution` in the menu updated `MetalFX` for one frame before snapping back to `1180x820`.
  - **Root Cause**: Both `KZMetalViewController.viewDidLayoutSubviews` and `rsx_metal_backend.m`'s `present()` overwrote `s_layer.drawableSize` with initial window bounds (`s_win_px_w x s_win_px_h`).
  - **Resolution**: Updated both sites to query `kz_ios_get_display_cfg`, allowing live switching between `1180x820` (1x) and `2360x1640` (2x Retina) while keeping the UIKit view fullscreen.
- **Bug 5B — Solid White Screen at `50%` / `75%` Internal Resolution**:
  - **Symptom**: Lowering `Internal Resolution` below `100%` turned the entire screen pure white.
  - **Root Cause**: The downsample pass reused `eng_present_fs` with a mismatched `PresentP` constant struct layout, passing `gamma = 0.0` (`pow(color, 0.0) == 1.0`).
  - **Resolution**: Added a dedicated, gamma-neutral `eng_scale_fs` shader pipeline (`s_eng_scale_pso`) for downscaling before `MTLFXSpatialScaler`.
- **Bug 5C — Anti-Aliasing Locked to Two Modes**:
  - **Symptom**: Adding `SMAA-Edge` and `CAS-AA` to the menu had no effect because `pcoptions.cpp` validated `s_ini["antialiasing"]` against only `"mlaa"` and `"off"`, and `post_apply()` passed a boolean `!= "off"`.
  - **Resolution**: Updated `ini_read()` validation, `get_aa()`/`set_aa()`, and `post_apply()` to map `Off (0)`, `FXAA (1)`, `SMAA-Edge (2)`, and `CAS-AA (3)` directly to `eng_present_fs`.

---

## 6. CPU vs. GPU Performance Profiling on Apple A16 Bionic

- **Diagnostic Breakdown (`[kz-perf]`)**:
  - Instrumented `rsx_metal_backend.m` to measure frame interval, Metal semaphore wait (`wait=`), command buffer sync stalls (`sync=`), `eng_draw` CPU encoding (`draw=`), and lifted PPU/SPU execution (`other=`).
  - **Findings on iPad 10th Gen (A16 — 2 Performance + 3 Efficiency cores)**:
    - `wait = 0.0 ms`, `sync = 0.0 ms`, `pr = 1.0/f`, `draw = 0.2–0.6 ms` (~380–440 draw calls/frame), GPU frame time `~12–15 ms` (even with `MetalFX Spatial` + `CAS-AA`).
    - `other = 16.5–25.0 ms` (~97% of frame time) was pure CPU execution of lifted PPU/SPU game code during heavy firefights.
- **Optimizations Applied**:
  1. **SPU Thread QoS Demotion (`QOS_CLASS_DEFAULT, -5`)**: Prevented 5 SPU worker threads from preempting the main PPU and RSX/Metal threads (`QOS_CLASS_USER_INTERACTIVE`) on A16's 2 Performance cores, lifting heavy combat frame rates from **37–45 FPS** to **46.6–59.9 FPS**.
  2. **ThinLTO (`-flto=thin`) & `-O3` PPU/Runtime Compilation**: Enabled cross-module LLVM optimization across lifted PPU translation units and `ps3recomp_runtime`.
  3. **TBDR `MTLLoadActionDontCare`**: Eliminated redundant fullscreen render target clears during present blits.
