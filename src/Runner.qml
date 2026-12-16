import QtQuick
import Quickshell.Io

// Runs short one-shot commands (a notification, Omarchy's putBarWidget)
// one at a time, each under its own deadline, never detached: while what
// they talk to is stalled, runs don't pile up, they land in the order they
// were asked for, and ones that waited past their moment are dropped rather
// than landing late.
//
// run(argv, options) queues argv (no shell; Quickshell discards its output).
// options:
//   deadline  seconds before `timeout` stops it (default 2; killed a second
//             after that if it ignores the stop)
//   key       replaces a queued run with the same key
//   keep      never dropped
//   done      done(ok, ran): ok once it exited 0 within its deadline; ran
//             false if it was dropped (it never started)
// A run that waited longer than staleMs is dropped when its turn comes; at
// most `cap` wait, the oldest one that may be dropped going first.
// (Transom's Runner.qml.)
Item {
  id: runner
  visible: false

  property string name: ""
  property int cap: 8
  property int staleMs: 3000

  property var queue: []
  property var current: null
  // Exits still owed by runs the backstop gave up on: each belongs to an
  // old run, never to the one running now.
  property int staleExits: 0

  // The queue is settled before any caller's done() runs, so one that
  // throws, or asks for another run, finds it consistent.
  function run(argv, options) {
    var o = options || {}
    var job = { argv: argv, deadline: o.deadline || 2, key: o.key || "", keep: o.keep === true, done: o.done || null, at: Date.now() }
    var gone = []
    var waiting = runner.queue.filter(function(other) {
      if (job.key === "" || other.key !== job.key) return true
      gone.push({ job: other, why: "a newer one replaced it" })
      return false
    })
    waiting.push(job)
    while (waiting.length > runner.cap) {
      var oldest = -1
      for (var i = 0; i < waiting.length && oldest < 0; i++) if (!waiting[i].keep) oldest = i
      if (oldest < 0) break
      gone.push({ job: waiting.splice(oldest, 1)[0], why: "too many waiting" })
    }
    runner.queue = waiting
    runner.dropAll(gone)
    runner.next()
  }

  function next() {
    if (runner.current) return
    var waiting = runner.queue.slice()
    var job = null
    var gone = []
    while (waiting.length > 0 && !job) {
      job = waiting.shift()
      if (!job.keep && Date.now() - job.at > runner.staleMs) {
        gone.push({ job: job, why: "it waited too long" })
        job = null
      }
    }
    runner.queue = waiting
    if (job) runner.start(job)
    runner.dropAll(gone)
  }

  function start(job) {
    runner.current = job
    proc.command = ["timeout", "-k", "1", String(job.deadline)].concat(job.argv)
    proc.running = true
    backstop.interval = (job.deadline + 3) * 1000
    backstop.restart()
  }

  function dropAll(gone) {
    gone.forEach(function(drop) {
      // Never the command: it can hold window addresses and payloads.
      console.warn("tracery: " + runner.name + ": a run was dropped (" + drop.why + ")")
      runner.answer(drop.job, false, false)
    })
  }

  function answer(job, ok, ran) {
    if (!job.done) return
    try {
      job.done(ok, ran)
    } catch (error) {
      console.warn("tracery: " + runner.name + ": a run's caller failed: " + error)
    }
  }

  // A Process that can't start sends no exit: give up on it after its
  // deadline and the kill, and go on.
  Timer {
    id: backstop
    onTriggered: {
      if (proc.running) runner.staleExits++
      proc.running = false
      runner.finish(false)
    }
  }

  Process {
    id: proc
    onExited: function(code, status) {
      if (runner.staleExits > 0) {
        runner.staleExits--
        return
      }
      backstop.stop()
      // The next run starts after this handler, not inside it.
      Qt.callLater(runner.finish, code === 0 && status === 0)
    }
  }

  function finish(ok) {
    var job = runner.current
    if (!job) return
    runner.current = null
    runner.answer(job, ok, true)
    runner.next()
  }
}
