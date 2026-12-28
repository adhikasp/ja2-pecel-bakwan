# The native UI toolkit layer (docs/plan/native-modern-game.md, Phase 2): RmlUi on SDL_Renderer, the design system's
# tokens, fonts and icons. RmlUi and, when the system has none, FreeType are downloaded at configure time. RmlUi's own
# CMake project is not used (it installs itself into our packages); its core sources are compiled into a static
# library here.

include(FetchContent)

FetchContent_Declare(rmlui
    URL https://codeload.github.com/mikke89/RmlUi/tar.gz/refs/tags/6.3
    URL_HASH SHA256=d977298bb6147610e5984d5db85ddf284020d655a8713913f6982074f1dbdede
    SOURCE_SUBDIR do-not-add-subdirectory
    DOWNLOAD_EXTRACT_TIMESTAMP TRUE
)
FetchContent_MakeAvailable(rmlui)
set(RMLUI_SOURCE_DIR "${rmlui_SOURCE_DIR}" CACHE INTERNAL "RmlUi sources (the spikes embed its sample fonts)")

# the sources carry the archive's timestamps: refresh them when the pin changes, or everything
# compiled against the previous version (our headers included) stays stale
include(DepRefresh)
dep_refresh(rmlui "6.3" "${rmlui_SOURCE_DIR}/*")

find_package(Freetype QUIET)
if(NOT TARGET Freetype::Freetype)
    message(STATUS "FreeType not found: building it from source for the native UI")
    set(FT_DISABLE_ZLIB ON CACHE BOOL "" FORCE)
    set(FT_DISABLE_BZIP2 ON CACHE BOOL "" FORCE)
    set(FT_DISABLE_PNG ON CACHE BOOL "" FORCE)
    set(FT_DISABLE_HARFBUZZ ON CACHE BOOL "" FORCE)
    set(FT_DISABLE_BROTLI ON CACHE BOOL "" FORCE)
    set(SKIP_INSTALL_ALL ON CACHE BOOL "" FORCE)
    FetchContent_Declare(freetype
        URL https://codeload.github.com/freetype/freetype/tar.gz/refs/tags/VER-2-13-3
        URL_HASH SHA256=BC5C898E4756D373E0D991BAB053036C5EB2AA7C0D5C67E8662DDC6DA40C4103
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE
        EXCLUDE_FROM_ALL
    )
    FetchContent_MakeAvailable(freetype)
    add_library(Freetype::Freetype ALIAS freetype)
endif()

# The UI's Chinese fallback face (Noto Sans SC, SIL OFL 1.1, 17 MB) is too large for the repository: it is downloaded
# once, pinned by commit and hash, into the build's ui/fonts. Without it Chinese text shows missing glyphs; every
# other shipped language is covered by the committed fonts (docs/ui/design-system.md).
set(NOTO_SC_DIR "${CMAKE_BINARY_DIR}/ui/fonts/notosanssc")
set(NOTO_SC_URL "https://raw.githubusercontent.com/google/fonts/a85815a42757630ce188fdad368c2dfc444d4773/ofl/notosanssc")
set(NOTO_SC_SHA256 a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da)
if(NOT EXISTS "${NOTO_SC_DIR}/NotoSansSC[wght].ttf")
    # Not EXPECTED_HASH: with it a failed download is a fatal error and the build cannot go on without the font.
    foreach(noto_try RANGE 1 3)
        file(DOWNLOAD "${NOTO_SC_URL}/NotoSansSC%5Bwght%5D.ttf" "${NOTO_SC_DIR}/NotoSansSC.part" STATUS noto_status)
        list(GET noto_status 0 noto_code)
        set(noto_hash "")
        if(noto_code EQUAL 0)
            file(SHA256 "${NOTO_SC_DIR}/NotoSansSC.part" noto_hash)
        endif()
        if(noto_hash STREQUAL NOTO_SC_SHA256)
            break()
        endif()
        execute_process(COMMAND "${CMAKE_COMMAND}" -E sleep 3)
    endforeach()
    if(noto_hash STREQUAL NOTO_SC_SHA256)
        file(RENAME "${NOTO_SC_DIR}/NotoSansSC.part" "${NOTO_SC_DIR}/NotoSansSC[wght].ttf")
        file(DOWNLOAD "${NOTO_SC_URL}/OFL.txt" "${NOTO_SC_DIR}/OFL.txt")
    else()
        message(WARNING "Could not download Noto Sans SC (Chinese UI fallback): ${noto_status}")
        file(REMOVE "${NOTO_SC_DIR}/NotoSansSC.part")
    endif()
endif()

file(GLOB RMLUI_CORE_SOURCES
    "${rmlui_SOURCE_DIR}/Source/Core/*.cpp"
    "${rmlui_SOURCE_DIR}/Source/Core/Elements/*.cpp"
    "${rmlui_SOURCE_DIR}/Source/Core/Layout/*.cpp"
    "${rmlui_SOURCE_DIR}/Source/Core/FontEngineDefault/*.cpp")
add_library(ja2-rmlui STATIC ${RMLUI_CORE_SOURCES})
target_include_directories(ja2-rmlui SYSTEM PUBLIC "${rmlui_SOURCE_DIR}/Include")
target_compile_definitions(ja2-rmlui PUBLIC RMLUI_STATIC_LIB PRIVATE RMLUI_FONT_ENGINE_FREETYPE RMLUI_VERSION="6.3")
target_compile_features(ja2-rmlui PUBLIC cxx_std_17)
target_link_libraries(ja2-rmlui PRIVATE Freetype::Freetype)
if(NOT MSVC)
    # robin_hood.h tests SIZE_MAX against UINT64_MAX without including <cstdint> (breaks with MinGW)
    target_compile_options(ja2-rmlui PRIVATE -w -include cstdint)
endif()
set_target_properties(ja2-rmlui PROPERTIES UNITY_BUILD OFF)

# Render interface, clock, tokens, fonts, icons: shared by the game, the spikes and the unit tests.
add_library(ja2-nativeui-core STATIC
    UiCore.cc
    UiGpu.cc
    IconRaster.cc)
target_include_directories(ja2-nativeui-core PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}")
# PUBLIC: consumers (the spikes, the unit tests) inherit C++23 from here.
# The other declaration is the global CMAKE_CXX_STANDARD in the root CMakeLists.txt;
# both must move together (#292). The cxx_std_17 on ja2-rmlui above stays lower on
# purpose - a higher requirement satisfies a lower one.
target_compile_features(ja2-nativeui-core PUBLIC cxx_std_23)
target_link_libraries(ja2-nativeui-core PUBLIC SDL3::SDL3-shared ja2-rmlui)
set_target_properties(ja2-nativeui-core PROPERTIES UNITY_BUILD OFF)
if(NOT MSVC)
    target_compile_options(ja2-nativeui-core PRIVATE -include cstdint)
endif()
