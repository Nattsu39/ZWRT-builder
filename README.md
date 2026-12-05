# ZWRT-builder

面向 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)（ImmortalWrt 25.12 + Linux 7.3.7，中兴 ZX279133 平台）的高速 GitHub Actions 云编译仓库，默认针对 **ZTE ZXHN F7005MV3 (`zte_f7005mv3`)** 优化，使用 `ubuntu-24.04` (x86_64) Runner。

## 加速架构

1. **工具链独立分层缓存（最大提速项）**
   - 将 `staging_dir/host` 与 `staging_dir/toolchain-*` 用多线程 `zstd` 打包后持久化在固定 prerelease `toolchain-cache` 中（不占用 `actions/cache` 10 GB 配额，也不会 7 天失效）。
   - 缓存 Key 基于上游 `tools/`、`toolchain/`、`target/linux/generic/kernel-7.3` 的 Git 内容哈希与工具链相关 `.config` 选项生成；统一使用固定路径 `/workdir/zwrt`，还原后自动刷新 OpenWrt top-level stamp 跳过 30–40 分钟的工具链编译。
   - **首次直接运行 `Build ZWRT Firmware` 即可**：检测到 `toolchain-cache` 未命中时会自动编译并上传工具链缓存，后续构建自动秒级命中。
2. **多级增量缓存**
   - `feeds/` 按 `feeds.conf.default` 哈希缓存（命中后跳过 4 个 feed 仓库克隆）。
   - `dl/` 源码包缓存 + `make download -j$(($(nproc)*2))` 并发拉取。
   - 原生启用 `CONFIG_CCACHE=y`（`CCACHE_MAXSIZE=2G` + `zstd` 压缩 + `CCACHE_SLOPPINESS` 调优），内核与用户态包增量编译约 **6–12 分钟**。
3. **避坑配置**
   - 强制启用 `CONFIG_BPF_TOOLCHAIN_HOST=y`，即便后续勾选 `dae`、`mcfast` 等 eBPF 包也复用宿主机 `clang`/`llvm`，避免从零编译 `llvm-bpf`。
   - 启用 `CONFIG_AUTOREMOVE=y` 而非 `CONFIG_BUILDBOT=y`（避免连带编译数百个无关内核模块）。
   - 编译前自动清理 Runner 冗余 SDK 释放 ~35 GB 磁盘空间。

## 目录结构

```text
.
├── .github/workflows/
│   ├── build-firmware.yml   # 主固件编译与 Release 发布流水线
│   └── build-toolchain.yml  # 工具链缓存独立构建 / 每周巡检流水线
├── configs/
│   └── zte_f7005mv3.config  # F7005MV3 种子配置（可按需取消注释加装可选插件）
└── scripts/
    ├── setup-host.sh        # 清理磁盘 + 安装精简 Ubuntu 24.04 编译依赖
    ├── compute-keys.sh      # 计算确定性缓存 Key
    └── toolchain-cache.sh   # 工具链打包、解压与 stamp 时间戳同步
```

## 使用方式（`gh` CLI）

### 1. 触发 F7005MV3 固件编译
```bash
gh workflow run build-firmware.yml -R Nattsu39/ZWRT-builder
```

### 2. 指定上游分支/提交或同时生成 ImageBuilder
```bash
gh workflow run build-firmware.yml -R Nattsu39/ZWRT-builder \
  -f profile=zte_f7005mv3 \
  -f zwrt_ref=master \
  -f publish_release=true \
  -f build_imagebuilder=false
```

### 3. 仅预先构建/刷新工具链缓存
```bash
gh workflow run build-toolchain.yml -R Nattsu39/ZWRT-builder
```

### 4. 查看运行状态与下载产物
```bash
gh run list -R Nattsu39/ZWRT-builder
gh run watch -R Nattsu39/ZWRT-builder
gh release list -R Nattsu39/ZWRT-builder
```

## 自定义软件包

编辑 `configs/zte_f7005mv3.config`（例如取消注释 `CONFIG_PACKAGE_luci-app-zte-iptv=y` 或 `CONFIG_PACKAGE_luci-app-prism=y`），推送到 `main` 分支即会自动触发重新编译。
