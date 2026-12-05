#!/usr/bin/env bash
set -euo pipefail

ZWRT_DIR="${1:?Usage: compute-keys.sh <zwrt_dir> <config_file>}"
CONFIG_FILE="${2:?Usage: compute-keys.sh <zwrt_dir> <config_file>}"

if [ ! -d "$ZWRT_DIR/.git" ]; then
  echo "ERROR: $ZWRT_DIR is not a git repository" >&2
  exit 1
fi

ZWRT_SHA="$(git -C "$ZWRT_DIR" rev-parse HEAD)"
ZWRT_SHORT_SHA="$(git -C "$ZWRT_DIR" rev-parse --short=8 HEAD)"

# Content-addressed git tree/blob hashes work identically even on --depth=1 clones
TOOLS_TREE="$(git -C "$ZWRT_DIR" rev-parse HEAD:tools)"
TOOLCHAIN_TREE="$(git -C "$ZWRT_DIR" rev-parse HEAD:toolchain)"
KERNEL_BLOB="$(git -C "$ZWRT_DIR" rev-parse HEAD:target/linux/generic/kernel-7.3)"
KVER_MK_BLOB="$(git -C "$ZWRT_DIR" rev-parse HEAD:include/kernel-version.mk 2>/dev/null || echo none)"
FEEDS_HASH="$(sha256sum "$ZWRT_DIR/feeds.conf.default" | cut -c1-16)"
KERNEL_HASH="$(printf '%s' "$KERNEL_BLOB" | sha256sum | cut -c1-12)"

# Extract host-tools-affecting config flags so toolchain cache always matches tools_enabled stamp
# (Note: CONFIG_IB does not affect tools/ or toolchain/, so it is intentionally excluded)
TOOLS_FLAGS_HASH="$(
  grep -E '^CONFIG_(DEVEL|CCACHE|SDK|USE_MOLD|BPF_TOOLCHAIN|BUILD_ALL_HOST_TOOLS|TARGET_INITRAMFS_COMPRESSION|GCC_|MUSL|GLIBC)' "$CONFIG_FILE" \
    | sort \
    | sha256sum \
    | cut -c1-12
)"

TOOLCHAIN_HASH="$(
  printf '%s\n%s\n%s\n%s\n%s\nubuntu-24.04-x86_64\n' \
    "$TOOLS_TREE" \
    "$TOOLCHAIN_TREE" \
    "$KERNEL_BLOB" \
    "$KVER_MK_BLOB" \
    "$TOOLS_FLAGS_HASH" \
    | sha256sum \
    | cut -c1-16
)"
TOOLCHAIN_KEY="tc-ubuntu2404-x86_64-${TOOLCHAIN_HASH}"
CONFIG_HASH="$(sha256sum "$CONFIG_FILE" | cut -c1-16)"

LINUX_MINOR="$(sed -n 's/^LINUX_VERSION-7\.3[[:space:]]*=[[:space:]]*//p' "$ZWRT_DIR/target/linux/generic/kernel-7.3" | head -n1)"
KERNEL_VERSION="7.3${LINUX_MINOR}"

echo "ZWRT_SHA=${ZWRT_SHA}"
echo "ZWRT_SHORT_SHA=${ZWRT_SHORT_SHA}"
echo "KERNEL_VERSION=${KERNEL_VERSION}"
echo "KERNEL_HASH=${KERNEL_HASH}"
echo "FEEDS_HASH=${FEEDS_HASH}"
echo "CONFIG_HASH=${CONFIG_HASH}"
echo "TOOLCHAIN_KEY=${TOOLCHAIN_KEY}"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "zwrt_sha=${ZWRT_SHA}"
    echo "zwrt_short_sha=${ZWRT_SHORT_SHA}"
    echo "kernel_version=${KERNEL_VERSION}"
    echo "kernel_hash=${KERNEL_HASH}"
    echo "feeds_hash=${FEEDS_HASH}"
    echo "config_hash=${CONFIG_HASH}"
    echo "toolchain_key=${TOOLCHAIN_KEY}"
  } >> "$GITHUB_OUTPUT"
fi
