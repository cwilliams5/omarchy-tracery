// Tests for Looks.js: the shipped looks, wearing one, cycling.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const path = require("node:path")
const L = require(path.join(__dirname, "..", "src", "Looks.js"))
const S = require(path.join(__dirname, "..", "src", "Settings.js"))
const G = require(path.join(__dirname, "..", "src", "Generator.js"))
const { home, run, chunk, OMARCHY_LOOK, writeChunk } = require("./lib.js")

test("every shipped look is valid settings, loads in Hyprland with no errors, and has a name and a description", () => {
  const ids = new Set()
  for (const look of L.LOOKS) {
    assert.match(look.id, /^[a-z]+$/)
    assert.ok(!ids.has(look.id), "unique id " + look.id)
    ids.add(look.id)
    assert.ok(look.name && look.description, look.id)
    const worn = L.wear({}, look.id)
    const read = S.read(S.serialize(worn.data))
    assert.deepStrictEqual(read.problems, [], look.id)
    assert.deepStrictEqual(read.notes, [], look.id)
    const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(read.settings))], { HOME: home() })
    assert.deepStrictEqual(r.errors, [], look.id)
    assert.deepStrictEqual(r.replies, ["ok"], look.id)
  }
  assert.deepStrictEqual([...ids], ["omarchy", "spring", "glide", "lively", "calm"])
})

test("Omarchy's look sets nothing at all", () => {
  const worn = L.wear({ motion: { moves: "spring" }, tiled: { glow: { enabled: true } }, floating: { dim: { same: false } } }, "omarchy")
  assert.deepStrictEqual(worn.data, { look: "omarchy" })
  assert.deepStrictEqual(G.plan(S.read(S.serialize(worn.data)).settings).steps, [])
})

test("wearing a look replaces motion and decoration, keeps the apps and unknown keys", () => {
  const data = { _mine: 1, apps: [{ class: "mpv", dim: false }], motion: { moves: "omarchy", open: "grow" }, tiled: { border: { enabled: true } } }
  const worn = L.wear(data, "spring")
  assert.strictEqual(worn.ok, true)
  assert.deepStrictEqual(worn.data, { _mine: 1, apps: [{ class: "mpv", dim: false }], motion: { moves: "spring", duration: 0.29, bounce: 0.15, workspaces: "slide" }, look: "spring" })
  assert.deepStrictEqual(data.motion, { moves: "omarchy", open: "grow" }, "the original isn't changed")
})

test("an unknown look is refused, naming the ones there are", () => {
  for (const id of ["nope", "", "__proto__", "constructor", null]) {
    const r = L.wear({}, id)
    assert.strictEqual(r.ok, false, String(id))
    assert.match(r.why, /omarchy, spring, glide, lively, calm/)
  }
})

test("next cycles through the looks; from settings of one's own it starts at Spring, not Omarchy (R7-F1)", () => {
  assert.strictEqual(L.next("omarchy"), "spring")
  assert.strictEqual(L.next("calm"), "omarchy")
  assert.strictEqual(L.next(""), "spring")
  assert.strictEqual(L.next("custom"), "spring")
})

test("a look's name counts only while the settings are that look (R4-F8)", () => {
  const worn = L.wear({ apps: [] }, "lively").data
  assert.strictEqual(L.wornLook(worn), "lively")
  const edited = JSON.parse(JSON.stringify(worn))
  edited.motion.duration = 0.5
  assert.strictEqual(L.wornLook(edited), "", "edited by hand: no longer the look")
  assert.strictEqual(L.wornLook({ look: "lively" }), "", "a name with none of its settings")
  assert.strictEqual(L.wornLook({ look: "sparkly", motion: {} }), "", "a name that isn't a look")
  assert.strictEqual(L.wornLook(L.wear({ motion: { open: "grow" } }, "omarchy").data), "omarchy")
})

test("settings of one's own: something set in a look's sections, no look worn (a look over them copies them first)", () => {
  assert.strictEqual(L.ownSettings({ motion: { open: "grow" } }), true)
  assert.strictEqual(L.ownSettings({ tiled: { glow: { range: 9 } }, apps: [] }), true)
  assert.strictEqual(L.ownSettings(L.wear({}, "lively").data), false, "a look worn")
  const edited = L.wear({}, "lively").data
  edited.motion.duration = 0.5
  assert.strictEqual(L.ownSettings(edited), true, "a look nudged is one's own again")
  assert.strictEqual(L.ownSettings({ motion: {}, tiled: {} }), false, "empty sections")
  assert.strictEqual(L.ownSettings({ apps: [{ class: "x" }], wobble: { style: "jelly" } }), false, "only what a look keeps")
  assert.strictEqual(L.ownSettings(null), false)
  assert.strictEqual(L.ownSettings({ motion: null }), false)
})

test("no shipped look animates forever (rule 6): every sweep is once or off", () => {
  for (const look of L.LOOKS) {
    const settings = S.read(S.serialize(L.wear({}, look.id).data)).settings
    for (const kind of ["tiled", "floating"]) {
      for (const part of ["glow", "border"]) {
        assert.notStrictEqual(settings[kind][part].sweep, "loop", look.id + " " + kind + "." + part)
      }
    }
    const text = require("./lib.js").chunk(settings)
    assert.ok(!/"loop"|\\108\\111\\111\\112/.test(text), look.id + ": no loop style in its Lua")
  }
})
