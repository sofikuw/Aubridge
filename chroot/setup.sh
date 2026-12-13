#!/bin/sh
# AuBridge chroot setup: make this chroot play through the AuBridge socket.
#
# Run once inside the chroot, as root:
#   curl -fsSL https://raw.githubusercontent.com/sofikuw/Aubridge/main/chroot/setup.sh | sh
#
# It is idempotent. Existing /etc/asound.conf and /etc/pulse/client.conf are kept
# as *.pre-aubridge backups the first time it changes them.

set -eu

SOCKET=${AUBRIDGE_SOCKET:-/dev/aubridge-native}
WRAPPER=/usr/local/bin/android-audio

if [ "$(id -u)" != 0 ]; then
    echo "Run this as root." >&2
    exit 1
fi

say() { printf '%s\n' "$*"; }

# --- PulseAudio clients: point them at the socket -------------------------
mkdir -p /etc/pulse
if grep -qs "unix:$SOCKET" /etc/pulse/client.conf; then
    say "pulse client: already configured"
else
    if [ -f /etc/pulse/client.conf ]; then
        cp -n /etc/pulse/client.conf /etc/pulse/client.conf.pre-aubridge 2>/dev/null || true
    fi
    cat >> /etc/pulse/client.conf <<EOF

# Added by AuBridge
default-server = unix:$SOCKET
autospawn = no
enable-shm = no
enable-memfd = no
EOF
    say "pulse client: wrote /etc/pulse/client.conf"
fi

# --- ALSA clients: route the default PCM through the pulse plugin ---------
have_pulse_plugin() {
    for d in /usr/lib/*/alsa-lib /usr/lib/alsa-lib /usr/lib64/alsa-lib \
             /usr/lib/*/alsa-lib /usr/local/lib/alsa-lib; do
        [ -e "$d/libasound_module_pcm_pulse.so" ] && return 0
    done
    return 1
}

if ! have_pulse_plugin; then
    say "alsa: installing the PulseAudio plugin"
    if command -v apt-get >/dev/null 2>&1; then
        DEBIAN_FRONTEND=noninteractive apt-get install -y libasound2-plugins >/dev/null 2>&1 || true
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y alsa-plugins-pulseaudio >/dev/null 2>&1 || true
    elif command -v pacman >/dev/null 2>&1; then
        pacman -Sy --noconfirm pulseaudio-alsa >/dev/null 2>&1 || true
    elif command -v zypper >/dev/null 2>&1; then
        zypper -n install alsa-plugins-pulseaudio >/dev/null 2>&1 || true
    fi
fi

if [ -f /etc/asound.conf ] && ! grep -qs "Added by AuBridge" /etc/asound.conf; then
    cp -n /etc/asound.conf /etc/asound.conf.pre-aubridge 2>/dev/null || true
fi
cat > /etc/asound.conf <<EOF
# Added by AuBridge: send ALSA's default PCM to the Android-side server.
pcm.!default {
    type pulse
}
ctl.!default {
    type pulse
}
# Escape hatch: raw card, only usable while Android's audio HAL is idle.
pcm.androidhw {
    type hw
    card 0
}
EOF
if have_pulse_plugin; then
    say "alsa: default PCM -> pulse"
else
    say "alsa: plugin not found; ALSA-only apps will not play (PulseAudio apps are fine)"
fi

# --- Convenience wrapper for bridge.sh ------------------------------------
cat > "$WRAPPER" <<'EOF'
#!/bin/sh
# Run AuBridge's bridge.sh from inside the chroot.
exec chroot /proc/1/root /system/bin/sh /data/adb/modules/aubridge/bin/bridge.sh "$@"
EOF
chmod 755 "$WRAPPER"
say "wrapper: $WRAPPER"

cat <<'EOF'

Done. Test it:
    android-audio status
    speaker-test -t sine -f 440 -c 2 -l 1     # ALSA
    paplay /usr/share/sounds/alsa/Front_Center.wav

If it is silent, check `android-audio status` and `android-audio log`.
EOF
