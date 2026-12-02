// Static checks over every QML file Tracery ships (CLAUDE.md rule 9):
// no native text input, no bare `Color.`, and every Text plain text.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")

const root = path.join(__dirname, "..", "src")
const files = fs.readdirSync(root).filter((f) => f.endsWith(".qml"))

// The text without // comments (a comment may name what the code avoids).
function code(file) {
  return fs.readFileSync(path.join(root, file), "utf8").split("\n").map((l) => l.replace(/\/\/.*$/, "")).join("\n")
}

test("there are QML files to check", () => {
  assert.ok(files.includes("Service.qml") && files.includes("Panel.qml") && files.includes("BarWidget.qml"), files.join(", "))
})

test("no native text input (Qt 6.12's read offered clipboard text by itself; the marketplace blocks it)", () => {
  for (const file of files) {
    assert.doesNotMatch(code(file), /\b(TextField|TextInput|TextEdit|TextArea)\b/, file)
  }
})

test("no bare Color. (Qt 6.12's own Color type turns it black): Commons.Color only", () => {
  for (const file of files) {
    assert.doesNotMatch(code(file), /(^|[^\w.])Color\./m, file)
  }
})

test("every Text shows plain text (an app's class or a message is someone else's text)", () => {
  for (const file of files) {
    const text = code(file)
    const opener = /\bText\s*\{/g
    let match
    while ((match = opener.exec(text)) !== null) {
      // The block: from its brace to the brace that closes it.
      let depth = 0
      let end = match.index + match[0].length - 1
      for (; end < text.length; end++) {
        if (text[end] === "{") depth++
        else if (text[end] === "}" && --depth === 0) break
      }
      const block = text.slice(match.index, end + 1)
      const line = text.slice(0, match.index).split("\n").length
      assert.match(block, /textFormat:\s*Text\.PlainText/, file + ":" + line + " has a Text without textFormat: Text.PlainText")
    }
  }
})
