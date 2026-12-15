#!/bin/bash
# Try Hyprland 0.57's wobbly windows in the running session, before Tracery
# offers them (the wobble spike). Writes no file: the next Hyprland reload
# (a theme change, a config save, `hyprctl reload`) turns it off again, and
# so does `try.sh off`.
#
#   try.sh default     Hyprland's own: stiffness 200, damping 12, intensity 0.2
#   try.sh subtle      firmer, settles fast:       300, 22, 0.12
#   try.sh jelly       softer, more bounce:        150,  6, 0.35
#   try.sh custom STIFFNESS DAMPING INTENSITY      (e.g. custom 250 10 0.25)
#   try.sh off
#   try.sh blur [SAMPLES]   motion blur too (2-64 copies, Hyprland's own 7)
#   try.sh blur off
#
# Windows wobble while they move: dragged (they bend around where you hold
# them), and in every animated move (tiles making room, swaps, a floating
# window moved by a key). Fullscreen windows don't. Measured in a nested
# Hyprland: about 2.4x Hyprland's CPU while windows are moving, nothing once
# they settle.
#
# Like any `hyprctl eval`, it empties Hyprland's list of config errors, so it
# refuses while that list has any.
set -u
num() { [[ $1 =~ ^[0-9]+([.][0-9]+)?$ ]] || { echo "not a number: $1" >&2; exit 2; }; }
if [[ ${1:-} == blur ]]; then
  if [[ -n $(hyprctl configerrors 2>/dev/null | tr -d '[:space:]') ]]; then
    echo "Hyprland lists config errors; this would empty that list. Fix them first (hyprctl configerrors)." >&2
    exit 1
  fi
  if [[ ${2:-} == off ]]; then
    hyprctl eval 'hl.config({ decoration = { motion_blur = { enabled = false } } })'
  else
    n=${2:-7}; [[ $n =~ ^[0-9]+$ ]] && (( n >= 2 && n <= 64 )) || { echo "samples: 2 to 64" >&2; exit 2; }
    hyprctl eval "hl.config({ decoration = { motion_blur = { enabled = true, samples = $n } } })"
  fi
  for o in enabled samples; do printf '  %-10s %s\n' "$o" "$(hyprctl getoption "decoration:motion_blur:$o" | head -1 | sed 's/^[a-z]*: //')"; done
  exit 0
fi
case ${1:-} in
  default) s=200; d=12; i=0.2 ;;
  subtle)  s=300; d=22; i=0.12 ;;
  jelly)   s=150; d=6;  i=0.35 ;;
  custom)  s=${2:-}; d=${3:-}; i=${4:-}; num "$s"; num "$d"; num "$i" ;;
  off)     s= ;;
  *) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
if [[ -n $(hyprctl configerrors 2>/dev/null | tr -d '[:space:]') ]]; then
  echo "Hyprland lists config errors; this would empty that list. Fix them first (hyprctl configerrors)." >&2
  exit 1
fi
if [[ -z $s ]]; then
  lua='hl.config({ decoration = { wobble = { enabled = false } } })'
else
  lua="hl.config({ decoration = { wobble = { enabled = true, stiffness = $s, damping = $d, intensity = $i } } })"
fi
hyprctl eval "$lua"
for o in enabled stiffness damping intensity; do
  printf '  %-10s %s\n' "$o" "$(hyprctl getoption "decoration:wobble:$o" | head -1 | sed 's/^[a-z]*: //')"
done
