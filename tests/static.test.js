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

test("every slider in the panel moves over its setting's range exactly (Settings.js), no further", () => {
  const S = require(path.join(root, "Settings.js"))
  const panel = fs.readFileSync(path.join(root, "Panel.qml"), "utf8")
  const sliders = panel.split("SliderRow {").slice(1).map((p) => p.slice(0, 700))
  let n = 0
  for (const body of sliders) {
    const p = body.match(/path:\s*"([^"]+)"/), lo = body.match(/minimum:\s*([0-9.]+)/), hi = body.match(/maximum:\s*([0-9.]+)/)
    if (!p) continue
    const field = S.fieldAt(p[1])
    assert.ok(field, p[1] + " is a setting")
    assert.ok(lo && hi, p[1] + ": its range is written out")
    assert.strictEqual(Number(lo[1]), field.min, p[1] + " minimum")
    assert.strictEqual(Number(hi[1]), field.max, p[1] + " maximum")
    n++
  }
  assert.ok(n >= 15, "found the panel's sliders (" + n + ")")
})

// The marketplace reviewer's rules for files and helpers (CLAUDE.md rule
// 12), over every QML file: they're shapes no behaviour test can see.
// A block from its opening brace to the brace that closes it.
function block(text, at) {
  let depth = 0
  let end = text.indexOf("{", at)
  for (; end < text.length; end++) {
    if (text[end] === "{") depth++
    else if (text[end] === "}" && --depth === 0) break
  }
  return text.slice(at, end + 1)
}
function blocks(text, opener) {
  const out = []
  const re = new RegExp("\\b" + opener + "\\s*\\{", "g")
  let match
  while ((match = re.exec(text)) !== null) out.push({ at: match.index, text: block(text, match.index), line: text.slice(0, match.index).split("\n").length })
  return out
}

test("no file opened in the shell: every FileView only watches (preload: false), and none reads or writes", () => {
  let n = 0
  for (const file of files) {
    const text = code(file)
    for (const b of blocks(text, "FileView")) {
      assert.match(b.text, /preload:\s*false/, file + ":" + b.line + " has a FileView that loads its file")
      assert.match(b.text, /watchChanges:\s*true/, file + ":" + b.line + " has a FileView that doesn't watch")
      n++
    }
    assert.doesNotMatch(text, /\.text\(\)|\.reload\(\)|setText\(|blockAllReads|blockWrites|blockLoading/, file + " reads or writes through a FileView")
  }
  assert.ok(n >= 4, "found the watches (" + n + ")")
})

test("every helper runs under timeout -k (a helper that ignores the stop would hold its Process)", () => {
  for (const file of files) {
    const text = code(file)
    assert.doesNotMatch(text, /"timeout",\s*"[0-9]/, file + ": a timeout without -k")
    assert.doesNotMatch(text, /\btimeout [0-9]/, file + ": a timeout without -k in a script")
    // Every command a Process runs starts with timeout -k.
    for (const m of text.matchAll(/(?:\bcommand:|\.command\s*=)\s*\[\s*([^\]\n]*)/g)) {
      assert.match(m[1], /^"timeout",\s*"-k"/, file + ": a command that doesn't start with timeout -k: " + m[1].slice(0, 60))
    }
  }
})

test("every collected output is capped where it's made, the deadline around the whole pipeline", () => {
  for (const file of files) {
    const text = code(file)
    for (const b of blocks(text, "Process")) {
      if (!/StdioCollector/.test(b.text)) continue
      const id = (b.text.match(/\bid:\s*(\w+)/) || [])[1]
      // A command written in the block runs to its collector (a long one
      // spans lines); one set at run time is a line of its own.
      const commands = [...b.text.matchAll(/\bcommand:\s*\[([\s\S]*?)\bstdout:/g)].map((m) => m[1])
        .concat([...text.matchAll(new RegExp("\\b" + id + "\\.command\\s*=\\s*\\[([^\\n]*)", "g"))].map((m) => m[1]))
      assert.ok(commands.length > 0, file + ":" + b.line + ": a collected Process with no command found")
      for (const c of commands) {
        // The read helper caps its own output (its per-file cap and batch
        // total); any other command pipes into head -c inside its sh -c.
        assert.ok(/reader\.helper/.test(c) || (/"sh",\s*"-c"/.test(c) && /\| (stdbuf -o0 )?head -c /.test(c)), file + ":" + b.line + ": an uncapped collector: " + c.slice(0, 80))
      }
    }
  }
})

test("nothing run detached but the teardown (it has to outlive the service), and no text through omarchy-notification-send", () => {
  let n = 0
  for (const file of files) {
    const text = code(file)
    n += (text.match(/execDetached/g) || []).length
    assert.doesNotMatch(text, /omarchy-notification-send/, file)
  }
  assert.strictEqual(n, 1)
  assert.match(code("Service.qml"), /function undoOnTeardown\(\) \{[\s\S]*?Quickshell\.execDetached/)
})

test("every control that writes a file takes a held key's repeats out first", () => {
  const panel = code("Panel.qml")
  // Every Button and Toggle, and the switch rows' component.
  let n = 0
  for (const kind of ["Button", "Toggle"]) {
    for (const b of blocks(panel, kind)) {
      if (/component SwitchRow: $/.test(panel.slice(Math.max(0, b.at - 30), b.at))) continue
      assert.match(b.text, /Keys\.forwardTo:\s*\[heldKeysGuard\]/, "Panel.qml:" + b.line + " a " + kind + " without the held-key guard")
      n++
    }
  }
  assert.ok(n >= 9, "found the panel's buttons and switches (" + n + ")")
  assert.match(panel, /component SwitchRow: Toggle \{[^}]*Keys\.forwardTo: sw\.panel \? \[sw\.panel\.heldKeys\]/)
  const looks = blocks(panel, "ButtonGroup").find((b) => /objectName: "looks"/.test(b.text))
  assert.match(looks.text, /Keys\.forwardTo:\s*\[heldKeysGuard\]/, "the looks row")
  const widget = code("BarWidget.qml")
  const catcher = blocks(widget, "PanelKeyCatcher")[0]
  assert.match(catcher.text, /Keys\.forwardTo:\s*\[heldKeys\]/, "the widget's dropdown")
})

test("no write's size or md5 in the helper's arguments: they go in its environment (every account reads argv)", () => {
  const text = code("TraceryWrite.qml")
  const args = [...text.matchAll(/args:\s*\[([^\]]*)\]/g)].map((m) => m[1])
  assert.ok(args.length >= 2, "the swap's and the put's arguments found")
  for (const a of args) assert.doesNotMatch(a, /md5|byteLength|digest/, "a size or digest in argv: " + a)
  assert.match(text, /proc\.environment\s*=\s*job\.env/, "the job's environment is the helper's")
})

test("the writer deletes nothing a swap moved out: only its temporary file before any exchange (never pruned, the README says how)", () => {
  const w = fs.readFileSync(path.join(__dirname, "..", "bin", "tracery-write"), "utf8").split("\n").filter((l) => !/^\s*#/.test(l))
  const deletions = w.filter((l) => /\brm\b|\bunlink\b/.test(l)).map((l) => l.trim())
  // The missing file's temporary name once linked (or not), the swap's
  // temporary file before the exchange (the trap, unarmed until then), a
  // refused exchange (nothing exchanged), and put's temporary file.
  assert.deepStrictEqual(deletions, [
    `trap 'rm -f -- "$t"' EXIT`,
    `trap '[ -n "$keep" ] || rm -f -- "$t"; [ -n "$keep" ] && [ -e "$t" ] && { s=$(sum "$t"); w=other; [ "$s" = "$rd" ] && w=read; [ "$s" = "$new" ] && w=new; printf "%s out %s %s\\n" "$nonce" "$w" "$t"; }' EXIT`,
    `keep=1; mv -T --no-copy --exchange -- "$t" "$target" || { rm -f -- "$t"; [ -e "$target" ] || exit 10; exit 9; }`,
    `trap 'rm -f -- "$t"' EXIT`,
  ])
})

// (The startup line's own two reads, Hyprland's /proc/self/status and its
// fixed stat's four lines, are read whole: accepted, PLAN.)
test("the look's Lua reads every file up to a size, never a whole line or file", () => {
  const G = require(path.join(__dirname, "..", "src", "Generator.js"))
  const S = require(path.join(__dirname, "..", "src", "Settings.js"))
  for (const text of [G.chunk(S.defaults(), {}), G.lookFile(S.defaults(), {}), fs.readFileSync(path.join(root, "Generator.js"), "utf8")]) {
    assert.doesNotMatch(text, /:read\(\s*(\\?["'][*]?[laLn]\\?["'])?\s*\)/, "an unsized read")
  }
})
