# RTL9617C-CI

面向 **Realtek RTL9617C / Taurus** 系列 10G PON 光猫的 **ImmortalWrt（Linux 6.18）** 自动化云编译仓库。

## 核心特性

- **源码底座**：跟踪 [`crysister/rtl9617c-immortalwrt`](https://github.com/crysister/rtl9617c-immortalwrt)（`taurus/generic`，Linux 6.18，四核 ARM64 Cortex-A55 + AES）
- **默认主题与仪表盘**：从源码原生编译集成 [**MaoFan（猫点饭）**](https://github.com/huladabang/luci-theme-maofan) 四件套（`maofan-data`、`luci-app-maofan`、`luci-theme-maofan`、`maofan-stun`），首次开机自动设为默认主题并启动数据采集器
- **默认集成 Honk eBPF 透明代理**：集成 [`daeuniverse/honk`](https://github.com/daeuniverse/honk)（通过 [`kenzok8/openwrt-honk`](https://github.com/kenzok8/openwrt-honk) 打包 `honk` 核心 + **Doona** Web 界面 + `luci-app-honk` 中文管理页 + `v2ray-geoip`/`v2ray-geosite`），并在 Linux 6.18 内核中默认开启 `CONFIG_KERNEL_DEBUG_INFO_BTF`、`CONFIG_KERNEL_CGROUP_BPF`、`CONFIG_KERNEL_BPF_EVENTS`、`CONFIG_KERNEL_XDP_SOCKETS` 及 `DYNAMIC_FTRACE`，刷完开机即用无需额外安装 `vmlinux-btf` 补丁包
- **常用网络组件预装**：默认内置 **SmartDNS**（含 LuCI 中文）、**NATMap**（含 LuCI 中文）、WireGuard、UPnP、BBR/CAKE 硬件流控与常用排障工具
- **RTL9617C 完整硬件套件**：
  - PON 光链路与运营商认证控制（`rtl9617c-pon-control` + `luci-app-rtl9617c-pon`）
  - PE 双核硬件包转发加速（`rtl9617c-pe-offload` + `luci-app-rtl9617c-pe`）
  - QoS v2 智能硬件流控（`luci-app-rtl9617c-qos-v2`）
  - IPTV v2 多播/单播融合套件（`luci-app-rtl9617c-iptv-v2`）
  - 首页温度小挂件（`luci-app-rtl9617c-status-temp`）
  - 按硬件能力自动裁剪 Wi-Fi 6 / WFO / FXS 电话口 / FTTR 套件（`PER_DEVICE_ROOTFS=y`，纯有线无电话机型如 `PT1500-H01` 不会混入冗余驱动）
- **定时发布 + 缓存加速**：
  - 每周日凌晨 03:00（北京时间）自动编译全系列 10 款机型并发布带 `SHA256SUMS.txt` 与 `.manifest` 清单的 GitHub Release
  - 支持 `workflow_dispatch` 手动按单机型或 `all` 触发，内置工具链缓存与 `dl/` 源码缓存（命中工具链缓存可节省 20–40 分钟）

## 支持机型列表（10 款）

| Profile 标识 | 机型 | 硬件特性 |
| --- | --- | --- |
| `youhua_pt1500_h01_2p5g` | 友华 PT1500-H01 | 2.5G + 3×GE，纯有线无 WiFi 无电话 |
| `youhua_pt1500_h10_2p5g` | 友华 PT1500-H10 | 2.5G + 3×GE + FXS 电话口 |
| `youhua_pt1570_h10_cu_2p5g` | 友华 PT1570-H10-CU | 2.5G + Wi-Fi 6 + WFO + FXS |
| `youhua_pt1570_h10_ct_2p5g` | 友华 PT1570-H10-CT | 2.5G + Wi-Fi 6 + WFO + FXS |
| `youhua_pt1570_r10_4ge` | 友华 PT1570-R10 | 4GE + Wi-Fi 6 + WFO |
| `tianyi_tyfza1_2p5g` | 天邑 TYFZA1 2.5G (FPGA) | 2.5G + Wi-Fi 6 + WFO + FXS + FTTR |
| `tianyi_tyfza1_4ge` | 天邑 TYFZA1 4GE (FPGA) | 4GE + Wi-Fi 6 + WFO + FXS + FTTR |
| `tianyi_tyfza1_2p5g_asic` | 天邑 TYFZA1 2.5G (ASIC) | 2.5G + Wi-Fi 6 + WFO + FXS + FTTR |
| `tianyi_tyfza1_4ge_asic` | 天邑 TYFZA1 4GE (ASIC) | 4GE + Wi-Fi 6 + WFO + FXS + FTTR |
| `tianyi_tyfca1_2p5g` | 天邑 TYFCA1 2.5G | 2.5G GPON ONT + Wi-Fi 6 |

## 使用方法

1. 进入仓库 **Actions → RTL9617C ImmortalWrt Cloud Build → Run workflow**。
2. 选择 `profile`（默认 `all` 编译全部 10 款，也可单选如 `youhua_pt1500_h01_2p5g` 快速验证）。
3. 编译完成后前往 **Releases** 下载对应机型的 `*-squashfs-sysupgrade.itb`，对照 `SHA256SUMS.txt` 校验后在 ImmortalWrt 系统升级或 U-Boot Web 恢复页（`http://192.168.0.1/`）刷入。

## 目录结构

```text
├── .github/
│   ├── actions/build-env/action.yml       # Ubuntu 24.04 编译环境 + Rust + LLVM
│   └── workflows/
│       ├── build-firmware.yml             # 每周定时 + 手动云编译与 Release 发布
│       └── cache-clean.yml                # 定期清理过期 Actions 缓存
├── configs/
│   ├── common.config                      # 公共配置（MaoFan 四件套、中文 LuCI、BBR/CAKE/WG）
│   └── required-packages.txt              # defconfig 强校验清单
├── files/
│   └── etc/uci-defaults/
│       └── 99-maofan-default-theme        # 首次开机默认启用 MaoFan 主题与 CST-8 时区
└── scripts/
    ├── prepare-source.sh                  # 拉取上游、注入 MaoFan、更新 feeds/子模块
    ├── apply-config.sh                    # 合并配置、锁定机型与 defconfig 冲突检查
    ├── verify-packages.sh                 # 关键包与可选包硬校验
    └── toolchain-fingerprint.sh           # 工具链缓存指纹计算
```
