#!/system/bin/sh
# Installer hook (KernelSU and Magisk).

# The launcher is always invoked through /system/bin/sh, but keep it executable
# for people running it by hand.
[ -f "$MODPATH/bin/bridge.sh" ] && chmod 0755 "$MODPATH/bin/bridge.sh"
[ -f "$MODPATH/service.sh" ] && chmod 0755 "$MODPATH/service.sh"
[ -f "$MODPATH/action.sh" ] && chmod 0755 "$MODPATH/action.sh"

ui_print "- AuBridge: PulseAudio + AAudio sink for chroots"

PREFIX=${AUBRIDGE_PREFIX:-/data/data/com.termux/files/usr}
if [ -x "$PREFIX/bin/pulseaudio" ]; then
    ui_print "- Found Termux PulseAudio in $PREFIX"
else
    ui_print "! Termux PulseAudio not found in $PREFIX"
    ui_print "! Install Termux (F-Droid), open it once, then run:"
    ui_print "!     pkg install pulseaudio"
    ui_print "! Reboot after installing it, or start the bridge manually:"
    ui_print "!     sh /data/adb/modules/aubridge/bin/bridge.sh start"
fi

ui_print "- Chroot client config lives in chroot/ of the repo"
ui_print "- Config file (optional): /data/adb/aubridge.conf"
