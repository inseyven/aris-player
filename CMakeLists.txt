# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
cmake_minimum_required(VERSION 3.21)
# the oldest macOS it runs on (Info.plist says it too; Homebrew builds its
# libraries for this one: installer/macos/older-macos.py)
set(CMAKE_OSX_DEPLOYMENT_TARGET 15.0 CACHE STRING "")
project(ARIS VERSION 1.6.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.4 REQUIRED COMPONENTS Core Gui Widgets Qml Quick OpenGL Svg)
find_package(Qt6 QUIET COMPONENTS ShaderTools)

# libmpv: pkg-config on Linux, MPV_DIR (include/, libmpv.dll.a) on Windows
set(MPV_DIR "" CACHE PATH "libmpv development package (Windows)")
add_library(mpv INTERFACE)
if(MPV_DIR)
    target_include_directories(mpv INTERFACE "${MPV_DIR}/include")
    target_link_libraries(mpv INTERFACE "${MPV_DIR}/libmpv.dll.a")
else()
    find_package(PkgConfig REQUIRED)
    # macOS: ARIS's own libmpv (installer/macos/build-mpv.sh: Dolby Vision in
    # the renderer libmpv draws with) before Homebrew's, when it is there
    if(APPLE AND EXISTS "$ENV{HOME}/.aris-mpv/lib/pkgconfig/mpv.pc")
        set(ENV{PKG_CONFIG_PATH} "$ENV{HOME}/.aris-mpv/lib/pkgconfig:$ENV{PKG_CONFIG_PATH}")
        message(STATUS "libmpv: ARIS's own (~/.aris-mpv)")
    endif()
    pkg_check_modules(LIBMPV REQUIRED IMPORTED_TARGET mpv)
    target_link_libraries(mpv INTERFACE PkgConfig::LIBMPV)
endif()

# FFmpeg (thumbnails). Static builds (Windows) need the --static flags.
find_package(PkgConfig REQUIRED)
pkg_check_modules(FFMPEG REQUIRED libavformat libavcodec libswscale libavutil)
add_library(ffmpeg INTERFACE)
target_include_directories(ffmpeg INTERFACE ${FFMPEG_INCLUDE_DIRS})
if(WIN32)
    target_link_libraries(ffmpeg INTERFACE ${FFMPEG_STATIC_LDFLAGS})
else()
    target_link_libraries(ffmpeg INTERFACE ${FFMPEG_LINK_LIBRARIES})
endif()

# libtorrent-rasterbar: pkg-config on Linux, LIBTORRENT_DIR (a static build) on Windows
set(LIBTORRENT_DIR "" CACHE PATH "libtorrent-rasterbar static build (Windows)")
set(LIBTORRENT_BOOST_DIR "" CACHE PATH "Boost headers for libtorrent (Windows)")
set(LIBTORRENT_DEPS_DIR "" CACHE PATH "GnuTLS, nettle and gmp static libraries (Windows)")
add_library(libtorrent INTERFACE)
if(WIN32)
    target_include_directories(libtorrent INTERFACE "${LIBTORRENT_DIR}/include" "${LIBTORRENT_BOOST_DIR}")
    target_link_directories(libtorrent INTERFACE "${LIBTORRENT_DEPS_DIR}/lib")
    target_link_libraries(libtorrent INTERFACE "${LIBTORRENT_DIR}/lib/libtorrent-rasterbar.a"
        gnutls hogweed nettle gmp bcrypt ncrypt crypt32 mswsock ws2_32 iphlpapi)
    # the template code libtorrent shares with Qt (built by a newer GCC) may
    # come from Qt's copy: no assumptions about the registers it keeps
    target_compile_options(libtorrent INTERFACE -fno-ipa-ra)
    target_compile_definitions(libtorrent INTERFACE BOOST_ASIO_ENABLE_CANCELIO BOOST_ASIO_NO_DEPRECATED
        TORRENT_NO_DEPRECATE TORRENT_USE_I2P=0 TORRENT_USE_GNUTLS TORRENT_SSL_PEERS)
else()
    pkg_check_modules(LIBTORRENT REQUIRED IMPORTED_TARGET libtorrent-rasterbar)
    target_link_libraries(libtorrent INTERFACE PkgConfig::LIBTORRENT)
endif()

# GnuTLS (Play on a TV: the Chromecast's TLS): libtorrent's on Windows, pkg-config elsewhere
add_library(castgnutls INTERFACE)
if(WIN32)
    target_include_directories(castgnutls INTERFACE "${LIBTORRENT_DEPS_DIR}/include")
    target_link_libraries(castgnutls INTERFACE libtorrent)
else()
    pkg_check_modules(GNUTLS REQUIRED IMPORTED_TARGET gnutls)
    target_link_libraries(castgnutls INTERFACE PkgConfig::GNUTLS)
endif()
# nettle (MEGA links: their AES): libtorrent's on Windows, pkg-config elsewhere
# (without it, MEGA links are not played)
add_library(arisnettle INTERFACE)
if(WIN32)
    target_link_libraries(arisnettle INTERFACE castgnutls)
    target_compile_definitions(arisnettle INTERFACE ARIS_MEGA)
else()
    pkg_check_modules(NETTLE IMPORTED_TARGET nettle)
    if(NETTLE_FOUND)
        target_link_libraries(arisnettle INTERFACE PkgConfig::NETTLE)
        target_compile_definitions(arisnettle INTERFACE ARIS_MEGA)
    endif()
endif()

# libwebp (decoding only): the add-ons' posters are often WebP, which Qt does
# not read without its image formats module. WEBP_DIR: a static build;
# otherwise pkg-config; without it, those posters stay as their placeholder.
set(WEBP_DIR "" CACHE PATH "libwebp static build (include/, lib/libwebpdecoder.a)")
add_library(webpdecoder INTERFACE)
if(WEBP_DIR)
    target_include_directories(webpdecoder INTERFACE "${WEBP_DIR}/include")
    target_link_libraries(webpdecoder INTERFACE "${WEBP_DIR}/lib/libwebpdecoder.a")
    target_compile_definitions(webpdecoder INTERFACE HAVE_WEBP)
else()
    pkg_check_modules(WEBP QUIET IMPORTED_TARGET libwebpdecoder)
    if(WEBP_FOUND)
        target_link_libraries(webpdecoder INTERFACE PkgConfig::WEBP)
        target_compile_definitions(webpdecoder INTERFACE HAVE_WEBP)
    endif()
endif()

# SDL3 (only its controllers): SDL3_DIR, a static build, on Windows;
# otherwise pkg-config; without it there are no controllers (TV mode still
# works with the keyboard and a remote)
set(SDL3_DIR "" CACHE PATH "SDL3 static build (include/, lib/libSDL3.a)")
add_library(sdlpads INTERFACE)
if(SDL3_DIR)
    target_include_directories(sdlpads INTERFACE "${SDL3_DIR}/include")
    target_link_libraries(sdlpads INTERFACE "${SDL3_DIR}/lib/libSDL3.a")
    target_compile_definitions(sdlpads INTERFACE HAVE_SDL)
    if(WIN32)
        target_link_libraries(sdlpads INTERFACE dinput8 dxguid setupapi winmm imm32 version ole32 oleaut32 uuid cfgmgr32 hid gdi32 user32 shell32 advapi32)
    endif()
else()
    pkg_check_modules(SDL3 QUIET IMPORTED_TARGET sdl3)
    if(SDL3_FOUND)
        target_link_libraries(sdlpads INTERFACE PkgConfig::SDL3)
        target_compile_definitions(sdlpads INTERFACE HAVE_SDL)
    endif()
endif()

qt_add_executable(visiv WIN32
    src/main.cpp
    src/mpvplayer.cpp src/mpvplayer.h
    src/motionruntime.cpp src/motionruntime.h
    src/lens.cpp src/lens.h
    src/settings.cpp src/settings.h
    src/platform.cpp src/platform.h
    src/icons.cpp src/icons.h
    src/videosurface.cpp src/videosurface.h
    src/coverprovider.cpp src/coverprovider.h
    src/mpvvideoitem.cpp src/mpvvideoitem.h
    src/folders.cpp src/folders.h
    src/thumbnailer.cpp src/thumbnailer.h
    src/singleinstance.cpp src/singleinstance.h
    src/associations.cpp src/associations.h
    src/library.cpp src/library.h
    src/tageditor.cpp src/tageditor.h
    src/torrents.cpp src/torrents.h
    src/vpn.cpp src/vpn.h
    src/gamepad.cpp src/gamepad.h
    src/updater.cpp src/updater.h
    src/releasesig.cpp src/releasesig.h
    src/smoothwheel.cpp src/smoothwheel.h
    third_party/monocypher/monocypher.c third_party/monocypher/monocypher-ed25519.c
    src/http.cpp src/http.h
    src/sampleaddon.cpp src/sampleaddon.h
    src/nativeaddons.cpp src/nativeaddons.h
    src/safemode.cpp src/safemode.h
    src/drmplayback.cpp src/drmplayback.h
    src/cast.cpp src/cast.h
    src/hosts.cpp src/hosts.h
    src/pagerenderer.cpp src/pagerenderer.h src/pagerenderer_p.h
    src/addons.cpp src/addons.h
    src/streamcheck.cpp src/streamcheck.h
    src/reader.cpp src/reader.h src/cbz.cpp src/cbz.h
    src/rooms.cpp src/rooms.h
    src/eyeofficon.cpp src/eyeofficon.h
    src/padsymbol.cpp src/padsymbol.h
    src/decodeworker.cpp src/decodeworker.h
    src/mirrorplayer.cpp src/mirrorplayer.h
    src/interfacelanguage.cpp src/interfacelanguage.h
    src/details.cpp src/details.h
    src/subtitles.cpp src/subtitles.h
    src/languages.cpp src/languages.h
    src/crashnote.cpp src/crashnote.h
    src/arismark.cpp src/arismark.h
    src/valley.cpp src/valley.h
    src/trakt.cpp src/trakt.h
    src/notices.cpp src/notices.h
    src/lyrics.cpp src/lyrics.h
    src/secretstore.cpp src/secretstore.h
    src/estrenos.cpp src/estrenos.h
    src/studio.cpp src/studio.h src/studiodemo.cpp
    src/downloads.cpp src/downloads.h
    src/userchoicehash.h
    src/mediasession.h
)
# the system's media controls: Windows' media panel and keys / MPRIS
if(WIN32)
    target_sources(visiv PRIVATE src/mediasession_win.cpp src/glasscompositor.cpp src/glasscompositor.h src/mingw_compat.cpp)
    # protected video: Microsoft's WebView2 SDK header (BSD), its loader DLL
    # beside ARIS.exe, and the player's page (Shaka Player, Apache 2.0)
    target_include_directories(visiv PRIVATE third_party/webview2)
    target_link_libraries(visiv PRIVATE ole32)
    qt_add_resources(visiv drm_player PREFIX /drm BASE assets/drm
        FILES assets/drm/player.html assets/drm/player.js assets/drm/shaka-player.compiled.js)
elseif(APPLE)
    # macOS: an app bundle; the system's media controls to come
    enable_language(OBJCXX)
    find_package(Qt6 REQUIRED COMPONENTS Network)
    target_sources(visiv PRIVATE src/mediasession_mac.mm src/mpvvideoitem_mac.mm src/platform_mac.mm src/platform_mac.h src/codesign_mac.mm src/codesign_mac.h src/vtchain_mac.mm src/vtchain_mac.h src/artcnn_mac.mm src/artcnn_mac.h src/secretstore_mac.mm
        src/pagerenderer_mac.mm src/drmplayback_mac.mm src/mirrorvideo_mac.mm src/mirrorvideo_mac.h)
    set_source_files_properties(src/mpvvideoitem_mac.mm src/platform_mac.mm src/mediasession_mac.mm src/codesign_mac.mm src/vtchain_mac.mm src/artcnn_mac.mm src/pagerenderer_mac.mm src/drmplayback_mac.mm src/mirrorvideo_mac.mm PROPERTIES COMPILE_OPTIONS "-fobjc-arc")
    # ArtCNN on a Mac: its weights (tools/artcnn_weights.py), run by Metal Performance Shaders
    qt_add_resources(visiv artcnn PREFIX /artcnn BASE assets/artcnn FILES assets/artcnn/ArtCNN_C4F16.bin)
    target_link_libraries(visiv PRIVATE Qt6::Network "-framework Metal" "-framework MetalFX" "-framework MetalPerformanceShaders"
        "-framework IOSurface" "-framework OpenGL" "-framework QuartzCore" "-framework AppKit" "-framework MediaPlayer" "-framework IOKit" "-framework Security" "-framework VideoToolbox" "-framework CoreVideo" "-framework CoreMedia" "-framework AVFoundation" "-framework WebKit")
    # the app's icon (a squircle tile, as macOS draws every icon now)
    set(ARIS_ICNS "${CMAKE_CURRENT_BINARY_DIR}/aris.icns")
    add_custom_command(OUTPUT "${ARIS_ICNS}"
        COMMAND iconutil -c icns -o "${ARIS_ICNS}" "${CMAKE_CURRENT_SOURCE_DIR}/assets/macos/aris.iconset"
        DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/assets/macos/aris.iconset/icon_512x512@2x.png")
    target_sources(visiv PRIVATE "${ARIS_ICNS}")
    set_source_files_properties("${ARIS_ICNS}" PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
    # the menu bar (Qt.labs.platform: only here, so the other builds do not link it)
    qt_add_resources(visiv macmenu PREFIX /qt/qml/VISIV BASE qml/macos FILES qml/macos/MacMenuBar.qml)
    set_target_properties(visiv PROPERTIES MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/assets/macos/Info.plist.in")
    set_target_properties(visiv PROPERTIES OUTPUT_NAME ARIS MACOSX_BUNDLE TRUE
        MACOSX_BUNDLE_BUNDLE_NAME ARIS MACOSX_BUNDLE_GUI_IDENTIFIER org.seyven.aris
        MACOSX_BUNDLE_BUNDLE_VERSION "${PROJECT_VERSION}" MACOSX_BUNDLE_SHORT_VERSION_STRING "${PROJECT_VERSION}")
else()
    find_package(Qt6 REQUIRED COMPONENTS Network DBus)
    target_sources(visiv PRIVATE src/mediasession_linux.cpp)
    target_link_libraries(visiv PRIVATE Qt6::Network Qt6::DBus)
    # the desktop blurred behind the windows (KWin): Wayland and X11
    # (Qt6::GuiPrivate: the native handles, a target of Qt6::Gui)
    pkg_check_modules(LINUXBLUR REQUIRED IMPORTED_TARGET wayland-client xcb)
    target_sources(visiv PRIVATE src/linuxblur.cpp src/linuxblur.h src/wayland/kde-blur-protocol.c)
    target_link_libraries(visiv PRIVATE Qt6::GuiPrivate PkgConfig::LINUXBLUR)
endif()

target_compile_definitions(visiv PRIVATE VISIV_VERSION="${PROJECT_VERSION}")
target_link_libraries(visiv PRIVATE webpdecoder sdlpads)
# zlib (the TV guides of ARIS's own add-ons, gzipped): Windows has it with FFmpeg's static flags
if(NOT WIN32)
    find_package(ZLIB REQUIRED)
    target_link_libraries(visiv PRIVATE ZLIB::ZLIB)
endif()

if(WIN32)
    # icon and version information of VISIV.exe
    configure_file(assets/visiv.rc.in "${CMAKE_CURRENT_BINARY_DIR}/visiv.rc" @ONLY)
    target_sources(visiv PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/visiv.rc")
    target_link_libraries(visiv PRIVATE dwmapi dxgi shell32 advapi32 ole32 runtimeobject shcore shlwapi winhttp)
    set_target_properties(visiv PROPERTIES OUTPUT_NAME ARIS)
endif()

file(GLOB QML_FILES RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" qml/*.qml)
set_source_files_properties(qml/Theme.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
set_source_files_properties(qml/TvStyle.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
# place the files at the module root so that the implicit directory import sees the qmldir
foreach(f ${QML_FILES})
    get_filename_component(name "${f}" NAME)
    set_source_files_properties(${f} PROPERTIES QT_RESOURCE_ALIAS "${name}")
endforeach()

qt_add_qml_module(visiv
    URI VISIV
    VERSION 1.0
    RESOURCE_PREFIX /qt/qml
    NO_PLUGIN
    QML_FILES ${QML_FILES}
)
# compiled to bytecode here, not on the user's computer at each start (what Qt
# keeps on disk is not replaced after an update: every start compiled it all
# again). Bytecode only: the C++ ahead-of-time compiler mis-compiles some bindings
set_target_properties(visiv PROPERTIES QT_QMLCACHEGEN_ARGUMENTS "--only-bytecode")

# shaders: compiled at build time when Qt ShaderTools is available,
# otherwise the prebuilt .qsb (made with `qsb --glsl "100 es,120,150" --hlsl 50 --msl 12`)
if(TARGET Qt6::ShaderTools)
    qt_add_shaders(visiv shaders
        PREFIX /qt/qml/VISIV
        FILES shaders/squircle.frag shaders/squircleclip.frag shaders/squirclecorners.frag shaders/eqcurve.frag shaders/arisface.frag shaders/arisshadow.frag shaders/arisglow.frag shaders/scrim.frag shaders/glasspane.frag shaders/ambience.frag shaders/cutout.frag shaders/edgefade.frag
    )
else()
    qt_add_resources(visiv prebuilt_shaders
        PREFIX /qt/qml/VISIV
        FILES shaders/squircle.frag.qsb shaders/squircleclip.frag.qsb shaders/squirclecorners.frag.qsb shaders/eqcurve.frag.qsb shaders/arisface.frag.qsb shaders/arisshadow.frag.qsb shaders/arisglow.frag.qsb shaders/scrim.frag.qsb shaders/glasspane.frag.qsb shaders/ambience.frag.qsb shaders/cutout.frag.qsb shaders/edgefade.frag.qsb
    )
endif()

# (VS mode's test pictures: tools/patterns.py)
qt_add_resources(visiv patterns PREFIX /patterns BASE assets/patterns
    FILES assets/patterns/blacks.mkv assets/patterns/peaks.mkv assets/patterns/ramps.mkv
          assets/patterns/motion.mkv assets/patterns/sdr.mkv)

qt_add_resources(visiv assets
    PREFIX /
    BASE assets
    FILES
        assets/fonts/Geist-Regular.ttf
        assets/fonts/Geist-Medium.ttf
        assets/fonts/Geist-SemiBold.ttf
        assets/fonts/Geist-Bold.ttf
        assets/fonts/Figtree-Regular.ttf
        assets/fonts/Figtree-Medium.ttf
        assets/fonts/Figtree-SemiBold.ttf
        assets/fonts/Figtree-Bold.ttf
        assets/fonts/BricolageGrotesque-Bold.ttf
        assets/fonts/BricolageGrotesque-ExtraBold.ttf
        assets/fonts/Oswald-Medium.ttf
        assets/fonts/Oswald-SemiBold.ttf
        assets/fonts/Oswald-Bold.ttf
        assets/fonts/ComicNeue-Bold.ttf
        assets/fonts/VISIVIcons.ttf
        assets/intro/scene.jpg
        assets/icons/visiv256.png
        assets/icons/visiv128.png
        assets/icons/visiv.svg
        assets/icons/aris256.png
        assets/icons/aris128.png
        assets/icons/aris48.png
        assets/icons/aris.svg
        assets/icons/arismark.svg
        assets/icons/arismark-s.svg
        assets/icons/arislogo.svg
        assets/valley/valley.json
        assets/mpv/aris_pages.lua
        assets/icons/arislogo-mono.svg
        assets/icons/app16.png
        assets/icons/app24.png
        assets/icons/app32.png
        assets/icons/app48.png
        assets/icons/app64.png
        assets/icons/app128.png
        assets/icons/app256.png
        assets/reading/evening.jpg
        assets/reading/glasses.png
        assets/reading/hare.png
        assets/reading/hourglass.png
        assets/reading/lamp.png
        assets/reading/pages-page.png
        assets/reading/pages-spread.png
        assets/reading/pages-strip.png
        assets/reading/rain.jpg
        assets/reading/ribbon.png
        assets/reading/tortoise.png
        assets/reading/tree.jpg
        assets/stickers/pumpkin.png
        assets/stickers/mug.png
        assets/stickers/cat.png
        assets/stickers/popcorn.png
        assets/stickers/ghost.png
        assets/stickers/bat.png
        assets/stickers/candy.png
        assets/stickers/spider.png
        assets/stickers/moon.png
        assets/stickers/hat.png
        assets/stickers/corn.png
        assets/stickers/cobweb.png
        assets/stickers/cobweb-ink.png
        assets/stickers/tree.png
        assets/stickers/bell.png
        assets/stickers/gift.png
        assets/stickers/bauble.png
        assets/stickers/candycane.png
        assets/stickers/stocking.png
        assets/stickers/star.png
        assets/stickers/snowman.png
        assets/stickers/gingerbread.png
        assets/stickers/basket.png
        assets/stickers/chick.png
        assets/stickers/tulip.png
        assets/stickers/egghang.png
        assets/stickers/carrot.png
        assets/stickers/butterfly.png
        assets/stickers/flower.png
        assets/stickers/bunny.png
        assets/stickers/egg.png
        assets/stickers/corner-snow.png
        assets/stickers/corner-snow-ink.png
        assets/stickers/corner-blossom.png
        assets/stickers/corner-blossom-ink.png
        assets/stickers/motif-snow.png
        assets/stickers/motif-ornaments.png
        assets/stickers/motif-blossoms.png
        assets/stickers/motif-eggs.png
        assets/stickers/motif-webs.png
        assets/stickers/motif-spooky.png
        assets/stickers/blank.png
)

# the sample add-on (Free Classics): its list and its pictures
file(GLOB SAMPLE_ADDON RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" assets/sample/*)
qt_add_resources(visiv sample_addon
    PREFIX /
    BASE assets
    FILES ${SAMPLE_ADDON}
)

# ARIS's own add-ons that come with it (a manifest, a script, a picture each)
file(GLOB_RECURSE BUILTIN_ADDONS RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" assets/addons/*)
qt_add_resources(visiv builtin_addons
    PREFIX /
    BASE assets
    FILES ${BUILTIN_ADDONS}
)

# TMDB's logo, beside the words it asks for (one of its approved ones)
qt_add_resources(visiv credits
    PREFIX /
    BASE assets
    FILES assets/brand/tmdb.png
)

# the interface in other languages (Qt Linguist: i18n/*.ts, compiled to .qm)
file(GLOB TRANSLATIONS RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" i18n/*.qm)
target_include_directories(visiv PRIVATE third_party/monocypher)
target_include_directories(visiv PRIVATE third_party/onnxruntime/include)
# the terms of use and the notices of the parts by others (Settings › Advanced)
qt_add_resources(visiv legal
    PREFIX /legal
    BASE .
    FILES LICENSE.txt THIRD-PARTY-NOTICES.txt
)
qt_add_resources(visiv translations
    PREFIX /
    FILES ${TRANSLATIONS}
)

# mpv shaders for Settings › Video › Upscaling and Sharpen (MIT, public domain)
file(GLOB MPV_SHADERS RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" assets/mpv-shaders/*.glsl)
qt_add_resources(visiv mpv_shaders
    PREFIX /
    BASE assets
    FILES ${MPV_SHADERS}
)
# smooth motion at its best (Windows): RIFE's VapourSynth script
qt_add_resources(visiv motion_script
    PREFIX /
    BASE assets
    FILES assets/motion/motion.vpy
)

target_link_libraries(visiv PRIVATE Qt6::Core Qt6::Gui Qt6::Widgets Qt6::Qml Qt6::Quick Qt6::OpenGL Qt6::Svg mpv ffmpeg libtorrent castgnutls arisnettle)

if(QT_FEATURE_static OR NOT BUILD_SHARED_LIBS AND WIN32)
    qt_import_qml_plugins(visiv)
endif()

install(TARGETS visiv RUNTIME DESTINATION . BUNDLE DESTINATION .)
