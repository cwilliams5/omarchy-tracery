# Tracery: plan

What's still open, the decisions not to reopen, and the findings accepted
on purpose (so a reviewer or a later session doesn't report them again).
How Tracery works is in CLAUDE.md. History is in git: the full development
record (phases A to E, strict-review rounds 1 to 11, the redesign, the
release review) is this file at 1.0.1, `git show v1.0.1:docs/PLAN.md`.

## Status (2026-12-14)

1.0.5 is listed on the Omarchy plugin marketplace (2026-12-05, #16663,
verified at c1a96e2). Omarchy 4.6.1 arrived on the maintainer's machine
2026-12-14 with Hyprland 0.57.2 and a newer Quickshell build; the work
below answers it. The next release is 1.1: Cody tried wobbly windows and
kept them, and motion blur (2026-12-14). Any push to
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
- [ ] The media rig and screenshots: Hyprland 0.57 shows "Hyprland was
  started without start-hyprland" on the nested desktop (top right, in
  every shot); suppress it before shooting the README again (wobble needs
  a shot or GIF).
- [ ] CLAUDE.md's platform facts brought to Omarchy 4.6.1 / Hyprland 0.57.2.
- [ ] The release (1.1): Cody's go, the privacy scan last, then
  a verification request on the marketplace.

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
- [ ] For Cody (December marketplace rules, older code; the prediction's
  "likely Medium"): tracery.json, looknfeel.lua and the menu file are
  read whole in the shell (`marketplace.md` section 1 names Tracery). The
  fix is a capped helper read and asynchronous saves (Overherd's
  `bin/overherd-read` and Transom 0.3's queue are the worked examples);
  with it, the save-past-the-cap check (#17761) and the other section-4
  items (`timeout -k`, capped helper output, notifications as a deadlined
  process, a held Enter repeating a file edit).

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
