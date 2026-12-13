#!/bin/bash
# Install the player on a reMarkable in developer mode, over USB (or Wi-Fi SSH).
#   scripts/install.sh bt.tgz [MUSIC_DIR] [HOST]
# Prerequisites on the tablet: XOVI with qt-resource-rebuilder installed in
# /home/root/xovi and its hashtable rebuilt (see README).
set -euo pipefail
cd "$(dirname "$0")/.."
BUNDLE=$1
MUSIC=${2:-}
HOST=${3:-10.11.99.1}
SSH="ssh root@$HOST"

scp -q "$BUNDLE" "root@$HOST:/home/root/bt.tgz"
$SSH 'cd /home/root && tar xzf bt.tgz && rm bt.tgz && mkdir -p music'
scp -q player/rmplayer player/Player.qml "root@$HOST:/home/root/bt/"
$SSH 'chmod +x /home/root/bt/rmplayer
  test -d /home/root/xovi || { echo "XOVI not found in /home/root/xovi"; exit 1; }
  if [ -f /home/root/xovi/inactive-extensions/qt-command-executor.so ]; then
    mv /home/root/xovi/inactive-extensions/qt-command-executor.so /home/root/xovi/extensions.d/
  fi'
scp -q xovi/rmmusic.qmd xovi/rmmusic.rcc "root@$HOST:/home/root/xovi/exthome/qt-resource-rebuilder/"
if [ -n "$MUSIC" ]; then
  scp -q "$MUSIC"/*.pcm "root@$HOST:/home/root/music/"
  [ -f "$MUSIC/album.txt" ] && scp -q "$MUSIC/album.txt" "root@$HOST:/home/root/music/"
fi
$SSH 'bash /home/root/xovi/start'
echo "Installed. Pair your headphones (see README), then open the sidebar: Music sits under Import files."
