#!/bin/sh
# Build the installable KernelSU/Magisk zip.
set -eu
cd "$(dirname "$0")"

version=$(sed -n 's/^version=//p' module.prop)
out="Aubridge-${version}.zip"
rm -f "$out"

zip -9 -r "$out" \
    module.prop \
    customize.sh \
    service.sh \
    action.sh \
    bin \
    -x '*.DS_Store' >/dev/null

echo "built $out"
unzip -l "$out" | tail -n +4 | sed '$d' | awk '{printf "  %-8s %s\n", $1, $4}'
