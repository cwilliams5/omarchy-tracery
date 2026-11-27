#!/bin/bash
# The real Service.qml, loaded in a throwaway Quickshell and driven through
# its own functions. Node tests cover the .js logic; this catches what only
# shows when QML runs.
#
# Nothing can reach the desktop or the user's files:
# - Qt's offscreen platform, so no window appears.
# - HOME and the XDG folders point into a throwaway folder, so tracery.json
#   is a scratch file.
# - No Hyprland connection (HYPRLAND_INSTANCE_SIGNATURE unset).
# - Logging stand-ins for every command Tracery runs come first on PATH:
#   hyprctl acts on a little state the test sets (see the stand-in below).
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
dir=$(mktemp -d -t tracery-service.XXXXXX)
qs_pid=""
trap '[ -n "$qs_pid" ] && kill $qs_pid 2>/dev/null; rm -rf "$dir"' EXIT

# The repo (code only).
mkdir -p "$dir/repo"
(cd "$repo" && tar --exclude=.git --exclude=branding --exclude=docs --exclude=tests -cf - .) | (cd "$dir/repo" && tar -xf -)

home="$dir/home"
mkdir -p "$dir/cfg" "$home/.config/omarchy" "$home/.local/state" "$home/.cache" "$home/.local/share" "$dir/bin" "$dir/run"
[ -e "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/current" ] && ln -s "$(readlink -f "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/current")" "$home/.config/omarchy/current"
ln -s /usr/share/omarchy/shell/Commons "$dir/cfg/Commons"
ln -s /usr/share/omarchy/shell/Ui "$dir/cfg/Ui"

# Every command Tracery runs, logged instead of run. The stand-in hyprctl
# acts as Hyprland would from a little state the test sets:
#   reply-eval      what eval answers (default "ok"); reply-status, if there,
#                   is written where the real chunk writes its status
#   hang / slow     eval hangs (until killed) / takes a second
#   hypr-keys       how many things Tracery's look sets in "Hyprland" (none:
#                   no tracery global); the undo condition's repl answers by it
#   autoreload-off  `getoption misc:disable_autoreload` says true
#   reload-fails    reload answers an error
#   reload-refused  reload answers "ok" but keeps the state (a config with a
#                   syntax error: Hyprland refuses the reload, keeps its Lua)
#   getoption-fails `getoption misc:disable_autoreload` answers nothing
#   repl-silent     the undo condition's repl answers nothing (Hyprland busy)
#   shadow-live     "range|power|gradient": what getoption answers for the shadow
#   config-errors   what configerrors answers (a JSON list; none: [""])
#   dispatch-set-hang / dispatch-unset-fails   Try it's dispatches misbehave
# Omarchy's Style reads `hyprctl -j getoption` too, which is allowed.
cat > "$dir/bin/hyprctl" <<EOF
#!/bin/sh
case "\$1" in
  --batch)
    # The shadow check: three getoption answers, apart by blank lines, as
    # Hyprland's batch prints them (from shadow-live).
    echo "hyprctl --batch \$2" >> "$dir/calls.txt"
    [ -e "$dir/shadow-live" ] || exit 0
    IFS='|' read -r sr sp sc < "$dir/shadow-live"
    printf '{"option": "decoration:shadow:range", "int": %s, "set": true }\n\n\n{"option": "decoration:shadow:render_power", "int": %s, "set": true }\n\n\n{"option": "decoration:shadow:color", "gradient": "%s", "set": true }\n' "\$sr" "\$sp" "\$sc"
    exit 0 ;;
  -j)
    if [ "\$2" = activewindow ]; then cat "$dir/active-window" 2>/dev/null; exit 0; fi
    if [ "\$2" = configerrors ]; then echo "hyprctl configerrors" >> "$dir/calls.txt"; cat "$dir/config-errors" 2>/dev/null || echo '[""]'; exit 0; fi
    # The live shadow: shadow-live holds "range|power|gradient".
    if [ "\$2" = getoption ] && [ -e "$dir/shadow-live" ]; then
      IFS='|' read -r sr sp sc < "$dir/shadow-live"
      case "\$3" in
        decoration:shadow:range) echo "{\"int\": \$sr}" ;;
        decoration:shadow:render_power) echo "{\"int\": \$sp}" ;;
        decoration:shadow:color) echo "{\"gradient\": \"\$sc\"}" ;;
      esac
      case "\$3" in decoration:shadow:*) echo "hyprctl getoption \$3" >> "$dir/calls.txt"; exit 0 ;; esac
    fi
    if [ "\$2" = getoption ] && [ "\$3" = misc:disable_autoreload ]; then
      echo "hyprctl getoption \$3" >> "$dir/calls.txt"
      [ -e "$dir/getoption-fails" ] && exit 1
      [ -e "$dir/autoreload-off" ] && echo '{"option": "misc:disable_autoreload", "bool": true}' || echo '{"option": "misc:disable_autoreload", "bool": false}'
    fi
    exit 0 ;;
  eval)
    printf '%s\0' "\$2" >> "$dir/evals.bin"; echo "hyprctl eval" >> "$dir/calls.txt"
    [ -e "$dir/hang" ] && sleep 30
    [ -e "$dir/slow" ] && sleep 1
    reply=\$(cat "$dir/reply-eval" 2>/dev/null || echo ok)
    [ "\$reply" = ok ] && [ -e "$dir/reply-status" ] && mkdir -p "$dir/run/tracery" && cp "$dir/reply-status" "$dir/run/tracery/status"
    # A dispatch (try it) writes no status. Otherwise "applied <steps>", as
    # the real chunk writes it.
    case "\$2" in hl.dispatch*)
      printf '%s\n' "\$2" >> "$dir/dispatches.txt"
      case "\$2" in *'"set"'*) [ -e "$dir/dispatch-set-hang" ] && sleep 30 ;; esac
      case "\$2" in *'"unset"'*) [ -e "$dir/dispatch-unset-fails" ] && { echo "error: no such window"; exit 0; } ;; esac
      echo ok; exit 0 ;;
    esac
    if [ "\$reply" = ok ] && [ ! -e "$dir/reply-status" ]; then
      mkdir -p "$dir/run/tracery"; echo "applied \$(printf '%s' "\$2" | grep -o '{ key = "' | wc -l)" > "$dir/run/tracery/status"
    fi
    echo "\$reply" ;;
  repl)
    echo "hyprctl repl \$2" >> "$dir/calls.txt"
    case "\$2" in
      *"#tracery.keys > 0"*) [ -e "$dir/repl-silent" ] && exit 1; if [ -e "$dir/hypr-keys" ] && [ "\$(cat "$dir/hypr-keys")" -gt 0 ]; then echo true; else echo false; fi ;;
      *) echo "" ;;
    esac ;;
  reload)
    echo "hyprctl reload" >> "$dir/calls.txt"
    [ -e "$dir/reload-fails" ] && { echo "error: couldn't"; exit 7; }
    [ -e "$dir/reload-refused" ] || rm -f "$dir/hypr-keys"
    echo ok ;;
  animations) echo "hyprctl animations" >> "$dir/calls.txt"; cat "$dir/reply-animations" 2>/dev/null || cat "$dir/leaves-all.json" ;;
  *) echo "hyprctl \$*" >> "$dir/calls.txt"; echo ok ;;
esac
EOF
for c in omarchy-notification-send notify-send omarchy-shell; do
  printf '#!/bin/sh\necho "%s $*" >> "%s/calls.txt"\n' "$c" "$dir" > "$dir/bin/$c"
done
chmod +x "$dir/bin/"*
# Hyprland 0.56.2's animation leaves (AnimationTree.cpp), as animations -j lists them.
python3 -c 'import json,sys; print(json.dumps([[{"name": n} for n in sys.argv[1:]], []]))' global windows windowsIn windowsOut windowsMove \
  layers layersIn layersOut fade fadeIn fadeOut fadeSwitch fadeShadow fadeGlow fadeDim fadeLayers fadeLayersIn fadeLayersOut \
  fadePopups fadePopupsIn fadePopupsOut fadeDpms border borderangle shadowangle glowangle workspaces workspacesIn workspacesOut \
  specialWorkspace specialWorkspaceIn specialWorkspaceOut zoomFactor monitorAdded > "$dir/leaves-all.json"

cat > "$dir/cfg/shell.qml" <<EOF
import QtQuick
import Quickshell
import qs.Commons
import "file://$dir/repo" as T
ShellRoot {
  QtObject {
    id: fakeShell
    property var barConfig: ({ layout: {} })
    property var bar: ({ barHidden: false })
  }
  Loader { id: svcLoader; active: true; sourceComponent: Component { T.Service { shell: fakeShell } } }
  readonly property var svc: svcLoader.item
  ShellIpc {
    target: "tracery.test"
    // A request hyprctl can't even start with (an argument over Linux's
    // 128 KiB): the watchdog's way.
    function sendUnstartable(): string { svc.send({ kind: "apply", code: "x".repeat(200000), look: "", empty: false, label: "applying (unstartable)" }); return "sent" }
    function state(): string {
      if (!svc) return JSON.stringify({ loaded: false })
      return JSON.stringify({ loaded: true, version: svc.version, state: svc.applyState, status: svc.statusText,
        problem: svc.settingsProblem, settingsError: svc.settingsError, saveError: svc.saveError,
        hasSettings: svc.settings !== null, moves: svc.settings ? svc.settings.motion.moves : "", open: svc.settings ? svc.settings.motion.open : "",
        notes: svc.notes.length, lastGood: svc.lastGoodCode.length, tryHold: svc.tryHold })
    }
    function service(on: bool): string { svcLoader.active = on; return String(!!svc) }
    function reloaded(): string { svc.configReloaded(); return "ok" }
    function event(name: string): string { svc.hyprEvent(name); return "ok" }
    // (qs ipc reads "show" as its own word: the icon command by its function.)
    function iconShow(): string { return svc.setIcon(true) }
    // Saves in one tick, as the panel makes them (R5-M1): eight keys, each
    // set once, so a save built on a stale read loses one for good. (Two
    // saves alone lost the race only under load.)
    function manySaves(): string {
      var ps = [["motion.duration", 0.47], ["tiled.glow.range", 23], ["motion.bounce", 0.31], ["tiled.glow.power", 4],
                ["floating.shadow.range", 41], ["tiled.glow.opacity", 0.33], ["floating.shadow.power", 1], ["floating.shadow.opacity", 0.66]]
      var said = {}
      for (var i = 0; i < ps.length; i++) said[svc.setSetting(ps[i][0], ps[i][1])] = true
      return Object.keys(said).join(",")
    }
    // A try that hung with its window maximized: the watchdog's work.
    function tryHung(address: string): string { svc.trying = true; svc.tryUndo = svc.tryCode("unset", address); svc.tryTimeout(); return "ok" }
    function setting(path: string, json: string): string { return svc.setSetting(path, JSON.parse(json)) }
    // Three applies in a row with different speeds, as fast as they come.
    function latest(): string {
      for (var i = 1; i <= 3; i++) {
        var next = JSON.parse(JSON.stringify(svc.settings))
        next.motion.duration = 0.3 + i / 100
        svc.settings = next
        svc.applyLook("burst " + i)
      }
      return "ok"
    }
  }
}
EOF

export PATH="$dir/bin:$PATH"
unset HYPRLAND_INSTANCE_SIGNATURE
# XDG_CONFIG_HOME isn't HOME/.config here: Tracery's own file follows it,
# while Omarchy's files (looknfeel.lua, the menu, shell.json) stay in
# HOME/.config whatever it says, and a mix-up shows (R5 fit).
mkdir -p "$home/xdg-config/omarchy"
HOME="$home" XDG_CONFIG_HOME="$home/xdg-config" XDG_STATE_HOME="$home/.local/state" \
  XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$dir/run" \
  OMARCHY_HYPRLAND_RELOAD_GUARD_STATE_DIR="$dir/guard" TRACERY_TAKEOVER_CHECKS=1 TRACERY_HELD_NOTICE_MS=1500 \
  QT_QPA_PLATFORM=offscreen qs -p "$dir/cfg" > "$dir/log.txt" 2>&1 &
qs_pid=$!

fail=0
tt() { XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" call tracery.test "$@" 2>/dev/null; }
st() { tt state | jq -r "$1"; }
check() { if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "not ok - $1"; echo "    got:  $2"; echo "    want: $3"; fail=1; fi; }
for _ in $(seq 1 60); do [ "$(st .loaded 2>/dev/null)" = "true" ] && break; sleep 0.25; done

evals() { [ -e "$dir/evals.bin" ] || { echo 0; return; }; tr -cd '\0' < "$dir/evals.bin" | wc -c; }
last_eval() { python3 -c 'import sys; d=open(sys.argv[1],"rb").read().split(b"\0"); print(d[-2].decode())' "$dir/evals.bin"; }
calls() { grep -c "^$1" "$dir/calls.txt" 2>/dev/null || true; }
cfg="$home/xdg-config/omarchy/tracery.json"
file() { jq -c "$1" "$cfg" 2>/dev/null; }
settle() { sleep "${1:-0.6}"; }

check "the service loads" "$(st .loaded)" "true"
check "...and says it started, with its version" "$(grep -c 'tracery: started 0.1.0' "$dir/log.txt")" "1"
check "the version matches manifest.json" "$(st .version)" "$(jq -r .version "$repo/manifest.json")"

# No tracery.json, and no Tracery has set anything in this session (no
# status file): nothing sent at all, so Hyprland's config errors stay
# listed (R2 fit F6).
settle
check "no settings file, nothing applied before: no eval, no repl" "$(evals),$(calls 'hyprctl repl'),$(st .moves),$(st .state)" "0,0,omarchy,applied"
check "...and the line's file holds the empty look (never an earlier session's)" "$(grep -c 'local steps = {' "$home/.local/state/tracery/look.lua" 2>/dev/null),$(grep -c '{ key = "' "$home/.local/state/tracery/look.lua" 2>/dev/null)" "1,0"

# A settings file appears through the command: saved, watched, applied.
check "set saves a change" "$(tt setting motion.moves '"spring"')" "saved"
settle
check "...the file has it, with the version" "$(file .motion.moves),$(file .version)" '"spring",1'
check "...and reading it back notes nothing (version is Tracery's own)" "$(st .notes)" "0"
check "...and it's applied" "$(evals),$(last_eval | grep -c 'leaf = "windowsMove"')" "1,1"

# Edited by hand: applied once the file settles.
printf '{"motion": {"moves": "spring", "workspaces": "slide"}, "tiled": {"glow": {"enabled": true}}, "_mine": 1}\n' > "$cfg"
settle 0.9
check "a hand edit is applied" "$(evals),$(last_eval | grep -c 'leaf = "workspaces"'),$(last_eval | grep -c 'decoration = { glow')" "2,1,1"
check "...an unknown key is a note, not a problem" "$(st .notes),$(st .problem)" "1,"

# Every config reload starts Hyprland's Lua afresh: apply again.
tt reloaded >/dev/null; settle 0.4
check "a config reload applies the look again" "$(evals)" "3"

# The new look sets less: Hyprland says reload; Tracery reloads, and applies
# after it.
echo "error: tracery: reload needed" > "$dir/reply-eval"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9
check "setting less: Tracery reloads Hyprland" "$(calls 'hyprctl reload')" "1"
rm "$dir/reply-eval"
tt reloaded >/dev/null; settle 0.4
check "...and applies the smaller look after the reload" "$(st .state),$(last_eval | grep -c 'decoration = { glow')" "applied,0"

# A second "reload needed" straight after a reload is a loop: it stops.
echo "error: tracery: reload needed" > "$dir/reply-eval"
printf '{"motion": {"moves": "omarchy"}}\n' > "$cfg"; settle 0.9
tt reloaded >/dev/null; settle 0.6
before=$(calls 'hyprctl reload')
check "a reload loop is cut off: no reload straight after its own" "$(st '.status | test("still had")')" "true"
tt reloaded >/dev/null; settle 0.6
check "...a reload Tracery didn't cause gets one more try (R1-L2), never a loop" "$(( $(calls 'hyprctl reload') - before ))" "1"
tt reloaded >/dev/null; settle 0.6
check "...stuck again after it, and said once" "$(( $(calls 'hyprctl reload') - before )),$(st '.status | test("still had")'),$(grep -c 'still had' "$dir/calls.txt")" "1,true,1"
rm "$dir/reply-eval"
tt reloaded >/dev/null; settle 0.4
check "...the look wasn't marked as refused: the next reload applies it" "$(st .state)" "applied"

# Hyprland refuses a look: said once, reloaded, and the last good look
# stands in on later reloads.
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9
tt reloaded >/dev/null; settle 0.4
good=$(last_eval)
echo 'error: hl.animation: no such animation leaf "windowsMove"' > "$dir/reply-eval"
printf '{"motion": {"moves": "spring", "open": "fade"}}\n' > "$cfg"; settle 0.9
check "a refused look is said once" "$(grep -c "couldn't apply your look.*no such animation leaf" "$dir/calls.txt")" "1"
check "...the state says what Hyprland said" "$(st .state),$(st '.status | test("no such animation leaf")')" "error,true"
rm "$dir/reply-eval"
n=$(evals); tt reloaded >/dev/null; settle 0.4
check "...after the reload, the last good look is applied instead" "$(( $(evals) - n )),$([ "$(last_eval)" = "$good" ] && echo same)" "1,same"
echo 'error: hl.animation: no such animation leaf "windowsMove"' > "$dir/reply-eval"
printf '{"motion": {"moves": "spring", "open": "slide"}}\n' > "$cfg"; settle 0.9
tt reloaded >/dev/null; settle 0.4
check "the last good look refused too (after a reload): nothing stands in" "$(st .lastGood)" "0"
rm "$dir/reply-eval"
n=$(evals); tt reloaded >/dev/null; settle 0.4
check "...and nothing is sent on the next reload (no loop)" "$(( $(evals) - n ))" "0"
check "...said again only because a look worked in between (R1-L5)" "$(grep -c "couldn't apply your look.*no such animation leaf" "$dir/calls.txt")" "2"
printf '{"motion": {"moves": "spring", "open": "grow"}}\n' > "$cfg"; settle 0.9
check "a new look is tried again" "$(st .state),$(last_eval | grep -c gnomed)" "applied,2"

# Failures that an answer interrupts aren't "in a row" (R5-T).
mv "$dir/bin/hyprctl" "$dir/hyprctl.real"
fail_hyprctl() { printf '#!/bin/sh\ncase "$1" in eval) echo "hyprctl eval" >> "%s/calls.txt"; exit 3 ;; *) exec "%s/hyprctl.real" "$@" ;; esac\n' "$dir" "$dir" > "$dir/bin/hyprctl"; chmod +x "$dir/bin/hyprctl"; }
fail_hyprctl; tt reloaded >/dev/null; settle 0.4; tt reloaded >/dev/null; settle 0.4
cp "$dir/hyprctl.real" "$dir/bin/hyprctl"; tt reloaded >/dev/null; settle 0.4
fail_hyprctl; tt reloaded >/dev/null; settle 0.4; tt reloaded >/dev/null; settle 0.4
check "two failures, an answer, two failures: not three in a row, nothing said" "$(grep -c "can't reach Hyprland" "$dir/calls.txt")" "0"
mv "$dir/hyprctl.real" "$dir/bin/hyprctl"; tt reloaded >/dev/null; settle 0.4

# No answer from Hyprland: not the look's fault, nothing reloaded.
printf '#!/bin/sh\nexit 1\n' > "$dir/reply-eval.sh"
mv "$dir/bin/hyprctl" "$dir/hyprctl.real"
printf '#!/bin/sh\ncase "$1" in eval) echo "hyprctl eval" >> "%s/calls.txt"; echo "HYPRLAND_INSTANCE_SIGNATURE was not set!" ; exit 3 ;; *) exec "%s/hyprctl.real" "$@" ;; esac\n' "$dir" "$dir" > "$dir/bin/hyprctl"; chmod +x "$dir/bin/hyprctl"
before=$(calls 'hyprctl reload'); notes=$(calls 'notify-send')
tt reloaded >/dev/null; settle 0.4
check "no Hyprland: an error, no reload, no notification yet" "$(st .state),$(( $(calls 'hyprctl reload') - before )),$(( $(calls 'notify-send') - notes ))" "error,0,0"
tt reloaded >/dev/null; settle 0.4; tt reloaded >/dev/null; settle 0.4; tt reloaded >/dev/null; settle 0.4
check "...three in a row are said, once (R1-M3)" "$(grep -c "can't reach Hyprland" "$dir/calls.txt")" "1"
mv "$dir/hyprctl.real" "$dir/bin/hyprctl"
tt reloaded >/dev/null; settle 0.4
check "...and fine again once it answers" "$(st .state)" "applied"

# A broken file: the look stays, nothing is saved over it, one notification.
n=$(evals)
printf '{"motion": {"moves": "spring",}}\n' > "$cfg"; settle 1
check "a broken file is reported, and the look is kept" "$(st '.problem | test("valid JSON")'),$(st .moves),$(( $(evals) - n ))" "true,spring,0"
cp "$cfg" "$dir/broken.json"
check "...set refuses, and says why" "$(tt setting motion.open '"fade"' | cut -c1-9)" "not saved"
check "...and the file is untouched" "$(cmp -s "$dir/broken.json" "$cfg" && echo same)" "same"
check "...one notification says so" "$(grep -c "Tracery's settings file has a problem" "$dir/calls.txt")" "1"
printf '{"motion": {"moves": "spring", "workspaces": "fade"}, "_mine": "kept"}\n' > "$cfg"; settle 0.9
check "fixed: the problem clears and the new look applies" "$(st .problem),$(last_eval | grep -c 'style = "fade"')" ",1"

# A bad value: that key's default, a problem, saving paused.
printf '{"motion": {"moves": "sprung", "workspaces": "fade"}}\n' > "$cfg"; settle 1
check "a bad value keeps its last good value (R1-M1) and pauses saving" "$(st .moves),$(st '.problem | test("motion.moves")'),$(tt setting motion.open '"fade"' | cut -c1-9)" "spring,true,not saved"
printf '{"motion": {"moves": "spring", "workspaces": "fade"}, "_mine": "kept"}\n' > "$cfg"; settle 0.9

# Saving keeps keys Tracery doesn't know.
tt setting tiled.glow.range 12 >/dev/null; settle 0.4
check "a save keeps unknown keys and the rest" "$(file ._mine),$(file .motion.workspaces),$(file .tiled.glow.range)" '"kept","fade",12'
check "set refuses unknown settings and bad values" "$(tt setting motion.wobble 1 | cut -c1-9),$(tt setting motion.duration 9 | cut -c1-9)" "not saved,not saved"

# A change the watcher missed (a symlink replaced) isn't saved over.
cp "$cfg" "$dir/target.json"; rm "$cfg"; ln -s "$dir/target.json" "$cfg"; settle
rm "$cfg"; jq '._marker = "kept"' "$dir/target.json" > "$cfg"; settle
tt setting motion.open '"slide"' >/dev/null; settle 0.4
check "a symlink replaced by a plain file: the next save keeps what's there" "$(file ._marker),$(file .motion.open)" '"kept","slide"'

# An in-place save (an editor truncating first): no notification, no reload.
before=$(grep -c "settings file has a problem" "$dir/calls.txt"); r=$(calls 'hyprctl reload')
text=$(cat "$cfg"); : > "$cfg"; sleep 0.15; printf '%s\n' "$text" > "$cfg"; settle 1
check "an in-place save neither notifies nor reloads" "$(( $(grep -c "settings file has a problem" "$dir/calls.txt") - before )),$(( $(calls 'hyprctl reload') - r ))" "0,0"

# A save caught half-written (an editor writing in two parts): no notice.
before=$(grep -c "settings file has a problem" "$dir/calls.txt")
text=$(cat "$cfg"); printf '{"motion": ' > "$cfg"; sleep 0.15; printf '%s\n' "$text" > "$cfg"; settle 1
check "a half-written save doesn't notify" "$(( $(grep -c "settings file has a problem" "$dir/calls.txt") - before ))" "0"

# A failed save: rolled back to what's on disk, and said at once (writes
# block), so nothing that depends on it follows (R6-L1).
tt setting icon false >/dev/null; settle 0.4
chmod 444 "$cfg"; chmod 555 "$home/.config/omarchy"
check "a save that fails answers not saved" "$(tt setting motion.open '"grow"' | cut -c1-9)" "not saved"
settle 0.4
check "...rolls back and says so" "$(st '.saveError | test("couldn.t be saved")'),$(file .motion.open)" 'true,"slide"'
check "...memory too: the look in use is what's on disk" "$(st .open)" "slide"
p0=$(calls 'omarchy-shell shell putBarWidget')
shown=$(tt iconShow | cut -c1-9); settle 0.4
check "...icon show on it: not saved, and the widget isn't put back on the bar" "$shown,$(( $(calls 'omarchy-shell shell putBarWidget') - p0 )),$(file .icon)" "not saved,0,false"
chmod 755 "$home/.config/omarchy"; chmod 644 "$cfg"
tt setting icon true >/dev/null; settle 0.4
tt setting motion.open '"grow"' >/dev/null; settle 0.4
check "...until a save works" "$(st .saveError),$(file .motion.open)" ',"grow"'

# --- round 1 regressions (docs/PLAN.md, R1) ---------------------------------
printf '{"motion": {"moves": "spring", "open": "fade"}}\n' > "$cfg"; settle 0.9; tt reloaded >/dev/null; settle 0.4

# A refused look is rolled back by Tracery's own reload (R1-T4).
r=$(calls 'hyprctl reload')
echo 'error: hl.animation: no such animation leaf "x"' > "$dir/reply-eval"
printf '{"motion": {"moves": "spring", "open": "bigpop"}}\n' > "$cfg"; settle 0.9
rm -f "$dir/reply-eval"
check "a refused look: Tracery itself reloads to roll it back" "$(( $(calls 'hyprctl reload') - r ))" "1"
tt reloaded >/dev/null; settle 0.4

# A hung hyprctl is cut off by the timeout (R1-T5).
: > "$dir/hang"; tt reloaded >/dev/null; sleep 6
check "a hung hyprctl is cut off by the timeout" "$(st .state),$(st .status)" "error,Hyprland didn't answer"
rm -f "$dir/hang"; tt reloaded >/dev/null; settle 0.5

# One request at a time, and only the latest waiting one runs (R1-T8).
: > "$dir/slow"; n=$(evals)
tt latest >/dev/null; sleep 2.6
check "three applies while one runs: the first and the latest are sent" "$(( $(evals) - n )),$(last_eval | grep -c 'speed = 3.3 '),$(python3 -c 'import sys; print(sum(b"speed = 3.2 " in e for e in open(sys.argv[1],"rb").read().split(b"\0")[-3:]))' "$dir/evals.bin")" "2,1,0"
rm -f "$dir/slow"

# "Reload needed" while Omarchy's guard holds reloads: held, said, done later (R1-H1).
echo 'error: tracery: reload needed' > "$dir/reply-eval"; : > "$dir/autoreload-off"; r=$(calls 'hyprctl reload')
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9
check "a reload Tracery needs is held while Hyprland's auto-reload is off" "$(( $(calls 'hyprctl reload') - r )),$(st .state)" "0,waiting"
settle 1.8
check "...held that long (two minutes; 1.5 s here), it's said once" "$(grep -c 'Tracery is waiting for Hyprland to reload' "$dir/calls.txt")" "1"
# Held, then a reload applies it before the notice is due: nothing said.
echo 'error: tracery: reload needed' > "$dir/reply-eval"; : > "$dir/autoreload-off"; w0=$(grep -c 'Tracery is waiting for Hyprland to reload' "$dir/calls.txt")
printf '{"motion": {"moves": "omarchy", "open": "fade"}}\n' > "$cfg"; settle 0.9
rm -f "$dir/autoreload-off" "$dir/reply-eval"; tt reloaded >/dev/null; settle 1.8
check "...held, then applied at a reload before the notice was due: nothing said" "$(( $(grep -c 'Tracery is waiting for Hyprland to reload' "$dir/calls.txt") - w0 )),$(st .state)" "0,applied"
rm -f "$dir/autoreload-off" "$dir/reply-eval"
tt reloaded >/dev/null; settle 0.4
check "...and the look is applied at Hyprland's next reload" "$(st .state)" "applied"

# The loop flag doesn't go stale (R1-L2): a reload, a follow-up apply that
# can't reach Hyprland, then a smaller look still reloads.
printf '{"motion": {"moves": "spring", "open": "slide"}}\n' > "$cfg"; settle 0.9; tt reloaded >/dev/null; settle 0.4
echo 'error: tracery: reload needed' > "$dir/reply-eval"
printf '{"motion": {"moves": "spring", "open": "fade"}}\n' > "$cfg"; settle 0.9
echo "Couldn't connect to the socket" > "$dir/reply-eval"; tt reloaded >/dev/null; settle 0.4
echo 'error: tracery: reload needed' > "$dir/reply-eval"; r=$(calls 'hyprctl reload')
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9
check "a later smaller look still reloads" "$(( $(calls 'hyprctl reload') - r )),$(grep -c 'still had' "$dir/calls.txt")" "1,1"
rm -f "$dir/reply-eval"; tt reloaded >/dev/null; settle 0.4

# A reload that fails is said, and the state shows it (R1-M3).
: > "$dir/reload-fails"; echo 'error: tracery: reload needed' > "$dir/reply-eval"
printf '{"motion": {"moves": "omarchy"}}\n' > "$cfg"; settle 0.9
check "a reload that fails: said, and the state shows it" "$(grep -c "couldn't take part of your look off" "$dir/calls.txt"),$(st .state)" "1,error"
rm -f "$dir/reload-fails" "$dir/reply-eval"; tt reloaded >/dev/null; settle 0.4

# An unreadable file (mode 000) isn't taken for a missing one (R1-T8).
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9
chmod 000 "$cfg"; XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" call tracery apply >/dev/null 2>&1; settle 0.4
check "an unreadable file: the look stays, and it says so" "$(st .moves),$(st '.problem | test("couldn.t be read")')" "spring,true"
chmod 644 "$cfg"; XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" call tracery apply >/dev/null 2>&1; settle 0.6

# A typo keeps the last good value: no change to the look (R1-M1).
n=$(evals)
printf '{"motion": {"moves": "sprung"}}\n' > "$cfg"; settle 0.9
check "a typo keeps the last good value, and the look is sent unchanged" "$(st .moves),$(last_eval | grep -c 'leaf = "windowsMove"'),$(st '.problem | test("keeping")')" "spring,1,true"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9

# Looks: worn through the command, cycled, undone once; the apps stay.
ipc() { XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" call tracery "$@" 2>/dev/null; }
printf '{"motion": {"open": "grow"}, "apps": [{"class": "mpv", "dim": false}], "_mine": 1}\n' > "$cfg"; settle 0.9
check "a look is worn (over settings of one's own: those are kept as a profile, and that's said)" "$(ipc look lively)" 'saved (your own settings are kept as the profile "Before the last look")'
settle 0.4
check "...the kept profile holds them" "$(file '.profiles[0].name'),$(file '.profiles[0].motion.open')" '"Before the last look","grow"'
check "...its settings replace motion and decoration; the apps and unknown keys stay" \
  "$(file .look),$(file .motion.open),$(file .tiled.glow.enabled),$(file '.apps[0].class'),$(file ._mine)" '"lively","springpop",true,"mpv",1'
check "...and it's applied" "$(last_eval | grep -c 'popin 87%'),$(last_eval | grep -c 'leaf = "glowangle"')" "1,1"
check "the next look after lively is calm" "$(ipc nextLook),$(file .look)" 'saved,"calm"'
check "undo goes back to before the last look (lively)" "$(ipc undo),$(file .look),$(file .motion.open)" 'saved,"lively","springpop"'
check "...once" "$(ipc undo)" "nothing to undo"
check "an unknown look is refused" "$(ipc look sparkly | cut -c1-9)" "not saved"
check "the looks are listed" "$(ipc looks | jq -r '[.[].id] | join(",")')" "omarchy,spring,glide,lively,calm"

# Profiles (C4) through the command line.
pr() { file "[.profiles[] | select(.name == \"$1\")][0]$2"; }
ipc look omarchy >/dev/null; settle 0.4
check "saveProfile saves the settings in use" "$(ipc saveProfile Evening),$(pr Evening .name),$(file .profile)" 'saved,"Evening","Evening"'
check "profiles lists them (the one kept when the first look was worn, then this)" "$(ipc profiles)" '["Before the last look","Evening"]'
check "a bad name is refused" "$(ipc saveProfile ' x' | cut -c1-9)" "not saved"
text=$(ipc profileText Evening)
check "profileText gives it as text marked as Tracery's" "$(printf '%s' "$text" | jq -r '."tracery-profile",.name' | tr '\n' ,)" "1,Evening,"
check "importText adds it back under a free name" "$(ipc importText "$text")" "imported as Evening 2"
check "...and refuses text that isn't a profile" "$(ipc importText '{"name": "x"}' | cut -c1-9),$(file '.profiles | length')" "not saved,3"
check "profile wears one" "$(ipc profile 'Evening 2'),$(file .profile)" 'saved,"Evening 2"'
check "deleteProfile deletes one" "$(ipc deleteProfile Evening),$(ipc profiles)" 'saved,["Before the last look","Evening 2"]'
ipc deleteProfile 'Evening 2' >/dev/null; ipc deleteProfile 'Before the last look' >/dev/null
# Wearing a look over one's own settings keeps them first, and says so.
ipc set motion.open '"fade"' >/dev/null
check "a look over one's own settings: kept as a profile, and the command says so" \
  "$(ipc look calm),$(file '.profiles[0].name'),$(file '.profiles[0].motion.open')" 'saved (your own settings are kept as the profile "Before the last look"),"Before the last look","fade"'
ipc deleteProfile 'Before the last look' >/dev/null; settle 0.4

# Try it (C3): the focused window, maximized and back, by address; never a
# fullscreen window; an address that isn't hex never reaches the Lua.
ipc set motion.moves '"spring"' >/dev/null; ipc set motion.duration 0.4 >/dev/null; settle 0.6
echo '{"address": "0x55d0e8c1a2b0", "fullscreen": 0}' > "$dir/active-window"; rm -f "$dir/dispatches.txt"
check "tryMotion" "$(ipc tryMotion)" "trying"
check "...held as long as the spring takes to settle (0.4 s: 0.79 s), not a fixed time" "$(st '.tryHold * 100 | round')" "79"
settle 2.4
check "...the focused window is maximized and put back, by its address (set, then unset)" \
  "$(sed -n 's/.*action = "\([a-z]*\)", window = "address:0x55d0e8c1a2b0".*/\1/p' "$dir/dispatches.txt" 2>/dev/null | tr '\n' ,)" "set,unset,"
# Cut short by a teardown (a plugin reload) while maximized: put back.
rm -f "$dir/dispatches.txt"; ipc tryMotion >/dev/null; settle 1.0
tt service false >/dev/null; settle 0.6
check "...a try cut short by Tracery going off still puts the window back" \
  "$(sed -n 's/.*action = "\([a-z]*\)".*/\1/p' "$dir/dispatches.txt" 2>/dev/null | tr '\n' ,)" "set,unset,"
tt service true >/dev/null; settle 1.2
echo '{"address": "0x55d0e8c1a2b0", "fullscreen": 2}' > "$dir/active-window"; rm -f "$dir/dispatches.txt"
ipc tryMotion >/dev/null; settle 1.2
check "...never a fullscreen window" "$(cat "$dir/dispatches.txt" 2>/dev/null | wc -l),$(grep -c 'full screen' "$dir/calls.txt")" "0,1"
echo '{"address": "0x55d0\" }) hl.exec_cmd(\"x\") --", "fullscreen": 0}' > "$dir/active-window"
ipc tryMotion >/dev/null; settle 1.2
check "...an address that isn't hex: nothing sent" "$(cat "$dir/dispatches.txt" 2>/dev/null | wc -l)" "0"
rm -f "$dir/active-window"; n=$(grep -c 'Focus a window first' "$dir/calls.txt")
ipc tryMotion >/dev/null; settle 1.2
check "...no focused window: nothing sent, and said" "$(cat "$dir/dispatches.txt" 2>/dev/null | wc -l),$(( $(grep -c 'Focus a window first' "$dir/calls.txt") - n ))" "0,1"

# Saves in one tick keep every change (R5-M1).
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9
check "eight saves in one tick: each said saved, all kept" \
  "$(tt manySaves),$(file '[.motion.duration,.tiled.glow.range,.motion.bounce,.tiled.glow.power,.floating.shadow.range,.tiled.glow.opacity,.floating.shadow.power,.floating.shadow.opacity]')" \
  "saved,[0.47,23,0.31,4,41,0.33,1,0.66]"
# A window Sash maximized isn't tried: moving it would un-maximize it (R5-M2).
echo '{"address": "0x5a5", "fullscreen": 0, "floating": true, "at": [0, 0], "tags": ["omarchy-floating-workspace", "sash-maximized*"]}' > "$dir/active-window"; rm -f "$dir/dispatches.txt"
ipc tryMotion >/dev/null; settle 1.2
check "a window Sash maximized: not moved, and said" "$(cat "$dir/dispatches.txt" 2>/dev/null | wc -l),$(grep -c 'The focused window is maximized' "$dir/calls.txt")" "0,1"
rm -f "$dir/active-window"

# The shadow after a window opens or floats (R3-G8, R4-L2): compared with
# what the chunk recorded setting, all of it, the colour too.
printf '{"floating": {"shadow": {"enabled": true, "range": 16, "power": 3, "colors": ["red"], "opacity": 0.5}}}\n' > "$cfg"; settle 0.9
echo "16 3 80ff0000" > "$dir/run/tracery/shadow"
echo '16|3|35000000 0deg' > "$dir/shadow-live"; n=$(evals)
tt event openwindow >/dev/null; settle 0.9
check "a window opened and Omarchy replaced only the shadow's colour: applied again" "$(( $(evals) - n ))" "1"
echo '16|3|80ff0000 0deg' > "$dir/shadow-live"; n=$(evals)
tt event changefloatingmode >/dev/null; settle 0.9
check "...the shadow as Tracery set it: nothing sent" "$(( $(evals) - n ))" "0"
rm -f "$dir/run/tracery/shadow"; echo '16|3|35000000 0deg' > "$dir/shadow-live"; n=$(evals)
tt event openwindow >/dev/null; settle 0.9
check "...no record (the shadow step stood down or is missing): nothing sent" "$(( $(evals) - n ))" "0"
rm -f "$dir/shadow-live"
# No shadow styled: no shadow check at all when a window opens (the cost
# is only for those who style it).
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9; b0=$(calls 'hyprctl --batch')
tt event openwindow >/dev/null; settle 0.6
check "no shadow styled: a window opening costs no shadow check" "$(( $(calls 'hyprctl --batch') - b0 ))" "0"
# A window Hyprland maximized (fullscreen 1): not tried, called maximized.
echo '{"address": "0x1a", "fullscreen": 1, "floating": false}' > "$dir/active-window"; rm -f "$dir/dispatches.txt"; m0=$(grep -c 'The focused window is maximized' "$dir/calls.txt")
ipc tryMotion >/dev/null; settle 1.2
check "a maximized window (Hyprland's own): not tried, and called maximized" "$(cat "$dir/dispatches.txt" 2>/dev/null | wc -l),$(( $(grep -c 'The focused window is maximized' "$dir/calls.txt") - m0 ))" "0,1"
# A floating window near the left edge steps right, not off the screen.
echo '{"address": "0x1b", "fullscreen": 0, "floating": true, "at": [40, 100]}' > "$dir/active-window"; rm -f "$dir/dispatches.txt"
ipc tryMotion >/dev/null; settle 2.6
check "a floating window near the left edge: moved right and back" "$(sed -n 's/.*move({ x = \(-*[0-9]*\),.*/\1/p' "$dir/dispatches.txt" | tr '\n' ,)" "80,-80,"
# Try it when Hyprland misbehaves (R4-L4).
echo '{"address": "0xbeef", "fullscreen": 0}' > "$dir/active-window"; rm -f "$dir/dispatches.txt"; : > "$dir/dispatch-set-hang"
ipc tryMotion >/dev/null; settle 4.6; rm -f "$dir/dispatch-set-hang"
check "a set that got no answer (it may have landed) is undone" "$(sed -n 's/.*action = "\([a-z]*\)".*/\1/p' "$dir/dispatches.txt" | tr '\n' ,)" "set,unset,"
rm -f "$dir/dispatches.txt"; : > "$dir/dispatch-unset-fails"
ipc tryMotion >/dev/null; settle 2.6; rm -f "$dir/dispatch-unset-fails"
check "a put-back Hyprland refused is said, not passed off as tried" "$(grep -c 'may still be maximized' "$dir/calls.txt")" "1"
# A floating window (Sash would take a maximize over): moved 80 px and back,
# relative, away from the nearer edge (R4-F4).
echo '{"address": "0xf10a7", "fullscreen": 0, "floating": true, "at": [900, 100]}' > "$dir/active-window"; rm -f "$dir/dispatches.txt"
ipc tryMotion >/dev/null; settle 2.6
check "a floating window: moved and moved back, never maximized" \
  "$(sed -n 's/.*move({ x = \(-*[0-9]*\), y = 0, relative = true, window = "address:0xf10a7".*/\1/p' "$dir/dispatches.txt" | tr '\n' ,),$(grep -c fullscreen "$dir/dispatches.txt")" "-80,80,,0"
rm -f "$dir/dispatches.txt"; tt tryHung 0xcafe >/dev/null; settle 0.5
check "a try that hangs: the watchdog puts its window back" "$(grep -c 'action = "unset", window = "address:0xcafe"' "$dir/dispatches.txt")" "1"
rm -f "$dir/active-window"

# A hyprctl that can't start (no "exited" from Quickshell): the watchdog
# counts it as a failed request, and the next request still goes (R3-L2).
tt sendUnstartable >/dev/null; settle 7.6
check "a hyprctl that couldn't start: counted as failed, not left as applied" "$(st .state),$(st .status | cut -c1-14)" "error,hyprctl failed"
n=$(evals); tt reloaded >/dev/null; settle 0.6
check "...and the next request still goes" "$(( $(evals) - n )),$(st .state)" "1,applied"

# A Hyprland without windowsMove (a rename): left out, and said once.
printf '[[{"name":"global"},{"name":"windows"},{"name":"workspaces"}],[]]\n' > "$dir/reply-animations"
printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"
tt service false >/dev/null; settle 0.4; tt service true >/dev/null; settle 1.2
check "a leaf Hyprland lacks is left out of the look" "$(last_eval | grep -c 'leaf = "windowsMove"'),$(last_eval | grep -c 'leaf = "workspaces"')" "0,1"
echo "applied 1, not in this Hyprland: anim:windowsMove" > "$dir/reply-status"
tt reloaded >/dev/null; settle 0.5; tt reloaded >/dev/null; settle 0.5
check "...and said once (read from the status file the chunk writes)" "$(grep -c "isn't in this Hyprland" "$dir/calls.txt"),$(st .status)" "1,applied 1, not in this Hyprland: anim:windowsMove"
rm -f "$dir/reply-status" "$dir/reply-animations"
tt service false >/dev/null; settle 0.4; tt service true >/dev/null; settle 1.2
check "a Hyprland with every leaf: windowsMove is back" "$(last_eval | grep -c 'leaf = "windowsMove"')" "1"

# The running marker, for the menu row's when: (C7).
marker="$dir/run/tracery/running"
check "the running marker is there while the service runs" "$([ -s "$marker" ] && echo yes)" "yes"

# The opt-in Omarchy menu row: added only on request, removed byte for byte.
menufile="$home/.config/omarchy/extensions/omarchy-menu.jsonc"
check "no menu file yet: state none" "$(ipc menu state)" "none"
check "menu add with no file (or folder) yet" "$(ipc menu add)" "added"
settle 0.5
check "...creates it, and Omarchy's reader sees the row" "$(node -e '
const fs=require("fs"),vm=require("vm"),c={};vm.runInNewContext(fs.readFileSync("/usr/share/omarchy/shell/plugins/menu/MenuModel.js","utf8"),c);
const r=c.readMenuJsonc(fs.readFileSync(process.argv[1],"utf8")); console.log(r.map(x=>x.id+":"+x.action).join(" "))' "$menufile")" "appearance.tracery:omarchy-shell tracery open"
check "...and state says ours" "$(ipc menu state)" "ours"
check "menu remove" "$(ipc menu remove)" "removed"
settle 0.4
printf '// mine\n{\n  "go.x": {"label": "X", "action": "true"},\n}\n' > "$menufile"; cp "$menufile" "$dir/menu-before"
ipc menu add >/dev/null; settle 0.4
check "added to a file with other rows: the file as it was is kept in Tracery's state folder" "$(cmp -s "$dir/menu-before" "$home/.local/state/tracery/backups/omarchy-menu.jsonc" && echo same),$(grep -c 'go.x' "$menufile"),$(ls "$home/.config/omarchy/extensions" | grep -c backup)" "same,1,0"
check "adding again changes nothing" "$(ipc menu add)" "already there"
ipc menu remove >/dev/null; settle 0.4
check "removed: the file is byte for byte what it was" "$(cmp -s "$dir/menu-before" "$menufile" && echo same)" "same"
printf '{\n  "appearance.tracery": {"label": "Not Tracery'"'"'s", "action": "true"}\n}\n' > "$menufile"
check "a row by that id Tracery didn't write is left alone" "$(ipc menu add | cut -c1-11),$(ipc menu remove | cut -c1-11),$(ipc menu state)" "not changed,not changed,theirs"
cp "$dir/menu-before" "$dir/menu-target"; rm "$menufile"; ln -s "$dir/menu-target" "$menufile"
ipc menu add >/dev/null; settle 0.4
check "a symlinked menu file stays a symlink; its target gets the row" "$([ -L "$menufile" ] && echo link),$(grep -c 'appearance.tracery' "$dir/menu-target")" "link,1"
rm "$menufile"; cp "$dir/menu-before" "$menufile"

# The startup line (PLAN D): the look file is kept current; after a reload
# the line loaded, the service sends nothing; the line itself is added and
# removed byte for byte.
printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"; settle 0.9
lookfile="$home/.local/state/tracery/look.lua"
sig=$(sed -n 's/^  local look = "\(.*\)"$/\1/p' "$lookfile" 2>/dev/null)
check "the look file is written for the startup line, with the look's fingerprint" "$([ -s "$lookfile" ] && echo yes),$(grep -c 'loaded_by = "line"' "$lookfile"),$([ -n "$sig" ] && echo sig)" "yes,1,sig"
n=$(evals); echo "line $sig $(date +%s)" > "$dir/run/tracery/loaded"
tt reloaded >/dev/null; settle 0.4
check "after a reload the line loaded the current look: nothing sent (no eval)" "$(( $(evals) - n )),$(st .state)" "0,applied"
tt reloaded >/dev/null; settle 0.4
check "...a second config-reloaded event straight after: still nothing sent" "$(( $(evals) - n ))" "0"
echo "line $sig $(( $(date +%s) - 8 ))" > "$dir/run/tracery/loaded"; n=$(evals)
tt reloaded >/dev/null; settle 0.4
check "...a note from an earlier load (8 s old): Tracery applies" "$(( $(evals) - n ))" "1"
# Each load's note is taken once: the same nonce later (a reload where the
# line didn't run) isn't (R5-L2).
echo "line $sig $(date +%s) n1" > "$dir/run/tracery/loaded"; n=$(evals)
tt reloaded >/dev/null; settle 0.4; tt reloaded >/dev/null; settle 0.3
check "...a load's note: stood aside, for its second event too" "$(( $(evals) - n ))" "0"
sleep 1.3; echo "line $sig $(date +%s) n1" > "$dir/run/tracery/loaded"; tt reloaded >/dev/null; settle 0.4
check "...the same note at a later reload (the line didn't run then): Tracery applies" "$(( $(evals) - n ))" "1"
echo "line $sig $(date +%s) n2" > "$dir/run/tracery/loaded"; n=$(evals); tt reloaded >/dev/null; settle 0.4
check "...a new load's note: stood aside again" "$(( $(evals) - n ))" "0"
echo "line 00000000-0 $(date +%s)" > "$dir/run/tracery/loaded"; n=$(evals)
tt reloaded >/dev/null; settle 0.4
check "...an older look from the line: Tracery applies the current one" "$(( $(evals) - n ))" "1"
rm -f "$dir/run/tracery/loaded"; n=$(evals); tt reloaded >/dev/null; settle 0.4
check "...no note from the line (it isn't there): applied as before" "$(( $(evals) - n ))" "1"
mkdir -p "$home/.config/hypr"; cp /usr/share/omarchy/config/hypr/looknfeel.lua "$home/.config/hypr/looknfeel.lua"; cp "$home/.config/hypr/looknfeel.lua" "$dir/lnf-before"
check "line add: the block goes at the end of looknfeel.lua, with a backup" "$(ipc line add),$(sleep 0.4; tail -1 "$home/.config/hypr/looknfeel.lua"),$(cmp -s "$dir/lnf-before" "$home/.local/state/tracery/backups/looknfeel.lua" && echo backup),$(ls "$home/.config/hypr" | grep -c backup)" "added,-- <<< tracery <<<,backup,0"
check "...line state says ours; adding again changes nothing" "$(ipc line state),$(ipc line add)" "ours,already there"
# With the line in place, a reload it didn't load (Hyprland refused the
# config, or it failed before the line): with config errors listed, nothing
# is sent, which would empty that list (R6-M2); with none, applied.
rm -f "$dir/run/tracery/loaded"; echo '["hyprland.lua:3: unexpected symbol near ("]' > "$dir/config-errors"; n=$(evals)
tt reloaded >/dev/null; settle 0.6
check "with the line, a reload it didn't load and config errors listed: nothing sent, waiting, said" \
  "$(( $(evals) - n )),$(st .state),$(st '.status | test("config has errors")')" "0,waiting,true"
rm -f "$dir/config-errors"; tt reloaded >/dev/null; settle 0.6
check "...the errors gone at the next reload: applied" "$(( $(evals) - n )),$(st .state)" "1,applied"
# A look file that can't be written, with the line in place: said once
# (the line may load an older look: R6-L2).
chmod 555 "$home/.local/state/tracery"
printf '{"motion": {"moves": "spring", "workspaces": "fade"}}\n' > "$cfg"; settle 0.9
printf '{"motion": {"moves": "spring", "workspaces": "slidefade"}}\n' > "$cfg"; settle 0.9
check "with the line, a look file that can't be written: said, once" "$(grep -c "couldn't write its look file" "$dir/calls.txt")" "1"
chmod 755 "$home/.local/state/tracery"
printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"; settle 0.9
echo "line $sig $(date +%s)" > "$dir/run/tracery/loaded"
check "line remove: looknfeel.lua is byte for byte what it was" "$(ipc line remove),$(sleep 0.4; cmp -s "$dir/lnf-before" "$home/.config/hypr/looknfeel.lua" && echo same)" "removed,same"
check "...and the line's last note goes with it (the next reload doesn't read it as fresh: R4-L1)" "$(cat "$dir/run/tracery/loaded")" ""
# A state folder that can't be made (a file in its place): a reload that
# takes something off is still sent, once, and the shell doesn't spin on
# mkdir (R6-M1).
tt service false >/dev/null; settle 1.2
mv "$home/.local/state/tracery" "$dir/state-saved"; : > "$home/.local/state/tracery"
tt service true >/dev/null; settle 1.2
echo 'error: tracery: reload needed' > "$dir/reply-eval"; r=$(calls 'hyprctl reload')
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 1.5
check "a state folder that can't be made: the reload that takes something off is still sent, once" "$(( $(calls 'hyprctl reload') - r ))" "1"
rm -f "$dir/reply-eval" "$home/.local/state/tracery"; mv "$dir/state-saved" "$home/.local/state/tracery"
tt reloaded >/dev/null; settle 0.6
# A smaller look refused right after the reload that took the bigger one
# off: the bigger one (just reduced) doesn't stand in for it; Omarchy's does.
printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"; settle 0.9
echo 'error: tracery: reload needed' > "$dir/reply-eval"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9
o0=$(grep -c "Omarchy's look is shown meanwhile" "$dir/calls.txt"); l0=$(grep -c "The last look that worked is shown meanwhile" "$dir/calls.txt")
echo 'error: hl.animation: a style refused for this test' > "$dir/reply-eval"; tt reloaded >/dev/null; settle 0.6
check "a smaller look refused after the reload that took the bigger one off: Omarchy's look stands in, not the bigger one" \
  "$(( $(grep -c "Omarchy's look is shown meanwhile" "$dir/calls.txt") - o0 )),$(( $(grep -c "The last look that worked is shown meanwhile" "$dir/calls.txt") - l0 ))" "1,0"
rm -f "$dir/reply-eval"; tt reloaded >/dev/null; settle 0.6

# Round 2 regressions (docs/PLAN.md, R2).
# A refused look never reaches the startup line's file (R2-F1).
printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"; settle 0.9
cp "$lookfile" "$dir/look-good"
echo 'error: hl.animation: no such animation leaf "x"' > "$dir/reply-eval"
printf '{"motion": {"moves": "spring", "workspaces": "fade"}}\n' > "$cfg"; settle 0.9
rm -f "$dir/reply-eval"
check "a look Hyprland refused isn't written for the line: look.lua is still the last good look" "$(cmp -s "$dir/look-good" "$lookfile" && echo same)" "same"
tt reloaded >/dev/null; settle 0.4
# No answer about auto-reload counts as held (R2-F7).
: > "$dir/getoption-fails"; echo 'error: tracery: reload needed' > "$dir/reply-eval"; r=$(calls 'hyprctl reload')
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9
check "no answer about Hyprland's auto-reload: the reload is held, not sent" "$(( $(calls 'hyprctl reload') - r )),$(st .state)" "0,waiting"
rm -f "$dir/getoption-fails" "$dir/reply-eval"; tt reloaded >/dev/null; settle 0.4
# An unreadable looknfeel.lua is never written (R2 reviewer's survivor).
cp "$home/.config/hypr/looknfeel.lua" "$dir/lnf-before"; chmod 000 "$home/.config/hypr/looknfeel.lua"
chmod 000 "$menufile" 2>/dev/null
check "an unreadable menu file: menu add refused" "$(ipc menu add | cut -c1-11),$(ipc menu state)" "not changed,unreadable"
chmod 644 "$menufile"
check "an unreadable looknfeel.lua: line add refused, the file untouched" "$(ipc line add | cut -c1-11),$(chmod 644 "$home/.config/hypr/looknfeel.lua"; cmp -s "$dir/lnf-before" "$home/.config/hypr/looknfeel.lua" && echo same)" "not changed,same"

# Turned off: reload only if Hyprland has Tracery's look.
rm -f "$dir/hypr-keys"; r=$(calls 'hyprctl reload')
tt service false >/dev/null; settle 0.8
check "turned off with nothing of Tracery's in Hyprland: no reload" "$(( $(calls 'hyprctl reload') - r ))" "0"
tt service true >/dev/null; settle 1
echo 0 > "$dir/hypr-keys"; r=$(calls 'hyprctl reload')
tt service false >/dev/null; settle 0.8
check "turned off with an empty look in Hyprland (nothing set): no reload (R1-L3)" "$(( $(calls 'hyprctl reload') - r ))" "0"
tt service true >/dev/null; settle 1
echo "applied 0, stood down: anim:windowsMove" > "$dir/run/tracery/status"; q=$(calls 'hyprctl repl')
tt service false >/dev/null; settle 0.8
check "turned off when the status file says nothing is applied: no repl at all (R2 fit F6)" "$(( $(calls 'hyprctl repl') - q ))" "0"
tt service true >/dev/null; settle 1
echo "applied 4" > "$dir/run/tracery/status"; q=$(calls 'hyprctl repl')
tt service false >/dev/null; settle 0.8
check "...and when it says a look is applied, the repl asks Hyprland" "$(( $(calls 'hyprctl repl') - q ))" "1"
tt service true >/dev/null; settle 1
echo 4 > "$dir/hypr-keys"; mkdir -p "$dir/guard"; : > "$dir/guard/none"; r=$(calls 'hyprctl reload')
tt service false >/dev/null; settle 0.8
check "turned off during an Omarchy update (the reload guard's state file): no reload (R1-H1)" "$(( $(calls 'hyprctl reload') - r ))" "0"
check "...nothing said yet: a new copy gets longer to take over while reloads are held (R5-L5)" "$(grep -c "Hyprland's reloads are held" "$dir/calls.txt")" "0"
settle 1.2
check "...and when none comes, that's said: the look stays until the next reload (R3-L4)" "$(grep -c "Hyprland's reloads are held" "$dir/calls.txt")" "1"
# The same, but a new copy (a shell restarted by the update) takes over
# during that longer wait: it keeps the look, so nothing is said.
tt service true >/dev/null; settle 1
tt service false >/dev/null; settle 0.8
echo "new-copy-token $$" > "$marker"; settle 1.2
check "...a new copy taking over during the longer wait: nothing said" "$(grep -c "Hyprland's reloads are held" "$dir/calls.txt")" "1"
rm -f "$marker" "$dir/guard/none"; tt service true >/dev/null; settle 1
: > "$dir/autoreload-off"; r=$(calls 'hyprctl reload')
tt service false >/dev/null; settle 0.8
check "turned off with Hyprland's auto-reload off (left off after an update replaced Hyprland): no reload" "$(( $(calls 'hyprctl reload') - r ))" "0"
rm -f "$dir/autoreload-off"; tt service true >/dev/null; settle 1
: > "$dir/repl-silent"; echo 4 > "$dir/hypr-keys"; r=$(calls 'hyprctl reload')
tt service false >/dev/null; settle 0.8
check "turned off while Hyprland doesn't answer: no reload, and said (R3-L4)" "$(( $(calls 'hyprctl reload') - r )),$(grep -c "Hyprland didn't answer. The look goes" "$dir/calls.txt")" "0,1"
rm -f "$dir/repl-silent"; tt service true >/dev/null; settle 1
r=$(calls 'hyprctl reload')
read -r t p < "$marker"; cat "/proc/$p/comm" > "$dir/marker-seen" 2>/dev/null
echo 4 > "$dir/hypr-keys"
tt service false >/dev/null; settle 0.8
check "turned off with Tracery's look in Hyprland: a reload gives Omarchy's back" "$(( $(calls 'hyprctl reload') - r ))" "1"
check "...the marker held the token and the shell's own pid, and it's gone" "$(cat "$dir/marker-seen" 2>/dev/null),$([ -e "$marker" ] && echo there || echo gone)" "qs,gone"
check "...and the running marker is gone" "$([ -e "$marker" ] && echo there || echo gone)" "gone"
echo "someone-else" > "$marker"
tt service true >/dev/null; settle 0.6
check "a new instance writes its own marker" "$([ "$(cat "$marker")" != someone-else ] && echo mine)" "mine"
token=$(cat "$marker"); echo "a-newer-instance 1" > "$marker"
echo 4 > "$dir/hypr-keys"; r=$(calls 'hyprctl reload')
tt service false >/dev/null; settle 0.6
check "an instance never removes a marker that isn't its own (a shell restart's race)" "$(cat "$marker")" "a-newer-instance 1"
check "...and a new Tracery taking over keeps the look: no reload, no flash (R2-G2)" "$(( $(calls 'hyprctl reload') - r ))" "0"
rm -f "$dir/hypr-keys"
rm -f "$dir/reply-repl"

# Turned off while Hyprland refuses reloads (its config has a syntax
# error): the look stays, and that's said (R2-F6).
tt service true >/dev/null; settle 1; echo 4 > "$dir/hypr-keys"; : > "$dir/reload-refused"
echo '["hyprland.lua:3: syntax error"]' > "$dir/config-errors"; q=$(calls 'hyprctl repl')
tt service false >/dev/null; settle 1.2
check "turned off but Hyprland refused the reload: said (read from configerrors)" "$(grep -c "Hyprland's config has errors" "$dir/calls.txt")" "1"
check "...and no repl after the reload, which would empty that list (R5-L1)" "$(( $(calls 'hyprctl repl') - q ))" "1"
rm -f "$dir/reload-refused" "$dir/hypr-keys" "$dir/config-errors"

# Started on a broken file: nothing new applied at all.
printf '{nope\n' > "$cfg"; n=$(evals)
tt service true >/dev/null; settle 1.2
check "started on a broken file: nothing is applied" "$(st .hasSettings),$(( $(evals) - n ))" "false,0"
check "...and the line's file holds no look (not an earlier session's: R4-L3)" "$(grep -c 'local steps = {' "$home/.local/state/tracery/look.lua"),$(grep -c '{ key = "' "$home/.local/state/tracery/look.lua")" "1,0"
tt reloaded >/dev/null; settle 0.4
check "...not even after a config reload" "$(( $(evals) - n ))" "0"
p0=$(calls 'omarchy-shell shell putBarWidget')
shown=$(tt iconShow | cut -c1-9); settle 0.4   # the put-back is a detached command: let it run
check "icon show while the file is broken: refused, and the widget isn't put back" "$shown,$(( $(calls 'omarchy-shell shell putBarWidget') - p0 ))" "not saved,0"

check "the command's status is JSON" "$(XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" call tracery status 2>/dev/null | jq -r .version)" "0.1.0"

if grep -E "ReferenceError|TypeError|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load" "$dir/log.txt" >/dev/null; then
  echo "not ok - QML errors in the log:"; grep -E "ReferenceError|TypeError|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load" "$dir/log.txt" | head -20 | sed 's/^/    /'; fail=1
else
  echo "ok - no QML errors in the log"
fi
[ $fail = 0 ] || { echo "--- log"; tail -60 "$dir/log.txt"; echo "--- calls"; tail -30 "$dir/calls.txt"; }
exit $fail
