#!/bin/bash
set -euo pipefail

if [[ "${EUID}" -eq 0 ]]; then
    apt_get=(apt-get)
else
    apt_get=(sudo apt-get)
fi

# Ubuntu's packaged Node.js can be older than the minimum required by Vite.
curl -fsSL https://deb.nodesource.com/setup_22.x | bash -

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
    graphviz \
    libayatana-appindicator3-dev \
    libcap-dev \
    libcurl4-openssl-dev \
    libdrm-dev \
    libevdev-dev \
    libgbm-dev \
    libminiupnpc-dev \
    libnotify-dev \
    libnuma-dev \
    libopus-dev \
    libpipewire-0.3-dev \
    libpulse-dev \
    libssl-dev \
    libsystemd-dev \
    libudev-dev \
    libva-dev \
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
    python3-setuptools \
    systemd \
    systemd-dev \
    udev \
    wget \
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
