#!/usr/bin/env bash
set -euo pipefail

# Prepare build environment on GitHub Actions x86_64 runner:
#   1. Free ~35 GB disk space on host runner FIRST (critical before pulling images / building).
#   2. Pull prebuilt Docker build image from GHCR (~10-15s vs 2+ min apt-get install).
#   3. Automatically fall back to host apt-get install if Docker image is not yet available.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="${BUILD_IMAGE:?Missing BUILD_IMAGE env var}"
PREFER_DOCKER="${PREFER_DOCKER:-true}"

bash "${SCRIPT_DIR}/free-disk.sh"

USE_DOCKER="false"
if [ "$PREFER_DOCKER" = "true" ] && command -v docker >/dev/null 2>&1; then
  echo "=== Pulling prebuilt Docker build environment: ${IMAGE} ==="
  if docker pull "$IMAGE"; then
    echo "[OK] Using prebuilt Docker build environment (${IMAGE})."
    USE_DOCKER="true"
  else
    echo "[WARN] Failed to pull ${IMAGE}; falling back to host apt-get install."
  fi
fi

if [ "$USE_DOCKER" != "true" ]; then
  bash "${SCRIPT_DIR}/setup-host.sh" --skip-disk-clean
fi

if [ -n "${GITHUB_ENV:-}" ]; then
  echo "USE_DOCKER=${USE_DOCKER}" >> "$GITHUB_ENV"
fi
echo "USE_DOCKER=${USE_DOCKER}"
