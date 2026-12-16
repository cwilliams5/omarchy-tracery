#!/bin/bash
# Tracery for real, end to end: the real Service.qml in an offscreen
# Quickshell, connected to a private nested Hyprland that runs Omarchy's
# look (tests/nested.sh). Settings go in through the scratch HOME's
# tracery.json; what Hyprland ends up doing is read back with
# `hyprctl animations -j` and `getoption`.
#
# Nothing reaches the desktop: the nested Hyprland draws to a headless
# monitor, has its own HOME and a private D-Bus that starts nothing, and its
# window on the desktop is switched off as it starts; the test's Quickshell
# gets the same (from the nested env file) and no DISPLAY. Both are checked
# (tests/sealed.sh). The only stand-in is notify-send.
#
#   tests/nested.test.sh            run it (about 30 s)
#   KEEP=1 tests/nested.test.sh     leave the nested Hyprland running after
#   TRACERY_NESTED=tracery-nested-x tests/nested.test.sh   a separate one
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
nested=$repo/tests/nested.sh
dir=$(mktemp -d -t tracery-nested-test.XXXXXX)
qs_pid=""
cleanup() {
  [ -n "$qs_pid" ] && kill "$qs_pid" 2>/dev/null
  [ "${KEEP:-}" = 1 ] || "$nested" stop >/dev/null
  rm -rf "$dir"
}
trap cleanup EXIT

# (The real session's bus and runtime folder, kept by sealed.sh before the
# nested env file replaces them.)
# shellcheck disable=SC1091
source "$repo/tests/sealed.sh"
"$nested" stop >/dev/null
"$nested" start >/dev/null || { echo "not ok - the nested Hyprland didn't start"; exit 1; }
# shellcheck disable=SC1091
source "$XDG_RUNTIME_DIR/${TRACERY_NESTED:-tracery-nested}/env"
home=$NESTED_HOME
cfgfile=$home/.config/omarchy/tracery.json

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
import "file://$dir/repo/src" as T
ShellRoot {
  QtObject { id: fakeShell; property var barConfig: ({ layout: {} }); property var bar: ({ barHidden: false }) }
  Loader { id: svcLoader; active: true; sourceComponent: Component { T.Service { shell: fakeShell } } }
  readonly property var svc: svcLoader.item
  ShellIpc {
    target: "tracery.nestedtest"
    function state(): string {
      if (!svc) return JSON.stringify({ loaded: false })
      return JSON.stringify({ loaded: true, state: svc.applyState, status: svc.statusText, problem: svc.settingsProblem })
    }
    function service(on: bool): string { svcLoader.active = on; return String(!!svc) }
  }
}
EOF

# Cody's playground picks: spring, quick, light bounce, workspace slide,
# Omarchy's pop-in, the bold glow.
cat > "$cfgfile" <<'EOF'
{
  "motion": { "moves": "spring", "duration": 0.29, "bounce": 0.15, "workspaces": "slide", "open": "omarchy" },
  "tiled": { "glow": { "enabled": true, "range": 8, "power": 2, "opacity": 0.8, "sweep": "once" } }
}
EOF

start_qs() {
  # The shipped takeover wait (3 s), not a shortened one. (No DISPLAY and no
  # platform theme: a gtk3 theme starts GTK, which would find a display.)
  env -u DISPLAY -u QT_QPA_PLATFORMTHEME PATH="$dir/bin:$PATH" QT_QPA_PLATFORM=offscreen qs -p "$dir/cfg" >> "$dir/log.txt" 2>&1 &
  qs_pid=$!
}
start_qs

fail=0
h() { "$nested" run hyprctl "$@"; }
anim() { h animations -j | jq -c --arg n "$1" '.[0][] | select(.name == $n) | {o: .overridden, c: .bezier, e: .enabled, s: .style}'; }
opt() { h getoption "$1" -j | jq -r "${2:-.int // .bool // .custom // .gradient}"; }
applied() { h repl 'type(rawget(_G, "tracery")) == "table" and #tracery.keys or "none"'; }
tt() { qs ipc -p "$dir/cfg" call tracery.nestedtest "$@" 2>/dev/null; }
# (TRACERY_FAIL_FAST, set by tests/mutate.js: stop at the first failure.)
check() { if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "not ok - $1"; echo "    got:  $2"; echo "    want: $3"; fail=1; [ -n "${TRACERY_FAIL_FAST:-}" ] && exit 1; fi; }
wait_for() { # wait_for <seconds> <command...>: until the command succeeds
  local n=$(( $1 * 20 )); shift
  for _ in $(seq "$n"); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done; return 1
}
is_applied() { [ "$(applied)" = "$1" ]; }

OMARCHY_MOVE='{"o":false,"c":"","e":true,"s":""}'
SPRING_MOVE='{"o":true,"c":"spring:traceryMove","e":true,"s":""}'

check "before Tracery: Omarchy's look (window moves inherit, workspaces off, no glow)" \
  "$(anim windowsMove),$(anim workspaces | jq -r .e),$(opt decoration:glow:enabled .bool)" "$OMARCHY_MOVE,false,false"

wait_for 10 is_applied 4
# The seals (tests/sealed.sh): the nested desktop on a private bus that
# starts nothing, with its scratch home; the test's Quickshell on that bus
# with that home, never the real desktop's display.
check "the nested desktop is sealed (private bus that starts nothing, scratch home)" "$("$nested" check)" ""
check "the test's Quickshell is sealed (the nested desktop's private bus, its home)" "$(sealed_problems "$qs_pid" "$home" "$NESTED_BUS")" ""
check "started: Cody's look is applied (4 things set)" "$(applied)" "4"
check "...window moves spring" "$(anim windowsMove)" "$SPRING_MOVE"
check "...workspaces slide on the spring" "$(anim workspaces)" '{"o":true,"c":"spring:traceryMove","e":true,"s":"slide"}'
check "...windows still open with Omarchy's pop-in" "$(anim windowsIn)" '{"o":true,"c":"easeOutQuint","e":true,"s":"popin 87%"}'
check "...the drop-down terminal keeps Omarchy's slide" "$(anim specialWorkspaceIn)" '{"o":true,"c":"easeOutQuint","e":true,"s":"slide top"}'
check "...the glow is on, in the theme's border colours at 0.8" "$(opt decoration:glow:enabled .bool),$(opt decoration:glow:color .gradient | cut -c1-2)" "true,cc"
theme_border=$(h getoption general:col.active_border -j | jq -r .gradient | sed 's/\(^\| \)\([0-9a-f]\{2\}\)\([0-9a-f]\{6\}\)/\1cc\3/g')
check "...exactly those colours" "$(opt decoration:glow:color .gradient)" "$theme_border"
check "...the sweep runs once" "$(anim glowangle | jq -r .s)" "once"

# A config reload starts Hyprland's Lua afresh; Tracery applies again.
t0=$(date +%s%N)
h reload >/dev/null
wait_for 5 is_applied 4
t1=$(date +%s%N)
gap=$(( (t1 - t0) / 1000000 ))
check "after a config reload, the look is back" "$(applied),$(anim windowsMove)" "4,$SPRING_MOVE"
echo "# re-applied ${gap} ms after the reload command (Sash's loader: about 40 ms)"
check "...within half a second" "$([ "$gap" -lt 500 ] && echo yes)" "yes"

# Setting less: the glow off. Tracery reloads and applies the smaller look.
jq '.tiled.glow.enabled = false' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
wait_for 5 is_applied 2
check "the glow switched off: Omarchy's (no glow), the motion stays" "$(applied),$(opt decoration:glow:enabled .bool),$(anim windowsMove)" "2,false,$SPRING_MOVE"
check "...and the sweep is Hyprland's default again (off)" "$(anim glowangle)" '{"o":true,"c":"default","e":false,"s":""}'

# Setting more applies in place, without a reload.
reloads_before=$(grep -c "reloading Hyprland" "$dir/log.txt")
jq '.motion.open = "slide"' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
wait_for 5 is_applied 4
check "opening windows slide: applied in place, no reload" "$(anim windowsIn | jq -r .s),$(( $(grep -c "reloading Hyprland" "$dir/log.txt") - reloads_before ))" "slide,0"
jq '.motion.duration = 0.6 | .motion.bounce = 0.4' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
sleep 0.8
check "a slower, bouncier spring: in place too" "$(( $(grep -c "reloading Hyprland" "$dir/log.txt") - reloads_before )),$(anim windowsMove | jq -r .c)" "0,spring:traceryMove"

# An editor saving in place empties the file for a moment: the look must
# not flash to Omarchy's (which would reload Hyprland twice).
reloads_before=$(grep -c "reloading Hyprland" "$dir/log.txt")
text=$(cat "$cfgfile"); : > "$cfgfile"; sleep 0.15; printf '%s\n' "$text" > "$cfgfile"; sleep 1
check "an in-place save doesn't reload Hyprland" "$(( $(grep -c "reloading Hyprland" "$dir/log.txt") - reloads_before )),$(applied)" "0,4"

# Omarchy's Animations Off wins (rule 4).
"$nested" toggle no-animations on
wait_for 5 is_applied 0
check "Animations Off: Tracery stands down" "$(applied),$(anim windowsMove),$(opt animations:enabled .bool)" "0,$OMARCHY_MOVE,false"
check "...and says why" "$(tt state | jq -r '.status | test("stood down: .*no-animations")')" "true"
"$nested" toggle no-animations off
wait_for 5 is_applied 4
check "Animations back on: so is the look" "$(applied),$(anim windowsMove)" "4,$SPRING_MOVE"

# Turned off: Omarchy's look, nothing of Tracery's left.
tt service false >/dev/null
wait_for 5 is_applied none
check "turned off: Hyprland reloaded, nothing of Tracery's left" "$(applied),$(anim windowsMove),$(anim workspaces | jq -r .e),$(anim windowsIn | jq -r .s)" "none,$OMARCHY_MOVE,false,popin 87%"
tt service true >/dev/null
wait_for 5 is_applied 4
check "turned back on: the look is back" "$(applied)" "4"

# Off and straight back on (a plugin update, Quickshell reloading its
# files): the new copy takes over and Hyprland is never reloaded, so
# Omarchy's look never flashes (R2-G2). A reload would lose this probe.
h eval 'tracery_probe = true' >/dev/null
tt service false >/dev/null; tt service true >/dev/null; sleep 1.2
check "off and straight back on: no reload, the look kept" "$(h repl 'rawget(_G, "tracery_probe") == true'),$(applied)" "true,4"

# Removed by hand while it was off: no tracery.json means Omarchy's look.
mv "$cfgfile" "$dir/saved.json"
tt service false >/dev/null; wait_for 5 is_applied none
tt service true >/dev/null; sleep 1.2
check "no settings file: nothing applied" "$(applied)" "0"
# With nothing to apply, Tracery doesn't eval after a reload, so a config
# error stays listed for whoever checks (R1-M2; with a look, any eval
# empties the list: CLAUDE.md, platform facts).
printf 'hl.config({ general = { not_an_option = 1 } })\n' > "$home/.config/hypr/looknfeel.lua"
h reload >/dev/null; sleep 0.8
check "an empty look leaves Hyprland's config errors listed after a reload" "$(h configerrors | grep -c not_an_option)" "1"
: > "$home/.config/hypr/looknfeel.lua"; h reload >/dev/null; sleep 0.3
mv "$dir/saved.json" "$cfgfile"
h reload >/dev/null
wait_for 5 is_applied 4
check "...a file that appears is read on the next config reload" "$(applied)" "4"

# Decoration: a border in a palette colour, dimming, a border of their own
# for floating windows, and the shadow's style.
# (Omarchy's PiP rule first, as its pip.lua sets it before Tracery's look.)
h eval 'hl.window_rule({ name = "test-pip", match = { tag = "pip" }, border_size = 0 })' >/dev/null
jq '.tiled.border = {"enabled": true, "width": 4, "colors": ["accent"]}
  | .tiled.dim = {"enabled": true, "strength": 0.3}
  | .floating.border = {"same": false, "width": 1, "colors": ["magenta"]}
  | .floating.shadow = {"enabled": true, "range": 33, "colors": ["#ff0000"], "opacity": 0.5}' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
wait_for 5 is_applied 13
accent=$(sed -n 's/^accent *= *"#\([0-9a-fA-F]\{6\}\)".*/\1/p' "$home/.local/state/omarchy/current/theme/colors.toml" | tr 'A-F' 'a-f')
check "decoration applied in place (13 things set)" "$(applied)" "13"
check "...the border: 4 px in the theme's accent" "$(opt general:border_size .int),$(opt general:col.active_border .gradient)" "4,ff$accent 45deg"
check "...dimming at 0.3" "$(opt decoration:dim_inactive .bool),$(opt decoration:dim_strength .float | cut -c1-4)" "true,0.30"
check "...the shadow's size, while shadows stay off (no workspace floats yet)" "$(opt decoration:shadow:range .int),$(opt decoration:shadow:enabled .bool)" "33,false"

# Floating windows dim on their own while tiled ones don't (2026-12-02): a
# rule keeps tiled windows from dimming, by the window's own state, which
# Hyprland checks again when a window floats or tiles.
jq '.tiled.dim.enabled = false | .floating.dim = {"same": false, "enabled": true}' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
"$nested" window dimmy 1 >/dev/null
dimmy=$(h clients -j | jq -r '.[] | select(.title == "dimmy") | .address')
nodim() { h getprop "address:$1" no_dim 2>/dev/null | tr -d '\n'; }
tiled_nodim() { [ "$(nodim "$dimmy")" = true ]; }
wait_for 10 tiled_nodim
check "floating windows dim on their own: dimming on, and a tiled window never dims" "$(opt decoration:dim_inactive .bool),$(nodim "$dimmy")" "true,true"
h dispatch "hl.dsp.window.float({ action = \"toggle\", window = \"address:$dimmy\" })" >/dev/null; sleep 0.3
check "...the same window toggled floating dims" "$(nodim "$dimmy")" "false"
h dispatch "hl.dsp.window.float({ action = \"toggle\", window = \"address:$dimmy\" })" >/dev/null; sleep 0.3
check "...and tiled again, it doesn't" "$(nodim "$dimmy")" "true"
h dispatch "hl.dsp.window.close({ window = \"address:$dimmy\" })" >/dev/null; sleep 0.3
jq '.tiled.dim.enabled = true | .floating.dim = {"same": true}' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
wait_for 10 is_applied 13

# Super + L floats a workspace at runtime: Omarchy turns shadows on for its
# windows and sets their style, replacing Tracery's, without a reload.
# Tracery applies again once the windows have settled.
"$nested" window floaty 1 >/dev/null
h eval 'o.workspace_mode({ workspace = "1", mode = "floating" })' >/dev/null
sleep 0.15
check "Omarchy's floating mode set its shadow (16 px)" "$(opt decoration:shadow:range .int),$(opt decoration:shadow:enabled .bool)" "16,true"
shadow_back() { [ "$(opt decoration:shadow:range .int)" = 33 ]; }
wait_for 3 shadow_back
check "...and Tracery's style is back once the window settled" "$(opt decoration:shadow:range .int),$(opt decoration:shadow:color .gradient)" "33,80ff0000 45deg"
check "...shadows on only through Omarchy's scoping (no_shadow on everything else)" "$(h repl 'hl.get_config("decoration.shadow.enabled")')" "true"
floaty=$(h clients -j | jq -r '.[] | select(.title == "floaty") | .address')
check "...the floating window has Omarchy's tag" "$(h clients -j | jq -r '.[] | select(.title == "floaty") | .tags | index("omarchy-floating-workspace") != null')" "true"
check "...and Tracery's floating border: 1 px" "$(h getprop "address:$floaty" border_size 2>/dev/null | tr -d '\n')" "1"
# No glow on floating windows alone: Hyprland 0.57's no_glow rule (the step
# waited for 0.57; this is its first run on a real one, Omarchy 4.6). The
# tiled glow on (off again after: the suite has it off here); the floating
# window gets no_glow, and loses it again.
n0=$(applied)
jq '.tiled.glow.enabled = true | .floating.glow = {"same": false}' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
noglow() { [ "$(h getprop "address:$floaty" no_glow 2>/dev/null | tr -d '\n')" = "$1" ]; }
wait_for 6 noglow true
check "no glow on floating windows (0.57's no_glow): the floating window has it, the glow itself still on" \
  "$(h getprop "address:$floaty" no_glow 2>/dev/null | tr -d '\n'),$(opt decoration:glow:enabled .bool)" "true,true"
jq '.tiled.glow.enabled = false | .floating.glow = {"same": true}' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
wait_for 6 noglow false
wait_for 6 is_applied "$n0"
check "...the same glow again: the rule gone" "$(h getprop "address:$floaty" no_glow 2>/dev/null | tr -d '\n'),$(applied)" "false,$n0"
# Wobbly windows on a real 0.57: Jelly's numbers in Hyprland, tiled windows
# kept from it by no_wobble (the window's own state: a window floating on a
# tiled workspace still wobbles), floating ones not; taken away, Hyprland's
# own off again.
"$nested" window tiley 2 >/dev/null
"$nested" window floatz 2 floating >/dev/null
tiley=$(h clients -j | jq -r '.[] | select(.title == "tiley") | .address')
floatz=$(h clients -j | jq -r '.[] | select(.title == "floatz") | .address')
jq '.wobble = {"style": "jelly", "tiled": false}' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
nowobble() { [ "$(h getprop "address:$tiley" no_wobble 2>/dev/null | tr -d '\n')" = "$1" ]; }
wait_for 6 nowobble true
check "wobbly windows (Jelly, tiled off) on a real 0.57: Hyprland has its numbers; the tiled window no_wobble, the floating one not" \
  "$(opt decoration:wobble:enabled .bool),$(h getoption decoration:wobble:stiffness -j | jq -r '.float | floor'),$(h getoption decoration:wobble:intensity -j | jq -r '.float * 100 | round'),$(h getprop "address:$tiley" no_wobble 2>/dev/null | tr -d '\n'),$(h clients -j | jq -r --arg a "$floatz" '.[] | select(.address == $a) | .floating'),$(h getprop "address:$floatz" no_wobble 2>/dev/null | tr -d '\n')" \
  "true,151,35,true,true,false"
jq 'del(.wobble)' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
wobble_off() { [ "$(opt decoration:wobble:enabled .bool)" = false ]; }
wait_for 6 wobble_off
wait_for 6 is_applied "$n0"
check "...taken away: Hyprland's own (off), the rule gone" "$(opt decoration:wobble:enabled .bool),$(h getprop "address:$tiley" no_wobble 2>/dev/null | tr -d '\n'),$(applied)" "false,false,$n0"
h dispatch "hl.dsp.window.close({ window = \"address:$tiley\" })" >/dev/null
h dispatch "hl.dsp.window.close({ window = \"address:$floatz\" })" >/dev/null; sleep 0.3
# Motion blur on a real Hyprland: on with its copies, and off again.
jq '.motion_blur = {"enabled": true, "detail": "smooth"}' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
blur_is() { [ "$(opt decoration:motion_blur:enabled .bool)" = "$1" ]; }
wait_for 6 blur_is true
check "motion blur on a real Hyprland: on, 16 copies" "$(opt decoration:motion_blur:enabled .bool),$(opt decoration:motion_blur:samples .int)" "true,16"
jq 'del(.motion_blur)' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
wait_for 6 blur_is false
wait_for 6 is_applied "$n0"
check "...taken away: Hyprland's own (off)" "$(opt decoration:motion_blur:enabled .bool),$(applied)" "false,$n0"
# A window another rule keeps borderless (Omarchy's PiP rule, registered
# before Tracery's) stays so: in Hyprland the last rule wins.
"$nested" window pippy 1 >/dev/null; sleep 0.3
pippy=$(h clients -j | jq -r '.[] | select(.title == "pippy") | .address')
h dispatch "hl.dsp.window.tag({ tag = \"+pip\", window = \"address:$pippy\" })" >/dev/null; sleep 0.2
check "...but a window Omarchy's PiP rule keeps borderless stays at 0" "$(h getprop "address:$pippy" border_size 2>/dev/null | tr -d '\n')" "0"
check "...and, with dimming on, it never dims (R10-F1)" "$(h getprop "address:$pippy" no_dim 2>/dev/null | tr -d '\n')" "true"
h dispatch "hl.dsp.window.close({ window = \"address:$pippy\" })" >/dev/null; sleep 0.3

# An empty workspace floated at runtime (R3-G8): Omarchy's floating set-up
# runs then (first in this Lua state) and no window tells Tracery; the
# first window opening there brings Tracery's shadow style back.
# (The floating window from before goes first: its Omarchy tags would make
# the reload set floating up at load already.)
h dispatch "hl.dsp.window.close({ window = \"address:$floaty\" })" >/dev/null; sleep 0.3
h eval 'o.workspace_mode({ workspace = "1", mode = "dwindle" })' >/dev/null
n=$(grep -c "applying (config reloaded)" "$dir/log.txt")
reapplied() { [ "$(grep -c "applying (config reloaded)" "$dir/log.txt")" -gt "$n" ]; }
h reload >/dev/null; wait_for 5 reapplied; wait_for 5 shadow_back
h eval 'o.workspace_mode({ workspace = "8", mode = "floating" })' >/dev/null; sleep 0.3
check "an empty workspace floated: Omarchy's set-up took the shadow over" "$(opt decoration:shadow:range .int)" "16"
"$nested" window lonely 8 >/dev/null
wait_for 3 shadow_back
check "...a window opening there brings Tracery's shadow style back (R3-G8)" "$(opt decoration:shadow:range .int)" "33"
# Another window there, Tracery's shadow as it set it: nothing sent (the
# chunk's record matches what getoption reads back, colours included).
n=$(grep -c "replaced the shadow" "$dir/log.txt")
"$nested" window lonely2 8 >/dev/null; sleep 1
check "...another window there, the shadow as Tracery set it: nothing sent (R4-L2)" "$(( $(grep -c "replaced the shadow" "$dir/log.txt") - n ))" "0"
for t in lonely lonely2; do
  a=$(h clients -j | jq -r --arg t "$t" '.[] | select(.title == $t) | .address')
  h dispatch "hl.dsp.window.close({ window = \"address:$a\" })" >/dev/null
done
h eval 'o.workspace_mode({ workspace = "8", mode = "dwindle" })' >/dev/null
# A colour-only style (size and power as Omarchy's): still told apart (R4-L2).
cp "$cfgfile" "$dir/before-colour.json"
jq '.floating.shadow = {"enabled": true, "range": 16, "power": 3, "colors": ["#ff0000"], "opacity": 0.5}' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
red() { opt decoration:shadow:color .gradient | grep -qi 'ff0000'; }
wait_for 5 red
# (hyprctl reload answers before the reload is done: wait for Tracery's
# apply after it, so the float below lands in the fresh Lua state.)
n=$(grep -c "applying (config reloaded)" "$dir/log.txt")
h reload >/dev/null; wait_for 5 reapplied; wait_for 5 red
h eval 'o.workspace_mode({ workspace = "9", mode = "floating" })' >/dev/null; sleep 0.3
check "a colour-only shadow style: Omarchy's set-up took it over" "$(red && echo red || echo omarchy)" "omarchy"
"$nested" window tinted 9 >/dev/null
wait_for 3 red
check "...a window opening there brings Tracery's colour back" "$(red && echo red || echo omarchy)" "red"
a=$(h clients -j | jq -r '.[] | select(.title == "tinted") | .address')
h dispatch "hl.dsp.window.close({ window = \"address:$a\" })" >/dev/null
h eval 'o.workspace_mode({ workspace = "9", mode = "dwindle" })' >/dev/null
cat "$dir/before-colour.json" > "$cfgfile"; wait_for 5 shadow_back

# An app of its own (B6): never dims. The class has a dot and a dash, so a
# real RE2 (Hyprland's) checks the escaping: it matches itself only.
"$nested" window a.b 1 >/dev/null; "$nested" window aXb 1 >/dev/null
jq '.apps = [{"class": "test-a.b", "dim": false}]' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
wait_for 5 is_applied 14
addr() { h clients -j | jq -r --arg t "$1" '.[] | select(.title == $t) | .address'; }
check "an app's own rule applies to its windows only (RE2 takes the escaped class)" \
  "$(h getprop "address:$(addr a.b)" no_dim | tr -d '\n'),$(h getprop "address:$(addr aXb)" no_dim | tr -d '\n')" "true,false"
h dispatch "hl.dsp.window.close({ window = \"address:$(addr aXb)\" })" >/dev/null
h dispatch "hl.dsp.window.close({ window = \"address:$(addr a.b)\" })" >/dev/null

# No Gaps wins over Tracery's border.
"$nested" toggle window-no-gaps on
wait_for 5 is_applied 9
check "No Gaps on: Tracery's border, its sweep and the floating border stand down" "$(applied),$(opt general:border_size .int)" "9,0"
"$nested" toggle window-no-gaps off
wait_for 5 is_applied 14
check "No Gaps off: they're back" "$(applied),$(opt general:border_size .int)" "14,4"

# Omarchy's reload guard holds reloads during an update (R1-H1): with its
# runtime values set as omarchy-hyprland-reload-guard pause sets them,
# turning Tracery off doesn't reload, and the look stays until a reload.
h eval 'hl.config({ misc = { disable_autoreload = true }, debug = { suppress_errors = true } })' >/dev/null
tt service false >/dev/null
# (The shipped waits first: 3 s for a new copy, then 15 s more while
# reloads are held, before it says "off".)
noticed() { [ "$(cat "$dir/calls.txt" 2>/dev/null | grep -c "Hyprland's reloads are held")" -ge 1 ]; }
wait_for 20 noticed
# (suppress_errors is on in the nested config from the start, so
# disable_autoreload alone shows that no reload reset the guard's values.)
check "turned off while Omarchy's guard holds reloads: no reload, the guard's values kept" \
  "$(applied),$(opt misc:disable_autoreload .bool)" "14,true"
check "...and that's said (R3-L4)" "$(cat "$dir/calls.txt" 2>/dev/null | grep -c "Hyprland's reloads are held")" "1"
h reload >/dev/null; wait_for 5 is_applied none
check "...the next reload takes the look off" "$(applied)" "none"
tt service true >/dev/null
wait_for 10 is_applied 14
check "...and back on, it's applied again" "$(applied)" "14"

# The startup line (PLAN D): added through Tracery's command; Hyprland
# reloads on the save and loads the look itself; Tracery sends nothing
# after that reload, so a config error stays listed even with a look on.
# A change answers "adding" ("removing", "saving"); how it went is in the
# status once it's done: waited for, up to 10 s.
ipcraw() { qs ipc -p "$dir/cfg" call tracery "$@" 2>/dev/null; }
ipc() {
  local r s; r=$(ipcraw "$@")
  case "$r" in saving|adding|removing) ;; *) printf '%s\n' "$r"; return ;; esac
  for _ in $(seq 100); do s=$(ipcraw status); [ "$(jq -r .busy <<< "$s")" = false ] && break; sleep 0.1; done
  jq -r 'if .busy then "still busy" else (.lastChange.answer // "none") end' <<< "$s"
}
loaded_by() { h repl 'type(rawget(_G, "tracery")) == "table" and tracery.loaded_by or "none"'; }
check "line add" "$(ipc line add)" "added"
by_line() { [ "$(loaded_by)" = line ]; }
wait_for 5 by_line
check "...Hyprland reloaded on the save and loaded the look itself" "$(loaded_by),$(applied)" "line,14"
check "...and Tracery sent nothing after that reload" "$(grep -c 'the startup line loaded the look; nothing to send' "$dir/log.txt")" "1"
printf 'hl.config({ general = { not_an_option = 1 } })\n' >> "$home/.config/hypr/looknfeel.lua"
sleep 1
check "with the line, a config error stays listed even with a look applied (R1-M2 fixed)" "$(h configerrors | grep -c not_an_option),$(loaded_by)" "1,line"
# (That error stays in looknfeel.lua for the checks below: an error that
# doesn't stop the line, listed while it runs.)
# A config the line can't load past (a syntax error in looknfeel.lua stops
# the whole file, the line with it): Tracery sends nothing, since an eval
# would empty the error list the line is there to keep (R6-M2).
sleep 1
printf 'local broken = (((\n' >> "$home/.config/hypr/looknfeel.lua"
h reload >/dev/null; sleep 1.2
# (An error in a module, looknfeel.lua here, gives a new state without
# Tracery's look, which stays off until a reload that works: R7-L1.)
check "with the line, a syntax error it can't load past: the error stays listed, Tracery waits, its look off with the file" \
  "$([ "$(h configerrors | grep -ci 'expected')" -ge 1 ] && echo listed),$(ipc status | jq -r .state),$(applied)" "listed,waiting,none"
python3 - "$home/.config/hypr/looknfeel.lua" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read().replace('local broken = (((\n', ''); open(p, 'w').write(s)
PY
h reload >/dev/null; wait_for 5 by_line
check "...fixed: the next reload's line loads the look again" "$(loaded_by),$(applied),$(ipc status | jq -r .state)" "line,14,applied"
# Theme switches with the line (a theme's hyprland.lua runs before
# looknfeel.lua): every load has the whole look, nothing "not in this
# Hyprland". Two of Omarchy's themes that set decoration, one with nothing.
tdir="$home/.local/state/omarchy/current/theme"; cp "$tdir/hyprland.lua" "$dir/theme-keep.lua"
themes=""
for t in /usr/share/omarchy/themes/lumon/hyprland.lua /usr/share/omarchy/themes/solitude/hyprland.lua /dev/null "$dir/theme-keep.lua"; do
  cp "$t" "$tdir/hyprland.lua"; h reload >/dev/null; sleep 0.6; wait_for 5 by_line
  themes="$themes$(applied)$(ipc status | jq -r .status | grep -q 'not in this Hyprland' && echo '!'),"
done
check "theme switches with the line: each load has the whole look, nothing said missing (Omarchy 4.6)" "$themes" "14,14,14,14,"
# Omarchy 4.6's keybindings scan runs the whole config, the line and its
# look file included, in a plain lua with a stand-in hl (get_config always
# nil) after every reload. Run here for real (its Lua from the installed
# omarchy-menu-keybindings, over this Hyprland's config), it leaves
# Tracery's record and shadow record as they were (a false "part of your
# look isn't in this Hyprland" reached Cody, 2026-12-14).
awk '/timeout 10 lua -E - <<.LUA./{f=1; next} /^LUA$/{f=0} f' /usr/share/omarchy/bin/omarchy-menu-keybindings > "$dir/scan.lua"
rec="$XDG_RUNTIME_DIR/tracery/$HYPRLAND_INSTANCE_SIGNATURE"
cp "$NESTED_HOST_RUNTIME/${TRACERY_NESTED:-tracery-nested}/hyprland.lua" "$home/.config/hypr/hyprland.lua"
before="$(md5sum < "$rec/state")$( [ -e "$rec/shadow" ] && md5sum < "$rec/shadow")"
timeout 10 lua -E "$dir/scan.lua" >/dev/null 2>&1
after="$(md5sum < "$rec/state")$( [ -e "$rec/shadow" ] && md5sum < "$rec/shadow")"
rm -f "$home/.config/hypr/hyprland.lua"
check "Omarchy's keybindings scan (found, its stand-in hl in it) leaves Tracery's records as they were" \
  "$(grep -c 'get_config = function()' "$dir/scan.lua"),$([ "$before" = "$after" ] && echo same || echo changed)" "1,same"
# With the line, taking something away still applies (R3-H1): workspace
# switches back to Omarchy's, then nothing set at all, then the whole look
# back. (After each apply, a moment for the line's file to be written.)
cp "$cfgfile" "$dir/full.json"
reloads=$(grep -c "take off what the new look doesn't set" "$dir/log.txt")
jq '.motion.workspaces = "omarchy"' "$dir/full.json" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
# (Not 0: mid-change the line loads the emptied look.lua for a moment, and
# on a busy machine that record can be read before the smaller look's.)
fewer() { a=$(applied); [ "$a" != none ] && [ "$a" -gt 0 ] && [ "$a" -lt 14 ]; }
wait_for 6 fewer
n=$(applied)
check "with the line and an unrelated error listed, taking a setting away applies (one reload, then the smaller look: R7-M1)" \
  "$([ "$n" != none ] && [ "$n" -lt 14 ] && echo fewer),$(anim workspaces | jq -r .e),$(( $(grep -c "take off what the new look doesn't set" "$dir/log.txt") - reloads ))" "fewer,false,1"
# (Until the line's file holds that look: it's written a moment after the
# apply's answer, later on a busy machine.)
look_has_keys() { grep -q '{ key = "' "$XDG_RUNTIME_DIR/tracery/$HYPRLAND_INSTANCE_SIGNATURE/look.lua" 2>/dev/null; }
wait_for 5 look_has_keys; h reload >/dev/null; wait_for 5 by_line
check "...and from the next reload the line loads that look" "$(loaded_by),$(applied)" "line,$n"
python3 - "$home/.config/hypr/looknfeel.lua" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read().replace('hl.config({ general = { not_an_option = 1 } })\n', ''); open(p, 'w').write(s)
PY
sleep 1
echo '{}' > "$cfgfile"
wait_for 6 is_applied 0
check "...nothing set at all: Omarchy's look" "$(applied),$(anim windowsMove)" "0,$OMARCHY_MOVE"
cat "$dir/full.json" > "$cfgfile"
wait_for 10 is_applied 14
check "...and the whole look back" "$(applied)" "14"
wait_for 5 look_has_keys; h reload >/dev/null; wait_for 5 by_line
check "...the line loads it again" "$(loaded_by),$(applied)" "line,14"

# A workspace saved as floating: Omarchy's floating setup runs after the
# line while the config loads and sets its own shadow; the line styles it
# again once the config has loaded (R3-M1).
jq '.floating.shadow = {"enabled": true, "range": 33, "colors": ["red"], "opacity": 0.5}' "$cfgfile" > "$dir/t.json" && cat "$dir/t.json" > "$cfgfile"
sleep 1.2; h reload >/dev/null; wait_for 5 by_line
check "...a look with a shadow style: the line loads it" "$(loaded_by)" "line"
# Saved as Omarchy's layout toggle saves it: a file its config loads. An
# empty workspace, so no window changes its floating state at the load (that
# would make Tracery apply again by eval and hide what the line does).
mkdir -p "$home/.local/state/omarchy/workspace-layouts"
printf 'o.workspace_mode({ workspace = "7", mode = "floating" })\n' > "$home/.local/state/omarchy/workspace-layouts/7.lua"
h reload >/dev/null; sleep 0.5; wait_for 5 by_line
check "with the line and a saved floating workspace, Tracery's shadow style survives the reload" "$(loaded_by),$(opt decoration:shadow:range .int),$(opt decoration:shadow:enabled .bool)" "line,33,true"
rm -f "$home/.local/state/omarchy/workspace-layouts/7.lua"
cat "$dir/full.json" > "$cfgfile"
wait_for 10 is_applied 14; h reload >/dev/null; sleep 0.5; wait_for 5 by_line

# The shell crashes with the line in place: its marker stays, but the
# line sees its shell is gone and loads nothing at the next reload (R2-F2).
kill -9 "$qs_pid"; qs_pid=""; sleep 0.3
check "the shell crashed: its marker is still there (in this Hyprland's own folder)" "$([ -e "$XDG_RUNTIME_DIR/tracery/$HYPRLAND_INSTANCE_SIGNATURE/running" ] && echo there)" "there"
h reload >/dev/null; sleep 0.5
check "...but the line loads nothing at the next reload: Omarchy's look" "$(applied),$(anim windowsMove)" "none,$OMARCHY_MOVE"
start_qs
wait_for 10 is_applied 14
check "the shell back: the look is back" "$(applied)" "14"
h reload >/dev/null; wait_for 5 by_line
check "...and from the next reload, the line loads it again" "$(loaded_by),$(applied)" "line,14"
tt service false >/dev/null
wait_for 5 is_applied none
check "turned off with the line in place: Omarchy's look (the line loads nothing without Tracery)" "$(applied),$(anim windowsMove)" "none,$OMARCHY_MOVE"
tt service true >/dev/null
wait_for 10 is_applied 14
check "...back on: applied again" "$(applied)" "14"
check "line remove: looknfeel.lua as it was" "$(ipc line remove),$(sleep 1; grep -c tracery "$home/.config/hypr/looknfeel.lua")" "removed,0"
wait_for 5 is_applied 14
check "...and the service applies the look again after that reload" "$(applied),$(loaded_by)" "14,plugin"
# A looknfeel.lua whose last statement hides its return from Tracery's
# check (a "--" inside a string reads as a comment there): the block makes
# the file fail to compile, Hyprland lists the error at the reload, and
# Tracery says how to take its lines out, leaving the file to the user
# (R11; round 3: no take-back).
lnf="$home/.config/hypr/looknfeel.lua"; cp "$lnf" "$dir/lnf-plain"
printf 'local s = "--" return s\n' >> "$lnf"; cp "$lnf" "$dir/lnf-hidden"
h reload >/dev/null; wait_for 5 is_applied 14
check "a looknfeel.lua whose return the check can't see: line add goes ahead" "$(ipc line add)" "added"
said() { [ "$(grep -c 'lists an error in looknfeel.lua' "$dir/calls.txt")" -ge 1 ]; }
wait_for 8 said
check "...Hyprland lists the error, so Tracery says how to take its lines out, and leaves the file as it is" "$(grep -c 'lists an error in looknfeel.lua' "$dir/calls.txt"),$(ipc line state)" "1,ours"
check "...line remove puts the file back as it was" "$(ipc line remove),$(cmp -s "$dir/lnf-hidden" "$lnf" && echo same)" "removed,same"
wait_for 8 is_applied 14
check "...and its look is applied again without the line" "$(applied),$(loaded_by),$(ipc line state)" "14,plugin,none"
cp "$dir/lnf-plain" "$lnf"; h reload >/dev/null; wait_for 5 is_applied 14

# The shell dies (a crash): the look stays until the next config reload,
# which then gives Omarchy's back with nothing to re-apply it.
kill -9 "$qs_pid"; qs_pid=""
sleep 0.3
check "the shell gone: the look stays until the next reload" "$(applied)" "14"
h reload >/dev/null; sleep 0.3
check "...and the next reload takes it off" "$(applied),$(anim windowsMove)" "none,$OMARCHY_MOVE"
start_qs
wait_for 10 is_applied 14
check "the shell back: so is the look" "$(applied)" "14"

# The shell quits cleanly (Omarchy's restart: `quickshell kill`, then a new
# shell once the old one has exited): the teardown runs (the marker goes)
# but sees its shell gone and doesn't reload, so the look stays for the
# next copy, with no flash of Omarchy's (R6-F2).
qs kill -p "$dir/cfg" >/dev/null 2>&1; wait "$qs_pid" 2>/dev/null; qs_pid=""
sleep 4
check "the shell quit cleanly: its teardown ran, but no reload after the takeover wait, and the look file stays for the next copy (round 3)" \
  "$([ -e "$XDG_RUNTIME_DIR/tracery/$HYPRLAND_INSTANCE_SIGNATURE/running" ] && echo marker || echo gone),$(applied),$([ -s "$XDG_RUNTIME_DIR/tracery/$HYPRLAND_INSTANCE_SIGNATURE/look.lua" ] && echo look-kept || echo look-gone)" "gone,14,look-kept"
start_qs
wait_for 10 is_applied 14
check "...and the next shell carries on with it" "$(applied)" "14"

grep -v "Hyprland's reloads are held\|lists an error in looknfeel.lua" "$dir/calls.txt" | sed 's/^/# CALL /'
check "no notifications along the way but the one turning off during an update gives (R3-L4) and the broken looknfeel.lua's (R11)" "$(cat "$dir/calls.txt" 2>/dev/null | grep -vc "Hyprland's reloads are held\|lists an error in looknfeel.lua")" "0"
if grep -E "ReferenceError|TypeError|Error:|Invalid write|is not defined|Cannot assign|Unable to assign|Failed to load" "$dir/log.txt" >/dev/null; then
  echo "not ok - QML errors in the log"; grep -E "ReferenceError|TypeError|Error:|Invalid write|is not defined|Cannot assign|Unable to assign|Failed to load" "$dir/log.txt" | head -10; fail=1
fi
[ $fail = 0 ] || { echo "--- log"; grep "tracery:" "$dir/log.txt" | tail -40; }
exit $fail
