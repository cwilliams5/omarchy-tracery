#!/bin/bash
# build.sh <out>: builds vptr (the media rig's pointer) to <out>, outside the
# repo. Needs gcc, wayland-scanner and libwayland-client (Omarchy has them).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${1:?build.sh <out>}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
xml=$here/wlr-virtual-pointer-unstable-v1.xml
wayland-scanner client-header "$xml" "$tmp/wlr-virtual-pointer-unstable-v1-client-protocol.h"
wayland-scanner private-code "$xml" "$tmp/wlr-virtual-pointer-unstable-v1-protocol.c"
gcc -O2 -Wall -Wextra -I"$tmp" -o "$out" "$here/vptr.c" "$tmp/wlr-virtual-pointer-unstable-v1-protocol.c" $(pkg-config --cflags --libs wayland-client)
