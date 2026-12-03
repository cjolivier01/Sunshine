# Jetson hardware-encoder build

On a Jetson, `./build_deb.sh` builds and installs a Sunshine DEB that encodes
H.264 and HEVC on the hardware encoder. Nothing in this directory has to be
run by hand.

Sunshine's Jetson encoder goes through FFmpeg's NVMPI encoders, which the
prebuilt FFmpeg that the build would otherwise download does not have. When
`/dev/v4l2-nvenc` exists, `build_deb.sh` therefore runs `build.sh` first. It
needs the Jetson Multimedia API (`nvidia-l4t-jetson-multimedia-api`) and
builds, in the `jetson/` directory of the build tree:

- the pinned `jetson-ffmpeg` NVMPI bridge, `libnvmpi.so`;
- a static FFmpeg with the NVMPI encoders.

`build_deb.sh` then builds Sunshine as on any other host, linking that FFmpeg
and packaging `libnvmpi.so` in the DEB.

FFmpeg is built from the revision this checkout pins. It is patched in a copy
of those sources, so the checkout itself is not modified, and the NVMPI patch
is picked to match the pinned FFmpeg release. It is rebuilt only when one of
its inputs changes.

Sunshine links the patched FFmpeg statically. `libnvmpi.so` is deliberately a
runtime shared library; the patched FFmpeg codecs load it when a Jetson encoder
is selected.

This FFmpeg has the Jetson encoders only. It has no libx264, so a Jetson build
cannot fall back to software encoding when the hardware encoder is unavailable.

Sunshine logs the encoders it settled on when it starts and when a client
connects:

    Info: Found H.264 encoder: h264_nvmpi [jetson]
    Info: Found HEVC encoder: hevc_nvmpi [jetson]
