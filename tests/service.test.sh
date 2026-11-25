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
#   hyprctl answers from $dir/reply-eval and $dir/reply-repl, so a test can
#   say what "Hyprland" replies.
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

# Every command Tracery runs, logged instead of run. hyprctl answers eval and
# repl from files the test writes (default "ok"); Omarchy's Style reads
# `hyprctl -j getoption`, which is allowed.
cat > "$dir/bin/hyprctl" <<EOF
#!/bin/sh
case "\$1" in
  -j) exit 0 ;;
  eval) printf '%s\0' "\$2" >> "$dir/evals.bin"; echo "hyprctl eval" >> "$dir/calls.txt"; cat "$dir/reply-eval" 2>/dev/null || echo ok ;;
  repl) echo "hyprctl repl" >> "$dir/calls.txt"; cat "$dir/reply-repl" 2>/dev/null || echo "" ;;
  *) echo "hyprctl \$*" >> "$dir/calls.txt"; echo ok ;;
esac
EOF
for c in omarchy-notification-send notify-send omarchy-shell; do
  printf '#!/bin/sh\necho "%s $*" >> "%s/calls.txt"\n' "$c" "$dir" > "$dir/bin/$c"
done
chmod +x "$dir/bin/"*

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
    function state(): string {
      return JSON.stringify({ loaded: !!svc, version: svc ? svc.version : "" })
    }
    function service(on: bool): string { svcLoader.active = on; return String(!!svc) }
  }
}
EOF

export PATH="$dir/bin:$PATH"
unset HYPRLAND_INSTANCE_SIGNATURE
HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
  XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$dir/run" \
  QT_QPA_PLATFORM=offscreen qs -p "$dir/cfg" > "$dir/log.txt" 2>&1 &
qs_pid=$!

fail=0
tt() { XDG_RUNTIME_DIR="$dir/run" qs ipc -p "$dir/cfg" call tracery.test "$@" 2>/dev/null; }
st() { tt state | jq -r "$1"; }
check() { if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "not ok - $1"; echo "    got:  $2"; echo "    want: $3"; fail=1; fi; }
for _ in $(seq 1 60); do [ "$(st .loaded 2>/dev/null)" = "true" ] && break; sleep 0.25; done

check "the service loads" "$(st .loaded)" "true"
check "...and says it started, with its version" "$(grep -c 'tracery: started 0.1.0' "$dir/log.txt")" "1"
check "the version matches manifest.json" "$(st .version)" "$(jq -r .version "$repo/manifest.json")"

if grep -E "ReferenceError|TypeError|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load" "$dir/log.txt" >/dev/null; then
  echo "not ok - QML errors in the log:"; grep -E "ReferenceError|TypeError|is not defined|Cannot assign|Unable to assign|unavailable|Failed to load|failed to load" "$dir/log.txt" | head -20 | sed 's/^/    /'; fail=1
else
  echo "ok - no QML errors in the log"
fi
[ $fail = 0 ] || { echo "--- log"; tail -40 "$dir/log.txt"; }
exit $fail
