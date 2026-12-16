import QtQuick
import Quickshell.Io
import "Settings.js" as Settings

// Writes files the only way Tracery writes one: through bin/tracery-write
// (its swap for the user's files, its put for Tracery's own), under a
// deadline that covers the whole run, the text on the helper's stdin, never
// its command line (the look holds app classes).
//
// One run at a time, first in, first out, so a write asked for after
// another lands after it (look.lua emptied before the reload that follows,
// say).
//
//   swap(file, digest, text, nonce, cap, isPrivate, keep, done)
//                                        keep: the folder a clean swap's
//                                        displaced file goes to ("" none)
//   put(folder, name, text, done, key)   key: a put still waiting with the
//                                        same key is replaced by this one
//                                        (a newer look.lua); both answered
//   done(code, out)   the helper's exit code (bin/tracery-write says what
//                     each means), or -1 when the run went past its
//                     deadline or never started (then it isn't known what
//                     was written); out: what it printed (at most 16 KiB)
Item {
  id: writer
  visible: false

  // bin/tracery-write's path, set by the service.
  property string helper: ""
  property int deadline: 5

  property var queue: []
  property var current: null
  property int staleExits: 0

  // The text's size and md5s go in the helper's environment (its owner's
  // alone), never its arguments (every account's): a digest of a text made
  // from a few settings would let someone confirm a guess at them.
  function swap(file, digest, text, nonce, cap, isPrivate, keep, done) {
    writer.add({ args: ["swap", file, nonce, String(cap)].concat(isPrivate ? ["--private"] : [], keep ? ["--keep", keep] : []),
      env: { TRACERY_READ_MD5: digest, TRACERY_BYTES: String(Settings.byteLength(text)), TRACERY_MD5: Qt.md5(text) },
      text: text, key: "", dones: [done] })
  }
  function put(folder, name, text, done, key) {
    writer.add({ args: ["put", folder, name],
      env: { TRACERY_READ_MD5: null, TRACERY_BYTES: String(Settings.byteLength(text)), TRACERY_MD5: Qt.md5(text) },
      text: text, key: key || "", dones: done ? [done] : [] })
  }

  function add(job) {
    var q = writer.queue.slice()
    var merged = false
    for (var i = 0; i < q.length && job.key !== ""; i++) {
      if (q[i].key !== job.key) continue
      var dones = q[i].dones.slice()
      job.dones.forEach(function(d) { if (d && dones.indexOf(d) < 0) dones.push(d) })
      job.dones = dones
      q[i] = job
      merged = true
      break
    }
    if (!merged) q.push(job)
    writer.queue = q
    writer.next()
  }

  function next() {
    if (writer.current || writer.queue.length === 0) return
    var job = writer.queue[0]
    writer.queue = writer.queue.slice(1)
    writer.current = job
    job.ran = false
    if (writer.helper === "" || job.args.slice(1).some(function(a) { return typeof a !== "string" || a === "" })
      || typeof job.env.TRACERY_BYTES !== "string" || typeof job.env.TRACERY_MD5 !== "string") {
      Qt.callLater(writer.finish, 2)
      return
    }
    // The deadline around the whole pipeline, the output capped where it's
    // made (the helper prints a line or two). head unbuffered: a run stopped
    // by its deadline (timeout stops the whole group, head too) still hands
    // over what it printed first, the swap's temp file path among it.
    proc.command = ["timeout", "-k", "1", String(writer.deadline), "sh", "-c", "set -o pipefail; \"$0\" \"$@\" | stdbuf -o0 head -c 16385", writer.helper].concat(job.args)
    proc.environment = job.env
    job.ran = true
    proc.stdinEnabled = true
    proc.running = true
    backstop.restart()
  }

  Timer {
    id: backstop
    interval: (writer.deadline + 3) * 1000
    onTriggered: {
      if (proc.running) writer.staleExits++
      proc.running = false
      writer.finish(-1)
    }
  }

  Process {
    id: proc
    stdout: StdioCollector { id: out }
    // The whole text, then the end of input.
    onStarted: {
      var job = writer.current
      proc.write(job ? job.text : "")
      proc.stdinEnabled = false
    }
    onExited: function(code, status) {
      if (writer.staleExits > 0) {
        writer.staleExits--
        return
      }
      backstop.stop()
      // timeout's own codes (past the deadline) and a kill aren't the
      // helper's answer.
      Qt.callLater(writer.finish, status !== 0 || code === 124 || code === 137 ? -1 : code)
    }
  }

  function finish(code) {
    var job = writer.current
    if (!job) return
    writer.current = null
    // (A run never asked to start said nothing. One that failed to start
    // leaves the collector holding the run before's output: callers take
    // only lines tagged with their own run's nonce.)
    var said = job.ran ? String(out.text || "") : ""
    if (said.length > 16384) said = ""
    job.dones.forEach(function(d) {
      if (!d) return
      try {
        d(code, said)
      } catch (error) {
        console.warn("tracery: a write's caller failed: " + error)
      }
    })
    writer.next()
  }
}
