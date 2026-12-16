// Tests for PanelModel.js: the panel's choices, labels and drawn spring.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const path = require("node:path")
const M = require(path.join(__dirname, "..", "src", "PanelModel.js"))
const S = require(path.join(__dirname, "..", "src", "Settings.js"))

test("every choice the panel offers is one tracery.json takes, with a label", () => {
  const lists = { "motion.workspaces": M.WORKSPACES, "motion.open": M.OPEN, "tiled.glow.sweep": M.SWEEPS, "tiled.border.sweep": M.BORDER_SWEEPS }
  for (const [p, list] of Object.entries(lists)) {
    const field = S.fieldAt(p)
    for (const item of list) {
      assert.ok(field.values.includes(item.value), p + ": " + item.value)
      assert.ok(item.label.length > 0)
    }
    assert.strictEqual(list[0].value === field.value || list.some((i) => i.value === field.value), true, p + " offers its default")
  }
  for (const item of M.APP_OPEN) {
    const r = S.read(JSON.stringify({ apps: [{ class: "mpv", open: item.value }] }))
    assert.deepStrictEqual(r.problems, [], item.value)
  }
})

test("the always-sweeping choice says it costs battery (rule 6), and only on windows opened from then on (R6-F3)", () => {
  for (const list of [M.SWEEPS, M.BORDER_SWEEPS]) {
    assert.match(list.find((i) => i.value === "loop").label, /battery/)
    assert.match(list.find((i) => i.value === "loop").label, /from now on/)
  }
})

test("\"omarchy\" choices say they leave things as configured; Instant is its own choice (R6-F7)", () => {
  assert.match(M.WORKSPACES.find((i) => i.value === "omarchy").label, /^As configured/)
  assert.match(M.OPEN.find((i) => i.value === "omarchy").label, /^As configured/)
  assert.strictEqual(M.WORKSPACES.find((i) => i.value === "instant").label, "Instant")
  // For an app it does set something: Omarchy's pop-in.
  assert.strictEqual(M.APP_OPEN.find((i) => i.value === "omarchy").label, "Omarchy's pop in")
})

test("every colour the panel offers is one tracery.json takes", () => {
  for (const c of M.COLORS) {
    const r = S.read(JSON.stringify({ tiled: { glow: { colors: [c.value] } } }))
    assert.deepStrictEqual(r.problems, [], c.value)
  }
})

test("the colour dropdown: a listed colour shows as it is; a gradient or own colour as 'Your own'", () => {
  assert.strictEqual(M.colorValue(undefined), "theme")
  assert.strictEqual(M.colorValue([]), "theme")
  assert.strictEqual(M.colorValue(["accent"]), "accent")
  assert.strictEqual(M.colorValue(["accent", "red"]), "custom")
  assert.strictEqual(M.colorValue(["#123456"]), "custom")
  assert.strictEqual(M.colorOptions(["accent"]), M.COLORS)
  const own = M.colorOptions(["accent", "#123456"])
  assert.deepStrictEqual(own[0], { value: "custom", label: "Your own: accent, #123456" })
  assert.strictEqual(own.length, M.COLORS.length + 1)
})

test("numbers read as people say them", () => {
  assert.strictEqual(M.ms(0.29), "290 ms")
  assert.strictEqual(M.percent(0.535), "54%")
})

test("the drawn spring: at rest, settles at the target; overshoots only with bounce", () => {
  const still = M.springPoints(0.4, 0, 1.2, 120)
  assert.strictEqual(still.length, 121)
  assert.strictEqual(still[0].x, 0)
  assert.ok(Math.abs(still[120].x - 1) < 0.001, "settled")
  assert.strictEqual(M.peak(still), 1, "no bounce, no overshoot")
  const bouncy = M.springPoints(0.4, 0.4, 1.2, 120)
  // Damping ratio 0.6: exp(-pi * 0.6 / 0.8), a 9.5% overshoot.
  assert.ok(Math.abs(M.peak(bouncy) - (1 + Math.exp(-Math.PI * 0.6 / 0.8))) < 0.002, "bounce overshoots, as a spring of that damping does")
  assert.ok(M.peak(M.springPoints(0.4, 0.6, 1.2, 120)) > M.peak(bouncy), "more bounce, more overshoot")
  // Out-of-range input is clamped as tracery.json's is.
  assert.deepStrictEqual(M.springPoints(9, 9, 1, 4), M.springPoints(1.5, 0.6, 1, 4))
})

test("Bounce reads as how far a window swings past its place", () => {
  assert.strictEqual(M.overshootLabel(0), "None")
  assert.strictEqual(M.overshootLabel(0.15), "0.6% past its place")
  assert.strictEqual(M.overshootLabel(0.4), "9.5% past its place")
  assert.strictEqual(M.overshootLabel(0.6), "25% past its place")
  assert.ok(Math.abs(M.overshoot(0.4) - (M.peak(M.springPoints(0.4, 0.4, 1.2, 600)) - 1)) < 0.002, "the drawn curve agrees")
})

test("Add an open app lists each open class once, sorted, none listed already, none empty", () => {
  assert.deepStrictEqual(M.openApps(["mpv", "", "firefox", "mpv", "__proto__", "vlc"], [{ class: "vlc" }]), ["__proto__", "firefox", "mpv"])
  assert.deepStrictEqual(M.openApps([], []), [])
})

test("a held key's repeats (Return, Enter, Space) are taken out before a control that writes a file; first presses and other keys pass", () => {
  const RETURN = 0x01000004, ENTER = 0x01000005, SPACE = 0x20, LEFT = 0x01000012, A = 0x41
  for (const key of [RETURN, ENTER, SPACE]) {
    assert.strictEqual(M.heldRepeat(true, key), true, "a repeat of " + key)
    assert.strictEqual(M.heldRepeat(false, key), false, "a first press of " + key)
  }
  // A held arrow still moves a slider (its saves wait for the keys to stop).
  assert.strictEqual(M.heldRepeat(true, LEFT), false)
  assert.strictEqual(M.heldRepeat(true, A), false)
  assert.strictEqual(M.heldRepeat(undefined, RETURN), false)
})
