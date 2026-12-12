#!/system/bin/sh
# KernelSU "Action" button: show bridge status and the last log lines.
MODDIR=${0%/*}
/system/bin/sh "$MODDIR/bin/bridge.sh" status
echo "---"
/system/bin/sh "$MODDIR/bin/bridge.sh" log 8
