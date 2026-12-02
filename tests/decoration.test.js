// Tests for phase B in Generator.js: the border, the glow's colours, dimming,
// floating workspaces' own look (window rules on Omarchy's tag), the
// shadow's style, and what a Hyprland lacks. The Lua runs in Lua 5.5 against
// the stand-in `hl` (tests/lua/hl_stub.lua) on top of Omarchy's looknfeel.lua.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const path = require("node:path")
const G = require(path.join(__dirname, "..", "src", "Generator.js"))
const S = require(path.join(__dirname, "..", "src", "Settings.js"))
const { OMARCHY_LOOK, QCONSOLE, writeChunk, home, run, theme, chunk, apply } = require("./lib.js")

// Omarchy's looknfeel.lua borders: 33ccff/00ff99 at ee, 45deg; 595959 at aa.
const OMARCHY_ACTIVE = ["0xee33ccff", "0xee00ff99"]
const PALETTE = { accent: "#78DCE8", magenta: "#aba0f2", background: "#0a1220", blue: "#78dce8", cyan: "#f28b66" }

function look(change) {
  const s = S.defaults()
  for (const pathKey of Object.keys(change)) {
    const parts = pathKey.split(".")
    let level = s
    for (let i = 0; i < parts.length - 1; i++) level = level[parts[i]]
    level[parts[parts.length - 1]] = change[pathKey]
  }
  return s
}

function applied(s, env, meta) {
  return run(["dofile:" + OMARCHY_LOOK, "dofile:" + QCONSOLE, "eval:" + writeChunk(chunk(s, meta))], env)
}

function steps(s, env, meta) {
  const r = applied(s, env, meta)
  assert.deepStrictEqual(r.errors, [], "no Hyprland errors")
  return r
}

// --- the border ---------------------------------------------------------------

test("a border: width, palette colours at the chosen angle, the theme's unfocused colour kept", () => {
  const r = steps(look({ "tiled.border.enabled": true, "tiled.border.width": 3, "tiled.border.colors": ["magenta", "accent"], "tiled.border.angle": 90 }),
    { HOME: theme(home(), PALETTE) })
  assert.strictEqual(r.config["general.border_size"], 3)
  assert.deepStrictEqual(r.config["general.col.active_border"], { colors: ["0xffaba0f2", "0xff78dce8"], angle: 90 })
  assert.deepStrictEqual(r.config["general.col.inactive_border"], { colors: ["0xaa595959"], angle: 90 }, "the theme's own alpha")
  assert.deepStrictEqual(r.tracery.keys, ["opt:general.border", "anim:borderangle"])
})

test("a border in the theme's colours changes only the width", () => {
  const r = steps(look({ "tiled.border.enabled": true, "tiled.border.width": 5 }), { HOME: home() })
  assert.strictEqual(r.config["general.border_size"], 5)
  assert.deepStrictEqual(r.config["general.col.active_border"], { colors: OMARCHY_ACTIVE, angle: 45 })
})

test("a palette name the theme lacks, or no theme at all: the theme's border colours", () => {
  const r = steps(look({ "tiled.border.enabled": true, "tiled.border.colors": ["orange"] }), { HOME: theme(home(), { accent: "#112233" }) })
  assert.deepStrictEqual(r.config["general.col.active_border"].colors, OMARCHY_ACTIVE)
  const none = steps(look({ "tiled.border.enabled": true, "tiled.border.colors": ["accent"] }), { HOME: home() })
  assert.deepStrictEqual(none.config["general.col.active_border"].colors, OMARCHY_ACTIVE)
})

test("Appearance > No Gaps wins: the border and its sweep stand down, the glow doesn't", () => {
  const s = look({ "tiled.border.enabled": true, "tiled.border.sweep": "once", "tiled.glow.enabled": true })
  const r = steps(s, { HOME: home(["window-no-gaps"]) })
  assert.strictEqual(r.config["general.border_size"], 2, "Omarchy's (the real toggle then sets 0)")
  assert.deepStrictEqual(r.tracery.keys, ["opt:decoration.glow", "anim:glowangle"])
  assert.match(r.tracery.status, /opt:general\.border \(window-no-gaps\)/)
})

test("the border's sweep: once on focus, a loop (linear), or off", () => {
  const once = steps(look({ "tiled.border.enabled": true, "tiled.border.sweep": "once", "tiled.border.sweep_time": 2 }), { HOME: home() })
  assert.deepStrictEqual([once.tree.borderangle.enabled, once.tree.borderangle.style, once.tree.borderangle.speed], [true, "once", 20])
  const loop = steps(look({ "tiled.border.enabled": true, "tiled.border.sweep": "loop" }), { HOME: home() })
  assert.deepStrictEqual([loop.tree.borderangle.style, loop.tree.borderangle.curve.points], ["loop", [[0, 0], [1, 1]]])
  const off = steps(look({ "tiled.border.enabled": true }), { HOME: home() })
  assert.strictEqual(off.tree.borderangle.enabled, false)
})

// --- the glow's colours ---------------------------------------------------------------

test("the glow in palette colours, and faintly on unfocused windows", () => {
  const r = steps(look({ "tiled.glow.enabled": true, "tiled.glow.colors": ["cyan", "#102030"], "tiled.glow.opacity": 0.8, "tiled.glow.unfocused": 0.5 }),
    { HOME: theme(home(), PALETTE) })
  assert.deepStrictEqual(r.config["decoration.glow.color"], { colors: ["0xccf28b66", "0xcc102030"], angle: 45 })
  assert.deepStrictEqual(r.config["decoration.glow.color_inactive"], { colors: ["0x66f28b66", "0x66102030"], angle: 45 })
})

test("the glow's \"theme\" stays the theme's colours after Tracery changed the border in place", () => {
  const border = look({ "tiled.border.enabled": true, "tiled.border.colors": ["#ff0000"] })
  const both = look({ "tiled.border.enabled": true, "tiled.border.colors": ["#ff0000"], "tiled.glow.enabled": true })
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(border)), "eval:" + writeChunk(chunk(both))], { HOME: home() })
  assert.deepStrictEqual(r.replies, ["ok", "ok"])
  assert.deepStrictEqual(r.config["general.col.active_border"].colors, ["0xffff0000"])
  assert.deepStrictEqual(r.config["decoration.glow.color"].colors, ["0xcc33ccff", "0xcc00ff99"], "Omarchy's colours, not Tracery's red")
})

test("the glow's sweep can loop (labelled a battery cost in the UI) and takes its own time", () => {
  const r = steps(look({ "tiled.glow.enabled": true, "tiled.glow.sweep": "loop", "tiled.glow.sweep_time": 3 }), { HOME: home() })
  assert.deepStrictEqual([r.tree.glowangle.style, r.tree.glowangle.speed], ["loop", 30])
})

// --- dimming ---------------------------------------------------------------------

test("dimming: strength, and how long it takes to change", () => {
  const r = steps(look({ "tiled.dim.enabled": true, "tiled.dim.strength": 0.35, "tiled.dim.fade": 0.5 }), { HOME: home() })
  assert.deepStrictEqual([r.config["decoration.dim_inactive"], r.config["decoration.dim_strength"]], [true, 0.35])
  assert.deepStrictEqual([r.tree.fadeDim.enabled, r.tree.fadeDim.speed], [true, 5])
  const instant = steps(look({ "tiled.dim.enabled": true, "tiled.dim.fade": 0 }), { HOME: home() })
  assert.strictEqual(instant.tree.fadeDim.enabled, false)
})

test("Animations Off keeps dimming and the border (they aren't animations), drops their fades and sweeps", () => {
  const r = steps(look({ "tiled.dim.enabled": true, "tiled.border.enabled": true, "tiled.border.sweep": "once" }), { HOME: home(["no-animations"]) })
  assert.deepStrictEqual(r.tracery.keys, ["opt:general.border", "opt:decoration.dim", "rule:dim-keep-pip"])
  assert.strictEqual(r.config["decoration.dim_inactive"], true)
})

// --- floating workspaces -------------------------------------------------------------

const TAG = { tag: "omarchy-floating-workspace" }

test("a border of their own for floating windows: one rule on Omarchy's tag", () => {
  const r = steps(look({ "floating.border.same": false, "floating.border.width": 4, "floating.border.colors": ["accent"], "floating.border.angle": 0 }),
    { HOME: theme(home(), PALETTE) })
  assert.deepStrictEqual(r.rules["tracery-floating-border"], {
    match: TAG,
    effects: [{ border_color: { colors: ["0xff78dce8"], angle: 0 } }, { border_size: 4 }]
  })
  assert.strictEqual(r.config["general.border_size"], 2, "tiled windows keep Omarchy's border")
})

test("the floating border leaves windows other rules keep borderless alone (Omarchy's PiP, Sash's maximized)", () => {
  const s = look({ "floating.border.same": false, "floating.border.width": 4 })
  const r = steps(s, { HOME: home() })
  const border = r.rule_order.indexOf("tracery-floating-border")
  assert.ok(border >= 0)
  for (const tag of ["pip", "sash-maximized"]) {
    const name = "tracery-floating-border-keep-" + tag
    assert.deepStrictEqual(r.rules[name], { match: { tag }, effects: [{ border_size: 0 }] })
    assert.ok(r.rule_order.indexOf(name) > border, name + " comes after the floating border: in Hyprland the last rule wins")
  }
  const gaps = steps(s, { HOME: home(["window-no-gaps"]) })
  assert.strictEqual(gaps.rules["tracery-floating-border-keep-pip"], undefined, "stands down with the border (No Gaps)")
  const plain = steps(look({ "tiled.border.enabled": true }), { HOME: home() })
  assert.deepStrictEqual(Object.keys(plain.rules || {}).filter((n) => n.startsWith("tracery-")), [], "no rules without a floating border")
})

test("an unchanged rule isn't made again (Hyprland would append its effects)", () => {
  const s = look({ "floating.border.same": false, "floating.border.width": 4 })
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(s)), "eval:" + writeChunk(chunk(s))], { HOME: home() })
  assert.deepStrictEqual(r.replies, ["ok", "ok"])
  assert.strictEqual(r.rules["tracery-floating-border"].effects.length, 2)
})

test("a changed rule asks for a reload, and changes nothing", () => {
  const a = look({ "floating.border.same": false, "floating.border.width": 4 })
  const b = look({ "floating.border.same": false, "floating.border.width": 6 })
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(a)), "eval:" + writeChunk(chunk(b))], { HOME: home() })
  assert.deepStrictEqual(r.replies, ["ok", "error: tracery: reload needed"])
  assert.deepStrictEqual(r.rules["tracery-floating-border"].effects[1], { border_size: 4 })
})

test("adding a rule next to an unchanged one applies in place", () => {
  const a = look({ "floating.border.same": false })
  const b = look({ "floating.border.same": false, "tiled.dim.enabled": true, "floating.dim.same": false })
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(a)), "eval:" + writeChunk(chunk(b))], { HOME: home() })
  assert.deepStrictEqual(r.replies, ["ok", "ok"])
  assert.deepStrictEqual(r.rules["tracery-floating-dim"], { match: TAG, effects: [{ no_dim: true }] })
  assert.strictEqual(r.rules["tracery-floating-border"].effects.length, 2)
})

test("floating windows that never dim: only when dimming is on", () => {
  assert.deepStrictEqual(G.plan(look({ "floating.dim.same": false })).steps, [])
  const r = steps(look({ "tiled.dim.enabled": true, "floating.dim.same": false }), { HOME: home() })
  assert.deepStrictEqual(r.rules["tracery-floating-dim"].effects, [{ no_dim: true }])
})

test("floating windows can dim on their own while tiled windows don't: a rule keeps tiled windows from dimming", () => {
  const r = steps(look({ "floating.dim.same": false, "floating.dim.enabled": true, "tiled.dim.strength": 0.35 }), { HOME: home() })
  assert.deepStrictEqual([r.config["decoration.dim_inactive"], r.config["decoration.dim_strength"]], [true, 0.35], "on, at the shared strength")
  assert.deepStrictEqual(r.rules["tracery-tiled-dim"], { match: { float: false }, effects: [{ no_dim: true }] })
  assert.strictEqual(r.rules["tracery-floating-dim"], undefined)
  assert.deepStrictEqual(r.rules["tracery-dim-keep-pip"].effects, [{ no_dim: true }], "PiP still never dims")
})

test("every combination of tiled and floating dimming: the rule each needs, and nothing more", () => {
  const dimKeys = (s) => G.plan(look(s)).steps.map((x) => x.key).filter((k) => /^(opt:decoration\.dim|rule:(tiled|floating)-dim)$/.test(k)).join(" ")
  assert.strictEqual(dimKeys({ "tiled.dim.enabled": true }), "opt:decoration.dim", "both: floating follows tiled")
  assert.strictEqual(dimKeys({ "tiled.dim.enabled": true, "floating.dim.same": false }), "opt:decoration.dim rule:floating-dim", "tiled only (as before)")
  assert.strictEqual(dimKeys({ "floating.dim.same": false, "floating.dim.enabled": true }), "opt:decoration.dim rule:tiled-dim", "floating only")
  assert.strictEqual(dimKeys({ "tiled.dim.enabled": true, "floating.dim.same": false, "floating.dim.enabled": true }), "opt:decoration.dim", "both, floating on its own")
  assert.strictEqual(dimKeys({}), "", "neither")
  // Floating's own switch counts only when floating doesn't follow tiled.
  assert.strictEqual(dimKeys({ "floating.dim.enabled": true }), "", "same (the default): tiled off, so floating off too")
})

test("with dimming on, Omarchy's picture-in-picture windows never dim; with it off, no rule (R10-F1)", () => {
  const r = steps(look({ "tiled.dim.enabled": true }), { HOME: home() })
  assert.deepStrictEqual(r.rules["tracery-dim-keep-pip"], { match: { tag: "pip" }, effects: [{ no_dim: true }] })
  assert.strictEqual(G.plan(look({ "tiled.dim.enabled": false })).steps.some((s) => s.key === "rule:dim-keep-pip"), false)
})

test("no glow on floating windows: Hyprland 0.57's no_glow, and said to be missing on 0.56", () => {
  const s = look({ "tiled.glow.enabled": true, "floating.glow.same": false })
  const old = steps(s, { HOME: home() })
  assert.strictEqual(old.rules["tracery-floating-glow"], undefined)
  assert.match(old.tracery.status, /not in this Hyprland: rule:floating-glow \(needs Hyprland 0\.57\.0\)/)
  const fresh = steps(s, { HOME: home(), STUB_HYPRLAND_VERSION: "0.57.0" })
  assert.deepStrictEqual(fresh.rules["tracery-floating-glow"], { match: TAG, effects: [{ no_glow: true }] })
  assert.deepStrictEqual(G.plan(look({ "floating.glow.same": false })).steps, [], "nothing to take away without a glow")
})

// --- the shadow ------------------------------------------------------------------------

test("the shadow's size and colour, never shadows switched on (rule 5)", () => {
  const r = steps(look({ "floating.shadow.enabled": true, "floating.shadow.range": 30, "floating.shadow.power": 2,
    "floating.shadow.colors": ["magenta"], "floating.shadow.opacity": 0.5 }), { HOME: theme(home(), PALETTE) })
  assert.deepStrictEqual([r.config["decoration.shadow.range"], r.config["decoration.shadow.render_power"]], [30, 2])
  assert.deepStrictEqual(r.config["decoration.shadow.color"].colors, ["0x80aba0f2"])
  assert.strictEqual(r.config["decoration.shadow.enabled"], false, "Omarchy's looknfeel.lua value, untouched")
  for (const step of G.plan(look({ "floating.shadow.enabled": true, "tiled.glow.enabled": true, "tiled.border.enabled": true, "tiled.dim.enabled": true })).steps) {
    assert.doesNotMatch(JSON.stringify(step), /"shadow":\{"enabled"/, step.key)
  }
})

// --- what a Hyprland lacks (rule 7) --------------------------------------------------------

test("an animation leaf Hyprland doesn't have is left out, and the status says so", () => {
  const s = look({ "motion.moves": "spring", "motion.workspaces": "slide" })
  const leaves = Object.keys(require("./lib.js").run(["dofile:" + OMARCHY_LOOK], { HOME: home() }).tree).filter((l) => l !== "windowsMove")
  const p = G.plan(s, { leaves })
  assert.deepStrictEqual(p.missing, ["anim:windowsMove"])
  const r = steps(s, { HOME: home() }, { leaves })
  assert.deepStrictEqual(r.tracery.keys, ["anim:workspaces"])
  assert.match(r.tracery.status, /not in this Hyprland: anim:windowsMove$/)
})

test("an option Hyprland doesn't have: that step is skipped, the rest applies, no errors", () => {
  const s = look({ "tiled.glow.enabled": true, "tiled.dim.enabled": true })
  const r = steps(s, { HOME: home(), STUB_HIDE_OPTIONS: "decoration.glow.render_power" })
  assert.deepStrictEqual(r.tracery.keys, ["anim:glowangle", "opt:decoration.dim", "anim:fadeDim", "rule:dim-keep-pip"])
  assert.match(r.tracery.status, /opt:decoration\.glow \(no decoration\.glow\.render_power\)/)
})

// --- rule 1, again --------------------------------------------------------------------------

test("colours reach the Lua only as checked items; anything else is a bug and throws", () => {
  assert.throws(() => G.luaValue({ __gradient: { items: ["p:accent\") os.exit(1) --"], alpha: null, angle: null, base: "active" } }))
  assert.throws(() => G.luaValue({ __gradient: { items: ["p:constructor"], alpha: null, angle: null, base: "active" } }))
  assert.throws(() => G.luaValue({ __gradient: { items: ["h:12345g"], alpha: null, angle: null, base: "active" } }))
  assert.throws(() => G.luaValue({ __gradient: { items: ["theme"], alpha: "zz", angle: null, base: "active" } }))
  assert.throws(() => G.luaValue({ __gradient: { items: ["theme"], alpha: null, angle: null, base: "x" } }))
  const p = G.plan(look({ "tiled.border.enabled": true, "tiled.border.colors": ["]] os.exit()", "#GGGGGG", "accent"] }))
  assert.deepStrictEqual(p.steps[0].table.general.col.active_border.__gradient.items, ["p:accent"])
})

test("every combination of the decoration switches loads with no Hyprland errors", () => {
  const flags = ["tiled.glow.enabled", "tiled.border.enabled", "tiled.dim.enabled", "floating.shadow.enabled"]
  const sames = ["floating.glow.same", "floating.border.same", "floating.dim.same"]
  for (let i = 0; i < 1 << (flags.length + sames.length); i++) {
    const change = {}
    flags.forEach((f, n) => { change[f] = !!(i & (1 << n)) })
    sames.forEach((f, n) => { change[f] = !(i & (1 << (flags.length + n))) })
    const r = applied(look(change), { HOME: theme(home(), PALETTE), STUB_HYPRLAND_VERSION: i % 2 ? "0.57.0" : "0.56.2" })
    assert.deepStrictEqual(r.errors, [], JSON.stringify(change))
    assert.deepStrictEqual(r.replies, ["ok"], JSON.stringify(change))
  }
})

// --- apps with their own way (B6) -----------------------------------------------------------

test("apps: an open style, no animations, never dim: one exact rule each, by class", () => {
  const s = look({ "apps": [
    { class: "mpv", open: "same", animate: true, dim: false },
    { class: "org.gnome.Nautilus", open: "fade", animate: true, dim: true },
    { class: "steam_app_42", open: "same", animate: false, dim: true },
    { class: "nothing-special", open: "same", animate: true, dim: true }
  ] })
  const r = steps(s, { HOME: home() })
  assert.deepStrictEqual(r.rules["tracery-app-0"], { match: { class: "mpv" }, effects: [{ no_dim: true }] })
  assert.deepStrictEqual(r.rules["tracery-app-1"], { match: { class: "org\\.gnome\\.Nautilus" }, effects: [{ animation: "popin 100%" }] })
  assert.deepStrictEqual(r.rules["tracery-app-2"], { match: { class: "steam_app_42" }, effects: [{ no_anim: true }] })
  assert.strictEqual(r.rules["tracery-app-3"], undefined, "nothing different: no rule")
  assert.deepStrictEqual(r.tracery.keys, ["rule:app-0", "rule:app-1", "rule:app-2"])
})

test("a class matches only itself: every punctuation mark escaped (RE2 matches whole)", () => {
  const classes = ["org.gnome.Nautilus", "chrome-github.com__-Default", "a+b*c?", "(x)[y]{z}|^$", "a b", "back\\slash", "négative:z", "negative:foo", "1Password"]
  for (const c of classes) {
    const pattern = G.classPattern(c)
    const re = new RegExp("^(?:" + pattern + ")$")
    assert.ok(re.test(c), c)
    assert.ok(!re.test(c + "x") && !re.test("x" + c), c + " only itself")
    assert.ok(!pattern.startsWith("negative:"), "never Hyprland's negative: prefix")
    assert.doesNotMatch(pattern, /\\ /, "no escaped space (RE2 refuses it)")
  }
  assert.ok(!new RegExp("^(?:" + G.classPattern("a.b") + ")$").test("aXb"), "a dot is a dot")
  for (const bad of ["", "a\nb", "a\rb", "\u0000", "x".repeat(129), null, 3]) assert.strictEqual(G.classPattern(bad), null, JSON.stringify(bad))
})

test("hostile classes reach Hyprland's Lua only as data", () => {
  const hostile = ['x" }) os.exit(1) --', "]]..os.exit(1)..[[", "a\\\"b", "é\u{1f600}", "-- comment", "%s%d"]
  const s = look({ "apps": hostile.map((c) => ({ class: c, open: "same", animate: true, dim: false })) })
  const r = steps(s, { HOME: home() })
  hostile.forEach((c, n) => {
    assert.strictEqual(r.rules["tracery-app-" + n].match.class, G.classPattern(c), JSON.stringify(c))
  })
})

test("adding an app applies in place; changing or removing one reloads", () => {
  const one = look({ "apps": [{ class: "mpv", open: "same", animate: true, dim: false }] })
  const two = look({ "apps": [{ class: "mpv", open: "same", animate: true, dim: false }, { class: "vlc", open: "same", animate: true, dim: false }] })
  const changed = look({ "apps": [{ class: "mpv", open: "fade", animate: true, dim: false }] })
  const add = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(one)), "eval:" + writeChunk(chunk(two))], { HOME: home() })
  assert.deepStrictEqual(add.replies, ["ok", "ok"])
  assert.strictEqual(add.rules["tracery-app-0"].effects.length, 1, "mpv's rule wasn't made again")
  const change = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(one)), "eval:" + writeChunk(chunk(changed))], { HOME: home() })
  assert.deepStrictEqual(change.replies, ["ok", "error: tracery: reload needed"])
  const remove = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(two)), "eval:" + writeChunk(chunk(one))], { HOME: home() })
  assert.deepStrictEqual(remove.replies, ["ok", "error: tracery: reload needed"])
})

test("the apps list in tracery.json: bad entries left out and said, withChange replaces it whole", () => {
  const r = S.read(JSON.stringify({ apps: [{ class: "mpv", dim: false }, { class: "a\nb" }, "x", { class: "vlc", open: "wobble" }] }))
  assert.deepStrictEqual(r.settings.apps.map((a) => a.class), ["mpv", "vlc"])
  assert.strictEqual(r.problems.length, 3)
  assert.strictEqual(S.read('{"apps": {"class": "mpv"}}').problems.length, 1)
  assert.strictEqual(S.read(JSON.stringify({ apps: Array.from({ length: 60 }, (_, i) => ({ class: "a" + i })) })).settings.apps.length, 50)
  assert.deepStrictEqual(S.withChange({}, "apps", [{ class: "mpv", dim: false }]).data.apps, [{ class: "mpv", open: "same", animate: true, dim: false }])
  assert.strictEqual(S.withChange({}, "apps", [{ class: "a\rb" }]).ok, false)
})

// --- Hyprland's 1023-byte read (R1-L1) ---------------------------------------------------------

test("no chunk is sent at a multiple of 1023 bytes (Hyprland would wait for more and freeze)", () => {
  // The request is "/eval " and the chunk; app classes make its length
  // anything, so sweep them, with a few looks around them. Two apps'
  // classes (up to 128 characters each) span about 255 bytes, and each
  // further app adds about 200, so the sweep covers every length modulo
  // 1023: the boundary is reached whatever length the rest of the chunk has.
  const bases = [S.defaults(), look({ "motion.moves": "spring", "tiled.glow.enabled": true }), look({ "tiled.border.enabled": true, "floating.border.same": false })]
  let hits = 0
  for (const base of bases) {
    for (let k = 2; k <= 9; k++) for (const second of [1, 64, 128]) for (let n = 1; n <= 128; n++) {
      const s = JSON.parse(JSON.stringify(base))
      s.apps = Array.from({ length: k }, (_, i) => ({ class: "x".repeat(i === 0 ? n : i === 1 ? second : 1), open: i % 2 ? "same" : "fade", animate: true, dim: false }))
      const text = G.chunk(s, { version: "0.1.0" })
      assert.notStrictEqual((6 + Buffer.byteLength(text)) % 1023, 0, k + " apps, class of " + n)
      assert.strictEqual(Buffer.byteLength(text), text.length, "ASCII only")
      if ((6 + text.length - 1) % 1023 === 0 && text.endsWith(" ")) hits++
    }
  }
  assert.ok(hits > 0, "the sweep reached the boundary at least once (so the padding was tested)")
})

test("the glow takes the theme's own gradient angle (not a fixed 45)", () => {
  const dir = home()
  const fixture = require("path").join(dir, "border90.lua")
  require("fs").writeFileSync(fixture, 'hl.config({ general = { col = { active_border = { colors = { "rgba(112233ee)", "rgba(445566ee)" }, angle = 90 } } } })\n')
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + fixture, "eval:" + writeChunk(chunk(look({ "tiled.glow.enabled": true })))], { HOME: dir })
  assert.deepStrictEqual(r.config["decoration.glow.color"], { colors: ["0xcc112233", "0xcc445566"], angle: 90 })
})

test("no chunk holds a name hyprctl routes on, whatever an app calls itself (R2-F3)", () => {
  // hyprctl/src/main.cpp: fullRequest.contains("/...") picks the request's
  // destination before "/eval" is looked at.
  const routed = ["/instances", "/rollinglog", "/--batch", "/hyprpaper", "/hyprsunset", "/switchxkblayout", "/seterror",
    "/setprop", "/plugin", "/dismissnotify", "/notify", "/output", "/setcursor", "/dispatch", "/keyword", "/decorations", "/--help", "/repl"]
  const looks = [S.defaults(), look({ "motion.moves": "spring", "tiled.glow.enabled": true, "tiled.border.enabled": true, "tiled.dim.enabled": true,
    "floating.border.same": false, "floating.shadow.enabled": true })]
  for (const base of looks) {
    const s = JSON.parse(JSON.stringify(base))
    s.apps = routed.map((name) => ({ class: "app" + name + "/x", open: "fade", animate: true, dim: false }))
    const text = G.chunk(s, { version: "0.1.0" })
    for (const name of routed) assert.ok(!text.includes(name), name)
    assert.ok(!text.includes("/eval"))
    const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(text)], { HOME: home() })
    assert.deepStrictEqual(r.errors, [])
    assert.strictEqual(r.rules["tracery-app-0"].match.class, "app\\/instances\\/x", "the class itself is kept exactly")
  }
})

test("a Hyprland whose version can't be read: steps that need a newer one are left out", () => {
  const r = steps(look({ "tiled.glow.enabled": true, "floating.glow.same": false }), { HOME: home(), STUB_HYPRLAND_VERSION: "unknown" })
  assert.strictEqual(r.rules["tracery-floating-glow"], undefined)
  assert.match(r.tracery.status, /rule:floating-glow \(needs Hyprland 0\.57\.0\)/)
})

test("the largest look the settings allow stays well inside one hyprctl argument (R3-L2)", () => {
  // 50 apps, each class 128 characters of three-byte UTF-8 (12 bytes of
  // escapes per character), each with every per-app effect.
  const s = JSON.parse(JSON.stringify(look({ "motion.moves": "spring", "tiled.glow.enabled": true, "tiled.border.enabled": true, "tiled.dim.enabled": true,
    "floating.border.same": false, "floating.glow.same": false, "floating.dim.same": false, "floating.shadow.enabled": true })))
  s.apps = []
  for (let i = 0; i < 50; i++) s.apps.push({ class: String.fromCharCode(0x4e00 + i).repeat(128), open: "fade", animate: false, dim: false })
  const text = G.chunk(s, { version: "0.1.0" })
  assert.ok(text.length < G.MAX_CHUNK, String(text.length))
  // Each rule is in it once: its fingerprint is a hash, not a second copy.
  assert.strictEqual(text.split(G.luaString(s.apps[7].class)).length - 1, 1)
  const r = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(text)], { HOME: home() })
  assert.deepStrictEqual(r.errors, [])
})

test("a look that styles the shadow records it as Hyprland has it; one that doesn't, or stands down, leaves no record (R4-L2)", () => {
  const fs = require("node:fs")
  const styled = look({ "floating.shadow.enabled": true, "floating.shadow.range": 16, "floating.shadow.power": 3, "floating.shadow.colors": ["#ff0000"], "floating.shadow.opacity": 0.5 })
  const rt = fs.mkdtempSync(path.join(require("node:os").tmpdir(), "tracery-shadow-"))
  fs.mkdirSync(path.join(rt, "tracery"))
  run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(G.chunk(styled, { version: "0.1.0" }))], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.strictEqual(fs.readFileSync(path.join(rt, "tracery/shadow"), "utf8"), "16 3 80ff0000\n")
  // Not styled any more: the record goes.
  run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(G.chunk(S.defaults(), { version: "0.1.0" }))], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.strictEqual(fs.existsSync(path.join(rt, "tracery/shadow")), false)
  fs.rmSync(rt, { recursive: true })
})

test("Omarchy's switches win on the floating side too: No Gaps takes the floating border down, Animations Off the shadow style", () => {
  const s = look({ "floating.border.same": false, "floating.border.width": 3, "floating.shadow.enabled": true, "floating.shadow.range": 30 })
  const gaps = steps(s, { HOME: home(["window-no-gaps"]) })
  assert.strictEqual(gaps.rules["tracery-floating-border"], undefined, "no floating border rule while No Gaps is on")
  assert.match(gaps.tracery.status, /floating-border \(window-no-gaps\)/)
  const still = steps(s, { HOME: home(["no-animations"]) })
  assert.notStrictEqual(still.config["decoration.shadow.range"], 30, "no shadow style while Animations Off is on")
  assert.match(still.tracery.status, /opt:decoration\.shadow \(no-animations\)/)
})
