#!/usr/bin/env bash
set -euo pipefail

# Stage OpenWrt APK package feeds into a static directory for GitHub Pages deployment.
# Usage:
#   stage-apk-repo.sh <zwrt_dir> <site_dir> <base_url> <profile> <zwrt_sha> <kernel_ver>

ZWRT_DIR="${1:?Missing zwrt_dir}"
SITE_DIR="${2:?Missing site_dir}"
BASE_URL="${3:?Missing base_url}"
PROFILE="${4:?Missing profile}"
ZWRT_SHA="${5:?Missing zwrt_sha}"
KERNEL_VER="${6:?Missing kernel_ver}"

BASE_URL="${BASE_URL%/}"
SHORT_SHA="${ZWRT_SHA:0:8}"
BUILD_TIME="$(date -u '+%Y-%m-%d %H:%M UTC')"

rm -rf "$SITE_DIR"
mkdir -p "$SITE_DIR/targets/zte/zx279133/packages" "$SITE_DIR/packages/aarch64_cortex-a53"
touch "$SITE_DIR/.nojekyll"

TARGET_PKG_DIR="$ZWRT_DIR/bin/targets/zte/zx279133/packages"
ARCH_PKG_DIR="$ZWRT_DIR/bin/packages/aarch64_cortex-a53"

if [ -d "$TARGET_PKG_DIR" ]; then
  cp -a "$TARGET_PKG_DIR/." "$SITE_DIR/targets/zte/zx279133/packages/"
fi

if [ -d "$ARCH_PKG_DIR" ]; then
  cp -a "$ARCH_PKG_DIR/." "$SITE_DIR/packages/aarch64_cortex-a53/"
fi

if [ -f "$ZWRT_DIR/public-key.pem" ]; then
  cp -a "$ZWRT_DIR/public-key.pem" "$SITE_DIR/public-key.pem"
fi

# Discover all published packages.adb indices
mapfile -t ADB_LIST < <(cd "$SITE_DIR" && find targets packages -name 'packages.adb' -type f | sort)

if [ ${#ADB_LIST[@]} -eq 0 ]; then
  echo "ERROR: No packages.adb index files found under $SITE_DIR" >&2
  exit 1
fi

# Generate ready-to-copy APK repositories list (NOT pre-installed into firmware)
REPO_LIST_FILE="$SITE_DIR/zwrt-builder.list"
: > "$REPO_LIST_FILE"
for rel in "${ADB_LIST[@]}"; do
  echo "${BASE_URL}/${rel}" >> "$REPO_LIST_FILE"
done

# Generate a clean browsable index.html
INDEX_HTML="$SITE_DIR/index.html"
{
  cat <<EOF
<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>ZWRT-builder APK Repository (${PROFILE})</title>
  <style>
    body { font-family: system-ui, -apple-system, sans-serif; max-width: 920px; margin: 2rem auto; padding: 0 1rem; line-height: 1.6; color: #1f2328; }
    h1, h2 { border-bottom: 1px solid #d0d7de; padding-bottom: .3rem; }
    code, pre { background: #f6f8fa; border-radius: 6px; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
    code { padding: .15rem .35rem; }
    pre { padding: 1rem; overflow-x: auto; }
    table { border-collapse: collapse; width: 100%; margin: 1rem 0; }
    th, td { border: 1px solid #d0d7de; padding: .5rem .75rem; text-align: left; }
    th { background: #f6f8fa; }
    .meta { color: #57606a; font-size: .95rem; }
  </style>
</head>
<body>
  <h1>ZWRT-builder APK Software Repository</h1>
  <p class="meta">
    Profile: <code>${PROFILE}</code> &middot;
    Upstream ZWRT: <a href="https://github.com/fxfall/ZWRT/commit/${ZWRT_SHA}"><code>${SHORT_SHA}</code></a> &middot;
    Linux: <code>${KERNEL_VER}</code> &middot;
    Updated: <code>${BUILD_TIME}</code>
  </p>

  <h2>按需添加软件源（固件默认未预置）</h2>
  <p>在设备 SSH 终端执行以下命令即可启用本软件源（本流水线固件已内置对应签名公钥 <code>/etc/apk/keys/public-key.pem</code>）：</p>
  <pre>wget -qO /etc/apk/repositories.d/zwrt-builder.list ${BASE_URL}/zwrt-builder.list
apk update</pre>
  <p>若刷入的是其他构建或需要单独导入公钥：</p>
  <pre>wget -qO /etc/apk/keys/zwrt-builder.pem ${BASE_URL}/public-key.pem</pre>

  <h2>软件源索引列表</h2>
  <table>
    <thead><tr><th>Feed</th><th>Index URL</th><th>APK 数量</th></tr></thead>
    <tbody>
EOF

  TOTAL_APKS=0
  for rel in "${ADB_LIST[@]}"; do
    dir_rel="$(dirname "$rel")"
    cnt="$(find "$SITE_DIR/$dir_rel" -maxdepth 1 -name '*.apk' -type f | wc -l | tr -d ' ')"
    TOTAL_APKS=$((TOTAL_APKS + cnt))
    printf '      <tr><td><code>%s</code></td><td><a href="%s">%s/%s</a></td><td>%s</td></tr>\n' \
      "$dir_rel" "$rel" "$BASE_URL" "$rel" "$cnt"
  done

  cat <<EOF
    </tbody>
  </table>
  <p class="meta">共计 <strong>${TOTAL_APKS}</strong> 个 <code>.apk</code> 软件包 · <a href="zwrt-builder.list">zwrt-builder.list</a> · <a href="public-key.pem">public-key.pem</a></p>
</body>
</html>
EOF
} > "$INDEX_HTML"

echo "=== Staged APK repository in $SITE_DIR ==="
echo "Total feeds: ${#ADB_LIST[@]}, Total .apk files: ${TOTAL_APKS}"
du -sh "$SITE_DIR"
