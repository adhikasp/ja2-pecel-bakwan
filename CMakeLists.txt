# \file CMakeLists.txt

cmake_minimum_required (VERSION 3.18.1)
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")

## Enable generation of compile_commands.json for better IDE integration
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

## Some macros

macro(add_custom_templated_target NAME)
    configure_file(
            "${CMAKE_CURRENT_SOURCE_DIR}/cmake/target-${NAME}.cmake.in"
            "${CMAKE_CURRENT_BINARY_DIR}/cmake/target-${NAME}.cmake"
            IMMEDIATE @ONLY)

    add_custom_target(${NAME}
            COMMAND ${CMAKE_COMMAND} -P ${CMAKE_CURRENT_BINARY_DIR}/cmake/target-${NAME}.cmake)
endmacro()

## Project Setup

# compiler caching
find_program(SCCACHE_PROGRAM "sccache")
set(USE_SCCACHE ON CACHE BOOL "Set to OFF to not cache compiler outputs")
if(SCCACHE_PROGRAM AND USE_SCCACHE)
    message(STATUS "Using sccache found at ${SCCACHE_PROGRAM} for caching build results")
    set(CMAKE_C_COMPILER_LAUNCHER "${SCCACHE_PROGRAM}" CACHE STRING "" FORCE)
    set(CMAKE_CXX_COMPILER_LAUNCHER "${SCCACHE_PROGRAM}" CACHE STRING "" FORCE)
endif()

project(ja2-pecel-bakwan)
set(JA2_BINARY "ja2")

# C++23 (#292). The standard is declared in two shapes on purpose, and both are
# load-bearing:
#
#   * CMAKE_CXX_STANDARD here is the tree-wide default every target that does not
#     set its own inherits, AND cmake/external-project-cache.cmake.in forwards it
#     to the external projects (RmlUi, string_theory, ...) so they build at the
#     same standard as the game.
#   * the per-target `cxx_std_23` in src/CMakeLists.txt, src/nativeui and src/spike
#     turns the requirement into a *public compile feature* of those targets, so
#     anything linking them (the spikes, the unit tests, a future tool) inherits it
#     and CMake fails at configure time on a compiler that cannot do C++23.
#
# Move both together. Changing only the global leaves the libraries advertising an
# older requirement to their consumers; changing only the targets leaves the
# external projects on the old standard; deleting one as "duplication" silently
# downgrades something. Keep them in step.
#
# Do NOT raise the PUBLIC cxx_std_17 on ja2-rmlui (src/nativeui/CMakeLists.txt):
# a lower requirement is satisfied by this higher one, and raising it would change
# that vendored target's contract for no reason.
set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# linker: lld links the monolithic ja2 binary (450+ objects, debug info) several times faster
# than the default GNU ld. Only used when the toolchain actually ships it, so nothing changes on
# machines without lld (set -DUSE_LLD=OFF to keep GNU ld).
option(USE_LLD "Link with lld when the toolchain provides it" ON)
if(USE_LLD AND CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    find_program(LLD_PROGRAM "ld.lld")
    if(LLD_PROGRAM)
        message(STATUS "Linking with lld found at ${LLD_PROGRAM}")
        add_link_options("-fuse-ld=lld")
    endif()
endif()

## Semantic Versioning
# @see https://semver.org/
#
# The version must be set to:
#  * "0.<next minor>.0-dev" in the master branch
#  * "0.<minor>.<patch>" in release tags
#  * "0.<minor>.<next patch>-dev" in the "0.<minor>.x" branches
#
# TODO when releasing 1.0.0 we must decide what is a breaking change.
#      The master branch version will be "<major>.<next minor>.0-dev" before a
#      breaking change and "<next major>.0.0-dev" with a breaking change.

file(READ "version" BASE_SEMVER_VERSION)
# Trim leading and trailing whitespace / newlines
string(STRIP "${BASE_SEMVER_VERSION}" BASE_SEMVER_VERSION)

include(semver-functions)
semver_set(ja2-pecel-bakwan_VERSION "${BASE_SEMVER_VERSION}-git")
if (VERSION_TAG)
    semver_set_prerelease(ja2-pecel-bakwan_VERSION_PRERELEASE "-${VERSION_TAG}")
endif()
find_package(Git)
if (GIT_FOUND)
    execute_process(
        COMMAND "${GIT_EXECUTABLE}" rev-parse --short HEAD
        WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
        RESULT_VARIABLE failed
        OUTPUT_VARIABLE hash
        OUTPUT_STRIP_TRAILING_WHITESPACE
    )
    if (NOT failed)
        list(APPEND ja2-pecel-bakwan_VERSION_BUILDMETADATA "${hash}")
    endif()
endif()
semver_rebuild(ja2-pecel-bakwan_VERSION)
message(STATUS "ja2-pecel-bakwan version: ${ja2-pecel-bakwan_VERSION}")

## Meta Information
set(CONTACT "JA2 Pecel Bakwan Team <no-email@users.noreply.github.com>")
set(DESCRIPTION "An improved, cross-platform, stable Jagged Alliance 2 runtime.")

## Options
# Default CMAKE_BUILD_TYPE to RelWithDebInfo
if (NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE "RelWithDebInfo" CACHE STRING "Choose the type of build, options are: Debug RelWithDebInfo." FORCE)
endif()
set(VERSION_TAG "" CACHE STRING "Build date for nightly versioning")
set(EXTRA_DATA_DIR "" CACHE STRING "Directory for externalized data")
set(INSTALL_LIB_DIR lib CACHE PATH "Installation directory for libraries")
set(LOCAL_SDL_LIB "" CACHE STRING "Use local SDL library from this directory")
# @see CARGO_BUILD_TARGET in dependencies/lib-pecel-bakwan/CMakeLists.txt
option(BUILD_SDL_LIB "Build SDL from source" OFF)
option(LOCAL_GTEST_LIB "Build with local gtest lib" ON)
option(LOCAL_SMACKER_LIB "Build with local smacker lib" ON)
# @see LOCAL_STRING_THEORY_LIB in dependencies/lib-string_theory/CMakeLists.txt
option(WITH_UNITTESTS "Build with unittests" ON)
option(WITH_EDITOR_SLF "Include the latest free editor.slf" OFF)
option(WITH_RUST_BINARIES "Include rust binaries in build" ON)
# The native UI of docs/plan/native-modern-game.md (RmlUi + FreeType are fetched at configure time), and the Phase 0
# spikes built on it
if(ANDROID)
    option(WITH_NATIVE_UI "Build the native UI runtime (RmlUi); without it every screen uses its legacy UI" OFF)
    option(WITH_NATIVE_SPIKES "Build the native-UI / render spikes (ja2-spike, ja2.debug(\"uispike_*\"))" OFF)
else()
    option(WITH_NATIVE_UI "Build the native UI runtime (RmlUi); without it every screen uses its legacy UI" ON)
    option(WITH_NATIVE_SPIKES "Build the native-UI / render spikes (ja2-spike, ja2.debug(\"uispike_*\"))" ON)
endif()
set(JA2_GFX_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../pecel-bakwan-gfx" CACHE PATH "Checkout of the art repository (docs/ui/classic-look.md)")
if(WITH_NATIVE_SPIKES AND NOT WITH_NATIVE_UI)
    message(FATAL_ERROR "WITH_NATIVE_SPIKES needs WITH_NATIVE_UI")
endif()
# @see LOCAL_LUA_LIB in dependencies/lib-lua/CMakeLists.txt
# @see LOCAL_SOL_LIB in dependencies/lib-sol2/CMakeLists.txt
# @see LOCAL_MINIAUDIO_LIB in dependencies/lib-miniaudio/CMakeLists.txt
set(WITH_CUSTOM_LOCALE "" CACHE STRING "Set a custom locale at the start, leave empty to disable")
# Options specific to building C++ files can be found in the list file for
# the src directory.

if(MSVC)
    # set the source and execution charset
    add_compile_options(/utf-8 /bigobj)
    # suppress the min and max macro definitions
    # enable M_PI and other math constants from <cmath>
    add_compile_definitions(NOMINMAX _USE_MATH_DEFINES)

	foreach(_var
		CMAKE_CXX_FLAGS_DEBUG
		CMAKE_CXX_FLAGS_RELEASE
		CMAKE_CXX_FLAGS_MINSIZEREL
		CMAKE_CXX_FLAGS_RELWITHDEBINFO
		CMAKE_C_FLAGS_DEBUG
		CMAKE_C_FLAGS_RELEASE
		CMAKE_C_FLAGS_MINSIZEREL
		CMAKE_C_FLAGS_RELWITHDEBINFO
	)
        # force /Z7 instead of /ZI to include debug information in obj file
        string(REGEX REPLACE "/Zi|/ZI" "/Z7" _value ${${_var}})
		if(NOT ${${_var}} STREQUAL ${_value})
			set_property(CACHE "${_var}" PROPERTY VALUE "${_value}")
        endif()
	endforeach()
	set_property(DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR} PROPERTY VS_STARTUP_PROJECT "ja2")
endif()

if(NOT MSVC)
	# RelWithDebInfo defaults to `-O2 -g`. Measured on this tree, full DWARF costs
	# ~30% of compile time and inflates objects ~75% (the sol2/Lua binding TUs are
	# the worst: one is 31MB), and it is what makes ja2.exe hundreds of MB, which
	# every link then writes. Nothing in the e2e or unit-test loop reads full
	# symbols. `-g1` keeps line tables, so stack traces still report file:line.
	# Use -DCMAKE_BUILD_TYPE=Debug when you need to step through the debugger.
	foreach(_var
		CMAKE_CXX_FLAGS_RELWITHDEBINFO
		CMAKE_C_FLAGS_RELWITHDEBINFO
	)
		string(REGEX REPLACE "(^|[ \t])-g($|[ \t])" "\\1-g1\\2" _value "${${_var}}")
		if(NOT "${${_var}}" STREQUAL "${_value}")
			set_property(CACHE "${_var}" PROPERTY VALUE "${_value}")
		endif()
	endforeach()
endif()

## Build

# The main target
if(ANDROID)
    add_library(${JA2_BINARY} SHARED)
else()
    add_executable(${JA2_BINARY})
endif()

if(NOT "${WITH_CUSTOM_LOCALE}" STREQUAL "")
    add_definitions("-DWITH_CUSTOM_LOCALE=\"${WITH_CUSTOM_LOCALE}\"")
endif()

set(BUILD_SHARED_LIBS OFF CACHE BOOL "")

set(GAME_VERSION "v${ja2-pecel-bakwan_VERSION}")

message(STATUS "Setting directory for libraries to: ${INSTALL_LIB_DIR}")
add_definitions(-DINSTALL_LIB_DIR="${INSTALL_LIB_DIR}")

if(BUILD_SDL_LIB)
    message(STATUS "Building SDL from source")
    add_subdirectory("dependencies/lib-sdl3")
elseif(NOT (LOCAL_SDL_LIB STREQUAL ""))
    message(STATUS "Using local SDL from " "${CMAKE_CURRENT_SOURCE_DIR}/${LOCAL_SDL_LIB}")
    # SDL3Config.cmake needs SDL_CPU_* to determine the library subdirectory for MSVC.
    if(CMAKE_SIZEOF_VOID_P EQUAL 8)
        set(SDL_CPU_X64 ON CACHE BOOL "" FORCE)
    elseif(CMAKE_SIZEOF_VOID_P EQUAL 4)
        set(SDL_CPU_X86 ON CACHE BOOL "" FORCE)
    endif()
    include("${CMAKE_CURRENT_SOURCE_DIR}/${LOCAL_SDL_LIB}")
else()
    find_package(SDL3 REQUIRED CONFIG REQUIRED COMPONENTS SDL3-shared)
endif()
function(print_sdl3_info)
    get_target_property(SDL3_LIBRARIES SDL3::SDL3-shared IMPORTED_LOCATION)
    get_target_property(SDL3_INCLUDES SDL3::Headers INTERFACE_INCLUDE_DIRECTORIES)
    message(STATUS "SDL3 Libraries: ${SDL3_LIBRARIES}; SDL3 Include Dir: ${SDL3_INCLUDES}")
endfunction()
print_sdl3_info()


# Dependencies must be processed first so the src directory can reliably use them.
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/dependencies/lib-magic_enum")
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/dependencies/lib-lua")
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/dependencies/lib-sol2")
if(LOCAL_SMACKER_LIB)
    add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/dependencies/lib-smacker")
else()
    find_package(Smacker REQUIRED)
endif()
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/dependencies/lib-pecel-bakwan")
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/dependencies/lib-string_theory")
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/dependencies/lib-miniaudio")


if(WITH_NATIVE_UI)
    message(STATUS "Building the native UI runtime")
    add_subdirectory(src/nativeui)
    target_link_libraries(${JA2_BINARY} PRIVATE ja2-nativeui-core)
    target_compile_definitions(${JA2_BINARY} PRIVATE WITH_NATIVE_UI)
endif()

# Prepare compilation of our own C++ source files.
add_subdirectory(src)

if(WITH_NATIVE_SPIKES)
    message(STATUS "Building the Phase 0 native spikes")
    add_subdirectory(src/spike)
    target_link_libraries(${JA2_BINARY} PRIVATE ja2-spike-lib)
    target_compile_definitions(${JA2_BINARY} PRIVATE WITH_NATIVE_SPIKES)
    if(WITH_UNITTESTS)
        target_sources(${JA2_BINARY} PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src/spike/Spike_unittest.cc")
    endif()
endif()

if (WITH_UNITTESTS)
    message(STATUS "Compiling with unittests" )

    if (NOT LOCAL_GTEST_LIB)
        find_package(GTest REQUIRED)
    else()
        message(STATUS "Compiling with local GTest libraries from ${CMAKE_CURRENT_SOURCE_DIR}/dependencies/lib-gtest")
        add_subdirectory("dependencies/lib-gtest")
    endif()
    message(STATUS "GTest Libraries: ${GTEST_LIBRARIES}")

    target_include_directories(ja2 PRIVATE ${GTEST_INCLUDE_DIRS})
    target_compile_definitions(ja2 PRIVATE WITH_UNITTESTS)
endif()

target_link_libraries(${JA2_BINARY} PRIVATE
    SDL3::SDL3-shared
    ${GTEST_LIBRARIES}
    smacker
    ${PECEL_BAKWAN_LIBRARIES}
    string_theory-internal
    lua
)
if (MINGW)
    target_link_libraries(${JA2_BINARY} PRIVATE ntdll)
endif()
if (WIN32)
    # automation server (-serve) sockets
    target_link_libraries(${JA2_BINARY} PRIVATE ws2_32)
endif()
if (ANDROID)
    target_link_libraries(${JA2_BINARY} PRIVATE android log)
endif()

add_dependencies(${JA2_BINARY} pecel_bakwan)
set_property(SOURCE ${CMAKE_SOURCE_DIR}/src/game/GameVersion.cc APPEND PROPERTY COMPILE_DEFINITIONS "GAME_VERSION=v${ja2-pecel-bakwan_VERSION}")


## Copy assets only when their content differs: these commands run after every relink (and
## ja2-ui-assets on every build), where an unconditional copy_directory rewrites every file
## (~10s of I/O per relink on Windows). copy_directory_if_different needs CMake >= 3.26, older
## CMake keeps the previous behaviour.
if(CMAKE_VERSION VERSION_GREATER_EQUAL 3.26)
    set(JA2_COPY_ASSETS_COMMAND -E copy_directory_if_different)
else()
    set(JA2_COPY_ASSETS_COMMAND -E copy_directory)
endif()

macro(copy_assets_dir_to_ja2_binary_after_build DIR)
    add_custom_command(TARGET ${JA2_BINARY} POST_BUILD
            COMMAND ${CMAKE_COMMAND} ${JA2_COPY_ASSETS_COMMAND}
            ${CMAKE_CURRENT_SOURCE_DIR}/assets/${DIR} "$<TARGET_FILE_DIR:${JA2_BINARY}>/${DIR}")
endmacro()

copy_assets_dir_to_ja2_binary_after_build("externalized")
copy_assets_dir_to_ja2_binary_after_build("unittests")
copy_assets_dir_to_ja2_binary_after_build("mods")
if(WITH_NATIVE_UI)
    # The native UI: design system (tokens, components, icons, fonts), screens, overlays, strings, gallery and mocks
    # (read at runtime, editable without a rebuild), copied on every build (not only when the binary relinks), so
    # RML/RCSS/SVG edits reach the build dir
    add_custom_target(ja2-ui-assets ALL
        COMMAND ${CMAKE_COMMAND} ${JA2_COPY_ASSETS_COMMAND} "${CMAKE_CURRENT_SOURCE_DIR}/assets/ui" "${CMAKE_CURRENT_BINARY_DIR}/ui")
    # The rendered art kit (docs/ui/classic-look.md) lives in its own repository, so no picture enters this one's
    # history. Without it the UI draws code-made stand-ins.
    if(EXISTS "${JA2_GFX_DIR}/kit")
        add_custom_command(TARGET ja2-ui-assets POST_BUILD
            COMMAND ${CMAKE_COMMAND} ${JA2_COPY_ASSETS_COMMAND} "${JA2_GFX_DIR}/kit" "${CMAKE_CURRENT_BINARY_DIR}/ui/kit"
            # The art has its own licence (CC BY-SA 4.0), which has to travel with it into the packages
            COMMAND ${CMAKE_COMMAND} -E copy_if_different "${JA2_GFX_DIR}/LICENSE" "${CMAKE_CURRENT_BINARY_DIR}/ui/kit/LICENSE")
    else()
        message(STATUS "No art kit at ${JA2_GFX_DIR}/kit: the native UI uses its code-made stand-ins")
    endif()
    add_dependencies(${JA2_BINARY} ja2-ui-assets)
endif()

## A *relative* EXTRA_DATA_DIR describes an installed layout, because the game resolves it against
## its own binary's directory (get_assets_dir in rust/pecel_bakwan/src/pecel_bakwan.rs). The
## AppImage's "../share/ja2" is therefore AppDir/usr/share/ja2 as seen from AppDir/usr/bin/ja2, and
## .ci/ci-build.sh configures the Linux build with exactly that value. In a build tree the binary
## sits in the build directory, so the same string names a directory one level *above* it, which
## nothing creates: the lookup then falls back to the relative string itself, VFS init aborts with
## "No such file or directory" and nothing on that build can boot (#302 — the e2e suite's first run
## on Linux CI). Create the path the binary will look for and point it at the build tree's own
## assets (the externalized/, mods/ and ui/ copied next to the binary just above), which is the
## same directory an empty EXTRA_DATA_DIR resolves to; a build configured the way the packager
## configures it is then runnable where it was built. Absolute values (COMPILATION.md's
## /usr/local/share/ja2) already resolve to themselves and are not ours to create. Windows is
## left out: its install rules put the assets next to the binary (see below), so it never needs a
## relative EXTRA_DATA_DIR, and creating a symlink there needs a privilege the build cannot assume.
if(NOT WIN32 AND NOT "${EXTRA_DATA_DIR}" STREQUAL "" AND NOT IS_ABSOLUTE "${EXTRA_DATA_DIR}")
    set(_ja2_extra_data_dir "${CMAKE_CURRENT_BINARY_DIR}/${EXTRA_DATA_DIR}")
    # Re-configure, or a build directory that moved, leaves the link behind: drop it so the link
    # below is re-created rather than clashing with what is already there.
    if(IS_SYMLINK "${_ja2_extra_data_dir}")
        file(REMOVE "${_ja2_extra_data_dir}")
    endif()
    if(NOT EXISTS "${_ja2_extra_data_dir}")
        get_filename_component(_ja2_extra_data_dir_parent "${_ja2_extra_data_dir}" DIRECTORY)
        file(MAKE_DIRECTORY "${_ja2_extra_data_dir_parent}")
        file(CREATE_LINK "${CMAKE_CURRENT_BINARY_DIR}" "${_ja2_extra_data_dir}" SYMBOLIC)
        message(STATUS "Linking EXTRA_DATA_DIR ${EXTRA_DATA_DIR} -> ${CMAKE_CURRENT_BINARY_DIR}")
    endif()
    unset(_ja2_extra_data_dir)
    unset(_ja2_extra_data_dir_parent)
endif()

if(WITH_EDITOR_SLF)
    set(EDITORSLF_FILE "${CMAKE_CURRENT_BINARY_DIR}/externalized/editor.slf")
    find_package(EditorSlf REQUIRED)
    add_custom_templated_target(download-editor-slf)
    add_dependencies(${JA2_BINARY} download-editor-slf)
endif()

if (MSVC)
    add_custom_command(TARGET ${JA2_BINARY} POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy
            $<TARGET_FILE:SDL3::SDL3-shared> "$<TARGET_FILE_DIR:${JA2_BINARY}>")
endif()
if (APPLE AND NOT (LOCAL_SDL_LIB STREQUAL ""))
    add_custom_command(TARGET ${JA2_BINARY}
            POST_BUILD COMMAND
            ${CMAKE_INSTALL_NAME_TOOL} -add_rpath "@executable_path"
            "$<TARGET_FILE:${JA2_BINARY}>")
endif()

## Auxiliary targets

add_custom_target(run-${JA2_BINARY}
    COMMAND "$<TARGET_FILE:${JA2_BINARY}>"
    WORKING_DIRECTORY "$<TARGET_FILE_DIR:${JA2_BINARY}>"
    DEPENDS "${JA2_BINARY}"
)

add_custom_target(run-${JA2_BINARY}-editor
    COMMAND "$<TARGET_FILE:${JA2_BINARY}>" -editor
    WORKING_DIRECTORY "$<TARGET_FILE_DIR:${JA2_BINARY}>"
    DEPENDS "${JA2_BINARY}"
)

add_custom_target(run-${JA2_BINARY}-unittests
    COMMAND "$<TARGET_FILE:${JA2_BINARY}>" -unittests
    WORKING_DIRECTORY "$<TARGET_FILE_DIR:${JA2_BINARY}>"
    DEPENDS "${JA2_BINARY}"
)

# --- SDL_GPU shaders (tools/shaders/build.sh) ---
# src/sgp/shaders/*.{comp,vert,frag} are compiled for every backend (SPIR-V, DXBC, MSL) into the committed
# headers world_raster.comp.h and quad.h, so building the game itself needs no shader tools. This target is how
# an edit to a shader gets into those headers:
#
#     python tools/dev.py build --target shaders
#
# It is not part of ALL, and it does nothing when the tools are missing (then the committed headers are what
# builds use). The DXBC half needs Windows and its d3dcompiler_47.dll, so the target is only wired where the
# whole of build.sh can run.
find_program(GLSLANG_VALIDATOR NAMES glslangValidator)
find_program(SPIRV_CROSS NAMES spirv-cross)
if (WIN32 AND GLSLANG_VALIDATOR AND SPIRV_CROSS)
    add_custom_target(shaders
        COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/tools/shaders/build.sh"
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
        COMMENT "Compiling the SDL_GPU shaders into src/sgp/shaders/*.h (tools/shaders/build.sh)")
else()
    add_custom_target(shaders
        COMMAND ${CMAKE_COMMAND} -E echo
            "glslangValidator/spirv-cross (and Windows' d3dcompiler for DXBC) are not all available: \
the committed src/sgp/shaders/*.h are used as they are")
endif()

# --- E2E tests: the real game, headless, driven by Lua scripts ---
# They need the original game data (game_dir in your ja2.json) and Python 3
# (tools/ja2ctl.py gives every run a fresh, throwaway home directory).
if (WITH_UNITTESTS)
    enable_testing()
    add_test(
        NAME unittests
        COMMAND "$<TARGET_FILE:${JA2_BINARY}>" -unittests
        WORKING_DIRECTORY "$<TARGET_FILE_DIR:${JA2_BINARY}>"
    )

    # The golden-image resolution tests need Pillow and numpy, which `uv sync`
    # installs into .venv/ from pyproject.toml/uv.lock. Prefer that interpreter
    # over a system one; a system Python with `pip install Pillow numpy` works too.
    set(JA2_VENV_PYTHON "${CMAKE_CURRENT_SOURCE_DIR}/.venv/bin/python")
    if (WIN32)
        set(JA2_VENV_PYTHON "${CMAKE_CURRENT_SOURCE_DIR}/.venv/Scripts/python.exe")
    endif()
    if (EXISTS "${JA2_VENV_PYTHON}")
        set(Python3_EXECUTABLE "${JA2_VENV_PYTHON}")
    endif()
    find_package(Python3 COMPONENTS Interpreter)

    if (Python3_Interpreter_FOUND)
        # Warn at configure time: the resolution matrix is long, and finding out
        # about a missing dependency an hour in is unhelpful.
        execute_process(COMMAND "${Python3_EXECUTABLE}" -c "import PIL, numpy"
            RESULT_VARIABLE _ja2_pillow_numpy)
        if (_ja2_pillow_numpy)
            message(WARNING "Python at ${Python3_EXECUTABLE} has no Pillow/numpy, which the golden-image "
                "resolution tests need: run `uv sync` in ${CMAKE_CURRENT_SOURCE_DIR} and re-run cmake")
        endif()
    endif()

    # Phase 0 spikes. "spike" tests need no game data and run in CI; "spike-gamedata" ones drive the real game.
    if (WITH_NATIVE_SPIKES)
        add_test(NAME spike_unittests
            COMMAND "$<TARGET_FILE:${JA2_BINARY}>" -unittests
            WORKING_DIRECTORY "$<TARGET_FILE_DIR:${JA2_BINARY}>")
        # the game's CLI parser does not take gtest flags; gtest reads the filter from the environment too
        set_tests_properties(spike_unittests PROPERTIES ENVIRONMENT "GTEST_FILTER=UiSpike.*:WorldSpike.*")
        add_test(NAME spike_ui_selftest
            COMMAND "$<TARGET_FILE:ja2-spike>" selftest "${CMAKE_CURRENT_BINARY_DIR}/spike-out")
        add_test(NAME spike_renderpath
            COMMAND "$<TARGET_FILE:ja2-spike>" renderpath --quick --no-gpu)
        set_tests_properties(spike_unittests spike_ui_selftest spike_renderpath PROPERTIES LABELS spike)
        file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/spike-out")
        if (Python3_Interpreter_FOUND)
            add_test(NAME spike_asset_tools
                COMMAND "${Python3_EXECUTABLE}" -m unittest discover -s "${CMAKE_CURRENT_SOURCE_DIR}/tools/assets/tests")
            set_tests_properties(spike_asset_tools PROPERTIES LABELS spike)
            foreach(n ui_spike world_spike asset_usage_tour style_demo gallery)
                add_test(NAME spike_${n}
                    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tools/ja2ctl.py" run "${CMAKE_CURRENT_SOURCE_DIR}/tests/spike/${n}.lua" --isolated
                        --res 1920x1080 --timeout 600 --out "${CMAKE_CURRENT_BINARY_DIR}/spike-out/${n}")
                set_tests_properties(spike_${n} PROPERTIES LABELS spike-gamedata
                    ENVIRONMENT "JA2_BIN=$<TARGET_FILE:${JA2_BINARY}>")
            endforeach()
        endif()
    endif()

    if (Python3_Interpreter_FOUND)
        # The developer tooling behind `dev.py worktrees` and `dev.py shots`.
        # Pure Python and git, no game data and no build: the rules that decide
        # which worktree may be deleted, and the screenshots branch they publish
        # to, are asserted against throwaway repositories rather than this one.
        add_test(NAME dev_tooling
            COMMAND "${Python3_EXECUTABLE}" -m unittest discover -s "${CMAKE_CURRENT_SOURCE_DIR}/tools/tests")
        set_tests_properties(dev_tooling PROPERTIES LABELS tooling)

        set(JA2CTL "${CMAKE_CURRENT_SOURCE_DIR}/tools/ja2ctl.py")
        file(GLOB E2E_SCRIPTS
            "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/*.lua"
            "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/*.txt")
        # The soak requires a two-run comparison and a larger virtual frame step.
        list(FILTER E2E_SCRIPTS EXCLUDE REGEX "/campaign_soak[.]lua$")
        # A synthetic Data/ tree, so the behavioural e2e suite runs where there is no game install
        # (issue #302). It is generated here — from the committed manifest, the usage map and the
        # explicit non-image list — into the build directory, which is gitignored: generated data,
        # not content. The game reports which tree a run booted from as state().dataSource, and
        # lib/campaign.lua asserts it against the `data=` argument below, so a synthetic run cannot
        # silently stand in for a real one. The golden resolution suite keeps running on a real
        # install; see tests/e2e/golden/README.md.
        set(JA2_SYNTHETIC_DIR "${CMAKE_CURRENT_BINARY_DIR}/synthetic-data")
        execute_process(
            COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tools/assets/synthetic.py"
                --out "${JA2_SYNTHETIC_DIR}" --quiet
            RESULT_VARIABLE _ja2_synthetic_data
        )
        if (_ja2_synthetic_data)
            message(WARNING "tools/assets/synthetic.py failed (${_ja2_synthetic_data}): the "
                "e2e-synthetic tests cannot run")
        endif()
        # The scripts the synthetic tree reaches: boot, the main menu, the native UI, the laptop,
        # the campaign state and the front-end parity tours. Everything tactical, the map screen
        # and the battles need the world — the tileset surface names in binarydata/ja2set.dat and
        # the maps — which is the next slice of #302 and stays on a real install for now.
        set(E2E_SYNTHETIC_SCRIPTS
            main_menu native_ui laptop_tour campaign_state
            mainmenu_parity credits_parity newgame_parity video_options loadingscreen_parity
        )
        foreach(f ${E2E_SCRIPTS})
            get_filename_component(n ${f} NAME_WE)
            if(n MATCHES "^(tactical_layers|world_renderer|battle_|weapon_readout|loadout_screen)")
                continue() # run below, with layers or at a native resolution
            endif()
            add_test(
                NAME e2e_${n}
                COMMAND "${Python3_EXECUTABLE}" "${JA2CTL}" run "${f}" --isolated
                    --res 1280x720 --timeout 600 --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/${n}"
            )
        endforeach()
        # Tactical with the world as a layer of its own: (window, UI scale, world zoom)
        foreach(layers 2560x1440:2:1 3840x2160:3:2 1920x1080:2:1)
            string(REPLACE ":" ";" L ${layers})
            list(GET L 0 lres)
            list(GET L 1 lsu)
            list(GET L 2 lzw)
            add_test(
                NAME e2e_tactical_layers_${lres}_su${lsu}_zw${lzw}
                COMMAND "${Python3_EXECUTABLE}" "${JA2CTL}" run "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/tactical_layers.lua" --isolated
                    --res ${lres} --uiscale ${lsu} --worldzoom ${lzw} --timeout 600
                    --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/tactical_layers_${lres}_su${lsu}_zw${lzw}"
            )
        endforeach()
        # Phase 8 world renderer: per-pixel equivalence (CPU pipeline always, GPU where there is one), frames and
        # picking; then the layered tactical test with the whole game drawn by the recorded pipeline.
        add_test(
            NAME e2e_world_renderer
            COMMAND "${Python3_EXECUTABLE}" "${JA2CTL}" run "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/world_renderer.lua" --isolated
                --res 1920x1080 --uiscale 2 --worldzoom 1 --timeout 900
                --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/world_renderer"
        )
        # Phase 8 lighting and 32-bit colour: the world pipeline (CPU and, where there is one, GPU) with
        # dynamic point lights (ja2.setWorldLights)
        add_test(
            NAME e2e_world_renderer_light
            COMMAND "${Python3_EXECUTABLE}" "${JA2CTL}" run "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/world_renderer_light.lua" --isolated
                --res 1920x1080 --uiscale 2 --worldzoom 1 --timeout 600
                --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/world_renderer_light"
        )
        add_test(
            NAME e2e_tactical_layers_pipeline
            COMMAND "${Python3_EXECUTABLE}" "${JA2CTL}" run "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/tactical_layers.lua" --isolated
                --res 1920x1080 --uiscale 2 --worldzoom 1 --timeout 600
                --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/tactical_layers_pipeline"
        )
        add_test(
            NAME e2e_tactical_layers_ui
            COMMAND "${Python3_EXECUTABLE}" "${JA2CTL}" run "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/tactical_layers_ui.lua" --isolated
                --res 2560x1440 --uiscale 2 --worldzoom 1 --timeout 600
                --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/tactical_layers_ui"
        )
        # Battle e2e (docs/plan/e2e-tactical-battles.md): a staged fight driven through the
        # native tactical HUD. The generic loop and the resolution matrix skip battle_*
        # scripts; the native HUD needs 1280x720, and a battle is long.
        foreach(f ${E2E_SCRIPTS})
            get_filename_component(n ${f} NAME_WE)
            if(NOT n MATCHES "^battle_")
                continue()
            endif()
            add_test(
                NAME e2e_${n}
                COMMAND "${Python3_EXECUTABLE}" "${JA2CTL}" run "${f}" --isolated
                    --res 1920x1080 --timeout 900 --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/${n}"
            )
        endforeach()
        # The native readout (issue #141) needs 1280x720 and up: run it once at a native
        # resolution for the e2e suite; the resolution sweep below also covers its layout
        # and golden at every resolution.
        add_test(
            NAME e2e_weapon_readout
            COMMAND "${Python3_EXECUTABLE}" "${JA2CTL}" run "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/weapon_readout.lua" --isolated
                --res 1920x1080 --timeout 600 --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/weapon_readout"
        )
        # The native loadout screen (issue #262) needs 1280x720 and up: run it once at a
        # native resolution for the e2e suite; the resolution sweep below also covers its
        # layout and golden at every resolution.
        add_test(
            NAME e2e_loadout_screen
            COMMAND "${Python3_EXECUTABLE}" "${JA2CTL}" run "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/loadout_screen.lua" --isolated
                --res 1920x1080 --timeout 900 --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/loadout_screen"
        )
        foreach(check campaign_soak determinism sessions)
            add_test(
                NAME e2e_${check}
                COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/check_${check}.py"
            )
        endforeach()
        get_property(E2E_TESTS DIRECTORY PROPERTY TESTS)
        list(FILTER E2E_TESTS INCLUDE REGEX "^e2e_")
        set_tests_properties(${E2E_TESTS} PROPERTIES
            LABELS e2e
            ENVIRONMENT "JA2_BIN=$<TARGET_FILE:${JA2_BINARY}>"
        )
        # --- e2e area and tier labels (issue #169) ---
        # The selector's vocabulary: `ctest -L tactical`, and `python tools/dev.py
        # e2e --changed`, which maps a changed path to one of these areas and then
        # asks CTest which tests carry it (`ctest --show-only=json-v1`). This is
        # the one place a test's areas are decided; the path half lives in
        # tools/e2e_select.py and the drift guard in tools/tests/test_e2e_select.py
        # fails when the two sets of names separate. `LABELS` is a list property
        # and `set_property(... APPEND)` adds to it, so this pass must run *after*
        # the blanket `LABELS e2e` above, which replaces the list; running it
        # before would lose the `e2e` label every dev.py command selects on.
        # A test may carry several areas: `new_game_to_tactical` walks the laptop,
        # the campaign and tactical in one run.
        set(E2E_AREA_LABELS
            "autoresolve_parity=mapscreen,tactical"
            "automation_args=automation"
            "battle_ai_eval=tactical"
            "battle_campaign=tactical,mapscreen,campaign"
            "battle_cursor=tactical"
            "battle_drag=tactical,equipment"
            "battle_first_aid=tactical,automation"
            "battle_lock=tactical,automation"
            "battle_talk_lock=tactical,automation"
            "battle_loadout_arc=tactical,equipment"
            "battle_los=tactical"
            "battle_militia=tactical"
            "battle_ncth=tactical"
            "battle_orders=tactical,automation"
            "battle_player_view=tactical,automation"
            "battle_talk=tactical,automation"
            "battle_smoke=tactical"
            "camera=world-renderer,tactical"
            "campaign_soak=campaign,mapscreen,automation"
            "carmen_bounty=campaign,tactical"
            "campaign_state=campaign"
            "credits_parity=nativeui"
            "determinism=automation"
            "epilogue_parity=nativeui"
            "ground_text=tactical,mapscreen,automation"
            "intro_parity=nativeui"
            "inventory_core=equipment,tactical"
            "inventory_screens=equipment,tactical,mapscreen,automation"
            "laptop_parity=laptop"
            "laptop_tour=laptop"
            "legacy_script=automation"
            "load_fade_in=nativeui,campaign"
            "loadingscreen_parity=nativeui"
            "loadout_matrix=equipment"
            "loadout_screen=equipment,nativeui"
            "loadout_spec=equipment"
            "main_menu=nativeui"
            "mainmenu_parity=nativeui"
            "map_clock=mapscreen,campaign"
            "map_screen_tour=mapscreen"
            "map_keys=mapscreen,nativeui"
            "mapscreen_equivalence=mapscreen"
            "mapscreen_overlays=mapscreen"
            "mapscreen_parity=mapscreen"
            "mapscreen_states=mapscreen"
            "menus_tour=nativeui,mapscreen"
            "native_ui=nativeui"
            "new_game_to_tactical=campaign,laptop,tactical"
            "newgame_parity=nativeui"
            "options_parity=nativeui"
            "orders_door=tactical,automation"
            "orders_loot_lock=tactical,automation"
            "orders_plant=tactical,automation"
            "pending_items=equipment,tactical,automation"
            "people_content=campaign"
            "saveload_parity=nativeui,campaign"
            "scroll_idle=automation,nativeui"
            "sector_load_transition=mapscreen,nativeui"
            "sector_stock=campaign"
            "sessions=automation"
            "shop_orders=tactical,nativeui"
            "shopkeeper_parity=campaign,nativeui"
            "squad_leave=tactical,automation"
            "squad_march=tactical,automation"
            "tactical_commands=tactical"
            "tactical_entry_placement=tactical,mapscreen"
            "tactical_hud=tactical"
            "tactical_keys=tactical"
            "tactical_move_ap_stop=tactical"
            "tactical_move_merc=tactical"
            "tactical_overhead=tactical"
            "tactical_overlays=tactical"
            "tactical_parity=tactical"
            "tactical_popups=tactical"
            "video_options=nativeui"
            "video_switch=nativeui"
            "weapon_readout=equipment,tactical"
            "world_map_actions=mapscreen,campaign"
            "world_map_steps=mapscreen"
            "world_renderer=world-renderer"
            "world_renderer_light=world-renderer"
        )
        foreach(entry IN LISTS E2E_AREA_LABELS)
            string(REPLACE "=" ";" pair "${entry}")
            list(GET pair 0 name)
            list(GET pair 1 areas)
            if(NOT "e2e_${name}" IN_LIST E2E_TESTS)
                message(FATAL_ERROR "E2E_AREA_LABELS names a test that does not exist: e2e_${name}")
            endif()
            string(REPLACE "," ";" area_list "${areas}")
            set_property(TEST e2e_${name} APPEND PROPERTY LABELS ${area_list})
        endforeach()
        # The layered tests are generated in a loop, so they are labelled by
        # prefix rather than by naming every generated combination.
        foreach(t ${E2E_TESTS})
            if(t MATCHES "^e2e_tactical_layers")
                set_property(TEST ${t} APPEND PROPERTY LABELS tactical world-renderer)
            endif()
        endforeach()
        # The smoke tier: boot, main menu, new game to tactical, one native-UI
        # tour - all at 1280x720, the smallest output the game runs at. `ctest -L
        # smoke` is the fast local sanity run; the target is under 30 s.
        foreach(smoke main_menu mainmenu_parity new_game_to_tactical native_ui)
            set_property(TEST e2e_${smoke} APPEND PROPERTY LABELS smoke)
        endforeach()
        # The synthetic side of the split: the same scripts, booted from the generated tree, so the
        # data source is part of what the label says. CI runs `ctest -L '^e2e-synthetic$'` and never
        # bare `-L e2e` (which would run both sides); a developer with a Steam install runs
        # `-L '^e2e-real$'` (appended to every other e2e test below) or all of e2e. The area labels
        # above are the real runs': `dev.py e2e --changed` selects by area, and it selects the runs
        # that drive an install.
        foreach(n ${E2E_SYNTHETIC_SCRIPTS})
            add_test(
                NAME e2e_syn_${n}
                COMMAND "${Python3_EXECUTABLE}" "${JA2CTL}" run "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/${n}.lua" --isolated
                    --game-dir "${JA2_SYNTHETIC_DIR}" --arg data=synthetic
                    --res 1280x720 --timeout 600 --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/syn-${n}"
            )
            set_tests_properties(e2e_syn_${n} PROPERTIES
                LABELS "e2e;e2e-synthetic"
                ENVIRONMENT "JA2_BIN=$<TARGET_FILE:${JA2_BINARY}>")
        endforeach()
        foreach(t ${E2E_TESTS})
            set_property(TEST ${t} APPEND PROPERTY LABELS e2e-real)
        endforeach()
        set_tests_properties(e2e_tactical_layers_pipeline PROPERTIES
            ENVIRONMENT "JA2_BIN=$<TARGET_FILE:${JA2_BINARY}>;JA2_WORLD_RENDERER=pipeline")
        # Resolution matrix: every tour at every supported resolution, with a
        # layout check (ja2.assertInsideScreen) and golden-screenshot compare.
        # `ctest -L resolution` is the default sweep and runs 1080p only; the
        # other resolutions are opt-in under the `matrix` label, or all of them
        # by name with `ctest -R resolution_`.
        set(RESOLUTION_MATRIX 1280x720 1920x1080 2560x1080 3440x1440)
        set(RESOLUTION_DEFAULT 1920x1080)
        # Longest tour first, so a parallel run fills its slots with the expensive tests instead of
        # leaving one slot to grind through the last long test alone. This order is what ctest uses on
        # a run with no cost data yet (a fresh build); later runs schedule by the measured cost from
        # CTestCostData.txt themselves, which is the same order. The cost here is each script's total
        # seconds over a full `ctest -R resolution_` run, descending; scripts it does not know about
        # keep the glob's order and follow.
        set(RESOLUTION_HEAVY_FIRST
            mapscreen_parity
            mapscreen_states
            saveload_parity
            mapscreen_equivalence
            menus_tour
            options_parity
            tactical_parity
            new_game_to_tactical
            video_switch
            tactical_hud
            tactical_move_merc
            credits_parity
            native_ui
            mainmenu_parity
            newgame_parity
            laptop_tour
            map_screen_tour
            loadingscreen_parity
            main_menu
            loadout_screen
        )
        set(RESOLUTION_SCRIPTS "")
        foreach(n ${RESOLUTION_HEAVY_FIRST})
            foreach(f ${E2E_SCRIPTS})
                get_filename_component(fn ${f} NAME_WE)
                if(fn STREQUAL n)
                    list(APPEND RESOLUTION_SCRIPTS ${f})
                endif()
            endforeach()
        endforeach()
        foreach(f ${E2E_SCRIPTS})
            list(FIND RESOLUTION_SCRIPTS ${f} known)
            if(known EQUAL -1)
                list(APPEND RESOLUTION_SCRIPTS ${f})
            endif()
        endforeach()
        set(RESOLUTION_TESTS "")
        foreach(f ${RESOLUTION_SCRIPTS})
            get_filename_component(n ${f} NAME_WE)
            get_filename_component(ext ${f} EXT)
            # The sweep exists to compare screenshots. The battle_, inventory_ and loadout_ fixture scripts,
            # map_clock and automation_args assert on data the game hands back, take no shots, and have
            # nothing to compare at another resolution - they run once, in the loops above.
            if(NOT ext STREQUAL ".lua" OR n MATCHES "^(tactical_layers|camera|video_options|world_renderer|battle_|inventory_|loadout_(spec|matrix)|map_clock|automation_args)")
                continue()
            endif()
            foreach(res ${RESOLUTION_MATRIX})
                add_test(
                    NAME resolution_${n}_${res}
                    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/check_resolution.py"
                        "${f}" ${res} --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/resolution/${n}_${res}"
                )
                list(APPEND RESOLUTION_TESTS resolution_${n}_${res})
            endforeach()
        endforeach()
        set_tests_properties(${RESOLUTION_TESTS} PROPERTIES
            TIMEOUT 900
            ENVIRONMENT "JA2_BIN=$<TARGET_FILE:${JA2_BINARY}>"
        )
        # 1080p is the default sweep (`ctest -L resolution`); the other
        # resolutions carry the `matrix` label so they are opt-in.
        foreach(t ${RESOLUTION_TESTS})
            if(t MATCHES "_${RESOLUTION_DEFAULT}$")
                set_tests_properties(${t} PROPERTIES LABELS resolution)
            else()
                set_tests_properties(${t} PROPERTIES LABELS matrix)
            endif()
        endforeach()
        # The long watchdog, 2400 s instead of the default 900 s, for the two sets of tours that
        # measured close to the default: every map screen tour (a whole campaign, every state),
        # which has had it since #24, and every 3440x1440 tour (issue #45).
        #
        # 3440x1440 gets it as a tier rather than tour by tour. The one timeout here - menus_tour
        # at 900.37 s of its 900 s under -j8 - is a tour that costs 78 s on bagong and 106 s on the
        # laptop in a quiet -j8 run, on the machine that hit the watchdog 411.77 s alone. A 4-8x
        # spread at this resolution means the quiet-run cost does not predict which tour needs the
        # headroom, and this is the tier the matrix is expensive enough in for a watchdog to fire
        # at all. The audit (every 3440x1440 tour, both machines, per tour) is in
        # docs/plan/native-modern-game-decisions.md. The other three resolutions keep 900 s: their
        # measured maximum is well inside it.
        foreach(t ${RESOLUTION_TESTS})
            if(t MATCHES "^resolution_mapscreen_" OR t MATCHES "_3440x1440$")
                set_tests_properties(${t} PROPERTIES TIMEOUT 2400)
            endif()
        endforeach()
        add_custom_target(run-${JA2_BINARY}-resolution
            COMMAND ctest -L resolution --output-on-failure
            WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}"
            DEPENDS "${JA2_BINARY}"
        )
        add_custom_target(run-${JA2_BINARY}-resolution-full
            COMMAND ctest -R resolution_ --output-on-failure
            WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}"
            DEPENDS "${JA2_BINARY}"
        )
        add_custom_target(run-${JA2_BINARY}-e2e
            COMMAND ctest -L e2e --output-on-failure
            WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}"
            DEPENDS "${JA2_BINARY}"
        )
        # --- localisation: the laptop at the shipped languages (issue #175) ---
        # A structural audit, not a pixel comparison: the DE/RU/PL runs drive the two
        # laptop tours with that language's string tables loaded (-- -resversion), and
        # go straight through ja2ctl, never through check_resolution.py. So they
        # register and compare no golden image and need no second golden set - the
        # owner's decision on #302 (resolution stays real-and-local, behavioural e2e
        # goes synthetic). What the tours already assert is what the audit is after:
        # ja2.assertInsideScreen() / ja2.layoutProblems() catch clipped, overlapping
        # and truncated text. Note that the native chrome (assets/ui/strings) is
        # English in every language today - translating it is #128, not this - so
        # these runs exercise translated *data* against English *chrome*.
        # A tier of its own on purpose: not `e2e` and not `resolution`, so neither
        # existing sweep grows, and not an area, so `dev.py e2e --changed` never
        # selects it. Run it with `ctest -L localisation`.
        # When #302 lands synthetic game data, the same tests move into CI as they
        # are; until then the release checklist is their home (docs/ui/review-checklist.md).
        set(LOCALISATION_LANGS "GERMAN:ger" "POLISH:pol" "RUSSIAN:rus")
        foreach(entry IN LISTS LOCALISATION_LANGS)
            string(REPLACE ":" ";" pair "${entry}")
            list(GET pair 0 lang)
            list(GET pair 1 suffix)
            foreach(tour laptop_tour laptop_parity)
                add_test(
                    NAME localisation_${tour}_${suffix}
                    COMMAND "${Python3_EXECUTABLE}" "${JA2CTL}" run "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e/${tour}.lua" --isolated
                        --res 1920x1080 --timeout 900
                        --out "${CMAKE_CURRENT_BINARY_DIR}/e2e-out/localisation/${tour}_${suffix}"
                        -- -resversion ${lang}
                )
                set_tests_properties(localisation_${tour}_${suffix} PROPERTIES
                    LABELS localisation
                    ENVIRONMENT "JA2_BIN=$<TARGET_FILE:${JA2_BINARY}>")
            endforeach()
        endforeach()
    else()
        message(STATUS "Python 3 not found: e2e tests are not registered")
    endif()
endif()


## Installing and Packaging

set(CPACK_PACKAGE_VERSION_MAJOR ${ja2-pecel-bakwan_VERSION_MAJOR})
set(CPACK_PACKAGE_VERSION_MINOR ${ja2-pecel-bakwan_VERSION_MINOR})
set(CPACK_PACKAGE_VERSION_PATCH ${ja2-pecel-bakwan_VERSION_PATCH})
set(CPACK_PACKAGE_VERSION ${ja2-pecel-bakwan_VERSION})

set(CPACK_PACKAGE_CONTACT ${CONTACT})
set(CPACK_PACKAGE_DESCRIPTION_SUMMARY ${DESCRIPTION})
set(CPACK_PACKAGE_DESCRIPTION ${DESCRIPTION})
set(CPACK_PACKAGE_INSTALL_DIRECTORY "JA2 Pecel Bakwan")

set(CPACK_DEBIAN_PACKAGE_SECTION "games")
set(CPACK_DEBIAN_PACKAGE_HOMEPAGE "https://github.com/adhikasp/ja2-pecel-bakwan")
set(CPACK_DEBIAN_PACKAGE_DEPENDS "libsdl3, libstdc++6, libgcc1, libc6")

set(CPACK_BUNDLE_NAME "JA2 Pecel Bakwan")
set(CPACK_BUNDLE_ICON "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/logo.icns")
set(CPACK_BUNDLE_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/assets/distr-files-mac/BundleInfo.plist")
set(CPACK_BUNDLE_STARTUP_COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/assets/distr-files-mac/ja2-startup.sh")

set(CPACK_NSIS_CREATE_ICONS_EXTRA "CreateShortcut '$SMPROGRAMS\\\\$STARTMENU_FOLDER\\\\JA2 Pecel Bakwan.lnk' '$INSTDIR\\\\ja2.exe' '' '$INSTDIR\\\\logo.ico'")
set(CPACK_NSIS_EXECUTABLES_DIRECTORY ".")
set(CPACK_NSIS_MUI_FINISHPAGE_RUN "ja2.exe")
set(CPACK_NSIS_DISPLAY_NAME "JA2 Pecel Bakwan")
set(CPACK_NSIS_PACKAGE_NAME "JA2 Pecel Bakwan")
set(CPACK_NSIS_URL_INFO_ABOUT "https://github.com/adhikasp/ja2-pecel-bakwan")

if(UNIX AND NOT MINGW AND NOT APPLE)
    if(CMAKE_SIZEOF_VOID_P EQUAL 8)
        set(PACKAGE_ARCH "x86-64")
    else()
        set(PACKAGE_ARCH "i386")
    endif()
elseif(MINGW)
    set(PACKAGE_ARCH "win-mingw")
    if(CMAKE_SIZEOF_VOID_P EQUAL 8)
        set(PACKAGE_ARCH "${PACKAGE_ARCH}64")
    elseif(CMAKE_SIZEOF_VOID_P EQUAL 4)
        set(PACKAGE_ARCH "${PACKAGE_ARCH}32")
    endif()
    # build environment:
    if(MSYS)
        set(PACKAGE_ARCH "${PACKAGE_ARCH}-msys2") # MSYS Makefiles, assuming msys2 shell
    elseif(CMAKE_HOST_UNIX)
        set(PACKAGE_ARCH "${PACKAGE_ARCH}-cross") # cross compiling
    endif()
elseif(MSVC)
    set(PACKAGE_ARCH "win-msvc")
    if(CMAKE_SIZEOF_VOID_P EQUAL 8)
        set(PACKAGE_ARCH "${PACKAGE_ARCH}64")
    elseif(CMAKE_SIZEOF_VOID_P EQUAL 4)
        set(PACKAGE_ARCH "${PACKAGE_ARCH}32")
    endif()
    set(PACKAGE_ARCH "${PACKAGE_ARCH}-${MSVC_TOOLSET_VERSION}")
elseif(APPLE)
    set(PACKAGE_ARCH "${CMAKE_HOST_SYSTEM_PROCESSOR}")
else()
    set(PACKAGE_ARCH "unknown")
endif()
set(CPACK_PACKAGE_FILE_NAME "${PROJECT_NAME}_${CPACK_PACKAGE_VERSION}_${PACKAGE_ARCH}")

include(CPack)

if (UNIX AND NOT MINGW AND NOT APPLE AND NOT ANDROID)
    install(TARGETS ${JA2_BINARY} RUNTIME DESTINATION bin)
    if(WITH_RUST_BINARIES)
        install(PROGRAMS "${PECEL_BAKWAN_EXECUTABLES}" DESTINATION bin)
    endif()
    install(DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}/assets/externalized assets/mods assets/unittests DESTINATION share/ja2)
    if(WITH_EDITOR_SLF)
        install(FILES "${EDITORSLF_FILE}" DESTINATION share/ja2/externalized)
    endif()
    install(FILES ${CMAKE_CURRENT_SOURCE_DIR}/assets/distr-files-linux/ja2-pecel-bakwan.desktop DESTINATION share/applications)
    install(
        FILES ${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/logo.svg
        RENAME ja2-pecel-bakwan.svg
        DESTINATION share/icons/hicolor/scalable/apps)
    install(DIRECTORY "assets/distr-files-linux/man6" TYPE MAN)
elseif(ANDROID)
    install(TARGETS ${JA2_BINARY} LIBRARY DESTINATION .)
else()
    install(TARGETS ${JA2_BINARY} RUNTIME DESTINATION .)
    if(WITH_RUST_BINARIES)
        install(PROGRAMS "${PECEL_BAKWAN_EXECUTABLES}" DESTINATION .)
    endif()
    install(DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}/assets/externalized assets/mods assets/unittests DESTINATION .)
    if(WITH_EDITOR_SLF)
        install(FILES "${EDITORSLF_FILE}" DESTINATION ./externalized)
    endif()
    install(FILES changes.md DESTINATION .)
endif()
if(WITH_NATIVE_UI AND NOT ANDROID)
    # the native UI reads <binary dir>/ui, or <assets dir>/ui (share/ja2/ui on Linux)
    if(UNIX AND NOT MINGW AND NOT APPLE)
        set(NATIVE_UI_INSTALL_DIR share/ja2)
    else()
        set(NATIVE_UI_INSTALL_DIR .)
    endif()
    install(DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/ui" DESTINATION ${NATIVE_UI_INSTALL_DIR})
endif()

if(MSVC OR MINGW)
    set(CMAKE_INSTALL_SYSTEM_RUNTIME_DESTINATION .)
    set(CMAKE_INSTALL_UCRT_LIBRARIES TRUE)
    include(InstallRequiredSystemLibraries)

    file(GLOB WIN_DIST_FILES "${CMAKE_CURRENT_SOURCE_DIR}/assets/distr-files-win/*.txt")
    install(FILES ${WIN_DIST_FILES} DESTINATION .)
    install(FILES ${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/logo.ico DESTINATION .)
endif()

if (MSVC)
    install(FILES $<TARGET_FILE:SDL3::SDL3-shared> DESTINATION .)
endif()

if (MINGW)
    get_target_property(_sdl3_dll SDL3::SDL3-shared IMPORTED_LOCATION_RELEASE)
    get_filename_component(SDL3_DLL_DIR "${_sdl3_dll}" DIRECTORY)
    configure_file("${CMAKE_SOURCE_DIR}/cmake/install-dlls-mingw.cmake.in" "${CMAKE_CURRENT_BINARY_DIR}/install-dlls-mingw.cmake" @ONLY)
    install(SCRIPT "${CMAKE_CURRENT_BINARY_DIR}/install-dlls-mingw.cmake")
    unset(_sdl3_dll)
    unset(SDL3_DLL_DIR)
endif()

if(APPLE)
    file(GLOB APPLE_DIST_FILES "${CMAKE_CURRENT_SOURCE_DIR}/assets/distr-files-mac/*.txt")
    install(FILES ${APPLE_DIST_FILES} DESTINATION .)
    if(NOT (LOCAL_SDL_LIB STREQUAL ""))
        # When using a local SDL3 (e.g. pre-built xcframework), install the
        # SDL3.framework next to the executables. CPack's Bundle generator puts
        # everything into Contents/Resources, which is what @executable_path
        # resolves to. On macOS the dynamic linker resolves
        # @rpath/SDL3.framework, so we must install SDL3.framework itself, not
        # the SDL3.xcframework wrapper.
        get_target_property(_sdl3_location SDL3::SDL3-shared IMPORTED_LOCATION)
        if(NOT _sdl3_location)
            message(FATAL_ERROR "SDL3::SDL3-shared has no IMPORTED_LOCATION")
        endif()
        get_filename_component(_sdl3_fw_path "${_sdl3_location}" REALPATH)
        # Walk up from <path>/SDL3.framework/SDL3 to find the SDL3.framework directory
        while(NOT _sdl3_fw_path MATCHES "/SDL3\\.framework$")
            get_filename_component(_sdl3_fw_path "${_sdl3_fw_path}" DIRECTORY)
            if("${_sdl3_fw_path}" STREQUAL "" OR "${_sdl3_fw_path}" STREQUAL "/")
                message(FATAL_ERROR "Could not find SDL3.framework directory from ${_sdl3_location}")
            endif()
        endwhile()
        install(DIRECTORY "${_sdl3_fw_path}" DESTINATION .)
    endif()
endif()

## Build AppImage

add_custom_target(package-appimage
    COMMAND rm -rf *.AppImage
    COMMAND linuxdeploy --appdir AppDir --output appimage
    COMMAND mv *.AppImage ${PROJECT_NAME}_${CPACK_PACKAGE_VERSION}_${PACKAGE_ARCH}.AppImage
    WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}"
    DEPENDS "${JA2_BINARY}"
)

## Uninstall

add_custom_templated_target("uninstall")

## Rebuilding contributors.txt

add_custom_templated_target("rebuild-contributors-list")
