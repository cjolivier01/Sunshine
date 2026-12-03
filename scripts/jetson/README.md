# Jetson hardware-encoder build

`build.sh` detects native ARM64 Jetson hosts through `/dev/v4l2-nvenc` and
the Jetson Multimedia API. It builds the pinned `jetson-ffmpeg` NVMPI bridge,
a patched static FFmpeg, and Sunshine with the Jetson H.264/HEVC encoder.

Run `./scripts/jetson/build.sh`, then `probe.sh` and `install.sh`.

Sunshine links the patched FFmpeg statically. `libnvmpi.so` is deliberately a
runtime shared library and `install.sh` installs it in `/usr/local/lib` before
installing Sunshine, followed by `ldconfig`.
