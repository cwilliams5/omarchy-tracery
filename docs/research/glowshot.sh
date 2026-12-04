#!/bin/bash
# Stage one screenshot in a disposable nested Hyprland: Omarchy's titlebar
# plugin on a floating window, with border, shadow and inner glow all on.
# usage: glowshot.sh <out.png> <border> <shadow> <glow> <bg>
#
# UNSEALED: DON'T RUN. Kept as the record of how the titlebar screenshots
# were made (2026-11-24). It starts a visible Hyprland on the real session
# bus with the real HOME and XDG folders, so services it starts reach the
# real session (see tests/nested.sh and the omarchy-plugin skill's
# testing.md, "Sealing a test"). For a new shot, use tests/nested.sh.
echo "glowshot.sh is unsealed and kept only as a record; use tests/nested.sh" >&2
exit 1
set -euo pipefail
OUT=$1 BORDER=$2 SHADOW=$3 GLOW=$4 BG=$5
SCR=$(mktemp -d "${TMPDIR:-/tmp}/glowshot.XXXXXX")
cat > "$SCR/hyprland.lua" <<LUA
hl.monitor({ output = "", mode = "1400x900@60", position = "0x0", scale = 1 })
hl.config({
  general = { gaps_in = 0, gaps_out = 0, border_size = 4, col = { active_border = $BORDER } },
  decoration = {
    rounding = 0,
    shadow = { enabled = true, range = 40, render_power = 2, color = "$SHADOW" },
    glow = { enabled = true, range = 22, render_power = 2, color = "$GLOW" },
  },
  animations = { enabled = false },
  input = { follow_mouse = 0 },
  misc = { disable_hyprland_logo = true, disable_splash_rendering = true, background_color = "$BG" },
})
hl.window_rule({ name = "demo", match = { class = "glow-demo" }, float = true, size = { 860, 520 }, center = true })
hl.plugin.load("/usr/lib/omarchy-hyprland-titlebars/titlebars.so")
if hl.plugin and hl.plugin.hyprbars then
  hl.config({ plugin = { hyprbars = {
    enabled = true, bar_height = 30, bar_color = "rgb(272822)", col = { text = "rgb(f8f8f2)" },
    bar_text_font = "monospace", bar_text_size = 12, bar_text_align = "left", bar_padding = 10,
    bar_part_of_window = true, bar_precedence_over_border = true,
  } } })
end
LUA
PARENT=$(hyprctl instances -j | python3 -c 'import json,sys;i=json.load(sys.stdin);assert len(i)==1;print(i[0]["wl_socket"])')
export XDG_RUNTIME_DIR_PARENT=$XDG_RUNTIME_DIR
envn=(env -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$SCR" AQ_BACKEND=wayland WAYLAND_DISPLAY="$XDG_RUNTIME_DIR/$PARENT" HYPRLAND_NO_SD_NOTIFY=1 HYPRLAND_NO_SD_VARS=1)
"${envn[@]}" Hyprland --config "$SCR/hyprland.lua" >"$SCR/compositor.log" 2>&1 &
HPID=$!
cleanup() { kill "${FPID:-}" 2>/dev/null || true; kill "$HPID" 2>/dev/null || true; sleep 0.5; kill -9 "$HPID" 2>/dev/null || true; rm -rf "$SCR"; }
trap cleanup EXIT
sig=""; sock=""
for _ in $(seq 80); do
  if out=$(XDG_RUNTIME_DIR="$SCR" hyprctl instances -j 2>/dev/null) && [[ $out == *instance* ]]; then
    sig=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])[0]["instance"])' "$out")
    sock=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])[0]["wl_socket"])' "$out"); break
  fi
  sleep 0.1
done
[[ -n $sig ]] || { echo "nested did not start"; cat "$SCR/compositor.log" | tail -20; exit 1; }
N=(env XDG_RUNTIME_DIR="$SCR" HYPRLAND_INSTANCE_SIGNATURE="$sig" WAYLAND_DISPLAY="$sock")
sleep 0.5
"${N[@]}" hyprctl reload >/dev/null; sleep 0.3
"${N[@]}" foot --app-id=glow-demo --title="Example window" sleep 30 >/dev/null 2>&1 &
FPID=$!
for _ in $(seq 60); do [[ $("${N[@]}" hyprctl clients -j) == *glow-demo* ]] && break; sleep 0.1; done
sleep 0.8
echo "plugins: $("${N[@]}" hyprctl plugin list | head -1)"; echo "configerrors: [$("${N[@]}" hyprctl configerrors | tr -d '\n')]"
mon=$("${N[@]}" hyprctl monitors -j | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["name"])')
geo=$("${N[@]}" hyprctl clients -j | python3 -c 'import json,sys
c=[c for c in json.load(sys.stdin) if c["class"]=="glow-demo"][0]
x,y=c["at"]; w,h=c["size"]
print(f"{x-90},{y-120} {w+180}x{h+210}")')
"${N[@]}" grim -g "$geo" "$OUT"
echo "saved $OUT"
