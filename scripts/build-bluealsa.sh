#!/bin/bash
# Build BlueALSA (daemon + bluealsactl, SBC + AAC) for the reMarkable Paper Pro family
# and bundle it with the shared libraries the tablet lacks, into ./bt.tgz.
#
# Run on an aarch64 Linux host whose glibc is not newer than the tablet's
# (OS 3.29.1.0 ships glibc 2.43). Tested on Arch Linux ARM with:
#   pacman -S --needed base-devel git glib2 glib2-devel dbus sbc bluez-libs alsa-lib libbsd libfdk-aac
set -euo pipefail

PREFIX=/home/root/bt
WORK=${WORK:-$PWD/build}
mkdir -p "$WORK"
cd "$WORK"

[ -d bluez-alsa ] || git clone --depth 1 https://github.com/arkq/bluez-alsa
cd bluez-alsa
autoreconf --install
mkdir -p build && cd build
# Pin the GLib API so the binary also runs against the tablet's GLib (2.88 on 3.29.1.0).
../configure --prefix=$PREFIX --disable-aplay --disable-systemd --enable-aac \
  --with-dbusconfdir=$PREFIX/etc/dbus-1/system.d \
  CFLAGS="-O2 -DGLIB_VERSION_MIN_REQUIRED=GLIB_VERSION_2_76 -DGLIB_VERSION_MAX_ALLOWED=GLIB_VERSION_2_76"
make -j"$(nproc)"

STAGE=$WORK/stage
rm -rf "$STAGE"
make install DESTDIR="$STAGE"
cd "$STAGE$PREFIX"
strip bin/*
mkdir -p lib
# Libraries bluealsad needs that the stock OS does not ship.
for l in libbsd.so.0 libmd.so.0 libasound.so.2 libsbc.so.1 libfdk-aac.so.2; do
  cp -L "/usr/lib/$l" lib/
done
tar czf "$WORK/../bt.tgz" -C "$STAGE/home/root" bt
echo "Wrote $(realpath "$WORK/../bt.tgz")"
