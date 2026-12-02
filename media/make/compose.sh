#!/bin/bash
# The README's stills from the shoot's frames (shoot.sh): the hero and the
# theme grid, written to ../ (media/).
#   ./compose.sh               (HERO=<theme> for a plain hero-<theme>.png)
set -euo pipefail
M=$(cd "$(dirname "$0")" && pwd)
O=${MEDIA_OUT:-$XDG_RUNTIME_DIR/tracery-media}
OUT=$M/..
CAP=$HOME/.claude/skills/go-public/scripts/caption.sh
THEMES=${THEMES:-ristretto hackerman catppuccin-latte ethereal}

# The hero: the floating workspace's halos with Tracery's panel beside them
# (shoot.sh hero), at 1600 px wide.
magick "$O/hero-${HERO:-hybrid}.png" -resize 1600x "$OUT/hero.png"
# The motion GIFs and the decoration slideshow, as shoot.sh made them.
for g in workspaces opening decoration; do [[ -f $O/$g.gif ]] && cp "$O/$g.gif" "$OUT/$g.gif"; done

# The theme grid: the floating workspace (border and halo in the accent) in
# each theme, two by two, captioned with the theme's name.
tmp=$(mktemp -d)
for t in $THEMES; do
  magick "$O/float-$t.png" -resize 960x "$tmp/$t.png"
  "$CAP" "$tmp/$t.png" "$tmp/$t.png" "$t" 18 bl
done
# shellcheck disable=SC2046
magick montage $(for t in $THEMES; do echo "$tmp/$t.png"; done) -tile 2x -geometry +6+6 -background '#15171E' "$tmp/grid.png"
magick "$tmp/grid.png" -quality 88 "$OUT/themes.jpg"
rm -rf "$tmp"
ls -la "$OUT/hero.png" "$OUT/themes.jpg" | awk '{print $5, $9}'
