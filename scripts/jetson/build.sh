#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK_DIR="${WORK_DIR:-${ROOT_DIR}/build-jetson}"
JOBS="${JOBS:-$(nproc)}"

NVMPI_TAG="v3.10.0"
NVMPI_COMMIT="8d70c17efeee57f4d956df500fec78a73f8c27d4"
NODE_VERSION="22.12.0"

case "$(uname -m)" in
  aarch64|arm64) ;;
  *) echo "This build supports ARM64 Jetson systems only." >&2; exit 1 ;;
esac

if [[ ! -e /dev/v4l2-nvenc ]]; then
  echo "Missing /dev/v4l2-nvenc; this system does not expose the Jetson encoder." >&2
  exit 1
fi

if [[ ! -d /usr/src/jetson_multimedia_api ]]; then
  echo "Missing /usr/src/jetson_multimedia_api; install the Jetson Multimedia API." >&2
  exit 1
fi

mkdir -p "${WORK_DIR}"
# Absolute, because later steps change directory and hand this path to git.
WORK_DIR="$(cd -- "${WORK_DIR}" && pwd)"

node_major=0
if command -v node >/dev/null 2>&1; then
  node_major="$(node -p 'process.versions.node.split(".")[0]')"
fi
if (( node_major < 20 )); then
  node_root="${WORK_DIR}/node-v${NODE_VERSION}-linux-arm64"
  archive="${WORK_DIR}/node-v${NODE_VERSION}-linux-arm64.tar.xz"
  if [[ ! -x "${node_root}/bin/node" ]]; then
    curl -fL "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-arm64.tar.xz" -o "${archive}"
    tar -xf "${archive}" -C "${WORK_DIR}"
  fi
  export PATH="${node_root}/bin:${PATH}"
fi

nvmpi_src="${WORK_DIR}/jetson-ffmpeg"

if [[ ! -d "${nvmpi_src}/.git" ]]; then
  git clone --filter=blob:none --branch "${NVMPI_TAG}" https://github.com/gjrtimmer/jetson-ffmpeg.git "${nvmpi_src}"
fi
git -C "${nvmpi_src}" checkout --detach "${NVMPI_COMMIT}"
git -C "${nvmpi_src}" reset --hard "${NVMPI_COMMIT}"
git -C "${nvmpi_src}" clean -fdx
git -C "${nvmpi_src}" apply "${ROOT_DIR}/patches/jetson/nvmpi-jetpack7-encoder-only.patch"

cmake -S "${nvmpi_src}" -B "${WORK_DIR}/nvmpi-build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=/usr/local
cmake --build "${WORK_DIR}/nvmpi-build" --parallel "${JOBS}"

# Sunshine is built from this checkout, at the submodule revisions it pins.
# The build only needs Sunshine's direct submodules plus FFmpeg itself.  Do
# not recursively fetch FFmpeg's optional AMF submodule: the AMF build target
# is disabled below, and that large checkout is unnecessary on Jetson.
build_deps_src="${ROOT_DIR}/third-party/build-deps"
ffmpeg_src="${build_deps_src}/third-party/FFmpeg/FFmpeg"
git -C "${ROOT_DIR}" -c submodule.recurse=false submodule update --init
git -C "${build_deps_src}" submodule update --init third-party/FFmpeg/FFmpeg
git -C "${ROOT_DIR}/third-party/moonlight-common-c" submodule update --init --recursive

# FFmpeg needs the NVMPI patches.  They go onto a copy of the pinned
# build-deps and FFmpeg sources in the work directory, so this checkout's
# submodules stay clean.  The copy is rebuilt from scratch when any of its
# inputs changes and reused otherwise.
deps_src="${WORK_DIR}/build-deps-src"
deps_build="${WORK_DIR}/build-deps"
deps_inputs="$({
  git -C "${build_deps_src}" rev-parse HEAD &&
    git -C "${ffmpeg_src}" rev-parse HEAD &&
    cat "${BASH_SOURCE[0]}" \
      "${ROOT_DIR}/patches/jetson/sunshine-build-deps-nvmpi.patch" \
      "${ROOT_DIR}/patches/jetson/ffmpeg-encoder-only.patch"
} | sha256sum)"
if [[ "$(cat "${deps_build}/inputs.sha256" 2>/dev/null)" != "${deps_inputs}" ]]; then
  rm -rf "${deps_src}" "${deps_build}"
  mkdir -p "${deps_src}/third-party/FFmpeg/FFmpeg"
  git -C "${build_deps_src}" archive HEAD | tar -x -C "${deps_src}"
  git -C "${ffmpeg_src}" archive HEAD | tar -x -C "${deps_src}/third-party/FFmpeg/FFmpeg"

  # jetson-ffmpeg ships one NVMPI patch per FFmpeg release series.
  ffmpeg_version="$(cut -d. -f1,2 "${deps_src}/third-party/FFmpeg/FFmpeg/RELEASE")"
  nvmpi_patch="${nvmpi_src}/ffmpeg/patches/ffmpeg${ffmpeg_version}_nvmpi.patch"
  if [[ ! -f "${nvmpi_patch}" ]]; then
    echo "jetson-ffmpeg ${NVMPI_TAG} has no NVMPI patch for FFmpeg ${ffmpeg_version}." >&2
    exit 1
  fi

  (
    # The copy is a plain tree that normally sits inside this checkout.  Keep
    # git, as used here and by the build-deps and FFmpeg build systems, from
    # treating it as part of the Sunshine repository.
    export GIT_CEILING_DIRECTORIES="${WORK_DIR}"
    git -C "${deps_src}" apply "${ROOT_DIR}/patches/jetson/sunshine-build-deps-nvmpi.patch"
    git -C "${deps_src}/third-party/FFmpeg/FFmpeg" apply "${nvmpi_patch}"
    git -C "${deps_src}/third-party/FFmpeg/FFmpeg" apply "${ROOT_DIR}/patches/jetson/ffmpeg-encoder-only.patch"

    cmake -S "${deps_src}" -B "${deps_build}" \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="${deps_build}/dist" \
      -DPARALLEL_BUILDS="${JOBS}" \
      -DBUILD_ALL=OFF \
      -DBUILD_ALL_LIBDISPLAYDEVICE=OFF \
      -DBUILD_ALL_SUNSHINE=OFF \
      -DBUILD_BOOST=OFF \
      -DBUILD_FFMPEG=ON \
      -DBUILD_FFMPEG_AMF=OFF \
      -DBUILD_FFMPEG_MF=OFF \
      -DBUILD_FFMPEG_NV_CODEC_HEADERS=OFF \
      -DBUILD_FFMPEG_SVT_AV1=OFF \
      -DBUILD_FFMPEG_LIBVA=OFF \
      -DBUILD_FFMPEG_VULKAN=OFF \
      -DBUILD_FFMPEG_X264=OFF \
      -DBUILD_FFMPEG_X265=OFF
    cmake --build "${deps_build}" --target build-deps --parallel "${JOBS}"
    cmake --install "${deps_build}"
  )
  echo "${deps_inputs}" > "${deps_build}/inputs.sha256"
fi

sunshine_build="${WORK_DIR}/sunshine-build"
# Sunshine's version script runs git in CMake's working directory; configure
# from this checkout so the version names the commit being built.
cd "${ROOT_DIR}"
cmake -S "${ROOT_DIR}" -B "${sunshine_build}" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=/usr \
  -DFFMPEG_PREPARED_BINARIES="${deps_build}/dist/ffmpeg" \
  -DSUNSHINE_ASSETS_DIR=share/sunshine \
  -DSUNSHINE_EXECUTABLE_PATH=/usr/bin/sunshine \
  -DBUILD_DOCS=OFF \
  -DBUILD_TESTS=OFF \
  -DSUNSHINE_ENABLE_CUDA=OFF \
  -DSUNSHINE_JETSON_NVMPI_LIBRARY="${WORK_DIR}/nvmpi-build/libnvmpi.so.3.10.0" \
  -DSUNSHINE_ENABLE_DRM=ON \
  -DSUNSHINE_ENABLE_KWIN=OFF \
  -DSUNSHINE_ENABLE_PORTAL=OFF \
  -DSUNSHINE_ENABLE_TRAY=OFF \
  -DSUNSHINE_ENABLE_VAAPI=OFF \
  -DSUNSHINE_ENABLE_VULKAN=OFF \
  -DSUNSHINE_ENABLE_WAYLAND=OFF \
  -DSUNSHINE_ENABLE_X11=ON
cmake --build "${sunshine_build}" --parallel "${JOBS}"

echo "Build complete: ${sunshine_build}/sunshine"
echo "Run scripts/jetson/probe.sh before installing."
