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
const { spawn, spawnSync, execFileSync } = require("node:child_process")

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
    const mark = "TRACERY_RIG_STANDIN=" + kids.length
    // (Large variables after HOME, past the pipe's 64 KiB (each under the
    // 128 KiB a variable may have): reading the environment takes more than
    // one write, so a check that stops reading at the first match can't
    // pass by luck. Under pipefail, `tr < environ | grep -q` failed for a
    // process that matched once grep had quit and tr's next write hit the
    // closed pipe, and rig.sh skipped it: a flake under load, now on every
    // run.)
    const child = spawn(cmd, ["60"], { env: Object.assign({}, process.env, env, { TRACERY_RIG_STANDIN: String(kids.length), TRACERY_RIG_PAD1: "x".repeat(60000), TRACERY_RIG_PAD2: "x".repeat(60000), TRACERY_RIG_PAD3: "x".repeat(60000) }), stdio: "ignore" })
    child.want = path.basename(cmd)
    child.mark = mark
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
  // Wait until each stand-in has exec'd and its environment is in place:
  // its name is its program's (before the exec it's the forking thread's,
  // "node-MainThread" here, not "node") and its environment holds its own
  // mark. The name alone isn't enough: the kernel sets it before the new
  // environment's bounds, so a stand-in caught in between (under load) has
  // the right name and an empty environment, and rig.sh missed it.
  const deadline = Date.now() + 20000
  const execd = (c) => {
    try {
      return fs.readFileSync("/proc/" + c.pid + "/comm", "utf8").trim() === c.want
        && fs.readFileSync("/proc/" + c.pid + "/environ", "utf8").split("\0").includes(c.mark)
    } catch (e) { return false }
  }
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

test("the rig's pkill and killall end only processes with its scratch HOME (Omarchy's shell kills by pattern)", async (t) => {
  // Omarchy's clipboard plugin starts with `pkill -f "wl-paste .*--watch
  // .*/shell/plugins/clipboard/capture\.sh"`, and its lock path runs
  // `pkill -x ttfx`: both would match the real desktop's processes. The
  // same shapes here, but with a pattern and a name only this test's
  // stand-ins have, so even a broken stand-in (a mutant without its HOME
  // check) can never reach a real process.
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "tracery-rig-"))
  const home = path.join(root, "home")
  fs.mkdirSync(path.join(home, "bin"), { recursive: true })
  for (const name of ["pkill", "killall"]) {
    fs.copyFileSync(path.join(__dirname, "..", "media", "make", "pkill.sh"), path.join(home, "bin", name))
    fs.chmodSync(path.join(home, "bin", name), 0o755)
  }
  const ttfx = path.join(root, "trc-rig-ttfx")
  fs.copyFileSync(execFileSync("sh", ["-c", "command -v sleep"], { encoding: "utf8" }).trim(), ttfx)
  fs.chmodSync(ttfx, 0o755)
  const kids = []
  function run(cmd, args, env, want) {
    const child = spawn(cmd, args, { env: Object.assign({}, process.env, env), stdio: "ignore" })
    child.want = want
    child.gone = new Promise((resolve) => child.on("exit", () => resolve(true)))
    kids.push(child)
    return child
  }
  t.after(() => {
    for (const child of kids) child.kill("SIGKILL")
    fs.rmSync(root, { recursive: true, force: true })
  })
  const unique = "tracery-rig-test-" + process.pid
  const watcher = ["-c", "import time; time.sleep(60)", "wl-paste", "--type", "text", "--watch", "/" + unique + "/shell/plugins/clipboard/capture.sh"]
  const rigWatcher = run("python3", watcher, { HOME: home }, "python3")
  const realWatcher = run("python3", watcher, {}, "python3")
  const rigTtfx = run(ttfx, ["60"], { HOME: home }, "trc-rig-ttfx")
  const realTtfx = run(ttfx, ["60"], {}, "trc-rig-ttfx")
  const deadline = Date.now() + 10000
  const execd = (c) => { try { return fs.readFileSync("/proc/" + c.pid + "/comm", "utf8").trim() === c.want } catch (e) { return false } }
  while (Date.now() < deadline && !kids.every(execd)) execFileSync("sleep", ["0.05"])
  assert.ok(kids.every(execd), "every stand-in started")

  const pk = spawnSync(path.join(home, "bin", "pkill"), ["-f", "wl-paste .*--watch /" + unique + "/shell/plugins/clipboard/capture\\.sh"], { encoding: "utf8" })
  assert.strictEqual(pk.status, 0, "pkill says it signalled something")
  const ka = spawnSync(path.join(home, "bin", "killall"), ["trc-rig-ttfx"], { encoding: "utf8" })
  assert.strictEqual(ka.status, 0, "killall says it signalled something")
  const timeout = (ms) => new Promise((resolve) => setTimeout(() => resolve(false), ms))
  assert.strictEqual(await Promise.race([rigWatcher.gone, timeout(3000)]), true, "the rig's watcher is ended")
  assert.strictEqual(await Promise.race([rigTtfx.gone, timeout(3000)]), true, "the rig's ttfx is ended")
  assert.ok(execd(realWatcher), "a watcher with another HOME (the real desktop's) is left alone")
  assert.ok(execd(realTtfx), "a ttfx with another HOME is left alone")
  const log = fs.readFileSync(path.join(home, "pkill.log"), "utf8")
  assert.match(log, new RegExp("skipped \\(not the rig's\\) \\[[^\\]]*\\b" + realWatcher.pid + "\\b"), "the skip is logged")
  // Nothing of the rig's to end: exits 1, as pkill does.
  assert.strictEqual(spawnSync(path.join(home, "bin", "pkill"), ["-x", "trc-no-such-pr"]).status, 1)
})
