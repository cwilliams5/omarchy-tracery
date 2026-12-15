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
Item {
  id: root

  // Injected by the Omarchy service-plugin host.
  property var shell: null
  property var manifest: null

  readonly property string version: "1.0.5"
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
      var t = text()
      // Read empty after it had text: maybe an editor saving in place
      // (emptied, then written). Looked at again a moment later, and taken
      // for "no settings" only if it's still empty, so the gap never
      // becomes the last good settings.
      if (String(t || "").trim() === "" && root.memoryText !== "") {
        emptyRecheck.restart()
        return
      }
      emptyRecheck.stop()
      root.readText(t)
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
        // As a broken file: at start-up the line's file holds no look
        // either, so it never loads an earlier session's.
        root.lineFileOmarchysIfNothingApplied()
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
      // The view keeps the text that failed and would skip the same text
      // next time: pointed at the file afresh, so a retry is written.
      Qt.callLater(root.reattachSettingsFile)
      root.saveError = "it couldn't be saved (" + FileViewError.toString(error) + "; is it, or its folder, read-only?)"
    }
  }

  Timer {
    id: emptyRecheck
    interval: 300
    onTriggered: {
      diskCheck.path = root.settingsPath
      diskCheck.reload()
      root.readText(diskCheck.text())
    }
  }

  // A FileView keeps the text of a write that failed and skips the same
  // text later, silently: every write goes through a view pointed at its
  // file afresh, so a retry is really written (and fails again, said, if
  // the cause is still there).
  function freshPath(view, path) {
    view.path = ""
    view.path = path
  }
  // A write counts only once the file reads back as written: Quickshell's
  // FileView reports a write as saved even when its atomic commit failed
  // (fileview.cpp only prints that), and for a small file a full disk or a
  // quota shows up only at the commit. Read through a view of its own,
  // blocking, pointed at the file afresh. "" when the file holds `text`,
  // else why not.
  FileView {
    id: readBack
    blockAllReads: true
    printErrors: false
    property int readError: -1
    onLoadFailed: function(error) { readError = error }
  }
  // Whether the text a view read is the file byte for byte when written
  // back as UTF-8: Qt drops a byte-order mark and turns bytes that aren't
  // UTF-8 into U+FFFD, so writing the text back would change them.
  function roundTrips(view, text) {
    var bytes = view.data()
    var n = bytes && bytes.byteLength !== undefined ? bytes.byteLength : -1
    return n === unescape(encodeURIComponent(text)).length && text.indexOf("\uFFFD") < 0
  }
  function readsBack(path, text) {
    readBack.readError = -1
    root.freshPath(readBack, path)
    var got = readBack.text()
    var ok = readBack.readError === -1 && got === text
    readBack.path = ""
    return ok ? "" : "it didn't read back as written: the disk may be full, or another program changed it"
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
  onSettingsProblemChanged: {
    if (root.settingsProblem === "") {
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
      var problem = root.settingsProblem
      if (problem === "" || problem === Registry.notifiedProblem) return
      Registry.notifiedProblem = problem
      console.warn("tracery: " + root.settingsPath + ": " + problem)
      var effect = root.settingsError !== ""
        ? (root.settings === null ? "Tracery applies nothing new until it's fixed."
          : "Those settings keep their last good values (Omarchy's, if there were none), and Tracery won't save changes over the file until it's fixed.")
        : "Changes can't be saved."
      root.notify("Tracery's settings file has a problem", root.settingsPath + " has a problem (Tracery's panel, or omarchy-shell tracery status, says which). " + effect)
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

  // Points the watching FileView at the path afresh: after a change it
  // missed, after a write that failed (the view would skip the same text),
  // and once a first save has created the file (belt and braces: a watch
  // only misses a file whose folder didn't exist).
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
  // it was worn as: its name goes.
  function setSetting(path, value) {
    return root.setSettings([[path, value]])
  }

  // One or several settings in one save, each checked; any refused, none
  // saved. Worked out against the file as read just before the save: a
  // wobble number set (or "own" picked) while a preset is on makes it your
  // own, from the preset's numbers (Generator.wobbleEdits). A change to
  // motion, tiled or floating drops the worn look's name. The journal gets
  // the settings' names only, never their values (an app's class can name
  // a site). `changes`: [[path, value], ...].
  function setSettings(changes) {
    var given = Array.isArray(changes) ? changes : []
    return root.change(function(data) {
      var list = Generator.wobbleEdits(data && data.wobble, given)
      var r = { ok: true, data: data }
      for (var i = 0; i < list.length && r.ok; i++) r = Settings.withChange(r.data, list[i][0], list[i][1])
      if (r.ok && list.some(function(c) { return /^(motion|tiled|floating)\./.test(String(c[0])) })) delete r.data.look
      return r
    }, "set " + given.map(function(c) { return String(c[0]) }).join(", "))
  }

  // The look the settings really are (a name in the file that doesn't match
  // them shows as none).
  readonly property string wornLook: Looks.wornLook(root.settingsData)
  // The panel's tab, kept here (Omarchy destroys a hidden panel), so it
  // opens again where it was.
  property string panelTab: "tiled"
  // Wears a look (Looks.js): motion and decoration replaced, the apps and
  // everything else kept. Any of its settings can be changed back by hand;
  // the "omarchy" look is Omarchy's own.
  // Settings of one's own (no shipped look as worn) are copied to the
  // backups folder first (backups/tracery.json, one slot: the last settings
  // of one's own a look replaced), with a blocking write; when the copy
  // can't be made, the look isn't worn. No undo, by design.
  function wearLook(id) {
    root.refreshFromDisk()
    var data = root.settingsData
    var own = !!data && Looks.wornLook(data) === "" && Looks.SECTIONS.some(function(k) {
      return data[k] !== null && typeof data[k] === "object" && Object.keys(data[k]).length > 0
    })
    if (own && root.settingsError === "" && Looks.byId(id)) {
      if (!root.stateFolderDone) return "not saved: Tracery's folder for the copy of your own settings isn't made yet; try again in a moment"
      if (!root.statePrivate) {
        var why = root.stateFolderWhy
        root.recheckStateFolder()
        return "not saved: your own settings would be copied first, and Tracery keeps no backups in " + root.stateDir + ": " + why + ". Fix that, then try again"
      }
      if (!root.stateFolderIntact()) return "not saved: Tracery's folder for the copy of your own settings is being checked again; try again in a moment"
      ownCopy.failed = ""
      root.freshPath(ownCopy, root.backupDir + "/tracery.json")
      ownCopy.setText(root.memoryText)
      if (ownCopy.failed === "") ownCopy.failed = root.readsBack(root.backupDir + "/tracery.json", root.memoryText)
      if (ownCopy.failed !== "") return "not saved: your own settings couldn't be copied to " + root.backupDir + " first (" + ownCopy.failed + ")"
    }
    return root.change(function(d) { return Looks.wear(d, id) }, "look " + id)
  }
  FileView {
    id: ownCopy
    blockWrites: true
    printErrors: false
    property string failed: ""
    onSaveFailed: function(error) { ownCopy.failed = FileViewError.toString(error) }
  }
  function nextLook() {
    root.refreshFromDisk()
    return root.wearLook(Looks.next(Looks.wornLook(root.settingsData)))
  }

  // Every save goes through here: the file read again first, refused while
  // it has a problem, `edit` (data -> { ok, data } or { ok: false, why })
  // applied to what's on disk, written atomically. Returns "saved", "saved
  // (unchanged)" or "not saved: <why>".
  function change(edit, what) {
    if (root.settingsPath === "") return "not saved: neither XDG_CONFIG_HOME nor HOME is an absolute path, so Tracery has no settings file"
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
    // memory back): nothing that depends on this save may follow it. One
    // that "saved" but doesn't read back failed too: the same way back.
    if (root.saveError === "") {
      var back = root.readsBack(root.settingsPath, text)
      if (back !== "") {
        root.readText(disk)
        Qt.callLater(root.reattachSettingsFile)
        root.saveError = "it couldn't be saved (" + back + ")"
      }
    }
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
  // look.lua in this Hyprland's runtime folder (runDir): the same look, for
  // the optional line in looknfeel.lua that loads it while Hyprland loads its
  // config (before Omarchy's toggles, with no eval and no gap after each
  // reload). Written whenever it would change, whether or not the line is
  // there, and only once that folder is known to be private (the line runs
  // whatever is there, so it never lives anywhere another account could
  // change it); it does nothing while Tracery isn't running.
  readonly property string lookPath: root.runDir === "" ? "" : root.runDir + "/look.lua"
  property string lookWritten: ""
  property string lookPending: ""
  // The one writer of look.lua. Writes block (a small file), so a write is
  // in place before anything that follows it, a reload above all.
  FileView {
    id: lookFileView
    printErrors: false
    blockWrites: true
    property string failed: ""
    onSaveFailed: function(error) { failed = FileViewError.toString(error) }
  }
  // Writes look.lua (its folder already checked private) and reads it back;
  // a write that failed is said, and forgotten so the same look is written
  // again next time.
  function putLookFile(text) {
    lookFileView.failed = ""
    root.freshPath(lookFileView, root.lookPath)
    lookFileView.setText(text)
    var why = lookFileView.failed !== "" ? lookFileView.failed : root.readsBack(root.lookPath, text)
    if (why === "") return
    root.lookWritten = ""
    root.lookFileFailed(why)
  }
  // Tracery's state folder: backups/, copies of the user's files from before
  // Tracery changed them. Made private (0700) at start and checked: a real
  // folder (not a link), owned by the user, 0700, backups/ too. Nothing is
  // written there until that check passes, and never when it fails (no
  // backup, so no change that needs one). One step under a deadline (a
  // process that can't start sends no "exited").
  readonly property string stateDir: root.underHome("XDG_STATE_HOME", "/.local/state", "/tracery")
  // The one way Tracery makes a folder of its own private (the state folder
  // and its backups, the runtime folders): see the stateFolder step.
  // The test a folder of Tracery's passes before anything in it is read or
  // written (the runtime folders at start and at the teardown): a real
  // folder (not a link), the user's own, 0700. Only the permission bits
  // count (a setgid bit, from a setgid parent, doesn't open it), as in the
  // startup line's check.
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
    // Everything after the check (making, chmodding, the token, removing
    // 1.0.0's look.lua) happens in the resolved folder, never through the
    // path as given, and the step prints it ("dir ..."): the backups are
    // written there too (stateDirResolved).
    command: ["timeout", "5", "sh", "-c", "umask 077; " + root.privFunction
      + "uid=$(id -u); ug=$(id -g); pg=; [ \"$(id -gn)\" = \"$(id -un)\" ] && [ -z \"$(getent group \"$ug\" | cut -d: -f4)\" ] && pg=1; h=$(realpath -e -- \"$3\" 2>/dev/null); "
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
      // The token of this check (this copy's), in backups/ (where the
      // writes go: deleting either folder takes it), read back before each
      // write there (stateFolderIntact).
      + "rm -f -- \"$d/backups/.checked\" && printf '%s\\n' \"$2\" > \"$d/backups/.checked\" || fail \"$1/backups couldn't be written\"; printf 'dir %s\\n' \"$d\"",
      "sh", root.stateDir, root.runToken, root.home]
    stdout: StdioCollector { id: stateFolderOut }
    onExited: function(exitCode) { root.stateFolderSettled(exitCode === 0, String(stateFolderOut.text || "")) }
  }
  Timer {
    id: stateFolderWatchdog
    interval: 7000
    onTriggered: root.stateFolderSettled(false, "its check didn't finish in time")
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
  // An earlier release's startup line (left by an update) loads whatever
  // its folder holds, without checks: Tracery replaces it itself (rule 2's
  // one exception, decided with Cody, 2026-12-04), once both folder checks
  // have settled. Replace only: exactly one of Tracery's own earlier
  // blocks, swapped for this version's byte for byte; the rest of the file
  // untouched; a block changed by hand is never touched. A copy of the file
  // first (the state folder's backups, or the private runtime folder,
  // cleared at logout), or no change unasked. The swap is a compare-and-
  // swap (lineSwapScript); the new block gets the look only once it's in.
  // Three tries a copy (each later folder check tries again).
  property int oldLineTries: 0
  // Why an earlier release's line couldn't be replaced, for the status.
  property string oldLineWhy: ""
  // Successful edits of the line, for the panel to show (an update made
  // while it's open).
  property int lineEdits: 0
  function updateOldLine() {
    if (!root.stateFolderDone || !root.runDirChecked || root.oldLineTries >= 3 || root.oldLineJob !== null) return
    var text = root.readLooknfeel()
    if (text === undefined || text === null || StartupLine.state(text) !== "old") return
    root.oldLineTries++
    if (!root.roundTrips(looknfeelFile, text))
      return root.oldLineFailed(root.looknfeelPath + " holds bytes Tracery can't write back as they were (a byte-order mark, or text that isn't UTF-8), so it's left")
    var result = StartupLine.add(text)
    if (!result.ok || !result.updated) return
    // A copy of the file first, or no change unasked.
    var copied = ""
    if (root.statePrivate && root.stateFolderIntact() && root.writeCopy(root.backupDir + "/looknfeel.lua", text) === "")
      copied = "A copy of the file before is in Tracery's backups folder."
    else if (root.runDirPrivate && root.runDirIntact("") && root.writeCopy(root.runDir + "/looknfeel.lua.before", text) === "")
      copied = "A copy of the file before is in Tracery's runtime folder until you log out."
    else {
      root.oldLineFailed("no copy of " + root.looknfeelPath + " could be kept first (Tracery's folders couldn't be used), so Tracery doesn't change it unasked")
      return
    }
    // look.lua keeps no look until the swap is in (the old line must never
    // get one): the reload the swap sets off goes in by eval, and the new
    // block has the look from the next.
    var bytes = unescape(encodeURIComponent(result.text)).length
    var nonce = "run" + Date.now() + "-" + root.oldLineTries
    root.oldLineJob = { text: text, newText: result.text, copied: copied, nonce: nonce }
    lineSwap.command = ["timeout", "5", "sh", "-c", root.lineSwapScript, "sh", root.looknfeelPath, Qt.md5(text), String(bytes), Qt.md5(result.text), nonce]
    lineSwap.pending = result.text
    lineSwap.stdinEnabled = true
    lineSwap.running = true
    lineSwapWatchdog.restart()
  }
  // The swap of an earlier release's line is a compare-and-swap on the live
  // file, since it runs unasked, at start, when other programs may be
  // saving it too: the new text is written beside looknfeel.lua (its real
  // folder, links resolved; over stdin, never argv), exchanged with it
  // atomically (mv --exchange: renameat2's RENAME_EXCHANGE), and what came
  // out compared with what Tracery read (md5). A save that landed between
  // the read and the exchange comes back out and is exchanged back in. The
  // temp file's path is printed first; it's removed only where it holds
  // Tracery's own text (checked by md5), and kept wherever it might hold
  // someone's save, a script stopped midway included. The service decides
  // from the disk (the line's state, whether the temp file is still
  // there), the exit only adding the reason: 0 swapped; 5 changed
  // meanwhile, put back; 6 the swap-back failed; 7 put back, but a second
  // save came out (kept); 8 the file isn't byte for byte what Tracery read;
  // 4 no atomic exchange in this mv (coreutils 9.5 or later), 9 the
  // exchange refused (a filesystem without it): no change unasked; 3
  // anything else (a file that isn't the user's own,
  // regular and writable: a read-only one stays as it is).
  readonly property string lineSwapScript: "umask 077; f=$(realpath -e -- \"$1\") || exit 3; [ -f \"$f\" ] && [ -O \"$f\" ] && [ -w \"$f\" ] || exit 3; "
    + "h=$(mv --help 2>/dev/null); case \"$h\" in *--exchange*) ;; *) exit 4 ;; esac; case \"$h\" in *--no-copy*) ;; *) exit 4 ;; esac; "
    // The file byte for byte as Tracery read it, or no change (a save since,
    // or bytes Tracery can't write back as they were: a byte-order mark,
    // text that isn't UTF-8).
    + "[ \"$(md5sum < \"$f\" | cut -c1-32)\" = \"$2\" ] || exit 8; "
    + "t=$(mktemp -p \"$(dirname -- \"$f\")\" .tracery-looknfeel.XXXXXX) || exit 3; "
    // Its path first, so the service knows where to look whatever happens.
    + "printf '%s %s\\n' \"$5\" \"$t\"; keep=; trap '[ -n \"$keep\" ] || rm -f -- \"$t\"' EXIT; "
    + "head -c \"$3\" > \"$t\" && [ \"$(md5sum < \"$t\" | cut -c1-32)\" = \"$4\" ] && chmod --reference=\"$f\" -- \"$t\" || exit 3; "
    // From the exchange on, $t may hold someone's save: removed only where
    // it's known to hold Tracery's own text, never by the clean-up (which
    // also runs when the script is stopped).
    + "keep=1; mv -T --no-copy --exchange -- \"$t\" \"$f\" || { rm -f -- \"$t\"; exit 9; }; "
    + "[ \"$(md5sum < \"$t\" | cut -c1-32)\" = \"$2\" ] && { rm -f -- \"$t\"; exit 0; }; "
    // A save landed between the check and the exchange: it's in $t. Put
    // back; $t removed only if what came out is Tracery's own new text.
    + "mv -T --no-copy --exchange -- \"$t\" \"$f\" || exit 6; "
    + "[ \"$(md5sum < \"$t\" | cut -c1-32)\" = \"$4\" ] && { rm -f -- \"$t\"; exit 5; }; "
    + "exit 7"
  property var oldLineJob: null
  Process {
    id: lineSwap
    property string pending: ""
    stdinEnabled: true
    stdout: StdioCollector { id: lineSwapOut }
    onStarted: {
      lineSwap.write(lineSwap.pending)
      lineSwap.pending = ""
      lineSwap.stdinEnabled = false
    }
    onExited: function(exitCode) { root.oldLineSwapped(exitCode) }
  }
  // A swap that can't start sends no "exited": settled as failed.
  Timer {
    id: lineSwapWatchdog
    interval: 8000
    onTriggered: root.oldLineSwapped(124)
  }
  function oldLineSwapped(code) {
    var job = root.oldLineJob
    if (job === null) return
    root.oldLineJob = null
    lineSwapWatchdog.stop()
    if (lineSwap.running) lineSwap.running = false
    // Decided from the disk, the exit only adding the reason: the line's
    // state, and the temp file (its path printed first) if it's still there.
    // Its content says what it is: the file as Tracery read it, Tracery's
    // own new text, or else a save another program made meanwhile.
    // This run's line only (named by its nonce), never an earlier run's.
    var tmp = ""
    String(lineSwapOut.text || "").split("\n").forEach(function(l) { if (l.indexOf(job.nonce + " /") === 0) tmp = l.slice(job.nonce.length + 1) })
    var held = tmp.indexOf("/") === 0 && tmp.indexOf("/.tracery-looknfeel.") > 0 ? root.readChecked(tmp) : null
    var keptNote = held === null ? ""
      : held === job.text ? "; the file as it was before is left in " + tmp
      : held === job.newText ? "; Tracery's unused new text is left in " + tmp
      : "; a save another program made to it meanwhile is kept, unchanged, in " + tmp
    var other = held !== null && held !== job.text && held !== job.newText
    var now = root.readLooknfeel()
    var line = now === undefined || now === null ? "" : StartupLine.state(now)
    if (line === "ours") {
      root.oldLineWhy = keptNote === "" ? "" : "Tracery updated its line in " + root.looknfeelPath + keptNote
      root.lineAdded = job.newText
      root.lineEdits++
      root.writeLookFile(root.lastGoodLook, true)
      if (code === 8 && !other) return  // done already, by another copy of Tracery
      console.log("tracery: replaced an earlier release's startup line in " + root.looknfeelPath + keptNote)
      if (other) root.notify("Tracery updated looknfeel.lua, but another save needs a look", "A save another program made at the same moment is kept next to the file. Tracery's panel, or omarchy-shell tracery status, says where.")
      else root.notify("Tracery updated its line in looknfeel.lua", "The line an earlier Tracery added loaded your look without checks; this version's is in its place. " + job.copied)
      return
    }
    var why = now === null ? "there's no " + root.looknfeelPath + " any more"
      : now === undefined ? root.looknfeelPath + " couldn't be read after the swap"
      : code === 4 ? "this system's mv has no atomic exchange (coreutils 9.5 or later), so Tracery doesn't change " + root.looknfeelPath + " unasked: another program's save could be lost"
      : code === 9 ? "the filesystem holding " + root.looknfeelPath + " refused the atomic exchange, so Tracery doesn't change it unasked"
      : code === 8 ? root.looknfeelPath + " isn't byte for byte what Tracery read (saved again since), so it's left"
      : code === 5 || code === 7 ? root.looknfeelPath + " changed while Tracery was updating it; that save was put back, and the old line left"
      : root.looknfeelPath + " couldn't be replaced (exit " + code + ")"
    root.oldLineFailed(why + keptNote)
    if (other) root.notify("Another save to looknfeel.lua needs a look", "A save another program made while Tracery tried to update its line is kept next to the file. Tracery's panel, or omarchy-shell tracery status, says where.")
  }
  // An earlier release's line left in place: said (once), with the reason
  // in the status and the panel; it gets no look, and the panel's Update
  // can do it.
  function oldLineFailed(why) {
    root.oldLineWhy = why
    console.warn("tracery: couldn't replace an earlier release's startup line: " + why)
    root.notifyOnce("old-line", "An older Tracery line is in looknfeel.lua", "It loads without this version's checks, and Tracery couldn't replace it (Tracery's panel, or omarchy-shell tracery status, says why). Tracery hands it no look; press Update under \"Load with Hyprland\".")
  }
  // The panel opening (where Add is pressed): a folder refused before is
  // checked again, so one put right meanwhile is used at once.
  function recheckStateFolderIfRefused() {
    if (root.stateFolderDone && !root.statePrivate) root.recheckStateFolder()
  }
  // Each folder is checked once, at start, but one deleted since would be
  // made again by the next write, open (FileView makes missing folders,
  // 0755). So before a write there, what the check left must still be
  // there: the state folder's token, the runtime folder's marker. If it
  // isn't, the folder is checked again.
  FileView {
    id: checkedView
    blockAllReads: true
    printErrors: false
    property int readError: -1
    onLoadFailed: function(error) { readError = error }
  }
  function readChecked(path) {
    checkedView.readError = -1
    root.freshPath(checkedView, path)
    var text = checkedView.text()
    if (checkedView.readError !== -1) text = null
    checkedView.path = ""
    return text
  }
  // The state folder still the one checked: true; else it's checked again
  // (the write waiting on it is refused: "try again").
  function stateFolderIntact() {
    if (root.readChecked(root.backupDir + "/.checked") === root.runToken + "\n") return true
    console.warn("tracery: " + root.stateDir + " changed since it was checked; checking it again")
    root.recheckStateFolder()
    return false
  }
  // The state folder's step again (a write refused meanwhile): after a
  // check that failed, each refused write runs it once more, so a folder
  // put right is used again without restarting Tracery.
  function recheckStateFolder() {
    root.stateFolderDone = false
    root.statePrivate = false
    root.checkStateFolder()
  }
  // The runtime folder still the one checked (its marker there): true; else
  // it's checked again and the marker put back, then `reason`'s apply made
  // (applyAfterRunDir).
  function runDirIntact(reason) {
    if (root.readChecked(root.runDir + "/running") !== null) return true
    console.warn("tracery: " + root.runDir + " lost its marker since it was checked; checking it again")
    root.runDirChecked = false
    root.runDirPrivate = false
    if (reason) root.applyAfterRunDir = reason
    root.markRunning()
    return false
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
  // Settings unreadable before anything was applied in this run: Hyprland
  // has Omarchy's look, so the line's file says the same (an earlier
  // session's look.lua would load at the next reload).
  function lineFileOmarchysIfNothingApplied() {
    if (root.settings !== null || root.lastGoodLook !== "") return
    // A new copy of the service (a plugin reload) while Hyprland has the
    // look: the line's file keeps it. Only a new session's start (nothing
    // of Tracery's in Hyprland) empties it.
    if (!root.nothingInHyprland()) return
    root.lastGoodLook = Generator.lookFile(Settings.defaults(), { version: root.version, leaves: root.leaves })
    root.writeLookFile(root.lastGoodLook)
  }
  // The look file for the last look Hyprland took: written after an
  // "ok", never before, so the line never reloads a look Hyprland refused.
  property string lastGoodLook: ""
  // What look.lua holds while looknfeel.lua has a Tracery block other than
  // this version's exactly (an earlier release's, which checks nothing
  // before loading, or one changed by hand): no look.
  readonly property string lookForOtherLine: "-- Tracery hands its look only to its current startup line, exactly as it writes it.\n"
  // lineChanging: the line is being added, updated or removed (an earlier
  // release's goes either way).
  function writeLookFile(text, lineChanging) {
    if (text && !lineChanging) {
      var line = root.startupLineState()
      if (line === "old" || line === "theirs" || line === "unreadable") text = root.lookForOtherLine
    }
    if (!text || text === root.lookWritten) return
    root.lookWritten = text
    // Its folder checked first (once): until then there's no look.lua for
    // the line to load, old or new; and none at all in a folder that isn't
    // private.
    if (!root.runDirChecked) {
      root.lookPending = text
      return
    }
    if (!root.runDirPrivate) return
    if (!root.runDirIntact("")) {
      root.lookPending = text
      return
    }
    root.putLookFile(text)
  }

  // The line itself, in looknfeel.lua (StartupLine.js): added or removed
  // only on the user's request, as one marked block, byte for byte.
  // Where Omarchy loads it from (default/hypr/bootstrap.lua: ~/.config,
  // whatever XDG_CONFIG_HOME says).
  readonly property string looknfeelPath: root.home === "" ? "" : root.home + "/.config/hypr/looknfeel.lua"
  FileView {
    id: looknfeelFile
    blockAllReads: true
    printErrors: false
    // Why the last read failed (-1: it didn't), so an unreadable file is
    // never taken for an empty one.
    property int readError: -1
    onLoadFailed: function(error) { readError = error }
    // Writes block, so a change is reported only once it's on disk.
    blockWrites: true
    property string failed: ""
    onSaveFailed: function(error) { failed = FileViewError.toString(error) }
  }
  FileView {
    id: backupView
    printErrors: false
    blockWrites: true
    property string failed: ""
    onSaveFailed: function(error) { failed = FileViewError.toString(error) }
  }
  // The file as it was before Tracery's last change to it, kept in
  // ~/.local/state/tracery/backups/ (never next to the user's config, where
  // it would be clutter a dotfile manager picks up). Written first, before
  // the change, blocking: "" when it's on disk, else why not (and then the
  // change isn't made). Never into a folder that isn't private.
  readonly property string backupDir: (root.stateDirResolved || root.stateDir) + "/backups"
  function backup(name, text) {
    if (!root.stateFolderDone) return "Tracery's backup folder isn't made yet; try again in a moment"
    // Refused by the last check: said with its reason, and checked again
    // (put right, the next try goes).
    if (!root.statePrivate) {
      var why = root.stateFolderWhy
      root.recheckStateFolder()
      return "Tracery keeps no backups in " + root.stateDir + ": " + why + ". Fix that, then try again"
    }
    if (!root.stateFolderIntact()) return "Tracery's backup folder is being checked again; try again in a moment"
    var failed = root.writeCopy(root.backupDir + "/" + name, text)
    if (failed !== "") console.warn("tracery: couldn't keep a backup in " + root.backupDir + " (" + failed + ")")
    return failed
  }
  // A copy of a file's text at path (in a folder already checked private),
  // blocking and read back: "" when it's on disk, else why not.
  function writeCopy(path, text) {
    backupView.failed = ""
    root.freshPath(backupView, path)
    // A view pointed afresh holds "", and FileView skips a write of the text
    // it holds: a copy of an empty file (an empty looknfeel.lua) would
    // never be written, and an older copy would stay in its place. So an
    // empty text goes in as one character first, then "".
    if (text === "") backupView.setText("\n")
    backupView.setText(text)
    if (backupView.failed === "") backupView.failed = root.readsBack(path, text)
    return backupView.failed
  }
  // looknfeel.lua's text; null when there's none; undefined when it can't
  // be read (then nothing is written to it).
  function readLooknfeel() {
    if (root.looknfeelPath === "") return undefined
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
    if (root.oldLineJob !== null) return "not changed: Tracery is updating its line in " + root.looknfeelPath + " right now; try again in a moment"
    var text = root.readLooknfeel()
    if (text === undefined) return "not changed: " + root.looknfeelPath + " couldn't be read"
    if (text === null) return "not changed: there's no " + root.looknfeelPath
    if (!root.roundTrips(looknfeelFile, text)) return "not changed: " + root.looknfeelPath + " holds bytes Tracery can't write back as they were (a byte-order mark, or text that isn't UTF-8); add or remove the lines by hand (omarchy-shell tracery line text prints them)"
    var result = on ? StartupLine.add(text) : StartupLine.remove(text)
    if (!result.ok) return "not changed: " + root.looknfeelPath + ": " + result.why
    if (!result.changed) return on ? "already there" : "not there"
    var kept = root.backup("looknfeel.lua", text)
    if (kept !== "") return "not changed: " + root.looknfeelPath + ": its backup couldn't be made (" + kept + ")"
    // The look file first (the last look Hyprland took), so the line finds
    // it when Hyprland reloads on the save; put back as it was (no look for
    // a block that isn't this version's) if the change doesn't go.
    root.writeLookFile(root.lastGoodLook, true)
    // Read again just before it's replaced: a save made since the first read
    // (an editor, a dotfiles tool, an Omarchy migration appending to the
    // file) is refused, not overwritten. (One landing in the instant between
    // this read and the atomic rename below can still be lost.)
    if (root.readLooknfeel() !== text) {
      root.writeLookFile(root.lastGoodLook)
      return "not changed: " + root.looknfeelPath + " changed while Tracery was editing it; try again"
    }
    looknfeelFile.failed = ""
    looknfeelFile.setText(result.text)
    if (looknfeelFile.failed === "") looknfeelFile.failed = root.readsBack(root.looknfeelPath, result.text)
    if (looknfeelFile.failed !== "") {
      root.writeLookFile(root.lastGoodLook)
      return "not changed: " + root.looknfeelPath + " couldn't be saved (" + looknfeelFile.failed + ")"
    }
    root.lineEdits++
    root.oldLineWhy = ""
    console.log("tracery: " + (on ? "added" : "removed") + " the startup line in " + root.looknfeelPath)
    // Added: checked at Hyprland's next reload; if Hyprland then lists an
    // error in looknfeel.lua, that's said (lineAddedCheck).
    root.lineAdded = on ? result.text : null
    return on ? (result.updated ? "updated" : "added") : "removed"
  }
  // The file as Tracery wrote it with the line just added, until a reload
  // shows looknfeel.lua still loads; null otherwise.
  property var lineAdded: null
  // After a reload with errors listed: when the line was just added, the
  // file is still exactly as Tracery wrote it and an error names
  // looknfeel.lua, the user is told how to take the line out (once). The
  // file is never put back by Tracery: reading it, comparing and writing
  // the old text could overwrite a save made in between. True when said.
  function lineAddedCheck(errors) {
    var added = root.lineAdded
    if (added === null) return false
    root.lineAdded = null
    if (!errors.some(function(e) { return e.indexOf("looknfeel.lua") !== -1 })) return false
    if (root.readLooknfeel() !== added) return false
    console.warn("tracery: Hyprland lists an error in " + root.looknfeelPath + " since the startup line went in")
    root.notify("Hyprland lists an error in looknfeel.lua", "It came after Tracery's lines went in. To take them out, press Remove under \"Load with Hyprland\" in Tracery's panel, or run omarchy-shell tracery line remove.")
    return true
  }

  function applyLook(reason) {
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
    var empty = Generator.plan(root.settings, { leaves: root.leaves }).steps.length === 0
    var code = Generator.chunk(root.settings, { version: root.version, leaves: root.leaves })
    // An empty look (no tracery.json, or nothing set) when nothing of
    // Tracery's is in Hyprland: skip the eval, which would only empty
    // Hyprland's list of config errors. Nothing is there
    // when the last look applied was empty, or when the status file says no
    // Tracery set anything in this session (none, or "applied 0"). When an
    // earlier copy left a look, the file says so and the eval takes it off.
    if (empty && root.nothingInHyprland()) {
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
    if (hyprctl.running) {
      root.queued = request
      return
    }
    root.running = request
    if (request.label) console.log("tracery: " + request.label)
    var argv = ["timeout", "5", "hyprctl"]
    if (request.kind === "apply") {
      // The look goes to Hyprland as a file it loads, never as an argument
      // (every account can read a process's arguments in /proc, and app
      // classes are in the look): written, blocking, into this Hyprland's
      // own runtime folder ($XDG_RUNTIME_DIR is private) just before the
      // eval. One hyprctl at a time, so it isn't rewritten while Hyprland
      // reads it.
      // The folder still the one checked (else checked again, and the
      // apply made after: a queued apply waits for that too).
      if (!root.runDirIntact("the runtime folder checked again")) {
        root.running = null
        var waiting = root.queued
        root.queued = null
        if (waiting && waiting.kind !== "apply") root.send(waiting)
        return
      }
      applyFile.failed = ""
      root.freshPath(applyFile, root.applyPath)
      applyFile.setText(request.code)
      if (applyFile.failed === "") applyFile.failed = root.readsBack(root.applyPath, request.code)
      if (applyFile.failed !== "") {
        root.running = null
        root.applyState = "error"
        root.statusText = "couldn't write the look for Hyprland to " + root.applyPath + " (" + applyFile.failed + ")"
        console.warn("tracery: " + root.statusText)
        root.notifyOnce("apply file", "Tracery couldn't apply your look", root.statusText + ".")
        if (root.queued) {
          var next = root.queued
          root.queued = null
          root.send(next)
        }
        return
      }
      argv = argv.concat(["eval", Generator.evalFile(root.applyPath)])
    }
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

  // What Hyprland loaded, as the chunk recorded it on its last run (by
  // eval or by the startup line) in $XDG_RUNTIME_DIR/tracery/<instance>/state:
  //   <by> <sig> <keys> <events> <time> <ok|error>
  //   <the status in words>
  // (events: how many reload events a Lua state with the line's look has
  // seen, counted on across loads; see configReloaded.)
  // Read from there rather than asked with `hyprctl repl` (every repl
  // empties Hyprland's list of config errors). Every question about what's
  // in Hyprland is answered here: { by, sig, keys, events, time, ok,
  // status }, or null when there's no record (none yet this session: the
  // runtime folder is usually new at each login).
  FileView {
    id: stateFile
    path: root.runDir === "" ? "" : root.runDir + "/state"
    blockAllReads: true
    printErrors: false
  }
  function hyprlandLook() {
    stateFile.reload()
    var lines = String(stateFile.text() || "").split("\n")
    var f = /^(plugin|line) (\S+) (\d+) (\d+) (\d+) (ok|error)$/.exec(lines[0])
    if (!f) return null
    return { by: f[1], sig: f[2], keys: parseInt(f[3], 10), events: parseInt(f[4], 10), time: parseInt(f[5], 10), ok: f[6] === "ok", status: (lines[1] || "").trim() }
  }
  // Nothing of Tracery's in Hyprland by the record: none, or a look that
  // set nothing (keys 0, maybe with things stood down).
  function nothingInHyprland() {
    var look = root.hyprlandLook()
    return look === null || look.keys === 0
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
      if (root.unreachable >= 3) root.notifyOnce("apply unreachable", "Tracery can't reach Hyprland", (exitCode === 124 ? "Hyprland didn't answer" : "hyprctl failed (exit " + exitCode + ")") + ". Your look isn't applied.")
      return
    }
    root.fail(request, reply)
  }

  // The chunk's own summary, from the file it writes; and part of the look
  // this Hyprland doesn't have, said once.
  function readStatus() {
    var look = root.hyprlandLook()
    // A count below the ones taken: the record was started again (its
    // folder emptied); count on from there.
    if (look !== null && look.events < root.seenEvents) root.seenEvents = look.events
    root.statusText = look !== null && look.status !== "" ? look.status : "applied"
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
  function notifyOnce(key, title, body) {
    if (Registry.notified[key]) return
    Registry.notified[key] = true
    root.notify(title, body)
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
  // /proc. The details are in the status (the panel, `status`).
  function notify(title, body) {
    Quickshell.execDetached(["notify-send", "-a", "Tracery", title, body])
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event) root.hyprEvent(String(event.name))
    }
  }
  // How many of the record's reload events this service has taken (one
  // per configreloaded; all of them at its start). See configReloaded.
  property int seenEvents: 0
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
    path: root.runDir === "" ? "" : root.runDir + "/shadow"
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
    var look = root.hyprlandLook()
    var lineSaw = look !== null && look.events > root.seenEvents
    if (lineSaw) root.seenEvents++
    // The line ran: a line just added loads.
    if (lineSaw) root.lineAdded = null
    // The current look was in: nothing to send (no eval, so Hyprland's list
    // of config errors stays as it was).
    if (root.settings !== null && lineSaw && look.ok && look.sig === Generator.lookSig(root.settings, { version: root.version, leaves: root.leaves })) {
      console.log(look.by === "line" ? "tracery: the startup line loaded the look; nothing to send" : "tracery: Hyprland kept the look through this reload; nothing to send")
      root.applyState = "applied"
      root.reloadedForApply = false
      root.readStatus()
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
    if (!lineSaw && root.startupLineState() === "ours") {
      if (!configErrorsCheck.running && !configErrorsWatchdog.running) {
        configErrorsCheck.settled = false
        configErrorsCheck.running = true
        configErrorsWatchdog.restart()
      }
      return
    }
    root.applyLook("config reloaded")
  }
  Process {
    id: configErrorsCheck
    command: ["timeout", "3", "hyprctl", "-j", "configerrors"]
    stdout: StdioCollector { id: configErrorsOut }
    property bool settled: true
    onExited: function(exitCode) { root.configErrorsRead(String(configErrorsOut.text || ""), exitCode !== 0) }
  }
  // A hyprctl that can't start sends no "exited": after the deadline the
  // list counts as read empty (as a hyprctl that timed out does).
  Timer {
    id: configErrorsWatchdog
    interval: 5000
    onTriggered: root.configErrorsRead("", true)
  }
  // failed: the list couldn't be read (hyprctl failed, timed out or never
  // started, or its answer wasn't a list). The look is applied as when
  // it's empty, but a line just added stays to be checked at the next
  // reload: an unread list isn't proof looknfeel.lua loads.
  function configErrorsRead(text, failed) {
    if (configErrorsCheck.settled) return
    configErrorsCheck.settled = true
    configErrorsWatchdog.stop()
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
    var lineBroke = root.lineAddedCheck(errors)
    console.log("tracery: Hyprland's config has errors and the startup line didn't run; waiting for a reload that works")
    root.applyState = "waiting"
    root.statusText = lineBroke
      ? "Hyprland lists an error in looknfeel.lua since Tracery's lines went in (hyprctl configerrors): press Remove under Load with Hyprland, or run omarchy-shell tracery line remove; Tracery waits for a reload that works"
      : "Hyprland's config has errors (hyprctl configerrors), so the startup line didn't run: Tracery waits for a reload that works and leaves the errors listed"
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
      Quickshell.execDetached(["timeout", "10", "omarchy-shell", "shell", "putBarWidget", root.pluginId, "{}"])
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
      // Omarchy counts objects with an id only (services/PluginRegistry.qml
      // findEntryLocation): a plain string there enables nothing.
      var id = entry && typeof entry === "object" ? entry.id : ""
      if (id === root.pluginId) return false
    }
    return true
  }
  FileView {
    // Where Omarchy reads it (shell.qml userConfigPath), XDG_CONFIG_HOME or not.
    path: root.home === "" ? "" : root.home + "/.config/omarchy/shell.json"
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
  // The folder is this Hyprland's own (tracery/<HYPRLAND_INSTANCE_SIGNATURE>,
  // as the chunk and the startup line work it out): another Hyprland of the
  // same user, a nested one or another login, keeps its marker, record and
  // lock apart from this one's.
  readonly property string instance: /^[A-Za-z0-9_]+$/.test(Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "") ? Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") : ""
  // The look as Hyprland loads it for `hyprctl eval` (send()).
  readonly property string applyPath: root.runDir === "" ? "" : root.runDir + "/apply.lua"
  FileView {
    id: applyFile
    blockWrites: true
    printErrors: false
    property string failed: ""
    onSaveFailed: function(error) { failed = FileViewError.toString(error) }
  }
  // $XDG_RUNTIME_DIR/tracery/<instance>: no other place. Hyprland won't
  // start without XDG_RUNTIME_DIR; without it, Tracery applies nothing.
  readonly property string runtimeBase: root.absEnv("XDG_RUNTIME_DIR")
  readonly property string runDir: root.runtimeBase === "" ? "" : root.runtimeBase + "/tracery" + (root.instance !== "" ? "/" + root.instance : "")
  readonly property string runToken: String(Date.now()) + "-" + Math.floor(Math.random() * 1e9)
  // The marker holds the token and the shell's own pid ($PPID of this
  // child), so the startup line can tell a running shell from a marker a
  // crashed one left.
  // The runtime folder is made and checked at start: $XDG_RUNTIME_DIR, its
  // tracery folder and this Hyprland's folder in it must each be a real
  // folder (not a link), owned by the user, 0700, before anything Hyprland
  // runs is written there (apply.lua, look.lua) and before the marker goes
  // in. Then the marker, under the folder's lock, as the teardown's
  // read-then-remove: in a plugin reload the old copy's teardown and the new
  // copy's start run together. (Not under `timeout`: the marker names this
  // child's parent, the shell. A deadline catches a start that fails.)
  property bool runDirChecked: false
  property bool runDirPrivate: false
  property string applyAfterRunDir: ""
  Process {
    id: markProc
    command: ["sh", "-c", "umask 077; [ -n \"$1\" ] && [ -n \"$3\" ] || exit 3; "
      + root.privFunction
      + "own \"$3\" || exit 4; priv \"$3/tracery\" || exit 4; [ \"$1\" = \"$3/tracery\" ] || priv \"$1\" || exit 4; "
      // A linked lock or marker would take the writes below elsewhere.
      + "{ [ -L \"$1/lock\" ] || [ -L \"$1/running\" ]; } && exit 4; "
      // The marker only under the lock (a teardown reads and removes it under
      // the same lock): no lock within 2 s, no marker, and that's said.
      + "{ command exec 9>\"$1/lock\"; } 2>/dev/null && flock -w 2 9 || exit 6; printf '%s %s\\n' \"$2\" \"$PPID\" > \"$1/running\" || exit 4; "
      // The look files made owner-only now, while there's none: Qt keeps a
      // file's mode when it replaces it, and makes a new one by the umask
      // (with 002, a look.lua the group could write, which the startup
      // line rightly refuses). A link there is taken away, never followed.
      + "for f in look.lua apply.lua; do if [ -L \"$1/$f\" ]; then rm -f -- \"$1/$f\"; fi; if [ -f \"$1/$f\" ]; then chmod 600 -- \"$1/$f\"; else : > \"$1/$f\"; fi || exit 4; done",
      "sh", root.runDir, root.runToken, root.runtimeBase]
    onExited: function(exitCode) { root.runDirSettled(exitCode === 0, exitCode) }
  }
  Timer {
    id: runDirWatchdog
    interval: 7000
    onTriggered: root.runDirSettled(false)
  }
  function markRunning() {
    markProc.running = true
    runDirWatchdog.start()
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
    if (text !== "") root.putLookFile(text)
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

  // --- the opt-in Omarchy menu row (MenuRow.js) ------------------------------

  readonly property string menuPath: root.home === "" ? "" : root.home + "/.config/omarchy/extensions/omarchy-menu.jsonc"
  FileView {
    id: menuFile
    blockAllReads: true
    printErrors: false
    property int readError: -1
    onLoadFailed: function(error) { readError = error }
    // Writes block, so a change is reported only once it's on disk (and a
    // first row with no menu file makes its folder: FileView makes missing
    // folders on write).
    blockWrites: true
    property string failed: ""
    onSaveFailed: function(error) { failed = FileViewError.toString(error) }
  }

  // The menu file's text; null when there's none; undefined when it can't
  // be read (then nothing is written to it).
  function readMenu() {
    if (root.menuPath === "") return undefined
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
    if (text !== null && !root.roundTrips(menuFile, text)) return "not changed: " + root.menuPath + " holds bytes Tracery can't write back as they were (a byte-order mark, or text that isn't UTF-8)"
    var result = on ? MenuRow.add(text) : MenuRow.remove(text)
    if (!result.ok) return "not changed: " + root.menuPath + ": " + result.why
    if (!result.changed) return on ? "already there" : "not there"
    // A copy of the file as it was goes to ~/.local/state/tracery/backups/
    // first (none when there was no file).
    if (text !== null) {
      var kept = root.backup("omarchy-menu.jsonc", text)
      if (kept !== "") return "not changed: " + root.menuPath + ": its backup couldn't be made (" + kept + ")"
    }
    // Read again just before it's replaced (as for looknfeel.lua: a save
    // since is refused; one in the instant before the rename can be lost).
    if (root.readMenu() !== text) return "not changed: " + root.menuPath + " changed while Tracery was editing it; try again"
    menuFile.failed = ""
    menuFile.setText(result.text)
    if (menuFile.failed === "") menuFile.failed = root.readsBack(root.menuPath, result.text)
    if (menuFile.failed !== "") {
      console.warn("tracery: Omarchy menu: couldn't save " + root.menuPath + " (" + menuFile.failed + ")")
      return "not changed: " + root.menuPath + " couldn't be saved (" + menuFile.failed + ")"
    }
    console.log("tracery: Omarchy menu: " + (on ? "added" : "removed") + " Appearance > Tracery")
    return on ? "added" : "removed"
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
    root.undoOnTeardown()
  }
  function undoOnTeardown() {
    // A runtime folder that never passed its check: nothing was applied
    // from it, so there's nothing to undo, and nothing in it is touched.
    if (root.runDir === "" || !root.runDirEverPrivate) return
    Quickshell.execDetached(["timeout", "60", "sh", "-c",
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
    + "r=$(timeout 3 hyprctl repl \"$q\" 2>/dev/null); "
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
    // Reload events from before this copy started are never this copy's.
    var look = root.hyprlandLook()
    if (look !== null) root.seenEvents = look.events
    Registry.service = root
    root.markRunning()
    // The state folder now, private, so a backup or a look's copy of one's
    // own settings never waits on it.
    root.checkStateFolder()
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
        // What the automatic update of an earlier release's startup line
        // left to say: why it wasn't replaced, or where a kept file is.
        startupLine: root.oldLineWhy,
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
    function look(id: string): string { return root.wearLook(id) }

    // The next look in that list, for a key that cycles.
    function nextLook(): string { return root.nextLook() }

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
    // line state ("ours", "old": an earlier release's, "theirs", "none").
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
