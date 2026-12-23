#!/usr/bin/env bash
# 计算稳定的 OpenWrt 工具链缓存指纹（仅与 GCC/binutils/libc/toolchain 目录有关，与机型无关）
set -euo pipefail

TOPDIR="${1:-/workdir/openwrt}"
cd "$TOPDIR"

get_cfg() {
  grep -E "^CONFIG_${1}=" .config | head -1 | cut -d'"' -f2
}

GCCV="$(get_cfg GCC_VERSION)"
BINV="$(get_cfg BINUTILS_VERSION)"
LIBC="$(get_cfg LIBC)"

for pair in "GCC_VERSION=$GCCV" "BINUTILS_VERSION=$BINV" "LIBC=$LIBC"; do
  if [ -z "${pair#*=}" ]; then
    echo "::error::${pair%%=*} 为空（请先执行 make defconfig）" >&2
    exit 1
  fi
done

BUILDER="$(head -1 toolchain/build_version 2>/dev/null | tr -d '[:space:]')"
BUILDER="${BUILDER:-0}"

if [ -d toolchain ]; then
  TREE_HASH="$(find toolchain -type f ! -path '*/.*' \
    ! -name '*.orig' ! -name '*.rej' ! -name '*~' \
    -exec md5sum {} + | awk '{print $1}' | LC_ALL=C sort | md5sum | cut -c1-16)"
else
  echo "::error::${TOPDIR}/toolchain 目录不存在" >&2
  exit 1
fi

DWARVES="0"
grep -q '^CONFIG_DWARVES=y' .config && DWARVES="1"

FPRINT="${GCCV}-${BINV}-${LIBC}-${BUILDER}-d${DWARVES}-${TREE_HASH}"
echo "gcc=${GCCV} binutils=${BINV} libc=${LIBC} build_version=${BUILDER} dwarves=${DWARVES} tree=${TREE_HASH}"
echo "fingerprint=${FPRINT}"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "fingerprint=${FPRINT}" >> "$GITHUB_OUTPUT"
fi
