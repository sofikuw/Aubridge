#!/system/bin/sh
# AuBridge: PulseAudio + AAudio sink for Linux chroots on rooted Android.
#
# The PulseAudio server is Termux's build, executed inside Android's own userspace
# (bionic), so audio goes through AudioFlinger: it mixes with Android apps, follows
# the volume keys and reroutes on headphone/BT changes.
#
# The chroot reaches the server through a unix socket in /dev, which is shared
# between Android and a bind-mounted chroot.

MODDIR=$(CDPATH= cd -- "${0%/*}/.." && pwd)

# Prefer the PulseAudio shipped with the module, so Termux is not required.
# AUBRIDGE_PREFIX overrides it; the Termux prefix is the last resort.
if [ -n "${AUBRIDGE_PREFIX:-}" ]; then
    PREFIX=$AUBRIDGE_PREFIX
elif [ -x "$MODDIR/usr/bin/pulseaudio" ]; then
    PREFIX=$MODDIR/usr
else
    PREFIX=/data/data/com.termux/files/usr
fi
CONF=${AUBRIDGE_CONF:-/data/adb/aubridge.conf}
LOGFILE=/data/local/tmp/aubridge.log
WATCHDOG_PID=/data/local/tmp/aubridge-watchdog.pid

# Defaults (overridable from the config file).
SOCKET=/dev/aubridge-native
SINK=module-aaudio-sink
SINK_ARGS="sink_name=speaker rate=48000"
DELAY_MS=0
TCP_PORT=0
SUSPEND_ON_IDLE=0
[ -f "$CONF" ] && . "$CONF"

export PREFIX
export PATH=$PREFIX/bin:$PATH
# Bundled builds keep modules (and the libs they link) in lib/pulseaudio, not
# in the compiled-in Termux path. Termux's build uses an absolute RUNPATH, so
# both directories must be on the loader path for a relocated copy.
export LD_LIBRARY_PATH=$PREFIX/lib:$PREFIX/lib/pulseaudio
DL_SEARCH=
if [ -d "$PREFIX/lib/pulseaudio/modules" ]; then
    export LD_LIBRARY_PATH=$LD_LIBRARY_PATH:$PREFIX/lib/pulseaudio/modules
    DL_SEARCH="--dl-search-path=$PREFIX/lib/pulseaudio/modules"
fi
# PulseAudio needs a HOME it owns. The Termux home is a 0700 directory owned by
# the Termux app uid, which the root-run server rejects with EACCES, and a
# chroot HOME (e.g. /root) does not exist here. Use a private one by default.
export HOME=${AUBRIDGE_HOME:-/data/local/tmp/aubridge-home}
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
    # Match argv[0] exactly: a chroot shell whose *command text* mentions the
    # binary must not be mistaken for the server.
    for p in /proc/[0-9]*/cmdline; do
        [ "$({ tr '\0' '\n' < "$p"; } 2>/dev/null | sed -n 1p)" = "$PA_BIN" ] || continue
        echo "$p" | cut -d/ -f3
        return 0
    done
    return 1
}

require_pulseaudio() {
    if [ ! -x "$PA_BIN" ]; then
        say "ERROR: $PA_BIN not found."
        if [ -d "$PREFIX" ]; then
            say "This prefix exists but has no pulseaudio (no bundled copy here, Termux incomplete)."
            say "Reinstall the module zip, or run inside Termux: pkg install pulseaudio"
        else
            say "No bundled PulseAudio and no Termux prefix at $PREFIX."
            say "Reinstall the module zip, or install Termux and run: pkg install pulseaudio"
        fi
        say "Alternatively see tools/fetch-termux-pulseaudio.py in the AuBridge repo."
        return 1
    fi
}

spawn_server() {
    ARGS=$SINK_ARGS
    if [ "${DELAY_MS:-0}" -gt 0 ] 2>/dev/null; then
        # A larger AAudio ring buffer delays audio without extra CPU or drift.
        ARGS="$ARGS latency=$DELAY_MS"
    fi

    set -- \
        --load="$SINK $ARGS" \
        --load="module-native-protocol-unix socket=$SOCKET auth-anonymous=1"

    # Default off: suspending the AAudio sink and resuming it later has been seen
    # to wedge the server on this device (listening, never answering). Keeping the
    # stream open costs some power but stays reliable. Set SUSPEND_ON_IDLE=1 in
    # /data/adb/aubridge.conf to get the old behaviour back.
    if [ "${SUSPEND_ON_IDLE:-0}" = 1 ]; then
        set -- "$@" --load="module-suspend-on-idle timeout=10"
    fi

    if [ "${TCP_PORT:-0}" -gt 0 ] 2>/dev/null; then
        set -- "$@" --load="module-native-protocol-tcp listen=127.0.0.1 port=$TCP_PORT auth-anonymous=1"
    fi

    if [ -n "$DL_SEARCH" ]; then
        set -- "$DL_SEARCH" "$@"
    fi

    nohup "$PA_BIN" -n \
        --exit-idle-time=-1 \
        --disallow-exit \
        --log-target=file:$PREFIX/tmp/pulseaudio.log \
        --log-level=notice \
        "$@" >/dev/null 2>&1 &
}

server_answers() {
    timeout 3 pactl info >/dev/null 2>&1
}

# The first AAudio stream open takes 10-15 s on a cold audio HAL and longer just
# after boot. Give it a real budget instead of killing a server that is still
# opening the device.
wait_ready() {
    deadline=$(( $(date +%s) + ${1:-120} ))
    while [ "$(date +%s)" -lt "$deadline" ]; do
        server_answers && return 0
        sleep 1
    done
    return 1
}

kill_pa() {
    pid=$(pidof_pa) || { rm -f "$SOCKET" "${SOCKET%-native}-cli"; return 0; }
    pid=${pid%% *}
    kill "$pid" 2>/dev/null
    i=0
    # Never SIGKILL a server that still has the AAudio stream open: this vendor
    # HAL has been seen to stay wedged for minutes afterwards, and the stream
    # opened next can come up silent. SIGTERM makes PulseAudio close it cleanly
    # within a few hundred ms.
    while kill -0 "$pid" 2>/dev/null && [ $i -lt 120 ]; do
        sleep 0.25
        i=$((i + 1))
    done
    if kill -0 "$pid" 2>/dev/null; then
        say "pulseaudio ignored SIGTERM for 30s, killing pid=$pid"
        kill -9 "$pid" 2>/dev/null
        sleep 1
    fi
    rm -f "$SOCKET" "${SOCKET%-native}-cli"
}

start() {
    require_pulseaudio || return 1
    if pidof_pa >/dev/null; then
        echo "already running pid=$(pidof_pa)"
        return 0
    fi

    mkdir -p "$HOME" "$PREFIX/tmp" "$PREFIX/var/run" 2>/dev/null

    attempt=1
    while [ $attempt -le 2 ]; do
        spawn_server
        if wait_ready; then
            pactl set-default-sink speaker >/dev/null 2>&1
            pactl set-sink-volume speaker 100% >/dev/null 2>&1
            sleep 0.2
            # The AAudio sink has been seen to answer once and then wedge; do not
            # report a server that stopped responding a moment later.
            if server_answers; then
                echo "ready: pid=$(pidof_pa) sink=$(pactl get-default-sink 2>/dev/null || echo speaker) delay=${DELAY_MS}ms"
                return 0
            fi
            say "server stopped answering right after start (attempt $attempt)"
        else
            say "server did not become ready (attempt $attempt)"
        fi
        kill_pa
        sleep 3
        attempt=$((attempt + 1))
    done

    say "FAILED to start; last lines of $PREFIX/tmp/pulseaudio.log:"
    tail -20 "$PREFIX/tmp/pulseaudio.log" 2>/dev/null
    return 1
}

watchdog_pid() {
    [ -f "$WATCHDOG_PID" ] || return 1
    p=$(cat "$WATCHDOG_PID" 2>/dev/null)
    [ -n "$p" ] || return 1
    kill -0 "$p" 2>/dev/null || return 1
    # Guard against a stale pid file after a reboot.
    tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null | grep -q watchdog || return 1
    echo "$p"
}

stop() {
    if p=$(watchdog_pid); then
        kill "$p" 2>/dev/null
        i=0
        while kill -0 "$p" 2>/dev/null && [ $i -lt 20 ]; do
            sleep 0.25
            i=$((i + 1))
        done
        kill -9 "$p" 2>/dev/null
    fi
    rm -f "$WATCHDOG_PID"
    if ! pidof_pa >/dev/null; then
        echo "not running"
        return 0
    fi
    kill_pa
    echo "stopped"
}

arm_watchdog() {
    interval=${1:-30}
    if p=$(watchdog_pid); then
        say "watchdog: already running pid=$p"
        return 0
    fi
    nohup /system/bin/sh "$MODDIR/bin/bridge.sh" watchdog "$interval" >/dev/null 2>&1 &
    say "watchdog: armed every ${interval}s"
}

watchdog() {
    interval=${1:-30}
    if p=$(watchdog_pid); then
        echo "watchdog already running pid=$p"
        return 0
    fi
    echo $$ > "$WATCHDOG_PID"
    fails=0
    say "watchdog: every ${interval}s"
    while :; do
        sleep "$interval"
        if server_answers; then
            fails=0
            continue
        fi
        fails=$((fails + 1))
        say "watchdog: server not answering ($fails)"
        [ "$fails" -ge 2 ] || continue
        kill_pa
        sleep 2
        if start; then
            say "watchdog: restarted pid=$(pidof_pa)"
        else
            say "watchdog: restart failed"
        fi
        fails=0
    done
}

case "$1" in
start|"")
    start
    ;;
stop)
    stop
    ;;
restart)
    wd=0
    watchdog_pid >/dev/null && wd=1
    stop >/dev/null 2>&1
    if start; then
        [ "$wd" = 1 ] && arm_watchdog
    else
        exit 1
    fi
    ;;
status)
    if pid=$(pidof_pa); then
        if pactl info >/dev/null 2>&1; then
            echo "AuBridge running pid=$pid delay=${DELAY_MS}ms socket=$SOCKET"
            pactl list sinks short 2>/dev/null | sed 's/^/  /'
            echo "  configured latency: $(pactl list sinks 2>/dev/null | sed -n 's/.*configured \([0-9]*\) usec.*/\1/p') usec"
        else
            echo "AuBridge pid=$pid is not answering clients (wedged), run: $0 restart"
            exit 1
        fi
    else
        echo "AuBridge not running"
        echo "Start it with: $0 start"
        if [ -s /data/local/tmp/aubridge-boot.log ]; then
            echo "Last boot log:"
            tail -n 3 /data/local/tmp/aubridge-boot.log | sed 's/^/  /'
        fi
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
        echo "SUSPEND_ON_IDLE=${SUSPEND_ON_IDLE:-0}"
    } > "$CONF"
    echo "delay set to $2 ms in $CONF"
    stop >/dev/null 2>&1
    exec "$0" start
    ;;
watchdog)
    watchdog "${2:-30}"
    ;;
log)
    tail -n "${2:-30}" "$PREFIX/tmp/pulseaudio.log" /data/local/tmp/aubridge.log 2>/dev/null
    ;;
version)
    echo "AuBridge v1.1.1"
    ;;
*)
    echo "usage: $0 {start|stop|restart|status|watchdog [sec]|volume <n>|delay <ms>|log [lines]|version}"
    exit 2
    ;;
esac
