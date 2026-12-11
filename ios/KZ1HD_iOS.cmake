if(IOS)
    include_directories(SYSTEM "/opt/homebrew/include")
    enable_language(OBJC OBJCXX)
    set(CMAKE_OSX_DEPLOYMENT_TARGET "16.4" CACHE STRING "" FORCE)
    set(CMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED "NO")
    set(CMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED "NO")

    set_target_properties(KZ1HD PROPERTIES
        MACOSX_BUNDLE TRUE
        MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/ios/Info.plist"
        XCODE_ATTRIBUTE_CODE_SIGN_ENTITLEMENTS "${CMAKE_CURRENT_SOURCE_DIR}/ios/KZ1HD.entitlements"
        XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1,2"
    )

    target_sources(KZ1HD PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/ios/src/KZAppDelegate.mm"
        "${CMAKE_CURRENT_SOURCE_DIR}/ios/src/KZMainThreadGuard.mm"
        "${CMAKE_CURRENT_SOURCE_DIR}/ios/src/KZMetalViewController.mm"
        "${CMAKE_CURRENT_SOURCE_DIR}/ios/src/KZMetalLayerBridge.mm"
        "${CMAKE_CURRENT_SOURCE_DIR}/ios/src/KZInputBridge.c"
    )

    target_include_directories(KZ1HD PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/ios/src")
    target_compile_definitions(KZ1HD PRIVATE KZ_IOS=1)
    target_compile_definitions(ps3recomp_runtime PUBLIC KZ_IOS=1)
    set_source_files_properties("${CMAKE_CURRENT_SOURCE_DIR}/main.cpp" PROPERTIES COMPILE_DEFINITIONS "main=kz_desktop_main")

    target_link_libraries(KZ1HD PRIVATE
        "-framework UIKit"
        "-framework Foundation"
        "-framework QuartzCore"
        "-framework Metal"
        "-framework MetalKit"
        "-framework MetalFX"
        "-framework GameController"
        "-framework CoreAudio"
        "-framework AudioToolbox"
        "-framework CoreHaptics"
        "-framework AVFoundation"
        "-framework CoreMedia"
        "-framework CoreVideo"
        "${CMAKE_CURRENT_SOURCE_DIR}/../../work/ios-deps/lib/libavformat.a"
        "${CMAKE_CURRENT_SOURCE_DIR}/../../work/ios-deps/lib/libavcodec.a"
        "${CMAKE_CURRENT_SOURCE_DIR}/../../work/ios-deps/lib/libswscale.a"
        "${CMAKE_CURRENT_SOURCE_DIR}/../../work/ios-deps/lib/libswresample.a"
        "${CMAKE_CURRENT_SOURCE_DIR}/../../work/ios-deps/lib/libavutil.a"
    )
endif()
