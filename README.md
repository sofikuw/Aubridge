# AuBridge

![release](https://img.shields.io/github/v/release/sofikuw/Aubridge)
![license](https://img.shields.io/github/license/sofikuw/Aubridge)

**Real audio for a Linux chroot on a rooted Android phone — through Android's own
mixer, not around it.**

A KernelSU / Magisk module that runs PulseAudio inside Android's userspace with an
**AAudio** sink. Your chroot talks to it over a Unix socket, and the sound comes out
of the phone speaker together with every other Android app.

- Works when the chroot desktop is viewed over VNC, which has no audio channel.
- Does **not** break Android audio: YouTube keeps playing, calls keep working.
- Follows the volume keys and reroutes on headphone / Bluetooth changes.
- No player app, no network hop, no ADB — and no Termux to install.

```mermaid
flowchart LR
    A["chroot app<br/>ALSA or PulseAudio"] -->|"unix:/dev/aubridge-native"| B["PulseAudio<br/>bundled, runs as root"]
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
| Chroot | any distro; `/proc` mounted (normal chroot tools do this) |
| Extra apps | none — PulseAudio is bundled in the module |

## Install

### 1. Install the module

Download `Aubridge-v1.1.1.zip` from the [Releases](https://github.com/sofikuw/Aubridge/releases)
page, then:

- **KernelSU Manager**: Modules → Install from storage
- **Magisk app**: Modules → Install from storage
- **Shell**: `ksud module install Aubridge-v1.1.1.zip`

Reboot. It starts by itself a few seconds after boot. In a hurry? Start it now
with `su -c 'sh /data/adb/modules/aubridge/bin/bridge.sh start'`.

### 2. Point the chroot at it

From inside the chroot, as root, one command:

```sh
curl -fsSL https://raw.githubusercontent.com/sofikuw/Aubridge/main/chroot/setup.sh | sh
```

It writes `/etc/pulse/client.conf`, `/etc/asound.conf` and
`/usr/local/bin/android-audio`, and installs the ALSA `pulse` plugin if your
distro has a package manager. Existing configs are kept as `*.pre-aubridge`.
Running it again is safe.

No `curl`? Use `wget -qO- <url> | sh`, or download
[`chroot/setup.sh`](chroot/setup.sh) and run it.

### 3. Test

```sh
android-audio status
speaker-test -t sine -f 440 -c 2 -l 1     # ALSA
paplay /usr/share/sounds/alsa/Front_Center.wav
```

`status` should show the sink `speaker` at 48 kHz, `IDLE` when nothing is
playing and `RUNNING` during playback.

## Usage

From inside the chroot:

| Command | What it does |
|---|---|
| `android-audio start` | start the bridge (idempotent) |
| `android-audio status` | pid, sink, latency, or what went wrong |
| `android-audio stop` | stop it |
| `android-audio restart` | stop + start |
| `android-audio volume 80` | sink volume, 0-100 |
| `android-audio delay 120` | delay audio by N ms and persist it |
| `android-audio watchdog 30` | keep the server alive (armed automatically at boot) |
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
android-audio delay 0      # lowest latency
android-audio delay 120    # good starting point for a VNC desktop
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
SUSPEND_ON_IDLE=0             # 1 = suspend the sink when idle (saves power)
```

`bridge.sh delay <ms>` writes this file for you. `AUBRIDGE_PREFIX` in the
environment overrides where PulseAudio is looked for (advanced).

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `AuBridge not running` | `android-audio status` prints the last boot-log lines and the reason |
| No sound after a reboot, Action button shows the boot log | The boot log names the reason; usually the module update was not applied — reboot once more. If the sink is `RUNNING` but silent, `android-audio restart` |
| `/dev/aubridge-native: No such file or directory` | Server not started: `android-audio start` |
| `Connection refused` | Stale socket from a killed server: `android-audio restart` |
| Sink `IDLE` or `SUSPENDED`, still silent | Normal idle state. It flips to `RUNNING` when a stream starts |
| Audio dies after hours of use | The watchdog restarts a wedged server within a minute; check `android-audio status` |
| No sound but `RUNNING` | Check `STREAM_MUSIC`, silent profile, headphones/BT routing |
| Quiet but working | Test tones are -12 dBFS sines and are genuinely quiet on a phone speaker; media is loud |
| Crackling / dropouts | More buffer: `android-audio delay 60` |
| ALSA apps silent, PulseAudio ones fine | Missing ALSA plugin: install `libasound2-plugins` (`alsa-plugins-pulseaudio` on Fedora) or rerun `setup.sh` |
| Lip-sync off | Tune `android-audio delay` |

Logs:

- `/data/local/tmp/aubridge-boot.log` — boot autostart (also shown by `status`/Action)
- `/data/local/tmp/aubridge.log` — launcher messages
- `usr/tmp/pulseaudio.log` in the module dir — PulseAudio itself (older installs: `$PREFIX/tmp/pulseaudio.log`)

## Advanced

**Bundled PulseAudio.** Release zips carry a trimmed Termux PulseAudio 17 under
`usr/` (≈15 MB installed), so no Termux app or package manager is needed. Exact
package versions are in `usr/BUNDLE-MANIFEST.txt`; licenses and sources are in
[NOTICE](NOTICE). To use Termux instead, build with `AUBRIDGE_NO_BUNDLE=1`; the
module then falls back to `/data/data/com.termux/files/usr`.

**Build the zip yourself.**

```sh
git clone https://github.com/sofikuw/Aubridge
cd Aubridge
./build.sh        # needs python3, zip and network for the Termux packages
```

**Watchdog.** At boot the module also starts `bridge.sh watchdog 30`. Every
minute it checks that the server answers clients; after two failures it shuts it
down gracefully and starts it again. This covers the AAudio sink occasionally
wedging on a device route change, without a reboot.

**Why the sink is not suspended when idle.** Suspending the AAudio sink closes
the stream and reopens it on the next play, a path that has been seen to come up
silent or to wedge the server on this class of device. The default keeps the
stream open, which costs some idle power. Set `SUSPEND_ON_IDLE=1` in the config
to get the old, lower-power behaviour back.

**OpenSL ES instead of AAudio.** Set `SINK=module-sles-sink` in the config file if
a device misbehaves with AAudio; latency is a little higher. The bundled zip only
ships the AAudio module; source builds can keep more modules in
`tools/trim-bundle.sh`.

**TCP instead of the unix socket.** Set `TCP_PORT=4713` in the config file. The
socket in `/dev` is the default because it is shared with the chroot and needs no
loopback networking.

**Multiple chroots.** They can all use the same socket. Volume is shared, as it is
for any two players on one device.

## Uninstall

```sh
android-audio stop
```

Then remove the module in KernelSU/Magisk Manager, delete
`/data/adb/aubridge.conf`, and remove the chroot files created by `setup.sh`:
`/etc/asound.conf`, `/etc/pulse/client.conf` and `/usr/local/bin/android-audio`
(plus any `*.pre-aubridge` backups you want to restore).

Uninstalling does not touch Android audio or the chroot distribution.

## Tested on

- Samsung Galaxy S10+ (SM-G975F, Exynos 9820), Android 17, KernelSU, Debian
  trixie chroot inside StrykerOSS, Exynos + CS47L92 / CS35L41 audio path
  (`RDMA7 → CHCONV4CH → UAIF1`).
- Verified: 48 kHz stereo and 44.1 kHz mono, two concurrent streams, 16 ms and
  120 ms buffers, bundled and Termux PulseAudio, no SELinux denials,
  `audioserver` unaffected.

## Contributing

Issues and PRs welcome. Useful reports include the device, Android version, the
output of `android-audio status` and the tail of the PulseAudio log.

## License

[MIT](LICENSE) for AuBridge's own code. The bundled PulseAudio binaries are
unmodified Termux packages under their own licenses; see [NOTICE](NOTICE).
