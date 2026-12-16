// Tests for the startup line's file (Generator.lookFile): what Hyprland runs
// from looknfeel.lua while it loads its config. Run in Lua 5.5 against the
// stand-in hl (tests/lua/hl_stub.lua), as a config file is: with dofile, so
// an error would surface (and in Hyprland stop the rest of looknfeel.lua).
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")
const G = require(path.join(__dirname, "..", "src", "Generator.js"))
const S = require(path.join(__dirname, "..", "src", "Settings.js"))
const { LUA, OMARCHY_LOOK, scratch, writeChunk, home, run, chunk } = require("./lib.js")

const LOOK = S.read('{"motion": {"moves": "spring", "workspaces": "slide"}, "tiled": {"glow": {"enabled": true}}}').settings
const META = { version: "0.1.0" }

let n = 0
// A stand-in for the shell that writes the marker: a process named "qs"
// (sleep, by another name), as the line checks /proc/<pid>/comm.
const { spawn, spawnSync, execFileSync } = require("node:child_process")
const qsLink = path.join(scratch, "qs")
fs.symlinkSync("/usr/bin/sleep", qsLink)
const shell = spawn(qsLink, ["600"], { stdio: "ignore" })
shell.unref()
process.on("exit", () => { try { shell.kill() } catch (e) {} })

// A runtime folder: Tracery's marker naming that live shell, a marker
// naming some other pid, or none.
function runtime(running, pid) {
  // Private, as a real one is (the line checks: folders 0700).
  const dir = path.join(scratch, "run" + (n++))
  fs.mkdirSync(path.join(dir, "tracery"), { recursive: true, mode: 0o700 })
  fs.chmodSync(dir, 0o700)
  fs.chmodSync(path.join(dir, "tracery"), 0o700)
  // The token as the service writes it (milliseconds, a dash, a random
  // number): its digits must never be taken for the pid.
  if (running) fs.writeFileSync(path.join(dir, "tracery/running"), "1795762669320-715677086 " + (pid === undefined ? shell.pid : pid) + "\n")
  return dir
}
function lookFile(settings) {
  const file = path.join(scratch, "look" + (n++) + ".lua")
  fs.writeFileSync(file, G.lookFile(settings, META))
  return file
}

test("without Tracery running (no marker), the line's file does nothing", () => {
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(LOOK)], { HOME: home(), XDG_RUNTIME_DIR: runtime(false) })
  assert.strictEqual(r.tracery, undefined)
  assert.strictEqual(r.tree.windowsMove.from, "windows", "Omarchy's own")
  assert.strictEqual(r.config["decoration.glow.enabled"], undefined)
})

test("a marker a crashed shell left (its process gone, or not a shell) makes the line do nothing (R2-F2)", () => {
  for (const pid of [99999999, process.pid, "x"]) {
    const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(LOOK)], { HOME: home(), XDG_RUNTIME_DIR: runtime(true, pid) })
    assert.strictEqual(r.tracery, undefined, String(pid))
  }
})

test("with Tracery running, it applies the look, as the line, and says which look", () => {
  const rt = runtime(true)
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(LOOK)], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.deepStrictEqual(r.errors, [])
  assert.strictEqual(r.tracery.loaded_by, "line")
  assert.deepStrictEqual(r.tracery.keys, ["anim:windowsMove", "anim:workspaces", "opt:decoration.glow", "anim:glowangle"])
  // The load's record: who, which look, how many things, the count of
  // reload events (none yet: Hyprland's event comes after the load), its
  // time, ok; then the status.
  const record = fs.readFileSync(path.join(rt, "tracery/state"), "utf8")
  assert.match(record, /^line \S+ 4 0 \d+ ok\napplied 4\n$/, record)
  const f = record.split("\n")[0].split(" ")
  assert.strictEqual(f[1], G.lookSig(LOOK, META))
  assert.ok(Math.abs(Number(f[4]) - Date.now() / 1000) < 5, "the time of the load")
})

test("the service's eval after the line's load changes nothing and needs no reload (same keys)", () => {
  const rt = runtime(true)
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(LOOK), "eval:" + writeChunk(chunk(LOOK))], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.deepStrictEqual(r.replies, ["ok"])
})

test("a failing step at load never raises (it would stop the rest of looknfeel.lua): said in the status", () => {
  const rt = runtime(true)
  const broken = writeChunk("hl.config = nil")
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + broken, "dofile:" + lookFile(LOOK)], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.strictEqual(r.tracery.loaded_by, "line")
  assert.match(fs.readFileSync(path.join(rt, "tracery/state"), "utf8"), /^line \S+ 4 \d+ \d+ error\napplied 4, failed: opt:decoration\.glow: /)
})

test("a Lua error in the chunk itself at load never raises either", () => {
  const rt = runtime(true)
  const broken = writeChunk("hl.curve = nil")
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + broken, "dofile:" + lookFile(LOOK)], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.match(fs.readFileSync(path.join(rt, "tracery/state"), "utf8"), /^line - 0 \d+ \d+ error\nerror: /)
  assert.ok(Array.isArray(r.replies), "the run went on")
})

test("Omarchy's toggles still win at load (the toggles load after looknfeel, and the chunk checks them too)", () => {
  const rt = runtime(true)
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(LOOK)], { HOME: home(["no-animations"]), XDG_RUNTIME_DIR: rt })
  assert.deepStrictEqual(r.tracery.keys, [])
})

test("the fingerprint is the same for the line and the service, and changes with the look", () => {
  const a = G.lookSig(LOOK, META)
  assert.strictEqual(a, G.lookSig(JSON.parse(JSON.stringify(LOOK)), META))
  assert.ok(G.chunk(LOOK, META).includes('local look = "' + a + '"'))
  assert.ok(G.lookFile(LOOK, META).includes('local look = "' + a + '"'))
  const other = JSON.parse(JSON.stringify(LOOK)); other.motion.duration = 0.4
  assert.notStrictEqual(G.lookSig(other, META), a)
  assert.notStrictEqual(G.lookSig(LOOK, { version: "0.2.0" }), a)
})

test("the file's only comments are its fixed header (no settings text in a comment, rule 1)", () => {
  const settings = JSON.parse(JSON.stringify(LOOK))
  settings.apps = [{ class: "x\n-- os.exit(1)", open: "fade", animate: true, dim: false }]
  const text = G.lookFile(settings, META)
  const comments = text.split("\n").filter((l) => /^\s*--/.test(l))
  assert.strictEqual(comments.length, 3)
  assert.ok(!text.includes("os.exit(1)\n"))
})

// --- the line in looknfeel.lua (StartupLine.js) --------------------------------------------------
const L = require(path.join(__dirname, "..", "src", "StartupLine.js"))

test("the line: added at the end, taken out byte for byte, never touched once changed", () => {
  const omarchy = fs.readFileSync("/usr/share/omarchy/config/hypr/looknfeel.lua", "utf8")
  for (const text of [omarchy, "", "-- mine", "hl.config({})\n"]) {
    const added = L.add(text)
    assert.deepStrictEqual([added.ok, added.changed], [true, true])
    assert.ok(added.text.startsWith(text) && added.text.endsWith(L.BLOCK))
    assert.strictEqual(L.state(added.text), "ours")
    assert.deepStrictEqual(L.add(added.text).changed, false, "idempotent")
    assert.strictEqual(L.remove(added.text).text, text, "byte for byte")
  }
  const changed = L.add("x\n").text.replace("dofile(f)", "dofile(f); print(1)")
  assert.strictEqual(L.state(changed), "theirs")
  assert.strictEqual(L.add(changed).ok, false)
  assert.strictEqual(L.remove(changed).ok, false)
  assert.deepStrictEqual(L.remove("no line here\n"), { ok: true, changed: false, text: "no line here\n" })
})

test("the line loads the look file from this Hyprland's runtime folder, and only there (R11)", () => {
  // Where the service writes it: $XDG_RUNTIME_DIR/tracery/<signature>
  // (private, checked); never ~/.local/state, which the line no longer reads.
  const SIG = "b2a6a1d4c9e3f0e1a2b3c4d5e6f7a8b9c0d1e2f3_1796266003_123456789"
  const rt = runtime(false)
  fs.mkdirSync(path.join(rt, "tracery", SIG), { recursive: true, mode: 0o700 })
  fs.writeFileSync(path.join(rt, "tracery", SIG, "running"), "1795762669320-715677086 " + shell.pid + "\n")
  fs.writeFileSync(path.join(rt, "tracery", SIG, "look.lua"), G.lookFile(LOOK, META))
  const config = writeChunk(L.BLOCK)
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + config], { HOME: home(), XDG_RUNTIME_DIR: rt, HYPRLAND_INSTANCE_SIGNATURE: SIG })
  assert.strictEqual(r.tracery.loaded_by, "line")
  // A look file in the old place, ~/.local/state/tracery, is never read.
  const dir = home()
  fs.mkdirSync(path.join(dir, ".local/state/tracery"), { recursive: true })
  fs.writeFileSync(path.join(dir, ".local/state/tracery/look.lua"), G.lookFile(LOOK, META))
  const old = run(["dofile:" + OMARCHY_LOOK, "dofile:" + config], { HOME: dir, XDG_RUNTIME_DIR: runtime(true), XDG_STATE_HOME: "" })
  assert.strictEqual(old.tracery, undefined, "a state-folder look file: nothing")
  // Another Hyprland's look file (another signature) is never read either.
  const other = run(["dofile:" + OMARCHY_LOOK, "dofile:" + config], { HOME: home(), XDG_RUNTIME_DIR: rt, HYPRLAND_INSTANCE_SIGNATURE: SIG.replace(/^b/, "c") })
  assert.strictEqual(other.tracery, undefined, "another instance: nothing, and no error")
  // No runtime folder at all: nothing, and no error.
  const none = run(["dofile:" + OMARCHY_LOOK, "dofile:" + config], { HOME: home(), XDG_RUNTIME_DIR: null, HYPRLAND_INSTANCE_SIGNATURE: SIG })
  assert.strictEqual(none.tracery, undefined, "no XDG_RUNTIME_DIR: nothing")
})

test("the line loads nothing unless the whole chain is private: folders 0700, a regular file only the user can write, no links (marketplace review)", () => {
  const config = writeChunk(L.BLOCK)
  const loads = (rt) => run(["dofile:" + OMARCHY_LOOK, "dofile:" + config], { HOME: home(), XDG_RUNTIME_DIR: rt }).tracery !== undefined
  const ready = () => {
    const rt = runtime(true)
    fs.writeFileSync(path.join(rt, "tracery/look.lua"), G.lookFile(LOOK, META), { mode: 0o644 })
    return rt
  }
  assert.strictEqual(loads(ready()), true, "the private chain loads")
  let rt = ready(); fs.chmodSync(rt, 0o755)
  assert.strictEqual(loads(rt), false, "XDG_RUNTIME_DIR not 0700")
  rt = ready(); fs.chmodSync(path.join(rt, "tracery"), 0o750)
  assert.strictEqual(loads(rt), false, "the tracery folder not 0700")
  rt = ready(); fs.chmodSync(path.join(rt, "tracery/look.lua"), 0o664)
  assert.strictEqual(loads(rt), false, "look.lua writable by the group")
  rt = ready(); fs.chmodSync(path.join(rt, "tracery/look.lua"), 0o646)
  assert.strictEqual(loads(rt), false, "look.lua writable by others")
  // A link anywhere: the tracery folder, or look.lua itself.
  rt = ready()
  fs.renameSync(path.join(rt, "tracery"), path.join(rt, "real"))
  fs.symlinkSync(path.join(rt, "real"), path.join(rt, "tracery"))
  assert.strictEqual(loads(rt), false, "a linked tracery folder")
  rt = ready()
  fs.renameSync(path.join(rt, "tracery/look.lua"), path.join(rt, "other.lua"))
  fs.symlinkSync(path.join(rt, "other.lua"), path.join(rt, "tracery/look.lua"))
  assert.strictEqual(loads(rt), false, "a linked look.lua")
})

test("an XDG_RUNTIME_DIR with odd characters loads nothing and runs nothing", () => {
  const dir = fs.mkdtempSync(path.join(scratch, "odd-"))
  const odd = path.join(dir, "x'; touch " + path.join(dir, "pwned") + "; echo '")
  fs.mkdirSync(path.join(odd, "tracery"), { recursive: true, mode: 0o700 })
  fs.writeFileSync(path.join(odd, "tracery/running"), "1795762669320-715677086 " + shell.pid + "\n")
  fs.writeFileSync(path.join(odd, "tracery/look.lua"), G.lookFile(LOOK, META))
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + writeChunk(L.BLOCK)], { HOME: home(), XDG_RUNTIME_DIR: odd })
  assert.strictEqual(r.tracery, undefined, "nothing loaded")
  assert.strictEqual(fs.existsSync(path.join(dir, "pwned")), false, "and no command ran")
})

// The runner with a deadline (lib.run has none, and a line that blocks
// would hang the suite): { timedOut, status, result, stderr }.
function runFor(args, env) {
  const r = spawnSync(LUA, [path.join(__dirname, "lua/run.lua")].concat(args), {
    encoding: "utf8",
    timeout: 15000,
    env: Object.fromEntries(Object.entries(Object.assign({}, process.env, { XDG_STATE_HOME: "", HYPRLAND_INSTANCE_SIGNATURE: null }, env)).filter((e) => e[1] !== null))
  })
  const timedOut = Boolean(r.error && r.error.code === "ETIMEDOUT")
  return { timedOut, status: r.status, result: !timedOut && r.status === 0 ? JSON.parse(r.stdout) : null, stderr: r.stderr }
}

test("a FIFO at look.lua, or a link to one, loads nothing and never blocks the config load, in a private folder or an open one (round 3)", () => {
  // Nothing is opened before the checks: an open of a FIFO with no writer
  // waits forever, and Hyprland's config load with it.
  const config = writeChunk(L.BLOCK + "\nafter_the_line = true\n")
  const fifo = (file) => execFileSync("mkfifo", ["-m", "600", file])
  const cases = []
  let rt = runtime(true); fifo(path.join(rt, "tracery/look.lua")); cases.push(["a FIFO in the private folder", rt])
  rt = runtime(true); fs.chmodSync(path.join(rt, "tracery"), 0o777); fifo(path.join(rt, "tracery/look.lua")); cases.push(["a FIFO in a folder anyone can write to", rt])
  rt = runtime(true); fifo(path.join(rt, "pipe")); fs.symlinkSync(path.join(rt, "pipe"), path.join(rt, "tracery/look.lua")); cases.push(["a link to a FIFO", rt])
  for (const [what, dir] of cases) {
    const r = runFor(["dofile:" + OMARCHY_LOOK, "dofile:" + config], { HOME: home(), XDG_RUNTIME_DIR: dir })
    assert.strictEqual(r.timedOut, false, what + ": the load blocked")
    assert.strictEqual(r.status, 0, what + ": " + r.stderr)
    assert.strictEqual(r.result.tracery, undefined, what + ": nothing loaded")
    assert.ok(r.result.tree, what + ": the run went on")
  }
})

test("a stat that hangs is stopped by its deadline, and the line then loads nothing (round 3)", () => {
  // A stat that never answers (a hung mount, say): `timeout 2` ends it,
  // the line sees no answer, loads nothing, and the config load goes on.
  const bin = fs.mkdtempSync(path.join(scratch, "bin-"))
  fs.writeFileSync(path.join(bin, "stat"), "#!/bin/sh\nexec sleep 30\n", { mode: 0o755 })
  const rt = runtime(true)
  fs.writeFileSync(path.join(rt, "tracery/look.lua"), G.lookFile(LOOK, META), { mode: 0o644 })
  const started = Date.now()
  const r = runFor(["dofile:" + OMARCHY_LOOK, "dofile:" + writeChunk(L.BLOCK + "\nafter_the_line = true\n")], { HOME: home(), XDG_RUNTIME_DIR: rt, PATH: bin + ":" + process.env.PATH })
  assert.strictEqual(r.timedOut, false, "the load waited on stat")
  assert.strictEqual(r.status, 0, r.stderr)
  assert.strictEqual(r.result.tracery, undefined, "no answer from stat: nothing loaded")
  assert.ok(Date.now() - started < 12000, "ended by the 2 s deadline")
})

// stat's file types are translated (`%F` prints "Verzeichnis" under
// LANGUAGE=de); the line reads the raw mode instead. GNU gettext honours
// LANGUAGE on top of any working locale, so en_US.UTF-8 with LANGUAGE=de
// shows it on a machine that has coreutils' German messages.
const GERMAN = { LANGUAGE: "de", LANG: "en_US.UTF-8", LC_ALL: null, LC_MESSAGES: null }
const germanType = spawnSync("stat", ["-c", "%F", "/"], { encoding: "utf8", env: Object.fromEntries(Object.entries(Object.assign({}, process.env, GERMAN)).filter((e) => e[1] !== null)) }).stdout.trim()
test("on a system in another language the line still loads (round 3: stat -c %F is translated)", { skip: germanType === "directory" ? "stat prints English here even with LANGUAGE=de (no coreutils translation)" : false }, () => {
  const rt = runtime(true)
  fs.writeFileSync(path.join(rt, "tracery/look.lua"), G.lookFile(LOOK, META), { mode: 0o644 })
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + writeChunk(L.BLOCK)], Object.assign({ HOME: home(), XDG_RUNTIME_DIR: rt }, GERMAN))
  assert.strictEqual(r.tracery && r.tracery.loaded_by, "line")
})

test("a setgid folder in the chain still loads: only the permission bits count, as in the service's check (round 3)", () => {
  const rt = runtime(true)
  fs.writeFileSync(path.join(rt, "tracery/look.lua"), G.lookFile(LOOK, META), { mode: 0o644 })
  fs.chmodSync(path.join(rt, "tracery"), 0o2700)
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + writeChunk(L.BLOCK)], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.strictEqual(r.tracery && r.tracery.loaded_by, "line")
})

test("the stat command is fixed text, under a deadline: the paths reach it only as variables the shell expands (round 3)", () => {
  const call = L.BLOCK.match(/io\.popen\((.*?)\); if not p then/)[1]
  // Take out the two string literals: what's left must be the choice
  // between them, with no text joined in.
  assert.strictEqual(call.replace(/"(?:[^"\\]|\\.)*"/g, "S"), "g and S or S")
  assert.strictEqual(call.split("timeout 2 stat -c '%f %u' -- ").length - 1, 2, "both under timeout, raw mode")
})

test("the line never stops hyprland.lua, even if look.lua doesn't compile (R2-F4)", () => {
  const rt = runtime(true)
  fs.writeFileSync(path.join(rt, "tracery/look.lua"), "this isn't Lua (\n")
  const config = writeChunk(L.BLOCK + "\nafter_the_line = true\n")
  const r = run(["dofile:" + OMARCHY_LOOK, "dofile:" + config], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.ok(r.tree, "the run went on past the line")
})

test("a looknfeel.lua that ends in return is refused, and left alone (R2-F5)", () => {
  for (const text of ["local M = {}\nreturn M\n", "return {}\n-- a comment\n\n"]) {
    const r = L.add(text)
    assert.strictEqual(r.ok, false, JSON.stringify(text))
    assert.match(r.why, /return/)
  }
  assert.strictEqual(L.add("x = { returns = 1 }\n").ok, true, "a word starting with return isn't one")
})

test("with the line, Omarchy's floating setup can't keep Tracery's shadow style: it's styled again once the config has loaded (R3-M1)", () => {
  const styled = S.read('{"floating": {"shadow": {"enabled": true, "range": 33, "power": 2, "colors": ["red"], "opacity": 0.5}}}').settings
  // The line loads the look, then Omarchy's set_up_floating (it runs later
  // in the same config load) sets its own shadow, then Hyprland fires
  // config.reloaded.
  const omarchyFloating = "{ decoration = { shadow = { enabled = true, range = 16, render_power = 3, color = \"rgba(00000035)\" } } }"
  const before = run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(styled), "config:" + omarchyFloating], { HOME: home(), XDG_RUNTIME_DIR: runtime(true) })
  assert.strictEqual(before.config["decoration.shadow.range"], 16, "Omarchy's setup ran after the line")
  const after = run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(styled), "config:" + omarchyFloating, "event:config.reloaded"], { HOME: home(), XDG_RUNTIME_DIR: runtime(true) })
  assert.strictEqual(after.config["decoration.shadow.range"], 33)
  assert.strictEqual(after.config["decoration.shadow.render_power"], 2)
  assert.strictEqual(after.config["decoration.shadow.enabled"], true, "Omarchy's switch stays on: Tracery never sets it (rule 5)")
  assert.deepStrictEqual(after.errors, [])
  // Without a shadow style there's nothing to do after the load.
  const plain = run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(LOOK), "config:" + omarchyFloating, "event:config.reloaded"], { HOME: home(), XDG_RUNTIME_DIR: runtime(true) })
  assert.strictEqual(plain.config["decoration.shadow.range"], 16)
})

test("a line load that stops short writes no record: an earlier load's stays as it was", () => {
  const rt = runtime(true)
  const earlier = "line 00000000-0 3 4 1700000000 ok\napplied 3\n"
  fs.writeFileSync(path.join(rt, "tracery/state"), earlier)
  // Tracery isn't running for this load (its marker gone): nothing loads,
  // and the record is an earlier load's, its count unchanged (the service
  // knows by the count).
  fs.rmSync(path.join(rt, "tracery/running"))
  run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(LOOK)], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.strictEqual(fs.readFileSync(path.join(rt, "tracery/state"), "utf8"), earlier)
})

test("the line never stops hyprland.lua, even with no HOME, no XDG_STATE_HOME or no XDG_RUNTIME_DIR", () => {
  const config = writeChunk(L.BLOCK + "\nafter_the_line = true\n")
  const r = run(["dofile:" + config], { HOME: null, XDG_STATE_HOME: null, XDG_RUNTIME_DIR: runtime(true) })
  assert.ok(r.tree, "the run went on past the line")
  const n = run(["dofile:" + config], { HOME: null, XDG_STATE_HOME: null, XDG_RUNTIME_DIR: null })
  assert.ok(n.tree, "...with no runtime folder too")
})

test("a looknfeel.lua with a multi-line top-level return is refused too (R4-M1)", () => {
  for (const text of ["local M = {}\nreturn {\n  a = 1,\n}\n", "return {\n  x = 1\n}\n-- end\n", "x = 1\nreturn M\n\n"]) {
    const r = L.add(text)
    assert.strictEqual(r.ok, false, JSON.stringify(text))
  }
  // A block comment after the return hides it from the scan back from the
  // end; the unindented return still refuses.
  assert.strictEqual(L.add("local M = {}\nreturn M\n--[[\n  a note\n]]\n").ok, false)
  // A return inside a function (indented) is no top-level return.
  assert.strictEqual(L.add("local function f()\n  return 1\nend\nhl.config({})\n").ok, true)
  // A return alone on its line, its value on the lines below: the scan back
  // from the end stops at the value's opening brace, so only the check for
  // an unindented return sees it.
  assert.strictEqual(L.add("return\n{\n  a = 1,\n}\n").ok, false)
})

test("a return anywhere in the last statement is refused, on one line with others too", () => {
  for (const text of ["local M = {}; return M\n", "local M = {} return M\n", "local M = {}\n--[[\n]] return M\n", "x = 1\nlocal M = {}; return M -- the module\n"]) {
    assert.strictEqual(L.add(text).ok, false, JSON.stringify(text))
  }
})

test("an indented top-level return is refused too (R6-L3), and a file it adds to still compiles", () => {
  for (const text of ["local M = {}\nM.x = 1\n  return {\n    a = M.x,\n  }\n", "local x = 1\n  return x\n", "  return {\n  f = function() return 1 end,\n}\n"]) {
    assert.strictEqual(L.add(text).ok, false, JSON.stringify(text))
  }
  for (const text of ["hl.config({\n  decoration = { rounding = 4 },\n})\n", "local function f()\n  return 1\nend\nhl.config({ general = { gaps_in = f() } })\n", "hl.config({ a = 1 })\n-- } a note\n"]) {
    const r = L.add(text)
    assert.strictEqual(r.ok, true, JSON.stringify(text))
    const file = path.join(fs.mkdtempSync(path.join(scratch, "line-")), "looknfeel.lua")
    fs.writeFileSync(file, r.text)
    assert.strictEqual(spawnSync("luac5.5", ["-p", file]).status, 0, "compiles: " + JSON.stringify(text))
  }
})

test("the line's Lua state counts each reload event it sees; the count carries across loads and evals", () => {
  const rt = runtime(true)
  const look = lookFile(LOOK)
  const count = () => Number(fs.readFileSync(path.join(rt, "tracery/state"), "utf8").split(" ")[3])
  // A load and the config.reloaded event that ends it: one.
  run(["dofile:" + OMARCHY_LOOK, "dofile:" + look, "event:config.reloaded"], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.strictEqual(count(), 1)
  // A reload that loads the config twice (it loaded a Hyprland plugin):
  // a new state, then two events in it, both after its load. The service's
  // eval in that state keeps the count, and the state goes on counting.
  run(["dofile:" + OMARCHY_LOOK, "dofile:" + look, "event:config.reloaded", "event:config.reloaded"], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.strictEqual(count(), 3, "carried into the new load, then two more")
  run(["dofile:" + OMARCHY_LOOK, "dofile:" + look, "eval:" + writeChunk(chunk(LOOK)), "event:config.reloaded"], { HOME: home(), XDG_RUNTIME_DIR: rt })
  const after = fs.readFileSync(path.join(rt, "tracery/state"), "utf8").split(" ")
  assert.strictEqual(after[0], "plugin", "the eval's record")
  assert.strictEqual(count(), 4, "kept by the eval, counted on by the line's state")
  // A state the line never ran in (no marker this time) counts nothing:
  // the record stays as it was.
  fs.rmSync(path.join(rt, "tracery/running"))
  const before = fs.readFileSync(path.join(rt, "tracery/state"), "utf8")
  run(["dofile:" + OMARCHY_LOOK, "dofile:" + look, "event:config.reloaded"], { HOME: home(), XDG_RUNTIME_DIR: rt })
  assert.strictEqual(fs.readFileSync(path.join(rt, "tracery/state"), "utf8"), before)
})

test("each Hyprland keeps its own folder: the line reads only its own marker, and the record goes there (R10-S-M1)", () => {
  // A second Hyprland of the same user (a nested one on the same config,
  // another login) shares XDG_RUNTIME_DIR but not the signature. Real-shaped
  // signatures (<hash>_<seconds>_<random>): the underscores must pass the
  // chunk's check.
  const SIG_A = "b2a6a1d4c9e3f0e1a2b3c4d5e6f7a8b9c0d1e2f3_1796266003_123456789"
  const SIG_B = "0f1e2d3c4b5a69788796a5b4c3d2e1f00f1e2d3c_1796266004_987654321"
  const rt = path.join(scratch, "inst" + (n++))
  fs.mkdirSync(path.join(rt, "tracery/" + SIG_A), { recursive: true })
  fs.writeFileSync(path.join(rt, "tracery/" + SIG_A + "/running"), "1795762669320-715677086 " + shell.pid + "\n")
  const look = lookFile(LOOK)
  const mine = run(["dofile:" + OMARCHY_LOOK, "dofile:" + look], { HOME: home(), XDG_RUNTIME_DIR: rt, HYPRLAND_INSTANCE_SIGNATURE: SIG_A })
  assert.strictEqual(mine.tracery.loaded_by, "line")
  assert.match(fs.readFileSync(path.join(rt, "tracery/" + SIG_A + "/state"), "utf8"), /^line /)
  const other = run(["dofile:" + OMARCHY_LOOK, "dofile:" + look], { HOME: home(), XDG_RUNTIME_DIR: rt, HYPRLAND_INSTANCE_SIGNATURE: SIG_B })
  assert.strictEqual(other.tracery, undefined, "another Hyprland's line does nothing on this one's marker")
  assert.strictEqual(fs.existsSync(path.join(rt, "tracery/" + SIG_B + "/state")) || fs.existsSync(path.join(rt, "tracery/state")), false)
  // The service's eval in that Hyprland writes to the same folder.
  run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(LOOK))], { HOME: home(), XDG_RUNTIME_DIR: rt, HYPRLAND_INSTANCE_SIGNATURE: SIG_A })
  assert.match(fs.readFileSync(path.join(rt, "tracery/" + SIG_A + "/state"), "utf8"), /^plugin /)
  assert.strictEqual(fs.existsSync(path.join(rt, "tracery/" + SIG_A + "/state.tmp")), false)
})

test("outside Hyprland (Omarchy 4.6's keybindings scan, a plain lua) the look file does nothing: no record, the shadow record kept; the eval (always in Hyprland) isn't guarded", () => {
  // The scan runs the whole config after every reload with a stand-in hl
  // whose get_config answers nil: run there, the look file once wrote a
  // record saying glow, dim and shadow weren't in this Hyprland, and the
  // service told the user so (2026-12-14).
  const SIG = "b2a6a1d4c9e3f0e1a2b3c4d5e6f7a8b9c0d1e2f3_1796266003_123456789"
  const rt = path.join(scratch, "scan" + (n++))
  const dir = path.join(rt, "tracery/" + SIG)
  fs.mkdirSync(dir, { recursive: true })
  fs.writeFileSync(path.join(dir, "running"), "1795762669320-715677086 " + shell.pid + "\n")
  fs.writeFileSync(path.join(dir, "state"), "before\n")
  fs.writeFileSync(path.join(dir, "shadow"), "before\n")
  const env = { HOME: home(), XDG_RUNTIME_DIR: rt, HYPRLAND_INSTANCE_SIGNATURE: SIG, TRACERY_TEST_COMM: "lua" }
  const look = run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(LOOK)], env)
  assert.strictEqual(look.tracery, undefined, "no tracery global")
  assert.notStrictEqual(look.tree.windowsMove.curve && look.tree.windowsMove.curve.type, "spring", "nothing applied")
  assert.strictEqual(fs.readFileSync(path.join(dir, "state"), "utf8"), "before\n", "the record untouched")
  assert.strictEqual(fs.readFileSync(path.join(dir, "shadow"), "utf8"), "before\n", "the shadow record kept")
  // Only Hyprland runs it, whatever else runs the config: any other name
  // (another Lua, the menu's own script, a shell) does nothing either.
  for (const other of ["lua5.4", "luajit", "omarchy-menu-ke", "bash", "qs"]) {
    const o = run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(LOOK)], Object.assign({}, env, { TRACERY_TEST_COMM: other }))
    assert.strictEqual(o.tracery, undefined, other + ": no tracery global")
    assert.strictEqual(fs.readFileSync(path.join(dir, "state"), "utf8"), "before\n", other + ": the record untouched")
  }
  // The eval runs only inside Hyprland, so no guard: a Hyprland under
  // another name still takes the look.
  assert.ok(!chunk(LOOK).includes("/proc/self/comm"), "no guard in the eval")
  const evaled = run(["dofile:" + OMARCHY_LOOK, "eval:" + writeChunk(chunk(LOOK))], env)
  assert.strictEqual(evaled.replies[0], "ok")
  assert.strictEqual(evaled.tree.windowsMove.curve.type, "spring")
  // The same files in Hyprland (a binary started as "hyprland" too) do run.
  const real = run(["dofile:" + OMARCHY_LOOK, "dofile:" + lookFile(LOOK)], Object.assign({}, env, { TRACERY_TEST_COMM: "hyprland" }))
  assert.strictEqual(real.tracery.loaded_by, "line")
  assert.match(fs.readFileSync(path.join(dir, "state"), "utf8"), /^line /)
})

test("the record is never rewritten in place: every writer writes a temporary file and renames it (R10-F4)", () => {
  // A read in the middle of an in-place rewrite finds an empty file, and a
  // reload event read that way leaves the count one ahead for good.
  const line = G.lookFile(LOOK, META), evalChunk = chunk(LOOK)
  for (const text of [line, evalChunk]) assert.doesNotMatch(text, /io\.open\(path, "w"\)/)
  assert.strictEqual(evalChunk.split('os.rename(path .. ".tmp", path)').length - 1, 1, "the eval's record")
  assert.strictEqual(line.split('os.rename(path .. ".tmp", path)').length - 1, 3, "the line's record, its event count, its error record")
})

test("two copies of the block are someone's own: line add and remove leave them alone (R8 mutant M)", () => {
  const two = "hl.config({})\n" + L.BLOCK + L.BLOCK
  assert.strictEqual(L.state(two), "theirs")
  assert.strictEqual(L.add(two).ok, false)
  assert.strictEqual(L.remove(two).ok, false)
})

test("the block says it can be deleted by hand once Tracery is gone (R8-L5)", () => {
  assert.match(L.BLOCK.split("\n")[1], /without Tracery it does nothing and can be deleted/)
})

test("an earlier release's block (1.0.0's, 1.0.1's) is recognised: Update puts this version's in its place, Remove takes it out byte for byte (review round 3)", () => {
  assert.strictEqual(L.OLD_BLOCKS.length, 2)
  for (const base of ["", "hl.config({})\n", fs.readFileSync("/usr/share/omarchy/config/hypr/looknfeel.lua", "utf8")]) {
    for (const old of L.OLD_BLOCKS) {
      const text = base + old
      assert.strictEqual(L.state(text), "old")
      const updated = L.add(text)
      assert.deepStrictEqual([updated.ok, updated.changed, updated.updated], [true, true, true])
      assert.strictEqual(updated.text, base + L.BLOCK, "in its place")
      assert.strictEqual(L.state(updated.text), "ours")
      assert.strictEqual(L.remove(text).text, base, "removed byte for byte")
    }
  }
  // Two blocks, an old one beside this version's, or an old one changed by
  // hand: someone's own, left alone.
  const old = L.OLD_BLOCKS[1]
  for (const text of ["x\n" + old + old, "x\n" + old + L.BLOCK, "x\n" + old.replace("dofile(f)", "dofile(f) ")]) {
    assert.strictEqual(L.state(text), "theirs", JSON.stringify(text.slice(0, 40)))
    assert.strictEqual(L.add(text).ok, false)
    assert.strictEqual(L.remove(text).ok, false)
  }
})
