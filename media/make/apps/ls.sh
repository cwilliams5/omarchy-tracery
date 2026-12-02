#!/bin/bash
# Omarchy's themes folder as a listing, redrawn on resize (a Files stand-in).
draw() { printf '\e[2J\e[H\e[?25l\n'; eza --icons=always --grid --color=always /usr/share/omarchy/themes 2>/dev/null || ls --color=always /usr/share/omarchy/themes; }
trap draw WINCH
draw
while :; do sleep 1 & wait $!; done
