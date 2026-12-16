#!/bin/bash
# The three queues every read, write and one-shot command goes through
# (src/TraceryRead.qml, src/TraceryWrite.qml, src/Runner.qml), alone in a
# throwaway Quickshell, with stand-in helpers: what each answers when its
# run passes the deadline, when `timeout` itself never ends (the backstop),
# when the helper's answer isn't one, and that a run given up on never
# answers the next one. The service suite drives them only through the
# service, where a failed save puts memory back and hides these.
#
# Sealed off the real session as the service suite is (tests/sealed.sh):
# a private D-Bus that starts nothing, no display, a scratch home and
# runtime folder; a check below proves it.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
dir=$(mktemp -d -t tracery-queues.XXXXXX)
qs_pid=""
trap '[ -n "$qs_pid" ] && kill $qs_pid 2>/dev/null; wait $qs_pid 2>/dev/null; rm -rf "$dir"; sealed_bus_stop' EXIT
# shellcheck disable=SC1091
source "$repo/tests/sealed.sh"
sealed_bus_start "$repo/tests/nested-bus.conf" || exit 1

mkdir -p "$dir/repo" "$dir/cfg" "$dir/bin" "$dir/run" "$dir/home"
chmod 700 "$dir/run"
(cd "$repo" && tar --exclude=.git --exclude=branding --exclude=docs --exclude=tests --exclude=media -cf - .) | (cd "$dir/repo" && tar -xf -)
real_timeout=$(command -v timeout)
# timeout, the real one, unless the run's arguments hold the text in
# hang-on: then it never ends by itself (as a timeout that can't start, or
# hangs, would look to the queue), and only the backstop settles the run.
cat > "$dir/bin/timeout" <<EOF
#!/bin/sh
if [ -s "$dir/hang-on" ]; then case "\$*" in *"\$(cat "$dir/hang-on")"*) exec sleep 30 ;; esac; fi
exec "$real_timeout" "\$@"
EOF
# The read helper: each path's tag (its last part) says what it does:
# "slow" sleeps past the deadline, "bad" answers a code the helper never
# gives, anything else is missing (code 3).
cat > "$dir/bin/fake-read" <<'EOF'
#!/bin/sh
shift 2
for p; do
  case "${p##*/}" in
    slow*) sleep 5 ;;
    bad*) printf '9\0\0\0'; continue ;;
  esac
  printf '3\0\0\0'
done
EOF
# The write helper: "slow" sleeps past the deadline, "code<N>" exits N,
# anything else 0. (put <folder> <name>: the name is the tag.)
cat > "$dir/bin/fake-write" <<'EOF'
#!/bin/sh
cat > /dev/null
case "$3" in
  slow*) sleep 5 ;;
  code*) exit "${3#code}" ;;
esac
exit 0
EOF
chmod +x "$dir/bin/"*

cat > "$dir/cfg/shell.qml" <<EOF
import QtQuick
import Quickshell
import Quickshell.Io
import "file://$dir/repo/src" as T
ShellRoot {
  id: root
  property var said: []
  function note(line) { root.said = root.said.concat([line]) }
  T.TraceryRead { id: reader; helper: "$dir/bin/fake-read"; deadline: 1; name: "test" }
  T.TraceryWrite { id: writer; helper: "$dir/bin/fake-write"; deadline: 1 }
  T.Runner { id: runner; name: "test" }
  IpcHandler {
    target: "q"
    function read(tag: string): string {
      reader.read(["/x/" + tag], function(r) { root.note(tag + " " + (r === null ? "null" : r[0].code)) })
      return "ok"
    }
    function write(tag: string): string {
      writer.put("/x", tag, "text", function(code) { root.note(tag + " " + code) })
      return "ok"
    }
    function run(tag: string, seconds: string): string {
      runner.run(["sh", "-c", "sleep " + seconds, tag], { deadline: 1, keep: true, done: function(ok, ran) { root.note(tag + " " + ok + " " + ran) } })
      return "ok"
    }
    function said(): string { return root.said.join(",") }
  }
}
EOF

env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u QT_QPA_PLATFORMTHEME DBUS_SESSION_BUS_ADDRESS="$SEALED_BUS" HOME="$dir/home" \
  XDG_CONFIG_HOME="$dir/home/.config" XDG_STATE_HOME="$dir/home/.local/state" XDG_CACHE_HOME="$dir/home/.cache" XDG_DATA_HOME="$dir/home/.local/share" \
  XDG_RUNTIME_DIR="$dir/run" PATH="$dir/bin:$PATH" QT_QPA_PLATFORM=offscreen qs -p "$dir/cfg" > "$dir/log.txt" 2>&1 &
qs_pid=$!
q() { XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" --any-display call q "$@" 2>/dev/null; }
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "not ok - $1"; echo "    got:  $2"; echo "    want: $3"; fail=1; [ -n "${TRACERY_FAIL_FAST:-}" ] && exit 1; fi; }
# Waits (up to 15 s) until N answers are in, then prints them all.
answers() { local s=""; for _ in $(seq 150); do s=$(q said); [ "$(tr ',' '\n' <<< "$s" | grep -c .)" -ge "$1" ] && break; sleep 0.1; done; echo "$s"; }
for _ in $(seq 100); do q said >/dev/null && break; sleep 0.1; done
check "the harness's Quickshell is sealed" "$(sealed_problems "$qs_pid" "$dir/home" "$SEALED_BUS")" ""

# --- the reader -------------------------------------------------------------
q read a >/dev/null
check "read: a missing file answers 3" "$(answers 1)" "a 3"
q read slow1 >/dev/null; q read b >/dev/null
check "read: a run past its deadline answers null (never 'no file'), and the next its own" "$(answers 3)" "a 3,slow1 null,b 3"
q read bad1 >/dev/null
check "read: a code the helper never gives isn't taken: null" "$(answers 4)" "a 3,slow1 null,b 3,bad1 null"
# timeout itself never ends: the backstop answers null, and the run given
# up on still exits later: that exit is its own, never the next run's.
printf '/x/hang1' > "$dir/hang-on"; q read hang1 >/dev/null; q read c >/dev/null; sleep 0.5; : > "$dir/hang-on"
check "read: a run the backstop gave up on answers null, and its late exit never answers the next read" "$(answers 6 | cut -d, -f5-)" "hang1 null,c 3"

# --- the writer -------------------------------------------------------------
q write w1 >/dev/null
check "write: done answers 0" "$(answers 7 | cut -d, -f7-)" "w1 0"
q write code5 >/dev/null
check "write: the helper's own code passes through" "$(answers 8 | cut -d, -f8-)" "code5 5"
q write slow2 >/dev/null; q write w2 >/dev/null
check "write: a run past its deadline answers -1 (not timeout's own 124), and the next its own" "$(answers 10 | cut -d, -f9-)" "slow2 -1,w2 0"
printf 'hang2' > "$dir/hang-on"; q write hang2 >/dev/null; q write w3 >/dev/null; sleep 0.5; : > "$dir/hang-on"
check "write: a run the backstop gave up on answers -1 (never counted as written), and its late exit never answers the next" "$(answers 12 | cut -d, -f11-)" "hang2 -1,w3 0"

# --- the runner -------------------------------------------------------------
q run r1 0 >/dev/null
check "run: a command that ends in time answers ok" "$(answers 13 | cut -d, -f13-)" "r1 true true"
q run r2 5 >/dev/null; q run r3 0 >/dev/null
check "run: one past its deadline answers not ok, and the next its own" "$(answers 15 | cut -d, -f14-)" "r2 false true,r3 true true"
printf 'hang3' > "$dir/hang-on"; q run hang3 0 >/dev/null; q run r4 0 >/dev/null; sleep 0.5; : > "$dir/hang-on"
check "run: one the backstop gave up on answers not ok, and its late exit never answers the next" "$(answers 17 | cut -d, -f16-)" "hang3 false true,r4 true true"

[ $fail = 0 ] && echo "queues: every check passed" || { echo "queues: FAILED (log: $dir/log.txt)"; tail -20 "$dir/log.txt"; }
exit $fail
