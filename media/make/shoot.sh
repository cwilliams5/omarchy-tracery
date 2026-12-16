#!/bin/bash
# The README's media, in the media rig (rig.sh). Motion is captured slowed
# down and played back at real speed: a capture takes 40 to 160 ms here
# (longer while the rig draws a heavy halo), too slow for a 0.2 s spring.
# "slowmo K" makes every animation K times slower inside the rig only
# (Tracery's spring redefined with K times its settle time and the same
# bounce: the same curve stretched in time; every other animation at 1/K of
# its speed), and gif.py turns each frame's capture time back into real
# time, keeping one frame per 40 ms (25 a second).
# The README's set (2026-12-02, hackerman):
#   RIG_PANEL_TAB=floating ./rig.sh start hackerman
#   ./shoot.sh stage && ./shoot.sh hero && ./shoot.sh workspaces && ./shoot.sh opening && ./shoot.sh decoration
#   ./shoot.sh themes          # restarts the rig once per theme
#   HERO=hybrid ./compose.sh && ./rig.sh stop
set -euo pipefail
M=$(cd "$(dirname "$0")" && pwd)
R=$M/rig.sh
O=${MEDIA_OUT:-$XDG_RUNTIME_DIR/tracery-media}
CAP=$M/caption.sh
mkdir -p "$O"
H=$(source "$XDG_RUNTIME_DIR/tracery-nested-media/env" 2>/dev/null; echo "${NESTED_HOME:-}")
CFG=$H/.config/omarchy/tracery.json

ws() { $R run hyprctl dispatch "hl.dsp.focus({ workspace = \"$1\" })" >/dev/null; }
set_() { $R tracery set "$1" "$2" >/dev/null; }
settle() { sleep "${1:-1.5}"; }

# Every animation K times slower, in the rig only. Only from normal speeds:
# run normal first (a reload: every speed back from the config, and Tracery
# applies its look again).
slowmo() {
  local k=$1 t b
  t=$(jq -r '.motion.duration // 0.29' "$CFG"); b=$(jq -r '.motion.bounce // 0.15' "$CFG")
  local lua
  lua=$($R run hyprctl animations -j | jq -r --argjson k "$k" '
    .[0][] | select(.overridden and .enabled and (.bezier | startswith("spring:") | not) and .bezier != "default")
    | "hl.animation({ leaf = \"\(.name)\", enabled = true, speed = \([.speed / $k, 0.05] | max), bezier = \"\(.bezier)\"" + (if .style != "" then ", style = \"\(.style)\"" else "" end) + " })"')
  lua+=$'\n'"local T = $t * $k; hl.curve(\"traceryMove\", { type = \"spring\", mass = 1, stiffness = (2 * math.pi / T) ^ 2, dampening = 4 * math.pi * (1 - $b) / T })"
  local r; r=$($R run hyprctl eval "$lua" || true)
  [[ $r == ok ]] || echo "slowmo: $r" >&2
}
normal() { $R run hyprctl reload >/dev/null; settle 2.5; }

# burst DIR MS: frames as fast as grim goes for MS milliseconds, each with its
# capture time (one loop in the rig's environment: no script start per frame).
burst() {
  local d=$1 ms=$2
  mkdir -p "$d"; : > "$d/times"
  ( source "$XDG_RUNTIME_DIR/tracery-nested-media/env"; t0=$(date +%s%N); i=0
    while (( ($(date +%s%N) - t0) / 1000000 < ms )); do
      grim -t jpeg -q 97 -o TEST-A "$(printf '%s/%03d.jpg' "$d" $i)"; date +%s%N >> "$d/times"; i=$((i + 1))
    done )
}

# frames DIR K CAPTION: PNGs with their real-speed delay (centiseconds) in
# DIR/delays, each captioned.
frames() {
  local d=$1 k=$2 cap=$3 prev="" i=0
  : > "$d/delays"
  while read -r t; do
    local f; f=$(printf '%s/%03d' "$d" $i)
    magick "$f.jpg" -resize 1280x "$f.png" && rm -f "$f.jpg"
    [[ -n $cap ]] && "$CAP" "$f.png" "$f.png" "$cap" 20 tl
    if [[ -n $prev ]]; then echo $(( (t - prev) / 10000000 / k < 2 ? 2 : (t - prev) / 10000000 / k )) >> "$d/delays"; fi
    prev=$t; i=$((i + 1))
  done < "$d/times"
  echo 2 >> "$d/delays"
}

# gif OUT WIDTH HOLD DIR...: the scenes in order, each scene's last frame held
# HOLD centiseconds, one shared palette. A frame that barely differs from the
# one kept before it (the still lead-in and settled tail) is merged into it,
# its time added: GIF size goes with distinct frames.
gif() {
  local out=$1 width=$2 hold=$3 step=${GIF_STEP:-1}; shift 3
  local files=() delays_out=() d n f delays last=""
  for d in "$@"; do
    mapfile -t delays < "$d/delays"
    n=${#delays[@]}
    for ((j = 0; j < n; j++)); do
      f=$(printf '%s/%03d.png' "$d" $j)
      local dl=${delays[$j]}; (( j == n - 1 )) && dl=$hold
      # Only every STEP-th frame of the motion is kept (its time added to the
      # one before), then near-identical neighbours are merged.
      if [[ -n $last && $j -gt 0 && $j -lt $((n - 1)) ]] && (( j % step != 0 )); then
        delays_out[-1]=$(( delays_out[-1] + dl )); continue
      fi
      if [[ -n $last && $j -gt 0 ]] && (( $(magick compare -metric AE -fuzz 6% "$last" "$f" null: 2>&1 | cut -d' ' -f1 | cut -d. -f1) < 400 )); then
        delays_out[-1]=$(( delays_out[-1] + dl )); continue
      fi
      files+=("$f"); delays_out+=("$dl"); last=$f
    done
    last=""
  done
  local args=()
  for ((j = 0; j < ${#files[@]}; j++)); do args+=(-delay "${delays_out[$j]}" "${files[$j]}"); done
  magick "${args[@]}" -resize "${width}x" -colors "${GIF_COLORS:-256}" -layers OptimizePlus -loop 0 "$out"
  echo "$(ls -la "$out" | awk '{print $5}') bytes, ${#files[@]} frames: $out"
}

stage() { # workspace 1 tiled (three windows), 2 saved as floating (two)
  printf 'o.workspace_mode({ workspace = "2", mode = "floating" })\n' > "$H/.local/state/omarchy/workspace-layouts/2.lua" 2>/dev/null || {
    mkdir -p "$H/.local/state/omarchy/workspace-layouts"
    printf 'o.workspace_mode({ workspace = "2", mode = "floating" })\n' > "$H/.local/state/omarchy/workspace-layouts/2.lua"; }
  $R run hyprctl reload >/dev/null; settle 2
  [[ $($R run hyprctl clients -j | jq '[.[] | select(.workspace.name == "1")] | length') -ge 3 ]] || {
    $R open com.mitchellh.ghostty 1; $R open nvim 1; $R open org.gnome.Nautilus 1; }
  [[ $($R run hyprctl clients -j | jq '[.[] | select(.workspace.name == "2")] | length') -ge 2 ]] || {
    $R open com.mitchellh.ghostty 2; $R open nvim 2; }
  # Floating windows apart, as someone would place them.
  local P=$M/place-window.sh g n
  g=$($R run hyprctl clients -j | jq -r '.[] | select(.workspace.name == "2" and .class == "com.mitchellh.ghostty") | .address' | head -1)
  n=$($R run hyprctl clients -j | jq -r '.[] | select(.workspace.name == "2" and .class == "nvim") | .address' | head -1)
  ws 2; settle 0.5
  $R run bash "$P" "$g" 90 110 640 460 >/dev/null; $R run bash "$P" "$n" 560 300 660 460 >/dev/null
  ws 1; settle 1
}

# How long a slowed spring takes to settle, in milliseconds (1.8 settle
# times, so the bounce is in).
settle_ms() { jq -r --argjson k "$1" '((.motion.duration // 0.29) * 1.8 * $k * 1000) | floor' "$CFG"; }

workspaces() { # one switch from 1 to 2 per style, captioned
  local k=16 style label
  $R tracery look lively >/dev/null; set_ floating.shadow.enabled false; settle 2
  for pair in "slide|Slide" "slidevert|Slide up and down" "fade|Fade" "slidefade|Slide and fade"; do
    style=${pair%%|*}; label=${pair#*|}
    ws 1; set_ motion.workspaces "\"$style\""; settle 1.5
    normal; slowmo $k
    local d=$O/ws-$style; rm -rf "$d"; mkdir -p "$d"
    ( sleep 0.4; ws 2 ) &
    burst "$d" $(( 700 + $(settle_ms $k) ))
    wait
    normal
    frames "$d" $k "Switching workspaces: $label"
  done
  ws 1; normal
  "$M/gif.py" "$O/workspaces.gif" 720 120 $k "$O"/ws-slide "$O"/ws-slidevert "$O"/ws-fade "$O"/ws-slidefade
}

# One captioned still as a scene: shot, scaled, captioned, held HOLD cs.
still() { # still DIR CAPTION [HOLD]
  local d=$1; rm -rf "$d"; mkdir -p "$d"
  $R shot "$d/full.png"
  magick "$d/full.png" -resize 1280x "$d/000.png" && rm -f "$d/full.png"
  "$CAP" "$d/000.png" "$d/000.png" "$2" 20 tl
  echo "${3:-170}" > "$d/delays"
}
# The address of a window by workspace and class.
addr() { $R run hyprctl clients -j | jq -r --arg w "$1" --arg c "$2" '.[] | select(.workspace.name == $w and .class == $c) | .address' | head -1; }
focus() { $R run hyprctl dispatch "hl.dsp.focus({ window = \"address:$(addr "$1" "$2")\" })" >/dev/null; }

opening() { # a window opening and closing per style; the tiles make room on the spring
  local k=16 style label
  # Workspace 3 with one window: a second one opening splits the screen in
  # half, so the room it makes is big enough to see.
  [[ -n $(addr 3 com.mitchellh.ghostty) ]] || $R open com.mitchellh.ghostty 3
  $R tracery look lively >/dev/null; set_ floating.shadow.enabled false; ws 3; settle 2
  for pair in "omarchy|Opening windows: Omarchy's pop-in" "springpop|Opening windows: pop in on the spring" "grow|Opening windows: grow" "slide|Opening windows: slide"; do
    style=${pair%%|*}; label=${pair#*|}
    set_ motion.open "\"$style\""; settle 1
    normal; slowmo $k
    local d=$O/open-$style; rm -rf "$d"; mkdir -p "$d"
    ( sleep 0.3
      before=$($R run hyprctl clients -j | jq -r '[.[].address] | join(" ")')
      OPEN_SETTLE=0 $R open nvim 3 >/dev/null
      sleep "$(awk -v m="$(settle_ms $k)" 'BEGIN { print m / 1000 + 0.3 }')"
      a=$($R run hyprctl clients -j | jq -r --arg b "$before" '.[] | select(.address as $x | ($b | split(" ") | index($x)) | not) | .address' | head -1)
      [[ -n $a ]] && $R run hyprctl dispatch "hl.dsp.window.close({ window = \"address:$a\" })" >/dev/null ) &
    burst "$d" $(( 1200 + 2 * $(settle_ms $k) ))
    wait
    normal
    frames "$d" $k "$label"
  done
  "$M/gif.py" "$O/opening.gif" 720 100 $k "$O"/open-omarchy "$O"/open-springpop "$O"/open-grow "$O"/open-slide
}

decoration() { # a slideshow: Omarchy's own, the glow (and its sweep), a border, floating, dimming
  local k=4
  ws 1; $R tracery look omarchy >/dev/null; settle 2
  focus 1 nvim; settle 1
  still "$O/deco-1" "Omarchy's own look"
  $R tracery look lively >/dev/null; set_ floating.shadow.enabled false; settle 2
  still "$O/deco-2" "A glow inside the focused window's edge"
  # (The sweep once on focus isn't shown: on a theme's two border colours
  # it moves too few pixels to see at README size.)
  set_ tiled.border.enabled true; set_ tiled.border.width 3; set_ tiled.border.colors '["accent"]'; settle 2
  still "$O/deco-4" "A border in a theme colour"
  set_ tiled.border.enabled false
  set_ floating.border.same false; set_ floating.border.width 3; set_ floating.border.colors '["magenta"]'
  set_ floating.shadow.enabled true; set_ floating.shadow.range 40; set_ floating.shadow.colors '["accent"]'; set_ floating.shadow.opacity 0.7
  ws 2; settle 2.5
  focus 2 nvim; settle 1
  still "$O/deco-5" "Floating workspaces: their own border and a coloured halo"
  set_ floating.dim.same false; set_ floating.dim.enabled true; set_ tiled.dim.strength 0.45; settle 2
  still "$O/deco-6" "Unfocused floating windows dim; tiled ones can stay bright"
  set_ floating.dim.same true; set_ floating.dim.enabled false; ws 1; set_ tiled.dim.enabled true; settle 2
  still "$O/deco-7" "Or dim unfocused windows everywhere"
  set_ tiled.dim.enabled false; set_ floating.shadow.enabled false; set_ floating.border.same true
  GIF_STEP=${GIF_STEP:-4} GIF_COLORS=${GIF_COLORS:-128} gif "$O/decoration.gif" 720 170 "$O"/deco-1 "$O"/deco-2 "$O"/deco-4 "$O"/deco-5 "$O"/deco-6 "$O"/deco-7
}

themes() { # per theme: a hero (the panel beside the windows) and the floating workspace
  local t
  for t in ${THEMES:-ristretto hackerman catppuccin-latte ethereal}; do
    $R stop >/dev/null 2>&1 || true
    $R start "$t" | tail -1
    H=$(source "$XDG_RUNTIME_DIR/tracery-nested-media/env"; echo "$NESTED_HOME"); CFG=$H/.config/omarchy/tracery.json
    stage
    $R tracery look lively >/dev/null
    set_ floating.border.same false; set_ floating.border.width 3; set_ floating.border.colors '["accent"]'
    set_ floating.shadow.enabled true; set_ floating.shadow.range 40; set_ floating.shadow.colors '["accent"]'; set_ floating.shadow.opacity 0.7
    ws 1; settle 2; focus 1 nvim; settle 2.5
    $R shot "$O/plain-$t.png"
    $R tracery open >/dev/null; settle 1.5
    $R shot "$O/hero-$t.png"
    $R run omarchy-shell shell toggle io.github.cwilliams5.tracery >/dev/null 2>&1 || true; settle 1
    ws 2; settle 2; focus 2 nvim; settle 2.5
    $R shot "$O/float-$t.png"
  done
}

hero() { # the floating workspace's halos with the panel open on its Floating tab
  # (start the rig with RIG_PANEL_TAB=floating)
  $R tracery look lively >/dev/null
  set_ floating.border.same false; set_ floating.border.width 3; set_ floating.border.colors '["accent"]'
  set_ floating.shadow.enabled true; set_ floating.shadow.range 40; set_ floating.shadow.colors '["accent"]'; set_ floating.shadow.opacity 0.7
  # The windows on the left two thirds: the panel takes the right.
  local P=$M/place-window.sh
  ws 2; settle 1
  $R run bash "$P" "$(addr 2 com.mitchellh.ghostty)" 50 120 470 360 >/dev/null
  $R run bash "$P" "$(addr 2 nvim)" 240 330 450 380 >/dev/null
  focus 2 nvim; settle 2.5
  $R tracery open >/dev/null; settle 1.5
  $R shot "$O/hero-hybrid.png"
  $R run omarchy-shell shell toggle io.github.cwilliams5.tracery >/dev/null 2>&1 || true
}

# The wobble's spring K times slower too, after slowmo: stiffness / K^2,
# damping and the settle threshold / K. Hyprland's mesh adds each move to
# its points' displacement and its spring pulls them back, so a move and a
# spring both K times slower bend exactly as at real speed, stretched in
# time (the same bend, the same bounce).
slowmo_wobble() {
  local k=$1 r
  r=$($R run hyprctl eval "if hl.get_config(\"decoration.wobble.enabled\") then hl.config({ decoration = { wobble = { stiffness = hl.get_config(\"decoration.wobble.stiffness\") / ($k * $k), damping = hl.get_config(\"decoration.wobble.damping\") / $k, velocity_epsilon = hl.get_config(\"decoration.wobble.velocity_epsilon\") / $k } } }) end" || true)
  [[ $r == ok ]] || echo "slowmo_wobble: $r" >&2
}
# The rig's pointer (vptr/: a wlr virtual pointer), built once outside the
# repo, and only ever pointed at the hidden desktop: its socket and the real
# desktop's are often both called wayland-1, so the whole path is compared.
VPTR=$O/vptr
pointer_ready() {
  [[ -x $VPTR && $VPTR -nt $M/vptr/vptr.c ]] || bash "$M/vptr/build.sh" "$VPTR" || return 1
  local hidden real
  hidden=$($R run sh -c 'case $WAYLAND_DISPLAY in /*) printf %s "$WAYLAND_DISPLAY" ;; *) printf %s "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ;; esac')
  case ${WAYLAND_DISPLAY:-} in /*) real=$WAYLAND_DISPLAY ;; *) real=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/${WAYLAND_DISPLAY:-wayland-0} ;; esac
  [[ -S $hidden && $hidden != "$real" ]] || { echo "shoot.sh: the rig's display ($hidden) is missing or the real desktop's: no pointer" >&2; return 1; }
}
# drag ADDR DX DY ARC MS K [WIG N]: holds a window by its titlebar and drags it DX,DY
# (logical pixels) over MS milliseconds of real time, as a hand does: a
# frame's motion at a time (60 a second, each K times slower to match
# slowmo), easing in and out, bowed ARC pixels off the straight line and
# wavering WIG pixels up and down N times on the way, as a hand does, then
# lets go. A move from the pointer is the only kind Hyprland gives the
# wobble a grab point for (WindowEffectsController.cpp, onPositionUpdate):
# the bend anchored where the window is held, the rest pulling along.
drag() {
  local a=$1 dx=$2 dy=$3 arc=$4 ms=$5 k=$6 wig=${7:-0} wn=${8:-0} x y w
  read -r x y w < <($R run hyprctl clients -j | jq -r --arg a "$a" '.[] | select(.address == $a) | "\(.at[0]) \(.at[1]) \(.size[0])"')
  [[ -n $w ]] || { echo "drag: no window $a" >&2; return 1; }
  awk -v x="$x" -v y="$y" -v w="$w" -v dx="$dx" -v dy="$dy" -v arc="$arc" -v ms="$ms" -v k="$k" -v wig="$wig" -v wn="$wn" 'BEGIN {
    gx = x + w * 0.35; gy = y - 15                # on the titlebar (drawn above the reported top), clear of its buttons
    f = int(1000 / 60 * k); n = int(ms * 60 / 1000)
    printf "m %.1f %.1f\ns 300\nd\ns %d\n", gx, gy, f
    for (i = 1; i <= n; i++) {
      t = i / n; e = (1 - cos(3.14159265 * t)) / 2
      p = 3.14159265; v = wig * sin(2 * p * wn * t) * sin(p * t)
      printf "m %.1f %.1f\ns %d\n", gx + dx * e, gy + dy * e - arc * sin(p * t) + v, f
    }
    printf "s %d\nu\n", 3 * f
  }' | $R run "$VPTR" 1280 800
}
# A window moved or resized by an offset (logical pixels), animated.
nudge() { $R run hyprctl dispatch "hl.dsp.window.$1({ x = $3, y = $4, relative = true, window = \"address:$2\" })" >/dev/null; }

wobble() { # Jelly at the finest detail: the Omarchy logo's window on the floating workspace, dragged across and back by its titlebar, then grown and shrunk
  local k=6 d g n P=$M/place-window.sh
  pointer_ready || return 1
  # Omarchy's own move curve (no look), for the resizes.
  $R tracery look omarchy >/dev/null
  set_ wobble.style '"jelly"'; set_ wobble.detail '"finest"'; settle 2
  ws 2; settle 0.5
  g=$(addr 2 com.mitchellh.ghostty); n=$(addr 2 nvim)
  # The other window out of the way (workspace 5) for the scene, back after.
  [[ -n $n ]] && $R run hyprctl dispatch "hl.dsp.window.move({ workspace = \"5\", follow = false, window = \"address:$n\" })" >/dev/null
  $R run bash "$P" "$g" 40 150 660 420 >/dev/null; focus 2 com.mitchellh.ghostty; settle 1.5
  local step; step=$(awk -v k=$k 'BEGIN { print 0.8 * k }')
  normal; slowmo $k; slowmo_wobble $k
  d=$O/wobble-move; rm -rf "$d"; mkdir -p "$d"
  # Each drag: a brisk 0.6 s of real time (K times slower here), the first
  # wavering a little, the way back bowed and wavering more; then a moment
  # to wobble out before the next part.
  local held; held=$(awk -v k=$k 'BEGIN { print 0.3 + 0.6 * k + 0.05 * k }')
  ( sleep 0.4; drag "$g" 460 90 30 600 $k 30 2; sleep "$step"; drag "$g" -460 -90 -70 600 $k 45 2.5; sleep "$step"; nudge resize "$g" 180 140; sleep "$step"; nudge resize "$g" -180 -140 ) &
  burst "$d" $(awk -v s="$step" -v h="$held" 'BEGIN { print int((0.4 + 2 * h + 4 * s) * 1000) }')
  wait
  normal
  frames "$d" $k "Wobbly windows: Jelly"
  # 600 wide, 96 colours, 20 a second: under 5 MB with the clouds behind.
  GIF_COLORS=96 GIF_FRAME_MS=50 "$M/gif.py" "$O/wobble.gif" 600 100 $k "$d"
  set_ wobble.style '"off"'
  [[ -n $n ]] && $R run hyprctl dispatch "hl.dsp.window.move({ workspace = \"2\", follow = false, window = \"address:$n\" })" >/dev/null
}

# The frame of a fling burst furthest from both resting places (the first
# frame, at the left, and the one 0.85 s in, at the right): taken mid-move.
moving() { # moving DIR -> that frame's path
  local d=$1 n i best="" bestv=-1 l r v1 v2 v t0 tr
  n=$(ls "$d"/*.png | wc -l); l=$d/000.png
  t0=$(head -1 "$d/times"); i=0; tr=0
  while read -r t; do (( (t - t0) / 1000000 >= 850 )) && { tr=$i; break; }; i=$((i + 1)); done < "$d/times"
  r=$(printf '%s/%03d.png' "$d" "$tr")
  for ((i = 1; i < n; i++)); do
    local f; f=$(printf '%s/%03d.png' "$d" $i)
    [[ $f == "$r" ]] && continue
    # (compare exits 1 when the images differ, as they do here: not an error.)
    v1=$(magick compare -metric AE -fuzz 4% "$l" "$f" null: 2>&1 | cut -d' ' -f1 | cut -d. -f1) || true
    v2=$(magick compare -metric AE -fuzz 4% "$r" "$f" null: 2>&1 | cut -d' ' -f1 | cut -d. -f1) || true
    v=$(( v1 < v2 ? v1 : v2 ))
    (( v > bestv )) && { bestv=$v; best=$f; }
  done
  echo "$best"
}

blur() { # motion blur at the finest detail: the logo's window flung across the floating workspace, frozen mid-move, off and on
  local d g n P=$M/place-window.sh setting
  $R tracery look lively >/dev/null; set_ floating.shadow.enabled false
  set_ motion.duration 0.25; set_ motion.bounce 0.05; set_ motion_blur.detail '"finest"'
  ws 2; settle 0.5
  g=$(addr 2 com.mitchellh.ghostty); n=$(addr 2 nvim)
  [[ -n $n ]] && $R run hyprctl dispatch "hl.dsp.window.move({ workspace = \"5\", follow = false, window = \"address:$n\" })" >/dev/null
  $R run bash "$P" "$g" 40 170 660 420 >/dev/null; focus 2 com.mitchellh.ghostty; settle 1.5
  for setting in off on; do
    set_ motion_blur.enabled "$([[ $setting == on ]] && echo true || echo false)"; settle 1.5
    local best="" bestv=-1 try
    # Captures come every 40 to 150 ms and a fling lasts about 0.2 s: fling
    # a few times and keep the capture that caught the window furthest
    # from where it rests.
    for try in $(seq 16); do
      d=$O/blur-$setting-$try; rm -rf "$d"; mkdir -p "$d"
      ( sleep 0.3; nudge move "$g" 560 0; sleep 0.9; nudge move "$g" -560 0 ) &
      burst "$d" 1700
      wait
      for f in "$d"/*.jpg; do magick "$f" -resize 1280x "${f%.jpg}.png" && rm -f "$f"; done
      local m; m=$(moving "$d")
      local v; v=$(magick compare -metric AE -fuzz 4% "$d/000.png" "$m" null: 2>&1 | cut -d' ' -f1 | cut -d. -f1) || true
      (( v > bestv )) && { bestv=$v; best=$m; }
    done
    cp "$best" "$O/blur-$setting.png"
    "$CAP" "$O/blur-$setting.png" "$O/blur-$setting.png" "Motion blur $setting: a window mid-move" 20 tl
  done
  # The window's band at near full size, off above on (a smear is a few
  # pixels: shrunk to a README's width it would vanish), and a GIF that
  # switches between the two whole frames.
  local b
  b=$(for s in off on; do
    magick "$O/blur-$s.png" -crop 1280x360+0+0 +repage "$O/band-$s.png"
    echo "$O/band-$s.png"
  done)
  magick $b -append "$O/motion-blur.png"
  magick -delay 140 "$O/blur-off.png" -delay 140 "$O/blur-on.png" -resize 720x -colors 128 -layers OptimizePlus -loop 0 "$O/motion-blur.gif"
  echo "$O/motion-blur.png $O/motion-blur.gif"
  set_ motion_blur.enabled false; set_ motion.duration 0.29; set_ motion.bounce 0.15
  [[ -n $n ]] && $R run hyprctl dispatch "hl.dsp.window.move({ workspace = \"2\", follow = false, window = \"address:$n\" })" >/dev/null
}

case ${1:-} in
  stage|workspaces|opening|decoration|themes|hero|wobble|blur) "$1" ;;
  gif) shift; gif "$@" ;;
  slowmo) slowmo "${2:-8}" ;;
  normal) normal ;;
  *) echo "usage: shoot.sh stage | workspaces | opening | decoration | themes | hero | wobble | blur | slowmo K | normal" >&2; exit 2 ;;
esac
