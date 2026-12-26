#!/usr/bin/env bash
#
# Build script for CI environments, assumes a posix-like host (linux or mac).
#
# Requires the following environment variables:
#   CI_REF - full reference of the current branch, tag, or pull request
#   CI_TARGET - target we are building for: linux/mingw/mac
# Optional environment variables:
#   JA2_GFX_DIR - checkout of the art repository pecel-bakwan-gfx; without it the UI uses its stand-ins
# Unused environment variables:
#   CI_NAME - name of the job
#   CI_OS - host runner image: https://help.github.com/en/actions/automating-your-workflow-with-github-actions/virtual-environments-for-github-hosted-runners

set -e
set -x

echo "CI_REF: $CI_REF"
echo "CI_TARGET: $CI_TARGET"

echo "## check environment ##"
if [[ "${CI_REF}" == "refs/heads/nightly" ]]; then
  echo "-- NIGHTLY --"
  export BUILD_TYPE="ReleaseWithDebInfo"
  export VERSION_TAG="$(date +%Y%m%d)"
elif [[ "${CI_REF}" == "refs/tags/"* ]]; then
  echo "-- RELEASE --"
  export BUILD_TYPE="ReleaseWithDebInfo"
  # assumes that the version is already set up correctly
elif [[ "${CI_REF}" == "refs/pull/"* ]]; then
  export PULL_REQUEST=$(echo "${CI_REF}" | cut -d '/' -f 3)
  echo "-- PULL REQUEST ${PULL_REQUEST} --"
  export VERSION_TAG="${PULL_REQUEST}pullrequest"
  export BUILD_TYPE="Debug"
else
  echo "-- QUICK BUILD --"
  export BUILD_TYPE="Debug"
fi
export BUILD_CMD="cmake --build . --config ${BUILD_TYPE}"
export BUILD_TOOL_ARGS="-- -j 4"
export CONFIGURE_CMD="cmake -DCMAKE_BUILD_TYPE=${BUILD_TYPE} -DVERSION_TAG=${VERSION_TAG}"
if [[ "${BUILD_TYPE}" != "Debug" ]]; then
  export CONFIGURE_CMD="${CONFIGURE_CMD} -DWITH_EDITOR_SLF=ON"
fi

# CMake falls back to the stand-ins without an error when the art is missing, so a wrong path
# would quietly publish the plain look. Asked for and not there has to fail here instead.
if [[ -n "${JA2_GFX_DIR:-}" ]]; then
  if [[ ! -f "${JA2_GFX_DIR}/kit/provenance.json" ]]; then
    echo "no art kit in JA2_GFX_DIR=${JA2_GFX_DIR}"
    exit 1
  fi
  export CONFIGURE_CMD="${CONFIGURE_CMD} -DJA2_GFX_DIR=${JA2_GFX_DIR}"
fi

export RUN_TESTS=true
export RUSTUP_INIT_ARGS="-y --no-modify-path --default-toolchain=$(cat ./min-rust-version) --profile=minimal"
if [[ "$CI_TARGET" == "linux" ]]; then
  export CONFIGURE_CMD="${CONFIGURE_CMD} -DCMAKE_INSTALL_PREFIX=AppDir/usr -DEXTRA_DATA_DIR=../share/ja2"

  # Sanitizers on every Debug Linux build, i.e. every pull request and every
  # push to master. There is one Linux build in the matrix and it already
  # compiles Debug and runs the unit tests, so instrumenting it costs the
  # test time but no extra build - a second, sanitized job would compile all
  # ~500 translation units again for nothing (#288). Release and nightly
  # builds are ReleaseWithDebInfo and published, so they stay uninstrumented.
  if [[ "$BUILD_TYPE" == "Debug" ]]; then
    # The ';' is escaped so the list stays one argument: cmake needs
    # -DWITH_SANITIZERS=address;undefined, and $CONFIGURE_CMD is expanded
    # unquoted, which would otherwise split the flag in two.
    export CONFIGURE_CMD="${CONFIGURE_CMD} -DWITH_SANITIZERS=address"\;undefined
    export SANITIZERS=true
  fi

elif [[ "$CI_TARGET" == "linux-mingw64" ]]; then
  # cross compiling
  export CONFIGURE_CMD="${CONFIGURE_CMD} -DCMAKE_TOOLCHAIN_FILE=./cmake/toolchain-mingw.cmake -DCPACK_GENERATOR=ZIP"
  export RUN_TESTS=false

elif [[ "$CI_TARGET" == "mac" ]]; then
  export CONFIGURE_CMD="${CONFIGURE_CMD} -DCMAKE_TOOLCHAIN_FILE=./cmake/toolchain-macos.cmake -DCPACK_GENERATOR=Bundle"
  export BUILD_TOOL_ARGS="-- -j 4"

elif [[ "$CI_TARGET" == "android" ]]; then
  export CONFIGURE_CMD="true"
  export BUILD_CMD="../android/gradlew"
  export ANDROID_BUILD_TYPE="Release"
  # If we dont have a keystore password we need to build the debug package, as the keys for release will not be present
  if [[ "$ANDROID_KEYSTORE_PASSWORD" == "" ]]; then
    export ANDROID_BUILD_TYPE="Debug"
  fi
  export BUILD_TOOL_ARGS="-p ../android assemble$ANDROID_BUILD_TYPE -PbuildDir=$(pwd)/ci-build"
  export RUN_TESTS=false
  export PACKAGE_NAME="ja2-pecel-bakwan_$(./android/gradlew -q -p ./android projectVersion)-${VERSION_TAG:-git}+$(git rev-parse --short HEAD)_android.apk"
else
  echo "unexpected target ${CI_TARGET}"
  exit 1
fi

echo "## configure, build, package ##"
mkdir -p ci-build
cd ci-build
if [[ "$CI_TARGET" != "android" ]]; then
  $CONFIGURE_CMD ..
  cat ./CMakeCache.txt
fi
$BUILD_CMD $BUILD_TOOL_ARGS

echo "## test ##"
if [[ "${SANITIZERS:-false}" == "true" ]]; then
  # A sanitizer report has to fail the job, not scroll past it.
  #  - ASan already exits non-zero on any error; abort_on_error makes the report
  #    end the process where it happened, and print_stacktrace names the frames.
  #  - UBSan by default only *prints* and carries on, which is precisely the
  #    failure mode that hides defects, so halt_on_error is what makes it fatal.
  #  - LeakSanitizer is off: the game and its tests hold process-lifetime globals
  #    by design and report at exit, which would fail every run for known, owned
  #    allocations. -fsanitize=leak is its own piece of work (#288 follow-up).
  export ASAN_OPTIONS="detect_leaks=0:abort_on_error=1:print_stacktrace=1"
  export UBSAN_OPTIONS="halt_on_error=1:print_stacktrace=1"
fi
if [[ "$RUN_TESTS" == "true" ]]; then
  if [[ "$CI_TARGET" == "linux" ]]; then
    $BUILD_CMD --target install
  fi
  $BUILD_CMD --target cargo-test
  if [[ "$CI_TARGET" == "linux" ]]; then
    ./AppDir/usr/bin/ja2 -unittests
  else
    ./ja2 -unittests
  fi
  # One ctest run for the three suites this job owns, in parallel. They are:
  #
  #  - the Phase 0 spikes that need no game data (UI toolkits headless, render
  #    path, world raster rules, asset tools),
  #  - the developer tooling tests (dev.py worktrees / shots): Python and git
  #    only, no build and no game data, and they touch nothing in this checkout,
  #  - the behavioural e2e suite on the synthetic Data/ tree cmake generated
  #    (#302): boot, the main menu, the native UI, the laptop, the campaign
  #    state and the front-end parity tours, with no game install. The label is
  #    explicit: bare `-L e2e` would also pull in the runs that need a real
  #    install (e2e-real), and those are not this job's to pretend passed.
  #
  # Why parallel, in one invocation:
  #
  #  - They are independent. Every test drives its own headless game with a
  #    fresh temporary home, its own log and its own output directory
  #    (`ja2ctl.py run --isolated`), so the only thing they share is the
  #    read-only synthetic tree.
  #  - Serially this block is the wall of the job, not the build: the build is
  #    ~50 s against a warm sccache, while the suites take ~455 s on the runner
  #    (346 s of it e2e-synthetic) and no single test is longer than 84 s. The
  #    time is tours running one after another, not one slow tour.
  #  - One invocation lets the scheduler fill a core that frees up with the next
  #    test, rather than draining the spike suite before e2e starts. Measured on
  #    four pinned cores here: 77.9 s -> 27.4 s for the same 14 tests (3.7 of
  #    the 4 cores busy); on CI, 455 s -> 257 s, which is this runner's floor -
  #    the suite needs ~455 core-seconds of work and four vCPUs deliver about
  #    1.8 of them at a time.
  #  - CTEST_PARALLEL_LEVEL is ctest's own knob, so an environment override wins
  #    and nothing here has to know the runner's core count.
  export CTEST_PARALLEL_LEVEL="${CTEST_PARALLEL_LEVEL:-$(nproc)}"
  # The Linux diff gate installs these tools; don't let its fixture tests
  # quietly skip on the only job that runs the production gate.
  if [[ "$CI_TARGET" == "linux" ]]; then
    export JA2_REQUIRE_CPP_LINT_FIXTURES=1
  fi
  ctest -L '^(spike|tooling|e2e-synthetic)$' --output-on-failure
  # Diff-scoped C++ lint: clang-format on the changed lines, clang-tidy on the
  # changed translation units. Never whole-tree — see .ci/ci-lint-cpp.sh for
  # the measured reason. Runs where the tools are present and the change has a
  # base to diff against; skips itself otherwise.
  if [[ "$CI_TARGET" == "linux" ]]; then
    "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ci-lint-cpp.sh" .. .
  fi
fi

if [[ "$CI_TARGET" == "linux" ]]; then
  if [[ "${SANITIZERS:-false}" == "true" ]]; then
    # No AppImage from a sanitized build: it would have to bundle libasan and
    # report leaks at exit, and its only purpose here is to run the tests.
    echo "-- skipping package-appimage on a sanitized build --"
  else
    $BUILD_CMD --target package-appimage
  fi
elif [[ "$CI_TARGET" == "android" ]]; then
  cp ./outputs/apk/${ANDROID_BUILD_TYPE,,}/app-${ANDROID_BUILD_TYPE,,}.apk "./$PACKAGE_NAME"
else
  $BUILD_CMD --target package
fi

if [[ "$CI_TARGET" == "linux" ]]; then
  $BUILD_CMD --target uninstall
fi

# print sccache cache statistics
echo "## sccache statistics"
command -v sccache &&
  sccache -s ||
  echo "sccache not installed"

echo "## done ##"
