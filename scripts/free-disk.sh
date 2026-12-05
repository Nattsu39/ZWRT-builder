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
