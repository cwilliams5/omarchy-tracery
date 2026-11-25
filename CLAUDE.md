# CLAUDE.md: Tracery

For an agent (or the maintainer, months later) picking this up with no memory
of how it was built. Read this first. Then read `docs/PLAN.md` (what's left
to build), `README.md` (what users see), `branding/BRANDING.md` (the name,
logo and palette) and `docs/research/` (the prototype and the landscape).
The reasons below matter as much as the rules.

This file becomes public with the repo: no personal details, nothing about
Cody's work setup.

## Status (2026-11-25)

Phase A built and tested except A8 (the first deploy, with Cody): the
service applies the playground's effects from `tracery.json`, re-applies
them after every config reload, undoes them by a reload, stands down for
Animations Off, and keeps the settings file live. Not installed anywhere;
the repo is private. The maintainer's machine still runs Tracery's
prototype, the no-plugin "Motion playground" (`docs/research/playground/`),
which Tracery replaces at A8.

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
manifest.json        the plugin (kind service, for now)
Service.qml          the service: reads tracery.json, applies the look,
                     re-applies after reloads, undoes it; IPC `tracery`
Settings.js          tracery.json: schema, reading (problems, notes), saving
                     one change (pure; node-tested)
Generator.js         settings -> the one Lua chunk for `hyprctl eval` (pure)
tests/run            every test that needs no Hyprland (node + offscreen QML)
tests/*.test.js      node tests (Settings, Generator; the Lua runs in lua5.5)
tests/lua/           a stand-in for Hyprland's `hl` API, and its runner
tests/service.test.sh  the real service offscreen, stand-in hyprctl
tests/nested.sh      a private nested Hyprland with Omarchy's look
tests/nested.test.sh the real service against it, end to end
README.md, CLAUDE.md, icon.svg (the app tile)
branding/            logo kit: picked mark in framed/, alternatives/
docs/PLAN.md         the development plan
docs/research/       the prototype (playground/), the landscape, the glow
                     and titlebar findings, the nested screenshot script
```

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

- **`tracery.json`** (`~/.config/omarchy/`) holds only what the user set;
  every key is optional and a missing one is Omarchy's look. `Settings.js`
  reads it into a full set of values plus problems (a bad value keeps its
  default and pauses saving) and notes (unknown keys, kept on save). An
  unreadable file gives nothing to apply: the look in Hyprland stays as it
  was (Omarchy's, at start-up).
- **`Generator.js`** turns the values into a *plan* (curves, then steps:
  each an animation leaf or an option group, with the toggles that make it
  stand down) and the plan into one Lua chunk. Only "omarchy" choices add
  nothing, so the defaults emit no steps at all. Strings reach the Lua only
  through `luaString` (printable ASCII, everything else a `\ddd` escape);
  numbers are clamped again; keys must be identifiers.
- **The chunk** (run by `hyprctl eval`) drops steps whose Omarchy toggle is
  on, then compares the keys it would set with the `tracery` global left by
  the last apply in this Lua state. If an earlier key is missing, it stops
  with `error("tracery: reload needed")` and changes nothing; otherwise it
  records `tracery = { keys, skipped, loaded_by = "plugin", status }`,
  defines the curves and runs every step (a Lua error in one doesn't stop
  the rest; it's raised at the end).
- **`Service.qml`** sends one hyprctl at a time (latest wins, under
  `timeout 5`): the chunk on start, on every `configreloaded`, and when
  `tracery.json` settles (250 ms after a change). "ok" means applied (then
  it reads `tracery.status` with `repl`); "reload needed" means `hyprctl
  reload`, and the `configreloaded` that follows applies the smaller look
  (a second "reload needed" in a row stops instead of looping); any other
  `error:` means Hyprland refused the look: it's remembered, notified once,
  rolled back with a reload, and the last good look stands in. On
  destruction (plugin off or removed, shell restart) it reloads Hyprland if
  the `tracery` global says the plugin's look is there.
- **Undo is a config reload**, measured 2026-11-25 in nested Hyprland: a
  reload takes 12-19 ms and restores Omarchy's values exactly, including
  each leaf's "inherits from its parent" state, which no in-place reset can
  recreate (`hl.animation` always marks a leaf overridden, and Lua can't
  read animation leaves back). Re-applied 25 ms after a reload command.
  Settings changes that only add or change values apply in place, so
  playing with a slider never reloads.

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
  replies "ok", or `error: ...` lines: a raised Lua error, or the errors
  `hl.*` calls recorded (they don't raise; `Internal::configError` only
  records). `hyprctl repl '<lua>'` returns the chunk's values **and hides
  those recorded errors when it returns any** (`ConfigManager::eval`,
  prints before errors), so Tracery applies with `eval` and reads with
  `repl`. During an eval, errors are collected, never shown on screen
  (`addError`). Both prepend "return " when that compiles. A config reload
  starts a fresh Lua state (anything applied at runtime is gone), then
  posts `configreloaded` on the event socket.
- **Any `eval` or `repl` empties `hyprctl configerrors`**
  (`ConfigManager::eval` clears `m_errors`; verified in nested Hyprland
  2026-11-25). The red error bar is drawn once at load and stays, but a
  script or agent that runs `hyprctl reload` then `hyprctl configerrors`
  (Omarchy's own agent skill says to) can read a clean list while Tracery,
  Sash's loader or anything else evals after reloads. The startup line
  (PLAN D) avoids it for Tracery.
- **Hyprland starts `borderangle`, `shadowangle` and `glowangle` switched
  off** (`AnimationTree.cpp:64-66`), so a glow or border gradient sits
  still unless something enables its angle leaf.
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

- **Tests:** `tests/run` (node + the service offscreen, ~1 min, nothing
  near the desktop); `tests/nested.test.sh` (the real service against a
  private nested Hyprland with Omarchy's look, ~10 s). Run both before a
  commit that touches the service or the generator.
- **The nested Hyprland** (`tests/nested.sh start|run|eval|window|shot|
  toggle|stop`) is started by the desktop's Hyprland onto a hidden special
  workspace and switches its own window off at once (output WAYLAND-1
  disabled), drawing only to a headless monitor, TEST-A. HOME and the XDG
  folders are a scratch folder; the current theme's `hyprland.lua` and
  `colors.toml` are copied in. `shot` takes screenshots of TEST-A (grim
  works on it). Don't try `AQ_BACKEND=headless` instead: Hyprland 0.56.2
  aborts ("CBackend::create() failed"), drops a crash report in the real
  `~/.cache/hyprland`, and leaves a coredump entry.
- **Old visual checks:** `docs/research/glowshot.sh` (a nested Hyprland
  with its own window, on the desktop) made the titlebar screenshots.
- (Deploy steps come with PLAN A8.)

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
