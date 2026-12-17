# Tracery: plan

What's still open, the decisions not to reopen, and the findings accepted
on purpose (so a reviewer or a later session doesn't report them again).
How Tracery works is in CLAUDE.md. History is in git: the full development
record (phases A to E, strict-review rounds 1 to 11, the redesign, the
release review) is this file at 1.0.1, `git show v1.0.1:docs/PLAN.md`.

## Status (2026-12-15)

1.0.5 is listed on the Omarchy plugin marketplace (2026-12-05, #16663,
verified at c1a96e2). Omarchy 4.6.1 arrived on the maintainer's machine
2026-12-14 with Hyprland 0.57.2 and a newer Quickshell build; the work
below answers it. The next release is 1.1: Cody tried wobbly windows and
kept them, and motion blur (2026-12-14), and every file through a bounded
read (2026-12-15, for the marketplace's December rules). Any push to
main shows "Update unverified" on the listing until a verification
request: one batched release.

## Open

### Omarchy 4.6.1 / Hyprland 0.57.2 (2026-12-14)

Found after a false "Part of your look isn't in this Hyprland"
notification on a theme change. The impact report (kept outside the repo)
went through every platform fact in CLAUDE.md against both diffs.

- [x] Omarchy 4.6's keybindings scan (`omarchy-menu-keybindings`) runs the
  whole Hyprland config in a plain `lua` with a stand-in `hl` whose
  `get_config` answers nil, 250 ms after every reload: the startup line
  and look.lua ran there, and the look file wrote a record saying glow,
  dim and shadow weren't in this Hyprland, and deleted the shadow record.
  Fixed: the chunk returns at once unless its process is Hyprland
  (`/proc/self/comm`, "hyprland" too), the look file and the eval alike;
  the line's block is unchanged (its own checks only read). Tests: the
  look file and the eval in a process named `lua` (no record, the shadow
  record kept, nothing applied) and named `hyprland` (applied); nested:
  Omarchy's real scan, its Lua taken from the installed script, run over
  the nested Hyprland's config, leaves both records as they were (it
  catches the guard taken out). Mutant `r23-scan-guard`.
- [x] Omarchy 4.6 cut its animation durations by a fifth (windows 3.03,
  windowsIn 3.28, windowsOut 1.19); Tracery's copies were 4.5's. Fixed,
  and a test now reads Omarchy's installed looknfeel.lua and compares
  (fails at the next retune; this was E2a). The playground's copies too.
  Mutant `r23-omarchy-speed`.
- [x] A session Omarchy renders on the CPU gets its Animations Off look
  without the toggle file (`default/hypr/software-rendering.lua`); Tracery
  checked only the file. Fixed: `no-animations` also counts when Omarchy's
  own `o.software_rendering_defaults()` says so. Test and mutant
  `r23-software-rendering`.
- [x] Omarchy 4.6's `PanelKeyCatcher` signal `activateRequested` takes the
  key's modifiers; the widget test emitted it bare ("Insufficient
  arguments"): six widget tests failed, Tracery's own handler was fine.
  The harness sends 0.
- [x] Test fixtures: Hyprland's option list from 0.57.2 (407 options: 54
  new, among them wobble and the blur variants; one gone), the drop-down
  console's animation lines from 4.6.1 (and a test that compares them
  with Omarchy's installed file).
- [x] Nested: a theme-switch pass with the line (two of Omarchy's themes
  that set decoration, an empty one, the original: each load has the whole
  look, nothing said missing), and the floating windows' `no_glow` on a
  real 0.57 (the step had only run against the stand-in).
- [x] Wobbly windows (Hyprland 0.57's `decoration.wobble`): spiked
  (`docs/research/wobble/`; about 2.4x Hyprland's CPU while windows move,
  the finest mesh 4x, nothing at rest; the titlebar and border bend with
  the window; never fullscreen), tried live by Cody (Jelly) and kept: the
  release is 1.1 (Cody, 2026-12-14). Built as he chose: presets (Subtle,
  Wobbly, Jelly) plus sliders in Tracery's terms (settle time, bounce,
  bend), a detail setting, tiled and floating apart, an app kept out.
  Tests: `tests/wobble.test.js` (presets, own numbers, detail, the rules,
  stand-down, 0.56, looks keep it, the panel's saves), the panel suite (a
  preset's sliders, one save off a preset, the switches), nested (Jelly's
  numbers in a real 0.57, the tiled window's `no_wobble`, a window
  floating on a tiled workspace still wobbling, taken away). Mutants
  `r24-*`.
- [x] Motion blur (`decoration.motion_blur`, Hyprland 0.56 and later; all
  windows or none, no per-window rule): spiked (`try.sh blur [N]`; no
  measurable CPU, its work is the GPU's), tried live by Cody and kept for
  1.1 (2026-12-14: "Tracery's whole thing is exposing Hyprland's cool
  built-in visuals that Omarchy doesn't"). A switch and a detail (7/16/32
  copies), its own section. Tests: `tests/motionblur.test.js`, the panel
  suite, nested (16 copies in a real Hyprland, and off again). Mutants
  `r25-*`.
- [x] The media rig and screenshots: Hyprland 0.57 shows "Hyprland was
  started without start-hyprland" on the nested desktop (top right, in
  every shot); the test desktop turns it off
  (`misc.disable_watchdog_warning`, where the option exists), and the
  wobble GIF was shot without it (re-shot 2026-12-16 with a real pointer
  drag, `media/make/vptr`: Cody saw the scripted move miss the bend a
  drag gives, which comes from Hyprland's grab point). Motion blur has no clip: the rig's
  captures are too sparse to show the smear, and Cody decided (2026-12-15)
  its bullet goes without one for now.
- [x] CLAUDE.md's platform facts brought to Omarchy 4.6.1 / Hyprland 0.57.2.
- [x] The release (1.1): 1.1.0 released 2026-12-16 at c90696d (Cody's go;
  every suite passed on it, the privacy scan clean but for the accepted
  author email and an old commit message, the install test and the
  marketplace baseline passed, no capabilities). Cody's machine on it.
- [ ] Its marketplace verification: #18687 ("Verify and publish a newer
  upstream commit", c90696d), with a note on where to look. Any push to
  main before it's verified restarts the review: hold everything else.

### Strict review 12 and marketplace prediction 6 (2026-12-15, on 540ad2e)

Fresh reviewers on everything since 1.0.5 (reports outside the repo:
`tracery-review12-safety.md`, `tracery-review12-fit.md`,
`tracery-marketplace-prediction-r6.md`). No critical or high. Confirmed
against the code and Hyprland's source:

- [x] R12-1 (Medium) The wobble's "Settle time" isn't how long it wobbles
  (one swing; Hyprland stops a vertex within 0.25 px: Jelly reads 510 ms
  and wobbles about 2 s, the slider corner about 14 s). Rename it Swing,
  cap swing at 1 s and bounce at 0.8, show how long it wobbles.
- [x] R12-2 (Medium) A window that never animates (`no_anim`) still
  wobbles: Hyprland feeds its jump to the wobble (`AnimationManager.cpp`
  `handleUpdate`, then `onPositionUpdate` for every owner). An app set to
  never animate gets `no_wobble` too. (Sash's instant maximize: told in
  its 4.6 notice.)
- [x] R12-3 (Low) "Moving a slider off a preset makes it your own" lived
  in the panel only: `set wobble.bend` over a preset saved and did
  nothing, and a slider saved after picking Off turned wobble back on.
  One rule in the service, against the file as read before the save.
- [x] R12-4 (Low) The CPU-rendered stand-down was broader than Omarchy's
  (a user's own `animations.enabled = true` wins there), and the panel
  named Animations Off. Only when animations are really off, with its own
  reason.
- [x] R12-5 (Low) The scan guard on the eval path could only fail (eval
  runs in Hyprland): the look file only.
- [x] R12-6 (Low) Saved values reached the journal (app classes): the log
  names the setting only.
- [x] R12-7 (Low) One offscreen launch in the service suite kept the
  desktop's Hyprland signature.
- [x] R12-8 Tests that missed mutants: a partial failure in
  `setSettings`, the CPU check on other toggles, the floating `no_wobble`
  rule on 0.56, the comm read's mode, the panel's "Your own", per-app
  Wobbles, a new app's default, the swing slider, schema vs generator
  detail values, slider ranges vs the schema.
- [x] R12-9 Docs: the cost sentences (CPU only, a 1080p test desktop,
  GPU not measured), Omarchy 4.6's timings on 4.5, "per workspace",
  "1.0.6", the Omarchy look keeping wobble and blur, what Animations Off
  stands down, the opening GIF under the wrong bullet, redundant
  `minVersion`, `needs` without `mass`, one look-name rule for both saves.
- Fixed in 271183c; the round's 25 new and repointed mutants all killed
  (2026-12-15). (A full four-shard `mutate.js --all` run failed its
  baselines: the service suite outgrew the runner's 5-minute limit, now
  25; the older mutants were last confirmed at 1.0.5 and their code still
  matches.)
- Accepted: `Hyprland --verify-config` run by hand in the session passes
  the guard and rewrites the record (Omarchy never runs it; a user who
  does gets one stale record until the next apply). Omarchy's own
  `no_anim` windows (Omaview) can wobble when moved (Tracery doesn't
  match Omarchy's windows by class).
- [x] For Cody (December marketplace rules, older code; the prediction's
  "likely Medium"): tracery.json, looknfeel.lua and the menu file were
  read whole in the shell (`marketplace.md` section 1 names Tracery).
  Done as "Every file through a bounded read" below (Cody chose option C,
  2026-12-15).

### Every file through a bounded read (2026-12-15)

The design (kept outside the repo: `tracery-bounded-read-design.md`),
option C, as Cody chose it: everything in one change, section 4
included; limits 256 KB tracery.json, 1 MB looknfeel.lua and the menu
file, 2 MB shell.json, 64 KB runtime files; commands answer "saving"
("adding", "removing") and `status` holds the outcome; tracery.json made
0600 when saved; no atomic exchange, no save; the runtime-folder reads
converted too; a held Enter's repeats ignored on anything that writes a
file. CLAUDE.md rule 12 and "How it works" say how.

- [x] Reads: `bin/tracery-read` (Overherd's `overherd-read`, plus NULs
  counted as \001, as Transom's `read-capped` does, and `--digest`) and
  `TraceryRead.qml`, three readers (the settings watch, the user's files
  and saves, the runtime folder), one run at a time, in order. Watch-only
  FileViews on tracery.json, looknfeel.lua, the menu file and shell.json.
  A slow tracery.json read is tried once more 3 s later. An unreadable
  record is unknown, never "nothing in Hyprland".
- [x] Writes: `bin/tracery-write` `swap` (the automatic update's script,
  moved out of the QML with its steps, md5 checks and exit codes as they
  were, plus: a missing file made by `ln -T`, `sync -d` before the
  exchange, the live file's md5 over at most its limit plus one byte, a
  last line saying what a kept temp file holds, `--private`) and `put`
  (Tracery's own files, into a folder checked private at every write,
  never made). `TraceryWrite.qml`, one run at a time, in order; look.lua
  writes collapse (the newest waiting one wins).
- [x] tracery.json's saves are Transom's queue (read, edit each change in
  order, refuse past 256 KB, swap, read again and retry once when another
  save met it); the line and the menu row one job each, the panel's
  buttons and the automatic update alike, decided from the disk. PLAN's
  accepted "one save in the instant between the read and the rename can
  be lost" is gone with it.
- [x] Reload events judged only with a read of the record asked for after
  them (`judgeReloads`); the record's counts taken at start; apply.lua and
  the reload's emptied look.lua written inside the hyprctl slot.
- [x] Section 4: `timeout -k` on every helper (the reload request under
  an outer `timeout -k 1 10`, the teardown `-k 2 60`), output capped at
  the producer (64 KB hyprctl, 256 KB configerrors), watchdogs that stop
  their run, the marker under `timeout -k` (the shell's pid from
  `/proc/$PPID/stat`), notifications and `putBarWidget` through
  `Runner.qml` (Transom's); the teardown is the one detached run.
- [x] A held Enter (r6 #2): the panel's switches and buttons, its looks
  row and the widget's dropdown forward their keys to a guard that takes
  the repeats of Return, Enter and Space (`PanelModel.heldRepeat`).
- [x] Tests: `tests/read.test.sh` (the helpers: FIFOs, links to
  /dev/zero, over the limit, NULs, the digest, the swap's meddles, `-`,
  `put` into a folder gone, open or swapped for a link, a short write, a
  full disk); the service suite's wrappers wait for `busy` and print the
  outcome; new checks for each file as a FIFO, a link to /dev/zero, a
  folder, over its limit and with NULs, a BOM'd tracery.json, created
  empty then written in place, a slow read (twice), saves past the
  limits, swap meddles on tracery.json, the up-front answers and
  `status`, queue order, a record read from before a reload, the counts
  taken at start, answers and error lists over their caps, folders
  swapped for links; the panel's busy buttons and a refusal arriving
  later; the widget's refusal said after its save ends; static rules
  (FileViews only watch, `timeout -k`, capped collectors, one detached
  run, the held-key guard on every control that writes).
- [x] Mutants (2026-12-15): of the round-12 list, 71 re-pointed to the
  code they now guard, 6 retired with the code they guarded (the copy of a
  file with a problem, the menu's backup and the unverified menu and
  settings writes merged into the line's, the empty-backup trick, the
  umask loop: mktemp makes every file 0600), and 39 added for the new
  guards (the helpers' checks, the caps, the digest, the retries, the
  record's generation, the reload's emptying, the watchdogs, the answers,
  the held key, the watch re-pointing). All 109 killed, in four parallel
  shards plus a nested one. The first pass left five: two the tests now
  cover (a record of a look that set nothing; an mv with `--no-copy` but
  no `--exchange`), one the nested suite's race couldn't tell (the
  reload's emptied look.lua: now checked offscreen with its write held
  up), one that showed a deaf watch (shell.json is now read when the
  panel opens), and `r27-put-follows-link`, retired as equivalent (a
  link's own mode, 0777, fails put's 0700 test too). Four kills whose
  first failed check had nothing to do with the mutant (a timing check
  under load, since given 10 s) were confirmed with `--confirm`.
- Accepted (the design's risks and what the build found):
  - A plugin reload mid-save: Quickshell kills `timeout`, whose child
    carries on, so that save lands (or is put back) with nobody told; the
    new copy reads afresh at start, and the panel is gone with it anyway.
  - More processes per change (a read, a swap and a read back for a line
    or menu edit; a read of looknfeel.lua before each look.lua write; the
    record after each "ok"): still event-driven, nothing polls.
  - A save stopped by its deadline: GNU timeout signals the whole group,
    so the swap's last line (what a kept temp file holds) can be lost;
    then it's said as "a file Tracery couldn't check" and taken for
    someone's save.
  - `put` checks the folder it writes into, not that folder's parents
    (checked at start, links resolved then).
  - A looknfeel.lua or menu file that starts with a byte-order mark could
    now be written back byte for byte (the read keeps it), but is still
    left to be edited by hand, as before.
  - A held Enter on a dropdown isn't guarded (Omarchy's Dropdown handles
    its keys inside: its list opens and closes, and the same choice saves
    nothing). A real auto-repeated key can't be sent offscreen (QtTest has
    no auto-repeat): the guard's rule is node-tested, its wiring checked by
    the static test.
  - A watch that met a link to a device or a folder at its path sees
    nothing more until the next read of that file (a panel opening, a
    reload, a change asked for), which points it at the path again.
  - At start, a reload that lands before the first read of the record is
    taken as from before this copy (one eval), as before.

### Strict review 13 and marketplace prediction 7 (2026-12-15, on 6cd874c)

Fresh reviewers on everything since 1.0.5, the bounded read weighted most
(reports outside the repo: `tracery-review13-safety.md`,
`tracery-review13-fit.md`, `tracery-marketplace-prediction-r7.md`). No
critical or high. Confirmed against the code:

- [x] R13-1 (Medium) An update isn't live until the shell restarts, and
  nothing says so; a panel first opened after `omarchy plugin update` is
  built from the new files (Omarchy loads it only when it opens) and
  calls what the old service doesn't have (1.0.5's has no `setSettings`,
  `lineState`, `menuState`). The service says "restart the shell to
  finish" when the manifest's version isn't its own (`restartNeeded` in
  `status`); the panel treats an older service as none and says so; the
  README says to restart.
- [x] R13-2 (Medium) Tests that let regressions through (the fit
  reviewer's mutants, 6 of 9 survived; the safety reviewer's 4 on the
  queues): the save's retry on exit 8 (the wide race), a swap stopped by
  its real deadline ("unknown"), the read after each save, the line job
  judged by the file rather than the exit code, the scan guard as an
  allow-list, the helpers' kept-file label, refused exchange and FIFO
  swapped in after the check, and the queues (a deadline taken as an exit
  code, a given-up write counted as written, a stale exit, unknown codes).
- [x] R13-3 (Low) The config-errors check dropped a request while one was
  out and applied the earlier answer to a later reload (seen: "applied",
  then "waiting"); the shadow check dropped one too. Each list now
  answers the reload it was asked for, and a dropped request runs once
  the current one ends.
- [x] R13-4 (Low) A block changed by hand kept the whole look in look.lua
  until the settings changed (a reload that loads the current look sends
  nothing). The fixed comment goes in as soon as the block stops being
  this version's exactly.
- [x] R13-5 (Low) The sizes and md5s of tracery.json, apply.lua and
  look.lua were in every write's arguments: another account could
  confirm a guess at the settings. They go in the helper's environment.
- [x] R13-6 (Low) A tracery.json with bytes that aren't UTF-8 was saved
  with U+FFFD in their place, and the helper's comment said exit 8
  covers it. Byte for byte or no change, as for the user's other files.
- [x] R13-7 (Low) Two slow reads of tracery.json at a busy login left
  "has a problem" until the next change; the panel opening and a reload
  now read it again.
- [x] R13-8 (Low) A notification the runner dropped (a stalled
  notification server) was still marked said.
- [x] R13-9 (Low) The service suite's launch without XDG_RUNTIME_DIR put
  its Quickshell's instance folder in the real runtime folder, and its
  seal check passed.
- [x] R13-10 (Low) Claims: "a save another program made ... put back,
  never lost" (a program still writing into the file it opened before
  the swap loses that write; on 6 and 7 the other save is kept beside
  the file); tracery.json's "unknown" said as another program's save;
  rule 12's "every file is written by tracery-write" (the marker, the
  lock and the Lua's own record aren't); the shadow check's "two
  processes"; "re-applied 25 ms after"; "a short helper run" (a settings
  change starts a few dozen short processes); the backup is of the last
  attempt, not the last change; "never an earlier run's output".
- [x] R13-12 (Low, found by R13-2's new test) A swap stopped by its
  deadline lost even its temp file's path: `head -c` buffers on a pipe,
  and timeout stops it with the group. The writer runs it unbuffered.
- [ ] R13-11 (Medium, weight) `Service.qml` grew to about 2,400 lines
  after its reads and writes moved out: the run-under-a-deadline pattern
  eight times, the private-folder rule four times, the swap's codes put
  into words three times. Dead code removed (`setMany`, the queues' `busy`,
  `rewatch`); the rest for Cody (below).
- Mutants (2026-12-15): 25 added (`r28-*`): the helpers' refused
  exchange and blocking read, the queues' deadline, backstop, stale exits
  and codes (`tests/queues.test.sh`, new), the scan guard as an
  allow-list, the save's exit-8 retry, the "couldn't check" file, the read
  after a save, the line job judged from the file, the stale error list,
  the changed block's look.lua, the update notice, the panel's old-service
  guard, non-UTF-8 saves, the re-read after slow reads, a dropped notice,
  the digests in argv, the unbuffered head, the shadow check's second run,
  and the no-runtime-folder shell's seal. Each killed by the check written
  for it (one first killed by an unrelated timing check under load, then
  confirmed by its own). The rest were last run as said above (the bounded
  read's 109 on 8ef06ef, the older ones at 1.0.5): a full `mutate.js --all`
  run followed (below).
- [x] R13-13 (the prediction's likeliest, about 35%) A clean swap deleted
  the displaced file, so a program still writing into it lost that write
  (#18277 needed displaced files kept, with a recovery path). Cody: keep
  it. Renamed into the state folder's `displaced/` (one slot a file, named
  by its md5); a slot that changed is a late save, kept for good and said.
  Accepted: a file on another filesystem than the state folder can't be
  renamed there, and is removed as before; `.late-` files stay until the
  user removes them (one per late save, rare). Kept rather than deleted,
  the old file no longer told Hyprland's watcher that looknfeel.lua
  changed (it follows the file: the nested suite caught it), so the kept
  file gets a close-after-write. Mutants `r29-*`.
- R13-11 deferred (Cody, 2026-12-15): the `Service.qml` slimming after 1.1.
- Full mutation run (2026-12-16, four shards, `--all`, on 25b2023 and
  b305877): every one of the 356 kept is killed (348 in the run, the 8
  stale ones repointed and run on their own). Three retired as
  equivalent. `r27-digest-from-text` (the swap's md5 of the text Qt made
  of the file): the only files whose text and bytes differ are those with
  bytes that aren't UTF-8, which are never saved since R13-6.
  `r2-panel-sideways-to-slider` (a sideways swipe handed to the slider):
  Omarchy 4.6's PanelSlider ignores a wheel with no vertical part itself
  (`onWheel`), so the guard is a no-op there (kept for 4.5's kit; the
  sideways checks still pass). `r14-priv-follows-links` (the state
  folder step's up-front link check dropped): a link is still refused
  further on (`chmod -h` never follows one, and `own` refuses a link), so
  nothing outside Tracery's folders is chmodded; its first kill was the
  nested wait fixed in b3d93e6. Eight stale entries repointed (the panel's
  `root.api`, the swap's displaced folder) and run on their own.
- Defended in the verification request, not changed: the Lua in
  Hyprland reads and writes its record in the private folder with plain
  `io.open` (one writer, Hyprland's own Lua state); the teardown waits
  out an apply in flight.

### Marketplace review (#16663, closed 2026-12-05)

Five rounds, 1.0.1 to 1.0.5, all answered and listed. The full record of
each round (findings, fixes, tests, mutants) is this file at 1.0.5
(`git show v1.0.5:docs/PLAN.md`); what was accepted on purpose is below.

### Later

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
