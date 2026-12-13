# rm-music

Bluetooth headphones, an iPod-style music player and voice notes for the reMarkable Paper Pro family.

The Paper Pro, Paper Pro Move and Paper Pure have a Bluetooth radio (inside the NXP IW61x
Wi-Fi chip), but the stock OS never turns it on and has no audio support at all: no speaker,
no ALSA sound card. This project streams music from the tablet to Bluetooth headphones and
adds a **Music** entry to the stock sidebar, right under **Import files**, that opens a
full-screen player with classic iPod controls. The click wheel's centre button records
**voice notes** from the headphone microphone, in wideband (16 kHz mSBC) where the headset
supports it.

Tested on a **Paper Pro Move** (i.MX93, `chiappa`) running OS **3.29.1.0** with:

| Headphones     | Music | Voice notes          |
|----------------|-------|----------------------|
| B&W Px8 S2     | AAC   | mSBC, 16 kHz wideband |
| AirPods Pro    | AAC   | CVSD, 8 kHz           |

The Paper Pro and Paper Pure use the same Bluetooth stack and should work, but have not been
tried.

## How it works

- [BlueALSA](https://github.com/arkq/bluez-alsa) is the A2DP source and Hands-Free audio
  gateway. With no kernel sound card, audio goes straight to its D-Bus PCMs with
  `bluealsactl open`, so ALSA is never needed.
- `player/rmplayer` is the backend: one shell script, every command answers in JSON.
  Tracks are raw PCM (S16_LE, 48 kHz, stereo), so seeking is a byte offset.
- `player/Player.qml` is the UI, loaded into xochitl by a
  [qt-resource-rebuilder](https://github.com/asivery/rm-xovi-extensions) patch
  (`xovi/rmmusic.qmd`) and talking to the backend through `qt-command-executor`.
- `player/voiceconv.c` turns recorded voice (8/16/32 kHz mono) into playable tracks.

### Never stop the music stream

AirPods refuse to restart an A2DP stream shortly after it was suspended; bluetoothd logs
`a2dp_resume() avdtp_start failed` until the connection times out. Opening a new PCM per
track triggers exactly that on every skip. So `rmplayer` keeps **one** `bluealsactl open`
alive for the whole session, reading a FIFO. Track changes swap the writer, pause feeds
silence, and writes are 4096 bytes (`PIPE_BUF`, atomic) so a killed writer never leaves half
a sample frame in the pipe. After 10 minutes idle the stream is released.

### Voice notes: three fixes below BlueALSA

1. **RFCOMM is missing** from the stock kernel, and the Hands-Free profile runs over it.
   `kernel/build-modules.sh` builds it from reMarkable's published
   [kernel source](https://github.com/reMarkable/linux-imx-rm) for the exact running
   kernel (modversions verify every symbol at load time; `sig_enforce` is off).
2. **The IW61x firmware rejects** the kernel's `Enhanced Setup Synchronous Connection` for
   transparent (mSBC) links with *Invalid HCI Command Parameters*.
   `kernel/0001-…patch` makes `bluetooth.ko` use the legacy setup command for transparent
   air mode. Keep voice setting `0x0003`: declaring 16-bit input (`0x0063`) makes the chip
   pad every mSBC byte to 16 bits.
3. **The chip routes wideband voice to its PCM pins.** The link comes up but no data reaches
   the host until the NXP vendor command `0x3F 0x001D 0x00` (voice path = host) is sent
   ([RM00297](https://www.nxp.com/docs/en/reference-manual/RM00297.pdf), step 8). The
   setting is lost on every controller reset, so `rmplayer` sends it each time.

Headsets also differ: AirPods only accept the SCO link once their A2DP stream is gone, so
for them the A2DP profile is disconnected while recording; the Px8 drops the whole
connection if a profile is disconnected. `rmplayer` tries the gentle way first and remembers
per headset if the other is needed.

## Player controls

- **Menu**: Now Playing, Songs, Voice Notes, Shuffle Songs, Shuffle, Repeat, Headphones,
  Close.
- **Now Playing**: track N of M, progress with elapsed/remaining, volume. Drag the progress
  bar to seek.
- **Click wheel**: MENU (back/close), previous/next (hold to rewind/fast-forward),
  play/pause, ring (scroll lists, volume on Now Playing). The centre button selects; on
  Now Playing it starts a voice note (the dot turns into a red square), and pressing again
  saves it to Voice Notes and resumes the music.

## Install

You need a computer with SSH, an aarch64 Linux machine to build on, and a tablet you are
willing to factory-reset.

1. **Developer mode** (erases the tablet): Settings > General > Software > tap the version >
   Advanced > Developer mode > Accept, enter passcode, Continue. With the **Large Font**
   readability setting the Accept button is pushed off-screen; switch to Small Font first.
   The SSH password is under Settings > General > Help > About > Copyrights and licenses >
   GPLv3 Compliance.
2. **XOVI** with qt-resource-rebuilder: unpack `xovi-aarch64.tar.gz` from the
   [rm-xovi-extensions releases](https://github.com/asivery/rm-xovi-extensions/releases)
   into `/home/root`, then run `xovi/rebuild_hashtable` on the tablet and unlock it when
   asked.
3. **Build** on an aarch64 Linux machine (glibc no newer than the tablet's):
   `scripts/build-bluealsa.sh` (produces `bt.tgz`) and `kernel/build-modules.sh modules/`.
4. **Music**: `scripts/convert-music.sh music/ *.flac` (needs ffmpeg).
5. `scripts/install.sh bt.tgz modules/ music/` (defaults to the USB address 10.11.99.1).
6. **Pair** the headphones once, in pairing mode, over SSH:
   ```
   /home/root/bt/rmplayer init
   bluetoothctl            # then: scan on / pair XX:.. / trust XX:.. / connect XX:..
   ```
   The first paired device with an Audio Sink is picked up automatically; to choose one,
   write `DEV=XX:XX:XX:XX:XX:XX` to `/home/root/bt/rmplayer.conf`.

### After a reboot

XOVI's `start` mounts its patch on a tmpfs and the Bluetooth modules are loaded at runtime,
so a reboot always returns the stock system. That is deliberate: if anything goes wrong,
restarting fixes it. To bring Music back, run `bash /home/root/xovi/start` over SSH. Opening
the player loads the modules, restarts Bluetooth and reconnects the headphones on its own.

While music plays or a note records, the player holds a kernel wake lock so autosleep does
not cut the audio. If deep sleep does happen, the IW61x can lose its firmware; the player
detects the dead controller and reloads the driver.

## Limitations

- Bluetooth headphones only; the tablet has no speaker.
- Music has to be converted to raw PCM first (about 11 MB per minute; the Move has ~45 GB free).
- Voice quality is capped by the headset: mSBC (16 kHz) or CVSD (8 kHz). LC3-SWB (32 kHz) is
  built in but neither tested headset offers it.
- The sidebar patch targets the 3.29 QML and the modules the 3.29.1.0 kernel; an OS update
  needs both rebuilt.

## Credits

BlueALSA by Arkadiusz Bokowy; XOVI, qt-resource-rebuilder, qt-command-executor and qmldiff by
asivery; AppLoad's patch showed where the sidebar lives; spandsp from FreeSWITCH; liblc3 by
Google. The test recording was Kimiko Ishizaka's CC0
[Open Goldberg Variations](https://archive.org/details/OpenGoldbergVariations).

## License

[CC0 1.0](LICENSE) for this repository's own code. Third-party components are not included;
the build scripts fetch them. The kernel patch applies to GPL-2.0 Linux sources.
