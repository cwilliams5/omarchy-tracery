// The opt-in Omarchy menu row (PLAN C7): Appearance > Tracery, which opens
// Tracery's panel. Omarchy plugins can't add menu rows, so Tracery writes
// one into the user's ~/.config/omarchy/extensions/omarchy-menu.jsonc, only
// when the user presses "Add to Omarchy menu", and takes exactly that text
// out on "Remove". Pure, so node can test it (tests/menurow.test.js).
//
// How Omarchy reads that file (plugins/menu/MenuModel.js): whole-line `//`
// comments are dropped, trailing commas are allowed, and the top level is
// an object of id -> row (or { "items": {...} }). So the row goes in right
// after the opening brace, as one comment line and one row line ending in a
// comma, and every other byte of the file stays as it was. Removing finds
// that exact text and deletes it, so the file goes back byte for byte. A
// row by that id that isn't exactly Tracery's is never touched.
//
// The row's `when:` hides it whenever Tracery isn't running: the service
// keeps a marker file in $XDG_RUNTIME_DIR while it runs, and Omarchy checks
// every `when:` each time the menu opens.

var ID = "appearance.tracery"

var ROW = {
  icon: "\u{f05d8}",
  label: "Tracery",
  aliases: ["tracery", "motion", "animations"],
  description: "Window motion and decoration: springs, styles, glow, border",
  when: "[ -e \"$XDG_RUNTIME_DIR/tracery/$HYPRLAND_INSTANCE_SIGNATURE/running\" ]",
  action: "omarchy-shell tracery open"
}

// The exact text Tracery inserts after the file's opening brace.
var INSERT = "\n  // Added by Tracery. Remove it from Tracery's panel, or delete these two lines.\n  "
  + JSON.stringify(ID) + ": " + JSON.stringify(ROW) + ","

// For a file with no rows yet (none, empty, or only comments): a whole
// object, added at the end and taken out the same way. It starts with its
// own newline, so the file's last line (a comment) stays a line of its own.
var OBJECT = "\n{" + INSERT + "\n}\n"

// What Omarchy's menu makes of the text (MenuModel.js readMenuJsonc):
// { ok, rows } with the parsed top level, or { ok: false } when it isn't a
// menu Omarchy would read.
function read(text) {
  var stripped = String(text).replace(/^\s*\/\/[^\n]*(\n|$)/gm, "").replace(/,(\s*[}\]])/g, "$1")
  if (!stripped.trim()) return { ok: true, empty: true, rows: {} }
  var parsed
  try {
    parsed = JSON.parse(stripped)
  } catch (error) {
    return { ok: false }
  }
  if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) return { ok: false }
  return { ok: true, empty: false, rows: parsed }
}

// Where the top-level object's opening brace is: the first line that isn't
// blank or a whole-line comment must start with "{". -1 if not.
function openingBrace(text) {
  var at = 0
  var lines = String(text).split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    var trimmed = line.replace(/^\s+/, "")
    if (trimmed === "" || trimmed.indexOf("//") === 0) {
      at += line.length + 1
      continue
    }
    if (trimmed.charAt(0) !== "{") return -1
    return at + (line.length - trimmed.length)
  }
  return -1
}

function count(text, part) {
  return String(text).split(part).length - 1
}

// Is Tracery's row in the file? "ours" (exactly as written), "theirs" (a row
// by that id Tracery didn't write, or changed since), or "none".
function state(text) {
  if (text === null || text === undefined) return "none"
  if (count(text, INSERT) === 1) return "ours"
  var menu = read(text)
  if (menu.ok && !menu.empty) {
    var rows = menu.rows.items && typeof menu.rows.items === "object" && !Array.isArray(menu.rows.items) ? menu.rows.items : menu.rows
    if (Object.prototype.hasOwnProperty.call(rows, ID)) return "theirs"
  }
  return "none"
}

// The file's text with the row added. text: the file's contents, or null
// when there's no file. Returns { ok, text, changed } or { ok: false, why }.
function add(text) {
  text = text === null || text === undefined ? "" : String(text)
  var now = state(text)
  if (now === "ours") return { ok: true, changed: false, text: text }
  if (now === "theirs") return { ok: false, why: "it already has an \"" + ID + "\" row that Tracery didn't write; leaving it alone" }
  var menu = read(text)
  if (!menu.ok) return { ok: false, why: "Omarchy couldn't read it as a menu either (fix it first)" }
  // No rows yet (empty, or only comments): a whole object at the end.
  if (menu.empty) return { ok: true, changed: true, text: text + OBJECT }
  if (!menu.empty && menu.rows.items && typeof menu.rows.items === "object") {
    return { ok: false, why: "it keeps its rows under \"items\"; add the row by hand" }
  }
  var brace = openingBrace(text)
  if (brace < 0) return { ok: false, why: "it doesn't start with \"{\"" }
  var out = text.slice(0, brace + 1) + INSERT + text.slice(brace + 1)
  var check = read(out)
  if (!check.ok || !check.rows[ID]) return { ok: false, why: "adding the row would break it" }
  return { ok: true, changed: true, text: out }
}

// The file's text with Tracery's row taken out: exactly what add() put in.
// Returns { ok, text, changed } or { ok: false, why }.
function remove(text) {
  if (text === null || text === undefined) return { ok: true, changed: false, text: text }
  text = String(text)
  var now = state(text)
  if (now === "none") return { ok: true, changed: false, text: text }
  if (now === "theirs") return { ok: false, why: "its \"" + ID + "\" row isn't the one Tracery wrote (changed since?); leaving it alone" }
  if (count(text, OBJECT) === 1) return { ok: true, changed: true, text: text.replace(OBJECT, "") }
  return { ok: true, changed: true, text: text.replace(INSERT, "") }
}

if (typeof module !== "undefined") {
  module.exports = { ID: ID, ROW: ROW, INSERT: INSERT, OBJECT: OBJECT, read: read, state: state, add: add, remove: remove }
}
