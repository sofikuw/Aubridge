#!/bin/sh
# Shrink the fetched Termux prefix to what the server actually loads.
#
# Everything else (headers, man pages, X11/dbus helper files, unloaded modules,
# extra binaries) is dead weight in a Magisk/KernelSU zip.
set -eu
P=${1:?usage: trim-bundle.sh <prefix>}

[ -x "$P/bin/pulseaudio" ] || { echo "no pulseaudio in $P" >&2; exit 1; }

rm -rf "$P/share" "$P/include" "$P/lib/cmake" "$P/lib/pkgconfig" \
       "$P/lib/dbus-1.0" "$P/lib/X11" "$P/lib/alsa"
rm -f "$P/lib"/*.la "$P/lib"/*.a

# Only these modules are loaded by bridge.sh.
for keep in module-aaudio-sink.so \
            module-native-protocol-unix.so \
            module-native-protocol-tcp.so \
            module-suspend-on-idle.so; do
    [ -f "$P/lib/pulseaudio/modules/$keep" ] || echo "warning: $keep missing" >&2
done
# Keep the lib*.so runtime libraries in that directory: the modules link
# against them (libprotocol-native.so and friends).
find "$P/lib/pulseaudio/modules" -type f -name 'module-*.so' \
    ! -name 'module-aaudio-sink.so' \
    ! -name 'module-native-protocol-unix.so' \
    ! -name 'module-native-protocol-tcp.so' \
    ! -name 'module-suspend-on-idle.so' \
    -delete

# The server needs the daemon and the client tool used for status/volume.
mkdir -p "$P/.bin"
for b in pulseaudio pactl; do
    cp -a "$P/bin/$b" "$P/.bin/"
done
rm -rf "$P/bin"
mv "$P/.bin" "$P/bin"

du -sh "$P" 2>/dev/null || true
