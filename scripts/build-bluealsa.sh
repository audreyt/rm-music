#!/bin/bash
# Build BlueALSA (daemon + bluealsactl; A2DP SBC/AAC, HFP CVSD/mSBC/LC3-SWB) and voiceconv for the
# reMarkable Paper Pro family, bundled with the shared libraries the tablet lacks, into ./bt.tgz.
#
# Run on an aarch64 Linux host whose glibc is not newer than the tablet's
# (OS 3.29.1.0 ships glibc 2.43). Tested on Arch Linux ARM with:
#   pacman -S --needed base-devel git glib2 glib2-devel dbus sbc bluez-libs alsa-lib libbsd \
#     libfdk-aac liblc3 libtiff
set -euo pipefail

HERE=$(cd "$(dirname "$0")/.." && pwd)
PREFIX=/home/root/bt
WORK=${WORK:-$PWD/build}
mkdir -p "$WORK"
cd "$WORK"

# spandsp is only used for mSBC packet-loss concealment; link it statically so the tablet
# does not need spandsp's image libraries (libtiff, libjpeg).
if [ ! -f spandsp-static/lib/libspandsp.a ]; then
  [ -d spandsp ] || git clone --depth 1 https://github.com/freeswitch/spandsp
  (cd spandsp && ./bootstrap.sh && ./configure --prefix="$WORK/spandsp-static" \
     --enable-static --disable-shared --with-pic CFLAGS=-O2 && make -j"$(nproc)" && make install)
fi

[ -d bluez-alsa ] || git clone --depth 1 https://github.com/arkq/bluez-alsa
cd bluez-alsa
autoreconf --install
mkdir -p build && cd build
# Pin the GLib API so the binary also runs against the tablet's GLib (2.88 on 3.29.1.0);
# --as-needed drops the libraries spandsp.pc lists but the code never uses.
PKG_CONFIG_PATH="$WORK/spandsp-static/lib/pkgconfig" ../configure --prefix=$PREFIX \
  --disable-aplay --disable-systemd --enable-aac --enable-msbc --enable-lc3-swb \
  --with-dbusconfdir=$PREFIX/etc/dbus-1/system.d \
  CFLAGS="-O2 -DGLIB_VERSION_MIN_REQUIRED=GLIB_VERSION_2_76 -DGLIB_VERSION_MAX_ALLOWED=GLIB_VERSION_2_76" \
  LDFLAGS="-Wl,--as-needed"
make -j"$(nproc)"

STAGE=$WORK/stage
rm -rf "$STAGE"
make install DESTDIR="$STAGE"
cd "$STAGE$PREFIX"
gcc -O2 -Wall -o bin/voiceconv "$HERE/player/voiceconv.c"
strip bin/*
mkdir -p lib
# Libraries bluealsad needs that the stock OS does not ship.
for l in libsbc.so.1 libfdk-aac.so.2 liblc3.so.1; do
  cp -L "/usr/lib/$l" lib/
done
tar czf "$WORK/../bt.tgz" -C "$STAGE/home/root" bt
echo "Wrote $(realpath "$WORK/../bt.tgz")"
