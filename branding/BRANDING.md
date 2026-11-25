# Tracery branding

Picked (2026-11-24): **Framed**, in `framed/`, in the **Stained glass**
palette (cobalt and ruby). The other marks are in `alternatives/`; the
rounds that settled the name (Tracery against Stile) and the mark are in
`alternatives/naming-comparisons/`.

## The name

- **Tracery** is the ornamental stonework in the upper part of a Gothic
  window: the curved bars that divide its glass into arches, circles and
  petals. It is decoration *of windows*, which is what Tracery does to
  Omarchy's windows: borders, glow, shadow, dimming.
- **To trace** is to follow a path. Every animation Tracery shapes follows a
  traced curve (a spring, an easing curve), and the glow on a focused window
  traces its edge when it turns on.
- It joins **the window family** of Omarchy tools: Transom, Sash and Latch
  are parts of a window, and Kumiko is the lattice inside one.

It is not related to the Tracery text-generation library (tracery.io), and
it has nothing to do with tracing or debugging tools.

**Other finalists:**
- **Stile:** the upright side pieces of a sash frame, pronounced "style".
  The cleanest family fit and a good pun, but it couldn't carry a mark that
  was more than a letter S, and it says nothing about motion. Its best mark
  (Glow: the family window with a glow around it) is in
  `alternatives/naming-comparisons/stile-glow.png`.
- **Oriel** (an ornamental bay window; sounds like *aureole*, a halo),
  **Casement** (a window that swings open on hinges), **Glint** (a flash of
  light off glass), **Bezel** (a screen's frame; sounds like Bézier),
  **Flourish** (an ornamental curve, and a sweeping gesture).

**Avoid in later renames:** none recorded. Already taken nearby: Lattice,
Glaze, Shutter (a Linux screenshot tool), Sway (a compositor).

## The logo

**Framed:** the family's rounded-square window, holding a pointed Gothic
window of stained glass, leaded into four panes of two glasses (cobalt and
ruby). The frame is the plain window; the glass inside is how Tracery
dresses it. It echoes the name's first layer (Gothic window ornament), and
it reads as stained glass at a glance while keeping the silhouette Transom,
Sash, Latch and Kumiko share. In one-colour themes the panes become full
and half tones of the line colour, so it still reads.

Alternatives (in `alternatives/`):
- **Stained glass** (round 2): the pointed window on its own. The most
  direct read, but it broke the family's rounded-square silhouette; Framed
  is this mark inside the family frame.
- **Softened** (round 3): the pointed window with rounded bottom corners.
  Still not a rounded square, and it drifted toward a shield shape.
- **Leaded** (round 3): the rounded square as a panel of glass leaded into
  two lancets. Two arches side by side read as hills, or bullets.
- **Lancet** (round 2): the family window with Gothic tracery bars and one
  lit lancet. Read as "a ball on two hills" rather than Gothic.
- **Traced** (round 1): a pointed arch with a point of light tracing its
  outline (the motion layer). Didn't say "Gothic window"; an earlier draft
  read as a keyhole.
- **Lancets** (round 1): the arch holding two lit lancet panes. Read as an
  "M", or a chapel.

## Voice

Plain and practical. Windows terms where they help. No hype, no emoji.
"Tracery" in sentences; the lowercase wordmark only as a logo.

Describe effects by what the user sees ("windows slide into place with a
small bounce", "a glow on the focused window"), and use Hyprland's own
words (spring, bezier, glow, the names of animations) only where a setting
needs them.

## Palette

| Role | Name | Hex |
|---|---|---|
| Background | Leading | `#15171E` |
| Accent (the first glass) | Cobalt | `#5B7FF0` |
| Highlight (the second glass) | Ruby | `#E0475B` |
| Text | Limestone | `#EEE8DD` |

Contrast: text on background 14.7:1; cobalt 4.9:1 on the background and
3.7:1 on white; ruby 4.5:1 and 4.0:1. Both glasses hold on light, so there
is no separate accent for light backgrounds.

Tracery's own UI follows the user's Omarchy theme. This palette is for the
logo, README art and the social preview.

## Rules for the logo

- **One color first** (`currentColor`), so it can follow a theme. The two
  glasses are optional: in one colour they are full and half tones.
- **It reads at 16px.**
- **Drawn as paths:** no fonts needed.
- **`build.py` regenerates everything:** `python3 branding/build.py`. It
  extends the family's generator with a second accent: marks may use
  `var(--highlight, currentColor)` with `opacity="HLOPACITY"`, which become
  the highlight colour in colour renders and a 45% tone in one-colour ones.

## Files

- `framed/`: the picked mark: `icon.svg` (one colour), `icon-color.svg`,
  `wordmark.svg`, `wordmark-color.svg`, `lockup-dark.svg` and
  `lockup-light.svg` (for the README header), `tile.svg` (the app tile),
  `preview.png`.
- `alternatives/<name>/`: the other marks, each with a preview sheet.
- `alternatives/naming-comparisons/`: Stile's marks and the grids from the
  three rounds.
- `build.py`: the generator.
- `../icon.svg`: the app tile at the repo root, used by store listings and
  launchers.
