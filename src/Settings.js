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
    // "same": dim when tiled windows do. false: on their own, by
    // "enabled" (off: never dim; on: dim, whether tiled windows do or not).
    // The strength is tiled.dim's: Hyprland has one for every window.
    dim: {
      type: "group",
      fields: {
        same: { type: "boolean", value: true },
        enabled: { type: "boolean", value: false }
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
  // Wobbly windows (Hyprland 0.57's decoration.wobble): windows bend as
  // they move, dragged or animated (tiles making room, swaps, a floating
  // window moved), and spring back; fullscreen windows never do. Its own
  // section, so wearing a look (which replaces motion, tiled and floating)
  // keeps it. "style": off, a preset (Generator.js WOBBLE_PRESETS; its
  // numbers, not the ones below), or "own" (the numbers below: "swing"
  // the time of one swing and "bounce" by the move spring's formula, so
  // more bounce wobbles longer; "bend" Hyprland's intensity). Setting a
  // number while a preset is on makes it your own, from the preset's
  // numbers (Generator.js wobbleEdits). "detail": the mesh (12, 20 or 32 points a side; finer is
  // smoother and costs more while windows move). "tiled"/"floating": by the
  // window's own state, so a floating dialog on a tiled workspace counts as
  // floating. It costs Hyprland CPU only while windows move.
  wobble: {
    style: { type: "choice", values: ["off", "subtle", "wobbly", "jelly", "own"], value: "off" },
    swing: { type: "number", min: 0.2, max: 1, digits: 2, value: 0.44 },
    bounce: { type: "number", min: 0, max: 0.8, digits: 2, value: 0.58 },
    bend: { type: "number", min: 0.05, max: 1, digits: 2, value: 0.2 },
    detail: { type: "choice", values: ["standard", "smooth", "finest"], value: "standard" },
    tiled: { type: "boolean", value: true },
    floating: { type: "boolean", value: true }
  },
  // Motion blur (Hyprland's decoration.motion_blur, 0.56 and later): a
  // moving window is drawn smeared along its path between frames. Every
  // window alike (Hyprland has no per-window switch); never fullscreen
  // ones. Its own section, so a look keeps it. "detail": the copies drawn
  // (7, 16 or 32; more is smoother and more work for the graphics card
  // while windows move).
  motion_blur: {
    enabled: { type: "boolean", value: false },
    detail: { type: "choice", values: ["standard", "smooth", "finest"], value: "standard" }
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
  // Apps that look or move their own way, by window class (as `hyprctl
  // clients` shows it), matched exactly.
  apps: {
    type: "list",
    max: 50,
    item: {
      class: { type: "text", max: 128, value: "" },
      // How its windows open and close ("same": as everything else).
      open: { type: "choice", values: ["same", "omarchy", "fade", "slide", "bigpop", "grow"], value: "same" },
      // false: no animations at all for it (moves, opening, closing), and
      // no wobble.
      animate: { type: "boolean", value: true },
      // false: it never dims (a video player).
      dim: { type: "boolean", value: true },
      // false: it never wobbles (with wobbly windows on).
      wobble: { type: "boolean", value: true }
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
    if (field.type === "list") out[key] = []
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
  if (field.type === "text") {
    // No control characters (a newline or carriage return in a class is
    // never real, and is how a Lua injection in another plugin worked).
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
    // Keys Tracery doesn't know stay with their entry (noted above), so a
    // change to the list saves them back (a "__proto__" one too, as a plain
    // key: setOwn never sets a prototype).
    for (var k in value[i]) if (own(value[i], k) && !own(field.item, k)) setOwn(item, k, copy(value[i][k]))
    out.push(item)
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
// Every key the file had is kept, a "__proto__" one too (setOwn).
function serialize(data) {
  var out = { version: VERSION }
  for (var key in data) {
    if (own(data, key) && key !== "version") setOwn(out, key, data[key])
  }
  return escapeLoneSurrogates(JSON.stringify(out, null, 2)) + "\n"
}
// A lone UTF-16 surrogate (a "\ud800" escape in a value Tracery doesn't
// know, kept on save) as its escape again: JSON.stringify leaves it raw, and
// Qt's UTF-8 would write U+FFFD in its place, changing the user's value. It
// can only stand inside a JSON string, where the escape means the same.
function escapeLoneSurrogates(text) {
  var out = ""
  for (var i = 0; i < text.length; i++) {
    var c = text.charCodeAt(i)
    if (c >= 0xd800 && c <= 0xdbff && i + 1 < text.length && (text.charCodeAt(i + 1) & 0xfc00) === 0xdc00) {
      out += text.charAt(i) + text.charAt(i + 1)
      i++
    } else if (c >= 0xd800 && c <= 0xdfff) {
      out += "\\u" + c.toString(16)
    } else {
      out += text.charAt(i)
    }
  }
  return out
}

// The text's size in UTF-8 bytes, as it's written to the disk (a character
// past U+FFFF is a surrogate pair here and four bytes there; a lone
// surrogate goes out as U+FFFD, three). A file is never written past the
// size Tracery reads back: the next read would refuse the file Tracery
// wrote.
function byteLength(text) {
  var s = String(text)
  var n = 0
  for (var i = 0; i < s.length; i++) {
    var c = s.charCodeAt(i)
    if (c < 0x80) n += 1
    else if (c < 0x800) n += 2
    else if (c >= 0xd800 && c <= 0xdbff && i + 1 < s.length && (s.charCodeAt(i + 1) & 0xfc00) === 0xdc00) {
      n += 4
      i++
    }
    else n += 3
  }
  return n
}
function overCap(text, cap) {
  return byteLength(text) > cap
}

// obj[key] = value as an own, plain key, whatever the key: assigning to
// "__proto__" would set obj's prototype (and JSON.stringify would drop it).
function setOwn(obj, key, value) {
  Object.defineProperty(obj, key, { value: value, enumerable: true, writable: true, configurable: true })
}

if (typeof module !== "undefined") {
  module.exports = {
    VERSION: VERSION,
    PALETTE: PALETTE,
    SCHEMA: SCHEMA,
    defaults: defaults,
    read: read,
    fieldAt: fieldAt,
    withChange: withChange,
    serialize: serialize,
    byteLength: byteLength,
    overCap: overCap
  }
}
