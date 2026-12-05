#!/usr/bin/env bash
set -euo pipefail

# Collect compiled firmware images and metadata for one or more profiles.
# For Wi-Fi builds (mt76 / mtwifi), tags filenames with -mt76 or -mtwifi so both
# open-source and proprietary driver builds coexist cleanly in one Release.
#
# Usage:
#   collect-artifacts.sh <zwrt_dir> <out_dir> <job_id> <profiles_csv> <wifi_mode> <multi_job>

ZWRT_DIR="${1:?Missing zwrt_dir}"
OUT_DIR="${2:?Missing out_dir}"
JOB_ID="${3:?Missing job_id}"
PROFILES_CSV="${4:?Missing profiles_csv}"
WIFI_MODE="${5:?Missing wifi_mode}"
MULTI_JOB="${6:-false}"

TARGET_DIR="${ZWRT_DIR}/bin/targets/zte/zx279133"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

IFS=',' read -r -a PROFILE_LIST <<< "$PROFILES_CSV"
shopt -s nullglob

IMG_COUNT=0

for p in "${PROFILE_LIST[@]}"; do
  MATCHED=(
    "${TARGET_DIR}"/*"${p}-"*.bin
    "${TARGET_DIR}"/*"${p}-"*.itb
  )
  if [ ${#MATCHED[@]} -eq 0 ]; then
    echo "ERROR: No firmware images found in ${TARGET_DIR} for profile '${p}'" >&2
    ls -la "$TARGET_DIR" || true
    exit 1
  fi

  for src in "${MATCHED[@]}"; do
    base="$(basename "$src")"
    dst_name="$base"
    if [ "$WIFI_MODE" = "mt76" ] || [ "$WIFI_MODE" = "mtwifi" ]; then
      # Insert -<wifi_mode> right after the profile slug, e.g.:
      # ...-zte_g7615av5-squashfs-sysupgrade.bin -> ...-zte_g7615av5-mt76-squashfs-sysupgrade.bin
      dst_name="${base/${p}-/${p}-${WIFI_MODE}-}"
    fi
    cp -av "$src" "${OUT_DIR}/${dst_name}"
    IMG_COUNT=$((IMG_COUNT + 1))
  done
done

# Collect optional ImageBuilder archive if generated
for ib in "${TARGET_DIR}"/*imagebuilder*.tar.*; do
  base="$(basename "$ib")"
  dst_name="$base"
  if [ "$WIFI_MODE" = "mt76" ] || [ "$WIFI_MODE" = "mtwifi" ]; then
    dst_name="${JOB_ID}-${base}"
  fi
  cp -av "$ib" "${OUT_DIR}/${dst_name}"
done

# Collect build metadata (prefixed by JOB_ID in multi-job runs to prevent collisions)
for meta in config.buildinfo feeds.buildinfo version.buildinfo profiles.json; do
  if [ -f "${TARGET_DIR}/${meta}" ]; then
    if [ "$MULTI_JOB" = "true" ]; then
      cp -av "${TARGET_DIR}/${meta}" "${OUT_DIR}/${JOB_ID}-${meta}"
    else
      cp -av "${TARGET_DIR}/${meta}" "${OUT_DIR}/${meta}"
    fi
  fi
done

if [ "$IMG_COUNT" -eq 0 ]; then
  echo "ERROR: Collected zero firmware images!" >&2
  exit 1
fi

(
  cd "$OUT_DIR"
  sha256sum *.bin *.itb 2>/dev/null | sort -k2 > "${JOB_ID}.sha256sums" || true
)

echo "=== Collected ${IMG_COUNT} firmware image(s) for job '${JOB_ID}' ==="
ls -lh "$OUT_DIR"
