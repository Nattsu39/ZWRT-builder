# syntax=docker/dockerfile:1.7
# Prebuilt Ubuntu 24.04 (x86_64) build environment for fxfall/ZWRT (ImmortalWrt 25.12 + Linux 7.3)
FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive

LABEL org.opencontainers.image.title="ZWRT Build Environment (Ubuntu 24.04 x86_64)" \
      org.opencontainers.image.description="Preinstalled OpenWrt/ImmortalWrt/ZWRT compilation dependencies for fast CI & local builds" \
      org.opencontainers.image.source="https://github.com/Nattsu39/ZWRT-builder" \
      org.opencontainers.image.licenses="GPL-2.0-only"

RUN apt-get update -y && \
    apt-get install -y --no-install-recommends \
      aria2 \
      autoconf \
      automake \
      autopoint \
      bison \
      build-essential \
      bzip2 \
      ca-certificates \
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
      jq \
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
      locales \
      ninja-build \
      openssh-client \
      p7zip-full \
      patch \
      perl \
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
      zstd && \
    locale-gen en_US.UTF-8 && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

# Allow git operations regardless of host UID mapping
RUN git config --system --add safe.directory '*'

# Create default non-root user for local interactive usage (CI overrides with --user host UID:GID)
RUN groupadd -g 1001 builder && \
    useradd -m -u 1001 -g 1001 -s /bin/bash builder && \
    mkdir -p /workdir && \
    chown -R builder:builder /workdir

# Smoke-test critical OpenWrt / Linux 7.3 / ZWRT host prerequisites at image build time
RUN set -eux; \
    gcc --version; \
    g++ --version; \
    clang --version; \
    llvm-strip --version; \
    dtc --version; \
    ccache --version; \
    zstd --version; \
    python3 -c 'import elftools, ply, setuptools'; \
    perl -MData::Dumper -MFindBin -MFile::Copy -MFile::Compare -MThread::Queue -MIPC::Cmd -e 1

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=UTC

WORKDIR /workdir
USER builder
CMD ["/bin/bash"]
