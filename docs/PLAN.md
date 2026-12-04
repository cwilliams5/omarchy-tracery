# Tracery: development plan

Written 2026-11-24 after naming and setup. It's the source of truth for what's
left: a session that starts cold (after a context compaction, or a
different Claude) reads CLAUDE.md, then this, and carries on from the first
unchecked item. Update it as you go: tick items, add what you learn, and
keep the log at the end.

## Goal

A marketplace-ready Omarchy plugin that replaces the maintainer's Motion
playground on his machine and goes beyond it: motion and decoration
settings for tiled and floating workspaces, presets ("looks"), applied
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
  checks then, 43 after round 1, ~15 s. Screenshots work on the headless
  monitor.)
- [x] A7 Settings file live: watch `tracery.json`, re-apply on change,
  pause saving on a file it couldn't read (the `omarchy-plugin` skill's
  `settings.md`).
  (2026-11-25: applied 250 ms after the file settles (an in-place save
  neither flickers nor notifies); re-read before every save; problems
  notified once after 500 ms; a failed save rolls back; a file created
  after start is picked up on the next config reload or save.
  `omarchy-shell tracery set <path> <json>` saves one change, and
  `status`/`apply` exist. 44 checks in `tests/service.test.sh` then, 86
  after round 1.)
- [x] A8 First deploy on the maintainer's machine, replacing the
  playground: remove the `require("hypr.motion")` block from
  `looknfeel.lua`, `motion.lua`, `motion_state.lua`, `hypr-motion` and the
  33 `appearance.motion` menu rows; carry his current choices into
  `tracery.json`; add Tracery to the dotfiles' `plugins.yaml`; follow the
  dotfiles CLAUDE.md (chezmoi status first, re-add, commit, push). With
  Cody, after the strict review of phase A.
  Prepared 2026-11-25 (nothing done on his machine):
  1. `chezmoi status` in `~/Work/dotfiles` (there was unrelated drift that
     day: shell.json, mise, three plugins; `motion_state.lua` is the
     playground's, expected).
  2. Cody's look, as `~/.config/omarchy/tracery.json` (his playground picks
     in Tracery's numbers): `{"version": 1, "motion": {"moves": "spring",
     "duration": 0.29, "bounce": 0.15, "workspaces": "slide", "open":
     "omarchy"}, "tiled": {"glow": {"enabled": true, "range": 8, "power":
     2, "opacity": 0.8}}}`.
  3. Take the playground out in the same step (otherwise Tracery's undo
     reload would bring the playground's values back, not Omarchy's): the
     `require("hypr.motion")` block in `looknfeel.lua`, `motion.lua`,
     `motion_state.lua`, `~/.local/bin/hypr-motion`, and the 33
     `appearance.motion*` rows in `omarchy-menu.jsonc`.
  4. `omarchy plugin add https://github.com/cwilliams5/omarchy-tracery`
     (private: gh's credentials), then `omarchy plugin enable
     io.github.cwilliams5.tracery`. With the bar-widget kind (C6) that puts
     the icon on the top bar and lists Tracery only through it: hide the
     icon with its switch, never by dragging it off (that turns Tracery
     off). `omarchy plugin validate` passes (2026-11-25).
  5. Cody opens the panel (`omarchy-shell tracery open`; a key of his
     choosing), and presses "Add" for Appearance > Tracery if he wants it,
     and "Add" under "Load with Hyprland" (decided 2026-11-26: his Claude
     sessions check `hyprctl configerrors` after reloads); `chezmoi re-add`
     `looknfeel.lua` afterwards.
  6. Dotfiles: add Tracery to `plugins.yaml`, `chezmoi add` tracery.json,
     re-add looknfeel.lua and omarchy-menu.jsonc, forget the playground's
     files, update docs/customizations.md, commit, push.
  Tell him first: Animations Off now drops the glow too (the playground
  kept it); with a look applied, `hyprctl configerrors` reads clean (R1-M2;
  the startup line would fix it); the shell restart while installing.
  Done 2026-12-02, with Cody: tracery.json from his playground picks
  (unchanged since 11-25: spring, quick, light, slide, pop-in, bold glow;
  validated clean); the playground removed (block, files, 33 rows);
  `omarchy plugin add <url> --enable --yes` cloned and enabled it (the
  icon went on the bar's right), though the command ended "omarchy-shell
  is not responding" (the shell was reloading every plugin for the new
  folder; Tracery was running, "applied 4"); `line add` (the record then
  read `line ... ok`: Hyprland loaded the look itself, in this
  Hyprland's own folder), `menu add` (a trailing comma before the
  comments and the closing brace, which Omarchy's `stripJsonc` removes);
  no key; the icon kept. Dotfiles d6f6b08 (plugins.yaml, tracery.json,
  looknfeel.lua, the menu file, shell.json as it was live, the
  playground's files forgotten, docs).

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
- [x] B5b Floating windows dim on their own (Cody, 2026-12-02: "on a tiled
  space I don't want dimming, border is there to focus; floating, dim is a
  nice touch"). Before, floating could only follow tiled or never dim.
  Added, nothing taken away: `floating.dim.enabled` (default off) counts
  when `floating.dim.same` is off; Hyprland's dimming is on when either
  side wants it, at tiled's strength (one value for every window); tiled
  only keeps the floating tag's `no_dim` rule; floating only adds
  `tracery-tiled-dim`, `no_dim` on `match = { float = false }` (a rule
  can't match "not tagged", so a window floating over a tiled workspace
  dims too; Hyprland re-checks `float` rules when a window floats or
  tiles: `CWindowTarget::setFloating` → `propertiesChanged`). Panel:
  "Dim like tiled windows" always shows; off, "Dim unfocused windows" of
  their own and, when on, the shared strength. Tests: node (every
  combination; the rule through the stand-in), panel (the switches and
  slider), nested (a tiled window never dims, toggled floating it dims,
  tiled again it doesn't); 6 mutants, all killed. Round 7's R7-F4 (hide
  "Dim like tiled windows" while tiled windows don't dim: it did nothing
  then) is reversed on purpose, and its mutant dropped (173).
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

- [x] C1 The panel, in Omarchy's kit (Transom's dropdown uses
  `KeyboardPanel`, `PanelHero`, `ToggleSwitch`, `Dropdown`): Motion and
  Decoration sections, Tiled/Floating tabs.
- [~] C2 Presets ("looks"): a few shipped ones (Omarchy stock, Spring,
  Glide, Lively, Calm) and the user's own.
  (2026-11-25: the five shipped looks in `Looks.js` (values are a first
  guess: tune with Cody); `omarchy-shell tracery look <id>`, `nextLook`,
  `undo` (one step, in memory), `looks`. A look replaces motion, tiled and
  floating, keeps the apps, and records `look` in the file. The user's own
  looks wait for C4 profiles.) **Taken out with Cody, 2026-11-26 (after
  round 6):** `undo`; the user's own looks with C4. A setting changed is
  changed back by hand; the Omarchy look puts Omarchy's own back.
- [x] C3 The spring editor: speed and bounce sliders with a drawn curve;
  a "try it" that moves a real window once (with Cody's go on the desktop).
  **"Try it" taken out with Cody, 2026-11-26 (after round 6):** it drew
  five findings across rounds and needed Sash special cases; the drawn
  curve and any real window move show the motion. The note below is the
  record of what was built.
  (2026-11-25: the sliders and drawn curve came with C1; "Try it" maximizes the focused window and puts it back with the motion as set (since R4-F4 a floating window is moved 80 px and back instead; since R5-M2 a maximized one isn't tried), the panel stepping aside meanwhile (never a fullscreen window, the address checked to be hex). Tested offscreen (the script's dispatches, refusals) and on a real window in the nested Hyprland. Not pressed on Cody's desktop.)
- [x] ~~C4~~ **Taken out with Cody, 2026-11-26 (after round 6):** Cody
  didn't know it had been built and didn't want it; with it went the kept
  slot ("Before the last look"), the clipboard, `NameField.qml` and the
  confirm dialog. The record of what was built:
  C4 Profiles: save, apply, export/import (import validated exactly
  like the settings file; bounded size and time if it comes from the
  clipboard, as reviews of two other plugins found).
  (2026-11-25: `profiles` in tracery.json, up to 20, checked like the settings; save, wear, delete, export to the clipboard and import from it (2 s, 64 KB, `"tracery-profile": 1`, checked like the file, a taken name gets a number). R2-G3 answered here: settings of one's own are kept as "My own settings" (renamed "Before the last look" in R4-F2) before a look or profile replaces them. Delete and overwrite ask in Omarchy's ConfirmDialog since R6-F5. Panel section "Your profiles"; commands in CLAUDE.md. Tests: tests/profiles.test.js, the panel test with real clicks and typing, the service test; nine mutants.)
- [x] C5 IPC: `omarchy-shell tracery status | apply | look <name> |
  nextLook | icon show|hide | open`.
  (2026-11-25: all of these, plus profiles, tryMotion, menu and line; the list is in CLAUDE.md, "How it works". Profiles, tryMotion and undo went on 2026-11-26.)
- [x] C6 The optional bar widget, by the `omarchy-plugin` skill's
  `optional-widget.md` (hide switch in the panel, zero-sized when hidden,
  way back, the `--enable` warning, tests).
  (2026-11-25: `BarWidget.qml`: the icon, a dropdown with the looks, "Open
  Tracery's panel" and the icon switch; finds the service by
  `shell.serviceFor` or `Registry.js`, counts itself; hidden = invisible and
  zero-sized; `omarchy-shell tracery icon show|hide|state`, show putting
  the widget back with `putBarWidget` only when no copy is on a bar; the
  warning from shell.json's plugins list. `tests/widget.test.sh`. Note:
  `qs ipc call` won't pass "show"/"hide" as an argument; `omarchy-shell`
  goes through Omarchy's socket and does, but that path isn't tested.
  Adding the bar-widget kind changes A8: `omarchy plugin enable` now puts
  the widget on the bar instead of adding Tracery to `plugins[]`.)
- [x] C7 Opt-in "Add to Omarchy menu" (decided with Cody: keep it, one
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

- [x] D1 Where the generated file lives (state dir), and the guarded line
  that loads it from `looknfeel.lua` (before the toggles): does nothing if
  the file is missing, never a `require(...).setup()` (Sash rule 1, Latch
  rule 3).
  (2026-11-25: `~/.local/state/tracery/look.lua` (XDG_STATE_HOME honoured),
  written by the service whenever it would change; it does nothing unless
  Tracery's running marker exists, so a disabled or removed Tracery loads
  nothing. Its chunk runs in `pcall` and never raises: an error at config
  load would stop the rest of looknfeel.lua (corrected in round 10: not of hyprland.lua; Hyprland's `require` catches it). The line opens the file only if
  it exists, then `dofile`s it.)
- [x] D2 Stand-aside logic: when the line loaded the settings at startup,
  the service doesn't apply them twice (Sash loader's `loaded_by`).
  (2026-11-25: the line's chunk records `loaded_by = "line"` and writes
  `$XDG_RUNTIME_DIR/tracery/loaded` with the look's fingerprint
  (`Generator.lookSig`); after a reload whose note matches the current look,
  the service sends nothing at all, so with the line Hyprland's config
  errors stay listed (R1-M2's real fix) and there's no flash of Omarchy's
  look. Teardown undoes a line-loaded look too.)
- [x] D3 README section for it, and an optional explicit install action
  that adds and removes a marked block byte-identically (Sash's
  `install.sh` rules).
  (2026-11-25: `StartupLine.js`, `omarchy-shell tracery line
  add|remove|state`, and the panel's "Load with Hyprland" section; the
  block goes at the end of `looknfeel.lua` (before Omarchy's toggles), with
  a `.tracery-backup`. The README section comes with go-public. Tested in
  node, offscreen, and end to end in nested Hyprland.)

### E. Hardening

- [x] E1 Strict review (the `strict-review` skill), fixes with regression
  tests, mutation check.
  Done 2026-12-02: rounds 1-10 (4-10 without a critical or high), the
  last full mutation check killed all 168; Cody ended the rounds.
- [ ] E2a At each Omarchy update: Tracery writes Omarchy 4.5's speeds and
  curve in (`Generator.js`, used when a style is set without the spring);
  Omarchy's `main` retunes every duration. Compare and update (R1-L4, R5
  fit F7).
- [ ] E2 Re-check on Hyprland 0.57 when Omarchy moves to it (option names,
  `no_glow`, the glow geometry), and on the next Omarchy release (toggles,
  floating mode, menu file).
- [x] E3 Cost check: no polling; an applied look costs nothing while idle
  (no `loop` by default); measure Hyprland CPU with a few looks.

### Release prep (go-public)

  Done 2026-12-02. Tracery itself: every timer is one-shot after an event
  (a save, a reload, a window opening), except the bar icon's search for
  its service at start, which stops after at most 64 tries (about two
  minutes); two inotify watchers; processes only on events. Hyprland,
  measured in a nested Hyprland (one 1920x1080 headless monitor, a few
  terminal windows, a window opened under each look, focus moved, 3 s to
  settle, then CPU time over 20 idle seconds; 10 ms resolution): Omarchy's
  own 0 ms, Spring 10, Glide 0, Lively (sweep once) 0, Calm (dim) 10: an
  applied look costs nothing while idle. The opt-in loop sweep: 780 ms per
  20 s (about 4% of a core, nonstop, from the windows opened under it),
  the cost rule 6 labels. Not measured: a real panel's GPU (no frames are
  drawn at idle, so none to wake it for), and the loop on a HiDPI
  multi-monitor desktop (more pixels per frame: more than this).
- [x] CLAUDE.md current: status, rules, platform facts, Credits
- [ ] README's "why this exists" built from CLAUDE.md's design list
  (2026-12-02: the README has no section of its own; the points are spread
  through "What you get" and "How it works". Ask Cody.)
- [ ] Then run the `go-public` skill (stages 1-3 done 2026-12-02: the
  release review is "Release review (round 11)" above; next the privacy
  scan, Cody's go, the release, the marketplace)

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

## Strict review, round 1 (2026-11-25)

Fresh reviewers on a snapshot of phase A (commit c2e8729, before phase B
and C). Reports: `~/Work/tracery-review/tracery-review1-safety.md` and
`tracery-review1-fit.md`. Verdict (safety): rule 1 held under attack; no
leftovers, no global shadows, nothing animating forever; fails on reloads
past Omarchy's guard and on reporting.

- [x] R1-H1 (high, verified): Tracery's own reloads (undo on destruction,
  "reload needed", rollback) ignore Omarchy's reload guard
  (`omarchy-hyprland-reload-guard`: `misc.disable_autoreload` and
  `debug.suppress_errors` set at runtime during package transactions, and
  left set after Hyprland's binary was replaced). `omarchy update` restarts
  the shell; Tracery's onDestruction would reload the old compositor with
  the new config. Fix: never reload while `misc:disable_autoreload` is true
  or the guard's state file exists; hold the undo and say so.
 Fixed: the reload goes through `reloadHeld` (the guard's state file, or `misc:disable_autoreload` true) and answers "held" (state "waiting", said in the status); onDestruction runs the same check. Tests: service (held on "reload needed", on destruction with the state file and with auto-reload off) and nested (the guard's runtime values kept).
- [x] R1-M1 (medium, verified): a typo in a hand edit took that key back to
  Omarchy's (with a reload) while the notice said the look was kept. Fix:
  a bad value keeps the last good value of that key; the notice says so.
 Fixed: `Settings.read(text, lastGood)`; the notice says so. Tests: node and service.
- [x] R1-M2 (medium, verified): every eval/repl empties `hyprctl
  configerrors`; Omarchy's `typing_setup.py` rolls back a keyboard layout
  when a pre-existing error was there, and agents validate with it. Fix
  now: no status `repl` after applies (the chunk writes its status to a
  file); document; push the startup line (D), which needs no eval after
  reloads. (Was "Findings to decide", below.)
 Mitigated: the status comes from a file the chunk writes, and an empty look isn't evaluated after reloads (so most users are untouched); with a look applied, the eval after each reload still empties the list (documented). The real fix is the startup line (D): Cody's call (Findings to decide). Tests: service (no repl after applies), nested (an empty look leaves a planted error listed).
- [x] R1-M3 (medium, verified): non-refusal failures never notified; the
  reply to Tracery's own reloads ignored. Fix: a failed reload, or three
  failed applies in a row, notify once; state shows it.
 Fixed. Tests: service (three in a row, a failing reload).
- [x] R1-L1 (low, verified in nested): a request of exactly k*1023 bytes
  freezes Hyprland's main loop until hyprctl times out (HyprCtl.cpp reads
  1023-byte chunks on a blocking socket). Fix: pad the chunk by a space
  when it would land on a multiple; test over many looks and app lists.
 Fixed in `Generator.chunk`. Test: a sweep of app class lengths over three looks, which reaches the boundary.
- [x] R1-L2 (low, verified): the loop flag stayed set after a failed
  follow-up apply and refused a later legitimate change. Fix: clear it on
  a settings change and on a reload Tracery didn't cause.
 Fixed (also: a refused look gets one more try on a settings change; it was refused for the whole session). Tests: service (the reviewer's X8 sequence; a loop still cut off).
- [x] R1-L3 (low): every plugin reload or shell restart reloaded Hyprland,
  even with nothing applied. Fix: only when `#tracery.keys > 0`.
 Fixed. Test: service (an empty look applied: no reload).
- [x] R1-L4 (low): Omarchy 4.5 timings hard-coded; glow dropped under
  Animations Off; curves outlive undo. Fix: document all three (timings
  read from Hyprland later, with D).
 Documented (CLAUDE.md "How it works"). Reading Omarchy's timings from Hyprland waits for D.
- [x] R1-L5 (low): rule 7 (fixed since by B7); the refusal notice said
  "Omarchy's look" when the last good one stands in; an error text
  notified once per session. Fix: wording; forget notified apply errors
  after a success.
 Fixed (B7 landed before the fix round).
- [x] R1-nits: `state` shadows `Item.state` (rename); settingsPath ignores
  XDG_CONFIG_HOME; check counts in this plan.
 Fixed (`applyState`, `settingsData`: `data` shadowed `Item.data` too, from the fit review); counts below corrected.
- [x] R1-T (tests that gave false confidence; 7 of the reviewer's 9 mutants
  survived): undo condition untested (stand-in repl answers anything),
  rollback reload not asserted, no hung hyprctl, latest-wins untested,
  mode-000 file, loop flag reset, parity test compared only glow keys (a
  global shadow would pass), nested "no config errors" checks can't fail.
  Fix: a test for each, and each mutant into `tests/mutations.json`.
 Done: 23 new mutants in `tests/mutations.json` (both reviewers' survivors and one per fix); the stand-in hyprctl now acts on simulated state (undo condition, hang, slow, guard, failing reload).

Mutation check after round 1, C6 and D (2026-11-25): **52 of 52 killed**
(49 by the fast suites, the 3 nested-only ones with `--all`), after five
entries that had gone stale with phase B and R1 were rewritten.

Mutation check after round 2 (2026-11-25): **81 of 81 killed** (78 by the
fast suites, the 3 nested-only ones with `--all`). The first run had four
survivors, each a real test gap, now closed: the Tab check stopped at a
control already in view (now every control Tab reaches, down to the
bottom); nothing checked the teardown's repl when the status file says
nothing is applied; the after-insert check in MenuRow.js looked
unreachable until fuzzing found a file it guards (`{,}`); and the round 2
crash check had left the line-teardown case unexercised in the nested
test. (Running the check while editing gives mixed results: it copies the
working tree for each mutant. Commit, then run it, then edit.)

Mutation check after C3-C5 (2026-11-26, da6a946): **91 of 91 killed**,
nested-only mutants included (a low-memory stop on the machine split the
run in two: 64, then the other 27). Round 3 runs on this tree.

Mutation check after round 3 (2026-11-26, 4559535): **112 of 113**, then
113 of 113 once a failed Copy was tested (the one survivor: "copied" was
said whatever wl-copy answered, and nothing failed a copy). Round 4 runs
on the tree after that.

Mutation check after round 4 (2026-11-26, 27c1093): **127 of 127 killed**,
nested-only mutants included. Round 5 runs on this tree, to confirm the
round's fixes (round 4 had no critical or high, but its fixes were large).

Mutation check after round 5 (2026-11-26, 74f1f82, `--all` with the Sash
suite; about 4 hours): **138 of 142 killed**. Survivors, for the next
session (each a test to add, or a guard to drop as redundant):
- [x] `r5-save-race` (the `writing` guard in `refreshFromDisk` removed):
  `blockWrites` alone already closes the race, so the guard is a second
  guard for one failure. Drop it (and the mutant), or find a case it
  covers.
  Dropped (one state field, four lines); a new mutant, `settings-writes-async`,
  turns `blockWrites` off instead. Its first run survived too: the "two
  saves in one tick" test lost the race only while the machine was busy,
  so it never really guarded R5-M1 (and the guard only looked redundant).
  The test now makes eight saves of eight keys in one tick (with async
  writes, values lost 5 runs of 5); the mutant is killed.
- [x] `r5-icon-before-save`: the service test reads the `putBarWidget`
  count straight after `iconShow`, before the detached command has run:
  settle first.
  Done: the count read after a settle, and counting the right lines (the
  stand-in logs `omarchy-shell shell putBarWidget`; the test counted lines
  starting `putBarWidget`, so it always read 0). Killed now.
- [x] `r5-held-no-longer-wait`: no test has a new copy take over during the
  longer held wait (the takeover then must say nothing).
  Done: service test (a new copy's marker during the held wait: nothing said).
- [x] `r5f-moved-unsaved` (moved values not saved): with the card not
  taking drags, a released drag saves anyway; the backstop matters only
  for a cancelled drag, which no test makes. Test one, or drop the
  backstop.
  Kept and tested: a drag still held when Esc closes the panel never gets
  its release; the panel test now makes one, and the moved value is saved.
Also: the run is slow because each mutant runs node, service, panel and
widget in that order until one fails; ordering by what kills most (the
panel test earlier) would shorten it.

Mutants dropped as equivalent (the skill's rule: say why): `r1-loop-flag-
kept` (no clear of the loop flag after a successful apply). Since R1-L2 the
flag also clears on any settings change and any reload Tracery didn't
cause, and every way to a second "reload needed" passes one of those (the
first apply waits behind the leaves request, so the leaves can't shrink a
look later). The clear stays, as a guard.

Also from the fit review (`tracery-review1-fit.md`), fixed in the same
round: the teardown check could miss an apply still in flight (now waits
200 ms); a re-read on `configreloaded` nothing could observe (removed; the
watch picks up a new file); the failed-save rollback, the theme's glow
angle, a "version" note after a save and the upper clamps are now tested;
`nested.sh` took another run's nested Hyprland when two started together
(now matched by its config path). Claims corrected: design point 3
("before the toggles" is only the startup line), the marketplace scan
(expect "passed"), the reload time (a near-empty config), check counts.
Left for later: notification text outside Omarchy's i18n, README lists
features before they ship, a way to put one key back to Omarchy's through
`set` (C4 wants it), LICENSE and CLAUDE.md's local paths (go-public).

## Strict review, round 2 (2026-11-25)

Fresh reviewers on everything (snapshot 48ca6cd: A, B, C1/C2/C6/C7, D,
round 1's fixes). Reports: `~/Work/tracery-review/tracery-review2-safety.md`
and `tracery-review2-fit.md`. Safety verdict: no critical or high; rule 1
held under 3,000 fuzzed strings in real Lua and RE2 checked against
libre2; shadows, endless animation hold.

- [x] R2-F1 (medium, verified): with the startup line, a look Hyprland
  refuses is never rolled back: look.lua is written before Hyprland
  answers, the rollback reload makes the line load it again, and the
  service says "applied". Fix: write look.lua only from a look Hyprland
  took.
 Fixed: the look file is written on an "ok", from that look (a stand-in last good look keeps its own file). Test: service.
- [x] R2-F2 (medium, verified in nested): a running marker left by a shell
  crash makes the line apply the look while Tracery isn't running, on
  every reload until a reboot. Fix: the marker holds the shell's PID; the
  line checks that process is alive (and a Quickshell).
 Fixed: the marker is "<token> <pid>" written by a child of the shell; the line reads `/proc/<pid>/comm` (quickshell or qs). Tests: node (dead pid, a pid that isn't a shell), nested (kill -9 the shell with the line in place).
- [x] R2-F3 (low, verified with the real hyprctl): hyprctl routes a request
  by searching its whole text for `/instances`, `/hyprsunset`, `/plugin`,
  `/output`, `/dispatch`... (main.cpp), so an app class (chosen by the app)
  holding one reroutes the chunk. Fix: `luaString` escapes `/`; a test that
  no chunk holds a routed name.
 Fixed: `luaString` escapes `/` (\047). Test: app classes holding every routed name; no chunk contains one, the rule's class is exact.
- [x] R2-F4 (low, verified): the line's `dofile` wasn't in `pcall`: a
  look.lua that doesn't compile stops hyprland.lua. Fix: pcall.
 Fixed (`pcall(dofile, f)`, a failure printed to Hyprland's log). Test: node, a look.lua that doesn't compile.
- [x] R2-F5 (low, verified): "line add" breaks a looknfeel.lua that ends in
  `return M`. Fix: refuse, and say where to put it.
 Fixed (refused, with where to put it). Test: node.
- [x] R2-F6 (low, verified in nested): turning Tracery off while
  hyprland.lua has a syntax error leaves the look on with no notice
  (`hyprctl reload` answers "ok" though the reload was refused). Fix: the
  teardown checks again after its reload and notifies.
 Fixed: the teardown checks again 0.3 s after its reload and notifies. Test: service (a stand-in reload that answers ok and keeps the state, as Hyprland does).
- [x] R2-F7 (low): the guard check treats a getoption that fails as "not
  held". Fix: fail closed.
 Fixed: only a clear `false` lets a reload through. Test: service.
- [x] R2-F8 (low, verified): node tests wrote into the real
  `$XDG_RUNTIME_DIR/tracery` (the chunk's status). Fix: tests/lib.js runs
  Lua with a scratch runtime folder. (The leftovers on Cody's machine,
  from tests, removed 2026-11-25.)
 Fixed. All offscreen suites leave the real runtime folder alone (checked).
- [x] R2-F9/F10/nits: a held reload never said if it lasts; a /tmp
  fallback for a missing XDG_RUNTIME_DIR; leftovers after removal
  undocumented. False claims: "the line loads the look at startup" (at
  login the marker isn't there yet: the line helps on reloads); every
  shell start and stop still evals (and empties configerrors).
 Fixed: a reload held two minutes is said once; the fallback folder is `~/.cache/tracery`; claims corrected in CLAUDE.md (the line helps on reloads, not at login; shell start and stop still eval). Leftovers after removal go in the README (go-public).
- [x] R2-T: tests for each (the line with a refused look; routed names; the
  real shape of a refused reload; the crash test with the line in place;
  an unreadable looknfeel.lua; an unknown Hyprland version), and the
  reviewer's two survivors as mutants.
 Done: service checks for F1, F6, F7, unreadable looknfeel.lua and menu file (both were read as empty: fixed, R2 reviewer's survivor), node for F2-F5 and an unknown Hyprland version, nested for the crash with the line; six new mutants.

Fit review (`tracery-review2-fit.md`): Tracery beats the marketplace
plugins on what sank them; worse than the native snippet on reload flashes
and config errors.

- [x] R2-G1 (high, verified): scrolling the panel over a slider changes
  that setting and applies it (PanelSlider's MouseArea takes every wheel
  event; at 1200x800 the card shows 732 of 1366 px). Fix: a pass-through
  wheel catcher over each slider scrolls the card while it can scroll;
  sideways swipes ignored.
  Fixed: a wheel catcher over each slider (Panel.qml SliderRow) scrolls the card while it scrolls; a sideways swipe does nothing; with room for everything the slider has the wheel, as in Omarchy's panels. Tests: panel.test.sh now puts the panel in a real offscreen 1200x800 window and sends real wheel events (QtTest's helpers, through Qt's delivery).
- [x] R2-G2 (medium, verified): any plugin folder change or shell restart
  reloads Hyprland (Omarchy's look shows ~0.5 s+). Fix: the teardown waits
  a few seconds for a new Tracery to take over (its marker, a different
  token) before reloading; only a real "off" reloads.
  Fixed: the teardown waits up to 6 s for a new Tracery's marker (a different token) and keeps the look when one comes. Tests: service (a newer marker: no reload), nested (off and straight back on: a probe global survives, so no reload).
- [x] R2-G3 (medium; re-opened by the scope cut, see R7-F1): looks replaced hand-tuned settings; undo is one
  step, in memory. Fixed with C4: settings of one's own are kept as the
  profile "My own settings" (one slot) before a look or profile replaces
  them, and the panel says so. (Decided without Cody, reversible: tell him
  at the next check-in.)
- [x] R2-G4 (medium-low): sliders unreachable by keyboard; Tab focus can
  scroll out of view. Fix: sliders take focus and Left/Right; the card
  scrolls to the focused control.
  Fixed: slider rows take Tab focus, Left/Right (h/l) move a step, saved once the keys stop; any control Tab reaches is scrolled into view. Tests: real Tab and arrow keys in the panel test.
- [x] R2-G5 (low): the look's name stays after edits (status line); the
  `--enable` warning read `shell.json` under XDG_CONFIG_HOME (Omarchy reads
  `$HOME/.config`); a failed undo was silent; "a backup of the original"
  (it's the file before Tracery's last change); a scratchpad path left in
  tests/widget.test.sh; `next-look` documented, `nextLook` is the command;
  no i18n (later); PanelModel.js claimed node-tested (no test).
  Fixed: a change to motion/tiled/floating drops the look's name; the `--enable` warning reads `$HOME/.config/omarchy/shell.json`; a failed undo says why; the scratchpad path is gone; C5 says `nextLook`; PanelModel.js now has tests/panelmodel.test.js (which found the per-app list offering "Pop in on the spring", which tracery.json refuses: removed). "Add an open app" refreshes Hyprland's window list on open and falls back to the Wayland app id. Backups: the docs say "a backup" (the file before Tracery's change); i18n later.
- [x] R2-G7 (medium, verified by the fit reviewer, its F6): even with
  nothing set, every shell start (an eval) and stop (a repl) emptied
  `hyprctl configerrors`. Fixed: the status file decides; an empty look is
  never sent when it's missing or says `applied 0` (and the line's file is
  still written, so it never holds an earlier session's look), and the
  teardown skips its repl. Tests: service (no eval, no repl, the empty look
  file); three mutants.
- [x] R2-G6 (tests): the panel's wheel, keyboard and layout untested; the
  screenshot script can't scroll; no shipped look may loop (rule 6) but
  nothing checks; the widget's lookup timer never stopping survives; no
  mutants for Panel.qml, MenuRow.js, Looks.js, PanelModel.js.
  Done: real wheel/keyboard/layout checks; screenshots scroll; a test that no shipped look loops; the widget says when it stops looking; mutants for Panel.qml, BarWidget.qml, PanelModel.js, Looks.js, MenuRow.js (20 new).

## Strict review, round 3 (2026-11-26)

Reports: `~/Work/tracery-review/tracery-review3-safety.md`,
`tracery-review3-fit.md`. Reviewed tree: da6a946 (after C3-C5).

Safety (passes the rice review's failure classes; one high in the line):

- [x] R3-H1 (high, verified by the reviewer in nested Hyprland, confirmed
  by reading `Service.qml` handleReply): with the startup line, a change
  that takes something away never applies. "reload needed" reloads while
  `look.lua` still holds the previous look (written only after an "ok"),
  the line loads it back, the next "reload needed" is stopped as a loop;
  stuck across shell restarts, and every later reload gets an extra
  reload and eval. Fix: the reload for "reload needed" first writes the
  empty look to `look.lua` (in the same shell command, before the
  reload), so the line loads nothing and the new look is applied by eval
  on a clean state, then written on its "ok".
  Fixed (bc8c29a). Tests: nested, with the line: workspaces back to Omarchy's (one reload, then the smaller look), the line loads it from the next reload, nothing set, the whole look back; mutant.
- [x] R3-M1 (medium, verified): with the line and a workspace saved as
  floating, Omarchy's `set_up_floating` (run during config load, after
  `looknfeel.lua`) replaces Tracery's shadow style at every reload, and
  Tracery reports "applied". Fix: the line's chunk re-runs the shadow step
  on Hyprland's `config.reloaded` Lua event (`hl.on`), after the whole
  config has loaded.
  Fixed (bc8c29a): `after_load` steps re-run on `hl.on("config.reloaded")`. Tests: node (hl.on in the stand-in, Omarchy's set-up simulated), nested (a workspace saved as floating the way Omarchy's toggle saves it, an empty one so no window event hides the line's part). Also: the line's note carries the load time and isn't cleared, so two reload events close together both see it (a race found while testing).
- [x] R3-L1 (low, verified): Try it cut short by a plugin reload leaves the
  window maximized; toggling twice goes wrong if the window changes
  during the hold. Fix: `set` then `unset`, the address kept by the
  service, an `unset` on teardown.
  Fixed: set/unset, the address kept by the service, unset on teardown, a watchdog. Tests: service (set then unset; a try cut short by Tracery going off still unsets); nested on a real window.
- [x] R3-L2 (low, verified): the chunk is one argv item; over 128 KiB
  (about 40 apps with long non-Latin classes) the command can't start, with
  no watchdog and "applied" shown. Fix: a start watchdog that reports it;
  rule signatures as hashes, not a second copy; a size check in the
  generator.
  Fixed: hashes for rule fingerprints, a 120 KB refusal, a 7 s start watchdog. Tests: node (the largest settings stay under the limit, each rule once), service (an argument too big to start: counted as failed, the next request goes).
- [x] R3-L3 (low, verified): with 20 profiles saved, wearing a look drops
  hand-tuned settings silently. Fix: "My own settings" doesn't count
  toward the 20.
  Fixed: the kept slot doesn't count (schema 21). Test: node.
- [x] R3-L4 (low): the teardown gives up silently when the guard holds or
  Hyprland doesn't answer. Fix: say so.
  Fixed: said in both cases. Tests: service (guard; repl-silent), nested (guard).
- [x] R3-L5 (low): the status file keeps "applied N" after a rollback (fails
  safe: one more check); two services at once can remove each other's
  marker (not a supported setup). Accepted, documented.
  Accepted: both fail safe or need an unsupported setup.
- [x] R3 nits: `HOME` outside the `pcall` in the line; the `~/.cache`
  fallback for the runtime folder; `looknfeel.lua.tracery-backup` left in
  `~/.config/hypr` (backups move to `~/.local/state/tracery/`); imported
  profiles keep unknown keys (pruned on import).
Fit (passes the rice review's classes; the two newest features fail):
  Fixed: the whole line in pcall with HOME guarded (node test without HOME or XDG_STATE_HOME); backups in `~/.local/state/tracery/backups/` (service tests check none land in `~/.config`); imports pruned to what Tracery knows (node test). The `~/.cache` fallback stays (only the teardown's token check and the status file use it; both fail safe).

- [x] R3-G1 = R3-H1 (the fit reviewer found it too).
  Fixed with R3-H1.
- [x] R3-G2 (high, verified through the real panel): wearing "My own
  settings" first overwrites it with the settings in use, so the hand
  tuning it kept is lost (tune, pick Spring, nudge, click it). Fix: wearing
  the kept profile over settings of one's own swaps them: the kept ones are
  worn, the current ones kept.
  Fixed (`Looks.wearProfileKeeping`). Tests: node (tune, look, nudge, kept: A worn, nudge kept, and back), panel (the same through the real panel); mutant.
- [x] R3-G3 (medium, verified): messages go to PanelHero's one-line pill and
  clip; the title is squeezed. Fix: a wrapping note under the hero.
  Fixed: a wrapping note. Test: a 120-character message wraps inside the card.
- [x] R3-G4 (medium, verified): profile chips never wrap (six names overflow).
  Fix: a dropdown.
  Fixed: a dropdown ("Your own settings" first). Test: twenty 40-character names, the dropdown inside the card.
- [x] R3-G5 (medium, marketplace blocker): the profile name is a native Qt
  `TextField` (unbounded clipboard paste). Fix: a field of Tracery's own,
  as Legato's SignInField (FocusScope, plain Text, capped).
  Fixed: `NameField.qml` (typing only). Tests: a static check over every QML file; typing and saving through real keys.
- [x] R3-G6 (medium, design): a full-screen 50% scrim hides the windows
  being styled. Fix: no dimming, the card at the side.
  Fixed: transparent, the card at the right (a click outside still closes). Decided without Cody: reversible.
- [x] R3-G7 (medium, verified): Tab never reaches the menu-row and line
  buttons, Undo, an app's Remove; the widget dropdown can't be used by
  keyboard. Fix: focusable buttons; the dropdown's key catcher wired.
  Fixed. Tests: a 160-press Tab sweep must reach menu, line, Undo, an app's Remove, the name field and Try it; the widget's cursor by its key catcher's signals (moves, Enter wears, Enter opens the panel).
- [x] R3-G8 (low, verified): an empty workspace floated at runtime loses the
  shadow style (no window changes floating state). Fix: on a window opening
  or changing floating state, check the shadow options (getoption, no
  eval) and apply again only if Omarchy replaced them.
  Fixed: openwindow and changefloatingmode trigger a getoption check, an eval only if Omarchy replaced the values. Test: nested (an empty workspace floated, a window opened there).
- [x] R3-G9 (low): the icon switch reads ON with no widget on a bar; window
  classes as plain-object keys; Copy reports success blind; Try it's two
  evals and the panel back (accepted: a pressed action); path conventions
  (documented); a 6 s wait before Omarchy's look returns (now 3 s).
  Fixed: the icon switch reads off with no copy and puts it back (panel test, with a stand-in omarchy-shell: the panel test had none, and the real one was unreachable only because of the scratch runtime folder; Cody's shell.json checked, untouched); prototype-less maps; Copy waits for wl-copy; 3 s takeover. Try it's two evals accepted (a pressed action); path conventions documented.
- [x] R3-G10 (claims): "a click never loses hand tuning" (G2); the line's
  "no flash, errors stay listed" without H1/M1; design point 2's example
  needs 0.57; R2-G4's "every control Tab reaches"; `Looks.js` says
  `next-look`; "real input" is partial (clicks as signals, Esc never a key).
  Fixed: CLAUDE.md (hand tuning, the line, design point 2, the panel), Looks.js says `nextLook`, the Tab check now checks reach, Esc pressed as a key.
- [x] R3-G11 (tests): the clipboard's 64 KB cap and 2 s deadline (wl-paste
  stand-in is a cat), the two-minute held notice, "saved once the keys
  stop", Esc, focus on open, the custom colour entry, the name trim; no
  long message or many profiles laid out.
  Done: panel (64 KB refused, a silent clipboard given up within 3 s, key presses saved once, Esc as a key, focus on open, a hand-set gradient shown as "Your own", the name trimmed), service (the held notice, 1.5 s in tests).
- [x] R3-T: the service test fakes the line; the nested test uses the line
  only with an unchanged look and never a saved floating mode at reload;
  Try it only on the happy path; the panel never presses "Load with
  Hyprland". Add each.
  Done: the line exercised with a shrinking look, a saved floating workspace and a restart in the nested test; Try it's failure paths in the service test.

## Strict review, round 4 (2026-11-26)

Reports: `~/Work/tracery-review/tracery-review4-safety.md`,
`tracery-review4-fit.md`. Reviewed tree: 7a61180.

Safety (passes every rice-review class; no critical or high):

- [x] R4-M1 (medium, verified in nested): "line add" refuses a
  looknfeel.lua whose last line is a `return`, but not one ending in a
  multi-line `return { ... }`: the block lands after it, the file no longer
  compiles, and Hyprland skips the whole of looknfeel.lua at every load
  (and Tracery's eval then empties the error list). Fix: refuse any
  top-level `return` (a line starting with it, unindented) as well as a
  last line that is one.
  Fixed (`StartupLine.endsInReturn`: any unindented `return` line, or a last line that is one). Test: node, three multi-line shapes refused, an indented return in a function allowed; mutant.
- [x] R4-L1 (low-medium, verified): the line's note is trusted for 5 s, not
  for one reload: the line removed by Tracery within 5 s of a load, the
  next reload is skipped though the line no longer ran. Fix: removing the
  line also removes the note; documented for hand edits.
  Fixed: `line remove` clears the note (a blocking write, before the save that triggers the reload). Test: service. A hand removal within 5 s stays (documented in CLAUDE.md).
- [x] R4-L2 (low, verified): R3-G8's check compares shadow size and power
  only; a colour-only style (Tracery's defaults equal Omarchy's size and
  power) is lost at the first Super+L. Fix: the chunk records the shadow
  it set (size, power, colours, as Hyprland reads them back) and the check
  compares all three; no record (the step stood down or is missing), no
  check.
  Fixed: the chunk writes `$XDG_RUNTIME_DIR/tracery/shadow` (size, power, colours as `hl.get_config` returns them: strings like `0x80FF0000`, checked in a nested Hyprland); the check compares all three with getoption's. Tests: node (the record, and none when not styled), service (colour-only replaced, as set, no record), nested (another window with the shadow intact sends nothing; a colour-only style comes back after Omarchy's set-up); mutant.
- [x] R4-L3 (low, verified): with the line and tracery.json broken at
  start-up, a reload loads an earlier session's look.lua while the notice
  says Omarchy's look is shown. Fix: unreadable at start-up, the line's
  file is emptied.
  Fixed (`lineFileOmarchysIfNothingApplied`, from the unreadable branch). Test: service (started on a broken file: look.lua holds no look); mutant.
- [x] R4-L4 (low): a `set` that times out is never undone; a failed `unset`
  is reported as tried. Fix: unset after any set that may have landed; a
  failed unset is said.
  Fixed: a set with no answer is undone; a refused unset says "may still be maximized" (Super + Alt + F, Omarchy's maximize key); the watchdog's work is `tryTimeout()`. Tests: service (set hangs: set then unset; unset refused: said; the watchdog's put-back); three mutants.
- [x] R4-L5 (low): look.lua has two writers (the file view after an "ok",
  the reload's shell command) with nothing ordering them. Fix: one writer,
  writes that block, so the empty file is in place before the reload goes.
  Fixed: one writer, `blockWrites`; the reload's empty file goes through it.
- [x] R4 nits: an imported profile could take the "My own settings" slot
  (renamed now); the marker's read-then-remove races a new instance's
  write in a plugin reload (both under `flock` now); the teardown blamed an
  Omarchy update for auto-reload switched off by the user (reworded).
  Fixed: imports named "My own settings" get a number (node test); the marker's write and the teardown's read-then-remove under `flock -w 2` on `$XDG_RUNTIME_DIR/tracery/lock`; the notice says "held (an Omarchy update, or auto-reload switched off)".
- [x] R4 claims: "playing with a slider never reloads" (the floating
  border's width and colours and the apps are window rules: a changed one
  reloads once the slider stops); R2-F5, R3-G8 and the unreadable-file
  sentence only partly true; the line's "no flash" holds when the line ran.
  Fixed in CLAUDE.md: window-rule sliders reload once they stop; the line's guarantees hold when it ran (the 5 s note); R2-F5/R3-G8/the unreadable-file sentence now say what they do.
- [x] R4-T: the shadow test sits outside L2's gap; the line removed right
  after a load; multi-line returns; mutants that survived: the stood-down
  shadow guard, Try it's watchdog put-back, the note's freshness widened.
  Done: the colour-only shadow (service and nested), the line removed right after a load (service), multi-line returns (node), the reviewer's three survivors (the record replaces the stood-down guard: no record, no check, tested; the watchdog's put-back; the note's freshness, tested at 8 s).

Fit (beats the rice-review bar; nothing critical):

- [x] R4-F1 = R4-L2 (found by both reviewers; fixed above).
- [x] R4-F2 (medium, verified): profiles: a first entry that did nothing
  ("Your own settings") next to the kept "My own settings"; Copy and
  Delete only for a worn profile (deleting meant wearing it first); a
  taken name replaced silently; the kept slot's name could be typed. Fix:
  pick, then Wear, Copy or Delete the picked one; the kept slot renamed
  "Before the last look" and refused as a typed name; Save asks before
  replacing.
  Fixed. Tests: panel (picking wears nothing; Delete on a profile not worn leaves the settings and the kept slot; the kept name refused; a taken name asked first, replaced on the second press); mutants.
- [x] R4-F3 (medium, verified): errors and "waiting" still went into the
  header's one-line, capitalised, cut-off line. Fix: a few words there,
  the whole text in the wrapping note.
  Fixed (`statusLine`/`statusDetail`). Test: panel (waiting: a few words in the header, the reason wraps inside the card); mutant.
- [x] R4-F4 (medium on Cody's machine, verified with Sash in nested): Try it
  on a floating workspace: Sash takes the maximize over, no motion, the
  window left maximized, "tried" reported. Fix: a floating window is moved
  80 px and back instead.
  Fixed. Tests: service (a floating window: moved -80 and back, never a fullscreen dispatch), nested (a floating window moves and returns to its place); mutant.
- [x] R4-F5 (low): auto-reload off by the user: held with the wrong reason
  and advice. Fix: reworded (an Omarchy update, or switched off).
  Fixed (the status text and the two-minute notice).
- [x] R4-F6 (low): Try it brings back a fresh panel (Omarchy destroys it on
  hide): scroll and tab lost; the panel test's stand-in kept the panel
  alive. Fix: the panel's place is handed to the service before it steps
  aside and restored when it comes back; the test harness destroys the
  panel on hide as Omarchy does.
  Fixed (`panelReturn`, applied as the new panel lays out). Tests: the panel test's host now destroys the panel on hide; Try it comes back on the same tab, scrolled where it was; mutant.
- [x] R4-F7 (low): the panel's layer fades (Omarchy's own overlays opt out
  by namespace in Omarchy's config; a plugin can't add a layer rule
  without editing the user's config or evaluating Lua): documented. With
  Window Glassy, the card was see-through with no blur behind it: now
  opaque.
  Documented; the card is opaque.
- [x] R4-F8 (low, verified): the worn look's (and profile's) name was
  trusted from the file. Fix: shown and cycled from only when the settings
  match it.
  Fixed (`Looks.wornLook`/`wornProfile`, the service's `wornLook`/`wornProfile`, used by the panel, the widget and nextLook). Test: node (order-independent; a stale name shows none); mutant.
- [x] R4-F9 (low): window-rule edits reload: documented (with R4's claims).
- [x] R4-F10 (low, cost): seven processes per window opened while the
  shadow is styled. Fix: one `hyprctl --batch` (two processes).
  Fixed. Tests: the service test's stand-in answers the batch as Hyprland does (checked on the desktop, read-only); the nested shadow checks run the real one.
- [x] R4-F11 (low, test hygiene): starting the nested Hyprland (a dispatch
  on the desktop's Hyprland) empties the desktop's config-error list. Fix:
  `nested.sh start` refuses while the desktop has config errors, unless
  asked.
  Fixed in `tests/nested.sh` (`NESTED_ALLOW_CLEARING_ERRORS=1` to override).
- [ ] R4-F12 (release, go-public): commit author address (all 37 commits carry Cody's
  personal address), no LICENSE, the README a stub. For go-public with
  Cody (Legato's precedent: he accepted his personal address as author,
  2026-11-25); not code.
  Left for go-public with Cody.
- [x] R4-F claims: "no click loses hand tuning" (one slot: tune, look,
  nudge, another look loses the first tuning); CLAUDE.md's Status; PLAN's
  C1 and C7 unchecked; the widget's Tab and Esc, the 64 KB cap at the
  helper, the shipped takeover and held-notice timings untested.
  Fixed in CLAUDE.md (hand tuning, Status, the panel, Try it); C1 and C7 ticked. Tests: the widget's Tab and Esc; the paste cut at 65 537 characters before it reaches Tracery; the nested test runs the shipped 3 s takeover. The held notice's two minutes stays shortened in tests (a two-minute wait).

## Strict review, round 5 (2026-11-26)

Reports: `~/Work/tracery-review/tracery-review5-safety.md`,
`tracery-review5-fit.md`. Reviewed tree: 4ab0988 (after round 4's fixes).

Safety (every rice-review class holds; no critical or high):

- [x] R5-M1 (medium, reproduced offscreen, confirmed by reading): two saves
  in one tick lose the first: the settings file's write is asynchronous,
  and the next save's re-read takes the old text on disk for an outside
  edit and reverts to it ("saved" said for both). Two sliders within
  250 ms, or a slider then a look, profile or Save. Fix: blocking writes,
  and no re-read while a write is in flight.
  Fixed (`blockWrites` on tracery.json; a `writing` guard on the re-read was dropped after round 5's mutation check as redundant). Test: service (two saves in one tick keep both); mutant `settings-writes-async`.
- [x] R5-M2 (medium, reproduced with Sash 1.0.0 in nested): Try it's 80 px
  move on a Sash-maximized window is Sash's drag-to-restore: the window
  ends at normal size. Fix: a maximized window (Sash's tag, or Hyprland's
  own) isn't tried; said.
  Fixed: any tag with "maximized" in it, and Hyprland's own fullscreen states, aren't tried. Test: service (a window with `sash-maximized*`: no dispatch, said); mutant.
- [x] R5-L1 (low, nested): turning Tracery off empties `hyprctl
  configerrors` (the teardown's second repl, after its reload). Fix: the
  check after the reload reads `configerrors` instead (read-only).
  Fixed. Test: service (one repl, before the reload; the refused reload said from configerrors); mutant.
- [x] R5-L2 (low, nested): the line's note is trusted for 5 s even when the
  line didn't run in that reload (looknfeel.lua raising before it). Fix:
  each load's note carries a nonce; the service takes a nonce once (and
  again only within 1.5 s, the same load's second event).
  Fixed (the note's nonce: a table address and a random number from the load). Tests: node (three loads, three nonces), service (taken, the same load's second event, the same nonce later applies, a new one stands aside); mutant.
- [x] R5-L3 (low, node): a hand edit under a stale look name: the next
  look kept nothing. Fix: "one's own" judged by the checked names.
  Fixed (`ownSettings` uses `wornLook`/`wornProfile`). Test: node; mutant.
- [x] R5-L4 (low): a new instance's first look.lua write waits on mkdir, and
  a "reload needed" reload could beat it. Fix: the folder made at start;
  that reload waits for it.
  Fixed (mkdir at start; the reload deferred until the folder exists, before it's marked running).
- [x] R5-L5 (low): wrong words: a broken tracery.json at a takeover says
  Omarchy's look is shown (the previous look is); a shell restart slower
  than 3 s while the guard holds says "Tracery is off". Fix: "the look
  stays as it is"; while reloads are held the teardown waits longer for a
  new copy (no reload could happen anyway) before saying anything.
  Fixed (the notice's words; the held wait, 15 s shipped, scaled with the takeover setting in tests). Tests: service (nothing said at first, said after), nested (the shipped timings); mutant.
- [x] R5 nits: the stand-in after a "reload needed" reload; one backup slot
  and backup failures unsaid; `putBarWidget` before a save that may be
  refused; lone surrogates in classes; profile names with markup in
  notifications. (A failed atomic commit reported as saved is Quickshell's.)
  Fixed: `lastGoodCode` emptied with the reload that empties the line's file; backups queued, written blocking, a failure said once; `putBarWidget` only after the save (service test: refused while the file is broken, nothing put back); lone surrogates refused (node); profile names escaped in the notification.
- [x] R5-T: nothing makes two saves in one tick; Try it never with Sash;
  the error list after the teardown; three failures in a row tested only
  consecutively (a counter-reset mutant survived).
  Done: two saves in one tick, a Sash-maximized window, the repl count around the teardown's reload, failures an answer interrupts (two, an answer, two: nothing said).

Fit (every rice-review class holds; no critical or high):

- [x] R5-F1 (medium, verified with real mouse events): a slider dragged with
  a few pixels of vertical drift: the scrolling card took the drag, the
  number changed on screen, nothing was saved, not even on close. Fixed:
  the card doesn't take drags while a slider is held, and moved values are
  saved too (debounced). Test: a real press-move-release drag drifting
  20 px: saved, the card not scrolled; two mutants.
- [x] R5-F2 = R5-L3 (fixed above).
- [x] R5-F3 (low-medium): Delete removed a profile at once; Save's
  "press again" stayed armed. Fixed: Delete asks too; both questions lapse
  when the name or the pick changes. Tests: panel; mutant.
- [x] R5-F4 (low, verified): duplicate profile names checked with a plain
  object (two `__proto__` both kept). Fixed: no prototype. Test: node;
  mutant.
- [x] R5-F5 (low): "Load with Hyprland" followed XDG_CONFIG_HOME; Omarchy
  loads looknfeel.lua from `$HOME/.config`. Fixed. Test: the service test
  now runs with an XDG_CONFIG_HOME of its own (tracery.json follows it,
  Omarchy's files don't); mutant.
- [x] R5-F6 (low): spring controls shown with the spring off; "Speed" is a
  settle time; "Bounce 15%" overshoots 0.6%. Fixed: shown only with the
  spring, "Settle time", Bounce shown as how far a window swings past its
  place. Tests: node (labels, agreeing with the drawn curve); mutant.
- [x] R5-F7 (low): Try it's words (a maximized window called full screen;
  "maximizes it" for a floating one). Fixed. Tests: service (fullscreen 1,
  a window near the left edge steps right).
- [x] R5-F8 (low): the fixed 3 s takeover: documented trade-off (and the
  held case now waits 15 s more: R5-L5).
- [x] R5-F9 (design): three ways back: documented in CLAUDE.md.
- [x] R5-F claims: hand tuning (R5-L3); the line's error list (only across
  reloads); README references (go-public; the refusal text no longer
  points at it); R1-L4 (now in CLAUDE.md and PLAN E2a); layers and bezier
  (CLAUDE.md says what exists); real input (CLAUDE.md says what's real);
  stale comments fixed.
- [x] R5-F tests: an asynchronous loader in the panel test, as Omarchy's
  (the scroll restore runs against it); a separate XDG_CONFIG_HOME in the
  service test; the floating side's switches (No Gaps, Animations Off) in
  node; Try it on a maximized window and near the left edge; the name
  field's 40 characters and its Esc; the h key; the Animations Off header;
  no button beside someone else's menu row; the held notice after the
  hold ended; the self-comparing check fixed; `tests/sash.test.sh` runs
  Try it with Sash loaded (and `mutate.js --all` runs it).

## Strict review, round 6 (2026-11-26)

Reports: `~/Work/tracery-review/tracery-review6-safety.md`,
`tracery-review6-fit.md`. Reviewed tree: 58f90fb (round 5's survivors
closed, IDs out of code comments). Meant as the confirming round.

Safety (every rice-review class holds; no critical or high):

- [x] R6-M1 (medium, verified offscreen): an uncreatable
  `~/.local/state/tracery` turns "reload needed" into an endless `mkdir`
  loop in the shell (~590 a second), the reload never sent, nothing said.
  Fix: one folder attempt per reload; a failure sends the reload anyway
  (no folder, no look.lua for the line to load) and is said once.
  Fixed: the folder is tried once per reload (`folderTried`); a failure sends the reload anyway and, with the line in place, is said once. Test: service (a file in the folder's place: the reload goes, once); mutant `r6-folder-retry-loop`.
- [x] R6-M2 (medium, verified in nested): with the startup line, a reload
  Hyprland refuses (a syntax error) or one that fails before the line still
  gets Tracery's eval, which empties `hyprctl configerrors`: the case the
  line was adopted for. Fix: after a reload the line didn't load, with the
  line in place, read `configerrors` first (read-only); when it lists
  anything, don't eval: wait for a reload that works, and say so in the
  status. (Fourth round touching the line's reload handling, but the
  detection is right this time: the question is what to do when it
  didn't run.)
  Fixed: `configErrorsCheck` after a reload the line didn't load, with the line in place; errors listed: no eval, state "waiting" and said in the status (corrected in R7-M1: the gate was "didn't load the current look", now "didn't run"). Tests: service (errors listed: nothing sent; gone: applied), nested (a real syntax error in looknfeel.lua stays listed, Tracery waits; fixed: the line loads it again); mutants `r6-refused-reload-evals`, `no-reapply-after-reload` repointed.
- [x] R6-L1 (low, verified): `change()` says "saved" for a write that
  failed (read-only tracery.json), and `icon show` puts the widget back on
  that word; `service.test.sh` pinned "saved". Fix: blocking writes report
  the failure before `setText` returns: answer "not saved".
  Fixed: `change()` clears `saveError` before the blocking write and answers "not saved" when it failed. Test: service (read-only tracery.json: not saved, and `icon show` puts nothing back); mutant `r6-failed-save-said-saved`.
- [x] R6-L2 (low, read): a failed look.lua write is only logged; with the
  line, an older look loads at every reload. Fix: said once (shared with
  R6-M1's notice).
  Fixed: `lookFileFailed` (a failed write or folder), said once with the line in place. Test: service (a read-only state folder with the line: said once); mutant `r6-look-file-unsaid`.
- [x] R6-L3 (low, verified): `line add` still breaks a looknfeel.lua whose
  top-level `return` is indented. Fix: refuse it too.
  Fixed: the last statement is read back to where its brackets open, indented or not (not a value on the line after `return`, nor a trailing long comment: R8-L4, accepted). Test: node (three indented returns refused; three files added to still compile with luac5.5); mutant `r6-indented-return-added`.
- [x] R6-S claims: "names a live Quickshell" (any `quickshell`/`qs`);
  "the runtime folder is new at each login" (usually); the shadow re-style
  missing from what still evals with the line; "fully fixed with the
  line" (not for refused reloads, until R6-M2).
  Fixed in CLAUDE.md (a live `quickshell`/`qs`; the runtime folder usually new; the shadow re-style in the list; the refused-reload behaviour) and PLAN.
- [x] R6-S tests: `r5-icon-before-save` still survived on 58f90fb (fixed
  meanwhile in cf1f128); `r6-lastgood-not-emptied` survives (the round 5
  nit fix, no test); the nested "errors stay listed" check uses an error
  that never stops the line; nothing makes a folder or file Tracery writes
  uncreatable or read-only.
  Done: `r6-lastgood-not-emptied` has a behaviour test (a smaller look refused after the reload: Omarchy's look stands in, not the bigger one); the nested syntax-error check; folder and file failures (R6-M1, R6-L2).

Fit (every rice-review class holds; no critical or high):

- [x] R6-F1 (medium on Sash setups, verified in nested): the floating
  border's rule beats other rules' `border_size = 0` (the last rule
  registered wins): Omarchy's PiP windows and Sash's maximized windows get
  the border. Fix: keep-borderless rules after it, by tag (`pip`,
  `sash-maximized`); title-matched windows (Meet PiP, Hermes HUD) aren't
  covered (rule 1: no titles).
  Fixed (`BORDERLESS_TAGS`, a keep rule per tag after the floating border, standing down with it). Tests: node (order, zero, No Gaps, none without the border), nested (a window tagged `pip` under a zero-border rule registered first keeps 0); mutant `r6-borderless-dressed`.
- [x] R6-F2 (low): the 3 s takeover is marginal on a big bar, and a missed
  takeover reloads Hyprland at every graceful shell restart. Fix: when the
  old shell's process is gone (Omarchy's restart waits for it to exit),
  no reload: the next copy applies its look; only a plugin turned off or
  removed in a live shell reloads.
  Fixed: the teardown keeps its shell's pid from the marker and, after the takeover wait (and the held wait), stops without a reload when that process is gone. Test: nested (`qs kill`: the teardown ran, no reload after 4 s, the next shell carries on); mutant `r6-shell-gone-reloads`. (A shell slower than 3 s to exit still reloads.)
- [x] R6-F3 (low, read): "Always sweeping" loops only on windows opened
  after it's applied (Hyprland arms the loop when a window maps). Fix: say
  so (label, Settings.js, CLAUDE.md rule 6).
  Fixed: the label says "windows opened from now on"; Settings.js and rule 6 say what Hyprland does. Test: node; label mutants.
- [x] R6-F4 (low, verified): Space on an app's switch saves and loses the
  focus (the app rows are a Repeater over a JS array, remade on every
  save). Fix: a count-based Repeater.
  Fixed: a count-based Repeater reading `root.s.apps[index]`. Test: panel (Tab to an app's switch, Space: saved, the focus stays, the next Tab goes on); mutant `r6-apps-rows-remade`.
- [x] R6-F5 (low): Delete and Save confirm by "press again", the question
  in a note that can be scrolled away. Fix: Omarchy's `ConfirmDialog`.
  Fixed: one `confirmAction` (replacing `overwriteAsked` and `deleteAsked`), Omarchy's `ConfirmDialog` over the card, its keys routed from the key catcher, Esc cancels. Tests: panel (Esc cancels; its Delete, Cancel and Replace buttons by real clicks; Enter confirms); mutants `r6-esc-closes-over-confirm`, `r5f-delete-unasked` and `r4-overwrite-silent` repointed.
- [x] R6-F6 (low): every plugin reload evals (empties `configerrors`), even
  with the line. Accepted for now: nothing read-only tells a new copy that
  Hyprland still has the current look; see "Weight" below.
  Accepted (see above).
- [x] R6-F7 (low): "Instant (Omarchy)" and "Pop in (Omarchy)" mean "as
  configured". Fix: the labels.
  Fixed: "As configured (instant / pop in)", and Instant as a choice of its own (the panel no longer shows the file's "instant" as Omarchy's); for an app, "Omarchy's pop in". Test: node.
- [x] R6-F8 (low): a user who turned auto-reload off themselves has every
  take-away change held. Accepted (R4-F5's choice; Omarchy's own
  replaced-binary check is a possible later refinement).
  Accepted (see above).
- [x] R6-F9 (low, release): nothing says an update needs a shell restart.
  For go-public / the first update (Legato 1.1's version check).
  Left for go-public (ship-update has the version check).
- [x] R6-F nits: Paste's message when already reading; the failed-import
  notice unescaped; NameField has no caret (accepted); the widget's lookup
  timer never stops; i18n (later); the kept slot's name.
  Fixed: Paste says "Still reading" when it is; the failed-import notice escaped; the widget's lookup stops after about two minutes (mutant `r2-widget-polls` repointed). Accepted: NameField's caret, i18n (later), the kept slot's name (CLAUDE.md "Three ways back").
- [x] R6-F claims: "a shell restart 1-2 s"; the loop's cost; a panel check's
  name; R2-G5 unguarded; PLAN C2/C3/C4 notes stale; 20 finding IDs in
  CLAUDE.md's "How it works".
  Fixed: the takeover comment; the loop's cost; the panel check renamed; R2-G5 guarded (widget test with its own XDG_CONFIG_HOME); PLAN C3/C4 notes; CLAUDE.md's finding IDs taken out; C2 "values still to tune" in the status.
- [x] R6-F tests (5 of the reviewer's 10 mutants survived): the shadow
  check for every window; `plugins[]` object entries; shell.json read from
  XDG_CONFIG_HOME; the hidden icon's height; Try it's hold ignoring the
  spring.
  Done: service (no shadow styled: no check on open; the hold follows the spring), widget (its own XDG_CONFIG_HOME, object entries, height 0); mutants `fit6-*` added. Also seen: the unmodified nested suite failed once under load (a settings save read half-written at the decoration step), passed on the rerun: the fixed sleeps again.
- Weight (for Cody, not fixed here): "is Tracery's look in Hyprland, and is
  it the current one?" is answered in seven places (one record written by
  the chunk and the line would do); profiles, the kept slot and Undo had 8
  findings across rounds, Try it 5 (dropping Undo, deferring clipboard
  sharing, reconsidering Try it would cut the area that keeps failing).

## Strict review, round 7 (2026-11-26, after the scope cut)

Reports: `~/Work/tracery-review/tracery-review7-safety.md`,
`tracery-review7-fit.md`. Reviewed tree: 5e14066 (profiles, Try it and Undo
removed).

Safety (every rice-review class holds; no critical or high; the scope cut
left no code behind):

- [x] R7-M1 (medium, verified in nested): R6-M2's wait was gated on "the
  line didn't load the current look", not "the line didn't run": a change
  that takes something away empties look.lua, the line runs it and notes
  the empty look, and any unrelated listed error (a broken module
  elsewhere) made Tracery wait for good, saying the line didn't run.
  Fix: wait only when there's no fresh note (the line didn't run); a
  fresh note naming another look applies by eval, as before R6-M2.
  Fixed: the wait needs `!fresh`. Tests: service (a fresh note naming another look, an unrelated error listed: applied by eval), nested (an unrelated error kept listed through the take-away checks: they apply); mutant `r7-wait-without-fresh-check`.
- [x] R7-L1 (low, verified in nested): "a syntax error keeps the old
  state" holds for hyprland.lua only; an error in a module (looknfeel.lua)
  gives a new state without Tracery's look, and Tracery waits with it off.
  Decision: keep the wait (the user's own look file is broken too; the
  error stays listed, Hyprland's error bar shows it), and say so truly.
  Kept and written down (CLAUDE.md, the comment). Test: nested (the syntax error: listed, waiting, `applied` none).
- [x] R7-L2 (low, verified): app edits from the panel rebuild each entry
  from the checked list, so unknown keys inside an app entry are dropped,
  though the notes say "kept". Fix: reading the list keeps an entry's
  unknown keys.
  Fixed (readList keeps an entry's unknown keys, never `__proto__`). Test: node; mutants `r7-app-unknown-dropped`, `r7-app-proto-copied`.
- [x] R7-L3 (low): the teardown's `exec 9>` ends the script when the
  runtime folder is gone. Accepted: with the folder gone the status record
  goes with it, and "no record" already means nothing applied, so no fix
  would undo more; a folder deleted mid-session is a hand cleanup.
  Accepted (see above).
- [x] R7-L4 (low): an unreadable (not missing) tracery.json at start-up
  left an earlier session's look.lua for the line. Fix: as a broken file,
  the line's file is emptied.
  Fixed. Test: service (an unreadable file at start-up: look.lua holds no steps); mutant `r7-unreadable-line-file-kept`.
- [x] R7-L5 (low): runtime records shared by two Hyprland sessions of one
  user. Accepted (rare on a laptop; keyed by instance would touch every
  record).
  Accepted (see above).
- [x] R7-S nits: a configerrors answer landing after a newer reload stood
  aside (cosmetic status); the teardown's notice on unrelated errors;
  `lastAppliedEmpty` across reloads with a stale look.lua; the "meanwhile"
  wording after a held "reload needed"; `__proto__` in serialize.
  Accepted (cosmetic or after a notified failure).
  Accepted (see above).
- [x] R7-S claims: "when the line didn't run" (the code said "didn't load
  the current look"); "keeps the old state"; "kept as it is" inside app
  entries; "each stop runs one repl" (a shell restart doesn't); "waiting
  ... and said" (the status only).
  Fixed in CLAUDE.md and the comments.
- [x] R7-S tests: the R6-M2 fixture only modelled "no note"; the nested
  syntax-error check never asked whether the look is still on; mutate.js
  doesn't check a mutant still compiles.
  Done: the fresh-note fixture and the nested look check (R7-M1, R7-L1); `mutate.js` reports a mutant that doesn't parse as BROKEN (qmlformat, node --check).

Fit (every rice-review class holds; no critical or high; the cut left no
dead code, but deleted two tests that weren't about profiles):

- [x] R7-F1 (medium, verified): with Undo and the kept slot gone, a look
  wipes hand-tuned settings (seven fields and gradients have no panel
  control to set them back), and the easiest keys pick "Omarchy": open,
  Tab, Enter in the panel; the widget's first arrow; `nextLook` from
  hand-tuned settings. R2-G3 re-opened by the cut. Fix (no UI, within the
  cut): before a look replaces settings of one's own, the file is copied
  to `~/.local/state/tracery/backups/tracery.json` (the backup that
  looknfeel.lua and the menu file already get), the panel's note names it;
  `nextLook` from settings of one's own starts at Spring, not Omarchy.
  Fixed: `wearLook` copies tracery.json to the backups first when the settings are one's own; the panel's note names it; `Looks.next` starts at Spring from settings of one's own. Tests: service (the copy; a look over a look keeps it), panel (the copy after a look from the panel; the note), node (next); mutants `r7-backup-before-look-skipped`, `r7-next-starts-omarchy`, `f7-looks-warning-gone`. R2-G3 marked re-opened and answered here.
- [x] R7-F2 (low, verified): "once" notices repeat at every plugin reload
  (the memory is per instance; Omarchy remakes every plugin service when
  any plugin folder changes). Fix: kept in Registry.js (one per shell).
  Fixed: `notified` and the settings problem live in Registry.js. Test: service (a broken file at a plugin reload: not notified again); mutant `r7-problem-said-per-copy`.
- [x] R7-F3 (low, verified): each reopen is back on the Tiled tab (the
  place went with Try it). Fix: the tab is kept by the service. (The
  scroll isn't: Motion is at the top now.)
  Fixed (`panelTab` in the service). Test: panel (reopened on the floating tab); mutant `r7-panel-tab-forgotten`.
- [x] R7-F4 (low): the spring rows hide when "Pop in on the spring" uses
  them; the floating "like tiled" glow and dim switches show when the
  tiled feature is off (they do nothing). Fix: their visibility.
  Fixed (`springUsed`; the switches' `visible`). Tests: panel (Pop in on the spring shows the sliders; no dim switch with tiled dim off); mutants `r7-springpop-sliders-hidden`, `r7-floating-dim-switch-noop`.
- [x] R7-F5 (low): the widget and `nextLook` drop "not saved" answers.
  Accepted: the broken file that causes it was notified once already.
  Accepted (see above).
- [x] R7-F6 (low): no translations. Accepted for now (go-public).
  Accepted (see above).
- [x] R7-F nits: stale comments (a shell restart reloads; a doubled
  comment); the widget's --enable text names a way back that can't run
  after a drag-off; the menu row could summon in-process; slider focus is
  a bold label only; `nextLook` reads the disk twice; ButtonGroup rebinds.
  Fixed: the comments and the widget's text. Accepted: the rest.
  Fixed: the comments, the widget's --enable text. Accepted: the rest.
- [x] R7-F claims: rule 9's "a test checks" (the static check went with
  profiles.test.js); "changed back by hand" (partly); R2-G3 still marked
  fixed; `setMenuRow` writes the menu file, `setStartupLine` missing from
  the list; the nested test's time given three ways; the manifest's "(see
  the README)"; the README's "speed".
  Fixed: CLAUDE.md (rule 9 names tests/static.test.js; the backup; setMenuRow and setStartupLine; ~30 s), the manifest, the README.
- [x] R7-F tests: `r4-look-name-trusted` survives (its node test went with
  profiles.test.js); 9 of the reviewer's 12 mutants survived (rich text in
  a Label, the touchpad, the icon at a broken start-up, the looks note,
  the teardown's 200 ms, the open-apps filter, the icon's click, the
  panel's --enable warning, the custom colour); `startupline.test.js`
  leaks three /tmp folders per run; the log grep misses `Error:`; kills
  aren't confirmed (two flakes this round). Fix: a static QML test; a
  wornLook test; tests for all but the touchpad (QtTest sends no pixel
  deltas) and the 200 ms (a timing guard no test can see): both accepted;
  the scratch folder; the grep; `mutate.js --confirm` re-runs the suite
  that killed a mutant.
  Done: tests/static.test.js (native inputs, bare Color., plain text), the wornLook test, PanelModel.openApps (pure, tested), the widget's icon press, the panel's --enable warning, the custom colour, the icon at a broken start-up; scratch folders; the grep (`Error:`, `Invalid write`); `mutate.js --confirm`. Accepted: the touchpad and the 200 ms (above). Mutants `f7-*` added (140 in all).
- Weight (for Cody, as in round 6): "is the look in Hyprland" is still
  answered in several places; the next redesign candidate, not for now.

## Strict review, round 8 (2026-11-26/27, confirming)

Reports: `~/Work/tracery-review/tracery-review8-safety.md`,
`tracery-review8-fit.md`. Reviewed tree: 9d45023 (round 7's fixes).

Safety (every rice-review class holds; no critical, high or medium):

- [x] R8-L1 (low, measured: ~4% of this machine's shell restarts): a shell
  whose old process outlives the 3.2 s check still gets a repl and a
  reload. Fix: the quit itself is recorded (`Qt.application.aboutToQuit`)
  and handed to the teardown, which then doesn't reload.
  Accepted instead: Qt's aboutToQuit doesn't reach the plugins before they're destroyed (tried in a scratch copy: with only the flag, a clean quit still reloaded), so the flag was dropped; CLAUDE.md says ~4% of restarts still reload once.
- [x] R8-L2 (low, rare sequence): a plugin reload while tracery.json is
  broken empties look.lua (the new copy has no last good settings), so
  the next reload takes the look off. Fix, the cheap half: look.lua is
  emptied at a start only when nothing of Tracery's is in Hyprland (the
  status file tells a new session from a new copy). Accepted: a new copy
  without the line still has no last good settings to re-apply after a
  Hyprland reload (keeping them across copies is more state for a rare
  sequence); the notice's words corrected.
  Fixed (the cheap half: `lineFileOmarchysIfNothingApplied` returns unless `nothingInHyprland()`); the notice says "Tracery applies nothing new until it's fixed"; the start-up tests remove the status file (a new session). Test: service (a broken file, a plugin reload while the status says applied: look.lua keeps its step); mutant `r8-line-file-emptied-by-a-copy`.
- [x] R8-L3 (low): "no note" was read as "the config failed" for a block
  changed by hand (`theirs`, perhaps commented out): Tracery waited with
  its look off. Fix: only `ours` waits; `theirs` applies as without the
  line. Accepted: a missing look.lua with an unrelated error listed.
  Fixed (`=== "ours"`). Test: service (the block's code line commented out: theirs; no note, an unrelated error listed: applied by eval); mutant `r8-hand-changed-block-waits`; `r7-wait-without-fresh-check` repointed.
- [x] R8-L4 (low, unusual formatting): `line add` still misses a `return`
  with its value on the next line and a trailing long comment. Accepted
  (Omarchy's template has no return; the backup and `line remove`
  recover; `line text` for such files); the PLAN's R6-L3 claim corrected.
  Accepted (see above); R6-L3's note corrected.
- [x] R8-L5 (low): the block's comment says to remove it from the panel
  (gone after a removal); CLAUDE.md's leftover list names only the menu
  row. Fix: the comment says the lines can be deleted; the list complete.
  Fixed: the block's comment ("without Tracery it does nothing and can be deleted"); CLAUDE.md's leftover list complete. Test: node.
- [x] R8-S nits: N1 (accepted in R7), N2 the backup written after the
  wear (accepted: a failed backup is notified), N3 an emptied file the
  watcher missed (accepted), N4 a long request split over two socket
  buffers (platform note, unverified), N5 the harnesses delete their
  folder before the detached teardown ends (fix: wait for it), N6 the
  held and look-file notices once per shell (accepted).
  N5 fixed (the harnesses wait for `$dir/run` processes to end before deleting the folder); N4 written as a platform note; the rest accepted.
- [x] R8-S tests: the nested quit's shell exits in milliseconds (L1's
  hook test); the plugin-reload check pins silence only (L2's test);
  the no-note fixture builds the inference in (L3's test); surviving
  mutants B (the 1.5 s window sliding), M (two blocks read as ours), N
  (an unanchored pid pattern; the node fixture's token isn't the real
  shape).
  Done: B (one note's events at 0, 1 and 2 s: the third applies), M (two blocks: theirs, add and remove refused), N (the node marker uses the real token shape); L2 and L3 tests; mutants `r8-note-window-slides`, `r8-two-blocks-ours`, `r8-marker-pid-unanchored`. The nested quit's fast shell stays (L1 accepted).

Fit (every rice-review class holds; no critical or high):

- [x] R8-F-M1 (medium, known): without the startup line, Tracery's eval
  after each reload empties `hyprctl configerrors` (Omarchy's agent skill
  and typing_setup read it). Accepted again (Cody's decision: the line
  stays optional; his machine gets it at A8); the panel's line note made
  exact.
  Accepted again; the panel's line note says "Tracery no longer empties Hyprland's list of config errors after one".
- [x] R8-F-M2 (medium, verified): the backup that replaced Undo was
  written after the look, asynchronously (a failed copy left the look
  worn), and has one slot (tune, look, nudge, look loses the tuning); the
  easiest keys pick "Omarchy". Fix: the copy is written first, blocking,
  and a look is refused when it fails. Accepted: one slot (no undo, by
  Cody's decision), the keys (the copy now covers them); the claims
  corrected ("the last settings of one's own").
  Fixed: `ownCopy`, a blocking FileView, written before the look; a failure refuses it ("not saved: your own settings couldn't be copied ... first"); the backups folder is made at start. Tests: service (the backups folder a file: not saved, the settings unchanged); mutants `r8-copy-failure-ignored`, `r7-backup-before-look-skipped` repointed. Claims corrected (CLAUDE.md, the panel's note: "first, the last ones only").
- [x] R8-F-M3 (low-medium, reproduced): an in-place save read in its gap
  (empty) became the new last good settings, so a typo then put Omarchy's
  look on, and the notice said the look was kept; the cause of the
  "broken file" check's flakes under load. Fix: an empty read of a file
  that had text is looked at again 300 ms later before it counts.
  Fixed (`emptyRecheck`, 300 ms, through the blocking `diskCheck`). Tests: service (the broken-file check now writes as an editor in place: truncate, 150 ms, text: the look kept, no eval; a file emptied and left empty: Omarchy's look); mutant `r8-empty-read-taken`.
- [x] R8-F-L1 (low): a sweep on a single colour is invisible but redraws.
  Accepted (the theme's colour is often a gradient; recorded).
  Accepted; CLAUDE.md platform note.
- [x] R8-F-L2 (low): the floating border beats the user's own per-window
  border rules too (last registered wins). Accepted; written down.
  Accepted; CLAUDE.md platform note.
- [x] R8-F-L3 (low, by mutation): untested guards: `changefloatingmode`,
  `look()`'s flush, the sideways swipe on a card that doesn't scroll,
  `XDG_STATE_HOME` always at its default in the harnesses. Fix: tests.
  Done: service (changefloatingmode with Omarchy's shadow back: applied again; XDG_STATE_HOME of its own: `$home/xdg-state`), panel (a sideways swipe on a card that doesn't scroll; a slider moved just before a look: the look's name stays); mutants `r8-float-event-ignored`, `r8-state-home-ignored`, `r8-sideways-to-slider`, `r8-look-without-flush`.
- [x] R8-F-L4 (low): the widget's keyboard cursor doesn't follow the
  mouse; slider keys ignore right-to-left. Accepted.
  Accepted.
- [x] R8-F-L5 (low): leftovers (= R8-L5, fixed there).
  Fixed with R8-L5.
- [x] R8-F nits: the dead "needs 0.57" switch on 0.56, the shadow
  switch's name, flags piling up. Accepted (the last is the recorded
  redesign candidate).
  Accepted.
- [x] R8-F claims: "nothing tuned by hand is lost", "copied first", "last
  good value" after an in-place save, the line note's "errors stay
  listed", the README's "styled separately", design point 7's "speed", a
  comment's "new at each login", the screenshots one commit old.
  Fixed: CLAUDE.md (the copy, one slot, the empty read, design point 7), the panel notes, the README, the comment. The screenshots are retaken at the end.
- [x] R8-F tests: the M3 flake counted as a kill without `--confirm`; the
  widget's putBarWidget grep without a settle.
  Done: the mutation check runs with `--confirm`; the widget's putBarWidget grep after a settle.

## Strict review, round 9 (2026-11-27, confirming round 8)

Reports: `~/Work/tracery-review/tracery-review9-safety.md`,
`tracery-review9-fit.md`. Reviewed tree: 265dc0b.

Both: every rice-review class holds; no critical or high.

- [x] R9-M1 (medium, reproduced; safety): after a failed save, the same
  change again answered "saved" and wrote nothing (Quickshell's FileView
  keeps the failed text and skips the same text; platform.md says so,
  missed here), and `icon show` ran putBarWidget on it. The failed-save
  test hid it (it chmod-ed the wrong folder and the file itself, which
  fires the watcher and resets the view). Fixed: the settings file is
  re-attached after a failed save; every other write (look.lua, the
  backups, the look's copy) goes through `freshPath`. Test: service (the
  folder read-only, the file untouched: the same change fails again, then
  lands once writable; icon show likewise); mutants
  `r9-settings-not-reattached`, `r9-fresh-path-skipped`.
- [x] R9-M2 = R9 fit M1 (medium, reproduced): the look's copy had the same
  skip: pressed again after a failed copy, or after the copy was moved
  back by hand, a look was worn with no copy. Fixed by `freshPath`.
  Tests: service (pressed twice: refused twice; moved back by hand, the
  next look writes the copy again).
- [x] R9-L1 (low): look.lua had the same skip (healed itself). Fixed by
  `freshPath`. Test: service (once writable, `apply` writes the same look).
- [x] R9-L2 (low): one failed apply after a reload isn't retried or said
  (the notice needs three in a row). Accepted (the next reload or change
  retries).
- [x] R9-L3 (low): a bad value plus a plugin reload resets that key (a
  new copy has no last good values). Accepted (as R8-L2's other half;
  notified).
- [x] R9-L4 (low): turning Tracery off while it waits on config errors
  runs a repl that empties them. Accepted (turning off then is rare).
- [x] R9 fit M2 (medium, read): the widget's dropdown and the commands
  never said a look replaces the settings; a refused look from the
  dropdown did nothing, unsaid. Fixed: a line under the dropdown's looks;
  a refused look notified. Tests: widget; mutants
  `r9-widget-looks-note-gone`, `r9-widget-refusal-silent`. (The keys
  landing on "Omarchy" stay accepted: the copy covers them.)
- [x] R9 fit L1 (low, verified in Omarchy's source): `plugins[]` entries
  count only as objects with an id (PluginRegistry `findEntryLocation`);
  Tracery counted plain strings, and two tests and the omarchy-plugin
  skill said so. Fixed in the code, the tests (a plain string still
  warns) and the skill; mutant `r9-plain-string-counted`.
- [x] R9 fit L2 (low, latent): the first look is built before Hyprland's
  leaf list is in; a failed lookup isn't retried. Accepted (only on a
  Hyprland that renames an animation).
- [x] R9 fit L3: screenshots and CLAUDE.md's status out of date. Fixed
  (status; screenshots retaken at the end).
- [x] R9 fit L4 (UI): the Floating tab's scope, the empty "Add an open
  app" box, an app's Remove reading as a label. Accepted (polish).
- [x] R9 claims: "copied first" (now true), "said until a save works",
  `setIcon`'s "only once saved", the Distribution paragraph's evals, a
  comment about watches. Fixed.
- [x] R9 tests: the failed-save test (above), the copy tested once, a copy
  made from a file with a bad value (`r9-copy-of-a-file-with-a-problem`),
  the backup panel path following XDG_STATE_HOME. Accepted: the widget's
  2-minute cap, the dropdown closing first, touchpad pixels, re-watching
  a created file (belt and braces), the nested off-on at 1.2 s (the
  service test covers the takeover).
- **The same areas, three rounds running** (for Cody; the strict-review
  rule says stop patching and redesign): (1) the look's copy of one's own
  settings (R7-F1, R8-F-M2, R9-M2: built to stand in for the Undo that was
  cut; its bugs were the platform's skip and ordering, now fixed
  everywhere by `freshPath`); (2) "is Tracery's look in Hyprland, and who
  loaded it" (R6-M2, R7-M1, R8-L2/L3: decided in about seven places).
  Options: keep as is and deploy; drop the copy (Cody's "no undo");
  fold (2) into one record written by the chunk and the line, then a
  fresh review.

## Redesign: one record of what Hyprland loaded (2026-11-27, Cody's go)

Cody chose (2026-11-27, after round 9): redesign before A8, keep the
look's copy of one's own settings. Then fresh strict-review rounds.

**The rule, in one sentence:** every decision about "is Tracery's look in
Hyprland, who loaded it, and in which load" reads one record that the
chunk writes on every load, by eval or by the startup line, through one
function.

**Before:** two files (`status`, written by every chunk: "applied N...";
`loaded`, written by the line only: "line <sig> <time> <nonce>"), two
parsers (`nothingInHyprland`/`readStatus`, and `configReloaded`'s note
regex), an in-memory flag (`lastAppliedEmpty`) shadowing the status file,
the line's removal clearing the note, and the teardown's own parse of
`status`. Rounds 6-8 each added a rule to the note's reading.

**After:**
- [x] D-R1 One record, `$XDG_RUNTIME_DIR/tracery/state`, replacing
  `status` and `loaded`. Line 1: `<by> <sig> <keys> <load> <time> <ok|error>`
  (by: plugin or line; sig: the look's fingerprint; keys: how many things
  it sets; load: an id of the Lua state, kept by evals in that state and
  new at every config load; time: unix seconds). Line 2: the status text
  ("applied N, stood down: ...", or "error: ..."). Written by the chunk
  on every run, both paths; the line no longer removes or writes a
  separate note.
  Done: Generator.js writes the record (both paths; the line no longer removes or writes a note); node tests read it (the load id kept by an eval in the same Lua state, new per load).
- [x] D-R2 One reader, `hyprlandLook()`: { by, sig, keys, load, time, ok,
  status } or nothing. `nothingInHyprland()` becomes "no record, or keys
  0"; `readStatus()` reads line 2; `lastAppliedEmpty` goes (the record
  says keys 0); the line's removal no longer clears anything.
  Done: `hyprlandLook()`; `nothingInHyprland`, `readStatus` read it; `lastAppliedEmpty`, `loadedFile`, `statusFile` and the note clearing on removal are gone.
- [x] D-R3 After a reload: the line ran in it when the record is by line,
  fresh (5 s), and its load is new (or the same load within 1.5 s: that
  reload's second event). Stand aside when it also loaded the current
  look and ok; when the line is ours and didn't run, the configerrors
  check; otherwise apply. (The same decisions as today, read from one
  record.)
  Done, and simpler than planned (a side note to Cody pointed out the time rules were the part that kept failing): Hyprland posts one configreloaded per reload (ConfigManager postConfigReload, checked; **wrong: see D-R6**, a reload that changes the plugins posts several), so the 5 s freshness and the 1.5 s second-event window are gone. A load the service hasn't seen (it marks the record's load seen at its start and after each apply) means the line ran; a seen one means it didn't (then the configerrors check, with the line ours). No clocks.
- [x] D-R4 The teardown reads the record's keys field (no separate status
  parse); its repl stays (the record can be stale after a reload without
  the line: the repl asks Hyprland itself).
  Done: the teardown reads the record's keys field.
- [x] D-R5 Tests and mutants moved to the record: the service stand-in's
  eval writes it (a load id per stand-in "state", new at each stand-in
  reload), fixtures write it instead of `loaded`/`status`, node tests
  read it; the mutants that named the old files repointed or replaced.
  Done: the service stand-in writes the record with a load id per stand-in Lua state; fixtures use `line_record`; the decision's checks rewritten (no new record: applied; a new load whatever its time: stood aside; a new copy never takes an older record); mutants: 7 repointed, 4 dropped with the timing code, 4 added (157). Not yet: the full mutation check and fresh review rounds (next session).
- [x] D-R6 (2026-11-27, found by the nested suite: "with the line and a
  saved floating workspace, Tracery's shadow style survives the reload"
  failed on every run) D-R3's premise was wrong: one `hyprctl reload` can
  post several `configreloaded` events. A load that changes the set of
  Hyprland plugins loads the config again from inside `postConfigReload`
  (`handlePluginLoads`), before the first load's event, and a plugin can
  ask for another reload later (`HyprlandAPI::reloadConfig`). Measured in
  nested Hyprland: a plain reload posts 1 event; one that loads Omarchy's
  titlebars (a saved floating workspace) posts 4; one that unloads them,
  2. All come after the last load, so the service stood aside at the
  first, found an already-seen load at the next, and evaled (emptying
  `configerrors`, the thing the line is for). Load ids can't tell these
  apart: by the time the service reads the record, several states may
  have come and gone.
  Fix: the record's `load` field becomes `events`, a count of Hyprland's
  `config.reloaded` Lua events seen by states the line ran in (the line
  registers an `hl.on` handler that adds one), carried by every writer
  across loads and evals. Hyprland fires that Lua event just before each
  `configreloaded`, so the service takes one count per event (`seenEvents`
  replaces `seenLoad`): a count ahead means a state with the line saw that
  reload. Taken in full at the service's start; a count below the ones
  taken (the record started again) is counted on from. The `by === "line"`
  condition is gone (an eval in the line's state keeps the count; its
  look is in too). A refused config keeps the line's state, which counts
  the event: nothing sent, the look still in (it was "waiting" before).
  Weight: Generator +~25 lines (the handler, the carried count, the error
  path), Service ~0 (one property replaced, one line added in
  readStatus); the load id (and a UUID version of it, tried first in the
  same session, which fixed a real but different weakness: table
  addresses and `math.random` repeat across fresh states within a second)
  is gone. Tests: node (the count: one per event, carried across loads and
  an eval, none in a state without the line), service (one reload that
  loads the config twice: nothing sent at either event; a new copy; the
  record started again), nested (the floating-workspace check, green 3 of
  3). Mutants: 5 repointed, 3 dropped, 4 added (159); the 10 touched
  run with --confirm, all killed once two tests were fixed: the service
  stand-in's eval now writes the chunk's own fingerprint (it wrote "-",
  so a new copy applied for the wrong reason and a missing start count
  went unseen), and a line record that says error is tested (never was).
- [x] D-R7 (2026-11-27) The nested suite's hang (the log entry before
  this) isn't Tracery's: a backtrace of a hung nested Hyprland (at 6b39e8e,
  before the redesign) shows the main thread drawing the red config error
  bar, waiting forever in hyprgraphics 0.5.1's `CAsyncResourceGatherer::
  await` (a lost wakeup; fixed upstream in hyprgraphics 0.7.0, commit
  259e9a0). `tests/nested.sh` now runs the nested Hyprland with
  `debug.suppress_errors` (errors still listed, the bar not drawn);
  CLAUDE.md platform facts. Six nested runs since: no hang.
- Not changed: the loop guard (`reloadPending`/`reloadedForApply`), the
  refused-look stand-in (`lastGoodCode`/`failedCodes`/`lastGoodLook`), the
  shadow record (a different question each).

## Strict review, round 10 (2026-11-27, after the redesign)

Reports: `~/Work/tracery-review/tracery-review10-safety.md`,
`tracery-review10-fit.md` (snapshot 892b299). **No critical or high in
either.** Both traced the event count against Hyprland's sequence and
found it sound; the safety reviewer ran 400 hostile app classes through to
a real Lua parse (all safe) and a nested burst (5 events, 0 evals).

- [x] R10-S-M1 (medium, rare; verified in the harness) Everything in
  `$XDG_RUNTIME_DIR/tracery/` is per user, not per Hyprland: a second
  Hyprland of the same user on the same config (a nested one tried from a
  terminal, a second login) runs the line on the desktop shell's marker,
  overwrites the record and pushes the count ahead; a 0-key record from it
  makes turning Tracery off skip its undo (rule 3), silently; two sessions
  take each other's marker for a takeover. Fix: one folder per Hyprland
  instance, `$XDG_RUNTIME_DIR/tracery/<HYPRLAND_INSTANCE_SIGNATURE>/`
  (Hyprland sets it in its own environment, so the chunk and the line read
  it too; the menu row's guard as well).
  Fixed: the service's `runDir`, the chunk, the line and the menu row's
  guard all use `tracery/<signature>` (the shared folder only when there's
  no signature). Tests: node (the line reads only its own instance's
  marker; the record goes to its folder), nested (the marker in the
  instance folder); mutants r10-line-ignores-instance,
  r10-service-ignores-instance (nested).
- [x] R10-S-L1 (low) `exec 9>"$1/lock"` ends the teardown at once when the
  runtime folder is gone (a special built-in's redirection in POSIX sh):
  no undo, no notice. Fix: a failed lock isn't fatal.
  Fixed: the lock line in a brace group with `command exec` (not fatal,
  stderr kept), and no folder at all reads as unknown, so Hyprland is
  asked (no record in an existing folder still means nothing applied).
  Test: service (the folder removed under it: one repl, one reload);
  mutants r10-teardown-lock-fatal, r10-teardown-folder-gone-trusted.
- [x] R10-S-L3 (low, status only) A count already taken (a plugin reload
  between a load and its event) with any error listed reads "waiting" for
  that reload while the line's look is in. Accept: the look is right, the
  next reload sets the status straight, and taking counts at start is what
  keeps a new copy from standing aside wrongly.
  Accepted (as above).
- [x] R10-S-T1 (test gap) The teardown's "no record: no repl" case has no
  test (its mutant survives 151 of 151). Add one.
  Test: service (no record in its folder: no repl); mutant
  r10-teardown-no-record-repls.
- [x] R10-F1 (low, plausible) "Dim unfocused windows" dims Omarchy's
  picture-in-picture windows (the Calm look turns dim on). Fix: a `no_dim`
  rule for the `pip` tag while dim is on, as the border keeps it borderless.
  Fixed: `rule:dim-keep-pip` with the dim step. Tests: node (the rule with
  dim, none without), nested (a pip-tagged window's `no_dim` is true);
  mutant r10-pip-dims. The nested key counts went up by one.
- [x] R10-F2 (low, reproduced) One Enter in the widget's dropdown runs the
  action twice (Omarchy's catcher sends `returnRequested` then
  `activateRequested`): two notices for a refused look. Fix: only
  `onActivateRequested`, as Omarchy's panels.
  Fixed. Tests: widget (`keyEnter` sends what the catcher sends for Enter;
  a refused look by keyboard is said once); mutant r10-enter-twice.
- [x] R10-F3 (low) The held-reload notice says saving a file finishes it,
  but reloads are held exactly because auto-reload is off. Fix the words.
  Fixed: "saving a file won't do it. It finishes when Omarchy's update
  ends, at your next login, or with hyprctl reload." Test: service;
  mutant r10-held-notice-says-save.
- [x] R10-F4 (low, rare) The record is rewritten in place: a read inside a
  multi-event reload can find it empty and leave the count one ahead for
  good. Fix: write a temporary file and rename it, in all three writers.
  Fixed: `state.tmp` then `os.rename`, in the chunk, the line's counting
  handler and its error path. Test: node (no in-place open of the record;
  three renames in the line's file, one in the eval's); mutant
  r10-record-in-place.
- [x] R10-N (nits) Fix: the panel's `--enable` warning names the way back
  (N1); the panel's Toggles take the popup text colour (N2); the unused
  `menuFile.backupText` goes (N5); the widget's look note says "the last
  ones only", as the panel does (N7). Accept: two wheel speeds (N3), the
  harmless looks-row re-binding (N4), the record's `time` field (kept for
  people reading the file), notification markup (N6: cosmetic, Omarchy's
  renderer is safe), the floating-glow switch that waits for Hyprland 0.57
  (N8: labelled).
  Done as listed (N1, N2, N5, N7); the rest accepted.
- [x] R10-C (claims) "Every question … through `hyprlandLook()`" claims
  more than one place for the decision; the startup line's `pcall` reason
  is wrong for 0.56.2 (its safe `require` stops only looknfeel.lua);
  D-R3's text still states the disproved premise; a nested comment names
  the removed 1.5 s; the panel's line note says errors stay listed though
  another plugin's eval empties them.
  Corrected in CLAUDE.md, Generator.js, the panel's line note, PLAN D1
  and D-R3, the nested comment and two node test names.
- [x] R10-T (tests) No test walks the widget's keyboard to the icon switch;
  no test checks the status text after a stand-aside (both mutants
  survive). Add both.
  Tests: widget (the arrows reach the icon switch and stop there; Enter
  hides the icon), service (after a stand-aside the status is the line's);
  mutants r10-widget-cursor-short, r10-stand-aside-no-status.
- Weight of round 10's fixes: code +63 / -23 lines (Generator +39/-12,
  mostly comments and the temporary-file writes; Service +13/-6; Panel,
  BarWidget, MenuRow a few each); state: one read-only property
  (`instance`), no new flags; one window rule (the PiP no-dim). Mutants:
  11 added, 1 repointed (170).
- Full mutation check (`--all --confirm`, two halves, on 892b299 while
  the round ran): 152 of 159 killed. One mutant no longer parsed
  (r6-borderless-dressed: a line starting with `[` joins the line before
  in this no-semicolon code; now `;[]`, killed). Six survived, every one
  a test that had stopped reaching its line, none a code fault:
  - r4-return-multiline: no test had a block comment after the return,
    which hides it from the scan back from the end (test added);
  - r5-surrogate-class: the surrogate test went with the profile names in
    the scope cut (test added for app classes);
  - r7-app-proto-copied: the test's `__proto__` was a JS object literal,
    which sets the prototype and is never written by JSON.stringify (raw
    JSON now);
  - r8-look-without-flush: the slider and the look were two IPC calls,
    over 250 ms apart on a busy machine, so the save landed first anyway
    (one call now);
  - two equivalent, dropped (168): r6-apps-rows-remade (on Qt 6.12 a
    Repeater handed an equal list keeps its rows, and a changed count
    rebuilds them with either model) and fit-savefail-no-rollback (round
    9's re-attach reloads the file after a failed save, which restores
    memory in the same turn; the explicit rollback stays for a reload
    that fails).
- Final full mutation check on 3da2462 (`--all --confirm`): 166 of 168
  killed and 2 marked flaky, each "killed" first by an unrelated service
  check that then passed; run again, both killed by their own checks
  (the panel's look name, the widget's plain-string warning). **All 168
  killed.** The flaky check's cause: the service test made a file
  readable (chmod) before writing broken text into it, so the watcher
  could read the valid settings for a moment; the broken text is now
  swapped in whole.

## Release review (round 11, 2026-12-02, go-public stage 3)

Reports: `~/Work/tracery-review/tracery-review11-correctness.md` (a fresh
correctness reviewer on 892b299..87fe635, snapshot 87fe635) and
`tracery-marketplace-prediction.md` (the marketplace bot's checks and its
human reviewer's habits, from ~150 of their threads). Tracery's own code in
`src/` passed every failure class of the correctness bar; the bot should
pass with no capabilities. Cody chose to fix all of the below before the
release (2026-12-02).

- [x] R11-H1 (high, verified in the journal) `media/make/rig.sh stop` sent
  SIGTERM to the real desktop's shell: it picked the nested shell by
  Wayland display, and a nested Hyprland always takes `wayland-1`, the
  desktop's name too (eight relaunches during the media shoot). Fixed: stop
  picks only processes whose HOME is the rig's scratch HOME (`rig.sh pids`
  lists them, ending nothing). Test: `tests/rig.test.js` (stand-in
  processes with both environments); mutant r11-rig-stop-by-display. The
  go-public skill's media rule taught the bug: fixed there (dotfiles
  d4b7e05). Kumiko's rig has the same lines: a prompt for its session went
  to Cody (not fixed from here, his choice).
- [x] R11-L2 (low) The media scripts called two helpers from the
  maintainer's own tools. Fixed: `caption.sh` and `place-window.sh` ship in
  `media/make/`; the README lists the media's tools.
- [x] R11-P1 (marketplace, likely Low; the same Low blocked another
  listing) `~/.local/state/tracery/` and its backups (copies of
  looknfeel.lua, the menu file, tracery.json) were 0755/0644. Fixed: made
  0700 at start, before anything is written in it, and again if an earlier
  version left them open (one `sh` under `timeout`, with a deadline). Tests:
  service (0700 at start; an open folder made private at a restart);
  mutant r11-state-folder-open.
- [x] R11-P2 (marketplace, possible Low/Medium; verified) "Load with
  Hyprland" never checked that looknfeel.lua still loaded, and the return
  check missed `local M = {}; return M`. Fixed: the check refuses the word
  `return` anywhere in the last statement; and a line just added is taken
  out again when the next reload it didn't run in lists an error naming
  looknfeel.lua (only while the file is exactly as Tracery wrote it).
  Tests: node (one-line returns, a long comment hiding one), service (taken
  out and said; a file changed by hand left alone; no blame after the line
  ran), nested (a `return` hidden by a "--" in a string: Hyprland's real
  error, the file put back, the look applied again); mutants
  r11-return-only-at-start, r11-no-rollback, r11-rollback-over-hand-edit,
  r11-line-ran-not-cleared.
- [x] R11-P3 (marketplace, possible Low; verified) Add and Remove answered
  before the write landed, and the backup could land after the edit.
  Fixed: both FileViews block; the backup is written first and no change
  is made without it; a failed save is the answer, not a notification
  after. (The menu row's mkdir went: FileView makes missing folders.)
  Tests: service (a backup that can't be made: line and menu refused,
  files untouched; a looknfeel.lua that can't be saved: "not changed" at
  once); mutants r11-line-backup-failure-ignored,
  r11-menu-backup-failure-ignored, r11-line-save-failure-unreported,
  r11-backup-gate-skipped.
- [x] R11-P4 (marketplace, possible Low/Medium: four Mediums in two days
  for argv exposure) App classes reached `hyprctl eval`'s argument,
  readable by every account in /proc (a web app's class holds its site).
  Fixed: the chunk is written to `apply.lua` in the instance's runtime
  folder and Hyprland loads it (`return dofile(...)`, `Generator.evalFile`).
  The 1023-byte padding and the 120 KB refusal went with it (the request
  is ~100 bytes). Tests: node (the request is only the dofile, short, no
  routing name, and Hyprland's stand-in runs the file), service (the
  stand-in reads the file; a class never in the argument), nested (every
  apply goes through the real Hyprland's dofile); mutant r11-look-in-argv
  (r1-no-padding dropped with its code).
- [x] R11-P5 (marketplace, possible Low) README claims: "never writes
  shell.json" (`icon show` asks Omarchy to), "every timer runs once" (the
  icon's service lookup repeats at start), jq "only for development" (used
  at runtime; Omarchy ships it). Fixed in the README.
- [x] R11-P6 (marketplace, unscored lifecycle) The three mkdir processes and
  the config-errors check finished only on "exited", which Quickshell
  never sends for a process that can't start. Fixed: one folder step and
  the check each settle once, by exit or by a deadline. Tests: service
  (`timeout` made unstartable: the check applies after its deadline; a
  change needing a backup waits for the folder step, then goes ahead;
  the hyprctl watchdog test moved to the same trick, its 200 KB argument
  gone with P4; a reload asked for while the folder step is still running
  waits for it, then goes: a test with a `timeout` stand-in that slows only
  that step by 3 s, since a folder that can't be made now fails at once, at
  start, and no longer reached that path); mutants
  r11-errors-watchdog-missing, r11-state-folder-watchdog-missing,
  r6-folder-retry-loop repointed (it survived until the slow-step test).
- [x] R11-P11 (marketplace, unlikely Low; verified) A top-level `__proto__`
  key in tracery.json was dropped on save (README: unknown keys are kept).
  Fixed: `setOwn` keeps it as a plain key, in app entries too (never a
  prototype). Tests: node; mutant r11-proto-top-dropped, r7 mutants
  repointed.
- [x] R11-L1 (low) With tiled dimming on and floating's own off, the panel
  said "floating windows never dim", but that rule goes by workspace: a
  dialog over a tiled workspace dims. Cody: reword, keep the behaviour.
  The panel and the README's known limits say so.
- [x] R11-T1/T2 (tests) Space in the widget's dropdown was untested (a
  mutant survived all 30 widget checks; a panel flake counted it killed);
  the node fixtures' signatures had no underscores. Tests: widget (Space
  wears a look), startupline (real-shaped signatures); mutants
  r11-space-dead, r11-sig-no-underscore. The flaky panel check
  (panel.test.sh, a fixed 0.3 s) now waits up to 5 s; under a load of 12
  (other sessions) the service test's teardown-notice check (a fixed 1.2 s)
  flaked too, and now waits up to 8 s; the rig test waited for its
  stand-ins to exec by a name that never shows (a forked child is
  "node-MainThread", not "node") and now waits for each one's own name.
- [x] R11-N (nits) The stale `tracery/state` comment fixed; CLAUDE.md's
  status contradiction fixed (05a3036). Accepted: the version in two
  places (the tests compare them), the shadow record written in place (a
  torn read costs one eval), per-instance folders accumulating on tmpfs,
  the shell-exited check skipped when the runtime folder is deleted.
- Accepted from the prediction (unlikely): reads of files that could be a
  FIFO (a same-user process planting one at the user's own config path),
  predictable temporary names (the reviewer accepted Kumiko's identical
  pattern under the runtime folder), the detached teardown's per-call
  timeouts without one overall deadline (each hyprctl is under
  `timeout 3`; bounded at ~35 s), Omarchy wallpapers in the media (Transom's
  passed).
- Also with Cody: the README's "Why one more" (no plugin named); other
  plugins' names out of the public files (88c5a07); `preview.png` (the
  hero) for the marketplace card.
- r6-indented-return-added retired: the return check now finds the word
  anywhere in the last statement, so indentation no longer matters to it
  (R6-L3's test stays; r11-return-only-at-start covers the check).

## Marketplace review (#16663, HANCORE-linux, round 1 on 7a433b8, 2026-12-03)

Both Medium (they block the listing). Fixed 2026-12-03 with Cody's go; no
code for old startup lines (Cody: "this is our 1.0 and we aren't in the
marketplace"): a block from 1.0.0 reads as changed by hand. Not yet
released or answered on the issue (Cody holds both until his other fixes).

- [x] M1 A failed owner-only setup still marked the state folder ready, so
  backups and look.lua could be written into a folder that wasn't
  private, and the startup line trusted whatever look.lua was there.
  Fixed: the state folder (backups only now) is checked (a real folder,
  owned by the user, 0700, backups/ too) and nothing is written there
  when the check fails: no backup, no change that needs one, said in the
  answer. look.lua moved to the per-instance runtime folder (below), so
  the line only ever runs a file in a checked, private folder. Tests:
  service (a linked state folder refuses line add; a check that couldn't
  start fails closed, the look's own-settings copy refused too), node
  (the line reads the runtime folder's look.lua, never the state
  folder's, nor another instance's). Mutants r11b-state-not-verified,
  r11b-backup-not-private-allowed, r11b-owncopy-not-private-allowed,
  r11b-line-reads-state, r11-state-folder-open repointed.
- [x] M2 Without XDG_RUNTIME_DIR the runtime folder fell back to
  ~/.cache/tracery, whatever its permissions, and Hyprland ran apply.lua
  from it. Fixed: no fallback; at start one `sh` checks XDG_RUNTIME_DIR,
  its tracery folder and the instance's folder (each a real folder, owned
  by the user, 0700) before the marker; applies wait for the check, and
  when it fails nothing is handed to Hyprland, said once. Tests: service
  (an apply waits for a slow check; a 0755 XDG_RUNTIME_DIR or a linked
  tracery folder: nothing applied, look.lua untouched; a check that can't
  start settles by its deadline; no XDG_RUNTIME_DIR: nothing applied,
  said, nothing in ~/.cache), nested (applies through the checked folder).
  Mutants r11b-rundir-fallback, r11b-rundir-not-verified,
  r11b-rundir-base-not-verified, r11b-apply-before-check,
  r11b-apply-not-private, r11b-look-not-private,
  r11b-rundir-watchdog-missing.
- The reload that waited for the look file's folder (R6-M1) is gone: every
  reload follows an apply, and applies wait for the runtime folder's
  check. r6-folder-retry-loop and r11-backup-gate-skipped (equivalent once
  the gate failed closed) retired; r8-state-home-ignored repointed.

## Sealed test desktops (2026-12-03, from the cross-project rig audit)

Prompt: `~/Work/!scratch/testfixes/tracery.md` (superseding
`~/Work/icon-race-audit/prompts/tracery.md`; Tracery's plugin code had no
icon-race issue: it loads no theme icons). Done on branch
`seal-test-desktops` with Cody's go to incorporate it into the next release.

- [x] S1 (high) `tests/nested.sh` ran the nested Hyprland on a standard
  throwaway bus: it auto-started the portals, gvfs, dconf, the a11y bus,
  with the real desktop's display and signature; the Hyprland portal
  crashed on every teardown (9 of Cody's 41 crash notifications, from the
  media shoot of 2026-12-02). Fixed: `tests/nested-bus.conf` (no service
  folders), no inherited signature or DISPLAY, `HYPRLAND_NO_SD_VARS=1`;
  start refuses without a private bus and writes it into the env file
  (with the real one, for `check`). `nested.sh check` prints broken seals.
- [x] S2 (medium) Everything started from outside the nested desktop (the
  suites' Quickshells, `panel.shot.sh`, the media rig's `nrun`) was on the
  real bus: the env file now carries the private bus; their Quickshells
  lose DISPLAY and the gtk3 platform theme. Checked in the nested suite and
  panel.shot.sh (refuses to shoot unsealed).
- [x] S3 (medium) The offscreen harnesses (service, panel, widget) ran on
  the real bus: each starts a private `dbus-daemon` (tests/sealed.sh,
  stopped by PID), no WAYLAND_DISPLAY/DISPLAY/platform theme, `qs ipc
  --any-display`; each asserts its seals (the service test's
  no-runtime-folder shell too). Mutants r12-nested-env-no-bus (nested
  only), r12-offscreen-real-bus.
- [x] S4 (low-medium) Omarchy's shell inside the media rig ran
  `pkill -f wl-paste ...` (its clipboard plugin), which killed Cody's real
  clipboard watchers at every rig start. Fixed: `media/make/pkill.sh`
  first on the rig shell's PATH as pkill and killall, scratch HOME only,
  logged. Test: rig.test.js (stand-ins with a pattern and name only the
  test has, so even a mutant can't reach a real process); mutant
  r12-rig-pkill-any-home. Verified live: the real watchers kept their PIDs
  across a rig start, and the rig's log shows them skipped.
- [x] S5 `docs/research/glowshot.sh` (unsealed, in no suite) refuses to
  run; kept as a record.
- [x] Found on the way: `panel.shot.sh`'s runtime folder came from
  TMPDIR, on disk since 2026-11-28, so the socket path was too long and
  the shots were empty: now made under `$XDG_RUNTIME_DIR`.
- Proof (skill's isolation-check.sh, 2026-12-03): `tests/run`,
  `tests/nested.test.sh`, `tests/panel.shot.sh` and a media-rig
  start/shot/stop all clean (no change to the real session, no services,
  no crash dumps); the real session checked after (portals active, the doc
  mount, the a11y bus answering, no Hyprland-portal crash).

## Findings to decide with Cody

None open. (Decided 2026-11-26: the startup line stays optional for
everyone, since any eval empties `hyprctl configerrors`; the README says
it's worth adding if you or your tools check that list.)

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
- 2026-11-25: Strict review round 1 (two fresh reviewers on phase A) while
  phase B's engine, C1 (panel), C2 (looks) and C7 (menu row) were built on
  main. Round 1's findings fixed with tests (above). Two screenshot-harness
  mistakes made Quickshell abort twice at 14:48-14:49 (four coredump
  entries, scratch HOME; not Cody's shell). Cody's own shell restarted at
  about 14:04, not by anything this session ran. Next: the mutation check
  on the fixes, then round 2 over everything; A8 with Cody.
- 2026-11-25/26 (overnight, Cody's order: review rounds until one has no
  critical or high and the reviewer is comfortable stopping): rounds 2-5
  run and fixed; C3 (Try it), C4 (profiles), C5 (commands) built and
  front-loaded before round 3. Rounds 4 and 5 had no critical or high.
  Mutation checks: 81, 91, 113, 127 of the same counts killed after rounds
  2-4; the check after round 5 (142 mutants, `tests/sash.test.sh` added to
  `--all`) was running at the handoff. Round 6 (a confirming round) waits
  for Cody's go. Decided with Cody: the startup line stays optional, added
  on his machine at A8.
- 2026-11-26 (evening): round 5's four mutation survivors closed (two
  tests, one cancelled-drag test, one redundant guard dropped); finding IDs
  taken out of the shipped code's comments (72; they stay here and in
  commit messages). Cody's go for round 6, meant as the confirming round.
  Rerun of the four: two still survived (a count that could never match;
  a race test that only failed under load); both tests fixed, all four
  killed. Two new classes in the strict-review checklist.
- 2026-11-26 (evening): round 6 (the confirming round): no critical or
  high in either report; mediums R6-M1, R6-M2, R6-F1 and the lows fixed
  with tests and mutants, two lows and one release item recorded. Weight:
  code +~130 net lines; state: one Panel field (`confirmAction`) for two
  removed, one Process (`configErrorsCheck`), a per-request flag
  (`folderTried`). A small fresh review of the post-round-6 diff before
  A8 (Cody's call), with the full mutation check (157 mutants, `--all`).
- 2026-11-26 (night): Cody stopped the post-round-6 diff review and the
  full mutation check and scoped Tracery down: saved profiles (and the
  kept slot, the clipboard, NameField.qml, the confirm dialog), "Try it"
  and Undo are gone (he didn't know profiles and Try it had been built;
  "even undo can go: if someone changes borders from X to Y and doesn't
  like it, they can go back to X"). Code: Service.qml 1542 -> ~1240 lines,
  Panel.qml 1020 -> ~775, Looks.js 344 -> 124, Settings.js 536 -> 425,
  NameField.qml and tests/sash.test.sh deleted; 34 mutants dropped with
  the code (123 left). All suites green. Looks stay (C2), with a note that
  a look replaces the settings below it. Next: Cody's call on a review of
  the smaller tree, then A8.
- 2026-11-26 (night): round 7 on the smaller tree (5e14066): no critical
  or high. Its mediums (R7-M1, a wrong gate in R6-M2's fix; R7-F1, looks
  wiping hand-tuned settings after the cut) and most lows fixed with
  tests and mutants (140). One nested run was killed by Claude Code for
  low memory (other sessions' mutation runs); its nested Hyprland hung and
  was stopped by PID; Cody freed memory and the suites passed. Next:
  round 8 (confirming) and the full mutation check.
- 2026-11-27 (night): round 8 (confirming): no critical or high; the
  safety review found no medium. Fixed: the in-place-save race behind the
  recurring "broken file" flake (R8-F-M3), the look's copy written first
  and blocking (R8-F-M2), and the lows; 151 mutants. Qt's aboutToQuit
  tried for R8-L1 and found not to arrive before plugins are destroyed.
  Next: round 9 (confirming the round 8 fixes) with the full mutation
  check.
- 2026-11-27: round 9 (confirming round 8): no critical or high; two
  mediums from one platform cause (a FileView skipping a retried write)
  fixed everywhere with `freshPath`, and the widget's honesty about looks;
  157 mutants. Two areas have now drawn findings three rounds running:
  brought to Cody before any redesign.
- 2026-11-27: the redesign (Cody's go; "do what you think is best and
  gets us past strict-review"): one record of each load, read in one
  place, and no clocks in the after-reload decision. Node (129), service
  (147), panel (62) and widget (27) green. **The nested suite hung**: the
  nested Hyprland's main thread sat in futex_wait for 7+ minutes at the
  step after the looknfeel.lua syntax error is fixed (`h reload`, then
  `wait_for 5 by_line`; the test's `hyprctl repl` blocked connecting).
  Not yet known whether the redesign causes it or it's the nested-Hyprland
  hang seen once before (after the memory squeeze). FIRST next session:
  rerun the nested suite on this commit and on 6b39e8e (before the
  redesign) and find the cause; a Hyprland main-loop hang must never come
  from Tracery. Then the full mutation check (--all --confirm, split in
  two), fresh strict-review rounds, A8 with Cody.
- 2026-11-27 (night): the hang settled: three runs at each commit, the
  hang came once at 6b39e8e (before the redesign), and its backtrace is
  Hyprland's own (hyprgraphics 0.5.1 losing a wakeup while drawing the
  config error bar; fixed upstream in 0.7.0): D-R7, the nested config
  no longer draws the bar. The same runs showed one real redesign bug,
  failing on every run at 4623c39: a reload that loads or unloads a
  Hyprland plugin posts several configreloaded events, all after its last
  load, so a load id can't match them: D-R6, a count of Hyprland's
  config.reloaded Lua events instead. Offscreen suites and 3 nested runs
  green. Next: the full mutation check, then round 10 (prompts focus on
  the record and the count).
- 2026-11-27 (morning): round 10 (fresh safety and fit reviewers on
  892b299): no critical or high in either; one medium (R10-S-M1, a folder
  per Hyprland instance) and the lows fixed with tests and mutants
  (8ea7176, 170 mutants, the 12 touched killed with --all --confirm).
  The full mutation check on 892b299 ran alongside.
- 2026-12-02: Cody ended the review rounds (round 10 clean, all 168
  mutants killed on b111609). A8 done with him: Tracery installed on his
  machine in place of the playground, the startup line and the menu row
  in place, captured in his dotfiles. Next: a while of real use (the
  shipped looks' values still to tune with him, C2), E3's cost check,
  then go-public (LICENSE, README, the author address).
- 2026-12-02: Cody asked whether the icon used the branding: it didn't
  (a stock Nerd Font glyph, U+F05D8). Now `TraceryMark.qml` draws the
  Framed mark in QML, like the sister plugins' marks (Legend's
  LegendIcon, Legato's LegatoMark...): one colour on the bar (the second
  pair of panes at 45%, as framed/icon.svg), and in the panel's and the
  dropdown's headers its lines in the text colour, its glass in the
  theme's accent. The Omarchy menu row keeps a glyph (rows take only a
  glyph). Rendered offscreen at 16-64 px and checked by eye.
- 2026-12-02 (go-public, stages 1-2): Cody chose 1.0.0, MIT, and to shoot
  the looks as they are (tune later). The code moved to `src/` (root 11
  entries). The README's media was shot in `media/make/`'s hidden Omarchy
  desktop (hackerman): the hero (floating halos beside the panel on its
  Floating tab), three GIFs (motion captured slowed 16x, played back at
  real speed by gif.py) and a four-theme grid; the README written and every
  claim checked. 1.0.0 and LICENSE in 87fe635. Next: stage 3 (a correctness
  review of 892b299..87fe635 and a marketplace-reviewer prediction; the
  first attempt was stopped before writing reports), then the privacy
  scan, Cody's go to make it public, the release, the social preview (the
  floating halos alone, Cody's pick) and the marketplace.
