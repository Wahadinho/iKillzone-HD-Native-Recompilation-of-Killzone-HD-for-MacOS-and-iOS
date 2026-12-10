# Building & Running iKillZone HD on macOS (Apple Silicon)

This guide covers building and running **iKillZone HD** natively on **macOS (M1 / M2 / M3 / M4)** using **Apple Metal**.

---

## 1. System Requirements

- **Hardware**: Mac with Apple Silicon (`arm64` — M1, M2, M3, or M4) and at least 16 GB RAM recommended.
- **OS**: macOS 13.0 (Ventura) or newer.
- **Disk Space**: ~8 GB free (for the decrypted game archive, extracted AVI videos, and lifted C++ build objects).
- **Tools**: Xcode Command Line Tools (`xcode-select --install`) and [Homebrew](https://brew.sh).

---

## 2. Install Homebrew Dependencies

Install CMake, Ninja, SDL2, FFmpeg, LLVM, and Python:

```bash
xcode-select --install || true
brew install cmake ninja sdl2 ffmpeg llvm python@3.11
```

---

## 3. Clone Repositories

Clone upstream **Project Vekta** alongside this repository:

```bash
git clone https://github.com ~/project-vekta
git clone https://github.com ~/iKillZone-HD
```

---

## 4. Prepare Your Legal Game Files

You need the decrypted files from your own copy of **Killzone HD** (`NPEA00418` EU or `NPUA80856` US):

1. Create `~/project-vekta/Game/` and place:
   - `Game/EBOOT.elf` — Decrypted ELF executable (lifted from `EBOOT.BIN`).
   - `Game/data_ps3.psarc` — Decrypted PSARC archive (`3,416,897,765` bytes for EU `NPEA00418`).
   - `Game/<TITLE_ID>/PARAM.SFO` and `Game/<TITLE_ID>/TROPDIR/` — Game metadata and trophy pack.

### Decrypting a PlayStation Store (`.edat` + `.rap`) Copy via RPCS3

If you own the digital PlayStation Store version (`license type 2`), `data_ps3.psarc.edat` is bound to your `.rap` license file. You can decrypt it using **RPCS3 for macOS**:

1. Install **RPCS3** on macOS and install the PS3 system firmware (`PS3UPDAT.PUP` via **File -> Install Firmware**).
2. Copy your `<TITLE_ID>` game folder into `~/Library/Application Support/rpcs3/dev_hdd0/game/` and your `.rap` license into `~/Library/Application Support/rpcs3/dev_hdd0/home/00000001/exdata/`.
3. Decrypt `data_ps3.psarc.edat` from the terminal:
   ```bash
   /Applications/RPCS3.app/Contents/MacOS/rpcs3 --decrypt "\$HOME/Library/Application Support/rpcs3/dev_hdd0/game/<TITLE_ID>/USRDIR/data_ps3.psarc.edat"
   ```
4. Move the output `data_ps3.psarc.edat.unedat` to `~/project-vekta/Game/data_ps3.psarc`.

---

## 5. Apply macOS Patches & Build

Run the automated setup and build script from this repository:

```bash
cd ~/iKillZone-HD
./scripts/macos/setup_and_build.sh ~/project-vekta
```

What this script performs:
1. Copies `metal_vk_stubs.c` and `simpletext_fallback.h` into `~/project-vekta/port/kz1hd/`.
2. Applies `patches/macos/01-kz1hd-macos-arm64-metal.patch` to enable the Apple Metal RSX backend and ARM64/Darwin runtime fixes.
3. Runs upstream patching, static PPU/SPU lifting, and VFS initialization (`KZ_RSX=metal`).
4. Configures CMake with `-DPS3RECOMP_RSX_METAL=ON -DPS3RECOMP_RSX_VULKAN=OFF` and compiles `KZ1HD` with Ninja.
5. Extracts all `.avi` cutscenes and animated menu backgrounds (`Menu/` and `Movies/`) from `data_ps3.psarc` into `work/vfs/PS3_GAME/USRDIR/` so `cellSail` (FFmpeg) can stream them natively.

---

## 6. Launch the Game

Start the game using the launcher script:

```bash
./scripts/macos/play.sh
```

- Logs are written quietly to `/tmp/kz1hd.log`.
- To recompile after modifying C/C++/Objective-C++ files and launch immediately:
  ```bash
  ./scripts/macos/play.sh --build
  ```
- To skip intro and background movies during fast testing, launch with `KZ_NO_MOVIES=1`.
