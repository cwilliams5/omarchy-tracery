#!/usr/bin/env node
// Mutation check: plants each entry of tests/mutations.json, one at a time,
// on a scratch copy of the repo, and expects the test suite to fail. A
// mutant the suite survives is behaviour no test really covers.
// (Transom's tests/mutate.js, for Tracery's suites.)
//
//   node tests/mutate.js            node tests and the offscreen service,
//                                   panel and widget tests
//   node tests/mutate.js --all      also the nested Hyprland test (it runs its
//                                   own nested Hyprland per mutant)
//   node tests/mutate.js <name>...  only these mutants
//   --full                          every suite for every mutant (slower)
//   --confirm                       a kill counts only if the suite that made
//                                   it fails again (a flake isn't a kill)
// A mutant that no longer parses is reported as broken, never as killed.
//
// It copies only files git knows about (`git add` new tests first), runs the
// unmutated suite first and stops if that fails (a red baseline would count
// every mutant as killed), and names the checks that killed each mutant. The
// working copy is never touched.
"use strict"
const fs = require("fs")
const os = require("os")
const path = require("path")
const { execFileSync, spawnSync } = require("child_process")

const repo = path.resolve(__dirname, "..")
const args = process.argv.slice(2)
const all = args.includes("--all")
// --full: run every suite for every mutant (to count every check that kills it).
const full = args.includes("--full")
// --confirm: a kill counts only if the suite that killed the mutant fails
// again on a second run (a flake on a busy machine isn't a kill).
const confirm = args.includes("--confirm")
const only = args.filter((arg) => !arg.startsWith("--"))
const mutants = JSON.parse(fs.readFileSync(path.join(__dirname, "mutations.json"), "utf8"))
  .filter((mutant) => only.length === 0 || only.includes(mutant.name))

function copyRepo() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "tracery-mutant-"))
  const files = execFileSync("git", ["ls-files", "-z"], { cwd: repo, encoding: "utf8" }).split("\0").filter(Boolean)
  for (const file of files) {
    const from = path.join(repo, file)
    if (!fs.existsSync(from)) continue
    fs.mkdirSync(path.join(dir, path.dirname(file)), { recursive: true })
    fs.copyFileSync(from, path.join(dir, file))
    fs.chmodSync(path.join(dir, file), fs.statSync(from).mode)
  }
  return dir
}

// Runs the suite in dir (or only its command `at`): { passed, failures:
// [names of failed checks], failedAt: the command that failed first }.
function runSuite(dir, at, mutantFile) {
  let commands = [
    ["node", ["--test", "--test-reporter=tap", "tests/"]],
    ["bash", ["tests/read.test.sh"]],
    ["bash", ["tests/queues.test.sh"]],
    ["bash", ["tests/service.test.sh"]],
    ["bash", ["tests/panel.test.sh"]],
    ["bash", ["tests/widget.test.sh"]]
  ]
  if (all) commands.push(["bash", ["tests/nested.test.sh"]])
  // The suite that drives the mutated file goes first (the panel's and the
  // widget's would otherwise wait for the service suite, a quarter hour).
  const first = !mutantFile ? -1 : /Panel\.qml$/.test(mutantFile) ? 4 : /BarWidget\.qml$/.test(mutantFile) ? 5 : /^bin\//.test(mutantFile) ? 1
    : /(TraceryRead|TraceryWrite|Runner)\.qml$/.test(mutantFile) ? 2 : -1
  if (first > 0) commands = [commands[first]].concat(commands.filter((c, i) => i !== first))
  if (at !== undefined) commands = [commands[at]]
  const failures = []
  let failedAt
  for (let i = 0; i < commands.length; i++) {
    const [command, commandArgs] = commands[i]
    const before = failures.length
    const run = spawnSync(command, commandArgs, {
      cwd: dir, encoding: "utf8", timeout: 1500000,  // the service suite alone takes about 12 minutes
      // A suite stops at its first failed check (one kills the mutant),
      // unless --full counts them all.
      env: Object.assign({}, process.env, { TRACERY_NESTED: process.env.TRACERY_NESTED || "tracery-nested-mutant" }, full ? {} : { TRACERY_FAIL_FAST: "1" })
    })
    const out = (run.stdout || "") + (run.stderr || "")
    for (const line of out.split("\n")) {
      const match = line.match(/^\s*not ok(?: \d+)? - (.*)/)
      if (match) failures.push(match[1].trim())
    }
    if (run.status !== 0 && failures.length === 0) failures.push(commandArgs.join(" ") + " exited " + run.status + (run.error ? " (" + run.error.message + ")" : ""))
    if (failures.length > before && failedAt === undefined) failedAt = at !== undefined ? at : i
    // One failing suite kills the mutant: the slower suites after it aren't
    // needed (the baseline still runs them all).
    if (failures.length > 0 && !full) break
  }
  return { passed: failures.length === 0, failures, failedAt }
}

const baselineDir = copyRepo()
const baseline = runSuite(baselineDir)
fs.rmSync(baselineDir, { recursive: true, force: true })
if (!baseline.passed) {
  console.log("The unmutated suite fails, so no mutant can be judged:\n  " + baseline.failures.join("\n  "))
  process.exit(2)
}

let survivors = 0
for (const mutant of mutants) {
  if (mutant.nested && !all) {
    console.log("skipped  " + mutant.name + " (needs --all: only the nested test can catch it)")
    continue
  }
  const dir = copyRepo()
  try {
    const file = path.join(dir, mutant.file)
    const text = fs.readFileSync(file, "utf8")
    const count = text.split(mutant.find).length - 1
    if (count !== 1) {
      console.log("STALE    " + mutant.name + ": the text to change occurs " + count + " times in " + mutant.file)
      survivors++
      continue
    }
    fs.writeFileSync(file, text.replace(mutant.find, mutant.replace))
    // A mutant that no longer parses fails everything for the wrong reason:
    // reported as broken, never as killed.
    const parse = mutant.file.endsWith(".qml") ? spawnSync("/usr/lib/qt6/bin/qmlformat", [file], { encoding: "utf8" })
      : mutant.file.endsWith(".js") ? spawnSync("node", ["--check", file], { encoding: "utf8" }) : { status: 0 }
    if (parse.status !== 0) {
      console.log("BROKEN   " + mutant.name + ": the mutated " + mutant.file + " doesn't parse")
      survivors++
      continue
    }
    const result = runSuite(dir, undefined, mutant.file)
    if (!result.passed && confirm && !runSuite(dir, result.failedAt, mutant.file).failures.length) {
      survivors++
      console.log("FLAKY    " + mutant.name + ": killed once by " + result.failures[0] + ", not on the second run")
    } else if (result.passed) {
      survivors++
      console.log("SURVIVED " + mutant.name + " (" + mutant.why + ")")
    } else {
      console.log("killed   " + mutant.name + "  <- " + result.failures[0] + (result.failures.length > 1 ? " (+" + (result.failures.length - 1) + ")" : ""))
    }
  } finally {
    fs.rmSync(dir, { recursive: true, force: true })
  }
}
const judged = mutants.filter((m) => all || !m.nested).length
console.log("\n" + (judged - survivors) + " of " + judged + " killed")
process.exit(survivors ? 1 : 0)
