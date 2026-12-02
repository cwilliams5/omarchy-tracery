// Tests for MenuRow.js: the opt-in Appearance > Tracery row in the user's
// Omarchy menu file. Omarchy's own reader (MenuModel.js) checks the result.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")
const M = require(path.join(__dirname, "..", "src", "MenuRow.js"))

// Omarchy's own menu reader, loaded as the shell loads it.
const OMARCHY_MODEL = "/usr/share/omarchy/shell/plugins/menu/MenuModel.js"
const omarchy = {}
vm.runInNewContext(fs.readFileSync(OMARCHY_MODEL, "utf8"), omarchy)
function omarchyRows(text) { return omarchy.readMenuJsonc(text) }

const PLAYGROUND = fs.readFileSync(path.join(__dirname, "../docs/research/playground/omarchy-menu-rows.jsonc"), "utf8")
const FILES = {
  "no file": null,
  "empty": "",
  "only comments": "// my menu\n// nothing yet\n",
  "a comment with no newline at the end": "// my menu",
  "empty object": "{}\n",
  "one-line object": '{ "mine": {"label": "Mine", "action": "true"} }',
  "the playground's 33 rows": PLAYGROUND,
  "comments, a trailing comma, CRLF": '// top\r\n{\r\n  // a row\r\n  "go.x": {"label": "X", "action": "x"},\r\n}\r\n'
}

test("add puts the row in, and Omarchy's own reader sees it with the right parent, guard and action", () => {
  for (const [name, text] of Object.entries(FILES)) {
    const r = M.add(text)
    assert.strictEqual(r.ok, true, name)
    assert.strictEqual(r.changed, true, name)
    const rows = omarchyRows(r.text)
    assert.ok(rows, name + ": Omarchy reads it")
    const row = rows.find((x) => x.id === "appearance.tracery")
    assert.ok(row, name)
    assert.strictEqual(row.parent, "appearance", name)
    assert.strictEqual(row.kind, "action", name)
    assert.strictEqual(row.action, "omarchy-shell tracery open")
    assert.strictEqual(row.when, '[ -e "$XDG_RUNTIME_DIR/tracery/$HYPRLAND_INSTANCE_SIGNATURE/running" ]')
    const before = text ? omarchyRows(text) : []
    assert.strictEqual(rows.length, before.length + 1, name + ": every other row kept")
  }
})

test("remove gives the file back byte for byte", () => {
  for (const [name, text] of Object.entries(FILES)) {
    if (text === null || text === "") continue
    const added = M.add(text).text
    const removed = M.remove(added)
    assert.strictEqual(removed.ok, true, name)
    assert.strictEqual(removed.text, text, name)
  }
})

test("add twice changes nothing the second time; remove with nothing there changes nothing", () => {
  const once = M.add("{}\n").text
  const twice = M.add(once)
  assert.deepStrictEqual([twice.ok, twice.changed, twice.text], [true, false, once])
  const none = M.remove(PLAYGROUND)
  assert.deepStrictEqual([none.ok, none.changed, none.text], [true, false, PLAYGROUND])
})

test("a row by that id that Tracery didn't write, or changed since, is never touched", () => {
  const theirs = '{\n  "appearance.tracery": {"label": "Mine", "action": "foo"}\n}\n'
  assert.strictEqual(M.state(theirs), "theirs")
  assert.strictEqual(M.add(theirs).ok, false)
  assert.strictEqual(M.remove(theirs).ok, false)
  const edited = M.add("{}\n").text.replace("omarchy-shell tracery open", "omarchy-shell tracery open --edited")
  assert.strictEqual(M.state(edited), "theirs")
  assert.strictEqual(M.remove(edited).ok, false)
})

test("files Omarchy itself couldn't read, or the items form, are refused and left alone", () => {
  for (const text of ["{ nope", "[1, 2]", "x", '{ "a": 1 } trailing', "  // c\n[]"]) {
    const r = M.add(text)
    assert.strictEqual(r.ok, false, JSON.stringify(text))
  }
  assert.match(M.add('{ "items": { "x": {"label": "X"} } }').why, /items/)
})

test("the row is the only thing written: one comment line and one row line", () => {
  assert.strictEqual(M.INSERT.split("\n").length, 3)
  assert.match(M.INSERT, /^\n  \/\/ Added by Tracery/)
  assert.ok(M.INSERT.endsWith(","))
  assert.strictEqual(M.state(M.add(null).text), "ours")
})

test("a file the row would break is refused, untouched (found by fuzzing: a stray comma)", () => {
  for (const text of ["{,}", "// mine\n{,}", "{\n,}"]) {
    assert.strictEqual(M.read(text).ok, true, "it reads as a menu: " + JSON.stringify(text))
    const r = M.add(text)
    assert.strictEqual(r.ok, false, JSON.stringify(text))
    assert.match(r.why, /would break/)
  }
})
