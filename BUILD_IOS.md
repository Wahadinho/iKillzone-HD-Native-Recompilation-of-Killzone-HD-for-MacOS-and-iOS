# Building & Running iKillZone HD on iOS & iPadOS

This guide covers cross-compiling **iKillZone HD** on macOS for **iOS and iPadOS (`arm64`)** using **Apple Metal**, **Apple MetalFX Spatial**, static **FFmpeg**, and a native **UIKit Multi-Touch HUD**.

---

## 1. System & Device Requirements

- **Build Host**: Mac with Apple Silicon (`arm64`) running macOS 13.0+ and **Xcode 15/16+** with the iOS SDK (`iphoneos`) installed.
- **Target Device**: iPhone or iPad running **iOS / iPadOS 16.4 or newer** (`arm64` — A14 Bionic, A15, A16, A17 Pro, A18, or M1/M2/M3/M4 iPad).
- **Storage**: ~3.5 GB free on the iOS device for `PS3_GAME` assets (`data_ps3.psarc` + `EBOOT.elf`).
- **Prerequisite**: Complete the macOS setup/lift step in [`BUILD.md`](BUILD.md) first so `~/project-vekta/work/lift/gen` and `~/project-vekta/work/ps3recomp-patched` are generated.

---

## 2. Preparing Your Game Files (PS3 Dump / RPCS3)

Because this repository contains **zero copyrighted game files**, you must dump and decrypt your own legal copy of **Killzone HD** (`NPEA00418` EU or `NPUA80856` US):

1. **Extract & Decrypt via RPCS3 (Recommended)**:
   - Install your PSN `.pkg` + `.rap` license (or Blu-ray disc dump) into **RPCS3** on macOS/PC so RPCS3 decrypts `EBOOT.BIN` and `data_ps3.psarc` cleanly using your `.rap` license.
   - Alternatively, follow the full CLI decryption instructions in [`BUILD.md`](BUILD.md) (`scetool` / `make_npdata` with full PSN license key derivation — **note:** an improperly decrypted `data_psarc.psarc` will leave menu text and `.avi` movies encrypted).
2. **Required Files for iOS**:
   - Decrypted `EBOOT.elf` (converted from decrypted `EBOOT.BIN` via `scetool -d EBOOT.BIN EBOOT.elf`)
   - Decrypted `data_ps3.psarc`
   - Optional (for trophies & title metadata): `PS3_GAME/PARAM.SFO` and `PS3_GAME/TROPDIR/`

---

## 3. Build the iOS App & `.ipa` Package

Run the automated iOS build script from this repository:

```bash
chmod +x scripts/ios/build_ios.sh
./scripts/ios/build_ios.sh ~/project-vekta
```

### What `build_ios.sh` Automates
1. **Static Cross-Compiled Dependencies (`~/project-vekta/work/ios-deps`)**:
   - Builds `libSDL2.a` (`2.30.9`), `libglslang.a`, `libspirv-cross-c.a` (with MSL backend), and static `FFmpeg 7.1` (`libavcodec.a`, `libavformat.a`, `libswscale.a`, `libswresample.a`, `libavutil.a`) for `iphoneos` (`arm64`, minimum iOS `16.4`).
2. **iOS UIKit, Metal & Input Integration (`ios/`)**:
   - Syncs `KZAppDelegate.mm`, `KZMetalViewController.mm`, `KZMetalLayerBridge.mm`, `KZInputBridge.c`, `KZMainThreadGuard.mm`, `KZ1HD_iOS.cmake`, `Info.plist`, and `KZ1HD.entitlements`.
3. **iOS Runtime & Performance Patches**:
   - Applies Apple QoS scheduling (`QOS_CLASS_DEFAULT, -5`) to SPU worker threads (`spu_raw.c`, `spu_workload.c`) so Performance cores stay prioritized for PPU and Metal threads.
   - Applies `cellPad.c` left-stick center/D-Pad isolation fixes, `view_aspect.h` Apple aspect ratios (`iPad 1.43:1`, `iPad mini 3:2`, `iPhone 19.5:9`), and `pcoptions.cpp` raw touch-drag aim + 4-mode Anti-Aliasing (`Off`, `FXAA`, `SMAA-Edge`, `CAS-AA`).
4. **Release Optimization & IPA Packaging**:
   - Compiles with `-O3 -DNDEBUG -flto=thin` (ThinLTO), links `MetalFX.framework`, generates iOS AppIcons from `logo.png`, and packages a lite unsigned `.ipa` (without copyrighted game data) at:
     `~/project-vekta/work/build-ios/iKillzone_HD_lite.ipa`

---

## 4. Sideloading & Copying Game Files to iPad / iPhone

1. **Install `iKillzone_HD_lite.ipa`**:
   - Sideload `~/project-vekta/work/build-ios/iKillzone_HD_lite.ipa` onto your iPhone or iPad using **AltStore**, **SideStore**, **Sideloadly**, or **Xcode Devices & Simulators** (with a free or paid Apple Developer signing certificate).
2. **Transfer Your Dumped Game Files**:
   - On first launch without game files, the app automatically creates `Documents/PS3_GAME/USRDIR/` inside its sandbox and displays an on-screen prompt with the exact destination path.
   - Open the **Files** app on iOS/iPadOS (or Finder File Sharing when connected via USB) and copy your legally dumped files into `iKillZone HD/PS3_GAME/USRDIR/`:
     - `EBOOT.elf` (decrypted ELF)
     - `data_ps3.psarc` (decrypted PSARC archive)
3. **Relaunch**:
   - Force-close and reopen **iKillZone HD**. Diagnostic logs are written to `Documents/kz1hd_ios.log` (automatically filtered to keep log size under ~15 KB).

---

## 5. Touch Controls & Recommended iPad/iPhone Settings

### Multi-Touch HUD & Controls
- **Left Half of Screen**: Floating virtual analog stick for movement. Pushing forward (`ny < -0.78`) for `0.5s` locks **Auto-Sprint (`L3`)** until pulled back.
- **Right Half of Screen**: 1:1 raw touch-drag camera look (`kz_ios_add_raw_aim`) with sub-pixel accumulation.
- **Fire + Aim Simultaneously**: Holding **FIRE (`R1`)** and dragging the same finger continues rotating the camera 1:1 without interrupting gunfire.
- **Dedicated Buttons**: **AIM (`R3` zoom)**, **GREN (`L1`)**, **ALT (`L2`)**, **Cross / Circle / Square / Triangle**, **D-Pad**, **Start**, and **Select**.
- **HUD Customization**: Tap the top HUD edit button to drag any button freely, pinch-to-resize individual buttons, or adjust HUD opacity and touch sensitivity.
- **External Peripherals**: Supports Bluetooth/USB **MFi / DualSense / Xbox** controllers (`GameController.framework`) and **iPadOS Mouse + Keyboard** (`UIApplicationSupportsIndirectInputEvents`).

### Recommended Graphics Settings (`iOS Settings` Menu)
- **Widescreen**: `On`
- **Aspect Ratio**: `Auto (Window)` or `iPad (1.43:1)` / `iPhone (19.5:9)`
- **Resolution**: `1180x820` (best battery & thermal efficiency on A16) or `2360x1640` (full Retina on M-series iPads)
- **Internal Resolution**: `75%` or `100%` (scales internal input buffer before MetalFX Spatial upscaling)
- **Upscaling**: `Apple MetalFX Spatial`
- **Anti-aliasing**: `CAS-AA` or `FXAA`
- **Anisotropic Filtering**: `8x` or `16x`
