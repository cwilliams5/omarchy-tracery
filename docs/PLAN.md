# Tracery: plan

What's still open, the decisions not to reopen, and the findings accepted
on purpose (so a reviewer or a later session doesn't report them again).
How Tracery works is in CLAUDE.md. History is in git: the full development
record (phases A to E, strict-review rounds 1 to 11, the redesign, the
release review) is this file at 1.0.1, `git show v1.0.1:docs/PLAN.md`;
the marketplace review's five rounds are at 1.0.5, and 1.1's work at
1.1.0 (`git show v1.1.0:docs/PLAN.md`).

## Status (2026-12-17)

1.1.0 released 2026-12-16 at c90696d (wobbly windows, motion blur,
Omarchy 4.6.1 / Hyprland 0.57.2, every file through a bounded read) and
installed on the maintainer's machine. The listing is still verified at
1.0.5 (c1a96e2, #16663); 1.1.0's verification, #18687, has one Medium
from the reviewer, answered by 1.1.1 (below). Nothing goes to main
until #18687 is verified, except that fix. The full record of 1.1.0's work (the
Omarchy 4.6 fixes, the wobble and motion-blur spikes, strict reviews 12
and 13, the bounded read, the full mutation run) is this file at 1.1.0,
`git show v1.1.0:docs/PLAN.md`.

## Open

### Marketplace verification #18687 (2026-12-17, on c90696d = 1.1.0)

One Medium from the reviewer, and the three rulings he gave Overherd's
writer the same evening (#18670; the Overherd session's notes, kept
outside the repo), all of them matching Tracery's code. Each reproduced on
c90696d first; fixed for 1.1.1, each with tests that fail there.

- [x] R14-1 (#18687, Medium) After a clean exchange, a displaced file the
  private folder couldn't take (another filesystem, a symlinked config)
  was deleted: an editor still writing into it lost that write. From the
  exchange on nothing is ever deleted: every version the name no longer
  holds is kept beside the file (its own folder, so its own filesystem),
  as `.<name>.kept-<date>-<time>-<random>`. The private `displaced/` slot
  is gone with it.
- [x] R14-2 (#18670 ruling 1) The save was bound to the bytes, not the
  file: a link re-pointed to a file with the same bytes got the write.
  The read gives the file's identity (before and after the read), the
  writer resolves every link and writes only into that file (10: another
  file, before the exchange or after it); a missing file is bound to its
  folder.
- [x] R14-3 (#18670 ruling 2) "Another file" was retried as a content
  conflict. 10 is never retried: every change waiting is dropped and that
  file shown; a save's own read of another file than the one shown does
  the same (`settingsFile`), and so does a line or menu press
  (`lineFile`, `menuFile`). 7 isn't retried either; after a save the file
  shown is the one the writer made (it prints its identity).
- [x] R14-4 (#18670 ruling 3) A kept version was removed at the next swap
  when it still held what its name said, and Tracery's own text put back
  out after a refused exchange was deleted: both deletions behind a check
  at one instant. Gone; `tests/static.test.js` lists the only deletions
  left (the temporary file before any exchange).
- [x] R14-5 (the marketplace's December rules, section 8) Output used only
  after a clean exit: hyprctl's answers (0 with "ok" or "held", 7 with
  "error: ...": its own code for Hyprland's error reply), the animation
  leaves, the shadow check. Every read the look's chunk makes in Hyprland
  is sized.
  A lone surrogate in a kept value goes back as its escape.
- [ ] R14-6 (Cody, 2026-12-17) tracery.json's saves batched. Each save
  now leaves a kept version, and the panel saved at every slider stop
  (250 ms after it): one hidden file per nudge, "asking for trouble". The
  look still changes at once (it goes to Hyprland from memory); the file
  is written when the panel closes, or 2 minutes after the last change
  while it's open, and 5 s after the last change from anywhere else; one
  save takes every change waiting, looks too (the copy of one's own
  settings inside it). Tests in the service, panel and node suites;
  every suite passes on it.
- [x] R14-7 (found by the service suite, in R14-2's own code) A
  symlinked tracery.json replaced by a plain file: the save's new "another
  file" check returned before 1.1.0's re-pointing of the watch, so the
  watch stayed on the link's old target and no later edit was seen. Any
  read that finds another file than the one shown now points the watch at
  the path again. Mutant `r31-watch-not-repointed`.
- [x] Save-path review (2026-12-17, a fresh reviewer as HANCORE on
  336457e; report kept outside the repo, `tracery-save-review-r14.md`).
  All four of his findings held up as fixed; confirmed and fixed:
  - R14-8 (Medium) A plugin reload with the panel open lost every change
    waiting: Omarchy closes the panel (which starts a save) and destroys
    the service in the same call, and only the queue was handed over. The
    changes the save had taken go too, with the text a save at its swap
    was writing (`landing`): a first read finding exactly that text is
    that save, not another file. Mutants `r32-taken-not-handed`.
  - R14-9 (Low to Medium) A line or menu press was checked against the
    last read, which a read asked for just before it (the panel's opening,
    a look.lua write) could move to another file: bound to the file shown
    when pressed (`job.shown`). Mutant `r32-line-shown-now`.
  - R14-10 (Low to Medium) A waiting change was saved over a hand edit
    made since (a whole apps list, a look's sections undid it): any change
    on disk while changes wait drops them, said; the edit stands. Mutant
    `r32-hand-edit-replayed`.
  - R14-11 (Low) A change refused at its save after its asker could see it
    (the panel closed, a command, a key) was silent: notified once a
    burst, in Tracery's own words; the "settings file has a problem"
    notice is for a file with a problem only (a dropped change said "Changes
    can't be saved"). Mutants `r32-late-unsaid`, `r32-problem-notice-saves`.
  - R14-12 (Low) A change before the first read was laid over Omarchy's
    defaults: refused until the file is read. Mutant `r32-before-first-read`.
  - R14-13 (Low) A read asked for before a save and answering after it
    was taken (the save's own file taken for another): reads carry the
    save generation. Mutant `r32-stale-read-taken`.
  - R14-14 (Low) After a save stopped by its deadline past its exchange,
    Tracery's own file was taken for another: the next read finding its
    text is that save. Mutant `r32-own-save-unknown`.
  - R14-15 (Low) Read missing with its folder missing too, a folder made or
    linked there since got the file: 10; and after `ln` the name must lead
    to what was made. A link leading nowhere reads as 4, not missing.
    Mutants `r32-folder-made-since`, `r32-dangling-missing`.
  - R14-16 (Low) CLAUDE.md said the temp file is removed after the swap
    where it holds Tracery's own text; it never is.
- Accepted from that review: a slow first read of tracery.json is tried
  once more (3 s later), then a problem that clears at the next read, not
  "a few times"; a version left under its temporary name after a
  tracery.json save (its keep rename failed) isn't named in the status;
  the line and menu read-back decides from the file at the name, not
  bound to the file the writer made (it only decides what to say);
  changes handed to the next copy lose `now` and their callback (an
  `icon show` waiting at a reload is saved later and doesn't put the
  widget back); the one backup slot is replaced before the save it
  belongs to is known to land (Tracery's own file); the post-`ln` check
  has no test (a folder link re-pointed in that instant).
- Accepted (Cody, 2026-12-17): the startup line's own Lua reads two
  things whole, Hyprland's `/proc/self/status` (about 1.5 KB, the
  kernel's) and the four lines of its fixed `stat`. Sizing them changes
  the block, so 1.1.1 would update every user's looknfeel.lua; done only
  if the reviewer calls it out (then `OLD_BLOCKS` takes the current block).
- Mutants (2026-12-17, from a snapshot worktree, `--confirm`): the 88
  this touches (43 new, 25 repointed, the other 20 `r28-*`): every one
  killed but the one retired as equivalent.
  `r32-problem-notice-saves` was equivalent as first written (the notice
  starts only on a file problem) and is rewritten to undo its whole
  wiring: killed. `r31-waiting-twice` was equivalent (every caller of
  `showWaiting` has just read the file's own text into memory), so that
  guard came out again and the mutant is retired; its cycled-look read
  test stays. `r32-stale-read-taken` survived a test whose delayed read
  read the file only after the save (never stale): the test now makes a
  stale read, and kills it. Three shards' baselines failed on timing checks while the
  machine was loaded by other projects' builds (five checks in six
  baselines, each passing in every direct run); run again alone.
- [ ] The rest of 1.1.1: `tests/run` and nested green (R14-1 to R14-6),
  a fresh review of the whole save path (its brief given the reviewer's
  findings word for word), the affected mutants (`r30-*`, the 23
  repointed, `r28-*`), the version, release notes, the privacy scan last,
  then Cody's go: push, release, his machine, the install test and the
  marketplace scan, #18687's Target commit and a reply (Cody approves).
- Cody decided (2026-12-17): kept versions beside each file, never pruned
  by Tracery; the README gives the `rm` line.
- Accepted: kept versions pile up until the user removes them, one per
  save (batched, R14-6). 1.1.0's `displaced/` slots stay in the state
  folder (the README's `rm -r` covers them). Changes not yet saved are
  lost to a shell restart, a crash, or Tracery turned off (the README
  says so; a plugin turned off and on again within 15 s keeps them).

### Marketplace review (#16663, closed 2026-12-05)

Five rounds, 1.0.1 to 1.0.5, all answered and listed. The full record of
each round (findings, fixes, tests, mutants) is this file at 1.0.5
(`git show v1.0.5:docs/PLAN.md`); what was accepted on purpose is below.

### Later

- [ ] R13-11 (Medium, weight; Cody deferred it to after 1.1, 2026-12-15)
  `Service.qml` grew to about 2,400 lines after its reads and writes moved
  out: the run-under-a-deadline pattern eight times, the private-folder
  rule four times, the swap's codes put into words three times.
- [ ] C2: tune the shipped looks' values with Cody (shot as they are for
  1.0.0).
- [ ] At each Omarchy release: run every suite first (the speeds and the
  console fixture are now checked against Omarchy's installed files by
  tests), then re-read the platform facts (the toggles, floating mode and
  its tag, the menu file, the `pip` and other `BORDERLESS_TAGS`, the UI
  kit's signals). Done for 4.6.1 on 2026-12-14.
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
- **Springs keep `dampening`** (Hyprland 0.57 calls the field `damping`
  and still accepts the old name; 0.56, which Omarchy 4.5 ships, knows only
  `dampening`).
- **Floating dimming** goes by workspace one way and by the window the
  other; the panel and README say so rather than change it (Cody,
  2026-12-02).
- **Public files** describe other plugins without naming them, except to
  credit (Cody, 2026-12-02). The README's known limits hold only what users
  meet (how the media was captured isn't one).
- **Wobbly windows and motion blur** are in (Cody tried both live and
  kept them, 2026-12-14). Motion blur has no clip in the README for now
  (Cody, 2026-12-15).
- **Every file through a bounded read** (option C, Cody, 2026-12-15):
  commands answer "saving" ("adding", "removing") and `status` holds the
  outcome; no atomic exchange, no save.
- **Kept versions beside each file, never pruned by Tracery** (Cody,
  2026-12-17): the README gives the `rm` line.

## Accepted findings (don't report again)

From strict-review rounds 1 to 13, the release review, the bounded read
and the marketplace predictions; the round in brackets.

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
- Temporary names in the private runtime folder are predictable (the
  reviewer accepted the same in Kumiko, #16118) (R11 prediction).
- The swap (every edit of the user's files): not covered by a mutant, the
  run nonce, and a copy that finds the line already replaced staying
  quiet (two copies at once). An exchange keeps the file's mode (copied
  with `chmod --reference`) and follows a link to its target, but not
  ACLs or extra hard links (round 4 prediction).
- Not covered by a mutant: the teardown's overall deadline, and the
  prototype-free maps (no behaviour a test can tell apart cheaply). Nor,
  from round 3: `chmod -h` against a link swapped in between (a race no
  test can set up), `putBarWidget`'s deadline (a hanging stand-in costs
  10 s), the look.lua-only re-check of the runtime folder (look.lua is
  written after an apply, which re-checks first), and the teardown's
  second takeover check under the lock (it only matters in the moment
  between the wait's last look and the removal). Nor, from the bounded
  read (2026-12-15): `sync -d` before the exchange (no test can cut the
  power), the save queue's limit of 100, and a `markRunning` while the
  check still runs (Quickshell runs it again after the first exits all the
  same).
  `r10-teardown-lock-fatal` is retired: the lock is opened only in a
  folder that passed its check. Nor, from round 4: that the
  automatic update writes the real look only after its swap is in (any
  later apply writes look.lua again for the line as it stands, so no test
  can tell the order apart), and the panel refreshing when the line
  changes while it's open.

**Media**
- The screenshots show Omarchy's own theme wallpapers (Transom's passed
  review, #15885).

**From 1.1 (strict reviews 12 and 13, the bounded read)**
- `Hyprland --verify-config` run by hand in the session passes the scan
  guard and rewrites the record (Omarchy never runs it; one stale record
  until the next apply). Omarchy's own `no_anim` windows (Omaview) can
  wobble when moved: Tracery doesn't match Omarchy's windows by class
  (R12).
- A plugin reload mid-save: Quickshell kills `timeout`, whose child
  carries on, so that save lands (or is put back) with nobody told; the
  new copy reads afresh at start (bounded read).
- More processes per change (a read, a swap and a read back for a line or
  menu edit; a read of looknfeel.lua before each look.lua write; the
  record after each "ok"): still event-driven, nothing polls (bounded
  read).
- A save stopped by its deadline: GNU timeout signals the whole group, so
  the swap's last line (what a kept temp file holds) can be lost; then
  it's said as "a file Tracery couldn't check" and taken for someone's
  save (bounded read).
- `put` checks the folder it writes into, not that folder's parents
  (checked at start, links resolved then) (bounded read).
- A looknfeel.lua or menu file that starts with a byte-order mark could be
  written back byte for byte, but is still left to be edited by hand
  (bounded read).
- A held Enter on a dropdown isn't guarded (Omarchy's Dropdown handles its
  keys inside, and the same choice saves nothing); a real auto-repeated
  key can't be sent offscreen: the guard's rule is node-tested, its wiring
  checked by the static test (bounded read).
- A watch that met a link to a device or a folder at its path sees nothing
  more until the next read of that file (a panel opening, a reload, a
  change asked for), which points it at the path again (bounded read).
- At start, a reload that lands before the first read of the record is
  taken as from before this copy (one eval) (bounded read).
- Mutants retired as equivalent: `r27-put-follows-link` (a link's own
  mode, 0777, fails put's 0700 test too), `r27-digest-from-text` (only
  bytes that aren't UTF-8 make text and bytes differ, and those are never
  saved), `r2-panel-sideways-to-slider` (Omarchy 4.6's PanelSlider ignores
  a wheel with no vertical part itself), `r14-priv-follows-links` (a link
  is still refused further on: `chmod -h` never follows one, `own` refuses
  it).
- Defended in the verification request, not changed: the Lua in Hyprland
  reads and writes its record in the private folder with plain `io.open`
  (one writer, Hyprland's own Lua state); the teardown waits out an apply
  in flight.
