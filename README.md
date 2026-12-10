# iKillZone HD — Native Recompilation of Killzone HD for macOS & iOS

**iKillZone HD** is an unofficial native static recompilation port of **Killzone HD** (PS3 — `NPEA00418` EU / `NPUA80856` US) targeting **Apple Silicon (ARM64)** on **macOS** and **iOS / iPadOS**, rendered natively via **Apple Metal**.

This project is not an emulator and not a ground-up rewrite: the original PowerPC (PPU) and Synergistic Processing Unit (SPU) machine code from *Killzone HD* is statically lifted into C++ ahead of time and compiled into a native ARM64 Mach-O binary backed by Apple Metal, SDL2, and FFmpeg.

> **Bring Your Own Game — Legal Notice:** This repository contains **zero copyrighted game assets, binaries, firmware, cryptographic keys, or decryption tools**. You must provide your own legally dumped copy of *Killzone HD*.

---

## Platform Status

| Platform | Architecture | Graphics Backend | Audio & Video | Status |
| :--- | :--- | :--- | :--- | :--- |
| **macOS** (M1 / M2 / M3 / M4) | `arm64` (Native) | **Apple Metal** (`PS3RECOMP_RSX_METAL`) | CoreAudio (SDL2) + FFmpeg AVI | **Working Baseline** (Gameplay, HUD/Menus, Audio, Cutscenes) |
| **iOS / iPadOS** | `arm64` (Native) | **Apple Metal** (`CAMetalLayer`) | CoreAudio (SDL2) + FFmpeg AVI | **Planned / Next Phase** |

---

## Architecture Overview

1. **Static Binary Lifting (`ps3recomp`)**:
   - The decrypted PS3 `EBOOT.elf` (PowerPC64 big-endian) and embedded SPU ELF modules are translated ahead of time into portable C++ functions.
   - Big-endian guest memory accesses are mapped onto a flat virtual address space (`vm_base`) on ARM64 little-endian hardware using hardware byte-swap intrinsics.
2. **Apple Metal RSX Backend**:
   - Replaces the upstream Vulkan/D3D12 command replay layer with a native **Objective-C++ / Metal** RSX backend (`-DPS3RECOMP_RSX_METAL=ON`), translating PS3 GCM command buffers, vertex/fragment shaders, and render targets directly into `MTLRenderCommandEncoder` passes.
   - Unneeded Vulkan symbol references from the upstream frontend are satisfied cleanly via `metal_vk_stubs.c`.
3. **Darwin / Apple Silicon Runtime Layer**:
   - Adapts virtual memory reservations, 16 KB Apple Silicon page alignment, CPU feature detection (`cpu_check.c`), and Mach/POSIX crash handlers (`crash_report.c`) for macOS.
4. **Media, Audio & Input**:
   - **Video (`cellSail`)**: Dynamically loads Homebrew FFmpeg libraries (`libavcodec`, `libavformat`, `libswscale`, `libswresample`) via `ffmpeg_dyn.h` to decode MPEG-4 Part 2 / MP3 `.avi` intro movies, cutscenes, and animated menu backgrounds.
   - **Audio (`cellAudio`)**: Mixes 8-channel 48 kHz PCM output through SDL2 / CoreAudio.
   - **Input (`cellPad` / `cellKb` / `cellMouse`)**: Supports DualSense, Xbox Series X|S, and standard SDL2 gamepads alongside direct keyboard and mouse input.

---

## Documentation

- **[`BUILD.md`](BUILD.md)** — Complete step-by-step guide for macOS dependencies, game file preparation, building from source, and running.
- **[`MACOS_PATCHES.md`](MACOS_PATCHES.md)** — Detailed breakdown of every patch and source modification made for Apple Silicon and Metal.
- **[`MACOS_POST_MORTEM.md`](MACOS_POST_MORTEM.md)** — Engineering post-mortem documenting the bugs encountered during porting and how each was diagnosed and fixed.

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

- **How AI was used**: AI coding assistants were used collaboratively during the macOS Apple Silicon porting process to diagnose ARM64/Darwin runtime issues, adapt CMake and C/C++/Objective-C++ compatibility layers for Apple Metal, troubleshoot PSARC/VFS asset loading, and draft technical documentation.
- **Human review & verification**: Every patch, build script, and runtime configuration was manually executed, tested, and verified on real Apple Silicon hardware (MacBook Air M3) by the repository maintainer (**Wahadinho**).
