# CLAUDE.md: Tracery

For an agent (or the maintainer, months later) picking this up with no memory
of how it was built. Read this first. Then read `docs/PLAN.md` (what's still
open, decisions not to reopen, findings accepted on purpose; the full
development record is that file at v1.0.1, `git show v1.0.1:docs/PLAN.md`,
then at v1.0.5 and v1.1.0), `README.md` (what users see), `branding/BRANDING.md` (the name,
logo and palette) and `docs/research/` (the prototype and the glow findings).
The reasons below matter as much as the rules.

This file becomes public with the repo: no personal details, nothing about
Cody's work setup.

## Status (2026-12-17)

1.1.0 released 2026-12-16 (wobbly windows, motion blur, Omarchy 4.6.1 /
Hyprland 0.57.2, every file through a bounded read and every write through
a helper), after strict review 13 and marketplace
prediction 7 (PLAN at v1.1.0) and a full mutation run (every mutant
killed). Its marketplace verification (#18687) found one Medium; 1.1.1
answers it, with every save bound to the file it read, nothing deleted
after an exchange and tracery.json's saves batched (PLAN, "Open").
Before it:
Public since 2026-12-02 (1.0.0); 1.0.1 (2026-12-03) carries the
marketplace review's fixes and sealed tests; 1.0.2 (2026-12-04) its
second round and three pre-reviews' worth more, 1.0.3 (2026-12-04) its
third round, 1.0.4 and 1.0.5 (2026-12-05) its fourth and fifth (PLAN,
"Open"), listed on the marketplace 2026-12-05 (#16663, verified at
c1a96e2). Omarchy 4.6.1 / Hyprland 0.57.2 arrived 2026-12-14 (PLAN, "Open":
the fixes for it, and the wobbly-windows spike). On 2026-12-15, for the
marketplace's December rules, every file goes through a bounded read and
every write through a helper (rule 12; PLAN, "Every file through a
bounded read"). Built and tested, and
installed on the maintainer's machine: phase A (its last step, A8, the first deploy, with Cody on
2026-12-02), phase B's engine (border, glow
colours, dim, floating overrides, shadow style, per-app rules, missing
options), C1 (the panel), C2 (shipped looks; their values still to tune
with Cody), C3 (the spring editor), C5 (the commands), C6 (the optional top-bar
widget), C7 (the opt-in menu row and its marker), D (the optional startup
line). Strict review rounds 1 to 9 ran and their findings are fixed or
recorded as accepted (PLAN at v1.0.1, "Strict review, round N"; the accepted ones also in today's PLAN); rounds 4 to 6
found no critical or high issue, and so did rounds 7, 8 and 9. After
round 6, saved profiles (C4), "Try it" (C3) and Undo were taken out with
Cody (2026-11-26); a look worn over settings of one's own copies them to
the backups first. After round 9, the after-reload decision was
redesigned with Cody (2026-11-27): one record of each load, read in one
place, no clocks (PLAN at v1.0.1, "Redesign"; its premise of one reload event per
reload was wrong, fixed by counting Hyprland's own reload events, D-R6).
Round 10 reviewed it: no critical or high, its findings fixed (a folder
per Hyprland instance among them). Since then: floating windows can dim
on their own (B5b), the mark drawn in QML (TraceryMark), the code moved to
`src/`, and the E3 cost check. Going public as 1.0.0 (2026-12-02, the
go-public skill): LICENSE (MIT), the README and its media (`media/`, shot
in `media/make/`'s hidden Omarchy desktop) done; the release review (round
11: a correctness review and a prediction of the marketplace's review)
found the media rig ending the desktop's shell and a handful of
marketplace-style issues, all fixed (PLAN at v1.0.1, "Release review"): the look now
reaches Hyprland as a file, never as an argument; then the privacy scan
and the marketplace.
On the maintainer's machine Tracery replaced its prototype, the no-plugin
"Motion playground" (`docs/research/playground/`), at A8 (2026-12-02),
with the startup line and the menu row in place.

## What Tracery is

An Omarchy shell plugin that brings out the window animation and decoration
settings Hyprland already has. Omarchy exposes only a few of them (gaps,
corners, window opacity, animations on or off). Tracery adds:

- **Motion:** a spring with a chosen settle time and bounce for window
  moves and resizes (or Omarchy's own curve), and Hyprland's styles for
  workspace switches and for windows opening and closing (slide,
  slide-fade, fade, pop-in, grow...), on Omarchy's curves or the spring.
  Wobbly windows (Hyprland 0.57): presets or a settle time, bounce and
  bend of one's own, tiled and floating windows apart; motion blur. No curve editor
  beyond that, and no layer animations (yet).
- **Decoration:** the border, the inner glow on the focused window, a
  coloured shadow or halo, and dimming of unfocused windows, in theme
  colours.
- **Tiled and floating styled apart**, per-app rules and presets
  ("looks").

It changes how windows *look and move*, nothing else: no input, gestures,
layouts, keybindings, gaps, performance or render options. Window behaviour
(maximize, snapping, zones) is Sash's; the taskbar is Transom's.

## Design: why another one (the README's "why this exists")

Written with Cody on 2026-11-24, after reading every marketplace plugin in
this space, code and all (the notes on each are kept outside the repo: the
public files describe what others did without naming them, and name them
only to credit what Tracery borrowed). Keep it true; the README's "Why one
more" is built from it.

1. **Tight scope: windows' animation and decoration only.** Motion (a
   spring for moves, styles for workspace switches and open/close; layers
   are a possible later addition) and decoration (border, glow,
   shadow/halo, dim). No input, layout
   or performance settings: one plugin exposes all ~350 options, including
   one that froze a test machine.
2. **Tiled and floating styled apart,** using Omarchy's floating-workspace
   tag (`omarchy-floating-workspace`): for example a glow on tiled windows
   and a border on floating ones (turning the glow off on floating windows
   alone uses Hyprland 0.57's per-window `no_glow`). Nobody else
   offers it.
3. **Built on top of Omarchy, never over it.** Only the settings the user
   changed are written. Omarchy's toggles win: Appearance > Animations Off
   and No Gaps make Tracery stand down (applied at runtime, its settings
   land after the toggles, so it checks them itself; the optional startup
   line loads them before the toggles). Colours are theme palette names,
   resolved when Hyprland loads, so they follow theme changes. Shadows are
   never switched on everywhere (Omarchy keeps them to floating
   workspaces). Tracery never reloads Hyprland past Omarchy's update guard.
4. **Loading the Sash way.** The plugin's service applies the settings to
   the running Hyprland and applies them again after every config reload;
   disabling or removing the plugin undoes them. An optional line makes
   Hyprland load them itself on every reload once the shell is up.
5. **Safe by construction.** Only choices from fixed lists, clamped numbers
   and colours reach the generated Lua, never raw text. Validate, write,
   apply, read Hyprland's errors, roll back on failure. Anything that
   animates forever is labelled as a battery cost and off by default.
6. **Native only: no compiled compositor plugin.** Nothing to rebuild when
   Hyprland updates, nothing that can take the session down. (Two plugins
   in this space compile one on the user's machine.)
7. **Omarchy-native UI:** a panel in Omarchy's own kit, with presets, a
   settle-time and bounce spring editor, Tiled/Floating tabs and per-app
   rules; IPC
   commands for keybindings (cycle looks); an optional bar widget.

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
- **On Cody's laptop:** working copy `~/Work/omarchy-tracery`; installed
  since 2026-12-02 (phase A8) from the repo by `omarchy plugin add`,
  enabled through its top-bar icon (right), with the startup line in
  `looknfeel.lua`, the Appearance > Tracery menu row, and Super+Alt+T
  for the panel (`o.bind` with `{ panel = ... }` in his bindings.lua). His `tracery.json`, `looknfeel.lua`, the menu file and
  `shell.json` are tracked in his dotfiles, and `plugins.yaml` lists the
  repo (dotfiles d6f6b08; follow that repo's CLAUDE.md for any change).
  To deploy a new version: push, then `omarchy plugin update
  io.github.cwilliams5.tracery`, then `omarchy restart shell`: until the
  restart the shell keeps running the QML it compiled before (Quickshell
  0.3.2 keeps no way to clear it; omarchy-plugin skill, platform.md), so
  the files are new and the panel isn't (2026-12-02: the floating dim
  switch didn't show until the restart). The playground is gone from his
  machine.
- **Origin:** a review of six cosmetic plugins (2026-11-24) found nothing
  worth installing; the effects Cody liked turned out to be native Hyprland
  settings. The prototype proved them in the Omarchy menu the same day, and
  a deep review of a studio-style plugin supplied design ideas (credited
  below) and mistakes to avoid (`docs/research/`).

## Identity

- Name: Tracery. Repo: `cwilliams5/omarchy-tracery` (public since 2026-12-02).
- Ids:
  - plugin id `io.github.cwilliams5.tracery`
  - settings file `~/.config/omarchy/tracery.json` (hand-editable, so
    dotfile managers can track it; outside the plugin folder)
  - IPC target `tracery` (`omarchy-shell tracery <fn>`)
  - log prefix `tracery:`
  - Hyprland side: Lua global `tracery`; the optional startup line loads a
    generated file, `look.lua` in the runtime folder
- Version: 1.1.1 (2026-12-17: the marketplace verification's fixes,
  saves batched; 1.1.0, 2026-12-16: wobbly windows, motion blur, Omarchy
  4.6, every file through a bounded read; 1.0.0, 2026-12-02, the first public
  release; 1.0.1, 2026-12-03; 1.0.2 and 1.0.3, 2026-12-04; 1.0.4 and
  1.0.5, 2026-12-05; 0.1.0 during development).
- Branding: `branding/` (`python3 branding/build.py` regenerates it). See
  BRANDING.md for words to avoid in later renames.

## Layout

```
manifest.json        the plugin: kinds service, panel and bar-widget,
                     entry points in src/
src/Service.qml      the service: reads tracery.json, applies the look,
                     re-applies after reloads, undoes it, the menu row and
                     its marker; IPC `tracery`
src/TraceryRead.qml  bounded reads through bin/tracery-read, one run at a
                     time, in order (rule 12)
src/TraceryWrite.qml writes through bin/tracery-write (swap, put), one run at
                     a time, in order, the text on stdin
src/Runner.qml       one-shot commands (notify-send, putBarWidget), one at a
                     time, each under a deadline (Transom's)
bin/tracery-read     the only way a file reaches the shell: regular files,
                     a size limit, non-blocking, NULs counted, md5 on ask
bin/tracery-write    swap (the user's files: compare-and-swap by mv
                     --exchange) and put (Tracery's own: a private folder,
                     checked at every write)
src/Panel.qml        the panel (opened by `omarchy-shell tracery open`)
src/BarWidget.qml    the optional top-bar icon: looks, the panel, hide
src/TraceryMark.qml  the mark (branding/framed) drawn in QML, in theme colours:
                     the bar icon and the panel's and dropdown's headers
src/Registry.js      the service, for a widget on a bar that can't look it up
src/StartupLine.js   the optional line in looknfeel.lua: add/remove (pure)
src/PanelModel.js    the panel's choices, labels and drawn spring (pure)
src/Settings.js      tracery.json: schema, reading (problems, notes, last
                     good values), saving one change (pure; node-tested)
src/Generator.js     settings -> the one Lua chunk for `hyprctl eval` (pure)
src/Looks.js         the shipped looks, wear and next (pure)
src/MenuRow.js       the Omarchy menu row: add/remove byte for byte (pure)
tests/run            every test that needs no Hyprland (node, the helpers,
                     offscreen QML)
tests/read.test.sh   bin/tracery-read and bin/tracery-write on a scratch folder
tests/queues.test.sh TraceryRead, TraceryWrite and Runner alone, offscreen,
                     stand-in helpers: deadlines, backstops, late exits
tests/*.test.js      node tests (the Lua runs in lua5.5 against tests/lua/):
                     settings, generator, decoration, wobble, motionblur, looks, panelmodel,
                     menurow, startupline, static (rules 9 and 12 over the QML),
                     rig (media/make/rig.sh ends only its own processes)
tests/lua/           a stand-in for Hyprland's `hl` API (its options list is
                     generated from Hyprland's source), and its runner
tests/service.test.sh  the real service offscreen, a stand-in hyprctl
tests/panel.test.sh  the real panel and service offscreen
tests/widget.test.sh the real top-bar widget and service offscreen
tests/nested.sh      a private nested Hyprland with Omarchy's look, sealed
                     (nested-bus.conf; `check` prints broken seals)
tests/nested.test.sh the real service against it, end to end
tests/sealed.sh      the offscreen harnesses' private bus and seal checks
                     (from the omarchy-plugin skill's rig/)
tests/panel.shot.sh  screenshots of the panel, drawn in the nested Hyprland
tests/mutate.js      the mutation check (tests/mutations.json)
README.md, CLAUDE.md, icon.svg (the app tile), preview.png (the
                     marketplace card: a copy of media/hero.png)
media/               the README's images; media/make/ the hidden Omarchy
                     desktop that shoots them (rig.sh, shoot.sh, gif.py,
                     compose.sh and their two helpers; vptr/, a virtual
                     pointer for drags, built outside the repo and only
                     ever pointed at the hidden desktop). rig.sh finds its
                     processes by their scratch HOME, never by Wayland
                     display: a nested Hyprland takes wayland-1, the
                     desktop's name too (stopping by display once ended the
                     real desktop's shell on every stop); each process's
                     environment read whole, then matched (under pipefail
                     `| grep -q` skipped matching ones); pkill.sh is the
                     rig shell's pkill and killall (scratch HOME only)
branding/            logo kit: picked mark in framed/, alternatives/
docs/PLAN.md         what's open, decisions not to reopen, accepted findings
docs/research/       the prototype (playground/), the glow
                     and titlebar findings, the nested screenshot script,
                     wobble/ (the wobble and motion-blur trials: measure.sh in
                     a nested Hyprland, try.sh on the running session)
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
    it's disabled (`when: "[ -e \"$XDG_RUNTIME_DIR/tracery/$HYPRLAND_INSTANCE_SIGNATURE/running\" ]"`,
    or similar). Omarchy re-evaluates every `when:` each time the menu
    opens, so after Tracery is disabled or removed the row disappears, and
    comes back on re-enable. Never write the menu file on start, stop or
    reload: only on the button.
  - **What can be left behind:** Omarchy gives plugins no uninstall hook,
    so removing Tracery without pressing "Remove" first leaves: one hidden
    row in the user's menu file (harmless, invisible), the startup line's
    block in `looknfeel.lua` if it was added (inert without Tracery's
    marker; its comment says it can be deleted), `~/.local/state/tracery/`
    (the backups) and `$XDG_RUNTIME_DIR/tracery/` (the record of the last
    load; turned off, Tracery removes its marker, apply.lua and look.lua)
    until the next login. The README is to say so (go-public). If the
    shell crashes and Tracery is removed before it restarts, the marker
    and the look files can survive until the next reboot (the row shows
    but does nothing; the line loads nothing without a live shell).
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
   window titles. (In another plugin a carriage return in a rule name ended
   a Lua comment and ran the rest. Kumiko rule 6, Transom rule 18.)
2. **Never write the user's Hyprland config or `shell.json`.** The startup
   line is the user's to add (or an explicit, marked, idempotent install
   action that removes byte-identically, as Sash's `install.sh`). Plugins
   that edited `hyprland.lua` left lines that outlived an uninstall. One
   exception, decided with Cody (2026-12-04, the marketplace review's
   round 4): Tracery's own block exactly as an earlier release wrote it,
   which loads without this version's checks, is replaced at start by
   this version's, byte for byte, after a verified backup, and said.
3. **Disabling or removing Tracery restores Omarchy's look.** Nothing keeps
   applying after the plugin is gone. (Another plugin's springs kept
   running after `omarchy plugin remove`.) One exception, on purpose: while
   Omarchy's reload guard holds reloads (an update in progress, or one that
   replaced Hyprland's binary), the undo waits for Hyprland's next reload
   rather than reload a compositor Omarchy is keeping still.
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
   `glowangle` (`style = "loop"`) redraws the edges of every window opened
   after it's applied, every frame, while they're open (Hyprland starts the
   loop when a window maps, `Window.cpp` `onMap`, so windows already open
   only sweep once on focus). Offer it labelled as a battery cost, off by
   default; the default sweep is `once`. (Measured 2026-12-02 in a nested
   Hyprland: every shipped look costs Hyprland nothing while idle; the
   loop costs about 4% of a core nonstop: the E3 cost check.)
7. **Check an option exists before using it,** and skip a missing one with
   one notification (Sash rule 2). Omarchy 4.6 moved to Hyprland 0.57; the
   next will rename things too.
8. **Out of scope means not exposed.** No render, debug or performance
   options (`new_render_scheduling` froze a machine), no input or gestures.
9. **QML:** `import qs.Commons as Commons`, never a bare `Color.` (Qt 6.12's
   `Color` type turns it black); any app name or class shown as
   `Text.PlainText`; UI motion through Omarchy's `Style.duration()`; no
   native text input (`TextField`, `TextInput`, `TextEdit`, `TextArea`:
   Qt 6.12's reads offered clipboard text by itself, unbounded, and the
   marketplace's reviewers block it; `tests/static.test.js` checks there's
   none, no bare `Color.`, and plain text on every `Text`). Tracery
   has no text field; if one is ever needed, Legato's `SignInField.qml` is
   the pattern.
10. **Event-driven, nothing polling.**
11. **Test in a nested Hyprland, never on the live desktop,** and never open
    a test window on a hidden workspace (it never draws, and Hyprland shows
    a "not responding" dialog).
12. **No file is opened in the shell** (the marketplace's reviewer, December
    2026: a pipe, a device or a huge file read there stalls every bar, and a
    size check before an unbounded read isn't a bound). Every file is read
    by `bin/tracery-read` (a regular file, under its size limit, opened
    non-blocking, under `timeout -k`), and what the shell parses is exactly
    what it printed; every file is written by `bin/tracery-write`, the text
    on stdin and its size and md5s in the environment, never in argv (every
    account reads argv, and a digest of a look made from a few settings
    would confirm a guess at them). Two kinds of file are written where
    they're made instead: the running marker and its lock (one `sh` under
    `flock`, in the folder checked private), and the record, the shadow
    record and their temporary files (by the Lua in Hyprland itself, in the
    same folder). FileViews only watch (`preload: false`), never
    read or write. Every helper runs under `timeout -k`, its output capped
    where it's made (`| head -c` inside the `sh -c`, the deadline around
    the whole pipeline), one run at a time per queue; nothing is run
    detached but the teardown (it has to outlive the service). Controls
    that write a file take a held key's repeats out first (Omarchy's
    Button and Toggle act on each). `tests/static.test.js` checks the
    shapes.

## How it works, in one screen

- **`tracery.json`** (`~/.config/omarchy/`) holds only what the user set;
  every key is optional and a missing one is Omarchy's look. It's read
  through `bin/tracery-read` (rule 12), at most 256 KB, at start and
  whenever its watch fires; a read past its 3 s deadline is tried once
  more 3 s later before it counts (a busy login; one that still doesn't
  finish is a problem until the next Hyprland reload or the panel's
  opening reads the file again), and a pipe, a device, a
  folder or a file over the limit is a problem like bad JSON (a leading
  byte-order mark is dropped, as an editor's). `Settings.js`
  reads it into a full set of values plus problems (a bad value keeps that
  key's last good value, or its default at start-up, and pauses saving;
  an empty read of a file that had text, an editor saving in place, is
  looked at again 300 ms later before it counts)
  and notes (unknown keys, kept on save, inside app entries too). An
  unreadable file gives nothing new to apply: the look in Hyprland stays
  as it was until Hyprland's next reload (with the startup line, across
  reloads too). At a new session's start (no record) the line's file
  is emptied as well, so it never loads an earlier session's look; a new
  copy of the service (a plugin reload) while Hyprland has the look leaves
  it. Without the line, a plugin reload and then a Hyprland reload while
  the file is broken leave Omarchy's look until it's fixed (a new copy has
  no last good values).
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
  the rest; it's raised at the end). It writes **the record** of the load
  to `$XDG_RUNTIME_DIR/tracery/<instance>/state` (one folder per Hyprland,
  by `HYPRLAND_INSTANCE_SIGNATURE`: a second Hyprland of the same user, a
  nested one tried on the same config or another login, keeps its marker,
  record and lock apart; the service, the chunk and the line each work the
  folder out the same way), by eval and by the startup line
  alike, through a temporary file renamed into place (a read never finds it
  half written): `<by> <sig> <keys> <events> <time> <ok|error>`, then the status
  in words; `events` counts the reload events seen by Lua states the
  startup line ran in (below), carried by every writer across loads and
  evals. The service's every decision about what's in Hyprland reads it
  through `readRecord()` (bounded, 64 KB; one that can't be read is
  unknown, never "nothing in Hyprland"); the teardown, which runs after the service is
  gone, reads its keys field in shell and then asks Hyprland itself. Window rules are exact: an unchanged
  one is left alone, a changed one asks for a reload (Hyprland appends a
  re-made rule's effects). Options are checked with `hl.get_config` and a
  missing one skipped (rule 7).
- **`Service.qml`** sends one hyprctl at a time (latest wins, under
  `timeout -k 1 5`, its answer capped at 64 KB: past it, no answer): the
  chunk on start, on every `configreloaded`, and when
  `tracery.json` settles (250 ms after a change). An empty look is never
  sent when nothing of Tracery's is in Hyprland (the last look applied was
  empty: the record is missing or says 0 keys: the runtime
  folder is usually new at each login; a lingering user session keeps it,
  and what's left then costs one extra eval at most), so with nothing set
  Tracery never evals and
  Hyprland's config errors stay listed. "ok" means applied (it then reads the record, not a
  `repl`, which would empty `hyprctl configerrors`); "reload needed" means
  a reload, and the `configreloaded` that follows applies the smaller look
  (one "reload needed" straight after Tracery's own reload stops instead of
  looping; a reload it didn't cause, or a settings change, gives one more
  try); any other `error:` means Hyprland refused the look: notified once,
  rolled back with a reload, and the last good look stands in until the
  settings change. Every reload goes through Omarchy's reload guard first
  (held, state "waiting", while `misc:disable_autoreload` is on or the
  guard's state file exists). Three unanswered requests in a row, or a
  reload that fails, are notified once. On destruction (plugin off or
  removed, shell restart) it waits 200 ms (an apply in flight), then up to
  3 s for a new copy's marker (a plugin update: the new copy keeps the
  look, no reload, no flash). If the shell itself has exited by then (a
  restart: Omarchy's waits for the old shell to exit before starting the
  next, which may take ten seconds or more to load its plugins; a
  logout), it stops there: no reload, the next copy applies its own look.
  (An old shell still alive at that check, about 4% of the restarts
  measured on one machine, still gets the reload: a moment of Omarchy's
  look and an emptied error list. Qt's `aboutToQuit` doesn't reach the
  plugins before they're destroyed, tried 2026-11-27, so the quit can't be
  told apart from "turned off" any sooner.)
  Otherwise (Tracery turned off or removed in a shell that lives on),
  unless the record
  says nothing is applied, reloads Hyprland only if the `tracery` global
  sets something, and not past the guard; when the guard holds reloads it
  waits 15 s more for a new copy (an update restarting the shell; no
  reload could happen anyway), then says the look stays until the next
  reload, as it does when Hyprland doesn't answer. After its reload it
  reads `hyprctl configerrors` (which leaves the list as it is) and says
  so if the config has errors: a refused reload keeps the old look.
  The teardown touches its runtime folder only as the start did: none at
  all when the folder never passed its check (nothing was applied from
  it); otherwise the folder is checked again first (a real folder, the
  user's own, 0700, no linked lock or marker), and one that fails is
  neither read nor written: Hyprland itself is asked, as when the folder
  is gone. Turned off or removed in a shell that lives on (no new copy
  took over, the shell is still there), it removes look.lua and apply.lua
  (under the lock, checked once more), so nothing Hyprland would run is
  left behind; never after a restart or a logout, where a slow next copy
  (even one that can't read tracery.json) keeps the look through the line.
  The marker is written, and read and removed, only under the lock: no
  lock within 2 s, no marker (and at start that's said).
  A hyprctl that can't start (Quickshell sends no "exited") is caught by an
  8 s watchdog, which also stops one still running and takes its late exit
  for no one's; the runtime folder check, the state folder step, the
  config-errors check and every read and write have deadlines and
  watchdogs of their own (the tests make `timeout` unstartable, or hang
  for one helper's command). The reload request runs under an outer
  `timeout -k 1 10` (its guard asks Hyprland first, through `jq`).
  **The look goes to Hyprland as a file, never as an argument:** written
  by `tracery-write put` to `apply.lua` in the instance's runtime folder,
  in the hyprctl slot, just before `hyprctl eval 'return dofile("...")'`
  (`Generator.evalFile`), since every account can read a process's
  arguments in /proc and app classes (a web app's holds its site) are in
  the look. One hyprctl at a time, so the file isn't rewritten while
  Hyprland reads it. Rule fingerprints are hashes.
  **Files Hyprland runs live only in a folder checked private:**
  `$XDG_RUNTIME_DIR/tracery/<instance>` (apply.lua, look.lua), no other
  place (no `~/.cache` stand-in: without XDG_RUNTIME_DIR, which Hyprland
  needs anyway, nothing is applied and that's said). At start, before the
  marker, one `sh` under `timeout -k` (the marker names the shell: the
  parent of its parent, timeout, read from `/proc/$PPID/stat` once that
  process is known to be timeout) checks that XDG_RUNTIME_DIR, its `tracery`
  folder and the instance's folder are each a real folder (not a link),
  owned by the user, 0700 (the last two made so first; the permission
  bits compared masked, so a setgid bit doesn't fail it; `chmod -h
  00700`, which never follows a link and clears a setgid bit), with no
  linked lock or marker in it; look.lua and apply.lua are written 0600
  (`tracery-write put`: a 0600 temp file renamed over the name, whatever
  the umask; a group-writable look.lua would be refused by the line).
  Applies wait for
  that check; when it fails, nothing is handed to Hyprland, look.lua isn't
  written, and the reason is said once (marketplace review, #16663).
  `tracery-write put` checks the folder again at every write (a real
  folder, the user's own, 0700) and never makes it: one deleted or
  swapped for a link since is answered 3 or 4, and the service checks it
  again (`recheckRunDir`) and makes the apply, or writes look.lua, after.
  Environment folders count only when absolute (the XDG spec ignores
  relative ones); without an absolute HOME nothing under it is touched.
- **Undo is a config reload**, measured 2026-11-25 in nested Hyprland: a
  reload takes 12-19 ms there (a near-empty config: a lower bound) and
  restores Omarchy's values exactly, including each leaf's "inherits from
  its parent" state, which no in-place reset can recreate (`hl.animation`
  always marks a leaf overridden, and Lua can't read animation leaves
  back). Re-applied at the `configreloaded` that follows. Settings changes that
  only add or change values apply in place, so most sliders never reload;
  one that changes a window rule (the floating border's width or colours,
  an app's own style) reloads once it stops, since a re-made rule adds to
  the old one. (Tracery's three curves stay defined after an undo: Lua config
  reloads never remove curves. Inert.)
- **The startup line** (optional): three lines at the end of
  `looknfeel.lua` load look.lua from this Hyprland's runtime folder,
  `$XDG_RUNTIME_DIR/tracery/<HYPRLAND_INSTANCE_SIGNATURE>/look.lua` (all
  of it in `pcall`; the line runs whatever is there, so the file is only
  ever in that checked, private folder; a new Hyprland has a new folder,
  so an earlier session's look can't load),
  which the service writes from the last look Hyprland took (never from a
  refused one). Before loading, the line checks the chain itself (the
  service's checks only guard its own writes): nothing is opened first
  (`os.rename(f, f)`, which leaves a file as it is, only answers whether
  look.lua is there, so a FIFO or a link can't block or redirect it),
  then one `stat` whose command is fixed text, the paths reaching it as
  variables the shell expands, under `timeout 2`; types and permissions
  come from the raw mode (`%f`: `%F` is translated, and on a system in
  another language the line never loaded): three folders with permission
  bits 0700, then a regular file no one else can write, each owned by
  Hyprland's own uid (from `/proc/self/status`). The look file is the same
  chunk, and like the eval it does nothing outside Hyprland: Omarchy 4.6's
  keybindings scan runs the whole config in a plain `lua` after every
  reload (platform facts), so the chunk first checks its process is
  Hyprland (`/proc/self/comm`). It runs in `pcall` (an error at config load
  would stop the rest of looknfeel.lua and be listed: Hyprland 0.56.2's
  own `require` catches a module's error), only while Tracery's running marker
  exists and names a live process called `quickshell` or `qs` (a crash
  leaves the marker; the line checks the pid in `/proc`: only a crashed
  shell's pid taken by another Quickshell would fool it). At login the shell starts after Hyprland, so
  the first load finds no marker and the service applies the look as
  usual; the line takes over from the first reload on. It writes the
  record of its load, and its Lua state counts in the record each of
  Hyprland's `config.reloaded` Lua events (`hl.on`). Hyprland fires that
  event at the end of every config load, just before it posts
  `configreloaded`, so the service takes one count per `configreloaded`:
  a count ahead of the ones it took means a state with the line saw that
  reload (no clocks). One reload can load the config more than once and
  post an event for each, all after the last load: one that loads or
  unloads a Hyprland plugin, as a saved floating workspace does with
  Omarchy's titlebars, posts up to four (measured 2026-11-27); a count
  takes each, where an id per load couldn't. When the count is ahead
  and the record holds the current look, the service sends nothing
  after the reload: no eval
  (config errors stay listed across reloads; a shell start, a plugin
  reload, a settings change, or the shadow styled again after a
  window opens or floats still sends one), no flash of Omarchy's look, and
  Omarchy's toggles load after it. (The service takes every count there
  is at its start, so events from before are never taken for its own; a
  record started again, its folder emptied, is counted on from the next
  apply.) A
  syntax error in hyprland.lua keeps the old Lua state, and the line's
  state, if it was that one, counts the event too: its look is still in,
  so nothing is sent. When the line is in place, exactly as Tracery wrote
  it, but no state with it saw the reload (no count ahead: an error in a
  module, looknfeel.lua among them, gives a new state without the look;
  rarer, a missing look.lua), the service reads `hyprctl
  configerrors` (which leaves the list alone; a read that fails counts as
  unknown, not empty: the look is applied, and a line just added stays to
  be checked at the next reload; each list answers the reload it was asked
  for: one asked for while another is out runs after it, and an answer
  from before a later reload decides nothing): with errors listed it sends
  nothing and waits for a reload that works, saying so in its status (not
  notified: Hyprland's own error bar shows), so the errors stay listed for
  whoever checks, and with a broken looknfeel.lua Tracery's look is off
  with the rest of that file; with none listed, it applies as usual. A
  count ahead with another look in the record means the line ran (the
  emptied file below, or an older one): the look goes in by eval,
  whatever else the list holds. A block changed by hand (perhaps commented out) counts as no
  line. A
  change that takes something away still costs
  one reload with Omarchy's look for a moment: that reload empties
  `look.lua` first (the line would load the old look back), and the
  new look goes in by eval, then into the file. Omarchy's floating set-up
  runs after `looknfeel.lua` when a workspace is saved as floating, and
  sets its own shadow: the line styles it again on Hyprland's
  `config.reloaded` Lua event (`hl.on`). A window that floats or
  opens while Tracery styles the shadow makes the service read the shadow's
  size, power and colours (`getoption`, which leaves the error list alone)
  and compare them with the chunk's record of what it set
  (`shadow` in the same folder, as Hyprland read them back): it
  applies again only when they differ. No record (the
  shadow step stood down or is missing), no check.
- **The panel and the widget** edit `tracery.json` only through the
  service (`setSetting`, `wearLook`, `setIcon`), so every change gets the
  same checks as a hand edit or the command line; the menu file and
  `looknfeel.lua` only through `setMenuRow` and `setStartupLine`. Every
  change is asynchronous (rule 12): what can be refused without the file
  is answered at once (no settings file, a file with a problem, an
  unknown setting or a bad value, an unknown look, Tracery already
  changing that file); otherwise the answer is "saving" ("adding",
  "removing"), and the outcome comes when it's done: the change's own
  callback, the service's `answered(what, answer, from)` signal (the
  panel's message line; never a callback into the panel, which Omarchy
  destroys when it's hidden), and `lastChange` in `status` (with `busy`).
  **tracery.json's saves are a queue** (Transom's), **batched**: a change
  shows in memory, and reaches Hyprland, at once, and is queued (at most
  100); the file is written when the panel closes (the panel says when it
  opens and closes: `panelShown`, `panelHidden`; Omarchy calls `close()`
  on every hide, and its destruction is a backstop), or 2 minutes after
  the last change while it stays open, and for a change from anywhere else
  (the dropdown, a command, a key that cycles looks) 5 s after the last
  one; 50 waiting, `icon show`/`hide` (show puts the widget back only once
  saved) and a save asked for while one runs go at once or right after it
  (Cody, 2026-12-17: every save keeps a version beside the file, and one
  per slider stop was "asking for trouble"; tests shorten the waits with
  `TRACERY_SAVE_QUIET_MS` and `TRACERY_PANEL_SAVE_QUIET_MS`). No change
  is taken before the first read of the file. Memory shows the file as
  read with the waiting changes on top, worked out from the file's own
  text at every read; a read that finds another file than the one shown,
  or the same file changed on disk (by hand, another program: a waiting
  whole apps list or look would undo that edit), drops them and says so.
  A read asked for before a save began and answering after it ended is
  from before it, and isn't taken (`saveGen`). Changes still waiting when
  the service goes (a plugin reload: Omarchy remakes every service when
  any plugin folder changes, closing the panel first, which starts a save
  in the same call) go to the next copy through `Registry.js` as plain
  descriptions, those the save going on had taken first, with the file
  and the text they were made over, taken only within 15 s; with the
  text a save was swapping in (`landing`), so a first read finding
  exactly that text is that save, not another file (the same for a save
  stopped by its deadline). A shell restart, a crash, or Tracery turned
  off loses them (said in the README). A change refused at its save
  after its asker could see it (a command's, a key's, the panel's once
  closed) is notified once a burst, in Tracery's own words; the
  "settings file has a problem" notice is for a file with a problem only. A save takes every change
  waiting, looks too: one save, one kept version. It reads the file afresh
  with its md5, applies each change to what it read, in order (a refused
  one gets its own "not saved"; a missing file starts from {}; one with
  a problem is never written: memory takes what was read; nor one that
  can't go back byte for byte: bytes that aren't UTF-8), refuses a
  text past 256 KB (pretty-printing can grow a compact file past what's
  read back), and swaps it in with `tracery-write swap --private` (0600:
  it lists app classes). **A change goes only into the file the settings
  shown came from** (`settingsFile`: the identity of the read the panel
  shows, `<device>:<inode>`, or `-@<device>:<inode>` of the folder a
  missing file was missing from): a save whose own read finds another file
  (a link re-pointed, the file replaced, made or removed since) drops
  every change waiting and shows that file; the next change is the
  user's. So does the writer's 10 (another file at the name, even with
  the same bytes), which is never retried (the marketplace's reviewer,
  #18670 on Overherd: a change replayed onto a replacement file). A save
  that met another program's in the same file (5, 8) is read again and
  the same changes applied once more (that read, too, must be the file
  shown); 7 (two other saves met it) isn't retried; no atomic exchange
  (4, 9) means no save; a write that didn't land is "couldn't be saved".
  After a save the file shown is the one the writer made (it prints its
  identity), so a copy put there since (the same bytes in another file)
  drops the changes queued behind it.
  Any failure puts memory back to the disk and is said until a save
  works. A look over settings of one's own copies them first (`put`: the
  settings just before the look, the file as read when nothing in the
  save came before it; the last such look in a save fills the one slot),
  and the save waits for the copy; when it can't be made, that look isn't
  worn and the rest of the save goes on. **The
  line and the menu row are one job each** (`readJob` to `jobJudged`, one
  at a time for each file), the same steps for the panel's buttons and
  for Tracery's own update of an earlier release's line: read (with its
  md5 and identity; a press whose read finds another file than the one the
  panel showed, `lineFile` / `menuFile`, does nothing and shows that file:
  the next press is the user's), check it writes back byte for byte (`roundTrips`: its UTF-8 size
  is the file's, no U+FFFD, no \001, no byte-order mark), edit, refuse a
  text past 1 MB, a backup first (`put`; none, no change), for the
  panel's line look.lua first (the look for the line as it will be),
  swap it in (`tracery-write swap`), then read the file again and decide
  from what's there (the exit code only giving the reason; a save that
  landed meanwhile is put back and kept, never lost); not changed, look.lua
  is put back for the line as it is. The panel's buttons wait while their
  file is being read or changed, and show the service's `lineState` and
  `menuState`, kept current by watches and read again when the panel
  opens, at reloads and before each look.lua write. A line just added is checked at the next reload: if
  the line didn't run there and Hyprland lists an error naming
  `looknfeel.lua` while the file is still exactly as Tracery wrote it,
  that's said once (a notification in Tracery's own words, and the
  status: press Remove under "Load with Hyprland", or `line remove`); a
  reload the line ran in, or one with no errors, ends the check. Tracery
  never writes the file back itself (Cody, 2026-12-03: a compare-then-write
  could overwrite a save made in between). `StartupLine.js` refuses a file
  whose last statement contains the word `return` at all (a `return` hidden
  in a string can still slip past: the check after the reload says so).
  **An earlier release's block** (1.0.0's or 1.0.1's, exactly:
  `StartupLine.OLD_BLOCKS`; they load without this version's checks) reads
  as "old", not as changed by hand. It loads whatever its folder holds,
  so Tracery replaces it itself once both folder checks have settled,
  and says so; the rest of the file is untouched (rule 2's one
  exception). A copy of the file first (the state folder's backups, else
  the private runtime folder, cleared at logout), or no change unasked.
  The swap is a compare-and-swap (`bin/tracery-write swap`, for every
  edit of the user's files since 1.1): the
  file is checked (md5, over at most its size limit plus one byte) against what Tracery read, the new text is
  written beside it (its real folder; over stdin; checked by md5; flushed
  with `sync -d`, which an exchange doesn't do), then
  `mv -T --no-copy --exchange` (renameat2 `RENAME_EXCHANGE`) swaps them
  atomically and what came out is compared with what Tracery read; a
  save that landed in between is exchanged back in. **Only into the file
  read:** the read gives the file's identity (tracery-read, before and
  after it reads), the writer resolves every link on the way (the file's
  own and its folders'), and a name that no longer leads to that file (a
  link re-pointed, even to the same bytes, the file replaced, removed or
  turned into a folder, a pipe or a link; read missing and there now; a
  missing file's folder re-pointed) is another file: 10, before the
  exchange or after it (then put back). **From the exchange on nothing is
  ever deleted** (the marketplace's reviewer, #18687, then #18670 on
  Overherd): every version the name no longer holds, the one a clean
  exchange displaced and Tracery's own text put back out, may still be
  written through a descriptor opened while it was in place (an editor
  saving in place), so it's kept beside the file (renamed, the same file,
  in its own folder, so on its own filesystem: the rename can't fail for
  that) as `.<name>.kept-<date>-<time>-<random>`, never pruned: the user
  removes them (the README's `rm` line; Cody, 2026-12-17). The only
  deletions are of the temporary file before any exchange
  (`tests/static.test.js` checks every one). A kept file is then opened
  for writing and closed, no byte written: Hyprland's config watcher
  follows the file, not its path (platform facts), and without that it
  never hears looknfeel.lua changed. The temp file's path
  is printed first (tagged with the run's nonce), and from the exchange
  on it's never removed (renamed to a kept name, or left under its
  temporary name should that rename fail), not by the clean-up either,
  which also runs when `timeout` stops the script; when it's left, the
  script's last line says what it holds (`<nonce> out
  read|new|other <path>`, so the shell never reads it; a run stopped by
  its deadline may not say: "a file Tracery couldn't check"). A missing
  file (the menu file) is made only if it's still missing (`ln -T` of the
  temp file), its folder first when that was missing too and still is (a
  folder made or linked there since: another file, 10), and the name
  must then lead to what was made. A link leading nowhere is read as "not
  a regular file" (4), never as a missing file. The service then decides from the disk
  (the line's state read again, and what the temp file holds), the exit
  code only giving the reason. Without an atomic exchange (an mv before
  coreutils 9.5, a filesystem refusing it), or a file Tracery can't write
  back byte for byte, no change: said (the panel's buttons say to add the
  lines by hand: `line text` prints them). A read-only file is left. (The marketplace review's round 5, and a review after it:
  a first version fell back to a plain rename, swapped without a copy,
  deleted a displaced save whose swap-back failed, checked the swap-back
  on one side only, and let its clean-up delete what the exchange moved
  out when the script was stopped.)
  When it can't be replaced, that's said with the reason (`status`'s
  `startupLine`, the panel), later folder checks try again (three tries a
  copy), and meanwhile look.lua holds no look. **look.lua holds the look
  only for this version's block exactly**: an old block, or one changed
  by hand (an old one with CRLF endings, say), gets a fixed comment (put
  in as soon as a read finds the block changed, not at the next change of
  settings: a reload that loads the current look sends nothing), and
  the look goes in by eval after each reload, as without a line. 1.0.0 kept its
  look.lua in the state folder: the state step removes it, a regular file
  or a link (the link itself, never what it points to).
- **An update isn't live until the shell restarts** (platform facts): the
  service, remade from the code compiled before, gets the new manifest,
  and says "Tracery <version> is installed: restart the shell to finish"
  once (`restartNeeded` in `status`); a panel first opened since is built
  from the new files, and treats a service whose `version` isn't the
  manifest's as none (it says to restart, and changes nothing). The
  helpers in `bin/` are the new ones meanwhile: a later release keeps them
  taking the arguments and environment the release before gave.
- **Notices said once** (and changes not yet saved, above) are
  remembered in `Registry.js` (a `.pragma library`, one per shell), not in
  the service: Omarchy remakes every
  plugin's service whenever any plugin folder changes, and a notice kept
  per copy was said again each time. One that didn't get through (the
  runner dropped it, or notify-send failed) is forgotten again, so it's
  said at its next occasion.
- **Wobbly windows** (`wobble` in tracery.json, its own section, so a
  look leaves it): one `decoration.wobble` for every window (Hyprland has
  one set of numbers), from a preset (`Generator.js` `WOBBLE_PRESETS`;
  `wobbly` close to Hyprland's own default, `jelly` the one tried live) or
  the file's own numbers (`own`): stiffness and damping from the swing
  (one swing's time) and bounce by the move spring's formula, the bend as
  Hyprland's intensity, the detail as its mesh (12/20/32). Hyprland stops
  a mesh point only within 0.25 px, so a wobble lasts several swings:
  about ln(400) time constants (`wobbleLasts`; Jelly about 2 s), which the
  panel's bounce slider shows; swing is capped at 1 s and bounce at 0.8,
  so nothing wobbles past about 5 s (a first version said "settle time"
  for the swing and let one move wobble 14 s). Tiled or floating windows
  kept from it by a `no_wobble` window rule on the window's own state
  (`float = false`/`true`: a window floating on a tiled workspace counts
  as floating), an app by a rule of its own (Hyprland 0.56 refuses an
  unknown effect, and would drop the app's other rule with it): an app
  set to wobble no more, or to never animate (Hyprland moves a `no_anim`
  window in one jump and feeds that jump to the wobble all the same). All
  of it needs 0.57 (the options' own check, the rules' `minVersion`; said
  missing on 0.56) and stands down with Animations Off. **One rule for
  every save** (`Generator.wobbleEdits`, applied in the service's
  `setSettings` to the file as read just before the save): a number set,
  or "own" picked, while a preset is on makes the wobble one's own from
  the preset's numbers, whether the panel's sliders, its "Your own" or
  `omarchy-shell tracery set` did it; with wobble off, a number is just
  saved. The panel saves a slider still waiting before any other change,
  so the two land in order. Measured in a nested Hyprland
  (`docs/research/wobble/measure.sh`; CPU only, a 1920x1080 test desktop
  at scale 1): about 2.4x Hyprland's CPU while windows move (the finest
  mesh 4x), nothing at rest; the GPU's share not measured.
- **Motion blur** (`motion_blur`, its own section too): one
  `decoration.motion_blur` for every window (Hyprland has no per-window
  rule, so no tiled/floating split and no app of its own), its samples
  from the detail (7/16/32; Hyprland's own 7). In Hyprland since 0.56, so
  no version check beyond the option's; stands down with Animations Off.
  Its cost is the GPU's (no measurable CPU, measured nested).
- **Looks:** a shipped look (`Looks.js`) replaces the motion, tiled and
  floating sections and keeps the apps, the wobble, the motion blur and
  everything else; "omarchy"
  empties them (Omarchy's own look). Any change to motion, tiled or
  floating drops the worn look's name, and a name is shown (and cycled
  from) only while the settings match it.
- **No undo, no saved profiles, no "Try it"** (built, then taken out with
  Cody on 2026-11-26: the area kept failing review and its value was
  thin): a setting changed is changed back by hand (most have a control;
  a few, and gradients, only in the file), and the Omarchy look puts
  Omarchy's own back. A look worn over settings of one's own first copies
  the file to
  `~/.local/state/tracery/backups/tracery.json` (one slot, no UI; a look
  over a look doesn't touch it). The copy is written first (the file as
  read for the save), the look waits for it, and when it can't be made
  the look isn't worn. One slot: tune, wear a look,
  nudge it, wear another, and the first tuning is gone (no undo, by
  design). The panel says so; `nextLook` from settings of one's own starts
  at Spring, not at Omarchy's look.
- **Omarchy's timings are written in:** when Tracery sets a workspace or
  open style without the spring, it uses Omarchy 4.6's speeds and curve
  (`Generator.js`: 3.03/3.28/1.19, easeOutQuint), since Lua can't read an
  animation leaf back. A test compares them with Omarchy's installed
  looknfeel.lua, so a retune fails it.
- **Every file is read through `bin/tracery-read` and written through
  `bin/tracery-write`** (rule 12). Limits: tracery.json 256 KB,
  looknfeel.lua and the menu file 1 MB, shell.json 2 MB, Tracery's
  runtime files 64 KB, 4 MB a batch. A read prints `<code>\0<size[ md5]>\0<bytes>\0`
  for each file (0 read, 3 missing, 4 not a regular file, 5 over the
  limit, 6 unreadable, 7 past the batch); a run that fails or runs late
  answers nothing, never "no file". Each NUL becomes \001 before the count
  (bash drops NULs from a substitution: a file over the limit read as
  within it), and the shell never writes back a text with \001 in it, so
  the md5 of what was read is the file's for every file written. Three
  readers (the settings watch, the user's files and saves, the runtime
  folder) and one writer, each one run at a time, in the order asked: a
  read asked for after something happened never finds the file from
  before it, and writes land in the order they were asked for. Every
  write counts only once the helper has checked what it wrote (size and
  md5): a full disk or a quota is a failed write (no change after a
  backup that didn't land, "not changed" rather than "added", no eval of
  an apply.lua that isn't the look, look.lua forgotten and written again
  next time, tracery.json's memory back to the disk). `put` (Tracery's
  own files) writes only into a folder that is, at that moment, a real
  folder of the user's, 0700, and never makes one: 3 gone, 4 not private,
  and the service checks that folder again. Watch-only FileViews (a
  create, an in-place write, a replace and a delete each fire them) say
  when to read; each is pointed at its path afresh whenever a read finds
  the file in another state than the last one (a watch follows a link, and
  one that met a link to a device or a folder at its path stops seeing the
  path at all: measured), and after a change it missed (a replaced
  symlink); the panel's opening reads looknfeel.lua, the menu file and
  shell.json again.
- **The state folder** (`~/.local/state/tracery/`: `backups/`, copies of
  the user's files) is made private (0700) at start and checked: a real
  folder (not a link), owned by the user, 0700, `backups/` too; its
  parent resolved (links followed: a dotfile setup may link it), then
  each folder from it up to the home folder (or `/`, for one outside it)
  the user's own or root's and never writable by every account (sticky
  ones excepted), checked before anything is made in it (a missing parent
  is made, one level, only when its own parent passes) (one `sh` under
  `timeout -k`, its output capped, and a watchdog). Everything after the check (making,
  chmodding, removing 1.0.0's look.lua) happens in the
  resolved folder, which the step prints; the backups are written there
  too (`stateDirResolved`), never through the path as given (the
  reviewer's round 3: a link re-pointed after the check). Group-writable is fine when the group is
  the user's own private group (named after the user, no other members:
  Arch's default, so a umask of 002 works), refused when it's shared.
  (A first version checked every folder up to `/` and refused any group
  write, and its answer said "try again in a moment": on a umask-002
  setup every backup was refused, for good, and the answer never named
  the folder.) A refusal prints the folder and the reason, and the
  answers give it ("Tracery keeps no backups in ...: ~/.local is
  writable by its group (users). Fix that, then try again"). Each backup
  is a `put`, which checks `backups/` again: a folder deleted or swapped
  since is checked again and that backup refused ("try again in a
  moment": there, retrying does help). After a check that failed, each refused write, and
  the panel opening, runs it again, so a folder put right is used without
  restarting Tracery. The backups and a look's copy of one's
  own settings wait for that check, and are never written when it fails:
  no backup, so no change that needs one, and the answer says why
  (marketplace review, #16663: fail closed).
- **`look.lua` has one writer** (`writeLookFile`: every write reads
  looknfeel.lua first, so writes land in the order asked, and the reload
  that takes something away empties it inside the hyprctl slot, going
  only once it's in place; written only once the runtime folder is
  checked private, never otherwise; with the line in place, a look file
  that can't be written is said once); the running
  marker is written and removed under `flock` on the runtime folder's
  lock, since a plugin reload runs the old copy's teardown and the new
  copy's start at once.
- **The shadow check** after a window opens or floats is one `hyprctl
  --batch` of three `getoption`s (not one each), then a bounded read of
  the shadow record. A window that floats while one runs gets one more
  after it, not none.
- **The panel** sits at the right, with nothing dimming the screen, so the
  windows being styled stay in sight, its card opaque (under
  Window Glassy the theme's background is see-through, and Omarchy blurs
  behind its own overlays only); its layer fades with the user's layer
  animation (Omarchy's own overlays opt out through layer rules in
  Omarchy's config; a plugin can't add one without editing the user's
  config or evaluating Lua); messages and the state's reasons wrap under
  the header, which says only a few words; every button is reachable by
  Tab, and
  what Tab reaches scrolls into view. The widget's dropdown takes the
  arrows, Enter and Tab as Omarchy's bar panels do. It opens again on the
  tab it was closed on (kept by the service: Omarchy destroys a hidden
  panel). A look the dropdown can't wear is notified by the service, when
  its save ends (the dropdown may be closed by then), in Tracery's own
  words (the reason can quote tracery.json, and a notification is
  notify-send's argument): the panel and the `look` command give it.
  Notifications and Omarchy's `putBarWidget` go through `Runner.qml`, one
  at a time, each under a deadline.
  Backups of `looknfeel.lua` and the menu file (the file before
  Tracery's last attempt to change it: one slot, written before the
  change, so a change that then fails still replaced it), and of `tracery.json` before a look
  replaces settings of one's own, go to `~/.local/state/tracery/backups/`.
- **Commands** (`omarchy-shell tracery <fn>`): `status`, `apply`, `open`,
  `look <id>`, `nextLook`, `looks`, `set <path> <json>`,
  `icon show|hide|state`, `menu
  add|remove|state`, `line add|remove|state|text` (`text` prints the
  lines, for a looknfeel.lua that can't take them at its end). (`qs ipc` reads the words
  `show` and `hide` as its own, so no command takes them as its name.)
  A command that changes something answers "saving" ("adding",
  "removing") or a refusal Tracery can give at once; `status` holds the
  outcome (`lastChange`, `busy`, and `lineState`, `menuState`); `line
  state` and `menu state` answer from the last read ("checking" before the
  first).

## Platform facts this depends on (re-check after updates)

Checked on Omarchy 4.6.1, Hyprland 0.57.2 (Omarchy's own build: its
patches add `misc.startup_hold_layer`, `misc.startup_hold_timeout` and
`cursor.hide_at_startup`), Quickshell 0.3.2.r7 (a snapshot past 0.3.2) and
Qt 6.12.1, 2026-12-14; first written for Omarchy 4.5.0-3 and Hyprland
0.56.2 (2026-11-24).

- **Curves:** `hl.curve(name, { type = "spring", mass, stiffness, dampening })`
  (stiffness and dampening at least 0.5; 0.57 calls the field `damping`
  and still takes `dampening`, the only name 0.56 knows, so Tracery keeps
  it) or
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
  `quick`; `windows` 3.03 easeOutQuint, `windowsIn` 3.28 popin 87%,
  `windowsOut` 1.19 linear (4.6 cut every duration by a fifth: 4.5 had
  3.79/4.1/1.49), `workspaces` **disabled** (switches are instant),
  `monitorAdded` off. `qconsole.lua` sets `specialWorkspaceIn`/`Out` (the
  drop-down terminal and scratchpad slide; both easeOutQuint in 4.6). The
  user's `looknfeel.lua` loads before `default.hypr.toggles`; the
  `no-animations` toggle sets `animations.enabled = false`. Since 4.6 a
  session that renders on the CPU gets the same look without the toggle
  file (`default/hypr/software-rendering.lua`, when
  `o.software_rendering_defaults()` says so; the user's own looknfeel.lua
  can turn animations back on after it), and Tracery stands down there
  too, only while animations really are off, and says it's Omarchy's
  doing (`software-rendering`), not the Animations Off switch. Tests compare Tracery's copies of these speeds and the
  console's lines with Omarchy's installed files.
- **Decoration options:** `decoration.glow` (`enabled`, `range`,
  `render_power`, `color` and `color_inactive` as gradients),
  `decoration.shadow` (`enabled`, `range`, `render_power`, `sharp`, `color`,
  `color_inactive`, `offset`, `scale`), `decoration.dim_inactive` and
  `dim_strength`, `general.border_size` and `col.active_border`/
  `col.inactive_border` (gradients with an angle). Hyprland 0.57 has a
  per-window `no_glow` rule (#15863; the floating windows' no-glow step,
  checked on a real 0.57 by the nested suite), and adds
  `decoration.wobble.*` (wobbly windows: a spring deformation on every
  move, dragged or animated, never fullscreen, a `no_anim` window's
  instant move included; `no_wobble` a window rule) and blur variants. `border_color` rules became focus-aware; a
  single gradient still sets only the active colour.
- **The glow skips titlebars and the groupbar:** it's drawn around the main
  surface, while the border wraps a titlebar that takes precedence over it,
  and the shadow wraps both (`docs/research/README.md`). Hyprland also
  ignores rounding for the glow (open issue #16883). Since Omarchy 4.6
  every floating window has a titlebar, on any workspace (tag
  `omarchy-titlebar`; none for Chromium-type browsers, `pip`, the webcam
  overlay, Hermes's HUD), so this shows on dialogs and floated windows
  too.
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
  prints before errors), so Tracery applies with `eval` (and reads its own
  status from a file). During an eval, errors are collected, never shown on screen
  (`addError`). Both prepend "return " when that compiles. A config reload
  starts a fresh Lua state (anything applied at runtime is gone), then
  fires the `config.reloaded` Lua event and posts `configreloaded` on the
  event socket (`postConfigReload`). A load that changes the set of
  Hyprland plugins loads the config again from inside `postConfigReload`
  (`handlePluginLoads`), before the first load's event, and a plugin may
  ask for another reload (`HyprlandAPI::reloadConfig`, run later): one
  `hyprctl reload` that loads Omarchy's titlebars posts four events, one
  that unloads them two (measured on 4.5; Omarchy 4.6 loads the titlebars
  on every load, so after a session's first load a reload should post one,
  inferred from the code; the count works either way). A refused config (a syntax error in
  hyprland.lua) keeps the Lua state and its `hl.on` handlers, and still
  fires both.
- **Omarchy's reload guard** (`omarchy-hyprland-reload-guard`, run by a
  pacman hook around `omarchy update` and `omarchy-settings`): `pause` sets
  `misc.disable_autoreload` and `debug.suppress_errors` at runtime and
  leaves a state file in `/run/omarchy/hyprland-reload-guard/<signature>`;
  `resume` reloads and restores them, except when the transaction replaced
  Hyprland's binary: then reloads stay off until the session restarts (the
  old compositor errors on the new config). A `hyprctl reload` from anyone
  else wipes those runtime values. `omarchy update` restarts the shell when
  migrations are pending.
- **A request spanning two socket buffers** may end at a short read
  (`HyprCtl.cpp` stops at any read shorter than its buffer; unverified).
  Tracery's requests are short (a `dofile` of its look file), so it can't
  happen to them.
- **Hyprland 0.56 read a hyprctl request in 1023-byte reads** on a
  blocking socket, so a request of exactly k * 1023 bytes blocked its main
  loop until the client gave up. 0.57 rewrote the socket and it no longer
  blocks. Tracery's request is a `dofile` of about 100 bytes either way.
- **hyprctl's exit code** (`hyprctl/src/main.cpp`): 0 for a whole reply,
  7 when Hyprland's reply starts `error:`, others when the request failed
  (6 a read that failed). Tracery takes an answer only from a run that
  ended so (0 with "ok", 7 with "error: ..."): one that printed and then
  failed or ran out of time is a failed run (the marketplace's reviewer,
  #18065). Its test stand-ins exit 7 on an error reply too.
- **Any `eval` or `repl` empties `hyprctl configerrors`**
  (`ConfigManager::eval` clears `m_errors`; verified in nested Hyprland
  2026-11-25). The red error bar is drawn once at load and stays, but a
  script or agent that runs `hyprctl reload` then `hyprctl configerrors`
  (Omarchy's own agent skill says to) can read a clean list while Tracery,
  Sash's loader or anything else evals after reloads. The startup line
  avoids it for Tracery.
- **Hyprland starts `borderangle`, `shadowangle` and `glowangle` switched
  off** (`AnimationTree.cpp:64-66`), so a glow or border gradient sits
  still unless something enables its angle leaf.
- **Omarchy floating workspaces** tag windows `omarchy-floating-workspace`,
  load the titlebars plugin (`omarchy-hyprland-titlebars`, a hyprbars fork,
  `bar_part_of_window` and `bar_precedence_over_border` both true), and
  turn on shadows for those windows only.
- **Window rules: the one registered last wins** for a property (one
  priority; `desktop/rule/Engine.cpp` appends), and Tracery's come after
  the whole config (by eval, or from `looknfeel.lua` before Sash's). So the
  floating border would beat other rules' `border_size = 0`: right after
  it, Tracery re-asserts 0 for the `pip` tag (Omarchy's picture-in-picture,
  `default/hypr/apps/pip.lua`) and `sash-maximized` (`Generator.js`
  `BORDERLESS_TAGS`; re-check at each Omarchy update). Omarchy's
  title-matched borderless windows (Google Meet's PiP, Hermes's HUD) still
  get the floating border: rule 1 keeps titles out of Tracery's rules. The
  same goes for the user's own per-window border rules. Dimming the same
  way: Hyprland dims every unfocused window without `no_dim`, and a pinned
  PiP video is almost never focused, so while dimming is on Tracery adds
  `no_dim` for the `pip` tag. Tiled and floating windows dim apart by rules
  too: floating-workspace windows that never dim get `no_dim` by Omarchy's
  tag; tiled windows that never dim (floating ones dimming on their own)
  get it by `match = { float = false }`, the window's own state, since a
  rule can't match "not tagged" (so a window floating over a tiled
  workspace dims with the floating ones). Hyprland checks `float` rules
  again whenever a window floats or tiles.
- **A sweep turns the border's or glow's gradient:** on a single colour
  nothing shows, though the angle still animates (the theme's border is
  often two colours; the panel's colour choices are single colours).
- **Drawing text could freeze Hyprland 0.56.2 for good** (hyprgraphics
  0.7.0, which fixes it, came with Omarchy 4.6; the nested config still
  turns the error bar off) (found
  2026-11-27, in the nested tests). Every `renderText` (the red config
  error bar, Hyprland's own notifications) queues the text with
  hyprgraphics 0.5.1's resource gatherer and waits for it; when the
  gatherer finishes before the main thread starts waiting, the wakeup is
  lost and the main thread waits forever (all threads in `futex_wait`; a
  backtrace shows `ErrorOverlay::COverlay::createQueued` →
  `CAsyncResourceGatherer::await`). A busy CPU makes it likelier. Fixed
  upstream in hyprgraphics 0.7.0 (commit 259e9a0, "resource/gatherer: fix
  lost wakeups", 2026-11-23); Arch has 0.5.1. Not Tracery's, but its
  tests show the error bar many times, so the nested config turns it off.
  The same could freeze a desktop showing a config error under load.
- **Quickshell 0.3.2's FileView** reports `saved` after an atomic commit
  that failed (`fileview.cpp` only prints "Atomic commit failed"), and
  `setText` skips a write of the text the view holds: two reasons, besides
  rule 12, that Tracery writes nothing through it. A watch-only view
  (`preload: false`, `watchChanges: true`) never opens its file and fires
  on a create, an in-place write, a replace and a delete; once its path
  was a link to a device or a folder, it fires no more until it's pointed
  at the path again (measured 2026-12-15).
- **An update and the shell's compiled code:** Omarchy's reload of a
  plugin (any change in its folder, `omarchy plugin update` among them)
  calls `Qt.clearComponentCache` only if it exists, and Quickshell 0.3.2
  has none: the service and the widget are remade from the QML compiled
  before. The panel's Loader is active only while it's open
  (`shell.qml`, `panelLoader`), so a panel not opened since the shell
  started is compiled from the new files: new panel, old service.
- **Quickshell's runtime folder:** `XDG_RUNTIME_DIR` as it is, relative or
  not; unset, `/run/user/<uid>` (it says "XDG_RUNTIME_DIR was not set,
  defaulting to ..."), where each instance leaves a folder (`by-id`,
  `by-pid`, logs) until logout.
- **Quickshell's Process** (`process.cpp`, `datastream.cpp`): one that
  fails to start (`FailedToStart`) sends no `exited` (hence the
  watchdogs); `running = false` sends SIGTERM, and a `running = true` while
  the old process lives starts the new run once it has exited, with the
  old run's `exited` first (hence the "stale exits" counters); a
  `StdioCollector` is emptied at each start and gets the whole output
  before `exited`, but keeps the last run's when a start fails. Its
  `text` is the output as UTF-8: bytes that aren't become U+FFFD, a NUL
  stays U+0000, and a byte-order mark is dropped only at the very start
  of the output (a file's own, behind tracery-read's code and size, is
  kept as U+FEFF: tracery.json's is dropped by the service, and
  looknfeel.lua or a menu file that starts with one is left as before).
  Checked 2026-12-15 in an offscreen Quickshell.
- **`mv --exchange`** (coreutils 9.5 and later; Arch has 9.12) swaps two
  paths atomically (renameat2's `RENAME_EXCHANGE`), on filesystems that
  support it (ext4, btrfs, xfs, tmpfs): the compare-and-swap of every
  save of the user's files (`tracery-write swap`); `--no-copy` keeps a
  later mv from doing it by copying, `-T` from moving into a folder. An
  exchange doesn't get the flush a rename over a file gets (hence `sync
  -d` first). No exchange, no save (a plain replace could lose another
  program's save): said, never a fallback.
- **GNU timeout** signals its whole process group at the deadline, so a
  helper's pipeline is stopped with it (and a stopped swap's last line,
  through `head`, can be lost: then "a file Tracery couldn't check").
  `head` writes through stdio, which buffers on a pipe: stopped, it loses
  everything it held, so the writer runs it as `stdbuf -o0 head -c`
  (without, a swap stopped by its deadline lost even its temp file's
  path, and the file it left beside the user's was never said; found by
  the test written for it, 2026-12-15). Bash
  runs its EXIT trap when TERM ends it. A command that can't be run under
  timeout (a script whose interpreter is missing) makes timeout look
  further along the PATH, so the tests make `timeout` itself unstartable
  or hang.
- **The wobble's grab point** (`WindowEffectsController.cpp`,
  `onPositionUpdate`): only a move that comes from the pointer
  (`WINDOW_UPDATE_MOUSE`) gives the mesh a grab point, so a dragged window
  bends from where it's held and the rest pulls along behind; a scripted
  move (a dispatch, an animation) shifts it evenly and only rebounds. The
  media rig drags through `media/make/vptr` for that reason.
- **Hyprland's config watcher** (`ConfigWatcher.cpp`) watches each config
  file itself for `IN_CLOSE_WRITE` (and the `IN_IGNORED` inotify sends
  when the watched file is deleted), its path again after each reload. A
  save that replaces the file by rename is heard only because the old
  file is deleted: one that keeps the old file (Tracery's kept versions)
  must give it a close-after-write, or Hyprland doesn't reload (found by
  the nested suite, 2026-12-15).
- **`stat -c %F` is translated** (`LANGUAGE=de` prints "Verzeichnis"):
  file types come from the raw mode (`%f`).
- **Omarchy 4.6's keybindings scan** (`omarchy-menu-keybindings`) runs
  the whole Hyprland config in a plain `lua` (`lua -E`, under `timeout
  10`) with a stand-in `hl`: `get_config` answers nil, every other call is
  a no-op, `io` and `os` are real and the session's environment is
  inherited. The Omarchy menu runs it 1 s after the shell starts, 250 ms
  after every `configreloaded` and `activelayout`, and when it opens (its
  cache key hashes `hyprctl binds`, which lists Lua binds as `function:
  0x...`, new with each Lua state). The startup line runs there too; the
  look file returns at once unless its process is Hyprland
  (`/proc/self/comm`; the eval needs no guard: it runs only in Hyprland).
  (Before 1.1 it wrote a record saying glow, dim and shadow were missing,
  and the service said so.) Accepted: `Hyprland --verify-config` run by
  hand in the session is a Hyprland too, and rewrites the record once
  (Omarchy never runs it).
- **Omarchy 4.6's `PanelKeyCatcher`** emits `activateRequested(modifiers)`
  (4.5: no argument); a handler that ignores it is fine, a test that emits
  it must pass one.
- **Omarchy 4.6 ships Hyprland 0.57.2** (`hyprland 0.57.2-12.1` from
  Omarchy's own repository, ahead of Arch's).
- **The Omarchy menu** reads `~/.config/omarchy/extensions/omarchy-menu.jsonc`
  (hot-reloads on save). Rows have `when:` (hide on an explicit false) and
  `checked:` (a ✓), both bash expressions run in one batched background
  process each time the menu opens (`plugins/menu/Menu.qml`,
  `openExistingMenu` → `evaluateGuards`), so the open never waits on them
  and the previous answers show until the new ones land. `action:` runs as
  a shell command. A row's parent is its dotted id (`appearance.tracery`
  sits under Appearance).
- **Omarchy 4.6 changed this area only as above** (the speeds, the
  CPU-rendered look, titlebars on every floating window, the scan): no
  glow, spring or motion settings of its own. Open upstream PRs that
  would overlap: themes setting rounding and shadow in `colors.toml`
  (#8210), dimming instead of borders (#15936), and the never-themed glow
  colour (#9737). Treat theme values as the baseline and override only the
  user's explicit choices, so these improve Tracery rather than break it.

## Working on it

- **Tests:** `tests/run` (node, `tests/read.test.sh` for the helpers,
  `tests/queues.test.sh` for the queues, the
  service, panel and widget offscreen, ~15 min,
  nothing near the desktop: see "Sealed tests" below); `tests/nested.test.sh` (the real service
  against a private nested Hyprland with Omarchy's look, ~30 s, a minute
  or more on a busy machine). Run both
  before a commit that touches the service, the panel or the generator.
  `node tests/mutate.js` (and `--all` for the nested-only mutants) after a
  review round: every entry in `tests/mutations.json` must be killed (it
  sets `TRACERY_FAIL_FAST`, so a suite stops at its first failed check,
  and runs the panel's or widget's suite first for their files; a full
  run is most of a day). A full disk is tested for real: the service
  suite ends with a second sealed shell under `ulimit -f 12` (SIGXFSZ
  ignored), so the helpers can't write a file over 12 KiB in full while
  smaller ones go through (the stand-ins inherit the limit: that section
  counts evals from calls.txt). Never edit a suite while it runs (bash
  reads a script as it goes): run a copy.
- **Sealed tests** (omarchy-plugin skill, testing.md, "Sealing a test";
  added 2026-12-03 after test desktops across Cody's projects crashed the
  real session's portals 41 times): every test that starts a Quickshell or
  a nested Hyprland is cut off the real session four ways, and checks it.
  1. A private D-Bus that starts nothing (`tests/nested-bus.conf`: no
     service folders; never widen it). The nested Hyprland runs under
     `dbus-run-session` with it; the offscreen harnesses (service, panel,
     widget) each start a bare `dbus-daemon` with it (`tests/sealed.sh`,
     stopped by its PID). A standard throwaway bus started the portals,
     gvfs and dconf with the real desktop's display; they crashed on
     every teardown.
  2. Its own HOME and the four XDG folders, scratch.
  3. Everything started from outside gets the same: `nested.sh` writes the
     private bus into its env file (refusing to start without one), so the
     suites' Quickshells, `run` and the media rig all use it; the offscreen
     Quickshells get the bus, no `WAYLAND_DISPLAY`/`DISPLAY`, no
     `QT_QPA_PLATFORMTHEME` (Cody's gtk3 theme starts GTK, which finds a
     display), so `qs ipc` calls take `--any-display`. A Quickshell with
     no XDG_RUNTIME_DIR puts its instance folder in the real
     `/run/user/<uid>/quickshell`: the service suite's "no runtime folder"
     shell gets a relative one instead (Tracery ignores a relative value;
     Quickshell takes it as it is, outside the shell's working folder).
  4. Teardown by recorded PID or scratch HOME only. Inside the media rig,
     Omarchy's own shell kills by pattern (its clipboard plugin's `pkill -f
     wl-paste ...` matches the real desktop's watchers), so the rig puts
     `media/make/pkill.sh` first on its PATH as `pkill` and `killall`:
     only processes with the rig's HOME, the rest skipped and logged
     (`$HOME/pkill.log` inside).
  Each suite asserts its seals (`sealed_problems`, `nested.sh check`), and
  mutants r12-nested-env-no-bus and r12-offscreen-real-bus show the checks
  catch a regression. Proof runs go through the skill's
  `isolation-check.sh` (2026-12-03: `tests/run`, the nested suite,
  `panel.shot.sh` and a media-rig start/shot/stop all clean; Cody's
  clipboard watchers kept their PIDs). A test that needs a service starts
  it on the private bus itself. `docs/research/glowshot.sh` is unsealed and
  refuses to run.
- **Starting a nested Hyprland empties the desktop's config-error list**
  (its start is a dispatch on the desktop's Hyprland, and any dispatch
  does): `nested.sh start` refuses while that list has errors, unless
  `NESTED_ALLOW_CLEARING_ERRORS=1`. The panel test builds the panel when
  summoned and destroys it when hidden, as Omarchy's host does.
- **Two runs at once** (a reviewer and a build): give each its own nested
  Hyprland with `TRACERY_NESTED=tracery-nested-<name>`. Each nested
  Hyprland has its own short runtime folder (`$XDG_RUNTIME_DIR/tq-<hash>`),
  so its sockets and Tracery's marker, status and line note are its own;
  the env file points the test's Quickshell there. Two full nested tests
  ran in parallel cleanly (2026-11-25). The nested session runs with
  `GVFS_DISABLE_FUSE=1` (its D-Bus otherwise starts gvfs, which mounts a
  FUSE filesystem in the folder and blocks its removal); `stop` unmounts
  anything left before removing the folder, and `start` ends any Hyprland
  a crashed run left with the same config.
- **Hyprland's option list** for the Lua stand-in, after a Hyprland update:
  regenerate `tests/lua/hyprland_options.lua` with `grep -oP
  'MS<\w+>\(\s*"\K[^"]+' src/config/values/ConfigValues.cpp | tr ':' '.'`
  over the new source (the file's header says how).
- **Panel screenshots:** `tests/panel.shot.sh <dir>` (a real Quickshell on
  the nested Hyprland, top and scrolled). Its runtime folder must be short
  (Unix socket paths stop at 107 characters): it's made under
  `$XDG_RUNTIME_DIR`, since a TMPDIR on disk (`~/.cache/...`) is too long
  and the Quickshell then can't reach Hyprland (an empty shot). `qs ipc`
  must be given the same `WAYLAND_DISPLAY` the instance was started with.
- **Real input in the panel test:** the panel sits in a real offscreen
  `Window` (built when summoned, asynchronously, and destroyed when hidden,
  as Omarchy's host does) and QtTest's `TestCase` helpers (`mouseWheel`,
  `keyClick`, `mouseClick`, a press-move-release drag; `when: false`) send
  wheel, key, click and drag events through Qt's own delivery. A hook that
  calls a handler directly proves nothing about what a user's wheel,
  keyboard or drag reaches (round 2 found the wheel changing sliders,
  round 5 a drag the scrolling card stole). Switches, dropdowns and the
  looks row are still driven by their signals (their delivery is
  Omarchy's own kit).
- **The nested Hyprland** (`tests/nested.sh start|run|eval|window|shot|
  toggle|stop`) is started by the desktop's Hyprland onto a hidden special
  workspace and switches its own window off at once (output WAYLAND-1
  disabled), drawing only to a headless monitor, TEST-A. It runs with
  `debug.suppress_errors` on: config errors are still listed (the tests
  read `hyprctl configerrors`) but the red error bar isn't drawn, since
  drawing its text can freeze Hyprland 0.56.2 (platform facts). HOME and the XDG
  folders are a scratch folder; the current theme's `hyprland.lua` and
  `colors.toml` are copied in. `shot` takes screenshots of TEST-A (grim
  works on it). Don't try `AQ_BACKEND=headless` instead: Hyprland 0.56.2
  aborts ("CBackend::create() failed"), drops a crash report in the real
  `~/.cache/hyprland`, and leaves a coredump entry.
- **Old visual checks:** `docs/research/glowshot.sh` (a nested Hyprland
  with its own window, on the desktop) made the titlebar screenshots. It's
  unsealed and now refuses to run; use `tests/nested.sh`.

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
  validate-reload-rollback, a curve studio
  (https://github.com/AbdulazizAlwabel/omarchy-hyprforge)
- Sash, Kumiko, Latch and Transom (cwilliams5): the loader pattern, safe
  Lua quoting, load-once rules, the optional widget and settings recipes,
  and Kumiko's media rig (`media/make/`: Omarchy's real shell in a nested
  Hyprland)

## Distribution

Decided with Cody, 2026-11-24: **the Omarchy plugin marketplace.** Tracery
is a shell plugin whose service applies its settings to the running
Hyprland and re-applies them after every reload, so `omarchy plugin add
<url> --enable` is the whole install, and disable and remove undo it. An
optional line, documented in the README (as Transom does for Super+M),
makes Hyprland load the settings itself on every reload once the shell is
up, in the right order (before Omarchy's toggles), without the brief gap
after each reload and without emptying `hyprctl configerrors`. (Even
with the line, Tracery still evals at a shell start, a plugin reload, a
settings change and a shadow styled again after a window opens or floats;
turning it off in a running shell runs one repl; a shell restart runs
none, unless the old shell is slow to exit.)
Rejected: a clone-and-`install.sh` project (no marketplace, as Sash), and a
required config line (as Latch and Kumiko): the effects should work from a
plain install. The marketplace's security baseline has no capability for
runtime `hyprctl` use (`security-baseline-policy.mjs`, checked by review
round 1), so expect "passed"; an `install.sh` would add
"installer", which a maintainer accepts.

## Releasing

1. CLAUDE.md current (status, rules, platform facts, Credits).
2. The `go-public` skill: README and media, independent reviews, the privacy
   scan last, then publish and distribute.

## Voice and conventions

Plain, practical, Windows terms where they help, no hype, no emoji.
"Tracery" in sentences; the lowercase wordmark only as a logo. Describe
effects by what the user sees; Hyprland's words (spring, bezier, the names
of animations) only where a setting needs them.
