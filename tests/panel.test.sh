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
trap '[ "${KEEP:-}" = 1 ] && { echo "kept: $dir (qs $qs_pid)"; exit; }; [ -n "$qs_pid" ] && kill $qs_pid 2>/dev/null; rm -rf "$dir"' EXIT

mkdir -p "$dir/repo"
(cd "$repo" && tar --exclude=.git --exclude=branding --exclude=docs --exclude=tests -cf - .) | (cd "$dir/repo" && tar -xf -)
home="$dir/home"
mkdir -p "$dir/cfg/Ui" "$home/.config/omarchy" "$home/.local/state" "$home/.cache" "$home/.local/share" "$dir/bin" "$dir/run"
[ -e "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/current" ] && ln -s "$(readlink -f "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/current")" "$home/.config/omarchy/current"
ln -s /usr/share/omarchy/shell/Commons "$dir/cfg/Commons"
for f in /usr/share/omarchy/shell/Ui/*; do
  [ "$(basename "$f")" = OverlayWindow.qml ] || ln -s "$f" "$dir/cfg/Ui/"
done
# The panel names its layer-shell surface (WlrLayershell.namespace, as
# Omarchy's own panels do). On the stand-in, which isn't a window, that
# attached property stops this test shell's IPC from starting (found
# 2026-11-25), so the test copy leaves that one line out.
sed -i '/WlrLayershell.namespace/d' "$dir/repo/Panel.qml"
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
# Never the real shell's command (putBarWidget would edit the bar).
printf '#!/bin/sh\necho "omarchy-shell $*" >> "%s/calls.txt"\n' "$dir" > "$dir/bin/omarchy-shell"
# The clipboard: wl-copy keeps its last argument, wl-paste gives it back.
# (copy-fails: it fails, as with no Wayland display.)
printf '#!/bin/sh\n[ -e "%s/copy-fails" ] && exit 1\nfor a; do last=$a; done\nprintf "%%s" "$last" > "%s/clipboard"\n' "$dir" "$dir" > "$dir/bin/wl-copy"
# paste-big: 70 000 characters; paste-slow: hangs (the 2 s deadline's case).
cat > "$dir/bin/wl-paste" <<EOF
#!/bin/sh
[ -e "$dir/paste-slow" ] && exec sleep 30
[ -e "$dir/paste-big" ] && { head -c 70000 /dev/zero | tr '\\0' x; exit 0; }
cat "$dir/clipboard" 2>/dev/null
EOF
chmod +x "$dir/bin/"*

cat > "$dir/cfg/shell.qml" <<EOF
import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.Commons
import "file://$dir/repo" as T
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
        confirm: (function() { var c = find(panel, "confirm"); return c && c.opened ? c.message : "" })() })
    }
    function visible(prefix: string): string { return names(panel, prefix, []).join(" ") }
    function click(name: string): string { var c = find(panel, name); if (!c) return "none"; c.clicked(); return "ok" }
    function pick(name: string, value: string): string {
      var c = find(panel, name); if (!c) return "none"
      c.value = value; c.changed(value); return String(c.value)
    }
    function slide(name: string, value: real): string { var c = find(panel, name); if (!c) return "none"; c.moved(value); c.released(value); return "ok" }
    function text(name: string): string { var c = find(panel, name); return c ? String(c.text) : "none" }
    function value(name: string): string { var c = find(panel, name); return c ? String(c.value !== undefined ? c.value : c.checked) : "none" }
    function open(): string { return String(svc.openPanel()) }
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
    function pasteLength(): string { return String(svc.lastPasteLength) }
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
    // A real click on one of the confirm dialog's buttons, by its words.
    function confirmTap(words: string): string {
      var c = find(panel, "confirm"); if (!c || !c.opened) return "none"
      var hit = null
      function walk(item) { if (hit || !item) return; if (item.text === words && item.parent && item.parent.width > 0 && item !== c) { hit = item.parent; return } var k = item.children || []; for (var i = 0; i < k.length; i++) walk(k[i]) }
      walk(c); if (!hit) return "none"
      var at = centre(hit); tc.mouseMove(win.contentItem, at.x, at.y); tc.wait(100); tc.mouseClick(win.contentItem, at.x, at.y); return "ok"
    }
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
HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
  XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$dir/run" TRACERY_TAKEOVER_CHECKS=0 \
  QT_QPA_PLATFORM=offscreen qs -p "$dir/cfg" > "$dir/log.txt" 2>&1 &
qs_pid=$!

fail=0
pt() { XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" call tracery.paneltest "$@" 2>/dev/null; }
st() { pt state | jq -r "$1"; }
cfg="$home/.config/omarchy/tracery.json"
file() { jq -c "$1" "$cfg" 2>/dev/null; }
check() { if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "not ok - $1"; echo "    got:  $2"; echo "    want: $3"; fail=1; fi; }
for _ in $(seq 1 60); do [ "$(st .card 2>/dev/null)" = "true" ] && break; sleep 0.25; done
sleep 0.6

check "no panel until it's summoned (Omarchy makes it then)" "$(st .card)" "false"
check "omarchy-shell tracery open summons it through Omarchy's shell" "$(pt open),$(sleep 0.3; st .opened),$(st .summons),$(st .card)" "true,true,1,true"
sleep 0.3
check "opened, the keyboard is the panel's (Esc works at once)" "$(pt focused)" "keys"
pt key esc >/dev/null; sleep 0.2
check "Esc, pressed as a key, closes it" "$(st .opened),$(st .hides)" "false,1"
pt open >/dev/null; sleep 0.3
check "the tiled tab shows glow, border and dim switches, no sub-settings yet" "$(pt visible switch:tiled)" "switch:tiled.glow.enabled switch:tiled.border.enabled switch:tiled.dim.enabled"

pt click switch:motion.moves >/dev/null; sleep 0.4
check "the spring switch saves spring" "$(file .motion.moves)" '"spring"'
pt click switch:motion.moves >/dev/null; sleep 0.4
check "...and back to Omarchy's" "$(file .motion.moves)" '"omarchy"'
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
# (Up: the card has just scrolled down to show the slider.)
pt wheel slider:tiled.glow.range 0 120 >/dev/null; pt wheel slider:tiled.glow.range 0 120 >/dev/null; sleep 0.5
check "the wheel over a slider scrolls the card, the setting unchanged and nothing saved" \
  "$([ "$(pt scrollY)" -lt "$y0" ] && echo scrolled),$(file .tiled.glow.range),$(( $(grep -c 'tracery: set ' "$dir/log.txt") - sets0 ))" "scrolled,$range0,0"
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
pt tall 800 >/dev/null; sleep 0.2

pt pick tabs floating >/dev/null; sleep 0.2
check "the floating tab" "$(st .tab),$(pt visible switch:floating)" "floating,switch:floating.border.same switch:floating.glow.same switch:floating.dim.same switch:floating.shadow.enabled"
pt click switch:floating.border.same >/dev/null; sleep 0.4
check "a border of their own: saved as same false, its settings appear" "$(file .floating.border.same),$(pt visible slider:floating.border)" "false,slider:floating.border.width"

check "a look is worn from the row of looks" "$(pt pick looks calm),$(sleep 0.4; file .look),$(file .tiled.dim.enabled)" 'calm,"calm",true'
check "...and the undo button undoes it" "$(pt click undo),$(sleep 0.4; file .look),$(file .tiled.glow.colors)" 'ok,null,["accent"]'
pt click undo >/dev/null; sleep 0.2
check "...a second undo says there's nothing to undo" "$(st .message)" "Undo: nothing to undo"
pt pick looks calm >/dev/null; sleep 0.4
pt pick choice:tiled.glow.colors red >/dev/null; sleep 0.4
check "a look changed afterwards loses its name (it isn't that look any more)" "$(file .look),$(file .tiled.glow.colors)" 'null,["red"]'
pt click undo >/dev/null; sleep 0.4
check "...and undo still goes back to before the look" "$(file .tiled.glow.colors)" '["accent"]'

# Profiles (C4), with real clicks and typing.
pt open >/dev/null; sleep 0.3
pt tap profile-name >/dev/null; pt type "Evening" >/dev/null; pt tap profile-save >/dev/null; sleep 0.5
ev() { file "[.profiles[] | select(.name == \"$1\")][0]$2"; }
# (The look worn earlier kept the settings of one's own as "Before the last look".)
check "a profile is saved from the panel, its name typed, Save clicked" "$(file '[.profiles[].name] | join(",")'),$(file .profile),$(ev Evening .tiled.glow.colors)" '"Before the last look,Evening","Evening",["accent"]'
check "...and the name field is cleared" "$(pt text profile-name)" ""
pt pick looks calm >/dev/null; sleep 0.4
check "a look over a worn profile keeps no copy (nothing of one's own to keep)" "$(file '.profiles | length'),$(file .look),$(file .profile)" '2,"calm",null'
pt pick choice:profiles Evening >/dev/null; pt tap profile-wear >/dev/null; sleep 0.4
check "picked and worn with Wear, the profile is back" "$(file .profile),$(file .look),$(file .tiled.glow.colors)" '"Evening",null,["accent"]'
pt pick choice:tiled.glow.colors red >/dev/null; sleep 0.4
check "a change afterwards drops the profile's name" "$(file .profile)" "null"
pt pick looks calm >/dev/null; sleep 0.4
check "a look over settings of one's own keeps them as a profile first (replacing the last kept), and says so" \
  "$(file '.profiles | length'),$(ev 'Before the last look' .tiled.glow.colors),$(st .message)" '2,["red"],Your own settings are kept as the profile “Before the last look”.'
pt pick choice:profiles Evening >/dev/null; pt tap profile-wear >/dev/null; sleep 0.4
pt tap profile-copy >/dev/null; sleep 0.4
check "Copy puts the worn profile on the clipboard, marked as Tracery's" "$(jq -r '."tracery-profile"' "$dir/clipboard"),$(jq -r .name "$dir/clipboard")" "1,Evening"
check "...and says so once it's there" "$(st .message)" "“Evening” is on the clipboard."
: > "$dir/copy-fails"; pt tap profile-copy >/dev/null; sleep 0.4; rm -f "$dir/copy-fails"
check "a copy that failed says so (not \"on the clipboard\")" "$(st .message)" "Not copied: couldn't put it on the clipboard (wl-copy exit 1)"
pt tap profile-paste >/dev/null; sleep 0.8
check "Paste adds it back under a free name" "$(ev 'Evening 2' .name),$(st .message)" '"Evening 2",Profile imported as Evening 2.'
echo 'not a profile' > "$dir/clipboard"; pt tap profile-paste >/dev/null; sleep 0.8
check "...and refuses text that isn't a profile, changing nothing" "$(file '.profiles | length'),$(st .message | cut -c1-12)" "3,Not imported"
pt tap profile-delete >/dev/null; sleep 0.3
check "Delete asks first, in Omarchy's confirm dialog (R6-F5)" "$(st .confirm),$(ev Evening .name)" 'Delete the profile “Evening”?,"Evening"'
pt key esc >/dev/null; sleep 0.3
check "...Esc cancels it: nothing deleted, the panel still open" "$(st .confirm),$(ev Evening .name),$(st .opened)" ',"Evening",true'
pt tap profile-delete >/dev/null; sleep 0.3; pt confirmTap Delete >/dev/null; sleep 0.4
check "...its Delete button takes the worn profile off the list" "$(st .confirm),$(file '[.profiles[].name] | join(",")'),$(file .profile)" ',"Before the last look,Evening 2",null'
# Picking a profile wears nothing; Delete and Copy act on the one picked,
# worn or not (R4-F2).
pt slide slider:motion.duration 0.6 >/dev/null; pt esc >/dev/null; sleep 0.4; pt open >/dev/null; sleep 0.3
cp "$cfg" "$dir/before-pick.json"
pt tap profile-name >/dev/null; pt type "Spare" >/dev/null; pt tap profile-save >/dev/null; sleep 0.4
pt slide slider:motion.duration 0.7 >/dev/null; pt esc >/dev/null; sleep 0.4; pt open >/dev/null; sleep 0.3
mine=$(jq -c '[.motion, .tiled, .floating]' "$cfg"); kept=$(ev 'Before the last look' '')
pt pick choice:profiles Spare >/dev/null; sleep 0.4
check "picking a profile wears nothing" "$(jq -c '[.motion, .tiled, .floating]' "$cfg"),$(file .profile)" "$mine,null"
pt tap profile-delete >/dev/null; sleep 0.3; pt key enter >/dev/null; sleep 0.4
check "...Delete on it (confirmed with Enter), not worn: gone, and the settings in use and the kept slot untouched" \
  "$(ev Spare .name),$(jq -c '[.motion, .tiled, .floating]' "$cfg"),$([ "$(ev 'Before the last look' '')" = "$kept" ] && echo kept)" "null,$mine,kept"
# The kept slot's name can't be typed; a taken name asks before replacing.
pt tap profile-name >/dev/null; pt type "Before the last look" >/dev/null; pt tap profile-save >/dev/null; sleep 0.3
check "the kept slot's name can't be typed for a profile" "$(st .message | cut -c1-9)" "not saved"
e2=$(ev 'Evening 2' '')
pt tap profile-name >/dev/null; pt key clear >/dev/null; pt type "Evening 2" >/dev/null; pt tap profile-save >/dev/null; sleep 0.3
check "a taken name: asked first, nothing replaced" "$(st .confirm | cut -c1-31),$([ "$(ev 'Evening 2' '')" = "$e2" ] && echo same)" "Replace the profile “Evening 2”,same"
pt confirmTap Cancel >/dev/null; sleep 0.3
check "...Cancel replaces nothing" "$(st .confirm),$([ "$(ev 'Evening 2' '')" = "$e2" ] && echo same)" ",same"
pt tap profile-save >/dev/null; sleep 0.3; pt confirmTap Replace >/dev/null; sleep 0.4
check "...Replace replaces it" "$(st .message)" "Saved as “Evening 2”."
pt open >/dev/null; sleep 0.3

# Try a look, fiddle, go back to one's own (R3-G2): nothing lost.
pt slide slider:motion.duration 0.8 >/dev/null; pt esc >/dev/null; sleep 0.4; pt open >/dev/null; sleep 0.3
pt pick looks spring >/dev/null; sleep 0.4
pt slide slider:motion.duration 0.33 >/dev/null; pt esc >/dev/null; sleep 0.4; pt open >/dev/null; sleep 0.3
pt pick "choice:profiles" "Before the last look" >/dev/null; pt tap profile-wear >/dev/null; sleep 0.4
check "tune, pick a look, nudge, back to one's own: the tuning is back, the nudge kept" "$(file .motion.duration),$(ev 'Before the last look' .motion.duration)" "0.8,0.33"
# A long message wraps inside the card (R3-G3).
pt message "not saved: $home/.config/omarchy/tracery.json: tiled.glow.range: 99 should be a number from 1 to 40; keeping 8" >/dev/null; sleep 0.2
check "a long message wraps inside the card" "$(pt insideCard message),$([ "$(pt lines message)" -gt 1 ] && echo wraps)" "true,wraps"
pt message "" >/dev/null
# The state's own text (waiting, an error) wraps there too; the header says
# it in a few words (R4-F3).
pt serviceState waiting "Hyprland's reloads are paused (an Omarchy update?); the change finishes at Hyprland's next reload" >/dev/null; sleep 0.2
check "waiting: the header says so in a few words, the reason wraps inside the card" "$(st .status),$(pt insideCard message),$([ "$(pt lines message)" -gt 1 ] && echo wraps)" "Waiting for a reload,true,wraps"
pt serviceState applied "applied 2, stood down: anim:windowsMove (no-animations)" >/dev/null; sleep 0.1
check "Animations Off: the header says so in a word, the note says what stands down" "$(st .status),$(pt text message | grep -c "Animations Off is on: motion and the glow stand down")" "Animations off,1"
pt serviceState applied "applied 4" >/dev/null
# A name typed with spaces round it is saved without them.
pt tap profile-name >/dev/null; pt type "  Spaced  " >/dev/null; pt tap profile-save >/dev/null; sleep 0.4
check "a typed name is saved without the spaces round it" "$(ev Spaced .name)" '"Spaced"'
pt tap profile-name >/dev/null; pt key clear >/dev/null; pt type "$(printf 'x%.0s' $(seq 1 45))" >/dev/null
check "the name field takes 40 characters, no more" "$(pt text profile-name | wc -c)" "41"
pt key clear >/dev/null; pt key esc >/dev/null; sleep 0.2
check "...and Esc in it closes the panel" "$(st .opened)" "false"
pt open >/dev/null; sleep 0.3
# Twenty profiles of 40 characters: the dropdown still fits the card (R3-G4).
cp "$cfg" "$dir/before-many.json"
jq '.profiles = [range(20) | {name: ("A long profile name, forty characters" + (. | tostring) | .[0:40]), motion: {moves: "spring"}}]' "$cfg" > "$dir/t.json" && cat "$dir/t.json" > "$cfg"; sleep 0.8
check "twenty long profile names: the dropdown lies inside the card" "$(pt insideCard choice:profiles),$(file '.profiles | length')" "true,20"
cat "$dir/before-many.json" > "$cfg"; sleep 0.8
# The clipboard: 64 KB at most, 2 s at most (R3-G11).
: > "$dir/paste-big"; pt tap profile-paste >/dev/null; sleep 0.8; rm -f "$dir/paste-big"
check "a paste bigger than 64 KB is refused, cut at 64 KB and a byte before it reaches Tracery" "$(st .message),$(pt pasteLength)" "Not imported: that's too long to be a Tracery profile,65537"
: > "$dir/paste-slow"; t0=$(date +%s%N); pt tap profile-paste >/dev/null
for _ in $(seq 1 40); do [ "$(st .message | cut -c1-12)" = "Not imported" ] && break; sleep 0.1; done
t1=$(date +%s%N); rm -f "$dir/paste-slow"
check "a clipboard that doesn't answer: given up within its deadline" "$(st .message),$([ $(( (t1 - t0) / 1000000 )) -lt 3200 ] && echo quick)" "Not imported: there's nothing to import,quick"

# Try it (C3): the panel steps aside and comes back; with no focused window
# (this stand-in Hyprland has none) it says so.
hides0=$(st .hides); summons0=$(st .summons)
pt pick tabs floating >/dev/null; sleep 0.2; pt scrollTo 300 >/dev/null; sleep 0.1; y0=$(st .scrollY)
pt tap try >/dev/null; sleep 0.3
check "Try it steps the panel aside (Omarchy destroys it)" "$(( $(st .hides) - hides0 )),$(st .opened),$(st .card)" "1,false,false"
sleep 1.5
check "...with no focused window, says so and comes back" "$(grep -c 'Focus a window first' "$dir/calls.txt"),$(( $(st .summons) - summons0 )),$(st .opened)" "1,1,true"
sleep 0.2
check "...a new panel, on the same tab and scrolled where it was (R4-F6)" "$(st .tab),$([ "$(st .scrollY)" -gt 0 ] && [ $(( $(st .scrollY) - y0 )) -le 2 ] && [ $(( y0 - $(st .scrollY) )) -le 2 ] && echo same)" "floating,same"
pt pick tabs tiled >/dev/null; sleep 0.2

printf '%s\n' "$(jq '.apps = [{"class": "mpv", "dim": true}]' "$cfg")" > "$cfg"; sleep 0.8
pt click app-dim:0 >/dev/null; sleep 0.4
check "an app's switch saves into the list" "$(file '.apps[0].dim')" "false"
pt pick "choice:apps.0.open" fade >/dev/null; sleep 0.4
check "an app's open style too" "$(file '.apps[0].open')" '"fade"'
# Tab reaches every button: the menu row's, the line's, Undo, an app's
# Remove (R3-G7), not just what's on screen.
pt scrollTo 0 >/dev/null; reached=" "
for _ in $(seq 1 160); do reached="$reached$(pt tab) "; done
check "Tab reaches the menu row's and the line's buttons, Undo and an app's Remove" \
  "$(for n in menu line undo app-remove:0 profile-name try; do case "$reached" in *" $n "*) printf '%s,' "$n" ;; esac; done)" "menu,line,undo,app-remove:0,profile-name,try,"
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

printf '{ "motion": { "moves": "spring", } }\n' > "$cfg"; sleep 1
pt click switch:tiled.dim.enabled >/dev/null; sleep 0.3
check "a broken file: the panel says so and saves nothing" "$(st '.message | test("not saved")'),$(grep -c 'moves' "$cfg")" "true,1"

if grep -E "ReferenceError|TypeError|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load|Binding loop" "$dir/log.txt" >/dev/null; then
  echo "not ok - QML errors in the log:"; grep -E "ReferenceError|TypeError|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load|Binding loop" "$dir/log.txt" | head -20 | sed 's/^/    /'; fail=1
else
  echo "ok - no QML errors in the log"
fi
[ $fail = 0 ] || { echo "--- log"; tail -40 "$dir/log.txt"; }
exit $fail
