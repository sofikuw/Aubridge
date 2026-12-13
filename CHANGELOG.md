# Changelog

## v1.1.1

- **Fix silent audio after a reboot.** The boot retry loop gave a cold AAudio
  stream open only 15 s and then killed PulseAudio with `SIGKILL`. On this vendor
  HAL that leaves the audio path wedged for minutes, and the stream opened next
  can come up silent. Startup now waits up to 120 s, and shutdown sends `SIGTERM`
  and waits for PulseAudio to close the stream instead of killing it.
- **Do not suspend the AAudio sink when idle.** Suspending closes the AAudio
  stream and reopens it on the next play; that resume path has been seen to wedge
  the server. Set `SUSPEND_ON_IDLE=1` in `/data/adb/aubridge.conf` for the old
  lower-power behaviour.
- **Watchdog.** `bridge.sh watchdog [seconds]` (armed at boot, default every
  30 s) restarts a server that stops answering clients.
- Boot waits 10 s after `sys.boot_completed` so the vendor HAL is settled before
  the first stream is opened.
- `delay` now keeps `SUSPEND_ON_IDLE` in the config file.

## v1.1.0

- **PulseAudio is bundled.** Release zips carry a trimmed Termux PulseAudio 17
  (about 15 MB installed) under `usr/`, so Termux no longer has to be installed
  or kept around. The module prefers it and falls back to Termux only when it is
  absent (`AUBRIDGE_NO_BUNDLE=1` builds).
- **One-command chroot setup.** `chroot/setup.sh` writes the PulseAudio client
  config, the ALSA `pulse` default and the `android-audio` wrapper, installing
  `libasound2-plugins` when needed. Existing files are backed up as
  `*.pre-aubridge`.
- Install is now: flash the zip, reboot, run one command in the chroot.
- `tools/trim-bundle.sh` shrinks the bundled prefix to the modules the bridge
  loads (plus their `lib*.so` dependencies); `build.sh` fetches, trims and zips.
- Third-party package versions are recorded in `usr/BUNDLE-MANIFEST.txt`; see
  `NOTICE` for licenses and sources.

## v1.0.1

- Fix startup after reboot when Termux's home is app-owned (`0700`): PulseAudio
  now uses `/data/local/tmp/aubridge-home` by default instead of the Termux home,
  which it rejected with `Home directory not accessible`.
- `status` now distinguishes "not running" (with the last boot-log lines),
  "Termux missing" and a server that is listening but not answering.
- The KernelSU Action button also shows the boot log, so a failed autostart is
  visible without opening a shell.
- `tools/fetch-termux-pulseaudio.py` now parses `.deb` files properly (they are
  `ar` archives, not tarballs).

## v1.0.0

Initial release.

- KernelSU/Magisk module that runs Termux's PulseAudio inside Android's userspace
  with an AAudio sink, so a Linux chroot gets speaker audio through AudioFlinger.
- Unix socket in `/dev` shared with a bind-mounted chroot, so no TCP hop is needed.
- Chroot client configuration for ALSA (`libasound2-plugins`) and PulseAudio.
- `bridge.sh` commands: `start`, `stop`, `restart`, `status`, `volume`,
  `delay`, `log`, `version`.
- Optional A/V delay (`delay <ms>`) by resizing the AAudio ring buffer, for
  lip-sync with a late VNC picture.
- Boot autostart via the module's `service.sh`, with a status/log action button.
- Optional `tools/fetch-termux-pulseaudio.py` for setups without the Termux app.
