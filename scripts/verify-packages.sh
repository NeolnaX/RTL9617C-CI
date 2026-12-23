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
