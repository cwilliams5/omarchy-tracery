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
# (On exit: the service's teardown is detached and uses this folder's
# stand-ins; the folder goes only once it has ended.)
# (Some checks leave a folder read-only for a moment: made writable first,
# so a run stopped at its first failure still leaves nothing behind.)
trap '[ -n "$qs_pid" ] && kill $qs_pid 2>/dev/null; for _ in $(seq 40); do pgrep -f "$dir/run" >/dev/null || break; sleep 0.1; done; chmod -R u+rwx "$dir" 2>/dev/null; rm -rf "$dir"; sealed_bus_stop' EXIT
# Sealed off the real session (tests/sealed.sh; omarchy-plugin skill,
# testing.md, "Sealing a test"): a private D-Bus that starts nothing,
# stopped by its PID; the test's Quickshell gets it, no display, no platform
# theme (a gtk3 one starts GTK, which would find a display), and a scratch
# home and runtime folder; a check below proves it.
# shellcheck disable=SC1091
source "$repo/tests/sealed.sh"
sealed_bus_start "$repo/tests/nested-bus.conf" || exit 1

# The repo (code only).
mkdir -p "$dir/repo"
(cd "$repo" && tar --exclude=.git --exclude=branding --exclude=docs --exclude=tests -cf - .) | (cd "$dir/repo" && tar -xf -)

home="$dir/home"
mkdir -p "$dir/cfg" "$home/.config/omarchy" "$home/.local/state" "$home/xdg-state" "$home/.cache" "$home/.local/share" "$dir/bin" "$dir/run"
chmod 700 "$dir/run"
[ -e "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/current" ] && ln -s "$(readlink -f "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/current")" "$home/.config/omarchy/current"
ln -s /usr/share/omarchy/shell/Commons "$dir/cfg/Commons"
ln -s /usr/share/omarchy/shell/Ui "$dir/cfg/Ui"

# Every command Tracery runs, logged instead of run. The stand-in hyprctl
# acts as Hyprland would from a little state the test sets:
#   reply-eval      what eval answers (default "ok"); an ok eval writes the
#                   record the real chunk writes ($dir/run/tracery/state,
#                   renamed into place as the chunk does it),
#                   its status from reply-status if there, its count of
#                   reload events carried from the record before it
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
#   configerrors-fails  configerrors fails (exit 1, nothing printed)
#   slow-errors     configerrors answers 1.5 s late, once
# Omarchy's Style reads `hyprctl -j getoption` too, which is allowed.
cat > "$dir/bin/hyprctl" <<EOF
#!/bin/sh
case "\$1" in
  --batch)
    # The shadow check: three getoption answers, apart by blank lines, as
    # Hyprland's batch prints them (from shadow-live).
    echo "hyprctl --batch \$2" >> "$dir/calls.txt"
    [ -e "$dir/slow-batch" ] && { rm -f "$dir/slow-batch"; sleep 1; }
    [ -e "$dir/shadow-live" ] || exit 0
    IFS='|' read -r sr sp sc < "$dir/shadow-live"
    printf '{"option": "decoration:shadow:range", "int": %s, "set": true }\n\n\n{"option": "decoration:shadow:render_power", "int": %s, "set": true }\n\n\n{"option": "decoration:shadow:color", "gradient": "%s", "set": true }\n' "\$sr" "\$sp" "\$sc"
    [ -e "$dir/batch-fail" ] && exit 1
    exit 0 ;;
  -j)
    if [ "\$2" = configerrors ]; then echo "hyprctl configerrors" >> "$dir/calls.txt"; [ -e "$dir/configerrors-fails" ] && { echo '[""]'; exit 1; }; [ -e "$dir/slow-errors" ] && { rm -f "$dir/slow-errors"; sleep 1.5; }; cat "$dir/config-errors" 2>/dev/null || echo '[""]'; exit 0; fi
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
    # Tracery sends a dofile of its look file, never the look itself: the
    # argument as given, then the file's text as the code Hyprland runs.
    printf '%s\0' "\$2" >> "$dir/argv.bin"
    case "\$2" in 'return dofile("'*'")') set -- eval "\$(cat "$dir/run/tracery/apply.lua" 2>/dev/null)" ;; esac
    printf '%s\0' "\$2" >> "$dir/evals.bin"; echo "hyprctl eval" >> "$dir/calls.txt"
    [ -e "$dir/hang" ] && sleep 30
    [ -e "$dir/slow" ] && sleep 1
    reply=\$(cat "$dir/reply-eval" 2>/dev/null || echo ok)
    # The record, as the real chunk writes it: "plugin <sig> <keys> <events>
    # <time> ok" (the look's fingerprint from the chunk; the count carried:
    # an eval keeps it), then "applied <steps>".
    if [ "\$reply" = ok ]; then
      mkdir -p "$dir/run/tracery"
      ev=; [ -f "$dir/run/tracery/state" ] && ev=\$(sed -n '1s/^[a-z]* [^ ]* [0-9]* \([0-9]*\) .*/\1/p' "$dir/run/tracery/state" 2>/dev/null)
      if [ -e "$dir/reply-status" ]; then st=\$(cat "$dir/reply-status"); else st="applied \$(printf '%s' "\$2" | grep -o '{ key = "' | wc -l)"; fi
      keys=\$(printf '%s' "\$st" | sed -n 's/^applied \([0-9]*\).*/\1/p')
      sg=\$(printf '%s' "\$2" | sed -n 's/^  local look = "\(.*\)"\$/\1/p' | head -1)
      printf 'plugin %s %s %s %s ok\n%s\n' "\${sg:--}" "\${keys:-0}" "\${ev:-0}" "\$(date +%s)" "\$st" > "$dir/run/tracery/state.tmp" && mv -fT "$dir/run/tracery/state.tmp" "$dir/run/tracery/state"
    fi
    # (As hyprctl does: Hyprland's error reply exits 7.)
    echo "\$reply"; [ -s "$dir/eval-exit" ] && exit "\$(cat "$dir/eval-exit")"; case "\$reply" in error:*) exit 7 ;; esac ;;
  repl)
    echo "hyprctl repl \$2" >> "$dir/calls.txt"
    case "\$2" in
      *"#tracery.keys > 0"*) [ -e "$dir/repl-silent" ] && exit 1; if [ -e "$dir/hypr-keys" ] && [ "\$(cat "$dir/hypr-keys")" -gt 0 ]; then echo true; else echo false; fi ;;
      *) echo "" ;;
    esac ;;
  reload)
    echo "hyprctl reload" >> "$dir/calls.txt"
    # What the startup line would load at this reload.
    cp "$dir/run/tracery/look.lua" "$dir/look-at-reload" 2>/dev/null
    [ -e "$dir/reload-fails" ] && { echo "error: couldn't"; exit 7; }
    [ -e "$dir/reload-refused" ] || rm -f "$dir/hypr-keys"
    echo ok ;;
  animations) echo "hyprctl animations" >> "$dir/calls.txt"; cat "$dir/reply-animations" 2>/dev/null || cat "$dir/leaves-all.json"; [ ! -e "$dir/animations-fail" ] || exit 1 ;;
  *) echo "hyprctl \$*" >> "$dir/calls.txt"; echo ok ;;
esac
EOF
for c in omarchy-notification-send notify-send omarchy-shell; do
  printf '#!/bin/sh\necho "%s $*" >> "%s/calls.txt"\n' "$c" "$dir" > "$dir/bin/$c"
done
# notify-send fails once with notify-fails (a stalled notification server).
printf '#!/bin/sh\necho "notify-send $*" >> "%s/calls.txt"\n[ -e "%s/notify-fails" ] && { rm -f "%s/notify-fails"; exit 1; }\nexit 0\n' "$dir" "$dir" "$dir" > "$dir/bin/notify-send"
# mv, the real one, except:
# - mv --help with mv-oldhelp: an mv without --exchange; with help-meddle
#   (holding a path), a save lands in that file first (before the check);
# - an exchange (mv ... --exchange -- NEW LIVE): logged; with mv-meddle, a
#   save lands in LIVE just before it (another program saving
#   looknfeel.lua at that moment; with mv-meddle-json, tracery.json, a
#   valid one, written in place); with mv-noexchange, it fails, as on a
#   filesystem without it; the exchange after a meddled one (the swap-back)
#   fails with mv-fail-second, or meets a second save with mv-meddle2; with
#   mv-kill, the script is stopped right after the exchange (as timeout's
#   TERM would); with help-repoint ("LINK TARGET"), that link is re-pointed
#   there first (another file, mid-save); with help-meddle-json (holding a path), a valid tracery.json
#   save lands there before the check; with mv-after (holding a file), that
#   file's text is written over LIVE right after a clean exchange (an editor
#   saving its old buffer); with mv-hang, the script waits past the writer's
#   deadline right after the exchange (timeout stops the whole group);
#   with mv-slow, the exchange waits 3 s first (a slow save, within the
#   writer's deadline).
cat > "$dir/bin/mv" <<EOF
#!/bin/sh
if [ "\$1" = --help ]; then
  if [ -s "$dir/help-meddle" ]; then printf -- '-- saved before\n' >> "\$(cat "$dir/help-meddle")"; rm -f "$dir/help-meddle"; fi
  if [ -s "$dir/help-repoint" ]; then read -r l t < "$dir/help-repoint"; rm -f "$dir/help-repoint"; ln -sfn "\$t" "\$l"; fi
  if [ -s "$dir/help-meddle-json" ]; then printf '{"motion": {"moves": "spring"}, "_saved": "before"}\n' > "\$(cat "$dir/help-meddle-json")"; rm -f "$dir/help-meddle-json"; fi
  [ -e "$dir/mv-oldhelp" ] && { echo "Usage: mv [OPTION]... SOURCE DEST"; exit 0; }
fi
case " \$* " in *" --exchange "*)
  for a; do live=\$a; done
  echo "mv --exchange" >> "$dir/calls.txt"
  [ -e "$dir/mv-noexchange" ] && exit 1
  if [ -e "$dir/mv-slow" ]; then rm -f "$dir/mv-slow"; sleep 3; fi
  if [ -e "$dir/mv-second" ]; then
    rm -f "$dir/mv-second"
    [ -e "$dir/mv-fail-second" ] && { rm -f "$dir/mv-fail-second"; exit 1; }
    [ -e "$dir/mv-meddle2" ] && { rm -f "$dir/mv-meddle2"; printf -- '-- second save\n' >> "\$live"; }
  elif [ -e "$dir/mv-meddle" ]; then rm -f "$dir/mv-meddle"; printf -- '-- saved meanwhile\n' >> "\$live"; : > "$dir/mv-second"
  elif [ -e "$dir/mv-meddle-json" ]; then rm -f "$dir/mv-meddle-json"; printf '{"motion": {"moves": "spring"}, "_saved": "meanwhile"}\n' > "\$live"; : > "$dir/mv-second"
  fi
  if [ -e "$dir/mv-kill" ]; then rm -f "$dir/mv-kill"; /usr/bin/mv "\$@"; kill -TERM \$PPID; exit 0; fi
  if [ -s "$dir/mv-after" ]; then a=\$(cat "$dir/mv-after"); rm -f "$dir/mv-after"; /usr/bin/mv "\$@"; s=\$?; cat "\$a" > "\$live"; exit \$s; fi
  if [ -e "$dir/mv-hang" ]; then rm -f "$dir/mv-hang"; /usr/bin/mv "\$@"; sleep 8; exit 0; fi
;; esac
exec /usr/bin/mv "\$@"
EOF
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
import "file://$dir/repo/src" as T
ShellRoot {
  QtObject {
    id: fakeShell
    property var barConfig: ({ layout: {} })
    property var bar: ({ barHidden: false })
  }
  Loader { id: svcLoader; active: true; sourceComponent: Component { T.Service { shell: fakeShell } } }
  readonly property var svc: svcLoader.item
  property string manySaid: ""
  ShellIpc {
    target: "tracery.test"
    function state(): string {
      if (!svc) return JSON.stringify({ loaded: false })
      return JSON.stringify({ loaded: true, version: svc.version, state: svc.applyState, status: svc.statusText, warn: svc.onlyThroughWidget,
        problem: svc.settingsProblem, settingsError: svc.settingsError, saveError: svc.saveError,
        hasSettings: svc.settings !== null, moves: svc.settings ? svc.settings.motion.moves : "", open: svc.settings ? svc.settings.motion.open : "",
        notes: svc.notes.length, lastGood: svc.lastGoodCode.length, iconShown: svc.topBarIconShown,
        stateChecked: svc.stateFolderDone, statePrivate: svc.statePrivate,
        busy: svc.busy, lastChange: svc.lastChange, manySaid: manySaid, settingsFile: svc.settingsFile,
        unsaved: svc.saveQueue.length, look: svc.wornLook, range: svc.settings ? svc.settings.tiled.glow.range : -1 })
    }
    function service(on: bool): string { svcLoader.active = on; return String(!!svc) }
    function reloaded(): string { svc.configReloaded(); return "ok" }
    // The file a panel's view came from, as if read from another one.
    function shown(what: string, id: string): string { if (what === "settings") svc.settingsFile = id; else if (what === "line") svc.lineFile = id; else svc.menuFile = id; return "ok" }
    // After omarchy plugin update the shell remakes the service from the
    // code it compiled before, with the new manifest: "" none.
    function newerManifest(version: string): string { svc.manifest = version === "" ? null : ({ id: "io.github.cwilliams5.tracery", version: version }); return svc.restartNeeded }
    function event(name: string): string { svc.hyprEvent(name); return "ok" }
    // (qs ipc reads "show" as its own word: the icon command by its function.)
    function iconShow(): string { return svc.setIcon(true, "") }
    // A request that can't be answered (its helper hangs), straight to the
    // hyprctl slot; and the config-errors check alone.
    function reloadNow(): string { svc.send({ kind: "reload" }); return "ok" }
    function errorsNow(): string { svc.checkConfigErrors(); return "ok" }
    // Changes queued in one tick land in the order they were made.
    function inOrder(): string {
      svc.setSetting("motion.open", "fade", ""); svc.setSetting("motion.open", "grow", "")
      svc.setSetting("tiled.glow.range", 20, ""); return svc.wearLook("calm", "")
    }
    // What the panel does when it opens: the files it shows read again, a
    // refused state folder checked again.
    function panelOpens(): string { svc.refreshFileStates(); return "ok" }
    // Saves in one tick, as the panel makes them (R5-M1): eight keys, each
    // set once, so a save built on a stale read loses one for good. (Two
    // saves alone lost the race only under load.) What each said at once is
    // returned; what each said when it was done, in manySaid.
    function manySaves(): string {
      var ps = [["motion.duration", 0.47], ["tiled.glow.range", 23], ["motion.bounce", 0.31], ["tiled.glow.power", 4],
                ["floating.shadow.range", 41], ["tiled.glow.opacity", 0.33], ["floating.shadow.power", 1], ["floating.shadow.opacity", 0.66]]
      var said = {}
      manySaid = ""
      for (var i = 0; i < ps.length; i++) said[svc.setSettings([ps[i]], "", function(a) { manySaid = manySaid === "" ? a : manySaid + "," + a })] = true
      return Object.keys(said).join(",")
    }
    function setting(path: string, json: string): string { return svc.setSetting(path, JSON.parse(json)) }
    function look(id: string): string { return svc.wearLook(id, "") }
    // A read asked for just as a save begins (the generation moves on),
    // while the file shown differs from the one the read will find.
    // (The change is made here, so its 1.5 s wait starts now.)
    function staleRead(): string { svc.setSetting("motion.open", "grow", ""); svc.settingsFile = "1:1"; svc.readSettings(); svc.saveGen++; return "ok" }
    // A change while tracery.json hasn't been read yet (settingsCode -2, as
    // at start), the code put back after.
    function beforeFirstRead(): string { var was = svc.settingsCode; svc.settingsCode = -2; var r = svc.setSetting("tiled.glow.range", 9, ""); svc.settingsCode = was; return r }
    // What Omarchy's plugin reload does with the panel open: the panel
    // closed (which saves), then the service destroyed, in one call.
    function panelReload(v: int): string { svc.panelShown(); svc.setSetting("tiled.glow.range", v, ""); svc.panelHidden(); svcLoader.active = false; return "ok" }
    // A line press made just after a read of looknfeel.lua was asked for
    // (the panel's opening asks for one) while the panel showed another file.
    function refreshThenLine(id: string): string { svc.lineFile = id; svc.refreshLine(); return svc.setStartupLine(true, "") }
    function nextLook(): string { return svc.nextLook("") }
    // A batch that grows long is saved at once: 50 changes in one tick.
    function fifty(): string { var r = ""; for (var i = 1; i <= 50; i++) r = svc.setSetting("tiled.glow.range", 1 + i % 30, ""); return r }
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
# XDG_STATE_HOME isn't HOME/.local/state either: Tracery's backups follow
# it, so a code path that ignores it shows. (look.lua is in the runtime
# folder, $dir/run/tracery here: no Hyprland signature.)
# (Under umask 002, as some setups have it: files Qt makes are then group-
# writable unless Tracery makes them otherwise; the look files must not be,
# or the startup line refuses them. A function: the restart test below
# starts the shell again.)
launch() {
  (umask 002; exec env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u QT_QPA_PLATFORMTHEME DBUS_SESSION_BUS_ADDRESS="$SEALED_BUS" HOME="$home" XDG_CONFIG_HOME="$home/xdg-config" XDG_STATE_HOME="$home/xdg-state" \
    XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$dir/run" \
    OMARCHY_HYPRLAND_RELOAD_GUARD_STATE_DIR="$dir/guard" TRACERY_TAKEOVER_CHECKS=1 TRACERY_HELD_NOTICE_MS=1500 \
    TRACERY_SAVE_QUIET_MS="${2:-0}" TRACERY_PANEL_SAVE_QUIET_MS=0 \
    QT_QPA_PLATFORM=offscreen qs -p "$dir/cfg") > "$dir/$1" 2>&1 &
  qs_pid=$!
}
launch log.txt

fail=0
# A change answers "saving" ("adding", "removing"), and how it went comes
# when it's done: waited for (up to 10 s: a change that never ends fails
# its check), then printed as the status has it. Anything else is printed
# as it is.
settled() {
  case "$1" in saving|adding|removing) ;; *) printf '%s\n' "$1"; return ;; esac
  local s
  for _ in $(seq 100); do s=$("$2"); [ "$(jq -r .busy <<< "$s")" = false ] && break; sleep 0.1; done
  jq -r 'if .busy then "still busy" else (.lastChange.answer // "none") end' <<< "$s"
}
ttraw() { XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call tracery.test "$@" 2>/dev/null; }
tt() { settled "$(ttraw "$@")" ttstate; }
ttstate() { ttraw state; }
st() { ttraw state | jq -r "$1"; }
# (TRACERY_FAIL_FAST, set by tests/mutate.js: stop at the first failure.)
check() { if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "not ok - $1"; echo "    got:  $2"; echo "    want: $3"; fail=1; [ -n "${TRACERY_FAIL_FAST:-}" ] && exit 1; fi; }
for _ in $(seq 1 60); do [ "$(st .loaded 2>/dev/null)" = "true" ] && break; sleep 0.25; done

evals() { [ -e "$dir/evals.bin" ] || { echo 0; return; }; tr -cd '\0' < "$dir/evals.bin" | wc -c; }
last_eval() { python3 -c 'import sys; d=open(sys.argv[1],"rb").read().split(b"\0"); print(d[-2].decode())' "$dir/evals.bin"; }
calls() { grep -c "^$1" "$dir/calls.txt" 2>/dev/null || true; }
cfg="$home/xdg-config/omarchy/tracery.json"
file() { jq -c "$1" "$cfg" 2>/dev/null; }
settle() { sleep "${1:-0.6}"; }
# Until the state folder's check has settled (the step after a start).
checked() { for _ in $(seq 50); do [ "$(st .stateChecked)" = true ] && [ -d "$home/xdg-state/tracery/backups" ] && break; sleep 0.1; done; }

check "the service loads" "$(st .loaded)" "true"
check "the test's Quickshell is sealed (private bus that starts nothing, scratch home, no display)" "$(sealed_problems "$qs_pid" "$home" "$SEALED_BUS")" ""
check "...and says it started, with its version" "$(grep -c "tracery: started $(jq -r .version "$repo/manifest.json")" "$dir/log.txt")" "1"
check "the version matches manifest.json" "$(st .version)" "$(jq -r .version "$repo/manifest.json")"

# No tracery.json, and no Tracery has set anything in this session (no
# status file): nothing sent at all, so Hyprland's config errors stay
# listed (R2 fit F6).
settle
check "no settings file, nothing applied before: no eval, no repl" "$(evals),$(calls 'hyprctl repl'),$(st .moves),$(st .state)" "0,0,omarchy,applied"
check "...and the line's file holds the empty look (never an earlier session's)" "$(grep -c 'local steps = {' "$dir/run/tracery/look.lua" 2>/dev/null),$(grep -c '{ key = "' "$dir/run/tracery/look.lua" 2>/dev/null)" "1,0"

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
check "a refused look is said once (Hyprland's message in the status, not the notification)" "$(grep -c "couldn't apply your look Hyprland refused part of it" "$dir/calls.txt"),$(grep -c "couldn't apply your look.*no such animation leaf" "$dir/calls.txt")" "1,0"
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
check "...said again only because a look worked in between (R1-L5)" "$(grep -c "couldn't apply your look Hyprland refused part of it" "$dir/calls.txt")" "2"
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
# (Written as an editor saving in place: emptied, a moment, then the text.
# The gap is never taken for the settings: R8-F-M3.)
n=$(evals)
: > "$cfg"; sleep 0.15; printf '{"motion": {"moves": "spring",}}\n' > "$cfg"; settle 1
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

# A change the watcher missed (a symlink replaced) isn't saved over, nor
# into the new file: the settings shown came from the link's target, so
# the change is dropped and the new file shown; the next one is saved there.
cp "$cfg" "$dir/target.json"; rm "$cfg"; ln -s "$dir/target.json" "$cfg"; settle
rm "$cfg"; jq '._marker = "kept"' "$dir/target.json" > "$cfg"; settle
tt setting motion.open '"slide"' >/dev/null; settle 0.4
check "a symlink replaced by a plain file: the change isn't saved into the new file" "$(file ._marker),$(file .motion.open)" '"kept",null'
tt setting motion.open '"slide"' >/dev/null; settle 0.4
check "...and the next change, made on the file shown now, is" "$(file ._marker),$(file .motion.open)" '"kept","slide"'

# An in-place save (an editor truncating first): no notification, no reload.
before=$(grep -c "settings file has a problem" "$dir/calls.txt"); r=$(calls 'hyprctl reload')
text=$(cat "$cfg"); : > "$cfg"; sleep 0.15; printf '%s\n' "$text" > "$cfg"; settle 1
check "an in-place save neither notifies nor reloads" "$(( $(grep -c "settings file has a problem" "$dir/calls.txt") - before )),$(( $(calls 'hyprctl reload') - r ))" "0,0"
# Changes in a burst (a script, an editor saving twice): applied once the
# file has settled, not once per write (at most two: room for a loaded
# machine; with no settle delay it's one per write).
n=$(evals); for d in 0.21 0.23 0.25 0.27 0.29; do jq -c ".motion.duration = $d" "$cfg" > "$dir/burst.json" && mv -f "$dir/burst.json" "$cfg"; sleep 0.06; done; settle 1
check "five changes 60 ms apart: applied once the file settles, not five times" "$([ $(( $(evals) - n )) -le 2 ] && echo settled),$(st .state)" "settled,applied"

# A save caught half-written (an editor writing in two parts): no notice.
before=$(grep -c "settings file has a problem" "$dir/calls.txt")
text=$(cat "$cfg"); printf '{"motion": ' > "$cfg"; sleep 0.15; printf '%s\n' "$text" > "$cfg"; settle 1
check "a half-written save doesn't notify" "$(( $(grep -c "settings file has a problem" "$dir/calls.txt") - before ))" "0"
# A file emptied and left empty (by hand): no settings, Omarchy's look, once
# it has stayed empty.
cp "$cfg" "$dir/before-empty.json"; : > "$cfg"; settle 1
check "a file emptied and left empty: no settings, Omarchy's look" "$(st .moves),$(st .hasSettings)" "omarchy,true"
cat "$dir/before-empty.json" > "$cfg"; settle 0.9

# A failed save: Tracery's folder read-only (an atomic write's temporary
# file can't be made; the file itself is untouched, so its watcher stays
# quiet). Rolled back and said at once (writes block), so nothing that
# depends on it follows (R6-L1); and the same change again is really
# written, failing again while the folder is read-only and landing once
# it isn't (R9-M1: the view kept the failed text and skipped the same
# text, answering "saved").
tt setting icon false >/dev/null; settle 0.4
chmod 555 "$home/xdg-config/omarchy"
check "a save that fails answers not saved" "$(tt setting motion.open '"grow"' | cut -c1-9)" "not saved"
settle 0.4
check "...rolls back and says so" "$(st '.saveError | test("couldn.t be saved")'),$(file .motion.open)" 'true,"slide"'
check "...memory too: the look in use is what's on disk" "$(st .open)" "slide"
p0=$(calls 'omarchy-shell shell putBarWidget')
shown=$(tt iconShow | cut -c1-9); settle 0.4
check "...icon show on it: not saved, and the widget isn't put back on the bar" "$shown,$(( $(calls 'omarchy-shell shell putBarWidget') - p0 )),$(file .icon)" "not saved,0,false"
settle 0.3
check "...the same change again, still read-only: not saved again (never a false saved)" "$(tt setting motion.open '"grow"' | cut -c1-9),$(file .motion.open)" 'not saved,"slide"'
chmod 755 "$home/xdg-config/omarchy"; settle 0.4
check "...the same change once it can be written: saved, and on disk" "$(tt setting motion.open '"grow"'),$(sleep 0.4; file .motion.open),$(st .saveError)" 'saved,"grow",'
p0=$(calls 'omarchy-shell shell putBarWidget')
r=$(tt iconShow); settle 0.5
check "...icon show again: saved, on disk, and the widget put back" "$r,$(file .icon),$(( $(calls 'omarchy-shell shell putBarWidget') - p0 ))" "saved,true,1"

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
check "...and it doesn't suggest saving a file, which can't reload while auto-reload is off (R10-F3)" "$(grep 'Tracery is waiting for Hyprland to reload' "$dir/calls.txt" | grep -c 'Saving any file'),$(grep 'Tracery is waiting for Hyprland to reload' "$dir/calls.txt" | grep -c 'hyprctl reload')" "0,1"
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
chmod 000 "$cfg"; XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call tracery apply >/dev/null 2>&1; settle 0.4
check "an unreadable file: the look stays, and it says so" "$(st .moves),$(st '.problem | test("couldn.t be read")')" "spring,true"
chmod 644 "$cfg"; XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call tracery apply >/dev/null 2>&1; settle 0.6

# A typo keeps the last good value: no change to the look (R1-M1).
n=$(evals)
printf '{"motion": {"moves": "sprung"}}\n' > "$cfg"; settle 0.9
check "a typo keeps the last good value, and the look is sent unchanged" "$(st .moves),$(last_eval | grep -c 'leaf = "windowsMove"'),$(st '.problem | test("keeping")')" "spring,1,true"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9

# Looks: worn through the command and cycled; the apps stay.
ipcraw() { XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call tracery "$@" 2>/dev/null; }
ipc() { settled "$(ipcraw "$@")" ipcstatus; }
ipcstatus() { ipcraw status; }
printf '{"motion": {"open": "grow"}, "apps": [{"class": "mpv", "dim": false}], "_mine": 1}\n' > "$cfg"; settle 0.9
before=$(cat "$cfg")
check "a look is worn" "$(ipc look lively)" "saved"
settle 0.4
check "...over settings of one's own: the file before it is copied to the backups (R7-F1)" "$([ "$(cat "$home/xdg-state/tracery/backups/tracery.json" 2>/dev/null)" = "$before" ] && echo kept)" "kept"
check "...its settings replace motion and decoration; the apps and unknown keys stay" \
  "$(file .look),$(file .motion.open),$(file .tiled.glow.enabled),$(file '.apps[0].class'),$(file ._mine)" '"lively","springpop",true,"mpv",1'
check "...and it's applied" "$(last_eval | grep -c 'popin 87%'),$(last_eval | grep -c 'leaf = "glowangle"')" "1,1"
check "the next look after lively is calm" "$(ipc nextLook),$(file .look)" 'saved,"calm"'
check "...a look over a look keeps the copy of one's own settings" "$([ "$(cat "$home/xdg-state/tracery/backups/tracery.json" 2>/dev/null)" = "$before" ] && echo kept)" "kept"
# A wobble number set from the command line while a preset is on: your
# own, from the preset's numbers, as the panel does it.
keep=$(cat "$cfg")
ipc set wobble.style '"jelly"' >/dev/null; ipc set wobble.bend 0.5 >/dev/null; settle 0.3
check "set wobble.bend over Jelly: your own, Jelly's other numbers kept" "$(file '.wobble | [.style, .swing, .bounce, .bend]')" '["own",0.51,0.76,0.5]'
printf '%s\n' "$keep" > "$cfg"; settle 0.8
# A copy that can't be made (the backups folder a file here): the look
# isn't worn, and the settings stay as they are (R8-F-M2).
ipc set motion.open '"grow"' >/dev/null; settle 0.4; mine=$(cat "$cfg")
mv "$home/xdg-state/tracery/backups" "$dir/backups-saved"; : > "$home/xdg-state/tracery/backups"
check "a look whose copy of one's own settings fails: not saved, the settings unchanged" "$(ipc look calm | cut -c1-9),$([ "$(cat "$cfg")" = "$mine" ] && echo same)" "not saved,same"
check "...and pressed again: still not saved, still unchanged (R9-M2)" "$(ipc look calm | cut -c1-9),$([ "$(cat "$cfg")" = "$mine" ] && echo same)" "not saved,same"
rm -f "$home/xdg-state/tracery/backups"; mv "$dir/backups-saved" "$home/xdg-state/tracery/backups"
# (The refusals had the state folder checked again, which failed while
# backups/ was a file; put right, a refused try has it checked once more,
# and the next one goes: no restart needed. Round 3.)
r=; for _ in 1 2 3 4 5 6; do r=$(ipc look calm); [ "$r" = saved ] && break; settle 0.5; done
# Restored by hand from the copy, then another look: the copy is written
# again (the view kept the text it wrote last and skipped it: R9 fit M1).
check "a look over settings of one's own, once backups/ is a folder again (checked again, no restart)" "$r" "saved"
mv "$home/xdg-state/tracery/backups/tracery.json" "$cfg"; settle 0.9
check "...the copy moved back by hand, another look: the copy is there again, the same settings" "$(ipc look glide),$([ "$(cat "$home/xdg-state/tracery/backups/tracery.json" 2>/dev/null)" = "$mine" ] && echo same)" "saved,same"
# A file with a problem (a bad value: readable, saving paused): no look,
# and the copy of one's own settings is left as it is (never replaced by
# the text with the problem).
cp "$home/xdg-state/tracery/backups/tracery.json" "$dir/copy-before"; good=$(cat "$cfg")
printf '{"motion": {"moves": "sprung", "open": "grow"}}\n' > "$cfg"; settle 0.9
check "a look on a file with a bad value: not saved, and the copy untouched" "$(ipc look calm | cut -c1-9),$(cmp -s "$dir/copy-before" "$home/xdg-state/tracery/backups/tracery.json" && echo same)" "not saved,same"
printf '%s\n' "$good" > "$cfg"; settle 0.9
check "an unknown look is refused" "$(ipc look sparkly | cut -c1-9)" "not saved"
check "the looks are listed" "$(ipc looks | jq -r '[.[].id] | join(",")')" "omarchy,spring,glide,lively,calm"

# Saves in one tick keep every change (R5-M1).
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9
said=$(ttraw manySaves); for _ in $(seq 100); do [ "$(st .busy)" = false ] && break; sleep 0.1; done
check "eight saves in one tick: each said saving, then saved, all kept" \
  "$said,$(st .manySaid),$(file '[.motion.duration,.tiled.glow.range,.motion.bounce,.tiled.glow.power,.floating.shadow.range,.tiled.glow.opacity,.floating.shadow.power,.floating.shadow.opacity]')" \
  "saving,saved,saved,saved,saved,saved,saved,saved,saved,[0.47,23,0.31,4,41,0.33,1,0.66]"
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
echo '16|3|35000000 0deg' > "$dir/shadow-live"; n=$(evals)
tt event changefloatingmode >/dev/null; settle 0.9
check "...a workspace floated (Super+L, no window opening) and Omarchy's shadow back: applied again" "$(( $(evals) - n ))" "1"
rm -f "$dir/run/tracery/shadow"; echo '16|3|35000000 0deg' > "$dir/shadow-live"; n=$(evals)
tt event openwindow >/dev/null; settle 0.9
check "...no record (the shadow step stood down or is missing): nothing sent" "$(( $(evals) - n ))" "0"
# A window floating while a check is out (slowed here) gets one more check
# after it, not none.
echo "16 3 80ff0000" > "$dir/run/tracery/shadow"; echo '16|3|80ff0000 0deg' > "$dir/shadow-live"; b0=$(calls 'hyprctl --batch'); : > "$dir/slow-batch"
tt event openwindow >/dev/null; sleep 0.6; tt event changefloatingmode >/dev/null; settle 2.5
check "...a window floating while a check is out: one more check after it" "$(( $(calls 'hyprctl --batch') - b0 ))" "2"
# A check whose run printed Omarchy's shadow and then failed: not taken.
echo "16 3 80ff0000" > "$dir/run/tracery/shadow"; echo '16|3|35000000 0deg' > "$dir/shadow-live"; : > "$dir/batch-fail"; n=$(evals)
tt event openwindow >/dev/null; settle 0.9
check "...a check whose run failed after printing: nothing applied" "$(( $(evals) - n ))" "0"
rm -f "$dir/batch-fail"
rm -f "$dir/shadow-live" "$dir/slow-batch"
# No shadow styled: no shadow check at all when a window opens (the cost
# is only for those who style it).
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9; b0=$(calls 'hyprctl --batch')
tt event openwindow >/dev/null; settle 0.6
check "no shadow styled: a window opening costs no shadow check" "$(( $(calls 'hyprctl --batch') - b0 ))" "0"
# A hyprctl that can't start (no "exited" from Quickshell): the watchdog
# counts it as a failed request, and the next request still goes (R3-L2).
# What fails to start is `timeout`, which every one of Tracery's helper
# processes runs under: here a stand-in whose interpreter doesn't exist.
# (Every helper then fails: the request goes straight to the hyprctl slot.)
unstartable() { printf '#!/nonexistent/sh\n' > "$dir/bin/timeout"; chmod +x "$dir/bin/timeout"; }
startable() { rm -f "$dir/bin/timeout"; }
# A helper whose deadline never fires (a `timeout` that hangs, for the
# helpers whose command holds PATTERN; the rest run as usual): only its
# watchdog ends it.
real_timeout=$(command -v timeout)
hang_for() { printf '#!/bin/sh\ncase "$*" in *"%s"*) exec sleep 12 ;; esac\nexec %s "$@"\n' "$1" "$real_timeout" > "$dir/bin/timeout"; chmod +x "$dir/bin/timeout"; }
unstartable; tt reloadNow >/dev/null; settle 13.6; startable
check "a hyprctl that couldn't start: counted as failed, not left as it was" "$(st .state),$(st .status | grep -c 'exit 127')" "error,1"
n=$(evals); tt reloaded >/dev/null; settle 0.6
check "...and the next request still goes" "$(( $(evals) - n )),$(st .state)" "1,applied"
hang_for eval; ipc apply >/dev/null; settle 8.6; startable
check "a hyprctl whose deadline never fires: stopped by its watchdog, counted as no answer" "$(st .state),$(st .status)" "error,Hyprland didn't answer"
n=$(evals); tt reloaded >/dev/null; settle 0.6
check "...and the next request still goes" "$(( $(evals) - n )),$(st .state)" "1,applied"
# The look reaches Hyprland as a file, never as an argument (R11): an app
# class (a web app's holds its site) never shows in the process list.
printf '{"motion": {"moves": "spring"}, "apps": [{"class": "chrome-intranet.example.com__-Default", "dim": false}]}\n' > "$cfg"; settle 0.9
argv_last() { python3 -c 'import sys; d=open(sys.argv[1],"rb").read().split(b"\0"); print(d[-2].decode())' "$dir/argv.bin"; }
check "the eval's argument is only a dofile of the look file; the look (with the class) is in the file" \
  "$(argv_last | grep -c '^return dofile("'),$(argv_last | grep -c 'intranet'),$(last_eval | grep -c 'intranet')" "1,0,1"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9

# A Hyprland without windowsMove (a rename): left out, and said once.
printf '[[{"name":"global"},{"name":"windows"},{"name":"workspaces"}],[]]\n' > "$dir/reply-animations"
printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"
tt service false >/dev/null; settle 0.4; tt service true >/dev/null; settle 1.2
check "a leaf Hyprland lacks is left out of the look" "$(last_eval | grep -c 'leaf = "windowsMove"'),$(last_eval | grep -c 'leaf = "workspaces"')" "0,1"
echo "applied 1, not in this Hyprland: anim:windowsMove" > "$dir/reply-status"
tt reloaded >/dev/null; settle 0.5; tt reloaded >/dev/null; settle 0.5
check "...and said once (read from the status file the chunk writes)" "$(grep -c "isn't in this Hyprland" "$dir/calls.txt"),$(st .status)" "1,applied 1, not in this Hyprland: anim:windowsMove"
# A step that failed in the same apply adds Hyprland's message to the
# status: it stays out of the notification (round 3).
echo "applied 1, not in this Hyprland: anim:workspacesIn, failed: opt:general.border: SECRETLUAERR" > "$dir/reply-status"
tt reloaded >/dev/null; settle 0.5
check "...a missing option said with a failed step: the notification lists what was left out, without Hyprland's message (round 3)" \
  "$(grep -c "Tracery left out: anim:workspacesIn\." "$dir/calls.txt"),$(grep -c SECRETLUAERR "$dir/calls.txt"),$(st .status | grep -c SECRETLUAERR)" "1,0,1"
rm -f "$dir/reply-status" "$dir/reply-animations"
tt service false >/dev/null; settle 0.4; tt service true >/dev/null; settle 1.2
# The same answer from a run that failed after printing it: not taken (the
# leaves stay unknown, so nothing is left out).
printf '[[{"name":"global"},{"name":"windows"},{"name":"workspaces"}],[]]\n' > "$dir/reply-animations"; : > "$dir/animations-fail"
tt service false >/dev/null; settle 0.4; tt service true >/dev/null; settle 1.2
check "...the same answer from a run that failed after printing it: not taken, nothing left out" "$(last_eval | grep -c 'leaf = "windowsMove"')" "1"
rm -f "$dir/reply-animations" "$dir/animations-fail"
tt service false >/dev/null; settle 0.4; tt service true >/dev/null; settle 1.2
# An error from a run that printed it and then failed (hyprctl's own 7 is
# Hyprland's whole error reply; anything else is a failed run): not taken
# for Hyprland refusing the look, so no rollback reload and no "refused".
r0=$(calls 'hyprctl reload'); f0=$(grep -c "Hyprland refused part of it" "$dir/calls.txt")
echo 'error: something partial' > "$dir/reply-eval"; echo 6 > "$dir/eval-exit"
printf '{"motion": {"moves": "spring", "workspaces": "fade"}}\n' > "$cfg"; settle 1.2
check "an error from a run that failed after printing it: not taken for a refusal (no rollback, no notice), a failed run" "$(( $(calls 'hyprctl reload') - r0 )),$(( $(grep -c "Hyprland refused part of it" "$dir/calls.txt") - f0 )),$(st .status | grep -c 'hyprctl failed (exit 6)')" "0,0,1"
rm -f "$dir/reply-eval" "$dir/eval-exit"; printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"; settle 1.2
check "a Hyprland with every leaf: windowsMove is back" "$(last_eval | grep -c 'leaf = "windowsMove"')" "1"

# The running marker, for the menu row's when: (C7).
marker="$dir/run/tracery/running"
check "the running marker is there while the service runs" "$([ -s "$marker" ] && echo yes)" "yes"
# Tracery's state folder holds copies of the user's files: private (R11).
check "under umask 002 the look files are owner-only all the same (0600: the startup line refuses a file the group can write) (round 3)" \
  "$(sed -n 's/^Umask:\t*//p' "/proc/$qs_pid/status"),$(stat -c %a "$dir/run/tracery/look.lua" "$dir/run/tracery/apply.lua" | tr '\n' ' ')" "0002,600 600 "
check "the state folder and its backups are private (0700)" "$(stat -c %a "$home/xdg-state/tracery" "$home/xdg-state/tracery/backups" | tr '\n' ' ')" "700 700 "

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
check "added to a file with other rows: the file as it was is kept in Tracery's state folder" "$(cmp -s "$dir/menu-before" "$home/xdg-state/tracery/backups/omarchy-menu.jsonc" && echo same),$(grep -c 'go.x' "$menufile"),$(ls "$home/.config/omarchy/extensions" | grep -c backup)" "same,1,0"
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
# A line load as Hyprland runs it: the line writes its record (line <sig>
# <keys> <events> <time> ok, the count carried) and its Lua state counts
# the config.reloaded event that ends the load. lua_event: one more such
# event in the same state (a reload that loads the config again, as one
# that loads or unloads a Hyprland plugin does).
line_load() {
  ev=$(sed -n '1s/^[a-z]* [^ ]* [0-9]* \([0-9]*\) .*/\1/p' "$dir/run/tracery/state" 2>/dev/null)
  printf 'line %s 3 %s %s ok\napplied 3\n' "$1" "$(( ${ev:-0} + 1 ))" "${2:-$(date +%s)}" > "$dir/run/tracery/state"
}
lua_event() {
  read -r by sg ks ev rest < "$dir/run/tracery/state"
  { printf '%s %s %s %s %s\n' "$by" "$sg" "$ks" "$(( ev + 1 ))" "$rest"; tail -n +2 "$dir/run/tracery/state"; } > "$dir/state.tmp"
  mv "$dir/state.tmp" "$dir/run/tracery/state"
}
printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"; settle 0.9
lookfile="$dir/run/tracery/look.lua"
sig=$(sed -n 's/^  local look = "\(.*\)"$/\1/p' "$lookfile" 2>/dev/null)
check "the look file is written for the startup line, with the look's fingerprint" "$([ -s "$lookfile" ] && echo yes),$(grep -c 'loaded_by = "line"' "$lookfile"),$([ -n "$sig" ] && echo sig)" "yes,1,sig"
n=$(evals); line_load "$sig"
tt reloaded >/dev/null; settle 0.4
check "after a reload the line loaded the current look (its count one ahead): nothing sent (no eval)" "$(( $(evals) - n )),$(st .state)" "0,applied"
tt reloaded >/dev/null; settle 0.4
check "...a reload with no new count (no state with the line saw it, no errors listed): applied by eval" "$(( $(evals) - n ))" "1"
line_load "$sig" $(( $(date +%s) - 60 )); n=$(evals)
tt reloaded >/dev/null; settle 0.4
check "...a new count, whatever time the record says: stood aside again (no clocks)" "$(( $(evals) - n ))" "0"
n=$(evals); tt reloaded >/dev/null; settle 0.4
check "...the same count at a later reload (the line didn't run then): applied" "$(( $(evals) - n ))" "1"
# One reload that loads the config twice (it loaded a Hyprland plugin, as
# a saved floating workspace does with Omarchy's titlebars): two events,
# both after the second load, both counted by that load's state.
line_load "$sig"; lua_event; n=$(evals)
tt reloaded >/dev/null; settle 0.2; tt reloaded >/dev/null; settle 0.4
check "...one reload that loads the config twice: nothing sent at either of its two events" "$(( $(evals) - n )),$(st .state)" "0,applied"
tt reloaded >/dev/null; settle 0.4
check "...and the reload after it, with no new count, applies" "$(( $(evals) - n ))" "1"
line_load "$sig"; sed -i '2s/.*/applied 2, stood down: anim:windowsMove (no-animations)/' "$dir/run/tracery/state"; n=$(evals)
tt reloaded >/dev/null; settle 0.4
check "...standing aside, the status is the line's own (here Animations Off stood motion down: R10-T)" "$(( $(evals) - n )),$(st '.status | test("no-animations")')" "0,true"
line_load 00000000-0; n=$(evals)
tt reloaded >/dev/null; settle 0.4
check "...an older look from the line: Tracery applies the current one" "$(( $(evals) - n ))" "1"
line_load "$sig"; sed -i '1s/ ok$/ error/' "$dir/run/tracery/state"; n=$(evals)
tt reloaded >/dev/null; settle 0.4
check "...the current look from the line, but a step failed (its record says error): applied by eval" "$(( $(evals) - n ))" "1"
# A copy of the service started after a record was written (a plugin
# reload) never takes its count for its own first reload's.
line_load "$sig"; tt service false >/dev/null; settle 1.2; tt service true >/dev/null; settle 1.2; n=$(evals)
tt reloaded >/dev/null; settle 0.4
check "...a new copy doesn't take a count from before it started for this reload's: applied" "$(( $(evals) - n ))" "1"
rm -f "$dir/run/tracery/state"; n=$(evals); tt reloaded >/dev/null; settle 0.4
check "...no record at all: applied as before" "$(( $(evals) - n ))" "1"
line_load "$sig"; n=$(evals); tt reloaded >/dev/null; settle 0.4
check "...the record started again (its folder emptied): its count is taken from there, so the line's load stands" "$(( $(evals) - n ))" "0"
mkdir -p "$home/.config/hypr"; cp /usr/share/omarchy/config/hypr/looknfeel.lua "$home/.config/hypr/looknfeel.lua"; cp "$home/.config/hypr/looknfeel.lua" "$dir/lnf-before"
# (A press acts only on the file last read, the one the panel shows: the
# file just made is read first, as the panel's opening does.)
tt panelOpens >/dev/null; settle 0.4
check "line add: the block goes at the end of looknfeel.lua, with a backup" "$(ipc line add),$(sleep 0.4; tail -1 "$home/.config/hypr/looknfeel.lua"),$(cmp -s "$dir/lnf-before" "$home/xdg-state/tracery/backups/looknfeel.lua" && echo backup),$(ls "$home/.config/hypr" | grep -c backup)" "added,-- <<< tracery <<<,backup,0"
# An empty looknfeel.lua (as Omarchy's first install leaves it): its backup is
# an empty file, really written, never skipped (FileView skips a write of the
# text a fresh view holds, ""), and never an older backup left in its place.
ipc line remove >/dev/null; cp "$home/.config/hypr/looknfeel.lua" "$dir/lnf-keep"
: > "$home/.config/hypr/looknfeel.lua"
check "an empty looknfeel.lua: line add goes, its backup an empty file (round 3)" \
  "$(ipc line add),$([ -f "$home/xdg-state/tracery/backups/looknfeel.lua" ] && stat -c %s "$home/xdg-state/tracery/backups/looknfeel.lua")" "added,0"
check "...and line remove leaves it empty again" "$(ipc line remove),$(stat -c %s "$home/.config/hypr/looknfeel.lua")" "removed,0"
cp "$dir/lnf-keep" "$home/.config/hypr/looknfeel.lua"; ipc line add >/dev/null
# An earlier release's startup line, left by an update (1.0.1's, exactly):
# it loads without this version's checks, so Tracery updates it itself at
# start, the way the panel's Update does (backup first), and says so
# (the review's rounds 3 and 4).
lnf="$home/.config/hypr/looknfeel.lua"; ipc line remove >/dev/null; cp "$lnf" "$dir/lnf-plain"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9
oldblock() { node -e 'process.stdout.write(require(process.argv[1]).OLD_BLOCKS[1])' "$repo/src/StartupLine.js"; }
tt service false >/dev/null; settle 1.2
oldblock >> "$lnf"; cp "$lnf" "$dir/lnf-old"
u0=$(grep -c "Tracery updated its line in looknfeel.lua" "$dir/calls.txt")
tt service true >/dev/null; checked; settle 1.5
check "an earlier release's line at start: updated by Tracery itself, the file before backed up, said once (round 4)" \
  "$(ipc line state),$(cmp -s "$dir/lnf-old" "$home/xdg-state/tracery/backups/looknfeel.lua" && echo backup),$(grep -c 'if h then h:close(); dofile(f) end' "$lnf"),$(( $(grep -c "Tracery updated its line in looknfeel.lua" "$dir/calls.txt") - u0 ))" "ours,backup,0,1"
check "...by a compare-and-swap (mv --exchange), not a plain rename" "$([ "$(grep -c 'mv --exchange' "$dir/calls.txt")" -ge 1 ] && echo exchanged)" "exchanged"
check "...the rest of the file untouched, and the look handed to the new line" \
  "$(head -c "$(stat -c %s "$dir/lnf-plain")" "$lnf" | cmp -s - "$dir/lnf-plain" && echo same),$([ "$(grep -c '{ key = "' "$lookfile")" -ge 1 ] && echo look)" "same,look"
# With the state folder refused (its parent writable by every account here)
# the copy goes to the private runtime folder instead, and the swap still
# happens (round 4); with both refused, no change unasked (round 5).
ipc line remove >/dev/null; tt service false >/dev/null; settle 1.2
cp "$dir/lnf-old" "$lnf"; chmod 777 "$home/xdg-state"; u0=$(grep -c "Tracery updated its line in looknfeel.lua" "$dir/calls.txt")
tt service true >/dev/null; settle 1.5
check "...the state folder refused: updated all the same, the copy in the runtime folder (until logout), said" \
  "$(ipc line state),$(cmp -s "$dir/lnf-old" "$dir/run/tracery/looknfeel.lua.before" && echo copy),$(( $(grep -c "Tracery updated its line in looknfeel.lua" "$dir/calls.txt") - u0 )),$(grep "Tracery updated its line" "$dir/calls.txt" | tail -1 | grep -c 'runtime folder until you log out')" "ours,copy,1,1"
tt service false >/dev/null; settle 1.2; chmod 700 "$home/xdg-state"
# The save itself failing (looknfeel.lua read-only here): the old line
# stays, said, the reason in the status, and it gets no look (the real one,
# written first for the new line, is taken back).
cp "$dir/lnf-old" "$lnf"; chmod 444 "$lnf"; f0=$(grep -c "Tracery couldn't replace it" "$dir/calls.txt"); n=$(evals)
tt service true >/dev/null; settle 1.5
check "...the save failing: the old line stays, said, the reason in the status, no look handed, the look applied by eval" \
  "$(ipc line state),$(( $(grep -c "Tracery couldn't replace it" "$dir/calls.txt") - f0 )),$(ipc status | jq -r .startupLine | grep -c "couldn't be replaced"),$(grep -c 'its current startup line' "$lookfile"),$(grep -c '{ key = "' "$lookfile"),$([ $(( $(evals) - n )) -ge 1 ] && echo sent)" "old,1,1,1,0,sent"
chmod 644 "$lnf"
check "...put right, the panel's Update does it" "$(ipc line add),$(ipc line state),$(ipc status | jq -r .startupLine)" "updated,ours,"
# Another program saving looknfeel.lua between Tracery's read and the swap:
# that save comes back out of the exchange, is put back, and kept; the old
# line stays (no look for it) and that's said (round 4).
ipc line remove >/dev/null; tt service false >/dev/null; settle 1.2
cp "$dir/lnf-old" "$lnf"; : > "$dir/mv-meddle"
tt service true >/dev/null; settle 1.5
check "...a save landing between Tracery's read and the swap: put back and kept, the old line left with no look, said" \
  "$(tail -1 "$lnf"),$(grep -c 'if h then h:close(); dofile(f) end' "$lnf"),$(ipc status | jq -r .startupLine | grep -c 'that save was put back'),$(grep -c 'its current startup line' "$lookfile"),$(ls -A "$(dirname "$lnf")" | grep -c '^.tracery-looknfeel')" "-- saved meanwhile,1,1,1,0"
check "...and the panel's Update then, keeping that save" "$(ipc line add),$(grep -c -- '-- saved meanwhile' "$lnf")" "updated,1"
# The swap-back itself failing: the displaced save is kept where it lies
# (never deleted), and that's said with where; the update is in (round 5).
rm -f "$dir/mv-second"; ipc line remove >/dev/null; tt service false >/dev/null; settle 1.2
cp "$dir/lnf-old" "$lnf"; : > "$dir/mv-meddle"; : > "$dir/mv-fail-second"; k0=$(grep -c "another save needs a look" "$dir/calls.txt")
tt service true >/dev/null; settle 1.5
kept=$(ipc status | jq -r .startupLine | sed -n 's/.* kept, unchanged, in //p')
check "...the swap-back failing: the other save kept, unchanged, where it's said to be, and said" \
  "$(ipc line state),$([ -f "$kept" ] && tail -1 "$kept"),$(( $(grep -c "another save needs a look" "$dir/calls.txt") - k0 ))" "ours,-- saved meanwhile,1"
rm -f "$kept" "$dir/mv-second"
# A second save landing during the swap-back: the first save is back in the
# file, and what came out (Tracery's text plus that second save) is kept,
# never deleted, and said where (the reviewer's round 5, one level on).
ipc line remove >/dev/null; tt service false >/dev/null; settle 1.2
cp "$dir/lnf-old" "$lnf"; : > "$dir/mv-meddle"; : > "$dir/mv-meddle2"; k0=$(grep -c "Another save to looknfeel.lua needs a look" "$dir/calls.txt")
tt service true >/dev/null; settle 1.5
kept=$(ipc status | jq -r .startupLine | sed -n 's/.* kept, unchanged, in //p')
check "...a second save during the swap-back: the first back in the file, the second kept where it's said to be, and said" \
  "$(ipc line state),$(tail -1 "$lnf"),$([ -f "$kept" ] && tail -1 "$kept"),$(( $(grep -c "Another save to looknfeel.lua needs a look" "$dir/calls.txt") - k0 ))" "old,-- saved meanwhile,-- second save,1"
rm -f "$kept" "$dir/mv-second" "$dir/mv-meddle2"
# The script stopped right after the exchange (timeout's TERM): the update
# is in, and what came out is kept (the clean-up never deletes it), the
# status saying it's the file as it was.
ipc line remove >/dev/null; tt service false >/dev/null; settle 1.2
cp "$dir/lnf-old" "$lnf"; : > "$dir/mv-kill"; u0=$(grep -c "Tracery updated its line in looknfeel.lua" "$dir/calls.txt")
tt service true >/dev/null; settle 1.5
left=$(ipc status | jq -r .startupLine | sed -n 's/.* the file as it was before is left in //p')
check "...the script stopped after the exchange: the update in, said, the file before left where the status says" \
  "$(ipc line state),$(cmp -s "$dir/lnf-old" "$left" && echo kept),$(( $(grep -c "Tracery updated its line in looknfeel.lua" "$dir/calls.txt") - u0 ))" "ours,kept,1"
rm -f "$left" "$dir/mv-kill"
# A save landing after Tracery's read, before the script's check: no temp
# file, no swap, left and said.
ipc line remove >/dev/null; tt service false >/dev/null; settle 1.2
cp "$dir/lnf-old" "$lnf"; printf '%s' "$lnf" > "$dir/help-meddle"
tt service true >/dev/null; settle 1.5; rm -f "$dir/help-meddle"
check "...a save before the script's check: left, said, no temp file" \
  "$(ipc line state),$(tail -1 "$lnf"),$(ipc status | jq -r .startupLine | grep -c "isn't byte for byte"),$(ls -A "$(dirname "$lnf")" | grep -c '^.tracery-looknfeel')" "old,-- saved before,1,0"
# No atomic exchange (an mv without it, or a filesystem refusing it): no
# change unasked (another program's save could be lost); left, said, no
# look; the panel's Update can do it.
ipc line remove >/dev/null; tt service false >/dev/null; settle 1.2
cp "$dir/lnf-old" "$lnf"; : > "$dir/mv-oldhelp"
tt service true >/dev/null; settle 1.5; rm -f "$dir/mv-oldhelp"
check "...an mv without an atomic exchange: left as it is, said, no look handed (round 5)" \
  "$(ipc line state),$(ipc status | jq -r .startupLine | grep -c 'no atomic exchange'),$(grep -c 'its current startup line' "$lookfile")" "old,1,1"
tt service false >/dev/null; settle 1.2
cp "$dir/lnf-old" "$lnf"; : > "$dir/mv-noexchange"
tt service true >/dev/null; settle 1.5; rm -f "$dir/mv-noexchange"
check "...a filesystem refusing the exchange: left as it is, said, no temp file" \
  "$(ipc line state),$(ipc status | jq -r .startupLine | grep -c 'refused the atomic exchange'),$(ls -A "$(dirname "$lnf")" | grep -c '^.tracery-looknfeel')" "old,1,0"
check "...and the panel's Update does it then" "$(ipc line add)" "updated"
# A looknfeel.lua starting with a byte-order mark: Qt drops it on reading,
# so writing the text back would change the file: left at start, and the
# panel's buttons refuse it (the user edits it by hand).
ipc line remove >/dev/null; tt service false >/dev/null; settle 1.2
{ printf '\357\273\277'; cat "$dir/lnf-old"; } > "$lnf"; cp "$lnf" "$dir/lnf-bom"
tt service true >/dev/null; settle 1.5
check "...a byte-order mark: left at start, said; the panel's Update refuses, the file unchanged" \
  "$(ipc status | jq -r .startupLine | grep -c 'byte-order mark'),$(ipc line add | grep -c "can't write back"),$(cmp -s "$dir/lnf-bom" "$lnf" && echo same)" "1,1,same"
cp "$dir/lnf-old" "$lnf"
# An earlier release's line that turns up while Tracery runs (no check to
# update it): the panel's Remove takes it out byte for byte.
# (line state answers from the last read: the watch reads the copy a moment after.)
ipc line remove >/dev/null; cp "$dir/lnf-old" "$lnf"; settle 0.4
check "...or Remove: the file byte for byte as it was before the old lines" "$(ipc line state),$(ipc line remove),$(cmp -s "$dir/lnf-plain" "$lnf" && echo same)" "old,removed,same"
cp "$dir/lnf-keep" "$lnf"; ipc line add >/dev/null; tt reloaded >/dev/null; settle 0.6
check "...line state says ours; adding again changes nothing" "$(ipc line state),$(ipc line add)" "ours,already there"
# With the line in place, a reload it didn't load (Hyprland refused the
# config, or it failed before the line): with config errors listed, nothing
# is sent, which would empty that list (R6-M2); with none, applied.
rm -f "$dir/run/tracery/state"; echo '["hyprland.lua:3: unexpected symbol near ("]' > "$dir/config-errors"; n=$(evals)
tt reloaded >/dev/null; settle 0.6
check "with the line, a reload it didn't load and config errors listed: nothing sent, waiting, said" \
  "$(( $(evals) - n )),$(st .state),$(st '.status | test("config has errors")')" "0,waiting,true"
rm -f "$dir/config-errors"; tt reloaded >/dev/null; settle 0.6
check "...the errors gone at the next reload: applied" "$(( $(evals) - n )),$(st .state)" "1,applied"
# ...but a fresh record naming another look means the line ran (the emptied
# file before a reload that takes something away): applied by eval, an
# unrelated error in the list or not (R7-M1).
echo '["autostart.lua:2: something unrelated"]' > "$dir/config-errors"
line_load 00000000-0; n=$(evals)
tt reloaded >/dev/null; settle 0.6
check "with the line, a fresh record naming another look and an unrelated error listed: applied by eval" "$(( $(evals) - n )),$(st .state)" "1,applied"
rm -f "$dir/config-errors"
# A block changed by hand (here its code line commented out: "theirs") is
# no line: no note and an unrelated error listed, and it applies as without
# the line (R8-L3).
cp "$home/.config/hypr/looknfeel.lua" "$dir/lnf-ours"
sed -i 's/^do local ok, err = pcall/-- &/' "$home/.config/hypr/looknfeel.lua"; settle 0.8
check "...look.lua stops holding the look as soon as the block changes, before any change of settings" "$(grep -c 'its current startup line' "$lookfile"),$(grep -c '{ key = "' "$lookfile")" "1,0"
echo '["autostart.lua:2: something unrelated"]' > "$dir/config-errors"; n=$(evals)
check "a block changed by hand reads as theirs, and gets no look (round 4)" "$(ipc line state),$(cp "$cfg" "$dir/cfg-theirs"; printf '{"motion": {"moves": "spring", "open": "fade"}}\n' > "$cfg"; sleep 1.2; grep -c 'its current startup line' "$lookfile"),$(grep -c '{ key = "' "$lookfile")" "theirs,1,0"
cp "$dir/cfg-theirs" "$cfg"; sleep 0.9; n=$(evals)
tt reloaded >/dev/null; settle 0.6
check "...no new record and an unrelated error listed: applied by eval, as with no line (R8-L3)" "$(( $(evals) - n )),$(st .state)" "1,applied"
cp "$dir/lnf-ours" "$home/.config/hypr/looknfeel.lua"; rm -f "$dir/config-errors"
# A look file that can't be written, with the line in place: said once
# (the line may load an older look: R6-L2).
mv "$dir/run/tracery/look.lua" "$dir/look-saved"; mkdir "$dir/run/tracery/look.lua"
printf '{"motion": {"moves": "spring", "workspaces": "fade"}}\n' > "$cfg"; settle 0.9
printf '{"motion": {"moves": "spring", "workspaces": "slidefade"}}\n' > "$cfg"; settle 0.9
check "with the line, a look file that can't be written: said, once" "$(grep -c "couldn't write its look file" "$dir/calls.txt")" "1"
rmdir "$dir/run/tracery/look.lua"; mv "$dir/look-saved" "$dir/run/tracery/look.lua"
# The same look written again once it can be: really written (the view
# kept the failed text and skipped the same text: R9-L1).
ipc apply >/dev/null; settle 0.8
check "...once writable, the same look is written to it" "$(grep -c 'slidefade' "$dir/run/tracery/look.lua")" "1"
printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"; settle 0.9
line_load "$sig"; tt reloaded >/dev/null; settle 1.7
check "line remove: looknfeel.lua is byte for byte what it was" "$(ipc line remove),$(sleep 0.4; cmp -s "$dir/lnf-before" "$home/.config/hypr/looknfeel.lua" && echo same)" "removed,same"
n=$(evals); tt reloaded >/dev/null; settle 0.4
check "...and the reload that follows (no line to run) applies by eval: the last load's record isn't read as this one's (R4-L1)" "$(( $(evals) - n ))" "1"
# Release review (R11): the folder made private again at start, backups
# written first (no backup, no change), a change reported only once it's on
# disk, and a line that breaks looknfeel.lua said (round 3: never taken out
# by Tracery, which could overwrite a save made in between).
lnf="$home/.config/hypr/looknfeel.lua"
chmod 755 "$home/xdg-state/tracery" "$home/xdg-state/tracery/backups"
tt service false >/dev/null; settle 1.2; tt service true >/dev/null; settle 1.2
check "an open state folder (an earlier version's) is made private at start" "$(stat -c %a "$home/xdg-state/tracery" "$home/xdg-state/tracery/backups" | tr '\n' ' ')" "700 700 "
# The state folder deleted while Tracery runs: a write would make it again,
# open (FileView makes missing folders 0755). The token its check left is
# gone, so it's checked again first, and a change asked for meanwhile is
# refused (round 3).
rm -rf "$home/xdg-state/tracery"
check "the state folder deleted mid-session: line add refused (the folder is checked again), looknfeel.lua untouched (round 3)" \
  "$(ipc line add | grep -c 'try again'),$(cmp -s "$dir/lnf-before" "$lnf" && echo same)" "1,same"
checked
check "...checked again: private, and the next try goes ahead" "$(stat -c %a "$home/xdg-state/tracery" "$home/xdg-state/tracery/backups" | tr '\n' ' '),$(ipc line add)" "700 700 ,added"
ipc line remove >/dev/null; cp "$cfg" "$dir/cfg-aside"; printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9; cp "$cfg" "$dir/cfg-own"
rm -rf "$home/xdg-state/tracery"
check "...and a look worn over one's own settings: refused the same way, the settings untouched" \
  "$(ipc look lively | grep -c 'try again'),$(cmp -s "$dir/cfg-own" "$cfg" && echo same)" "1,same"
checked
check "...that refusal had the folder checked again: private, at once" "$(stat -c %a "$home/xdg-state/tracery" "$home/xdg-state/tracery/backups" 2>/dev/null | tr '\n' ' ')" "700 700 "
cp "$dir/cfg-aside" "$cfg"; settle 0.9
rm -rf "$home/xdg-state/tracery/backups"
check "...and backups/ alone deleted: refused the same way (the token is in it)" \
  "$(ipc line add | grep -c 'try again'),$(cmp -s "$dir/lnf-before" "$lnf" && echo same)" "1,same"
checked
check "...then private again, and the next try goes ahead" "$(stat -c %a "$home/xdg-state/tracery/backups"),$(ipc line add)" "700,added"
ipc line remove >/dev/null
# 1.0.0 kept look.lua in the state folder, and its startup line loads it:
# removed at start, a regular file only (a link there is never followed).
tt service false >/dev/null; settle 1.2
printf 'stale\n' > "$home/xdg-state/tracery/look.lua"
tt service true >/dev/null; checked; settle 0.3
check "1.0.0's look.lua in the state folder is removed at start (round 3)" "$([ -e "$home/xdg-state/tracery/look.lua" ] && echo left || echo gone)" "gone"
tt service false >/dev/null; settle 1.2
echo keep > "$dir/elsewhere-look"; ln -s "$dir/elsewhere-look" "$home/xdg-state/tracery/look.lua"
tt service true >/dev/null; checked; settle 0.3
check "...a link there is removed too (the link itself), and what it pointed to untouched (round 4)" "$([ -e "$home/xdg-state/tracery/look.lua" ] || [ -L "$home/xdg-state/tracery/look.lua" ] && echo left || echo gone),$(cat "$dir/elsewhere-look")" "gone,keep"
tt service false >/dev/null; settle 1.2; mkfifo "$home/xdg-state/tracery/look.lua"
tt service true >/dev/null; checked; settle 0.3
check "...a FIFO there removed too (1.0.0's line would wait on it forever)" "$([ -e "$home/xdg-state/tracery/look.lua" ] && echo left || echo gone)" "gone"
# The state folder's parent: a setgid one (new folders in it inherit the
# bit) doesn't make the folder fail its check for good; one others can
# write to is refused (they could swap the folder); a linked one (a dotfile
# setup) is followed (round 3).
tt service false >/dev/null; settle 1.2
rm -rf "$home/xdg-state/tracery"; chmod 2700 "$home/xdg-state"
tt service true >/dev/null; checked; settle 0.3
check "a setgid state parent: the folder made private all the same (the bit cleared), and a backup goes (round 3)" \
  "$(stat -c %a "$home/xdg-state/tracery" "$home/xdg-state/tracery/backups" | tr '\n' ' '),$(ipc line add)" "700 700 ,added"
ipc line remove >/dev/null
tt service false >/dev/null; settle 1.2; chmod 777 "$home/xdg-state"
tt service true >/dev/null; settle 1.2
r=$(ipc line add)
check "...a state parent others can write to: refused, the answer naming the folder and why (no 'in a moment': retrying alone won't help)" \
  "$(grep -c "Tracery keeps no backups in $home/xdg-state/tracery: $home/xdg-state is writable by every account. Fix that, then try again" <<< "$r"),$(grep -c 'in a moment' <<< "$r"),$(cmp -s "$dir/lnf-before" "$lnf" && echo same)" "1,0,same"
check "...and asked again, the same answer (the folder checked again, refused again)" "$(sleep 0.6; ipc line add | grep -c "writable by every account")" "1"
# Put right while Tracery runs: the panel opening checks it again, so the
# first press after goes (round 3). (The check the last press started is
# over first, so only the panel's can find the folder put right.)
for _ in $(seq 50); do [ "$(st .stateChecked)" = true ] && break; sleep 0.1; done
chmod 700 "$home/xdg-state"; tt panelOpens >/dev/null
for _ in $(seq 50); do [ "$(st .stateChecked),$(st .statePrivate)" = "true,true" ] && break; sleep 0.1; done
check "...put right: the panel opening checks it again, and the next press goes" "$(ipc line add)" "added"
ipc line remove >/dev/null
# Group-writable: fine when the group is the user's own private group
# (Arch's default, so a umask of 002 works); refused, and named, when it's
# shared (round 3).
if [ "$(id -gn)" = "$(id -un)" ] && [ -z "$(getent group "$(id -g)" | cut -d: -f4)" ]; then
  tt service false >/dev/null; settle 1.2; chmod 775 "$home/xdg-state"
  tt service true >/dev/null; checked; settle 0.3
  check "...a group-writable state parent in the user's own private group: fine" "$(ipc line add)" "added"
  ipc line remove >/dev/null
else
  echo "ok - ...a group-writable state parent in the user's own private group (skipped: $(id -un)'s group isn't private here)"
fi
shared=$(for g in $(id -Gn); do [ "$g" != "$(id -gn)" ] && echo "$g" && break; done)
if [ -n "$shared" ]; then
  tt service false >/dev/null; settle 1.2; chgrp "$shared" "$home/xdg-state"; chmod 775 "$home/xdg-state"
  tt service true >/dev/null; settle 1.2
  check "...a group-writable state parent in a shared group: refused, the group named" "$(ipc line add | grep -c "$home/xdg-state is writable by its group ($shared)")" "1"
  chgrp "$(id -gn)" "$home/xdg-state"
else
  echo "ok - ...a group-writable state parent in a shared group (skipped: $(id -un) is in no other group)"
fi
tt service false >/dev/null; settle 1.2; chmod 700 "$home/xdg-state"
# The walk stops at the home folder: what's above it is the system's (a
# folder there writable by a group isn't Tracery's to judge).
if [ -n "$shared" ]; then
  chgrp "$shared" "$dir"; chmod 770 "$dir"; rm -rf "$home/xdg-state/tracery"
  tt service true >/dev/null; checked; settle 0.3
  check "...a group-writable folder above the home folder: not counted, backups go" "$(ipc line add)" "added"
  ipc line remove >/dev/null; tt service false >/dev/null; settle 1.2
  chgrp "$(id -gn)" "$dir"; chmod 700 "$dir"
fi
mv "$home/xdg-state" "$home/xdg-state-real"; ln -s "$home/xdg-state-real" "$home/xdg-state"
tt service true >/dev/null; settle 1.2
check "...a linked state parent (a dotfile setup) is followed" "$(ipc line add)" "added"
ipc line remove >/dev/null
# Everything after the check happens in the folder that was checked, links
# resolved: re-pointed afterwards, the link isn't followed to its new
# target (round 3 of the review).
mkdir -m 700 "$dir/state-other"; ln -sfn "$dir/state-other" "$home/xdg-state"
rm -f "$home/xdg-state-real/tracery/backups/looknfeel.lua"
check "...the link re-pointed after the check: the backup goes to the folder checked, nothing made where it points now" \
  "$(ipc line add),$([ -f "$home/xdg-state-real/tracery/backups/looknfeel.lua" ] && echo checked-folder),$(ls -A "$dir/state-other" | wc -l)" "added,checked-folder,0"
ipc line remove >/dev/null; ln -sfn "$home/xdg-state-real" "$home/xdg-state"; rmdir "$dir/state-other"
tt service false >/dev/null; settle 1.2
rm "$home/xdg-state"; mv "$home/xdg-state-real" "$home/xdg-state"
# ...but not into a folder others can write to: every folder up the
# resolved path counts, not only the last (round 3).
mkdir -m 777 "$dir/shared"; chmod 777 "$dir/shared"; mv "$home/xdg-state" "$dir/shared/state"; ln -s "$dir/shared/state" "$home/xdg-state"
tt service true >/dev/null; settle 1.2
check "...a state parent linked into a folder others can write to: refused, that folder named, no change" \
  "$(ipc line add | grep -c "$dir/shared is writable by every account"),$(cmp -s "$dir/lnf-before" "$lnf" && echo same)" "1,same"
tt service false >/dev/null; settle 1.2
rm "$home/xdg-state"; mv "$dir/shared/state" "$home/xdg-state"
# ...and a missing parent is made only when the folder above it passes,
# one level, private (never mkdir -p through anything).
mv "$home/xdg-state" "$dir/xdg-state-aside"; chmod 777 "$home"
tt service true >/dev/null; settle 1.2
check "...a missing state parent under a folder others can write to: not made, no backup" \
  "$([ -e "$home/xdg-state" ] && echo made || echo not-made),$(ipc line add | grep -c "$home is writable by every account")" "not-made,1"
tt service false >/dev/null; settle 1.2; chmod 755 "$home"
tt service true >/dev/null; checked; settle 0.3
check "...under a private one: made, 0700, and backups go" "$(stat -c %a "$home/xdg-state" "$home/xdg-state/tracery" | tr '\n' ' '),$(ipc line add)" "700 700 ,added"
ipc line remove >/dev/null; tt service false >/dev/null; settle 1.2
rm -rf "$home/xdg-state"; mv "$dir/xdg-state-aside" "$home/xdg-state"
tt service true >/dev/null; settle 1.2
# (Something in the way of each backup's name: its folder stays as checked.)
rm -f "$home/xdg-state/tracery/backups/looknfeel.lua" "$home/xdg-state/tracery/backups/omarchy-menu.jsonc"
mkdir -p "$home/xdg-state/tracery/backups/looknfeel.lua/x" "$home/xdg-state/tracery/backups/omarchy-menu.jsonc/x"
check "a backup that can't be made: line add refused, looknfeel.lua untouched" "$(ipc line add | grep -c "its backup couldn't be made"),$(cmp -s "$dir/lnf-before" "$lnf" && echo same)" "1,same"
cp "$menufile" "$dir/menu-now"
check "...and menu add refused, the menu file untouched" "$(ipc menu add | grep -c "its backup couldn't be made"),$(cmp -s "$dir/menu-now" "$menufile" && echo same)" "1,same"
rm -rf "$home/xdg-state/tracery/backups/looknfeel.lua" "$home/xdg-state/tracery/backups/omarchy-menu.jsonc"
chmod 555 "$home/.config/hypr"
check "a looknfeel.lua that can't be saved: line add answers not changed, said why, the line not there" "$(ipc line add | grep -c "couldn't be saved"),$(chmod 755 "$home/.config/hypr"; ipc line state)" "1,none"
# An editor saving its old buffer right after Tracery's swap: the job is
# judged by the file read back, the exit code only giving the reason.
tt shown line 0:0 >/dev/null
check "a line press reading another file than the one shown: not changed, said, the file left as it was" "$(ipc line add | grep -c 'another file than the one shown'),$(ipc line state),$(cmp -s "$dir/lnf-before" "$lnf" && echo same)" "1,none,same"
check "...bound to the file shown when it was pressed, even with a read asked for just before it" "$(tt refreshThenLine 0:0 | grep -c 'another file than the one shown'),$(ipc line state),$(cmp -s "$dir/lnf-before" "$lnf" && echo same)" "1,none,same"
printf '%s' "$dir/lnf-before" > "$dir/mv-after"
check "an editor saving its old buffer right after the swap: line add doesn't say added, the line not there" "$(ipc line add | grep -c '^added'),$(ipc line state)" "0,none"
rm -f "$dir/mv-after"; cp "$dir/lnf-before" "$lnf"; settle 0.4
check "line add" "$(ipc line add)" "added"
cp "$lnf" "$dir/lnf-added"
said() { echo $(( $(grep -c 'lists an error in looknfeel.lua' "$dir/calls.txt") - t0 )); }
echo '["'"$lnf"':212: '"'"'<eof>'"'"' expected near '"'"'do'"'"'"]' > "$dir/config-errors"; t0=$(grep -c 'lists an error in looknfeel.lua' "$dir/calls.txt")
tt reloaded >/dev/null; settle 0.8
check "...an error naming looknfeel.lua at the next reload: said, with how to take the lines out, and the file left as it is (round 3)" \
  "$(said),$(grep 'lists an error in looknfeel.lua' "$dir/calls.txt" | grep -c 'tracery line remove'),$(cmp -s "$dir/lnf-added" "$lnf" && echo same)" "1,1,same"
check "...the status says so too" "$(ipc status | jq -r .status | grep -c 'tracery line remove')" "1"
tt reloaded >/dev/null; settle 0.8
check "...said once, not again at every reload with the error" "$(said),$(cmp -s "$dir/lnf-added" "$lnf" && echo same)" "1,same"
check "...line remove puts the file back as it was" "$(ipc line remove),$(cmp -s "$dir/lnf-before" "$lnf" && echo same)" "removed,same"
rm -f "$dir/config-errors"; tt reloaded >/dev/null; settle 0.6
ipc line add >/dev/null; echo '-- mine' >> "$lnf"
echo '["'"$lnf"':213: something"]' > "$dir/config-errors"
tt reloaded >/dev/null; settle 0.8
check "...but an error in a file changed by hand since isn't put down to the line" "$(tail -1 "$lnf"),$(said)" "-- mine,1"
cp "$dir/lnf-before" "$lnf"; rm -f "$dir/config-errors"; tt reloaded >/dev/null; settle 0.6
ipc line add >/dev/null
line_load "$sig"; tt reloaded >/dev/null; settle 0.6
echo '["'"$lnf"':212: an error of its own"]' > "$dir/config-errors"
tt reloaded >/dev/null; settle 0.8
check "...and once a reload showed the line ran, a later error is never taken for its fault" "$(tail -1 "$lnf"),$(said)" "-- <<< tracery <<<,1"
rm -f "$dir/config-errors"; tt reloaded >/dev/null; settle 0.6
# A config-errors read that fails (hyprctl's exit) isn't taken for an empty
# list: the look is applied all the same, and the line just added is still
# checked at the next reload (round 3).
ipc line remove >/dev/null; ipc line add >/dev/null
: > "$dir/configerrors-fails"; tt reloaded >/dev/null; settle 0.8; rm -f "$dir/configerrors-fails"
echo '["'"$lnf"':212: something"]' > "$dir/config-errors"; tt reloaded >/dev/null; settle 0.8
check "a config-errors read that fails isn't an empty list: the line just added is still checked at the next reload (round 3)" "$(said)" "2"
rm -f "$dir/config-errors"; tt reloaded >/dev/null; settle 0.6
# A list asked for at one reload answers that reload only: an answer that
# lands after a later reload the line loaded (the look in) decides nothing.
sig=$(sed -n 's/^  local look = "\(.*\)"$/\1/p' "$lookfile" 2>/dev/null)
echo '["'"$lnf"':212: from before"]' > "$dir/config-errors"; : > "$dir/slow-errors"
tt reloaded >/dev/null; settle 0.3
line_load "$sig"; tt reloaded >/dev/null; settle 2.5
check "a config-errors answer from before a later reload decides nothing: the reload the line loaded stays applied" "$(st .state)" "applied"
rm -f "$dir/config-errors" "$dir/slow-errors"; tt reloaded >/dev/null; settle 0.6
# Helpers whose deadline never fires are settled by their watchdogs (R11):
# the config-errors check after a reload the line didn't load...
a0=$(grep -c 'applying (config reloaded)' "$dir/log.txt")
hang_for configerrors; tt errorsNow >/dev/null; settle 5.6; startable
check "a config-errors check that never answered: after its watchdog, applied as with none listed" "$(( $(grep -c 'applying (config reloaded)' "$dir/log.txt") - a0 ))" "1"
settle 1; tt reloaded >/dev/null; settle 0.6
ipc line remove >/dev/null; settle 0.4
# ...and the state folder at start: a change that needs a backup waits for
# it, and when it never says the folder is private, none is made: no
# backup, no change (R11 review: fail closed).
tt service false >/dev/null; settle 1.2; hang_for 'backups is a link'; tt service true >/dev/null; settle 0.8
check "a state folder step that never answered: a change needing a backup isn't made meanwhile" "$(ipc line add | cut -c1-11),$(ipc line state)" "not changed,none"
settle 7.2; startable
check "...nor after its deadline: the folder was never checked private" "$(ipc line add | cut -c1-11),$(ipc line state)" "not changed,none"
# (That refusal had the step run again; able to start now, it passes, and
# the next try goes: no restart needed. Round 3.)
cp "$cfg" "$dir/cfg-before-retry"
r=; for _ in 1 2 3 4 5 6; do r=$(ipc look calm); [ "$r" = saved ] && break; settle 0.5; done
check "...and that refusal had it checked again: the step able to start, the next try goes (round 3)" "$r" "saved"
cp "$dir/cfg-before-retry" "$cfg"; settle 0.9
tt service false >/dev/null; settle 1.2; tt service true >/dev/null; settle 1.2; tt reloaded >/dev/null; settle 0.8
# A state folder that isn't private (a link to another folder): no backup,
# so no change that needs one, said in the answer (R11 review).
tt service false >/dev/null; settle 1.2
mv "$home/xdg-state/tracery" "$dir/state-real"; chmod 755 "$dir/state-real"; ln -s "$dir/state-real" "$home/xdg-state/tracery"
tt service true >/dev/null; settle 1.2
check "a state folder that's a link: line add refused, the answer says why, and the folder it points to isn't chmodded" "$(ipc line add | grep -c "$home/xdg-state/tracery is a link"),$(ipc line state),$(stat -c %a "$dir/state-real")" "1,none,755"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9; cp "$cfg" "$dir/cfg-own"
check "...and a look over one's own settings: refused for that reason, the settings untouched" \
  "$(ipc look calm | grep -c "^not saved: your own settings would be copied first, and Tracery keeps no backups in .*: .* is a link"),$(cmp -s "$dir/cfg-own" "$cfg" && echo same)" "1,same"
chmod 700 "$dir/state-real"
tt service false >/dev/null; settle 1.2
rm "$home/xdg-state/tracery"; mv "$dir/state-real" "$home/xdg-state/tracery"
tt service true >/dev/null; settle 1.2; tt reloaded >/dev/null; settle 0.6
# The runtime folder: nothing is handed to Hyprland until it's checked
# private (a slow check, here 3 s: a flock stand-in), and nothing at all
# when it isn't (R11 review).
real_flock=$(command -v flock)
printf '#!/bin/sh\nsleep 3\nexec %s "$@"\n' "$real_flock" > "$dir/bin/flock"; chmod +x "$dir/bin/flock"
tt service false >/dev/null; settle 1.2
n=$(evals); tt service true >/dev/null; settle 1.5
w=$(( $(evals) - n )); settle 3.5
check "an apply waits for the runtime folder's check, then goes" "$w,$([ $(( $(evals) - n )) -ge 1 ] && echo sent)" "0,sent"
rm -f "$dir/bin/flock"
tt service false >/dev/null; settle 1.2
chmod 755 "$dir/run"; n=$(evals); r0=$(grep -c "isn't private to you" "$dir/calls.txt"); { cat "$lookfile" 2>/dev/null || echo absent; } > "$dir/look-before"
# (Started with nothing set and no record: the path that writes the line's
# file without an eval, "nothing to apply", must not write it either.)
printf '{}\n' > "$cfg"; mv "$dir/run/tracery/state" "$dir/state-aside"
tt service true >/dev/null; settle 1.5
printf '{"motion": {"moves": "spring", "workspaces": "fade"}}\n' > "$cfg"; settle 0.9
check "a runtime folder that isn't private: nothing applied, no look file written, said once" \
  "$(( $(evals) - n )),$(st .state),$({ cat "$lookfile" 2>/dev/null || echo absent; } | cmp -s "$dir/look-before" - && echo untouched),$(( $(grep -c "isn't private to you" "$dir/calls.txt") - r0 ))" "0,error,untouched,1"
# (Here, with the runtime folder refused: an earlier release's line with
# the state folder refused too is replaced without a copy, and that's said.
# Round 4.)
tt service false >/dev/null; settle 1.2; cp "$lnf" "$dir/lnf-around"; chmod 777 "$home/xdg-state"
node -e 'const L=require(process.argv[1]); const fs=require("fs"); const t=fs.readFileSync(process.argv[2],"utf8"); fs.writeFileSync(process.argv[2], (L.state(t)==="ours" ? L.remove(t).text : t) + L.OLD_BLOCKS[1])' "$repo/src/StartupLine.js" "$lnf"
u0=$(grep -c "Tracery updated its line in looknfeel.lua" "$dir/calls.txt")
tt service true >/dev/null; settle 1.5
check "an earlier release's line with both folders refused: no copy can be kept, so it's left, and that's said (round 5)" \
  "$(grep -c 'if h then h:close(); dofile(f) end' "$lnf"),$(( $(grep -c "Tracery updated its line in looknfeel.lua" "$dir/calls.txt") - u0 )),$(ipc status | jq -r .startupLine | grep -c 'no copy of')" "1,0,1"
chmod 700 "$home/xdg-state"; cp "$dir/lnf-around" "$lnf"
tt service false >/dev/null; settle 1.2; chmod 700 "$dir/run"; mv "$dir/state-aside" "$dir/run/tracery/state"
mv "$dir/run/tracery" "$dir/tracery-real"; chmod 755 "$dir/tracery-real"; ln -s "$dir/tracery-real" "$dir/run/tracery"; n=$(evals)
tt service true >/dev/null; settle 1.5
check "...nor when Tracery's folder in it is a link, and the folder it points to isn't chmodded" "$(( $(evals) - n )),$(st .state),$(stat -c %a "$dir/tracery-real")" "0,error,755"
chmod 700 "$dir/tracery-real"; rm -f "$dir/tracery-real/lock"; q=$(( $(calls 'hyprctl repl') + $(calls 'hyprctl reload') ))
tt service false >/dev/null; settle 1.2
check "...and turned off, the teardown does nothing: no lock made through the link, Hyprland not asked (round 3)" \
  "$([ -e "$dir/tracery-real/lock" ] && echo lock-made || echo untouched),$(( $(calls 'hyprctl repl') + $(calls 'hyprctl reload') - q ))" "untouched,0"
rm "$dir/run/tracery"; mv "$dir/tracery-real" "$dir/run/tracery"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"
tt service true >/dev/null; settle 1.5; tt reloaded >/dev/null; settle 0.6
# The folder swapped for a link while Tracery runs: the teardown checks it
# again and opens nothing through it (round 3).
mv "$dir/run/tracery" "$dir/tracery-real"; ln -s "$dir/tracery-real" "$dir/run/tracery"
rm -f "$dir/tracery-real/lock"; cp "$dir/tracery-real/running" "$dir/running-before"
tt service false >/dev/null; settle 1.2
check "the runtime folder swapped for a link mid-session: the teardown opens nothing through it (round 3)" \
  "$([ -e "$dir/tracery-real/lock" ] && echo lock-made || echo no-lock),$(cmp -s "$dir/running-before" "$dir/tracery-real/running" && echo marker-kept)" "no-lock,marker-kept"
rm "$dir/run/tracery"; mv "$dir/tracery-real" "$dir/run/tracery"
# A linked lock or marker in the folder: refused at start, as a folder
# that isn't private (round 3).
for f in lock running; do
  rm -f "$dir/run/tracery/$f"; echo keep > "$dir/elsewhere"; ln -s "$dir/elsewhere" "$dir/run/tracery/$f"; n=$(evals)
  tt service true >/dev/null; settle 1.5
  check "a linked $f in the runtime folder: refused at start, nothing applied, the file it leads to untouched (round 3)" \
    "$(( $(evals) - n )),$(st .state),$(cat "$dir/elsewhere")" "0,error,keep"
  tt service false >/dev/null; settle 1.2; rm -f "$dir/run/tracery/$f"
done
# The lock held elsewhere past the 2 s wait: the marker is never written,
# nor read and removed, without it (round 3).
flock "$dir/run/tracery/lock" sleep 5 & holder=$!; sleep 0.3
echo "old-marker 1" > "$marker"; n=$(evals)
tt service true >/dev/null; settle 3
check "the runtime folder's lock held elsewhere past the wait: no marker written, nothing applied, the reason said (round 3)" \
  "$(cat "$marker"),$(( $(evals) - n )),$(st .state),$(st .status | grep -c 'take the lock')" "old-marker 1,0,error,1"
wait "$holder"; tt service false >/dev/null; settle 1.2; rm -f "$marker"
tt service true >/dev/null; settle 1.5
flock "$dir/run/tracery/lock" sleep 5 & holder=$!; sleep 0.3; m0=$(cat "$marker")
tt service false >/dev/null; settle 3
check "...turned off while it's held: the marker is left as it is" "$(cat "$marker")" "$m0"
wait "$holder"; settle 2.5; rm -f "$marker"
tt service true >/dev/null; settle 1.5; tt reloaded >/dev/null; settle 0.6
# A check that never answers (its deadline didn't fire): settled by its
# watchdog, as not private.
tt service false >/dev/null; settle 1.2
hang_for '(timeout)'; n=$(evals)
tt service true >/dev/null; settle 8.6; startable
check "a runtime folder check that never answered: settled by its watchdog, nothing applied" "$(( $(evals) - n )),$(st .state)" "0,error"
tt service false >/dev/null; settle 1.2; tt service true >/dev/null; settle 1.5; tt reloaded >/dev/null; settle 0.6
# The runtime folder deleted while Tracery runs: the next apply would make
# it again, open and with no marker. The marker's gone, so it's checked
# again first, the marker put back, and the look applied after (round 3).
rm -rf "$dir/run/tracery"; n=$(evals)
printf '{"motion": {"moves": "spring", "workspaces": "fade"}}\n' > "$cfg"; settle 1.5
check "the runtime folder deleted mid-session: checked again (private, the marker back), then the look applied (round 3)" \
  "$(stat -c %a "$dir/run/tracery"),$([ -s "$dir/run/tracery/running" ] && echo marker),$([ $(( $(evals) - n )) -ge 1 ] && echo sent)" "700,marker,sent"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9; tt reloaded >/dev/null; settle 0.6
# A setgid XDG_RUNTIME_DIR (2700): still owner-only (round 3).
tt service false >/dev/null; settle 1.2; chmod 2700 "$dir/run"; n=$(evals)
tt service true >/dev/null; settle 1.5
check "a setgid XDG_RUNTIME_DIR (2700): still private, the look applied (round 3)" "$(st .state),$([ $(( $(evals) - n )) -ge 1 ] && echo sent)" "applied,sent"
tt service false >/dev/null; settle 1.2; chmod 700 "$dir/run"; tt service true >/dev/null; settle 1.5; tt reloaded >/dev/null; settle 0.6
# No XDG_RUNTIME_DIR at all: no other folder stands in (R11 review). A
# second shell on the same files, briefly, without it.
# (The same shell has relative XDG_CONFIG_HOME and XDG_STATE_HOME, run from
# a folder of its own: the XDG spec says to ignore relative values, so
# Tracery's folders fall back to HOME's, and nothing is made where it runs.
# Round 3.) Its XDG_RUNTIME_DIR is relative too, so Tracery has none, while
# Quickshell itself, which takes the value as it is, keeps its instance
# folder in the scratch one: unset, Quickshell would default to the real
# /run/user/<uid>.
n=$(evals); mkdir -p "$dir/cwd"; mkdir -m 700 "$dir/nort-run"; rm -rf "$home/.local/state/tracery"
(cd "$dir/cwd" && exec env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u QT_QPA_PLATFORMTHEME XDG_RUNTIME_DIR=../nort-run DBUS_SESSION_BUS_ADDRESS="$SEALED_BUS" HOME="$home" XDG_CONFIG_HOME="rel-config" XDG_STATE_HOME="rel-state" \
  XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" TRACERY_TAKEOVER_CHECKS=1 \
  QT_QPA_PLATFORM=offscreen timeout 15 qs -p "$dir/cfg") > "$dir/log-nort.txt" 2>&1 &
nort=$!
for _ in $(seq 1 60); do grep -q "XDG_RUNTIME_DIR isn't set" "$dir/log-nort.txt" 2>/dev/null && break; sleep 0.25; done
for _ in $(seq 1 30); do [ -e "$home/.local/state/tracery/backups/.checked" ] && break; sleep 0.1; done
# (Its relative XDG values are on purpose: the seal check reads them as
# outside HOME; the check after this one shows nothing landed outside it.)
check "...that shell is sealed too (the private bus: with no runtime folder, no other bus to fall back on)" "$(sealed_problems "$nort" "$home" "$SEALED_BUS" | grep -v '^XDG_\(CONFIG\|STATE\)_HOME is \[rel-\(config\|state\)\], outside ')" ""
check "...its Quickshell's instance folder is the scratch one, none in the real runtime folder" \
  "$([ -d "$dir/nort-run/quickshell" ] && echo scratch),$(for l in "$SEALED_REAL_RUNTIME"/quickshell/by-id/*/instance.lock; do tr -d '\0' < "$l" 2>/dev/null | grep -q -F "$dir/cfg" && echo "$l"; done | wc -l)" "scratch,0"
kill "$nort" 2>/dev/null; wait "$nort" 2>/dev/null
check "no XDG_RUNTIME_DIR: nothing applied, said, and nothing written in ~/.cache" \
  "$(( $(evals) - n )),$(grep -c "XDG_RUNTIME_DIR isn't set" "$dir/log-nort.txt"),$(ls "$home/.cache" | grep -c tracery)" "0,1,0"
check "relative XDG_CONFIG_HOME and XDG_STATE_HOME are ignored: HOME's folders used, nothing made where the shell runs (round 3)" \
  "$(ls -A "$dir/cwd" | wc -l),$(stat -c %a "$home/.local/state/tracery" 2>/dev/null)" "0,700"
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

# Notifications carry Tracery's own words only: a notification is a process
# argument (notify-send's), which every account can read; Hyprland's message
# and settings values stay in the status (marketplace review).
printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"; settle 0.9
echo 'error: hl.window_rule: chrome-SECRETHOST.example.com rejected' > "$dir/reply-eval"
printf '{"motion": {"moves": "spring", "workspaces": "fade"}}\n' > "$cfg"; settle 0.9
check "a refused look: the status has Hyprland's message, the notification doesn't" "$(st .status | grep -c SECRETHOST),$(grep -c SECRETHOST "$dir/calls.txt")" "1,0"
rm -f "$dir/reply-eval"; tt reloaded >/dev/null; settle 0.6
p0=$(grep -c "settings file has a problem" "$dir/calls.txt")
printf '{"apps": [{"class": "SECRETAPP\\u0001x"}]}\n' > "$cfg"; settle 0.9
check "a settings problem: said, but the notification doesn't quote the value" "$(( $(grep -c "settings file has a problem" "$dir/calls.txt") - p0 )),$(grep -c SECRETAPP "$dir/calls.txt")" "1,0"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9; tt reloaded >/dev/null; settle 0.6

# --- an update not yet live -------------------------------------------------
# The manifest says another version than the service compiled in: said
# once ("restart the shell to finish"), and in status.
u0=$(grep -c "Tracery 9.9.9 is installed" "$dir/calls.txt")
a=$(tt newerManifest 9.9.9); settle 0.6; b=$(ipcraw status | jq -r .restartNeeded); tt newerManifest "" >/dev/null; tt newerManifest 9.9.9 >/dev/null; settle 0.6
check "an update the shell hasn't restarted for: said once, restart the shell, and in status" "$a,$b,$(( $(grep -c "Tracery 9.9.9 is installed" "$dir/calls.txt") - u0 )),$(grep "Tracery 9.9.9 is installed" "$dir/calls.txt" | grep -c 'omarchy restart shell')" "9.9.9,9.9.9,1,1"
tt newerManifest "" >/dev/null
check "...its own version: nothing to restart for" "$(ipcraw status | jq -r .restartNeeded)" ""
# A notice said once that didn't get through (notify-send failed) is said
# at its next occasion.
u0=$(grep -c "Tracery 9.9.8 is installed" "$dir/calls.txt"); : > "$dir/notify-fails"
tt newerManifest 9.9.8 >/dev/null; settle 0.6; tt newerManifest "" >/dev/null; tt newerManifest 9.9.8 >/dev/null; settle 0.6; tt newerManifest "" >/dev/null
check "...a notice that didn't get through is said again at its next occasion" "$(( $(grep -c "Tracery 9.9.8 is installed" "$dir/calls.txt") - u0 ))" "2"
rm -f "$dir/notify-fails"

# --- every file through a bounded read, every write through a helper -------
# (The marketplace's rule: a pipe, a device or a huge file read whole in the
# shell would stall every bar.) For each file Tracery reads: a FIFO, a link
# to /dev/zero, a folder, a file over its limit, NUL bytes; the shell keeps
# answering, and each read fails within its deadline. A stand-in dd slows a
# read on purpose: slow-dd (tracery.json, past the 3 s deadline, once;
# twice with slow-dd-again), busy-dd (tracery.json, 1 s, once), slow-record (the record: read, then
# held a moment), slow-line (looknfeel.lua, once).
printf '#!/bin/sh\ncase "$*" in *tracery.json*) if [ -e "%s/slow-dd" ]; then rm -f "%s/slow-dd"; [ -e "%s/slow-dd-again" ] && /usr/bin/mv "%s/slow-dd-again" "%s/slow-dd"; sleep 4; elif [ -e "%s/busy-dd" ]; then rm -f "%s/busy-dd"; sleep 1; fi ;; esac\ncase "$*" in *run/tracery/state*) if [ -e "%s/slow-record" ]; then rm -f "%s/slow-record"; /usr/bin/dd "$@"; s=$?; sleep 1; exit $s; fi ;; esac\ncase "$*" in *looknfeel.lua*) if [ -e "%s/slow-line" ]; then rm -f "%s/slow-line"; sleep 0.8; fi ;; esac\nexec /usr/bin/dd "$@"\n' "$dir" "$dir" "$dir" "$dir" "$dir" "$dir" "$dir" "$dir" "$dir" "$dir" "$dir" > "$dir/bin/dd"; chmod +x "$dir/bin/dd"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9; cp "$cfg" "$dir/cfg-good"
# The shell still answers (a file read whole in it would stall it for good;
# 10 s leaves room for a busy machine).
answers() { XDG_RUNTIME_DIR="$dir/run" timeout 10 qs ipc -p "$dir/cfg" --any-display call tracery status >/dev/null 2>&1 && echo 1 || echo 0; }
for kind in fifo zero folder big nul; do
  rm -f "$cfg"
  case $kind in fifo) mkfifo "$cfg" ;; zero) ln -s /dev/zero "$cfg" ;; folder) mkdir "$cfg" ;; big) head -c 300000 /dev/zero | tr '\0' ' ' > "$cfg" ;; nul) printf '{"motion": {"moves": "\0spring"}}\n' > "$cfg" ;; esac
  settle 0.8; ipcraw apply >/dev/null; settle 0.8
  want=$(case $kind in fifo|zero|folder) echo "isn't a regular file" ;; big) echo "over 256 KB" ;; nul) echo "valid JSON" ;; esac)
  check "tracery.json as a $kind: the shell answers, said ($want), the look kept, nothing saved over it" \
    "$(answers),$(st .problem | grep -c "$want"),$(st .moves),$(ipcraw set motion.open '"fade"' | cut -c1-9)" "1,1,spring,not saved"
  rm -rf "$cfg"; cp "$dir/cfg-good" "$cfg"; settle 0.9
done
check "...put right, it's read again" "$(st .problem),$(st .moves)" ",spring"
# A byte-order mark (an editor's): read as JSON, and a save leaves it out.
{ printf '\357\273\277'; cat "$dir/cfg-good"; } > "$cfg"; settle 0.9
check "tracery.json with a byte-order mark: read; a save goes, leaving the mark out" "$(st .problem),$(ipc set motion.open '"fade"'),$(head -c 1 "$cfg")" ',saved,{'
cp "$dir/cfg-good" "$cfg"; settle 0.9
# Created empty, then written in place: the watch sees the write, and the
# empty moment is never the settings.
rm -f "$cfg"; settle 0.6; : > "$cfg"; sleep 0.1; printf '{"motion": {"moves": "spring", "open": "grow"}}\n' >> "$cfg"; settle 1
check "tracery.json created empty, then written in place: read once it's written" "$(st .open),$(st .problem)" "grow,"
# A read past its deadline is tried once more before it counts (a busy
# login): nothing said, the change taken.
p0=$(grep -c "settings file has a problem" "$dir/calls.txt"); : > "$dir/slow-dd"
printf '{"motion": {"moves": "spring", "open": "fade"}}\n' > "$cfg"; settle 8
check "a read of tracery.json past its deadline: tried again 3 s later, nothing said, the change taken" "$(( $(grep -c "settings file has a problem" "$dir/calls.txt") - p0 )),$(st .open)" "0,fade"
# Twice too slow (a busy login): counts as a problem, and the next reload
# reads it again rather than wait for a change to the file.
: > "$dir/slow-dd"; : > "$dir/slow-dd-again"
printf '{"motion": {"moves": "spring", "open": "slide"}}\n' > "$cfg"; settle 9.5
check "a read of tracery.json too slow twice: said as a problem" "$(st .problem | grep -c 'took too long'),$(st .open)" "1,fade"
tt reloaded >/dev/null; settle 1.2
check "...and the next reload reads it again: the problem gone, the change taken" "$(st .problem),$(st .open)" ",slide"
# A save's own read past its deadline: tried once more, then saved.
: > "$dir/slow-dd"
check "a save whose read of tracery.json passed its deadline: read again 3 s later, saved" "$(ipc set motion.open '"grow"'),$(file .motion.open),$(st .saveError)" 'saved,"grow",'
# A file broken after the change was asked for, before the save reads it
# (the watch's read held up here, so Tracery doesn't know yet): the save's
# own read finds the problem, and nothing is written over it.
cp "$cfg" "$dir/cfg-ok"; : > "$dir/busy-dd"; printf '{"motion": {"moves": "spring",}}\n' > "$cfg"; cp "$cfg" "$dir/cfg-broken"; sleep 0.3
check "a file broken just before a save reads it: not saved, the file as it was typed" "$(ipc set motion.open '"fade"' | grep -c '^not saved: .*valid JSON'),$(cmp -s "$dir/cfg-broken" "$cfg" && echo same)" "1,same"
cp "$dir/cfg-ok" "$cfg"; settle 2
# Bytes that aren't UTF-8 in a value Tracery doesn't know: read (the look
# applies), but never saved, since they'd go back as U+FFFD: byte for byte
# or no change.
printf '{"motion": {"moves": "spring"}, "_x": "\377"}\n' > "$cfg"; cp "$cfg" "$dir/cfg-latin"; settle 0.9
check "a tracery.json with bytes that aren't UTF-8: read, but not saved, the file kept byte for byte" "$(st .moves),$(ipc set motion.open '"fade"' | grep -c "^not saved: .*aren't UTF-8"),$(cmp -s "$dir/cfg-latin" "$cfg" && echo same)" "spring,1,same"
cp "$dir/cfg-good" "$cfg"; settle 0.9
# What a change answers at once, and what the status says when it's done.
: > "$dir/busy-dd"; a=$(ipcraw set motion.open '"slide"'); b=$(ipcraw status | jq -r .busy); settle 1.6
check "set answers saving; status: busy, then the outcome" "$a,$b,$(ipcraw status | jq -c '[.busy, .lastChange]')" 'saving,true,[false,{"what":"set motion.open","answer":"saved"}]'
check "...refusals Tracery can tell without the file, at once: an unknown setting, a bad value, an unknown look" \
  "$(ipcraw set motion.wobble 1 | cut -c1-9),$(ipcraw set motion.duration 9 | cut -c1-9),$(ipcraw look sparkly | cut -c1-9)" "not saved,not saved,not saved"
check "...line and menu changes answer adding or removing" "$(ipcraw line add),$(sleep 1; ipcraw line remove),$(sleep 1; ipcraw menu add),$(sleep 1; ipcraw menu remove)" "adding,removing,adding,removing"
settle 1
# Changes queued in one tick land in the order they were made: the later
# open style over the earlier one, a look worn after a slider over it.
said=$(ttraw inOrder); for _ in $(seq 100); do [ "$(st .busy)" = false ] && break; sleep 0.1; done
# (A look worn before the glow's range was set would have lost its name.)
check "changes made in one tick land in order: the look worn after the others is the one on" "$said,$(file .look)" 'saving,"calm"'
cp "$dir/cfg-good" "$cfg"; settle 0.9
# A save that would make the file bigger than Tracery reads back (a compact
# file of unknown keys under 256 KB pretty-prints over it): refused, the
# file kept.
python3 -c 'import json; print(json.dumps({"motion": {"moves": "spring"}, "zz": {"k%d" % i: [i, i] for i in range(11000)}}, separators=(",", ":")))' > "$cfg"; cp "$cfg" "$dir/cfg-compact"; settle 1
check "a tracery.json save that would land past 256 KB: refused, the file kept" \
  "$([ "$(stat -c %s "$cfg")" -lt 262144 ] && echo under),$(st .problem),$(ipc set motion.open '"fade"' | grep -c 'would be over 256 KB'),$(cmp -s "$dir/cfg-compact" "$cfg" && echo same)" "under,,1,same"
cp "$dir/cfg-good" "$cfg"; settle 0.9
check "...and a smaller one saves after it" "$(ipc set motion.open '"fade"'),$(st .saveError)" "saved,"
# Another program saving tracery.json between Tracery's read and its swap:
# that save is put back, read again, and the change goes on top of it.
: > "$dir/mv-meddle-json"
check "a save landing between Tracery's read and its swap of tracery.json: kept, the change on top of it" "$(ipc set motion.open '"grow"'),$(file '[._saved, .motion.open]')" 'saved,["meanwhile","grow"]'
rm -f "$dir/mv-second"; cp "$dir/cfg-good" "$cfg"; settle 0.9
: > "$dir/mv-noexchange"
check "...a disk that can't swap files atomically: not saved (a plain replace could lose another program's save), the file kept" "$(ipc set motion.open '"grow"' | grep -c "can't swap files atomically"),$(cmp -s "$dir/cfg-good" "$cfg" && echo same)" "1,same"
rm -f "$dir/mv-noexchange"
check "...and saved once it can (owner-only: it lists app classes)" "$(ipc set motion.open '"grow"'),$(stat -c %a "$cfg")" "saved,600"
cp "$dir/cfg-good" "$cfg"; settle 0.9
# A clean save keeps the version it replaced beside the file, never
# deleted (a program still writing into it would lose that write): one more
# .tracery.json.kept-* each save, holding the file as it was.
cdir=$(dirname "$cfg"); n0=$(ls -A "$cdir" | grep -c '^\.tracery\.json\.kept-'); cp "$cfg" "$dir/cfg-was"
ls -A "$cdir" | grep '^\.tracery\.json\.kept-' | sort > "$dir/kept-before"
ipc set motion.open '"fade"' >/dev/null
newest=$(ls -A "$cdir" | grep '^\.tracery\.json\.kept-' | sort | comm -13 "$dir/kept-before" - | head -1)
check "a clean save: the file it replaced kept beside it, as it was, owner-only, nothing removed" "$(( $(ls -A "$cdir" | grep -c '^\.tracery\.json\.kept-') - n0 )),$(cmp -s "$dir/cfg-was" "$cdir/$newest" && echo same)" "1,same"
check "...the file the save made is the one shown now (the read back must be it)" "$(st .settingsFile)" "$(stat -L -c %d:%i "$cfg")"
cp "$dir/cfg-good" "$cfg"; settle 0.9
# tracery.json a link re-pointed to another file with the same bytes while
# a save is under way: written to neither, never retried onto the new one,
# every change waiting dropped, and the new file is what shows.
cp "$cfg" "$dir/cfg-a"; cp "$cfg" "$dir/cfg-b"; rm -f "$cfg"; ln -s "$dir/cfg-a" "$cfg"; settle 0.9
x0=$(calls 'mv --exchange'); printf '%s %s' "$cfg" "$dir/cfg-b" > "$dir/help-repoint"
a=$(ipc set motion.open '"slide"')
check "tracery.json re-pointed to another file mid-save (the same bytes): not saved, said as another file, neither file changed" "$(grep -c "another file" <<< "$a"),$(cmp -s "$dir/cfg-a" "$dir/cfg-good" && echo a),$(cmp -s "$dir/cfg-b" "$dir/cfg-good" && echo b)" "1,a,b"
check "...never retried onto it (the exchange there and back, nothing more), and that file is what shows" "$(( $(calls 'mv --exchange') - x0 )),$(st .settingsFile)" "2,$(stat -L -c %d:%i "$dir/cfg-b")"
rm -f "$cfg" "$dir/help-repoint"; cp "$dir/cfg-good" "$cfg"; settle 0.9
# A save whose own read finds another file than the one the settings shown
# came from: the change was meant for that one, so it's dropped and the
# file read is shown (the next change is the user's).
tt shown settings 0:0 >/dev/null; x0=$(calls 'mv --exchange')
a=$(ipc set motion.open '"slide"')
check "a save reading another file than the one shown: not saved, said, nothing swapped, that file shown now" "$(grep -c "another file than the one shown" <<< "$a"),$(( $(calls 'mv --exchange') - x0 )),$(file .motion.open),$(st .settingsFile)" "1,0,null,$(stat -L -c %d:%i "$cfg")"
# The wider race: another program saving tracery.json after Tracery's read
# but before its check (exit 8): read again, the change on top of it.
printf '%s' "$cfg" > "$dir/help-meddle-json"
check "a save landing before Tracery's check of tracery.json: read again, the change on top of it" "$(ipc set motion.open '"slide"'),$(file '[._saved, .motion.open]')" 'saved,["before","slide"]'
rm -f "$dir/help-meddle-json"; cp "$dir/cfg-good" "$cfg"; settle 0.9
# An edit landing right after Tracery's save, while the save is still
# finishing (the watch's read waits for it): read once the save ends.
printf '{"motion": {"moves": "spring", "open": "grow"}, "_saved": "after"}\n' > "$dir/cfg-after"; printf '%s' "$dir/cfg-after" > "$dir/mv-after"
check "an edit landing just after Tracery's save: read once the save ends" "$(ipc set motion.open '"slide"' >/dev/null; settle 1; st .open),$(file ._saved)" 'grow,"after"'
rm -f "$dir/mv-after"; cp "$dir/cfg-good" "$cfg"; settle 0.9
# A save stopped by its deadline right after the exchange: its last line is
# lost with the group, so the file left is one Tracery couldn't check, and
# said as such, not as another program's save.
k0=$(grep -c "settings save didn't finish" "$dir/calls.txt"); o0=$(grep -c "kept another program's save to its settings" "$dir/calls.txt"); : > "$dir/mv-hang"
a=$(ipc set motion.open '"slide"'); left=$(ipcraw status | jq -r .settingsKept)
check "a tracery.json save stopped by its deadline: not counted as saved, said as a file Tracery couldn't check, where it is" \
  "$(cut -c1-9 <<< "$a"),$(( $(grep -c "settings save didn't finish" "$dir/calls.txt") - k0 )),$(( $(grep -c "kept another program's save to its settings" "$dir/calls.txt") - o0 )),$(case "$left" in "$(dirname "$cfg")"/.tracery-*) [ -f "$left" ] && echo there ;; esac)" "not saved,1,0,there"
rm -f "$left" "$dir/mv-hang"; cp "$dir/cfg-good" "$cfg"; settle 0.9
# looknfeel.lua and the menu file, the same ways.
cp "$lnf" "$dir/lnf-aside"; cp "$menufile" "$dir/menu-aside" 2>/dev/null || printf '{\n}\n' > "$dir/menu-aside"
for kind in fifo zero folder big nul; do
  for f in "$lnf" "$menufile"; do
    rm -rf "$f"
    case $kind in fifo) mkfifo "$f" ;; zero) ln -s /dev/zero "$f" ;; folder) mkdir "$f" ;; big) head -c 1100000 /dev/zero | tr '\0' '-' > "$f" ;; nul) printf '{\n  \0\n}\n' > "$f" ;; esac
  done
  settle 0.8
  want=$(case $kind in fifo|zero|folder) echo "isn't a regular file" ;; big) echo "over 1 MB" ;; nul) echo "can't write back" ;; esac)
  state=$([ $kind = nul ] && echo "none none" || echo "unreadable unreadable")
  check "looknfeel.lua and the menu file as a $kind: the shell answers, line and menu add refused ($want), nothing written" \
    "$(answers),$(ipc line add | grep -c "$want"),$(ipc menu add | grep -c "$want"),$(ipc line state) $(ipc menu state)" "1,1,1,$state"
  rm -rf "$lnf" "$menufile"
done
cp "$dir/lnf-aside" "$lnf"; cp "$dir/menu-aside" "$menufile"; settle 0.6
# A change that would push the file past what Tracery reads: refused.
head -c $((1048576 - 1024)) /dev/zero | tr '\0' '-' > "$lnf"; cp "$lnf" "$dir/lnf-near"
{ printf '//'; head -c $((1048576 - 100)) /dev/zero | tr '\0' 'x'; printf '\n{\n}\n'; } > "$menufile"; cp "$menufile" "$dir/menu-near"; settle 0.6
check "a looknfeel.lua 1 KB under 1 MB and line add: refused (it would be over), the file kept" "$(ipc line add | grep -c 'would be over 1 MB'),$(cmp -s "$dir/lnf-near" "$lnf" && echo same)" "1,same"
check "...a menu file just under it and menu add too" "$(ipc menu add | grep -c 'would be over 1 MB'),$(cmp -s "$dir/menu-near" "$menufile" && echo same)" "1,same"
cp "$dir/lnf-aside" "$lnf"; cp "$dir/menu-aside" "$menufile"
# Created empty, then written in place: the watch reads it again.
rm -f "$lnf"; settle 0.4; : > "$lnf"; settle 0.3; { cat "$dir/lnf-before"; node -e 'process.stdout.write(require(process.argv[1]).BLOCK)' "$repo/src/StartupLine.js"; } >> "$lnf"; settle 0.6
check "looknfeel.lua created empty, then written in place: its line read once it's there" "$(ipc line state)" "ours"
cp "$dir/lnf-aside" "$lnf"; settle 0.4
# shell.json (Omarchy's, read for the --enable warning): unreadable in any
# of these ways counts as listed (no warning), never as a stall.
sj="$home/.config/omarchy/shell.json"; printf '{ "plugins": [] }\n' > "$sj"; settle 0.6
check "shell.json without Tracery in plugins: the warning" "$(st .warn)" "true"
for kind in fifo zero folder big; do
  rm -rf "$sj"
  case $kind in fifo) mkfifo "$sj" ;; zero) ln -s /dev/zero "$sj" ;; folder) mkdir "$sj" ;; big) { printf '{ "plugins": [], "pad": "'; head -c 2200000 /dev/zero | tr '\0' x; printf '" }\n'; } > "$sj" ;; esac
  settle 0.8; tt panelOpens >/dev/null; settle 0.6
  check "shell.json as a $kind: the shell answers, no warning (unread counts as listed)" "$(answers),$(st .warn)" "1,false"
done
rm -rf "$sj"
# The record of the last load: unreadable is unknown, never "nothing in
# Hyprland", so an empty look isn't skipped on its strength.
printf '{}\n' > "$cfg"; settle 0.9; tt reloaded >/dev/null; settle 0.6
for kind in fifo zero folder big; do
  rec="$dir/run/tracery/state"; rm -rf "$rec"
  case $kind in fifo) mkfifo "$rec" ;; zero) ln -s /dev/zero "$rec" ;; folder) mkdir "$rec" ;; big) { printf 'plugin - 0 0 %s ok\napplied 0\n' "$(date +%s)"; head -c 70000 /dev/zero | tr '\0' x; } > "$rec" ;; esac
  n=$(evals); tt reloaded >/dev/null; settle 0.8
  check "the record as a $kind: the shell answers; unknown, so the empty look is sent, not skipped" "$(answers),$(( $(evals) - n ))" "1,1"
  rm -rf "$rec"
done
n=$(evals); tt reloaded >/dev/null; settle 0.8
check "...no record at all: nothing in Hyprland, so the empty look is skipped" "$(( $(evals) - n ))" "0"
printf 'plugin - 0 0 %s ok\napplied 0\n' "$(date +%s)" > "$dir/run/tracery/state"; n=$(evals); tt reloaded >/dev/null; settle 0.8
check "...a record saying the last look set nothing: nothing in Hyprland either, the empty look skipped" "$(( $(evals) - n ))" "0"
rm -f "$dir/run/tracery/state"
# A read of the record that started before a reload is never used to judge
# it: the reload's line load (a count ahead, the current look) is seen by
# the read asked for after it, so nothing is sent for it.
printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"; settle 0.9; tt reloaded >/dev/null; settle 0.6
sig=$(sed -n 's/^  local look = "\(.*\)"$/\1/p' "$lookfile" 2>/dev/null)
n=$(evals); : > "$dir/slow-record"; tt reloaded >/dev/null; sleep 0.4; line_load "$sig"; tt reloaded >/dev/null; settle 2
check "a reload judged only with a read of the record from after it: the first applied, the line's load not taken for nothing" "$(( $(evals) - n ))" "1"
# A new copy takes the record's counts at its start: a load by the line
# after it started (a count ahead, the current look) is the line's.
tt service false >/dev/null; settle 1.2; tt service true >/dev/null; settle 1.5
n=$(evals); line_load "$sig"; tt reloaded >/dev/null; settle 0.8
check "a line's load after a new copy started: taken for the line's (its counts taken at start), nothing sent" "$(( $(evals) - n ))" "0"
# An answer past its cap counts as no answer (its producer's output capped,
# never collected whole).
head -c 70000 /dev/zero | tr '\0' x > "$dir/reply-eval"; ipc apply >/dev/null; settle 1
check "a hyprctl answer over 64 KB: counted as no answer" "$(st .state),$(st .status)" "error,Hyprland didn't answer"
rm -f "$dir/reply-eval"; tt reloaded >/dev/null; settle 0.6
# Hyprland's error list over its cap counts as unread (unknown, not
# empty): with the line in place and not run, the look is applied, and a
# line just added stays to be checked.
ipc line add >/dev/null; rm -f "$dir/run/tracery/state"
python3 -c 'import json; print(json.dumps(["looknfeel.lua:1: " + "x" * 300000]))' > "$dir/config-errors"; n=$(evals)
tt reloaded >/dev/null; settle 0.8
check "Hyprland's error list over 256 KB: unread, so the look is applied (never taken for errors listed)" "$(( $(evals) - n )),$(st .state)" "1,applied"
rm -f "$dir/config-errors"; ipc line remove >/dev/null; tt reloaded >/dev/null; settle 0.6
# A reload that takes something away goes only once look.lua is emptied
# (the line would load the old look back): its write held up here (the
# read of looknfeel.lua it makes first).
printf '{"motion": {"moves": "spring", "workspaces": "slide"}}\n' > "$cfg"; settle 0.9; tt reloaded >/dev/null; settle 0.6
rm -f "$dir/look-at-reload"; echo 'error: tracery: reload needed' > "$dir/reply-eval"; : > "$dir/slow-line"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 2.2; rm -f "$dir/reply-eval"
check "a reload that takes something away: look.lua emptied before it goes, even when its write is slow" "$([ -f "$dir/look-at-reload" ] && grep -c '{ key = "' "$dir/look-at-reload")" "0"
tt reloaded >/dev/null; settle 0.6
# Tracery's own folders swapped for a link mid-session: nothing written
# through it (tracery-write checks the folder at every write).
mv "$dir/run/tracery" "$dir/tracery-real"; ln -s "$dir/tracery-real" "$dir/run/tracery"; cp "$dir/tracery-real/apply.lua" "$dir/apply-before"; n=$(evals)
printf '{"motion": {"moves": "spring", "workspaces": "fade"}}\n' > "$cfg"; settle 1.5
check "the runtime folder swapped for a link mid-session: nothing written through it, nothing applied, said" \
  "$(cmp -s "$dir/apply-before" "$dir/tracery-real/apply.lua" && echo same),$(( $(evals) - n )),$(st .state)" "same,0,error"
rm "$dir/run/tracery"; mv "$dir/tracery-real" "$dir/run/tracery"; tt service false >/dev/null; settle 1.2; tt service true >/dev/null; settle 1.5; tt reloaded >/dev/null; settle 0.6
bk="$home/xdg-state/tracery/backups"; mv "$bk" "$dir/backups-other"; ln -s "$dir/backups-other" "$bk"; f0=$(ls -A "$dir/backups-other" | wc -l)
check "the backups folder swapped for a link mid-session: no backup written through it, no change" "$(ipc line add | cut -c1-11),$(ls -A "$dir/backups-other" | wc -l),$(cmp -s "$dir/lnf-aside" "$lnf" && echo same)" "not changed,$f0,same"
rm "$bk"; mv "$dir/backups-other" "$bk"; tt panelOpens >/dev/null; checked
rm -f "$dir/bin/dd"; printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 0.9; tt reloaded >/dev/null; settle 0.6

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
# An unreadable looknfeel.lua is never written (R2 reviewer's survivor):
# write-only (0200), so a read failure taken for an empty file would put
# the block in place of the user's lines.
cp "$home/.config/hypr/looknfeel.lua" "$dir/lnf-before"; chmod 200 "$home/.config/hypr/looknfeel.lua"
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
printf 'plugin - 0 0 %s ok\napplied 0, stood down: anim:windowsMove\n' "$(date +%s)" > "$dir/run/tracery/state"; q=$(calls 'hyprctl repl')
tt service false >/dev/null; settle 0.8
check "turned off when the record says nothing is applied: no repl at all (R2 fit F6)" "$(( $(calls 'hyprctl repl') - q ))" "0"
tt service true >/dev/null; settle 1
printf 'plugin - 4 0 %s ok\napplied 4\n' "$(date +%s)" > "$dir/run/tracery/state"; q=$(calls 'hyprctl repl')
tt service false >/dev/null; settle 0.8
check "...and when it says a look is applied, the repl asks Hyprland" "$(( $(calls 'hyprctl repl') - q ))" "1"
tt service true >/dev/null; settle 1
rm -f "$dir/run/tracery/state"; q=$(calls 'hyprctl repl')
tt service false >/dev/null; settle 0.8
check "...no record in its folder (nothing applied this session): no repl either (R10-S-T1)" "$(( $(calls 'hyprctl repl') - q ))" "0"
tt service true >/dev/null; settle 1
echo 4 > "$dir/hypr-keys"; rm -rf "$dir/run/tracery"; q=$(calls 'hyprctl repl'); r=$(calls 'hyprctl reload')
tt service false >/dev/null; settle 0.8
check "...its runtime folder removed under it: the teardown still runs, asks Hyprland and takes the look off (R10-S-L1)" \
  "$(( $(calls 'hyprctl repl') - q )),$(( $(calls 'hyprctl reload') - r ))" "1,1"
rm -f "$dir/hypr-keys"; tt service true >/dev/null; settle 1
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
echo 4 > "$dir/hypr-keys"; had=$([ -e "$lookfile" ] && [ -e "$dir/run/tracery/apply.lua" ] && echo both)
tt service false >/dev/null; settle 0.8
check "turned off with Tracery's look in Hyprland: a reload gives Omarchy's back" "$(( $(calls 'hyprctl reload') - r ))" "1"
check "...and the files Hyprland would run are gone, look.lua and apply.lua (round 3)" "$had,$([ -e "$lookfile" ] || [ -e "$dir/run/tracery/apply.lua" ] && echo left || echo gone)" "both,gone"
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
check "...and keeps the look files for it (round 3)" "$([ -e "$lookfile" ] && [ -e "$dir/run/tracery/apply.lua" ] && echo kept)" "kept"
rm -f "$dir/hypr-keys"
rm -f "$dir/reply-repl"

# Turned off while Hyprland refuses reloads (its config has a syntax
# error): the look stays, and that's said (R2-F6).
tt service true >/dev/null; settle 1; echo 4 > "$dir/hypr-keys"; : > "$dir/reload-refused"
echo '["hyprland.lua:3: syntax error"]' > "$dir/config-errors"; q=$(calls 'hyprctl repl')
tt service false >/dev/null
# (The teardown runs detached after the service is gone: waited for, up to
# 8 s, not a fixed 1.2 s, which a loaded machine overran.)
for _ in $(seq 1 80); do [ "$(grep -c "Hyprland's config has errors" "$dir/calls.txt")" -ge 1 ] && break; sleep 0.1; done
check "turned off but Hyprland refused the reload: said (read from configerrors)" "$(grep -c "Hyprland's config has errors" "$dir/calls.txt")" "1"
check "...and no repl after the reload, which would empty that list (R5-L1)" "$(( $(calls 'hyprctl repl') - q ))" "1"
rm -f "$dir/reload-refused" "$dir/hypr-keys" "$dir/config-errors"

# Started on a broken file: nothing new applied at all. (A new session:
# nothing of Tracery's in Hyprland, so no status file.)
printf '{nope\n' > "$cfg"; n=$(evals); rm -f "$dir/run/tracery/state"
tt service true >/dev/null; settle 1.2
check "started on a broken file: nothing is applied" "$(st .hasSettings),$(( $(evals) - n ))" "false,0"
check "...and the top-bar icon still shows (it's a way into the panel)" "$(st .iconShown)" "true"
check "...and the line's file holds no look (not an earlier session's: R4-L3)" "$(grep -c 'local steps = {' "$dir/run/tracery/look.lua"),$(grep -c '{ key = "' "$dir/run/tracery/look.lua")" "1,0"
# The same for a file that's there but can't be read (R7-L4).
tt service false >/dev/null; settle 1.2
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; chmod 000 "$cfg"
printf 'local steps = {\n  { key = "anim:windowsMove" },\n}\n' > "$dir/run/tracery/look.lua"
rm -f "$dir/run/tracery/state"
tt service true >/dev/null; settle 1.2
check "started on an unreadable file: the line's file holds no look (not an earlier session's)" "$(grep -c '{ key = "' "$dir/run/tracery/look.lua")" "0"
# (Broken text swapped in whole: a chmod first would fire the watcher on the
# readable spring settings for a moment, and their apply and "good again"
# made the counts below flaky on a busy machine.)
printf '{nope\n' > "$dir/broken.json"; mv -f "$dir/broken.json" "$cfg"; settle 0.6
# The same problem after a plugin reload (a new copy of the service): not
# said again (R7-F2).
# (Hyprland has the look: the record says so, and the line's file holds it.)
settle 0.6; p0=$(grep -c "settings file has a problem" "$dir/calls.txt")
printf 'plugin - 1 0 %s ok\napplied 1\n' "$(date +%s)" > "$dir/run/tracery/state"
printf 'local steps = {\n  { key = "anim:windowsMove" },\n}\n' > "$dir/run/tracery/look.lua"
# (A plugin reload: the new copy's marker is there before the old copy's
# teardown stops waiting for one, so the old copy leaves the look and its
# files to it. Written first here, where the new copy starts later.)
echo "a-newer-copy 1" > "$marker"
tt service false >/dev/null; settle 1.2; tt service true >/dev/null; settle 1.2
check "a broken file at a plugin reload: not notified again by the new copy" "$(( $(grep -c "settings file has a problem" "$dir/calls.txt") - p0 ))" "0"
check "...and while Hyprland has the look, the line's file keeps it (R8-L2)" "$(grep -c '{ key = "' "$dir/run/tracery/look.lua")" "1"
tt reloaded >/dev/null; settle 0.4
check "...not even after a config reload" "$(( $(evals) - n ))" "0"
p0=$(calls 'omarchy-shell shell putBarWidget')
shown=$(tt iconShow | cut -c1-9); settle 0.4   # the put-back is a detached command: let it run
check "icon show while the file is broken: refused, and the widget isn't put back" "$shown,$(( $(calls 'omarchy-shell shell putBarWidget') - p0 ))" "not saved,0"

check "the command's status is JSON" "$(XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call tracery status 2>/dev/null | jq -r .version)" "$(jq -r .version "$repo/manifest.json")"

# A shell restart (Omarchy's: the old shell quits, and the next starts once
# it has exited, often long after Tracery's wait for a new copy): the
# teardown leaves the look files, so the startup line keeps the look until
# the next copy writes its own, even a copy that can't read tracery.json
# (R8-L2). Only a Tracery turned off in a shell that lives on removes them.
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; settle 1.2
printf 'plugin - 1 0 %s ok\napplied 1\n' "$(date +%s)" > "$dir/run/tracery/state"
cp "$lookfile" "$dir/look-before-restart"
XDG_RUNTIME_DIR="$dir/run" qs kill --pid "$qs_pid" >/dev/null 2>&1; wait "$qs_pid" 2>/dev/null; qs_pid=""
settle 1.5
check "a shell restart: the teardown leaves the look files (the shell is gone; the next copy may be slow) (round 3)" \
  "$(grep -c '{ key = "' "$dir/look-before-restart"),$(cmp -s "$dir/look-before-restart" "$lookfile" && echo kept),$([ -e "$dir/run/tracery/apply.lua" ] && echo kept)" "1,kept,kept"
printf '{nope\n' > "$cfg"
launch log-restart.txt
for _ in $(seq 1 60); do [ "$(st .loaded 2>/dev/null)" = "true" ] && break; sleep 0.25; done; settle 1.2
check "...and the next copy, unable to read tracery.json, leaves the look in the line's file (R8-L2)" \
  "$(st .hasSettings),$(cmp -s "$dir/look-before-restart" "$lookfile" && echo kept)" "false,kept"

# Saves batched (R14-6: every save keeps the version it replaced beside
# the file, so one per slider stop piled them up). A shell whose wait for
# changes from outside the panel is 1.5 s (5 s as shipped): a change shows
# and reaches Hyprland at once, the file is written once, after the last.
XDG_RUNTIME_DIR="$dir/run" qs kill --pid "$qs_pid" >/dev/null 2>&1; wait "$qs_pid" 2>/dev/null; qs_pid=""
settle 1
kept() { find "$home/xdg-config/omarchy" -maxdepth 1 -name '.tracery.json.kept-*' | wc -l; }
printf '{"motion": {"moves": "spring"}, "tiled": {"glow": {"enabled": true}}}\n' > "$cfg"
launch log-batch.txt 1500
for _ in $(seq 1 60); do [ "$(st .loaded 2>/dev/null)" = "true" ] && break; sleep 0.25; done; settle 1.2; checked
# No change before the first read of tracery.json (it would be laid over
# Omarchy's defaults): the service as it is until that read, for one call.
early=$(ttraw beforeFirstRead)
check "batched: a change before the first read of tracery.json is refused" "$(grep -c "^not saved: Tracery hasn't read" <<< "$early"),$(st .unsaved),$(file .tiled.glow.range)" "1,0,null"
k0=$(kept); n=$(evals)
ttraw setting tiled.glow.range 11 >/dev/null; ttraw setting tiled.glow.range 12 >/dev/null; ttraw setting motion.open '"fade"' >/dev/null; settle 0.5
check "batched: changes from commands show at once and reach Hyprland, the file waits" \
  "$(st .open),$(st .unsaved),$(file .tiled.glow.range),$(file .motion.open),$([ "$(( $(evals) - n ))" -ge 1 ] && echo applied),$(( $(kept) - k0 ))" "fade,3,null,null,applied,0"
settle 1.8
check "...saved once, a while after the last: one version kept" \
  "$(file .tiled.glow.range),$(file .motion.open),$(st .unsaved),$(( $(kept) - k0 )),$(st .lastChange.answer)" '12,"fade",0,1,saved'
# A look over settings of one's own in the same batch as a change before
# it: one save, and the backup holds those settings with that change.
k0=$(kept)
ttraw setting tiled.glow.range 13 >/dev/null; ttraw look calm >/dev/null; settle 2.2
check "...a look and a change before it: one save, the backup has the change" \
  "$(file .look),$(jq -c .tiled.glow.range "$home/xdg-state/tracery/backups/tracery.json"),$(( $(kept) - k0 ))" '"calm",13,1'
# A key that cycles looks, pressed three times: one save.
k0=$(kept)
ttraw nextLook >/dev/null; ttraw nextLook >/dev/null; ttraw nextLook >/dev/null; settle 0.4; shown=$(st .look); settle 1.8
check "...three presses of nextLook: one save, of the look shown" \
  "$([ "$shown" != calm ] && [ -n "$shown" ] && echo moved),$(file .look),$(( $(kept) - k0 ))" "moved,\"$shown\",1"
# A read while a cycled look waits: the look shown stays (the waiting
# changes are laid over the file's own text, never over memory that
# already shows them: a look cycled twice would move on again).
k0=$(kept)
ttraw nextLook >/dev/null; settle 0.3; shown=$(st .look)
XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call tracery apply >/dev/null 2>&1; settle 0.4
check "...a read while a cycled look waits: the look shown stays" "$(st .look),$(st .unsaved)" "$shown,1"
settle 1.8
check "...and that look is saved" "$(file .look),$(( $(kept) - k0 ))" "\"$shown\",1"
# A read of the unchanged file while a change waits: the change still shows.
ttraw setting tiled.glow.range 14 >/dev/null; settle 0.2
XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call tracery apply >/dev/null 2>&1; settle 0.4
check "...a read of the unchanged file while a change waits: the change still shows" "$(st .range),$(st .unsaved)" "14,1"
settle 1.8
check "...then saved" "$(file .tiled.glow.range),$(st .unsaved)" "14,0"
# A hand edit while a change waits: the change was made over what was
# there before (a whole apps list, a look's sections would undo the edit),
# so it's dropped and said; the edit stands.
k0=$(kept); c0=$(grep -c "couldn't save a change" "$dir/calls.txt")
ttraw setting tiled.glow.range 20 >/dev/null; settle 0.2
jq '._hand = "yes"' "$cfg" > "$dir/hand.json"; cat "$dir/hand.json" > "$cfg"; settle 0.6
check "...a hand edit while a change waits: the edit stands, the change dropped and said" \
  "$(st .unsaved),$(st .range),$(file ._hand),$(st '.lastChange.answer | test("changed on disk")'),$(( $(grep -c "couldn't save a change" "$dir/calls.txt") - c0 ))" '0,14,"yes",true,1'
settle 1.8
check "...and nothing saved over it" "$(file ._hand),$(file .tiled.glow.range),$(( $(kept) - k0 ))" '"yes",14,0'
# The file replaced by another while a change waits: the change was meant
# for the file shown, so it's dropped and said (#18670's ruling), never
# written into the new one.
c0=$(grep -c "couldn't save a change" "$dir/calls.txt"); p0=$(grep -c "settings file has a problem" "$dir/calls.txt")
ttraw setting tiled.glow.range 15 >/dev/null; settle 0.2
jq '._other = "yes"' "$cfg" > "$dir/other.json"; mv -f "$dir/other.json" "$cfg"; settle 2.2
check "...the file replaced while a change waits: the change is dropped and said (notified: a command's)" \
  "$(file ._other),$(file .tiled.glow.range),$(st .unsaved),$(st '.lastChange.answer | test("another file")'),$(( $(grep -c "couldn't save a change" "$dir/calls.txt") - c0 )),$(( $(grep -c "settings file has a problem" "$dir/calls.txt") - p0 ))" '"yes",14,0,true,1,0'
# A save asked for while one runs (the wait ran out during a slow save)
# goes once that one ends.
: > "$dir/mv-slow"
ttraw setting tiled.glow.range 21 >/dev/null; settle 2
ttraw setting motion.open '"slide"' >/dev/null; settle 5
check "...a change made while a save runs: saved after it" "$(file .tiled.glow.range),$(file .motion.open),$(st .unsaved)" '21,"slide",0'
rm -f "$dir/mv-slow"
# A read asked for before a save, answering after it began: from before
# that save, not taken (it could find the file before the save, and take
# the save's own file for another, dropping a change made since). Here the
# file shown is made to differ from the one the read finds, and a save
# "begins" as the read is asked for: taken, that read would drop the
# waiting change.
real=$(st .settingsFile); ttraw staleRead >/dev/null; settle 0.4
stale=$(ttraw state | jq -r '"\(.unsaved),\(.open)"'); ttraw shown settings "$real" >/dev/null
check "...a read from before a save, answering after it: not taken" "$stale" "1,grow"
settle 1.8
check "...and the change made meanwhile is saved" "$(file .motion.open),$(st .unsaved),$(st .lastChange.answer)" '"grow",0,saved'
# A save stopped by its deadline after its exchange: its file is
# Tracery's own, so the next save goes into it (not "another file").
: > "$dir/mv-hang"
ttraw setting tiled.glow.range 22 >/dev/null; settle 3
ttraw setting motion.open '"fade"' >/dev/null; settle 7
check "...a save stopped by its deadline after its exchange: the next one knows the file as its own" \
  "$(file .tiled.glow.range),$(file .motion.open),$(st .unsaved),$(st .lastChange.answer)" '22,"fade",0,saved'
rm -f "$dir/mv-hang"
# A plugin reload while a change waits: the next copy saves it.
k0=$(kept)
ttraw setting tiled.glow.range 16 >/dev/null; settle 0.2
echo "a-newer-copy 1" > "$marker"
tt service false >/dev/null; settle 0.4; tt service true >/dev/null
for _ in $(seq 1 60); do [ "$(st .loaded 2>/dev/null)" = "true" ] && break; sleep 0.25; done; settle 0.4
check "...a plugin reload while a change waits: the next copy shows it" "$(st .unsaved),$(st .range),$(file .tiled.glow.range)" "1,16,22"
settle 2
check "...and saves it" "$(file .tiled.glow.range),$(st .unsaved),$(( $(kept) - k0 ))" "16,0,1"
# A plugin reload with the panel open: Omarchy closes the panel (which
# starts a save) and destroys the service in the same call. The changes
# that save had taken go to the next copy too.
k0=$(kept)
echo "a-newer-copy 1" > "$marker"
ttraw panelReload 17 >/dev/null; settle 0.4; tt service true >/dev/null
for _ in $(seq 1 60); do [ "$(st .loaded 2>/dev/null)" = "true" ] && break; sleep 0.25; done; settle 2.2
check "...a plugin reload with the panel open: the change its closing was saving goes on, and is saved" \
  "$(file .tiled.glow.range),$(st .unsaved),$(( $(kept) - k0 ))" "17,0,1"
# A batch that grows long is saved at once, not after the wait.
k0=$(kept)
ttraw fifty >/dev/null; settle 0.8
check "...fifty changes at once: saved straight away" "$(file .tiled.glow.range),$(st .unsaved),$(( $(kept) - k0 ))" "21,0,1"
# icon hide and show are saved at once (show puts the widget back only
# once it's saved).
XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call tracery icon hide >/dev/null 2>&1; settle 0.8
check "...icon hide: saved at once" "$(file .icon),$(st .unsaved)" "false,0"
ttraw iconShow >/dev/null; settle 0.8
check "...icon show: saved at once" "$(file .icon),$(st .unsaved)" "true,0"

# Writes that never fully reached the disk (round 3). A full disk or a
# quota: a second shell on the same files, with a file-size limit, stands
# in for it: `ulimit -f 12` (12 KiB), SIGXFSZ ignored (that's inherited
# across exec), so a write past the limit fails with EFBIG instead of
# ending the process. Tracery's write helpers inherit the limit: a file
# over 12 KiB can't be written in full, a smaller one goes through. Each
# such write must count as failed (the helpers check the size and md5 of
# what they wrote): no change after a backup that didn't land, no "added",
# no eval of an apply.lua that isn't the look. (Quickshell's own FileView
# reported such a write as saved; Tracery no longer writes through it.)
limit=12288
tt service false >/dev/null; settle 1.2
kill "$qs_pid" 2>/dev/null; wait "$qs_pid" 2>/dev/null; qs_pid=""
for _ in $(seq 40); do pgrep -f "$dir/run" >/dev/null || break; sleep 0.1; done
# The stand-ins append to these and inherit the limit: fresh ones. (Evals
# are counted from calls.txt here: evals.bin holds each look whole.)
for f in calls.txt evals.bin argv.bin; do [ -e "$dir/$f" ] && mv "$dir/$f" "$dir/unlimited-$f"; done
rm -f "$dir/reply-eval" "$dir/reply-status" "$dir/config-errors" "$dir/hypr-keys" "$menufile"
printf '{"motion": {"moves": "spring"}}\n' > "$cfg"; cp "$dir/lnf-before" "$lnf"
# padded FILE SIZE MARK [END]: FILE's text ("-" for none), MARK and x's to
# the end of that line, then END: SIZE bytes in all.
padded() { python3 -c '
import sys
head = open(sys.argv[1], "rb").read() if sys.argv[1] != "-" else b""
mark, end, n = sys.argv[3].encode(), sys.argv[4].encode(), int(sys.argv[2])
sys.stdout.buffer.write(head + mark + b"x" * (n - len(head) - len(mark) - len(end) - 1) + b"\n" + end)' "$1" "$2" "$3" "${4:-}"; }
# How many apps put apply.lua (n1) or look.lua alone (n2) between the limit
# and 16 KiB, with a margin: sizes from the real generator, as the service
# builds them.
read -r n1 n2 < <(node -e '
const repo = process.argv[1], G = require(repo + "/src/Generator.js"), S = require(repo + "/src/Settings.js")
const leaves = JSON.parse(require("fs").readFileSync(process.argv[2], "utf8"))[0].map((x) => x.name)
const meta = { version: require(repo + "/manifest.json").version, leaves }
const limit = Number(process.argv[3]), lo = limit + 500, hi = 16384 - 500
const sizes = (n) => {
  const apps = []; for (let i = 0; i < n; i++) apps.push({ class: "app" + i, open: "fade", animate: true, dim: false })
  const s = S.read(JSON.stringify({ motion: { moves: "spring" }, apps })).settings
  return [G.chunk(s, meta).length, G.lookFile(s, meta).length]
}
let n1 = -1, n2 = -1
for (let n = 0; n < 80; n++) {
  const [c, l] = sizes(n)
  if (n2 < 0 && c < limit - 500 && l >= lo && l <= hi) n2 = n
  if (n1 < 0 && c >= lo && c <= hi) n1 = n
}
console.log(n1, n2)' "$repo" "$dir/leaves-all.json" "$limit")
appsjson() { python3 -c '
import json, sys
d = {"motion": {"moves": "spring"}, "apps": [{"class": "app%d" % i, "open": "fade", "animate": True, "dim": False} for i in range(int(sys.argv[1]))]}
if len(sys.argv) > 2: d["zpad"] = "x" * int(sys.argv[2])
print(json.dumps(d))' "$@"; }
mkfifo "$dir/limited.fifo"; cat "$dir/limited.fifo" > "$dir/log-limited.txt" & logcat=$!
( trap '' XFSZ; ulimit -f $((limit / 1024))
  exec env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u QT_QPA_PLATFORMTHEME DBUS_SESSION_BUS_ADDRESS="$SEALED_BUS" HOME="$home" XDG_CONFIG_HOME="$home/xdg-config" XDG_STATE_HOME="$home/xdg-state" \
    XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$dir/run" \
    OMARCHY_HYPRLAND_RELOAD_GUARD_STATE_DIR="$dir/guard" TRACERY_TAKEOVER_CHECKS=1 TRACERY_SAVE_QUIET_MS=0 \
    QT_QPA_PLATFORM=offscreen qs -p "$dir/cfg" ) > "$dir/limited.fifo" 2>&1 &
qs_pid=$!
for _ in $(seq 1 60); do [ "$(st .loaded 2>/dev/null)" = "true" ] && break; sleep 0.25; done
settle 1.5
check "a shell with a 12 KiB file-size limit: sealed, and a small look goes through as usual (round 3)" \
  "$(sealed_problems "$qs_pid" "$home" "$SEALED_BUS"),$(st .state),$([ "$(calls "hyprctl eval")" -ge 1 ] && echo sent),$([ "$n1" -gt 0 ] && [ "$n2" -gt 0 ] && echo sized)" ",applied,sent,sized"
padded "$dir/lnf-before" 13500 "-- " > "$lnf"; cp "$lnf" "$dir/lnf-padded"
check "...a backup that didn't land (failed at the commit): line add refused, looknfeel.lua untouched" \
  "$(ipc line add | grep -c "its backup couldn't be made (it couldn't be written in full"),$(cmp -s "$dir/lnf-padded" "$lnf" && echo same)" "1,same"
padded "$dir/lnf-before" $((limit - 300)) "-- " > "$lnf"; cp "$lnf" "$dir/lnf-padded"
check "...a looknfeel.lua save that didn't land: not changed, said, the file as it was" \
  "$(ipc line add | grep -c "couldn't be saved (it couldn't be written in full"),$(cmp -s "$dir/lnf-padded" "$lnf" && echo same),$(ipc line state)" "1,same,none"
mkdir -p "$(dirname "$menufile")"; padded - $((limit - 190)) "// " $'{\n}\n' > "$menufile"; cp "$menufile" "$dir/menu-padded"
check "...a menu file save that didn't land: not changed, said, the file as it was" \
  "$(ipc menu add | grep -c "couldn't be saved (it couldn't be written in full"),$(cmp -s "$dir/menu-padded" "$menufile" && echo same),$(ipc menu state)" "1,same,none"
cp "$dir/lnf-before" "$lnf"; rm -f "$menufile"
check "...while small files still go through: line add" "$(ipc line add)" "added"
n=$(calls "hyprctl eval"); appsjson "$n1" > "$cfg"; settle 1.2
check "...an apply.lua that didn't land: nothing sent to Hyprland (it would run the file before it), said" \
  "$(( $(calls "hyprctl eval") - n )),$(st .state),$(st .status | grep -c "couldn't be written in full"),$(grep -c "couldn't apply your look" "$dir/calls.txt")" "0,error,1,1"
n=$(calls "hyprctl eval"); f0=$(grep -c "couldn't write its look file" "$dir/calls.txt"); appsjson "$n2" > "$cfg"; settle 1.2
check "...a look.lua that didn't land (apply.lua did): the look applied, the look file's failure said (the line is in)" \
  "$(( $(calls "hyprctl eval") - n )),$(st .state),$(( $(grep -c "couldn't write its look file" "$dir/calls.txt") - f0 )),$(grep -c '"app'$((n2 - 1))'"' "$lookfile")" "1,applied,1,0"
appsjson "$n2" 13000 > "$cfg"; cp "$cfg" "$dir/cfg-padded"; settle 1.2
check "...a copy of one's own settings that didn't land: the look isn't worn, the file untouched" \
  "$(ipc look lively | grep -c "couldn't be copied to .* first (it couldn't be written in full"),$(cmp -s "$dir/cfg-padded" "$cfg" && echo same)" "1,same"
check "...a tracery.json save that didn't land: not saved, said, the file untouched" \
  "$(ipc set motion.bounce 0.3 | grep -c "it couldn't be saved (it couldn't be written in full"),$(cmp -s "$dir/cfg-padded" "$cfg" && echo same),$(st .saveError | grep -c "couldn't be written in full")" "1,same,1"
appsjson "$n2" > "$cfg"; settle 1.2
check "...and once there's room, the same change saves (a failed write isn't remembered as written)" "$(ipc set motion.bounce 0.3),$(file .motion.bounce)" "saved,0.3"
check "...the stand-ins' log stayed under the limit (no call went unlogged)" "$([ "$(stat -c %s "$dir/calls.txt")" -lt "$limit" ] && echo under)" "under"
tt service false >/dev/null; settle 1.2
kill "$qs_pid" 2>/dev/null; wait "$qs_pid" 2>/dev/null; qs_pid=""; wait "$logcat" 2>/dev/null
if grep -E "ReferenceError|TypeError|Error:|Invalid write|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load" "$dir/log-limited.txt" >/dev/null; then
  echo "not ok - QML errors in the limited shell's log:"; grep -E "ReferenceError|TypeError|Error:|Invalid write|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load" "$dir/log-limited.txt" | head -20 | sed 's/^/    /'; fail=1
fi

if grep -E "ReferenceError|TypeError|Error:|Invalid write|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load" "$dir/log.txt" "$dir/log-restart.txt" >/dev/null; then
  echo "not ok - QML errors in the log:"; grep -E "ReferenceError|TypeError|Error:|Invalid write|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load" "$dir/log.txt" "$dir/log-restart.txt" | head -20 | sed 's/^/    /'; fail=1
else
  echo "ok - no QML errors in the log"
fi
[ $fail = 0 ] || { echo "--- log"; tail -60 "$dir/log.txt"; echo "--- calls"; tail -30 "$dir/calls.txt"; }
exit $fail
