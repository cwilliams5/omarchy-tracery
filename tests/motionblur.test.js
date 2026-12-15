// Motion blur (Hyprland's decoration.motion_blur, 0.56 and later): the
// setting, the one step the generator makes, against the stand-in hl.
const test = require("node:test")
const assert = require("node:assert")
const path = require("node:path")
const { OMARCHY_LOOK, writeChunk, home, run, chunk } = require("./lib.js")
const G = require(path.join(__dirname, "..", "src", "Generator.js"))
const S = require(path.join(__dirname, "..", "src", "Settings.js"))
const L = require(path.join(__dirname, "..", "src", "Looks.js"))
const M = require(path.join(__dirname, "..", "src", "PanelModel.js"))

function blurred(fields) {
  const s = S.defaults()
  Object.assign(s.motion_blur, fields)
  return s
}
function apply(s, env, toggles) {
  return run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(s))], Object.assign({ HOME: home(toggles) }, env || {}))
}

test("off by default: nothing set, no steps", () => {
  assert.strictEqual(S.defaults().motion_blur.enabled, false)
  assert.deepStrictEqual(G.plan(S.defaults()).steps, [])
})

test("on: Hyprland's own 7 copies; the detail draws 16 or 32", () => {
  const r = apply(blurred({ enabled: true }))
  assert.deepStrictEqual(r.tracery.keys, ["opt:decoration.motion_blur"])
  assert.strictEqual(r.config["decoration.motion_blur.enabled"], true)
  assert.strictEqual(r.config["decoration.motion_blur.samples"], 7)
  assert.strictEqual(apply(blurred({ enabled: true, detail: "smooth" })).config["decoration.motion_blur.samples"], 16)
  assert.strictEqual(apply(blurred({ enabled: true, detail: "finest" })).config["decoration.motion_blur.samples"], 32)
})

test("Hyprland 0.56 has it too (no version needed); a Hyprland without it: said, nothing set", () => {
  assert.deepStrictEqual(apply(blurred({ enabled: true }), { STUB_HYPRLAND_VERSION: "0.56.2" }).tracery.keys, ["opt:decoration.motion_blur"])
  const r = apply(blurred({ enabled: true }), { STUB_HIDE_OPTIONS: "decoration.motion_blur.enabled,decoration.motion_blur.samples" })
  assert.deepStrictEqual(r.tracery.keys, [])
  assert.match(r.tracery.status, /not in this Hyprland: opt:decoration\.motion_blur \(no decoration\.motion_blur\.enabled\)/)
})

test("Animations Off (or Omarchy's CPU-rendered look): it stands down", () => {
  const r = apply(blurred({ enabled: true }), {}, ["no-animations"])
  assert.deepStrictEqual(r.tracery.keys, [])
  assert.match(r.tracery.status, /stood down: opt:decoration\.motion_blur \(no-animations\)/)
})

test("wearing a look keeps it (its own section)", () => {
  const worn = L.wear({ version: 1, motion_blur: { enabled: true, detail: "finest" } }, "calm")
  assert.ok(worn.ok)
  assert.deepStrictEqual(worn.data.motion_blur, { enabled: true, detail: "finest" })
})

test("tracery.json: a detail it doesn't know is a problem and keeps the default; the panel offers the generator's steps", () => {
  const r = S.read(JSON.stringify({ motion_blur: { enabled: true, detail: "max" } }))
  assert.strictEqual(r.settings.motion_blur.detail, "standard")
  assert.strictEqual(r.problems.length, 1)
  assert.deepStrictEqual(M.BLUR_DETAIL.map((o) => o.value), Object.keys(G.BLUR_DETAIL))
  assert.deepStrictEqual(S.SCHEMA.motion_blur.detail.values, Object.keys(G.BLUR_DETAIL))
})
