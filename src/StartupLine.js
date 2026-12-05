// The optional startup line (PLAN D3): three lines at the end of the user's
// ~/.config/hypr/looknfeel.lua that make Hyprland load Tracery's look itself,
// while it loads its config, from look.lua in this Hyprland's runtime folder,
// $XDG_RUNTIME_DIR/tracery/<HYPRLAND_INSTANCE_SIGNATURE> (which the service
// makes private and checks before writing there; the line runs what it
// finds, so the file never lives where another account could change it; it
// does nothing while Tracery isn't running). Pure, so node can test it
// (tests/startupline.test.js).
//
// Rule 2: Tracery never writes the user's Hyprland config, except this, and
// only when the user presses the button (or runs `omarchy-shell tracery line
// add`): one marked block, appended; "remove" takes out exactly that text,
// so the file comes back byte for byte. The one exception: an earlier
// release's block, exactly as it was written, which the service replaces
// with this one at start (it loads without checks). A block someone changed
// is never touched. looknfeel.lua loads before Omarchy's toggles, so the
// toggles still win.

var BLOCK = "\n-- >>> tracery: load Tracery's look with Hyprland itself (Tracery's panel takes it out; without Tracery it does nothing and can be deleted) >>>\n"
  // Before loading anything: $XDG_RUNTIME_DIR, its tracery folder, this
  // Hyprland's folder and look.lua must each be what they should (three
  // folders, then a regular file: never a link, a FIFO or anything else;
  // stat without -L), owned by this user (Hyprland's own uid, from
  // /proc/self/status), the folders 0700 and the file writable by no one
  // else. Nothing is opened first: os.rename(f, f) (a file renamed to its own
  // name is left as it is) only answers whether look.lua is there, so a FIFO
  // or a link can't block or redirect it, and the stat runs only then. The
  // stat command is fixed text: the paths reach it as the variables the shell
  // expands (data, never pasted in), under timeout 2; types and permissions
  // come from the raw mode (%f, hex), which no locale translates (%F does).
  + "do local ok, err = pcall(function() local r = os.getenv(\"XDG_RUNTIME_DIR\"); if r == nil or not r:match(\"^/[%w/_.-]+$\") then return end; local g = (os.getenv(\"HYPRLAND_INSTANCE_SIGNATURE\") or \"\"):match(\"^[%w_]+$\"); local f = r .. \"/tracery\" .. (g and (\"/\" .. g) or \"\") .. \"/look.lua\"; if not os.rename(f, f) then return end; local h = io.open(\"/proc/self/status\", \"r\"); if not h then return end; local uid = h:read(\"a\"):match(\"\\nUid:%s+(%d+)\"); h:close(); local p = io.popen(g and \"timeout 2 stat -c '%f %u' -- \\\"$XDG_RUNTIME_DIR\\\" \\\"$XDG_RUNTIME_DIR/tracery\\\" \\\"$XDG_RUNTIME_DIR/tracery/$HYPRLAND_INSTANCE_SIGNATURE\\\" \\\"$XDG_RUNTIME_DIR/tracery/$HYPRLAND_INSTANCE_SIGNATURE/look.lua\\\" 2>/dev/null\" or \"timeout 2 stat -c '%f %u' -- \\\"$XDG_RUNTIME_DIR\\\" \\\"$XDG_RUNTIME_DIR/tracery\\\" \\\"$XDG_RUNTIME_DIR/tracery\\\" \\\"$XDG_RUNTIME_DIR/tracery/look.lua\\\" 2>/dev/null\"); if not p then return end; local out = p:read(\"a\"); p:close(); local n = 0; for line in out:gmatch(\"[^\\n]+\") do n = n + 1; local hex, u = line:match(\"^(%x+) (%d+)$\"); if not hex or u ~= uid then return end; local mode = tonumber(hex, 16); local kind, perm = mode & 0xF000, mode & 0x1FF; if n < 4 then if kind ~= 0x4000 or perm ~= 0x1C0 then return end elseif kind ~= 0x8000 or (perm & 0x12) ~= 0 then return end end; if n == 4 and uid then dofile(f) end end); if not ok then print(\"tracery: \" .. tostring(err)) end end"
  + "\n-- <<< tracery <<<\n"

// The blocks earlier releases wrote, exactly as they wrote them (1.0.0,
// 1.0.1): they load a look file without the checks above, so an update
// that left them would keep an unchecked loader in Hyprland's config.
// Recognised ("old"): the service replaces one with this version's block at
// start, after a copy of the file (rule 2's one exception), and the panel
// offers Update and Remove for one it couldn't replace. While one is in
// place the service hands it no look (look.lua holds only a comment).
var OLD_BLOCKS = [
  "\n-- >>> tracery: load Tracery's look with Hyprland itself (Tracery's panel takes it out; without Tracery it does nothing and can be deleted) >>>\ndo local ok, err = pcall(function() local s = os.getenv(\"XDG_STATE_HOME\"); if s == nil or s == \"\" then s = (os.getenv(\"HOME\") or \"\") .. \"/.local/state\" end; local f = s .. \"/tracery/look.lua\"; local h = io.open(f, \"r\"); if h then h:close(); dofile(f) end end); if not ok then print(\"tracery: \" .. tostring(err)) end end\n-- <<< tracery <<<\n",
  "\n-- >>> tracery: load Tracery's look with Hyprland itself (Tracery's panel takes it out; without Tracery it does nothing and can be deleted) >>>\ndo local ok, err = pcall(function() local r = os.getenv(\"XDG_RUNTIME_DIR\"); if r == nil or r == \"\" then return end; local g = (os.getenv(\"HYPRLAND_INSTANCE_SIGNATURE\") or \"\"):match(\"^[%w_]+$\"); local f = r .. \"/tracery\" .. (g and (\"/\" .. g) or \"\") .. \"/look.lua\"; local h = io.open(f, \"r\"); if h then h:close(); dofile(f) end end); if not ok then print(\"tracery: \" .. tostring(err)) end end\n-- <<< tracery <<<\n"
]

var START = "-- >>> tracery:"
var END = "-- <<< tracery <<<"

function count(text, part) {
  return String(text).split(part).length - 1
}

// "ours" (the block exactly as this version writes it), "old" (exactly
// one block an earlier release wrote), "theirs" (Tracery's markers, but
// the block changed, or more than one), or "none".
function state(text) {
  if (text === null || text === undefined) return "none"
  text = String(text)
  var marked = count(text, START)
  if (marked === 1 && count(text, END) === 1 && count(text, BLOCK) === 1) return "ours"
  if (marked === 1 && count(text, END) === 1 && oldBlock(text) !== null) return "old"
  if (marked > 0 || text.indexOf(END) >= 0) return "theirs"
  return "none"
}

// The earlier release's block in text, when there's exactly one; else null.
function oldBlock(text) {
  for (var i = 0; i < OLD_BLOCKS.length; i++) {
    if (count(text, OLD_BLOCKS[i]) === 1) return OLD_BLOCKS[i]
  }
  return null
}

// text: looknfeel.lua's contents, or null when there's none. Returns
// { ok, changed, text } or { ok: false, why }.
// Whether the file has a top-level `return` (a module that returns a
// table): nothing may follow it, and a block appended after it stops the
// whole file compiling (Hyprland then skips all of looknfeel.lua). Any
// unindented line starting with `return`, or the word `return` anywhere in
// the file's last statement, indented or not: from its last line back to
// where its brackets open (a multi-line `return {` ... `}`, a
// `local M = {}; return M` on one line). A `return` inside a function is
// indented in any file a person wrote; one that isn't, or a last statement
// that only mentions the word, makes this refuse, which is safe:
// `omarchy-shell tracery line text` prints the lines to add by hand, and
// the service says so (how to take the lines out) if Hyprland then lists an
// error in the file.
function endsInReturn(text) {
  var lines = String(text).split("\n")
  for (var j = 0; j < lines.length; j++) {
    if (/^return\b/.test(lines[j])) return true
  }
  var depth = 0
  var started = false
  var statement = ""
  for (var i = lines.length - 1; i >= 0; i--) {
    var line = lines[i].replace(/--.*$/, "").replace(/^\s+|\s+$/g, "")
    if (line === "" && !started) continue
    started = true
    statement = line + "\n" + statement
    for (var k = line.length - 1; k >= 0; k--) {
      var c = line.charAt(k)
      if (c === "}" || c === ")" || c === "]") depth++
      else if (c === "{" || c === "(" || c === "[") depth--
    }
    if (depth <= 0) return /\breturn\b/.test(statement)
  }
  return /\breturn\b/.test(statement)
}

function add(text) {
  var now = state(text)
  if (now === "ours") return { ok: true, changed: false, text: String(text) }
  // An earlier release's block: this version's block in its place.
  if (now === "old") return { ok: true, changed: true, updated: true, text: String(text).replace(oldBlock(String(text)), BLOCK) }
  if (now === "theirs") return { ok: false, why: "it has a Tracery block that was changed since; leaving it alone" }
  if (text !== null && text !== undefined && endsInReturn(text)) {
    return { ok: false, why: "it ends with a return; add Tracery's lines by hand just before it (omarchy-shell tracery line text prints them)" }
  }
  return { ok: true, changed: true, text: (text === null || text === undefined ? "" : String(text)) + BLOCK }
}

function remove(text) {
  var now = state(text)
  if (now === "none") return { ok: true, changed: false, text: text }
  if (now === "theirs") return { ok: false, why: "its Tracery block was changed since; leaving it alone" }
  if (now === "old") return { ok: true, changed: true, text: String(text).replace(oldBlock(String(text)), "") }
  return { ok: true, changed: true, text: String(text).replace(BLOCK, "") }
}

if (typeof module !== "undefined") {
  module.exports = { BLOCK: BLOCK, OLD_BLOCKS: OLD_BLOCKS, state: state, add: add, remove: remove }
}
