// Tracery's settings file, ~/.config/omarchy/tracery.json: what it may hold,
// and reading it. Pure functions, so node can test them (tests/settings.test.js).
//
// The file is meant to be hand-editable, and every key is optional: a missing
// key is Omarchy's own look. Reading never throws. It returns the values to
// use, the problems found (each one keeps that key's default, and pauses
// saving so a click can't overwrite what the user typed), and notes (keys
// Tracery doesn't know: kept as they are on save, so a newer version's
// settings or a dotfiles comment survive).

var VERSION = 1

// Hyprland's floor for a spring's dampening is 0.5 (hl.curve refuses less),
// and dampening = 4*pi*(1 - bounce) / duration, so the longest spring with
// the most bounce (1.5 s, 0.6) still has 3.35. The limits below keep every
// combination valid.
var SCHEMA = {
  motion: {
    // How windows move and resize (tiles making room, swaps, maximize):
    // Omarchy's curve, or a spring.
    moves: { type: "choice", values: ["omarchy", "spring"], value: "omarchy" },
    // The spring: seconds it takes to settle, and how much it overshoots
    // (0 none, 0.6 a lot). Also used by workspace switches when moves is
    // "spring", and by the "springpop" open style.
    duration: { type: "number", min: 0.1, max: 1.5, digits: 2, value: 0.29 },
    bounce: { type: "number", min: 0, max: 0.6, digits: 2, value: 0.15 },
    // Switching workspaces. "omarchy" leaves it as Omarchy (and your own
    // config) sets it: Omarchy makes switches instant.
    workspaces: { type: "choice", values: ["omarchy", "instant", "slide", "slidevert", "fade", "slidefade", "slidefadevert"], value: "omarchy" },
    // Windows opening and closing. "omarchy" is Omarchy's pop-in.
    open: { type: "choice", values: ["omarchy", "springpop", "bigpop", "fade", "slide", "grow"], value: "omarchy" }
  },
  // Decorations of windows on tiled workspaces. Until floating workspaces get
  // their own settings, windows on floating workspaces look the same.
  tiled: {
    // A glow just inside the focused window's edge, in the theme's border
    // colours.
    glow: {
      type: "group",
      fields: {
        enabled: { type: "boolean", value: false },
        // Hyprland's range (pixels) and render_power (1 soft falloff, 4 sharp).
        range: { type: "integer", min: 1, max: 40, value: 8 },
        power: { type: "integer", min: 1, max: 4, value: 2 },
        opacity: { type: "number", min: 0.05, max: 1, digits: 2, value: 0.8 },
        // A sweep around the window when it gains focus. Never a loop: that
        // redraws every window edge every frame (a battery cost).
        sweep: { type: "choice", values: ["once", "off"], value: "once" }
      }
    }
  },
  // Overrides for windows on floating workspaces: none yet.
  floating: {}
}

function own(object, key) {
  return Object.prototype.hasOwnProperty.call(object, key)
}

function isObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value)
}

function defaultsOf(spec) {
  var out = {}
  for (var key in spec) {
    if (!own(spec, key)) continue
    var field = spec[key]
    if (field.type === "group") out[key] = defaultsOf(field.fields)
    else if (field.type) out[key] = field.value
    else out[key] = defaultsOf(field)
  }
  return out
}

function defaults() {
  return defaultsOf(SCHEMA)
}

function describe(value) {
  if (typeof value === "string") return JSON.stringify(value.length > 40 ? value.slice(0, 40) + "..." : value)
  if (value === null) return "null"
  if (Array.isArray(value)) return "a list"
  if (typeof value === "object") return "an object"
  return String(value)
}

function round(value, digits) {
  var scale = Math.pow(10, digits)
  return Math.round(value * scale) / scale
}

// One value against its field. Returns { ok, value } or { ok: false, why }.
function checkValue(field, value) {
  if (field.type === "boolean") {
    if (typeof value === "boolean") return { ok: true, value: value }
    return { ok: false, why: "should be true or false" }
  }
  if (field.type === "choice") {
    if (typeof value === "string" && field.values.indexOf(value) >= 0) return { ok: true, value: value }
    return { ok: false, why: "should be one of " + field.values.join(", ") }
  }
  if (field.type === "number" || field.type === "integer") {
    if (typeof value !== "number" || !isFinite(value) || value < field.min || value > field.max) {
      return { ok: false, why: "should be a number from " + field.min + " to " + field.max }
    }
    return { ok: true, value: field.type === "integer" ? Math.round(value) : round(value, field.digits) }
  }
  return { ok: false, why: "can't be set" }
}

// Reads one level of the file against one level of the schema.
function readLevel(spec, data, path, out, problems, notes, skip) {
  for (var key in data) {
    if (!own(data, key) || key === skip) continue
    var where = path ? path + "." + key : key
    if (!own(spec, key)) {
      notes.push(where + ": not a Tracery setting; kept as it is")
      continue
    }
    var field = spec[key]
    var value = data[key]
    if (field.type === "group" || !field.type) {
      if (!isObject(value)) {
        problems.push(where + ": should be an object like {...}, not " + describe(value) + "; using the defaults")
        continue
      }
      readLevel(field.type === "group" ? field.fields : field, value, where, out[key], problems, notes)
      continue
    }
    var checked = checkValue(field, value)
    if (checked.ok) {
      out[key] = checked.value
    } else {
      problems.push(where + ": " + describe(value) + " " + checked.why + "; using " + describe(field.value))
    }
  }
}

// text: the file's contents ("" or null when there's no file).
// Returns:
//   readable: false when the file isn't a JSON object (nothing in it can be
//             trusted; the caller applies nothing new and never saves over it)
//   settings: the full set of values (defaults where the file says nothing or
//             something wrong); null when not readable
//   problems: what's wrong, one line each; any problem pauses saving
//   notes:    keys Tracery doesn't know (kept on save)
//   data:     the parsed file, unknown keys included, for saving changes into
function read(text) {
  var problems = []
  var notes = []
  if (text === undefined || text === null || String(text).trim() === "") {
    return { readable: true, settings: defaults(), problems: problems, notes: notes, data: {} }
  }
  var data
  try {
    data = JSON.parse(String(text))
  } catch (error) {
    problems.push("isn't valid JSON (" + error.message + ")")
    return { readable: false, settings: null, problems: problems, notes: notes, data: null }
  }
  if (!isObject(data)) {
    problems.push("should be a JSON object like {\"motion\": {\"moves\": \"spring\"}}, not " + describe(data))
    return { readable: false, settings: null, problems: problems, notes: notes, data: null }
  }
  if (own(data, "version")) {
    var v = data.version
    if (typeof v !== "number" || !isFinite(v) || v < 1 || Math.floor(v) !== v) {
      problems.push("version: " + describe(v) + " should be a whole number from 1")
    } else if (v > VERSION) {
      problems.push("version: written by a newer Tracery (version " + v + "); using what this one understands, and not saving over it")
    }
  }
  var settings = defaults()
  readLevel(SCHEMA, data, "", settings, problems, notes, "version")
  return { readable: true, settings: settings, problems: problems, notes: notes, data: data }
}

// The field at a dotted path ("motion.moves", "tiled.glow.range"), or null.
function fieldAt(path) {
  var parts = String(path).split(".")
  var level = SCHEMA
  for (var i = 0; i < parts.length; i++) {
    var key = parts[i]
    if (!isObject(level) || !own(level, key)) return null
    var field = level[key]
    if (i === parts.length - 1) return field.type && field.type !== "group" ? field : null
    level = field.type === "group" ? field.fields : field
  }
  return null
}

function copy(value) {
  return JSON.parse(JSON.stringify(value))
}

// A copy of data (a readable file's .data) with one setting changed.
// Returns { ok, data } or { ok: false, why }. Keys Tracery doesn't know stay.
function withChange(data, path, value) {
  var field = fieldAt(path)
  if (!field) return { ok: false, why: "\"" + String(path) + "\" isn't a Tracery setting" }
  var checked = checkValue(field, value)
  if (!checked.ok) return { ok: false, why: String(path) + " " + checked.why }
  var out = isObject(data) ? copy(data) : {}
  var parts = String(path).split(".")
  var level = out
  for (var i = 0; i < parts.length - 1; i++) {
    if (!isObject(level[parts[i]])) level[parts[i]] = {}
    level = level[parts[i]]
  }
  level[parts[parts.length - 1]] = checked.value
  out.version = VERSION
  return { ok: true, data: out }
}

// The text to save: a fixed key order (version first) so diffs stay small.
function serialize(data) {
  var out = { version: VERSION }
  for (var key in data) {
    if (own(data, key) && key !== "version") out[key] = data[key]
  }
  return JSON.stringify(out, null, 2) + "\n"
}

if (typeof module !== "undefined") {
  module.exports = {
    VERSION: VERSION,
    SCHEMA: SCHEMA,
    defaults: defaults,
    read: read,
    fieldAt: fieldAt,
    withChange: withChange,
    serialize: serialize
  }
}
