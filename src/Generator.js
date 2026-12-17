// Settings -> the Lua that applies them inside Hyprland. Pure, so node can
// test it (tests/generator.test.js runs the output in a real Lua against a
// stand-in for Hyprland's `hl` API).
//
// Rule 1: nothing from outside reaches Hyprland's Lua as code. Everything
// emitted is a number (finite, clamped again here), a boolean, or a string
// from a fixed table below or checked against a fixed pattern, and every
// string goes through luaString(). The settings were validated by
// Settings.js already; this checks again, so a bug there can't become Lua.
//
// The chunk is for `hyprctl eval`, which puts "return " in front: one
// expression, an immediately called function. What it does:
//   1. Drops the steps an Omarchy toggle says to skip (rule 4), the ones
//      whose options this Hyprland doesn't have, and the ones that need a
//      newer Hyprland (rule 7). Animation leaves Hyprland doesn't have were
//      dropped before (the service asks Hyprland for its leaves once).
//   2. Compares what it will set with what Tracery set before in this Lua
//      state (the global `tracery`). Something set before and not now, or a
//      window rule whose content changed, can only be undone by a config
//      reload: it stops with the error "tracery: reload needed" and changes
//      nothing. (A window rule made again at runtime keeps its old effects,
//      so an unchanged rule is left alone and a changed one reloads.)
//   3. Records what it sets, then sets it. A Lua error in a step doesn't
//      stop the others; it's raised at the end, so the reply says so.
// Errors from Hyprland's own hl.* calls don't raise in Lua: `hyprctl eval`
// lists them in its reply.

// Tracery's own curves, so nothing depends on the names in Omarchy's config.
var CURVES = {
  spring: "traceryMove",
  // Omarchy's easeOutQuint and linear (default/hypr/looknfeel.lua).
  ease: "traceryEase",
  linear: "traceryLinear"
}
var BEZIERS = {
  traceryEase: [[0.23, 1], [0.32, 1]],
  traceryLinear: [[0, 0], [1, 1]]
}

// Omarchy's timings (default/hypr/looknfeel.lua, Omarchy 4.6: every
// duration a fifth shorter than 4.5's 3.79/4.1/1.49), used where Tracery
// changes a style but not the timing (Lua can't read a leaf back).
var OMARCHY = {
  windows: { speed: 3.03, curve: "ease" },
  windowsIn: { speed: 3.28, curve: "ease" },
  windowsOut: { speed: 1.19, curve: "linear" }
}

// Wobbly windows' presets (Hyprland 0.57's decoration.wobble) in Tracery's
// terms: the time of one swing and the bounce, by the move spring's
// formula (spring()), and how far windows bend (Hyprland's intensity).
// "wobbly" is close to Hyprland's own default (stiffness 200, damping 12,
// intensity 0.2); the others were tried on a real desktop first
// (docs/research/wobble/). The panel reads them from here.
var WOBBLE_PRESETS = {
  subtle: { swing: 0.36, bounce: 0.36, bend: 0.12 },
  wobbly: { swing: 0.44, bounce: 0.58, bend: 0.2 },
  jelly: { swing: 0.51, bounce: 0.76, bend: 0.35 }
}
var WOBBLE_NUMBERS = ["swing", "bounce", "bend"]

// What a wobble number shows: the preset's while a preset is on, the
// settings' own otherwise.
function wobbleShown(wobble, key) {
  var w = wobble || {}
  return own(WOBBLE_PRESETS, w.style) ? WOBBLE_PRESETS[w.style][key] : w[key]
}

// About how long a window wobbles after a move, in seconds: Hyprland stops
// a mesh point once it's within 0.25 px, and a spring with this damping
// (4*pi*(1-bounce)/swing, mass 1) decays as e^(-t*2*pi*(1-bounce)/swing):
// from a 100 px bend, ln(400) of those time constants.
function wobbleLasts(swing, bounce) {
  var t = clamp(swing, 0.2, 1, 0.44), b = clamp(bounce, 0, 0.8, 0.58)
  return Math.log(400) * t / (2 * Math.PI * (1 - b))
}

// The settings a wobble change saves, worked out against `wobble` as the
// file has it just before the save: a number set, or "own" picked, while a
// preset is on makes the wobble your own from the preset's numbers, the
// ones set changed. Anything else as it is. `changes`: [[path, value], ...].
function wobbleEdits(wobble, changes) {
  var w = wobble && typeof wobble === "object" ? wobble : {}
  var list = Array.isArray(changes) ? changes : []
  var numbers = {}, others = [], toOwn = false
  for (var i = 0; i < list.length; i++) {
    var path = String(list[i][0]), key = path.replace(/^wobble\./, "")
    if (path.indexOf("wobble.") === 0 && WOBBLE_NUMBERS.indexOf(key) >= 0) numbers[key] = list[i][1]
    else {
      if (path === "wobble.style" && list[i][1] === "own") toOwn = true
      others.push(list[i])
    }
  }
  var moved = Object.keys(numbers).length > 0
  if (!own(WOBBLE_PRESETS, w.style) || (!moved && !toOwn)) return list
  var p = WOBBLE_PRESETS[w.style]
  var out = others.filter(function(c) { return c[0] !== "wobble.style" })
  out.push(["wobble.style", "own"])
  for (var k = 0; k < WOBBLE_NUMBERS.length; k++) {
    var n = WOBBLE_NUMBERS[k]
    out.push(["wobble." + n, own(numbers, n) ? numbers[n] : p[n]])
  }
  return out
}
// The mesh: points along each edge (Hyprland's default 12; 32 cost about
// 4x Hyprland's CPU while windows move, against 2.4x, measured nested).
var WOBBLE_DETAIL = { standard: 12, smooth: 20, finest: 32 }
// Motion blur's copies of a moving window (Hyprland's samples, 2 to 64;
// its own default 7).
var BLUR_DETAIL = { standard: 7, smooth: 16, finest: 32 }

var WORKSPACE_STYLES = {
  slide: "slide",
  slidevert: "slidevert",
  fade: "fade",
  slidefade: "slidefade 30%",
  slidefadevert: "slidefadevert 30%"
}

var OPEN_STYLES = {
  bigpop: "popin 60%",
  fade: "popin 100%",
  slide: "slide",
  grow: "gnomed"
}

// The Omarchy toggles that make Tracery stand down
// (~/.local/state/omarchy/toggles/hypr/<name>.lua).
var TOGGLES = { animationsOff: "no-animations", noGaps: "window-no-gaps" }

// Omarchy's tag for every window on a floating workspace
// (default/hypr/workspace-modes.lua).
var FLOATING_TAG = "omarchy-floating-workspace"

// Tags whose windows other rules keep borderless, which the floating border
// leaves alone: Omarchy's picture-in-picture (default/hypr/apps/pip.lua)
// and Sash's maximized windows. Re-check at each Omarchy update.
var BORDERLESS_TAGS = ["pip", "sash-maximized"]

// Theme colour names (Settings.PALETTE), checked again here.
var PALETTE = [
  "accent", "selection", "muted",
  "foreground", "dark_foreground", "light_foreground", "bright_foreground",
  "background", "dark_background", "darker_background", "lighter_background",
  "red", "yellow", "green", "cyan", "blue", "magenta", "orange", "brown",
  "bright_red", "bright_yellow", "bright_green", "bright_cyan", "bright_blue", "bright_magenta"
]

function own(object, key) {
  return Object.prototype.hasOwnProperty.call(object, key)
}

function clamp(value, min, max, fallback) {
  if (typeof value !== "number" || !isFinite(value)) return fallback
  return Math.min(max, Math.max(min, value))
}

function int(value, min, max, fallback) {
  return Math.round(clamp(value, min, max, fallback))
}

function hex2(value) {
  var n = Math.round(clamp(value, 0, 1, 1) * 255)
  return (n < 16 ? "0" : "") + n.toString(16)
}

// A spring that settles in `duration` seconds with `bounce` (0 none): mass 1,
// stiffness (2*pi/T)^2, dampening 4*pi*(1-b)/T (Tricky Tiles' formula; with
// these the damping ratio is 1 - bounce). Hyprland refuses stiffness or
// dampening at or under 0.5; the clamps keep both well above it.
function spring(duration, bounce) {
  var t = clamp(duration, 0.1, 1.5, 0.29)
  var b = clamp(bounce, 0, 0.6, 0.15)
  return {
    type: "spring",
    mass: 1,
    stiffness: Math.pow(2 * Math.PI / t, 2),
    dampening: 4 * Math.PI * (1 - b) / t
  }
}

// A colour list from Settings ("theme", palette names, "#rrggbb") as the
// items the chunk's gradient() reads: "theme", "p:<name>", "h:<rrggbb>".
// Anything else is dropped; an empty result means the theme's colours.
function colorItems(colors) {
  var list = Array.isArray(colors) ? colors : (typeof colors === "string" ? [colors] : [])
  var out = []
  for (var i = 0; i < list.length && out.length < 3; i++) {
    var item = list[i]
    if (item === "theme") out.push("theme")
    else if (typeof item === "string" && PALETTE.indexOf(item) >= 0) out.push("p:" + item)
    else if (typeof item === "string" && /^#[0-9a-fA-F]{6}$/.test(item)) out.push("h:" + item.slice(1).toLowerCase())
  }
  return out.length > 0 ? out : ["theme"]
}

// A gradient for the chunk to build when it runs (the theme is read then):
// base "active" or "inactive" says which of the theme's border colours
// "theme" means; alpha null keeps the theme's own alpha for theme colours
// (and opaque for the others); angle null takes the theme's.
function gradient(colors, alpha, angle, base) {
  return { __gradient: { items: colorItems(colors), alpha: alpha, angle: angle, base: base || "active" } }
}

// A window class as Hyprland's rule regex (RE2, matched whole): every ASCII
// character that isn't a letter, digit or underscore escaped, so the class
// matches only itself. null for anything Settings wouldn't accept (empty,
// too long, control characters).
function classPattern(value) {
  if (typeof value !== "string" || value.length === 0 || value.length > 128 || /[\u0000-\u001f\u007f]/.test(value)) return null
  // (A space is literal in RE2, and RE2 refuses an escaped one.)
  return value.replace(/[\x21-\x2f\x3a-\x40\x5b-\x5e\x60\x7b-\x7e]/g, "\\$&")
}

function speedFor(seconds, min, max, fallback) {
  return Math.round(clamp(seconds, min, max, fallback) * 100) / 10
}

// What the settings ask Hyprland to do, as data:
//   curves:  [{ name, spec }] defined first (no undo needed: unused curves
//            change nothing)
//   steps:   [{ key, unless, kind, ... }]
//     kind "animation": args for hl.animation
//     kind "config":    table for hl.config; needs: the options it sets
//     kind "rule":      args for hl.window_rule; exact (changing it reloads)
//   missing: keys of steps dropped because Hyprland lacks their leaf
// env.leaves: the animation leaves this Hyprland has (null: assume all).
// Only what differs from Omarchy is in it ("omarchy" choices add nothing).
function plan(settings, env) {
  var s = settings || {}
  var motion = s.motion || {}
  var tiled = s.tiled || {}
  var floating = s.floating || {}
  var glow = tiled.glow || {}
  var border = tiled.border || {}
  var dim = tiled.dim || {}
  var leaves = env && Array.isArray(env.leaves) ? env.leaves : null
  var curves = []
  var steps = []
  var missing = []
  var used = {}

  var springSpec = spring(motion.duration, motion.bounce)
  // Hyprland requires a speed next to a spring and ignores it (springs run
  // on real time); the playground's convention, ten times the duration.
  var springSpeed = speedFor(motion.duration, 0.1, 1.5, 0.29)
  var springy = motion.moves === "spring"

  function timing(anim, fallback) {
    if (springy) {
      anim.spring = CURVES.spring
      anim.speed = springSpeed
    } else {
      anim.bezier = CURVES[fallback.curve]
      anim.speed = fallback.speed
    }
    return anim
  }

  function animation(anim, unless) {
    var key = "anim:" + anim.leaf
    if (leaves && leaves.indexOf(anim.leaf) < 0) {
      missing.push(key)
      return
    }
    if (anim.spring) used.spring = true
    if (anim.bezier === CURVES.ease) used.ease = true
    if (anim.bezier === CURVES.linear) used.linear = true
    steps.push({ key: key, unless: unless || [TOGGLES.animationsOff], kind: "animation", args: anim })
  }

  // An angle sweep (glowangle, borderangle): once on focus, forever, or off.
  function sweep(leaf, choice, seconds, unless) {
    if (choice === "once") animation({ leaf: leaf, enabled: true, speed: speedFor(seconds, 0.2, 5, 1), bezier: CURVES.ease, style: "once" }, unless)
    else if (choice === "loop") animation({ leaf: leaf, enabled: true, speed: speedFor(seconds, 0.2, 5, 1), bezier: CURVES.linear, style: "loop" }, unless)
    else animation({ leaf: leaf, enabled: false }, unless)
  }

  // --- motion ---

  // Window moves and resizes.
  if (springy) animation(timing({ leaf: "windowsMove", enabled: true }, OMARCHY.windows))

  // Workspace switches. The scratchpad and the drop-down terminal keep
  // Omarchy's own slide (default/hypr/qconsole.lua sets their leaves).
  if (motion.workspaces === "instant") {
    animation({ leaf: "workspaces", enabled: false })
  } else if (typeof motion.workspaces === "string" && own(WORKSPACE_STYLES, motion.workspaces)) {
    animation(timing({ leaf: "workspaces", enabled: true, style: WORKSPACE_STYLES[motion.workspaces] }, OMARCHY.windows))
  }

  // Opening and closing windows.
  if (motion.open === "springpop") {
    animation({ leaf: "windowsIn", enabled: true, spring: CURVES.spring, speed: springSpeed, style: "popin 87%" })
  } else if (typeof motion.open === "string" && own(OPEN_STYLES, motion.open)) {
    var style = OPEN_STYLES[motion.open]
    animation({ leaf: "windowsIn", enabled: true, speed: OMARCHY.windowsIn.speed, bezier: CURVES.ease, style: style })
    animation({ leaf: "windowsOut", enabled: true, speed: OMARCHY.windowsOut.speed, bezier: CURVES.linear, style: style })
  }

  // Wobbly windows (Hyprland 0.57): one wobble for every window, and rules
  // that keep tiled or floating ones (by the window's own state) or an
  // app's from it. Missing on 0.56: said, nothing set.
  var wobble = s.wobble || {}
  var wobbleOn = own(WOBBLE_PRESETS, wobble.style) || wobble.style === "own"
  if (wobbleOn) {
    var wp = own(WOBBLE_PRESETS, wobble.style) ? WOBBLE_PRESETS[wobble.style] : wobble
    var wt = clamp(wp.swing, 0.2, 1, 0.44)
    var wb = clamp(wp.bounce, 0, 0.8, 0.58)
    // (Its options are new in 0.57: their check is the version check.)
    steps.push({
      key: "opt:decoration.wobble",
      unless: [TOGGLES.animationsOff],
      kind: "config",
      needs: ["decoration.wobble.enabled", "decoration.wobble.mesh", "decoration.wobble.mass", "decoration.wobble.stiffness", "decoration.wobble.damping", "decoration.wobble.intensity"],
      table: { decoration: { wobble: {
        enabled: true,
        mesh: own(WOBBLE_DETAIL, wobble.detail) ? WOBBLE_DETAIL[wobble.detail] : 12,
        mass: 1,
        stiffness: Math.pow(2 * Math.PI / wt, 2),
        damping: 4 * Math.PI * (1 - wb) / wt,
        intensity: clamp(wp.bend, 0.05, 1, 0.2)
      } } }
    })
    if (wobble.tiled === false)
      steps.push({ key: "rule:wobble-tiled", unless: [TOGGLES.animationsOff], kind: "rule", minVersion: [0, 57, 0],
        args: { name: "tracery-wobble-tiled", match: { float: false }, no_wobble: true } })
    if (wobble.floating === false)
      steps.push({ key: "rule:wobble-floating", unless: [TOGGLES.animationsOff], kind: "rule", minVersion: [0, 57, 0],
        args: { name: "tracery-wobble-floating", match: { float: true }, no_wobble: true } })
  }

  // Motion blur: one switch for every window (Hyprland has no rule for it).
  var motionBlur = s.motion_blur || {}
  if (motionBlur.enabled === true) {
    steps.push({
      key: "opt:decoration.motion_blur",
      unless: [TOGGLES.animationsOff],
      kind: "config",
      needs: ["decoration.motion_blur.enabled", "decoration.motion_blur.samples"],
      table: { decoration: { motion_blur: {
        enabled: true,
        samples: own(BLUR_DETAIL, motionBlur.detail) ? BLUR_DETAIL[motionBlur.detail] : 7
      } } }
    })
  }

  // --- decoration ---

  // The glow on the focused window (and, faintly, on the others), and its
  // sweep when focus arrives. Appearance > Animations Off ("draw nothing
  // just for show") turns it off.
  var glowOn = glow.enabled === true
  if (glowOn) {
    var opacity = clamp(glow.opacity, 0.05, 1, 0.8)
    var unfocused = clamp(glow.unfocused, 0, 1, 0)
    steps.push({
      key: "opt:decoration.glow",
      unless: [TOGGLES.animationsOff],
      kind: "config",
      needs: ["decoration.glow.enabled", "decoration.glow.range", "decoration.glow.render_power", "decoration.glow.color", "decoration.glow.color_inactive"],
      table: { decoration: { glow: {
        enabled: true,
        range: int(glow.range, 1, 40, 8),
        render_power: int(glow.power, 1, 4, 2),
        color: gradient(glow.colors, hex2(opacity), null, "active"),
        color_inactive: unfocused > 0 ? gradient(glow.colors, hex2(opacity * unfocused), null, "active") : "rgba(00000000)"
      } } }
    })
    sweep("glowangle", glow.sweep, glow.sweep_time)
  }

  // The border: width, colours, angle. Appearance > No Gaps (border 0) wins.
  var borderOn = border.enabled === true
  if (borderOn) {
    steps.push({
      key: "opt:general.border",
      unless: [TOGGLES.noGaps],
      kind: "config",
      needs: ["general.border_size", "general.col.active_border", "general.col.inactive_border"],
      table: { general: {
        border_size: int(border.width, 0, 10, 2),
        col: {
          active_border: gradient(border.colors, null, int(border.angle, 0, 359, 45), "active"),
          inactive_border: gradient(border.unfocused, null, int(border.angle, 0, 359, 45), "inactive")
        }
      } }
    })
    sweep("borderangle", border.sweep, border.sweep_time, [TOGGLES.animationsOff, TOGGLES.noGaps])
  }

  // Dimming unfocused windows, and how long the dimming takes to change.
  // Hyprland has one switch and one strength for every window; tiled and
  // floating windows are told apart below by a rule that keeps one kind
  // from dimming. Floating windows follow the tiled setting ("same"), or
  // have their own on/off.
  var tiledDim = dim.enabled === true
  var floatingDimSettings = floating.dim || {}
  var floatingDim = floatingDimSettings.same !== false ? tiledDim : floatingDimSettings.enabled === true
  if (tiledDim || floatingDim) {
    steps.push({
      key: "opt:decoration.dim",
      unless: [],
      kind: "config",
      needs: ["decoration.dim_inactive", "decoration.dim_strength"],
      table: { decoration: { dim_inactive: true, dim_strength: Math.round(clamp(dim.strength, 0.05, 0.8, 0.2) * 100) / 100 } }
    })
    var fade = clamp(dim.fade, 0, 2, 0.3)
    if (fade === 0) animation({ leaf: "fadeDim", enabled: false })
    else animation({ leaf: "fadeDim", enabled: true, speed: speedFor(fade, 0.1, 2, 0.3), bezier: CURVES.ease })
    // Omarchy's picture-in-picture windows (its `pip` tag) are pinned and
    // almost never focused: a video would play dimmed while you work in
    // another window. They never dim. By tag only (rule 1: no titles).
    steps.push({ key: "rule:dim-keep-pip", unless: [], kind: "rule",
      args: { name: "tracery-dim-keep-pip", match: { tag: "pip" }, no_dim: true } })
  }

  // --- floating workspaces (window rules on Omarchy's tag) ---

  var fGlow = floating.glow || {}
  var fBorder = floating.border || {}
  var fShadow = floating.shadow || {}
  var match = { tag: FLOATING_TAG }

  // No glow on floating windows: Hyprland 0.57's no_glow rule.
  if (glowOn && fGlow.same === false) {
    steps.push({ key: "rule:floating-glow", unless: [TOGGLES.animationsOff], kind: "rule", minVersion: [0, 57, 0],
      args: { name: "tracery-floating-glow", match: match, no_glow: true } })
  }
  // A border of their own (it wraps Omarchy's titlebar too).
  if (fBorder.same === false) {
    steps.push({ key: "rule:floating-border", unless: [TOGGLES.noGaps], kind: "rule",
      args: { name: "tracery-floating-border", match: match,
        border_size: int(fBorder.width, 0, 10, 2),
        border_color: gradient(fBorder.colors, null, int(fBorder.angle, 0, 359, 45), "active") } })
    // Windows other rules keep borderless stay so: in Hyprland the rule
    // registered last wins, and Tracery's come after the whole config.
    // Omarchy's picture-in-picture windows (its `pip` tag) and Sash's
    // maximized windows. By tag only (rule 1: no titles), so Omarchy's
    // title-matched Meet and Hermes HUD windows do get the border.
    BORDERLESS_TAGS.forEach(function(tag) {
      steps.push({ key: "rule:floating-border-keep-" + tag, unless: [TOGGLES.noGaps], kind: "rule",
        args: { name: "tracery-floating-border-keep-" + tag, match: { tag: tag }, border_size: 0 } })
    })
  }
  // Tiled windows dim and floating ones don't: windows on floating
  // workspaces never dim, by Omarchy's tag.
  if (tiledDim && !floatingDim) {
    steps.push({ key: "rule:floating-dim", unless: [], kind: "rule",
      args: { name: "tracery-floating-dim", match: match, no_dim: true } })
  }
  // Floating windows dim and tiled ones don't: tiled windows never dim. By
  // the window's own state, since a rule can't match "not tagged": a window
  // floating over a tiled workspace (a dialog, one toggled floating) dims
  // too. Hyprland checks the rule again whenever a window floats or tiles.
  if (!tiledDim && floatingDim) {
    steps.push({ key: "rule:tiled-dim", unless: [], kind: "rule",
      args: { name: "tracery-tiled-dim", match: { float: false }, no_dim: true } })
  }
  // The shadow Omarchy turns on for floating windows: its size and colour.
  // Never shadow.enabled (rule 5): set while shadows are off, Omarchy's
  // floating mode would skip its own scoping and every tiled window would
  // get one.
  if (fShadow.enabled === true) {
    steps.push({
      key: "opt:decoration.shadow",
      unless: [TOGGLES.animationsOff],
      kind: "config",
      // Omarchy's floating setup (workspace-modes.lua set_up_floating)
      // runs after looknfeel.lua while the config loads, when a workspace
      // is saved as floating, and sets its own shadow: the startup line
      // styles it again once the whole config has loaded.
      afterLoad: true,
      needs: ["decoration.shadow.range", "decoration.shadow.render_power", "decoration.shadow.color"],
      table: { decoration: { shadow: {
        range: int(fShadow.range, 1, 60, 16),
        render_power: int(fShadow.power, 1, 4, 3),
        color: gradient(fShadow.colors, hex2(clamp(fShadow.opacity, 0.05, 1, 0.21)), null, "active")
      } } }
    })
  }

  // --- apps with their own way (window rules by class) ---

  var apps = Array.isArray(s.apps) ? s.apps : []
  for (var n = 0; n < apps.length && n < 50; n++) {
    var app = apps[n] || {}
    var pattern = classPattern(app.class)
    if (pattern === null) continue
    var args = { name: "tracery-app-" + n, match: { class: pattern } }
    var effects = 0
    if (app.animate === false) { args.no_anim = true; effects++ }
    else if (app.open === "omarchy") { args.animation = "popin 87%"; effects++ }
    else if (typeof app.open === "string" && own(OPEN_STYLES, app.open)) { args.animation = OPEN_STYLES[app.open]; effects++ }
    if (app.dim === false) { args.no_dim = true; effects++ }
    if (effects > 0) steps.push({ key: "rule:app-" + n, unless: [], kind: "rule", args: args })
    // A rule of its own: Hyprland 0.56 doesn't know no_wobble, and would
    // refuse the app's whole rule. An app that never animates doesn't
    // wobble either: Hyprland moves it in one jump, and feeds the jump to
    // the wobble all the same.
    if (wobbleOn && (app.wobble === false || app.animate === false))
      steps.push({ key: "rule:app-wobble-" + n, unless: [TOGGLES.animationsOff], kind: "rule", minVersion: [0, 57, 0],
        args: { name: "tracery-app-wobble-" + n, match: { class: pattern }, no_wobble: true } })
  }

  if (used.spring) curves.push({ name: CURVES.spring, spec: springSpec })
  if (used.ease) curves.push({ name: CURVES.ease, spec: { type: "bezier", points: BEZIERS.traceryEase } })
  if (used.linear) curves.push({ name: CURVES.linear, spec: { type: "bezier", points: BEZIERS.traceryLinear } })
  return { curves: curves, steps: steps, missing: missing }
}

// --- Lua text ------------------------------------------------------------

// A Lua string literal for any text: printable ASCII as it is, everything
// else (quotes, backslashes, newlines, carriage returns, NUL, non-ASCII as
// its UTF-8 bytes) as a three-digit decimal escape, which no following
// character can extend. The one way any string reaches the generated Lua.
// A slash is escaped too: hyprctl routes a request by searching its whole
// text for names like "/plugin", "/output" or "/hyprsunset" (main.cpp),
// so a string holding one (an app class) would send the chunk elsewhere.
function luaString(value) {
  var text = String(value)
  var out = "\""
  for (var i = 0; i < text.length; i++) {
    var code = text.charCodeAt(i)
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      var low = text.charCodeAt(i + 1)
      if (low >= 0xdc00 && low <= 0xdfff) {
        code = 0x10000 + ((code - 0xd800) << 10) + (low - 0xdc00)
        i++
      }
    }
    if (code >= 0x20 && code < 0x7f && code !== 0x22 && code !== 0x5c && code !== 0x2f) {
      out += String.fromCharCode(code)
      continue
    }
    var bytes
    if (code < 0x80) bytes = [code]
    else if (code < 0x800) bytes = [0xc0 | (code >> 6), 0x80 | (code & 0x3f)]
    else if (code < 0x10000) bytes = [0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f)]
    else bytes = [0xf0 | (code >> 18), 0x80 | ((code >> 12) & 0x3f), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f)]
    for (var j = 0; j < bytes.length; j++) out += "\\" + ("00" + bytes[j]).slice(-3)
  }
  return out + "\""
}

function luaNumber(value) {
  if (typeof value !== "number" || !isFinite(value)) throw new Error("not a finite number: " + value)
  var text = String(Math.round(value * 1e6) / 1e6)
  if (text.indexOf("e") >= 0) text = value.toFixed(6)
  return text
}

var IDENTIFIER = /^[A-Za-z_][A-Za-z0-9_]*$/

// A Lua value from plain data: numbers, booleans, strings, lists, objects
// with identifier keys, and gradients (built by the chunk's gradient()).
// Anything else is a bug, so it throws.
function luaValue(value) {
  if (typeof value === "number") return luaNumber(value)
  if (typeof value === "boolean") return value ? "true" : "false"
  if (typeof value === "string") return luaString(value)
  if (Array.isArray(value)) return "{ " + value.map(luaValue).join(", ") + " }"
  if (value !== null && typeof value === "object") {
    if (own(value, "__gradient")) return "gradient(" + luaGradient(value.__gradient) + ")"
    var parts = []
    for (var key in value) {
      if (!own(value, key)) continue
      if (!IDENTIFIER.test(key)) throw new Error("not a Lua identifier: " + key)
      parts.push(key + " = " + luaValue(value[key]))
    }
    return "{ " + parts.join(", ") + " }"
  }
  throw new Error("can't write " + typeof value + " as Lua")
}

function luaGradient(spec) {
  var items = (spec.items || []).map(function(item) {
    if (item === "theme" || /^h:[0-9a-f]{6}$/.test(item) || (/^p:[a-z_]+$/.test(item) && PALETTE.indexOf(item.slice(2)) >= 0)) return luaString(item)
    throw new Error("bad colour item: " + item)
  })
  if (spec.alpha !== null && !/^[0-9a-f]{2}$/.test(spec.alpha)) throw new Error("bad alpha: " + spec.alpha)
  if (spec.base !== "active" && spec.base !== "inactive") throw new Error("bad base: " + spec.base)
  return "{ items = { " + items.join(", ") + " }"
    + (spec.alpha !== null ? ", alpha = " + luaString(spec.alpha) : "")
    + (spec.angle !== null ? ", angle = " + luaNumber(spec.angle) : "")
    + ", base = " + luaString(spec.base) + " }"
}

// The body of one step's run function.
function stepBody(step) {
  if (step.kind === "animation") return "hl.animation(" + luaValue(step.args) + ")"
  if (step.kind === "config") return "hl.config(" + luaValue(step.table) + ")"
  if (step.kind === "rule") return "hl.window_rule(" + luaValue(step.args) + ")"
  throw new Error("unknown step kind: " + step.kind)
}

// The chunk's fixed part: helpers every chunk has. No settings in here.
var PRELUDE = [
  "  local home = os.getenv(\"HOME\") or \"\"",
  "  local ok_paths, paths = pcall(require, \"default.hypr.paths\")",
  "  local state_home = ok_paths and type(paths) == \"table\" and paths.state_home or nil",
  "  if type(state_home) ~= \"string\" then",
  "    state_home = os.getenv(\"XDG_STATE_HOME\")",
  "    if state_home == nil or state_home == \"\" then state_home = home .. \"/.local/state\" end",
  "  end",
  "  local function toggled(name)",
  "    local file = io.open(state_home .. \"/omarchy/toggles/hypr/\" .. name .. \".lua\", \"r\")",
  "    if file then file:close() return true end",
  // Omarchy 4.6 gives a session that renders on the CPU the Animations Off
  // look without the toggle file (default/hypr/software-rendering.lua);
  // its own helper says when, so Tracery stands down with it.
  // Only when animations really are off then: the user's own looknfeel.lua
  // has the last word there, as Omarchy's own check says.
  "    if name == \"no-animations\" and type(o) == \"table\" and type(o.software_rendering_defaults) == \"function\" then",
  "      local ok, yes = pcall(o.software_rendering_defaults)",
  "      local ok_on, on = pcall(hl.get_config, \"animations.enabled\")",
  "      if ok and yes == true and ok_on and on == false then return \"software-rendering\" end",
  "    end",
  "    return false",
  "  end",
  "  local function has(option)",
  "    local ok, value = pcall(hl.get_config, option)",
  "    return ok and value ~= nil",
  "  end",
  "  local function version_below(want)",
  "    local ok, v = pcall(hl.version)",
  "    local a, b, c = (ok and type(v) == \"string\" and v or \"\"):match(\"^v?(%d+)%.(%d+)%.?(%d*)\")",
  "    if not a then return true end",
  "    local have = { tonumber(a), tonumber(b), tonumber(c) or 0 }",
  "    for i = 1, 3 do",
  "      if have[i] ~= want[i] then return have[i] < want[i] end",
  "    end",
  "    return false",
  "  end",
  // The theme's border colours, as they were before Tracery changed them in
  // this Lua state (a reload starts a new one and reads them again).
  "  local function read_gradient(option)",
  "    local out = { colors = {}, angle = 45 }",
  "    local ok, g = pcall(hl.get_config, option)",
  "    if ok and type(g) == \"table\" and type(g.colors) == \"table\" then",
  "      for _, c in ipairs(g.colors) do",
  "        if type(c) == \"string\" then",
  "          local a, rgb = c:match(\"^0[xX](%x%x)(%x%x%x%x%x%x)$\")",
  "          if a then out.colors[#out.colors + 1] = { rgb = rgb:lower(), a = a:lower() } end",
  "        end",
  "      end",
  "      out.angle = tonumber(g.angle) or out.angle",
  "    end",
  "    return out",
  "  end",
  "  local previous = rawget(_G, \"tracery\")",
  "  if type(previous) ~= \"table\" then previous = nil end",
  "  local base = previous and type(previous.base) == \"table\" and previous.base",
  "    or { active = read_gradient(\"general.col.active_border\"), inactive = read_gradient(\"general.col.inactive_border\") }",
  // The theme's palette, read where Omarchy reads it
  // (default/hypr/workspace-modes.lua, theme_colors).
  "  local palette_cache",
  "  local function palette()",
  "    if palette_cache then return palette_cache end",
  "    palette_cache = {}",
  "    local file = io.open(home .. \"/.local/state/omarchy/current/theme/colors.toml\", \"r\")",
  "    if file then",
  "      for line in file:lines() do",
  "        local key, value = line:match('^%s*([%w_]+)%s*=%s*\"#(%x%x%x%x%x%x)\"')",
  "        if key then palette_cache[key] = value:lower() end",
  "      end",
  "      file:close()",
  "    end",
  "    return palette_cache",
  "  end",
  "  local function gradient(spec)",
  "    local from = base[spec.base] or { colors = {}, angle = 45 }",
  "    local out, angle = {}, spec.angle",
  "    local function add(rgb, a) out[#out + 1] = \"rgba(\" .. rgb .. (spec.alpha or a or \"ff\") .. \")\" end",
  "    local function add_theme()",
  "      for _, c in ipairs(from.colors) do add(c.rgb, c.a) end",
  "      if angle == nil then angle = from.angle end",
  "    end",
  "    for _, item in ipairs(spec.items) do",
  "      if item == \"theme\" then add_theme()",
  "      else",
  "        local kind, value = item:match(\"^(%a):([%w_]+)$\")",
  "        if kind == \"h\" and value:match(\"^%x%x%x%x%x%x$\") then add(value)",
  "        elseif kind == \"p\" and palette()[value] then add(palette()[value]) end",
  "      end",
  "    end",
  "    if #out == 0 then add_theme() end",
  "    if #out == 0 then add(\"ffffff\") end",
  "    return { colors = out, angle = math.floor((angle or 45) + 0.5) }",
  "  end"
].join("\n")

// A 53-bit hash of text, as 14 hex digits (cyrb53, public domain): a
// window rule's fingerprint, so a changed rule can be told from an
// unchanged one without writing the rule a second time.
function hash(text) {
  var h1 = 0xdeadbeef, h2 = 0x41c6ce57
  for (var i = 0; i < text.length; i++) {
    var c = text.charCodeAt(i)
    h1 = Math.imul(h1 ^ c, 2654435761)
    h2 = Math.imul(h2 ^ c, 1597334677)
  }
  h1 = Math.imul(h1 ^ (h1 >>> 16), 2246822507) ^ Math.imul(h2 ^ (h2 >>> 13), 3266489909)
  h2 = Math.imul(h2 ^ (h2 >>> 16), 2246822507) ^ Math.imul(h1 ^ (h1 >>> 13), 3266489909)
  var n = 4294967296 * (2097151 & h2) + (h1 >>> 0)
  return ("00000000000000" + n.toString(16)).slice(-14)
}

// A short fingerprint of what a look sets (its plan and Tracery's version),
// the same whether the service or the startup line applies it, so the
// service can tell the line already loaded the current look.
function lookSig(settings, meta) {
  var p = plan(settings, { leaves: meta && meta.leaves })
  var text = (meta && typeof meta.version === "string" ? meta.version : "0") + "\n" + JSON.stringify(p)
  var h = 5381
  for (var i = 0; i < text.length; i++) h = ((h * 33) ^ text.charCodeAt(i)) >>> 0
  return ("00000000" + h.toString(16)).slice(-8) + "-" + text.length.toString(16)
}

// Lua lines that set `dir`, this Hyprland's own folder for Tracery's
// runtime files, from `run` ($XDG_RUNTIME_DIR):
// $XDG_RUNTIME_DIR/tracery/<HYPRLAND_INSTANCE_SIGNATURE>, the folder the
// service uses. A second Hyprland of the same user (a nested one tried on
// the same config, another login) then never reads or writes this one's
// marker, record or shadow record. Hyprland sets the signature in its own
// environment.
function dirLines(indent) {
  return [
    indent + "local sig = (os.getenv(\"HYPRLAND_INSTANCE_SIGNATURE\") or \"\"):match(\"^[%w_]+$\")",
    indent + "local dir = run .. \"/tracery\" .. (sig and (\"/\" .. sig) or \"\")"
  ]
}

// Lua lines that read the record's count of reload events (see `events`
// in chunk) into the local `events`: carried by every writer, so it counts
// on across loads and evals; 0 when there's no record yet.
var READ_EVENTS = [
  "    local events = 0",
  "    local old = io.open(path, \"r\")",
  "    if old then events = tonumber(((old:read(4096) or \"\"):match(\"^[^\\n]*\") or \"\"):match(\"^%S+ %S+ %d+ (%d+) \")) or 0 old:close() end"
]

// The chunk for `hyprctl eval` (meta.loadedBy "plugin", the default), or the
// body of the startup line's file (meta.loadedBy "line": run while Hyprland
// loads its config, where a raised error would stop the rest of
// looknfeel.lua and be listed as a config error, so it never raises:
// failures go to the record).
// meta.version: Tracery's version; meta.leaves: the animation leaves this
// Hyprland has (null: assume all).
// Returns at once unless this process is Hyprland itself (its name, from
// /proc/self/comm; "hyprland" too, for a binary started by that name).
var IN_HYPRLAND = [
  "  do",
  "    local f = io.open(\"/proc/self/comm\", \"r\")",
  "    local comm = f and (f:read(64) or \"\"):match(\"^[^\\n]*\") or \"\"",
  "    if f then f:close() end",
  "    if comm:lower() ~= \"hyprland\" then return end",
  "  end"
].join("\n")
function chunk(settings, meta) {
  var p = plan(settings, { leaves: meta && meta.leaves })
  var version = meta && typeof meta.version === "string" ? meta.version : "0"
  var line = !!meta && meta.loadedBy === "line"
  var lines = []
  lines.push(line ? "local ok_tracery, err_tracery = pcall(function()" : "(function()")
  // The look file only inside Hyprland. Omarchy 4.6's keybindings scan runs
  // the whole config, the startup line and this file included, in a plain
  // `lua` with a stand-in hl (get_config always nil), after every reload:
  // run there, it would write its record of what that stand-in answered.
  // (An eval always runs inside Hyprland.)
  if (line) lines.push(IN_HYPRLAND)
  lines.push("  local version = " + luaString(version))
  lines.push("  local look = " + luaString(lookSig(settings, meta)))
  lines.push(PRELUDE)
  lines.push("  local curves = {")
  p.curves.forEach(function(curve) {
    lines.push("    { " + luaString(curve.name) + ", " + luaValue(curve.spec) + " },")
  })
  lines.push("  }")
  lines.push("  local steps = {")
  p.steps.forEach(function(step) {
    var fields = ["key = " + luaString(step.key), "unless = " + luaValue(step.unless || [])]
    if (step.needs) fields.push("needs = " + luaValue(step.needs))
    if (step.minVersion) fields.push("min_version = " + luaValue(step.minVersion))
    // A rule's content, to tell an unchanged rule from a changed one.
    if (step.kind === "rule") fields.push("sig = " + luaString(hash(JSON.stringify(step.args))))
    if (step.afterLoad) fields.push("after_load = true")
    lines.push("    { " + fields.join(", ") + ", run = function()")
    lines.push("      " + stepBody(step))
    lines.push("    end },")
  })
  lines.push("  }")
  lines.push("  local wanted, keys, sigs, skipped, missing, off = {}, {}, {}, {}, " + luaValue(p.missing) + ", {}")
  lines.push("  for _, step in ipairs(steps) do")
  lines.push("    local skip = nil")
  lines.push("    for _, name in ipairs(step.unless) do")
  lines.push("      if off[name] == nil then off[name] = toggled(name) end")
  lines.push("      if off[name] and not skip then skip = type(off[name]) == \"string\" and off[name] or name end")
  lines.push("    end")
  lines.push("    local lacks = nil")
  lines.push("    for _, option in ipairs(step.needs or {}) do")
  lines.push("      if not lacks and not has(option) then lacks = option end")
  lines.push("    end")
  lines.push("    if skip then skipped[#skipped + 1] = step.key .. \" (\" .. skip .. \")\"")
  lines.push("    elseif lacks then missing[#missing + 1] = step.key .. \" (no \" .. lacks .. \")\"")
  lines.push("    elseif step.min_version and version_below(step.min_version) then")
  lines.push("      missing[#missing + 1] = step.key .. \" (needs Hyprland \" .. table.concat(step.min_version, \".\") .. \")\"")
  lines.push("    else")
  lines.push("      wanted[#wanted + 1] = step; keys[#keys + 1] = step.key")
  lines.push("      if step.sig then sigs[step.key] = step.sig end")
  lines.push("    end")
  lines.push("  end")
  lines.push("  if previous and type(previous.keys) == \"table\" then")
  lines.push("    local mine = {}")
  lines.push("    for _, key in ipairs(keys) do mine[key] = true end")
  lines.push("    for _, key in ipairs(previous.keys) do")
  lines.push("      if not mine[key] then error(\"tracery: reload needed\", 0) end")
  lines.push("    end")
  lines.push("    local before = type(previous.sigs) == \"table\" and previous.sigs or {}")
  lines.push("    for key, sig in pairs(sigs) do")
  lines.push("      if before[key] ~= nil and before[key] ~= sig then error(\"tracery: reload needed\", 0) end")
  lines.push("    end")
  lines.push("  end")
  lines.push("  local had = previous and type(previous.sigs) == \"table\" and previous.sigs or {}")
  lines.push("  tracery = { version = version, loaded_by = " + luaString(line ? "line" : "plugin") + ", look = look, keys = keys, sigs = sigs, skipped = skipped, missing = missing, base = base }")
  lines.push("  for _, curve in ipairs(curves) do hl.curve(curve[1], curve[2]) end")
  lines.push("  local failed = {}")
  lines.push("  for _, step in ipairs(wanted) do")
  lines.push("    if not (step.sig and had[step.key] == step.sig) then")
  lines.push("      local ok, err = pcall(step.run)")
  lines.push("      if not ok then failed[#failed + 1] = step.key .. \": \" .. tostring(err) end")
  lines.push("    end")
  lines.push("  end")
  if (line) {
    // Steps to run again once the whole config has loaded, on
    // Hyprland's config.reloaded event; kept in `tracery` so the
    // subscription lives as long as this Lua state.
    lines.push("  local later = {}")
    lines.push("  for _, step in ipairs(wanted) do if step.after_load then later[#later + 1] = step end end")
    lines.push("  if #later > 0 and type(hl.on) == \"function\" then")
    lines.push("    local ok_on, sub = pcall(hl.on, \"config.reloaded\", function() for _, step in ipairs(later) do pcall(step.run) end end)")
    lines.push("    if ok_on then tracery.after_load = sub end")
    lines.push("  end")
  }
  lines.push("  tracery.status = \"applied \" .. #keys")
  lines.push("    .. (#skipped > 0 and (\", stood down: \" .. table.concat(skipped, \", \")) or \"\")")
  lines.push("    .. (#missing > 0 and (\", not in this Hyprland: \" .. table.concat(missing, \", \")) or \"\")")
  // The record goes to a file the service reads, not back through `hyprctl
  // repl` (every repl empties Hyprland's list of config errors): who
  // loaded which look, how many things it sets, the count of reload events
  // (`events`, below), the time, ok or not; then the status in words. One
  // record, both paths.
  // (Written to a temporary file and renamed over the record, so a read
  // never finds it half written.)
  lines.push("  local run = os.getenv(\"XDG_RUNTIME_DIR\")")
  lines.push("  if run and run ~= \"\" then")
  dirLines("    ").forEach(function(l) { lines.push(l) })
  lines.push("    local path = dir .. \"/state\"")
  READ_EVENTS.forEach(function(l) { lines.push(l) })
  lines.push("    local file = io.open(path .. \".tmp\", \"w\")")
  lines.push("    if file then file:write(" + luaString(line ? "line" : "plugin") + ", \" \", look, \" \", tostring(#keys), \" \", tostring(events), \" \", tostring(os.time()), \" \", #failed > 0 and \"error\" or \"ok\", \"\\n\", tracery.status .. (#failed > 0 and (\", failed: \" .. table.concat(failed, \"; \")) or \"\"), \"\\n\") file:close() os.rename(path .. \".tmp\", path) end")
  if (line) {
    // `events`: how many of Hyprland's config.reloaded events a Lua state
    // with this look loaded by the line has seen. Hyprland fires that event
    // once at the end of every config load, just before it posts
    // `configreloaded` to the service, so the service takes one count per
    // event: a count ahead of the ones it took means this look was in
    // Hyprland at that event. Counted here, by the line's state only (an
    // eval keeps the count as it is). A reload that loads or unloads a
    // Hyprland plugin loads the config more than once and posts an event
    // for each, all after the last load: the count keeps them apart where
    // an id per load couldn't.
    lines.push("    if type(hl.on) == \"function\" then")
    lines.push("      pcall(hl.on, \"config.reloaded\", function()")
    lines.push("        local f = io.open(path, \"r\")")
    lines.push("        if not f then return end")
    lines.push("        local all = f:read(65536) or \"\"")
    lines.push("        local first, rest = all:match(\"^([^\\n]*)\\n?(.*)$\")")
    lines.push("        f:close()")
    lines.push("        local bumped, n = (first or \"\"):gsub(\"^(%S+ %S+ %d+ )(%d+) \", function(head, c) return head .. tostring(tonumber(c) + 1) .. \" \" end, 1)")
    lines.push("        if n == 1 then local w = io.open(path .. \".tmp\", \"w\") if w then w:write(bumped, \"\\n\", rest or \"\") w:close() os.rename(path .. \".tmp\", path) end end")
    lines.push("      end)")
    lines.push("    end")
  }
  // The shadow as Hyprland now has it, when this look styles it (and the
  // step wasn't stood down or missing): the service compares it with the
  // live options after a window floats or opens, and applies again only if
  // Omarchy's floating set-up replaced it. No file, no check.
  lines.push("    local styled = false")
  lines.push("    for _, step in ipairs(wanted) do if step.key == \"opt:decoration.shadow\" then styled = true end end")
  lines.push("    if styled then")
  lines.push("      local c = hl.get_config(\"decoration.shadow.color\")")
  lines.push("      local cols = {}")
  lines.push("      if type(c) == \"table\" and type(c.colors) == \"table\" then")
  lines.push("        for _, x in ipairs(c.colors) do cols[#cols + 1] = (string.lower(tostring(x)):gsub(\"^0x\", \"\")) end")
  lines.push("      end")
  lines.push("      local shadow = io.open(dir .. \"/shadow\", \"w\")")
  lines.push("      if shadow then shadow:write(tostring(hl.get_config(\"decoration.shadow.range\")), \" \", tostring(hl.get_config(\"decoration.shadow.render_power\")), \" \", table.concat(cols, \",\"), \"\\n\") shadow:close() end")
  lines.push("    else")
  lines.push("      os.remove(dir .. \"/shadow\")")
  lines.push("    end")
  lines.push("  end")
  if (!line) lines.push("  if #failed > 0 then error(\"tracery: \" .. table.concat(failed, \"; \"), 0) end")
  lines.push("  return tracery.status")
  if (line) {
    lines.push("end)")
    // A failure before the steps (a Lua error in the chunk itself) is
    // recorded too (nothing of Tracery's set in this new state), and goes
    // no further.
    lines.push("if not ok_tracery then")
    lines.push("  local run = os.getenv(\"XDG_RUNTIME_DIR\")")
    lines.push("  if run and run ~= \"\" then")
    dirLines("    ").forEach(function(l) { lines.push(l) })
    lines.push("    local path = dir .. \"/state\"")
    READ_EVENTS.forEach(function(l) { lines.push(l) })
    lines.push("    local file = io.open(path .. \".tmp\", \"w\")")
    lines.push("    if file then file:write(\"line - 0 \", tostring(events), \" \", tostring(os.time()), \" error\\nerror: \", tostring(err_tracery), \"\\n\") file:close() os.rename(path .. \".tmp\", path) end")
    lines.push("  end")
    lines.push("end")
    return lines.join("\n")
  }
  lines.push("end)()")
  return lines.join("\n")
}

// What `hyprctl eval` is given: the chunk is written to a file in this
// Hyprland's runtime folder and Hyprland loads it, so the look (app classes
// among it: a web app's class holds its site) is never a process argument,
// which every account on the machine can read in /proc. The request stays
// short and of one length (Hyprland reads a request in 1023-byte reads and
// waits after a full one, HyprCtl.cpp: a chunk sent as the request could
// land on a multiple and freeze it until hyprctl gave up).
function evalFile(path) {
  return "return dofile(" + luaString(path) + ")"
}

// The file the startup line loads (look.lua in the runtime folder). It
// does nothing unless Tracery's service is running (its marker in
// $XDG_RUNTIME_DIR), so a disabled or removed Tracery leaves Omarchy's look.
// No settings text in its comments: only this fixed header.
function lookFile(settings, meta) {
  var m = {}
  for (var key in meta || {}) if (own(meta, key)) m[key] = meta[key]
  m.loadedBy = "line"
  return [
    "-- Tracery's look, written by Tracery from ~/.config/omarchy/tracery.json for",
    "-- the startup line in looknfeel.lua (Tracery's panel: Load with Hyprland). It's",
    "-- written again on every change; edits here are lost.",
    "do",
    "  local run = os.getenv(\"XDG_RUNTIME_DIR\")",
    "  if not run or run == \"\" then return end",
  ].concat(dirLines("  "), [
    // (A load that stops here writes no record and counts no event: the
    // service then finds no new count, and knows the line didn't run.)
    // The marker of a Tracery running for this Hyprland (its own folder).
    "  local marker = io.open(dir .. \"/running\", \"r\")",
    "  if not marker then return end",
    "  local text = (marker:read(4096) or \"\"):match(\"^[^\\n]*\") or \"\"",
    "  marker:close()",
    // A shell that crashed leaves its marker: the shell that wrote it must
    // still be running, or this is a Tracery that's gone (rule 3).
    "  local pid = text:match(\"^%S+ (%d+)$\")",
    "  local comm = pid and io.open(\"/proc/\" .. pid .. \"/comm\", \"r\")",
    "  if not comm then return end",
    "  local name = (comm:read(64) or \"\"):match(\"^[^\\n]*\") or \"\"",
    "  comm:close()",
    "  if name ~= \"quickshell\" and name ~= \"qs\" then return end",
    "end",
    chunk(settings, m),
    ""
  ]).join("\n")
}

if (typeof module !== "undefined") {
  module.exports = {
    lookSig: lookSig,
    hash: hash,
    lookFile: lookFile,
    CURVES: CURVES,
    TOGGLES: TOGGLES,
    PALETTE: PALETTE,
    FLOATING_TAG: FLOATING_TAG,
    WOBBLE_PRESETS: WOBBLE_PRESETS,
    wobbleShown: wobbleShown,
    wobbleLasts: wobbleLasts,
    wobbleEdits: wobbleEdits,
    WOBBLE_DETAIL: WOBBLE_DETAIL,
    BLUR_DETAIL: BLUR_DETAIL,
    spring: spring,
    classPattern: classPattern,
    plan: plan,
    luaString: luaString,
    luaNumber: luaNumber,
    luaValue: luaValue,
    chunk: chunk,
    evalFile: evalFile
  }
}
