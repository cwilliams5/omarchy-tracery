// Tests for Settings.js: reading ~/.config/omarchy/tracery.json.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const path = require("node:path")
const S = require(path.join(__dirname, "..", "Settings.js"))

test("no file, or an empty one: Omarchy's look (every default), no complaints", () => {
  for (const text of ["", "  \n", undefined, null]) {
    const r = S.read(text)
    assert.strictEqual(r.readable, true)
    assert.deepStrictEqual(r.settings, S.defaults())
    assert.deepStrictEqual(r.problems, [])
    assert.deepStrictEqual(r.data, {})
  }
})

test("the defaults leave everything to Omarchy", () => {
  const d = S.defaults()
  assert.deepStrictEqual(d.motion, { moves: "omarchy", duration: 0.29, bounce: 0.15, workspaces: "omarchy", open: "omarchy" })
  assert.strictEqual(d.tiled.glow.enabled, false)
  assert.deepStrictEqual(d.floating, {})
})

test("a full valid file is used as written", () => {
  const r = S.read(JSON.stringify({
    version: 1,
    motion: { moves: "spring", duration: 0.2, bounce: 0.4, workspaces: "slidefadevert", open: "springpop" },
    tiled: { glow: { enabled: true, range: 4, power: 3, opacity: 0.53, sweep: "off" } }
  }))
  assert.deepStrictEqual(r.problems, [])
  assert.deepStrictEqual(r.settings.motion, { moves: "spring", duration: 0.2, bounce: 0.4, workspaces: "slidefadevert", open: "springpop" })
  assert.deepStrictEqual(r.settings.tiled.glow, { enabled: true, range: 4, power: 3, opacity: 0.53, sweep: "off" })
})

test("a partial file: the rest stays at the defaults", () => {
  const r = S.read('{"motion": {"moves": "spring"}, "tiled": {"glow": {"enabled": true}}}')
  assert.deepStrictEqual(r.problems, [])
  assert.strictEqual(r.settings.motion.moves, "spring")
  assert.strictEqual(r.settings.motion.duration, 0.29)
  assert.strictEqual(r.settings.motion.workspaces, "omarchy")
  assert.deepStrictEqual(r.settings.tiled.glow, { enabled: true, range: 8, power: 2, opacity: 0.8, sweep: "once" })
})

test("broken JSON, or not an object: unreadable, nothing to apply, one problem", () => {
  for (const text of ["{nope", '{"motion": {"moves": "spring",}}', "[]", "42", '"x"', "null", "true"]) {
    const r = S.read(text)
    assert.strictEqual(r.readable, false, text)
    assert.strictEqual(r.settings, null, text)
    assert.strictEqual(r.data, null, text)
    assert.strictEqual(r.problems.length, 1, text)
  }
  assert.match(S.read("{nope").problems[0], /isn't valid JSON/)
  assert.match(S.read("[]").problems[0], /should be a JSON object/)
})

test("a choice that isn't on the list keeps its default, and says which are", () => {
  const r = S.read('{"motion": {"moves": "sprung", "workspaces": "SLIDE", "open": 3}}')
  assert.strictEqual(r.readable, true)
  assert.strictEqual(r.settings.motion.moves, "omarchy")
  assert.strictEqual(r.settings.motion.workspaces, "omarchy")
  assert.strictEqual(r.settings.motion.open, "omarchy")
  assert.strictEqual(r.problems.length, 3)
  assert.match(r.problems[0], /^motion\.moves: "sprung" should be one of omarchy, spring; using "omarchy"$/)
})

test("numbers: out of range, not finite, or not a number keep the default", () => {
  const r = S.read('{"motion": {"duration": 9, "bounce": -0.1}, "tiled": {"glow": {"range": "8", "power": 0, "opacity": 1.5}}}')
  assert.strictEqual(r.settings.motion.duration, 0.29)
  assert.strictEqual(r.settings.motion.bounce, 0.15)
  assert.deepStrictEqual(r.settings.tiled.glow, S.defaults().tiled.glow)
  assert.strictEqual(r.problems.length, 5)
  assert.match(r.problems[0], /motion\.duration: 9 should be a number from 0\.1 to 1\.5/)
})

test("the edges of each range are allowed; numbers are rounded to their step", () => {
  const r = S.read('{"motion": {"duration": 1.5, "bounce": 0.6}, "tiled": {"glow": {"range": 39.6, "power": 1, "opacity": 0.123}}}')
  assert.deepStrictEqual(r.problems, [])
  assert.strictEqual(r.settings.motion.duration, 1.5)
  assert.strictEqual(r.settings.motion.bounce, 0.6)
  assert.strictEqual(r.settings.tiled.glow.range, 40)
  assert.strictEqual(r.settings.tiled.glow.opacity, 0.12)
  assert.strictEqual(S.read('{"motion": {"duration": 0.1, "bounce": 0}}').problems.length, 0)
})

test("booleans must be booleans", () => {
  const r = S.read('{"tiled": {"glow": {"enabled": "yes"}}}')
  assert.strictEqual(r.settings.tiled.glow.enabled, false)
  assert.match(r.problems[0], /tiled\.glow\.enabled: "yes" should be true or false/)
})

test("a section that isn't an object is a problem; its settings stay at the defaults", () => {
  const r = S.read('{"motion": "spring", "tiled": [], "floating": null}')
  assert.strictEqual(r.readable, true)
  assert.deepStrictEqual(r.settings, S.defaults())
  assert.strictEqual(r.problems.length, 3)
  assert.match(r.problems[0], /^motion: should be an object/)
  assert.strictEqual(S.read('{"tiled": {"glow": true}}').problems.length, 1)
})

test("one bad value doesn't spoil the others", () => {
  const r = S.read('{"motion": {"moves": "spring", "duration": "fast", "workspaces": "slide"}}')
  assert.strictEqual(r.settings.motion.moves, "spring")
  assert.strictEqual(r.settings.motion.workspaces, "slide")
  assert.strictEqual(r.settings.motion.duration, 0.29)
  assert.strictEqual(r.problems.length, 1)
})

test("keys Tracery doesn't know are notes, not problems, and stay in data", () => {
  const r = S.read('{"_comment": "mine", "motion": {"moves": "spring", "wobble": 3}, "floating": {"border": 2}, "icon": false}')
  assert.deepStrictEqual(r.problems, [])
  assert.deepStrictEqual(r.notes, [
    "_comment: not a Tracery setting; kept as it is",
    "motion.wobble: not a Tracery setting; kept as it is",
    "floating.border: not a Tracery setting; kept as it is",
    "icon: not a Tracery setting; kept as it is"
  ])
  assert.strictEqual(r.data._comment, "mine")
  assert.strictEqual(r.data.motion.wobble, 3)
})

test("keys named like built-ins are just unknown keys; nothing leaks onto prototypes", () => {
  const r = S.read('{"__proto__": {"moves": "spring"}, "constructor": 1, "motion": {"toString": 1, "hasOwnProperty": 2}}')
  assert.deepStrictEqual(r.problems, [])
  assert.strictEqual(r.notes.length, 4)
  assert.strictEqual(r.settings.motion.moves, "omarchy")
  assert.strictEqual({}.moves, undefined)
  assert.strictEqual(S.fieldAt("__proto__"), null)
  assert.strictEqual(S.fieldAt("motion.constructor"), null)
  assert.strictEqual(S.fieldAt("toString"), null)
})

test("version: missing is fine; a newer one is a problem (saving pauses); nonsense is a problem", () => {
  assert.deepStrictEqual(S.read('{"version": 1}').problems, [])
  const newer = S.read('{"version": 2, "motion": {"moves": "spring"}}')
  assert.strictEqual(newer.readable, true)
  assert.strictEqual(newer.settings.motion.moves, "spring")
  assert.match(newer.problems[0], /newer Tracery/)
  for (const v of ['"1"', "0", "1.5", "-1", "null"]) assert.strictEqual(S.read('{"version": ' + v + "}").problems.length, 1, v)
})

test("a long bad string is cut short in the message", () => {
  const r = S.read(JSON.stringify({ motion: { moves: "x".repeat(500) } }))
  assert.ok(r.problems[0].length < 160, r.problems[0])
})

test("fieldAt finds settings, not sections", () => {
  assert.strictEqual(S.fieldAt("motion.moves").type, "choice")
  assert.strictEqual(S.fieldAt("tiled.glow.range").type, "integer")
  assert.strictEqual(S.fieldAt("motion"), null)
  assert.strictEqual(S.fieldAt("tiled.glow"), null)
  assert.strictEqual(S.fieldAt("tiled.glow.range.x"), null)
  assert.strictEqual(S.fieldAt(""), null)
  assert.strictEqual(S.fieldAt("nope"), null)
})

test("withChange sets one value, validated, keeping everything else", () => {
  const data = { _comment: "mine", motion: { moves: "spring", wobble: 3 } }
  const r = S.withChange(data, "tiled.glow.range", 12)
  assert.strictEqual(r.ok, true)
  assert.deepStrictEqual(r.data, { _comment: "mine", motion: { moves: "spring", wobble: 3 }, tiled: { glow: { range: 12 } }, version: 1 })
  assert.deepStrictEqual(data, { _comment: "mine", motion: { moves: "spring", wobble: 3 } }, "the original isn't changed")
  assert.strictEqual(S.withChange({}, "motion.duration", 0.333).data.motion.duration, 0.33)
})

test("withChange refuses unknown paths and bad values", () => {
  assert.strictEqual(S.withChange({}, "motion", {}).ok, false)
  assert.strictEqual(S.withChange({}, "motion.wobble", 1).ok, false)
  assert.strictEqual(S.withChange({}, "motion.moves", "sprung").ok, false)
  assert.strictEqual(S.withChange({}, "motion.duration", 3).ok, false)
  assert.strictEqual(S.withChange({}, "__proto__.x", 1).ok, false)
  assert.match(S.withChange({}, "motion.moves", "sprung").why, /should be one of/)
})

test("withChange replaces a section that isn't an object", () => {
  const r = S.withChange({ motion: "spring" }, "motion.moves", "spring")
  assert.deepStrictEqual(r.data.motion, { moves: "spring" })
})

test("serialize puts version first and ends with a newline; read takes it back", () => {
  const text = S.serialize({ motion: { moves: "spring" }, version: 1, _x: 1 })
  assert.strictEqual(text.split("\n")[1], '  "version": 1,')
  assert.ok(text.endsWith("}\n"))
  const r = S.read(text)
  assert.deepStrictEqual(r.problems, [])
  assert.strictEqual(r.settings.motion.moves, "spring")
})
