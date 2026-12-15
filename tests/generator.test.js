// Tests for Generator.js. The Lua it writes runs here in a real Lua (the 5.5
// Hyprland links) against a stand-in for Hyprland's `hl` API
// (tests/lua/hl_stub.lua), on top of Omarchy's own looknfeel.lua, and is
// compared with what the playground (docs/research/playground/motion.lua)
// produces for the same choices.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")
const { execFileSync } = require("node:child_process")
const G = require(path.join(__dirname, "..", "src", "Generator.js"))
const S = require(path.join(__dirname, "..", "src", "Settings.js"))

const { LUA, OMARCHY_LOOK, QCONSOLE, PLAYGROUND, writeChunk, home, run, settings, chunk, apply, close, same } = require("./lib.js")

// --- plan ---------------------------------------------------------------------

test("the defaults set nothing at all (Omarchy's look)", () => {
  const p = G.plan(S.defaults())
  assert.deepStrictEqual(p, { curves: [], steps: [], missing: [] })
  const r = apply(S.defaults(), { HOME: home() })
  assert.deepStrictEqual(r.replies, ["ok"])
  assert.deepStrictEqual(r.tracery.keys, [])
  const base = run(["dofile:" + OMARCHY_LOOK, "dofile:" + QCONSOLE])
  same(r.tree, base.tree, "tree")
  same(r.config, base.config, "config")
})

test("the spring: damping ratio is 1 - bounce, and it settles in about the duration", () => {
  for (const [t, b] of [[0.29, 0.15], [0.1, 0], [1.5, 0.6], [0.55, 0.4]]) {
    const s = G.spring(t, b)
    const ratio = s.dampening / (2 * Math.sqrt(s.stiffness * s.mass))
    assert.ok(close(ratio, 1 - b), "ratio " + ratio)
    assert.ok(close(2 * Math.PI / Math.sqrt(s.stiffness), t), "period")
    assert.ok(s.stiffness > 0.5 && s.dampening > 0.5, "Hyprland's floor")
  }
})

test("numbers out of range are clamped again here (a bug in Settings can't reach Lua)", () => {
  const p = G.plan(settings({ moves: "spring", duration: 99, bounce: 5 }, { enabled: true, range: 1e9, power: -3, opacity: 7 }))
  const curve = p.curves.find((c) => c.name === "traceryMove").spec
  same(curve, G.spring(1.5, 0.6), "spring")
  const glow = p.steps.find((s) => s.key === "opt:decoration.glow").table.decoration.glow
  assert.deepStrictEqual([glow.range, glow.render_power, glow.color.__gradient.alpha], [40, 1, "ff"])
  const high = G.plan(settings({}, { enabled: true, range: -5, power: 9, opacity: -1 })).steps.find((s) => s.key === "opt:decoration.glow").table.decoration.glow
  assert.deepStrictEqual([high.range, high.render_power, high.color.__gradient.alpha], [1, 4, "0d"], "clamped from the other side too")
  const nan = G.plan(settings({ moves: "spring", duration: NaN, bounce: Infinity }, { enabled: true, opacity: NaN }))
  same(nan.curves.find((c) => c.name === "traceryMove").spec, G.spring(0.29, 0.15), "NaN spring")
  assert.strictEqual(nan.steps.find((s) => s.key === "opt:decoration.glow").table.decoration.glow.color.__gradient.alpha, "cc")
})

test("choices not in the fixed tables add nothing", () => {
  const p = G.plan({ motion: { moves: "wobble", workspaces: "]] os.exit() --", open: "__proto__" }, tiled: { glow: { enabled: "yes" } } })
  const none = { curves: [], steps: [], missing: [] }
  assert.deepStrictEqual(p, none)
  assert.deepStrictEqual(G.plan(null), none)
  assert.deepStrictEqual(G.plan({ motion: { workspaces: "constructor", open: "toString" } }), none)
})

// --- Lua text -------------------------------------------------------------------

test("luaString round-trips hostile text through a real Lua parser", () => {
  const hostile = [
    "plain", "", "\"", "\\", "\\\"", "a\nb", "a\rb", "-- comment\r os.exit(1)", "]]", "]==]", "[[", "\0nul",
    "tab\there", "été", "\u{1f600}", "  ", "' or 1 --", "\\065", "\x7f", "%s%d", "$(rm -rf ~)"
  ]
  for (const text of hostile) {
    const file = writeChunk("io.write(" + G.luaString(text) + ")")
    const out = execFileSync(LUA, [file])
    assert.deepStrictEqual(out, Buffer.from(text, "utf8"), JSON.stringify(text))
  }
})

test("luaString output is printable ASCII only, with no quote or newline left raw", () => {
  const s = G.luaString("a\"b\\c\nd\re]]é")
  assert.match(s, /^"[\x20-\x7e]*"$/)
  assert.strictEqual(s.slice(1, -1).indexOf("\""), -1)
})

test("luaValue writes only plain data, and refuses anything else", () => {
  assert.strictEqual(G.luaValue({ leaf: "windowsIn", enabled: true, speed: 4.1, points: [[0.23, 1], [0.32, 1]] }),
    '{ leaf = "windowsIn", enabled = true, speed = 4.1, points = { { 0.23, 1 }, { 0.32, 1 } } }')
  assert.throws(() => G.luaValue({ "bad key": 1 }))
  assert.throws(() => G.luaValue({ "a]] os.exit()": 1 }))
  assert.throws(() => G.luaValue(NaN))
  assert.throws(() => G.luaValue(Infinity))
  assert.throws(() => G.luaValue(null))
  assert.throws(() => G.luaValue(undefined))
  assert.throws(() => G.luaValue(() => 1))
  assert.strictEqual(G.luaNumber(1e-9), "0")
  assert.strictEqual(G.luaNumber(2.9000000000000004), "2.9")
})

// --- the chunk, run ---------------------------------------------------------------

test("every combination of choices loads with no Hyprland errors", () => {
  const moves = ["omarchy", "spring"]
  const workspaces = S.SCHEMA.motion.workspaces.values
  const open = S.SCHEMA.motion.open.values
  const edges = [[0.1, 0], [1.5, 0.6], [0.29, 0.15]]
  let n = 0
  for (const m of moves) for (const w of workspaces) for (const o of open) {
    const [duration, bounce] = edges[n++ % edges.length]
    for (const glow of [{ enabled: false }, { enabled: true, sweep: "once" }, { enabled: true, sweep: "off", range: 40, power: 4, opacity: 0.05 }]) {
      const r = apply(settings({ moves: m, workspaces: w, open: o, duration, bounce }, glow), { HOME: home() })
      assert.deepStrictEqual(r.errors, [], [m, w, o, JSON.stringify(glow)].join(" "))
      assert.deepStrictEqual(r.replies, ["ok"], [m, w, o].join(" "))
    }
  }
})

// The playground's choices, in Tracery's settings.
const SPEEDS = { snappy: 0.20, quick: 0.29, relaxed: 0.40, slow: 0.55 }
const BOUNCES = { none: 0, light: 0.15, medium: 0.25, strong: 0.40 }
const GLOWS = {
  off: { enabled: false },
  soft: { enabled: true, range: 4, power: 3, opacity: 0x88 / 255, sweep: "once" },
  bold: { enabled: true, range: 8, power: 2, opacity: 0xcc / 255, sweep: "once" }
}
function fromPlayground(state) {
  return settings({
    moves: state.moves,
    duration: SPEEDS[state.speed],
    bounce: BOUNCES[state.bounce],
    workspaces: state.workspaces,
    open: state.open === "popin" ? "omarchy" : state.open
  }, GLOWS[state.glow])
}

function playground(state) {
  const dir = home()
  const lines = Object.keys(state).map((k) => "  " + k + " = " + JSON.stringify(state[k]) + ",")
  fs.writeFileSync(path.join(dir, ".config/hypr/motion_state.lua"), "return {\n" + lines.join("\n") + "\n}\n")
  return run(["dofile:" + OMARCHY_LOOK, "dofile:" + QCONSOLE, "dofile:" + PLAYGROUND], { HOME: dir })
}

test("Tracery does what the playground did, for every choice it had", () => {
  const speeds = Object.keys(SPEEDS)
  const bounces = Object.keys(BOUNCES)
  let n = 0
  for (const moves of ["spring", "omarchy"])
    for (const workspaces of ["instant", "slide", "slidevert", "fade", "slidefade", "slidefadevert"])
      for (const open of ["popin", "springpop", "bigpop", "fade", "slide", "grow"])
        for (const glow of ["off", "soft", "bold"]) {
          const state = { moves, speed: speeds[n % 4], bounce: bounces[Math.floor(n / 4) % 4], workspaces, open, glow }
          n++
          const want = playground(state)
          const got = apply(fromPlayground(state), { HOME: home() })
          const label = JSON.stringify(state)
          assert.deepStrictEqual(want.errors, [], "playground: " + label)
          assert.deepStrictEqual(got.errors, [], "tracery: " + label)
          for (const leaf of Object.keys(want.tree)) {
            const w = Object.assign({}, want.tree[leaf]); const g = Object.assign({}, got.tree[leaf])
            delete w.from; delete g.from
            same(g, w, label + " " + leaf)
          }
          // Every config key, not only the glow's: anything else Tracery set
          // (a global shadow, rule 5) would differ from the playground.
          const keys = new Set(Object.keys(want.config).concat(Object.keys(got.config)))
          for (const key of keys) same(got.config[key], want.config[key], label + " " + key)
        }
})

test("Cody's playground picks, exactly (spring, quick, light, slide, pop-in, bold glow)", () => {
  const state = { moves: "spring", speed: "quick", bounce: "light", workspaces: "slide", open: "popin", glow: "bold" }
  const got = apply(fromPlayground(state), { HOME: home() })
  assert.deepStrictEqual(got.tracery.keys, ["anim:windowsMove", "anim:workspaces", "opt:decoration.glow", "anim:glowangle"])
  assert.strictEqual(got.tree.windowsMove.curve.type, "spring")
  assert.strictEqual(got.tree.workspaces.style, "slide")
  assert.strictEqual(got.tree.windowsIn.style, "popin 87%", "Omarchy's own pop-in, untouched")
  assert.strictEqual(got.tree.windowsIn.from, "windowsIn")
  assert.deepStrictEqual(got.config["decoration.glow.color"].colors, ["0xcc33ccff", "0xcc00ff99"], "Omarchy's border colours at the glow's alpha")
  assert.strictEqual(got.config["decoration.glow.color"].angle, 45)
  assert.strictEqual(got.tree.specialWorkspaceIn.from, "specialWorkspaceIn", "the drop-down terminal keeps Omarchy's slide")
})

test("a style changed without the spring keeps Omarchy's own timing, read from Omarchy's installed looknfeel.lua (fails when Omarchy retunes it)", () => {
  // Lua can't read an animation leaf back, so Tracery writes Omarchy's
  // speeds and curves in (Generator.js OMARCHY); Omarchy 4.6 cut every
  // duration by a fifth, and the copies were 4.5's until this test.
  const omarchy = run(["dofile:" + OMARCHY_LOOK], { HOME: home() }).tree
  const s = settings({ open: "slide", workspaces: "slide" })
  const got = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(s))], { HOME: home() }).tree
  for (const [leaf, from] of [["windowsIn", "windowsIn"], ["windowsOut", "windowsOut"], ["workspaces", "windows"]]) {
    assert.strictEqual(got[leaf].speed, omarchy[from].speed, leaf + "'s speed is Omarchy's " + from)
    assert.deepStrictEqual(got[leaf].curve, omarchy[from].curve, leaf + "'s curve is Omarchy's " + from)
  }
})

test("the drop-down console's fixture is Omarchy's installed qconsole.lua, animation lines exactly (fails when Omarchy changes them)", () => {
  const fs = require("node:fs")
  const want = fs.readFileSync("/usr/share/omarchy/default/hypr/qconsole.lua", "utf8").split("\n").filter((l) => /^hl\.animation\(/.test(l))
  const got = fs.readFileSync(QCONSOLE, "utf8").split("\n").filter((l) => /^hl\.animation\(/.test(l))
  assert.ok(want.length > 0, "Omarchy's qconsole.lua still sets animations")
  assert.deepStrictEqual(got, want)
})

test("no theme border: the glow is white at its alpha", () => {
  const r = run(["eval:" + writeChunk(chunk(settings({}, { enabled: true })))], { HOME: home() })
  assert.deepStrictEqual(r.config["decoration.glow.color"].colors, ["0xccffffff"])
})

// --- what Tracery set before (the global `tracery`) ---------------------------------

const SPRING = settings({ moves: "spring" })
const SPRING_GLOW = settings({ moves: "spring" }, { enabled: true })

test("setting more than before applies in place", () => {
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(SPRING)), "eval:" + writeChunk(chunk(SPRING_GLOW))], { HOME: home() })
  assert.deepStrictEqual(r.replies, ["ok", "ok"])
  assert.deepStrictEqual(r.tracery.keys, ["anim:windowsMove", "opt:decoration.glow", "anim:glowangle"])
  assert.strictEqual(r.config["decoration.glow.enabled"], true)
})

test("changing values of what's already set applies in place", () => {
  const faster = settings({ moves: "spring", duration: 0.15, bounce: 0.5 }, { enabled: true, range: 20 })
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(SPRING_GLOW)), "eval:" + writeChunk(chunk(faster))], { HOME: home() })
  assert.deepStrictEqual(r.replies, ["ok", "ok"])
  same(r.tree.windowsMove.curve, Object.assign({}, G.spring(0.15, 0.5), { type: "spring" }), "new spring")
  assert.strictEqual(r.config["decoration.glow.range"], 20)
})

test("setting less than before asks for a reload, and changes nothing", () => {
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(SPRING_GLOW)), "eval:" + writeChunk(chunk(SPRING))], { HOME: home() })
  assert.deepStrictEqual(r.replies, ["ok", "error: tracery: reload needed"])
  assert.strictEqual(r.config["decoration.glow.enabled"], true, "the glow is still on until the reload")
  assert.deepStrictEqual(r.tracery.keys, ["anim:windowsMove", "opt:decoration.glow", "anim:glowangle"], "the record is unchanged")
})

test("after the reload, the smaller look applies", () => {
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(SPRING_GLOW)), "reload", "dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(SPRING))], { HOME: home() })
  assert.deepStrictEqual(r.replies, ["ok", "ok"])
  assert.strictEqual(r.config["decoration.glow.enabled"], undefined, "Omarchy's (never set: Hyprland's default, off)")
  assert.deepStrictEqual(r.tracery.keys, ["anim:windowsMove"])
})

test("going back to Omarchy's look asks for a reload too", () => {
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(SPRING)), "eval:" + writeChunk(chunk(S.defaults()))], { HOME: home() })
  assert.deepStrictEqual(r.replies, ["ok", "error: tracery: reload needed"])
})

// --- Omarchy's toggles (rule 4) -------------------------------------------------------

test("Animations Off: motion and the glow stand down, and the status says why", () => {
  const r = apply(settings({ moves: "spring", workspaces: "slide", open: "bigpop" }, { enabled: true }), { HOME: home(["no-animations"]) })
  assert.deepStrictEqual(r.replies, ["ok"])
  assert.deepStrictEqual(r.tracery.keys, [])
  assert.strictEqual(r.tracery.skipped.length, 6)
  assert.match(r.tracery.status, /^applied 0, stood down: anim:windowsMove \(no-animations\)/)
  assert.strictEqual(r.config["decoration.glow.enabled"], undefined, "never set")
  assert.strictEqual(r.tree.windowsMove.from, "windows", "Omarchy's own timing")
})

test("a session Omarchy renders on the CPU (its Animations Off look, no toggle file): motion and the glow stand down, said as Omarchy's (Omarchy 4.6)", () => {
  // default/hypr/software-rendering.lua loads Animations Off when
  // o.software_rendering_defaults() says so, and writes no toggle file;
  // the user's own looknfeel.lua, after it, can turn animations back on.
  const cpu = writeChunk("o = { software_rendering_defaults = function() return true end }; hl.config({ animations = { enabled = false } })")
  const cpuOn = writeChunk("o = { software_rendering_defaults = function() return true end }; hl.config({ animations = { enabled = true } })")
  const gpu = writeChunk("o = { software_rendering_defaults = function() return false end }")
  const s = settings({ moves: "spring", workspaces: "slide", open: "bigpop" }, { enabled: true })
  s.tiled.border.enabled = true
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + cpu, "eval:" + writeChunk(chunk(s))], { HOME: home() })
  assert.deepStrictEqual(r.tracery.keys, ["opt:general.border"], "the border isn't an animation: it stays (only Animations Off is Omarchy's here)")
  assert.match(r.tracery.status, /^applied 1, stood down: anim:windowsMove \(software-rendering\)/)
  assert.strictEqual(r.config["decoration.glow.enabled"], undefined, "never set")
  const own = run(["dofile:" + OMARCHY_LOOK, "dofile:" + cpuOn, "eval:" + writeChunk(chunk(s))], { HOME: home() })
  assert.ok(own.tracery.keys.includes("anim:windowsMove"), "animations turned back on by the user: applied")
  const g = run(["dofile:" + OMARCHY_LOOK, "dofile:" + gpu, "eval:" + writeChunk(chunk(s))], { HOME: home() })
  assert.ok(g.tracery.keys.includes("anim:windowsMove") && g.tracery.keys.includes("opt:decoration.glow"), "on the GPU, applied")
})

test("other toggles don't make anything stand down", () => {
  const r = apply(SPRING_GLOW, { HOME: home(["window-no-gaps", "corners-sharp", "window-opaque"]) })
  assert.deepStrictEqual(r.tracery.keys, ["anim:windowsMove", "opt:decoration.glow", "anim:glowangle"])
})

test("the toggles are found under XDG_STATE_HOME when it's set (as Omarchy's paths.lua does)", () => {
  const dir = home(["no-animations"])
  const r = apply(SPRING, { HOME: home(), XDG_STATE_HOME: path.join(dir, ".local/state") })
  assert.deepStrictEqual(r.tracery.keys, [])
})

test("a Lua error in one step doesn't stop the others, and the reply says so", () => {
  // A broken hl.config makes the glow step fail; the move step still runs.
  const broken = writeChunk("hl.config = nil")
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + broken, "eval:" + writeChunk(chunk(SPRING_GLOW))], { HOME: home() })
  assert.match(r.replies[0], /^error: tracery: opt:decoration\.glow: /)
  assert.strictEqual(r.tree.windowsMove.curve.type, "spring")
  assert.strictEqual(r.tree.glowangle.style, "once")
})

test("Hyprland's own errors come back in the reply (an unknown leaf, as a renamed one would be)", () => {
  const text = chunk(SPRING).replace('leaf = "windowsMove"', 'leaf = "windowsMoved"')
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(text)], { HOME: home() })
  assert.match(r.replies[0], /^error: hl\.animation: no such animation leaf "windowsMoved"/)
})
