import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import "Settings.js" as Settings
import "Generator.js" as Generator
import "Looks.js" as Looks
import "MenuRow.js" as MenuRow
import "Registry.js" as Registry
import "StartupLine.js" as StartupLine

// Tracery's service: applies the look in ~/.config/omarchy/tracery.json to
// the running Hyprland, and takes it off again.
//
// Tracery's settings are Hyprland's own (animations, curves, the glow). An
// Omarchy plugin can't add lines to hyprland.lua, so this sends them as Lua
// with `hyprctl eval` (Generator.js writes it):
//   - when the plugin starts, once tracery.json is read;
//   - after every Hyprland config reload, which starts Hyprland's Lua afresh
//     and so drops everything applied at runtime;
//   - when tracery.json changes.
// A change that sets more than before applies in place, with no reload. One
// that sets less (the glow switched off, a choice put back to Omarchy's) can
// only be undone by a config reload, which gives back every value from the
// config files: the chunk answers "reload needed", this reloads, and the
// smaller look is applied on the configreloaded that follows. Turning the
// plugin off (or removing it) reloads too, so Omarchy's look is back with
// nothing of Tracery's left; a shell restart doesn't (the next copy applies
// its look).
//
// The shell never opens a file itself: a pipe, a device or a huge file
// opened in the shell would stall the whole desktop shell, every bar with
// it. Every file is read by bin/tracery-read (a regular file, under a size
// limit and a deadline) and written by bin/tracery-write; FileViews here
// only watch for changes. So every read and write is asynchronous: a save
// answers "saving", and says how it went when it's done.
Item {
  id: root

  // Injected by the Omarchy service-plugin host.
  property var shell: null
  property var manifest: null

  readonly property string version: "1.1.0"
  // An update isn't live until the shell restarts: the shell keeps the QML
  // it compiled before (Quickshell 0.3.2 has no way to clear it), so after
  // `omarchy plugin update` this copy, remade from that code, gets the new
  // manifest. Said once, and in `status`. The helpers in bin/ are the new
  // ones meanwhile: they keep taking the arguments the release before gave.
  readonly property string restartNeeded: root.manifest && typeof root.manifest.version === "string" && root.manifest.version !== root.version ? root.manifest.version : ""
  onRestartNeededChanged: root.sayRestartNeeded()
  function sayRestartNeeded() {
    if (root.restartNeeded !== "") root.notifyOnce("restart " + root.restartNeeded, "Tracery " + root.restartNeeded + " is installed", "Restart the shell to finish updating it: omarchy restart shell")
  }
  // Outside the plugin folder on purpose: Omarchy reloads a plugin whenever
  // anything in its folder changes, and an update replaces the folder.
  // An environment folder only when it's an absolute path, as the XDG spec
  // has it (a relative one is ignored); else "". Without an absolute HOME,
  // nothing under it is read or written: no settings file, no state folder,
  // no startup line, no menu row.
  function absEnv(name) {
    var v = Quickshell.env(name) || ""
    return v.charAt(0) === "/" ? v : ""
  }
  readonly property string home: root.absEnv("HOME")
  function underHome(xdg, fallback, rest) {
    var base = root.absEnv(xdg) || (root.home !== "" ? root.home + fallback : "")
    return base === "" ? "" : base + rest
  }
  readonly property string settingsPath: root.underHome("XDG_CONFIG_HOME", "/.config", "/omarchy/tracery.json")

  // --- settings ---------------------------------------------------------

  // The settings in use: the last good read (null until one, so a file
  // broken at start-up applies nothing new and Omarchy's look stays).
  property var settings: null
  // The parsed file, unknown keys included, that saves change (null while
  // the file can't be read). (Not `data`: that's every Item's own.)
  property var settingsData: null
  // The text the settings in memory came from, and the text on disk as last
  // read or saved (to go back to after a failed save).
  property string memoryText: ""
  property string diskText: ""
  property bool fileExists: false
  property var notes: []
  // What's wrong with the file (bad JSON, a bad value, unreadable): saving
  // is paused until it's fixed, so a click never overwrites what was typed.
  property string settingsError: ""
  // The last save failed: memory went back to what's on disk.
  property string saveError: ""
  readonly property string settingsProblem: settingsError !== "" ? settingsError : saveError

  // --- Hyprland ---------------------------------------------------------

  // "" before the first answer, "applied", "waiting" (a reload Tracery needs
  // is held back, or Hyprland's config has errors the line couldn't load
  // past), "error". (Not `state`: that's every Item's own.)
  property string applyState: ""
  // Tracery's own summary from Hyprland ("applied 4", "applied 0, stood
  // down: ..."), or what went wrong.
  property string statusText: ""
  // The last chunk Hyprland took, and the ones it refused. A refused look is
  // never sent again on its own (a reload would bring it straight back and
  // fail again); the last good one stands in for it.
  property string lastGoodCode: ""
  property var failedCodes: Object.create(null)
  property int failedCount: 0
  // Set when this reloaded Hyprland for a "reload needed": a second "reload
  // needed" straight after is a loop, not a reload. Cleared by a look
  // applied, a settings change, or a reload Tracery didn't ask for.
  property bool reloadedForApply: false
  // A reload Tracery sent, whose configreloaded hasn't come back yet.
  property bool reloadPending: false
  // Failures that weren't Hyprland refusing the look (no answer, hyprctl
  // failing), in a row: the third is said once.
  property int unreachable: 0
  // Errors already shown as a notification are kept in Registry.js
  // (notifyOnce), so a broken look doesn't notify again on every config
  // reload, nor on every plugin reload.
  // The animation leaves this Hyprland has (null until Hyprland says), so a
  // look never names one a newer or older Hyprland renamed (rule 7). They
  // change only with Hyprland itself, which restarts the shell.
  property var leaves: null

  // --- reading and writing files -------------------------------------------

  // The helpers' paths, resolved here in the entry file (inside a component
  // another file creates, Qt.resolvedUrl gives a placeholder).
  readonly property string readHelper: decodeURIComponent(Qt.resolvedUrl("../bin/tracery-read").toString().replace(/^file:\/\//, ""))
  readonly property string writeHelper: decodeURIComponent(Qt.resolvedUrl("../bin/tracery-write").toString().replace(/^file:\/\//, ""))
  // How big a file Tracery reads, in bytes: tracery.json (a few KB; 50 apps
  // are about 10 KB), the user's looknfeel.lua and menu file, Omarchy's
  // shell.json, and Tracery's own runtime files (the record of a load is a
  // line or two). Tracery never writes a file past what it reads back.
  readonly property int settingsCap: 262144
  readonly property int userFileCap: 1048576
  readonly property int shellCap: 2097152
  readonly property int runCap: 65536
  // Why a write didn't land (the helpers check the bytes they wrote).
  readonly property string writeFailed: "it couldn't be written in full: is it, or its folder, read-only, or the disk full?"
  // tracery.json, for the watch's reads; the user's files and saves; the
  // runtime folder (the records). Each reads one run at a time, in order.
  TraceryRead { id: settingsReader; helper: root.readHelper; name: "settings" }
  TraceryRead { id: filesReader; helper: root.readHelper; name: "files" }
  TraceryRead { id: runReader; helper: root.readHelper; name: "runtime" }
  // Every write, in the order asked.
  TraceryWrite { id: writer; helper: root.writeHelper }
  // Notifications and Omarchy's putBarWidget, one at a time, each under a
  // deadline.
  Runner { id: notices; name: "notices" }

  // A read that isn't "ok" or "missing", as a problem.
  function readProblem(code, cap) {
    return code === 4 ? "it isn't a regular file (a pipe, a device or a folder?)"
      : code === 5 ? "it's over " + (cap >= 1048576 ? cap / 1048576 + " MB" : cap / 1024 + " KB")
      : code === -1 ? "reading it took too long"
      : "it couldn't be read"
  }
  // Whether text read from a file can be written back byte for byte: its
  // size in UTF-8 is the file's, with no U+FFFD (bytes that aren't UTF-8)
  // and no \001 (the read turns a NUL byte into one). A file that starts
  // with a byte-order mark is left to be edited by hand, as it always was.
  function roundTrips(size, text) {
    return size === Settings.byteLength(text) && text.indexOf("\uFFFD") < 0 && text.indexOf("\u0001") < 0 && text.charCodeAt(0) !== 0xFEFF
  }
  // A read's file: its identity (device:inode), or for a missing file the
  // folder it was missing from ("-@<device>:<inode>", "-" when that was
  // missing too); "" for a read that found no file it could use.
  function fileOf(r) {
    return !r ? "" : r.code === 0 ? r.id : r.code === 3 ? (r.id !== "" ? "-@" + r.id : "-") : ""
  }
  // What a save hands tracery-write (TRACERY_READ): what was read and from
  // which file, so it writes only into that file, still holding that.
  function readOf(r) {
    return r.code === 0 ? r.digest + "@" + r.id : root.fileOf(r)
  }
  // tracery.json's text as read, without a byte-order mark (an editor's;
  // it isn't JSON's, and a save leaves it out).
  function settingsText(r) {
    return r.text.charCodeAt(0) === 0xFEFF ? r.text.slice(1) : r.text
  }

  // --- reading tracery.json ---------------------------------------------

  // A watch only: it never reads the file, it says when to read it.
  FileView {
    id: settingsWatch
    path: root.settingsPath
    preload: false
    watchChanges: true
    printErrors: false
    onFileChanged: root.readSettings()
  }
  // A watch follows a link, and one that found a device or a folder at its
  // path stops seeing the path at all (measured): each watch is pointed at
  // its path afresh whenever a read finds the file in another state than
  // the last one (gone, back, no longer a regular file, readable again), so
  // edits after it are seen; tracery.json's also after a change it missed
  // (its watch stays on a replaced symlink's old target), and once a first
  // save has made the file.
  function repoint(view) {
    var path = view.path
    view.path = ""
    view.path = path
  }
  property int settingsCode: -2
  // The file the settings shown came from (fileOf): a change is saved only
  // into that file. A save's own read of another one (a link re-pointed,
  // the file replaced, made or removed since) drops the changes waiting and
  // shows that file: the next change is the user's. After a save, the file
  // the save made (the read back must be that file, not a copy).
  property string settingsFile: ""
  // A save of Tracery's own whose outcome it didn't know ({ text, taken }:
  // its text, and how many of the changes waiting it held): stopped by its
  // deadline after the exchange, or a copy before this one went mid-save.
  // The next read finding exactly that text is that save, not another
  // file. Cleared by that read.
  property var landing: null
  function ownSave(r) {
    return !!root.landing && !!r && r.code === 0 && root.settingsText(r) === root.landing.text
  }
  // The text a save is swapping in, while it does.
  property string writingText: ""
  // Runs once the next read of the file has been taken (`apply`).
  property var afterSettingsRead: []
  function readSettings(then) {
    if (then) root.afterSettingsRead = root.afterSettingsRead.concat([then])
    if (root.settingsPath === "") return
    // While a save runs it reads the file itself, and again when it's done.
    if (root.saveBusy) return
    var gen = root.saveGen
    settingsReader.read([root.settingsPath], function(results) { if (gen === root.saveGen) root.takeSettingsRead(results ? results[0] : null, false) }, { cap: root.settingsCap, key: "watch" })
  }
  // A read that was too slow is tried once more, a moment later, before it
  // counts: under load (a busy login) a read can pass its deadline, and one
  // isn't worth pausing saving and a notification.
  property bool readRetried: false
  // Bumped by every save: a read asked for before a save began, answering
  // after it ended, is from before that save and isn't taken.
  property int saveGen: 0
  Timer {
    id: readRetry
    interval: 3000
    onTriggered: root.readSettings()
  }
  function takeSettingsRead(r, emptyOk) {
    if (root.saveBusy) return
    var code = r ? r.code : -1
    if (code === -1 && !root.readRetried) {
      root.readRetried = true
      readRetry.restart()
      return
    }
    root.readRetried = false
    if (code === 0 || code === 3) {
      // Changes waiting were meant for the file shown when they were made.
      var file = root.fileOf(r)
      var own = root.ownSave(r)
      if (own) {
        // Tracery's own save, whose outcome it didn't know (stopped by its
        // deadline after the exchange, or a copy before this one went
        // mid-save): the file it made. What it wrote is in; what was queued
        // behind it still waits.
        root.saveQueue = root.saveQueue.slice(root.landing.taken)
        root.diskText = root.settingsText(r)
        root.saveError = ""
      } else if (file !== "" && root.settingsFile !== "" && file !== root.settingsFile) {
        if (root.saveQueue.length > 0)
          root.dropWaiting("it wasn't saved: tracery.json leads to another file than the one shown (a link re-pointed, or the file replaced, made or removed), so nothing was written; that file's settings show now: change it again if you mean that one")
        // Another file at the name: the watch may still be on the old one.
        root.repoint(settingsWatch)
      } else if (root.saveQueue.length > 0 && code === 0 && (emptyOk || r.text.trim() !== "") && root.settingsText(r) !== root.diskText) {
        // The same file, changed on disk (by hand, or another program)
        // while changes waited: those were made over what was there before,
        // and saved over this they could undo it (a whole apps list, a
        // look's sections). That edit stands.
        root.dropWaiting("it wasn't saved: tracery.json was changed on disk (by hand, or another program) while it waited, and that change stands; the file's settings show now: change it again if you still want it")
      }
      root.landing = null
      root.settingsFile = file
    }
    if (code !== root.settingsCode) {
      if (root.settingsCode !== -2) root.repoint(settingsWatch)
      root.settingsCode = code
    }
    if (code === 0) {
      root.fileExists = true
      // Read empty after it had text: maybe an editor saving in place
      // (emptied, then written). Looked at again a moment later, and taken
      // for "no settings" only if it's still empty, so the gap never
      // becomes the last good settings.
      if (!emptyOk && r.text.trim() === "" && root.memoryText !== "") {
        emptyRecheck.restart()
        return
      }
      emptyRecheck.stop()
      root.readText(root.settingsText(r))
      root.showWaiting()
    } else if (code === 3) {
      // Only a file that isn't there means "no settings": Omarchy's look.
      root.fileExists = false
      root.readText("")
      root.showWaiting()
    } else {
      root.settingsUnusable(code)
    }
    var thens = root.afterSettingsRead
    root.afterSettingsRead = []
    thens.forEach(function(then) { then() })
  }
  // There but not usable (a pipe, over the size limit, unreadable): a
  // problem, like bad JSON.
  function settingsUnusable(code) {
    root.fileExists = true
    root.memoryText = ""
    root.diskText = ""
    root.settingsData = null
    root.settingsError = root.readProblem(code, root.settingsCap)
    // As a broken file: at start-up the line's file holds no look either,
    // so it never loads an earlier session's.
    root.lineFileOmarchysIfNothingApplied()
  }
  Timer {
    id: emptyRecheck
    interval: 300
    onTriggered: {
      var gen = root.saveGen
      settingsReader.read([root.settingsPath], function(results) { if (gen === root.saveGen) root.takeSettingsRead(results ? results[0] : null, true) }, { cap: root.settingsCap })
    }
  }

  function readText(text) {
    text = text === undefined || text === null ? "" : String(text)
    if (text === root.memoryText && root.settingsError === "" && root.settings !== null) return
    // A bad value keeps the last good one: the look doesn't change
    // under a typo, and the notice can say so.
    var read = Settings.read(text, root.settings)
    root.memoryText = text
    root.diskText = text
    root.notes = read.notes
    for (var i = 0; i < read.notes.length; i++) console.log("tracery: " + root.settingsPath + ": " + read.notes[i])
    if (!read.readable) {
      // Nothing in it can be trusted: keep the look as it is.
      root.settingsData = null
      root.settingsError = read.problems.join("; ")
      root.lineFileOmarchysIfNothingApplied()
      return
    }
    root.settingsData = read.data
    root.settingsError = read.problems.join("; ")
    root.settings = read.settings
    applySoon.restart()
  }

  // An editor saving in place empties the file for a moment; the look
  // changes only once the file has settled.
  Timer {
    id: applySoon
    interval: 250
    onTriggered: root.applyLook("settings read")
  }

  // A problem is notified once it has lasted half a second (the same in-place
  // save), and a later one again once the first has cleared (remembered in
  // Registry.js: a plugin reload doesn't say it again).
  onSettingsErrorChanged: {
    if (root.settingsError === "") {
      Registry.notifiedProblem = ""
      problemNotice.stop()
    } else {
      problemNotice.restart()
    }
  }
  Timer {
    id: problemNotice
    interval: 500
    onTriggered: {
      var problem = root.settingsError
      if (problem === "" || problem === Registry.notifiedProblem) return
      Registry.notifiedProblem = problem
      console.warn("tracery: " + root.settingsPath + ": " + problem)
      var effect = root.settings === null ? "Tracery applies nothing new until it's fixed."
        : "Those settings keep their last good values (Omarchy's, if there were none), and Tracery won't save changes over the file until it's fixed."
      root.notify("Tracery's settings file has a problem", root.settingsPath + " has a problem (Tracery's panel, or omarchy-shell tracery status, says which). " + effect)
    }
  }

  // --- saving -------------------------------------------------------------
  //
  // Every change to tracery.json goes through change(), whoever asked (the
  // panel, the widget's dropdown, a command): it shows at once (memory moves
  // now, and goes back if the save fails) and is queued. What can be refused
  // without the file is refused at once: no settings file, a file with a
  // problem, an unknown setting or a bad value. Then a save reads the file
  // afresh (a missing one starts from {}; one with a problem is never
  // written), applies each queued change to what it read, in order, and
  // swaps the result in with tracery-write, only if the file is still byte
  // for byte what was read: another program's save is never written over (a
  // file that changed is read again and the same changes applied once more).
  // So a change answers "saving", and how it went comes after: the change's
  // own `done`, the `answered` signal (the panel's message line, the
  // dropdown's notice) and `lastChange` in the status.
  signal answered(string what, string answer, string from)
  property var lastChange: null
  // Asked for and not yet saved, at most 100; the ones the save going on
  // took; its step: "read", "copy" (a look's copy of one's own settings
  // first), "write", or "".
  property var saveQueue: []
  property var saveTaking: []
  property string saveStep: ""
  readonly property bool saveBusy: root.saveStep !== ""
  // A save's read that was too slow is tried once more, as the watch's is;
  // a file that changed while it was being saved is read again once.
  property bool saveRetried: false
  property bool changeRetried: false
  // Where a save another program made at the same moment as Tracery's is
  // kept (beside tracery.json), for the status; "" when there's none.
  property string settingsKept: ""
  readonly property bool busy: root.saveBusy || root.saveQueue.length > 0 || root.lineJob !== null || root.menuJob !== null

  // When tracery.json is written. Every save keeps the version it replaced
  // beside the file (nothing is deleted after an exchange), so saves are
  // batched: a change shows, and reaches Hyprland, at once, and the file is
  // written when the panel closes (or a while after the last change, while
  // it stays open), and for a change from anywhere else (the dropdown, a
  // command, a key that cycles looks) a few seconds after the last one.
  // A batch that grows long is saved at once. Tests shorten the waits.
  function envMs(name, fallback) {
    var n = parseInt(Quickshell.env(name) || "", 10)
    return isFinite(n) && n >= 0 && n <= 600000 ? n : fallback
  }
  readonly property int saveQuietMs: root.envMs("TRACERY_SAVE_QUIET_MS", 5000)
  readonly property int panelSaveQuietMs: root.envMs("TRACERY_PANEL_SAVE_QUIET_MS", 120000)
  readonly property int batchMax: 50
  property bool panelOpen: false
  // The save asked for while one ran: it goes once that one ends.
  property bool saveAgain: false
  Timer {
    id: saveLater
    onTriggered: root.saveNow()
  }
  function saveSoon() {
    saveLater.interval = root.panelOpen ? root.panelSaveQuietMs : root.saveQuietMs
    saveLater.restart()
  }
  function saveNow() {
    saveLater.stop()
    if (root.saveQueue.length === 0) return
    if (root.saveBusy) root.saveAgain = true
    else root.startSave()
  }
  // The panel says when it opens and closes (it's destroyed when hidden).
  function panelShown() { root.panelOpen = true }
  function panelHidden() {
    root.panelOpen = false
    root.saveNow()
  }
  Timer {
    id: saveRetry
    interval: 3000
    onTriggered: {
      root.saveStep = ""
      root.startSave()
    }
  }

  // A change's answer: to whoever asked, and in the status.
  function answer(c, text, late) {
    root.lastChange = { what: c.what, answer: text }
    // The dropdown has no message line, and its reason can quote
    // tracery.json (a bad value, an app class): said in Tracery's own words
    // (a notification is notify-send's argument, which every account can
    // read). The panel and the `look` command give the reason.
    if (c.notice && text.indexOf("not saved") === 0) root.notify("Tracery couldn't wear that look", "Wear it from Tracery's panel, or with omarchy-shell tracery look, to see why.")
    // A change refused when it was saved, later than its asker could see:
    // a command's or a key's, or the panel's once it has closed (saves are
    // batched). Said once for a burst, in Tracery's own words.
    else if (late && text.indexOf("not saved") === 0 && (c.from !== "panel" || !root.panelOpen)) lateRefusal.restart()
    if (c.done) {
      try {
        c.done(text)
      } catch (error) {
        console.warn("tracery: a change's caller failed: " + error)
      }
    }
    root.answered(c.what, text, c.from || "")
  }
  function refuse(c, text) {
    root.answer(c, text)
    return text
  }
  Timer {
    id: lateRefusal
    interval: 300
    onTriggered: root.notify("Tracery couldn't save a change", "Its panel, or omarchy-shell tracery status, says why.")
  }

  // Changes one setting ("motion.moves", "spring") and saves it: "saving",
  // or "not saved: <why>" when it's refused at once. A change to the look
  // itself (motion, tiled, floating) means it's no longer the look it was
  // worn as: its name goes. `from`: who asked ("panel", "dropdown"; "" for a
  // command), named in the answer.
  function setSetting(path, value, from) {
    return root.setSettings([[path, value]], from)
  }

  // One or several settings in one save, each checked; any refused, none
  // saved. Worked out against the file as read just before the save: a
  // wobble number set (or "own" picked) while a preset is on makes it your
  // own, from the preset's numbers (Generator.wobbleEdits). A change to
  // motion, tiled or floating drops the worn look's name. The journal gets
  // the settings' names only, never their values (an app's class can name
  // a site). `changes`: [[path, value], ...]; done(answer) once it's saved
  // or refused.
  function setSettings(changes, from, done, now) {
    var given = Array.isArray(changes) ? changes : []
    return root.change(root.setEdit(given), { what: "set " + given.map(function(c) { return String(c[0]) }).join(", "), from: from, done: done, now: now === true, desc: { set: given } })
  }
  function setEdit(given) {
    return function(data) {
      var list = Generator.wobbleEdits(data && data.wobble, given)
      var r = { ok: true, data: data }
      for (var i = 0; i < list.length && r.ok; i++) r = Settings.withChange(r.data, list[i][0], list[i][1])
      if (r.ok && list.some(function(c) { return /^(motion|tiled|floating)\./.test(String(c[0])) })) delete r.data.look
      return r
    }
  }
  function lookEdit(id) { return function(d) { return Looks.wear(d, id) } }
  function nextEdit() { return function(d) { return Looks.wear(d, Looks.next(Looks.wornLook(d))) } }

  // The look the settings really are (a name in the file that doesn't match
  // them shows as none).
  readonly property string wornLook: Looks.wornLook(root.settingsData)
  // The panel's tab, kept here (Omarchy destroys a hidden panel), so it
  // opens again where it was.
  property string panelTab: "tiled"
  // Wears a look (Looks.js): motion and decoration replaced, the apps and
  // everything else kept. Any of its settings can be changed back by hand;
  // the "omarchy" look is Omarchy's own.
  // Settings of one's own (no shipped look as worn, in the file as read for
  // the save) are copied to the backups folder first (backups/tracery.json,
  // one slot: the last settings of one's own a look replaced), and the look
  // waits for the copy; when it can't be made, the look isn't worn. No
  // undo, by design.
  function wearLook(id, from) {
    var c = { what: "look " + id, from: from, look: true, notice: from === "dropdown", desc: { look: String(id) } }
    if (!Looks.byId(id)) return root.refuse(c, "not saved: " + Looks.wear({}, id).why)
    return root.change(root.lookEdit(id), c)
  }
  // The next look, worked out from the file as read for the save.
  function nextLook(from) {
    return root.change(root.nextEdit(), { what: "nextLook", from: from, look: true, desc: { next: true } })
  }

  // Changes still waiting when this copy goes (a plugin reload: Omarchy
  // remakes every plugin's service when any plugin folder changes) are
  // handed to the next copy through Registry.js as plain descriptions, with
  // the file they were meant for; the next copy takes them only within a
  // few seconds (a plugin turned off and on much later starts from the
  // file). A save already running lands, or not, with nobody told (as
  // before). A shell restart or a crash loses what was waiting.
  function stashUnsaved() {
    var taken = root.saveTaking.filter(function(c) { return !c.answerText && !!c.desc })
    var list = taken.concat(root.saveQueue.filter(function(c) { return !!c.desc })).map(function(c) { return c.desc })
    Registry.unsaved = list.length > 0 ? { file: root.settingsFile, base: root.diskText, at: Date.now(), changes: list,
      landing: root.saveStep === "write" ? { text: root.writingText, taken: taken.length } : null } : null
  }
  function takeUnsaved() {
    var u = Registry.unsaved
    Registry.unsaved = null
    var age = u ? Date.now() - u.at : -1
    if (!u || !Array.isArray(u.changes) || !(age >= 0 && age < 15000)) return
    var queue = []
    u.changes.slice(0, 100).forEach(function(d) {
      var c = d && Array.isArray(d.set) ? { what: "set " + d.set.map(function(x) { return String(x && x[0]) }).join(", "), edit: root.setEdit(d.set) }
        : d && typeof d.look === "string" && Looks.byId(d.look) ? { what: "look " + d.look, look: true, edit: root.lookEdit(d.look) }
        : d && d.next === true ? { what: "nextLook", look: true, edit: root.nextEdit() }
        : null
      if (c) {
        c.from = ""
        c.desc = d
        queue.push(c)
      }
    })
    if (queue.length === 0) return
    console.log("tracery: " + queue.length + " change(s) a copy before this one hadn't saved yet go on")
    // Bound to the file they were meant for, over the text they were made
    // over: the first read finding another file, or that one changed,
    // drops them, as for any change waiting (unless it's the save the copy
    // before was making: then what it wrote is in).
    root.settingsFile = typeof u.file === "string" ? u.file : ""
    root.diskText = typeof u.base === "string" ? u.base : ""
    if (u.landing && typeof u.landing.text === "string" && u.landing.text !== "") root.landing = { text: u.landing.text, taken: Math.min(u.landing.taken | 0, queue.length) }
    root.saveQueue = queue
    root.saveSoon()
  }

  // Every save goes through here. `edit` (data -> { ok, data } or { ok:
  // false, why }) is applied to the file as read for the save; c says what
  // it is ({ what, from, done, look }). Returns "saving", or "not saved:
  // <why>" for a change refused at once.
  function change(edit, c) {
    c.edit = edit
    if (root.settingsPath === "") return root.refuse(c, "not saved: neither XDG_CONFIG_HOME nor HOME is an absolute path, so Tracery has no settings file")
    if (root.settingsCode === -2) return root.refuse(c, "not saved: Tracery hasn't read " + root.settingsPath + " yet; try again in a moment")
    if (root.settingsError !== "") {
      // Read again, the watch pointed at the path afresh: a fix the watch
      // missed (a replaced symlink) is found, and the next change goes
      // through. The problem flag never stops saving for good.
      root.repoint(settingsWatch)
      root.readSettings()
      return root.refuse(c, "not saved: " + root.settingsPath + ": " + root.settingsError)
    }
    // An unknown setting or a bad value doesn't need the file to be refused.
    var trial = edit({})
    if (!trial.ok) return root.refuse(c, "not saved: " + trial.why)
    if (root.saveQueue.length >= 100) return root.refuse(c, "not saved: too many changes at once")
    var shown = edit(root.settingsData || {})
    if (shown.ok) root.showText(Settings.serialize(shown.data))
    root.saveQueue = root.saveQueue.concat([c])
    if (c.now || root.saveQueue.length >= root.batchMax) root.saveNow()
    else root.saveSoon()
    return "saving"
  }
  // Memory shows text (changes on their way to the disk); the disk's text is
  // kept, to go back to.
  function showText(text) {
    var disk = root.diskText
    root.readText(text)
    root.diskText = disk
  }

  // A save takes every change waiting, looks too: one save, one version
  // kept beside the file.
  function startSave() {
    var q = root.saveQueue
    if (q.length === 0) return
    saveLater.stop()
    root.saveAgain = false
    root.saveGen++
    root.saveTaking = q
    root.saveQueue = []
    root.saveStep = "read"
    filesReader.read([root.settingsPath], function(results) {
      if (root.saveStep === "read") root.saveAfterRead(results ? results[0] : null)
    }, { cap: root.settingsCap, digest: true })
  }

  function saveAfterRead(r) {
    var code = r ? r.code : -1
    var file = root.fileOf(r)
    if (root.ownSave(r)) {
      // Tracery's own save, whose outcome it didn't know: the file it made.
      root.settingsFile = file
      root.diskText = root.settingsText(r)
      root.saveError = ""
    }
    root.landing = null
    if (file !== "" && root.settingsFile !== "" && file !== root.settingsFile) {
      root.saveRetried = false
      root.dropSave(root.saveTaking.filter(function(c) { return !c.answerText }), "it wasn't saved: tracery.json leads to another file than the one shown (a link re-pointed, or the file replaced, made or removed), so nothing was written; that file's settings show now: change it again if you mean that one")
      return
    }
    var data = null
    var problem = ""
    // The disk as it was, for memory to go back to before it takes a file
    // with a problem (memory showed these changes).
    var before = root.diskText
    if (code === 0) {
      var text = root.settingsText(r)
      var read = Settings.read(text, root.settings)
      problem = read.problems.join("; ")
      data = read.data
      // A change the watch missed (a symlinked file replaced: the watch
      // stays on the old target): the changes go on top of what's there.
      if (text !== root.diskText) {
        if (problem === "") console.log("tracery: " + root.settingsPath + " changed on disk unseen; the change goes on top of it")
        root.repoint(settingsWatch)
        root.diskText = text
      }
      if (problem !== "") {
        root.readText(before)
        root.readText(text)
      }
    } else if (code === 3) {
      data = {}
      root.diskText = ""
      root.fileExists = false
    } else {
      problem = root.readProblem(code, root.settingsCap)
      if (code === -1 && !root.saveRetried) {
        // Once more, a moment later; the save stays busy meanwhile, so
        // later changes queue behind these.
        root.saveRetried = true
        root.saveQueue = root.saveTaking.concat(root.saveQueue)
        root.saveTaking = []
        saveRetry.restart()
        return
      }
      // Twice too slow: these changes are lost, which is said until a save
      // works (the file may be fine by the next read: no file problem).
      if (code === -1) root.saveError = "a change couldn't be saved (" + problem + ")"
      else {
        root.readText(before)
        root.settingsUnusable(code)
      }
    }
    root.saveRetried = false
    // Byte for byte or no change, as for the user's other files: bytes that
    // aren't UTF-8 would go back as U+FFFD. (A byte-order mark is dropped on
    // purpose: an editor's, not JSON's.)
    if (code === 0 && problem === "" && (r.size !== Settings.byteLength(r.text) || r.text.indexOf("\uFFFD") >= 0))
      problem = "it has bytes that aren't UTF-8, which Tracery can't write back as they are; fix them by hand"
    if (problem !== "") {
      console.warn("tracery: not saved: " + root.settingsPath + ": " + problem)
      root.saveTaking.forEach(function(c) { c.answerText = "not saved: " + root.settingsPath + ": " + problem })
      root.saveDone()
      return
    }
    var run = { text: code === 0 ? root.settingsText(r) : "", read: root.readOf(r), nonce: "save" + Date.now() + "-" + Math.floor(Math.random() * 1e6) }
    root.saveEdit(run, data)
  }

  // The changes applied to the file as read, in order: a refused one gets
  // its own "not saved", the rest go on. A look worn over settings of one's
  // own needs those copied to the backups first (one slot: the last such
  // settings in this save, the file as read when nothing came before the
  // look); with `noCopy` (why the copy can't be made) such a look is refused
  // and the rest go on.
  function planSave(data, taken, noCopy) {
    var next = data
    var copy = null
    var refused = []
    for (var i = 0; i < taken.length; i++) {
      var r = taken[i].edit(next)
      if (!r.ok) {
        refused[i] = "not saved: " + r.why
        continue
      }
      if (taken[i].look && Looks.ownSettings(next)) {
        if (noCopy !== "") {
          refused[i] = noCopy
          continue
        }
        copy = next
      }
      next = r.data
    }
    return { data: next, copy: copy, refused: refused }
  }
  // Why a copy of one's own settings can't be made now ("" when it can).
  function copyRefusal() {
    if (!root.stateFolderDone) return "not saved: Tracery's folder for the copy of your own settings isn't made yet; try again in a moment"
    if (!root.statePrivate) {
      root.recheckStateFolder()
      return "not saved: your own settings would be copied first, and Tracery keeps no backups in " + root.stateDir + ": " + root.stateFolderWhy + ". Fix that, then try again"
    }
    return ""
  }

  // The save: planned, the copy of one's own settings first when a look
  // needs it (the look waits for the copy; when it can't be made, that look
  // isn't worn and the rest still go), then the result swapped in.
  function saveEdit(run, data) {
    var taken = root.saveTaking
    var plan = root.planSave(data, taken, "")
    if (plan.copy !== null) {
      var refused = root.copyRefusal()
      if (refused !== "") {
        root.saveWrite(run, root.planSave(data, taken, refused))
        return
      }
      root.saveStep = "copy"
      writer.put(root.backupDir, "tracery.json", plan.copy === data ? run.text : Settings.serialize(plan.copy), function(code) {
        if (root.saveStep !== "copy") return
        if (code === 0) {
          root.saveWrite(run, plan)
          return
        }
        var why
        if (code === 3 || code === 4) {
          console.warn("tracery: " + root.stateDir + " changed since it was checked; checking it again")
          root.recheckStateFolder()
          why = "not saved: Tracery's folder for the copy of your own settings is being checked again; try again in a moment"
        } else {
          why = "not saved: your own settings couldn't be copied to " + root.backupDir + " first (" + (code === -1 ? "the copy didn't finish in time" : root.writeFailed) + ")"
        }
        root.saveWrite(run, root.planSave(data, taken, why))
      })
      return
    }
    root.saveWrite(run, plan)
  }
  function saveWrite(run, plan) {
    var taken = root.saveTaking
    for (var i = 0; i < taken.length; i++) if (plan.refused[i]) taken[i].answerText = plan.refused[i]
    var going = taken.filter(function(c) { return !c.answerText })
    if (going.length === 0) {
      root.saveDone()
      return
    }
    var text = Settings.serialize(plan.data)
    if (text === run.text) {
      going.forEach(function(c) { c.answerText = "saved (unchanged)" })
      root.saveDone()
      return
    }
    // Never write what can't be read back: pretty-printed, a compact file
    // under the limit can grow past it (and unknown keys are kept), and the
    // next read would refuse the file Tracery wrote. The file stays as it
    // was.
    if (Settings.overCap(text, root.settingsCap)) {
      root.saveError = "it wasn't saved: the settings would be over " + (root.settingsCap / 1024) + " KB"
      console.warn("tracery: not saved: " + root.settingsPath + ": " + root.saveError)
      going.forEach(function(c) { c.answerText = "not saved: " + root.settingsPath + ": " + root.saveError })
      root.saveDone()
      return
    }
    run.newText = text
    root.writingText = text
    root.saveStep = "write"
    // Made owner-only (it lists app classes, and a web app's names its site).
    writer.swap(root.settingsPath, run.read, text, run.nonce, root.settingsCap, true, function(code, out) {
      if (root.saveStep === "write") root.saveAfterWrite(run, code, out)
    })
  }

  // The swap's answer. 0: the file holds exactly this text. 5, 8: another
  // program saved into the same file between the read and the swap, and its
  // version is in the file: read again and the same changes applied to it,
  // once. 10: the name leads to another file than the one read: never
  // retried (the changes were meant for the file read): every change waiting
  // is dropped and the file shown. 6: the text is in, but another program's
  // save at the same moment came out (kept beside it). 7: two other saves met
  // this one: not retried. Anything else wrote nothing, or isn't known to
  // have written (past the deadline): never counted as saved, and said until
  // a save works.
  function saveAfterWrite(run, code, out) {
    var going = root.saveTaking.filter(function(c) { return !c.answerText })
    var kept = root.keptBy(run.nonce, out, code)
    if (kept.other) {
      root.settingsKept = kept.path
      if (kept.held === "unknown") {
        // Stopped by its deadline before it could say what the file holds.
        console.warn("tracery: a save of " + root.settingsPath + " didn't finish in time; a file Tracery couldn't check is left in " + kept.path)
        root.notify("Tracery's settings save didn't finish", "A file it couldn't check (maybe another program's save) is left next to tracery.json; omarchy-shell tracery status says where.")
      } else {
        console.warn("tracery: another program saved " + root.settingsPath + " at the same moment as Tracery; its version is kept in " + kept.path)
        root.notify("Tracery kept another program's save to its settings file", "It saved at the same moment as Tracery. Its version is kept next to tracery.json; omarchy-shell tracery status says where.")
      }
    }
    if (code === 0 || code === 6) {
      root.saveError = ""
      root.diskText = run.newText
      root.settingsFile = kept.made
      var created = !root.fileExists
      root.fileExists = true
      if (created) root.repoint(settingsWatch)
      going.forEach(function(c) {
        console.log("tracery: " + c.what)
        c.answerText = "saved"
      })
      root.saveDone()
      return
    }
    if (code === 10) {
      root.dropSave(going, "it wasn't saved: tracery.json now leads to another file than the one read (a link re-pointed, or the file replaced), so nothing was written there; that file's settings show now: change it again if you mean that one")
      return
    }
    if ((code === 5 || code === 8) && !root.changeRetried) {
      root.changeRetried = true
      console.log("tracery: " + root.settingsPath + " changed while it was being saved; the change goes on top of the new version")
      root.saveQueue = going.concat(root.saveQueue)
      root.saveTaking = root.saveTaking.filter(function(c) { return !!c.answerText })
      root.saveTaking.forEach(function(c) { root.answer(c, c.answerText) })
      root.saveTaking = []
      root.saveStep = ""
      root.startSave()
      return
    }
    // Past its deadline the exchange may have happened: the next read that
    // finds exactly this text is this save.
    if (code === -1) root.landing = { text: run.newText, taken: 0 }
    root.saveError = code === 5 || code === 7 || code === 8 ? "it wasn't saved: the file kept changing while it was being saved"
      : code === 4 || code === 9 ? "it wasn't saved: this disk can't swap files atomically, so Tracery won't risk another program's save"
      : code === -1 ? "it may not have been saved (the save didn't finish in time)"
      : "it couldn't be saved (" + root.writeFailed + ")"
    console.warn("tracery: not saved: " + root.settingsPath + ": " + root.saveError)
    going.forEach(function(c) { c.answerText = "not saved: " + root.settingsPath + ": " + root.saveError })
    root.saveDone()
  }

  // A save that won't go to the file it was meant for: this one's changes
  // and every one queued behind it answered "not saved" (why), and the file
  // as it is now read and shown.
  function dropSave(going, why) {
    root.saveError = why
    console.warn("tracery: not saved: " + root.settingsPath + ": " + why)
    var queued = root.saveQueue
    root.saveQueue = []
    going.forEach(function(c) { c.answerText = "not saved: " + root.settingsPath + ": " + why })
    queued.forEach(function(c) { root.answer(c, "not saved: " + root.settingsPath + ": " + why, true) })
    root.saveDone()
  }

  // A save's end: memory shows what's on disk, with the changes still
  // waiting on top; each change answered; then the save asked for while
  // this one ran, or a read for the watch (anything that changed meanwhile;
  // changes still waiting go at their own time).
  function saveDone() {
    var taken = root.saveTaking
    root.saveTaking = []
    root.saveStep = ""
    root.writingText = ""
    root.changeRetried = false
    // (A file with a problem: memory already shows what was read.)
    if (root.settingsData !== null || root.settingsError === "") root.readText(root.diskText)
    root.showWaiting()
    for (var i = 0; i < taken.length; i++) root.answer(taken[i], taken[i].answerText || "not saved", true)
    if (root.saveAgain && root.saveQueue.length > 0) root.startSave()
    else {
      root.saveAgain = false
      root.readSettings()
    }
  }
  // Memory shows the file as read with the changes still waiting on top
  // (worked out from the file's own text: memory may already show them, and
  // a look cycled on top of itself would move twice).
  function showWaiting() {
    if (root.settingsError !== "" || root.saveQueue.length === 0) return
    var base = Settings.read(root.diskText, root.settings)
    if (!base.readable || base.problems.length > 0) return
    var data = base.data
    for (var q = 0; q < root.saveQueue.length; q++) {
      var r = root.saveQueue[q].edit(data)
      if (r.ok) data = r.data
    }
    root.showText(Settings.serialize(data))
  }
  // Changes waiting for a file the name no longer leads to: dropped, each
  // answered, and the file as it is now shown (the next change is the
  // user's).
  function dropWaiting(why) {
    saveLater.stop()
    var queued = root.saveQueue
    root.saveQueue = []
    if (queued.length === 0) return
    root.saveError = why
    console.warn("tracery: not saved: " + root.settingsPath + ": " + why)
    queued.forEach(function(c) { root.answer(c, "not saved: " + root.settingsPath + ": " + why, true) })
  }

  // What a swap's helper said, this run's lines only (by its nonce): the
  // version most worth telling of ({ path, held: "other" (someone's save,
  // kept beside the file), "unknown" (a run stopped before it could say
  // what its temporary file holds), "read" (the file as Tracery read it,
  // kept from a clean swap), "new" (Tracery's own text, kept after it was
  // put back out) or "", other: whether it may be someone's save }), and
  // made: the identity of the file a save made ("" when it made none).
  function keptBy(nonce, out, code) {
    var tmp = "", made = "", found = Object.create(null)
    String(out || "").split("\n").forEach(function(l) {
      if (l.indexOf(nonce + " ") !== 0) return
      var rest = l.slice(nonce.length + 1), m = null
      if (rest.charAt(0) === "/") tmp = rest
      else if ((m = /^(?:kept|out) (read|new|other) (\/.*)$/.exec(rest)) !== null) { if (!found[m[1]]) found[m[1]] = m[2] }
      else if ((m = /^made ([0-9]+:[0-9]+)$/.exec(rest)) !== null) made = m[1]
    })
    var ours = function(p) { return typeof p === "string" && (p.indexOf("/.tracery-") >= 0 || p.indexOf(".kept-") >= 0) }
    var held = "", path = ""
    if (ours(found.other)) { held = "other"; path = found.other }
    else if (ours(tmp) && code === -1 && !found.read && !found["new"]) { held = "unknown"; path = tmp }
    else if (ours(found.read)) { held = "read"; path = found.read }
    else if (ours(found["new"])) { held = "new"; path = found["new"] }
    // left: still under the run's temporary name (a run stopped midway, or a
    // rename that failed), not a .kept- name the README's rm line covers.
    return { path: path, held: held, other: held === "other" || held === "unknown", made: made, left: path !== "" && path === tmp }
  }
  function keptNote(kept) {
    // (The file as it was, kept beside it from a clean swap, isn't said:
    // every swap keeps one, and the README says where. Left under the
    // temporary name, it is.)
    return kept.held === "read" && kept.left ? "; the file as it was before is left in " + kept.path
      : kept.held === "new" ? "; Tracery's unused new text is kept in " + kept.path
      : kept.held === "other" ? "; a save another program made to it meanwhile is kept, unchanged, in " + kept.path
      : kept.held === "unknown" ? "; a file Tracery couldn't check (maybe a save another program made meanwhile) is left in " + kept.path
      : ""
  }

  // --- the startup line's file (PLAN D) ----------------------------------
  //
  // look.lua in this Hyprland's runtime folder (runDir): the same look, for
  // the optional line in looknfeel.lua that loads it while Hyprland loads its
  // config (before Omarchy's toggles, with no eval and no gap after each
  // reload). Written whenever it would change, whether or not the line is
  // there, and only once that folder is known to be private (the line runs
  // whatever is there, so it never lives anywhere another account could
  // change it); it does nothing while Tracery isn't running.
  readonly property string lookPath: root.runDir === "" ? "" : root.runDir + "/look.lua"
  // What look.lua was last written with, and how many writes of it are out.
  property string lookWritten: ""
  property int lookPuts: 0
  property string lookPending: ""
  // Said once, and only with the line in place (without it, look.lua is
  // never read): the line may load an older look at the next reload.
  function lookFileFailed(why) {
    console.warn("tracery: couldn't write " + root.lookPath + " (" + why + ")")
    if (root.lineState !== "ours" && root.lineState !== "theirs") return
    root.notifyOnce("look-file", "Tracery couldn't write its look file",
      root.lookPath + ": " + why + ". The startup line may load an older look at Hyprland's next reload.")
  }
  // Settings unreadable before anything was applied in this run: Hyprland
  // has Omarchy's look, so the line's file says the same (an earlier
  // session's look.lua would load at the next reload).
  function lineFileOmarchysIfNothingApplied() {
    if (root.settings !== null || root.lastGoodLook !== "") return
    // A new copy of the service (a plugin reload) while Hyprland has the
    // look: the line's file keeps it. Only a new session's start (nothing
    // of Tracery's in Hyprland, by a record read fresh) empties it.
    root.readRecord(function(look) {
      if (root.settings !== null || root.lastGoodLook !== "" || !root.nothingInHyprland(look)) return
      root.lastGoodLook = Generator.lookFile(Settings.defaults(), { version: root.version, leaves: root.leaves })
      root.writeLookFile(root.lastGoodLook)
    })
  }
  // The look file for the last look Hyprland took: written after an
  // "ok", never before, so the line never reloads a look Hyprland refused.
  property string lastGoodLook: ""
  // What look.lua holds while looknfeel.lua has a Tracery block other than
  // this version's exactly (an earlier release's, which checks nothing
  // before loading, or one changed by hand): no look.
  readonly property string lookForOtherLine: "-- Tracery hands its look only to its current startup line, exactly as it writes it.\n"
  // look.lua's one writer. lineChanging: the line is being added, updated
  // or removed (an earlier release's goes either way), so its state now
  // doesn't count; otherwise looknfeel.lua is read first, fresh, and a block
  // that isn't this version's exactly gets no look. Every write reads first,
  // so writes land in the order they were asked for: the emptied file
  // before the reload that follows it. done() once it's on the disk (or
  // given up).
  function writeLookFile(text, lineChanging, done) {
    if (!text) {
      if (done) done()
      return
    }
    root.refreshLine(function() {
      var line = root.lineState
      var other = !lineChanging && (line === "old" || line === "theirs" || line === "unreadable")
      root.putLook(other ? root.lookForOtherLine : text, done)
    })
  }
  function putLook(text, done) {
    var finish = function() { if (done) done() }
    // Its folder checked first (once): until then there's no look.lua for
    // the line to load, old or new; and none at all in a folder that isn't
    // private.
    if (!root.runDirChecked) {
      root.lookPending = text
      finish()
      return
    }
    if (!root.runDirPrivate) {
      finish()
      return
    }
    if (text === root.lookWritten && root.lookPuts === 0) {
      finish()
      return
    }
    root.lookWritten = text
    root.lookPuts++
    writer.put(root.runDir, "look.lua", text, function(code) {
      root.lookPuts--
      if (code === 3 || code === 4) {
        // The folder isn't the one checked any more (deleted, or swapped):
        // checked again, and the look written after.
        console.warn("tracery: " + root.runDir + " changed since it was checked; checking it again")
        root.lookWritten = ""
        root.lookPending = text
        root.recheckRunDir("")
      } else if (code !== 0) {
        // Forgotten, so the same look is written again next time.
        root.lookWritten = ""
        root.lookFileFailed(code === -1 ? "the write didn't finish in time" : root.writeFailed)
      }
      finish()
    }, "look")
  }

  // Tracery's state folder: backups/, copies of the user's files from before
  // Tracery changed them. Made private (0700) at start and checked: a real
  // folder (not a link), owned by the user, 0700, backups/ too. Nothing is
  // written there until that check passes, and never when it fails (no
  // backup, so no change that needs one). One step under a deadline.
  readonly property string stateDir: root.underHome("XDG_STATE_HOME", "/.local/state", "/tracery")
  // The one way Tracery makes a folder of its own private (the state folder
  // and its backups, the runtime folders): see the stateFolder step.
  // The test a folder of Tracery's passes before anything in it is read or
  // written (the runtime folders at start and at the teardown): a real
  // folder (not a link), the user's own, 0700. Only the permission bits
  // count (a setgid bit, from a setgid parent, doesn't open it), as in the
  // startup line's check (and tracery-write's put, at every write).
  readonly property string ownFunction: "own() { [ -d \"$1\" ] && [ ! -L \"$1\" ] && [ -O \"$1\" ] && m=$(stat -c %a -- \"$1\") && [ $((0$m & 0777)) -eq 448 ]; }; "
  // priv DIR: a link, or anything not a folder owned by the user, is
  // refused before anything is created or chmodded; a missing one is made
  // (under umask 077); then 0700 and checked (own). The chmod never follows
  // a link (-h; plain chmod on a coreutils without it, after one more
  // check), and 00700 clears a setgid bit GNU chmod would otherwise keep.
  readonly property string privFunction: root.ownFunction + "priv() { if [ -L \"$1\" ]; then return 1; fi; if [ -e \"$1\" ]; then [ -d \"$1\" ] && [ -O \"$1\" ] || return 1; else mkdir -- \"$1\" || return 1; fi; "
    + "{ chmod -h 00700 -- \"$1\" 2>/dev/null || { [ ! -L \"$1\" ] && chmod 00700 -- \"$1\"; }; } && own \"$1\"; }; "
  property bool stateFolderDone: false
  property bool statePrivate: false
  // Exits still owed by a run its watchdog gave up on.
  property int stateStale: 0
  Process {
    id: stateFolder
    // priv (above) for the folder and its backups (a chmod through a link
    // would change a folder outside Tracery's). Its parent (XDG_STATE_HOME,
    // or ~/.local/state) is checked before anything is made in it: resolved
    // (links followed: a dotfile setup may link it), then each folder from
    // it up to the home folder (or /, for one outside it) the user's own or
    // root's, and never writable by every account (sticky ones, /tmp's kind,
    // excepted: others can't rename in them). Group-writable only when the
    // group is the user's own private group (named after the user, no other
    // members: Arch's default, so a umask of 002 is fine); a shared one could
    // let another account swap the folder. A missing parent is made only
    // when its own parent passes, one level, 0700. A refusal prints the
    // folder and the reason, which the answers give (stateFolderWhy).
    // Everything after the check (making, chmodding, removing 1.0.0's
    // look.lua) happens in the resolved folder, never through the path as
    // given, and the step prints it ("dir ..."): the backups are written
    // there too (stateDirResolved), and tracery-write checks that folder
    // again at every write. Its output capped where it's made, the deadline
    // around the whole pipeline.
    command: ["timeout", "-k", "1", "5", "sh", "-c", "set -o pipefail; { umask 077; " + root.privFunction
      + "uid=$(id -u); ug=$(id -g); pg=; [ \"$(id -gn)\" = \"$(id -un)\" ] && [ -z \"$(getent group \"$ug\" | cut -d: -f4)\" ] && pg=1; h=$(realpath -e -- \"$2\" 2>/dev/null); "
      + "safe() { r=$(realpath -e -- \"$1\" 2>/dev/null) || { why=\"$1 isn't there\"; return 1; }; while :; do "
      + "s=$(stat -c '%u %g %a %G' -- \"$r\") || { why=\"$r can't be read\"; return 1; }; o=${s%% *}; s=${s#* }; g=${s%% *}; s=${s#* }; m=${s%% *}; gn=${s#* }; "
      + "[ -d \"$r\" ] || { why=\"$r isn't a folder\"; return 1; }; "
      + "[ \"$o\" = 0 ] || [ \"$o\" = \"$uid\" ] || { why=\"$r belongs to another account\"; return 1; }; "
      + "[ $((0$m & 02)) -eq 0 ] || [ $((0$m & 01000)) -ne 0 ] || { why=\"$r is writable by every account\"; return 1; }; "
      + "[ $((0$m & 020)) -eq 0 ] || { [ -n \"$pg\" ] && [ \"$g\" = \"$ug\" ]; } || { why=\"$r is writable by its group ($gn)\"; return 1; }; "
      + "[ \"$r\" = / ] || [ \"$r\" = \"$h\" ] && return 0; r=$(dirname -- \"$r\"); done; }; "
      + "fail() { printf '%s\\n' \"$1\"; exit 4; }; "
      + "p=$(dirname -- \"$1\"); n=$(basename -- \"$1\"); if [ ! -e \"$p\" ] && [ ! -L \"$p\" ]; then q=$(realpath -e -- \"$(dirname -- \"$p\")\" 2>/dev/null) || fail \"$(dirname -- \"$p\") isn't there\"; safe \"$q\" || fail \"$why\"; mkdir -m 700 -- \"$q/$(basename -- \"$p\")\" || fail \"$p couldn't be made\"; fi; "
      + "rp=$(realpath -e -- \"$p\" 2>/dev/null) || fail \"$p isn't there\"; safe \"$rp\" || fail \"$why\"; d=\"$rp/$n\"; "
      + "priv \"$d\" || fail \"$1 is a link, isn't a folder of yours, or couldn't be made owner-only\"; "
      + "priv \"$d/backups\" || fail \"$1/backups is a link, isn't a folder of yours, or couldn't be made owner-only\"; "
      // 1.0.0 kept look.lua here, and its startup line loads it: gone,
      // whatever it is but a folder (a link: rm takes the link itself, never
      // what it points to; a FIFO, which that line would wait on forever).
      + "if [ -L \"$d/look.lua\" ] || { [ -e \"$d/look.lua\" ] && [ ! -d \"$d/look.lua\" ]; }; then rm -f -- \"$d/look.lua\" || fail \"$1/look.lua couldn't be removed\"; fi; "
      + "printf 'dir %s\\n' \"$d\"; } | head -c 16385",
      "sh", root.stateDir, root.home]
    stdout: StdioCollector { id: stateFolderOut }
    onExited: function(exitCode, exitStatus) {
      if (root.stateStale > 0) {
        root.stateStale--
        return
      }
      root.stateFolderSettled(exitCode === 0 && exitStatus === 0, String(stateFolderOut.text || ""))
    }
  }
  // A step that can't start sends no "exited": settled as failed, and one
  // still running stopped.
  Timer {
    id: stateFolderWatchdog
    interval: 7000
    onTriggered: {
      if (stateFolder.running) {
        root.stateStale++
        stateFolder.running = false
      }
      root.stateFolderSettled(false, "its check didn't finish in time")
    }
  }
  // The state folder's step, under its deadline; none without a path for
  // it (no absolute HOME or XDG_STATE_HOME): no backups then.
  function checkStateFolder() {
    if (root.stateDir === "") {
      root.stateFolderSettled(false, "neither XDG_STATE_HOME nor HOME is an absolute path")
      return
    }
    stateFolder.running = true
    stateFolderWatchdog.restart()
  }
  // Why the last check refused the folder (its first line, the folder and
  // the reason), for the answers; "" when it passed.
  property string stateFolderWhy: ""
  // The state folder as checked, links resolved: where the backups go.
  property string stateDirResolved: ""
  function stateFolderSettled(ok, why) {
    if (root.stateFolderDone) return
    root.stateFolderDone = true
    var lines = String(why || "").trim().split("\n")
    var dir = ok ? lines.filter(function(l) { return l.indexOf("dir /") === 0 }).map(function(l) { return l.slice(4) })[0] || "" : ""
    // Passed but said nothing of where: not trusted.
    if (ok && dir === "") {
      ok = false
      lines = ["its check didn't say where the folder is"]
    }
    root.statePrivate = ok
    root.stateDirResolved = dir
    stateFolderWatchdog.stop()
    root.stateFolderWhy = ok ? "" : (lines[0].slice(0, 300) || "its check didn't finish")
    if (!ok) console.warn("tracery: no backups in " + root.stateDir + ": " + root.stateFolderWhy)
    root.updateOldLine()
  }
  // The state folder's step again: after a check that failed, each refused
  // write runs it once more, so a folder put right is used again without
  // restarting Tracery; and a write that found the folder gone or swapped
  // since its check (tracery-write's own check) has it checked again.
  function recheckStateFolder() {
    if (stateFolder.running) return
    root.stateFolderDone = false
    root.statePrivate = false
    root.checkStateFolder()
  }
  // The panel opening (where Add is pressed): a folder refused before is
  // checked again, so one put right meanwhile is used at once.
  function recheckStateFolderIfRefused() {
    if (root.stateFolderDone && !root.statePrivate) root.recheckStateFolder()
  }

  // --- the user's looknfeel.lua and menu file -----------------------------
  //
  // As last read: the text (null: there's none; undefined: it couldn't be
  // read), and the state of Tracery's line or row in it ("checking" before
  // the first read). Each is watched and read again on every change, at each
  // Hyprland reload (looknfeel.lua, when the decision needs the line), when
  // the panel opens and before every look.lua write.
  // Where Omarchy loads it from (default/hypr/bootstrap.lua: ~/.config,
  // whatever XDG_CONFIG_HOME says).
  readonly property string looknfeelPath: root.home === "" ? "" : root.home + "/.config/hypr/looknfeel.lua"
  readonly property string menuPath: root.home === "" ? "" : root.home + "/.config/omarchy/extensions/omarchy-menu.jsonc"
  property var lineText: undefined
  // "ours", "old" (an earlier release's), "theirs", "none", "unreadable", or
  // "checking".
  property string lineState: "checking"
  // The files the panel's line and menu state came from (fileOf): a press is
  // carried out only on that file.
  property string lineFile: ""
  property string menuFile: ""
  property var menuText: undefined
  // "ours", "theirs", "none", "unreadable", or "checking".
  property string menuState: "checking"
  FileView {
    id: lineWatch
    path: root.looknfeelPath
    preload: false
    watchChanges: true
    printErrors: false
    onFileChanged: root.refreshLine()
  }
  FileView {
    id: menuWatch
    path: root.menuPath
    preload: false
    watchChanges: true
    printErrors: false
    onFileChanged: root.refreshMenu()
  }
  property int lineCode: -2
  property int menuCode: -2
  function fileText(r) {
    return !r ? undefined : r.code === 3 ? null : r.code === 0 ? r.text : undefined
  }
  function takeLine(r) {
    var code = r ? r.code : -1
    if (code !== root.lineCode) {
      if (root.lineCode !== -2) root.repoint(lineWatch)
      root.lineCode = code
    }
    root.lineText = root.fileText(r)
    var lf = root.fileOf(r)
    if (lf !== "") root.lineFile = lf
    var was = root.lineState
    root.lineState = root.lineText === undefined ? "unreadable" : StartupLine.state(root.lineText)
    // The block changed by hand (or the file no longer readable): look.lua
    // stops holding the look now, not at the next change of settings, since
    // a reload that loads the current look sends nothing.
    if (was === "ours" && (root.lineState === "old" || root.lineState === "theirs" || root.lineState === "unreadable")) root.putLook(root.lookForOtherLine)
  }
  function takeMenu(r) {
    var code = r ? r.code : -1
    if (code !== root.menuCode) {
      if (root.menuCode !== -2) root.repoint(menuWatch)
      root.menuCode = code
    }
    root.menuText = root.fileText(r)
    var mf = root.fileOf(r)
    if (mf !== "") root.menuFile = mf
    root.menuState = root.menuText === undefined ? "unreadable" : MenuRow.state(root.menuText)
  }
  function refreshLine(done) {
    if (root.looknfeelPath === "") {
      root.takeLine(null)
      if (done) done()
      return
    }
    filesReader.read([root.looknfeelPath], function(results) {
      root.takeLine(results ? results[0] : null)
      if (done) done()
    }, { cap: root.userFileCap, key: "line" })
  }
  function refreshMenu() {
    if (root.menuPath === "") {
      root.takeMenu(null)
      return
    }
    filesReader.read([root.menuPath], function(results) { root.takeMenu(results ? results[0] : null) }, { cap: root.userFileCap, key: "menu" })
  }
  // The panel opening: the files it shows read again (shell.json too, for
  // its warning: a watch that met a device or a folder at its path sees
  // nothing more until a read points it there again), and a refused state
  // folder checked again.
  function refreshFileStates() {
    if (root.settingsCode === -1) root.readSettings()
    root.refreshLine()
    root.refreshMenu()
    root.readShellJson()
    root.recheckStateFolderIfRefused()
  }

  // The file as it was before Tracery's last attempt to change it, kept in
  // ~/.local/state/tracery/backups/ (never next to the user's config, where
  // it would be clutter a dotfile manager picks up). Written first, before
  // the change, and the change waits for it: done("") once it's on disk,
  // else done(why not) (and then the change isn't made). Never into a
  // folder that isn't private: tracery-write checks it at every write.
  readonly property string backupDir: (root.stateDirResolved || root.stateDir) + "/backups"
  function backup(name, text, done) {
    if (!root.stateFolderDone) return done("Tracery's backup folder isn't made yet; try again in a moment")
    // Refused by the last check: said with its reason, and checked again
    // (put right, the next try goes).
    if (!root.statePrivate) {
      var why = root.stateFolderWhy
      root.recheckStateFolder()
      return done("Tracery keeps no backups in " + root.stateDir + ": " + why + ". Fix that, then try again")
    }
    writer.put(root.backupDir, name, text, function(code) {
      if (code === 0) return done("")
      if (code === 3 || code === 4) {
        // Deleted (or swapped) since its check: checked again, and this
        // backup refused (retrying does help here).
        console.warn("tracery: " + root.stateDir + " changed since it was checked; checking it again")
        root.recheckStateFolder()
        return done("Tracery's backup folder is being checked again; try again in a moment")
      }
      var failed = code === -1 ? "the copy didn't finish in time" : root.writeFailed
      console.warn("tracery: couldn't keep a backup in " + root.backupDir + " (" + failed + ")")
      done(failed)
    })
  }

  // --- the line and menu row: one job for each file -----------------------
  //
  // Edits of looknfeel.lua (the startup line, StartupLine.js) and of the menu
  // file (the menu row, MenuRow.js), only ever as one marked block, byte for
  // byte, one at a time for each file. The same steps whether the panel's
  // button asked or Tracery itself (an earlier release's line, at start):
  //   1. the file read (bounded, with its md5);
  //   2. its text must write back byte for byte (a byte-order mark, or text
  //      that isn't UTF-8, wouldn't: Qt changes them on reading);
  //   3. the edit made; refused, or nothing to change, it ends there;
  //   4. the new text must stay under the size Tracery reads;
  //   5. a backup of the file first, or no change;
  //   6. for the line, look.lua first (the look Hyprland took last, for the
  //      line as it will be), so the line finds it at the reload the save
  //      causes;
  //   7. swapped in (tracery-write swap): only if the file is still exactly
  //      what was read, and another program's save that lands meanwhile is
  //      put back, never lost;
  //   8. the file read again, and the outcome decided from what's there, the
  //      exit code only giving the reason.
  // So "added" or "removed" means on disk, and a save made by another program
  // at any moment is kept.
  property var lineJob: null
  property var menuJob: null
  readonly property bool lineBusy: root.lineJob !== null
  readonly property bool menuBusy: root.menuJob !== null
  // An earlier release's startup line (left by an update) loads whatever
  // its folder holds, without checks: Tracery replaces it itself (rule 2's
  // one exception, decided with Cody, 2026-12-04), once both folder checks
  // have settled. Replace only: exactly one of Tracery's own earlier
  // blocks, swapped for this version's byte for byte; the rest of the file
  // untouched; a block changed by hand is never touched. A copy of the file
  // first (the state folder's backups, or the private runtime folder,
  // cleared at logout), or no change unasked. The new block gets the look
  // only once it's in. Three tries a copy (each later folder check tries
  // again).
  property int oldLineTries: 0
  // Why an earlier release's line couldn't be replaced, for the status.
  property string oldLineWhy: ""
  property int swapRuns: 0
  function updateOldLine() {
    if (!root.stateFolderDone || !root.runDirChecked || root.oldLineTries >= 3 || root.lineJob !== null || root.looknfeelPath === "") return
    root.lineJob = { kind: "line", on: true, unasked: true, what: "" }
    root.readJob(root.lineJob)
  }
  // An earlier release's line left in place: said (once), with the reason
  // in the status and the panel; it gets no look, and the panel's Update
  // can do it.
  function oldLineFailed(why) {
    root.oldLineWhy = why
    console.warn("tracery: couldn't replace an earlier release's startup line: " + why)
    root.notifyOnce("old-line", "An older Tracery line is in looknfeel.lua", "It loads without this version's checks, and Tracery couldn't replace it (Tracery's panel, or omarchy-shell tracery status, says why). Tracery hands it no look; press Update under \"Load with Hyprland\".")
  }

  // The panel's "Load with Hyprland" Add/Update and Remove, and `line
  // add|remove`: "adding" or "removing", the outcome in the status and the
  // `answered` signal; refused at once while Tracery is changing the file.
  function setStartupLine(on, from) {
    var c = { what: "line " + (on ? "add" : "remove"), from: from }
    if (root.lineJob !== null) return root.refuse(c, "not changed: Tracery is changing " + root.looknfeelPath + " right now; try again in a moment")
    if (root.looknfeelPath === "") return root.refuse(c, "not changed: HOME isn't an absolute path, so Tracery has no looknfeel.lua to change")
    root.lineJob = { kind: "line", on: on === true, unasked: false, what: c.what, from: c.from, shown: root.lineFile }
    root.readJob(root.lineJob)
    return on ? "adding" : "removing"
  }
  // Adds Appearance > Tracery to the Omarchy menu (or takes it out). Only
  // ever on the user's request; never on start, stop or reload.
  function setMenuRow(on, from) {
    var c = { what: "menu " + (on ? "add" : "remove"), from: from }
    if (root.menuJob !== null) return root.refuse(c, "not changed: Tracery is changing " + root.menuPath + " right now; try again in a moment")
    if (root.menuPath === "") return root.refuse(c, "not changed: HOME isn't an absolute path, so Tracery has no menu file to change")
    root.menuJob = { kind: "menu", on: on === true, unasked: false, what: c.what, from: c.from, shown: root.menuFile }
    root.readJob(root.menuJob)
    return on ? "adding" : "removing"
  }

  function jobPath(job) { return job.kind === "line" ? root.looknfeelPath : root.menuPath }
  function readJob(job) {
    filesReader.read([root.jobPath(job)], function(results) { root.jobRead(job, results ? results[0] : null) }, { cap: root.userFileCap, digest: true })
  }
  // The job's end: the file free again, and the answer to whoever asked
  // (none for Tracery's own update).
  function endJob(job, said) {
    if (job.kind === "line") root.lineJob = null
    else root.menuJob = null
    if (!job.unasked && said) root.answer(job, said)
  }
  function jobRead(job, r) {
    var path = root.jobPath(job)
    var line = job.kind === "line"
    var text = root.fileText(r)
    // The file shown when it was pressed (a read since, the panel's opening
    // or a look.lua write's, may have found another).
    var shown = typeof job.shown === "string" ? job.shown : ""
    var file = root.fileOf(r)
    if (line) root.takeLine(r)
    else root.takeMenu(r)
    // A press meant for the file the panel showed, read now as another file
    // (a link re-pointed, the file replaced, made or removed since): not
    // carried over to it. The panel shows that file now; the next press is
    // the user's. (Tracery's own update of an earlier line works from its
    // own read.)
    if (!job.unasked && shown !== "" && file !== "" && file !== shown)
      return root.endJob(job, "not changed: " + path + " leads to another file than the one shown (a link re-pointed, or the file replaced, made or removed); that one shows now: press again if you mean it")
    if (job.unasked && (typeof text !== "string" || StartupLine.state(text) !== "old")) return root.endJob(job, "")
    if (job.unasked) root.oldLineTries++
    if (text === undefined) return root.endJob(job, "not changed: " + path + ": " + root.readProblem(r ? r.code : -1, root.userFileCap))
    if (text === null && line) return root.endJob(job, "not changed: there's no " + path)
    if (text !== null && !root.roundTrips(r.size, text)) {
      if (job.unasked) root.oldLineFailed(path + " holds bytes Tracery can't write back as they were (a byte-order mark, or text that isn't UTF-8), so it's left")
      return root.endJob(job, "not changed: " + path + " holds bytes Tracery can't write back as they were (a byte-order mark, or text that isn't UTF-8)" + (line ? "; add or remove the lines by hand (omarchy-shell tracery line text prints them)" : ""))
    }
    var result = line ? (job.on ? StartupLine.add(text) : StartupLine.remove(text)) : (job.on ? MenuRow.add(text) : MenuRow.remove(text))
    if (job.unasked && (!result.ok || !result.updated)) return root.endJob(job, "")
    if (!result.ok) return root.endJob(job, "not changed: " + path + ": " + result.why)
    if (!result.changed) return root.endJob(job, job.on ? "already there" : "not there")
    if (Settings.overCap(result.text, root.userFileCap)) {
      if (job.unasked) root.oldLineFailed(path + " would be over " + (root.userFileCap / 1048576) + " MB with this version's line, so it's left")
      return root.endJob(job, "not changed: " + path + " would be over " + (root.userFileCap / 1048576) + " MB")
    }
    job.text = text
    job.newText = result.text
    job.read = root.readOf(r)
    job.updated = result.updated === true
    root.jobBackup(job)
  }
  // A copy of the file as it was goes to the backups first (none when there
  // was no file); Tracery's own update falls back on the private runtime
  // folder, else makes no change.
  function jobBackup(job) {
    var path = root.jobPath(job)
    if (job.text === null) return root.jobLook(job)
    var name = job.kind === "line" ? "looknfeel.lua" : "omarchy-menu.jsonc"
    if (!job.unasked) {
      root.backup(name, job.text, function(why) {
        if (why === "") root.jobLook(job)
        else root.endJob(job, "not changed: " + path + ": its backup couldn't be made (" + why + ")")
      })
      return
    }
    var inRunDir = function() {
      if (!root.runDirPrivate) {
        root.oldLineFailed("no copy of " + path + " could be kept first (Tracery's folders couldn't be used), so Tracery doesn't change it unasked")
        return root.endJob(job, "")
      }
      writer.put(root.runDir, "looknfeel.lua.before", job.text, function(code) {
        if (code === 0) {
          job.copied = "A copy of the file before is in Tracery's runtime folder until you log out."
          return root.jobLook(job)
        }
        if (code === 3 || code === 4) root.recheckRunDir("")
        root.oldLineFailed("no copy of " + path + " could be kept first (Tracery's folders couldn't be used), so Tracery doesn't change it unasked")
        root.endJob(job, "")
      })
    }
    if (!root.statePrivate) return inRunDir()
    root.backup(name, job.text, function(why) {
      if (why !== "") return inRunDir()
      job.copied = "A copy of the file before is in Tracery's backups folder."
      root.jobLook(job)
    })
  }
  // For the line the panel changes, look.lua first: the look Hyprland took
  // last, for the line as it will be. Tracery's own update hands it none
  // until the swap is in (an old line must never get one): the reload the
  // swap sets off goes in by eval, and the new block has the look from the
  // next.
  function jobLook(job) {
    if (job.kind === "line" && !job.unasked) root.writeLookFile(root.lastGoodLook, true, function() { root.jobSwap(job) })
    else root.jobSwap(job)
  }
  function jobSwap(job) {
    job.nonce = "run" + Date.now() + "-" + (++root.swapRuns)
    writer.swap(root.jobPath(job), job.read, job.newText, job.nonce, root.userFileCap, false, function(code, out) {
      filesReader.read([root.jobPath(job)], function(results) { root.jobJudged(job, code, out, results ? results[0] : null) }, { cap: root.userFileCap })
    })
  }
  // Decided from the disk (the line's or row's state, and what the swap's
  // temp file holds if it's still there: the file as Tracery read it,
  // Tracery's own new text, or someone's save, kept and said where), the
  // exit code only giving the reason (tracery-write says what each means).
  function jobJudged(job, code, out, r) {
    var path = root.jobPath(job)
    var line = job.kind === "line"
    var now = root.fileText(r)
    if (line) root.takeLine(r)
    else root.takeMenu(r)
    var kept = root.keptBy(job.nonce, out, code)
    var keptNote = root.keptNote(kept)
    var other = kept.other
    if (job.unasked) {
      if (typeof now === "string" && StartupLine.state(now) === "ours") {
        root.oldLineWhy = keptNote === "" ? "" : "Tracery updated its line in " + path + keptNote
        root.lineAdded = job.newText
        root.writeLookFile(root.lastGoodLook, true)
        root.endJob(job, "")
        if (code === 8 && !other) return  // done already, by another copy of Tracery
        console.log("tracery: replaced an earlier release's startup line in " + path + keptNote)
        if (other) root.notify("Tracery updated looknfeel.lua, but another save needs a look", "A save another program made at the same moment is kept next to the file. Tracery's panel, or omarchy-shell tracery status, says where.")
        else root.notify("Tracery updated its line in looknfeel.lua", "The line an earlier Tracery added loaded your look without checks; this version's is in its place. " + job.copied)
        return
      }
      var why = now === null ? "there's no " + path + " any more"
        : now === undefined ? path + " couldn't be read after the swap"
        : code === 4 ? "this system's mv has no atomic exchange (coreutils 9.5 or later), so Tracery doesn't change " + path + " unasked: another program's save could be lost"
        : code === 9 ? "the filesystem holding " + path + " refused the atomic exchange, so Tracery doesn't change it unasked"
        : code === 8 ? path + " isn't byte for byte what Tracery read (saved again since), so it's left"
        : code === 10 ? path + " leads to another file than the one Tracery read (a link re-pointed, or the file replaced), so it's left"
        : code === 5 || code === 7 ? path + " changed while Tracery was updating it; that save was put back, and the old line left"
        : path + " couldn't be replaced (exit " + code + ")"
      root.oldLineFailed(why + keptNote)
      if (other) root.notify("Another save to looknfeel.lua needs a look", "A save another program made while Tracery tried to update its line is kept next to the file. Tracery's panel, or omarchy-shell tracery status, says where.")
      root.endJob(job, "")
      return
    }
    var state = typeof now !== "string" ? "" : line ? StartupLine.state(now) : MenuRow.state(now)
    if (state === (job.on ? "ours" : "none")) {
      if (line) {
        root.oldLineWhy = ""
        // Added: checked at Hyprland's next reload; if Hyprland then lists
        // an error in looknfeel.lua, that's said (lineAddedCheck).
        root.lineAdded = job.on ? job.newText : null
      }
      console.log("tracery: " + (line ? (job.on ? "added" : "removed") + " the startup line in " + path : "Omarchy menu: " + (job.on ? "added" : "removed") + " Appearance > Tracery"))
      if (other) root.notify("Another save to " + (line ? "looknfeel.lua" : "the Omarchy menu file") + " needs a look", "A save another program made while Tracery changed it is kept next to the file. omarchy-shell tracery status says where.")
      root.endJob(job, (job.on ? (job.updated ? "updated" : "added") : "removed") + keptNote)
      return
    }
    // Not changed: look.lua is put back for the line as it is (no look for
    // a block that isn't this version's).
    if (line) root.writeLookFile(root.lastGoodLook)
    var reason = now === undefined ? path + " couldn't be read after the change"
      : code === 4 || code === 9 ? "this system can't swap " + path + " atomically (" + (code === 4 ? "its mv has no atomic exchange: coreutils 9.5 or later" : "its filesystem refused the exchange") + "), and a plain replace could lose another program's save. " + (line ? "Add or remove the lines by hand (omarchy-shell tracery line text prints them)" : "Add or remove the row by hand")
      : code === 10 ? path + " leads to another file than the one read (a link re-pointed, or the file replaced), so nothing was written there; press again if you mean that one"
      : code === 0 || code === 5 || code === 7 || code === 8 ? path + " changed while Tracery was editing it; try again"
      : code === -1 ? path + " may not have been changed (the change didn't finish in time)"
      : path + " couldn't be saved (" + root.writeFailed + ")"
    console.warn("tracery: not changed: " + reason)
    if (other) root.notify("Another save to " + (line ? "looknfeel.lua" : "the Omarchy menu file") + " needs a look", "A save another program made while Tracery tried to change it is kept next to the file. omarchy-shell tracery status says where.")
    root.endJob(job, "not changed: " + reason + keptNote)
  }

  // The file as Tracery wrote it with the line just added, until a reload
  // shows looknfeel.lua still loads; null otherwise.
  property var lineAdded: null
  // After a reload with errors listed: when the line was just added, the
  // file is still exactly as Tracery wrote it (read afresh) and an error
  // names looknfeel.lua, the user is told how to take the line out (once).
  // The file is never put back by Tracery: reading it, comparing and
  // writing the old text could overwrite a save made in between. done(said).
  function lineAddedCheck(errors, done) {
    var added = root.lineAdded
    if (added === null) return done(false)
    root.lineAdded = null
    if (!errors.some(function(e) { return e.indexOf("looknfeel.lua") !== -1 })) return done(false)
    root.refreshLine(function() {
      if (root.lineText !== added) return done(false)
      console.warn("tracery: Hyprland lists an error in " + root.looknfeelPath + " since the startup line went in")
      root.notify("Hyprland lists an error in looknfeel.lua", "It came after Tracery's lines went in. To take them out, press Remove under \"Load with Hyprland\" in Tracery's panel, or run omarchy-shell tracery line remove.")
      done(true)
    })
  }

  // --- applying -----------------------------------------------------------

  // given: { look } when the caller has just read the record (a reload);
  // otherwise it's read here when the decision needs it.
  function applyLook(reason, given) {
    if (reason === "settings read") {
      // The user changed something: a fresh start for the loop guard, and
      // a look Hyprland refused earlier gets one more try.
      root.reloadedForApply = false
      root.failedCodes = Object.create(null)
      root.failedCount = 0
    }
    if (root.settings === null) {
      console.log("tracery: nothing to apply yet (" + reason + ")")
      root.lineFileOmarchysIfNothingApplied()
      return
    }
    // An empty look is skipped when nothing of Tracery's is in Hyprland,
    // which the record says: read it first, fresh.
    if (given === undefined && Generator.plan(root.settings, { leaves: root.leaves }).steps.length === 0) {
      root.readRecord(function(look) { root.sendLook(reason, look) })
      return
    }
    root.sendLook(reason, given === undefined ? undefined : given.look)
  }
  function sendLook(reason, look) {
    if (root.settings === null) return
    var empty = Generator.plan(root.settings, { leaves: root.leaves }).steps.length === 0
    var code = Generator.chunk(root.settings, { version: root.version, leaves: root.leaves })
    // An empty look (no tracery.json, or nothing set) when nothing of
    // Tracery's is in Hyprland: skip the eval, which would only empty
    // Hyprland's list of config errors. Nothing is there
    // when the last look applied was empty, or when the record says no
    // Tracery set anything in this session (none, or "applied 0"); a record
    // that couldn't be read isn't "nothing". When an earlier copy left a
    // look, the record says so and the eval takes it off.
    if (empty && root.nothingInHyprland(look)) {
      console.log("tracery: nothing to apply (" + reason + ")")
      root.applyState = "applied"
      root.statusText = "nothing to apply"
      // The line's file says the same, so it never loads a look from an
      // earlier session.
      root.lastGoodLook = Generator.lookFile(root.settings, { version: root.version, leaves: root.leaves })
      root.writeLookFile(root.lastGoodLook)
      return
    }
    var standIn = false
    if (root.failedCodes[code]) {
      if (root.lastGoodCode === "" || root.failedCodes[root.lastGoodCode]) {
        console.log("tracery: not applying a look Hyprland refused (" + reason + ")")
        return
      }
      code = root.lastGoodCode
      // (Not known to be empty: a later reload never skips it.)
      empty = false
      standIn = true
      reason += ", the last look that worked"
    }
    // The look goes to Hyprland as a file in this Hyprland's runtime folder,
    // and Hyprland runs it: only once that folder is known to be private
    // (checked at start), never anywhere else.
    if (!root.runDirChecked) {
      root.applyAfterRunDir = reason
      return
    }
    if (!root.runDirPrivate) {
      root.runDirRefused()
      return
    }
    var lookText = standIn ? root.lastGoodLook : Generator.lookFile(root.settings, { version: root.version, leaves: root.leaves })
    root.send({ kind: "apply", code: code, look: lookText, empty: empty, label: "applying (" + reason + ")" })
  }

  // One hyprctl at a time; a request made meanwhile waits, and only the
  // latest waiting one runs. Each runs under `timeout -k`, its output capped
  // where it's made, the deadline around the whole pipeline.
  property var running: null
  property var queued: null
  // Exits still owed by a hyprctl its watchdog gave up on.
  property int hyprctlStale: 0
  readonly property int replyCap: 65536
  function send(request) {
    if (root.running !== null) {
      root.queued = request
      return
    }
    root.running = request
    if (request.label) console.log("tracery: " + request.label)
    if (request.kind === "apply") {
      // The look goes to Hyprland as a file it loads, never as an argument
      // (every account can read a process's arguments in /proc, and app
      // classes are in the look): written into this Hyprland's own runtime
      // folder ($XDG_RUNTIME_DIR is private) in this slot, just before the
      // eval. One hyprctl at a time, so it isn't rewritten while Hyprland
      // reads it.
      writer.put(root.runDir, "apply.lua", request.code, function(code) { root.applyFileWritten(request, code) })
      return
    }
    if (request.kind === "reload" && typeof request.lookText === "string") {
      // A reload to take things off: the startup line's file is emptied
      // first, in this slot, and the reload goes only once it's in place,
      // so the line can't load the old look back; the new look then goes in
      // by eval on a clean state, and into the file on its "ok".
      root.lastGoodLook = request.lookText
      // Hyprland has nothing of Tracery's after this reload: no earlier
      // look stands in if the new one is refused.
      root.lastGoodCode = ""
      root.writeLookFile(request.lookText, false, function() { root.startHyprctl(request) })
      return
    }
    root.startHyprctl(request)
  }
  function applyFileWritten(request, code) {
    if (code === 0) {
      root.startHyprctl(request)
      return
    }
    root.running = null
    if (code === 3 || code === 4) {
      // Not the folder checked any more (deleted, or swapped): checked
      // again, and the apply made after (a queued apply waits for that too).
      console.warn("tracery: " + root.runDir + " changed since it was checked; checking it again")
      root.recheckRunDir("the runtime folder checked again")
      var waiting = root.queued
      root.queued = null
      if (waiting && waiting.kind !== "apply") root.send(waiting)
      return
    }
    root.applyState = "error"
    root.statusText = "couldn't write the look for Hyprland to " + root.applyPath + " (" + (code === -1 ? "the write didn't finish in time" : root.writeFailed) + ")"
    console.warn("tracery: " + root.statusText)
    root.notifyOnce("apply file", "Tracery couldn't apply your look", root.statusText + ".")
    root.sendNext()
  }
  function startHyprctl(request) {
    // (The reload's own deadline is longer: its guard asks Hyprland first.)
    if (request.kind === "reload") {
      hyprctl.command = ["timeout", "-k", "1", "10", "sh", "-c", "set -o pipefail; { " + root.guardedReload + "; } | head -c " + (root.replyCap + 1), "sh"]
      root.reloadPending = true
    } else if (request.kind === "apply") {
      hyprctl.command = ["timeout", "-k", "1", "5", "sh", "-c", "set -o pipefail; hyprctl \"$@\" | head -c " + (root.replyCap + 1), "sh", "eval", Generator.evalFile(root.applyPath)]
    } else {
      hyprctl.command = ["timeout", "-k", "1", "5", "sh", "-c", "set -o pipefail; hyprctl \"$@\" | head -c " + (root.replyCap + 1), "sh", "animations", "-j"]
    }
    hyprctl.running = true
    sendWatchdog.interval = request.kind === "reload" ? 13000 : 8000
    sendWatchdog.restart()
  }
  function sendNext() {
    if (root.queued && root.running === null) {
      var next = root.queued
      root.queued = null
      root.send(next)
    }
  }
  // A hyprctl that couldn't start sends no "exited" (Quickshell): after the
  // deadline and the kill it counts as a failed request, one still running
  // is stopped, and the queue moves on.
  Timer {
    id: sendWatchdog
    interval: 8000
    onTriggered: {
      if (root.running === null) return
      var stuck = hyprctl.running
      if (stuck) {
        root.hyprctlStale++
        hyprctl.running = false
      }
      var request = root.running
      root.running = null
      root.handleReply(request, stuck ? "" : "couldn't start hyprctl", stuck ? 124 : 127)
      root.sendNext()
    }
  }

  // Omarchy's reload guard (omarchy-hyprland-reload-guard) switches
  // Hyprland's auto-reload off around package transactions, and leaves it
  // off when an update replaced Hyprland's binary under the running
  // compositor (which would error on the new config). Tracery never reloads
  // past it, nor past a user who turned auto-reload off: "held" instead,
  // and the next reload Hyprland does finishes the job. (Run inside the
  // reload's own deadline, and the teardown's.)
  readonly property string reloadHeld:
    "[ -e \"${OMARCHY_HYPRLAND_RELOAD_GUARD_STATE_DIR:-/run/omarchy/hyprland-reload-guard}/${HYPRLAND_INSTANCE_SIGNATURE:-none}\" ] && exit 0; "
    + "v=$(timeout -k 1 3 hyprctl -j getoption misc:disable_autoreload 2>/dev/null | jq -r .bool 2>/dev/null); "
    // Only a clear "false" lets a reload through: no answer counts as held.
    + "[ \"$v\" = false ] && exit 1; exit 0"
  readonly property string guardedReload:
    "if sh -c '" + root.reloadHeld.replace(/'/g, "'\\''") + "'; then echo held; exit 0; fi; exec timeout -k 1 5 hyprctl reload"

  // What Hyprland loaded, as the chunk recorded it on its last run (by
  // eval or by the startup line) in $XDG_RUNTIME_DIR/tracery/<instance>/state:
  //   <by> <sig> <keys> <events> <time> <ok|error>
  //   <the status in words>
  // (events: how many reload events a Lua state with the line's look has
  // seen, counted on across loads; see judgeReload.)
  // Read from there rather than asked with `hyprctl repl` (every repl
  // empties Hyprland's list of config errors). Every question about what's
  // in Hyprland is answered from it: done(look) with { by, sig, keys,
  // events, time, ok, status }; null when there's no record (none yet this
  // session: the runtime folder is usually new at each login); undefined
  // when it couldn't be read, or isn't a record: unknown, which is never
  // taken for "nothing in Hyprland". Reads run in the order asked: a read
  // asked for after something happened never finds the record from before
  // it.
  function parseRecord(text) {
    var lines = String(text || "").split("\n")
    var f = /^(plugin|line) (\S+) (\d+) (\d+) (\d+) (ok|error)$/.exec(lines[0])
    if (!f) return undefined
    return { by: f[1], sig: f[2], keys: parseInt(f[3], 10), events: parseInt(f[4], 10), time: parseInt(f[5], 10), ok: f[6] === "ok", status: (lines[1] || "").trim() }
  }
  function readRecord(done) {
    if (root.runDir === "") return done(null)
    runReader.read([root.runDir + "/state"], function(results) {
      var r = results ? results[0] : null
      done(!r ? undefined : r.code === 3 ? null : r.code === 0 ? root.parseRecord(r.text) : undefined)
    }, { cap: root.runCap })
  }
  // Nothing of Tracery's in Hyprland by the record: none, or a look that
  // set nothing (keys 0, maybe with things stood down). Unknown isn't
  // nothing.
  function nothingInHyprland(look) {
    return look === null || (look !== undefined && look.keys === 0)
  }

  Process {
    id: hyprctl
    stdout: StdioCollector { id: hyprctlOut }
    onExited: function(exitCode) {
      if (root.hyprctlStale > 0) {
        root.hyprctlStale--
        return
      }
      sendWatchdog.stop()
      var request = root.running
      root.running = null
      var reply = String(hyprctlOut.text || "")
      // Past the cap: no answer.
      if (reply.length > root.replyCap) {
        reply = ""
        exitCode = 124
      }
      if (request) root.handleReply(request, reply.trim(), exitCode)
      if (!hyprctl.running) root.sendNext()
    }
  }

  // An answer counts only from a run that ended as hyprctl ends a whole
  // one: 0 with "ok" (or the guard's "held"), 7 with "error: ..." (hyprctl's
  // own code for Hyprland's error reply). A run that printed and then
  // failed or ran out of time is a failed run, whatever it printed.
  function handleReply(request, reply, exitCode) {
    if (request.kind === "leaves") {
      root.leaves = exitCode === 0 ? root.parseLeaves(reply) : null
      if (root.leaves === null) console.warn("tracery: couldn't read Hyprland's animation leaves; assuming all")
      return
    }
    if (request.kind === "reload") {
      if (exitCode === 0 && reply === "held") {
        root.reloadPending = false
        root.applyState = "waiting"
        root.statusText = "Hyprland's reloads are held (an Omarchy update, or auto-reload switched off): the change finishes at Hyprland's next reload"
        console.log("tracery: " + root.statusText)
        heldNotice.restart()
        return
      }
      if (exitCode === 0 && reply === "ok") return
      // The reload didn't happen: Hyprland keeps what Tracery wanted off.
      root.reloadPending = false
      root.applyState = "error"
      root.statusText = "Hyprland didn't reload (" + (exitCode === 124 ? "no answer" : "exit " + exitCode + (reply ? ": " + reply : "")) + ")"
      console.warn("tracery: " + root.statusText)
      root.notifyOnce("reload " + root.statusText, "Tracery couldn't take part of your look off",
        "Hyprland didn't reload (" + (exitCode === 124 ? "no answer" : "exit " + exitCode) + "). It stays until Hyprland reloads (save any file in ~/.config/hypr, or log out and in).")
      return
    }
    // apply
    if (exitCode === 0 && reply === "ok") {
      root.applyState = "applied"
      root.lastGoodCode = request.code
      root.lastGoodLook = request.look || ""
      root.writeLookFile(root.lastGoodLook)
      root.reloadedForApply = false
      root.unreachable = 0
      root.forgetNotices("apply ")
      root.readRecord(root.takeStatus)
      return
    }
    if (exitCode === 7 && reply === "error: tracery: reload needed") {
      if (root.reloadedForApply) {
        // Reloading again would only loop. Nothing was applied (the chunk
        // stops before changing anything) and the look itself isn't at
        // fault, so it isn't marked as refused: the next config reload
        // tries once more.
        var stuck = "Hyprland still had Tracery's earlier look after a reload"
        root.applyState = "error"
        root.statusText = stuck
        console.warn("tracery: " + stuck)
        root.notifyOnce("apply " + stuck, "Tracery couldn't apply your look", stuck + ".")
        return
      }
      root.reloadedForApply = true
      root.send({ kind: "reload", label: "reloading Hyprland to take off what the new look doesn't set",
        lookText: Generator.lookFile(Settings.defaults(), { version: root.version, leaves: root.leaves }) })
      return
    }
    if (exitCode !== 7 || reply.indexOf("error:") !== 0) {
      // No answer at all (no Hyprland, or it hung): not the look's fault.
      // One is passing; three in a row are said, once.
      root.applyState = "error"
      root.statusText = exitCode === 124 ? "Hyprland didn't answer" : "hyprctl failed (exit " + exitCode + ")" + (reply ? ": " + reply : "")
      console.warn("tracery: " + root.statusText)
      root.unreachable++
      if (root.unreachable >= 3) root.notifyOnce("apply unreachable", "Tracery can't reach Hyprland", (exitCode === 124 ? "Hyprland didn't answer" : "hyprctl failed (exit " + exitCode + ")") + ". Your look isn't applied.")
      return
    }
    root.fail(request, reply)
  }

  // The chunk's own summary, from the record it writes (read after the
  // "ok"); and part of the look this Hyprland doesn't have, said once.
  function takeStatus(look) {
    // A count below the ones taken: the record was started again (its
    // folder emptied); count on from there.
    if (look && look.events < root.seenEvents) root.seenEvents = look.events
    root.statusText = look && look.status !== "" ? look.status : "applied"
    console.log("tracery: " + root.statusText)
    var at = root.statusText.indexOf("not in this Hyprland: ")
    if (at >= 0) {
      // Only the list of what was left out (Tracery's own names): a step
      // that failed in the same apply adds ", failed: ..." with Hyprland's
      // message, which stays in the status, never in a notification.
      var what = root.statusText.slice(at + 22).split(", failed: ")[0]
      root.notifyOnce("missing " + what, "Part of your look isn't in this Hyprland", "Tracery left out: " + what + ". The rest is applied.")
    }
  }

  // Hyprland refused the look (an option it doesn't know, a Lua error):
  // remember it, say so once, and reload so nothing half-applied stays.
  // The configreloaded that follows applies the last good look, if any.
  function fail(request, why) {
    if (root.failedCount > 50) {
      root.failedCodes = Object.create(null)
      root.failedCount = 0
    }
    root.failedCodes[request.code] = true
    root.failedCount++
    if (request.code === root.lastGoodCode) root.lastGoodCode = ""
    root.applyState = "error"
    root.statusText = why
    console.warn("tracery: Hyprland refused the look: " + why)
    var meanwhile = root.lastGoodCode !== "" ? "The last look that worked is shown meanwhile." : "Omarchy's look is shown meanwhile."
    root.notifyOnce("apply " + why, "Tracery couldn't apply your look", "Hyprland refused part of it (Tracery's panel, or omarchy-shell tracery status, has Hyprland's message).\n" + meanwhile)
    root.send({ kind: "reload", label: "reloading Hyprland to undo the part that applied" })
  }

  // A held reload that lasts two minutes (auto-reload switched off for good,
  // or an update that replaced Hyprland) is said once.
  Timer {
    id: heldNotice
    // Two minutes (tests shorten it).
    interval: {
      var n = parseInt(Quickshell.env("TRACERY_HELD_NOTICE_MS") || "", 10)
      return isFinite(n) && n > 0 ? n : 120000
    }
    onTriggered: if (root.applyState === "waiting") root.notifyOnce("held", "Tracery is waiting for Hyprland to reload",
      "Part of your look waits for Hyprland's next reload: its auto-reload is off (Omarchy switches it off during an update, or you did), so saving a file won't do it. It finishes when Omarchy's update ends, at your next login, or with hyprctl reload.")
  }

  // A notification, once per `key` until forgetNotices clears it.
  // Marked said at once (a second ask while the first waits isn't sent),
  // and forgotten again when it didn't get through (the runner dropped it,
  // or notify-send failed), so it's said at its next occasion.
  function notifyOnce(key, title, body) {
    if (Registry.notified[key]) return
    Registry.notified[key] = true
    root.notify(title, body, function(ok) { if (!ok) delete Registry.notified[key] })
  }
  function forgetNotices(prefix) {
    var kept = Object.create(null)
    for (var key in Registry.notified) if (key.indexOf(prefix) !== 0) kept[key] = Registry.notified[key]
    Registry.notified = kept
  }

  // `hyprctl animations -j`: [[{ name, ... }, ...], [beziers]]. Returns the
  // leaf names, or null if the reply isn't that.
  function parseLeaves(text) {
    try {
      var data = JSON.parse(text)
      if (!Array.isArray(data) || !Array.isArray(data[0])) return null
      var names = []
      for (var i = 0; i < data[0].length; i++) {
        var name = data[0][i] && data[0][i].name
        if (typeof name === "string" && /^[A-Za-z_][A-Za-z0-9_]*$/.test(name)) names.push(name)
      }
      return names.length > 0 ? names : null
    } catch (error) {
      return null
    }
  }

  // Notifications carry Tracery's own words only, never text from outside
  // (Hyprland's or hyprctl's messages, settings values, app classes): a
  // notification is a process argument, which every account can read in
  // /proc. The details are in the status (the panel, `status`). One at a
  // time, each under a deadline.
  function notify(title, body, done) {
    notices.run(["notify-send", "-a", "Tracery", title, body], { deadline: 5, done: done || null })
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event) root.hyprEvent(String(event.name))
    }
  }
  // How many of the record's reload events this service has taken (one
  // per configreloaded; all of them at its start). See judgeReload.
  property int seenEvents: 0
  // Whether the record's counts from before this copy started are taken
  // (its first read of the record). Until then, no event is taken for the
  // line's.
  property bool countsTaken: false
  function takeCounts(look) {
    if (root.countsTaken || look === undefined) return
    root.seenEvents = look ? look.events : 0
    root.countsTaken = true
  }
  // Hyprland's events (by name; the test calls this too).
  function hyprEvent(name) {
    if (name === "configreloaded") root.configReloaded()
    // A window floated, or opened (on a floating workspace it may be the
    // first, and an empty workspace floated at runtime sends nothing):
    // check the shadow once things settle.
    else if ((name === "changefloatingmode" || name === "openwindow") && root.stylesShadow()) floatingChanged.restart()
  }

  // Omarchy sets up floating workspaces' shadow the first time one floats
  // in a Lua state (workspace-modes.lua, set_up_floating). Super + L does
  // that at runtime, without a reload, and its values replace Tracery's: so
  // when Tracery styles the shadow, it applies again once the windows have
  // settled (in place: the same keys).
  function stylesShadow() {
    return root.settings !== null && !!root.settings.floating && !!root.settings.floating.shadow && root.settings.floating.shadow.enabled === true
  }
  Timer {
    id: floatingChanged
    interval: 300
    onTriggered: {
      if (shadowCheck.running) shadowCheck.again = true
      else shadowCheck.running = true
    }
  }
  // The live shadow (getoption, which leaves Hyprland's config errors
  // alone) against the one the chunk recorded setting (size, power and
  // colours, as Hyprland read them back, in `shadow` beside the record).
  // Applies again only when they differ: Omarchy's floating set-up
  // replaced them. No record (the look doesn't style the shadow, or that
  // step stood down or is missing): nothing to compare. No answer from
  // Hyprland: nothing done.
  // "range|power|gradient" from the batch's answer ("" parts when missing).
  function shadowLive(text) {
    var got = {}
    var parts = String(text).split(/\n\s*\n/)
    for (var i = 0; i < parts.length; i++) {
      var o = null
      try { o = JSON.parse(parts[i]) } catch (error) { o = null }
      if (o !== null && typeof o === "object" && typeof o.option === "string") got[o.option] = o
    }
    var range = got["decoration:shadow:range"], power = got["decoration:shadow:render_power"], color = got["decoration:shadow:color"]
    return (range && typeof range.int === "number" ? range.int : "") + "|" + (power && typeof power.int === "number" ? power.int : "")
      + "|" + (color && typeof color.gradient === "string" ? color.gradient : "")
  }
  function shadowReplaced(live, record) {
    var rec = String(record || "").trim().split(" ")
    if (rec.length < 2 || rec[0] === "") return false
    var parts = String(live).trim().split("|")
    if (parts.length < 3 || parts[0] === "" || parts[1] === "") return false
    if (parts[0] !== rec[0] || parts[1] !== rec[1]) return true
    if (rec.length < 3 || rec[2] === "") return false
    var colors = parts[2].toLowerCase().split(/\s+/)
      .filter(function(t) { return t !== "" && !/deg$/.test(t) })
      .map(function(t) { return t.replace(/^0x/, "") }).join(",")
    return colors !== "" && colors !== rec[2]
  }
  Process {
    id: shadowCheck
    // One hyprctl for all three (its answer: three JSON objects, apart by
    // blank lines), its output capped.
    command: ["timeout", "-k", "1", "2", "sh", "-c", "set -o pipefail; hyprctl --batch \"$1\" | head -c " + (root.replyCap + 1), "sh",
      "j/getoption decoration:shadow:range;j/getoption decoration:shadow:render_power;j/getoption decoration:shadow:color"]
    stdout: StdioCollector { id: shadowOut }
    // A window that floated while this check ran is checked by one more.
    property bool again: false
    onExited: function(exitCode, exitStatus) {
      if (shadowCheck.again) {
        shadowCheck.again = false
        floatingChanged.restart()
      }
      // Only a run that finished: one that printed and then failed is a
      // failed one, whatever it printed.
      if (exitCode !== 0 || exitStatus !== 0) return
      var live = String(shadowOut.text || "")
      if (!root.stylesShadow() || live.length > root.replyCap || root.runDir === "") return
      runReader.read([root.runDir + "/shadow"], function(results) {
        var r = results ? results[0] : null
        if (!r || r.code !== 0 || !root.stylesShadow()) return
        if (root.shadowReplaced(root.shadowLive(live), r.text)) root.applyLook("Omarchy's floating set-up replaced the shadow")
      }, { cap: root.runCap })
    }
  }

  // Was the look in Hyprland at this reload? Hyprland ends every config
  // load with its config.reloaded Lua event and then this event; a Lua
  // state with the startup line's look counts those Lua events in the
  // record. So each event takes one count: a count ahead of the ones
  // taken means the line's state saw it (the line ran in this reload, or
  // Hyprland refused the config and kept that state). None ahead means no
  // state with the line saw it (the config failed before the line, or
  // there's no line). One reload can post several events (one that loads
  // or unloads a Hyprland plugin, as a saved floating workspace does with
  // Omarchy's titlebars, loads the config again and posts up to four),
  // all after its last load: counting takes each. No clocks.
  // Each event is judged with a read of the record asked for after it
  // arrived (the line writes the record while Hyprland loads the config,
  // just before the event: a read from before the event could predate that
  // write). Events that come while such a read is out wait for the next.
  property int reloadEvents: 0
  property int reloadsJudged: 0
  property bool reloadReadOut: false
  function configReloaded() {
    root.reloadEvents++
    // tracery.json's last read didn't finish (twice, a busy login): read
    // again now rather than wait for a change to it.
    if (root.settingsCode === -1) root.readSettings()
    root.judgeReloads()
  }
  function judgeReloads() {
    if (root.reloadReadOut || root.reloadsJudged >= root.reloadEvents) return
    root.reloadReadOut = true
    var upTo = root.reloadEvents
    root.readRecord(function(look) {
      // looknfeel.lua read too, after the events, when an event's decision
      // needs the line's state (no count ahead for it).
      var seen = root.seenEvents
      var needLine = false
      for (var k = root.reloadsJudged; k < upTo; k++) {
        if (root.countsTaken && look && look.events > seen) seen++
        else needLine = true
      }
      var judge = function() {
        root.reloadReadOut = false
        while (root.reloadsJudged < upTo) {
          root.reloadsJudged++
          root.judgeReload(look)
        }
        root.judgeReloads()
      }
      if (needLine) root.refreshLine(judge)
      else judge()
    })
  }
  function judgeReload(look) {
    // A reload Tracery didn't ask for makes the loop guard's premise fresh.
    if (root.reloadPending) root.reloadPending = false
    else root.reloadedForApply = false
    // The counts from before this copy (taken now, if the first read of the
    // record failed): this event isn't the line's.
    var lineSaw = false
    if (!root.countsTaken) root.takeCounts(look)
    else lineSaw = !!look && look.events > root.seenEvents
    if (lineSaw) root.seenEvents++
    // The line ran: a line just added loads.
    if (lineSaw) root.lineAdded = null
    // The current look was in: nothing to send (no eval, so Hyprland's list
    // of config errors stays as it was).
    if (root.settings !== null && lineSaw && look.ok && look.sig === Generator.lookSig(root.settings, { version: root.version, leaves: root.leaves })) {
      console.log(look.by === "line" ? "tracery: the startup line loaded the look; nothing to send" : "tracery: Hyprland kept the look through this reload; nothing to send")
      root.applyState = "applied"
      root.reloadedForApply = false
      root.takeStatus(look)
      return
    }
    // The line is in place but no state with it saw this reload: the config
    // failed before the line (an error in a module, looknfeel.lua among
    // them, gives a new state without the look), or Hyprland refused the
    // config and kept a state the line never ran in. Hyprland lists the
    // error, and an eval would empty that list, which the line is there to
    // keep: with errors listed, Tracery waits for a reload that works (read
    // with `configerrors`, which leaves the list alone). When the line ran but
    // loaded another look (an emptied look.lua before a reload that takes
    // something away, say), the look goes in by eval, as without the line,
    // whatever else the list holds.
    // (Only the block as Tracery wrote it: one changed by hand, perhaps
    // commented out, may never run, and is treated as no line.)
    if (!lineSaw && root.lineState === "ours") {
      root.checkConfigErrors()
      return
    }
    root.applyLook("config reloaded", { look: look })
  }
  // Each list answers the reload it was asked for: one asked for while
  // another is out runs once that one ends, and an answer from before a
  // later reload was judged decides nothing.
  function checkConfigErrors() {
    if (configErrorsCheck.running || configErrorsWatchdog.running) {
      configErrorsCheck.again = true
      return
    }
    configErrorsCheck.again = false
    configErrorsCheck.forEvent = root.reloadsJudged
    configErrorsCheck.settled = false
    configErrorsCheck.running = true
    configErrorsWatchdog.restart()
  }
  readonly property int errorsCap: 262144
  property int errorsStale: 0
  Process {
    id: configErrorsCheck
    // Hyprland's error list quotes the user's config: capped where it's
    // made; past the cap, the list counts as unread.
    command: ["timeout", "-k", "1", "3", "sh", "-c", "set -o pipefail; hyprctl -j configerrors | head -c " + (root.errorsCap + 1), "sh"]
    stdout: StdioCollector { id: configErrorsOut }
    property bool settled: true
    property bool again: false
    property int forEvent: -1
    onExited: function(exitCode) {
      if (root.errorsStale > 0) {
        root.errorsStale--
        return
      }
      var text = String(configErrorsOut.text || "")
      root.configErrorsRead(text.length > root.errorsCap ? "" : text, exitCode !== 0 || text.length > root.errorsCap)
    }
  }
  // A hyprctl that can't start sends no "exited": after the deadline the
  // list counts as unread (as a hyprctl that timed out does), and one still
  // running is stopped.
  Timer {
    id: configErrorsWatchdog
    interval: 5000
    onTriggered: {
      if (configErrorsCheck.running) {
        root.errorsStale++
        configErrorsCheck.running = false
      }
      root.configErrorsRead("", true)
    }
  }
  // failed: the list couldn't be read (hyprctl failed, timed out or never
  // started, or its answer wasn't a list). The look is applied as when
  // it's empty, but a line just added stays to be checked at the next
  // reload: an unread list isn't proof looknfeel.lua loads.
  function configErrorsRead(text, failed) {
    if (configErrorsCheck.settled) return
    configErrorsCheck.settled = true
    configErrorsWatchdog.stop()
    if (configErrorsCheck.forEvent !== root.reloadsJudged) {
      if (configErrorsCheck.again) root.checkConfigErrors()
      return
    }
    var errors = []
    try {
      errors = JSON.parse(text).filter(function(e) { return typeof e === "string" && e.trim() !== "" })
    } catch (e) {
      errors = []
      failed = true
    }
    if (errors.length === 0) {
      if (!failed) root.lineAdded = null
      root.applyLook("config reloaded")
      return
    }
    root.lineAddedCheck(errors, function(lineBroke) {
      console.log("tracery: Hyprland's config has errors and the startup line didn't run; waiting for a reload that works")
      root.applyState = "waiting"
      root.statusText = lineBroke
        ? "Hyprland lists an error in looknfeel.lua since Tracery's lines went in (hyprctl configerrors): press Remove under Load with Hyprland, or run omarchy-shell tracery line remove; Tracery waits for a reload that works"
        : "Hyprland's config has errors (hyprctl configerrors), so the startup line didn't run: Tracery waits for a reload that works and leaves the errors listed"
    })
  }

  // Opens the panel through Omarchy's shell (a plugin may summon its own).
  function openPanel() {
    var id = (root.manifest && root.manifest.id) || "io.github.cwilliams5.tracery"
    return !!root.shell && typeof root.shell.summon === "function" && root.shell.summon(id, "{}") === true
  }

  // --- the optional top-bar widget (omarchy-plugin skill, optional-widget.md) --

  readonly property string pluginId: (root.manifest && root.manifest.id) || "io.github.cwilliams5.tracery"
  // Whether the icon shows (tracery.json "icon"; shown while unread).
  readonly property bool topBarIconShown: root.settings === null || root.settings.icon !== false
  // Live copies of the widget, counted by BarWidget.qml.
  property int widgetCopies: 0
  function widgetAdded() { root.widgetCopies++ }
  function widgetRemoved() { root.widgetCopies = Math.max(0, root.widgetCopies - 1) }

  // Shows or hides the icon. Showing it when no copy of the widget is on a
  // bar (dragged off) first puts it back, with Omarchy's own command, which
  // writes Omarchy's own file and only if the widget isn't there. Only ever
  // on a user's request.
  function setIcon(on, from) {
    return root.setSettings([["icon", on === true]], from, function(said) {
      // Back on the bar only once the setting is saved (a refused save would
      // put back a widget that stays hidden).
      if (on && root.widgetCopies === 0 && said.indexOf("not saved") !== 0) {
        console.log("tracery: putting the widget back on the top bar")
        notices.run(["omarchy-shell", "shell", "putBarWidget", root.pluginId, "{}"], { deadline: 10, keep: true })
      }
    }, true)
  }

  // shell.json's plugins list (read, never written): on an `omarchy plugin
  // add --enable` install Tracery isn't in it, and is enabled only through
  // the widget, so dragging the widget off the bar turns Tracery off. The
  // UI says so next to the icon switch. Unreadable: assume listed.
  property var shellPlugins: null
  readonly property bool onlyThroughWidget: {
    var list = root.shellPlugins
    if (!list || typeof list === "string" || typeof list.length !== "number") return false
    for (var i = 0; i < list.length; i++) {
      var entry = list[i]
      // Omarchy counts objects with an id only (services/PluginRegistry.qml
      // findEntryLocation): a plain string there enables nothing.
      var id = entry && typeof entry === "object" ? entry.id : ""
      if (id === root.pluginId) return false
    }
    return true
  }
  // Where Omarchy reads it (shell.qml userConfigPath), XDG_CONFIG_HOME or not.
  readonly property string shellJsonPath: root.home === "" ? "" : root.home + "/.config/omarchy/shell.json"
  FileView {
    id: shellWatch
    path: root.shellJsonPath
    preload: false
    watchChanges: true
    printErrors: false
    onFileChanged: root.readShellJson()
  }
  property int shellCode: -2
  function readShellJson() {
    if (root.shellJsonPath === "") return
    filesReader.read([root.shellJsonPath], function(results) {
      var r = results ? results[0] : null
      var code = r ? r.code : -1
      if (code !== root.shellCode) {
        if (root.shellCode !== -2) root.repoint(shellWatch)
        root.shellCode = code
      }
      var config = null
      try {
        config = r && r.code === 0 ? JSON.parse(r.text) : null
      } catch (error) {
        config = null
      }
      root.shellPlugins = config && typeof config === "object" && !Array.isArray(config) ? config.plugins : null
    }, { cap: root.shellCap, key: "shell" })
  }

  // --- "Tracery is running", for the Omarchy menu row's when: ----------------

  // A marker in $XDG_RUNTIME_DIR while this service runs (the menu row hides
  // itself without it). Each instance writes its own token and removes the
  // marker only if it still holds that token, so on a shell restart the old
  // instance can't remove the new one's marker, whichever runs first.
  // The folder is this Hyprland's own (tracery/<HYPRLAND_INSTANCE_SIGNATURE>,
  // as the chunk and the startup line work it out): another Hyprland of the
  // same user, a nested one or another login, keeps its marker, record and
  // lock apart from this one's.
  readonly property string instance: /^[A-Za-z0-9_]+$/.test(Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "") ? Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") : ""
  // The look as Hyprland loads it for `hyprctl eval` (send()).
  readonly property string applyPath: root.runDir === "" ? "" : root.runDir + "/apply.lua"
  // $XDG_RUNTIME_DIR/tracery/<instance>: no other place. Hyprland won't
  // start without XDG_RUNTIME_DIR; without it, Tracery applies nothing.
  readonly property string runtimeBase: root.absEnv("XDG_RUNTIME_DIR")
  readonly property string runDir: root.runtimeBase === "" ? "" : root.runtimeBase + "/tracery" + (root.instance !== "" ? "/" + root.instance : "")
  readonly property string runToken: String(Date.now()) + "-" + Math.floor(Math.random() * 1e9)
  // The marker holds the token and the shell's own pid, so the startup line
  // can tell a running shell from a marker a crashed one left. The check
  // runs under `timeout -k`, so the shell is its parent's parent: its pid is
  // the parent field of /proc/$PPID/stat, once that process is known to be
  // timeout.
  // The runtime folder is made and checked at start: $XDG_RUNTIME_DIR, its
  // tracery folder and this Hyprland's folder in it must each be a real
  // folder (not a link), owned by the user, 0700, before anything Hyprland
  // runs is written there (apply.lua, look.lua: tracery-write checks the
  // folder again at every write, and writes them 0600) and before the marker
  // goes in. Then the marker, under the folder's lock, as the teardown's
  // read-then-remove: in a plugin reload the old copy's teardown and the new
  // copy's start run together.
  property bool runDirChecked: false
  property bool runDirPrivate: false
  property string applyAfterRunDir: ""
  // A check asked for while one runs: run once more after it. Exits still
  // owed by a run its watchdog gave up on.
  property bool markAgain: false
  property int markStale: 0
  Process {
    id: markProc
    command: ["timeout", "-k", "1", "5", "sh", "-c", "umask 077; [ -n \"$1\" ] && [ -n \"$3\" ] || exit 3; "
      + root.privFunction
      + "own \"$3\" || exit 4; priv \"$3/tracery\" || exit 4; [ \"$1\" = \"$3/tracery\" ] || priv \"$1\" || exit 4; "
      // A linked lock or marker would take the writes below elsewhere.
      + "{ [ -L \"$1/lock\" ] || [ -L \"$1/running\" ]; } && exit 4; "
      // The shell's pid: timeout's parent.
      + "read -r _ c _ s _ < \"/proc/$PPID/stat\" && [ \"$c\" = \"(timeout)\" ] || exit 5; "
      // The marker only under the lock (a teardown reads and removes it under
      // the same lock): no lock within 2 s, no marker, and that's said.
      + "{ command exec 9>\"$1/lock\"; } 2>/dev/null && flock -w 2 9 || exit 6; printf '%s %s\\n' \"$2\" \"$s\" > \"$1/running\" || exit 4",
      "sh", root.runDir, root.runToken, root.runtimeBase]
    onExited: function(exitCode, exitStatus) {
      if (root.markStale > 0) {
        root.markStale--
        return
      }
      if (root.markAgain) {
        root.markAgain = false
        Qt.callLater(root.markRunning)
        return
      }
      root.runDirSettled(exitCode === 0 && exitStatus === 0, exitCode)
    }
  }
  // A check that can't start sends no "exited": settled as failed, and one
  // still running stopped.
  Timer {
    id: runDirWatchdog
    interval: 8000
    onTriggered: {
      if (markProc.running) {
        root.markStale++
        markProc.running = false
      }
      root.markAgain = false
      root.runDirSettled(false)
    }
  }
  function markRunning() {
    root.runDirChecked = false
    root.runDirPrivate = false
    if (markProc.running) {
      root.markAgain = true
      return
    }
    markProc.running = true
    runDirWatchdog.restart()
  }
  // The runtime folder again (a write found it gone or swapped since its
  // check): checked, the marker put back, then `reason`'s apply made.
  function recheckRunDir(reason) {
    if (reason) root.applyAfterRunDir = reason
    root.markRunning()
  }
  // Whether the folder ever passed its check in this copy: the teardown
  // runs only then (one that fails a re-check later is handled by the
  // teardown's own check: Hyprland asked, the folder left alone).
  property bool runDirEverPrivate: false
  function runDirSettled(ok, code) {
    if (root.runDirChecked) return
    root.runDirChecked = true
    root.runDirPrivate = ok
    if (ok) root.runDirEverPrivate = true
    runDirWatchdog.stop()
    root.updateOldLine()
    if (!ok) {
      root.runDirRefused(code)
      return
    }
    var text = root.lookPending
    root.lookPending = ""
    if (text !== "") root.putLook(text)
    var reason = root.applyAfterRunDir
    root.applyAfterRunDir = ""
    if (reason !== "") root.applyLook(reason)
  }
  // No private runtime folder: nothing is handed to Hyprland. Said once.
  function runDirRefused(code) {
    root.applyState = "error"
    root.statusText = root.runDir === ""
      ? "XDG_RUNTIME_DIR isn't set, so Tracery has no private folder to hand Hyprland your look from: nothing applied"
      : code === 6 ? "couldn't take the lock in " + root.runDir + " (another copy of Tracery holding it?): nothing applied"
      : root.runDir + " isn't private to you (a real folder, owner-only, 0700) or couldn't be made: nothing applied"
    console.warn("tracery: " + root.statusText)
    root.notifyOnce("rundir", "Tracery couldn't apply your look", root.statusText + ".")
  }

  // The plugin is going away (turned off, removed, the shell restarting or
  // quitting): if Hyprland has Tracery's look and the shell lives on,
  // reload it, which gives back every value
  // from the config files; and take the running marker away if it's still
  // this instance's. Fire and forget; this object is ending.
  // Only when something is applied (not just the global: an empty look, or
  // everything stood down, sets nothing), and never past Omarchy's reload
  // guard.
  // (A moment first: an apply this instance sent just before may still be
  // landing, and the check must see it.)
  // How long a teardown waits for a new Tracery to take over, in quarter
  // seconds: 3 s (a plugin reload takes well under 1). A shell restart can
  // take much longer (Omarchy's waits for the old shell to exit, then for
  // every plugin to load), so a teardown whose shell has exited doesn't
  // reload at all. Tests shorten it.
  readonly property int takeoverChecks: {
    var n = parseInt(Quickshell.env("TRACERY_TAKEOVER_CHECKS") || "", 10)
    return isFinite(n) && n >= 0 && n <= 120 ? n : 12
  }

  Component.onDestruction: {
    if (Registry.service === root) Registry.service = null
    root.stashUnsaved()
    root.undoOnTeardown()
  }
  function undoOnTeardown() {
    // A runtime folder that never passed its check: nothing was applied
    // from it, so there's nothing to undo, and nothing in it is touched.
    if (root.runDir === "" || !root.runDirEverPrivate) return
    // The one run that isn't a Process of the service's: it has to outlive
    // the service (Quickshell ends a Process's command with the Process).
    // Its own deadline ends it.
    Quickshell.execDetached(["timeout", "-k", "2", "60", "sh", "-c",
    // The folder checked again first, as at start (own), with no linked
    // lock or marker: only then is anything in it opened (ok). One that's
    // there but fails is touched no further, read or written (its files
    // may lead elsewhere), and Hyprland itself is asked below, as when
    // the folder is gone (gone: a new copy may make it again).
    root.ownFunction
    + "ok=; gone=; if own \"$1\" && [ ! -L \"$1/lock\" ] && [ ! -L \"$1/running\" ]; then ok=1; elif [ ! -e \"$1\" ] && [ ! -L \"$1\" ]; then gone=1; fi; "
    // The marker read and removed only under the lock: without it, it stays.
    + "t=; sp=; if [ -n \"$ok\" ] && { command exec 9>\"$1/lock\"; } 2>/dev/null && flock -w 2 9 2>/dev/null; then read -r t p < \"$1/running\" 2>/dev/null; [ \"$t\" = \"$2\" ] && { rm -f \"$1/running\"; sp=$p; }; fi; exec 9>&-; sleep 0.2; "
    // A new Tracery taking over (a shell restart, a plugin update: its own
    // marker, a new token) keeps the look: no reload, no flash of Omarchy's
    // look. Only when none comes is Tracery really off. (The marker read
    // only as a regular file in a folder that isn't a link.)
    + "taken() { t=; [ ! -L \"$1\" ] && [ -f \"$1/running\" ] && [ ! -L \"$1/running\" ] && read -r t p < \"$1/running\" 2>/dev/null; [ -n \"$t\" ] && [ \"$t\" != \"$2\" ]; }; "
    + "if [ -n \"$ok$gone\" ]; then n=0; while [ \"$n\" -lt \"$4\" ]; do taken \"$1\" \"$2\" && exit 0; sleep 0.25; n=$((n + 1)); done; fi; "
    // The shell itself has exited (a restart, a logout): no reload. The
    // next copy, if any, applies its own look; with none, the look goes at
    // Hyprland's next reload, as after a crash. Only a plugin turned off or
    // removed in a shell that lives on reloads.
    + "[ -n \"$sp\" ] && [ ! -d \"/proc/$sp\" ] && exit 0; "
    // Tracery is off in a shell that lives on (turned off or removed): the
    // files Hyprland would run go, so the startup line has nothing to load.
    // Not after a restart or a logout (the stop above): a new copy, slow to
    // start, keeps the look through the line, even one that can't read
    // tracery.json. Under the lock, checked once more, so a new copy's
    // marker can't come between the check and the removal (it writes its
    // marker under that lock, then its files).
    + "if [ -n \"$ok\" ] && own \"$1\" && [ ! -L \"$1/lock\" ]; then { command exec 9>\"$1/lock\"; } 2>/dev/null && flock -w 2 9 2>/dev/null && { taken \"$1\" \"$2\" && exit 0; rm -f -- \"$1/look.lua\" \"$1/apply.lua\"; }; exec 9>&-; fi; "
    // Nothing of Tracery's in Hyprland by the record (its keys field): no
    // repl at all, which would empty Hyprland's config errors. (No record
    // in the folder: nothing was applied this session. No folder at all,
    // removed under a running Tracery, or one that failed the check above:
    // unknown, so Hyprland is asked.)
    + "s=unknown; [ -n \"$ok\" ] && { s=; [ -f \"$1/state\" ] && [ ! -L \"$1/state\" ] && read -r by sig s rest < \"$1/state\" 2>/dev/null; }; case \"$s\" in \"\"|0) exit 0 ;; esac; "
    + "q='type(rawget(_G, \"tracery\")) == \"table\" and (tracery.loaded_by == \"plugin\" or tracery.loaded_by == \"line\") and #tracery.keys > 0'; "
    + "r=$(timeout -k 1 3 hyprctl repl \"$q\" 2>/dev/null | head -c 4096); "
    // No answer, or reloads held by Omarchy's guard: the look stays until
    // Hyprland's next reload, and that's said.
    + "case \"$r\" in true) ;; false) exit 0 ;; *) notify-send -a Tracery \"Tracery couldn't take its look off\" "
    + "\"Hyprland didn't answer. The look goes at its next reload (save any file in ~/.config/hypr, or log out and in).\"; exit 0 ;; esac; "
    // Reloads held: no reload could happen anyway, so a new copy (a shell
    // restarted by an update) gets longer to take over before anything is
    // said.
    + "sh -c \"$3\" && { n=0; while [ \"$n\" -lt $(($4 * 5)) ]; do taken \"$1\" \"$2\" && exit 0; sleep 0.25; n=$((n + 1)); done; "
    + "[ -n \"$sp\" ] && [ ! -d \"/proc/$sp\" ] && exit 0; "
    + "notify-send -a Tracery \"Tracery is off; its look stays for now\" "
    + "\"Hyprland's reloads are held (an Omarchy update, or auto-reload switched off), so the look goes at Hyprland's next reload.\"; exit 0; }; "
    + "timeout -k 1 3 hyprctl reload >/dev/null 2>&1; sleep 0.3; "
    // A reload Hyprland refused (a syntax error in its config) still
    // answers "ok" and keeps the old Lua state: said when the config has
    // errors after it, read with `configerrors`, which leaves the
    // list as it is (a repl would empty it).
    + "e=$(timeout -k 1 3 hyprctl -j configerrors 2>/dev/null | head -c 262145 | jq -r '.[]' 2>/dev/null | tr -d '[:space:]'); "
    + "[ -n \"$e\" ] && notify-send -a Tracery \"Tracery's look may still be on\" "
    + "\"Hyprland's config has errors (hyprctl configerrors): if it didn't reload, the look goes at its next reload that works.\"; exit 0",
    "sh", root.runDir, root.runToken, root.reloadHeld, String(root.takeoverChecks)])
  }

  Component.onCompleted: {
    console.log("tracery: started " + root.version)
    Registry.service = root
    root.sayRestartNeeded()
    // Reload events from before this copy started are never this copy's:
    // its first read of the record takes every count there is.
    root.readRecord(root.takeCounts)
    root.markRunning()
    // The state folder now, private, so a backup or a look's copy of one's
    // own settings never waits on it.
    root.checkStateFolder()
    root.takeUnsaved()
    root.readSettings()
    root.readShellJson()
    root.refreshLine()
    root.refreshMenu()
    root.send({ kind: "leaves" })
  }

  // --- commands: omarchy-shell tracery <fn> ---------------------------------
  //
  // A command that changes something answers "saving" ("adding",
  // "removing"), or a refusal Tracery can give at once; how it went is in
  // `status` (lastChange, and busy while changes are on their way).

  ShellIpc {
    target: "tracery"

    // What Tracery is doing, as JSON.
    function status(): string {
      return JSON.stringify({
        version: root.version,
        // The version installed, when the shell still runs this older one.
        restartNeeded: root.restartNeeded,
        state: root.applyState,
        status: root.statusText,
        // What the automatic update of an earlier release's startup line
        // left to say: why it wasn't replaced, or where a kept file is.
        startupLine: root.oldLineWhy,
        settingsFile: root.settingsPath,
        settingsProblem: root.settingsProblem,
        // Where another program's save to tracery.json, made at the same
        // moment as Tracery's, is kept ("" when there's none).
        settingsKept: root.settingsKept,
        // Changes still on their way, and how the last one went.
        busy: root.busy,
        // Changes shown and applied but not saved yet (saves are batched).
        unsaved: root.saveQueue.length,
        lastChange: root.lastChange,
        lineState: root.lineState,
        menuState: root.menuState,
        notes: root.notes,
        settings: root.settings
      }, null, 2)
    }

    // Applies the look again now (tracery.json read again first).
    function apply(): string {
      root.readSettings(function() { root.applyLook("asked to") })
      return "applying"
    }

    // Opens Tracery's panel (Panel.qml).
    function open(): string { return root.openPanel() ? "opened" : "couldn't open the panel" }

    // Wears a look: `omarchy-shell tracery look spring` (omarchy, spring,
    // glide, lively, calm).
    function look(id: string): string { return root.wearLook(id, "") }

    // The next look in that list, for a key that cycles.
    function nextLook(): string { return root.nextLook("") }

    // Tracery's top-bar icon: icon show, icon hide, or icon state
    // ("shown", "hidden"; ", off the bar" when no copy is on a bar).
    function icon(what: string): string {
      if (what === "show") return root.setIcon(true, "")
      if (what === "hide") return root.setIcon(false, "")
      if (what === "state") return (root.topBarIconShown ? "shown" : "hidden") + (root.widgetCopies === 0 ? ", off the bar" : "")
      return "icon show, icon hide or icon state"
    }

    // The opt-in Omarchy menu row, Appearance > Tracery: menu add, menu
    // remove, or menu state ("ours", "theirs", "none", "unreadable", as last
    // read; "checking" before the first read).
    function menu(what: string): string {
      if (what === "add") return root.setMenuRow(true, "")
      if (what === "remove") return root.setMenuRow(false, "")
      if (what === "state") return root.menuState
      return "menu add, menu remove or menu state"
    }

    // The optional startup line in looknfeel.lua: line add, line remove, or
    // line state ("ours", "old": an earlier release's, "theirs", "none",
    // "unreadable", as last read; "checking" before the first read).
    function line(what: string): string {
      if (what === "add") return root.setStartupLine(true, "")
      if (what === "remove") return root.setStartupLine(false, "")
      if (what === "state") return root.lineState
      // The lines themselves, to add by hand (a looknfeel.lua with a
      // top-level return can't take them at its end).
      if (what === "text") return StartupLine.BLOCK
      return "line add, line remove, line state or line text"
    }

    // The looks there are, as JSON.
    function looks(): string {
      return JSON.stringify(Looks.LOOKS.map(function(l) { return { id: l.id, name: l.name, description: l.description } }), null, 2)
    }

    // Changes one setting: `omarchy-shell tracery set motion.moves '"spring"'`
    // (the value is JSON: strings in quotes, numbers and true/false bare).
    function set(path: string, value: string): string {
      var parsed
      try {
        parsed = JSON.parse(value)
      } catch (error) {
        return "not saved: the value should be JSON, like '\"spring\"', 0.3 or true"
      }
      return root.setSetting(path, parsed, "")
    }
  }
}
