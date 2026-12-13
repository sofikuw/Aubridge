# AuBridge

![release](https://img.shields.io/github/v/release/sofikuw/Aubridge)
![license](https://img.shields.io/github/license/sofikuw/Aubridge)

**Real audio for a Linux chroot on a rooted Android phone — through Android's own
mixer, not around it.**

A KernelSU / Magisk module that runs [Termux](https://termux.dev)'s PulseAudio
inside Android's userspace with an **AAudio** sink. Your chroot talks to it over a
Unix socket, and the sound comes out of the phone speaker together with every
other Android app.

- Works when the chroot desktop is viewed over VNC, which has no audio channel.
- Does **not** break Android audio: YouTube keeps playing, calls keep working.
- Follows the volume keys and reroutes on headphone / Bluetooth changes.
- No separate player app, no network hop, no ADB.

```mermaid
flowchart LR
    A["chroot app<br/>ALSA or PulseAudio"] -->|"unix:/dev/aubridge-native"| B["PulseAudio<br/>Termux build, root"]
    B --> C["module-aaudio-sink"]
    C --> D["Android AudioFlinger"]
    D --> E["speaker / headphones / BT"]
    F["YouTube, calls, notifications"] --> D
```

## Why this exists

Running a full desktop in a chroot on Android is easy. Hearing it is not:

- **VNC has no audio channel.** Viewers such as AVNC/tigervnc carry pixels only.
- `/dev/snd` is right there in the chroot, but the PCMs that actually reach the
  speaker are held by Android's audio HAL.
- The free ALSA front-ends refuse to play: `ASoC: no backend DAIs enabled for
  RDMA0`, and the two front-ends wired to the speaker are busy
  (`aplay: audio open error: Device or resource busy`).
- Grabbing the DSP directly bypasses AudioFlinger, fights the HAL and breaks
  Android sound.

AuBridge takes the opposite approach: it asks Android to play the chroot's audio,
so both coexist.

## Requirements

| | |
|---|---|
| Device | arm64 Android 8.1+ (AAudio), rooted with KernelSU or Magisk |
| Android side | [Termux](https://f-droid.org/packages/com.termux/) with `pulseaudio` installed |
| Chroot side | any distro; `/dev` bind-mounted into the chroot (chroot tools do this by default) |
| Chroot packages | `libasound2-plugins` (ALSA apps) and/or `libpulse0` (native PulseAudio apps) |

## Install

### 1. Prepare the Android side (once)

Install Termux from F-Droid, open it once so it unpacks its bootstrap, then:

```sh
pkg update
pkg install pulseaudio
```

That is all the module needs: it executes `$PREFIX/bin/pulseaudio` directly, as
root, without launching the Termux app again. Keep the app installed — the module
does not bundle Termux's binaries, and uninstalling Termux removes the prefix the
bridge is built on.

### 2. Install the module

Download `Aubridge-v1.0.1.zip` from the [Releases](https://github.com/sofikuw/Aubridge/releases) page, then:

- **KernelSU Manager**: Modules → Install from storage
- **Magisk app**: Modules → Install from storage
- **Shell**: `ksud module install Aubridge-v1.0.1.zip`

### 3. Start it

```sh
su -c 'sh /data/adb/modules/aubridge/bin/bridge.sh start'
```

On the next reboot it starts by itself. Verify with:

```sh
su -c 'sh /data/adb/modules/aubridge/bin/bridge.sh status'
```

You should see the sink `speaker` at 48 kHz and a client latency of ~16000 usec.

### 4. Point the chroot at it

Copy the three files from [`chroot/`](chroot) into the chroot:

```sh
apt install libasound2-plugins pulseaudio-utils     # ALSA plugin + pactl/paplay

install -m644 chroot/asound.conf        /etc/asound.conf
install -m644 chroot/pulse-client.conf  /etc/pulse/client.conf
install -m755 chroot/android-audio      /usr/local/bin/android-audio
```

Then test:

```sh
speaker-test -t sine -f 440 -c 2 -l 1
```

## Usage

From inside the chroot:

| Command | What it does |
|---|---|
| `android-audio start` | start the bridge (idempotent) |
| `android-audio status` | pid, sink, latency |
| `android-audio stop` | stop it |
| `android-audio restart` | stop + start |
| `android-audio volume 80` | sink volume, 0-100 |
| `android-audio delay 120` | delay audio by N ms and persist it |
| `android-audio log 40` | last log lines |
| `pactl list sinks short` | sink state (`RUNNING` / `IDLE`) |
| `paplay file.ogg` | play through PulseAudio |
| `aplay file.wav` | play through ALSA (via the `pulse` plugin) |

`aplay -l` and `amixer` no longer see the hardware card, because
`pcm.!default`/`ctl.!default` now point at PulseAudio. Use `-D androidhw` if you
want the raw card back, and remember it only works while Android's HAL is idle.

## A/V sync with VNC

VNC delivers the picture late, so audio played immediately runs ahead of what you
see. `android-audio delay <ms>` enlarges the AAudio ring buffer, which shifts
audio later by exactly that amount — no extra CPU, no clock drift, no resampling.

```sh
android-audio delay 0      # 16 ms, lowest latency
android-audio delay 120    # default suggestion for a VNC desktop
android-audio delay 200    # slower, heavier desktop
```

Tune it while a talking-head video plays: start at 120 and move in ~40 ms steps.

## Configuration

Optional file `/data/adb/aubridge.conf`, read at start:

```sh
SOCKET=/dev/aubridge-native   # chroot-facing unix socket
SINK=module-aaudio-sink       # or module-sles-sink (OpenSL ES fallback)
SINK_ARGS="sink_name=speaker rate=48000"
DELAY_MS=0                    # extra latency in ms
TCP_PORT=0                    # set e.g. 4713 to also listen on 127.0.0.1
```

`bridge.sh delay <ms>` writes this file for you.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `AuBridge not running` | Start it: `bridge.sh start`. Check the last boot-log lines printed by `status` |
| No sound after a reboot, Action button only says "not running" | The boot log names the reason. `Termux not installed` means the app or its data disappeared: reinstall Termux, open it, `pkg install pulseaudio` |
| `/dev/aubridge-native: No such file or directory` | Server not started, or the chroot does not share `/dev` |
| `Connection refused` | Stale socket from a killed server: `bridge.sh restart` |
| Sink `RUNNING`, still silent | Check `STREAM_MUSIC` level and that the phone is not in a silent profile; check headphones/BT routing |
| Quiet but working | Test tones are -12 dBFS sines and are genuinely quiet on a phone speaker; music at normal level is loud. Nothing is attenuating |
| Crackling / dropouts | Give it more buffer: `android-audio delay 60` |
| Works now, not after reboot | `/data/local/tmp/aubridge-boot.log`, and confirm Termux's prefix still exists |
| `ERROR: .../bin/pulseaudio not found` | Termux not installed or `pkg install pulseaudio` not run |
| Lip-sync off | Tune `android-audio delay` |

Logs:

- `/data/local/tmp/aubridge.log` — launcher messages
- `/data/local/tmp/aubridge-boot.log` — boot autostart
- `$PREFIX/tmp/pulseaudio.log` — PulseAudio itself

## Advanced

**No Termux app?** [`tools/fetch-termux-pulseaudio.py`](tools/fetch-termux-pulseaudio.py)
downloads Termux's PulseAudio packages and unpacks them into the Termux prefix
without installing the app:

```sh
python3 tools/fetch-termux-pulseaudio.py
# from inside a chroot, where /data is only visible under /proc/1/root:
python3 tools/fetch-termux-pulseaudio.py --dest /proc/1/root/data/data/com.termux/files/usr
```

**OpenSL ES instead of AAudio.** Set `SINK=module-sles-sink` in the config file if
a device misbehaves with AAudio; latency is a little higher.

**Multiple chroots.** They can all use the same socket. Volume is shared, as it is
for any two players on one device.

## Uninstall

```sh
su -c 'sh /data/adb/modules/aubridge/bin/bridge.sh stop'
```

Then remove the module in KernelSU/Magisk Manager, delete
`/data/adb/aubridge.conf`, and remove the three chroot files
(`/etc/asound.conf`, `/etc/pulse/client.conf`, `/usr/local/bin/android-audio`).

Uninstalling does not touch Termux, Android audio, or the chroot.

## Tested on

- Samsung Galaxy S10+ (SM-G975F, Exynos 9820), Android 17, KernelSU, Debian
  trixie chroot inside StrykerOSS, Exynos + CS47L92 /
  CS35L41 audio path (`RDMA7 → CHCONV4CH → UAIF1`).
- Verified: 48 kHz stereo and 44.1 kHz mono, two concurrent streams, 16 ms and
  120 ms buffer configurations, no SELinux denials, `audioserver` unaffected.

## Contributing

Issues and PRs welcome. Useful reports include the device, Android version, the
output of `bridge.sh status` and the tail of `$PREFIX/tmp/pulseaudio.log`.

## License

[MIT](LICENSE). Termux's PulseAudio build and Android's audio stack are separate
projects under their own licenses; this module only orchestrates them.
