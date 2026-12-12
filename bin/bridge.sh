#!/system/bin/sh
# AuBridge: PulseAudio + AAudio sink for Linux chroots on rooted Android.
#
# The PulseAudio server is Termux's build, executed inside Android's own userspace
# (bionic), so audio goes through AudioFlinger: it mixes with Android apps, follows
# the volume keys and reroutes on headphone/BT changes.
#
# The chroot reaches the server through a unix socket in /dev, which is shared
# between Android and a bind-mounted chroot.

PREFIX=${AUBRIDGE_PREFIX:-/data/data/com.termux/files/usr}
CONF=${AUBRIDGE_CONF:-/data/adb/aubridge.conf}
LOGFILE=/data/local/tmp/aubridge.log

# Defaults (overridable from the config file).
SOCKET=/dev/aubridge-native
SINK=module-aaudio-sink
SINK_ARGS="sink_name=speaker rate=48000"
DELAY_MS=0
TCP_PORT=0
[ -f "$CONF" ] && . "$CONF"

export PREFIX
export LD_LIBRARY_PATH=$PREFIX/lib
export PATH=$PREFIX/bin:$PATH
# PulseAudio needs a writable HOME on the Android side; the caller may have a
# chroot HOME (e.g. /root) that does not exist here.
export HOME=${AUBRIDGE_HOME:-/data/data/com.termux/files/home}
export TMPDIR=$PREFIX/tmp
export PULSE_SERVER=unix:$SOCKET

PA_BIN=$PREFIX/bin/pulseaudio

say() {
    echo "$*"
    mkdir -p "$PREFIX/tmp" 2>/dev/null
    if [ -d "$PREFIX/tmp" ]; then
        echo "$(date '+%F %T') $*" >> "$PREFIX/tmp/aubridge.log"
    else
        echo "$(date '+%F %T') $*" >> "$LOGFILE"
    fi
}

pidof_pa() {
    for p in /proc/[0-9]*/cmdline; do
        if { tr '\0' ' ' < "$p"; } 2>/dev/null | grep -q "$PA_BIN"; then
            echo "$p" | cut -d/ -f3
            return 0
        fi
    done
    return 1
}

require_pulseaudio() {
    if [ ! -x "$PA_BIN" ]; then
        say "ERROR: $PA_BIN not found."
        say "Install Termux (F-Droid), open it once, then run: pkg install pulseaudio"
        say "Alternatively see tools/fetch-termux-pulseaudio.py in the AuBridge repo."
        return 1
    fi
}

start() {
    require_pulseaudio || return 1
    if pidof_pa >/dev/null; then
        echo "already running pid=$(pidof_pa)"
        return 0
    fi

    mkdir -p "$HOME" "$PREFIX/tmp" "$PREFIX/var/run" 2>/dev/null

    ARGS=$SINK_ARGS
    if [ "${DELAY_MS:-0}" -gt 0 ] 2>/dev/null; then
        # A larger AAudio ring buffer delays audio without extra CPU or drift.
        ARGS="$ARGS latency=$DELAY_MS"
    fi

    set -- \
        --load="$SINK $ARGS" \
        --load="module-native-protocol-unix socket=$SOCKET auth-anonymous=1" \
        --load="module-cli-protocol-unix socket=${SOCKET%-native}-cli" \
        --load="module-suspend-on-idle timeout=10"

    if [ "${TCP_PORT:-0}" -gt 0 ] 2>/dev/null; then
        set -- "$@" --load="module-native-protocol-tcp listen=127.0.0.1 port=$TCP_PORT auth-anonymous=1"
    fi

    nohup "$PA_BIN" -n \
        --exit-idle-time=-1 \
        --disallow-exit \
        --log-target=file:$PREFIX/tmp/pulseaudio.log \
        --log-level=notice \
        "$@" >/dev/null 2>&1 &

    i=0
    while [ $i -lt 60 ]; do
        if pactl info >/dev/null 2>&1; then
            pactl set-default-sink speaker >/dev/null 2>&1
            pactl set-sink-volume speaker 100% >/dev/null 2>&1
            echo "ready: pid=$(pidof_pa) sink=$(pactl get-default-sink) delay=${DELAY_MS}ms"
            return 0
        fi
        sleep 0.25
        i=$((i + 1))
    done
    say "FAILED to start; last lines of $PREFIX/tmp/pulseaudio.log:"
    tail -20 "$PREFIX/tmp/pulseaudio.log" 2>/dev/null
    return 1
}

stop() {
    pid=$(pidof_pa) || { echo "not running"; return 0; }
    kill "$pid" 2>/dev/null
    sleep 1
    kill -9 "$pid" 2>/dev/null
    rm -f "$SOCKET" "${SOCKET%-native}-cli"
    echo "stopped"
}

case "$1" in
start|"")
    start
    ;;
stop)
    stop
    ;;
restart)
    stop >/dev/null 2>&1
    start
    ;;
status)
    if pid=$(pidof_pa); then
        echo "AuBridge running pid=$pid delay=${DELAY_MS}ms socket=$SOCKET"
        pactl info 2>/dev/null | sed -n 's/^\(Server Version\|Default Sink\|Default Sample\).*/  \1/p'
        pactl list sinks short 2>/dev/null | sed 's/^/  /'
        echo "  client latency: $(pactl list sinks 2>/dev/null | sed -n 's/.*configured \([0-9]*\) usec.*/\1/p') usec"
    else
        echo "AuBridge not running"
        exit 1
    fi
    ;;
volume)
    [ -n "$2" ] || { echo "usage: $0 volume <0-100>"; exit 2; }
    pactl set-sink-volume "$(pactl get-default-sink)" "$2%" || exit 1
    pactl get-sink-volume "$(pactl get-default-sink)"
    ;;
delay)
    [ -n "$2" ] || { echo "usage: $0 delay <ms>   (0 disables)"; exit 2; }
    mkdir -p "$(dirname "$CONF")"
    {
        echo "# AuBridge config - written by 'bridge.sh delay'"
        echo "SOCKET=${SOCKET:-/dev/aubridge-native}"
        echo "SINK=$SINK"
        echo "SINK_ARGS=\"$SINK_ARGS\""
        echo "DELAY_MS=$2"
        echo "TCP_PORT=${TCP_PORT:-0}"
    } > "$CONF"
    echo "delay set to $2 ms in $CONF"
    stop >/dev/null 2>&1
    exec "$0" start
    ;;
log)
    tail -n "${2:-30}" "$PREFIX/tmp/pulseaudio.log" /data/local/tmp/aubridge.log 2>/dev/null
    ;;
version)
    echo "AuBridge v1.0.0"
    ;;
*)
    echo "usage: $0 {start|stop|restart|status|volume <n>|delay <ms>|log [lines]|version}"
    exit 2
    ;;
esac
