# CLAUDE.md: Tracery

For an agent (or the maintainer, months later) picking this up with no memory
of how it was built. Read this first. Then read `docs/PLAN.md` (what's left
to build), `README.md` (what users see), `branding/BRANDING.md` (the name,
logo and palette) and `docs/research/` (the prototype and the landscape).
The reasons below matter as much as the rules.

This file becomes public with the repo: no personal details, nothing about
Cody's work setup.

## Status (2026-11-24)

Identity done, development starting: phase A of `docs/PLAN.md`. Nothing is
built or installed yet; the repo is private. The maintainer's machine runs
Tracery's prototype, the no-plugin "Motion playground"
(`docs/research/playground/`), which Tracery replaces at its first deploy
(PLAN A8).

## What Tracery is

An Omarchy shell plugin that brings out the window animation and decoration
settings Hyprland already has. Omarchy exposes only a few of them (gaps,
corners, window opacity, animations on or off). Tracery adds:

- **Motion:** spring curves with a chosen speed and bounce (or bezier
  curves) for window moves and resizes, workspace switches and windows
  opening and closing, with Hyprland's styles for each (slide, slide-fade,
  fade, pop-in, grow...).
- **Decoration:** the border, the inner glow on the focused window, a
  coloured shadow or halo, and dimming of unfocused windows, in theme
  colours.
- **Tiled and floating styled apart**, per-app rules, presets ("looks") and
  saved profiles.

It changes how windows *look and move*, nothing else: no input, gestures,
layouts, keybindings, gaps, performance or render options. Window behaviour
(maximize, snapping, zones) is Sash's; the taskbar is Transom's.

## Design: why another one (the README's "why this exists")

Written with Cody on 2026-11-24, after reading every marketplace plugin in
this space (`docs/research/landscape.md`). Keep it true; the README's
justification is built from it.

1. **Tight scope: windows' animation and decoration only.** Motion (springs
   and curves per animation, styles for workspace switches, open/close and
   layers) and decoration (border, glow, shadow/halo, dim). No input, layout
   or performance settings: Hyprforge exposes all ~350 options, including
   one that froze a test machine.
2. **Tiled and floating styled apart,** using Omarchy's floating-workspace
   tag (`omarchy-floating-workspace`): for example a glow on tiled windows
   and a border around window and titlebar on floating ones. Nobody else
   offers it.
3. **Built on top of Omarchy, never over it.** Only the settings the user
   changed are written. They take effect before Omarchy's toggles, so
   Appearance > Animations Off still wins. Colours are theme palette names,
   resolved when Hyprland loads, so they follow theme changes. Shadows are
   never switched on everywhere (Omarchy keeps them to floating
   workspaces).
4. **Loading the Sash way.** The plugin's service applies the settings to
   the running Hyprland and applies them again after every config reload;
   disabling or removing the plugin undoes them. An optional documented line
   makes Hyprland load them itself at startup.
5. **Safe by construction.** Only choices from fixed lists, clamped numbers
   and colours reach the generated Lua, never raw text. Validate, write,
   apply, read Hyprland's errors, roll back on failure. Anything that
   animates forever is labelled as a battery cost and off by default.
6. **Native only: no compiled compositor plugin.** Nothing to rebuild when
   Hyprland updates, nothing that can take the session down. (Border FX and
   hyprtitles compile one on the user's machine.)
7. **Omarchy-native UI:** a panel in Omarchy's own kit, with presets, a
   speed/bounce spring editor, Tiled/Floating tabs, per-app rules and
   profiles; IPC commands for keybindings (cycle looks); an optional bar
   widget.

## The people and the projects around it

- **Maintainer: Cody** (GitHub `cwilliams5`). Came to Linux from Windows and
  knows Windows deeply. Explain Linux things plainly, with Windows
  comparisons where they help. Cody reviews anything outward-facing
  (publishing, posting, filing upstream) before it happens, and writes any
  upstream bug report in his own words.
- **Sister projects** (Cody's; read their CLAUDE.md before touching shared
  ground):
  - **Sash** (`cwilliams5/omarchy-sash`): Windows-style maximize on floating
    workspaces, and later snapping and zones. Sash owns window *behaviour*;
    its visuals (a snap preview, zone highlights) follow Tracery's motion
    settings rather than owning global animation. Sash briefly turns a
    window's animation off (`no_anim`) while it maximizes: leave that alone.
    Its loader (branch `loader`, `docs/DESIGN.md` "Loading as an Omarchy
    plugin") is the pattern for rule 4.
  - **Transom** (taskbar), **Latch** (Alt+Tab), **Kumiko** (workspaces),
    **Locus** (night light: a screen shader Tracery must never touch),
    **Legend**, **Quiesce**, **Legato**. Transom's CLAUDE.md is the
    reference for an optional widget and a settings file; Kumiko's rule 6
    and Latch's rules 2 and 3 for Lua that reaches Hyprland.
- **On Cody's laptop:** working copy `~/Work/omarchy-tracery`. Not installed.
  The prototype lives in his dotfiles (`~/.config/hypr/looknfeel.lua`
  requires `hypr.motion`; `~/.local/bin/hypr-motion`; menu rows in
  `~/.config/omarchy/extensions/omarchy-menu.jsonc`). At the first deploy
  (PLAN A8) remove all three, add Tracery to the dotfiles'
  `home/.chezmoidata/plugins.yaml`, and follow that repo's CLAUDE.md.
- **Origin:** a review of six cosmetic plugins (2026-11-24) found nothing
  worth installing; the effects Cody liked turned out to be native Hyprland
  settings. The prototype proved them in the Omarchy menu the same day, and
  a deep review of Hyprforge supplied the design ideas and the mistakes to
  avoid (`docs/research/`).

## Identity

- Name: Tracery. Repo: `cwilliams5/omarchy-tracery` (private until go-public).
- Ids:
  - plugin id `io.github.cwilliams5.tracery`
  - settings file `~/.config/omarchy/tracery.json` (hand-editable, so
    dotfile managers can track it; outside the plugin folder)
  - IPC target `tracery` (`omarchy-shell tracery <fn>`)
  - log prefix `tracery:`
  - Hyprland side: Lua global `tracery`; the optional startup line loads a
    generated file (path decided in PLAN D)
- Version: 0.1.0 when the first code lands.
- Branding: `branding/` (`python3 branding/build.py` regenerates it). See
  BRANDING.md for words to avoid in later renames.

## Layout

```
README.md, CLAUDE.md, icon.svg (the app tile)
branding/            logo kit: picked mark in framed/, alternatives/
docs/PLAN.md         the development plan
docs/research/       the prototype (playground/), the landscape, the glow
                     and titlebar findings, the nested screenshot script
```

(Development fills this in.)

## Omarchy plugin design

Decided at setup, with Cody. The `omarchy-plugin` skill
(`~/.claude/skills/omarchy-plugin/`) has the reasons, the how-to and the
Omarchy facts behind each answer; follow its `optional-widget.md` and
`settings.md` recipes.

- **A top-bar widget? Yes, but supplemental.** Tracery's service does the
  work and its panel is the UI; the widget is a quick way in (presets, open
  the panel). Tracery works the same with no widget anywhere.
- **Optional, with a way back.** The icon can be hidden from Tracery's own
  panel (a switch, stored in `tracery.json`), never only through a widget
  setting (Omarchy 4.5 shows `barWidget.schema` nowhere). Hidden means
  invisible *and* zero-sized. The way back that isn't the icon:
  `omarchy-shell tracery icon show` (which puts the widget back with
  Omarchy's `omarchy-shell shell putBarWidget <id> '{}'` if it was dragged
  off, on that command only), `omarchy-shell tracery open` (bindable to a
  key), and the opt-in Omarchy menu row below. On
  `omarchy plugin add --enable` installs, dragging the widget off turns the
  whole plugin off: say so next to the hide switch (read `shell.json`'s
  `plugins` list, never write it).
- **One opt-in Omarchy menu row, hidden whenever Tracery isn't running**
  (decided with Cody, 2026-11-24). Omarchy plugins can't add rows to the
  Omarchy menu: the `menu` kind *is* Omarchy's menu UI, and
  `PluginAppLibraryApi` only lets a replacement menu read the app list. The
  only way in is the user's `~/.config/omarchy/extensions/omarchy-menu.jsonc`.
  So:
  - **One row, Appearance > Tracery**, which opens the panel (presets live
    in the panel, not in a submenu). Written only when the user presses
    "Add to Omarchy menu" in the panel; "Remove from Omarchy menu" deletes
    exactly that row. Atomic write, a backup, and Tracery never touches a
    row it didn't write (one id, `appearance.tracery`).
  - **Its `when:` condition is "Tracery is running":** a marker file the
    service creates in `$XDG_RUNTIME_DIR` when it starts and deletes when
    it's disabled (`when: "[ -e \"$XDG_RUNTIME_DIR/tracery/running\" ]"`,
    or similar). Omarchy re-evaluates every `when:` each time the menu
    opens, so after Tracery is disabled or removed the row disappears, and
    comes back on re-enable. Never write the menu file on start, stop or
    reload: only on the button.
  - **What can be left behind:** Omarchy gives plugins no uninstall hook,
    so removing Tracery without pressing "Remove" leaves one hidden line in
    the user's menu file (harmless, invisible). The README says so. If the
    shell crashes and Tracery is removed before it restarts, the marker can
    survive until the next reboot (the row shows but does nothing).
  - The clean fix would be Omarchy letting a plugin's manifest declare menu
    rows that come and go with the plugin (the same gap Sash hit for
    Hyprland lines). Cody writes any such suggestion himself.
- **Settings live in `~/.config/omarchy/tracery.json`**, never in the
  widget's bar entry (Omarchy deletes it on disable or drag-off). Never save
  over a file Tracery couldn't fully read; re-read before saving; keep keys
  it doesn't know; broken at start-up means apply nothing new (Omarchy's own
  look stays).

## Rules that must not be broken (and why)

1. **Nothing from outside reaches Hyprland's Lua as code.** Settings become
   Lua only through one generator: choices from fixed tables, numbers
   clamped, colours `#RRGGBB(AA)` or palette names from a fixed list. App
   classes in per-app rules go through one quoting function, tested against
   a real Lua parser with hostile input (quotes, backslashes, newlines,
   *carriage returns*, `]]`). Never put text in a Lua comment. Never use
   window titles. (Hyprforge: a carriage return in a rule name ended a Lua
   comment and ran the rest. Kumiko rule 6, Transom rule 18.)
2. **Never write the user's Hyprland config or `shell.json`.** The startup
   line is the user's to add (or an explicit, marked, idempotent install
   action that removes byte-identically, as Sash's `install.sh`). Plugins
   that edited `hyprland.lua` left lines that outlived an uninstall
   (Tricky Tiles, Border FX, Hyprforge).
3. **Disabling or removing Tracery restores Omarchy's look.** Nothing keeps
   applying after the plugin is gone. (Tricky Tiles' springs kept running
   after `omarchy plugin remove`.)
4. **Omarchy's switches win.** Appearance > Animations Off (the
   `no-animations` toggle), the no-gaps and corner toggles, and the theme's
   colours stay authoritative. Settings applied at runtime land *after* the
   toggles, so the service checks them and stands down where they apply.
5. **Shadows stay scoped.** Never switch shadows on globally: Omarchy enables
   them only for floating-workspace windows, and only when they're off
   elsewhere (`/usr/share/omarchy/default/hypr/workspace-modes.lua`,
   `set_up_floating`). Set colour and size, or add rules scoped by the
   floating tag.
6. **Nothing animates forever by default.** A looping `borderangle` or
   `glowangle` (`style = "loop"`) redraws every window edge every frame for
   as long as you're logged in. Offer it labelled as a battery cost, off by
   default; the default sweep is `once`.
7. **Check an option exists before using it,** and skip a missing one with
   one notification (Sash rule 2). Hyprland 0.57 is already out and renames
   things; Omarchy will move to it.
8. **Out of scope means not exposed.** No render, debug or performance
   options (`new_render_scheduling` froze a machine), no input or gestures.
9. **QML:** `import qs.Commons as Commons`, never a bare `Color.` (Qt 6.12's
   `Color` type turns it black); any app name or class shown as
   `Text.PlainText`; UI motion through Omarchy's `Style.duration()`.
10. **Event-driven, nothing polling.**
11. **Test in a nested Hyprland, never on the live desktop,** and never open
    a test window on a hidden workspace (it never draws, and Hyprland shows
    a "not responding" dialog).

## How it works, in one screen

(Development fills this in. The intended shape: `Settings.js` reads and
validates `tracery.json`; `Generator.js` turns settings into one Lua chunk;
the service applies it with `hyprctl` and again on every `configreloaded`
event; the panel edits the settings.)

## Platform facts this depends on (re-check after updates)

Checked on Omarchy 4.5.0-3, Hyprland 0.56.2 (Lua config), Quickshell 0.3.2,
Qt 6.12, 2026-11-24.

- **Curves:** `hl.curve(name, { type = "spring", mass, stiffness, dampening })`
  (stiffness and dampening at least 0.5) or
  `{ type = "bezier", points = {{x1,y1},{x2,y2}} }`
  (`src/config/lua/bindings/LuaBindingsConfigRules.cpp`). An animation uses
  one with `hl.animation({ leaf, enabled, speed, spring = name | bezier =
  name, style })`; with a spring, `speed` is required but ignored (springs
  run on real time). Settling time T with bounce b: stiffness
  `(2*pi/T)^2`, dampening `4*pi*(1-b)/T`, mass 1 (Tricky Tiles' formula,
  verified in the prototype).
- **The animation tree** (`src/config/shared/animation/AnimationTree.cpp`):
  `global` → `windows` (`windowsIn`, `windowsOut`, `windowsMove`), `layers`
  (`layersIn`, `layersOut`), `fade` (`fadeIn`, `fadeOut`, `fadeSwitch`,
  `fadeShadow`, `fadeGlow`, `fadeDim`, `fadeLayers`..., `fadePopups`...,
  `fadeDpms`), `border`, `borderangle`, `shadowangle`, `glowangle`,
  `workspaces` (`workspacesIn`, `workspacesOut`, `specialWorkspace` with
  `In`/`Out`), `zoomFactor`, `monitorAdded`. A leaf without its own setting
  inherits its parent's.
- **What drives what:** `windowsMove` is the position and size of a mapped
  window: tiles making room, swaps, fullscreen and maximize, float/tile,
  the scrolling strip (`desktop/view/Window.cpp`, `setAnimationsToMove`).
  `windowsIn`/`windowsOut` are open and close.
- **Styles:** windows `slide [top|bottom|left|right]`, `popin N%`,
  `gnomed`; workspaces `slide`, `slidevert`, `fade`, `slidefade N%`,
  `slidefadevert N%`, optionally forced to a direction
  (`animation/WorkspaceAnimationController.cpp`); angles `once` or `loop`.
  A workspace swipe follows the style's axis (`slidevert`/`slidefadevert`
  are vertical).
- **Omarchy's defaults** (`/usr/share/omarchy/default/hypr/looknfeel.lua`):
  bezier curves `easeOutQuint`, `easeInOutCubic`, `linear`, `almostLinear`,
  `quick`; `windows` 3.79 easeOutQuint, `windowsIn` popin 87%, `workspaces`
  **disabled** (switches are instant). `qconsole.lua` sets
  `specialWorkspaceIn`/`Out` (the drop-down terminal and scratchpad slide).
  The user's `looknfeel.lua` loads before `default.hypr.toggles`; the
  `no-animations` toggle sets `animations.enabled = false`.
- **Decoration options:** `decoration.glow` (`enabled`, `range`,
  `render_power`, `color` and `color_inactive` as gradients),
  `decoration.shadow` (`enabled`, `range`, `render_power`, `sharp`, `color`,
  `color_inactive`, `offset`, `scale`), `decoration.dim_inactive` and
  `dim_strength`, `general.border_size` and `col.active_border`/
  `col.inactive_border` (gradients with an angle). A per-window `no_glow`
  rule arrives in Hyprland 0.57 (PR #15863).
- **The glow skips titlebars and the groupbar:** it's drawn around the main
  surface, while the border wraps a titlebar that takes precedence over it,
  and the shadow wraps both (`docs/research/README.md`). Hyprland also
  ignores rounding for the glow (open issue #16883).
- **Theme colours at load time:** the theme's `hyprland.lua`
  (`~/.local/state/omarchy/current/theme/hyprland.lua`) runs inside
  `default.hypr.omarchy`, before user files, and
  `hl.get_config("general.col.active_border")` then returns
  `{ colors = { "0xAARRGGBB", ... }, angle }`.
- **Runtime Lua:** `hyprctl eval '<lua>'` runs Lua in Hyprland's state and
  prints only "ok"; `hyprctl repl '<lua>'` returns values. A config reload
  starts a fresh Lua state (anything applied at runtime is gone), then
  posts `configreloaded` on the event socket (Sash's loader, re-applied
  about 40 ms later).
- **Omarchy floating workspaces** tag windows `omarchy-floating-workspace`,
  load the titlebars plugin (`omarchy-hyprland-titlebars`, a hyprbars fork,
  `bar_part_of_window` and `bar_precedence_over_border` both true), and
  turn on shadows for those windows only.
- **Hyprland 0.57.0** was released 2026-10-28; Omarchy 4.5 is still on
  0.56.2 (Arch `hyprland 0.56.2-4`).
- **The Omarchy menu** reads `~/.config/omarchy/extensions/omarchy-menu.jsonc`
  (hot-reloads on save). Rows have `when:` (hide on an explicit false) and
  `checked:` (a ✓), both bash expressions run in one batched background
  process each time the menu opens (`plugins/menu/Menu.qml`,
  `openExistingMenu` → `evaluateGuards`), so the open never waits on them
  and the previous answers show until the new ones land. `action:` runs as
  a shell command. A row's parent is its dotted id (`appearance.tracery`
  sits under Appearance).
- **No Omarchy update has changed this area yet:** the next point release
  (branch `v4-5-1`) touches only bar widgets; `main` (`quattro`) retunes the
  default animation speeds (every duration cut by a fifth) and rewrites the
  bar, but adds no glow, spring or motion settings. Open upstream PRs that
  would overlap: themes setting rounding and shadow in `colors.toml`
  (#8210), dimming instead of borders (#15936), and the never-themed glow
  colour (#9737). Treat theme values as the baseline and override only the
  user's explicit choices, so these improve Tracery rather than break it.

## Working on it

- **Visual checks:** `docs/research/glowshot.sh` stages a disposable nested
  Hyprland (own `XDG_RUNTIME_DIR`, `AQ_BACKEND=wayland`), opens a window,
  and screenshots it cropped. The test harness grows from it (PLAN A6); a
  nested Hyprland started from the desktop inherits the real HOME and
  Omarchy's Lua writes state files, so give it a scratch HOME (Kumiko's
  `tests/nested.sh`).
- (Development fills in build, test and deploy steps.)

## Credits

Everything Tracery builds on or borrows from. Add each one when it lands,
not at release. The README's "Built on" section is made from this list.

- Hyprland: every effect Tracery exposes is Hyprland's own: spring and
  bezier curves, animation styles, the inner glow, shadows, borders,
  dimming (https://hyprland.org)
- Omarchy: the platform, its default look, toggles, floating-workspace tag
  and menu extensions (https://omarchy.org)
- Tricky Tiles (denonmaryland, MIT): the formula from duration and bounce
  to spring stiffness and dampening
  (https://github.com/denonmaryland/omarchy-tricky-tiles)
- Hyprforge (AbdulazizAlwabel, MIT): design ideas only: theme palette
  names resolved at load, only changed keys before the toggles,
  validate-reload-rollback, a curve studio, profiles
  (https://github.com/AbdulazizAlwabel/omarchy-hyprforge)
- Sash, Kumiko, Latch and Transom (cwilliams5): the loader pattern, safe
  Lua quoting, load-once rules, the optional widget and settings recipes

## Distribution

Decided with Cody, 2026-11-24: **the Omarchy plugin marketplace.** Tracery
is a shell plugin whose service applies its settings to the running
Hyprland and re-applies them after every reload, so `omarchy plugin add
<url> --enable` is the whole install, and disable and remove undo it. An
optional line, documented in the README (as Transom does for Super+M),
makes Hyprland load the settings itself at startup and in the right order
(before Omarchy's toggles), without the brief gap after each reload.
Rejected: a clone-and-`install.sh` project (no marketplace, as Sash), and a
required config line (as Latch and Kumiko): the effects should work from a
plain install. Expect the marketplace's security baseline to say
`review-required` (runtime `hyprctl` use), which a maintainer accepts.

## Releasing

1. CLAUDE.md current (status, rules, platform facts, Credits).
2. The `go-public` skill: README and media, independent reviews, the privacy
   scan last, then publish and distribute.

## Voice and conventions

Plain, practical, Windows terms where they help, no hype, no emoji.
"Tracery" in sentences; the lowercase wordmark only as a logo. Describe
effects by what the user sees; Hyprland's words (spring, bezier, the names
of animations) only where a setting needs them.
