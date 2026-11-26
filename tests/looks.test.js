// Tests for Looks.js: the shipped looks, wearing one, cycling, undo.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const path = require("node:path")
const L = require(path.join(__dirname, "..", "Looks.js"))
const S = require(path.join(__dirname, "..", "Settings.js"))
const G = require(path.join(__dirname, "..", "Generator.js"))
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

test("next cycles through the looks, and starts at the first from anything else", () => {
  assert.strictEqual(L.next("omarchy"), "spring")
  assert.strictEqual(L.next("calm"), "omarchy")
  assert.strictEqual(L.next(""), "omarchy")
  assert.strictEqual(L.next("custom"), "omarchy")
})

test("undo puts back exactly the sections a look replaced", () => {
  const before = { _mine: 1, apps: [{ class: "vlc" }], motion: { open: "grow" }, look: "calm" }
  const saved = L.sections(before)
  const worn = L.wear(before, "lively").data
  worn.apps.push({ class: "added later" })
  const back = L.restore(worn, saved)
  assert.deepStrictEqual(back, { _mine: 1, apps: [{ class: "vlc" }, { class: "added later" }], motion: { open: "grow" }, look: "calm" })
  assert.deepStrictEqual(L.restore({ motion: {}, look: "x" }, L.sections({})), {}, "nothing before: nothing after")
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
