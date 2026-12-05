# ZWRT-builder

面向 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)（ImmortalWrt 25.12 + Linux 7.3.7，中兴 ZX279133 平台）的高速 GitHub Actions 云编译仓库，默认针对 **ZTE ZXHN F7005MV3 (`zte_f7005mv3`)** 优化，使用 `ubuntu-24.04` (x86_64) Runner。

## 加速与精简架构

1. **工具链独立分层缓存（最大提速项）**
   - 将 `staging_dir/host` 与 `staging_dir/toolchain-*` 用多线程 `zstd` 打包后持久化在固定 prerelease `toolchain-cache` 中（不占用 `actions/cache` 10 GB 配额，也不会 7 天失效）。
   - 缓存 Key 基于上游 `tools/`、`toolchain/`、`target/linux/generic/kernel-7.3` 的 Git 内容哈希与工具链相关 `.config` 选项生成；统一使用固定路径 `/workdir/zwrt`，还原后自动刷新 OpenWrt top-level stamp 跳过 30+ 分钟的工具链编译。
2. **多级增量缓存**
   - `feeds/` 按 `feeds.conf.default` 哈希缓存（命中后跳过 4 个 feed 仓库克隆）。
   - `dl/` 源码包缓存 + `make download -j$(($(nproc)*2))` 并发拉取（自动排除 `dl/go-mod-cache` 避免重复缓存）。
   - 原生启用 `CONFIG_CCACHE=y`（`CCACHE_MAXSIZE=4G` + `zstd` 压缩 + `CCACHE_SLOPPINESS` 调优），内核与 C/C++ 包增量编译约 **9–14 分钟**。
   - **Go 构建与模块缓存**：针对 OpenWrt `golang-values.mk` 实际使用的 `tmp/go-build`（`GO_BUILD_CACHE_DIR`）与 `dl/go-mod-cache`（`GO_MOD_CACHE_DIR`）做独立缓存，仅在产生 Go 缓存文件时自动保存并限容清理，大幅加速 `dae`、`sing-box`、`tailscale` 等 Go 包增量编译。
3. **精简固件 + 在线 APK 可选软件源（不预置进固件）**
   - 所有可选扩展包在 `configs/optional-packages.config` 中以 `=m` 编译为独立 `.apk` 并通过 GitHub Pages 发布到 **https://nattsu39.github.io/ZWRT-builder/**，**不打入固件 SquashFS，也不在固件中预置软件源**。
   - 使用 GitHub Secret `APK_SIGNING_KEY` 持久化 EC 签名密钥，跨次编译保持公钥一致（公钥自动打包在固件 `/etc/apk/keys/public-key.pem`，同时发布于 Pages 根目录）。
4. **避坑配置**
   - 强制启用 `CONFIG_BPF_TOOLCHAIN_HOST=y`，即便后续勾选 `dae`、`mcfast` 等 eBPF 包也复用宿主机 `clang`/`llvm`，避免从零编译 `llvm-bpf`。
   - 启用 `CONFIG_AUTOREMOVE=y` 而非 `CONFIG_BUILDBOT=y`（避免连带编译数百个无关内核模块）。

## 目录结构

```text
.
├── .github/workflows/
│   ├── build-firmware.yml   # 主固件编译、Release 发布与 GitHub Pages APK 源部署
│   └── build-toolchain.yml  # 工具链缓存独立构建 / 每周巡检流水线
├── configs/
│   ├── zte_f7005mv3.config       # F7005MV3 核心配置（仅写入需要打进固件的 =y 包）
│   └── optional-packages.config  # 可选扩展包清单（全部 =m，仅发布到在线 APK 源）
└── scripts/
    ├── setup-host.sh        # 清理磁盘 + 安装精简 Ubuntu 24.04 编译依赖
    ├── compute-keys.sh      # 计算确定性缓存 Key
    ├── toolchain-cache.sh   # 工具链打包、解压与 stamp 时间戳同步
    └── stage-apk-repo.sh    # 汇总 .apk 与 packages.adb 并生成 Pages 索引页
```

## 设备端按需使用在线 APK 软件源

固件本身保持纯净，**未预置本软件源**。如需按需安装 `configs/optional-packages.config` 中的软件包，在设备 SSH 中执行：

```sh
wget -qO /etc/apk/repositories.d/zwrt-builder.list https://nattsu39.github.io/ZWRT-builder/zwrt-builder.list
apk update

# 示例：按需安装 ZTE IPTV 或 Prism 插件
apk add luci-app-zte-iptv luci-i18n-zte-iptv-zh-cn
```

如需临时移除软件源，直接删除 `/etc/apk/repositories.d/zwrt-builder.list` 即可。

## 使用方式（`gh` CLI）

```bash
# 触发 F7005MV3 编译并同步发布在线 APK 软件源
gh workflow run build-firmware.yml -R Nattsu39/ZWRT-builder

# 自定义参数（例如仅出固件、不发布在线软件源）
gh workflow run build-firmware.yml -R Nattsu39/ZWRT-builder \
  -f profile=zte_f7005mv3 \
  -f zwrt_ref=master \
  -f publish_release=true \
  -f publish_apk_repo=false \
  -f build_imagebuilder=false

# 查看构建历史与已发布固件
gh run list -R Nattsu39/ZWRT-builder
gh release list -R Nattsu39/ZWRT-builder
```
