#!/bin/bash
# Screenshots of the panel as it really draws: Omarchy's real kit and
# OverlayWindow, in a Quickshell connected to a private nested Hyprland
# (tests/nested.sh), on its headless monitor. Not a test: pictures to look
# at, for design reviews and the README.
#
#   tests/panel.shot.sh <out-dir>
#
# Nothing reaches the desktop: the nested Hyprland draws to a monitor
# nobody sees, the Quickshell has a scratch HOME and its own runtime folder
# (Hyprland's sockets linked in), so no marker or socket lands in the real
# one.
set -uo pipefail
out=${1:?usage: panel.shot.sh <out-dir>}
mkdir -p "$out"
out=$(cd "$out" && pwd)
repo=$(cd "$(dirname "$0")/.." && pwd)
export TRACERY_NESTED=${TRACERY_NESTED:-tracery-nested-shot}
nested=$repo/tests/nested.sh
dir=$(mktemp -d -t tracery-shot.XXXX)
# The Quickshell's runtime folder, short: Hyprland's socket path through it
# (run/hypr/<61-character signature>/.socket2.sock) must stay under 108
# characters, and a TMPDIR on disk (~/.cache/...) is too long for that.
run=$(mktemp -d -p "${XDG_RUNTIME_DIR:?}" tqs.XXXX)
qs_pid=""
cleanup() { [ -n "$qs_pid" ] && kill "$qs_pid" 2>/dev/null; "$nested" stop >/dev/null; rm -rf "$dir" "$run"; }
trap cleanup EXIT

# (sealed.sh keeps the real session's bus before the nested env replaces it.)
# shellcheck disable=SC1091
source "$repo/tests/sealed.sh"
"$nested" stop >/dev/null
NESTED_MODE=1600x1000 "$nested" start >/dev/null || { echo "nested Hyprland didn't start"; exit 1; }
# shellcheck disable=SC1090
source "$XDG_RUNTIME_DIR/$TRACERY_NESTED/env"
home=$NESTED_HOME

mkdir -p "$dir/repo" "$dir/cfg" "$dir/bin"
chmod 700 "$run"
ln -s "$XDG_RUNTIME_DIR/hypr" "$run/hypr"
(cd "$repo" && tar --exclude=.git --exclude=branding --exclude=docs --exclude=tests --exclude=media -cf - .) | (cd "$dir/repo" && tar -xf -)
ln -s /usr/share/omarchy/shell/Commons "$dir/cfg/Commons"
ln -s /usr/share/omarchy/shell/Ui "$dir/cfg/Ui"
printf '#!/bin/sh\nexit 0\n' > "$dir/bin/notify-send"; chmod +x "$dir/bin/notify-send"
cat > "$dir/cfg/shell.qml" <<EOF
import QtQuick
import Quickshell
import qs.Commons
import "file://$dir/repo/src" as T
ShellRoot {
  QtObject {
    id: fakeShell
    property var barConfig: ({ layout: {} })
    property var bar: ({ barHidden: false })
    function summon(id, payload) { panel.open(payload); return true }
    function hide(id) { panel.close(); return true }
  }
  T.Service { id: svc; shell: fakeShell; manifest: ({ id: "io.github.cwilliams5.tracery" }) }
  T.Panel { id: panel; service: svc; shell: fakeShell; manifest: ({ id: "io.github.cwilliams5.tracery" }) }
  ShellIpc {
    target: "tracery.shot"
    function open(): string { return String(svc.openPanel()) }
    function tab(name: string): string { panel.tab = name; return name }
    function scroll(y: int): string {
      var flick = panel.flickItem
      flick.contentY = Math.max(0, Math.min(y, flick.contentHeight - flick.height))
      return String(flick.contentY)
    }
  }
}
EOF

# Cody's playground look, plus a floating border, a styled shadow and Jelly
# wobble, so the panel has something to show.
cat > "$home/.config/omarchy/tracery.json" <<'EOF'
{
  "version": 1,
  "look": "lively",
  "motion": { "moves": "spring", "duration": 0.29, "bounce": 0.15, "workspaces": "slide", "open": "omarchy" },
  "tiled": { "glow": { "enabled": true, "range": 8, "power": 2, "opacity": 0.8 } },
  "floating": { "border": { "same": false, "width": 2, "colors": ["accent"] }, "shadow": { "enabled": true, "range": 24 } },
  "wobble": { "style": "jelly" },
  "motion_blur": { "enabled": true },
  "apps": [{ "class": "mpv", "dim": false }]
}
EOF

# The nested Hyprland's Wayland socket, by its full path (the Quickshell
# gets its own runtime folder). Checked first: without a display Qt aborts.
socket="$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
[ -S "$socket" ] || { echo "no Wayland socket at $socket"; exit 1; }
# TRACERY_EVENTS=<file>: Hyprland's event stream, kept (to see what reloads).
[ -n "${TRACERY_EVENTS:-}" ] && { socat -u "UNIX-CONNECT:$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock" - \
  | while IFS= read -r line; do echo "$(date +%T.%N | cut -c1-12) $line"; done > "$TRACERY_EVENTS" & }
env -u DISPLAY -u QT_QPA_PLATFORMTHEME PATH="$dir/bin:$PATH" XDG_RUNTIME_DIR="$run" WAYLAND_DISPLAY="$socket" QT_QPA_PLATFORM=wayland \
  qs -p "$dir/cfg" > "$dir/log.txt" 2>&1 &
qs_pid=$!
# Sealed, or no shots (tests/sealed.sh): the nested desktop's private bus
# and home for both, never the real desktop's display.
sleep 1
problems=$("$nested" check; sealed_problems "$qs_pid" "$home" "$NESTED_BUS")
[ -z "$problems" ] || { echo "not sealed:"; echo "$problems"; exit 1; }
# qs ipc finds an instance only on the display it was started with: the
# same full socket path.
shot() { XDG_RUNTIME_DIR="$run" WAYLAND_DISPLAY="$socket" qs ipc -p "$dir/cfg" call tracery.shot "$@" >/dev/null 2>&1; }
for _ in $(seq 40); do shot tab tiled && break; sleep 0.25; done
sleep 1
shot open; sleep 1.2
"$nested" shot "$out/panel-top.png"
shot scroll 420; sleep 0.5
"$nested" shot "$out/panel-motion.png"
shot scroll 520; sleep 0.5
"$nested" shot "$out/panel-tiled.png"
shot tab floating; sleep 0.3; shot scroll 520; sleep 0.5
"$nested" shot "$out/panel-floating.png"
shot scroll 5000; sleep 0.5
"$nested" shot "$out/panel-bottom.png"
grep -E "TypeError|ReferenceError|is not defined|Binding loop|Unable to assign" "$dir/log.txt" | head
cp "$dir/log.txt" "$out/quickshell.log"
ls "$out"
