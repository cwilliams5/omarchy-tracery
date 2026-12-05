# Tracery: plan

What's still open, the decisions not to reopen, and the findings accepted
on purpose (so a reviewer or a later session doesn't report them again).
How Tracery works is in CLAUDE.md. History is in git: the full development
record (phases A to E, strict-review rounds 1 to 11, the redesign, the
release review) is this file at 1.0.1, `git show v1.0.1:docs/PLAN.md`.

## Status (2026-12-04)

1.0.5 (2026-12-05) answers the reviewer's fifth round (on 1.0.4, below),
under review on the Omarchy plugin marketplace (#16663). Next: the
reviewer's answer. If round 6 lands on "Load with Hyprland" again, drop
the feature (Cody, 2026-12-05): take out the line and the menu row, and
turn the migration into a one-time removal of Tracery's own lines.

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
  mutants with `--confirm`: judged with round 3's (below).
- [x] A fresh pre-review as the marketplace reviewer would (acdfccf):
  `~/Work/tracery-review/tracery-marketplace-prediction-r3.md`. Its findings
  are round 3 below.

### Round 3 (from the pre-review; all agreed with Cody, 2026-12-03)

The pre-review (`~/Work/tracery-review/tracery-marketplace-prediction-r3.md`,
as the reviewer would read acdfccf) found five likely Mediums, Lows and a
real bug. All fixed; mutants `r15-*`.

- [x] The startup line opens nothing before its checks: `os.rename(f, f)`
  answers whether look.lua is there (a FIFO or link can't block or
  redirect it), then one fixed `stat` command, the paths as variables the
  shell expands, under `timeout 2`, types and permissions from the raw
  mode (`%f`): `stat -c %F` is translated, so on a system in another
  language the line never loaded. Permission bits masked (a setgid folder
  loads, as the service accepts it). Tests: a FIFO (private folder, open
  folder, through a link) returns at once and loads nothing;
  `LANGUAGE=de` loads; a hanging `stat` is ended by its deadline and
  loads nothing; the command is fixed text.
- [x] The widget's refusal notification in Tracery's own words (the
  reason, which can quote tracery.json, stays in the panel and the `look`
  command's answer).
- [x] No automatic take-back of the startup line (Cody: "notify
  instead"): an error naming looknfeel.lua after the line went in is said
  once (notification and status), and the file is left to the user.
- [x] Verified writes: every write reads back through a blocking view of
  its own (backups, the line and menu edits, the look's copy, apply.lua
  before the eval, look.lua, tracery.json). Tested for real: a second
  sealed shell under `ulimit -f 12` (SIGXFSZ ignored) makes writes of 12
  to 16 KiB fail exactly at the commit.
- [x] The teardown: none when the runtime folder never passed its check;
  the folder checked again at its start (and a linked `lock` or `running`
  refused, in `markProc` too); a folder that fails is neither read nor
  written (Hyprland asked instead, as when it's gone).
- [x] Checked once: the state folder's check leaves a token that each
  backup reads back; the runtime folder's marker is read before apply.lua
  or look.lua is written. Missing: checked again (a backup meanwhile
  refused, "try again"; an apply made after).
- [x] `priv`: permission bits masked, `chmod -h 00700` (never through a
  link; clears setgid), the state folder's parent owned and not writable
  by others (links followed).
- [x] The leftovers: look.lua and apply.lua removed when no new copy takes
  over; absolute XDG_*/HOME values only; `putBarWidget` under `timeout
  10`; `docs/research/playground/hypr-motion` refuses to run (mode 644);
  `tests/nested.sh` `mkdir -m 700`, and it and `media/make/rig.sh` refuse
  paths and names with characters they won't put in a command line.
- [x] The rig test's flake was `rig.sh`'s: under pipefail, `tr < environ |
  grep -q` skipped a matching process when grep quit before tr's last
  write (SIGPIPE), so `pids` missed the rig's shell and `stop` would have
  left it. The environment is read whole now; the test's stand-ins carry
  a large environment, so the old check failed every run (24 parallel
  runs clean after).
- [x] Found on the way, by the nested suite through the read-back: the
  backup of an empty looknfeel.lua was never written (FileView skips a
  write of the text a fresh view holds, ""), yet "made" was said. Fixed:
  one character first, then "".
- [x] Version 1.0.2 (manifest and `Service.qml`).

### Round 4 (a second pre-review, on 1.0.2's first build, 2026-12-03)

A fresh pre-review as the reviewer would read bef3c1a
(`~/Work/tracery-review/tracery-marketplace-prediction-r4.md`) confirmed
round 2's two Mediums answered and round 3's fixes holding, and found
more beside them. Fixed (mutants `r16-*`):

- [x] Add/Remove (the startup line, the menu row) read the file again just
  before replacing it, and refuse if it changed since the first read (a
  save in between was lost, and missing from the backup). The read-back's
  reason no longer blames only the disk. Not covered by a test: nothing
  runs between the two reads that a test could hook without code in the
  plugin for it.
- [x] The state folder's parent: resolved, and every folder up to `/`
  owned by root or the user and writable by no one else (sticky ones
  excepted), before anything is made in it; a missing parent made one
  level, only under a parent that passes (no `mkdir -p`).
- [x] The marker written, and read and removed, only under the lock (a
  lock not had in 2 s: no marker, said at start).
- [x] A config-errors read that fails is unknown, not empty: the look is
  applied, and a line just added stays to be checked.
- [x] The missing-option notification lists Tracery's names only (a failed
  step's Hyprland message stays in the status).
- [x] look.lua and apply.lua made 0600 at the folder check (under umask
  002 Qt made look.lua group-writable, and the line refused it for good).
- [x] The state token in `backups/` (deleting `backups/` alone went
  unnoticed); after a check that failed, each refused write runs it again
  (a folder put right works without a restart).
- [x] The teardown runs when the folder ever passed its check (one that
  fails a re-check later gets the teardown's own check).
- [x] Found by a side review of this round: the look files were removed
  after a shell restart too (the takeover wait always runs out there), so
  a next copy that can't read tracery.json left the line nothing (R8-L2).
  Now removed only when Tracery is turned off in a shell that lives on;
  tests: a real restart in the service suite (the next copy with a broken
  file keeps the look) and the nested suite's clean quit.
- [x] Found by a side review after round 4 (Cody: "poorly designed"):
  the state parent's check went up to `/` and refused any group write, so
  with a umask of 002 (or a 775 synced folder) every backup, and the line,
  the menu row and a look worn over one's own settings with it, was
  refused for good, while the answer said "try again in a moment" and
  named no folder. Now: up to the home folder only, group write fine in
  the user's own private group, the folder and the reason named, "try
  again in a moment" only where retrying helps, and the panel opening
  checks a refused folder again. Tests: a 775 parent in the user's
  private group (fine), in a shared group (refused, named), a
  group-writable folder above home (not counted), put right then the
  panel opened (the first press goes). Mutants `r17-*`.
- Cody to decide (not changed):
  - The root `CLAUDE.md` ships with the plugin and speaks to coding agents;
    the reviewer gave that a Medium on two other plugins since 2026-12-03
    (and passed Kumiko's the same night). Moving it to `docs/` and keeping a
    local pointer is a choice across all of Cody's listed plugins.
  - A 1.0.0 or 1.0.1 startup block already in someone's looknfeel.lua
    keeps loading without the new checks, and 1.0.2 calls it changed by
    hand. Replacing those two exact blocks (about 25 lines) would reopen
    "No code for older startup lines".
- [x] The suites and the mutants on the result: `tests/run` and the nested
  suite (84) pass at 29dcca6; the full mutation pass (`--all --confirm`,
  240) killed 239 at 40b4b16, and the one left (an unreadable
  looknfeel.lua read as empty: its test used a file that couldn't be
  written either) is killed by round 5's write-only test; round 5's own
  and the repointed state-folder mutants were run on it and killed. The
  privacy scan and the marketplace's baseline (run locally) are clean.
- [x] 1.0.2 out (Cody's go, 2026-12-04): pushed, released, Cody's
  machine updated (1.0.1 took its own line out before the update, 1.0.2
  added its own; looknfeel.lua re-added in dotfiles), the issue's
  maintainer notes edited (re-runs the bot).
- [x] The reply to round 2: superseded (the reviewer read 0384f56 within
  a minute of the issue edit and answered with round 3; one reply covers
  both, below).

### Marketplace review, round 3 (#16663, on 0384f56, 2026-12-04)

The reviewer confirmed round 2 fixed (the new block checks before loading;
setup rejects links before chmod) and found two Mediums (Cody: fix both):

- [x] An update left an earlier release's startup block in looknfeel.lua,
  read as changed by hand, so the panel could neither replace nor remove
  it and Hyprland kept running the unchecked loader. Fixed: 1.0.0's and
  1.0.1's blocks recognised exactly ("old"); Update puts this version's in
  place (after the backup), Remove takes it out byte for byte; while one
  is there, look.lua holds no look (a fixed comment) and the look applies
  by eval, as without a line; said once at start; 1.0.0's look.lua in the
  state folder removed (a regular file, never through a link). Tests:
  node (each block: old, updated in place, removed byte for byte; mixes
  left alone), service (at start: said, no look handed, applied by eval;
  Update, Remove; 1.0.0's file gone, a link there left), panel (Update and
  Remove shown). Mutants `r18-old-*`, `r18-stale-look-*`,
  `r18-panel-no-remove-old`.
- [x] The state step checked the resolved parent but made and chmodded
  through the path as given. Fixed: resolved once, checked, and every
  later step (making, chmodding, the token, the stale look.lua) in the
  resolved folder, which the step prints; the backups are written there
  too. Test: the link re-pointed after the check (the backup goes to the
  folder checked; nothing made at the new target). Mutants
  `r18-state-dir-unresolved`, `r18-backup-dir-unresolved`.
- [x] 1.0.3 out (2026-12-04): pushed, released, Cody's machine (no line
  swap: 1.0.3's block is 1.0.2's), the issue edited, the reply posted.

### Marketplace review, round 4 (#16663, on a54ba70, 2026-12-04)

The reviewer confirmed round 3 fixed (the resolved folder; the panel
recognises older blocks and offers Update and Remove) and found one
Medium: until the user updates, an old block can still load a file
without checks, when the folder check fails or the legacy file is a link.

- [x] Fixed (Cody chose: Tracery updates its own old block itself): at
  start, once both folder checks have settled, an old block is replaced
  by this version's, said. A copy first (the state folder, else the
  runtime folder, else none, said). The swap is a compare-and-swap (`mv
  --exchange`, then what came out compared with what was read; a save in
  between is put back and kept), with the panel's way as a fallback
  where there's no atomic exchange. Three tries a copy. A linked or FIFO
  1.0.0 look.lua is removed too (never through the link). look.lua holds
  the look only for this version's block exactly (an old or hand-changed
  block gets a fixed comment). Tests: service (updated at start by a
  compare-and-swap, copied, said; the state folder refused: the copy in
  the runtime folder; both refused: no copy, said; the save failing: no
  look, said, the reason shown; a save landing mid-swap: put back and
  kept; no exchange: the fallback; Remove; a hand-changed block gets no
  look; the link and the FIFO removed). Mutants `r19-*`, `r20-*`.
- [x] A fresh pre-review of everything since 1.0.2
  (`~/Work/tracery-review/tracery-marketplace-prediction-r5.md`): its
  findings are in the item above (the state-folder dependency, the
  startup race, the docs' "only on a button", CRLF blocks, FIFOs, the
  stub after a failed swap, the panel refresh, the loop bound).
- [x] 1.0.4 out (Cody's go), the issue edited, and one reply.

### Marketplace review, round 5 (#16663, on 1ee3168, 2026-12-05)

The reviewer confirmed the migration handles the normal path and removes
linked legacy files, and found one Medium in the compare-and-swap's edges:
a failed swap-back deleted the displaced save while saying it was kept;
the fallback could still overwrite a save; the migration could run with
no copy.

- [x] Fixed, with a focused review of the swap after the first fix
  (its notes kept outside the repo): the
  file is checked against what Tracery read before anything is made; the
  temp file is kept from the exchange on (the clean-up, which also runs
  when `timeout` stops the script, never deletes it) and removed only
  where its md5 shows Tracery's own text, on either side of the swap-back;
  its path is printed first, tagged with the run's nonce. The service
  decides from the disk (the line's state; what the temp file holds:
  the file as it was, Tracery's text, or someone's save, kept and said
  where), the exit only giving the reason; a copy of Tracery that finds
  the line already replaced says nothing. No atomic exchange (`mv` without
  `--exchange`/`--no-copy`, or a filesystem refusing it), no copy of the
  file possible, or a file that doesn't round-trip through Qt (a
  byte-order mark, text that isn't UTF-8): no change unasked, said; the
  panel's Update and Remove refuse a file that doesn't round-trip, and
  refuse while the automatic update runs. Tests (service): a save
  mid-swap (put back, no file left); the swap-back failing (the save kept
  where it's said to be, said); a second save during the swap-back (the
  first back in, the second kept, said); the script stopped right after
  the exchange (update in, the file before left where the status says);
  a save before the check (left, no temp file); an mv without exchange;
  a filesystem refusing it; a byte-order mark (left; the panel refuses);
  both folders refused. Mutants `r21-*`, `r22-*`.
- [ ] 1.0.5 out on Cody's go, the issue edited, and one reply.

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
- **No automatic take-back of the startup line** (Cody, 2026-12-03:
  "notify instead"): an error after the line went in is said; the user
  presses Remove. A compare-then-write on live config could overwrite a
  save made in between.
- **Earlier releases' startup lines are recognised exactly** (1.0.0's and
  1.0.1's blocks, `OLD_BLOCKS`) and replaced by Tracery itself at start,
  after a verified backup, and said; the one change to looknfeel.lua
  without a button press (Cody, 2026-12-04, after the reviewer's rounds 3
  and 4: an old block loads whatever its folder holds). A changed one is
  still someone's own. (Reverses 2026-12-03's "no code for older startup
  lines".)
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
  the check after the next reload, which says how to take the lines out
  (R8-L4, R11; round 3: no take-back).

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
  them). What's left is size, and these are the user's own config files,
  in the user's own folders: only the user's own process could make them
  huge, and Hyprland itself reads looknfeel.lua on every reload. (That
  covers the read after each Hyprland reload without the line, and the
  read-backs of Tracery's own writes; round 4 prediction.) Temporary names
  in the private runtime folder are predictable (the reviewer accepted
  the same in Kumiko, #16118) (R11 prediction).
- The panel's own edits of looknfeel.lua and the menu file (Add, Remove,
  Update, pressed by the user) re-read the file just before an atomic
  rename: a save made before that read is refused, one in the instant
  between the read and the rename can be lost (QML can't wait for a
  process, so the compare-and-swap is kept for the automatic update,
  which runs unasked at start; an editor's save works the same way).
  Not covered by a mutant: the panel refusing while the automatic update
  runs (a window of milliseconds), the run nonce, and a copy that finds
  the line already replaced staying quiet (two copies at once). An atomic replace keeps the file's mode
  and follows a link to its target, but not ACLs or extra hard links
  (round 4 prediction).
- Not covered by a mutant: the teardown's overall deadline, and the
  prototype-free maps (no behaviour a test can tell apart cheaply). Nor,
  from round 3: `chmod -h` against a link swapped in between (a race no
  test can set up), `putBarWidget`'s deadline (a hanging stand-in costs
  10 s), the look.lua-only re-check of the runtime folder (look.lua is
  written after an apply, which re-checks first), and the teardown's
  second takeover check under the lock (it only matters in the moment
  between the wait's last look and the removal).
  `r10-teardown-lock-fatal` is retired: the lock is opened only in a
  folder that passed its check. Nor, from round 4: that the
  automatic update writes the real look only after its swap is in (any
  later apply writes look.lua again for the line as it stands, so no test
  can tell the order apart), and the panel refreshing when the line
  changes while it's open.

**Media**
- The screenshots show Omarchy's own theme wallpapers (Transom's passed
  review, #15885).
