#!/usr/bin/env bash
# 在 make defconfig 之后硬校验关键包与可选包，防止依赖缺失被静默剔除
set -euo pipefail

CI_ROOT="${CI_ROOT:?CI_ROOT 未设置}"
OPENWRT_DIR="${OPENWRT_DIR:-/workdir/openwrt}"
REQ_FILE="$CI_ROOT/configs/required-packages.txt"
OPT_FILE="${OPTIONAL_PACKAGES_FILE:-${RUNNER_TEMP:-/tmp}/optional-packages.txt}"

cd "$OPENWRT_DIR"

if [ ! -f "$REQ_FILE" ]; then
  echo "::error::缺少关键包清单: $REQ_FILE"
  exit 1
fi

CLEAN="$(mktemp)"
sed 's/#.*//' "$REQ_FILE" | tr -d ' \t\r' | grep -v '^$' > "$CLEAN" || true

HAS_DNSMASQ_FULL=""
grep -q '^CONFIG_PACKAGE_dnsmasq-full=y' .config && HAS_DNSMASQ_FULL=1

MISS=""
BAD=""
OK_COUNT=0

while IFS= read -r p; do
  [ -z "$p" ] && continue
  case "$p" in
    \!*)
      q="${p#!}"
      if [ -f "$OPT_FILE" ] && grep -qxF "$q" "$OPT_FILE"; then
        continue
      fi
      if grep -q "^CONFIG_PACKAGE_${q}=y" .config; then
        echo "::error::冲突包被意外启用: ${q}"
        BAD="$BAD $q"
      fi
      ;;
    *)
      if [ "$p" = "dnsmasq" ] && [ -n "$HAS_DNSMASQ_FULL" ]; then
        OK_COUNT=$((OK_COUNT + 1))
        continue
      fi
      if grep -q "^CONFIG_PACKAGE_${p}=y" .config; then
        OK_COUNT=$((OK_COUNT + 1))
      else
        MISS="$MISS $p"
      fi
      ;;
  esac
done < "$CLEAN"
rm -f "$CLEAN"

if [ -n "$MISS" ]; then
  echo "::error::defconfig 后缺失以下关键包:${MISS}"
  exit 1
fi
if [ -n "$BAD" ]; then
  exit 1
fi
echo "✅ 关键包校验通过（共 ${OK_COUNT} 项）"

if [ -f "$OPT_FILE" ] && [ -s "$OPT_FILE" ]; then
  OPT_MISS=""
  while IFS= read -r pkg; do
    [ -z "$pkg" ] && continue
    if ! grep -q "^CONFIG_PACKAGE_${pkg}=y" .config; then
      OPT_MISS="$OPT_MISS $pkg"
    fi
  done < "$OPT_FILE"
  if [ -n "$OPT_MISS" ]; then
    echo "::error::defconfig 后以下可选/额外包未生效:${OPT_MISS}"
    exit 1
  fi
  echo "✅ 可选/额外包校验通过: $(tr '\n' ' ' < "$OPT_FILE")"
fi

if [ "${OPT_HONK:-true}" = "true" ]; then
  K_MISS=""
  for ksym in \
    CONFIG_KERNEL_DEBUG_INFO_BTF \
    CONFIG_KERNEL_CGROUPS \
    CONFIG_KERNEL_CGROUP_BPF \
    CONFIG_KERNEL_BPF_EVENTS \
    CONFIG_KERNEL_XDP_SOCKETS \
    CONFIG_KERNEL_FUNCTION_TRACER \
    CONFIG_KERNEL_DYNAMIC_FTRACE
  do
    if ! grep -q "^${ksym}=y" .config; then
      K_MISS="$K_MISS $ksym"
    fi
  done
  if [ -n "$K_MISS" ]; then
    echo "::error::Honk 所需内核 BTF/eBPF 选项在 defconfig 后未生效:${K_MISS}"
    exit 1
  fi
  echo "✅ Honk 内核 BTF / eBPF / Ftrace 选项校验通过"
fi

# 机型专属 FTTR 包硬校验（对齐上游：防止依赖不满足导致 defconfig 静默剔除）
if [ "${OPT_RTL9617C_FTTR:-true}" = "true" ]; then
  case "${PROFILE:-all}" in
    tianyi_tyfza1_2p5g|tianyi_tyfza1_4ge|tianyi_tyfza1_2p5g_asic|tianyi_tyfza1_4ge_asic|all)
      FTTR_MISS=""
      for fp in openwrt-fttr luci-app-fttr kmod-tyfza1-cane-fpga; do
        if ! grep -qE "^CONFIG_PACKAGE_${fp}=[ym]$" .config; then
          FTTR_MISS="$FTTR_MISS $fp"
        fi
      done
      if [ -n "$FTTR_MISS" ]; then
        echo "::error::FTTR 已开启（PROFILE=${PROFILE:-all}），但 defconfig 后缺失包:${FTTR_MISS}"
        exit 1
      fi
      echo "✅ FTTR 机型包校验通过: openwrt-fttr luci-app-fttr kmod-tyfza1-cane-fpga"
      ;;
  esac
fi

# RTL9617C (Taurus) 关键稳定性修复自检（防止退回已知 DSU/ACE/DMA_LSO 或 XG-PON 反压 Bug）
STAB_WARN=0
KCFG="target/linux/taurus/config-6.18"
NI_DMA="target/linux/taurus/files-6.18/drivers/net/ethernet/realtek/rtl9617c/ni/ni_dma.c"
ITU_PUC="target/linux/taurus/files-6.18/drivers/net/ethernet/realtek/rtl9617c/pon/itu/itu_puc.c"

if [ -f "$KCFG" ] && grep -q '^CONFIG_ARM64_LSE_ATOMICS=y$' "$KCFG"; then
  echo "::warning::${KCFG} 启用了 CONFIG_ARM64_LSE_ATOMICS=y（可能导致 Taurus DSU 死锁）"
  STAB_WARN=1
fi
if [ -f "$NI_DMA" ] && grep -qE '^bool rtl_ni_ace_rx = true;' "$NI_DMA"; then
  echo "::warning::${NI_DMA} 仍默认开启 rtl_ni_ace_rx=true（可能导致长时间运行 DSU/DMA_LSO 死锁）"
  STAB_WARN=1
fi
if [ -f "$ITU_PUC" ] && ! grep -q '0x64U << 16' "$ITU_PUC"; then
  echo "::warning::${ITU_PUC} 未检测到 XG-PON PUC_BPCNTL 修复（0x64U << 16），可能存在上行反压极性反转"
  STAB_WARN=1
fi
if [ "$STAB_WARN" = "0" ]; then
  echo "✅ RTL9617C 稳定性修复自检通过（非 LSE / non-ACE / XG-PON PUC 反压修复均已包含）"
fi
