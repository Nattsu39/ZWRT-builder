#!/usr/bin/env bash
set -euo pipefail

# Resolve and install external OpenWrt package repositories into $ZWRT_DIR/package/custom/.
#
# Subcommands:
#   sync-external-packages.sh resolve <manifest_file>
#     Resolves every entry in <manifest_file> to an exact 40-char commit SHA, prints
#     summary info, and writes `external_pkgs_lock` (compact JSON) + `external_pkgs_hash`
#     to $GITHUB_OUTPUT when running in GitHub Actions.
#
#   sync-external-packages.sh install <zwrt_dir> <manifest_file> [lock_json]
#     Clones each repository at its pinned commit SHA (from [lock_json] if provided,
#     otherwise resolved live from <manifest_file>) and copies all OpenWrt package
#     directories into <zwrt_dir>/package/custom/<pkg_dir>, skipping non-OpenWrt
#     subdirectories such as unit tests (`tests/`).

SUBCMD="${1:?Usage: sync-external-packages.sh <resolve|install> ...}"
shift

is_openwrt_pkg_makefile() {
  local mf="$1"
  [ -f "$mf" ] || return 1
  grep -Eq '(BuildPackage|KernelPackage|BuildFirmware|luci\.mk)' "$mf"
}

retry_cmd() {
  local attempts=3
  local delay=3
  local i=1
  while true; do
    if "$@"; then
      return 0
    fi
    if [ "$i" -ge "$attempts" ]; then
      return 1
    fi
    echo "[WARN] Command failed (attempt ${i}/${attempts}), retrying in ${delay}s: $*" >&2
    sleep "$delay"
    i=$((i + 1))
    delay=$((delay * 2))
  done
}

resolve_ref_sha() {
  local url="$1"
  local ref="${2:-HEAD}"

  if printf '%s\n' "$ref" | grep -Eq '^[0-9a-fA-F]{40}$'; then
    printf '%s\n' "$ref" | tr '[:upper:]' '[:lower:]'
    return 0
  fi

  local ls_out=""
  if ! ls_out="$(retry_cmd git ls-remote "$url")"; then
    echo "ERROR: git ls-remote failed for ${url}" >&2
    return 1
  fi

  local sha=""
  if [ "$ref" = "HEAD" ] || [ -z "$ref" ]; then
    sha="$(printf '%s\n' "$ls_out" | awk '$2 == "HEAD" { print $1; exit }')"
  else
    for candidate in "refs/heads/${ref}" "refs/tags/${ref}^{}" "refs/tags/${ref}" "${ref}"; do
      sha="$(printf '%s\n' "$ls_out" | awk -v c="$candidate" '$2 == c { print $1; exit }')"
      [ -n "$sha" ] && break
    done
  fi

  # Fallback for short commit SHAs not advertised directly as ref names
  if [ -z "$sha" ] && printf '%s\n' "$ref" | grep -Eq '^[0-9a-fA-F]{7,39}$'; then
    local tmp_probe
    tmp_probe="$(mktemp -d)"
    git -C "$tmp_probe" init -q
    git -C "$tmp_probe" remote add origin "$url"
    if retry_cmd git -C "$tmp_probe" fetch -q --depth=1 origin "$ref" 2>/dev/null; then
      sha="$(git -C "$tmp_probe" rev-parse FETCH_HEAD)"
    fi
    rm -rf "$tmp_probe"
  fi

  if ! printf '%s\n' "$sha" | grep -Eq '^[0-9a-fA-F]{40}$'; then
    echo "ERROR: Could not resolve ref '${ref}' from ${url}" >&2
    return 1
  fi
  printf '%s\n' "$sha" | tr '[:upper:]' '[:lower:]'
}

parse_and_resolve_manifest() {
  local manifest="$1"
  local tmp_tsv
  tmp_tsv="$(mktemp)"

  if [ -f "$manifest" ]; then
    while IFS= read -r raw_line || [ -n "$raw_line" ]; do
      local line="${raw_line%%#*}"
      line="$(printf '%s' "$line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
      [ -z "$line" ] && continue

      local name="" url="" ref="" extra=""
      read -r name url ref extra <<< "$line"
      if [ -z "$name" ] || [ -z "$url" ] || [ -n "$extra" ]; then
        echo "ERROR: Invalid entry in ${manifest}: '${raw_line}' (expected: <name> <git_url> [ref])" >&2
        rm -f "$tmp_tsv"
        return 1
      fi
      if ! printf '%s\n' "$name" | grep -Eq '^[A-Za-z0-9._-]+$'; then
        echo "ERROR: Invalid repository alias '${name}' in ${manifest}" >&2
        rm -f "$tmp_tsv"
        return 1
      fi
      ref="${ref:-HEAD}"
      local sha
      sha="$(resolve_ref_sha "$url" "$ref")" || {
        rm -f "$tmp_tsv"
        return 1
      }
      printf '%s\t%s\t%s\t%s\n' "$name" "$url" "$ref" "$sha" >> "$tmp_tsv"
    done < "$manifest"
  fi

  python3 - "$tmp_tsv" <<'PY'
import json, sys
from pathlib import Path

rows = []
for raw in Path(sys.argv[1]).read_text(encoding="utf-8").splitlines():
    if not raw.strip():
        continue
    name, url, ref, sha = raw.split("\t")
    rows.append({"name": name, "url": url, "ref": ref, "sha": sha})

print(json.dumps(rows, ensure_ascii=False, separators=(",", ":")))
PY
  rm -f "$tmp_tsv"
}

case "$SUBCMD" in
  resolve)
    MANIFEST="${1:?Usage: sync-external-packages.sh resolve <manifest_file>}"
    LOCK_JSON="$(parse_and_resolve_manifest "$MANIFEST")"
    if [ "$LOCK_JSON" = "[]" ]; then
      EXT_HASH="none"
      echo "[INFO] No external package repositories configured in ${MANIFEST}."
    else
      EXT_HASH="$(printf '%s' "$LOCK_JSON" | sha256sum | cut -c1-16)"
      echo "=== Resolved external OpenWrt package repositories (hash=${EXT_HASH}) ==="
      python3 - "$LOCK_JSON" <<'PY'
import json, sys
for item in json.loads(sys.argv[1]):
    print(f"  - {item['name']}: {item['url']} ({item['ref']} -> {item['sha'][:8]})")
PY
    fi

    if [ -n "${GITHUB_OUTPUT:-}" ]; then
      {
        echo "external_pkgs_lock=${LOCK_JSON}"
        echo "external_pkgs_hash=${EXT_HASH}"
      } >> "$GITHUB_OUTPUT"
    fi
    ;;

  install)
    ZWRT_DIR="${1:?Usage: sync-external-packages.sh install <zwrt_dir> <manifest_file> [lock_json]}"
    MANIFEST="${2:?Usage: sync-external-packages.sh install <zwrt_dir> <manifest_file> [lock_json]}"
    LOCK_JSON="${3:-}"

    if [ ! -d "$ZWRT_DIR" ]; then
      echo "ERROR: ZWRT directory does not exist: ${ZWRT_DIR}" >&2
      exit 1
    fi

    if [ -z "$LOCK_JSON" ]; then
      LOCK_JSON="$(parse_and_resolve_manifest "$MANIFEST")"
    fi

    if [ "$LOCK_JSON" = "[]" ]; then
      echo "[INFO] No external packages to install."
      exit 0
    fi

    DEST_ROOT="${ZWRT_DIR}/package/custom"
    mkdir -p "$DEST_ROOT"

    TMP_WORK="$(mktemp -d)"
    trap 'rm -rf "$TMP_WORK"' EXIT

    mapfile -t ENTRIES < <(
      python3 - "$LOCK_JSON" <<'PY'
import json, sys
for item in json.loads(sys.argv[1]):
    print(f"{item['name']}\t{item['url']}\t{item.get('ref', 'HEAD')}\t{item['sha']}")
PY
    )

    for entry in "${ENTRIES[@]}"; do
      [ -n "$entry" ] || continue
      IFS=$'\t' read -r name url ref sha <<< "$entry"
      repo_tmp="${TMP_WORK}/${name}"
      mkdir -p "$repo_tmp"

      echo "=== Fetching external package repo '${name}' (${url} @ ${sha:0:8}) ==="
      git -C "$repo_tmp" init -q
      git -C "$repo_tmp" remote add origin "$url"
      retry_cmd git -C "$repo_tmp" fetch -q --depth=1 origin "$sha"
      git -C "$repo_tmp" checkout -q --detach FETCH_HEAD

      INSTALLED_PKGS=()
      if is_openwrt_pkg_makefile "${repo_tmp}/Makefile"; then
        pkg_dest="${DEST_ROOT}/${name}"
        rm -rf "$pkg_dest"
        mkdir -p "$pkg_dest"
        tar -C "$repo_tmp" --exclude='.git' -cf - . | tar -C "$pkg_dest" -xf -
        INSTALLED_PKGS+=("$name")
      else
        scan_pkg_dirs() {
          local base="$1"
          local depth="$2"
          [ "$depth" -le 2 ] || return 0
          local d
          for d in "$base"/*; do
            [ -d "$d" ] || continue
            [ "$(basename "$d")" = ".git" ] && continue
            if is_openwrt_pkg_makefile "${d}/Makefile"; then
              printf '%s\n' "$d"
            elif [ "$depth" -lt 2 ]; then
              scan_pkg_dirs "$d" $((depth + 1))
            fi
          done
        }
        while IFS= read -r pkg_dir; do
          [ -n "$pkg_dir" ] || continue
          pkg_name="$(basename "$pkg_dir")"
          pkg_dest="${DEST_ROOT}/${pkg_name}"
          rm -rf "$pkg_dest"
          cp -a "$pkg_dir" "$pkg_dest"
          rm -rf "${pkg_dest}/.git"
          INSTALLED_PKGS+=("$pkg_name")
        done < <(scan_pkg_dirs "$repo_tmp" 1)
      fi

      if [ ${#INSTALLED_PKGS[@]} -eq 0 ]; then
        echo "ERROR: No valid OpenWrt package Makefiles found in ${name} (${url} @ ${sha})" >&2
        exit 1
      fi

      echo "[OK] Installed ${name}@${sha:0:8} -> package/custom/{${INSTALLED_PKGS[*]}}"
    done
    ;;

  *)
    echo "ERROR: Unknown subcommand '${SUBCMD}' (expected 'resolve' or 'install')" >&2
    exit 1
    ;;
esac
