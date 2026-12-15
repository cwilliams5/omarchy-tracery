// Wobbly windows (Hyprland 0.57's decoration.wobble): the settings, the
// steps and rules the generator makes, the rule that makes a preset your
// own, and how long a wobble lasts, against the stand-in hl (0.57 and 0.56).
const test = require("node:test")
const assert = require("node:assert")
const path = require("node:path")
const { OMARCHY_LOOK, writeChunk, home, run, chunk } = require("./lib.js")
const G = require(path.join(__dirname, "..", "src", "Generator.js"))
const S = require(path.join(__dirname, "..", "src", "Settings.js"))
const L = require(path.join(__dirname, "..", "src", "Looks.js"))
const M = require(path.join(__dirname, "..", "src", "PanelModel.js"))

function wobbly(fields, apps) {
  const s = S.defaults()
  Object.assign(s.wobble, fields)
  if (apps) s.apps = apps
  return s
}
function apply(s, version, toggles) {
  return run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(s))], { HOME: home(toggles), STUB_HYPRLAND_VERSION: version || "0.57.2" })
}
function wobbleConfig(r) {
  const out = {}
  for (const k of ["enabled", "mesh", "mass", "stiffness", "damping", "intensity"]) out[k] = r.config["decoration.wobble." + k]
  return out
}
function near(a, b, where) { assert.ok(Math.abs(a - b) < 1e-3 * Math.max(1, Math.abs(b)), where + ": " + a + " vs " + b) }

test("off by default: nothing set, no steps", () => {
  assert.strictEqual(S.defaults().wobble.style, "off")
  assert.deepStrictEqual(G.plan(S.defaults()).steps, [])
})

test("each preset: the move spring's formula from its swing and bounce, its bend as Hyprland's intensity; Wobbly close to Hyprland's own default", () => {
  for (const id of ["subtle", "wobbly", "jelly"]) {
    const p = G.WOBBLE_PRESETS[id]
    const w = wobbleConfig(apply(wobbly({ style: id, swing: 0.9, bounce: 0.1, bend: 0.9 })))
    assert.strictEqual(w.enabled, true, id)
    assert.strictEqual(w.mass, 1, id)
    near(w.stiffness, Math.pow(2 * Math.PI / p.swing, 2), id + " stiffness")
    near(w.damping, 4 * Math.PI * (1 - p.bounce) / p.swing, id + " damping")
    near(w.intensity, p.bend, id + " intensity (the preset's, not the numbers in the file)")
  }
  const d = wobbleConfig(apply(wobbly({ style: "wobbly" })))
  assert.ok(Math.abs(d.stiffness - 200) < 5 && Math.abs(d.damping - 12) < 0.5 && d.intensity === 0.2, "close to Hyprland's 200, 12, 0.2")
  const j = wobbleConfig(apply(wobbly({ style: "jelly" })))
  assert.ok(Math.abs(j.stiffness - 150) < 3 && Math.abs(j.damping - 6) < 0.3 && j.intensity === 0.35, "close to the Jelly tried live: 150, 6, 0.35")
})

test("your own: the numbers in the file, clamped again (swing to 1 s, bounce to 0.8); the detail is the mesh", () => {
  const w = wobbleConfig(apply(wobbly({ style: "own", swing: 0.8, bounce: 0.5, bend: 0.6, detail: "finest" })))
  near(w.stiffness, Math.pow(2 * Math.PI / 0.8, 2), "stiffness")
  near(w.damping, 4 * Math.PI * 0.5 / 0.8, "damping")
  near(w.intensity, 0.6, "intensity")
  assert.strictEqual(w.mesh, 32)
  assert.strictEqual(wobbleConfig(apply(wobbly({ style: "jelly", detail: "smooth" }))).mesh, 20)
  assert.strictEqual(wobbleConfig(apply(wobbly({ style: "jelly" }))).mesh, 12)
  const step = G.plan(Object.assign(wobbly({ style: "own" }), { wobble: { style: "own", swing: 99, bounce: 3, bend: 7 } })).steps[0].table.decoration.wobble
  near(step.stiffness, Math.pow(2 * Math.PI, 2), "a swing over 1 s is 1 s")
  near(step.damping, 4 * Math.PI * 0.2, "a bounce over 0.8 is 0.8")
  near(step.intensity, 1, "a bend over 1 is 1")
  assert.ok(step.stiffness <= 1000 && step.damping <= 1000, "inside Hyprland's ranges")
  const fastest = G.plan(Object.assign(wobbly({ style: "own" }), { wobble: { style: "own", swing: 0.2, bounce: 0, bend: 0.05 } })).steps[0].table.decoration.wobble
  assert.ok(fastest.stiffness <= 1000, "the stiffest is inside Hyprland's 1000: " + fastest.stiffness)
})

test("how long it wobbles: Hyprland stops a point within 0.25 px; the label's number matches a damped spring's, and no setting wobbles past 5 s", () => {
  // The same spring, stepped as Hyprland does each frame (120 Hz), from a
  // 100 px bend until it stays within 0.25 px.
  function simulate(swing, bounce) {
    const k = Math.pow(2 * Math.PI / swing, 2), c = 4 * Math.PI * (1 - bounce) / swing
    let x = 100, v = 0, t = 0, last = 0
    const dt = 1 / 120
    while (t < 30) {
      v += (-k * x - c * v) * dt; x += v * dt; t += dt
      if (Math.abs(x) > 0.25) last = t
    }
    return last
  }
  for (const [swing, bounce] of [[0.36, 0.36], [0.44, 0.58], [0.51, 0.76], [0.2, 0], [1, 0.8], [1, 0], [0.2, 0.8]]) {
    const label = G.wobbleLasts(swing, bounce), real = simulate(swing, bounce)
    assert.ok(label <= real * 1.35 && label >= real * 0.6, swing + "/" + bounce + ": label " + label.toFixed(2) + " s, spring " + real.toFixed(2) + " s")
    assert.ok(real < 5.5, swing + "/" + bounce + " wobbles " + real.toFixed(1) + " s")
  }
  assert.match(M.lasts(G.wobbleLasts(0.51, 0.76)), /^wobbles about 2\.0 s$/)
})

test("tiled and floating apart: a no_wobble rule by the window's own state; none while both wobble", () => {
  const both = apply(wobbly({ style: "jelly" }))
  assert.deepStrictEqual(both.tracery.keys, ["opt:decoration.wobble"])
  const tiledOff = apply(wobbly({ style: "jelly", tiled: false }))
  assert.deepStrictEqual(tiledOff.rules["tracery-wobble-tiled"], { match: { float: false }, effects: [{ no_wobble: true }] })
  const floatingOff = apply(wobbly({ style: "jelly", floating: false }))
  assert.deepStrictEqual(floatingOff.rules["tracery-wobble-floating"], { match: { float: true }, effects: [{ no_wobble: true }] })
})

test("an app that never wobbles, or never animates (Hyprland feeds its one jump to the wobble too): a rule of its own, only while wobble is on", () => {
  const apps = [{ class: "mpv", open: "same", animate: true, dim: false, wobble: false }, { class: "steam", open: "same", animate: false, dim: true, wobble: true }]
  const r = apply(wobbly({ style: "subtle" }, apps))
  assert.deepStrictEqual(r.rules["tracery-app-wobble-0"].effects, [{ no_wobble: true }])
  assert.deepStrictEqual(r.rules["tracery-app-0"].effects, [{ no_dim: true }], "the app's own rule has no no_wobble")
  assert.deepStrictEqual(r.rules["tracery-app-wobble-1"].effects, [{ no_wobble: true }], "never animates: never wobbles")
  const off = G.plan(wobbly({ style: "off" }, apps)).steps.map((s) => s.key)
  assert.deepStrictEqual(off, ["rule:app-0", "rule:app-1"], "no wobble rule while wobble is off")
})

test("Animations Off (or Omarchy's CPU-rendered look): wobble and its rules stand down", () => {
  const r = apply(wobbly({ style: "jelly", tiled: false }, [{ class: "mpv", wobble: false }]), "0.57.2", ["no-animations"])
  assert.deepStrictEqual(r.tracery.keys, [])
  assert.match(r.tracery.status, /stood down: opt:decoration\.wobble \(no-animations\)/)
  assert.strictEqual(r.config["decoration.wobble.enabled"], undefined)
})

test("Hyprland 0.56 (Omarchy 4.5): wobble isn't there: said, nothing set (no rule 0.56 would refuse), the rest of the look applies", () => {
  const s = wobbly({ style: "jelly", tiled: false, floating: false }, [{ class: "mpv", dim: false, wobble: false }])
  s.motion.moves = "spring"
  const r = apply(s, "0.56.2")
  assert.deepStrictEqual(r.replies, ["ok"])
  assert.deepStrictEqual(r.errors, [], "nothing Hyprland 0.56 refuses")
  assert.deepStrictEqual(r.tracery.keys, ["anim:windowsMove", "rule:app-0"])
  assert.match(r.tracery.status, /not in this Hyprland: opt:decoration\.wobble \(no decoration\.wobble\.enabled\), rule:wobble-tiled \(needs Hyprland 0\.57\.0\), rule:wobble-floating \(needs Hyprland 0\.57\.0\), rule:app-wobble-0 \(needs Hyprland 0\.57\.0\)/)
})

test("wearing a look keeps the wobble (it isn't motion, tiled or floating), as it keeps the apps", () => {
  const data = { version: 1, wobble: { style: "jelly", tiled: false }, motion: { moves: "spring" } }
  const worn = L.wear(data, "glide")
  assert.ok(worn.ok)
  assert.deepStrictEqual(worn.data.wobble, { style: "jelly", tiled: false })
  assert.strictEqual(L.SECTIONS.indexOf("wobble"), -1)
})

test("tracery.json: a style it doesn't know, or a number out of range, is a problem and keeps the default", () => {
  const r = S.read(JSON.stringify({ wobble: { style: "spaghetti", bounce: 0.9, swing: 0.5 }, apps: [{ class: "mpv", wobble: "no" }] }))
  assert.strictEqual(r.settings.wobble.style, "off")
  assert.strictEqual(r.settings.wobble.bounce, 0.58)
  assert.strictEqual(r.settings.wobble.swing, 0.5)
  assert.strictEqual(r.problems.length, 3)
  assert.strictEqual(S.read('{"apps": [{"class": "mpv"}]}').settings.apps[0].wobble, true)
})

test("the panel's choices and the schema are the generator's", () => {
  assert.deepStrictEqual(M.WOBBLE.map((o) => o.value), S.SCHEMA.wobble.style.values)
  assert.deepStrictEqual(M.WOBBLE_DETAIL.map((o) => o.value), Object.keys(G.WOBBLE_DETAIL))
  assert.deepStrictEqual(S.SCHEMA.wobble.detail.values, Object.keys(G.WOBBLE_DETAIL))
  for (const id of Object.keys(G.WOBBLE_PRESETS)) {
    assert.ok(S.SCHEMA.wobble.style.values.includes(id), id)
    for (const k of ["swing", "bounce", "bend"]) {
      const f = S.SCHEMA.wobble[k], v = G.WOBBLE_PRESETS[id][k]
      assert.ok(v >= f.min && v <= f.max, id + " " + k + " inside the schema's range")
    }
  }
})

// --- a preset becoming your own (Generator.wobbleEdits, used by every save) --------

test("a number set while a preset is on: your own, from the preset's numbers, the set one changed; a slider shows the preset's numbers", () => {
  assert.deepStrictEqual(G.wobbleEdits({ style: "jelly" }, [["wobble.bend", 0.5]]),
    [["wobble.style", "own"], ["wobble.swing", 0.51], ["wobble.bounce", 0.76], ["wobble.bend", 0.5]])
  assert.deepStrictEqual(G.wobbleEdits({ style: "subtle" }, [["wobble.style", "own"]]),
    [["wobble.style", "own"], ["wobble.swing", 0.36], ["wobble.bounce", 0.36], ["wobble.bend", 0.12]], "\"Your own\" picked on a preset")
  assert.strictEqual(G.wobbleShown({ style: "jelly", bounce: 0.1 }, "bounce"), 0.76)
  assert.strictEqual(G.wobbleShown({ style: "own", bounce: 0.1 }, "bounce"), 0.1)
})

test("anything else is saved as it is: your own already, wobble off (a slider saved after picking Off doesn't turn it back on), other settings", () => {
  assert.deepStrictEqual(G.wobbleEdits({ style: "own", swing: 0.3 }, [["wobble.swing", 0.9]]), [["wobble.swing", 0.9]])
  assert.deepStrictEqual(G.wobbleEdits({ style: "off" }, [["wobble.bend", 0.5]]), [["wobble.bend", 0.5]])
  assert.deepStrictEqual(G.wobbleEdits(undefined, [["wobble.bend", 0.5]]), [["wobble.bend", 0.5]], "no wobble section: off")
  assert.deepStrictEqual(G.wobbleEdits({ style: "jelly" }, [["motion.moves", "spring"]]), [["motion.moves", "spring"]])
  assert.deepStrictEqual(G.wobbleEdits({ style: "jelly" }, [["wobble.style", "off"]]), [["wobble.style", "off"]])
  // Every change it makes is one Settings accepts, in order.
  let data = {}
  for (const [p, v] of G.wobbleEdits({ style: "jelly" }, [["wobble.bend", 0.5]])) {
    const r = S.withChange(data, p, v)
    assert.ok(r.ok, p)
    data = r.data
  }
  assert.deepStrictEqual(data.wobble, { style: "own", swing: 0.51, bounce: 0.76, bend: 0.5 })
})

test("a Hyprland with wobble but without one of its options (a rename): said, not set", () => {
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(wobbly({ style: "jelly" })))], { HOME: home(), STUB_HYPRLAND_VERSION: "0.57.2", STUB_HIDE_OPTIONS: "decoration.wobble.mass" })
  assert.deepStrictEqual(r.errors, [])
  assert.match(r.tracery.status, /not in this Hyprland: opt:decoration\.wobble \(no decoration\.wobble\.mass\)/)
})
