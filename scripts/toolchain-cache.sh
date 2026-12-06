#!/usr/bin/env bash
set -euo pipefail

# Helper to pack or restore OpenWrt tools + toolchain cache cleanly.
# Usage:
#   toolchain-cache.sh pack    <zwrt_dir> <out_tar_zst>
#   toolchain-cache.sh restore <zwrt_dir> <in_tar_zst>
#   toolchain-cache.sh touch   <zwrt_dir>

ACTION="${1:?Usage: toolchain-cache.sh <pack|restore|touch> <zwrt_dir> [tarball]}"
ZWRT_DIR="${2:?Missing zwrt_dir}"
TARBALL="${3:-}"

resolve_stamps() {
  local tmp_mk
  tmp_mk="$(mktemp)"
  cat > "$tmp_mk" <<'EOF'
include Makefile
print-zwrt-stamps:
	@echo "TOOLS_STAMP=$(tools/stamp-compile)"
	@echo "TC_STAMP=$(toolchain/stamp-compile)"
EOF
  make -C "$ZWRT_DIR" -r -s -f "$tmp_mk" OPENWRT_BUILD=1 print-zwrt-stamps 2>/dev/null \
    | grep -E '^(TOOLS_STAMP|TC_STAMP)='
  rm -f "$tmp_mk"
}

case "$ACTION" in
  pack)
    : "${TARBALL:?Missing output tarball path}"
    TOOLS_STAMP=""
    TC_STAMP=""
    eval "$(resolve_stamps)"
    if [ -z "$TOOLS_STAMP" ] || [ -z "$TC_STAMP" ]; then
      echo "ERROR: Failed to resolve OpenWrt tools/toolchain stamp paths" >&2
      exit 1
    fi
    echo "Resolved TOOLS_STAMP=${TOOLS_STAMP}"
    echo "Resolved TC_STAMP=${TC_STAMP}"
    mkdir -p "$(dirname "$TOOLS_STAMP")" "$(dirname "$TC_STAMP")"
    touch "$TOOLS_STAMP" "$TC_STAMP"

    echo "=== Packing staging_dir/host and staging_dir/toolchain-* ==="
    tar -C "$ZWRT_DIR" -I 'zstd -T0 -9' -cf "$TARBALL" \
      staging_dir/host \
      staging_dir/toolchain-*
    ls -lh "$TARBALL"
    ;;

  restore)
    : "${TARBALL:?Missing input tarball path}"
    echo "=== Extracting toolchain cache into $ZWRT_DIR ==="
    tar -C "$ZWRT_DIR" -I 'zstd -d -T0' -xf "$TARBALL"
    ;;

  touch)
    echo "=== Refreshing staging_dir stamp timestamps ==="
    cd "$ZWRT_DIR"
    # Ensure build_dir/host/stamp and tools/include headers stay synced when .prepared is refreshed
    mkdir -p build_dir/host/stamp staging_dir/host/include/sys
    if [ -d tools/include ]; then
      cp -f tools/include/*.h staging_dir/host/include/ 2>/dev/null || true
      cp -f tools/include/sys/*.h staging_dir/host/include/sys/ 2>/dev/null || true
    fi
    touch staging_dir/host/.prepared
    find staging_dir/host/stamp -type f -exec touch {} +
    for tc_dir in staging_dir/toolchain-*; do
      [ -d "$tc_dir" ] || continue
      [ -f "$tc_dir/info.mk" ] && touch "$tc_dir/info.mk"
      [ -d "$tc_dir/stamp" ] && find "$tc_dir/stamp" -type f -exec touch {} +
    done
    # Ensure top-level stamps are strictly newer than tmp/.build and git checkout files
    sleep 1
    touch staging_dir/host/stamp/.tools_compile_*
    touch staging_dir/toolchain-*/stamp/.toolchain_compile

    TOOLS_STAMP=""
    TC_STAMP=""
    eval "$(resolve_stamps)"
    if [ -n "$TOOLS_STAMP" ] && [ -f "$TOOLS_STAMP" ] && [ -n "$TC_STAMP" ] && [ -f "$TC_STAMP" ]; then
      echo "[OK] Exact top-level stamps matched:"
      echo "  - $TOOLS_STAMP"
      echo "  - $TC_STAMP"
    else
      echo "[WARN] Stamp suffix differs from cached tools_enabled; missing tools will compile incrementally."
      echo "  Expected TOOLS_STAMP: $TOOLS_STAMP"
      echo "  Expected TC_STAMP:    $TC_STAMP"
    fi
    ;;

  *)
    echo "Unknown action: $ACTION" >&2
    exit 1
    ;;
esac
