# Changelog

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
