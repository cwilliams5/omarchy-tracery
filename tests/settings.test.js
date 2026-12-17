// Tests for Settings.js: reading ~/.config/omarchy/tracery.json.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const path = require("node:path")
const S = require(path.join(__dirname, "..", "src", "Settings.js"))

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
  assert.strictEqual(d.tiled.border.enabled, false)
  assert.strictEqual(d.tiled.dim.enabled, false)
  assert.deepStrictEqual(d.floating.glow, { same: true })
  assert.strictEqual(d.floating.border.same, true)
  assert.deepStrictEqual(d.floating.dim, { same: true, enabled: false })
  assert.strictEqual(d.floating.shadow.enabled, false)
})

test("a full valid file is used as written", () => {
  const r = S.read(JSON.stringify({
    version: 1,
    motion: { moves: "spring", duration: 0.2, bounce: 0.4, workspaces: "slidefadevert", open: "springpop" },
    tiled: {
      glow: { enabled: true, range: 4, power: 3, opacity: 0.53, colors: ["accent", "#FF0000"], unfocused: 0.3, sweep: "loop", sweep_time: 2.5 },
      border: { enabled: true, width: 3, colors: "magenta", unfocused: ["background"], angle: 90, sweep: "once", sweep_time: 0.6 },
      dim: { enabled: true, strength: 0.3, fade: 0 }
    },
    floating: {
      glow: { same: false },
      border: { same: false, width: 1, colors: ["blue", "cyan"], angle: 0 },
      dim: { same: false },
      shadow: { enabled: true, range: 30, power: 2, colors: "#112233", opacity: 0.5 }
    }
  }))
  assert.deepStrictEqual(r.problems, [])
  assert.deepStrictEqual(r.settings.motion, { moves: "spring", duration: 0.2, bounce: 0.4, workspaces: "slidefadevert", open: "springpop" })
  assert.deepStrictEqual(r.settings.tiled.glow, { enabled: true, range: 4, power: 3, opacity: 0.53, colors: ["accent", "#ff0000"], unfocused: 0.3, sweep: "loop", sweep_time: 2.5 })
  assert.deepStrictEqual(r.settings.tiled.border, { enabled: true, width: 3, colors: ["magenta"], unfocused: ["background"], angle: 90, sweep: "once", sweep_time: 0.6 })
  assert.deepStrictEqual(r.settings.tiled.dim, { enabled: true, strength: 0.3, fade: 0 })
  assert.deepStrictEqual(r.settings.floating, {
    glow: { same: false },
    border: { same: false, width: 1, colors: ["blue", "cyan"], angle: 0 },
    dim: { same: false, enabled: false },
    shadow: { enabled: true, range: 30, power: 2, colors: ["#112233"], opacity: 0.5 }
  })
})

test("a partial file: the rest stays at the defaults", () => {
  const r = S.read('{"motion": {"moves": "spring"}, "tiled": {"glow": {"enabled": true}}}')
  assert.deepStrictEqual(r.problems, [])
  assert.strictEqual(r.settings.motion.moves, "spring")
  assert.strictEqual(r.settings.motion.duration, 0.29)
  assert.strictEqual(r.settings.motion.workspaces, "omarchy")
  assert.deepStrictEqual(r.settings.tiled.glow, { enabled: true, range: 8, power: 2, opacity: 0.8, colors: ["theme"], unfocused: 0, sweep: "once", sweep_time: 1 })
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
  const r = S.read('{"_comment": "mine", "motion": {"moves": "spring", "wobble": 3}, "floating": {"wobble": 2}, "wallpaper": false}')
  assert.deepStrictEqual(r.problems, [])
  assert.deepStrictEqual(r.notes, [
    "_comment: not a Tracery setting; kept as it is",
    "motion.wobble: not a Tracery setting; kept as it is",
    "floating.wobble: not a Tracery setting; kept as it is",
    "wallpaper: not a Tracery setting; kept as it is"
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

test("an app's class: a lone UTF-16 surrogate is refused, a real pair is kept", () => {
  for (const cls of ["a\ud800", "\udc00b", "x\ud800y"]) {
    const r = S.read(JSON.stringify({ apps: [{ class: cls }] }))
    assert.strictEqual(r.settings.apps.length, 0, JSON.stringify(cls))
    assert.strictEqual(r.problems.length, 1, JSON.stringify(cls))
  }
  assert.strictEqual(S.read(JSON.stringify({ apps: [{ class: "ok\ud83d\ude00" }] })).settings.apps[0].class, "ok\ud83d\ude00")
})

test("a hand-written __proto__ in an app entry never becomes its prototype", () => {
  // Raw text: in a JS object literal __proto__ sets the prototype and
  // JSON.stringify would never write the key.
  const r = S.read('{"apps": [{"class": "mpv", "__proto__": {"open": "grow"}}]}')
  assert.strictEqual(Object.getPrototypeOf(r.settings.apps[0]), Object.prototype, "the entry as read")
  const w = S.withChange(r.data, "apps", r.settings.apps)
  assert.ok(w.ok)
  assert.strictEqual(Object.getPrototypeOf(w.data.apps[0]), Object.prototype, "the entry as saved")
})

test("a top-level __proto__ key is kept on save, as a plain key", () => {
  // Raw text, as in the file (a JS literal would set the prototype instead).
  const r = S.read('{"__proto__": {"mine": 1}, "motion": {"moves": "spring"}}')
  const w = S.withChange(r.data, "motion.bounce", 0.3)
  assert.ok(w.ok)
  const saved = JSON.parse(S.serialize(w.data))
  assert.ok(Object.prototype.hasOwnProperty.call(saved, "__proto__"), "the key is written back")
  assert.deepStrictEqual(saved["__proto__"], { mine: 1 })
  assert.strictEqual(Object.getPrototypeOf(saved), Object.prototype)
  assert.strictEqual(saved.motion.bounce, 0.3)
})

test("a hand-written __proto__ in an app entry is kept on save, as a plain key", () => {
  const r = S.read('{"apps": [{"class": "mpv", "__proto__": {"open": "grow"}}]}')
  const w = S.withChange(r.data, "apps", r.settings.apps)
  assert.ok(w.ok)
  const saved = JSON.parse(S.serialize(w.data))
  assert.ok(Object.prototype.hasOwnProperty.call(saved.apps[0], "__proto__"))
  assert.deepStrictEqual(saved.apps[0]["__proto__"], { open: "grow" })
  assert.strictEqual(saved.apps[0].open, "same", "the default, never the __proto__ key's value")
})

test("an app entry's unknown keys survive a change to the list (R7-L2)", () => {
  const r = S.read(JSON.stringify({ apps: [{ class: "mpv", dim: false, future_field: 1, __proto__: { open: "grow" } }] }))
  assert.deepStrictEqual(r.problems, [])
  const list = r.settings.apps.concat([{ class: "vlc", open: "same", animate: true, dim: true }])
  const w = S.withChange(r.data, "apps", list)
  assert.ok(w.ok)
  assert.strictEqual(w.data.apps[0].future_field, 1, "kept, as the note says")
  assert.strictEqual(w.data.apps[0].open, "same", "never through a prototype")
  assert.strictEqual(Object.getPrototypeOf(w.data.apps[0]), Object.prototype)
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

test("colours: theme, a palette name, #rrggbb (any case), or a list of up to 3", () => {
  const ok = (v) => S.read(JSON.stringify({ tiled: { glow: { colors: v } } }))
  assert.deepStrictEqual(ok("theme").settings.tiled.glow.colors, ["theme"])
  assert.deepStrictEqual(ok("accent").settings.tiled.glow.colors, ["accent"])
  assert.deepStrictEqual(ok("#AbCdEf").settings.tiled.glow.colors, ["#abcdef"])
  assert.deepStrictEqual(ok(["red", "#00ff00", "bright_blue"]).settings.tiled.glow.colors, ["red", "#00ff00", "bright_blue"])
  for (const bad of [[], ["a", "b", "c", "d"], ["theme", "red"], "Accent", "#fff", "#12345g", "rgb(1,2,3)", 3, [3], null, "]] os.exit()", "accent\n"]) {
    const r = ok(bad)
    assert.deepStrictEqual(r.settings.tiled.glow.colors, ["theme"], JSON.stringify(bad))
    assert.strictEqual(r.problems.length, 1, JSON.stringify(bad))
  }
  assert.match(ok("pink").problems[0], /should be "theme", a theme colour name/)
})

test("every palette name is accepted, and nothing else that looks like one", () => {
  for (const name of S.PALETTE) assert.deepStrictEqual(S.read(JSON.stringify({ tiled: { border: { colors: name } } })).problems, [], name)
  for (const name of ["constructor", "__proto__", "toString", "hyprland_active_border", "mode"]) {
    assert.strictEqual(S.read(JSON.stringify({ tiled: { border: { colors: name } } })).problems.length, 1, name)
  }
})

test("withChange takes colours as a list or a single name, normalised", () => {
  assert.deepStrictEqual(S.withChange({}, "tiled.border.colors", "Accent").ok, false)
  assert.deepStrictEqual(S.withChange({}, "tiled.border.colors", "accent").data.tiled.border.colors, ["accent"])
  assert.deepStrictEqual(S.withChange({}, "floating.shadow.colors", ["#AABBCC"]).data.floating.shadow.colors, ["#aabbcc"])
})

test("the defaults are fresh copies (changing one doesn't change the next)", () => {
  const a = S.defaults()
  a.tiled.glow.colors.push("red")
  assert.deepStrictEqual(S.defaults().tiled.glow.colors, ["theme"])
})

test("with the last good settings given, a bad value keeps the last good value, not the default (R1-M1)", () => {
  const good = S.read('{"motion": {"moves": "spring", "duration": 0.5}, "tiled": {"glow": {"enabled": true, "colors": ["accent"]}}, "apps": [{"class": "mpv", "dim": false}]}').settings
  const typo = S.read('{"motion": {"moves": "sprung", "duration": 9}, "tiled": {"glow": {"enabled": true, "colors": "pink"}}, "apps": [{"class": "mpv", "dim": false}, {"class": "a\\nb"}]}', good)
  assert.strictEqual(typo.settings.motion.moves, "spring")
  assert.strictEqual(typo.settings.motion.duration, 0.5)
  assert.deepStrictEqual(typo.settings.tiled.glow.colors, ["accent"])
  assert.deepStrictEqual(typo.settings.apps.map((a) => a.class), ["mpv"])
  assert.strictEqual(typo.problems.length, 4)
  assert.match(typo.problems[0], /keeping "spring"$/)
  // A key the user removed on purpose goes to its default, not the last value.
  assert.strictEqual(S.read('{"motion": {}}', good).settings.motion.moves, "omarchy")
  // A section that isn't an object keeps the last good section.
  assert.strictEqual(S.read('{"motion": "spring"}', good).settings.motion.duration, 0.5)
  // Without last good settings (start-up), the default, as before.
  assert.strictEqual(S.read('{"motion": {"moves": "sprung"}}').settings.motion.moves, "omarchy")
})

test("a text's size is counted in UTF-8 bytes, as it's written: a character past U+FFFF four, a lone surrogate three (U+FFFD)", () => {
  for (const text of ["", "plain", "é", "€", "😀", "a😀b€é", "x".repeat(1000) + "😀", "{\"apps\": [{\"class\": \"日本語\"}]}\n"]) {
    assert.strictEqual(S.byteLength(text), Buffer.byteLength(text, "utf8"), JSON.stringify(text).slice(0, 40))
  }
  assert.strictEqual(S.byteLength("\ud800"), 3)
  assert.strictEqual(S.byteLength("a\udc00b"), 5)
})

test("over the cap: a save that would make the file bigger than Tracery reads back is refused (a pretty-printed compact file grows)", () => {
  assert.strictEqual(S.overCap("😀", 3), true)
  assert.strictEqual(S.overCap("😀", 4), false)
  // A compact file of unknown keys just under 256 KB pretty-prints over it.
  const cap = 262144
  const data = {}
  for (let i = 0; i < 9000; i++) data["k" + i] = [i, i]
  const compact = JSON.stringify(data)
  assert.ok(S.byteLength(compact) < cap, "the compact file is under the cap (" + S.byteLength(compact) + ")")
  const read = S.read(compact)
  assert.strictEqual(read.readable, true)
  assert.strictEqual(S.overCap(S.serialize(read.data), cap), true, "pretty-printed, it's over")
})

test("a lone surrogate in a value Tracery doesn't know goes back as its escape, not U+FFFD (the user's value unchanged)", () => {
  const read = S.read('{"_x": "a\\ud800b", "_y": "\\ud83d\\ude00", "motion": {"moves": "spring"}}', null)
  const text = S.serialize(read.data)
  assert.match(text, /"_x": "a\\ud800b"/)
  assert.match(text, /"_y": "😀"/)
  assert.deepStrictEqual(JSON.parse(text)._x, "a\ud800b")
  assert.strictEqual(S.byteLength(text), Buffer.byteLength(text, "utf8"))
})
