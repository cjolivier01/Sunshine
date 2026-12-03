#!/usr/bin/env bash
# Builds the two things Sunshine needs to use a Jetson's hardware encoder, for
# build_deb.sh, which runs this on a Jetson and then builds Sunshine with them.
# Under WORK_DIR they are:
#
#   nvmpi-build/libnvmpi.so   the NVMPI bridge library, which goes into the DEB
#                             (SUNSHINE_JETSON_NVMPI_LIBRARY)
#   build-deps/dist/ffmpeg    FFmpeg with the NVMPI encoders, which Sunshine
#                             links statically (FFMPEG_PREPARED_BINARIES)
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK_DIR="${WORK_DIR:?is not set. Run ./build_deb.sh, which sets it and runs this script}"
JOBS="${JOBS:-$(nproc)}"

NVMPI_TAG="v3.10.0"
NVMPI_COMMIT="8d70c17efeee57f4d956df500fec78a73f8c27d4"

case "$(uname -m)" in
  aarch64|arm64) ;;
  *) echo "This build supports ARM64 Jetson systems only." >&2; exit 1 ;;
esac

if [[ ! -e /dev/v4l2-nvenc ]]; then
  echo "Missing /dev/v4l2-nvenc; this system does not expose the Jetson encoder." >&2
  exit 1
fi

if [[ ! -d /usr/src/jetson_multimedia_api ]]; then
  echo "Missing /usr/src/jetson_multimedia_api; install it with:" >&2
  echo "  sudo apt install nvidia-l4t-jetson-multimedia-api" >&2
  exit 1
fi

mkdir -p "${WORK_DIR}"
# Absolute, because this path is handed to git and CMake, which run elsewhere.
WORK_DIR="$(cd -- "${WORK_DIR}" && pwd)"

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

# FFmpeg is built at the revision this checkout pins.  That takes the
# build-deps submodule and, inside it, FFmpeg alone: none of the other codec
# libraries there is built below, so their submodules are not fetched.
build_deps_src="${ROOT_DIR}/third-party/build-deps"
ffmpeg_src="${build_deps_src}/third-party/FFmpeg/FFmpeg"
git -C "${ROOT_DIR}" -c submodule.recurse=false submodule update --init third-party/build-deps
git -C "${build_deps_src}" submodule update --init third-party/FFmpeg/FFmpeg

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
