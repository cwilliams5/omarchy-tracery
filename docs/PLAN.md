# Tracery: plan

What's still open, the decisions not to reopen, and the findings accepted
on purpose (so a reviewer or a later session doesn't report them again).
How Tracery works is in CLAUDE.md. History is in git: the full development
record (phases A to E, strict-review rounds 1 to 11, the redesign, the
release review) is this file at 1.0.1, `git show v1.0.1:docs/PLAN.md`.

## Status (2026-12-03)

1.0.1 is public and released, installed on the maintainer's machine, and
under review on the Omarchy plugin marketplace (#16663). The reviewer's
second round is being fixed (below).

## Open

### Marketplace review, round 2 (#16663, on 018d1b1, 2026-12-03)

The reviewer confirmed round 1's fixes and found two Mediums more in the
same area. Cody chose to keep "Load with Hyprland" and harden it (option
A), and to look for the next findings before resubmitting.

- [x] M3 The startup line ran `look.lua` without checking the folder or the
  file (the service's checks only guard its own writes). Fixed: before
  loading anything, the line checks `$XDG_RUNTIME_DIR`, its `tracery`
  folder, the instance folder and `look.lua` with one `stat` (no `-L`):
  folders, then a regular file, each owned by Hyprland's own uid (from
  `/proc/self/status`), the folders 0700, the file writable by no one
  else; `XDG_RUNTIME_DIR` must be plain path characters (it's in that
  command). The `stat` runs only when `look.lua` exists. Tests: node
  (0755 folders, a group- or other-writable file, a linked folder or
  file, a quote in `XDG_RUNTIME_DIR` that would run a command); mutants
  r14-line-*.
- [x] M4 Folder setup ran `mkdir`/`chmod` before rejecting links, so a
  linked folder had its target chmodded. Fixed: one shell function
  (`privFunction`) for the state folder, its backups and the runtime
  folders refuses a link or anything not a folder owned by the user
  before creating or chmodding anything. Tests: service (a linked state
  or runtime folder: refused, its target's mode untouched); mutant
  r14-priv-follows-links.
- [x] Ahead of the reviewer: notifications carry Tracery's own words only
  (a notification is `notify-send`'s argument, readable by every account;
  the reviewer marked argument exposure Medium on other plugins): no
  Hyprland or hyprctl message, no settings value; the details stay in the
  status. Tests: service (a refused look's message and a bad app class
  never reach a notification); mutants r14-notify-*. Also: the teardown
  under one overall deadline (`timeout 60`), its takeover wait capped at
  30 s; the maps keyed by text (`failedCodes`, the notices) without a
  prototype.
- [x] The suites on acdfccf (offscreen all pass, nested 83/83). The new
  mutants with `--confirm`: [ ] not yet judged (the run was stopped; redo
  with round 3's).
- [x] A fresh pre-review as the marketplace reviewer would (acdfccf):
  `~/Work/tracery-review/tracery-marketplace-prediction-r3.md`. Its findings
  are round 3 below.

### Round 3 (from the pre-review; all agreed with Cody, 2026-12-03)

- [ ] The startup line: no open before the checks (`os.rename(f, f)` as the
  probe), the stat command fixed text with the paths as shell-expanded
  variables, under `timeout 2`, types and permissions from the raw mode (`%f`):
  `stat -c %F` is translated, so on a non-English locale the line never loaded.
- [ ] The widget's refusal notification: Tracery's own words only.
- [ ] No automatic take-back of the startup line (Cody: "notify instead"):
  an error in looknfeel.lua after the line went in is said, and the user
  presses Remove (a compare-then-replace could overwrite a concurrent save).
- [ ] Verified writes: Quickshell's FileView reports `saved` after a failed
  atomic commit; read every write back (backups, the line and menu edits,
  the look's copy, apply.lua before the eval, look.lua, tracery.json).
- [ ] The teardown: nothing when the runtime folder never passed its check;
  the folder validated at its start; a linked `lock` or `running` refused
  (in markProc too).
- [ ] Checked once: a token written at the check and read back before each
  backup or apply, so a folder deleted mid-session (FileView re-creates it
  0755) is checked again.
- [ ] `priv`: permissions checked masked (a setgid parent), the state
  folder's parent owned and not writable by others.
- [ ] The teardown removes look.lua and apply.lua when no new copy takes
  over; absolute XDG_*/HOME values only; `putBarWidget` under a deadline;
  `docs/research/playground/hypr-motion` refuses to run; dev tooling
  (`nested.sh` `mkdir -m 700`, odd repo paths refused).
- [ ] The rig test's flake under load (tests/rig.test.js, first test).
- [ ] 1.0.2: privacy scan, push, release (Cody approves the notes), update
  the issue's maintainer notes (re-runs the bot; it didn't re-run after
  the round-1 edit), the reply drafted for Cody, Cody's machine (update,
  restart the shell, swap the startup line again: 1.0.1's block reads as
  changed by hand).

### Later

- [ ] C2: tune the shipped looks' values with Cody (shot as they are for
  1.0.0).
- [ ] E2a: at each Omarchy update, compare Omarchy's animation speeds and
  curve with the ones Tracery writes in (`Generator.js`: 3.79/4.1/1.49,
  easeOutQuint); Omarchy's `main` retunes every duration.
- [ ] E2: re-check on Hyprland 0.57 when Omarchy moves to it (option names,
  the per-window `no_glow` behind the floating-glow switch, the glow's
  geometry) and at each Omarchy release (the toggles, floating mode and
  its tag, the menu file, the `pip` and other `BORDERLESS_TAGS`).
- Ideas, not planned: layer animations; translations.

## Decisions not to reopen

- **Scope:** windows' animation and decoration only (CLAUDE.md, design
  point 1). No input, gestures, layouts, gaps, keybindings, render or
  performance options.
- **Distribution:** a marketplace plugin, applied live by its service and
  again on every reload; "Load with Hyprland" stays optional for everyone
  (Cody, 2026-11-26) and is kept and hardened, not removed (2026-12-03).
  Not clone-and-install, not a required line.
- **Widget:** optional and supplemental; the way back is `icon show`,
  `open` and the opt-in menu row (one row, Appearance > Tracery, hidden
  while Tracery isn't running, written only by its button).
- **Settings** in `~/.config/omarchy/tracery.json`; **native only**, no
  compiled compositor plugin; **ids** `io.github.cwilliams5.tracery`, IPC
  and Lua global `tracery`, log `tracery:`.
- **One record of each load** (the redesign, 2026-11-27): every decision
  about what's in Hyprland reads the record the chunk and the line write;
  the line's loads are told apart by counting Hyprland's `config.reloaded`
  events, no clocks (CLAUDE.md, "How it works").
- **No undo, no saved profiles, no "Try it"** (built, then taken out with
  Cody, 2026-11-26). A look worn over settings of one's own copies them to
  one backup slot first.
- **Files Hyprland runs** live only in the checked, private runtime folder;
  no fallback folder (marketplace review, 2026-12-03).
- **No code for older startup lines** (Cody, 2026-12-03: "this is our 1.0
  and we aren't in the marketplace"): an earlier block reads as changed by
  hand, and the release notes say how to swap it.
- **Floating dimming** goes by workspace one way and by the window the
  other; the panel and README say so rather than change it (Cody,
  2026-12-02).
- **Public files** describe other plugins without naming them, except to
  credit (Cody, 2026-12-02). The README's known limits hold only what users
  meet (how the media was captured isn't one).

## Accepted findings (don't report again)

From strict-review rounds 1 to 11, the release review and the
marketplace prediction; the round in brackets.

**Hyprland's error list and reloads**
- Without "Load with Hyprland", the eval after each reload empties
  `hyprctl configerrors` (R1-M2, R8-F-M1); every plugin reload evals, even
  with the line (R6-F6). The line is the answer, and it stays optional.
- With auto-reload switched off by the user, changes that take something
  away wait for a reload (R6-F8).
- An old shell still alive at the takeover check (~4% of restarts) gets one
  reload: a moment of Omarchy's look; Qt's `aboutToQuit` doesn't reach
  plugins in time (R8-L1).
- Turning Tracery off while it waits on config errors runs a `repl` that
  empties them (R9-L4).

**Recovery after a broken file or a failed apply**
- A plugin reload while `tracery.json` is broken: the new copy has no last
  good values, so a key with a bad value resets (R8-L2, R9-L3).
- One failed apply after a reload is retried at the next reload or change,
  not at once, and said only after three in a row (R9-L2).
- Status wording only: "applied N" after a rollback (R3-L5); "waiting"
  after a count already taken (R10-S-L3).
- One backup slot, by design (R8-F-M2).

**The startup line**
- Its `return` check refuses some valid files (one ending in `do return
  end`, or a last statement that only mentions `return`); safe, `line
  text` prints the lines to add by hand. A `return` it can't see (its
  value on the next line, or hidden by a `--` in a string) is caught by
  the check after the next reload, which takes the lines out (R8-L4, R11).

**Looks and decoration**
- A sweep on a single colour shows nothing but still redraws (R8-F-L1).
- The floating border beats the user's own per-window border rules, and
  Omarchy's title-matched borderless windows (titles stay out of Tracery's
  rules) (R8-F-L2).
- Hyprland has one dim strength for every window (platform).

**UI**
- The widget's keyboard cursor doesn't follow the mouse; slider keys
  ignore right-to-left; two wheel speeds; no translations yet (R8-F-L4,
  R10-N, R7-F6).
- Notices said once per shell (R8-S N6); notification markup (R10-N6).

**Files and processes**
- The version is in two places (the manifest and `Service.qml`); the
  tests compare them (R11-N).
- The shadow record is written in place (a torn read costs one eval);
  per-instance runtime folders accumulate on tmpfs until logout; with the
  runtime folder deleted by hand, the shell-exited check is skipped
  (R11-N, R7-L3).
- Reads of the user's own `looknfeel.lua` and menu file have no size limit
  (Quickshell already refuses a non-regular file, so a FIFO can't block
  them; only the user's own process could make them huge); temporary names
  in the private runtime folder are predictable (the reviewer accepted
  the same in Kumiko, #16118) (R11 prediction).
- Not covered by a mutant: the teardown's overall deadline, and the
  prototype-free maps (no behaviour a test can tell apart cheaply).

**Media**
- The screenshots show Omarchy's own theme wallpapers (Transom's passed
  review, #15885).
