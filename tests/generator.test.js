// Tests for Generator.js. The Lua it writes runs here in a real Lua (the 5.5
// Hyprland links) against a stand-in for Hyprland's `hl` API
// (tests/lua/hl_stub.lua), on top of Omarchy's own looknfeel.lua, and is
// compared with what the playground (docs/research/playground/motion.lua)
// produces for the same choices.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { execFileSync } = require("node:child_process")
const G = require(path.join(__dirname, "..", "Generator.js"))
const S = require(path.join(__dirname, "..", "Settings.js"))

const repo = path.join(__dirname, "..")
const LUA = ["lua5.5", "lua"].find((bin) => {
  try { execFileSync(bin, ["-v"], { stdio: "ignore" }); return true } catch (e) { return false }
})
const OMARCHY_LOOK = "/usr/share/omarchy/default/hypr/looknfeel.lua"
const QCONSOLE = path.join(__dirname, "lua/omarchy_qconsole_anims.lua")
const PLAYGROUND = path.join(repo, "docs/research/playground/motion.lua")
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "tracery-gen-"))
process.on("exit", () => fs.rmSync(scratch, { recursive: true, force: true }))

let counter = 0
function writeChunk(text) {
  const file = path.join(scratch, "chunk" + (counter++) + ".lua")
  fs.writeFileSync(file, text)
  return file
}

// A HOME with the given Omarchy toggles switched on.
function home(toggles) {
  const dir = path.join(scratch, "home" + (counter++))
  fs.mkdirSync(path.join(dir, ".local/state/omarchy/toggles/hypr"), { recursive: true })
  fs.mkdirSync(path.join(dir, ".config/hypr"), { recursive: true })
  for (const name of toggles || []) fs.writeFileSync(path.join(dir, ".local/state/omarchy/toggles/hypr", name + ".lua"), "-- on\n")
  return dir
}

function run(args, env) {
  const out = execFileSync(LUA, [path.join(__dirname, "lua/run.lua")].concat(args), {
    encoding: "utf8",
    env: Object.assign({}, process.env, { XDG_STATE_HOME: "" }, env || {})
  })
  return JSON.parse(out)
}

function settings(motion, glow) {
  const s = S.defaults()
  Object.assign(s.motion, motion || {})
  Object.assign(s.tiled.glow, glow || {})
  return s
}

function chunk(s) { return G.chunk(s, { version: "0.1.0" }) }

// Tracery's chunk on top of Omarchy's look.
function apply(s, env) {
  return run(["dofile:" + OMARCHY_LOOK, "dofile:" + QCONSOLE, "eval:" + writeChunk(chunk(s))], env)
}

function close(a, b) { return Math.abs(a - b) <= 1e-4 * Math.max(1, Math.abs(a), Math.abs(b)) }

// Deep equality with a tolerance for numbers (the chunk rounds to 6 places).
function same(a, b, where) {
  if (typeof a === "number" && typeof b === "number") {
    assert.ok(close(a, b), where + ": " + a + " vs " + b)
    return
  }
  if (a && b && typeof a === "object" && typeof b === "object") {
    const keys = new Set(Object.keys(a).concat(Object.keys(b)))
    for (const key of keys) same(a[key], b[key], where + "." + key)
    return
  }
  assert.deepStrictEqual(a, b, where)
}

// --- plan ---------------------------------------------------------------------

test("the defaults set nothing at all (Omarchy's look)", () => {
  const p = G.plan(S.defaults())
  assert.deepStrictEqual(p, { curves: [], steps: [] })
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
  const glow = p.steps.find((s) => s.kind === "glow")
  assert.deepStrictEqual([glow.range, glow.power, glow.alpha], [40, 1, "ff"])
  const nan = G.plan(settings({ moves: "spring", duration: NaN, bounce: Infinity }, { enabled: true, opacity: NaN }))
  same(nan.curves.find((c) => c.name === "traceryMove").spec, G.spring(0.29, 0.15), "NaN spring")
  assert.strictEqual(nan.steps.find((s) => s.kind === "glow").alpha, "cc")
})

test("choices not in the fixed tables add nothing", () => {
  const p = G.plan({ motion: { moves: "wobble", workspaces: "]] os.exit() --", open: "__proto__" }, tiled: { glow: { enabled: "yes" } } })
  assert.deepStrictEqual(p, { curves: [], steps: [] })
  assert.deepStrictEqual(G.plan(null), { curves: [], steps: [] })
  assert.deepStrictEqual(G.plan({ motion: { workspaces: "constructor", open: "toString" } }), { curves: [], steps: [] })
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
          for (const key of Object.keys(want.config).filter((k) => k.startsWith("decoration.glow"))) {
            same(got.config[key], want.config[key], label + " " + key)
          }
          assert.strictEqual(Object.keys(got.config).filter((k) => k.startsWith("decoration.glow")).length,
            Object.keys(want.config).filter((k) => k.startsWith("decoration.glow")).length, label + " glow keys")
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
