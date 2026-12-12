# Changelog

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
