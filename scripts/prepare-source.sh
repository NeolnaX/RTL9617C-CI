#!/usr/bin/env bash
# 拉取上游 crysister/rtl9617c-immortalwrt 源码、注入 MaoFan 四件套、执行 feeds 更新与定制文件覆盖
set -euo pipefail

CI_ROOT="${CI_ROOT:?CI_ROOT 未设置}"
OPENWRT_DIR="${OPENWRT_DIR:-/workdir/openwrt}"
UPSTREAM_REPO="${UPSTREAM_REPO:-https://github.com/crysister/rtl9617c-immortalwrt.git}"
UPSTREAM_REF="${UPSTREAM_REF:-master}"
MAOFAN_REPO="${MAOFAN_REPO:-https://github.com/huladabang/luci-theme-maofan.git}"
MAOFAN_REF="${MAOFAN_REF:-main}"
HONK_REPO="${HONK_REPO:-https://github.com/kenzok8/openwrt-honk.git}"
HONK_REF="${HONK_REF:-main}"
META_FILE="${META_FILE:-${RUNNER_TEMP:-/tmp}/source-meta.env}"

echo "=========================================="
echo "1. 拉取上游源码: ${UPSTREAM_REPO} @ ${UPSTREAM_REF}"
echo "=========================================="
rm -rf "$OPENWRT_DIR"
git clone --depth 1 --branch "$UPSTREAM_REF" "$UPSTREAM_REPO" "$OPENWRT_DIR"

cd "$OPENWRT_DIR"
UPSTREAM_SHA="$(git rev-parse --short HEAD)"
UPSTREAM_DATE="$(git log -1 --format='%ci')"
UPSTREAM_SUBJECT="$(git log -1 --format='%s')"
echo "✅ 上游提交: ${UPSTREAM_SHA} (${UPSTREAM_DATE}) - ${UPSTREAM_SUBJECT}"

echo "=========================================="
echo "2. 执行上游 diy-part1.sh（FXS/FTTR 机型包与 feeds 修正）"
echo "=========================================="
if [ -f "$OPENWRT_DIR/diy-part1.sh" ]; then
  chmod +x "$OPENWRT_DIR/diy-part1.sh"
  GITHUB_WORKSPACE="$OPENWRT_DIR" \
  ADD_FTTR="${OPT_RTL9617C_FTTR:-true}" \
  ADD_FXS="${OPT_RTL9617C_FXS:-true}" \
  ADD_ZEROTIER_LUCI=false \
  ADD_OPENCLASH=false \
  ADD_PASSWALL2=false \
  ADD_MOSDNS=false \
  ADD_LUCKY=false \
  bash "$OPENWRT_DIR/diy-part1.sh"
else
  echo "::warning::上游未发现 diy-part1.sh，跳过"
fi

echo "=========================================="
echo "3. 注入 MaoFan（猫点饭）主题与仪表盘原生四件套"
echo "=========================================="
MAOFAN_TMP="$(mktemp -d)"
git clone --depth 1 --branch "$MAOFAN_REF" "$MAOFAN_REPO" "$MAOFAN_TMP"
MAOFAN_SHA="$(git -C "$MAOFAN_TMP" rev-parse --short HEAD)"
MAOFAN_VER="$(sed -n 's/^PKG_VERSION:=//p' "$MAOFAN_TMP/packages/luci-theme-maofan/Makefile" | head -n 1)"
MAOFAN_VER="${MAOFAN_VER:-unknown}"

mkdir -p "$OPENWRT_DIR/package/maofan"
for pkg in maofan-data luci-app-maofan luci-theme-maofan maofan-stun; do
  if [ ! -f "$MAOFAN_TMP/packages/${pkg}/Makefile" ]; then
    echo "::error::MaoFan 仓库缺少 packages/${pkg}/Makefile"
    rm -rf "$MAOFAN_TMP"
    exit 1
  fi
  rm -rf "$OPENWRT_DIR/package/maofan/${pkg}"
  cp -a "$MAOFAN_TMP/packages/${pkg}" "$OPENWRT_DIR/package/maofan/${pkg}"
  echo "  + package/maofan/${pkg}"
done
rm -rf "$MAOFAN_TMP"
echo "✅ MaoFan 已注入: v${MAOFAN_VER} (${MAOFAN_SHA})"

HONK_VER="disabled"
HONK_SHA="none"
if [ "${OPT_HONK:-true}" = "true" ]; then
  echo "=========================================="
  echo "3.5. 注入 Honk 透明代理核心 + Doona + LuCI"
  echo "=========================================="
  HONK_TMP="$(mktemp -d)"
  git clone --depth 1 --branch "$HONK_REF" "$HONK_REPO" "$HONK_TMP"
  HONK_SHA="$(git -C "$HONK_TMP" rev-parse --short HEAD)"
  HONK_VER="$(sed -n 's/^PKG_VERSION:=//p' "$HONK_TMP/honk/Makefile" | head -n 1)"
  HONK_VER="${HONK_VER:-unknown}"

  mkdir -p "$OPENWRT_DIR/package/honk"
  for pkg in honk luci-app-honk; do
    if [ ! -f "$HONK_TMP/${pkg}/Makefile" ]; then
      echo "::error::openwrt-honk 仓库缺少 ${pkg}/Makefile"
      rm -rf "$HONK_TMP"
      exit 1
    fi
    rm -rf "$OPENWRT_DIR/package/honk/${pkg}"
    cp -a "$HONK_TMP/${pkg}" "$OPENWRT_DIR/package/honk/${pkg}"
    echo "  + package/honk/${pkg}"
  done
  rm -rf "$HONK_TMP"
  echo "✅ Honk 已注入: v${HONK_VER} (${HONK_SHA})"
fi

echo "=========================================="
echo "4. 更新并安装 feeds（含 rtl9617c 子模块与 LuCI 补丁）"
echo "=========================================="
./scripts/feeds update -a

if [ -f feeds/rtl9617c/.gitmodules ]; then
  (cd feeds/rtl9617c && git submodule update --init --recursive)
  ./scripts/feeds update -i
fi

if [ -x feeds/rtl9617c/apply-luci-patches.sh ]; then
  ./feeds/rtl9617c/apply-luci-patches.sh || echo "::warning::apply-luci-patches.sh 返回非零，继续构建"
fi

./scripts/feeds install -a
if [ -d feeds/rtl9617c ]; then
  ./scripts/feeds install -a -f -p rtl9617c
fi
if [ -d feeds/rtl9617c_toys ]; then
  ./scripts/feeds install -a -f -p rtl9617c_toys
fi

echo "=========================================="
echo "5. 应用默认时区与 files/ 覆盖目录"
echo "=========================================="
CFG_GEN="package/base-files/files/bin/config_generate"
if [ -f "$CFG_GEN" ]; then
  sed -i "s/option timezone.*/option timezone 'CST-8'/" "$CFG_GEN"
  sed -i "s/option zonename.*/option zonename 'Asia\/Shanghai'/" "$CFG_GEN"
  echo "✅ 默认时区已设为 CST-8 / Asia/Shanghai"
fi

if [ -d "$CI_ROOT/files" ]; then
  mkdir -p "$OPENWRT_DIR/files"
  cp -a "$CI_ROOT/files/." "$OPENWRT_DIR/files/"
  if [ -d "$OPENWRT_DIR/files/etc/uci-defaults" ]; then
    chmod 0755 "$OPENWRT_DIR/files/etc/uci-defaults/"*
  fi
  echo "✅ 已合入自定义 files/ 目录"
fi

{
  printf 'UPSTREAM_SHA=%q\n' "${UPSTREAM_SHA}"
  printf 'UPSTREAM_DATE=%q\n' "${UPSTREAM_DATE}"
  printf 'UPSTREAM_SUBJECT=%q\n' "${UPSTREAM_SUBJECT}"
  printf 'MAOFAN_VER=%q\n' "${MAOFAN_VER}"
  printf 'MAOFAN_SHA=%q\n' "${MAOFAN_SHA}"
  printf 'HONK_VER=%q\n' "${HONK_VER}"
  printf 'HONK_SHA=%q\n' "${HONK_SHA}"
} > "$META_FILE"
