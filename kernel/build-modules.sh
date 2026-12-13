#!/bin/bash
# Build the Bluetooth kernel modules the player loads instead of the stock ones:
# bluetooth.ko (with kernel/*.patch), btnxpuart.ko, bnep.ko and rfcomm.ko (missing from the stock OS).
# They must match the tablet's kernel exactly; this targets OS 3.29.1.0
# (6.12.49+git-imx93-chiappa-geadc2c7b4701). Run on an aarch64 Linux host with a native gcc.
#   kernel/build-modules.sh [OUT_DIR]
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${1:-$PWD/modules}
WORK=${WORK:-$PWD/build/kernel}
BRANCH=rmpp_6.12.49_v3.29.x
TARBALL=linux-imx-rel-6.0-y-3.29.1.0-eadc2c7b4701.tar.gz
RELEASE_SUFFIX=+git-imx93-chiappa-geadc2c7b4701

mkdir -p "$WORK" "$OUT"
cd "$WORK"
[ -f "$TARBALL" ] || curl -fL -o "$TARBALL" \
  "https://github.com/reMarkable/linux-imx-rm/raw/refs/heads/$BRANCH/$TARBALL"
SRC=${TARBALL%.tar.gz}
[ -d "$SRC" ] || tar xzf "$TARBALL"
cd "$SRC"
for p in "$HERE"/*.patch; do
  patch -p1 -N --dry-run < "$p" >/dev/null && patch -p1 -N < "$p"
done

make -s ARCH=arm64 chiappa_defconfig
scripts/config --module BT_RFCOMM --enable BT_RFCOMM_TTY \
  --set-str LOCALVERSION "$RELEASE_SUFFIX" --disable LOCALVERSION_AUTO
make -s ARCH=arm64 olddefconfig
# Modversions: build the whole tree once so symbol CRCs match the shipped kernel.
make ARCH=arm64 -j"$(nproc)" Image modules

cp net/bluetooth/bluetooth.ko drivers/bluetooth/btnxpuart.ko \
   net/bluetooth/bnep/bnep.ko net/bluetooth/rfcomm/rfcomm.ko "$OUT/"
modinfo -F vermagic "$OUT/bluetooth.ko"
echo "Modules in $OUT"
