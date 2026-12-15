#!/bin/bash
# The wobble spike (Hyprland 0.57's decoration.wobble), in a private nested
# Hyprland (tests/nested.sh: sealed, invisible, its own HOME and bus).
#
# For each setting below: the same burst of animated moves (tiled windows
# swapping, a floating window moved), then idle. Prints Hyprland's CPU time
# over the burst and over the idle that follows (10 ms resolution), and
# saves screenshots taken while a floating window moves.
#
#   docs/research/wobble/measure.sh OUTDIR
#
# Stops on battery (a long run once drained the laptop).
set -u
here=$(cd "$(dirname "$0")/../../.." && pwd)
out=${1:?usage: measure.sh OUTDIR}
mkdir -p "$out"
N="$here/tests/nested.sh"
export TRACERY_NESTED=tracery-nested-wobble
"$N" start >/dev/null || exit 1
trap '"$N" stop >/dev/null 2>&1' EXIT
state=${XDG_RUNTIME_DIR:?}/$TRACERY_NESTED
pid=$(source "$state/env"; echo "$NESTED_PID")
[[ $pid =~ ^[0-9]+$ ]] || { echo "no nested Hyprland pid" >&2; exit 1; }
h() { "$N" run hyprctl "$@"; }
cpu() { awk '{print $14 + $15}' "/proc/$pid/stat"; }   # clock ticks (1/100 s)
on_ac() { [[ $(cat /sys/class/power_supply/ADP1/online 2>/dev/null) == 1 ]]; }
addr() { h clients -j | jq -r --arg t "$1" '.[] | select(.title == $t) | .address'; }

"$N" window one 1 >/dev/null && "$N" window two 1 >/dev/null && "$N" window three 1 >/dev/null \
  && "$N" window floaty 1 floating >/dev/null || { echo "windows didn't open" >&2; exit 1; }
one=$(addr one); floaty=$(addr floaty)
h dispatch "hl.dsp.focus({ workspace = \"1\" })" >/dev/null

# name | Lua run after a reload (the nested config has Omarchy 4.6's look)
settings=(
  "omarchy|"
  "wobble-default|hl.config({ decoration = { wobble = { enabled = true } } })"
  "wobble-jelly|hl.config({ decoration = { wobble = { enabled = true, stiffness = 150, damping = 6, intensity = 0.35 } } })"
  "wobble-subtle|hl.config({ decoration = { wobble = { enabled = true, stiffness = 300, damping = 22, intensity = 0.12 } } })"
  "wobble-mesh32|hl.config({ decoration = { wobble = { enabled = true, mesh = 32 } } })"
  "spring|hl.curve(\"tw\", { type = \"spring\", mass = 1, stiffness = 180, damping = 18 }) hl.animation({ leaf = \"windowsMove\", enabled = true, speed = 1, spring = \"tw\" })"
  "blur-7|hl.config({ decoration = { motion_blur = { enabled = true, samples = 7 } } })"
  "blur-16|hl.config({ decoration = { motion_blur = { enabled = true, samples = 16 } } })"
  "blur+jelly|hl.config({ decoration = { motion_blur = { enabled = true, samples = 7 }, wobble = { enabled = true, stiffness = 150, damping = 6, intensity = 0.35 } } })"
  "spring+wobble|hl.curve(\"tw\", { type = \"spring\", mass = 1, stiffness = 180, damping = 18 }) hl.animation({ leaf = \"windowsMove\", enabled = true, speed = 1, spring = \"tw\" }) hl.config({ decoration = { wobble = { enabled = true } } })"
)

printf '%-15s %10s %10s %s\n' setting "burst(ms)" "idle(ms)" "applied"
# ONLY=a,b: just those settings (and Omarchy's look, the baseline).
for s in "${settings[@]}"; do
  [[ -n ${ONLY:-} && ${s%%|*} != omarchy && ,$ONLY, != *",${s%%|*},"* ]] && continue
  on_ac || { echo "on battery: stopping" >&2; exit 3; }
  name=${s%%|*}; lua=${s#*|}
  h reload >/dev/null; sleep 1.5
  got="-"
  [[ -n $lua ]] && got=$("$N" eval "$lua; return tostring(hl.get_config(\"decoration.wobble.enabled\")) .. \" blur \" .. tostring(hl.get_config(\"decoration.motion_blur.enabled\"))" 2>&1 | tr -d '\n' | cut -c1-40)
  sleep 1
  c0=$(cpu)
  for i in $(seq 12); do
    h dispatch "hl.dsp.window.swap({ direction = \"r\", window = \"address:$one\" })" >/dev/null; sleep 0.5
    h dispatch "hl.dsp.window.swap({ direction = \"l\", window = \"address:$one\" })" >/dev/null; sleep 0.5
  done
  for i in $(seq 6); do
    h dispatch "hl.dsp.window.move({ x = 300, y = 0, relative = true, window = \"address:$floaty\" })" >/dev/null; sleep 0.6
    h dispatch "hl.dsp.window.move({ x = -300, y = 0, relative = true, window = \"address:$floaty\" })" >/dev/null; sleep 0.6
  done
  c1=$(cpu); sleep 10; c2=$(cpu)
  printf '%-15s %10d %10d %s\n' "$name" $(( (c1 - c0) * 10 )) $(( (c2 - c1) * 10 )) "$got"
  # Mid-move shots of the floating window (its titlebar included).
  h dispatch "hl.dsp.window.move({ x = 400, y = 120, relative = true, window = \"address:$floaty\" })" >/dev/null
  for k in 1 2 3; do "$N" shot "$out/$name-move$k.png" >/dev/null 2>&1; done
  sleep 1
  h dispatch "hl.dsp.window.move({ x = -400, y = -120, relative = true, window = \"address:$floaty\" })" >/dev/null; sleep 1
done
