#!/bin/bash
# Try it with Sash loaded (the maintainer's maximize plugin, which many of
# the same users run): Sash takes over every maximize on a floating
# workspace and reads a moved maximized window as a drag that restores it.
# Tracery's Try it has to leave both alone (R4-F4, R5-M2).
#
#   tests/sash.test.sh             (Sash from ~/Work/omarchy-sash/sash.lua)
#   TRACERY_SASH=<sash.lua> tests/sash.test.sh
#
# Skipped (and passing) when there's no Sash file. Runs in a private nested
# Hyprland (tests/nested.sh, TRACERY_NESTED, default tracery-nested-sash),
# never on the desktop.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
nested=$repo/tests/nested.sh
export TRACERY_NESTED=${TRACERY_NESTED:-tracery-nested-sash}
sash=${TRACERY_SASH:-$HOME/Work/omarchy-sash/sash.lua}
if [ ! -r "$sash" ]; then
  echo "ok - skipped: no Sash at $sash (TRACERY_SASH=<sash.lua> to point at one)"
  exit 0
fi

dir=$(mktemp -d -t tracery-sash-test.XXXXXX)
qs_pid=""
cleanup() {
  [ -n "$qs_pid" ] && kill "$qs_pid" 2>/dev/null
  [ "${KEEP:-}" = 1 ] || "$nested" stop >/dev/null
  rm -rf "$dir"
}
trap cleanup EXIT

# Sash as its installer loads it: its settings table, then the file.
printf 'sash = { drag_to_restore = true, release_timeout_ms = 2000 }\ndofile("%s")\n' "$sash" > "$dir/sash-extra.lua"
"$nested" stop >/dev/null
NESTED_EXTRA_LUA="$dir/sash-extra.lua" "$nested" start >/dev/null || { echo "not ok - the nested Hyprland didn't start"; exit 1; }
source "$XDG_RUNTIME_DIR/$TRACERY_NESTED/env"
home=$NESTED_HOME
mkdir -p "$home/.config/omarchy"
printf '{"motion": {"moves": "spring", "duration": 0.3, "bounce": 0.15}}\n' > "$home/.config/omarchy/tracery.json"

mkdir -p "$dir/repo" "$dir/cfg" "$dir/bin"
(cd "$repo" && tar --exclude=.git --exclude=branding --exclude=docs --exclude=tests -cf - .) | (cd "$dir/repo" && tar -xf -)
ln -s /usr/share/omarchy/shell/Commons "$dir/cfg/Commons"
ln -s /usr/share/omarchy/shell/Ui "$dir/cfg/Ui"
printf '#!/bin/sh\necho "notify-send $*" >> "%s/calls.txt"\n' "$dir" > "$dir/bin/notify-send"
chmod +x "$dir/bin/notify-send"
cat > "$dir/cfg/shell.qml" <<EOF
import QtQuick
import Quickshell
import qs.Commons
import "file://$dir/repo" as T
ShellRoot {
  QtObject { id: fakeShell; property var barConfig: ({ layout: {} }); property var bar: ({ barHidden: false }) }
  T.Service { id: svc; shell: fakeShell }
  ShellIpc {
    target: "tracery.sashtest"
    function state(): string { return JSON.stringify({ state: svc.applyState, trying: svc.trying, result: svc.tryResult }) }
    function tryIt(): string { return svc.tryMotion(false) }
  }
}
EOF
PATH="$dir/bin:$PATH" QT_QPA_PLATFORM=offscreen qs -p "$dir/cfg" >> "$dir/log.txt" 2>&1 &
qs_pid=$!

fail=0
h() { "$nested" run hyprctl "$@"; }
tt() { qs ipc -p "$dir/cfg" call tracery.sashtest "$@" 2>/dev/null; }
check() { if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "not ok - $1"; echo "    got:  $2"; echo "    want: $3"; fail=1; fi; }
wait_for() { local n=$(( $1 * 20 )); shift; for _ in $(seq "$n"); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done; return 1; }
applied() { [ "$(tt state | jq -r .state)" = applied ]; }
win() { h clients -j | jq -c --arg t "$1" '.[] | select(.title == $t) | {at, size, fullscreen, sash: ([.tags[] | select(startswith("sash-maximized"))] | length > 0)}'; }
addr() { h clients -j | jq -r --arg t "$1" '.[] | select(.title == $t) | .address'; }
done_trying() { [ "$(tt state | jq -r .trying)" = false ]; }

check "Sash is loaded in the nested Hyprland" "$(h repl 'type(rawget(_G, "sash")) == "table" and sash.status and sash.status():match("^sash [%d.]+: on") ~= nil' | tr -d '\n')" "true"
wait_for 10 applied
check "Tracery applied its look" "$(tt state | jq -r .state)" "applied"

# A floating workspace with one window, focused.
h eval 'o.workspace_mode({ workspace = "1", mode = "floating" })' >/dev/null
"$nested" window plain 1 >/dev/null
h dispatch "hl.dsp.focus({ window = \"address:$(addr plain)\" })" >/dev/null; sleep 0.6
before=$(win plain)

# Try it on it: moved and back (Sash leaves moves alone), never maximized.
check "try it on a floating window" "$(tt tryIt)" "trying"
wait_for 6 done_trying
check "...moved and put back, the same size, not Sash-maximized" "$(win plain)" "$before"
check "...and said it tried" "$(tt state | jq -r .result)" "tried"

# Maximized by Sash (any maximize on a floating workspace becomes Sash's).
h dispatch "hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"set\", window = \"address:$(addr plain)\" })" >/dev/null
sash_maxed() { [ "$(win plain | jq -r .sash)" = true ]; }
wait_for 3 sash_maxed
maxed=$(win plain)
check "Sash took the maximize over (its tag on the window)" "$(echo "$maxed" | jq -r .sash)" "true"
check "try it on the Sash-maximized window: not tried" "$(tt tryIt)" "trying"
wait_for 6 done_trying; sleep 1
check "...said as maximized, and the window still Sash-maximized, where it was" "$(tt state | jq -r .result),$(win plain)" "maximized,$maxed"

if grep -E "ReferenceError|TypeError|is not defined" "$dir/log.txt" >/dev/null; then
  echo "not ok - QML errors in the log:"; grep -E "ReferenceError|TypeError|is not defined" "$dir/log.txt" | head -10 | sed 's/^/    /'; fail=1
else
  echo "ok - no QML errors in the log"
fi
exit $fail
