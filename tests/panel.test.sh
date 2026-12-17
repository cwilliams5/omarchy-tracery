#!/bin/bash
# The panel (Panel.qml) loaded for real next to the real Service.qml, its
# controls driven the way a click drives them (each control's own signal),
# and tracery.json read back. Omarchy's own kit, all but OverlayWindow (a
# full-screen layer-shell window the offscreen platform can't make), which
# is a stand-in that builds the content in place.
#
# Nothing reaches the desktop: Qt's offscreen platform, a scratch HOME and
# XDG folders, no Hyprland connection, logging stand-ins for hyprctl and
# notify-send.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
dir=$(mktemp -d -t tracery-panel.XXXXXX)
qs_pid=""
# (On exit: the service's teardown is detached and uses this folder's
# stand-ins; the folder goes only once it has ended.)
trap '[ "${KEEP:-}" = 1 ] && { echo "kept: $dir (qs $qs_pid)"; exit; }; [ -n "$qs_pid" ] && kill $qs_pid 2>/dev/null; for _ in $(seq 40); do pgrep -f "$dir/run" >/dev/null || break; sleep 0.1; done; rm -rf "$dir"; sealed_bus_stop' EXIT
# Sealed off the real session (tests/sealed.sh; omarchy-plugin skill,
# testing.md, "Sealing a test"): a private D-Bus that starts nothing,
# stopped by its PID; the test's Quickshell gets it, no display, no platform
# theme (a gtk3 one starts GTK, which would find a display), and a scratch
# home and runtime folder; a check below proves it.
# shellcheck disable=SC1091
source "$repo/tests/sealed.sh"
sealed_bus_start "$repo/tests/nested-bus.conf" || exit 1

mkdir -p "$dir/repo"
(cd "$repo" && tar --exclude=.git --exclude=branding --exclude=docs --exclude=tests -cf - .) | (cd "$dir/repo" && tar -xf -)
home="$dir/home"
mkdir -p "$dir/cfg/Ui" "$home/.config/omarchy" "$home/.local/state" "$home/.cache" "$home/.local/share" "$dir/bin" "$dir/run"
chmod 700 "$dir/run"
[ -e "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/current" ] && ln -s "$(readlink -f "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/current")" "$home/.config/omarchy/current"
ln -s /usr/share/omarchy/shell/Commons "$dir/cfg/Commons"
for f in /usr/share/omarchy/shell/Ui/*; do
  [ "$(basename "$f")" = OverlayWindow.qml ] || ln -s "$f" "$dir/cfg/Ui/"
done
# The panel names its layer-shell surface (WlrLayershell.namespace, as
# Omarchy's own panels do). On the stand-in, which isn't a window, that
# attached property stops this test shell's IPC from starting (found
# 2026-11-25), so the test copy leaves that one line out.
sed -i '/WlrLayershell.namespace/d' "$dir/repo/src/Panel.qml"
cat > "$dir/cfg/Ui/OverlayWindow.qml" <<'EOF'
import QtQuick
// Test stand-in for Omarchy's OverlayWindow: its content, built in place,
// filling the test's offscreen window (1200x800, where the card scrolls:
// R2-G1).
Item {
  property bool shown: false
  anchors.fill: parent
}
EOF
cat > "$dir/bin/hyprctl" <<EOF
#!/bin/sh
case "\$1" in
  -j) exit 0 ;;
  eval) echo "hyprctl eval" >> "$dir/calls.txt"; echo ok ;;
  repl) echo "" ;;
  animations) echo '[[{"name":"global"}],[]]' ;;
  *) echo "hyprctl \$*" >> "$dir/calls.txt"; echo ok ;;
esac
EOF
printf '#!/bin/sh\necho "notify-send $*" >> "%s/calls.txt"\n' "$dir" > "$dir/bin/notify-send"
# mv, the real one; with slow-swap, an exchange (Tracery's swap of the menu
# file or looknfeel.lua) takes a second, so a job is seen running.
printf '#!/bin/sh\ncase " $* " in *" --exchange "*) [ -e "%s/slow-swap" ] && sleep 1 ;; esac\nexec /usr/bin/mv "$@"\n' "$dir" > "$dir/bin/mv"
# Never the real shell's command (putBarWidget would edit the bar).
printf '#!/bin/sh\necho "omarchy-shell $*" >> "%s/calls.txt"\n' "$dir" > "$dir/bin/omarchy-shell"
chmod +x "$dir/bin/"*

cat > "$dir/cfg/shell.qml" <<EOF
import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.Commons
import "file://$dir/repo/src" as T
ShellRoot {
  QtObject {
    id: fakeShell
    property var barConfig: ({ layout: {} })
    property var bar: ({ barHidden: false })
    property int summons: 0
    property int hides: 0
    property var pendingPayload: null
    function summon(id, payload) {
      summons++
      pendingPayload = payload
      if (panelLoader.item) panelLoader.item.open(payload)
      else panelLoader.active = true
      return true
    }
    function hide(id) { hides++; if (panelLoader.item) panelLoader.item.close(); panelLoader.active = false; return true }
  }
  T.Service { id: svc; shell: fakeShell; manifest: ({ id: "io.github.cwilliams5.tracery" }) }
  // A real (offscreen) window, so wheel and key events go through Qt's
  // delivery as a user's would: QtTest's helpers send them.
  Window {
    id: win
    visible: true
    width: 1200
    height: 800
    // As Omarchy's panel host: made when summoned, destroyed when hidden
    // (R4-F6: a stand-in that kept it alive hid what a reopened panel loses).
    // Asynchronous, as Omarchy's (shell.qml): the panel opens once built.
    Loader {
      id: panelLoader
      anchors.fill: parent
      active: false
      asynchronous: true
      onLoaded: item.open(fakeShell.pendingPayload)
      sourceComponent: Component {
        T.Panel { anchors.fill: parent; service: svc; shell: fakeShell; manifest: ({ id: "io.github.cwilliams5.tracery" }) }
      }
    }
  }
  property var panel: panelLoader.item
  property var held: null
  TestCase { id: tc; name: "tracery-panel"; when: false }
  function centre(item) { return item.mapToItem(win.contentItem, item.width / 2, item.height / 2) }

  function find(item, name) {
    if (!item) return null
    if (item.objectName === name) return item
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) { var hit = find(kids[i], name); if (hit) return hit }
    if (("contentItem" in item) && item.contentItem && item.contentItem !== item) { var inner = find(item.contentItem, name); if (inner) return inner }
    return null
  }
  // Every control of a kind whose objectName starts with a prefix.
  function names(item, prefix, out) {
    if (!item) return out
    if (String(item.objectName).indexOf(prefix) === 0 && (item.visible !== false)) out.push(item.objectName)
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) names(kids[i], prefix, out)
    return out
  }

  ShellIpc {
    target: "tracery.paneltest"
    function state(): string {
      // (No panel while hidden: Omarchy destroys it.)
      return JSON.stringify({ opened: !!panel && panel.opened, tab: panel ? panel.tab : "", message: panel ? panel.message : "",
        menu: panel ? panel.menuState : "", status: panel ? panel.statusLine() : "", summons: fakeShell.summons, hides: fakeShell.hides,
        svcState: svc.applyState, card: !!find(panel, "card"), scrollY: panel ? Math.round(panel.flickItem.contentY) : -1,
        open: svc.settings ? svc.settings.motion.open : "", unsaved: svc.saveQueue.length })
    }
    function visible(prefix: string): string { return names(panel, prefix, []).join(" ") }
    function click(name: string): string { var c = find(panel, name); if (!c) return "none"; c.clicked(); return "ok" }
    function pick(name: string, value: string): string {
      var c = find(panel, name); if (!c) return "none"
      c.value = value; c.changed(value); return String(c.value)
    }
    function slide(name: string, value: real): string { var c = find(panel, name); if (!c) return "none"; c.moved(value); c.released(value); return "ok" }
    function slideThenPick(slider: string, value: real, choice: string, picked: string): string { var r = slide(slider, value); return r === "ok" ? pick(choice, picked) : r }
    function addApp(c: string): string { panel.addApp(c); return "ok" }
    // A save of several settings, the second refused (qs ipc can't pass a list).
    function badMany(): string { return String(svc.setSettings([["wobble.style", "jelly"], ["wobble.bend", 9]])) }
    // A slider moved and a look picked in the same moment (one IPC call: two
    // calls can be 250 ms apart on a busy machine, and the slider's save
    // would land before the look anyway).
    function slideThenLook(name: string, value: real, look: string): string { var r = slide(name, value); return r === "ok" ? pick("looks", look) : r }
    function text(name: string): string { var c = find(panel, name); return c ? String(c.text) : "none" }
    function enabled(name: string): string { var c = find(panel, name); return c ? String(c.enabled) : "none" }
    function description(name: string): string { var c = find(panel, name); return c ? String(c.description) : "none" }
    function value(name: string): string { var c = find(panel, name); return c ? String(c.value !== undefined ? c.value : c.checked) : "none" }
    function open(): string { return String(svc.openPanel()) }
    // The files newer than the running service (after omarchy plugin
    // update, before the shell restarts): the manifest the panel is given
    // says another version. "" puts the harness's own back.
    function newerFiles(version: string): string {
      panel.manifest = version === "" ? ({ id: "io.github.cwilliams5.tracery" }) : ({ id: "io.github.cwilliams5.tracery", version: version })
      return panel.restartFor
    }
    function trySet(path: string, json: string): string { panel.set(path, JSON.parse(json)); return "ok" }
    function esc(): string { if (panel) panel.dismiss(); return "ok" }
    // The top-bar widget's copies, as BarWidget.qml counts them.
    function widgets(n: int): string { while (svc.widgetCopies < n) svc.widgetAdded(); while (svc.widgetCopies > n) svc.widgetRemoved(); return String(svc.widgetCopies) }
    // Real events (R2-G1, R2-G4).
    function reveal(name: string): string { var c = find(panel, name); if (!c) return "none"; panel.ensureVisible(c); return "ok" }
    function wheel(name: string, dx: int, dy: int): string {
      var c = find(panel, name); if (!c) return "none"
      var at = centre(c); tc.mouseWheel(win.contentItem, at.x, at.y, dx, dy); return "ok"
    }
    function scrollY(): string { return String(Math.round(panel.flickItem.contentY)) }
    // A real click at a control's centre (scrolled into view first), and
    // real typing into whatever has focus.
    function tap(name: string): string {
      var c = find(panel, name); if (!c) return "none"
      panel.ensureVisible(c)
      // The pointer moves there first, as a hand would (so the last
      // control's hover and tooltip end), then clicks.
      var at = centre(c); tc.mouseMove(win.contentItem, at.x, at.y); tc.wait(150); tc.mouseClick(win.contentItem, at.x, at.y); return "ok"
    }
    function message(text: string): string { panel.message = text; return "ok" }
    function serviceState(state: string, text: string): string { svc.applyState = state; svc.statusText = text; return "ok" }
    // Whether a control lies inside the card, side to side.
    function insideCard(name: string): string {
      var c = find(panel, name), card = find(panel, "card"); if (!c || !card) return "none"
      var p = c.mapToItem(card, 0, 0)
      return String(p.x >= 0 && p.x + c.width <= card.width + 0.5)
    }
    function lines(name: string): string { var c = find(panel, name); return c ? String(c.lineCount) : "none" }
    // A real drag across a slider, drifting up as a hand on a touchpad does.
    function drag(name: string, fraction: real, drift: int): string {
      var c = find(panel, name); if (!c) return "none"
      panel.ensureVisible(c)
      var a = c.mapToItem(win.contentItem, c.width * 0.1, c.height / 2), b = c.mapToItem(win.contentItem, c.width * fraction, c.height / 2)
      tc.mouseMove(win.contentItem, a.x, a.y); tc.wait(50); tc.mousePress(win.contentItem, a.x, a.y)
      for (var i = 1; i <= 10; i++) { tc.mouseMove(win.contentItem, a.x + (b.x - a.x) * i / 10, a.y - drift * i / 10); tc.wait(16) }
      tc.mouseRelease(win.contentItem, b.x, b.y - drift); return "ok"
    }
    // The same drag, still held: no release yet (the panel may go first).
    function dragHeld(name: string, fraction: real): string {
      var c = find(panel, name); if (!c) return "none"
      panel.ensureVisible(c)
      var a = c.mapToItem(win.contentItem, c.width * 0.9, c.height / 2), b = c.mapToItem(win.contentItem, c.width * fraction, c.height / 2)
      tc.mouseMove(win.contentItem, a.x, a.y); tc.wait(50); tc.mousePress(win.contentItem, a.x, a.y)
      for (var i = 1; i <= 10; i++) { tc.mouseMove(win.contentItem, a.x + (b.x - a.x) * i / 10, a.y); tc.wait(16) }
      held = b; return "ok"
    }
    function letGo(): string { if (held) tc.mouseRelease(win.contentItem, held.x, held.y); held = null; return "ok" }
    function type(text: string): string { for (var i = 0; i < text.length; i++) tc.keyClick(text.charAt(i)); return "ok" }
    function scrollTo(y: int): string { panel.flickItem.contentY = y; return "ok" }
    function scrolls(): string { return String(panel.scrolls) }
    function tall(h: int): string { win.height = h; return String(panel.scrolls) }
    function tab(): string { tc.keyClick(Qt.Key_Tab); var f = win.activeFocusItem; return f ? String(f.objectName) : "" }
    function key(k: string): string {
      if (k === "clear") { tc.keyClick(Qt.Key_Backspace, Qt.ControlModifier); return "ok" }
      tc.keyClick(k === "right" ? Qt.Key_Right : k === "left" ? Qt.Key_Left : k === "esc" ? Qt.Key_Escape : k === "enter" ? Qt.Key_Return : k); return "ok"
    }
    function focused(): string { var f = win.activeFocusItem; return f ? String(f.objectName) : "" }
    // What has the focus: its name, "(unnamed)" for a control without one,
    // or "(none)" when nothing has it.
    function focusName(): string { var f = win.activeFocusItem; return !f ? "(none)" : (f.objectName ? String(f.objectName) : "(unnamed)") }
    // Whether the focused control is inside the card's visible part.
    function focusInView(): string {
      var f = win.activeFocusItem; if (!f) return "none"
      var flick = panel.flickItem
      var top = f.mapToItem(flick, 0, 0).y
      return String(top >= -1 && top + f.height <= flick.height + 1)
    }
  }
}
EOF

export PATH="$dir/bin:$PATH"
unset HYPRLAND_INSTANCE_SIGNATURE
# Saves are batched (the panel's when it closes, or a while after the last
# change): no wait here, so a change is saved as it was before; the batching
# itself is tested at the end, in a second shell with its own waits.
launch() {
  env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u QT_QPA_PLATFORMTHEME DBUS_SESSION_BUS_ADDRESS="$SEALED_BUS" HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
    XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$dir/run" TRACERY_TAKEOVER_CHECKS=0 \
    TRACERY_SAVE_QUIET_MS=0 TRACERY_PANEL_SAVE_QUIET_MS="${1:-0}" \
    QT_QPA_PLATFORM=offscreen qs -p "$dir/cfg" >> "$dir/log.txt" 2>&1 &
  qs_pid=$!
}
: > "$dir/log.txt"
launch

fail=0
pt() { XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call tracery.paneltest "$@" 2>/dev/null; }
st() { pt state | jq -r "$1"; }
cfg="$home/.config/omarchy/tracery.json"
file() { jq -c "$1" "$cfg" 2>/dev/null; }
# (TRACERY_FAIL_FAST, set by tests/mutate.js: stop at the first failure.)
check() { if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "not ok - $1"; echo "    got:  $2"; echo "    want: $3"; fail=1; [ -n "${TRACERY_FAIL_FAST:-}" ] && exit 1; fi; }
for _ in $(seq 1 60); do [ "$(st .card 2>/dev/null)" = "true" ] && break; sleep 0.25; done
sleep 0.6

check "the test's Quickshell is sealed (private bus that starts nothing, scratch home, no display)" "$(sealed_problems "$qs_pid" "$home" "$SEALED_BUS")" ""
check "no panel until it's summoned (Omarchy makes it then)" "$(st .card)" "false"
# (The panel is built asynchronously: waited for, up to 5 s, not a fixed
# 0.3 s, which a busy machine overran.)
opened=$(pt open); for _ in $(seq 1 50); do [ "$(st .opened)" = "true" ] && break; sleep 0.1; done
check "omarchy-shell tracery open summons it through Omarchy's shell" "$opened,$(st .opened),$(st .summons),$(st .card)" "true,true,1,true"
sleep 0.3
check "opened, the keyboard is the panel's (Esc works at once)" "$(pt focused)" "keys"
pt key esc >/dev/null; sleep 0.2
check "Esc, pressed as a key, closes it" "$(st .opened),$(st .hides)" "false,1"
# (Built again, asynchronously: waited for, up to 5 s, as at the first
# open; a fixed 0.3 s found no switches once, 2026-12-14.)
pt open >/dev/null; for _ in $(seq 1 50); do [ -n "$(pt visible switch:tiled)" ] && break; sleep 0.1; done
check "the tiled tab shows glow, border and dim switches, no sub-settings yet" "$(pt visible switch:tiled)" "switch:tiled.glow.enabled switch:tiled.border.enabled switch:tiled.dim.enabled"

pt click switch:motion.moves >/dev/null; sleep 0.4
check "the spring switch saves spring" "$(file .motion.moves)" '"spring"'
pt click switch:motion.moves >/dev/null; sleep 0.4
check "...and back to Omarchy's" "$(file .motion.moves)" '"omarchy"'
check "...the spring's sliders go with it" "$(pt visible slider:motion)" ""
pt pick choice:motion.open springpop >/dev/null; sleep 0.4
check "\"Pop in on the spring\" uses the spring: its sliders show (R7-F4)" "$(pt visible slider:motion)" "slider:motion.duration slider:motion.bounce"
pt pick choice:motion.open omarchy >/dev/null; sleep 0.4
pt click switch:motion.moves >/dev/null; sleep 0.3

pt slide slider:motion.duration 0.4 >/dev/null; pt slide slider:motion.duration 0.45 >/dev/null; pt slide slider:motion.duration 0.5 >/dev/null
sleep 0.1
check "a slider waits for it to stop" "$(file .motion.duration)" "null"
sleep 0.5
check "...then saves once, the last value" "$(file .motion.duration),$(grep -c 'set motion.duration' "$dir/log.txt")" "0.5,1"
pt slide slider:motion.bounce 0.33 >/dev/null; pt esc >/dev/null; sleep 0.2
check "closing saves a slider straight away" "$(file .motion.bounce),$(st .opened),$(st .hides)" "0.33,false,2"
pt open >/dev/null; sleep 0.2

check "a dropdown pick is saved" "$(pt pick choice:motion.workspaces slidefade),$(sleep 0.3; file .motion.workspaces)" 'slidefade,"slidefade"'
printf '%s\n' "$(jq '.motion.workspaces = "fade"' "$cfg")" > "$cfg"; sleep 0.8
check "...and a change from elsewhere shows in it afterwards" "$(pt value choice:motion.workspaces)" "fade"

# Wobbly windows: a preset shows its sliders with its own numbers; moving
# one makes it your own, from the preset's numbers, in one save.
check "wobble off: no wobble sliders" "$(pt visible slider:wobble)" ""
pt pick choice:wobble.style jelly >/dev/null; sleep 0.4
check "a wobble preset: saved, its sliders show the preset's numbers" \
  "$(file .wobble.style),$(pt visible slider:wobble),$(pt value slider:wobble.bounce)" '"jelly",slider:wobble.swing slider:wobble.bounce slider:wobble.bend,0.76'
sets0=$(grep -c 'tracery: set ' "$dir/log.txt")
pt slide slider:wobble.bend 0.5 >/dev/null; sleep 0.6
check "...a slider moved off it: your own, the preset's other numbers kept, in one save" \
  "$(file '.wobble | [.style, .swing, .bounce, .bend]'),$(( $(grep -c 'tracery: set ' "$dir/log.txt") - sets0 ))" '["own",0.51,0.76,0.5],1'
pt pick choice:wobble.style subtle >/dev/null; sleep 0.4
pt slide slider:wobble.swing 0.8 >/dev/null; sleep 0.6
check "...the swing slider off a preset too" "$(file '.wobble | [.style, .swing, .bounce, .bend]')" '["own",0.8,0.36,0.12]'
pt pick choice:wobble.style jelly >/dev/null; sleep 0.4
pt pick choice:wobble.style own >/dev/null; sleep 0.4
check "...\"Your own\" picked on a preset: the preset's numbers, as your own" "$(file '.wobble | [.style, .swing, .bounce, .bend]')" '["own",0.51,0.76,0.35]'
pt pick choice:wobble.style jelly >/dev/null; sleep 0.4
pt slideThenPick slider:wobble.bend 0.6 choice:wobble.style off >/dev/null; sleep 0.6
check "...a slider nudged, then Off picked at once: off (the slider saved first, the pick last)" "$(file .wobble.style)" '"off"'
pt pick choice:wobble.style jelly >/dev/null; sleep 0.4
pt slideThenPick slider:wobble.bend 0.6 choice:wobble.style subtle >/dev/null; sleep 0.6
check "...a slider nudged on Jelly, then Subtle picked at once: Subtle (the nudge saved before the pick, not after it)" "$(file .wobble.style)" '"subtle"'
pt pick choice:wobble.style off >/dev/null; sleep 0.4
check "...a bad value in a save of several: nothing saved, the file as it was" \
  "$(pt badMany | grep -c '^not saved'),$(file .wobble.style)" '1,"off"'
pt pick choice:wobble.style jelly >/dev/null; sleep 0.4
check "...the tiled and floating switches and the detail show" "$(pt visible switch:wobble),$(pt visible choice:wobble.detail)" "switch:wobble.tiled switch:wobble.floating,choice:wobble.detail"
pt click switch:wobble.tiled >/dev/null; sleep 0.3
check "...tiled windows off: saved" "$(file .wobble.tiled)" "false"
pt pick choice:wobble.style off >/dev/null; sleep 0.4
check "...off: the sliders and switches go" "$(pt visible slider:wobble)$(pt visible switch:wobble)" ""
# Motion blur: one switch, its detail under it.
check "motion blur off: no detail" "$(pt visible choice:motion_blur)" ""
pt click switch:motion_blur.enabled >/dev/null; sleep 0.4
check "motion blur on: saved, its detail shows" "$(file .motion_blur.enabled),$(pt visible choice:motion_blur)" "true,choice:motion_blur.detail"
pt pick choice:motion_blur.detail finest >/dev/null; sleep 0.4
check "...its detail saved" "$(file .motion_blur.detail)" '"finest"'
pt click switch:motion_blur.enabled >/dev/null; sleep 0.4
check "...off again: the detail goes" "$(file .motion_blur.enabled),$(pt visible choice:motion_blur)" "false,"

pt click switch:tiled.glow.enabled >/dev/null; sleep 0.4
check "the glow on: saved, and its settings appear" "$(file .tiled.glow.enabled),$(pt visible slider:tiled.glow | wc -w)" "true,4"
pt pick choice:tiled.glow.colors accent >/dev/null; sleep 0.3
check "a colour is saved as a list" "$(file .tiled.glow.colors)" '["accent"]'
# A gradient of one's own (set by hand) shows as itself, not as a colour
# it isn't, and stays until another is picked.
printf '%s\n' "$(jq '.tiled.glow.colors = ["accent", "red"]' "$cfg")" > "$cfg"; sleep 0.8
check "a gradient set by hand shows as 'Your own', unchanged" "$(pt value choice:tiled.glow.colors),$(file .tiled.glow.colors)" 'custom,["accent","red"]'
pt pick choice:tiled.glow.colors accent >/dev/null; sleep 0.4
pt pick choice:tiled.glow.sweep loop >/dev/null; sleep 0.3
check "the always-sweeping choice saves (its label is checked in node)" "$(file .tiled.glow.sweep)" '"loop"'

# Scrolling the card with the pointer over a slider scrolls; it never
# changes the setting (R2-G1). Real wheel events, through Qt's delivery.
pt open >/dev/null; sleep 0.4
check "at 1200x800 the card scrolls" "$(pt scrolls)" "true"
pt scrollTo 0 >/dev/null; pt reveal slider:tiled.glow.range >/dev/null; sleep 0.1
y0=$(pt scrollY); range0=$(file .tiled.glow.range); sets0=$(grep -c 'tracery: set ' "$dir/log.txt")
# (Down: the slider sits near the top, with the card's rest below it.)
pt wheel slider:tiled.glow.range 0 -120 >/dev/null; pt wheel slider:tiled.glow.range 0 -120 >/dev/null; sleep 0.5
check "the wheel over a slider scrolls the card, the setting unchanged and nothing saved" \
  "$([ "$(pt scrollY)" -gt "$y0" ] && echo scrolled),$(file .tiled.glow.range),$(( $(grep -c 'tracery: set ' "$dir/log.txt") - sets0 ))" "scrolled,$range0,0"
pt reveal slider:tiled.glow.range >/dev/null; sleep 0.1; shown0=$(pt value slider:tiled.glow.range)
pt wheel slider:tiled.glow.range -120 0 >/dev/null; sleep 0.5
check "a sideways swipe over a slider changes nothing, on screen or in the file" "$(file .tiled.glow.range),$(pt value slider:tiled.glow.range)" "$range0,$shown0"
check "...still nothing saved" "$(( $(grep -c 'tracery: set ' "$dir/log.txt") - sets0 ))" "0"
# Keyboard: Tab reaches the sliders, Left/Right move them, the card follows.
# Every control Tab reaches is in view, down to the bottom of the card
# (the card has to scroll to show them).
pt scrollTo 0 >/dev/null; got=""; away=""; deepest=0
for _ in $(seq 1 80); do
  f=$(pt tab); [ "$(pt focusInView)" = true ] || away="$away $f"
  y=$(pt scrollY); [ "$y" -gt "$deepest" ] && deepest=$y
  [ "$f" = "row:tiled.glow.opacity" ] && got=yes
done
check "Tab reaches the sliders, and every control it reaches is scrolled into view" "$got,${away:-none},$([ "$deepest" -gt 300 ] && echo scrolled)" "yes,none,scrolled"
for _ in $(seq 1 80); do [ "$(pt tab)" = "row:tiled.glow.opacity" ] && break; done
before=$(pt value slider:tiled.glow.opacity)
sets=$(grep -c 'set tiled.glow.opacity' "$dir/log.txt")
pt key right >/dev/null; pt key right >/dev/null; sleep 0.8
check "two key presses, saved once when the keys stop" "$(( $(grep -c 'set tiled.glow.opacity' "$dir/log.txt") - sets ))" "1"
check "Right moves it up two steps, saved once the keys stop" \
  "$(file .tiled.glow.opacity)" "$(node -e "console.log(Math.round((+process.argv[1] + 0.02) * 100) / 100)" "$before")"
pt key left >/dev/null; sleep 0.8
check "Left moves it back a step" "$(file .tiled.glow.opacity)" "$(node -e "console.log(Math.round((+process.argv[1] + 0.01) * 100) / 100)" "$before")"
pt key h >/dev/null; sleep 0.8
check "h moves it back a step too" "$(file .tiled.glow.opacity)" "$before"
# A real drag that drifts 20 px up on the way: the slider keeps it, the
# card doesn't scroll, and the value is saved (R5 fit F1).
y1=$(pt scrollY); pt drag slider:tiled.glow.range 0.8 20 >/dev/null; sleep 0.6
check "a slider dragged with the pointer drifting up: saved, the card not scrolled" "$([ "$(file .tiled.glow.range)" -gt 20 ] && echo saved),$(pt scrollY)" "saved,$y1"
# A drag cut short: the panel goes (Esc) before the button is let go, so
# the slider never hears a release. What it showed is saved anyway.
r0=$(file .tiled.glow.range); pt dragHeld slider:tiled.glow.range 0.3 >/dev/null
pt key esc >/dev/null; sleep 0.4; pt letGo >/dev/null
check "a drag cut short by closing the panel: what it showed is saved" "$(( $(file .tiled.glow.range) < r0 ))" "1"
pt open >/dev/null; sleep 0.4
# A card with room for everything: the wheel is the slider's again.
pt tall 3000 >/dev/null; sleep 0.3
check "a window tall enough: the card doesn't scroll" "$(pt scrolls)" "false"
r1=$(file .tiled.glow.range)
pt wheel slider:tiled.glow.range 0 120 >/dev/null; sleep 0.6
check "...and the wheel over a slider moves it, as in Omarchy's own panels" "$(file .tiled.glow.range)" "$(( ${r1/null/8} + 1 ))"
r2=$(file .tiled.glow.range); pt wheel slider:tiled.glow.range -120 0 >/dev/null; sleep 0.6
check "...a sideways swipe there still changes nothing" "$(file .tiled.glow.range)" "$r2"
pt tall 800 >/dev/null; sleep 0.2

printf '%s\n' "$(jq '.tiled.glow.enabled = true | .tiled.dim.enabled = true' "$cfg")" > "$cfg"; sleep 0.8
pt pick tabs floating >/dev/null; sleep 0.2
check "the floating tab" "$(st .tab),$(pt visible switch:floating)" "floating,switch:floating.border.same switch:floating.glow.same switch:floating.dim.same switch:floating.shadow.enabled"
printf '%s\n' "$(jq '.tiled.dim.enabled = false' "$cfg")" > "$cfg"; sleep 0.8
# Floating windows can dim on their own, tiled windows or not (2026-12-02):
# "Dim like tiled windows" shows even while tiled windows don't dim.
check "...with tiled windows not dimmed, 'Dim like tiled windows' still shows (floating can dim on its own)" "$(pt visible switch:floating.dim)" "switch:floating.dim.same"
pt click switch:floating.dim.same >/dev/null; sleep 0.4
check "...off: their own switch shows, off (saved as same false)" "$(file .floating.dim.same),$(pt visible switch:floating.dim)" "false,switch:floating.dim.same switch:floating.dim.enabled"
pt click switch:floating.dim.enabled >/dev/null; sleep 0.4
check "...on: floating windows dim, tiled ones don't, and the shared strength shows here" "$(file .floating.dim.enabled),$(file .tiled.dim.enabled),$(pt visible slider:tiled.dim)" "true,false,slider:tiled.dim.strength"
printf '%s\n' "$(jq '.floating.dim = {"same": true}' "$cfg")" > "$cfg"; sleep 0.8
pt click switch:floating.border.same >/dev/null; sleep 0.4
check "a border of their own: saved as same false, its settings appear" "$(file .floating.border.same),$(pt visible slider:floating.border)" "false,slider:floating.border.width"
# Closed and opened again: on the tab it was closed on (R7-F3).
pt esc >/dev/null; sleep 0.3; pt open >/dev/null; sleep 0.4
check "reopened on the tab it was closed on" "$(st .tab)" "floating"

check "the looks say what a look replaces, and where settings of one's own go first" "$(pt text looks-note | grep -c 'replaces.*backups/tracery.json')" "1"
# A slider moved and a look picked straight after: the slider's value is
# saved first, so it can't land on top of the look. (20 px: a value the
# glow's range takes; a refused one would never land at all.)
check "a look is worn from the row of looks (a slider moved just before saved first)" "$(pt slideThenLook slider:tiled.glow.range 20 calm),$(sleep 0.6; file .look),$(file .tiled.dim.enabled)" 'calm,"calm",true'
check "...the settings it replaced are copied to the backups first (R7-F1)" "$(jq -c .floating.border.same "$home/.local/state/tracery/backups/tracery.json")" "false"
pt pick choice:tiled.glow.colors red >/dev/null; sleep 0.4
check "a look changed afterwards loses its name (it isn't that look any more)" "$(file .look),$(file .tiled.glow.colors)" 'null,["red"]'
# A refusal that comes when the save ends (the copy of one's own settings
# can't be made: the backups folder is a file here) reaches the message line
# all the same, and the settings stay.
b="$home/.local/state/tracery/backups"; mv "$b" "$dir/backups-aside"; : > "$b"; c0=$(cat "$cfg")
pt pick looks lively >/dev/null; sleep 0.8
check "a look refused when its save ends: said in the message line, the settings unchanged" "$(st '.message | test("^not saved: ")'),$([ "$(cat "$cfg")" = "$c0" ] && echo same)" "true,same"
rm -f "$b"; mv "$dir/backups-aside" "$b"
# A gradient from the file shows as "Your own: ..."; picking that again
# saves nothing (it isn't a colour).
printf '%s\n' "$(jq '.tiled.glow.colors = ["red", "blue"]' "$cfg")" > "$cfg"; sleep 0.8; m0=$(st .message)
pt pick choice:tiled.glow.colors custom >/dev/null; sleep 0.4
check "picking \"Your own\" colours again changes nothing, and says nothing" "$(file .tiled.glow.colors),$(st .message)" '["red","blue"],'"$m0"
pt pick tabs tiled >/dev/null; sleep 0.2

# A long message wraps inside the card (R3-G3).
pt message "not saved: $home/.config/omarchy/tracery.json: tiled.glow.range: 99 should be a number from 1 to 40; keeping 8" >/dev/null; sleep 0.2
check "a long message wraps inside the card" "$(pt insideCard message),$([ "$(pt lines message)" -gt 1 ] && echo wraps)" "true,wraps"
pt message "" >/dev/null
# The state's own text (waiting, an error) wraps there too; the header says
# it in a few words (R4-F3).
pt serviceState waiting "Hyprland's reloads are paused (an Omarchy update?); the change finishes at Hyprland's next reload" >/dev/null; sleep 0.2
check "waiting: the header says so in a few words, the reason wraps inside the card" "$(st .status),$(pt insideCard message),$([ "$(pt lines message)" -gt 1 ] && echo wraps)" "Waiting for a reload,true,wraps"
pt serviceState applied "applied 2, stood down: anim:windowsMove (no-animations)" >/dev/null; sleep 0.1
check "Animations Off: the header says so in a word, the note says what stands down" "$(st .status),$(pt text message | grep -c "Animations Off is on: motion, wobble, motion blur and the glow stand down")" "Animations off,1"
pt serviceState applied "applied 1, stood down: anim:windowsMove (software-rendering)" >/dev/null; sleep 0.1
check "...Omarchy's own on a session without a graphics card: said as Omarchy's, not the switch's" "$(st .status),$(pt text message | grep -c "Omarchy turned animations off")" "Animations off,1"
pt serviceState applied "applied 4" >/dev/null
printf '%s\n' "$(jq '.apps = [{"class": "mpv", "dim": true}] | .wobble.style = "jelly"' "$cfg")" > "$cfg"; sleep 0.8
pt click app-dim:0 >/dev/null; sleep 0.4
check "an app's switch saves into the list" "$(file '.apps[0].dim')" "false"
pt pick "choice:apps.0.open" fade >/dev/null; sleep 0.4
check "an app's open style too" "$(file '.apps[0].open')" '"fade"'
# Its wobble, while wobble is on (Jelly, set with the app above); hidden for an
# app that never animates (it never wobbles either).
check "with wobble on, an app's Wobbles switch shows" "$(pt visible app-wobble)" "app-wobble:0"
pt click app-wobble:0 >/dev/null; sleep 0.4
check "...and saves" "$(file '.apps[0].wobble')" "false"
pt click app-animate:0 >/dev/null; sleep 0.4
check "...an app that never animates: no Wobbles switch" "$(file '.apps[0].animate'),$(pt visible app-wobble)" "false,"
pt click app-animate:0 >/dev/null; sleep 0.4
pt addApp chrome-secret.example__-Default >/dev/null; sleep 0.4
check "a new app: animates, dims and wobbles like the others" "$(file '[.apps[-1] | .class, .animate, .dim, .wobble]')" '["chrome-secret.example__-Default",true,true,true]'
# The journal names what was saved, never the value (an app's class can
# name a site).
check "...its save logs the setting's name, not the class" "$(grep -c 'tracery: set apps$' "$dir/log.txt" | awk '{print ($1 > 0)}'),$(grep -c 'secret.example' "$dir/log.txt")" "1,0"
printf '%s\n' "$(jq '.apps = [{"class": "mpv", "dim": false, "open": "fade"}] | .wobble.style = "off"' "$cfg")" > "$cfg"; sleep 0.8
# Tab reaches every button: the menu row's, the line's, an app's Remove
# (R3-G7), not just what's on screen.
pt scrollTo 0 >/dev/null; reached=" "
for _ in $(seq 1 160); do reached="$reached$(pt tab) "; done
check "Tab reaches the menu row's and the line's buttons and an app's Remove" \
  "$(for n in menu line app-remove:0; do case "$reached" in *" $n "*) printf '%s,' "$n" ;; esac; done)" "menu,line,app-remove:0,"
# Space on an app's switch saves and keeps the focus there: the rows aren't
# remade by the save (R6-F4), so the next Tab goes on from it.
pt scrollTo 0 >/dev/null
for _ in $(seq 1 160); do [ "$(pt tab)" = "app-dim:0" ] && break; done
pt key " " >/dev/null; sleep 0.4
check "Space on an app's switch: saved, and the focus stays on it" "$(file '.apps[0].dim'),$(pt focused)" "true,app-dim:0"
pt tab >/dev/null; t=$(pt focusName); check "...the next Tab goes on from there, not back to the top" "$([ "$t" != "(none)" ] && [ "$t" != looks ] && echo on)" "on"
pt tap app-remove:0 >/dev/null; sleep 0.4
check "Remove takes it off the list" "$(file '.apps | length')" "0"

pt widgets 1 >/dev/null
pt click switch:icon >/dev/null; sleep 0.4
check "the top-bar icon switch hides the icon (saved)" "$(jq -c .icon "$cfg")" "false"
pt click switch:icon >/dev/null; sleep 0.4
check "...and shows it again" "$(jq -c .icon "$cfg")" "true"
pt widgets 0 >/dev/null; sleep 0.2
check "no copy on any bar: the switch reads off, though the icon is set to show (R3-G9)" "$(pt value switch:icon),$(jq -c .icon "$cfg")" "false,true"
pt click switch:icon >/dev/null; sleep 0.4
check "...and switching it on puts the widget back" "$(grep -c 'omarchy-shell shell putBarWidget io.github.cwilliams5.tracery' "$dir/calls.txt"),$(jq -c .icon "$cfg")" "1,true"
pt widgets 1 >/dev/null
# An `--enable` install (Tracery not in shell.json's plugins): the switch
# says dragging the icon off turns Tracery off; listed, it doesn't.
printf '{ "plugins": [] }\n' > "$home/.config/omarchy/shell.json"; sleep 0.6
check "the panel's icon switch warns on an --enable install" "$(pt description switch:icon | grep -c 'turns Tracery off')" "1"
printf '{ "plugins": [{ "id": "io.github.cwilliams5.tracery" }] }\n' > "$home/.config/omarchy/shell.json"; sleep 0.6
check "...and not once Tracery is in plugins" "$(pt description switch:icon | grep -c 'turns Tracery off')" "0"
rm -f "$home/.config/omarchy/shell.json"

# Someone else's appearance.tracery row: no Add button beside it.
mkdir -p "$home/.config/omarchy/extensions"
printf '{\n  "appearance.tracery": { "label": "Mine", "action": "true" }\n}\n' > "$home/.config/omarchy/extensions/omarchy-menu.jsonc"
pt esc >/dev/null; sleep 0.3; pt open >/dev/null; sleep 0.4
check "a menu row Tracery didn't write: no Add or Remove beside it" "$(st .menu),$(pt visible menu)" "theirs,"
rm -f "$home/.config/omarchy/extensions/omarchy-menu.jsonc"
pt esc >/dev/null; sleep 0.3; pt open >/dev/null; sleep 0.4
check "the menu row: added from the panel" "$(pt click menu),$(sleep 0.5; st .menu)" "ok,ours"
check "...and the file has it" "$(grep -c 'appearance.tracery' "$home/.config/omarchy/extensions/omarchy-menu.jsonc")" "1"
pt click menu >/dev/null; sleep 0.4
check "...removed again" "$(st .menu),$(grep -c 'appearance.tracery' "$home/.config/omarchy/extensions/omarchy-menu.jsonc")" "none,0"
# While its file is being changed (a slow swap here), the button waits, and
# its new state shows once the change is on disk.
: > "$dir/slow-swap"; pt click menu >/dev/null; sleep 0.3; during="$(pt enabled menu),$(st .menu)"; sleep 1.5; rm -f "$dir/slow-swap"
check "...its button waits while the file is being changed, then shows what's on disk" "$during,$(pt enabled menu),$(st .menu)" "false,none,true,ours"
pt click menu >/dev/null; sleep 0.5

# An earlier release's startup line: Update and Remove beside it (round 3).
mkdir -p "$home/.config/hypr"; { printf 'hl.config({})\n'; node -e 'process.stdout.write(require(process.argv[1]).OLD_BLOCKS[1])' "$repo/src/StartupLine.js"; } > "$home/.config/hypr/looknfeel.lua"
pt esc >/dev/null; sleep 0.3; pt open >/dev/null; sleep 0.4
check "an earlier release's startup line: Update and Remove beside it" "$(pt text line),$(pt visible lineRemoveOld)" "Update,lineRemoveOld"
check "...Update puts this version's lines in its place" "$(pt click line),$(sleep 0.5; pt text line),$(pt visible lineRemoveOld),$(grep -c 'if h then h:close(); dofile(f) end' "$home/.config/hypr/looknfeel.lua")" "ok,Remove,,0"
pt click line >/dev/null; sleep 0.4; rm -f "$home/.config/hypr/looknfeel.lua"

# Files newer than the running service (after an update, before the shell
# restarts): the panel says to restart and changes nothing, since the old
# service may not have what it would call.
printf '{ "motion": { "moves": "spring" } }\n' > "$cfg"; sleep 1; cp "$cfg" "$dir/cfg-before-update"
pt esc >/dev/null; sleep 0.3; pt open >/dev/null; for _ in $(seq 1 50); do [ "$(st .opened)" = "true" ] && break; sleep 0.1; done
check "files newer than the service: the panel says restart the shell" "$(pt newerFiles 9.9.9),$(pt text message | grep -c 'Tracery 9.9.9 is installed: restart the shell')" "9.9.9,1"
pt trySet motion.open '"fade"' >/dev/null; pt click switch:tiled.dim.enabled >/dev/null; sleep 0.8
check "...and saves nothing" "$(cmp -s "$dir/cfg-before-update" "$cfg" && echo same)" "same"
check "...its own version again: back to normal" "$(pt newerFiles ''),$(pt text message | grep -c 'restart the shell')" ",0"

printf '{ "motion": { "moves": "spring", } }\n' > "$cfg"; sleep 1
pt click switch:tiled.dim.enabled >/dev/null; sleep 0.3
check "a broken file: the panel says so and saves nothing" "$(st '.message | test("not saved")'),$(grep -c 'moves' "$cfg")" "true,1"

# Saves batched (R14-6: each save keeps the version it replaced beside the
# file). A second shell, with the panel's wait at 2 s (120 s as shipped):
# the panel's changes show at once and are saved when it closes, in one
# save; left open, 2 s after the last change.
kept() { find "$home/.config/omarchy" -maxdepth 1 -name '.tracery.json.kept-*' | wc -l; }
pt esc >/dev/null; sleep 0.3
kill "$qs_pid" 2>/dev/null; wait "$qs_pid" 2>/dev/null; qs_pid=""
for _ in $(seq 40); do pgrep -f "$dir/run" >/dev/null || break; sleep 0.1; done
printf '{ "motion": { "moves": "spring" } }\n' > "$cfg"; cp "$cfg" "$dir/cfg-before-batch"
launch 2000
for _ in $(seq 1 60); do [ "$(st .svcState)" != "" ] && [ "$(st .svcState)" != "null" ] && break; sleep 0.25; done; sleep 1
k0=$(kept)
pt open >/dev/null; for _ in $(seq 1 50); do [ "$(st .opened)" = "true" ] && break; sleep 0.1; done
pt trySet motion.open '"fade"' >/dev/null; pt click switch:tiled.dim.enabled >/dev/null; sleep 0.8
check "batched: the panel's changes show at once, nothing saved while it's open" \
  "$(st .open),$(st .unsaved),$(cmp -s "$dir/cfg-before-batch" "$cfg" && echo same),$(( $(kept) - k0 ))" "fade,2,same,0"
pt esc >/dev/null; sleep 0.8
check "...saved when it closes, in one save (one version kept)" \
  "$(file .motion.open),$(file .tiled.dim.enabled),$(( $(kept) - k0 ))" '"fade",true,1'
pt open >/dev/null; for _ in $(seq 1 50); do [ "$(st .opened)" = "true" ] && break; sleep 0.1; done
pt trySet motion.open '"grow"' >/dev/null; sleep 0.8
check "...left open: not yet" "$(file .motion.open),$(st .unsaved)" '"fade",1'
sleep 2
check "...saved a while after the last change" "$(file .motion.open),$(st .unsaved),$(( $(kept) - k0 ))" '"grow",0,2'
pt esc >/dev/null; sleep 0.5
check "...and closing it then saves nothing more" "$(( $(kept) - k0 ))" "2"

if grep -E "ReferenceError|TypeError|Error:|Invalid write|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load|Binding loop" "$dir/log.txt" >/dev/null; then
  echo "not ok - QML errors in the log:"; grep -E "ReferenceError|TypeError|Error:|Invalid write|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load|Binding loop" "$dir/log.txt" | head -20 | sed 's/^/    /'; fail=1
else
  echo "ok - no QML errors in the log"
fi
[ $fail = 0 ] || { echo "--- log"; tail -40 "$dir/log.txt"; }
exit $fail
