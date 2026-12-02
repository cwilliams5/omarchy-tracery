// Helpers the node tests share: running generated Lua in a real Lua 5.5
// (what Hyprland links) against the stand-in `hl` (tests/lua/hl_stub.lua).
const assert = require("node:assert")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { execFileSync } = require("node:child_process")
const G = require(path.join(__dirname, "..", "src", "Generator.js"))
const S = require(path.join(__dirname, "..", "src", "Settings.js"))

const repo = path.join(__dirname, "..")
const LUA = ["lua5.5", "lua"].find((bin) => {
  try { execFileSync(bin, ["-v"], { stdio: "ignore" }); return true } catch (e) { return false }
})
const OMARCHY_LOOK = "/usr/share/omarchy/default/hypr/looknfeel.lua"
const QCONSOLE = path.join(__dirname, "lua/omarchy_qconsole_anims.lua")
const PLAYGROUND = path.join(repo, "docs/research/playground/motion.lua")
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "tracery-gen-"))
process.on("exit", () => fs.rmSync(scratch, { recursive: true, force: true }))

let counter = 0
function writeChunk(text) {
  const file = path.join(scratch, "chunk" + (counter++) + ".lua")
  fs.writeFileSync(file, text)
  return file
}

// A HOME with the given Omarchy toggles switched on.
function home(toggles) {
  const dir = path.join(scratch, "home" + (counter++))
  fs.mkdirSync(path.join(dir, ".local/state/omarchy/toggles/hypr"), { recursive: true })
  fs.mkdirSync(path.join(dir, ".config/hypr"), { recursive: true })
  for (const name of toggles || []) fs.writeFileSync(path.join(dir, ".local/state/omarchy/toggles/hypr", name + ".lua"), "-- on\n")
  return dir
}

// Never the real runtime folder: the chunk writes its status there (R2-F8).
const RUNTIME = path.join(scratch, "runtime")
fs.mkdirSync(RUNTIME, { recursive: true })

function run(args, env) {
  const out = execFileSync(LUA, [path.join(__dirname, "lua/run.lua")].concat(args), {
    encoding: "utf8",
    // A null in env takes the variable away.
    env: Object.fromEntries(Object.entries(Object.assign({}, process.env, { XDG_STATE_HOME: "", XDG_RUNTIME_DIR: RUNTIME, HYPRLAND_INSTANCE_SIGNATURE: null }, env || {})).filter((e) => e[1] !== null))
  })
  return JSON.parse(out)
}

function settings(motion, glow) {
  const s = S.defaults()
  Object.assign(s.motion, motion || {})
  Object.assign(s.tiled.glow, glow || {})
  return s
}

// A theme palette in a HOME (as omarchy-theme-set leaves it).
function theme(dir, colors) {
  const folder = path.join(dir, ".local/state/omarchy/current/theme")
  fs.mkdirSync(folder, { recursive: true })
  fs.writeFileSync(path.join(folder, "colors.toml"), Object.keys(colors).map((k) => k + ' = "' + colors[k] + '"').join("\n") + "\n")
  return dir
}

function chunk(s, meta) { return G.chunk(s, Object.assign({ version: "0.1.0" }, meta || {})) }

// Tracery's chunk on top of Omarchy's look.
function apply(s, env) {
  return run(["dofile:" + OMARCHY_LOOK, "dofile:" + QCONSOLE, "eval:" + writeChunk(chunk(s))], env)
}

function close(a, b) { return Math.abs(a - b) <= 1e-4 * Math.max(1, Math.abs(a), Math.abs(b)) }

// Deep equality with a tolerance for numbers (the chunk rounds to 6 places).
function same(a, b, where) {
  if (typeof a === "number" && typeof b === "number") {
    assert.ok(close(a, b), where + ": " + a + " vs " + b)
    return
  }
  if (a && b && typeof a === "object" && typeof b === "object") {
    const keys = new Set(Object.keys(a).concat(Object.keys(b)))
    for (const key of keys) same(a[key], b[key], where + "." + key)
    return
  }
  assert.deepStrictEqual(a, b, where)
}


module.exports = { LUA, OMARCHY_LOOK, QCONSOLE, PLAYGROUND, scratch, writeChunk, home, run, settings, theme, chunk, apply, close, same }
