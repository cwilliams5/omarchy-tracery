#!/bin/bash
# bin/tracery-read and bin/tracery-write, the only ways a file reaches the
# shell or is written from it, on a scratch folder (nothing else touched).
# The service suite drives them through the service; this checks their
# edges directly. (Overherd's tests/read.test.sh, ported, with the NUL count,
# the digest and the write helper.)
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
D=$(mktemp -d -t tracery-read.XXXXXX)
FAILS=0
cleanup() { if [ "$FAILS" = 0 ]; then rm -rf "$D"; else echo "kept: $D"; fi; }
trap cleanup EXIT
cd "$D" || exit 1
echo '{"a":1}' > ok.json
printf '{"ü":"é"}\n\n' > utf.json
head -c 5000 /dev/zero | tr '\0' x > big.json
mkfifo fifo.json; ln -s /dev/zero dev.json; mkdir dir.json; ln -s ok.json link.json; : > empty.json
for i in 1 2 3 4; do head -c 400 /dev/zero | tr '\0' y > part$i.json; done
printf 'ab\0\0\0\0cd' > nul.bin
# run <args...> -> RESULT: a JSON list of [code, info, text]; RC
run() { RESULT=$(timeout -k 1 3 "$ROOT/bin/tracery-read" "$@" | python3 -I -c 'import json,sys; p=sys.stdin.buffer.read().split(b"\0"); print(json.dumps([[p[i].decode(), p[i+1].decode(), p[i+2].decode("utf-8","replace")] for i in range(0, len(p) - 2, 3)]))'); RC=${PIPESTATUS[0]}; }
check() { if python3 -I -c "import json,sys; r=json.loads(sys.argv[1]); sys.exit(0 if ($2) else 1)" "$RESULT"; then echo "ok - $1"; else echo "not ok - $1 (rc $RC: $RESULT)"; FAILS=$((FAILS + 1)); fi; }
is() { if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "not ok - $1"; echo "    got:  $2"; echo "    want: $3"; FAILS=$((FAILS + 1)); fi; }
md5() { md5sum < "$1" | cut -c1-32; }

# --- reading ----------------------------------------------------------------
run 1000 100000 ok.json missing.json fifo.json dev.json dir.json big.json link.json empty.json utf.json
check "a small regular file: read whole, with its size" "r[0]==['0','8','{\"a\":1}\n']"
check "missing: 3" "r[1]==['3','','']"
check "a FIFO: 4, never opened (answered at once)" "r[2]==['4','','']"
check "a link to a device: 4" "r[3]==['4','','']"
check "a folder: 4" "r[4]==['4','','']"
check "over the cap: 5, nothing of it printed" "r[5]==['5','','']"
check "a link to a regular file (a dotfile manager's): read" "r[6]==['0','8','{\"a\":1}\n']"
check "an empty file: read, empty" "r[7]==['0','0','']"
check "UTF-8 and trailing newlines kept; the size in bytes" "r[8]==['0','13','{\"ü\":\"é\"}\n\n']"
is "...exit 0 when every file was answered" "$RC" "0"
run 9 100000 utf.json
check "the cap counts bytes, not characters (13 bytes, 9 characters)" "r==[['5','','']]"
run 1000 1000 part1.json part2.json part3.json part4.json
check "a batch past its total: the rest not read (7)" "[x[0] for x in r]==['0','0','7','7']"
S=$(date +%s%N); run 1000 100000 fifo.json fifo.json fifo.json; E=$(( ($(date +%s%N) - S) / 1000000 ))
is "FIFOs don't hold a batch up (${E} ms)" "$([ "$E" -lt 900 ] && echo fast)" "fast"
# A FIFO swapped in after the regular-file check, just before the open:
# opened non-blocking, so the read can't wait for a writer.
mkdir fifodd; cat > fifodd/dd <<EOF
#!/bin/sh
for a; do case "\$a" in if=*) f=\${a#if=} ;; esac; done
rm -f "\$f"; mkfifo "\$f"
exec /usr/bin/dd "\$@"
EOF
chmod +x fifodd/dd; printf 'x\n' > swapped.json
S=$(date +%s%N); PATH="$D/fifodd:$PATH" run 1000 100000 swapped.json; E=$(( ($(date +%s%N) - S) / 1000000 ))
check "a FIFO swapped in between the check and the open: 4, at once (${E} ms)" "r==[['4','','']] and $E < 900"
# Bash drops NUL bytes from a substitution: an 8-byte file holding four
# would be read as 4 bytes, within a cap of 5, and not be the file.
run 5 100000 nul.bin
check "NUL bytes count: an 8-byte file with four NULs is over a cap of 5" "r==[['5','','']]"
run 100 100000 nul.bin
check "...and within the cap, each NUL reads as \\001 (never taken for the file's text), its size the file's" "r==[['0','8','ab\u0001\u0001\u0001\u0001cd']]"
run --digest 1000 100000 ok.json missing.json
check "--digest: the md5 of what was read, after the size" "r==[['0','8 $(md5 ok.json)','{\"a\":1}\n'],['3','','']]"
timeout 3 "$ROOT/bin/tracery-read" x 10 ok.json >/dev/null 2>&1; is "a bad cap is refused" "$?" "2"
set -- $(for i in $(seq 257); do echo ok.json; done)
timeout 3 "$ROOT/bin/tracery-read" 10 10 "$@" >/dev/null 2>&1; is "more than 256 files is refused" "$?" "2"

# --- writing: swap ----------------------------------------------------------
W="$ROOT/bin/tracery-write"
# The text on stdin, its size and md5s in the environment (never argv).
swap() { local text=$1; shift; printf %s "$text" | TRACERY_READ_MD5=$2 TRACERY_BYTES=$(printf %s "$text" | wc -c) TRACERY_MD5=$(printf %s "$text" | md5sum | cut -c1-32) timeout -k 1 5 "$W" swap "$1" N1 1000 "${@:3}"; }
printf 'old\n' > live.txt; chmod 640 live.txt
out=$(swap 'new
' live.txt "$(md5 live.txt)"); rc=$?
is "swap: the new text in, its mode kept, no temp file left" "$rc,$(cat live.txt),$(stat -c %a live.txt),$(ls -A | grep -c '^.tracery-')" "0,new,640,0"
is "...its temp file's path said first, with the run's nonce" "$(grep -c "^N1 $D/.tracery-live." <<< "$out")" "1"
swap 'x' live.txt "$(md5 live.txt)" --private >/dev/null
is "swap --private: owner-only" "$(stat -c %a live.txt)" "600"
printf 'theirs\n' > live.txt; swap 'mine' live.txt "0123456789abcdef0123456789abcdef" >/dev/null; rc=$?
is "a file that isn't what was read: 8, left as it is" "$rc,$(cat live.txt)" "8,theirs"
ln -s live.txt linked.txt; swap 'through the link' linked.txt "$(md5 live.txt)" >/dev/null; rc=$?
is "a link: the file it leads to swapped, the link kept" "$rc,$(cat live.txt),$([ -L linked.txt ] && echo link)" "0,through the link,link"
printf 'small\n' > grown.txt; sum=$(md5 grown.txt); head -c 2000 /dev/zero | tr '\0' z >> grown.txt
swap 'new' grown.txt "$sum" >/dev/null; rc=$?
is "the live file's md5 taken over at most cap+1 bytes: a file grown past the cap since the read doesn't match" "$rc,$(head -c 5 grown.txt)" "8,small"
chmod 444 live.txt; swap 'x' live.txt "$(md5 live.txt)" >/dev/null; rc=$?
is "a read-only file: 3, left as it is" "$rc,$(cat live.txt)" "3,through the link"
chmod 644 live.txt
mkdir ro; printf 'a\n' > ro/f.txt; chmod 555 ro; swap 'b' ro/f.txt "$(md5 ro/f.txt)" >/dev/null 2>&1; rc=$?
is "a folder the temp file can't go in: 3, left as it is" "$rc,$(cat ro/f.txt)" "3,a"
chmod 755 ro
# Wrong sizes: a text cut short on its way (a full disk) is never swapped in.
printf 'abc' | TRACERY_READ_MD5=$(md5 live.txt) TRACERY_BYTES=5 TRACERY_MD5=$(printf abcde | md5sum | cut -c1-32) timeout -k 1 5 "$W" swap live.txt N2 1000 >/dev/null; rc=$?
is "a text shorter than said: 3, nothing swapped" "$rc,$(cat live.txt),$(ls -A | grep -c '^.tracery-')" "3,through the link,0"
# Missing: made only if it's still missing, its folder first.
swap 'fresh' new/deep/made.txt - >/dev/null; rc=$?
is "a missing file (-): made, its folder first, owner-only" "$rc,$(cat new/deep/made.txt),$(stat -c %a new/deep/made.txt)" "0,fresh,600"
swap 'again' new/deep/made.txt - >/dev/null; rc=$?
is "...made meanwhile: 5, the one there kept" "$rc,$(cat new/deep/made.txt)" "5,fresh"
ln -s nowhere dangling.txt; swap 'x' dangling.txt - >/dev/null; rc=$?
is "...a link that leads nowhere: 3, nothing made through it" "$rc,$([ -e nowhere ] && echo made || echo none)" "3,none"
# A save landing between the read and the exchange comes back out and is
# put back; one landing in the swap-back too is kept, never deleted.
mkdir stand; cat > stand/mv <<EOF
#!/bin/sh
case " \$* " in *" --exchange "*)
  for a; do live=\$a; done
  [ -e "$D/refuse" ] && { rm -f "$D/refuse"; exit 1; }
  [ -e "$D/kill" ] && { rm -f "$D/kill"; /usr/bin/mv "\$@"; kill -TERM \$PPID; exit 0; }
  if [ -e "$D/second" ]; then rm -f "$D/second"; [ -e "$D/meddle2" ] && { rm -f "$D/meddle2"; printf -- 'second save\n' >> "\$live"; }
  elif [ -e "$D/meddle" ]; then rm -f "$D/meddle"; printf -- 'saved meanwhile\n' >> "\$live"; : > "$D/second"
  fi ;;
esac
exec /usr/bin/mv "\$@"
EOF
chmod +x stand/mv
printf 'base\n' > live.txt; : > meddle
out=$(PATH="$D/stand:$PATH" swap 'mine' live.txt "$(md5 live.txt)"); rc=$?
is "a save landing before the exchange: 5, put back, no temp file left" "$rc,$(tail -1 live.txt),$(ls -A | grep -c '^.tracery-')" "5,saved meanwhile,0"
printf 'base\n' > live.txt; : > meddle; : > meddle2
out=$(PATH="$D/stand:$PATH" swap 'mine
' live.txt "$(md5 live.txt)"); rc=$?
kept=$(sed -n 's/^N1 out other //p' <<< "$out")
is "...a second save during the swap-back: 7, the first back, the other kept and said (other)" "$rc,$(tail -1 live.txt),$([ -f "$kept" ] && tail -1 "$kept")" "7,saved meanwhile,second save"
rm -f "$kept" second
cp live.txt live.aside
# The exchange refused (a filesystem without it): 9, the file as it was,
# Tracery's temp file gone.
printf 'base\n' > live.txt; : > refuse
PATH="$D/stand:$PATH" swap 'mine' live.txt "$(md5 live.txt)" >/dev/null; rc=$?
is "the exchange refused: 9, the file kept, no temp file left" "$rc,$(cat live.txt),$(ls -A | grep -c '^.tracery-')" "9,base,0"
# Stopped right after the exchange (timeout's TERM): the displaced file is
# kept, never deleted by the clean-up, and the last line says it holds the
# file as Tracery read it.
printf 'base\n' > live.txt; : > kill
out=$(PATH="$D/stand:$PATH" swap 'mine' live.txt "$(md5 live.txt)"); rc=$?
kept=$(sed -n 's/^N1 out read //p' <<< "$out")
is "stopped after the exchange: the file as read kept and said (read)" "$rc,$(cat live.txt),$([ -f "$kept" ] && cat "$kept")" "143,mine,base"
rm -f "$kept"; mv live.aside live.txt
mkdir old; printf '#!/bin/sh\n[ "$1" = --help ] && { echo "Usage: mv SOURCE DEST"; exit 0; }\nexec /usr/bin/mv "$@"\n' > old/mv; chmod +x old/mv
PATH="$D/old:$PATH" swap 'x' live.txt "$(md5 live.txt)" >/dev/null; rc=$?
is "an mv without an atomic exchange: 4, nothing written" "$rc,$(tail -1 live.txt)" "4,saved meanwhile"
mkdir nocopy; printf '#!/bin/sh\n[ "$1" = --help ] && { echo "Usage: mv [OPTION]... SOURCE DEST"; echo "      --no-copy  do not copy if renaming fails"; exit 0; }\nexec /usr/bin/mv "$@"\n' > nocopy/mv; chmod +x nocopy/mv
PATH="$D/nocopy:$PATH" swap 'x' live.txt "$(md5 live.txt)" >/dev/null; rc=$?
is "...one with --no-copy but no --exchange (before coreutils 9.5): 4 too" "$rc,$(tail -1 live.txt)" "4,saved meanwhile"

# A clean swap's displaced file, with --keep: kept in Tracery's folder, never
# deleted, renamed there (the same file: a program that had it open and
# writes after the swap writes into the kept copy).
mkdir -m 700 keep; printf 'v1\n' > kept.txt
exec 3>>kept.txt
swap 'v2
' kept.txt "$(md5 kept.txt)" --keep "$D/keep" >/dev/null; rc=$?
echo 'late write' >&3; exec 3>&-
slot=keep/kept.txt.$(printf 'v1\n' | md5sum | cut -c1-32)
is "a clean swap with --keep: 0, the displaced file in its slot (named by what it held), a late write in it, nothing beside" "$rc,$(cat kept.txt),$(head -1 "$slot"),$(tail -1 "$slot"),$(ls -A | grep -c '^.tracery-')" "0,v2,v1,late write,0"
out=$(swap 'v3
' kept.txt "$(md5 kept.txt)" --keep "$D/keep"); rc=$?
late=$(sed -n 's/^N1 late //p' <<< "$out")
is "...the next swap: a slot that changed since (a late save) is kept as .late-, said; the new one in its own slot" "$rc,$(case "$late" in "$D/keep/kept.txt.late-"*) tail -1 "$late" ;; esac),$(ls keep | grep -c '^kept\.txt\.[0-9a-f]\{32\}$'),$(cat keep/kept.txt.$(printf 'v2\n' | md5sum | cut -c1-32))" "0,late write,1,v2"
swap 'v4
' kept.txt "$(md5 kept.txt)" --keep "$D/keep" >/dev/null
is "...a slot still as it was is replaced: one slot, the latest displaced file; the late one kept" "$(ls keep | grep -c '^kept\.txt\.[0-9a-f]\{32\}$'),$(cat keep/kept.txt.$(printf 'v3\n' | md5sum | cut -c1-32)),$(ls keep | grep -c '^kept\.txt\.late-')" "1,v3,1"
mkdir -m 755 openkeep; printf 'a\n' > open.txt
swap 'b' open.txt "$(md5 open.txt)" --keep "$D/openkeep" >/dev/null; rc=$?
is "...--keep into a folder that isn't private: nothing kept there, the displaced file removed as without it" "$rc,$(cat open.txt),$(ls -A openkeep | wc -l),$(ls -A | grep -c '^.tracery-')" "0,b,0,0"
TRACERY_READ_MD5=- TRACERY_BYTES=1 TRACERY_MD5=$(printf x | md5sum | cut -c1-32) timeout 3 "$W" swap x.txt N1 1000 --keep < /dev/null >/dev/null 2>&1; is "...--keep without a folder is refused" "$?" "2"

# --- writing: put -----------------------------------------------------------
put() { printf %s "$1" | TRACERY_BYTES=$(printf %s "$1" | wc -c) TRACERY_MD5=$(printf %s "$1" | md5sum | cut -c1-32) timeout -k 1 5 "$W" put "$2" "$3"; }
mkdir -m 700 own; put 'look' own look.lua; rc=$?
is "put: in a private folder, 0600, no temp file left" "$rc,$(cat own/look.lua),$(stat -c %a own/look.lua),$(ls -A own | wc -l)" "0,look,600,1"
ln -s "$D/ok.json" own/link.lua; put 'over the link' own link.lua; rc=$?
is "...a link there is replaced, never followed" "$rc,$([ -L own/link.lua ] && echo link || cat own/link.lua),$(cat ok.json)" '0,over the link,{"a":1}'
put '' own empty.lua; rc=$?
is "...an empty text: an empty file" "$rc,$(stat -c %s own/empty.lua)" "0,0"
rm -rf gone; put 'x' gone look.lua; rc=$?
is "a folder that's gone: 3, never made again" "$rc,$([ -e gone ] && echo made || echo none)" "3,none"
mkdir -m 755 open; put 'x' open look.lua; rc=$?
is "a folder that isn't private: 4, nothing written" "$rc,$(ls -A open | wc -l)" "4,0"
mkdir -m 700 real; ln -s real linkdir; put 'x' linkdir look.lua; rc=$?
is "a folder swapped for a link: 4, nothing written through it" "$rc,$(ls -A real | wc -l)" "4,0"
printf 'ab' | TRACERY_BYTES=3 TRACERY_MD5=$(printf abc | md5sum | cut -c1-32) timeout -k 1 5 "$W" put own short.lua; rc=$?
is "a text shorter than said (a short write): 6, nothing there" "$rc,$([ -e own/short.lua ] && echo there || echo none),$(ls -A own | grep -c '^\.')" "6,none,0"
mkdir -p own/dir.lua/x; put 'x' own dir.lua; rc=$?
is "a folder in the way: 6" "$rc" "6"
put 'x' own ../escape >/dev/null; rc=$?
is "a name that isn't plain: 2" "$rc" "2"
(ulimit -f 4; trap '' XFSZ; put "$(head -c 8000 /dev/zero | tr '\0' q)" own big.lua 2>/dev/null); rc=$?
is "a full disk (a 4 KiB file-size limit): 6, nothing there" "$rc,$([ -e own/big.lua ] && echo there || echo none)" "6,none"

echo "read: $FAILS failed"
exit $FAILS
