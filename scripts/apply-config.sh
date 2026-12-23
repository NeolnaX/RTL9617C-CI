#!/usr/bin/env bash
# 合并公共配置与 RTL9617C 功能套件开关，锁定目标机型并执行 make defconfig 严格校验
set -euo pipefail

CI_ROOT="${CI_ROOT:?CI_ROOT 未设置}"
OPENWRT_DIR="${OPENWRT_DIR:-/workdir/openwrt}"
PROFILE="${PROFILE:-all}"
OPTIONAL_PACKAGES_FILE="${OPTIONAL_PACKAGES_FILE:-${RUNNER_TEMP:-/tmp}/optional-packages.txt}"

ALLOWED_PROFILES="youhua_pt1500_h01_2p5g youhua_pt1500_h10_2p5g youhua_pt1570_h10_cu_2p5g youhua_pt1570_h10_ct_2p5g youhua_pt1570_r10_4ge tianyi_tyfza1_2p5g tianyi_tyfza1_4ge tianyi_tyfza1_2p5g_asic tianyi_tyfza1_4ge_asic tianyi_tyfca1_2p5g all"

ok=0
for d in $ALLOWED_PROFILES; do
  [ "$d" = "$PROFILE" ] && ok=1 && break
done
if [ "$ok" != "1" ]; then
  echo "::error::不支持的机型 profile='${PROFILE}'，允许值：${ALLOWED_PROFILES}"
  exit 1
fi

cd "$OPENWRT_DIR"
cp "$CI_ROOT/configs/common.config" .config

: > "$OPTIONAL_PACKAGES_FILE"

enable_pkg() {
  local pkg="$1"
  case "$pkg" in
    ''|[-+.]*|*[!A-Za-z0-9._+-]*)
      echo "::error::非法 package 名: '${pkg}'"
      exit 1
      ;;
  esac
  sed -i "/^# CONFIG_PACKAGE_${pkg} is not set\$/d; /^CONFIG_PACKAGE_${pkg}=/d" .config
  echo "CONFIG_PACKAGE_${pkg}=y" >> .config
  printf '%s\n' "$pkg" >> "$OPTIONAL_PACKAGES_FILE"
  echo "  + ${pkg}"
}

echo "=========================================="
echo "应用 RTL9617C 硬件套件与额外包开关"
echo "=========================================="

if [ "${OPT_RTL9617C_STATUS_TEMP:-true}" = "true" ] && [ "${OPT_RTL9617C_PON:-true}" != "true" ]; then
  echo "::error::rtl9617c_status_temp 依赖 rtl9617c_pon，请同时开启 PON 组件"
  exit 1
fi

if [ "${OPT_RTL9617C_PON:-true}" = "true" ]; then
  echo "--- PON 控制套件 ---"
  enable_pkg rtl9617c-pon-control
  enable_pkg luci-app-rtl9617c-pon
  enable_pkg luci-i18n-rtl9617c-pon-zh-cn
fi

if [ "${OPT_RTL9617C_PE:-true}" = "true" ]; then
  echo "--- PE 双核硬件加速套件 ---"
  enable_pkg rtl9617c-pe-offload
  enable_pkg luci-app-rtl9617c-pe
  enable_pkg luci-i18n-rtl9617c-pe-zh-cn
fi

if [ "${OPT_RTL9617C_QOS_V2:-true}" = "true" ]; then
  echo "--- QoS v2 智能硬件流控 ---"
  enable_pkg luci-app-rtl9617c-qos-v2
  enable_pkg luci-i18n-rtl9617c-qos-v2-zh-cn
fi

if [ "${OPT_RTL9617C_IPTV_V2:-true}" = "true" ]; then
  echo "--- IPTV v2 融合套件 ---"
  enable_pkg luci-app-rtl9617c-iptv-v2
  enable_pkg luci-i18n-rtl9617c-iptv-v2-zh-cn
fi

if [ "${OPT_RTL9617C_STATUS_TEMP:-true}" = "true" ]; then
  echo "--- 状态页温度小挂件 ---"
  enable_pkg luci-app-rtl9617c-status-temp
  enable_pkg luci-i18n-rtl9617c-status-temp-zh-cn
fi

if [ "${OPT_RTL9617C_MULTIWAN:-false}" = "true" ]; then
  echo "--- 多宽带业务总控 ---"
  enable_pkg rtl9617c-mwan-tcn
  enable_pkg luci-app-rtl9617c-multiwan
  enable_pkg luci-i18n-rtl9617c-multiwan-zh-cn
fi

if [ "${OPT_HONK:-true}" = "true" ]; then
  echo "--- Honk eBPF 透明代理（含 Doona + LuCI）---"
  enable_pkg honk
  enable_pkg luci-app-honk
  enable_pkg kmod-sched-bpf
  enable_pkg kmod-veth
  enable_pkg kmod-nft-queue
  enable_pkg v2ray-geoip
  enable_pkg v2ray-geosite
  enable_pkg ucode-mod-socket
fi

if [ -n "${EXTRA_PACKAGES:-}" ]; then
  echo "--- 额外软件包: ${EXTRA_PACKAGES} ---"
  set -f
  for pkg in $(printf '%s' "$EXTRA_PACKAGES" | tr ',;\t\r\n' '     '); do
    [ -z "$pkg" ] && continue
    enable_pkg "$pkg"
  done
  set +f
fi

sort -u "$OPTIONAL_PACKAGES_FILE" -o "$OPTIONAL_PACKAGES_FILE"

echo "=========================================="
echo "锁定目标平台 taurus/generic 与机型: ${PROFILE}"
echo "=========================================="
sed -i -E "/^CONFIG_TARGET_(taurus|rtl9617c)[=_]|^# CONFIG_TARGET_(taurus|rtl9617c)[ =_]/d" .config
sed -i -E "/^CONFIG_TARGET_DEVICE_|^# CONFIG_TARGET_DEVICE_/d" .config
sed -i -E "/^CONFIG_TARGET_ALL_PROFILES|^# CONFIG_TARGET_ALL_PROFILES/d" .config
sed -i -E "/^CONFIG_TARGET_MULTI_PROFILE|^# CONFIG_TARGET_MULTI_PROFILE/d" .config
sed -i -E "/^CONFIG_TARGET_PER_DEVICE_ROOTFS|^# CONFIG_TARGET_PER_DEVICE_ROOTFS/d" .config

{
  echo "CONFIG_TARGET_taurus=y"
  echo "CONFIG_TARGET_taurus_generic=y"
  if [ "$PROFILE" = "all" ]; then
    echo "CONFIG_TARGET_ALL_PROFILES=y"
    echo "CONFIG_TARGET_MULTI_PROFILE=y"
    echo "CONFIG_TARGET_PER_DEVICE_ROOTFS=y"
  else
    echo "CONFIG_TARGET_ALL_PROFILES=n"
    echo "CONFIG_TARGET_MULTI_PROFILE=y"
    echo "CONFIG_TARGET_PER_DEVICE_ROOTFS=y"
    echo "CONFIG_TARGET_DEVICE_taurus_generic_DEVICE_${PROFILE}=y"
    echo "CONFIG_TARGET_DEVICE_PACKAGES_taurus_generic_DEVICE_${PROFILE}=\"\""
  fi
} >> .config

DC_LOG="${RUNNER_TEMP:-/tmp}/defconfig.log"
if ! make defconfig > "$DC_LOG" 2>&1; then
  echo "::error::make defconfig 失败"
  tail -80 "$DC_LOG" | sed 's/^/::error::  /'
  exit 1
fi
tail -10 "$DC_LOG"

if grep -q "changes choice state" "$DC_LOG"; then
  echo "::error::defconfig 出现 choice state 冲突"
  grep -n -B2 "changes choice state" "$DC_LOG" | sed 's/^/::error::  /'
  exit 1
fi

if ! grep -q "^CONFIG_TARGET_MULTI_PROFILE=y" .config || ! grep -q "^CONFIG_TARGET_PER_DEVICE_ROOTFS=y" .config; then
  echo "::error::MULTI_PROFILE 或 PER_DEVICE_ROOTFS 未生效"
  exit 1
fi

if [ "$PROFILE" != "all" ]; then
  if ! grep -q "^CONFIG_TARGET_DEVICE_taurus_generic_DEVICE_${PROFILE}=y" .config; then
    echo "::error::目标机型未选中: ${PROFILE}"
    exit 1
  fi
  EXTRA="$(grep -oE '^CONFIG_TARGET_DEVICE_taurus_generic_DEVICE_[A-Za-z0-9_.-]+=y' .config \
    | sed 's/.*_DEVICE_//; s/=y$//' | grep -vx "$PROFILE" || true)"
  if [ -n "$EXTRA" ]; then
    echo "::error::除 ${PROFILE} 外还意外选中了: ${EXTRA}"
    exit 1
  fi
  echo "✅ 单机型锁定校验通过: ${PROFILE}"
else
  DEV_COUNT="$(grep -cE '^CONFIG_TARGET_DEVICE_taurus_generic_DEVICE_[A-Za-z0-9_.-]+=y' .config || true)"
  echo "✅ 全系列多机型模式校验通过（ALL_PROFILES=y，PER_DEVICE_ROOTFS=y，展开设备数：${DEV_COUNT}）"
fi
