#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ "${1:-}" != "--skip-disk-clean" ]; then
  bash "${SCRIPT_DIR}/free-disk.sh"
fi

echo "=== Installing Ubuntu 24.04 x86_64 build dependencies (host fallback) ==="
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -y
sudo apt-get install -y --no-install-recommends \
  aria2 \
  autoconf \
  automake \
  autopoint \
  bison \
  build-essential \
  bzip2 \
  ccache \
  clang \
  cmake \
  cpio \
  curl \
  device-tree-compiler \
  file \
  flex \
  gawk \
  gettext \
  git \
  gperf \
  help2man \
  intltool \
  libelf-dev \
  libglib2.0-dev \
  libgmp-dev \
  libltdl-dev \
  libmpc-dev \
  libmpfr-dev \
  libncurses-dev \
  libpython3-dev \
  libreadline-dev \
  libssl-dev \
  libtool \
  libyaml-dev \
  lld \
  llvm \
  ninja-build \
  p7zip-full \
  patch \
  pkgconf \
  python3 \
  python3-ply \
  python3-pyelftools \
  python3-setuptools \
  re2c \
  rsync \
  squashfs-tools \
  swig \
  texinfo \
  time \
  unzip \
  wget \
  xxd \
  xz-utils \
  zlib1g-dev \
  zstd
sudo apt-get clean
sudo rm -rf /var/lib/apt/lists/*
