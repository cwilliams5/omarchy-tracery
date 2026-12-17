#!/bin/bash
# The optional top-bar widget (BarWidget.qml) loaded for real next to the
# real Service.qml, the omarchy-plugin skill's checks for an optional
# widget: it finds the service and counts itself; hidden it's invisible and
# zero-sized; the way back puts it on the bar again with Omarchy's own
# command, only when it's off the bar; the --enable warning shows only when
# shell.json's plugins doesn't list Tracery; its looks and "open" work.
#
# Nothing reaches the desktop: Qt's offscreen platform, Omarchy's
# KeyboardPanel (a full-screen layer-shell surface) swapped for a stub that
# builds the dropdown in place, a scratch HOME, no Hyprland, logging
# stand-ins for hyprctl, notify-send and omarchy-shell.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
dir=$(mktemp -d -t tracery-widget.XXXXXX)
qs_pid=""
# (On exit: the service's teardown is detached and uses this folder's
# stand-ins; the folder goes only once it has ended.)
trap '[ -n "$qs_pid" ] && kill $qs_pid 2>/dev/null; for _ in $(seq 40); do pgrep -f "$dir/run" >/dev/null || break; sleep 0.1; done; rm -rf "$dir"; sealed_bus_stop' EXIT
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
# The panel names its layer surface; the stand-in window isn't one (see
# tests/panel.test.sh).
sed -i '/WlrLayershell.namespace/d' "$dir/repo/src/Panel.qml"
home="$dir/home"
mkdir -p "$dir/cfg/Ui" "$home/.config/omarchy" "$home/xdg-config/omarchy" "$home/.local/state" "$home/.cache" "$home/.local/share" "$dir/bin" "$dir/run"
chmod 700 "$dir/run"
[ -e "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/current" ] && ln -s "$(readlink -f "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/current")" "$home/.config/omarchy/current"
ln -s /usr/share/omarchy/shell/Commons "$dir/cfg/Commons"
for f in /usr/share/omarchy/shell/Ui/*; do
  case "$(basename "$f")" in KeyboardPanel.qml|OverlayWindow.qml) ;; *) ln -s "$f" "$dir/cfg/Ui/" ;; esac
done
cat > "$dir/cfg/Ui/KeyboardPanel.qml" <<'EOF'
import QtQuick
// Test stand-in for Omarchy's KeyboardPanel: its content built at once,
// never a window.
Item {
  id: root
  required property Item anchorItem
  property var owner: null
  property QtObject bar: null
  property bool open: false
  property Item focusTarget: null
  property int contentWidth: 420
  property int contentHeight: 480
  property Component content: null
  readonly property Item loadedContent: loader.item
  readonly property real loadedContentHeight: loader.item ? loader.item.implicitHeight : 0
  function fittedContentWidth(w) { return w }
  function fittedContentHeight(h, max) { return Math.min(h, max) }
  width: contentWidth
  height: 600
  Loader { id: loader; sourceComponent: root.content; width: root.contentWidth; height: 600 }
}
EOF
printf 'import QtQuick\nItem { property bool shown: false; width: 1440; height: 900 }\n' > "$dir/cfg/Ui/OverlayWindow.qml"
cat > "$dir/bin/hyprctl" <<EOF
#!/bin/sh
case "\$1" in
  -j) exit 0 ;;
  eval) echo ok ;;
  animations) echo '[[{"name":"global"}],[]]' ;;
  *) echo ok ;;
esac
EOF
for c in notify-send omarchy-shell; do
  printf '#!/bin/sh\necho "%s $*" >> "%s/calls.txt"\n' "$c" "$dir" > "$dir/bin/$c"
done
chmod +x "$dir/bin/"*
# An `omarchy plugin add --enable` install: the widget on the bar, Tracery
# not in plugins.
cat > "$home/.config/omarchy/shell.json" <<'EOF'
{ "bar": { "layout": { "right": [{ "id": "io.github.cwilliams5.tracery" }] } }, "plugins": [] }
EOF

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
    property int summons: 0
    function summon(id, payload) { summons++; return true }
  }
  T.Service { id: svc; shell: fakeShell; manifest: ({ id: "io.github.cwilliams5.tracery" }) }
  // What Omarchy's bar hands a widget. shell is null: the widget must find
  // the service through Registry.js, as on a bar that isn't Omarchy's.
  QtObject {
    id: fakeBar
    property color foreground: "white"
    property color barForeground: "white"
    property color background: "black"
    property color urgent: "red"
    property bool foregroundAnimationEnabled: false
    property string fontFamily: "sans"
    property bool vertical: false
    property string position: "top"
    property int barSize: 26
    property var shell: null
    function hideTooltip(item) {}
    function showTooltip(item, text) {}
    // Omarchy's bar moves to the next bar panel on Tab.
    property int panelSwitches: 0
    function switchPanelFrom(owner, direction) { panelSwitches++; return true }
  }
  Loader { id: widgetLoader; active: true; sourceComponent: Component { T.BarWidget { bar: fakeBar } } }
  readonly property var w: widgetLoader.item

  function find(item, name) {
    if (!item) return null
    if (item.objectName === name) return item
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) { var hit = find(kids[i], name); if (hit) return hit }
    return null
  }
  ShellIpc {
    target: "tracery.widgettest"
    function state(): string {
      return JSON.stringify({ loaded: !!w, ready: !!w && w.serviceReady, copies: svc.widgetCopies,
        shown: svc.topBarIconShown, visible: !!w && w.visible, width: w ? w.implicitWidth : -1, height: w ? w.implicitHeight : -1,
        warn: svc.onlyThroughWidget, summons: fakeShell.summons, opened: !!w && w.opened, looking: !!w && w.looking })
    }
    function widget(on: bool): string { widgetLoader.active = on; return String(svc.widgetCopies) }
    function openDropdown(): string { w.open(); return String(w.opened) }
    // The dropdown's key catcher (Omarchy's PanelKeyCatcher turns keys
    // into these signals; what Tracery does with them is tested here).
    function keyMove(dx: int, dy: int): string { var c = find(w, "keys"); if (!c) return "none"; c.moveRequested(dx, dy); return String(w.cursor) }
    function keyActivate(): string { var c = find(w, "keys"); if (!c) return "none"; c.activateRequested(0); return "ok" }
    // Enter, as Omarchy's PanelKeyCatcher sends it (Ui/PanelKeyCatcher.qml):
    // returnRequested, then activateRequested (with the key's modifiers
    // since Omarchy 4.6; none here).
    function keyEnter(): string { var c = find(w, "keys"); if (!c) return "none"; c.returnRequested(); c.activateRequested(0); return "ok" }
    function keyTab(): string { var c = find(w, "keys"); if (!c) return "none"; c.tabRequested(1); return String(fakeBar.panelSwitches) }
    function keyClose(): string { var c = find(w, "keys"); if (!c) return "none"; c.closeRequested(); return String(w.opened) }
    function click(name: string): string { var c = find(w, name); if (!c) return "none"; c.clicked(); return "ok" }
    function pick(name: string, value: string): string { var c = find(w, name); if (!c) return "none"; c.value = value; c.changed(value); return "ok" }
    function description(name: string): string { var c = find(w, name); return c ? c.description : "none" }
    function text(name: string): string { var c = find(w, name); return c ? String(c.text) : "none" }
    // A press on the top-bar icon, as the bar's button reports one.
    function iconPress(): string { var c = find(w, "icon"); if (!c) return "none"; c.pressed(Qt.LeftButton); return String(w.opened) }
    // "icon show" and "icon hide" as the service's IPC runs them. (qs ipc's
    // command line won't pass "show" or "hide" as an argument at all;
    // omarchy-shell goes through Omarchy's socket, where they work. That
    // dispatch isn't covered here.)
    // (A change answers "saving"; its outcome comes when the save ends.)
    function iconCmd(on: bool): string { return svc.setIcon(on, "") }
  }
}
EOF

export PATH="$dir/bin:$PATH"
unset HYPRLAND_INSTANCE_SIGNATURE
# XDG_CONFIG_HOME isn't HOME/.config: tracery.json follows it, Omarchy's
# shell.json stays in HOME/.config whatever it says (R2-G5).
[ -e "$home/.config/omarchy/current" ] && ln -s "$(readlink -f "$home/.config/omarchy/current")" "$home/xdg-config/omarchy/current"
env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u QT_QPA_PLATFORMTHEME DBUS_SESSION_BUS_ADDRESS="$SEALED_BUS" HOME="$home" XDG_CONFIG_HOME="$home/xdg-config" XDG_STATE_HOME="$home/.local/state" \
  XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$dir/run" TRACERY_TAKEOVER_CHECKS=0 \
  TRACERY_SAVE_QUIET_MS=0 TRACERY_PANEL_SAVE_QUIET_MS=0 \
  QT_QPA_PLATFORM=offscreen qs -p "$dir/cfg" > "$dir/log.txt" 2>&1 &
qs_pid=$!

fail=0
wt() { XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call tracery.widgettest "$@" 2>/dev/null; }
ipc() { XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call tracery "$@" 2>/dev/null; }
st() { wt state | jq -r "$1"; }
cfg="$home/xdg-config/omarchy/tracery.json"
file() { jq -c "$1" "$cfg" 2>/dev/null; }
# (TRACERY_FAIL_FAST, set by tests/mutate.js: stop at the first failure.)
check() { if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "not ok - $1"; echo "    got:  $2"; echo "    want: $3"; fail=1; [ -n "${TRACERY_FAIL_FAST:-}" ] && exit 1; fi; }
for _ in $(seq 1 60); do [ "$(st .ready 2>/dev/null)" = "true" ] && break; sleep 0.25; done
sleep 0.4

check "the test's Quickshell is sealed (private bus that starts nothing, scratch home, no display)" "$(sealed_problems "$qs_pid" "$home" "$SEALED_BUS")" ""
check "the widget finds the service (through Registry.js) and counts itself" "$(st .ready),$(st .copies)" "true,1"
check "...it shows, with a size" "$(st .visible),$(st '.width > 0')" "true,true"
check "a press on the icon opens its dropdown" "$(wt iconPress)" "true"
wt keyClose >/dev/null
check "...and stops looking once it has found it (nothing polls)" "$(st .looking)" "false"
check "the --enable warning: Tracery isn't in plugins, so the switch says dragging off turns it off" \
  "$(st .warn),$(wt openDropdown >/dev/null; wt description icon-switch | grep -c 'turns Tracery off')" "true,1"

check "the dropdown says a look replaces the settings, and that one's own are copied first" "$(wt openDropdown >/dev/null; wt text looks-note | grep -c 'replaces.*copied')" "1"
wt pick looks glide >/dev/null; sleep 0.4
check "a look picked in the dropdown is worn" "$(file .look)" '"glide"'
wt click open >/dev/null; sleep 0.2
check "Open Tracery's panel summons it and closes the dropdown" "$(st .summons),$(st .opened)" "1,false"

wt openDropdown >/dev/null; wt click icon-switch >/dev/null; sleep 0.4
check "the switch hides the icon: saved, invisible and zero-sized both ways, still on the bar" "$(file .icon),$(st .visible),$(st .width),$(st .height),$(st .copies)" "false,false,0,0,1"
check "...without putting anything on the bar (it's there)" "$(cat "$dir/calls.txt" 2>/dev/null | grep -c putBarWidget)" "0"
check "icon show brings it back" "$(wt iconCmd true),$(sleep 0.4; st .visible),$(file .icon)" "saving,true,true"

wt widget false >/dev/null; sleep 0.3
check "the widget gone (dragged off): it uncounts itself" "$(st .copies),$(ipc icon state)" "0,shown, off the bar"
wt iconCmd false >/dev/null; sleep 0.3
r=$(wt iconCmd true); sleep 0.4   # the put-back is a detached command: let it run
check "icon show with no widget on a bar puts it back with Omarchy's own command (once it's saved)" \
  "$r,$(grep -c 'omarchy-shell shell putBarWidget io.github.cwilliams5.tracery {}' "$dir/calls.txt")" "saving,1"
wt widget true >/dev/null; sleep 0.6
check "...and the widget back counts itself again" "$(st .copies),$(st .visible)" "1,true"

# (The service sees shell.json change through a file watcher: waited for,
# up to 5 s, not a fixed 0.6 s, which a loaded machine overran.)
wait_warn() { for _ in $(seq 1 50); do [ "$(st .warn)" = "$1" ] && return 0; sleep 0.1; done; return 0; }
# A plain string there enables nothing (Omarchy counts objects with an id):
# still the warning.
jq '.plugins = ["io.github.cwilliams5.tracery"]' "$home/.config/omarchy/shell.json" > "$dir/s.json" && cat "$dir/s.json" > "$home/.config/omarchy/shell.json"; wait_warn true
check "Tracery's id as a plain string in plugins: still the warning (Omarchy doesn't count it)" "$(st .warn)" "true"
jq '.plugins = [{"id": "io.github.cwilliams5.tracery"}]' "$home/.config/omarchy/shell.json" > "$dir/s.json" && cat "$dir/s.json" > "$home/.config/omarchy/shell.json"; wait_warn false
check "with Tracery in plugins, no warning" "$(st .warn),$(wt openDropdown >/dev/null; wt description icon-switch | grep -c 'turns Tracery off')" "false,0"
# Omarchy writes an object for a plugin with settings of its own.
jq '.plugins = [{"id": "io.github.cwilliams5.tracery", "x": 1}]' "$home/.config/omarchy/shell.json" > "$dir/s.json" && cat "$dir/s.json" > "$home/.config/omarchy/shell.json"; sleep 0.6
check "...listed as an object (inline settings): no warning either" "$(st .warn)" "false"

# The dropdown by keyboard (R3-G7): the first arrow shows the cursor, the
# arrows move it through the looks, the panel button and the icon switch,
# Enter acts.
wt openDropdown >/dev/null
check "the first arrow shows the cursor, on the first look" "$(wt keyMove 0 1)" "0"
check "...arrows move it" "$(wt keyMove 1 0),$(wt keyMove 1 0)" "1,2"
wt keyEnter >/dev/null; sleep 0.4
check "...Enter wears the look under it" "$(file .look)" '"glide"'
# Space: Omarchy's catcher sends activateRequested alone (R11, T1). (The
# dropdown stays open after a look is worn, the cursor where it was.)
check "...Space wears the look under it too" "$(wt keyMove 1 0),$(wt keyActivate >/dev/null; sleep 0.4; file .look)" '3,"lively"'
# Back to Enter's look, the cursor on it, for the checks below.
wt keyClose >/dev/null; wt openDropdown >/dev/null; wt keyMove 0 1 >/dev/null; wt keyMove 1 0 >/dev/null; wt keyMove 1 0 >/dev/null; wt keyEnter >/dev/null; sleep 0.4
s0=$(st .summons); wt keyMove 0 1 >/dev/null; wt keyMove 0 1 >/dev/null; wt keyMove 0 1 >/dev/null; wt keyEnter >/dev/null; sleep 0.2
check "...and past the looks, Enter on 'Open Tracery's panel' opens it" "$(( $(st .summons) - s0 ))" "1"
check "Tab goes to the next bar panel, as Omarchy's do" "$(wt keyTab)" "1"
wt openDropdown >/dev/null
check "Esc closes the dropdown" "$(wt keyClose)" "false"
# The arrows reach the icon switch after the panel button, and Enter there
# hides the icon (R10-T).
wt openDropdown >/dev/null; for _ in 1 2 3 4 5 6 7 8 9; do c=$(wt keyMove 0 1); done
check "...the arrows go on past the panel button to the icon switch, and stop there" "$c" "6"
wt keyEnter >/dev/null; sleep 0.4
check "...Enter on the icon switch hides the icon" "$(st .shown),$(file .icon)" "false,false"
wt iconCmd true >/dev/null; sleep 0.4
# A look refused from the dropdown (the settings file broken) is said.
cp "$cfg" "$dir/cfg-before"; printf '{nope\n' > "$cfg"; sleep 0.8; n0=$(grep -c "couldn't wear that look" "$dir/calls.txt" 2>/dev/null)
wt openDropdown >/dev/null; wt pick looks lively >/dev/null; sleep 0.4
check "a look refused from the dropdown is said (the dropdown has no message line)" "$(( $(grep -c "couldn't wear that look" "$dir/calls.txt") - n0 ))" "1"
wt openDropdown >/dev/null; wt keyMove 0 1 >/dev/null; wt keyEnter >/dev/null; sleep 0.4
check "...and once for one Enter, not twice (R10-F2)" "$(( $(grep -c "couldn't wear that look" "$dir/calls.txt") - n0 ))" "2"
# The refusal's reason quotes the bad value; the notification (notify-send's
# argument, readable by every account) carries Tracery's own words only.
printf '{"motion": {"moves": "tq-secret-7731"}}\n' > "$cfg"; sleep 0.8
wt openDropdown >/dev/null; wt pick looks lively >/dev/null; sleep 0.4
check "...in Tracery's own words: no value from the settings file reaches the notification (round 3)" \
  "$(( $(grep -c "couldn't wear that look" "$dir/calls.txt") - n0 )),$(grep -c 'tq-secret-7731' "$dir/calls.txt")" "3,0"
check "...while the command's answer gives the reason" "$(ipc look lively | grep -c 'tq-secret-7731')" "1"
cat "$dir/cfg-before" > "$cfg"; sleep 0.8
# Refused when the save ends, not at once (the copy of one's own settings
# can't be made: the backups folder is a file here): said all the same,
# though the dropdown is closed by then.
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; sleep 0.8
mv "$home/.local/state/tracery/backups" "$dir/backups-aside"; : > "$home/.local/state/tracery/backups"
wt openDropdown >/dev/null; wt pick looks lively >/dev/null; wt keyClose >/dev/null; sleep 0.8
check "a look refused when its save ends: said, the dropdown closed by then, the settings unchanged" \
  "$(( $(grep -c "couldn't wear that look" "$dir/calls.txt") - n0 )),$(st .opened),$(file .motion.moves),$(file .look)" '4,false,"spring",null'
rm -f "$home/.local/state/tracery/backups"; mv "$dir/backups-aside" "$home/.local/state/tracery/backups"
cat "$dir/cfg-before" > "$cfg"; sleep 0.8
printf '{nope' > "$home/.config/omarchy/shell.json"; sleep 0.6
check "shell.json unreadable: no warning (assume listed)" "$(st .warn)" "false"
check "the widget never wrote shell.json" "$(cat "$home/.config/omarchy/shell.json")" "{nope"

if grep -E "ReferenceError|TypeError|Error:|Invalid write|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load|Binding loop" "$dir/log.txt" >/dev/null; then
  echo "not ok - QML errors in the log:"; grep -E "ReferenceError|TypeError|Error:|Invalid write|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load|Binding loop" "$dir/log.txt" | head -20 | sed 's/^/    /'; fail=1
else
  echo "ok - no QML errors in the log"
fi
[ $fail = 0 ] || { echo "--- log"; tail -30 "$dir/log.txt"; }
exit $fail
