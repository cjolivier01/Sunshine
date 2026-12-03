# Jetson hardware-encoder build

`build.sh` detects native ARM64 Jetson hosts through `/dev/v4l2-nvenc` and
the Jetson Multimedia API. It builds the pinned `jetson-ffmpeg` NVMPI bridge,
a patched static FFmpeg, and Sunshine with the Jetson H.264/HEVC encoder.

Sunshine is built from this checkout, at the submodule revisions it pins.
FFmpeg is patched in a copy of those sources under `build-jetson/`, so the
checkout itself is not modified, and the NVMPI patch is picked to match the
pinned FFmpeg release.

Run `./scripts/jetson/build.sh`, then `probe.sh` and `install.sh`. The install
script builds and installs the DEB; the package owns `libnvmpi.so` in `/usr/lib`.

Run `./scripts/jetson/package-deb.sh` after a successful build to create a
Jetson DEB that bundles `libnvmpi.so`.

Sunshine links the patched FFmpeg statically. `libnvmpi.so` is deliberately a
runtime shared library; the patched FFmpeg codecs load it when a Jetson encoder
is selected.
