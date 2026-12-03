#!/bin/bash
# caption.sh in.png out.png "text" [pointsize=22] [where=tl]
#
# A label in a dark rounded pill on a frame, for GIFs whose frames need a word
# of explanation ("workspace 8 · 3 windows"). Uses the JetBrains Mono Nerd
# Font Omarchy ships.
#
# where: tl tr bl br (corners), tc bc (top or bottom center), each 16 px in
# from the edges, or +X+Y for the pill's top-left corner in image pixels. Put
# it where it covers nothing the frame is showing off.
set -euo pipefail
in=${1:?in.png}; out=${2:?out.png}; text=${3:?text}; size=${4:-22}; where=${5:-tl}
font=$(fc-match -f '%{file}' 'JetBrainsMono Nerd Font:style=Regular')
width=$(magick -font "$font" -pointsize "$size" label:"$text" -format '%w' info:)
read -r iw ih < <(magick identify -format '%w %h\n' "$in[0]")
pw=$((width + 44)); ph=$((size * 2)); m=16
case "$where" in
  tl) px=$m; py=$m ;;
  tr) px=$((iw - pw - m)); py=$m ;;
  bl) px=$m; py=$((ih - ph - m)) ;;
  br) px=$((iw - pw - m)); py=$((ih - ph - m)) ;;
  tc) px=$(((iw - pw) / 2)); py=$m ;;
  bc) px=$(((iw - pw) / 2)); py=$((ih - ph - m)) ;;
  +*+*) IFS=+ read -r _ px py <<< "$where" ;;
  *) echo "caption: where is tl tr bl br tc bc or +X+Y, not '$where'" >&2; exit 2 ;;
esac
magick "$in" \( -size "${pw}x$ph" xc:none -fill '#00000099' \
  -draw "roundrectangle 0,0 $((pw - 1)),$((ph - 1)) 10,10" \) -geometry "+$px+$py" -composite \
  -font "$font" -pointsize "$size" -fill '#f8f8f2' -gravity NorthWest \
  -annotate "+$((px + 22))+$((py + size / 2 + 2))" "$text" "$out"
