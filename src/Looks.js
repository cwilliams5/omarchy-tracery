// Tracery's looks: named sets of motion and decoration settings to try with
// one command (`omarchy-shell tracery look spring`), or to cycle through from
// a key (`omarchy-shell tracery nextLook`). Pure, so node can test them
// (tests/looks.test.js).
//
// A look replaces the motion, tiled and floating sections of tracery.json
// with its own (anything it doesn't name is Omarchy's), records its id under
// "look", and keeps everything else: the apps list, keys Tracery doesn't
// know. "omarchy" is Omarchy's own look: every one of those sections empty.

var LOOKS = [
  {
    id: "omarchy",
    name: "Omarchy",
    description: "Omarchy's own motion and decoration: its curves, instant workspace switches, no glow (wobble and motion blur stay as you set them).",
    settings: {}
  },
  {
    id: "spring",
    name: "Spring",
    description: "Windows move on a quick spring with a light bounce; workspaces slide.",
    settings: {
      motion: { moves: "spring", duration: 0.29, bounce: 0.15, workspaces: "slide" }
    }
  },
  {
    id: "glide",
    name: "Glide",
    description: "Slower and smooth, no bounce; workspaces slide and fade; windows fade in; a soft glow.",
    settings: {
      motion: { moves: "spring", duration: 0.45, bounce: 0, workspaces: "slidefade", open: "fade" },
      tiled: { glow: { enabled: true, range: 4, power: 3, opacity: 0.53, sweep: "once", sweep_time: 1.5 } }
    }
  },
  {
    id: "lively",
    name: "Lively",
    description: "Snappy with a real bounce; windows spring open; a bold glow that sweeps on focus.",
    settings: {
      motion: { moves: "spring", duration: 0.22, bounce: 0.3, workspaces: "slide", open: "springpop" },
      tiled: { glow: { enabled: true, range: 8, power: 2, opacity: 0.8, sweep: "once", sweep_time: 0.8 } }
    }
  },
  {
    id: "calm",
    name: "Calm",
    description: "Omarchy's curves, workspaces fade, windows fade in, unfocused windows dim a little.",
    settings: {
      motion: { workspaces: "fade", open: "fade" },
      tiled: { dim: { enabled: true, strength: 0.15, fade: 0.4 } }
    }
  }
]

var SECTIONS = ["motion", "tiled", "floating"]

function own(object, key) {
  return Object.prototype.hasOwnProperty.call(object, key)
}

function byId(id) {
  for (var i = 0; i < LOOKS.length; i++) {
    if (LOOKS[i].id === id) return LOOKS[i]
  }
  return null
}

function copy(value) {
  return JSON.parse(JSON.stringify(value))
}

// A copy of data (a readable tracery.json's .data) wearing the look `id`.
// Returns { ok, data } or { ok: false, why }.
function wear(data, id) {
  var look = byId(id)
  if (!look) return { ok: false, why: "there's no look called \"" + String(id) + "\" (" + LOOKS.map(function(l) { return l.id }).join(", ") + ")" }
  var out = data !== null && typeof data === "object" && !Array.isArray(data) ? copy(data) : {}
  for (var i = 0; i < SECTIONS.length; i++) {
    var section = SECTIONS[i]
    if (own(look.settings, section)) out[section] = copy(look.settings[section])
    else delete out[section]
  }
  out.look = look.id
  return { ok: true, data: out }
}

// The look after `id` in the list, for a key that cycles. From settings of
// one's own (no look worn), the first look that isn't Omarchy's: a first
// press shows a look, rather than wiping the settings back to Omarchy's.
function next(id) {
  for (var i = 0; i < LOOKS.length; i++) {
    if (LOOKS[i].id === id) return LOOKS[(i + 1) % LOOKS.length].id
  }
  return LOOKS[1].id
}

// The same data, written with its keys in order: two sets of settings that
// say the same thing compare equal however the file orders them.
function canonical(value) {
  if (Array.isArray(value)) return "[" + value.map(canonical).join(",") + "]"
  if (value !== null && typeof value === "object") {
    return "{" + Object.keys(value).sort().map(function(k) { return JSON.stringify(k) + ":" + canonical(value[k]) }).join(",") + "}"
  }
  return JSON.stringify(value)
}
function sameSections(a, b) {
  for (var i = 0; i < SECTIONS.length; i++) {
    var x = a && own(a, SECTIONS[i]) ? a[SECTIONS[i]] : undefined
    var y = b && own(b, SECTIONS[i]) ? b[SECTIONS[i]] : undefined
    if (canonical(x === undefined ? null : x) !== canonical(y === undefined ? null : y)) return false
  }
  return true
}

// The look data says it wears, if its settings are that look's; "" when
// the name is stale or made up (a hand edit).
function wornLook(data) {
  if (data === null || typeof data !== "object" || typeof data.look !== "string") return ""
  var look = byId(data.look)
  return look && sameSections(data, look.settings) ? look.id : ""
}

// Settings of one's own: no shipped look worn, and something set in a
// look's sections. A look worn over them copies them to the backups first.
function ownSettings(data) {
  return wornLook(data) === "" && data !== null && typeof data === "object" && SECTIONS.some(function(k) {
    return own(data, k) && data[k] !== null && typeof data[k] === "object" && Object.keys(data[k]).length > 0
  })
}

if (typeof module !== "undefined") {
  module.exports = { LOOKS: LOOKS, SECTIONS: SECTIONS, byId: byId, wear: wear, next: next, wornLook: wornLook, ownSettings: ownSettings }
}
