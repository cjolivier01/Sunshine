#!/bin/bash
set -e
# Sunshine needs GCC 14 or newer for std::ranges::to. CUDA 12.0 still needs
# an older host compiler. Allow callers to override either toolchain.
export CC="${CC:-gcc-14}"
export CXX="${CXX:-g++-14}"
# Prefer the update-alternatives toolkit in /usr/local/cuda over PATH, where an
# older distro nvcc in /usr/bin can shadow it.
cuda_compiler="${CMAKE_CUDA_COMPILER:-}"
if [[ -z "$cuda_compiler" && -x /usr/local/cuda/bin/nvcc ]]; then
    cuda_compiler=/usr/local/cuda/bin/nvcc
fi
cuda_compiler="${cuda_compiler:-$(command -v nvcc || true)}"
cmake_cuda_args=()
if [[ -n "$cuda_compiler" ]]; then
    cmake_cuda_args+=("-DCMAKE_CUDA_COMPILER:FILEPATH=$cuda_compiler")
    if [[ -n "${CUDAHOSTCXX:-}" ]]; then
        cmake_cuda_args+=("-DCMAKE_CUDA_HOST_COMPILER:FILEPATH=$CUDAHOSTCXX")
    elif [[ -x /usr/bin/g++-13 ]]; then
        cmake_cuda_args+=("-DCMAKE_CUDA_HOST_COMPILER:FILEPATH=/usr/bin/g++-13")
    fi
fi
# Prefer the C++ compiler's runtime over the older CUDA host compiler's runtime.
cxx_library_dir=$(dirname "$("$CXX" -print-file-name=libstdc++.a)")
# A system DEB must not link against libraries from an active Conda environment.
ignore_prefixes=()
if [[ -n "${CONDA_PREFIX:-}" ]]; then
    ignore_prefixes+=("$CONDA_PREFIX")
fi
if [[ -n "${CONDA_EXE:-}" ]]; then
    ignore_prefixes+=("$(dirname "$(dirname "$CONDA_EXE")")")
fi
# One build tree per architecture and OS release (e.g. build-amd64-ubuntu24.04),
# so different kinds of host can build from the same shared checkout at the same
# time. The release matters as much as the architecture: a DEB built on one
# Ubuntu release depends on library packages the other does not have.
arch=$(dpkg --print-architecture)
build_dir="build-$arch-$(. /etc/os-release && echo "$ID$VERSION_ID")"
artifacts="$build_dir/cpack_artifacts"
# A Jetson encodes in hardware through FFmpeg's NVMPI encoders, which the
# prebuilt FFmpeg that CMake would download does not have. Build an FFmpeg that
# has them, and the NVMPI library it loads at run time, which goes into the DEB.
cmake_jetson_args=()
if [[ -e /dev/v4l2-nvenc ]]; then
    jetson_dir="$PWD/$build_dir/jetson"
    WORK_DIR="$jetson_dir" scripts/jetson/build.sh
    # CMake installs the path it is given as is, so give it the library file
    # rather than the libnvmpi.so link to it.
    cmake_jetson_args+=(
        "-DFFMPEG_PREPARED_BINARIES=$jetson_dir/build-deps/dist/ffmpeg"
        "-DSUNSHINE_JETSON_NVMPI_LIBRARY=$(readlink -f "$jetson_dir/nvmpi-build/libnvmpi.so")"
    )
fi
# Build the Boost that Sunshine pins instead of using the host's. A host Boost
# that is new enough is accepted even when only its headers are installed, and
# the link then fails for want of the libraries.
cmake --fresh -B "$build_dir" -G Ninja -S . -DBUILD_DOCS=OFF \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DSUNSHINE_EXECUTABLE_PATH=/usr/bin/sunshine \
    -DCMAKE_DISABLE_FIND_PACKAGE_Boost=ON \
    "${cmake_cuda_args[@]}" \
    "${cmake_jetson_args[@]}" \
    "-DCMAKE_EXE_LINKER_FLAGS=-L\"$cxx_library_dir\" ${LDFLAGS:-}" \
    "-DCMAKE_IGNORE_PREFIX_PATH=$(IFS=';'; echo "${ignore_prefixes[*]}")"
ninja -C "$build_dir"
# DEB-DEFAULT names the package sunshine_<version>_<arch>.deb. Clear out DEBs
# from earlier versions so the one just built is the only match below.
rm -f "$artifacts"/*.deb
cpack -G DEB --config "./$build_dir/CPackConfig.cmake" -D CPACK_DEBIAN_FILE_NAME=DEB-DEFAULT
deb=$(echo "$artifacts"/sunshine_*_"$arch".deb)
version=$(dpkg-deb -f "$deb" Version)

# sunshine-pin carries an apt preferences file that keeps `apt upgrade` from
# replacing this local build with a sunshine package from a repository.
pin_file=99-sunshine-local.pref
pin_stage="$build_dir/sunshine-pin"
pin_deb="$artifacts/sunshine-pin_${version}_all.deb"
rm -rf "$pin_stage"
install -d -m 0755 "$pin_stage/DEBIAN" "$pin_stage/etc/apt/preferences.d"
install -m 0644 packaging/linux/deb/sunshine-local.pref \
    "$pin_stage/etc/apt/preferences.d/$pin_file"
cat >"$pin_stage/DEBIAN/control" <<EOF
Package: sunshine-pin
Source: sunshine
Version: $version
Architecture: all
Maintainer: $(dpkg-deb -f "$deb" Maintainer)
Section: utils
Priority: optional
Description: Keep apt from replacing a locally built sunshine
 Installs /etc/apt/preferences.d/$pin_file, which gives every
 repository version of the sunshine package a negative priority. A locally
 built sunshine .deb then stays installed: apt upgrade and apt full-upgrade
 will not pull a repository's sunshine over the top of it.
 .
 While this package is installed, sunshine cannot be installed from any
 repository either. The pin file is a conffile, so purge this package
 (apt-get purge sunshine-pin) to drop the pin; removing it leaves the file
 behind.
EOF
echo "/etc/apt/preferences.d/$pin_file" >"$pin_stage/DEBIAN/conffiles"
dpkg-deb --build --root-owner-group "$pin_stage" "$pin_deb"

echo "Going to install the new Sunshine DEB files..."
# Versions are commit hashes, so a newer build often sorts below the installed one.
sudo apt install -y --reinstall --allow-downgrades "./$deb" "./$pin_deb"
echo "Done."
