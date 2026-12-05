<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="branding/framed/lockup-dark.svg">
    <img alt="Tracery" src="branding/framed/lockup-light.svg" width="360">
  </picture>
</h1>

**Window motion and decoration for Omarchy.** Springs, workspace and
open/close styles, a glow on the focused window, borders, coloured shadows
and dimming, with tiled and floating workspaces styled apart.

![Tracery's panel beside a desktop whose focused window glows](media/hero.png)

Hyprland can already animate windows on a spring, slide workspaces, glow
around the focused window and dim the rest. Omarchy switches on only a few
of those settings. Tracery brings out the rest, in a panel in Omarchy's own
style, applied on top of Omarchy's look and undone when you turn it off. In
Gothic windows, tracery is the stonework that holds the glass; this one
traces how your windows move and glow.

## What you get

- **Windows that move on a spring.** Tiles making room, swaps, maximize and
  float on a spring with the settle time and bounce you pick, or Omarchy's
  own curve.
- **Workspace switches with a style.** Omarchy's are instant; slide, slide
  up and down, fade, or slide and fade.

  ![Switching workspaces in four styles](media/workspaces.gif)

- **Windows opening and closing your way:** Omarchy's pop-in, a pop-in on
  the spring, a bigger pop, fade, slide or grow.

  ![A window opening and closing in four styles, the others making room](media/opening.gif)

- **A glow on the focused window,** just inside its edge, in your theme's
  border colours, sweeping once around a window when it gains focus.
- **Borders, coloured shadows and dimming:** a border in a theme colour,
  dimming of unfocused windows, and on floating workspaces a border and a
  coloured halo of their own.

  ![Omarchy's look, then the glow, a border, a floating workspace's own border and halo, and dimming](media/decoration.gif)

- **Tiled and floating workspaces styled apart.** Floating workspaces
  (Super + L) can have their own border, shadow and dimming: say, no
  dimming where windows tile, and dimming where they float.
- **Looks:** Spring, Glide, Lively and Calm set everything at once, and
  "Omarchy" puts Omarchy's own back. Wear one from the panel, the top-bar
  icon, or a key.
- **Apps of their own:** an app can open its own way, never animate, or
  never dim (a video player).
- **It follows your theme.** Colours are your theme's palette names, so a
  theme change recolours everything.

  ![A floating workspace's border and halo in four themes: ristretto, hackerman, catppuccin-latte, ethereal](media/themes.jpg)

- **Omarchy stays in charge.** Appearance > Animations Off and No Gaps still
  win; Tracery never reloads Hyprland during an Omarchy update; turning
  Tracery off puts Omarchy's look back.

## Why one more

A handful of marketplace plugins already reached some of these effects.
Every one was read in full, code and all, before Tracery was written. Each
fell short of the bar below somewhere, and none styled tiled and floating
workspaces apart. Tracery exists to clear all of it:

- **Removing it removes it.** Some plugins add a line to `hyprland.lua`
  that outlives them, or leave their springs running after `omarchy plugin
  remove`. Tracery edits your Hyprland config only when you ask it to, takes
  out exactly what it added, and turning it off or removing it puts
  Omarchy's look back.
- **On top of Omarchy, never over it.** Some switch shadows on for every
  window or override your gaps. Tracery sets only what you changed, on top
  of Omarchy's look: shadows stay where Omarchy puts them (floating
  workspaces), and Omarchy's toggles still win.
- **Settings can't become code.** In one, text from a setting could reach
  Hyprland's Lua, where one wrong character ran the rest as code. Only
  choices from fixed lists, clamped numbers and colours reach Tracery's;
  app names go through one quoting function, tested with hostile input.
- **Native only.** Some build a compositor plugin on your machine: it needs
  rebuilding when Hyprland updates, and when it crashes it takes your
  session with it. Every effect Tracery shows is a setting Hyprland already
  has.
- **Windows only.** One exposes every Hyprland option, render and
  performance ones included, some of which can freeze a desktop. Tracery
  covers how windows move and look, and nothing else.
- **Nothing animates forever unless you ask.** Some redraw a ring every
  frame, or swap colours every few seconds, by default. Tracery's sweeps
  run once; the looping one stays off until you turn it on, and is
  labelled as a battery cost.

## Install

```bash
omarchy plugin add https://github.com/cwilliams5/omarchy-tracery --enable
```

Its icon appears on the top bar's right: the looks, and the panel. Then,
optionally:

- **A key for the panel:** add to `~/.config/hypr/bindings.lua`
  ```lua
  o.bind("SUPER + ALT + T", "Tracery", { panel = "io.github.cwilliams5.tracery" })
  ```
- **Appearance > Tracery in the Omarchy menu:** the panel's "Add" button
  under "Omarchy menu". The row hides itself whenever Tracery isn't running.
- **Load with Hyprland:** the panel's "Add" button under "Load with
  Hyprland" puts three lines at the end of `~/.config/hypr/looknfeel.lua`
  so Hyprland loads your look itself on every reload: no flash of Omarchy's
  look after a reload, and Tracery stops emptying Hyprland's list of config
  errors (`hyprctl configerrors`) after one. Worth it if you or your tools
  check that list. Without Tracery the lines do nothing, and if Hyprland
  reports an error in `looknfeel.lua` once they're in, Tracery says so,
  with how to take them out. Added with Tracery 1.0.0 or 1.0.1? Those
  lines load without the checks newer ones make, so Tracery replaces them
  with its current ones the first time it starts (keeping a copy of the
  file) and tells you. If it can't do that safely, it leaves them, says
  why, and the panel's Update does it.

Hide the icon with the switch in its dropdown or the panel, not by dragging
it off the bar: with `--enable`, Omarchy lists Tracery only through the
icon, and dragging it off turns Tracery off. `omarchy plugin enable
io.github.cwilliams5.tracery` brings it back.

**Dependencies:** none beyond Omarchy (4.5, with Hyprland's Lua config).
Tracery runs tools Omarchy already has: hyprctl, jq, flock, timeout and
notify-send. Only for development: node, Lua 5.5 and Quickshell for the
tests; foot and grim for the nested test; and for the media, also
ImageMagick, imv, Neovim, btop and python3.

**What it changes:** it applies its settings to the running Hyprland and
keeps only its own files: `~/.config/omarchy/tracery.json` (your settings),
`~/.local/state/tracery/` (private to your account: copies of your files
from before Tracery changed them) and a private folder in
`$XDG_RUNTIME_DIR` (the look Hyprland loads, also for "Load with
Hyprland"). It checks both folders are private before writing there (and
again if one was deleted meanwhile), writes nothing when they aren't, and
counts a write as done only once the file reads back as written. Turned
off, it removes the files Hyprland would run. It edits `looknfeel.lua`
and the Omarchy menu file only when you press their "Add" buttons (a marked block
or one row, each after a backup, or not at all), and takes out exactly what
it added. The one exception: lines an earlier Tracery added to
`looknfeel.lua`, which it replaces once with its current ones. It never
writes your other config, nor Omarchy's `shell.json` itself: `icon show`
asks Omarchy to put the icon back on the bar if you dragged it off.

## Uninstall

First, in the panel, press "Remove" under "Load with Hyprland" and under
"Omarchy menu" if you added them (or `omarchy-shell tracery line remove`
and `omarchy-shell tracery menu remove`). Then:

```bash
omarchy plugin remove io.github.cwilliams5.tracery
```

Hyprland reloads and Omarchy's look is back. To forget your settings too:
`rm -r ~/.config/omarchy/tracery.json ~/.local/state/tracery`. Removed
without pressing "Remove" first, the three lines and the menu row stay but
do nothing (the row stays hidden); delete them by hand when you like.

## Resources

Nothing polls. Every timer in Tracery runs once after something happens (a
save, a reload, a window opening), apart from the top-bar icon looking for
Tracery's service when the shell starts (found at once as a rule, given up
after about two minutes), and its two file watchers cost nothing until the
file changes. An applied look costs Hyprland nothing while
nothing moves: Omarchy's own, Spring, Glide, Lively and Calm all measured 0
to 10 ms of CPU over 20 idle seconds. The one exception is opt-in: a glow or
border **sweep on loop** redraws every window opened after it, every frame,
about 4% of a CPU core on one 1920x1080 screen and more on a HiDPI one,
which is why the panel labels it as a battery cost.

**Tested with** Omarchy 4.5.0, Hyprland 0.56.2 (Lua config), Quickshell
0.3.2 and Qt 6.12, on a HiDPI laptop at 2x.

## Known limits

- **Turning the glow off for floating windows alone** needs Hyprland 0.57's
  per-window `no_glow`; on 0.56 that switch says so.
- **The glow** is drawn around a window's surface, so it skips Omarchy's
  floating titlebars, and Hyprland draws it with square corners.
- **Hyprland has one dim strength** for every window: tiled and floating
  windows can dim or not on their own, at the same strength.
- **Dimming tiled and floating windows apart** goes by each window's own
  state when floating windows dim and tiled ones don't, and by workspace
  when tiled windows dim and floating ones don't. Either way a window
  floating over a tiled workspace (a dialog) dims.
- **Without "Load with Hyprland",** Tracery applies your look a moment after
  each Hyprland reload, which empties `hyprctl configerrors` (Hyprland's red
  error bar still shows).
- **A change that takes something away** (a setting turned off, a look
  with less in it) reloads Hyprland once, since Hyprland can't unset it in
  place: Omarchy's look shows for a moment.

## Built on

- [Hyprland](https://hyprland.org): every effect Tracery shows is
  Hyprland's own (spring and bezier curves, animation styles, the glow,
  shadows, borders, dimming).
- [Omarchy](https://omarchy.org): the platform, its look, toggles, floating
  workspaces and menu extensions.
- [Tricky Tiles](https://github.com/denonmaryland/omarchy-tricky-tiles)
  (MIT): the formula from settle time and bounce to a spring's stiffness and
  dampening.
- [Hyprforge](https://github.com/AbdulazizAlwabel/omarchy-hyprforge) (MIT):
  design ideas: theme colour names resolved at load, only changed settings,
  validate and roll back.
- Sash, Kumiko, Latch and Transom (cwilliams5): the loading pattern, safe
  Lua quoting, the optional top-bar icon and its settings, and the hidden
  Omarchy desktop the media is shot in.

---

The rest of this page is the reference: every setting, the commands, and
how it works.

## Settings

`~/.config/omarchy/tracery.json` holds only what you set; everything left
out is Omarchy's own. The panel writes it, and you can edit it by hand:
a bad value is reported and keeps its last good value, and keys Tracery
doesn't know are kept.

| Setting | Default | What |
|---|---|---|
| `motion.moves` | `omarchy` | `spring`: windows move and resize on the spring below |
| `motion.duration` | `0.29` | the spring's settle time, 0.1 to 1.5 seconds |
| `motion.bounce` | `0.15` | how far it overshoots, 0 to 0.6 |
| `motion.workspaces` | `omarchy` | `instant`, `slide`, `slidevert`, `fade`, `slidefade`, `slidefadevert` (on the spring when `moves` is) |
| `motion.open` | `omarchy` | windows opening and closing: `springpop`, `bigpop`, `fade`, `slide`, `grow` |
| `tiled.glow.enabled` | `false` | a glow inside the focused window's edge |
| `tiled.glow.range`, `.power`, `.opacity` | `8`, `2`, `0.8` | its size (1 to 40 px), softness (1 soft to 4 sharp), strength |
| `tiled.glow.colors` | `["theme"]` | up to 3: `theme` (your border's), a palette name, or `#rrggbb` |
| `tiled.glow.unfocused` | `0` | the same glow on unfocused windows, this much as strong |
| `tiled.glow.sweep`, `.sweep_time` | `once`, `1` | `off`, `once` on focus, or `loop` (a battery cost); seconds per sweep |
| `tiled.border.enabled` | `false` | a border of its own |
| `tiled.border.width`, `.colors`, `.unfocused`, `.angle` | `2`, `["theme"]`, `["theme"]`, `45` | its width, focused and unfocused colours, gradient angle |
| `tiled.border.sweep`, `.sweep_time` | `off`, `1` | as the glow's |
| `tiled.dim.enabled` | `false` | dim unfocused windows |
| `tiled.dim.strength`, `.fade` | `0.2`, `0.3` | how much (one value for every window), seconds to fade |
| `floating.glow.same` | `true` | `false`: no glow on floating windows (Hyprland 0.57) |
| `floating.border.same` | `true` | `false`: their own border (`.width`, `.colors`, `.angle`) |
| `floating.dim.same` | `true` | `false`: `floating.dim.enabled` decides on its own |
| `floating.shadow.enabled` | `false` | style the shadow Omarchy gives floating windows (`.range`, `.power`, `.colors`, `.opacity`) |
| `apps` | `[]` | up to 50 `{ "class", "open", "animate", "dim" }`: an app's own open style, no animation, or never dimmed |
| `icon` | `true` | the top-bar icon |

Palette names: `accent`, `selection`, `muted`, the foreground and
background shades, and the theme's terminal colours (`red`, `yellow`,
`green`, `cyan`, `blue`, `magenta`, `orange`, `brown`, ...), resolved when
Hyprland loads, so they follow theme changes.

## Commands

`omarchy-shell tracery <command>`, for keys and scripts:

| Command | What |
|---|---|
| `open` | the panel |
| `look <id>`, `nextLook`, `looks` | wear a look, wear the next one, list them |
| `set <path> <json>` | change one setting (`set motion.bounce 0.3`) |
| `status`, `apply` | what's applied and why; apply again |
| `icon show\|hide\|state` | the top-bar icon (`show` puts it back on the bar if it was dragged off) |
| `menu add\|remove\|state` | the Omarchy menu row |
| `line add\|remove\|state\|text` | "Load with Hyprland" (`text` prints the lines, to add by hand) |

## How it works

Tracery's service turns your settings into one Lua chunk of Hyprland's own
settings (curves, animations, decoration options and window rules), writes
it to a file in its runtime folder, has Hyprland load it with `hyprctl
eval` (so your settings never show in the process list), and does it again
after every config reload. Only
choices from fixed lists, clamped numbers and colours ever reach that Lua;
app classes go through one quoting function. A setting that takes
something away (a rule Hyprland can't unset) reloads Hyprland once,
never while Omarchy's update guard holds reloads. Turning Tracery off
reloads Hyprland, which puts Omarchy's own settings back.

Floating workspaces are styled through window rules on Omarchy's
`omarchy-floating-workspace` tag. Omarchy's toggles are checked each time:
Animations Off stands down the motion and the glow, No Gaps the border.

## Developing

```bash
tests/run              # node and the shell parts offscreen
tests/nested.test.sh   # end to end, in a private nested Hyprland
node tests/mutate.js   # the mutation check (--all for the nested-only ones)
```

`CLAUDE.md` has the design, the rules and the platform facts; the media is
made with `media/make/` (a hidden Omarchy desktop in a nested Hyprland).

## License

MIT
