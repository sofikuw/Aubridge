#!/system/bin/sh
# KernelSU "Action" button: show bridge status plus the most useful log lines.
MODDIR=${0%/*}
/system/bin/sh "$MODDIR/bin/bridge.sh" status
echo "--- pulseaudio ---"
/system/bin/sh "$MODDIR/bin/bridge.sh" log 6
echo "--- boot ---"
tail -n 3 /data/local/tmp/aubridge-boot.log 2>/dev/null || echo "(no boot log yet)"
