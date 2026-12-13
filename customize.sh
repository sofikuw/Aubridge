#!/system/bin/sh
# Installer hook (KernelSU and Magisk).

# The launcher is always invoked through /system/bin/sh, but keep it executable
# for people running it by hand.
[ -f "$MODPATH/bin/bridge.sh" ] && chmod 0755 "$MODPATH/bin/bridge.sh"
[ -f "$MODPATH/service.sh" ] && chmod 0755 "$MODPATH/service.sh"
[ -f "$MODPATH/action.sh" ] && chmod 0755 "$MODPATH/action.sh"

ui_print "- AuBridge: PulseAudio + AAudio sink for chroots"

# KernelSU/Magisk extraction does not always keep the zip's exec bits.
if [ -d "$MODPATH/usr/bin" ]; then
    chmod 0755 "$MODPATH/usr/bin/"* 2>/dev/null
fi

if [ -x "$MODPATH/usr/bin/pulseaudio" ]; then
    ui_print "- Bundled PulseAudio found (Termux not required)"
else
    ui_print "! No bundled PulseAudio in this zip (source build?)"
    ui_print "! Falling back to Termux: install it from F-Droid, open once, then"
    ui_print "!   pkg install pulseaudio"
fi

ui_print "- In the chroot, run: sh /path/to/chroot/setup.sh"
ui_print "- Or see chroot/setup.sh in the AuBridge repo"
ui_print "- Config file (optional): /data/adb/aubridge.conf"
