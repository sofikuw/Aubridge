#!/system/bin/sh
# KernelSU / Magisk late-start service: bring up AuBridge after boot completes.
MODDIR=${0%/*}
LOG=/data/local/tmp/aubridge-boot.log
PREFIX=${AUBRIDGE_PREFIX:-/data/data/com.termux/files/usr}

if [ ! -x "$PREFIX/bin/pulseaudio" ]; then
    if [ -d "$PREFIX" ]; then
        echo "$(date '+%F %T'): Termux installed but pulseaudio missing, run: pkg install pulseaudio" >> "$LOG"
    else
        echo "$(date '+%F %T'): Termux not installed (no $PREFIX), skipping" >> "$LOG"
    fi
    exit 0
fi

i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ $i -lt 150 ]; do
    sleep 2
    i=$((i + 1))
done
sleep 5

echo "--- $(date '+%F %T'): boot autostart" >> "$LOG"
for attempt in 1 2 3; do
    if /system/bin/sh "$MODDIR/bin/bridge.sh" start >> "$LOG" 2>&1; then
        echo "$(date '+%F %T'): up on attempt $attempt" >> "$LOG"
        exit 0
    fi
    sleep 10
done
echo "$(date '+%F %T'): failed after 3 attempts" >> "$LOG"
