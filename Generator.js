// Settings -> the Lua that applies them inside Hyprland. Pure, so node can
// test it (tests/generator.test.js runs the output in a real Lua against a
// stand-in for Hyprland's `hl` API).
//
// Rule 1: nothing from outside reaches Hyprland's Lua as code. Everything
// emitted is a number (finite, clamped again here), a boolean, or a string
// from a fixed table below, and every string goes through luaString(). The
// settings were validated by Settings.js already; this checks again, so a bug
// there can't become Lua here.
//
// The chunk is for `hyprctl eval`, which puts "return " in front: one
// expression, an immediately called function. What it does:
//   1. Drops the steps an Omarchy toggle says to skip (rule 4: Appearance >
//      Animations Off turns off motion and the glow).
//   2. Compares what it will set with what Tracery set before in this Lua
//      state (the global `tracery`). If something set before isn't set now,
//      only a config reload can give Omarchy's value back, so it stops with
//      the error "tracery: reload needed" and changes nothing.
//   3. Records what it sets, then sets it. A Lua error in a step doesn't stop
//      the others; it's raised at the end, so the reply says so.
// Errors from Hyprland's own hl.* calls (an option it doesn't know) don't
// raise in Lua: `hyprctl eval` lists them in its reply.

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

// Omarchy's timings (default/hypr/looknfeel.lua), used where Tracery changes
// a style but not the timing.
var OMARCHY = {
  windows: { speed: 3.79, curve: "ease" },
  windowsIn: { speed: 4.1, curve: "ease" },
  windowsOut: { speed: 1.49, curve: "linear" }
}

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
var TOGGLES = { animationsOff: "no-animations" }

function own(object, key) {
  return Object.prototype.hasOwnProperty.call(object, key)
}

function clamp(value, min, max, fallback) {
  if (typeof value !== "number" || !isFinite(value)) return fallback
  return Math.min(max, Math.max(min, value))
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

function pick(table, key, fallback) {
  return typeof key === "string" && own(table, key) ? table[key] : fallback
}

// What the settings ask Hyprland to do, as data:
//   curves: [{ name, spec }]      defined first (no undo needed: unused
//                                 curves change nothing)
//   steps:  [{ key, unless, kind, ... }]
//     kind "animation": args for hl.animation
//     kind "glow":      range, power, alpha (two hex digits)
// Only what differs from Omarchy is in it ("omarchy" choices add nothing).
function plan(settings) {
  var s = settings || {}
  var motion = s.motion || {}
  var glow = (s.tiled && s.tiled.glow) || {}
  var curves = []
  var steps = []
  var used = {}

  var springSpec = spring(motion.duration, motion.bounce)
  // Hyprland requires a speed next to a spring and ignores it (springs run
  // on real time); the playground's convention, ten times the duration.
  var springSpeed = Math.round(clamp(motion.duration, 0.1, 1.5, 0.29) * 100) / 10
  var springy = motion.moves === "spring"

  function timing(anim, fallback) {
    if (springy) {
      anim.spring = CURVES.spring
      anim.speed = springSpeed
      used.spring = true
    } else {
      anim.bezier = CURVES[fallback.curve]
      anim.speed = fallback.speed
      used[fallback.curve] = true
    }
    return anim
  }

  function animation(anim) {
    steps.push({ key: "anim:" + anim.leaf, unless: [TOGGLES.animationsOff], kind: "animation", args: anim })
  }

  // Window moves and resizes.
  if (springy) animation(timing({ leaf: "windowsMove", enabled: true }, OMARCHY.windows))

  // Workspace switches. The scratchpad and the drop-down terminal keep
  // Omarchy's own slide (default/hypr/qconsole.lua sets their leaves).
  if (motion.workspaces === "instant") {
    animation({ leaf: "workspaces", enabled: false })
  } else if (own(WORKSPACE_STYLES, motion.workspaces)) {
    animation(timing({ leaf: "workspaces", enabled: true, style: WORKSPACE_STYLES[motion.workspaces] }, OMARCHY.windows))
  }

  // Opening and closing windows.
  if (motion.open === "springpop") {
    used.spring = true
    animation({ leaf: "windowsIn", enabled: true, spring: CURVES.spring, speed: springSpeed, style: "popin 87%" })
  } else if (own(OPEN_STYLES, motion.open)) {
    var style = OPEN_STYLES[motion.open]
    used.ease = true
    used.linear = true
    animation({ leaf: "windowsIn", enabled: true, speed: OMARCHY.windowsIn.speed, bezier: CURVES.ease, style: style })
    animation({ leaf: "windowsOut", enabled: true, speed: OMARCHY.windowsOut.speed, bezier: CURVES.linear, style: style })
  }

  // The glow on the focused window, and its sweep when focus arrives.
  if (glow.enabled === true) {
    var alpha = Math.round(clamp(glow.opacity, 0.05, 1, 0.8) * 255)
    steps.push({
      key: "opt:decoration.glow",
      unless: [TOGGLES.animationsOff],
      kind: "glow",
      range: Math.round(clamp(glow.range, 1, 40, 8)),
      power: Math.round(clamp(glow.power, 1, 4, 2)),
      alpha: (alpha < 16 ? "0" : "") + alpha.toString(16)
    })
    if (glow.sweep === "off") {
      animation({ leaf: "glowangle", enabled: false })
    } else {
      used.ease = true
      animation({ leaf: "glowangle", enabled: true, speed: 10, bezier: CURVES.ease, style: "once" })
    }
  }

  if (used.spring) curves.push({ name: CURVES.spring, spec: springSpec })
  if (used.ease) curves.push({ name: CURVES.ease, spec: { type: "bezier", points: BEZIERS.traceryEase } })
  if (used.linear) curves.push({ name: CURVES.linear, spec: { type: "bezier", points: BEZIERS.traceryLinear } })
  return { curves: curves, steps: steps }
}

// --- Lua text ------------------------------------------------------------

// A Lua string literal for any text: printable ASCII as it is, everything
// else (quotes, backslashes, newlines, carriage returns, NUL, non-ASCII as
// its UTF-8 bytes) as a three-digit decimal escape, which no following
// character can extend. The one way any string reaches the generated Lua.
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
    if (code >= 0x20 && code < 0x7f && code !== 0x22 && code !== 0x5c) {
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

// A Lua value from plain data: numbers, booleans, strings, lists and
// objects with identifier keys. Anything else is a bug, so it throws.
function luaValue(value) {
  if (typeof value === "number") return luaNumber(value)
  if (typeof value === "boolean") return value ? "true" : "false"
  if (typeof value === "string") return luaString(value)
  if (Array.isArray(value)) return "{ " + value.map(luaValue).join(", ") + " }"
  if (value !== null && typeof value === "object") {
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

// The body of one step's run function.
function stepBody(step) {
  if (step.kind === "animation") return "hl.animation(" + luaValue(step.args) + ")"
  if (step.kind === "glow") {
    if (!/^[0-9a-f]{2}$/.test(step.alpha)) throw new Error("bad alpha: " + step.alpha)
    // The theme's border colours, read when the step runs, so the glow
    // follows the theme (a theme change reloads Hyprland, and Tracery
    // applies again). Hyprland returns them as "0xAARRGGBB"; the glow keeps
    // the colour and uses its own alpha.
    return [
      "local colors, angle = {}, 45",
      "local ok, border = pcall(hl.get_config, \"general.col.active_border\")",
      "if ok and type(border) == \"table\" and type(border.colors) == \"table\" then",
      "  for _, c in ipairs(border.colors) do",
      "    local rgb = type(c) == \"string\" and c:match(\"^0[xX]%x%x(%x%x%x%x%x%x)$\")",
      "    if rgb then colors[#colors + 1] = \"rgba(\" .. rgb .. " + luaString(step.alpha) + " .. \")\" end",
      "  end",
      "  angle = tonumber(border.angle) or angle",
      "end",
      "if #colors == 0 then colors = { \"rgba(ffffff\" .. " + luaString(step.alpha) + " .. \")\" } end",
      "hl.config({ decoration = { glow = { enabled = true, range = " + luaNumber(step.range) + ", render_power = " + luaNumber(step.power)
        + ", color = { colors = colors, angle = math.floor(angle + 0.5) }, color_inactive = \"rgba(00000000)\" } } })"
    ].join("\n      ")
  }
  throw new Error("unknown step kind: " + step.kind)
}

// The chunk for `hyprctl eval`. meta.version: Tracery's version.
function chunk(settings, meta) {
  var p = plan(settings)
  var version = meta && typeof meta.version === "string" ? meta.version : "0"
  var lines = []
  lines.push("(function()")
  lines.push("  local version = " + luaString(version))
  lines.push("  local ok_paths, paths = pcall(require, \"default.hypr.paths\")")
  lines.push("  local state_home = ok_paths and type(paths) == \"table\" and paths.state_home or nil")
  lines.push("  if type(state_home) ~= \"string\" then")
  lines.push("    state_home = os.getenv(\"XDG_STATE_HOME\")")
  lines.push("    if state_home == nil or state_home == \"\" then state_home = (os.getenv(\"HOME\") or \"\") .. \"/.local/state\" end")
  lines.push("  end")
  lines.push("  local function toggled(name)")
  lines.push("    local file = io.open(state_home .. \"/omarchy/toggles/hypr/\" .. name .. \".lua\", \"r\")")
  lines.push("    if file then file:close() return true end")
  lines.push("    return false")
  lines.push("  end")
  lines.push("  local curves = {")
  p.curves.forEach(function(curve) {
    lines.push("    { " + luaString(curve.name) + ", " + luaValue(curve.spec) + " },")
  })
  lines.push("  }")
  lines.push("  local steps = {")
  p.steps.forEach(function(step) {
    lines.push("    { key = " + luaString(step.key) + ", unless = " + luaValue(step.unless || []) + ", run = function()")
    lines.push("      " + stepBody(step))
    lines.push("    end },")
  })
  lines.push("  }")
  lines.push("  local wanted, keys, skipped, off = {}, {}, {}, {}")
  lines.push("  for _, step in ipairs(steps) do")
  lines.push("    local skip = nil")
  lines.push("    for _, name in ipairs(step.unless) do")
  lines.push("      if off[name] == nil then off[name] = toggled(name) end")
  lines.push("      if off[name] then skip = name end")
  lines.push("    end")
  lines.push("    if skip then skipped[#skipped + 1] = step.key .. \" (\" .. skip .. \")\"")
  lines.push("    else wanted[#wanted + 1] = step; keys[#keys + 1] = step.key end")
  lines.push("  end")
  lines.push("  local previous = rawget(_G, \"tracery\")")
  lines.push("  if type(previous) == \"table\" and type(previous.keys) == \"table\" then")
  lines.push("    local mine = {}")
  lines.push("    for _, key in ipairs(keys) do mine[key] = true end")
  lines.push("    for _, key in ipairs(previous.keys) do")
  lines.push("      if not mine[key] then error(\"tracery: reload needed\", 0) end")
  lines.push("    end")
  lines.push("  end")
  lines.push("  tracery = { version = version, loaded_by = \"plugin\", keys = keys, skipped = skipped }")
  lines.push("  for _, curve in ipairs(curves) do hl.curve(curve[1], curve[2]) end")
  lines.push("  local failed = {}")
  lines.push("  for _, step in ipairs(wanted) do")
  lines.push("    local ok, err = pcall(step.run)")
  lines.push("    if not ok then failed[#failed + 1] = step.key .. \": \" .. tostring(err) end")
  lines.push("  end")
  lines.push("  tracery.status = \"applied \" .. #keys .. (#skipped > 0 and (\", stood down: \" .. table.concat(skipped, \", \")) or \"\")")
  lines.push("  if #failed > 0 then error(\"tracery: \" .. table.concat(failed, \"; \"), 0) end")
  lines.push("  return tracery.status")
  lines.push("end)()")
  return lines.join("\n")
}

if (typeof module !== "undefined") {
  module.exports = {
    CURVES: CURVES,
    TOGGLES: TOGGLES,
    spring: spring,
    plan: plan,
    luaString: luaString,
    luaNumber: luaNumber,
    luaValue: luaValue,
    chunk: chunk
  }
}
