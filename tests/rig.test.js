// Tests for media/make/rig.sh's stop: it must end only the rig's own
// processes. Its first version picked the nested shell by Wayland display,
// and a nested Hyprland always takes wayland-1, the desktop's name too, so
// `rig.sh stop` ended the real desktop's shell (eight times in one shoot).
// Here stand-in processes (sleep, some renamed quickshell) run with the
// scratch HOME or with the real HOME and the desktop's display; `rig.sh pids`
// lists what stop would end, ending nothing.
// Run: node --test tests/
const { test } = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { spawn, execFileSync } = require("node:child_process")

const RIG = path.join(__dirname, "..", "media", "make", "rig.sh")

test("rig.sh pids lists only processes with the rig's scratch HOME, never the desktop's shell", (t) => {
  const state = fs.mkdtempSync(path.join(os.tmpdir(), "tracery-rig-"))
  const home = path.join(state, "home")
  fs.mkdirSync(home)
  // The env file a nested Hyprland leaves: its display is wayland-1, the
  // desktop's name as well.
  fs.writeFileSync(path.join(state, "env"), "export WAYLAND_DISPLAY=wayland-1 NESTED_HOME=" + home + " HOME=" + home + "\n")
  const fakeShell = path.join(state, "quickshell")
  fs.copyFileSync(execFileSync("sh", ["-c", "command -v sleep"], { encoding: "utf8" }).trim(), fakeShell)
  fs.chmodSync(fakeShell, 0o755)
  const kids = []
  function run(cmd, env) {
    const child = spawn(cmd, ["60"], { env: Object.assign({}, process.env, env), stdio: "ignore" })
    child.want = path.basename(cmd)
    kids.push(child)
    return child.pid
  }
  t.after(() => {
    for (const child of kids) child.kill("SIGKILL")
    fs.rmSync(state, { recursive: true, force: true })
  })
  const rigShell = run(fakeShell, { HOME: home, WAYLAND_DISPLAY: "wayland-1" })
  const deskShell = run(fakeShell, { WAYLAND_DISPLAY: "wayland-1" })
  const rigOther = run("sleep", { HOME: home })
  const deskOther = run("sleep", { WAYLAND_DISPLAY: "wayland-1" })
  // Wait until each stand-in has exec'd (its environment is then its own):
  // until its name is its program's (before the exec it's the forking
  // thread's, "node-MainThread" here, not "node").
  const deadline = Date.now() + 10000
  const execd = (c) => { try { return fs.readFileSync("/proc/" + c.pid + "/comm", "utf8").trim() === c.want } catch (e) { return false } }
  while (Date.now() < deadline && !kids.every(execd)) execFileSync("sleep", ["0.05"])
  assert.ok(kids.every(execd), "every stand-in started")

  const out = execFileSync("bash", [RIG, "pids"], {
    encoding: "utf8", env: Object.assign({}, process.env, { RIG_STATE: state })
  })
  const shells = out.split("\n").filter((l) => l.startsWith("shell ")).map((l) => Number(l.slice(6)))
  const any = out.split("\n").filter((l) => l.startsWith("any ")).map((l) => Number(l.slice(4)))
  assert.deepStrictEqual(shells, [rigShell], "only the rig's shell is taken for the nested shell")
  assert.ok(any.includes(rigShell) && any.includes(rigOther), "the rig's leftovers are listed")
  assert.ok(!any.includes(deskShell) && !any.includes(deskOther), "nothing with the real HOME is listed")
  // And never the real desktop's shell, whatever it runs as.
  let desktop = []
  try { desktop = execFileSync("pgrep", ["-x", "quickshell"], { encoding: "utf8" }).split("\n").filter(Boolean).map(Number) } catch (e) {}
  desktop = desktop.filter((pid) => !kids.some((c) => c.pid === pid))
  for (const pid of desktop) {
    assert.ok(!shells.includes(pid) && !any.includes(pid), "the desktop's quickshell " + pid + " is never listed")
  }
})

test("rig.sh pids lists nothing when the rig was never started", () => {
  const state = fs.mkdtempSync(path.join(os.tmpdir(), "tracery-rig-"))
  try {
    const out = execFileSync("bash", [RIG, "pids"], {
      encoding: "utf8", env: Object.assign({}, process.env, { RIG_STATE: state })
    })
    assert.strictEqual(out, "")
  } finally {
    fs.rmSync(state, { recursive: true, force: true })
  }
})
