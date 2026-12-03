#!/bin/bash
# place-window.sh <address> <x> <y> <w> <h>   (run inside the rig: rig.sh run bash place-window.sh ...)
#
# Floats a window, sizes it and moves it to x,y (logical pixels), then reads
# the result back. A just-opened window sometimes ignores the first float and
# stays tiled, or keeps its old size, so it retries until the window really
# is where it was asked to be (within 2 px), up to 10 times.
#
# Only touch windows you opened (shoot.sh finds them by workspace and class). Draw the
# window's content after placing it: text printed at the first size stays
# wrapped at that size.
set -uo pipefail
address=${1:?address}; x=${2:?x}; y=${3:?y}; w=${4:?w}; h=${5:?h}
win="address:$address"

state() { hyprctl clients -j | jq -r --arg a "$address" \
  '.[] | select(.address == $a) | "\(.floating) \(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"'; }

near() { [ $(( $1 > $2 ? $1 - $2 : $2 - $1 )) -le 2 ]; }

for try in $(seq 1 10); do
  read -r floating ax ay aw ah <<< "$(state)"
  [ -z "${floating:-}" ] && { echo "place-window: no window $address" >&2; exit 1; }
  if [ "$floating" = true ] && near "$ax" "$x" && near "$ay" "$y" && near "$aw" "$w" && near "$ah" "$h"; then
    [ "$try" -gt 1 ] && echo "placed after $((try - 1)) attempt(s)" >&2
    exit 0
  fi
  if [ "$floating" != true ]; then
    hyprctl dispatch "hl.dsp.window.float({ action = \"set\", window = \"$win\" })" >/dev/null
    sleep 0.3
  fi
  hyprctl dispatch "hl.dsp.window.resize({ x = $w, y = $h, relative = false, window = \"$win\" })" >/dev/null
  hyprctl dispatch "hl.dsp.window.move({ x = $x, y = $y, relative = false, window = \"$win\" })" >/dev/null
  sleep 0.25
done
read -r floating ax ay aw ah <<< "$(state)"
echo "place-window: still at floating=$floating ${ax},${ay} ${aw}x${ah}, wanted ${x},${y} ${w}x${h}" >&2
exit 1
