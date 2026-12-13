#!/bin/sh
# Build the installable KernelSU/Magisk zip.
#
# Downloads Termux's PulseAudio packages, trims them to the modules the bridge
# loads, and stages them under usr/ so the module works without the Termux app.
# Set AUBRIDGE_NO_BUNDLE=1 to build without it (Termux fallback only).
set -eu
cd "$(dirname "$0")"

version=$(sed -n 's/^version=//p' module.prop)
out="$(pwd)/Aubridge-${version}.zip"
stage=.build/module
deb_cache=.build/debs

rm -rf "$stage"
mkdir -p "$stage"
cp module.prop customize.sh service.sh action.sh NOTICE "$stage/"
cp -a bin "$stage/"

if [ "${AUBRIDGE_NO_BUNDLE:-0}" != 1 ]; then
    python3 tools/fetch-termux-pulseaudio.py \
        --dest "$stage/usr" \
        --keep-debs "$deb_cache" \
        --manifest "$stage/usr/BUNDLE-MANIFEST.txt"
    sh tools/trim-bundle.sh "$stage/usr"
else
    echo "building without bundled PulseAudio (Termux required)"
fi

chmod 0755 "$stage/bin/bridge.sh" "$stage/service.sh" "$stage/action.sh"
rm -f "$out"
(cd "$stage" && zip -9 -r "$out" . >/dev/null)

echo "built ${out##*/} ($(du -h "$out" | cut -f1))"
