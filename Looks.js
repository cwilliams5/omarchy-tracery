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
    description: "Omarchy's own: its curves, instant workspace switches, no glow.",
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
  delete out.profile
  return { ok: true, data: out }
}

// The look after `id` in the list, for a key that cycles; the first one if
// `id` isn't a look (a custom set of settings, or none yet).
function next(id) {
  for (var i = 0; i < LOOKS.length; i++) {
    if (LOOKS[i].id === id) return LOOKS[(i + 1) % LOOKS.length].id
  }
  return LOOKS[0].id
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
// the name is stale or made up (a hand edit, R4-F8).
function wornLook(data) {
  if (data === null || typeof data !== "object" || typeof data.look !== "string") return ""
  var look = byId(data.look)
  return look && sameSections(data, look.settings) ? look.id : ""
}

// The profile data says it wears, if its settings are that profile's.
function wornProfile(data) {
  if (data === null || typeof data !== "object" || typeof data.profile !== "string") return ""
  var at = profileIndex(data, data.profile)
  return at >= 0 && sameSections(data, profilesOf(data)[at]) ? data.profile : ""
}

// What data holds for the look sections, to put back with undo.
function sections(data) {
  var out = {}
  var source = data !== null && typeof data === "object" && !Array.isArray(data) ? data : {}
  for (var i = 0; i < SECTIONS.length; i++) {
    if (own(source, SECTIONS[i])) out[SECTIONS[i]] = copy(source[SECTIONS[i]])
  }
  if (own(source, "look")) out.look = source.look
  if (own(source, "profile")) out.profile = source.profile
  return out
}

// data with saved (from sections()) put back in place of the look sections.
function restore(data, saved) {
  var out = data !== null && typeof data === "object" && !Array.isArray(data) ? copy(data) : {}
  var keys = SECTIONS.concat(["look", "profile"])
  for (var i = 0; i < keys.length; i++) {
    if (saved && own(saved, keys[i])) out[keys[i]] = copy(saved[keys[i]])
    else delete out[keys[i]]
  }
  return out
}

// --- profiles: the user's own looks (tracery.json "profiles") -------------

// Most profiles a file keeps, and the longest name (Settings.js's schema).
var MAX_PROFILES = 20
var MAX_NAME = 40
// Where the user's own settings are kept when a look replaces them: a name
// that says what it holds (R4-F2: "My own settings" sat next to a
// "Your own settings" entry that did nothing).
var KEPT = "Before the last look"

function profilesOf(data) {
  return data !== null && typeof data === "object" && Array.isArray(data.profiles) ? data.profiles : []
}

function profileIndex(data, name) {
  var list = profilesOf(data)
  for (var i = 0; i < list.length; i++) if (list[i] && list[i].name === name) return i
  return -1
}

function goodName(name) {
  return typeof name === "string" && name.length >= 1 && name.length <= MAX_NAME
    && !/[\u0000-\u001f\u007f]/.test(name) && name === name.replace(/^\s+|\s+$/g, "")
}

// The look sections of data, as a profile called name.
function asProfile(data, name) {
  var out = { name: name }
  var source = data !== null && typeof data === "object" && !Array.isArray(data) ? data : {}
  for (var i = 0; i < SECTIONS.length; i++) {
    if (own(source, SECTIONS[i])) out[SECTIONS[i]] = copy(source[SECTIONS[i]])
  }
  return out
}

// data with profile put in its list: in place of one with the same name, or
// at the end. Refused when the list is full; the kept settings (KEPT) don't
// count, so they're always kept (R3-L3).
function putProfile(data, profile) {
  var out = data !== null && typeof data === "object" && !Array.isArray(data) ? copy(data) : {}
  var list = profilesOf(out).slice()
  var at = profileIndex(out, profile.name)
  var named = list.filter(function(p) { return !p || p.name !== KEPT }).length
  if (at >= 0) list[at] = profile
  else if (profile.name !== KEPT && named >= MAX_PROFILES) return { ok: false, why: "there are already " + MAX_PROFILES + " profiles; delete one first" }
  else list.push(profile)
  out.profiles = list
  return { ok: true, data: out }
}

// Saves the settings in use as a profile (replacing one of the same name),
// and marks it worn.
function saveProfile(data, name) {
  if (!goodName(name)) return { ok: false, why: "a profile's name is 1 to " + MAX_NAME + " characters on one line, with no spaces at either end" }
  if (name === KEPT) return { ok: false, why: "\u201c" + KEPT + "\u201d is where Tracery keeps your settings when a look replaces them; choose another name" }
  var r = putProfile(data, asProfile(data, name))
  if (!r.ok) return r
  delete r.data.look
  r.data.profile = name
  return r
}

function deleteProfile(data, name) {
  var at = profileIndex(data, name)
  if (at < 0) return { ok: false, why: "there's no profile called \"" + String(name) + "\"" }
  var out = copy(data)
  out.profiles.splice(at, 1)
  if (out.profiles.length === 0) delete out.profiles
  if (out.profile === name) delete out.profile
  return { ok: true, data: out }
}

// Whether data's look sections are the user's own (set by hand, not a look
// or profile worn as it is), and hold anything.
function ownSettings(data) {
  if (data === null || typeof data !== "object" || Array.isArray(data)) return false
  // By the checked names: a look or profile named in the file whose
  // settings were edited since is the user's own now (R5-L3).
  if (wornLook(data) !== "" || wornProfile(data) !== "") return false
  for (var i = 0; i < SECTIONS.length; i++) {
    var section = data[SECTIONS[i]]
    if (section !== null && typeof section === "object" && Object.keys(section).length > 0) return true
  }
  return false
}

// Before a look or profile replaces the user's own settings, they're kept as
// the profile KEPT (replacing the last one kept), so nothing tuned by hand is
// lost to a click. Returns { data, kept } (kept: false when there was
// nothing to keep or no room).
function keepOwn(data) {
  if (!ownSettings(data)) return { data: data, kept: false }
  var r = putProfile(data, asProfile(data, KEPT))
  return r.ok ? { data: r.data, kept: true } : { data: data, kept: false }
}

function wearProfile(data, name) {
  var at = profileIndex(data, name)
  if (at < 0) return { ok: false, why: "there's no profile called \"" + String(name) + "\"" }
  var profile = profilesOf(data)[at]
  var out = copy(data)
  for (var i = 0; i < SECTIONS.length; i++) {
    if (own(profile, SECTIONS[i])) out[SECTIONS[i]] = copy(profile[SECTIONS[i]])
    else delete out[SECTIONS[i]]
  }
  delete out.look
  out.profile = name
  return { ok: true, data: out }
}

// Wears a profile, keeping settings of one's own first (keepOwn). Wearing
// the kept profile itself over settings of one's own swaps the two: the
// kept settings are worn and the current ones kept in their place, so no
// click loses either (R3-G2: it used to overwrite the kept ones first).
// Returns { ok, data, kept } or { ok: false, why }.
function wearProfileKeeping(data, name) {
  if (name === KEPT && ownSettings(data)) {
    var swap = wearProfile(data, KEPT)
    if (!swap.ok) return swap
    var put = putProfile(swap.data, asProfile(data, KEPT))
    if (!put.ok) return put
    delete put.data.profile
    return { ok: true, data: put.data, kept: true }
  }
  var k = keepOwn(data)
  var w = wearProfile(k.data, name)
  if (!w.ok) return w
  return { ok: true, data: w.data, kept: k.kept }
}

// A shipped look, keeping settings of one's own first.
function wearKeeping(data, id) {
  var k = keepOwn(data)
  var w = wear(k.data, id)
  if (!w.ok) return w
  return { ok: true, data: w.data, kept: k.kept }
}

// A profile as text to share (the clipboard, a file): marked as Tracery's.
function exportText(data, name) {
  var at = profileIndex(data, name)
  if (at < 0) return { ok: false, why: "there's no profile called \"" + String(name) + "\"" }
  var profile = profilesOf(data)[at]
  var out = { "tracery-profile": 1, name: profile.name }
  for (var i = 0; i < SECTIONS.length; i++) if (own(profile, SECTIONS[i])) out[SECTIONS[i]] = profile[SECTIONS[i]]
  return { ok: true, text: JSON.stringify(out, null, 2) + "\n" }
}

// The largest shared profile read (a profile is a few hundred bytes).
var MAX_IMPORT = 65536

// A shared profile (exportText's form) added to data, after the same checks
// as the settings file (check: Settings.readProfile). A name already taken
// gets a number. Returns { ok, data, name } or { ok: false, why }.
function importText(data, text, check) {
  if (typeof text !== "string" || text.trim() === "") return { ok: false, why: "there's nothing to import" }
  if (text.length > MAX_IMPORT) return { ok: false, why: "that's too long to be a Tracery profile" }
  var parsed
  try {
    parsed = JSON.parse(text)
  } catch (error) {
    return { ok: false, why: "that isn't a Tracery profile (not JSON)" }
  }
  if (parsed === null || typeof parsed !== "object" || Array.isArray(parsed) || parsed["tracery-profile"] !== 1) {
    return { ok: false, why: "that isn't a Tracery profile (no \"tracery-profile\": 1)" }
  }
  var given = {}
  for (var key in parsed) if (own(parsed, key) && key !== "tracery-profile") given[key] = parsed[key]
  var r = check({ name: MAX_NAME }, given, "the profile", [], true)
  if (!r.ok) return { ok: false, why: r.problems[0] }
  var profile = r.profile
  var base = profile.name
  // "My own settings" is Tracery's slot: an import by that name gets a
  // number too (R4 nit).
  for (var n = 2; profileIndex(data, profile.name) >= 0 || profile.name === KEPT; n++) {
    var suffix = " " + n
    profile.name = base.slice(0, MAX_NAME - suffix.length).replace(/\s+$/, "") + suffix
  }
  var put = putProfile(data, profile)
  if (!put.ok) return put
  return { ok: true, data: put.data, name: profile.name }
}

if (typeof module !== "undefined") {
  module.exports = {
    LOOKS: LOOKS, SECTIONS: SECTIONS, KEPT: KEPT, MAX_PROFILES: MAX_PROFILES, MAX_IMPORT: MAX_IMPORT,
    byId: byId, wear: wear, next: next, sections: sections, restore: restore,
    saveProfile: saveProfile, deleteProfile: deleteProfile, wearProfile: wearProfile, keepOwn: keepOwn,
    wearProfileKeeping: wearProfileKeeping, wearKeeping: wearKeeping, wornLook: wornLook, wornProfile: wornProfile,
    ownSettings: ownSettings, exportText: exportText, importText: importText
  }
}
