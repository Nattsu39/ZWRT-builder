#!/usr/bin/env python3
"""Generate (and optionally verify) /etc/apk/repositories.d/zwrt-builder.list at build time.

Derives the exact active APK package feeds from OpenWrt's resolved `.config` and
`tmp/.packageinfo` before `make` runs, so that `$ZWRT_DIR/files/etc/apk/repositories.d/zwrt-builder.list`
is embedded directly into all compiled firmware images (`squashfs-sysupgrade.bin` and `initramfs.itb`)
without referencing empty feeds that would 404 on GitHub Pages.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

CONFIG_PKG_RE = re.compile(r"^CONFIG_PACKAGE_([^=]+)=[ym]$")


def parse_enabled_packages(config_path: Path) -> set[str]:
    """Return all package names enabled with =y or =m in an OpenWrt .config file."""
    enabled: set[str] = set()
    for raw in config_path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        m = CONFIG_PKG_RE.match(line)
        if m:
            enabled.add(m.group(1))
    return enabled


def parse_feed_from_makefile(src_makefile: str) -> str | None:
    """Map a Source-Makefile path from tmp/.packageinfo to its APK feed name."""
    parts = Path(src_makefile).parts
    if len(parts) >= 2 and parts[0] == "feeds":
        return parts[1]
    if len(parts) >= 3 and parts[0] == "package" and parts[1] == "feeds":
        return parts[2]
    if len(parts) >= 1 and parts[0] == "package":
        return "base"
    return None


def detect_active_arch_feeds(packageinfo_path: Path, enabled_pkgs: set[str]) -> list[str]:
    """Return sorted feed names under packages/<arch>/ that have >=1 enabled non-kernel package."""
    feeds: set[str] = set()
    current_makefile = ""
    pkg_name = ""
    category = ""

    def flush_pkg() -> None:
        if not pkg_name or pkg_name not in enabled_pkgs:
            return
        if (
            pkg_name.startswith("kmod-")
            or category == "Kernel modules"
            or current_makefile.startswith("target/linux/")
        ):
            return
        feed = parse_feed_from_makefile(current_makefile)
        if feed:
            feeds.add(feed)

    for raw in packageinfo_path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.rstrip("\r\n")
        if not line:
            flush_pkg()
            pkg_name = ""
            category = ""
            continue
        if line.startswith("Source-Makefile:"):
            flush_pkg()
            pkg_name = ""
            category = ""
            current_makefile = line.split(":", 1)[1].strip()
        elif line.startswith("Package:"):
            flush_pkg()
            pkg_name = line.split(":", 1)[1].strip()
            category = ""
        elif line.startswith("Category:"):
            category = line.split(":", 1)[1].strip()

    flush_pkg()
    feeds.add("base")
    return sorted(feeds)


def build_repo_lines(
    base_url: str,
    arch_feeds: list[str],
    target_path: str,
    arch: str,
    wifi_mode: str,
) -> list[str]:
    """Format zwrt-builder.list lines matching build-pages-site.py ordering."""
    base = base_url.rstrip("/")
    lines = [
        "# ZWRT-builder online APK repository (pre-configured at build time)",
        f"# Portal: {base}/",
    ]
    for feed in sorted(arch_feeds):
        lines.append(f"{base}/packages/{arch}/{feed}/packages.adb")

    target_url = f"{base}/targets/{target_path}/packages/packages.adb"
    if wifi_mode == "mtwifi":
        lines.append(
            "# Target kmod feed disabled on proprietary mtwifi builds (different kernel vermagic);"
        )
        lines.append("# userspace and LuCI feeds above remain safe to install.")
        lines.append(f"# {target_url}")
    else:
        lines.append(target_url)
    return lines


def verify_against_bin(
    zwrt_dir: Path,
    list_path: Path,
    base_url: str,
    target_path: str,
    arch: str,
    wifi_mode: str,
) -> int:
    """Verify that active URLs in zwrt-builder.list match actual packages.adb dirs under bin/."""
    base = base_url.rstrip("/")
    actual_rel_paths: set[str] = set()

    target_adb = zwrt_dir / "bin" / "targets" / target_path / "packages" / "packages.adb"
    if target_adb.is_file() and wifi_mode != "mtwifi":
        actual_rel_paths.add(f"targets/{target_path}/packages/packages.adb")

    arch_dir = zwrt_dir / "bin" / "packages" / arch
    if arch_dir.is_dir():
        for adb in arch_dir.glob("*/packages.adb"):
            actual_rel_paths.add(f"packages/{arch}/{adb.parent.name}/packages.adb")

    configured_rel_paths: set[str] = set()
    prefix = f"{base}/"
    for raw in list_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith(prefix):
            configured_rel_paths.add(line[len(prefix) :])

    missing = sorted(actual_rel_paths - configured_rel_paths)
    extra = sorted(configured_rel_paths - actual_rel_paths)
    if not missing and not extra:
        print(f"[OK] Verified {list_path} matches all {len(actual_rel_paths)} built packages.adb feeds.")
        return 0

    if missing:
        print(f"[WARN] Feeds built in bin/ but absent from {list_path}: {missing}", file=sys.stderr)
    if extra:
        print(f"[WARN] Feeds in {list_path} not present in bin/: {extra}", file=sys.stderr)
    return 1


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--zwrt-dir", required=True, help="Path to ZWRT buildroot directory")
    ap.add_argument("--base-url", required=True, help="GitHub Pages base URL")
    ap.add_argument("--wifi", default="none", choices=("none", "mt76", "mtwifi"))
    ap.add_argument("--target", default="zte/zx279133", help="Target/subtarget path")
    ap.add_argument("--arch", default="aarch64_cortex-a53", help="OpenWrt package architecture")
    ap.add_argument("--config", default="", help="Path to .config (default: <zwrt_dir>/.config)")
    ap.add_argument(
        "--out",
        default="",
        help="Output path (default: <zwrt_dir>/files/etc/apk/repositories.d/zwrt-builder.list)",
    )
    ap.add_argument(
        "--verify",
        default="",
        help="Verify existing zwrt-builder.list against built bin/ packages.adb feeds",
    )
    args = ap.parse_args()

    zwrt_dir = Path(args.zwrt_dir)
    if args.verify:
        return verify_against_bin(
            zwrt_dir=zwrt_dir,
            list_path=Path(args.verify),
            base_url=args.base_url,
            target_path=args.target,
            arch=args.arch,
            wifi_mode=args.wifi,
        )

    config_path = Path(args.config) if args.config else zwrt_dir / ".config"
    packageinfo_path = zwrt_dir / "tmp" / ".packageinfo"
    out_path = (
        Path(args.out)
        if args.out
        else zwrt_dir / "files" / "etc" / "apk" / "repositories.d" / "zwrt-builder.list"
    )

    if not config_path.is_file():
        print(f"ERROR: Missing .config at {config_path}", file=sys.stderr)
        return 1
    if not packageinfo_path.is_file():
        print(f"ERROR: Missing tmp/.packageinfo at {packageinfo_path}", file=sys.stderr)
        return 1

    enabled_pkgs = parse_enabled_packages(config_path)
    arch_feeds = detect_active_arch_feeds(packageinfo_path, enabled_pkgs)
    lines = build_repo_lines(
        base_url=args.base_url,
        arch_feeds=arch_feeds,
        target_path=args.target,
        arch=args.arch,
        wifi_mode=args.wifi,
    )

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    out_path.chmod(0o644)

    print(f"=== Generated {out_path} (wifi={args.wifi}, feeds={len(arch_feeds)}) ===")
    for line in lines:
        print(f"  {line}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
