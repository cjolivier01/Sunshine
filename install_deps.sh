#!/bin/bash
set -euo pipefail

if [[ "${EUID}" -eq 0 ]]; then
    as_root=()
else
    as_root=(sudo)
fi
apt_get=("${as_root[@]}" apt-get)

# The NodeSource setup script is fetched with curl, which a fresh install lacks.
if ! command -v curl >/dev/null 2>&1; then
    "${apt_get[@]}" update
    "${apt_get[@]}" install -y ca-certificates curl
fi

# Ubuntu's packaged Node.js can be older than the minimum required by Vite.
# The setup script configures apt itself, so it has to run as root.
curl -fsSL https://deb.nodesource.com/setup_22.x | "${as_root[@]}" bash -

"${apt_get[@]}" update
"${apt_get[@]}" install -y \
    appstream \
    appstream-util \
    bison \
    build-essential \
    cmake \
    desktop-file-utils \
    doxygen \
    file \
    flex \
    gcc-13 \
    g++-13 \
    gcc-14 \
    g++-14 \
    git \
    glslang-tools \
    graphviz \
    imagemagick \
    libcap-dev \
    libcurl4-openssl-dev \
    libdrm-dev \
    libevdev-dev \
    libgbm-dev \
    libminiupnpc-dev \
    libnuma-dev \
    libopus-dev \
    libpipewire-0.3-dev \
    libpulse-dev \
    libssl-dev \
    libsystemd-dev \
    libudev-dev \
    libva-dev \
    libvulkan-dev \
    libwayland-dev \
    libx11-dev \
    libxcb-shm0-dev \
    libxcb-xfixes0-dev \
    libxcb1-dev \
    libxfixes-dev \
    libxrandr-dev \
    libxtst-dev \
    ninja-build \
    nodejs \
    python3-jinja2 \
    qt6-base-dev \
    qt6-svg-dev \
    systemd \
    systemd-dev \
    udev \
    wget \
    xauth \
    xvfb

# CUDA Toolkit is installed separately by NVIDIA. Skip this when nvcc is
# already present; otherwise install the distro's CUDA package if available.
if ! command -v nvcc >/dev/null 2>&1; then
    if apt-cache show cuda-toolkit-13-2 >/dev/null 2>&1; then
        "${apt_get[@]}" install -y cuda-toolkit-13-2
    else
        echo "CUDA Toolkit not found in apt sources. Install it from NVIDIA before building with CUDA." >&2
    fi
fi
