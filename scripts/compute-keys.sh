#!/usr/bin/env bash
set -euo pipefail

ZWRT_DIR="${1:?Usage: compute-keys.sh <zwrt_dir> <config_file> [dockerfile]}"
CONFIG_FILE="${2:?Usage: compute-keys.sh <zwrt_dir> <config_file> [dockerfile]}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DOCKERFILE="${3:-${REPO_ROOT}/docker/Dockerfile}"
COMMON_CONFIG="${REPO_ROOT}/configs/common.config"

if [ ! -d "$ZWRT_DIR/.git" ]; then
  echo "ERROR: $ZWRT_DIR is not a git repository" >&2
  exit 1
fi

git_obj_hash() {
  git -C "$ZWRT_DIR" rev-parse "HEAD:${1}" 2>/dev/null || echo "missing"
}

ZWRT_SHA="$(git -C "$ZWRT_DIR" rev-parse HEAD)"
ZWRT_SHORT_SHA="$(git -C "$ZWRT_DIR" rev-parse --short=8 HEAD)"

# Dynamically detect KERNEL_PATCHVER from target/linux/zte/Makefile (fallback: 7.3)
KERNEL_PATCHVER="$(
  sed -n 's/^KERNEL_PATCHVER[[:space:]]*:=[[:space:]]*//p' "$ZWRT_DIR/target/linux/zte/Makefile" 2>/dev/null \
    | head -n1 \
    | tr -d '[:space:]'
)"
KERNEL_PATCHVER="${KERNEL_PATCHVER:-7.3}"

KERNEL_REL_PATH=""
for candidate in \
  "target/linux/generic/kernel-${KERNEL_PATCHVER}" \
  "include/kernel-${KERNEL_PATCHVER}"; do
  if [ -f "$ZWRT_DIR/$candidate" ]; then
    KERNEL_REL_PATH="$candidate"
    break
  fi
done
if [ -z "$KERNEL_REL_PATH" ]; then
  echo "ERROR: Could not locate kernel-${KERNEL_PATCHVER} metadata file in $ZWRT_DIR" >&2
  exit 1
fi

# Content-addressed git tree/blob hashes work identically even on --depth=1 clones
TOOLS_TREE="$(git_obj_hash tools)"
TOOLCHAIN_TREE="$(git_obj_hash toolchain)"
KERNEL_BLOB="$(git_obj_hash "$KERNEL_REL_PATH")"
KVER_MK_BLOB="$(git_obj_hash include/kernel-version.mk)"
TC_BUILD_MK_BLOB="$(git_obj_hash include/toolchain-build.mk)"
HOST_BUILD_MK_BLOB="$(git_obj_hash include/host-build.mk)"
RULES_MK_BLOB="$(git_obj_hash rules.mk)"
CONFIG_BUILD_IN_BLOB="$(git_obj_hash config/Config-build.in)"
ZTE_TARGET_MK_BLOB="$(git_obj_hash target/linux/zte/Makefile)"
ZX279133_TARGET_MK_BLOB="$(git_obj_hash target/linux/zte/zx279133/target.mk)"

FEEDS_HASH="$(sha256sum "$ZWRT_DIR/feeds.conf.default" | cut -c1-16)"
KERNEL_HASH="$(printf '%s' "$KERNEL_BLOB" | sha256sum | cut -c1-12)"

# Detect whether EVERY non-comment feed entry in feeds.conf.default is pinned to an exact commit SHA (^<hex>).
# If any feed uses a floating branch/tag, workflows must NOT skip `./scripts/feeds update -a`.
FEEDS_PINNED="true"
while IFS= read -r raw_line || [ -n "$raw_line" ]; do
  line="${raw_line%%#*}"
  line="$(printf '%s' "$line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  [ -z "$line" ] && continue
  if ! printf '%s\n' "$line" | grep -Eq '^src-git(-full)?[[:space:]]+[^[:space:]]+[[:space:]]+[^[:space:]]+\^[0-9a-fA-F]{7,40}$'; then
    FEEDS_PINNED="false"
    break
  fi
done < "$ZWRT_DIR/feeds.conf.default"

# Extract host-tools & toolchain affecting config flags from both common.config and CONFIG_FILE
# (Note: CONFIG_IB does not affect tools/ or toolchain/, so it is intentionally excluded)
FLAG_FILES=("$CONFIG_FILE")
if [ -f "$COMMON_CONFIG" ] && [ "$COMMON_CONFIG" != "$CONFIG_FILE" ]; then
  FLAG_FILES+=("$COMMON_CONFIG")
fi
TOOLS_FLAGS_HASH="$(
  grep -hE '^CONFIG_(DEVEL|CCACHE|SDK|USE_MOLD|BPF_TOOLCHAIN|BUILD_ALL_HOST_TOOLS|TARGET_INITRAMFS_COMPRESSION|GCC_|MUSL|GLIBC)' "${FLAG_FILES[@]}" 2>/dev/null \
    | sort -u \
    | sha256sum \
    | cut -c1-12
)"

# Include Docker build environment definition hash so host-compiled & Docker-compiled toolchains
# never mix, and Dockerfile updates automatically trigger a clean toolchain rebuild.
if [ -f "$DOCKERFILE" ]; then
  DOCKER_ENV_HASH="$(sha256sum "$DOCKERFILE" | cut -c1-12)"
else
  DOCKER_ENV_HASH="host-fallback"
fi

TOOLCHAIN_HASH="$(
  printf '%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\ndocker-ubuntu2404-x86_64-%s\n' \
    "$TOOLS_TREE" \
    "$TOOLCHAIN_TREE" \
    "$KERNEL_PATCHVER" \
    "$KERNEL_BLOB" \
    "$KVER_MK_BLOB" \
    "$TC_BUILD_MK_BLOB" \
    "$HOST_BUILD_MK_BLOB" \
    "$RULES_MK_BLOB" \
    "$CONFIG_BUILD_IN_BLOB" \
    "$ZTE_TARGET_MK_BLOB" \
    "$ZX279133_TARGET_MK_BLOB" \
    "$TOOLS_FLAGS_HASH" \
    "$DOCKER_ENV_HASH" \
    | sha256sum \
    | cut -c1-16
)"
TOOLCHAIN_KEY="tc-ubuntu2404-x86_64-${TOOLCHAIN_HASH}"
CONFIG_HASH="$(sha256sum "$CONFIG_FILE" | cut -c1-16)"

ESCAPED_PATCHVER="${KERNEL_PATCHVER//./\\.}"
LINUX_MINOR="$(sed -n "s/^LINUX_VERSION-${ESCAPED_PATCHVER}[[:space:]]*=[[:space:]]*//p" "$ZWRT_DIR/$KERNEL_REL_PATH" | head -n1 | tr -d '[:space:]')"
KERNEL_VERSION="${KERNEL_PATCHVER}${LINUX_MINOR}"

echo "ZWRT_SHA=${ZWRT_SHA}"
echo "ZWRT_SHORT_SHA=${ZWRT_SHORT_SHA}"
echo "KERNEL_PATCHVER=${KERNEL_PATCHVER}"
echo "KERNEL_VERSION=${KERNEL_VERSION}"
echo "KERNEL_HASH=${KERNEL_HASH}"
echo "FEEDS_HASH=${FEEDS_HASH}"
echo "FEEDS_PINNED=${FEEDS_PINNED}"
echo "DOCKER_ENV_HASH=${DOCKER_ENV_HASH}"
echo "CONFIG_HASH=${CONFIG_HASH}"
echo "TOOLCHAIN_KEY=${TOOLCHAIN_KEY}"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "zwrt_sha=${ZWRT_SHA}"
    echo "zwrt_short_sha=${ZWRT_SHORT_SHA}"
    echo "kernel_patchver=${KERNEL_PATCHVER}"
    echo "kernel_version=${KERNEL_VERSION}"
    echo "kernel_hash=${KERNEL_HASH}"
    echo "feeds_hash=${FEEDS_HASH}"
    echo "feeds_pinned=${FEEDS_PINNED}"
    echo "docker_env_hash=${DOCKER_ENV_HASH}"
    echo "config_hash=${CONFIG_HASH}"
    echo "toolchain_key=${TOOLCHAIN_KEY}"
  } >> "$GITHUB_OUTPUT"
fi
