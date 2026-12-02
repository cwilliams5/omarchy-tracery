#!/bin/bash
# The Omarchy logo, centred, redrawn whenever the window is resized.
draw() {
  local cols lines w h
  cols=$(tput cols); lines=$(tput lines)
  mapfile -t L < /usr/share/omarchy/logo.txt
  w=0; for l in "${L[@]}"; do (( ${#l} > w )) && w=${#l}; done
  h=${#L[@]}
  printf '\e[2J\e[H\e[?25l'
  local top=$(( (lines - h) / 2 )) left=$(( (cols - w) / 2 ))
  (( top < 0 )) && top=0; (( left < 0 )) && left=0
  for i in "${!L[@]}"; do printf '\e[%d;%dH\e[34m%s' $(( top + i + 1 )) $(( left + 1 )) "${L[$i]}"; done
}
trap draw WINCH
draw
while :; do sleep 1 & wait $!; done
