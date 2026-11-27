// Tracery's settings file, ~/.config/omarchy/tracery.json: what it may hold,
// and reading it. Pure functions, so node can test them (tests/settings.test.js).
//
// The file is meant to be hand-editable, and every key is optional: a missing
// key is Omarchy's own look. Reading never throws. It returns the values to
// use, the problems found (each one keeps that key's last good value, or
// its default at start-up, and pauses
// saving so a click can't overwrite what the user typed), and notes (keys
// Tracery doesn't know: kept as they are on save, so a newer version's
// settings or a dotfiles comment survive).

var VERSION = 1

// Colour names Tracery accepts: the keys every Omarchy theme's colors.toml
// has (all 23 themes in Omarchy 4.5), plus orange and brown (20 of them).
// A theme without one falls back to its own border colours. "theme" alone
// means the theme's border colours themselves.
var PALETTE = [
  "accent", "selection", "muted",
  "foreground", "dark_foreground", "light_foreground", "bright_foreground",
  "background", "dark_background", "darker_background", "lighter_background",
  "red", "yellow", "green", "cyan", "blue", "magenta", "orange", "brown",
  "bright_red", "bright_yellow", "bright_green", "bright_cyan", "bright_blue", "bright_magenta"
]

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
  // Decorations. These apply to every window; on floating workspaces the
  // `floating` section below can differ.
  tiled: {
    // A glow just inside the focused window's edge.
    glow: {
      type: "group",
      fields: {
        enabled: { type: "boolean", value: false },
        // Hyprland's range (pixels) and render_power (1 soft falloff, 4 sharp).
        range: { type: "integer", min: 1, max: 40, value: 8 },
        power: { type: "integer", min: 1, max: 4, value: 2 },
        opacity: { type: "number", min: 0.05, max: 1, digits: 2, value: 0.8 },
        colors: { type: "colors", value: ["theme"] },
        // The same glow on unfocused windows, this much as strong (0: none).
        unfocused: { type: "number", min: 0, max: 1, digits: 2, value: 0 },
        // A sweep around the window when it gains focus. "loop" never stops:
        // it redraws the edges of every window opened after it's applied,
        // every frame, while those windows are open (a battery cost; the UI
        // says so). Hyprland starts the loop when a window opens, so windows
        // already open only sweep once on focus.
        sweep: { type: "choice", values: ["once", "off", "loop"], value: "once" },
        sweep_time: { type: "number", min: 0.2, max: 5, digits: 1, value: 1 }
      }
    },
    // The border. Omarchy draws one in the theme's colours (2 px); Appearance
    // > No Gaps turns it off, and then Tracery's stands down too.
    border: {
      type: "group",
      fields: {
        enabled: { type: "boolean", value: false },
        width: { type: "integer", min: 0, max: 10, value: 2 },
        colors: { type: "colors", value: ["theme"] },
        unfocused: { type: "colors", value: ["theme"] },
        angle: { type: "integer", min: 0, max: 359, value: 45 },
        sweep: { type: "choice", values: ["off", "once", "loop"], value: "off" },
        sweep_time: { type: "number", min: 0.2, max: 5, digits: 1, value: 1 }
      }
    },
    // Dimming windows that don't have focus.
    dim: {
      type: "group",
      fields: {
        enabled: { type: "boolean", value: false },
        strength: { type: "number", min: 0.05, max: 0.8, digits: 2, value: 0.2 },
        // Seconds the dimming takes to change (0: at once).
        fade: { type: "number", min: 0, max: 2, digits: 2, value: 0.3 }
      }
    }
  },
  // Windows on Omarchy's floating workspaces (tagged
  // omarchy-floating-workspace). "same": true follows the tiled settings.
  floating: {
    // false: no glow on floating windows (needs Hyprland 0.57's no_glow;
    // Tracery says so on 0.56).
    glow: {
      type: "group",
      fields: {
        same: { type: "boolean", value: true }
      }
    },
    // A border of their own (around the window and its titlebar).
    border: {
      type: "group",
      fields: {
        same: { type: "boolean", value: true },
        width: { type: "integer", min: 0, max: 10, value: 2 },
        colors: { type: "colors", value: ["theme"] },
        angle: { type: "integer", min: 0, max: 359, value: 45 }
      }
    },
    // false: floating windows never dim.
    dim: {
      type: "group",
      fields: {
        same: { type: "boolean", value: true }
      }
    },
    // The shadow Omarchy gives floating windows: its size and colour.
    // Tracery never switches shadows on (Omarchy does, for floating
    // workspaces only).
    shadow: {
      type: "group",
      fields: {
        enabled: { type: "boolean", value: false },
        range: { type: "integer", min: 1, max: 60, value: 16 },
        power: { type: "integer", min: 1, max: 4, value: 3 },
        colors: { type: "colors", value: ["#000000"] },
        opacity: { type: "number", min: 0.05, max: 1, digits: 2, value: 0.21 }
      }
    }
  },
  // Tracery's icon on the top bar (the optional widget). false: hidden, but
  // still on the bar, invisible and zero-sized, so an `omarchy plugin add
  // --enable` install (which lists Tracery only through the widget) keeps
  // running. `omarchy-shell tracery icon show` brings it back.
  icon: { type: "boolean", value: true },
  // The look last worn (Looks.js), for cycling looks and for the UI. A
  // change to motion, tiled or floating afterwards drops it (the service's
  // setSetting): it isn't that look any more.
  look: { type: "text", max: 64, value: "" },
  // The profile last worn (the user's own saved looks, below); dropped the
  // same way.
  profile: { type: "text", max: 40, value: "" },
  // The user's own looks: each a name and the motion, tiled and floating
  // settings as they were saved (only what was set). Read against the same
  // schema as the settings themselves; a bad one is a problem (saving
  // pauses), never applied.
  // (20 of the user's own, and "Before the last look", kept by Tracery.)
  profiles: { type: "profiles", max: 21, name: 40 },
  // Apps that look or move their own way, by window class (as `hyprctl
  // clients` shows it), matched exactly.
  apps: {
    type: "list",
    max: 50,
    item: {
      class: { type: "text", max: 128, value: "" },
      // How its windows open and close ("same": as everything else).
      open: { type: "choice", values: ["same", "omarchy", "fade", "slide", "bigpop", "grow"], value: "same" },
      // false: no animations at all for it (moves, opening, closing).
      animate: { type: "boolean", value: true },
      // false: it never dims (a video player).
      dim: { type: "boolean", value: true }
    }
  }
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
    if (field.type === "list" || field.type === "profiles") out[key] = []
    else if (field.type === "group") out[key] = defaultsOf(field.fields)
    else if (field.type === "colors") out[key] = field.value.slice()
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
  if (field.type === "list") {
    var listProblems = []
    var items = readList(field, value, "", listProblems, [])
    if (listProblems.length > 0) return { ok: false, why: listProblems[0].replace(/^: /, "") }
    return { ok: true, value: items }
  }
  if (field.type === "profiles") {
    var profileProblems = []
    var profiles = readProfiles(field, value, "", profileProblems, [])
    if (profileProblems.length > 0) return { ok: false, why: profileProblems[0].replace(/^: /, "") }
    return { ok: true, value: profiles }
  }
  if (field.type === "text") {
    // No control characters (a newline or carriage return in a class is
    // never real, and is how Hyprforge's injection worked).
    // Nor a lone UTF-16 surrogate: no character, and invalid UTF-8 once
    // written into a pattern.
    if (typeof value === "string" && value.length > 0 && value.length <= field.max && !/[\u0000-\u001f\u007f]/.test(value)
        && !/[\ud800-\udbff](?![\udc00-\udfff])|(?:^|[^\ud800-\udbff])[\udc00-\udfff]/.test(value)) return { ok: true, value: value }
    return { ok: false, why: "should be text of 1 to " + field.max + " characters, on one line" }
  }
  if (field.type === "colors") {
    var list = typeof value === "string" ? [value] : value
    var why = "should be \"theme\", a theme colour name (" + PALETTE.slice(0, 3).join(", ") + ", ...), \"#rrggbb\", or a list of up to 3 of those"
    if (!Array.isArray(list) || list.length < 1 || list.length > 3) return { ok: false, why: why }
    var out = []
    for (var i = 0; i < list.length; i++) {
      var item = list[i]
      if (typeof item !== "string") return { ok: false, why: why }
      if (item === "theme" && list.length === 1) out.push(item)
      else if (PALETTE.indexOf(item) >= 0) out.push(item)
      else if (/^#[0-9a-fA-F]{6}$/.test(item)) out.push(item.toLowerCase())
      else return { ok: false, why: why }
    }
    return { ok: true, value: out }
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
// fallback: the same level of the last good settings, or null. A bad value
// keeps the last good one when there is one (the look doesn't change under
// a typo), else the default.
function readLevel(spec, data, path, out, problems, notes, skip, fallback) {
  var fb = isObject(fallback) ? fallback : null
  for (var key in data) {
    if (!own(data, key) || key === skip) continue
    var where = path ? path + "." + key : key
    if (!own(spec, key)) {
      notes.push(where + ": not a Tracery setting; kept as it is")
      continue
    }
    var field = spec[key]
    var value = data[key]
    var keep = fb && own(fb, key) ? fb[key] : undefined
    if (field.type === "list") {
      var listProblems = []
      var list = readList(field, value, where, listProblems, notes)
      for (var i = 0; i < listProblems.length; i++) problems.push(listProblems[i] + (keep !== undefined ? " (keeping the last good list)" : ""))
      out[key] = listProblems.length > 0 && Array.isArray(keep) ? copy(keep) : list
      continue
    }
    if (field.type === "profiles") {
      var profileProblems = []
      var profiles = readProfiles(field, value, where, profileProblems, notes)
      for (var p = 0; p < profileProblems.length; p++) problems.push(profileProblems[p] + (keep !== undefined ? " (keeping the last good profiles)" : ""))
      out[key] = profileProblems.length > 0 && Array.isArray(keep) ? copy(keep) : profiles
      continue
    }
    if (field.type === "group" || !field.type) {
      if (!isObject(value)) {
        problems.push(where + ": should be an object like {...}, not " + describe(value) + (keep !== undefined ? "; keeping the last good settings" : "; using the defaults"))
        if (isObject(keep)) out[key] = copy(keep)
        continue
      }
      readLevel(field.type === "group" ? field.fields : field, value, where, out[key], problems, notes, undefined, keep)
      continue
    }
    var checked = checkValue(field, value)
    if (checked.ok) {
      out[key] = checked.value
    } else if (keep !== undefined && checkValue(field, keep).ok) {
      out[key] = copy(keep)
      problems.push(where + ": " + describe(value) + " " + checked.why + "; keeping " + describe(Array.isArray(keep) ? keep.join(", ") : keep))
    } else {
      problems.push(where + ": " + describe(value) + " " + checked.why + "; using " + describe(Array.isArray(field.value) ? field.value.join(", ") : field.value))
    }
  }
}

// A list of objects (the apps): each item read against field.item; an item
// that isn't an object or lacks a good `class` is dropped (a problem).
function readList(field, value, where, problems, notes) {
  var out = []
  if (!Array.isArray(value)) {
    problems.push(where + ": should be a list like [{...}], not " + describe(value) + "; using none")
    return out
  }
  for (var i = 0; i < value.length; i++) {
    var at = where + "[" + i + "]"
    if (out.length >= field.max) {
      problems.push(where + ": more than " + field.max + " entries; the rest are left out")
      break
    }
    if (!isObject(value[i])) {
      problems.push(at + ": should be an object like {\"class\": \"mpv\"}, not " + describe(value[i]) + "; left out")
      continue
    }
    var item = defaultsOf(field.item)
    var itemProblems = []
    readLevel(field.item, value[i], at, item, itemProblems, notes)
    var classCheck = checkValue(field.item.class, value[i].class)
    if (!classCheck.ok) {
      problems.push(at + ".class: " + describe(value[i].class) + " " + classCheck.why + "; left out")
      continue
    }
    for (var j = 0; j < itemProblems.length; j++) problems.push(itemProblems[j])
    out.push(item)
  }
  return out
}

// The sections a profile holds (the look's own: motion, tiled, floating).
var PROFILE_SECTIONS = ["motion", "tiled", "floating"]

// A profile's name: 1 to field.name characters on one line, no spaces at
// either end. Returns the name or null.
function profileName(field, value) {
  if (typeof value !== "string") return null
  if (value.length < 1 || value.length > field.name || /[\u0000-\u001f\u007f]/.test(value) || value !== value.replace(/^\s+|\s+$/g, "")) return null
  return value
}

// value with only what the schema knows (for a profile someone shared:
// nothing of theirs that Tracery doesn't use comes into the user's file).
function known(spec, value) {
  var out = {}
  for (var key in value) {
    if (!own(value, key) || !own(spec, key)) continue
    var field = spec[key]
    if (field.type === "group" || !field.type) {
      if (isObject(value[key])) out[key] = known(field.type === "group" ? field.fields : field, value[key])
    } else {
      out[key] = copy(value[key])
    }
  }
  return out
}

// One profile: { name, motion?, tiled?, floating? }, each section checked
// against the schema exactly as the settings file is. Returns { ok, profile }
// (the sections as given, only those present; with prune, only what
// Tracery knows) or { ok: false, problems }.
function readProfile(field, value, at, notes, prune) {
  var problems = []
  if (!isObject(value)) return { ok: false, problems: [at + ": should be an object like {\"name\": \"Evening\", \"motion\": {...}}, not " + describe(value)] }
  var name = profileName(field, value.name)
  if (name === null) problems.push(at + ".name: " + describe(value.name) + " should be text of 1 to " + field.name + " characters, on one line, with no spaces at either end")
  var profile = { name: name }
  for (var key in value) {
    if (!own(value, key) || key === "name") continue
    if (PROFILE_SECTIONS.indexOf(key) < 0) {
      notes.push(at + "." + key + ": not part of a profile; kept as it is")
      continue
    }
    if (!isObject(value[key])) {
      problems.push(at + "." + key + ": should be an object like {...}, not " + describe(value[key]))
      continue
    }
    var spec = SCHEMA[key].fields || SCHEMA[key]
    var scratch = defaultsOf(spec)
    readLevel(spec, value[key], at + "." + key, scratch, problems, notes, undefined, null)
    profile[key] = prune ? known(spec, value[key]) : copy(value[key])
  }
  if (problems.length > 0) return { ok: false, problems: problems }
  return { ok: true, profile: profile }
}

// The profiles list: each read by readProfile; a bad one, or a second with
// the same name, is a problem and left out.
function readProfiles(field, value, where, problems, notes) {
  var out = []
  if (!Array.isArray(value)) {
    problems.push(where + ": should be a list like [{\"name\": ...}], not " + describe(value) + "; using none")
    return out
  }
  // No prototype: a profile could be called "__proto__".
  var names = Object.create(null)
  for (var i = 0; i < value.length; i++) {
    var at = where + "[" + i + "]"
    if (out.length >= field.max) {
      problems.push(where + ": more than " + field.max + " profiles; the rest are left out")
      break
    }
    var r = readProfile(field, value[i], at, notes)
    if (!r.ok) {
      for (var j = 0; j < r.problems.length; j++) problems.push(r.problems[j] + "; left out")
      continue
    }
    if (names[r.profile.name] === true) {
      problems.push(at + ".name: a second profile called " + describe(r.profile.name) + "; left out")
      continue
    }
    names[r.profile.name] = true
    out.push(r.profile)
  }
  return out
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
// fallback: the last good settings (read(...).settings), so a bad value in
// a later edit keeps what was in use. Omitted at start-up: then the default.
function read(text, fallback) {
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
  readLevel(SCHEMA, data, "", settings, problems, notes, "version", fallback)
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
    PALETTE: PALETTE,
    PROFILE_SECTIONS: PROFILE_SECTIONS,
    readProfile: readProfile,
    SCHEMA: SCHEMA,
    defaults: defaults,
    read: read,
    fieldAt: fieldAt,
    withChange: withChange,
    serialize: serialize
  }
}
