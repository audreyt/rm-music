# rm-music

Bluetooth headphones and an iPod-style music player for the reMarkable Paper Pro family.

The Paper Pro, Paper Pro Move and Paper Pure have a Bluetooth radio (inside the NXP IW61x
Wi-Fi chip), but the stock OS never turns it on and has no audio support at all: no speaker,
no ALSA sound card. This project streams music from the tablet to Bluetooth headphones
(tested with AirPods Pro, AAC or SBC) and adds a **Music** entry to the stock sidebar, right
under **Import files**, that opens a full-screen player with classic iPod controls.

Tested on a **Paper Pro Move** (i.MX93, `chiappa`) running OS **3.29.1.0**. The Paper Pro and
Paper Pure use the same Bluetooth stack and should work, but have not been tried.

## How it works

- `modprobe btnxpuart` brings up `hci0`; the firmware and stock `bluetoothd` 5.86 (built with
  A2DP) are already on the device.
- [BlueALSA](https://github.com/arkq/bluez-alsa) registers as the A2DP source. Since there is
  no kernel sound card, audio goes straight to its D-Bus PCM with `bluealsactl open`, so ALSA
  is never needed.
- `player/rmplayer` is the backend: one shell script, every command answers in JSON.
  Tracks are raw PCM (S16_LE, 48 kHz, stereo), so seeking is a byte offset.
- `player/Player.qml` is the UI, loaded into xochitl by a
  [qt-resource-rebuilder](https://github.com/asivery/rm-xovi-extensions) patch
  (`xovi/rmmusic.qmd`) and talking to the backend through `qt-command-executor`.

### The one non-obvious part: never stop the stream

AirPods refuse to restart an A2DP stream shortly after it was suspended; bluetoothd logs
`a2dp_resume() avdtp_start failed` until the connection times out, and you get silence.
Opening a new PCM per track triggers exactly that on every skip. So `rmplayer` keeps **one**
`bluealsactl open` alive for the whole session, reading a FIFO. Track changes swap the writer,
pause feeds silence, and writes are 4096 bytes (`PIPE_BUF`, atomic) so a killed writer never
leaves half a sample frame in the pipe. After 10 minutes idle the stream is released.

## Player controls

- **Screen**: iPod menu (Now Playing, Songs, Shuffle Songs, Shuffle, Repeat, AirPods, Close),
  song list, Now Playing with track N of M, progress with elapsed/remaining, volume.
  Rows and bars are also directly tappable; drag the progress bar to seek.
- **Click wheel**: MENU (back/close), previous/next (hold to rewind/fast-forward),
  play/pause, centre button (select; on Now Playing toggles the wheel between volume and
  scrubbing). Run a finger around the ring to scroll or adjust.

## Install

You need a computer with SSH, and a tablet you are willing to factory-reset.

1. **Developer mode** (erases the tablet): Settings > General > Software > tap the version >
   Advanced > Developer mode > Accept, enter passcode, Continue. With the **Large Font**
   readability setting the Accept button is pushed off-screen; switch to Small Font first.
   The SSH password is under Settings > General > Help > About > Copyrights and licenses >
   GPLv3 Compliance.
2. **XOVI** with qt-resource-rebuilder: unpack `xovi-aarch64.tar.gz` from the
   [rm-xovi-extensions releases](https://github.com/asivery/rm-xovi-extensions/releases)
   into `/home/root`, then run `xovi/rebuild_hashtable` on the tablet and unlock the tablet
   when it asks.
3. **BlueALSA**: run `scripts/build-bluealsa.sh` on an aarch64 Linux machine (glibc no newer
   than the tablet's) to produce `bt.tgz`.
4. **Music**: `scripts/convert-music.sh music/ *.flac` (needs ffmpeg).
5. `scripts/install.sh bt.tgz music/` (defaults to the USB address 10.11.99.1).
6. **Pair** the headphones once, in pairing mode, over SSH:
   ```
   modprobe btnxpuart; systemctl start bluetooth
   bluetoothctl            # then: scan on / pair XX:.. / trust XX:.. / connect XX:..
   ```
   The first paired device with an Audio Sink is picked up automatically; to choose one,
   write `DEV=XX:XX:XX:XX:XX:XX` to `/home/root/bt/rmplayer.conf`.

### After a reboot

XOVI's `start` mounts its patch on a tmpfs, so a reboot always returns the stock UI. That is
deliberate: if anything goes wrong, restarting fixes it. To bring Music back, run
`bash /home/root/xovi/start` over SSH. Opening the player restarts Bluetooth and reconnects
the headphones on its own.

## Limitations

- Bluetooth headphones only; the tablet has no speaker.
- Music has to be converted to raw PCM first (about 11 MB per minute; the Move has ~45 GB free).
- The sidebar patch targets the 3.29 QML; a future OS update may move things and need a new
  `.qmd`.

## Credits

BlueALSA by Arkadiusz Bokowy; XOVI, qt-resource-rebuilder, qt-command-executor and qmldiff by
asivery; AppLoad's patch showed where the sidebar lives. The test recording was Kimiko
Ishizaka's CC0 [Open Goldberg Variations](https://archive.org/details/OpenGoldbergVariations).

## License

[CC0 1.0](LICENSE). Third-party components are not included; the build script fetches them.
