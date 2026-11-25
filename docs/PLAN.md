# Tracery: development plan

Written 2026-11-24 after naming and setup. It's the source of truth for what's
left: a session that starts cold (after a context compaction, or a
different Claude) reads CLAUDE.md, then this, and carries on from the first
unchecked item. Update it as you go: tick items, add what you learn, and
keep the log at the end.

## Goal

A marketplace-ready Omarchy plugin that replaces the maintainer's Motion
playground on his machine and goes beyond it: motion and decoration
settings for tiled and floating workspaces, presets and profiles, applied
live and undone on disable, safe by construction, passing the strict-review
regime, with a README whose "why this exists" is CLAUDE.md's design list.

## Decisions already made (don't re-litigate)

- **Scope:** animation and decoration of windows only (CLAUDE.md, "What
  Tracery is" and design point 1). No input, gestures, layouts, gaps,
  keybindings, render or performance options.
- **Distribution:** marketplace plugin, applied live by its service and
  re-applied on `configreloaded`; an optional documented startup line.
  Not clone-and-install, not a required line.
- **Widget:** optional and supplemental, per the `omarchy-plugin` skill;
  the way back is `omarchy-shell tracery icon show`, `omarchy-shell tracery
  open`, and an opt-in Omarchy menu row.
- **Omarchy menu:** keep the opt-in row, as one row (Appearance > Tracery)
  that hides itself whenever Tracery isn't running (C7). Never written
  except by the user's button.
- **Settings:** `~/.config/omarchy/tracery.json`, own file.
- **Native only:** no compiled compositor plugin, ever.
- **Ids:** `io.github.cwilliams5.tracery`, IPC `tracery`, log `tracery:`,
  Lua global `tracery`.
- **The prototype** (`docs/research/playground/`) is a reference, not code
  to keep: same effects, new architecture.

## Phases

### A. The engine: parity with the playground

- [x] A1 Skeleton: `manifest.json` (kind `service` first), `Service.qml`
  that logs it started, version 0.1.0. Test: loads in a scratch Omarchy
  shell (Transom's `tests/widget.test.sh` approach) with no errors.
  (2026-11-25: `tests/service.test.sh`.)
- [x] A2 `Settings.js` (pure, node-tested): the schema for the playground's
  options (window moves spring/omarchy, speed, bounce, workspace style,
  open style, glow off/soft/bold), defaults, read/merge with problems,
  unknown keys kept, bad values reported. Tests for each problem class.
  (2026-11-25. Shape: `motion` {moves, duration s, bounce, workspaces,
  open}, `tiled.glow` {enabled, range, power, opacity, sweep}, `floating`
  {} for B5, `version` 1. Numbers in the file, not the playground's names:
  the UI's presets name them. Glow is per workspace type from the start;
  `tiled` applies to every window until B5 adds floating overrides,
  because Hyprland 0.56 can't switch the glow off per window: that's 0.57's
  `no_glow`.)
- [x] A3 `Generator.js` (pure): settings → one Lua chunk. Only fixed-table
  choices, clamped numbers, validated colours. Tests run the output in a
  real `lua` against a stand-in `hl` API (Transom's `scripts.test.sh` and
  Kumiko's `test_dispatch.js` do this) and compare with what the
  playground's `motion.lua` produces for the same choices.
  (2026-11-25: `tests/lua/hl_stub.lua` checks calls as Hyprland 0.56.2
  does and resolves the animation tree; all 216 playground combinations
  match, leaf by leaf, on top of Omarchy's real `looknfeel.lua`. Tracery
  defines its own curves, `traceryMove` (spring), `traceryEase` and
  `traceryLinear` (Omarchy's points), so it never depends on Omarchy's
  curve names.)
- [x] A4 Apply and undo: the service sends the chunk with `hyprctl` (one
  request at a time, latest wins, reply read: Sash loader's `Loader.js` /
  `Service.qml`), re-applies on `configreloaded`, and on disable or removal
  restores Omarchy's look (decide: a `hyprctl reload`, or resetting the
  leaves it set; measure both in nested Hyprland and record why).
  (2026-11-25. **Decided: a reload**, only when needed. Resetting can't be
  exact: `hl.animation` always marks a leaf overridden, nothing un-marks
  it, and Lua can't read leaves back (no getter; `hyprctl animations -j`
  only from outside). A reload took 12-19 ms in nested Hyprland and gave
  back Omarchy's tree exactly. So: a look that sets the same or more
  applies in place (sliders never reload); one that sets less makes the
  chunk answer "reload needed"; turning the plugin off reloads if the
  `tracery` global says the look is there. Apply uses `eval` (its reply
  lists `hl.*` errors; `repl` hides them). Re-applied 25 ms after a
  reload. CLAUDE.md "How it works".)
- [x] A5 Omarchy's switches win (rule 4): detect Animations Off and the
  other toggles before applying; stand down where they apply. Test in
  nested Hyprland with the toggle files present.
  (2026-11-25: the chunk checks the toggle files itself, in
  `paths.state_home`, as `toggles.lua` loads them; Animations Off drops
  every motion step and the glow, and the status says so. Toggling
  reloads Hyprland, so the check is always fresh. The other toggles touch
  nothing Tracery sets yet: no-gaps matters at B2 (border width),
  corners never (rounding is Omarchy's).)
- [x] A6 Nested test harness: a hidden nested Hyprland with a scratch HOME
  and Omarchy's own `looknfeel`/toggles (Kumiko's `tests/nested.sh` with
  NESTED_OMARCHY=1, `docs/research/glowshot.sh`): apply settings, assert
  with `hyprctl animations -j` and `getoption`, take screenshots.
  (2026-11-25: `tests/nested.sh`, and `tests/nested.test.sh` running the
  real service in an offscreen Quickshell connected to it: apply, reload,
  less/more, Animations Off, off/on, a missing file, a shell crash. 26
  checks, ~7 s. Screenshots work on the headless monitor.)
- [x] A7 Settings file live: watch `tracery.json`, re-apply on change,
  pause saving on a file it couldn't read (the `omarchy-plugin` skill's
  `settings.md`).
  (2026-11-25: applied 250 ms after the file settles (an in-place save
  neither flickers nor notifies); re-read before every save; problems
  notified once after 500 ms; a failed save rolls back; a file created
  after start is picked up on the next config reload or save.
  `omarchy-shell tracery set <path> <json>` saves one change, and
  `status`/`apply` exist. 47 checks in `tests/service.test.sh`.)
- [ ] A8 First deploy on the maintainer's machine, replacing the
  playground: remove the `require("hypr.motion")` block from
  `looknfeel.lua`, `motion.lua`, `motion_state.lua`, `hypr-motion` and the
  33 `appearance.motion` menu rows; carry his current choices into
  `tracery.json`; add Tracery to the dotfiles' `plugins.yaml`; follow the
  dotfiles CLAUDE.md (chezmoi status first, re-add, commit, push). With
  Cody, after the strict review of phase A.

### B. Decoration, and tiled vs floating

Design notes (2026-11-25, from Hyprland 0.56.2's source, before building):

- **What Hyprland can do per window** (`WindowRuleEffectContainer.cpp`):
  `border_size`, `border_color`, `no_shadow`, `no_dim`, `dim_around`,
  `animation` (an open/close style per window), `opacity`, `rounding`.
  **No glow rule** until 0.57 (`no_glow`), and **no shadow colour rule**.
  So: the global options are the tiled look; floating workspaces override
  with rules on the `omarchy-floating-workspace` tag; the glow can only be
  "same as tiled" on floating (or off, from 0.57); a shadow only ever
  shows on floating windows (Omarchy's scoping, rule 5), so its colour and
  size are global options that only floating windows show.
- **Rules re-created at runtime pile up:** a named `hl.window_rule` reuses
  its object, replaces its matches but *appends* its effects
  (`RuleWithEffects::addEffect`); an unnamed one stays registered, disabled,
  until a reload. So the chunk records each rule's content, leaves an
  identical rule alone, and asks for a reload when one changes. Rule edits
  reload (debounced by the 250 ms settle); option edits stay in place.
- **Colours by palette name, resolved in Lua when the chunk runs** (design
  point 3, and the startup line needs it: a theme change reloads Hyprland
  before the service could rewrite a file). The chunk reads the theme's
  `colors.toml` where Omarchy does (`~/.local/state/omarchy/current/theme/`,
  `workspace-modes.lua` `theme_colors`), names from a fixed list (the 23
  keys every Omarchy theme has, plus `orange` and `brown`), or the theme's
  border colours (`hl.get_config`), or a fixed `#RRGGBB`. A name a theme
  lacks falls back to the theme's border colours.
- **B7 at runtime:** the service reads the leaf names once
  (`hyprctl animations -j`; they change only with Hyprland, which restarts
  the shell) and the generator drops steps for leaves Hyprland doesn't
  have; the chunk checks each option with `hl.get_config` and skips
  missing ones. Both are listed in the status and notified once.

- [x] B1 Glow: range, falloff, brightness, colours from theme palette
  names (resolved at load) or a fixed colour, unfocused glow, sweep
  off/once (loop labelled as a battery cost, off by default), sweep speed.
  (2026-11-25: `tiled.glow` colours, unfocused, sweep once/off/loop,
  sweep_time. The glow's "theme" stays the theme's border colours even
  after Tracery changed the border in place: the chunk keeps the colours
  Hyprland had before Tracery's first apply in the Lua state.)
- [x] B2 Border: width, gradient from palette names, angle, sweep once;
  how it interacts with the no-gaps toggle (border 0) explained in the UI.
  (2026-11-25: `tiled.border`; No Gaps stands the border and its sweep
  down. The UI's explanation comes with C1.)
- [x] B3 Shadow/halo: colour and size only, scoped by the floating tag;
  never `shadow.enabled` globally (rule 5). Test that tiled windows stay
  shadowless in nested Hyprland.
  (2026-11-25: `floating.shadow` sets range, power, colour; never
  enabled. Omarchy's floating mode, switched on at runtime by Super + L,
  replaces those values without a reload, so the service applies again
  on `changefloatingmode` (300 ms settle) when it styles the shadow;
  checked in nested Hyprland. Tiled windows keep Omarchy's `no_shadow`
  rule, untouched.)
- [x] B4 Dim unfocused: strength, fade speed, per-app exceptions (a video
  player).
  (2026-11-25: `tiled.dim` strength and fade (fadeDim); per-app
  exceptions in B6.)
- [x] B5 Tiled vs floating: each decoration set per workspace type through
  window rules on `omarchy-floating-workspace`. Check with Omarchy's
  titlebars on (they're on floating workspaces).
  (2026-11-25: `floating.{glow,border,dim}.same`: a border of their own
  (`border_size`, `border_color` rule), no dim (`no_dim`), no glow
  (`no_glow`, Hyprland 0.57; said to be missing on 0.56). Rules are exact:
  see the design notes. Not yet checked with the titlebars plugin loaded;
  the nested Hyprland has no titlebars package path.)
- [x] B6 Per-app rules: open/close style, decorations, dim exceptions per
  app class; classes typed by the user go through the one quoting function
  (rule 1), tested with hostile input.
  (2026-11-25: `apps` list, up to 50: open style, no animations
  (`no_anim`), never dim. The class is matched exactly: ASCII punctuation
  escaped for RE2 (a real RE2 checked in nested Hyprland), control
  characters refused, then `luaString` like every string.)
- [x] B7 Option existence check (rule 7) against `hyprctl descriptions` or
  `hl.get_config`, with one notification for anything missing.
  (2026-11-25: options by `hl.get_config` in the chunk, leaves from
  `hyprctl animations -j` once, a minimum Hyprland version for `no_glow`;
  listed in the status, one notification.)

### C. The UI

- [ ] C1 The panel, in Omarchy's kit (Transom's dropdown uses
  `KeyboardPanel`, `PanelHero`, `ToggleSwitch`, `Dropdown`): Motion and
  Decoration sections, Tiled/Floating tabs.
- [~] C2 Presets ("looks"): a few shipped ones (Omarchy stock, Spring,
  Glide, Lively, Calm) and the user's own.
  (2026-11-25: the five shipped looks in `Looks.js` (values are a first
  guess: tune with Cody); `omarchy-shell tracery look <id>`, `nextLook`,
  `undo` (one step, in memory), `looks`. A look replaces motion, tiled and
  floating, keeps the apps, and records `look` in the file. The user's own
  looks wait for C4 profiles.)
- [ ] C3 The spring editor: speed and bounce sliders with a drawn curve;
  a "try it" that moves a real window once (with Cody's go on the desktop).
- [ ] C4 Profiles: save, apply, export/import (import validated exactly
  like the settings file; bounded size and time if it comes from the
  clipboard, as Tricky Tiles' and Rice Bar's reviews found).
- [ ] C5 IPC: `omarchy-shell tracery status | apply | look <name> |
  next-look | icon show|hide | open`.
- [ ] C6 The optional bar widget, by the `omarchy-plugin` skill's
  `optional-widget.md` (hide switch in the panel, zero-sized when hidden,
  way back, the `--enable` warning, tests).
- [ ] C7 Opt-in "Add to Omarchy menu" (decided with Cody: keep it, one
  row). Writes one row, `appearance.tracery` ("Tracery", opens the panel),
  to `~/.config/omarchy/extensions/omarchy-menu.jsonc` only when the user
  presses the button; "Remove from Omarchy menu" deletes exactly that row.
  Atomic write, backup, never touches rows it didn't write, keeps the
  file's comments and other entries byte-for-byte. The row's `when:` checks
  a "running" marker the service creates in `$XDG_RUNTIME_DIR` on start and
  deletes on disable, so the row hides itself whenever Tracery isn't
  running (CLAUDE.md, "Omarchy plugin design"). Tests: add, remove,
  re-add (idempotent), a file with other rows and comments, a missing
  file, an unreadable or invalid file (refuse, say so), and the marker's
  lifecycle (start, disable, shell restart).
  (2026-11-25, all but the panel it opens: `MenuRow.js` inserts one
  comment line and one row line right after the file's opening brace (or a
  whole object at the end of a file with no rows), and removes exactly
  that text, so the file comes back byte for byte; tested against
  Omarchy's own `MenuModel.js` reader. Refuses a file Omarchy couldn't
  read, the `items` form, and a row by that id it didn't write.
  `omarchy-shell tracery menu add|remove|state`; a `.tracery-backup` of
  the original next to it; a symlinked file stays a symlink. The marker
  `$XDG_RUNTIME_DIR/tracery/running` holds a per-instance token, so on a
  shell restart the old instance never removes the new one's. The row's
  action, `omarchy-shell tracery open`, arrives with C1.)

### D. Startup line (optional)

- [ ] D1 Where the generated file lives (state dir), and the guarded line
  that loads it from `looknfeel.lua` (before the toggles): does nothing if
  the file is missing, never a `require(...).setup()` (Sash rule 1, Latch
  rule 3).
- [ ] D2 Stand-aside logic: when the line loaded the settings at startup,
  the service doesn't apply them twice (Sash loader's `loaded_by`).
- [ ] D3 README section for it, and an optional explicit install action
  that adds and removes a marked block byte-identically (Sash's
  `install.sh` rules).

### E. Hardening

- [ ] E1 Strict review (the `strict-review` skill), fixes with regression
  tests, mutation check.
- [ ] E2 Re-check on Hyprland 0.57 when Omarchy moves to it (option names,
  `no_glow`, the glow geometry), and on the next Omarchy release (toggles,
  floating mode, menu file).
- [ ] E3 Cost check: no polling; an applied look costs nothing while idle
  (no `loop` by default); measure Hyprland CPU with a few looks.

### Release prep (go-public)

- [ ] CLAUDE.md current: status, rules, platform facts, Credits
- [ ] README's "why this exists" built from CLAUDE.md's design list
- [ ] Then run the `go-public` skill

## Testing

- **Pure logic** (settings, generator, quoting): node tests, plus the
  generated Lua run in a real `lua` against a stand-in `hl` API.
- **Effects:** a hidden nested Hyprland with a scratch HOME (phase A6):
  apply, then assert with `hyprctl animations -j`, `getoption` and
  screenshots. Never the live desktop; never test windows on a hidden
  workspace.
- **The shell side:** the real service and panel offscreen (Transom's
  `tests/widget.test.sh`), every command a logging stand-in.
- **On the desktop:** only with Cody, after telling him what will move.

## Findings to decide with Cody

- **`hyprctl configerrors` can read clean while Tracery runs** (found
  2026-11-25). Any `hyprctl eval` empties Hyprland's error list, and
  Tracery evals ~25 ms after every reload. Hyprland's red error bar still
  shows at load, but a script or agent checking `hyprctl reload` then
  `hyprctl configerrors` (Omarchy's agent skill says to; Omarchy's
  `typing_setup.py` does) can miss real errors. Sash's loader has the same
  effect. Options: (a) accept and document it (README, and a note in the
  dotfiles for agents); (b) the startup line (D) as the default way to
  run Tracery, which needs no eval after reloads; (c) Tracery reads
  `configerrors` itself before each apply and shows them in its status
  (helps only someone who looks there). Recommendation: (a) now, (b) when
  D lands. Upstream, Hyprland could keep load errors through an eval;
  Cody writes any such report himself (Hyprland's AI policy).

## Log

- 2026-11-24: Named (Tracery, over Stile), branded (Framed, stained glass
  in cobalt and ruby), repo set up. The playground runs on the
  maintainer's machine as the reference. Next: A1.
- 2026-11-24: Decided with Cody to keep the Omarchy menu entry as one opt-in
  row that hides itself whenever Tracery isn't running (C7; the menu
  re-checks `when:` on every open). Handed off to a fresh session (the
  naming session stays open for questions).
- 2026-11-25: A1-A7 built and tested (overnight, Cody away; nothing ran on
  his desktop: offscreen Quickshell and a private nested Hyprland only).
  Undo is a reload (A4 note). Found the configerrors effect (above). One
  experiment (`AQ_BACKEND=headless`) crashed a throwaway Hyprland at 13:54
  and left a coredump entry; not Cody's session. Next: strict review of
  phase A, then A8 with Cody.
