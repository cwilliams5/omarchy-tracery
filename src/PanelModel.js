// The panel's pure parts: its choices and labels, how numbers read, and the
// spring curve it draws. node-tested (tests/panelmodel.test.js).

var WORKSPACES = [
  // "omarchy" sets nothing: whatever the config says (Omarchy's own:
  // instant). "instant" switches the animation off whatever it says.
  { value: "omarchy", label: "As configured (instant)" },
  { value: "instant", label: "Instant" },
  { value: "slide", label: "Slide" },
  { value: "slidevert", label: "Slide up and down" },
  { value: "fade", label: "Fade" },
  { value: "slidefade", label: "Slide and fade" },
  { value: "slidefadevert", label: "Slide and fade, up and down" }
]

var OPEN = [
  { value: "omarchy", label: "As configured (pop in)" },
  { value: "springpop", label: "Pop in on the spring" },
  { value: "bigpop", label: "Pop in from small" },
  { value: "fade", label: "Fade" },
  { value: "slide", label: "Slide" },
  { value: "grow", label: "Grow" }
]

// An app's own rule sets a style only; the spring is every window's curve,
// so "Pop in on the spring" isn't offered per app (tracery.json refuses it).
// For an app, "omarchy" sets Omarchy's pop-in on its windows.
var APP_OPEN = [{ value: "same", label: "Like other windows" }].concat(OPEN.filter(function(o) { return o.value !== "springpop" })
  .map(function(o) { return o.value === "omarchy" ? { value: "omarchy", label: "Omarchy's pop in" } : o }))

// One colour per choice here; tracery.json takes up to three for a gradient.
// Wobbly windows: off, the presets (their numbers: a copy of
// Generator.js WOBBLE_PRESETS, checked by a test), or your own numbers.
var WOBBLE = [
  { value: "off", label: "Off" },
  { value: "subtle", label: "Subtle" },
  { value: "wobbly", label: "Wobbly" },
  { value: "jelly", label: "Jelly" },
  { value: "own", label: "Your own" }
]
var WOBBLE_PRESETS = {
  subtle: { settle: 0.36, bounce: 0.36, bend: 0.12 },
  wobbly: { settle: 0.44, bounce: 0.58, bend: 0.2 },
  jelly: { settle: 0.51, bounce: 0.76, bend: 0.35 }
}
var WOBBLE_DETAIL = [
  { value: "standard", label: "Standard" },
  { value: "smooth", label: "Smoother" },
  { value: "finest", label: "Finest (more work while windows move)" }
]

// Motion blur's detail: the same three steps.
var BLUR_DETAIL = WOBBLE_DETAIL

// What a wobble slider shows: the preset's number while a preset is on,
// the settings' own otherwise.
function wobbleShown(wobble, key) {
  var w = wobble || {}
  if (Object.prototype.hasOwnProperty.call(WOBBLE_PRESETS, w.style)) return WOBBLE_PRESETS[w.style][key]
  return w[key]
}

// The settings a wobble change saves (one save): the wobble becomes your
// own, from the preset's numbers when a preset was on, with the moved ones
// changed. `changes`: [[path, value], ...] of wobble.settle, wobble.bounce,
// wobble.bend; none for "Your own" picked from the list.
function wobbleChanges(wobble, changes) {
  var w = wobble || {}
  var moved = {}
  for (var i = 0; i < changes.length; i++) moved[changes[i][0]] = changes[i][1]
  var base = Object.prototype.hasOwnProperty.call(WOBBLE_PRESETS, w.style) ? WOBBLE_PRESETS[w.style] : {}
  var out = [["wobble.style", "own"]]
  var keys = ["settle", "bounce", "bend"]
  for (var k = 0; k < keys.length; k++) {
    var path = "wobble." + keys[k]
    if (Object.prototype.hasOwnProperty.call(moved, path)) out.push([path, moved[path]])
    else if (Object.prototype.hasOwnProperty.call(base, keys[k])) out.push([path, base[keys[k]]])
  }
  return out
}

var COLORS = [
  { value: "theme", label: "The theme's border" },
  { value: "accent", label: "Accent" },
  { value: "foreground", label: "Text" },
  { value: "blue", label: "Blue" },
  { value: "cyan", label: "Cyan" },
  { value: "green", label: "Green" },
  { value: "yellow", label: "Yellow" },
  { value: "orange", label: "Orange" },
  { value: "red", label: "Red" },
  { value: "magenta", label: "Magenta" },
  { value: "#000000", label: "Black" },
  { value: "#ffffff", label: "White" }
]

var SWEEPS = [
  { value: "once", label: "Sweep once on focus" },
  { value: "off", label: "Still" },
  { value: "loop", label: "Always sweeping, windows opened from now on (uses battery)" }
]

var BORDER_SWEEPS = [
  { value: "off", label: "Still" },
  { value: "once", label: "Sweep once on focus" },
  { value: "loop", label: "Always sweeping, windows opened from now on (uses battery)" }
]

// The dropdown value for a colours setting: its first colour, or "custom"
// when the file holds something the dropdown doesn't list (a gradient, a
// colour of the user's own), which the dropdown then shows as it is.
function colorValue(colors) {
  if (!Array.isArray(colors) || colors.length === 0) return "theme"
  if (colors.length > 1) return "custom"
  for (var i = 0; i < COLORS.length; i++) if (COLORS[i].value === colors[0]) return colors[0]
  return "custom"
}

function colorOptions(colors) {
  if (colorValue(colors) !== "custom") return COLORS
  return [{ value: "custom", label: "Your own: " + colors.join(", ") }].concat(COLORS)
}

function ms(seconds) {
  return Math.round(seconds * 1000) + " ms"
}

function percent(fraction) {
  return Math.round(fraction * 100) + "%"
}

// Where a spring that settles in `duration` seconds with `bounce` is at time
// t (0 at rest before, 1 the target): the step response of the same spring
// Tracery gives Hyprland (damping ratio 1 - bounce, natural frequency 2*pi /
// duration). Points for drawing, from 0 to `span` seconds.
function springPoints(duration, bounce, span, count) {
  var t0 = Math.max(0.1, Math.min(1.5, duration))
  var zeta = Math.max(0.0001, 1 - Math.max(0, Math.min(0.6, bounce)))
  var w0 = 2 * Math.PI / t0
  var points = []
  for (var i = 0; i <= count; i++) {
    var t = span * i / count
    var x
    if (zeta >= 1) {
      x = 1 - Math.exp(-w0 * t) * (1 + w0 * t)
    } else {
      var wd = w0 * Math.sqrt(1 - zeta * zeta)
      x = 1 - Math.exp(-zeta * w0 * t) * (Math.cos(wd * t) + zeta / Math.sqrt(1 - zeta * zeta) * Math.sin(wd * t))
    }
    points.push({ t: t, x: x })
  }
  return points
}

// How far past its place a window swings with this bounce (the spring's
// damping ratio is 1 - bounce), as a fraction: 0.15 is about 0.006, 0.6
// about 0.25.
function overshoot(bounce) {
  var zeta = 1 - Math.max(0, Math.min(0.6, bounce))
  if (zeta >= 1) return 0
  return Math.exp(-Math.PI * zeta / Math.sqrt(1 - zeta * zeta))
}
function overshootLabel(bounce) {
  var o = overshoot(bounce)
  if (o < 0.0005) return "None"
  return (o < 0.1 ? (Math.round(o * 1000) / 10) : Math.round(o * 100)) + "% past its place"
}

// The highest point a spring reaches (1 = no overshoot), for scaling the
// drawing.
function peak(points) {
  var top = 1
  for (var i = 0; i < points.length; i++) top = Math.max(top, points[i].x)
  return top
}

// "Add an open app": the open windows' classes, once each, sorted, without
// the empty ones and those already listed.
function openApps(classes, apps) {
  // Maps with no prototype: a class could be called "__proto__".
  var listed = Object.create(null)
  for (var i = 0; i < apps.length; i++) listed[apps[i].class] = true
  var seen = Object.create(null)
  var out = []
  for (var j = 0; j < classes.length; j++) {
    var c = classes[j]
    if (typeof c !== "string" || c === "" || listed[c] || seen[c]) continue
    seen[c] = true
    out.push(c)
  }
  out.sort()
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    openApps: openApps,
    WOBBLE: WOBBLE, WOBBLE_PRESETS: WOBBLE_PRESETS, WOBBLE_DETAIL: WOBBLE_DETAIL, BLUR_DETAIL: BLUR_DETAIL, wobbleShown: wobbleShown, wobbleChanges: wobbleChanges,
    WORKSPACES: WORKSPACES, OPEN: OPEN, APP_OPEN: APP_OPEN, COLORS: COLORS, SWEEPS: SWEEPS, BORDER_SWEEPS: BORDER_SWEEPS,
    colorValue: colorValue, colorOptions: colorOptions, ms: ms, percent: percent, springPoints: springPoints, peak: peak,
    overshoot: overshoot, overshootLabel: overshootLabel
  }
}
