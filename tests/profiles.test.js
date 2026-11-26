// Tests for profiles (the user's own looks): Looks.js's profile functions
// and Settings.js's checks on them.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const path = require("node:path")
const L = require(path.join(__dirname, "..", "Looks.js"))
const S = require(path.join(__dirname, "..", "Settings.js"))
const { home, run, chunk, OMARCHY_LOOK, writeChunk } = require("./lib.js")

const MINE = { _keep: 1, apps: [{ class: "mpv", dim: false }], motion: { moves: "spring", duration: 0.5 }, tiled: { glow: { enabled: true, colors: ["red"] } } }

function clean(data) {
  const r = S.read(S.serialize(data))
  assert.deepStrictEqual(r.problems, [], JSON.stringify(data))
  return r
}

test("save a profile: the look sections as set, marked worn; apps and unknown keys untouched", () => {
  const r = L.saveProfile(MINE, "Evening")
  assert.strictEqual(r.ok, true)
  assert.deepStrictEqual(r.data.profiles, [{ name: "Evening", motion: { moves: "spring", duration: 0.5 }, tiled: { glow: { enabled: true, colors: ["red"] } } }])
  assert.strictEqual(r.data.profile, "Evening")
  assert.strictEqual(r.data._keep, 1)
  assert.deepStrictEqual(r.data.apps, MINE.apps)
  assert.deepStrictEqual(MINE.profiles, undefined, "the original isn't changed")
  clean(r.data)
  // Saving again under the same name replaces it, in place.
  const again = L.saveProfile(Object.assign({}, r.data, { motion: { moves: "omarchy" } }), "Evening")
  assert.deepStrictEqual(again.data.profiles.map((p) => p.name), ["Evening"])
  assert.deepStrictEqual(again.data.profiles[0].motion, { moves: "omarchy" })
})

test("a profile's name: one line, 1 to 40 characters, no spaces at the ends", () => {
  for (const bad of ["", " Evening", "Evening ", "a\nb", "a\rb", "x".repeat(41), 7, null]) {
    assert.strictEqual(L.saveProfile(MINE, bad).ok, false, JSON.stringify(bad))
  }
  assert.strictEqual(L.saveProfile(MINE, "x".repeat(40)).ok, true)
  assert.strictEqual(L.saveProfile(MINE, "Café \"night\" ]] --").ok, true, "any printable text is a name")
})

test("at most 20 profiles; replacing one is still allowed when full", () => {
  let data = {}
  for (let i = 0; i < 20; i++) data = L.saveProfile(data, "p" + i).data
  assert.match(L.saveProfile(data, "one more").why, /already 20/)
  assert.strictEqual(L.saveProfile(data, "p3").ok, true)
  clean(data)
})

test("wear a profile: its sections replace the look's, the shipped look's name goes", () => {
  const saved = L.saveProfile(MINE, "Evening").data
  const worn = L.wear(saved, "calm").data
  assert.strictEqual(worn.look, "calm")
  assert.strictEqual(worn.profile, undefined, "wearing a look drops the profile's name")
  const back = L.wearProfile(worn, "Evening")
  assert.strictEqual(back.ok, true)
  assert.deepStrictEqual(back.data.motion, MINE.motion)
  assert.deepStrictEqual(back.data.tiled, MINE.tiled)
  assert.strictEqual(back.data.floating, undefined, "a section the profile doesn't hold goes back to Omarchy's")
  assert.strictEqual(back.data.look, undefined)
  assert.strictEqual(back.data.profile, "Evening")
  assert.match(L.wearProfile(worn, "Nope").why, /no profile/)
})

test("the user's own settings are kept before a look replaces them; a worn look or profile isn't 'own'", () => {
  assert.strictEqual(L.ownSettings(MINE), true)
  const kept = L.keepOwn(MINE)
  assert.strictEqual(kept.kept, true)
  assert.deepStrictEqual(kept.data.profiles[0], { name: L.KEPT, motion: MINE.motion, tiled: MINE.tiled })
  assert.strictEqual(L.keepOwn(L.wear(MINE, "calm").data).kept, false, "a look as worn is no one's own")
  assert.strictEqual(L.keepOwn(L.saveProfile(MINE, "E").data).kept, false, "nor a saved profile")
  assert.strictEqual(L.keepOwn({ apps: [] }).kept, false, "nothing set, nothing to keep")
  // Kept again later: the one kept slot is replaced, not added to.
  const twice = L.keepOwn(Object.assign({}, kept.data, { motion: { moves: "omarchy", open: "fade" } }))
  assert.deepStrictEqual(twice.data.profiles.filter((p) => p.name === L.KEPT).length, 1)
  assert.deepStrictEqual(twice.data.profiles[0].motion, { moves: "omarchy", open: "fade" })
})

test("delete a profile; deleting the worn one drops its name too", () => {
  const data = L.saveProfile(L.saveProfile(MINE, "A").data, "B").data
  const r = L.deleteProfile(data, "B")
  assert.deepStrictEqual(r.data.profiles.map((p) => p.name), ["A"])
  assert.strictEqual(r.data.profile, undefined)
  assert.strictEqual(L.deleteProfile(r.data, "A").data.profiles, undefined, "the last one takes the list with it")
  assert.strictEqual(L.deleteProfile(data, "Z").ok, false)
})

test("export then import: the same profile back, under a free name", () => {
  const data = L.saveProfile(MINE, "Evening").data
  const text = L.exportText(data, "Evening").text
  assert.strictEqual(JSON.parse(text)["tracery-profile"], 1)
  const r = L.importText(data, text, S.readProfile)
  assert.strictEqual(r.ok, true)
  assert.strictEqual(r.name, "Evening 2", "a taken name gets a number")
  assert.deepStrictEqual(r.data.profiles[1], Object.assign({}, data.profiles[0], { name: "Evening 2" }))
  clean(r.data)
  const into = L.importText({}, text, S.readProfile)
  assert.strictEqual(into.name, "Evening")
  // A name at the limit stays within it with its number.
  const long = L.exportText(L.saveProfile(MINE, "y".repeat(40)).data, "y".repeat(40)).text
  const r2 = L.importText(L.saveProfile(MINE, "y".repeat(40)).data, long, S.readProfile)
  assert.strictEqual(r2.name, "y".repeat(38) + " 2")
})

test("import refuses anything that isn't a good Tracery profile, and changes nothing", () => {
  const data = L.saveProfile(MINE, "Evening").data
  const bad = [
    "", "   ", "not json", "[]", "null", "{}",
    JSON.stringify({ name: "x", motion: {} }),
    JSON.stringify({ "tracery-profile": 2, name: "x" }),
    JSON.stringify({ "tracery-profile": 1, name: "x\ny" }),
    JSON.stringify({ "tracery-profile": 1, name: "x", motion: { moves: "warp" } }),
    JSON.stringify({ "tracery-profile": 1, name: "x", tiled: { glow: { colors: ["#zzzzzz"] } } }),
    JSON.stringify({ "tracery-profile": 1, name: "x", tiled: "glow" }),
    JSON.stringify({ "tracery-profile": 1, name: "x", motion: { moves: "spring" } }) + " ".repeat(L.MAX_IMPORT)
  ]
  for (const text of bad) {
    const r = L.importText(data, text, S.readProfile)
    assert.strictEqual(r.ok, false, text.slice(0, 60))
    assert.ok(r.why.length > 0)
  }
  let full = {}
  for (let i = 0; i < 20; i++) full = L.saveProfile(full, "p" + i).data
  assert.match(L.importText(full, L.exportText(data, "Evening").text, S.readProfile).why, /already 20/)
})

test("a profile in tracery.json is checked like the settings: a bad one is a problem, never worn", () => {
  const r = S.read(JSON.stringify({ profiles: [{ name: "Good", motion: { moves: "spring" } }, { name: "Bad", tiled: { glow: { range: 999 } } }, { name: "Good" }] }))
  assert.deepStrictEqual(r.settings.profiles.map((p) => p.name), ["Good"])
  assert.strictEqual(r.problems.length, 2)
  // A bad edit keeps the last good list (and pauses saving).
  const later = S.read(JSON.stringify({ profiles: "oops" }), r.settings)
  assert.deepStrictEqual(later.settings.profiles.map((p) => p.name), ["Good"])
  assert.strictEqual(later.problems.length, 1)
})

test("every worn profile loads in Hyprland with no errors", () => {
  let data = L.saveProfile(MINE, "Evening").data
  data = L.saveProfile(Object.assign({}, data, { floating: { border: { same: false, width: 3 } }, motion: { moves: "spring", workspaces: "slidefade" } }), "Busy").data
  for (const name of ["Evening", "Busy"]) {
    const worn = clean(L.wearProfile(data, name).data)
    const out = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(worn.settings))], { HOME: home() })
    assert.deepStrictEqual(out.errors, [], name)
    assert.deepStrictEqual(out.replies, ["ok"], name)
  }
})

test("with 20 profiles saved, settings of one's own are still kept before a look replaces them (R3-L3)", () => {
  let data = {}
  for (let i = 0; i < 20; i++) data = L.saveProfile(data, "p" + i).data
  data = Object.assign({}, data, { profile: undefined, motion: { moves: "spring", duration: 0.8 } })
  delete data.profile
  const kept = L.keepOwn(data)
  assert.strictEqual(kept.kept, true)
  const worn = L.wear(kept.data, "calm").data
  assert.strictEqual(worn.profiles.length, 21)
  assert.deepStrictEqual(worn.profiles[20], { name: L.KEPT, motion: { moves: "spring", duration: 0.8 } })
  clean(worn)
  // The user's own count stays at 20.
  assert.match(L.saveProfile(worn, "one more").why, /already 20/)
})

test("an imported profile brings nothing Tracery doesn't use into the file", () => {
  const text = JSON.stringify({ "tracery-profile": 1, name: "Shared", motion: { moves: "spring", their_note: "x" }, tiled: { glow: { enabled: true, secret: 1 } }, extra: { a: 1 } })
  const r = L.importText({}, text, S.readProfile)
  assert.strictEqual(r.ok, true)
  assert.deepStrictEqual(r.data.profiles[0], { name: "Shared", motion: { moves: "spring" }, tiled: { glow: { enabled: true } } })
  const read = S.read(S.serialize(r.data))
  assert.deepStrictEqual(read.notes, [])
})

test("wearing the kept settings over settings of one's own swaps them: neither is lost (R3-G2)", () => {
  const A = { motion: { moves: "spring", duration: 0.8, bounce: 0.4 } }
  // Tune by hand (A), pick Spring: A is kept.
  let r = L.wearKeeping(A, "spring")
  assert.strictEqual(r.kept, true)
  // Nudge a setting: it's one's own again (the look's name dropped).
  const nudged = JSON.parse(JSON.stringify(r.data))
  nudged.motion.duration = 0.33
  delete nudged.look
  // Back to the kept settings: A is worn, the nudged ones kept.
  r = L.wearProfileKeeping(nudged, L.KEPT)
  assert.strictEqual(r.ok, true)
  assert.deepStrictEqual(r.data.motion, A.motion)
  assert.strictEqual(r.data.profile, undefined, "A is one's own again, not the kept profile as worn")
  assert.strictEqual(r.kept, true)
  const kept = r.data.profiles.find((p) => p.name === L.KEPT)
  assert.strictEqual(kept.motion.duration, 0.33)
  // And back again: a swap each time, nothing lost.
  const again = L.wearProfileKeeping(r.data, L.KEPT)
  assert.strictEqual(again.data.motion.duration, 0.33)
  assert.deepStrictEqual(again.data.profiles.find((p) => p.name === L.KEPT).motion, A.motion)
  // Worn as it is (no settings of one's own): an ordinary wear.
  const plain = L.wearProfileKeeping(L.wear(again.data, "calm").data, L.KEPT)
  assert.strictEqual(plain.data.profile, L.KEPT)
  assert.strictEqual(plain.kept, false)
})

test("no QML file has a native text input (Qt's reads the clipboard by itself; R3-G5)", () => {
  const fs = require("node:fs")
  const root = path.join(__dirname, "..")
  for (const file of fs.readdirSync(root).filter((f) => f.endsWith(".qml"))) {
    const text = fs.readFileSync(path.join(root, file), "utf8")
    assert.doesNotMatch(text, /\b(TextField|TextInput|TextEdit|TextArea)\s*\{/, file)
  }
})

test("an imported profile can't take the \"Before the last look\" slot", () => {
  const text = JSON.stringify({ "tracery-profile": 1, name: L.KEPT, motion: { moves: "spring" } })
  const r = L.importText({}, text, S.readProfile)
  assert.strictEqual(r.ok, true)
  assert.strictEqual(r.name, L.KEPT + " 2")
})

test("a look's or profile's name counts only while the settings are it (R4-F8)", () => {
  const worn = L.wear({}, "lively").data
  assert.strictEqual(L.wornLook(worn), "lively")
  // Key order in the file doesn't matter.
  const reordered = JSON.parse(JSON.stringify(worn))
  reordered.motion = Object.fromEntries(Object.entries(reordered.motion).reverse())
  assert.strictEqual(L.wornLook(reordered), "lively")
  // A hand edit that names a look its settings aren't: no name.
  assert.strictEqual(L.wornLook({ look: "lively", motion: { duration: 0.5 } }), "")
  assert.strictEqual(L.wornLook({ look: "nonsense" }), "")
  const saved = L.saveProfile({ motion: { moves: "spring" } }, "Evening").data
  assert.strictEqual(L.wornProfile(saved), "Evening")
  assert.strictEqual(L.wornProfile(Object.assign({}, saved, { motion: { moves: "omarchy" } })), "")
  // Omarchy's look sets nothing: worn when nothing is set.
  assert.strictEqual(L.wornLook(L.wear({ motion: { moves: "spring" } }, "omarchy").data), "omarchy")
})

test("a hand edit under a stale look name counts as one's own: kept before the next look (R5-L3)", () => {
  const edited = Object.assign({}, L.wear({}, "lively").data)
  edited.motion = Object.assign({}, edited.motion, { duration: 0.9 })
  assert.strictEqual(edited.look, "lively", "the file still names the look")
  const r = L.wearKeeping(edited, "calm")
  assert.strictEqual(r.kept, true)
  assert.strictEqual(r.data.profiles.find((p) => p.name === L.KEPT).motion.duration, 0.9)
})

test("a class with a lone surrogate is refused (no character; invalid UTF-8 in a pattern)", () => {
  for (const c of ["a\ud800b", "\udc00x", "x\ud800"]) {
    assert.strictEqual(S.read(JSON.stringify({ apps: [{ class: c }] })).settings.apps.length, 0, JSON.stringify(c))
  }
  assert.strictEqual(S.read(JSON.stringify({ apps: [{ class: "a\ud83d\ude00b" }] })).settings.apps.length, 1, "a real pair is fine")
})

test("two profiles named __proto__ are one too many (R5 fit F4)", () => {
  const r = S.read('{"profiles": [{"name": "__proto__", "motion": {"moves": "spring"}}, {"name": "__proto__"}]}')
  assert.strictEqual(r.settings.profiles.length, 1)
  assert.match(r.problems[0], /a second profile called "__proto__"/)
})
