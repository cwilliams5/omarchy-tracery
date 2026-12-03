#!/bin/bash
# A private, invisible Hyprland with Omarchy's look, for Tracery's tests. It
# draws to virtual monitors nobody sees, has its own D-Bus session, and runs
# with HOME and the XDG folders in a scratch folder, so nothing on the real
# desktop moves, gets focus or is typed into, and no real file is written.
# (Copied from Kumiko's tests/nested.sh, itself from Latch's; first learned
# from mitschabaude/omarchy-alt-tab's tests/hidden-desktop.sh.)
#
#   nested.sh start        start it (monitor TEST-A, 1920x1080)
#   nested.sh run CMD...   run a command against it (hyprctl, qs, foot, ...)
#   nested.sh eval LUA     run Lua in it (hyprctl repl) and print what it returns
#   nested.sh window TITLE [WORKSPACE] [floating]   open a test window, wait for it
#   nested.sh shot OUT.png [GEOMETRY]   screenshot TEST-A (or a region "x,y wxh")
#   nested.sh toggle NAME on|off        an Omarchy toggle in the scratch HOME (reloads)
#   nested.sh stop         stop it and everything inside
#
# TRACERY_NESTED=<name> runs a separate one (its own state folder and hidden
# workspace), so two test runs at once don't stop each other's.
#
# What it loads, in Omarchy's order (~/.config/hypr/hyprland.lua):
#   Omarchy's bootstrap and helpers, its default looknfeel, the two animation
#   lines of its qconsole (tests/lua/omarchy_qconsole_anims.lua), the current
#   theme's hyprland.lua (copied into the scratch HOME), the scratch HOME's
#   ~/.config/hypr/looknfeel.lua, then Omarchy's toggles (which load the
#   workspace layouts and floating mode). Nothing else of Omarchy's: no
#   autostart, no bindings, no apps.
#
# The nested Hyprland is started by the desktop's Hyprland onto a hidden
# special workspace, and its own window there is switched off at once
# (output WAYLAND-1 disabled), so it draws only to its headless monitor.
# The test windows it opens draw there, on a workspace that is shown on
# TEST-A, so they answer Hyprland's pings.
set -euo pipefail

name=${TRACERY_NESTED:-tracery-nested}
[[ $name =~ ^tracery-nested[A-Za-z0-9_-]*$ ]] || { echo "TRACERY_NESTED must start with tracery-nested" >&2; exit 2; }
# The desktop's runtime folder (kept in the env file: commands run with that
# file sourced see the nested one's), where this script keeps its state.
host_rt=${NESTED_HOST_RUNTIME:-$XDG_RUNTIME_DIR}
state=$host_rt/$name
# The nested Hyprland's own runtime folder: its sockets, and everything
# Tracery keeps in $XDG_RUNTIME_DIR (the running marker, the status, the
# line's note), apart from every other run's. Short, because Unix socket
# paths stop at 107 characters and Hyprland's include its 61-character
# signature.
rt=$host_rt/tq-$(printf '%s' "$name" | md5sum | cut -c1-6)
here=$(cd "$(dirname "$0")" && pwd)

run() { (source "$state/env" && "$@"); }

# Empties the private runtime folder: a FUSE mount the session left there
# (GNOME's gvfs, if it started despite GVFS_DISABLE_FUSE) is unmounted first,
# or the folder can't be removed.
clear_rt() {
  [[ $rt == "$host_rt"/tq-* && -d $rt ]] || return 0
  local m
  for m in $(awk -v d="$rt/" 'index($2, d) == 1 { print $2 }' /proc/self/mounts); do
    fusermount3 -u "$m" 2>/dev/null || fusermount -u "$m" 2>/dev/null || true
  done
  rm -rf -- "$rt" 2>/dev/null || echo "warning: couldn't remove $rt" >&2
}

start() {
  if [[ -f $state/env ]]; then echo "already running (nested.sh stop)" >&2; exit 1; fi
  mkdir -p "$state"
  local home=$state/home
  [[ $home == "$XDG_RUNTIME_DIR"/tracery-nested*/home ]] && rm -rf -- "$home"
  mkdir -p "$home/.config/hypr" "$home/.config/omarchy" "$home/.local/state/omarchy/toggles/hypr" \
    "$home/.local/state/omarchy/current/theme" "$home/.cache" "$home/.local/share"
  echo "-- The toggles directory always needs a file (as Omarchy's flags.lua)." > "$home/.local/state/omarchy/toggles/hypr/flags.lua"
  : > "$home/.config/hypr/looknfeel.lua"
  # The current theme's Hyprland colours, copied (never linked: nothing in
  # here may write to the real files).
  local theme=$HOME/.local/state/omarchy/current/theme
  for f in hyprland.lua colors.toml; do
    [[ -f $theme/$f ]] && cp "$theme/$f" "$home/.local/state/omarchy/current/theme/$f"
  done
  : "${NESTED_MODE:=1920x1080}" "${NESTED_SCALE:=1}"
  cat > "$state/hyprland.lua" <<EOF
dofile("/usr/share/omarchy/default/hypr/bootstrap.lua")
require("default.hypr.helpers")
require("default.hypr.looknfeel")
dofile("$here/lua/omarchy_qconsole_anims.lua")
require("default.hypr.require_optional").module("omarchy.current.theme.hyprland")
require("default.hypr.require_optional").module("hypr.looknfeel")
require("default.hypr.toggles")
-- The nested session's own settings.
-- suppress_errors: config errors are still listed (hyprctl configerrors,
-- which the tests read) but the red error bar isn't drawn. Drawing its text
-- can freeze Hyprland 0.56.2 for good on a busy machine: hyprgraphics 0.5.1
-- loses the wakeup when the text is ready before the main thread starts
-- waiting for it (fixed upstream in hyprgraphics 0.7.0, "resource/gatherer:
-- fix lost wakeups"), and these tests make that bar appear many times.
hl.config({
  debug = { suppress_errors = true },
  misc = { disable_hyprland_logo = true, disable_splash_rendering = true },
  ecosystem = { no_update_news = true, no_donation_nag = true },
  input = { follow_mouse = 0 },
})
hl.monitor({ output = "WAYLAND-1", disabled = true })
hl.monitor({ output = "TEST-A", mode = "$NESTED_MODE", position = "0x0", scale = $NESTED_SCALE })
EOF
  # NESTED_EXTRA_LUA=<file>: appended to the config (the startup-line tests).
  [[ -n ${NESTED_EXTRA_LUA:-} ]] && cat "$NESTED_EXTRA_LUA" >> "$state/hyprland.lua"
  local host_focus instance
  host_focus=$(hyprctl activewindow -j | jq -r '.address // ""')
  # A Hyprland a crashed run left with this config would lose its sockets
  # when the folder is cleared: end it first.
  pkill -f "Hyprland --config $state/hyprland.lua" 2>/dev/null || true
  clear_rt
  mkdir -p "$rt" && chmod 700 "$rt"
  # Started by the desktop's Hyprland, in its own runtime folder, reaching
  # the desktop's Wayland socket by its full path.
  # Starting it is a dispatch on the desktop's Hyprland, and any dispatch
  # empties the desktop's list of config errors (R4-F11): refuse while that
  # list has something in it, so nobody's errors are hidden by a test run.
  if [ -z "${NESTED_ALLOW_CLEARING_ERRORS:-}" ] && [ -n "$(hyprctl -j configerrors 2>/dev/null | jq -r '.[]' 2>/dev/null | tr -d '[:space:]')" ]; then
    echo "nested.sh: the desktop's Hyprland has config errors (hyprctl configerrors); starting would empty that list." >&2
    echo "  Fix them first, or set NESTED_ALLOW_CLEARING_ERRORS=1." >&2
    exit 1
  fi
  hyprctl dispatch "hl.dsp.exec_cmd(\"env XDG_RUNTIME_DIR=$rt WAYLAND_DISPLAY=$host_rt/$WAYLAND_DISPLAY GVFS_DISABLE_FUSE=1 HOME=$home XDG_CONFIG_HOME=$home/.config XDG_STATE_HOME=$home/.local/state XDG_CACHE_HOME=$home/.cache XDG_DATA_HOME=$home/.local/share dbus-run-session --config-file=$here/nested-bus.conf -- Hyprland --config $state/hyprland.lua > $state/hyprland.log 2>&1\", { workspace = \"special:$name silent\", no_initial_focus = true })" >/dev/null
  # The only instance in its own runtime folder is ours. (Up to 30 s: two
  # starting at once, each with its own D-Bus session, can take a while.)
  for _ in $(seq 300); do
    # (hyprctl fails, or prints broken JSON, while there's no instance yet.)
    instance=$(XDG_RUNTIME_DIR=$rt hyprctl instances -j 2>/dev/null | jq -r '.[0] // empty | "\(.instance) \(.wl_socket) \(.pid)"' 2>/dev/null || true)
    [[ -n $instance ]] && break
    sleep 0.1
  done
  if [[ -z $instance ]]; then
    # Nothing may be left running: whatever started with our config goes.
    pkill -f "Hyprland --config $state/hyprland.lua" 2>/dev/null
    echo "nested Hyprland did not start; see $state/hyprland.log" >&2
    exit 1
  fi
  local signature socket pid
  read -r signature socket pid <<< "$instance"
  printf 'export HYPRLAND_INSTANCE_SIGNATURE=%s WAYLAND_DISPLAY=%s XDG_RUNTIME_DIR=%s NESTED_HOST_RUNTIME=%s NESTED_HOME=%s HOME=%s XDG_CONFIG_HOME=%s XDG_STATE_HOME=%s XDG_CACHE_HOME=%s XDG_DATA_HOME=%s\nNESTED_PID=%s\n' \
    "$signature" "$socket" "$rt" "$host_rt" "$home" "$home" "$home/.config" "$home/.local/state" "$home/.cache" "$home/.local/share" "$pid" > "$state/env"
  for _ in $(seq 50); do run hyprctl monitors >/dev/null 2>&1 && break; sleep 0.1; done
  run hyprctl output create headless TEST-A >/dev/null
  sleep 0.3
  if [[ $(hyprctl activewindow -j | jq -r '.address // ""') != "$host_focus" ]]; then
    echo "warning: host focus moved" >&2
  fi
  echo "started (pid $pid, $socket)"
}

window() { # window TITLE [WORKSPACE] [floating]
  local title=$1 ws=${2:-1} float=${3:-}
  local rules="workspace = \"$ws\""
  [[ $float == floating ]] && rules="$rules, float = true"
  run hyprctl dispatch "hl.dsp.exec_cmd(\"foot --app-id test-$title --title $title -e sh -c 'sleep 36000'\", { $rules })" >/dev/null
  for _ in $(seq 80); do
    run hyprctl clients -j | jq -e --arg t "$title" 'any(.title == $t)' >/dev/null && return 0
    sleep 0.1
  done
  echo "window $title did not open" >&2; return 1
}

shot() { # shot OUT.png [GEOMETRY]
  if [[ -n ${2:-} ]]; then run grim -g "$2" "$1"; else run grim -o TEST-A "$1"; fi
}

toggle() { # toggle NAME on|off: as omarchy-hyprland-toggle does, in the scratch HOME
  local home file
  home=$(source "$state/env"; echo "$NESTED_HOME")
  file=$home/.local/state/omarchy/toggles/hypr/$1.lua
  case $2 in
    on) cp "/usr/share/omarchy/default/hypr/toggles/$1.lua" "$file" ;;
    off) rm -f "$file" ;;
  esac
  run hyprctl reload >/dev/null
}

stop() {
  [[ -f $state/env ]] || { echo "not running"; return 0; }
  local pid
  pid=$(source "$state/env"; echo "$NESTED_PID")
  # Close every window first: Hyprland 0.56.2 segfaults on exit while a
  # window group is still open (Kumiko's finding).
  for a in $(run hyprctl clients -j 2>/dev/null | jq -r '.[].address'); do
    run hyprctl dispatch "hl.dsp.window.close({ window = \"address:$a\" })" >/dev/null 2>&1
  done
  for _ in $(seq 30); do [[ $(run hyprctl clients -j 2>/dev/null | jq length) == 0 ]] && break; sleep 0.1; done
  run hyprctl dispatch 'hl.dsp.exit()' >/dev/null 2>&1 || true
  for _ in $(seq 30); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  kill "$pid" 2>/dev/null || true
  rm -f "$state/env"
  sleep 0.3
  clear_rt
  echo "stopped"
}

case ${1:-} in
  start) start ;;
  stop) stop ;;
  run) shift; run "$@" ;;
  eval) shift; run hyprctl repl "$*" ;;
  window) shift; window "$@" ;;
  shot) shift; shot "$@" ;;
  toggle) shift; toggle "$@" ;;
  *) sed -n 2,15p "$0"; exit 2 ;;
esac
