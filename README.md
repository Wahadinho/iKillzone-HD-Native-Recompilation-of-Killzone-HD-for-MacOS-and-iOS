# iKillZone HD — Native Recompilation of Killzone HD for macOS & iOS

**iKillZone HD** is an unofficial native static recompilation port of **Killzone HD** (PS3 — `NPEA00418` EU / `NPUA80856` US) targeting **Apple Silicon (ARM64)** on **macOS** and **iOS / iPadOS**, rendered natively via **Apple Metal**.

This project is not an emulator and not a ground-up rewrite: the original PowerPC (PPU) and Synergistic Processing Unit (SPU) machine code from *Killzone HD* is statically lifted into C++ ahead of time and compiled into a native ARM64 Mach-O binary backed by Apple Metal, MetalFX, SDL2, and FFmpeg.

> **Bring Your Own Game — Legal Notice:** This repository contains **zero copyrighted game assets, binaries, firmware, cryptographic keys, or decryption tools**. You must provide your own legally dumped copy of *Killzone HD*.
>
> <p align="center">
  <a href="https://ko-fi.com/wahadinho">
    <img src="https://img.shields.io/badge/Support%20on-Ko--fi-FF5E5B?style=for-the-badge&logo=ko-fi&logoColor=white" alt="Support on Ko-fi" />
  </a>
</p>



---

## Platform Status

| Platform | Architecture | Graphics & Upscaling | Audio, Video & Input | Status |
| :--- | :--- | :--- | :--- | :--- |
| **macOS** (M1 / M2 / M3 / M4) | `arm64` (Native) | **Apple Metal** (`PS3RECOMP_RSX_METAL`) | CoreAudio (SDL2) + FFmpeg AVI + Gamepad/KB+M | **Working** (Gameplay, HUD/Menus, Audio, Cutscenes) |
| **iOS / iPadOS** (16.4+) | `arm64` (Native) | **Apple Metal** (`CAMetalLayer`) + **MetalFX Spatial** | CoreAudio (SDL2) + Static FFmpeg + Multi-Touch HUD / Controllers | **Working** (~47–60 FPS on A16 iPad, MetalFX, FXAA/SMAA/CAS-AA) |

---

## Architecture Overview

1. **Static Binary Lifting (`ps3recomp`)**:
   - The decrypted PS3 `EBOOT.elf` (PowerPC64 big-endian) and embedded SPU ELF modules are translated ahead of time into portable C++ functions compiled with `-O3` and ThinLTO (`-flto=thin`).
   - Big-endian guest memory accesses are mapped onto a flat virtual address space (`vm_base`) on ARM64 little-endian hardware using hardware byte-swap intrinsics.
2. **Apple Metal & MetalFX RSX Backend**:
   - Replaces the upstream Vulkan/D3D12 command replay layer with a native **Objective-C / Metal** RSX backend (`-DPS3RECOMP_RSX_METAL=ON`), translating PS3 GCM command buffers, vertex/fragment shaders, and render targets directly into `MTLRenderCommandEncoder` passes.
   - On **iOS / iPadOS**, integrates **`MetalFX.framework` (`MTLFXSpatialScaler`)**, multi-mode post-processing AA (**FXAA**, **SMAA-Edge**, **CAS-AA**), **GPU Bloom/Glow**, **Anisotropic Filtering (`2x`–`16x`)**, and aspect-aware 2D/3D viewport fitting (`Auto`, `iPad 1.43:1`, `iPad mini 3:2`, `iPhone 19.5:9`).
3. **Darwin / Apple Silicon Runtime Layer**:
   - Adapts virtual memory reservations, 16 KB Apple Silicon page alignment, CPU feature detection (`cpu_check.c`), Mach/POSIX crash handlers (`crash_report.c`), and Apple Silicon Performance/Efficiency core QoS scheduling (`QOS_CLASS_USER_INTERACTIVE` for PPU/Metal vs. `QOS_CLASS_DEFAULT` for SPU workers).
4. **Media, Audio & Multi-Touch / Controller Input**:
   - **Video (`cellSail`)**: Uses FFmpeg (`libavcodec`, `libavformat`, `libswscale`, `libswresample`) to decode MPEG-4 Part 2 / MP3 `.avi` intro movies, cutscenes, and animated menu backgrounds.
   - **Audio (`cellAudio`)**: Mixes 8-channel 48 kHz PCM output through SDL2 / CoreAudio.
   - **Input (`cellPad` / `cellKb` / `cellMouse`)**: Supports DualSense, Xbox, and MFi controllers, iPadOS mouse & keyboard (`UIApplicationSupportsIndirectInputEvents`), and a customizable **UIKit Multi-Touch FPS HUD** with floating analog movement, auto-sprint (`L3`), 1:1 sub-pixel touch-drag aiming, and simultaneous fire-and-aim.

---

## Documentation

### macOS
- **[`BUILD.md`](BUILD.md)** — Complete step-by-step guide for macOS dependencies, game file preparation, building from source, and running.
- **[`MACOS_PATCHES.md`](MACOS_PATCHES.md)** — Detailed breakdown of every patch and source modification made for macOS Apple Silicon and Metal.
- **[`MACOS_POST_MORTEM.md`](MACOS_POST_MORTEM.md)** — Engineering post-mortem documenting the bugs encountered during the macOS port and how each was fixed.

### iOS & iPadOS
- **[`BUILD_IOS.md`](BUILD_IOS.md)** — Complete guide for cross-compiling static iOS libraries, building `iKillzone_HD_lite.ipa`, sideloading, and configuring touch/graphics settings.
- **[`IOS_PATCHES.md`](IOS_PATCHES.md)** — Detailed catalog of UIKit lifecycle, `CAMetalLayer`, `MetalFX Spatial`, multi-touch input bridge, and SPU QoS patches.
- **[`IOS_POST_MORTEM.md`](IOS_POST_MORTEM.md)** — Engineering post-mortem covering multi-touch UIKit conflicts, aspect ratio fitting, MetalFX gamma fixes, and A16 CPU/GPU profiling.

---

## Why Is There No Prebuilt Launcher, `.dmg`, or `.ipa`?

Unlike an emulator (such as RPCS3) that loads and interprets/JIT-compiles a game executable at runtime, **static recompilation translates the game's original PowerPC (`EBOOT.elf`) and SPU machine code directly into C++ (`work/lift/gen`) and compiles it into the native `KZ1HD` binary itself**.

- **Copyright & Legal Compliance**: Because the compiled macOS `.app` and iOS `.ipa` binaries contain statically translated game code derived from *Killzone HD*, distributing prebuilt executables or launchers would infringe copyright and cannot be hosted in this repository.
- **iOS Platform Restrictions (`W^X` / No JIT)**: Standard iOS/iPadOS apps are prohibited from dynamically generating executable machine code on-device, meaning the ahead-of-time C++ lifting and ARM64 compilation must be performed on your Mac using your own legally dumped copy of the game.

---

## Credits & Acknowledgments

This port stands directly on the shoulders of the upstream static recompilation community:

- **[Gustavo Morinaga](https://github.com)** — Creator of **[Project Vekta](https://github.com)**, the upstream *Killzone HD* static recompilation port, RSX shader/graphics translation layer, `cellSail` FFmpeg adapter, and build tooling.
- **[ps3recomp](https://github.com)** — The underlying PlayStation 3 static recompiler, PPU/SPU lifters, HLE system modules, and Apple Metal RSX backend foundation.
- **[Project Helghast & Project Pyrrhus](https://github.com)** — Pioneering PS3 *Killzone* static recompilation research and runtime architecture patterns referenced upstream.
- **Guerrilla Games & Sony Interactive Entertainment** — Original creators of *Killzone* (2004) and *Killzone HD* (2012).

---

## Licence & Disclaimer

All original porting scripts, macOS/iOS patches, and documentation in this repository are released under the **MIT License** (matching upstream Project Vekta). No copyrighted game code, data, or Sony SDK material is included or distributed.

*Killzone* and *Killzone HD* are registered trademarks of Sony Interactive Entertainment Europe. This is an independent, non-commercial fan preservation and research project.

---

## AI Usage Declaration

In the spirit of transparency (following upstream Project Vekta's `docs/AI.md` policy):

- **How AI was used**: AI coding assistants were used collaboratively during the macOS and iOS/iPadOS Apple Silicon porting process to diagnose ARM64/Darwin runtime issues, build the UIKit multi-touch HUD and `MetalFX Spatial` integration, profile A16 CPU/GPU frame times, and draft technical documentation.
- **Human review & verification**: Every patch, build script, and runtime configuration was manually executed, tested, and verified on real Apple Silicon hardware (**MacBook Air M3** and **iPad 10th Gen A16**) by the repository maintainer (**Wahadinho**).
