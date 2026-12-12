#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
UPSTREAM="${1:-$HOME/project-vekta}"
IOS_BUILD="$UPSTREAM/work/build-ios"
IOS_DEPS="$UPSTREAM/work/ios-deps"

if [ ! -d "$UPSTREAM/work/lift/gen" ]; then
    echo "Error: Run the macOS setup/lift first so $UPSTREAM/work/lift/gen exists."
    exit 1
fi

echo "==> Syncing iOS UIKit, Metal & Touch sources into $UPSTREAM/port/kz1hd/ios..."
mkdir -p "$UPSTREAM/port/kz1hd/ios"
rsync -aL --exclude '.DS_Store' "$ROOT/ios/" "$UPSTREAM/port/kz1hd/ios/"
cp -f "$ROOT/port/kz1hd/metal_vk_stubs.c" "$UPSTREAM/port/kz1hd/metal_vk_stubs.c"

if ! grep -q "KZ1HD_iOS.cmake" "$UPSTREAM/port/kz1hd/CMakeLists.txt"; then
    echo 'include("${CMAKE_CURRENT_SOURCE_DIR}/ios/KZ1HD_iOS.cmake")' >> "$UPSTREAM/port/kz1hd/CMakeLists.txt"
fi

if [ ! -f "$IOS_DEPS/lib/libSDL2.a" ]; then
    echo "==> Building SDL2 static library for iOS (arm64)..."
    mkdir -p "$IOS_DEPS/src"
    if [ ! -d "$IOS_DEPS/src/SDL" ]; then
        gh repo clone libsdl-org/SDL "$IOS_DEPS/src/SDL" -- --depth 1 --branch release-2.30.9
    fi

# Apply iOS/Apple SPU QoS patch (keeps P-cores free for PPU/main thread)
python3 - "$UPSTREAM/work/ps3recomp-patched" << 'SPU_QOS_EOF'
import os, sys
base = sys.argv[1]
raw = os.path.join(base, "runtime/spu/spu_raw.c")
if os.path.isfile(raw):
    t = open(raw).read()
    if "QOS_CLASS_DEFAULT, -5" not in t and "        pthread_attr_init(&a);" in t:
        open(raw, "w").write(t.replace("        pthread_attr_init(&a);", "        pthread_attr_init(&a);\n#ifdef __APPLE__\n        pthread_attr_set_qos_class_np(&a, QOS_CLASS_DEFAULT, -5);\n#endif", 1))
        print("==> Patched spu_raw.c (Apple SPU QoS)")
wl = os.path.join(base, "runtime/spu/spu_workload.c")
if os.path.isfile(wl):
    t = open(wl).read()
    if "QOS_CLASS_DEFAULT, -5" not in t and "    int prc = EINVAL;" in t:
        t = t.replace("    int prc = EINVAL;", "    int prc = EINVAL;\n#ifdef __APPLE__\n    pthread_attr_set_qos_class_np(&attr, QOS_CLASS_DEFAULT, -5);\n#endif", 1)
        t = t.replace("        prc = pthread_create(&th, NULL, spu_async_thread, j);", "#ifdef __APPLE__\n        { pthread_attr_t qa; pthread_attr_init(&qa); pthread_attr_set_qos_class_np(&qa, QOS_CLASS_DEFAULT, -5); prc = pthread_create(&th, &qa, spu_async_thread, j); pthread_attr_destroy(&qa); }\n#else\n        prc = pthread_create(&th, NULL, spu_async_thread, j);\n#endif", 1)
        open(wl, "w").write(t)
        print("==> Patched spu_workload.c (Apple SPU QoS)")
SPU_QOS_EOF

# Apply iOS cellPad.c fix (remove D-Pad mirror spam + left stick center 128)
python3 - "$UPSTREAM/work/ps3recomp-patched" << 'CELLPAD_EOF'
import os, sys
cp = os.path.join(sys.argv[1], "libs/input/cellPad.c")
if os.path.isfile(cp):
    t = open(cp).read()
    changed = False
    old_dpad = """        if (tp.ly < 64)  d1 |= 0x10;
        if (tp.ly > 192) d1 |= 0x40;
        if (tp.lx < 64)  d1 |= 0x80;
        if (tp.lx > 192) d1 |= 0x20;
"""
    if old_dpad in t:
        t = t.replace(old_dpad, "", 1); changed = True
    old_axes = """            if (tp.lx != 128) data->button[CELL_PAD_BTN_OFFSET_ANALOG_LEFT_X]  = tp.lx;
            if (tp.ly != 128) data->button[CELL_PAD_BTN_OFFSET_ANALOG_LEFT_Y]  = tp.ly;"""
    new_axes = """            data->button[CELL_PAD_BTN_OFFSET_ANALOG_LEFT_X]  = tp.lx;
            data->button[CELL_PAD_BTN_OFFSET_ANALOG_LEFT_Y]  = tp.ly;"""
    if old_axes in t:
        t = t.replace(old_axes, new_axes, 1); changed = True
    if changed:
        open(cp, "w").write(t)
        print("==> Patched cellPad.c")
CELLPAD_EOF

# Apply iOS cellAudio.c QoS boost (prevents audio crackling under heavy CPU load)
python3 - "$UPSTREAM/work/ps3recomp-patched" << 'CELLAUDIO_EOF'
import os, sys
ca = os.path.join(sys.argv[1], "libs/audio/cellAudio.c")
if os.path.isfile(ca):
    t = open(ca).read()
    old = 'static void* audio_mix_thread_func(void* arg)\n{\n    (void)arg;\n    printf("[cellAudio] Mixing thread started\\n");'
    new = 'static void* audio_mix_thread_func(void* arg)\n{\n    (void)arg;\n#ifdef __APPLE__\n    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);\n#endif\n    printf("[cellAudio] Mixing thread started\\n");'
    if "QOS_CLASS_USER_INTERACTIVE" not in t and old in t:
        open(ca, "w").write(t.replace(old, new, 1))
        print("==> Patched cellAudio.c (Apple audio QoS)")
CELLAUDIO_EOF

    cmake -S "$IOS_DEPS/src/SDL" -B "$IOS_DEPS/build-sdl" -G Ninja \
        -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=16.4 \
        -DCMAKE_INSTALL_PREFIX="$IOS_DEPS" -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST=OFF
    ninja -C "$IOS_DEPS/build-sdl" install
fi

if [ ! -f "$IOS_DEPS/lib/libglslang.a" ]; then
    echo "==> Building glslang static library for iOS (arm64)..."
    mkdir -p "$IOS_DEPS/src"
    if [ ! -d "$IOS_DEPS/src/glslang" ]; then
        gh repo clone KhronosGroup/glslang "$IOS_DEPS/src/glslang" -- --depth 1
    fi
    cmake -S "$IOS_DEPS/src/glslang" -B "$IOS_DEPS/build-glslang" -G Ninja \
        -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=16.4 \
        -DCMAKE_INSTALL_PREFIX="$IOS_DEPS" -DBUILD_SHARED_LIBS=OFF \
        -DENABLE_GLSLANG_BINARIES=OFF -DENABLE_SPVREMAPPER=OFF -DENABLE_OPT=OFF -DENABLE_CTEST=OFF
    ninja -C "$IOS_DEPS/build-glslang" install
fi

if [ ! -f "$IOS_DEPS/lib/libspirv-cross-c.a" ]; then
    echo "==> Building spirv-cross static library for iOS (arm64)..."
    mkdir -p "$IOS_DEPS/src"
    if [ ! -d "$IOS_DEPS/src/SPIRV-Cross" ]; then
        gh repo clone KhronosGroup/SPIRV-Cross "$IOS_DEPS/src/SPIRV-Cross" -- --depth 1
    fi
    cmake -S "$IOS_DEPS/src/SPIRV-Cross" -B "$IOS_DEPS/build-spvc" -G Ninja \
        -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=16.4 \
        -DCMAKE_INSTALL_PREFIX="$IOS_DEPS" -DSPIRV_CROSS_SHARED=OFF -DSPIRV_CROSS_STATIC=ON \
        -DSPIRV_CROSS_CLI=OFF -DSPIRV_CROSS_ENABLE_TESTS=OFF -DSPIRV_CROSS_ENABLE_MSL=ON -DSPIRV_CROSS_ENABLE_C_API=ON
    ninja -C "$IOS_DEPS/build-spvc" install
fi

if [ ! -f "$IOS_DEPS/lib/libavformat.a" ]; then
    echo "==> Building static FFmpeg libraries for iOS (arm64)..."
    mkdir -p "$IOS_DEPS/src" "$IOS_DEPS/build-ffmpeg"
    if [ ! -d "$IOS_DEPS/src/FFmpeg" ]; then
        gh repo clone FFmpeg/FFmpeg "$IOS_DEPS/src/FFmpeg" -- --depth 1 --branch release/7.1
    fi
    IOS_SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
    (
        cd "$IOS_DEPS/build-ffmpeg"
        "$IOS_DEPS/src/FFmpeg/configure" --prefix="$IOS_DEPS" --enable-cross-compile --target-os=darwin --arch=arm64 \
            --cc="xcrun -sdk iphoneos clang" --cxx="xcrun -sdk iphoneos clang++" --sysroot="$IOS_SDK" \
            --extra-cflags="-arch arm64 -miphoneos-version-min=16.4" --extra-ldflags="-arch arm64 -miphoneos-version-min=16.4" \
            --enable-static --disable-shared --disable-programs --disable-doc --disable-asm \
            --disable-avdevice --disable-postproc --disable-avfilter --disable-network --disable-autodetect --enable-zlib
        make -j"$(sysctl -n hw.ncpu)" && make install
    )
fi

echo "==> Applying iOS runtime, Aspect Ratio & Input patches..."
python3 - "$UPSTREAM" << 'IOS_PATCH_EOF'
import os, sys

up = sys.argv[1]
ps3r = os.path.join(up, "work/ps3recomp-patched")

# 1. Apple SPU QoS patch (keeps P-cores free for main PPU & RSX/Metal threads)
raw = os.path.join(ps3r, "runtime/spu/spu_raw.c")
if os.path.isfile(raw):
    s = open(raw).read()
    if "QOS_CLASS_DEFAULT, -5" not in s:
        if "<pthread/qos.h>" not in s:
            s = "#ifdef __APPLE__\n#include <pthread/qos.h>\n#endif\n" + s
        s = s.replace("        pthread_attr_init(&a);", "        pthread_attr_init(&a);\n#ifdef __APPLE__\n        pthread_attr_set_qos_class_np(&a, QOS_CLASS_DEFAULT, -5);\n#endif", 1)
        open(raw, "w").write(s)

wl = os.path.join(ps3r, "runtime/spu/spu_workload.c")
if os.path.isfile(wl):
    s = open(wl).read()
    if "QOS_CLASS_DEFAULT, -5" not in s:
        if "<pthread/qos.h>" not in s:
            s = "#ifdef __APPLE__\n#include <pthread/qos.h>\n#endif\n" + s
        s = s.replace("    int prc = EINVAL;", "    int prc = EINVAL;\n#ifdef __APPLE__\n    pthread_attr_set_qos_class_np(&attr, QOS_CLASS_DEFAULT, -5);\n#endif", 1)
        s = s.replace("        prc = pthread_create(&th, NULL, spu_async_thread, j);", "#ifdef __APPLE__\n        { pthread_attr_t qa; pthread_attr_init(&qa); pthread_attr_set_qos_class_np(&qa, QOS_CLASS_DEFAULT, -5); prc = pthread_create(&th, &qa, spu_async_thread, j); pthread_attr_destroy(&qa); }\n#else\n        prc = pthread_create(&th, NULL, spu_async_thread, j);\n#endif", 1)
        open(wl, "w").write(s)

# 2. cellPad.c: remove D-Pad mirror spam from left stick & always restore 128 center
cp = os.path.join(ps3r, "libs/input/cellPad.c")
if os.path.isfile(cp):
    s = open(cp).read()
    old_dpad = "        if (tp.ly < 64)  d1 |= 0x10;\n        if (tp.ly > 192) d1 |= 0x40;\n        if (tp.lx < 64)  d1 |= 0x80;\n        if (tp.lx > 192) d1 |= 0x20;\n"
    if old_dpad in s:
        s = s.replace(old_dpad, "", 1)
    s = s.replace("            if (tp.lx != 128) data->button[CELL_PAD_BTN_OFFSET_ANALOG_LEFT_X]  = tp.lx;\n            if (tp.ly != 128) data->button[CELL_PAD_BTN_OFFSET_ANALOG_LEFT_Y]  = tp.ly;",
                  "            data->button[CELL_PAD_BTN_OFFSET_ANALOG_LEFT_X]  = tp.lx;\n            data->button[CELL_PAD_BTN_OFFSET_ANALOG_LEFT_Y]  = tp.ly;", 1)
    open(cp, "w").write(s)

# 3. view_aspect.h: add iPad (1.43:1), iPad mini (3:2), iPhone (19.5:9)
va = os.path.join(up, "port/kz1hd/view_aspect.h")
if os.path.isfile(va):
    s = open(va).read()
    if '"ipad"' not in s:
        s = s.replace('"auto", "4:3", "16:10", "16:9", "21:9", "32:9"', '"auto", "4:3", "ipad", "ipad_mini", "16:10", "16:9", "iphone", "21:9", "32:9"')
        s = s.replace("#define VIEW_ASPECTS 6", "#define VIEW_ASPECTS 9").replace("VIEW_ASPECTS = 6", "VIEW_ASPECTS = 9")
        s = s.replace('if (strcmp(s, "4:3") == 0) return 4.0f / 3.0f;',
                      'if (strcmp(s, "4:3") == 0) return 4.0f / 3.0f;\n    if (strcmp(s, "ipad") == 0) return 2360.0f / 1640.0f;\n    if (strcmp(s, "ipad_mini") == 0) return 2266.0f / 1488.0f;\n    if (strcmp(s, "iphone") == 0) return 19.5f / 9.0f;')
        open(va, "w").write(s)

# 4. pcoptions.cpp: raw touch-drag aim & 4 AA modes validation
pcopt = os.path.join(up, "port/kz1hd/pcoptions.cpp")
if os.path.isfile(pcopt):
    s = open(pcopt).read()
    if "kz_ios_consume_raw_aim" not in s:
        s = s.replace("void pad_mouse_take(int* dx, int* dy);", "void pad_mouse_take(int* dx, int* dy);\nvoid kz_ios_consume_raw_aim(int* out_dx, int* out_dy);")
        s = s.replace("pad_mouse_take(&dx, &dy);", "pad_mouse_take(&dx, &dy);\n#ifdef KZ_IOS\n    { int idx = 0, idy = 0; kz_ios_consume_raw_aim(&idx, &idy); dx += idx; dy += idy; }\n#endif")
    s = s.replace('if (s_ini["antialiasing"] != "off" && s_ini["antialiasing"] != "mlaa") { s_ini["antialiasing"] = "mlaa"; changed = true; }',
                  'if (s_ini["antialiasing"] != "off" && s_ini["antialiasing"] != "mlaa" && s_ini["antialiasing"] != "fxaa" && s_ini["antialiasing"] != "smaa" && s_ini["antialiasing"] != "cas") { s_ini["antialiasing"] = "fxaa"; changed = true; }')
    open(pcopt, "w").write(s)
IOS_PATCH_EOF


echo "==> Applying iOS MetalFX, AA, Glow & Settings patches..."
if [ -f "$ROOT/patches/ios/01-kz1hd-ios-metal-backend.patch" ] && ! grep -q "kz_ios_run_metalfx" "$UPSTREAM/work/ps3recomp-patched/libs/video/rsx_metal_backend.m"; then
    patch --batch -p0 -i "$ROOT/patches/ios/01-kz1hd-ios-metal-backend.patch" "$UPSTREAM/work/ps3recomp-patched/libs/video/rsx_metal_backend.m" || true
fi
if [ -s "$ROOT/patches/ios/02-kz1hd-ios-options-aspect.patch" ] && ! grep -q "SMAA-Edge" "$UPSTREAM/port/kz1hd/pcoptions.cpp"; then
    (cd "$UPSTREAM" && patch --batch -p1 -i "$ROOT/patches/ios/02-kz1hd-ios-options-aspect.patch") || true
fi

echo "==> Configuring CMake for iOS (arm64 + Apple Metal + MetalFX + ThinLTO)..."
cmake -S "$UPSTREAM/port/kz1hd" -B "$IOS_BUILD" -G Ninja \
    -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=16.4 -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_FIND_ROOT_PATH="$IOS_DEPS" -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH \
    -DCMAKE_PREFIX_PATH="$IOS_DEPS" -DSDL2_DIR="$IOS_DEPS/lib/cmake/SDL2" -DSDL2_INCLUDE_DIRS="$IOS_DEPS/include/SDL2" -DSDL2_LIBRARIES="$IOS_DEPS/lib/libSDL2.a" \
    -Dglslang_DIR="$IOS_DEPS/lib/cmake/glslang" -DSPVC_INC_DIR="$IOS_DEPS/include/spirv_cross" -DPKG_CONFIG_EXECUTABLE=/usr/bin/false -DSPVC_LIB="$IOS_DEPS/lib/libspirv-cross-c.a" \
    -DPS3RECOMP_DIR="$UPSTREAM/work/ps3recomp-patched" -DRECOMP_DIR="$UPSTREAM/work/lift/gen" -DSPU_DIR="$UPSTREAM/work/lift/spu" \
    -DKZ_EDITION=EU -DKZ_FFMPEG_INCLUDE_DIR="$IOS_DEPS/include" -DPS3RECOMP_RSX_METAL=ON -DPS3RECOMP_RSX_VULKAN=OFF -DKZ_MARCH="" -DKZ_FSR3=OFF \
    -DKZ_PPU_OPT="-O3" -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON \
    -DCMAKE_C_FLAGS_RELEASE="-O3 -DNDEBUG -flto=thin -fno-math-errno -fno-trapping-math -fomit-frame-pointer" \
    -DCMAKE_CXX_FLAGS_RELEASE="-O3 -DNDEBUG -flto=thin -fno-math-errno -fno-trapping-math -fomit-frame-pointer" \
    -DCMAKE_EXE_LINKER_FLAGS_RELEASE="-flto=thin"

echo "==> Compiling KZ1HD.app for iOS..."
ninja -C "$IOS_BUILD"

APP_DIR="$IOS_BUILD/KZ1HD.app"
if [ -f "$UPSTREAM/logo.png" ] && [ -d "$APP_DIR" ]; then
    echo "==> Generating iOS AppIcons from $UPSTREAM/logo.png..."
    sips -z 120 120 "$UPSTREAM/logo.png" --out "$APP_DIR/AppIcon60x60@2x.png" >/dev/null
    sips -z 180 180 "$UPSTREAM/logo.png" --out "$APP_DIR/AppIcon60x60@3x.png" >/dev/null
    sips -z 152 152 "$UPSTREAM/logo.png" --out "$APP_DIR/AppIcon76x76@2x~ipad.png" >/dev/null
    sips -z 167 167 "$UPSTREAM/logo.png" --out "$APP_DIR/AppIcon83.5x83.5@2x~ipad.png" >/dev/null
    sips -z 1024 1024 "$UPSTREAM/logo.png" --out "$APP_DIR/AppIcon1024x1024.png" >/dev/null
fi

GAME_DIR="${2:-}"
IPA_NAME="iKillzone_HD_lite.ipa"
if [ -n "$GAME_DIR" ] && [ -d "$GAME_DIR" ]; then
    echo "==> Embedding user PS3_GAME assets into local app bundle..."
    rsync -aL "$GAME_DIR/" "$APP_DIR/PS3_GAME/"
    IPA_NAME="iKillzone_HD_full.ipa"
fi

echo "==> Packaging $IPA_NAME..."
rm -rf "$IOS_BUILD/Payload" "$IOS_BUILD/$IPA_NAME"
mkdir -p "$IOS_BUILD/Payload"
cp -R "$APP_DIR" "$IOS_BUILD/Payload/"
(cd "$IOS_BUILD" && zip -qry "$IPA_NAME" Payload)
echo "==> Success! Output IPA: $IOS_BUILD/$IPA_NAME"
