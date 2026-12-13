#!/system/bin/sh
# KernelSU / Magisk late-start service: bring up AuBridge after boot completes.
MODDIR=${0%/*}
LOG=/data/local/tmp/aubridge-boot.log
PREFIX=${AUBRIDGE_PREFIX:-/data/data/com.termux/files/usr}

if [ ! -x "$MODDIR/usr/bin/pulseaudio" ] && [ ! -x "$PREFIX/bin/pulseaudio" ]; then
    echo "$(date '+%F %T'): no pulseaudio: neither $MODDIR/usr nor $PREFIX (reinstall the module zip)" >> "$LOG"
    exit 0
fi

i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ $i -lt 150 ]; do
    sleep 2
    i=$((i + 1))
done
# Let the vendor HAL finish initialising: a stream opened seconds after boot has
# been seen to come up silent, and the next attempt then finds the HAL wedged.
sleep 10

echo "--- $(date '+%F %T'): boot autostart" >> "$LOG"
for attempt in 1 2; do
    if /system/bin/sh "$MODDIR/bin/bridge.sh" start >> "$LOG" 2>&1; then
        echo "$(date '+%F %T'): up on attempt $attempt" >> "$LOG"
        nohup /system/bin/sh "$MODDIR/bin/bridge.sh" watchdog 30 >/dev/null 2>&1 &
        echo "$(date '+%F %T'): watchdog armed" >> "$LOG"
        exit 0
    fi
    sleep 10
done
echo "$(date '+%F %T'): failed after 2 attempts" >> "$LOG"
