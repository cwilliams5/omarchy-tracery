#!/bin/bash
# The media rig's pkill and killall (copied into the scratch HOME's bin/ as
# both, first on the rig shell's PATH). Omarchy's shell kills by pattern:
# its clipboard plugin starts with `pkill -f "wl-paste .*--watch
# .*/shell/plugins/clipboard/capture\.sh"`, which matches the real
# desktop's clipboard watchers too, and its lock path runs `pkill -x ttfx`
# and `pkill -f '[o]rg.omarchy.screensaver'`. Here a match counts only when
# the process's HOME is this rig's scratch HOME (the folder above this
# file's bin/); anything else is left alone and logged as skipped.
#
#   pkill [-SIGNAL | --signal SIG] PGREP-OPTIONS... PATTERN
#   killall [-SIGNAL | -s SIG] NAME...
# Exits 0 when it signalled something, 1 when nothing matched.
set -u
home=$(cd "$(dirname "$0")/.." && pwd)
log=$home/pkill.log
me=$(basename "$0")
real_pgrep=/usr/bin/pgrep
sig=TERM
args=()
is_signal() { [[ $1 =~ ^([0-9]+|(SIG)?(HUP|INT|QUIT|KILL|USR1|USR2|TERM|STOP|CONT))$ ]]; }
while (( $# )); do
  case $1 in
    --signal) sig=${2:-TERM}; shift 2 || shift ;;
    -s) if [[ $me == killall ]]; then sig=${2:-TERM}; shift 2 || shift; else args+=("$1"); shift; fi ;;
    -*) if is_signal "${1#-}"; then sig=${1#-}; else args+=("$1"); fi; shift ;;
    *) args+=("$1"); shift ;;
  esac
done
sig=${sig#SIG}
if [[ $me == killall ]]; then
  candidates=$(for n in "${args[@]}"; do "$real_pgrep" -x -- "$n"; done)
else
  candidates=$("$real_pgrep" "${args[@]}")
fi
hit=1
killed=() skipped=()
for p in $candidates; do
  [[ $p == "$$" ]] && continue
  # (The environment read whole, then matched: no early-closing pipe, as
  # in rig.sh's scratch_pids.)
  e=$( { tr '\0' '\n' < "/proc/$p/environ"; } 2>/dev/null ) || e=
  if grep -qxF "HOME=$home" <<< "$e"; then
    kill -s "$sig" "$p" 2>/dev/null && { killed+=("$p"); hit=0; }
  else
    skipped+=("$p")
  fi
done
printf '%s %s %s: killed [%s] skipped (not the rig'"'"'s) [%s]\n' "$(date +%T)" "$me" "${args[*]}" "${killed[*]}" "${skipped[*]}" >> "$log"
exit $hit
