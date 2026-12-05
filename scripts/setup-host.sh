#!/usr/bin/env bash
set -euo pipefail

echo "=== Disk space before cleanup ==="
df -h /

echo "=== Freeing disk space on GitHub Actions x86_64 runner ==="
sudo rm -rf \
  /usr/share/dotnet \
  /usr/local/lib/android \
  /opt/ghc \
  /opt/hostedtoolcache/CodeQL \
  /usr/local/share/boost \
  /usr/local/.ghcup

echo "=== Disk space after cleanup ==="
df -h /

echo "=== Installing Ubuntu 24.04 x86_64 build dependencies ==="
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
