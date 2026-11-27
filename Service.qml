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
// plugin off (or removing it, or a shell restart) reloads too, so Omarchy's
// look is back with nothing of Tracery's left.
Item {
  id: root

  // Injected by the Omarchy service-plugin host.
  property var shell: null
  property var manifest: null

  readonly property string version: "0.1.0"
  // Outside the plugin folder on purpose: Omarchy reloads a plugin whenever
  // anything in its folder changes, and an update replaces the folder.
  readonly property string settingsPath: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/omarchy/tracery.json"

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
  property var failedCodes: ({})
  property int failedCount: 0
  // Set when this reloaded Hyprland for a "reload needed": a second "reload
  // needed" straight after is a loop, not a reload. Cleared by a look
  // applied, a settings change, or a reload Tracery didn't ask for.
  property bool reloadedForApply: false
  // A reload Tracery sent, whose configreloaded hasn't come back yet.
  property bool reloadPending: false
  // The last look Hyprland took set nothing.
  property bool lastAppliedEmpty: false
  // Failures that weren't Hyprland refusing the look (no answer, hyprctl
  // failing), in a row: the third is said once.
  property int unreachable: 0
  // Errors already shown as a notification, so a broken look doesn't notify
  // again on every config reload.
  property var notified: ({})
  // The animation leaves this Hyprland has (null until Hyprland says), so a
  // look never names one a newer or older Hyprland renamed (rule 7). They
  // change only with Hyprland itself, which restarts the shell.
  property var leaves: null

  // --- reading tracery.json ---------------------------------------------

  FileView {
    id: settingsFile
    path: root.settingsPath
    watchChanges: true
    printErrors: false
    // Writes block (a small file): a second save straight after a first
    // re-reads the disk and must find the first there, not the text before
    // it (two saves in one tick lost the first).
    blockWrites: true
    onFileChanged: reload()
    onLoaded: {
      root.fileExists = true
      root.readText(text())
    }
    onLoadFailed: function(error) {
      if (root.reattaching) return
      // Only a file that isn't there means "no settings": Omarchy's look.
      // One that's there but can't be read is a problem, like bad JSON.
      if (error !== FileViewError.FileNotFound) {
        root.fileExists = true
        root.memoryText = ""
        root.diskText = ""
        root.settingsData = null
        root.settingsError = "it couldn't be read (" + FileViewError.toString(error) + ")"
        return
      }
      root.fileExists = false
      root.readText("")
    }
    onSaved: {
      root.diskText = root.memoryText
      root.saveError = ""
    }
    onSaveFailed: function(error) {
      // Back to what's on disk (memory had already moved on), then say so.
      var disk = root.diskText
      root.readText(disk)
      root.saveError = "it couldn't be saved (" + FileViewError.toString(error) + "; is it, or its folder, read-only?)"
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
  // save), and a later one again once the first has cleared.
  property string notifiedProblem: ""
  onSettingsProblemChanged: {
    if (root.settingsProblem === "") {
      root.notifiedProblem = ""
      problemNotice.stop()
    } else {
      problemNotice.restart()
    }
  }
  Timer {
    id: problemNotice
    interval: 500
    onTriggered: {
      var problem = root.settingsProblem
      if (problem === "" || problem === root.notifiedProblem) return
      root.notifiedProblem = problem
      console.warn("tracery: " + root.settingsPath + ": " + problem)
      var effect = root.settingsError !== ""
        ? (root.settings === null ? "The look in Hyprland stays as it is until it's fixed."
          : "Those settings keep their last good values (Omarchy's, if there were none), and Tracery won't save changes over the file until it's fixed.")
        : "Changes can't be saved."
      root.notify("Tracery's settings file has a problem", root.settingsPath + ": " + problem + ". " + effect)
    }
  }

  // --- saving -------------------------------------------------------------

  // Reads the file again right before a change is saved, so a change the
  // watcher missed (a symlinked file replaced: the watch stays on the old
  // target) is never saved over. (Saves block, so the disk already has the
  // last one.)
  function refreshFromDisk() {
    diskCheck.path = root.settingsPath
    diskCheck.reload()
    var text = diskCheck.text()
    if (text !== "" && text !== root.memoryText) {
      console.log("tracery: " + root.settingsPath + " changed on disk unseen; read it again before saving")
      root.readText(text)
      root.reattachSettingsFile()
    }
  }

  // Points the watching FileView at the path afresh, after a change it
  // missed, or once a first save has created the file (a watch on a file
  // that doesn't exist never fires).
  property bool reattaching: false
  function reattachSettingsFile() {
    root.reattaching = true
    settingsFile.path = ""
    settingsFile.path = Qt.binding(function() { return root.settingsPath })
    root.reattaching = false
  }

  // blockAllReads: text() waits for the read, so the check is done before
  // the save.
  FileView {
    id: diskCheck
    blockAllReads: true
    printErrors: false
  }

  // Changes one setting ("motion.moves", "spring") and saves it. Returns
  // what happened, in words: "saved", or "not saved: <why>". A change to
  // the look itself (motion, tiled, floating) means it's no longer the look
  // or profile it was worn as: its name goes.
  function setSetting(path, value) {
    return root.change(function(data) {
      var r = Settings.withChange(data, path, value)
      if (r.ok && /^(motion|tiled|floating)\./.test(String(path))) {
        delete r.data.look
        delete r.data.profile
      }
      return r
    }, "set " + path + " = " + JSON.stringify(value))
  }

  // The look and profile the settings really are (a name in the file that
  // doesn't match them shows as none).
  readonly property string wornLook: Looks.wornLook(root.settingsData)
  readonly property string wornProfile: Looks.wornProfile(root.settingsData)
  // The panel's place when it steps aside for Try it (Omarchy destroys a
  // hidden panel): handed back when it opens again.
  property var panelReturn: null
  // How long the last paste was when it reached Tracery (the helper cuts it
  // at 64 KB and a byte).
  property int lastPasteLength: -1

  // The user's own settings (set by hand, not a look or profile as worn)
  // are kept first as the profile "Before the last look" (Looks.keepOwn), so a
  // click never loses them; lastKept says it happened.
  property var beforeLook: null
  property bool lastKept: false
  // Wears a look (Looks.js): motion and decoration replaced, the apps kept.
  // The settings before it are kept in memory for undo().
  function wearLook(id) {
    return root.wearWith(function(data) { return Looks.wearKeeping(data, id) }, "look " + id)
  }
  function wearProfile(name) {
    return root.wearWith(function(data) { return Looks.wearProfileKeeping(data, name) }, "profile " + name)
  }
  function wearWith(wear, what) {
    var before = root.settingsData ? Looks.sections(root.settingsData) : null
    var kept = false
    var result = root.change(function(data) {
      var r = wear(data)
      kept = !!r.kept
      return r
    }, what)
    root.lastKept = result === "saved" && kept
    if (result === "saved") root.beforeLook = before
    return result
  }

  // --- profiles (C4): the user's own looks, in tracery.json ----------------
  function saveProfile(name) {
    return root.change(function(data) { return Looks.saveProfile(data, name) }, "profile saved")
  }
  function deleteProfile(name) {
    return root.change(function(data) { return Looks.deleteProfile(data, name) }, "profile deleted")
  }
  function profileNames() {
    return root.settings ? root.settings.profiles.map(function(p) { return p.name }) : []
  }
  // A profile as shareable text, or "" when there's none by that name.
  function profileText(name) {
    root.refreshFromDisk()
    var r = Looks.exportText(root.settingsData || {}, name)
    return r.ok ? r.text : ""
  }
  // Adds a shared profile (profileText's form), checked like the file.
  // Returns "imported as <name>" or "not saved: <why>".
  function importProfileText(text) {
    var name = ""
    var result = root.change(function(data) {
      var r = Looks.importText(data, text, Settings.readProfile)
      if (r.ok) name = r.name
      return r
    }, "profile imported")
    return result === "saved" ? "imported as " + name : result
  }
  // The clipboard: a profile copied out, or one pasted in. wl-copy and
  // wl-paste work without the shell's keyboard focus; the paste is read
  // under a deadline and a size limit (a clipboard holds anything).
  // What the last copy said, once wl-copy has answered (it was
  // claimed before); a copy that never starts says so after 3 s.
  property string copyMessage: ""
  property string copyName: ""
  Process {
    id: copyProc
    onExited: function(exitCode) {
      copyWatch.stop()
      root.copyMessage = exitCode === 0 ? "copied" : "couldn't put it on the clipboard (wl-copy exit " + exitCode + ")"
    }
  }
  Timer {
    id: copyWatch
    interval: 3000
    onTriggered: if (root.copyMessage === "") root.copyMessage = "couldn't put it on the clipboard (wl-copy didn't start)"
  }
  function exportProfile(name) {
    var text = root.profileText(name)
    if (text === "") return "there's no profile called \"" + name + "\""
    root.copyMessage = ""
    root.copyName = name
    copyProc.command = ["wl-copy", "--type", "text/plain", "--", text]
    copyProc.running = true
    copyWatch.restart()
    return "copying"
  }
  property string importMessage: ""
  Process {
    id: pasteProc
    command: ["sh", "-c", "timeout 2 wl-paste --no-newline --type text 2>/dev/null | head -c " + (Looks.MAX_IMPORT + 1)]
    stdout: StdioCollector { id: pasteOut }
    onExited: {
      var text = String(pasteOut.text || "")
      root.lastPasteLength = text.length
      root.importMessage = root.importProfileText(text)
      console.log("tracery: import from the clipboard: " + root.importMessage)
      // (The name, and a refusal that quotes the clipboard, are someone
      // else's text: no markup reaches the notification.)
      if (root.importMessage.indexOf("imported") === 0) root.notify("Profile imported", "Tracery " + root.importMessage.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") + ".")
      else root.notify("Profile not imported", "The clipboard's text wasn't imported: " + root.importMessage.replace(/^not saved: /, "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"))
    }
  }
  function importProfile() {
    if (pasteProc.running) return "already reading the clipboard"
    root.importMessage = ""
    pasteProc.running = true
    return "reading the clipboard"
  }

  // --- try it (C3) -----------------------------------------------------------
  // Moves the focused window and puts it back, so the motion can be seen on
  // a real window: a tiled one is maximized and back (`set`, then `unset`,
  // not a toggle twice, which goes wrong if the window changes meanwhile);
  // a floating one is moved 80 px and back (relative), since on Omarchy's
  // floating workspaces Sash takes a maximize over and does it its own way,
  // without motion. Never a fullscreen window, and only the window
  // that was focused when asked; its address (checked to be hex) and the
  // offset (a number Tracery picks) are all that reach the Lua. The service
  // keeps the command that puts it back until it's sent, so a teardown in
  // between puts it back too. The panel steps aside first and comes
  // back after.
  property string tryResult: ""
  property bool reopenAfterTry: false
  // The command that puts the window back ("" when nothing's to undo).
  property string tryUndo: ""
  property real tryHold: 0.7
  function tryCode(action, address) {
    return "hl.dispatch(hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"" + action + "\", window = \"address:" + address + "\" }))"
  }
  function moveCode(dx, address) {
    return "hl.dispatch(hl.dsp.window.move({ x = " + Math.round(dx) + ", y = 0, relative = true, window = \"address:" + address + "\" }))"
  }
  function tryMotion(reopen) {
    if (root.trying) return "already trying"
    root.trying = true
    tryDispatch.setProblem = ""
    root.tryResult = ""
    root.reopenAfterTry = reopen === true
    // Out, settle, back: a spring settles in its duration; Omarchy's curve
    // in about half a second.
    var spring = !!root.settings && root.settings.motion.moves === "spring"
    root.tryHold = spring ? Math.min(2, root.settings.motion.duration * 1.6 + 0.15) : 0.7
    tryWatchdog.interval = Math.round((root.tryHold * 2 + 9) * 1000)
    tryWatchdog.restart()
    tryLater.restart()
    return "trying"
  }
  property bool trying: false
  function tryDone(out) {
    tryWatchdog.stop()
    tryLater.stop()
    tryHoldTimer.stop()
    tryBack.stop()
    root.trying = false
    root.tryResult = out
    console.log("tracery: try it: " + out)
    if (out === "no window") root.notify("Nothing to try the motion on", "Focus a window first: trying the motion moves it and puts it back.")
    else if (out === "fullscreen") root.notify("Nothing to try the motion on", "The focused window is full screen; try it on another one.")
    else if (out === "maximized") root.notify("Nothing to try the motion on", "The focused window is maximized; try it on another one.")
    else if (out.indexOf("not put back") === 0) root.notify("The window may still be maximized", "Hyprland didn't put it back (" + out.slice(14) + "): Super + Alt + F puts it back.")
    else if (out !== "tried") root.notify("Hyprland didn't move the window", out || "no answer")
    if (root.reopenAfterTry) root.openPanel()
    root.reopenAfterTry = false
  }
  Timer {
    id: tryLater
    // Long enough for a change the panel just flushed to be applied.
    interval: 600
    onTriggered: tryQuery.running = true
  }
  Process {
    id: tryQuery
    command: ["timeout", "2", "hyprctl", "-j", "activewindow"]
    stdout: StdioCollector { id: tryQueryOut }
    onExited: {
      if (!root.trying) return
      var w = null
      try { w = JSON.parse(String(tryQueryOut.text || "")) } catch (error) { w = null }
      var address = w !== null && typeof w === "object" && typeof w.address === "string" ? w.address : ""
      if (!/^0x[0-9a-f]{1,16}$/.test(address)) return root.tryDone("no window")
      // Hyprland's maximized (1) is a maximize, its fullscreen (2) full
      // screen: each said as what it is.
      if (w.fullscreen === 1) return root.tryDone("maximized")
      if (w.fullscreen !== 0) return root.tryDone("fullscreen")
      // Maximized by Sash (its tag): moving it is Sash's drag-to-restore,
      // which un-maximizes it. Not tried.
      if (Array.isArray(w.tags) && w.tags.some(function(t) { return /maximized/.test(String(t)) })) return root.tryDone("maximized")
      var code
      if (w.floating === true) {
        // Away from the nearer screen edge, as far as Hyprland reports it.
        var dx = Array.isArray(w.at) && w.at[0] > 200 ? -80 : 80
        code = root.moveCode(dx, address)
        root.tryUndo = root.moveCode(-dx, address)
      } else {
        code = root.tryCode("set", address)
        root.tryUndo = root.tryCode("unset", address)
      }
      tryDispatch.step = "set"
      tryDispatch.command = ["timeout", "3", "hyprctl", "eval", code]
      tryDispatch.running = true
    }
  }
  Process {
    id: tryDispatch
    property string step: ""
    stdout: StdioCollector { id: tryDispatchOut }
    // What went wrong with the `set`, when it went wrong but may have
    // landed: said once the window is put back.
    property string setProblem: ""
    onExited: function(exitCode) {
      if (!root.trying) return
      var out = String(tryDispatchOut.text || "").trim()
      if (tryDispatch.step === "set") {
        if (out === "ok") {
          tryHoldTimer.interval = Math.round(root.tryHold * 1000)
          tryHoldTimer.restart()
          return
        }
        // Refused: nothing changed. No answer: it may have landed, so the
        // window is put back at once.
        if (out.indexOf("error:") === 0) {
          root.tryUndo = ""
          return root.tryDone("refused: " + out)
        }
        tryDispatch.setProblem = exitCode === 124 ? "no answer" : (out || "no answer")
        return root.tryPutBack()
      }
      if (out !== "ok") {
        // The window may still be maximized: said, not passed off as tried.
        root.tryUndo = ""
        return root.tryDone("not put back: " + (exitCode === 124 ? "no answer" : (out || "no answer")))
      }
      root.tryUndo = ""
      if (tryDispatch.setProblem !== "") return root.tryDone(tryDispatch.setProblem)
      tryBack.interval = Math.round(root.tryHold * 1000)
      tryBack.restart()
    }
  }
  Timer {
    id: tryHoldTimer
    onTriggered: root.tryPutBack()
  }
  function tryPutBack() {
    if (root.tryUndo === "") return
    tryHoldTimer.stop()
    tryDispatch.step = "unset"
    tryDispatch.command = ["timeout", "3", "hyprctl", "eval", root.tryUndo]
    tryDispatch.running = true
  }
  // Once the window has settled back, the panel returns.
  Timer {
    id: tryBack
    onTriggered: root.tryDone("tried")
  }
  // A step that never answers (a process that couldn't start sends no
  // "exited"): the window is put back and the try ends.
  Timer {
    id: tryWatchdog
    onTriggered: root.tryTimeout()
  }
  function tryTimeout() {
    if (root.tryUndo !== "") Quickshell.execDetached(["timeout", "3", "hyprctl", "eval", root.tryUndo])
    root.tryUndo = ""
    root.tryDone("no answer")
  }

  function nextLook() {
    root.refreshFromDisk()
    return root.wearLook(Looks.next(Looks.wornLook(root.settingsData)))
  }

  // Back to the settings before the last look (once).
  function undoLook() {
    if (root.beforeLook === null) return "nothing to undo"
    var saved = root.beforeLook
    var result = root.change(function(data) { return { ok: true, data: Looks.restore(data, saved) } }, "undo look")
    if (result === "saved" || result === "saved (unchanged)") root.beforeLook = null
    return result
  }

  // Every save goes through here: the file read again first, refused while
  // it has a problem, `edit` (data -> { ok, data } or { ok: false, why })
  // applied to what's on disk, written atomically. Returns "saved", "saved
  // (unchanged)" or "not saved: <why>".
  function change(edit, what) {
    root.refreshFromDisk()
    if (root.settingsError !== "") return "not saved: " + root.settingsPath + ": " + root.settingsError
    var result = edit(root.settingsData || {})
    if (!result.ok) return "not saved: " + result.why
    var text = Settings.serialize(result.data)
    if (text === root.memoryText) return "saved (unchanged)"
    var created = !root.fileExists
    // Memory moves to the new text now; diskText stays until onSaved, so a
    // failed save can go back to it.
    var disk = root.diskText
    root.readText(text)
    root.diskText = disk
    root.saveError = ""
    settingsFile.setText(text)
    // Writes block, so a write that failed has already said so (and rolled
    // memory back): nothing that depends on this save may follow it.
    if (root.saveError !== "") return "not saved: " + root.settingsPath + ": " + root.saveError
    if (created) {
      root.fileExists = true
      Qt.callLater(root.reattachSettingsFile)
    }
    console.log("tracery: " + what)
    return "saved"
  }

  // --- applying -----------------------------------------------------------

  // --- the startup line's file (PLAN D) ----------------------------------
  //
  // ~/.local/state/tracery/look.lua: the same look, for the optional line
  // in looknfeel.lua that loads it while Hyprland loads its config (before
  // Omarchy's toggles, with no eval and no gap after each reload). Written
  // whenever it would change, whether or not the line is there; it does
  // nothing while Tracery isn't running.
  readonly property string lookPath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/tracery/look.lua"
  property string lookWritten: ""
  property string lookPending: ""
  // The one writer of look.lua. Writes block (a small file), so a write is
  // in place before anything that follows it, a reload above all.
  property bool lookFolderReady: false
  FileView {
    id: lookFileView
    printErrors: false
    blockWrites: true
    onSaveFailed: function(error) {
      root.lookWritten = ""
      root.lookFileFailed(FileViewError.toString(error))
    }
  }
  Process {
    id: lookFolder
    command: ["mkdir", "-p", root.lookPath.replace(/\/[^\/]*$/, "")]
    onExited: function(exitCode) {
      root.lookFolderReady = exitCode === 0
      if (exitCode !== 0) root.lookFileFailed("its folder couldn't be made")
      var text = root.lookPending
      root.lookPending = ""
      if (text !== "") {
        lookFileView.path = root.lookPath
        lookFileView.setText(text)
      }
      // Tried once: a folder that can't be made holds no look.lua for the
      // line to load, so the reload goes anyway.
      var waiting = root.reloadAfterFolder
      root.reloadAfterFolder = null
      if (waiting) {
        waiting.folderTried = true
        root.send(waiting)
      }
    }
  }
  // Said once, and only with the line in place (without it, look.lua is
  // never read): the line may load an older look at the next reload.
  function lookFileFailed(why) {
    console.warn("tracery: couldn't write " + root.lookPath + " (" + why + ")")
    var line = root.startupLineState()
    if (line !== "ours" && line !== "theirs") return
    root.notifyOnce("look-file", "Tracery couldn't write its look file",
      root.lookPath + ": " + why + ". The startup line may load an older look at Hyprland's next reload.")
  }
  property var reloadAfterFolder: null
  // Settings unreadable before anything was applied in this run: Hyprland
  // has Omarchy's look, so the line's file says the same (an earlier
  // session's look.lua would load at the next reload).
  function lineFileOmarchysIfNothingApplied() {
    if (root.settings !== null || root.lastGoodLook !== "") return
    root.lastGoodLook = Generator.lookFile(Settings.defaults(), { version: root.version, leaves: root.leaves })
    root.writeLookFile(root.lastGoodLook)
  }
  // The look file for the last look Hyprland took: written after an
  // "ok", never before, so the line never reloads a look Hyprland refused.
  property string lastGoodLook: ""
  function writeLookFile(text) {
    if (!text || text === root.lookWritten) return
    root.lookWritten = text
    if (root.lookFolderReady && !lookFolder.running) {
      lookFileView.path = root.lookPath
      lookFileView.setText(text)
      return
    }
    // Its folder first (once): until then there's no look.lua for the line
    // to load, old or new.
    root.lookPending = text
    if (!lookFolder.running) lookFolder.running = true
  }

  // The line itself, in looknfeel.lua (StartupLine.js): added or removed
  // only on the user's request, as one marked block, byte for byte.
  // Where Omarchy loads it from (default/hypr/bootstrap.lua: ~/.config,
  // whatever XDG_CONFIG_HOME says).
  readonly property string looknfeelPath: Quickshell.env("HOME") + "/.config/hypr/looknfeel.lua"
  FileView {
    id: looknfeelFile
    blockAllReads: true
    printErrors: false
    // Why the last read failed (-1: it didn't), so an unreadable file is
    // never taken for an empty one.
    property int readError: -1
    onLoadFailed: function(error) { readError = error }
    onSaveFailed: function(error) {
      root.notify("Tracery couldn't change looknfeel.lua", root.looknfeelPath + " couldn't be saved (" + FileViewError.toString(error) + ").")
    }
  }
  FileView {
    id: backupView
    printErrors: false
    blockWrites: true
    onSaveFailed: function(error) {
      console.warn("tracery: couldn't keep a backup in " + root.backupDir + " (" + FileViewError.toString(error) + ")")
      root.notifyOnce("backup", "Tracery couldn't keep a backup", "The file before Tracery's change couldn't be kept in " + root.backupDir + " (" + FileViewError.toString(error) + ").")
    }
  }
  // The file as it was before Tracery's last change to it, kept in
  // ~/.local/state/tracery/backups/ (never next to the user's config, where
  // it would be clutter a dotfile manager picks up). Written once its
  // folder exists.
  readonly property string backupDir: root.lookPath.replace(/\/[^\/]*$/, "") + "/backups"
  property var backupPending: []
  Process {
    id: backupFolder
    command: ["mkdir", "-p", root.backupDir]
    onExited: {
      var list = root.backupPending
      root.backupPending = []
      for (var i = 0; i < list.length; i++) {
        backupView.path = root.backupDir + "/" + list[i].name
        backupView.setText(list[i].text)
      }
    }
  }
  function backup(name, text) {
    root.backupPending = root.backupPending.concat([{ name: name, text: text }])
    if (!backupFolder.running) backupFolder.running = true
  }
  // looknfeel.lua's text; null when there's none; undefined when it can't
  // be read (then nothing is written to it).
  function readLooknfeel() {
    looknfeelFile.readError = -1
    looknfeelFile.path = ""
    looknfeelFile.path = root.looknfeelPath
    var text = looknfeelFile.text()
    if (looknfeelFile.readError !== -1) return looknfeelFile.readError === FileViewError.FileNotFound ? null : undefined
    return text
  }
  // "ours", "theirs", "none", or "unreadable".
  function startupLineState() {
    var text = root.readLooknfeel()
    return text === undefined ? "unreadable" : StartupLine.state(text)
  }
  function setStartupLine(on) {
    var text = root.readLooknfeel()
    if (text === undefined) return "not changed: " + root.looknfeelPath + " couldn't be read"
    if (text === null) return "not changed: there's no " + root.looknfeelPath
    var result = on ? StartupLine.add(text) : StartupLine.remove(text)
    if (!result.ok) return "not changed: " + root.looknfeelPath + ": " + result.why
    if (!result.changed) return on ? "already there" : "not there"
    // The look file first (the last look Hyprland took), so the line finds
    // it when Hyprland reloads on the save.
    root.writeLookFile(root.lastGoodLook)
    root.backup("looknfeel.lua", text)
    // Taken out: its last note goes too, or the reload the save causes
    // (with no line to run) would read it as fresh.
    if (!on) {
      loadedFile.reload()
      if (String(loadedFile.text() || "") !== "") loadedFile.setText("")
    }
    looknfeelFile.setText(result.text)
    console.log("tracery: " + (on ? "added" : "removed") + " the startup line in " + root.looknfeelPath)
    return on ? "added" : "removed"
  }

  // Which look the startup line loaded ("line <sig> <time> <nonce>"), from
  // the file the line writes; kept, not emptied (configReloaded says why).
  FileView {
    id: loadedFile
    path: root.runDir + "/loaded"
    blockAllReads: true
    blockWrites: true
    printErrors: false
  }

  function applyLook(reason) {
    if (reason === "settings read") {
      // The user changed something: a fresh start for the loop guard, and
      // a look Hyprland refused earlier gets one more try.
      root.reloadedForApply = false
      root.failedCodes = ({})
      root.failedCount = 0
    }
    if (root.settings === null) {
      console.log("tracery: nothing to apply yet (" + reason + ")")
      root.lineFileOmarchysIfNothingApplied()
      return
    }
    var empty = Generator.plan(root.settings, { leaves: root.leaves }).steps.length === 0
    var code = Generator.chunk(root.settings, { version: root.version, leaves: root.leaves })
    // An empty look (no tracery.json, or nothing set) when nothing of
    // Tracery's is in Hyprland: skip the eval, which would only empty
    // Hyprland's list of config errors. Nothing is there
    // when the last look applied was empty, or when the status file says no
    // Tracery set anything in this session (none, or "applied 0"). When an
    // earlier copy left a look, the file says so and the eval takes it off.
    if (empty && (root.lastAppliedEmpty || root.nothingInHyprland())) {
      console.log("tracery: nothing to apply (" + reason + ")")
      root.applyState = "applied"
      root.statusText = "nothing to apply"
      root.lastAppliedEmpty = true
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
    // Sent as one argument, which Linux limits to 128 KiB: a look that big
    // (the settings' own limits keep looks far below it) is refused, not
    // sent.
    if (code.length > Generator.MAX_CHUNK) {
      root.applyState = "error"
      root.statusText = "the look is too big to send (" + Math.round(code.length / 1024) + " KB: fewer or shorter app classes)"
      console.warn("tracery: " + root.statusText)
      root.notifyOnce("apply too big", "Tracery couldn't apply your look", "It's " + root.statusText + ".")
      return
    }
    var look = standIn ? root.lastGoodLook : Generator.lookFile(root.settings, { version: root.version, leaves: root.leaves })
    root.send({ kind: "apply", code: code, look: look, empty: empty, label: "applying (" + reason + ")" })
  }

  // One hyprctl at a time; a request made meanwhile waits, and only the
  // latest waiting one runs. Each runs under `timeout`, in case hyprctl
  // hangs (its own 5 s read timeout covers a slow Hyprland; this covers the
  // rest).
  property var running: null
  property var queued: null
  function send(request) {
    // A reload that empties the line's file waits for this copy to have
    // made that file's folder, so the line can't load the old look.
    if (request.kind === "reload" && typeof request.lookText === "string" && !root.lookFolderReady && !request.folderTried) {
      root.reloadAfterFolder = request
      root.writeLookFile(request.lookText)
      if (!lookFolder.running) lookFolder.running = true
      return
    }
    if (hyprctl.running) {
      root.queued = request
      return
    }
    root.running = request
    if (request.label) console.log("tracery: " + request.label)
    var argv = ["timeout", "5", "hyprctl"]
    if (request.kind === "apply") argv = argv.concat(["eval", request.code])
    else if (request.kind === "reload") {
      argv = ["sh", "-c", root.guardedReload, "sh"]
      // A reload to take things off: the startup line's file is emptied
      // first (a blocking write, done before the reload goes), so the line
      // can't load the old look back; the new look then goes in by
      // eval on a clean state, and into the file on its "ok".
      if (typeof request.lookText === "string") {
        root.writeLookFile(request.lookText)
        root.lastGoodLook = request.lookText
        // Hyprland has nothing of Tracery's after this reload: no earlier
        // look stands in if the new one is refused.
        root.lastGoodCode = ""
      }
      root.reloadPending = true
    }
    else if (request.kind === "leaves") argv = argv.concat(["animations", "-j"])
    hyprctl.command = argv
    hyprctl.running = true
    sendWatchdog.restart()
  }
  // A hyprctl that couldn't start sends no "exited" (Quickshell): after the
  // deadline (timeout's 5 s, and some), it counts as a failed request, and
  // the queue moves on.
  Timer {
    id: sendWatchdog
    interval: 7000
    onTriggered: {
      if (root.running === null || hyprctl.running) return
      var request = root.running
      root.running = null
      root.handleReply(request, "couldn't start hyprctl", 127)
      if (root.queued) {
        var next = root.queued
        root.queued = null
        root.send(next)
      }
    }
  }

  // Omarchy's reload guard (omarchy-hyprland-reload-guard) switches
  // Hyprland's auto-reload off around package transactions, and leaves it
  // off when an update replaced Hyprland's binary under the running
  // compositor (which would error on the new config). Tracery never reloads
  // past it, nor past a user who turned auto-reload off: "held" instead,
  // and the next reload Hyprland does finishes the job.
  readonly property string reloadHeld:
    "[ -e \"${OMARCHY_HYPRLAND_RELOAD_GUARD_STATE_DIR:-/run/omarchy/hyprland-reload-guard}/${HYPRLAND_INSTANCE_SIGNATURE:-none}\" ] && exit 0; "
    + "v=$(timeout 3 hyprctl -j getoption misc:disable_autoreload 2>/dev/null | jq -r .bool 2>/dev/null); "
    // Only a clear "false" lets a reload through: no answer counts as held.
    + "[ \"$v\" = false ] && exit 1; exit 0"
  readonly property string guardedReload:
    "if sh -c '" + root.reloadHeld.replace(/'/g, "'\\''") + "'; then echo held; exit 0; fi; exec timeout 5 hyprctl reload"

  // What the chunk says it did ("applied 4, stood down: ..."), which it
  // writes to $XDG_RUNTIME_DIR/tracery/status: read from there rather than
  // asked with `hyprctl repl`, since every repl empties Hyprland's list of
  // config errors.
  FileView {
    id: statusFile
    path: root.runDir + "/status"
    blockAllReads: true
    printErrors: false
  }
  // True when the status file says nothing of Tracery's was applied in this
  // session: there's none (the runtime folder is new at each login), or the
  // last look set nothing ("applied 0", maybe with "stood down: ...").
  function nothingInHyprland() {
    statusFile.reload()
    var text = String(statusFile.text() || "").trim()
    return text === "" || /^applied 0(,|$)/.test(text)
  }

  Process {
    id: hyprctl
    stdout: StdioCollector { id: hyprctlOut }
    onExited: function(exitCode) {
      sendWatchdog.stop()
      var request = root.running
      root.running = null
      if (request) root.handleReply(request, String(hyprctlOut.text || "").trim(), exitCode)
      if (root.queued && !hyprctl.running) {
        var next = root.queued
        root.queued = null
        root.send(next)
      }
    }
  }

  function handleReply(request, reply, exitCode) {
    if (request.kind === "leaves") {
      root.leaves = root.parseLeaves(reply)
      if (root.leaves === null) console.warn("tracery: couldn't read Hyprland's animation leaves; assuming all")
      return
    }
    if (request.kind === "reload") {
      if (reply === "held") {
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
        root.statusText + ". It stays until Hyprland reloads (save any file in ~/.config/hypr, or log out and in).")
      return
    }
    // apply
    if (exitCode === 0 && reply === "ok") {
      root.applyState = "applied"
      root.lastGoodCode = request.code
      root.lastGoodLook = request.look || ""
      root.writeLookFile(root.lastGoodLook)
      root.lastAppliedEmpty = request.empty === true
      root.reloadedForApply = false
      root.unreachable = 0
      root.forgetNotices("apply ")
      root.readStatus()
      return
    }
    if (reply === "error: tracery: reload needed") {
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
    if (reply.indexOf("error:") !== 0) {
      // No answer at all (no Hyprland, or it hung): not the look's fault.
      // One is passing; three in a row are said, once.
      root.applyState = "error"
      root.statusText = exitCode === 124 ? "Hyprland didn't answer" : "hyprctl failed (exit " + exitCode + ")" + (reply ? ": " + reply : "")
      console.warn("tracery: " + root.statusText)
      root.unreachable++
      if (root.unreachable >= 3) root.notifyOnce("apply unreachable", "Tracery can't reach Hyprland", root.statusText + ". Your look isn't applied.")
      return
    }
    root.fail(request, reply)
  }

  // The chunk's own summary, from the file it writes; and part of the look
  // this Hyprland doesn't have, said once.
  function readStatus() {
    statusFile.reload()
    var text = String(statusFile.text() || "").trim()
    root.statusText = text !== "" ? text : "applied"
    console.log("tracery: " + root.statusText)
    var at = root.statusText.indexOf("not in this Hyprland: ")
    if (at >= 0) {
      var what = root.statusText.slice(at + 22)
      root.notifyOnce("missing " + what, "Part of your look isn't in this Hyprland", "Tracery left out: " + what + ". The rest is applied.")
    }
  }

  // Hyprland refused the look (an option it doesn't know, a Lua error):
  // remember it, say so once, and reload so nothing half-applied stays.
  // The configreloaded that follows applies the last good look, if any.
  function fail(request, why) {
    if (root.failedCount > 50) {
      root.failedCodes = ({})
      root.failedCount = 0
    }
    root.failedCodes[request.code] = true
    root.failedCount++
    if (request.code === root.lastGoodCode) root.lastGoodCode = ""
    root.applyState = "error"
    root.statusText = why
    console.warn("tracery: Hyprland refused the look: " + why)
    var meanwhile = root.lastGoodCode !== "" ? "The last look that worked is shown meanwhile." : "Omarchy's look is shown meanwhile."
    root.notifyOnce("apply " + why, "Tracery couldn't apply your look", why + "\n" + meanwhile)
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
      "Part of your look waits for Hyprland's next reload: its auto-reload is off (Omarchy switches it off during an update, or you did). Saving any file in ~/.config/hypr, or logging out and in, finishes it.")
  }

  // A notification, once per `key` until forgetNotices clears it.
  function notifyOnce(key, title, body) {
    if (root.notified[key]) return
    root.notified[key] = true
    root.notify(title, body)
  }
  function forgetNotices(prefix) {
    var kept = {}
    for (var key in root.notified) if (key.indexOf(prefix) !== 0) kept[key] = root.notified[key]
    root.notified = kept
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

  function notify(title, body) {
    Quickshell.execDetached(["notify-send", "-a", "Tracery", title, body])
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event) root.hyprEvent(String(event.name))
    }
  }
  property string lastNoteNonce: ""
  property real lastNoteAt: 0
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
    onTriggered: if (!shadowCheck.running) shadowCheck.running = true
  }
  // The live shadow (getoption, which leaves Hyprland's config errors
  // alone) against the one the chunk recorded setting (size, power and
  // colours, as Hyprland read them back). Applies again only when
  // they differ: Omarchy's floating set-up replaced them. No record (the
  // look doesn't style the shadow, or that step stood down or is missing):
  // nothing to compare. No answer from Hyprland: nothing done.
  FileView {
    id: shadowRecord
    path: root.runDir + "/shadow"
    blockAllReads: true
    printErrors: false
  }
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
  function shadowReplaced(live) {
    shadowRecord.reload()
    var rec = String(shadowRecord.text() || "").trim().split(" ")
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
    // One hyprctl for all three (two processes per check). Its
    // answer: three JSON objects, apart by blank lines.
    command: ["timeout", "2", "hyprctl", "--batch",
      "j/getoption decoration:shadow:range;j/getoption decoration:shadow:render_power;j/getoption decoration:shadow:color"]
    stdout: StdioCollector { id: shadowOut }
    onExited: {
      if (!root.stylesShadow()) return
      if (root.shadowReplaced(root.shadowLive(String(shadowOut.text || "")))) root.applyLook("Omarchy's floating set-up replaced the shadow")
    }
  }

  function configReloaded() {
    // A reload Tracery didn't ask for makes the loop guard's premise fresh.
    if (root.reloadPending) root.reloadPending = false
    else root.reloadedForApply = false
    // The startup line already loaded the current look: nothing to send (no
    // eval, so Hyprland's list of config errors stays as it was).
    // The line's note: "line <fingerprint> <unix time of the load>". Only a
    // fresh one counts (a few seconds: this event follows the load), and it
    // isn't cleared, so two events close together both see it.
    loadedFile.reload()
    var loaded = /^line (\S+) (\d+)(?: (\S+))?$/.exec(String(loadedFile.text() || "").trim())
    var fresh = !!loaded && Math.abs(Date.now() / 1000 - parseInt(loaded[2], 10)) <= 5
    // Each load's note has its own nonce: one already taken counts again
    // only within 1.5 s (the same load's second event), so a reload where
    // the line didn't run (looknfeel.lua failing before it) isn't read as
    // the last one's.
    var nonce = loaded && loaded[3] ? loaded[3] : ""
    var now = Date.now()
    if (fresh && nonce !== "" && nonce === root.lastNoteNonce && now - root.lastNoteAt > 1500) fresh = false
    if (fresh && nonce !== root.lastNoteNonce) {
      root.lastNoteNonce = nonce
      root.lastNoteAt = now
    }
    if (root.settings !== null && fresh && loaded[1] === Generator.lookSig(root.settings, { version: root.version, leaves: root.leaves })) {
      console.log("tracery: the startup line loaded the look; nothing to send")
      root.applyState = "applied"
      root.reloadedForApply = false
      root.lastAppliedEmpty = Generator.plan(root.settings, { leaves: root.leaves }).steps.length === 0
      root.readStatus()
      return
    }
    // The line is in place but didn't load the look in this reload:
    // Hyprland refused the config (a syntax error keeps the old state,
    // Tracery's look in it) or the config failed before the line. Its
    // errors are listed now, and an eval would empty that list, which the
    // line is there to keep: with errors listed, Tracery waits for a reload
    // that works (read with `configerrors`, which leaves the list alone).
    var line = root.startupLineState()
    if (line === "ours" || line === "theirs") {
      if (!configErrorsCheck.running) configErrorsCheck.running = true
      return
    }
    root.applyLook("config reloaded")
  }
  Process {
    id: configErrorsCheck
    command: ["timeout", "3", "hyprctl", "-j", "configerrors"]
    stdout: StdioCollector { id: configErrorsOut }
    onExited: {
      var errors = []
      try {
        errors = JSON.parse(String(configErrorsOut.text || "")).filter(function(e) { return typeof e === "string" && e.trim() !== "" })
      } catch (e) {
        errors = []
      }
      if (errors.length === 0) {
        root.applyLook("config reloaded")
        return
      }
      console.log("tracery: Hyprland's config has errors and the startup line didn't run; waiting for a reload that works")
      root.applyState = "waiting"
      root.statusText = "Hyprland's config has errors (hyprctl configerrors), so the startup line didn't run: Tracery waits for a reload that works and leaves the errors listed"
    }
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
  function setIcon(on) {
    var result = root.setSetting("icon", on === true)
    // Back on the bar only once the setting is saved (a refused save would
    // put back a widget that stays hidden).
    if (on && root.widgetCopies === 0 && result.indexOf("not saved") !== 0) {
      console.log("tracery: putting the widget back on the top bar")
      Quickshell.execDetached(["omarchy-shell", "shell", "putBarWidget", root.pluginId, "{}"])
    }
    return result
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
      var id = typeof entry === "string" ? entry : (entry && typeof entry === "object" ? entry.id : "")
      if (id === root.pluginId) return false
    }
    return true
  }
  FileView {
    // Where Omarchy reads it (shell.qml userConfigPath), XDG_CONFIG_HOME or not.
    path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var config = JSON.parse(text())
        root.shellPlugins = config && typeof config === "object" && !Array.isArray(config) ? config.plugins : null
      } catch (error) {
        root.shellPlugins = null
      }
    }
    onLoadFailed: root.shellPlugins = null
  }

  // --- "Tracery is running", for the Omarchy menu row's when: ----------------

  // A marker in $XDG_RUNTIME_DIR while this service runs (the menu row hides
  // itself without it). Each instance writes its own token and removes the
  // marker only if it still holds that token, so on a shell restart the old
  // instance can't remove the new one's marker, whichever runs first.
  readonly property string runDir: (Quickshell.env("XDG_RUNTIME_DIR") || (Quickshell.env("HOME") + "/.cache")) + "/tracery"
  readonly property string runToken: String(Date.now()) + "-" + Math.floor(Math.random() * 1e9)
  // The marker holds the token and the shell's own pid ($PPID of this
  // child), so the startup line can tell a running shell from a marker a
  // crashed one left.
  Process {
    id: markProc
    // Under the folder's lock, as the teardown's read-then-remove: in a
    // plugin reload the old copy's teardown and the new copy's start run
    // together.
    command: ["sh", "-c", "mkdir -p \"$1\" && exec 9>\"$1/lock\" && flock -w 2 9; printf '%s %s\\n' \"$2\" \"$PPID\" > \"$1/running\"", "sh", root.runDir, root.runToken]
  }
  function markRunning() {
    markProc.running = true
  }

  // --- the opt-in Omarchy menu row (MenuRow.js) ------------------------------

  readonly property string menuPath: Quickshell.env("HOME") + "/.config/omarchy/extensions/omarchy-menu.jsonc"
  FileView {
    id: menuFile
    blockAllReads: true
    printErrors: false
    property int readError: -1
    onLoadFailed: function(error) { readError = error }
    property string backupText: ""
    property string pendingWhat: ""
    onSaved: console.log("tracery: Omarchy menu: " + pendingWhat)
    onSaveFailed: function(error) {
      console.warn("tracery: Omarchy menu: couldn't save " + root.menuPath + " (" + FileViewError.toString(error) + ")")
      root.notify("Tracery couldn't change the Omarchy menu", root.menuPath + " couldn't be saved (" + FileViewError.toString(error) + ").")
    }
  }
  // A first row with no menu file: its folder may not exist yet. The write
  // waits for mkdir.
  property string menuPending: ""
  Process {
    id: menuFolder
    command: ["mkdir", "-p", root.menuPath.replace(/\/[^\/]*$/, "")]
    onExited: {
      var text = root.menuPending
      root.menuPending = ""
      if (text !== "") menuFile.setText(text)
    }
  }

  // The menu file as it is now: its text, or null when there's none.
  // The menu file's text; null when there's none; undefined when it can't
  // be read (then nothing is written to it).
  function readMenu() {
    menuFile.readError = -1
    menuFile.path = ""
    menuFile.path = root.menuPath
    var text = menuFile.text()
    if (menuFile.readError !== -1) return menuFile.readError === FileViewError.FileNotFound ? null : undefined
    return text
  }

  // "ours", "theirs", "none" (MenuRow.state), or "unreadable".
  function menuRowState() {
    var text = root.readMenu()
    return text === undefined ? "unreadable" : MenuRow.state(text)
  }

  // Adds Appearance > Tracery to the Omarchy menu (or takes it out). Only
  // ever on the user's request; never on start, stop or reload. Returns
  // what happened, in words.
  function setMenuRow(on) {
    var text = root.readMenu()
    if (text === undefined) return "not changed: " + root.menuPath + " couldn't be read"
    var result = on ? MenuRow.add(text) : MenuRow.remove(text)
    if (!result.ok) return "not changed: " + root.menuPath + ": " + result.why
    if (!result.changed) return on ? "already there" : "not there"
    // A copy of the file as it was goes to ~/.local/state/tracery/backups/.
    menuFile.pendingWhat = on ? "added Appearance > Tracery" : "removed Appearance > Tracery"
    if (text === null) {
      root.menuPending = result.text
      menuFolder.running = true
      return "added"
    }
    root.backup("omarchy-menu.jsonc", text)
    menuFile.setText(result.text)
    return on ? "added" : "removed"
  }

  // The plugin is going away (turned off, removed, the shell restarting):
  // if Hyprland has Tracery's look, reload it, which gives back every value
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
    return isFinite(n) && n >= 0 && n <= 400 ? n : 12
  }

  Component.onDestruction: {
    if (Registry.service === root) Registry.service = null
    // A try cut short (a plugin reload mid-way): its window goes back.
    if (root.tryUndo !== "") Quickshell.execDetached(["timeout", "3", "hyprctl", "eval", root.tryUndo])
    root.undoOnTeardown()
  }
  function undoOnTeardown() {
    Quickshell.execDetached(["sh", "-c",
    "exec 9>\"$1/lock\"; flock -w 2 9; t=; sp=; read -r t p < \"$1/running\" 2>/dev/null; [ \"$t\" = \"$2\" ] && { rm -f \"$1/running\"; sp=$p; }; exec 9>&-; sleep 0.2; "
    // A new Tracery taking over (a shell restart, a plugin update: its own
    // marker, a new token) keeps the look: no reload, no flash of Omarchy's
    // look. Only when none comes is Tracery really off.
    + "n=0; while [ \"$n\" -lt \"$4\" ]; do t=; read -r t p < \"$1/running\" 2>/dev/null; "
    + "[ -n \"$t\" ] && [ \"$t\" != \"$2\" ] && exit 0; sleep 0.25; n=$((n + 1)); done; "
    // The shell itself has exited (a restart, a logout): no reload. The
    // next copy, if any, applies its own look; with none, the look goes at
    // Hyprland's next reload, as after a crash. Only a plugin turned off or
    // removed in a shell that lives on reloads.
    + "[ -n \"$sp\" ] && [ ! -d \"/proc/$sp\" ] && exit 0; "
    // Nothing of Tracery's in Hyprland by its status file: no repl at all,
    // which would empty Hyprland's config errors.
    + "s=; read -r s < \"$1/status\" 2>/dev/null; case \"$s\" in \"\"|\"applied 0\"|\"applied 0,\"*) exit 0 ;; esac; "
    + "q='type(rawget(_G, \"tracery\")) == \"table\" and (tracery.loaded_by == \"plugin\" or tracery.loaded_by == \"line\") and #tracery.keys > 0'; "
    + "r=$(timeout 3 hyprctl repl \"$q\" 2>/dev/null); "
    // No answer, or reloads held by Omarchy's guard: the look stays until
    // Hyprland's next reload, and that's said.
    + "case \"$r\" in true) ;; false) exit 0 ;; *) notify-send -a Tracery \"Tracery couldn't take its look off\" "
    + "\"Hyprland didn't answer. The look goes at its next reload (save any file in ~/.config/hypr, or log out and in).\"; exit 0 ;; esac; "
    // Reloads held: no reload could happen anyway, so a new copy (a shell
    // restarted by an update) gets longer to take over before anything is
    // said.
    + "sh -c \"$3\" && { n=0; while [ \"$n\" -lt $(($4 * 5)) ]; do t=; read -r t p < \"$1/running\" 2>/dev/null; "
    + "[ -n \"$t\" ] && [ \"$t\" != \"$2\" ] && exit 0; sleep 0.25; n=$((n + 1)); done; "
    + "[ -n \"$sp\" ] && [ ! -d \"/proc/$sp\" ] && exit 0; "
    + "notify-send -a Tracery \"Tracery is off; its look stays for now\" "
    + "\"Hyprland's reloads are held (an Omarchy update, or auto-reload switched off), so the look goes at Hyprland's next reload.\"; exit 0; }; "
    + "timeout 3 hyprctl reload >/dev/null 2>&1; sleep 0.3; "
    // A reload Hyprland refused (a syntax error in its config) still
    // answers "ok" and keeps the old Lua state: said when the config has
    // errors after it, read with `configerrors`, which leaves the
    // list as it is (a repl would empty it).
    + "e=$(timeout 3 hyprctl -j configerrors 2>/dev/null | jq -r '.[]' 2>/dev/null | tr -d '[:space:]'); "
    + "[ -n \"$e\" ] && notify-send -a Tracery \"Tracery's look may still be on\" "
    + "\"Hyprland's config has errors (hyprctl configerrors): if it didn't reload, the look goes at its next reload that works.\"; exit 0",
    "sh", root.runDir, root.runToken, root.reloadHeld, String(root.takeoverChecks)])
  }

  Component.onCompleted: {
    console.log("tracery: started " + root.version)
    Registry.service = root
    root.markRunning()
    // look.lua's folder now, so its first write never waits on it.
    if (!lookFolder.running) lookFolder.running = true
    root.send({ kind: "leaves" })
  }

  // --- commands: omarchy-shell tracery <fn> ---------------------------------

  ShellIpc {
    target: "tracery"

    // What Tracery is doing, as JSON.
    function status(): string {
      return JSON.stringify({
        version: root.version,
        state: root.applyState,
        status: root.statusText,
        settingsFile: root.settingsPath,
        settingsProblem: root.settingsProblem,
        notes: root.notes,
        settings: root.settings
      }, null, 2)
    }

    // Applies the look again now.
    function apply(): string {
      settingsFile.reload()
      root.applyLook("asked to")
      return "applying"
    }

    // Opens Tracery's panel (Panel.qml).
    function open(): string { return root.openPanel() ? "opened" : "couldn't open the panel" }

    // Wears a look: `omarchy-shell tracery look spring` (omarchy, spring,
    // glide, lively, calm).
    function look(id: string): string {
      var r = root.wearLook(id)
      return r + (root.lastKept ? " (your own settings are kept as the profile \"" + Looks.KEPT + "\")" : "")
    }

    // The next look in that list, for a key that cycles.
    function nextLook(): string { return root.nextLook() }

    // Back to the settings before the last look.
    function undo(): string { return root.undoLook() }

    // Profiles, the user's own looks (in tracery.json): profiles (a JSON list
    // of names), saveProfile <name> (the settings in use), profile <name>
    // (wear it), deleteProfile <name>, exportProfile <name> (to the
    // clipboard), importProfile (from the clipboard), profileText <name>
    // (as text, for a file) and importText <text>.
    function profiles(): string { root.refreshFromDisk(); return JSON.stringify(root.profileNames()) }
    function saveProfile(name: string): string { return root.saveProfile(name) }
    function profile(name: string): string {
      var r = root.wearProfile(name)
      return r + (root.lastKept ? " (your own settings are kept as the profile \"" + Looks.KEPT + "\")" : "")
    }
    function deleteProfile(name: string): string { return root.deleteProfile(name) }
    function exportProfile(name: string): string { return root.exportProfile(name) }
    function importProfile(): string { return root.importProfile() }
    function profileText(name: string): string { return root.profileText(name) || ("there's no profile called \"" + name + "\"") }
    function importText(text: string): string { return root.importProfileText(text) }

    // Shows the motion on the focused window: maximized and back.
    function tryMotion(): string { return root.tryMotion(false) }

    // Tracery's top-bar icon: icon show, icon hide, or icon state
    // ("shown", "hidden"; ", off the bar" when no copy is on a bar).
    function icon(what: string): string {
      if (what === "show") return root.setIcon(true)
      if (what === "hide") return root.setIcon(false)
      if (what === "state") return (root.topBarIconShown ? "shown" : "hidden") + (root.widgetCopies === 0 ? ", off the bar" : "")
      return "icon show, icon hide or icon state"
    }

    // The opt-in Omarchy menu row, Appearance > Tracery: menu add, menu
    // remove, or menu state ("ours", "theirs", "none").
    function menu(what: string): string {
      if (what === "add") return root.setMenuRow(true)
      if (what === "remove") return root.setMenuRow(false)
      if (what === "state") return root.menuRowState()
      return "menu add, menu remove or menu state"
    }

    // The optional startup line in looknfeel.lua: line add, line remove, or
    // line state ("ours", "theirs", "none").
    function line(what: string): string {
      if (what === "add") return root.setStartupLine(true)
      if (what === "remove") return root.setStartupLine(false)
      if (what === "state") return root.startupLineState()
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
      return root.setSetting(path, parsed)
    }
  }
}
