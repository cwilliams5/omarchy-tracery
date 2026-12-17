import QtQuick
import Quickshell.Io

// Reads files the only way Tracery reads a file into the shell: through
// bin/tracery-read (each a regular file of at most `cap` bytes, `total` in
// all, opened non-blocking), under a deadline that covers the whole read. A
// pipe, a device or a huge file opened in the shell itself would stall the
// whole desktop shell.
//
// One run at a time, in the order asked: a read asked for after another
// starts after it, so its answer is never older than anything asked before
// it. The output is used only when the helper finished (exit 0); a run that
// failed, or ran past its deadline, answers null, which callers never take
// for "no file".
//
//   read(paths, done, options)  options: cap (bytes, for each file; default
//                               64 KiB), digest (each file's md5 too, for
//                               tracery-write's swap), key (a read still
//                               waiting with the same key is replaced by
//                               this one; both are answered)
//   done(results)               results[i] = { code, size, digest, id, text } for
//                               paths[i]: code 0 read (text the whole file),
//                               3 missing, 4 not a regular file (a FIFO, a
//                               device, a folder), 5 over the cap, 6
//                               unreadable, 7 past the total; null when the
//                               run failed
// (Overherd's BoundedRead.qml, one request a run.)
Item {
  id: reader
  visible: false

  // bin/tracery-read's path, set by the service (Qt.resolvedUrl gives a
  // placeholder inside a component another file creates).
  property string helper: ""
  property string name: ""
  property int total: 4194304
  property int deadline: 3

  property var queue: []
  property var current: null
  // Exits still owed by runs the backstop gave up on: each belongs to an old
  // run, never to the one out now.
  property int staleExits: 0

  function read(paths, done, options) {
    var o = options || {}
    var job = { paths: paths, cap: o.cap || 65536, digest: o.digest === true, key: o.key || "", dones: done ? [done] : [] }
    var q = reader.queue.slice()
    var merged = false
    for (var i = 0; i < q.length && job.key !== ""; i++) {
      if (q[i].key !== job.key) continue
      // Still waiting: this one takes its place, and answers its callers.
      var dones = q[i].dones.slice()
      job.dones.forEach(function(d) { if (dones.indexOf(d) < 0) dones.push(d) })
      job.dones = dones
      q[i] = job
      merged = true
      break
    }
    if (!merged) q.push(job)
    reader.queue = q
    reader.next()
  }

  function next() {
    if (reader.current || reader.queue.length === 0) return
    var job = reader.queue[0]
    reader.queue = reader.queue.slice(1)
    var ok = reader.helper !== "" && job.paths.length > 0 && job.paths.length <= 256
      && job.paths.every(function(p) { return typeof p === "string" && p.charAt(0) === "/" })
    reader.current = job
    if (!ok) {
      Qt.callLater(reader.finish, null)
      return
    }
    proc.command = ["timeout", "-k", "1", String(reader.deadline), reader.helper].concat(job.digest ? ["--digest"] : [], [String(job.cap), String(reader.total)], job.paths)
    proc.running = true
    backstop.restart()
  }

  // A Process that can't start sends no exit: given up after the deadline
  // and the kill, and stopped if it's still there.
  Timer {
    id: backstop
    interval: (reader.deadline + 2) * 1000
    onTriggered: {
      if (proc.running) reader.staleExits++
      proc.running = false
      reader.finish(null)
    }
  }

  Process {
    id: proc
    stdout: StdioCollector { id: out }
    onExited: function(code, status) {
      if (reader.staleExits > 0) {
        reader.staleExits--
        return
      }
      backstop.stop()
      // A tick later: the output is all in by then.
      Qt.callLater(reader.finish, code === 0 && status === 0 ? "ok" : null)
    }
  }

  function parse(job, text) {
    var parts = String(text).split("\0")
    if (parts.length < job.paths.length * 3) return null
    var results = []
    for (var i = 0; i < job.paths.length; i++) {
      var code = parts[3 * i], raw = parts[3 * i + 1], info = raw.split(" ")
      if (!/^[034567]$/.test(code)) return null
      code = Number(code)
      var size = code === 0 ? Number(info[0]) : -1
      var sum = code === 0 && job.digest ? String(info[1] || "") : ""
      // The file's identity (device:inode) for a read; for a missing file,
      // its folder's ("" when that's missing too).
      var id = code === 0 ? String(info[info.length - 1] || "") : code === 3 ? raw : ""
      if (code === 0 && (info.length !== (job.digest ? 3 : 2) || !/^[0-9]+$/.test(info[0])
        || (job.digest && !/^[0-9a-f]{32}$/.test(sum)) || !/^[0-9]+:[0-9]+$/.test(id))) return null
      if (code === 3 && id !== "" && !/^[0-9]+:[0-9]+$/.test(id)) return null
      results.push({ code: code, size: size, digest: sum, id: id, text: code === 0 ? parts[3 * i + 2] : "" })
    }
    return results
  }

  function finish(status) {
    var job = reader.current
    if (!job) return
    reader.current = null
    var results = status === "ok" ? reader.parse(job, out.text || "") : null
    if (status === "ok" && results === null) console.warn("tracery: " + reader.name + " read: the helper's answer wasn't the files asked for")
    job.dones.forEach(function(d) {
      try {
        d(results)
      } catch (error) {
        console.warn("tracery: " + reader.name + " read: its caller failed: " + error)
      }
    })
    reader.next()
  }
}
