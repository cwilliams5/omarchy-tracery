import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PanelModel.js" as Model
import "Looks.js" as Looks

// Tracery's panel: a card at the right of the screen (nothing dimmed, so the
// windows being styled stay in sight), in Omarchy's own kit.
// Opened by `omarchy-shell tracery open` (or Omarchy's `shell summon`, the
// opt-in menu row, the optional bar icon); Esc or a click outside closes it.
//
// It edits tracery.json through the service (service.setSetting and
// friends), so every change goes through the same checks as the command
// line: read again first, refused while the file has a problem. What it
// shows follows the service's settings, so an edit by hand shows up here.
// Sliders save once they stop (a touchpad flick sends many releases).
Item {
  id: root

  // Injected by the Omarchy panel host.
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  property var service: null

  property bool opened: false
  // Which windows the Decoration section edits: "tiled" or "floating".
  property string tab: "tiled"
  // The last thing a change said, when it wasn't saved.
  property string message: ""
  // Appearance > Tracery in the Omarchy menu: "ours", "theirs" or "none".
  property string menuState: "none"
  // The startup line in looknfeel.lua: "ours", "theirs" or "none".
  property string lineState: "none"

  readonly property var s: root.service && root.service.settings ? root.service.settings : null
  readonly property bool hasSettings: root.s !== null
  readonly property string problem: root.service ? root.service.settingsProblem : "Tracery's service isn't running"
  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property real gap: Style.spacing.xl

  function open(payloadJson) {
    root.opened = true
    root.message = ""
    root.menuState = root.service ? root.service.menuRowState() : "none"
    root.lineState = root.service ? root.service.startupLineState() : "none"
    // The window list's classes come from Hyprland's IPC: fetched again, so
    // windows opened since show in "Add an open app".
    if (typeof Hyprland.refreshToplevels === "function") Hyprland.refreshToplevels()
    // Back from Try it: where it was.
    var back = root.service ? root.service.panelReturn : null
    if (back) {
      root.service.panelReturn = null
      root.tab = back.tab === "floating" ? "floating" : "tiled"
      // Applied as the new panel's content is laid out (its height grows
      // over the first frames), for a moment.
      root.restoreY = back.y
      restoreWindow.restart()
      root.applyRestore()
    }
    Qt.callLater(function() { if (root.opened) keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.flush()
    root.opened = false
  }

  function dismiss() {
    var id = (root.manifest && root.manifest.id) || "io.github.cwilliams5.tracery"
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(id)
    else root.close()
  }

  // One setting, now.
  function set(path, value) {
    if (!root.service) return
    var result = root.service.setSetting(path, value)
    root.message = result.indexOf("not saved") === 0 ? result : ""
  }

  // A slider's setting, once the slider has stopped.
  property var pending: ({})
  function setSoon(path, value) {
    var next = {}
    for (var key in root.pending) next[key] = root.pending[key]
    next[path] = value
    root.pending = next
    saveSoon.restart()
  }
  function flush() {
    saveSoon.stop()
    var waiting = root.pending
    root.pending = ({})
    for (var path in waiting) root.set(path, waiting[path])
  }
  Timer {
    id: saveSoon
    interval: 250
    onTriggered: root.flush()
  }

  // --- scrolling ---
  readonly property var flickItem: flick
  readonly property bool scrolls: flick.contentHeight > flick.height + 1
  // A wheel event over a slider: true when the card took it (it scrolls, or
  // it was a sideways swipe), false to let the slider have it.
  function sliderWheel(dx, dy, pixels) {
    if (dy === 0) return true
    if (!root.scrolls) return false
    root.scrollBy(pixels !== 0 ? -pixels : -dy / 120 * Style.space(48))
    return true
  }
  function scrollBy(dy) {
    flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY + dy))
  }
  // Keeps a control the keyboard reached in view.
  function ensureVisible(item) {
    if (!item || !root.scrolls) return
    var pos = item.mapToItem(flick.contentItem, 0, 0)
    var margin = Style.space(12)
    if (pos.y - margin < flick.contentY) flick.contentY = Math.max(0, pos.y - margin)
    else if (pos.y + item.height + margin > flick.contentY + flick.height)
      flick.contentY = Math.min(flick.contentHeight - flick.height, pos.y + item.height + margin - flick.height)
  }

  function look(id) {
    if (!root.service) return
    root.flush()
    var result = root.service.wearLook(id)
    root.message = result.indexOf("not saved") === 0 ? result : root.keptNote()
  }

  // --- profiles ---
  readonly property var profileList: root.s ? root.s.profiles.map(function(p) { return p.name }) : []
  // The profile the dropdown shows: the one picked, else the one worn, else
  // the first.
  property string picked: ""
  readonly property string pickedName: root.profileList.indexOf(root.picked) >= 0 ? root.picked
    : root.service && root.service.wornProfile !== "" ? root.service.wornProfile
    : (root.profileList.length > 0 ? root.profileList[0] : "")
  // Delete, and Save over a name already taken, ask first in Omarchy's
  // confirm dialog: { kind: "delete" | "overwrite", name }, or null.
  property var confirmAction: null
  function askFirst(kind, name) {
    confirmDialog.selectedIndex = 1
    root.confirmAction = { kind: kind, name: name }
    keyCatcher.forceActiveFocus()
  }
  function answerConfirm(yes) {
    var action = root.confirmAction
    root.confirmAction = null
    keyCatcher.forceActiveFocus()
    if (!yes || !action) return
    if (action.kind === "delete") root.deleteProfileNow(action.name)
    else root.saveProfileNow(action.name)
  }
  function keptNote() {
    return root.service && root.service.lastKept ? "Your own settings are kept as the profile \u201c" + Looks.KEPT + "\u201d." : ""
  }
  function wearProfile(name) {
    if (!root.service) return
    root.flush()
    var result = root.service.wearProfile(name)
    root.message = result.indexOf("not saved") === 0 ? result : root.keptNote()
  }
  function saveProfile(name) {
    if (!root.service) return
    root.flush()
    var trimmed = String(name).replace(/^\s+|\s+$/g, "")
    if (trimmed !== Looks.KEPT && root.profileList.indexOf(trimmed) >= 0) {
      root.askFirst("overwrite", trimmed)
      return
    }
    root.saveProfileNow(trimmed)
  }
  function saveProfileNow(trimmed) {
    if (!root.service) return
    var result = root.service.saveProfile(trimmed)
    root.message = result.indexOf("not saved") === 0 ? result : "Saved as \u201c" + trimmed + "\u201d."
    if (result.indexOf("not saved") !== 0) profileName.text = ""
  }
  function deleteProfile(name) {
    if (!root.service) return
    root.askFirst("delete", name)
  }
  function deleteProfileNow(name) {
    if (!root.service) return
    var result = root.service.deleteProfile(name)
    root.message = result.indexOf("not saved") === 0 ? result : "Deleted \u201c" + name + "\u201d."
  }
  function copyProfile(name) {
    if (!root.service) return
    var result = root.service.exportProfile(name)
    root.message = result === "copying" ? "" : result
  }
  function pasteProfile() {
    if (!root.service) return
    var r = root.service.importProfile()
    root.message = r === "reading the clipboard" ? "Reading the clipboard..." : "Still reading the clipboard..."
  }
  Connections {
    target: root.service
    function onCopyMessageChanged() {
      var m = root.service.copyMessage
      if (m === "copied") root.message = "\u201c" + root.service.copyName + "\u201d is on the clipboard."
      else if (m !== "") root.message = "Not copied: " + m
    }
    function onImportMessageChanged() {
      var m = root.service.importMessage
      if (m !== "") root.message = m.indexOf("imported") === 0 ? "Profile " + m + "." : "Not imported: " + m.replace(/^not saved: /, "")
    }
  }

  // Try it: saves what's waiting, steps aside, and the service brings the
  // panel back once the window is back in place.
  property bool sliderHeld: false
  property real restoreY: -1
  function applyRestore() {
    if (root.restoreY < 0) return
    flick.contentY = Math.max(0, Math.min(root.restoreY, flick.contentHeight - flick.height))
  }
  Timer {
    id: restoreWindow
    interval: 800
    onTriggered: root.restoreY = -1
  }

  function tryIt() {
    if (!root.service) return
    root.flush()
    var r = root.service.tryMotion(true)
    if (r !== "trying") { root.message = r; return }
    // Omarchy destroys a hidden panel: its place goes to the service, and the
    // panel that opens after the try takes it back.
    root.service.panelReturn = { tab: root.tab, y: flick.contentY }
    root.dismiss()
  }

  function setApps(list) { root.set("apps", list) }
  function appsCopy() { return root.s ? JSON.parse(JSON.stringify(root.s.apps)) : [] }
  function addApp(windowClass) {
    var list = root.appsCopy()
    for (var i = 0; i < list.length; i++) if (list[i].class === windowClass) return
    list.push({ class: windowClass, open: "same", animate: true, dim: true })
    root.setApps(list)
  }
  function changeApp(index, key, value) {
    var list = root.appsCopy()
    if (!list[index]) return
    list[index][key] = value
    root.setApps(list)
  }
  function removeApp(index) {
    var list = root.appsCopy()
    list.splice(index, 1)
    root.setApps(list)
  }

  // Window classes open now that aren't in the apps list yet.
  function openClasses() {
    // Maps with no prototype: a class could be called "__proto__".
    var listed = Object.create(null)
    var apps = root.s ? root.s.apps : []
    for (var i = 0; i < apps.length; i++) listed[apps[i].class] = true
    var seen = Object.create(null)
    var out = []
    var windows = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var j = 0; j < windows.length; j++) {
      var ipc = windows[j].lastIpcObject || {}
      var c = typeof ipc.class === "string" ? ipc.class : ""
      // Not fetched yet (a window opened since): its Wayland app id, which
      // is the same class.
      if (c === "" && windows[j].wayland && typeof windows[j].wayland.appId === "string") c = windows[j].wayland.appId
      if (c === "" || listed[c] || seen[c]) continue
      seen[c] = true
      out.push(c)
    }
    out.sort()
    return out
  }

  function setMenu(on) {
    if (!root.service) return
    var result = root.service.setMenuRow(on)
    root.message = result.indexOf("not changed") === 0 ? result : ""
    root.menuState = on && (result === "added" || result === "already there") ? "ours"
      : (!on && (result === "removed" || result === "not there") ? "none" : root.service.menuRowState())
  }

  function setLine(on) {
    if (!root.service) return
    var result = root.service.setStartupLine(on)
    root.message = result.indexOf("not changed") === 0 ? result : ""
    root.lineState = root.service.startupLineState()
  }

  // What the header says under the title.
  // The header's line: a few words (Omarchy's PanelHero draws it on one
  // line, in capitals, cut off); the whole story goes in statusDetail(),
  // which wraps under it.
  function statusLine() {
    if (!root.service) return "Not running"
    var status = root.service.statusText || ""
    if (root.service.applyState === "error") return "Not applied"
    if (root.service.applyState === "waiting") return "Waiting for a reload"
    if (status.indexOf("no-animations") >= 0) return "Animations off"
    if (status.indexOf("window-no-gaps") >= 0) return "No Gaps on"
    var id = root.service ? root.service.wornLook : ""
    var worn = id ? Looks.byId(id) : null
    return worn ? worn.name + " look" + (root.service.applyState === "applied" ? ", applied" : "") : (root.service.applyState === "applied" ? "Applied" : "")
  }
  function statusDetail() {
    if (!root.service) return "Tracery's service isn't running."
    var status = root.service.statusText || ""
    if (root.service.applyState === "error" || root.service.applyState === "waiting") return status
    if (status.indexOf("no-animations") >= 0) return "Appearance > Animations Off is on: motion and the glow stand down."
    if (status.indexOf("window-no-gaps") >= 0) return "No Gaps is on: the border stands down."
    return ""
  }

  // The pieces below are inline components: they can't see this file's ids,
  // so each one is handed the panel (`panel: root`) and reads it from there.

  component Label: Text {
    property var panel: null
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.Wrap
    Layout.fillWidth: true
  }

  component Note: Text {
    property var panel: null
    textFormat: Text.PlainText
    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    wrapMode: Text.Wrap
    Layout.fillWidth: true
  }

  // A labelled slider whose setting saves once it stops.
  // Keyboard: Tab reaches it, Left/Right (or h/l) move it a step, saved
  // once the keys stop. The wheel over it scrolls the card while the card
  // scrolls (Omarchy's PanelSlider takes every wheel event, which in a
  // scrolling card changed settings while you scrolled).
  component SliderRow: ColumnLayout {
    id: row
    property var panel: null
    property string label: ""
    property string path: ""
    property real value: 0
    property real minimum: 0
    property real maximum: 1
    property real step: 0.05
    property bool integer: false
    property var format: function(v) { return String(v) }
    property real live: value
    onValueChanged: live = value
    objectName: "row:" + row.path
    spacing: Style.spacing.xs
    Layout.fillWidth: true
    activeFocusOnTab: true
    function nudge(steps) {
      var next = Math.max(row.minimum, Math.min(row.maximum, row.live + steps * row.step))
      if (row.integer) next = Math.round(next)
      row.live = next
      if (row.panel) row.panel.setSoon(row.path, next)
    }
    Keys.onLeftPressed: row.nudge(-1)
    Keys.onRightPressed: row.nudge(1)
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_H) { row.nudge(-1); event.accepted = true }
      else if (event.key === Qt.Key_L) { row.nudge(1); event.accepted = true }
    }
    RowLayout {
      Layout.fillWidth: true
      Label { text: row.label; font.bold: row.activeFocus; Layout.fillWidth: true }
      Label { text: row.format(row.live); horizontalAlignment: Text.AlignRight; Layout.fillWidth: false }
    }
    PanelSlider {
      id: slider
      objectName: "slider:" + row.path
      Layout.fillWidth: true
      value: row.live
      minimum: row.minimum
      maximum: row.maximum
      step: row.step
      integer: row.integer
      trackColor: Style.selectedFillFor(Commons.Color.popups.text, Commons.Color.accent)
      fillColor: Commons.Color.accent
      knobColor: Commons.Color.popups.text
      // Moved values are saved too (debounced), and while a slider is held
      // the card doesn't take the drag: a few pixels of drift up or down
      // let it steal the drag, and nothing was saved.
      onMoved: function(v) { row.live = v; if (row.panel) row.panel.setSoon(row.path, v) }
      onReleased: function(v) { row.live = v; if (row.panel) row.panel.setSoon(row.path, v) }
      onDraggingChanged: if (row.panel) row.panel.sliderHeld = dragging
      // Over the slider, before it: the wheel scrolls the card when the card
      // scrolls; a sideways swipe does nothing; otherwise the slider has it.
      MouseArea {
        objectName: "wheel:" + row.path
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: function(wheel) { wheel.accepted = !!row.panel && row.panel.sliderWheel(wheel.angleDelta.x, wheel.angleDelta.y, wheel.pixelDelta.y) }
      }
    }
  }

  // A labelled dropdown for one choice. `save` defaults to setting `path`.
  component ChoiceRow: RowLayout {
    id: choice
    property var panel: null
    property string label: ""
    property string path: ""
    property string current: ""
    property var options: []
    property var save: null
    spacing: Style.spacing.xl
    Layout.fillWidth: true
    Label { text: choice.label; Layout.fillWidth: true }
    Dropdown {
      id: drop
      objectName: "choice:" + choice.path
      showLabel: false
      value: choice.current
      options: choice.options
      Layout.preferredWidth: Style.space(230)
      onChanged: function(v) {
        if (v !== "custom") {
          if (choice.save) choice.save(v)
          else if (choice.panel) choice.panel.set(choice.path, v)
        }
        drop.value = Qt.binding(function() { return choice.current })
      }
    }
  }

  // A switch row for one boolean setting.
  component SwitchRow: Toggle {
    id: sw
    property var panel: null
    property string path: ""
    property bool on: false
    objectName: "switch:" + sw.path
    checked: sw.on
    Layout.fillWidth: true
    onClicked: if (sw.panel) sw.panel.set(sw.path, !sw.on)
  }

  OverlayWindow {
    id: window
    shown: root.opened
    WlrLayershell.namespace: "tracery-panel"

    // Nothing dims the screen: the windows being styled stay in sight, the
    // card at the right. A click outside it still closes it.
    Rectangle {
      anchors.fill: parent
      color: "transparent"
      MouseArea {
        anchors.fill: parent
        onClicked: root.dismiss()
      }
    }

    Item {
      id: keyCatcher
      objectName: "keys"
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: if (root.confirmAction) root.answerConfirm(false); else root.dismiss()
      // The confirm dialog's keys (the arrows, Tab, Enter) while it's open.
      Keys.onPressed: function(event) { if (confirmDialog.handleKey(event)) event.accepted = true }
      // Whatever Tab reaches stays in view.
      property var focused: Window.activeFocusItem
      onFocusedChanged: if (focused && focused !== keyCatcher) root.ensureVisible(focused)

      Rectangle {
        id: card
        objectName: "card"
        readonly property real pad: Style.spacing.huge
        anchors.right: parent.right
        anchors.rightMargin: Style.space(16)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(parent.width - Style.space(32), Style.space(540))
        height: Math.min(parent.height - Style.space(32), content.implicitHeight + pad * 2)
        // Opaque: under Window Glassy the theme's background is see-through,
        // and Omarchy blurs behind its own overlays only.
        color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 1)
        border.color: Commons.Color.popups.border
        border.width: Style.normalBorderWidth
        radius: Style.cornerRadius

        // Clicks on the card stay on it.
        MouseArea { anchors.fill: parent }

        Flickable {
          id: flick
          objectName: "flick"
          interactive: !root.sliderHeld
          onContentHeightChanged: root.applyRestore()
          onHeightChanged: root.applyRestore()
          anchors.fill: parent
          anchors.margins: card.pad
          contentHeight: content.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          ColumnLayout {
            id: content
            width: flick.width
            spacing: root.gap

            PanelHero {
              Layout.fillWidth: true
              title: "Tracery"
              meta: root.statusLine()
              foreground: root.fg
              iconComponent: Component {
                Text {
                  textFormat: Text.PlainText
                  text: "\u{f05d8}"
                  color: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.display
                }
              }
            }

            // What the last action said, or the settings file's problem: a
            // note that wraps (PanelHero's pill is one line and clips).
            Note {
              objectName: "message"
              visible: text !== ""
              text: root.problem !== "" ? root.problem : root.message !== "" ? root.message : root.statusDetail()
              color: root.problem !== "" || root.message.indexOf("not ") === 0 || root.message.indexOf("Not ") === 0
                || (root.message === "" && !!root.service && root.service.applyState === "error") ? Commons.Color.urgent : root.fg
              font.pixelSize: Style.font.bodySmall
            }
            Note {
              visible: !root.hasSettings
              text: "tracery.json couldn't be read, so Tracery shows Omarchy's look until it's fixed."
            }

            // --- looks ---
            PanelSectionHeader { text: "Looks"; foreground: root.fg; Layout.fillWidth: true }
            RowLayout {
              Layout.fillWidth: true
              spacing: root.gap
              ButtonGroup {
                id: looks
                objectName: "looks"
                options: Looks.LOOKS.map(function(l) { return { value: l.id, label: l.name, tooltip: l.description } })
                value: root.service ? root.service.wornLook : ""
                foreground: root.fg
                onChanged: function(v) {
                  root.look(v)
                  looks.value = Qt.binding(function() { return root.service ? root.service.wornLook : "" })
                }
              }
              Item { Layout.fillWidth: true }
              Button {
                objectName: "undo"
                text: "Undo"
                bordered: true
                focusable: true
                foreground: root.fg
                visible: !!root.service && root.service.beforeLook !== null
                onClicked: {
                  if (!root.service) return
                  var r = root.service.undoLook()
                  root.message = r === "saved" || r === "saved (unchanged)" ? "" : "Undo: " + r
                }
              }
            }

            // --- profiles (C4): the user's own looks ---
            PanelSectionHeader { text: "Your profiles"; foreground: root.fg; Layout.fillWidth: true }
            Note {
              visible: root.profileList.length === 0
              text: "Save the settings you have as a profile to come back to them, or paste one someone shared."
            }
            // Pick one (a dropdown: up to 21 names), then wear, copy
            // or delete it: picking wears nothing, and nothing has to be
            // worn to be copied or deleted.
            ChoiceRow { panel: root;
              visible: root.profileList.length > 0
              label: "Profile"
              path: "profiles"
              current: root.pickedName
              options: root.profileList.map(function(n) { return { value: n, label: n } })
              save: function(v) { root.picked = v }
            }
            RowLayout {
              Layout.fillWidth: true
              spacing: root.gap
              visible: root.profileList.length > 0
              Label {
                text: root.service && root.service.wornProfile === root.pickedName ? "Wearing it" : ""
                Layout.fillWidth: true
              }
              Button {
                objectName: "profile-wear"
                text: "Wear"
                bordered: true
                focusable: true
                foreground: root.fg
                onClicked: root.wearProfile(root.pickedName)
              }
              Button {
                objectName: "profile-copy"
                text: "Copy"
                tooltipText: "Put this profile on the clipboard to share it"
                bordered: true
                focusable: true
                foreground: root.fg
                onClicked: root.copyProfile(root.pickedName)
              }
              Button {
                objectName: "profile-delete"
                text: "Delete"
                bordered: true
                focusable: true
                foreground: root.fg
                onClicked: root.deleteProfile(root.pickedName)
              }
            }
            RowLayout {
              Layout.fillWidth: true
              spacing: root.gap
              // Not a native text input (Qt's reads the clipboard by
              // itself): NameField.qml.
              NameField {
                id: profileName
                objectName: "profile-name"
                Layout.fillWidth: true
                placeholderText: "Name"
                maxLength: 40
                foreground: root.fg
                onAccepted: root.saveProfile(profileName.text)
                onEscaped: root.dismiss()
              }
              Button {
                objectName: "profile-save"
                text: "Save"
                bordered: true
                focusable: true
                foreground: root.fg
                onClicked: root.saveProfile(profileName.text)
              }
              Button {
                objectName: "profile-paste"
                text: "Paste"
                tooltipText: "Add a profile copied from someone (Copy puts one on the clipboard)"
                bordered: true
                focusable: true
                foreground: root.fg
                onClicked: root.pasteProfile()
              }
            }

            // --- motion ---
            PanelSectionHeader { text: "Motion"; foreground: root.fg; Layout.fillWidth: true }
            Toggle {
              objectName: "switch:motion.moves"
              Layout.fillWidth: true
              label: "Spring motion"
              description: "Windows move and resize on a spring: tiles making room, swaps, maximize."
              checked: !!root.s && root.s.motion.moves === "spring"
              onClicked: root.set("motion.moves", checked ? "omarchy" : "spring")
            }
            SliderRow { panel: root;
              // The spring's settle time (longer is slower), shown only while
              // the spring is on.
              visible: !!root.s && root.s.motion.moves === "spring"
              label: "Settle time"
              path: "motion.duration"
              value: root.s ? root.s.motion.duration : 0.29
              minimum: 0.1; maximum: 1.5; step: 0.01
              format: function(v) { return Model.ms(v) }
            }
            SliderRow { panel: root;
              visible: !!root.s && root.s.motion.moves === "spring"
              label: "Bounce"
              path: "motion.bounce"
              value: root.s ? root.s.motion.bounce : 0.15
              minimum: 0; maximum: 0.6; step: 0.01
              // What the eye sees: how far past its place a window swings.
              format: function(v) { return Model.overshootLabel(v) }
            }
            // The spring, drawn: where a window is over time on its way to
            // its new place (the line across is where it ends up).
            Canvas {
              id: curve
              objectName: "curve"
              visible: !!root.s && root.s.motion.moves === "spring"
              Layout.fillWidth: true
              Layout.preferredHeight: Style.space(64)
              property real duration: root.s ? root.s.motion.duration : 0.29
              property real bounce: root.s ? root.s.motion.bounce : 0.15
              property color line: root.accent
              property color guide: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.25)
              onDurationChanged: requestPaint()
              onBounceChanged: requestPaint()
              onLineChanged: requestPaint()
              onWidthChanged: requestPaint()
              onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                // About three settling times across, so every speed shows
                // its whole shape.
                var span = Math.max(0.3, curve.duration * 3)
                var points = Model.springPoints(curve.duration, curve.bounce, span, 120)
                var top = Math.max(1.35, Model.peak(points))
                var h = curve.height - 4
                function y(x) { return 2 + h - (x / top) * h }
                ctx.strokeStyle = curve.guide
                ctx.lineWidth = 1
                ctx.beginPath(); ctx.moveTo(0, y(1)); ctx.lineTo(curve.width, y(1)); ctx.stroke()
                ctx.strokeStyle = curve.line
                ctx.lineWidth = 2
                ctx.beginPath()
                for (var i = 0; i < points.length; i++) {
                  var px = points[i].t / span * curve.width
                  if (i === 0) ctx.moveTo(px, y(points[i].x)); else ctx.lineTo(px, y(points[i].x))
                }
                ctx.stroke()
              }
            }
            // Try it (C3): the panel steps aside, the focused window is
            // maximized and put back with the motion as set, the panel returns.
            RowLayout {
              Layout.fillWidth: true
              spacing: root.gap
              Note { text: "See it on a real window: the focused one moves (maximized, or a step aside if it floats), goes back, and this panel returns." }
              Button {
                objectName: "try"
                text: "Try it"
                bordered: true
                focusable: true
                foreground: root.fg
                onClicked: root.tryIt()
              }
            }
            ChoiceRow { panel: root;
              label: "Switching workspaces"
              path: "motion.workspaces"
              current: root.s ? root.s.motion.workspaces : "omarchy"
              options: Model.WORKSPACES
            }
            ChoiceRow { panel: root;
              label: "Opening windows"
              path: "motion.open"
              current: root.s ? root.s.motion.open : "omarchy"
              options: Model.OPEN
            }

            // --- decoration ---
            PanelSectionHeader { text: "Decoration"; foreground: root.fg; Layout.fillWidth: true }
            ButtonGroup {
              id: tabs
              objectName: "tabs"
              options: [{ value: "tiled", label: "Tiled windows" }, { value: "floating", label: "Floating windows" }]
              value: root.tab
              foreground: root.fg
              onChanged: function(v) {
                root.tab = v
                tabs.value = Qt.binding(function() { return root.tab })
              }
            }

            // Tiled (every window, unless floating says otherwise).
            ColumnLayout {
              visible: root.tab === "tiled"
              Layout.fillWidth: true
              spacing: root.gap
              SwitchRow { panel: root;
                path: "tiled.glow.enabled"
                label: "Glow"
                description: "A glow just inside the focused window's edge."
                on: !!root.s && root.s.tiled.glow.enabled
              }
              ColumnLayout {
                visible: !!root.s && root.s.tiled.glow.enabled
                Layout.fillWidth: true
                Layout.leftMargin: root.gap
                spacing: root.gap
                SliderRow { panel: root; label: "Size"; path: "tiled.glow.range"; value: root.s ? root.s.tiled.glow.range : 8; minimum: 1; maximum: 40; step: 1; integer: true; format: function(v) { return Math.round(v) + " px" } }
                SliderRow { panel: root; label: "Strength"; path: "tiled.glow.opacity"; value: root.s ? root.s.tiled.glow.opacity : 0.8; minimum: 0.05; maximum: 1; step: 0.01; format: function(v) { return Model.percent(v) } }
                SliderRow { panel: root; label: "Softness"; path: "tiled.glow.power"; value: root.s ? root.s.tiled.glow.power : 2; minimum: 1; maximum: 4; step: 1; integer: true
                  format: function(v) { return ["", "Softest", "Soft", "Firm", "Sharp"][Math.round(v)] } }
                SliderRow { panel: root; label: "On unfocused windows"; path: "tiled.glow.unfocused"; value: root.s ? root.s.tiled.glow.unfocused : 0; minimum: 0; maximum: 1; step: 0.05; format: function(v) { return v === 0 ? "None" : Model.percent(v) } }
                ChoiceRow { panel: root; label: "Colour"; path: "tiled.glow.colors"; current: root.s ? Model.colorValue(root.s.tiled.glow.colors) : "theme"; options: Model.colorOptions(root.s ? root.s.tiled.glow.colors : []); save: function(v) { root.set("tiled.glow.colors", [v]) } }
                ChoiceRow { panel: root; label: "Sweep"; path: "tiled.glow.sweep"; current: root.s ? root.s.tiled.glow.sweep : "once"; options: Model.SWEEPS }
              }
              SwitchRow { panel: root;
                path: "tiled.border.enabled"
                label: "Border"
                description: "Its width and colour. Appearance > No Gaps turns borders off, and wins."
                on: !!root.s && root.s.tiled.border.enabled
              }
              ColumnLayout {
                visible: !!root.s && root.s.tiled.border.enabled
                Layout.fillWidth: true
                Layout.leftMargin: root.gap
                spacing: root.gap
                SliderRow { panel: root; label: "Width"; path: "tiled.border.width"; value: root.s ? root.s.tiled.border.width : 2; minimum: 0; maximum: 10; step: 1; integer: true; format: function(v) { return Math.round(v) + " px" } }
                ChoiceRow { panel: root; label: "Colour"; path: "tiled.border.colors"; current: root.s ? Model.colorValue(root.s.tiled.border.colors) : "theme"; options: Model.colorOptions(root.s ? root.s.tiled.border.colors : []); save: function(v) { root.set("tiled.border.colors", [v]) } }
                ChoiceRow { panel: root; label: "Sweep"; path: "tiled.border.sweep"; current: root.s ? root.s.tiled.border.sweep : "off"; options: Model.BORDER_SWEEPS }
              }
              SwitchRow { panel: root;
                path: "tiled.dim.enabled"
                label: "Dim unfocused windows"
                description: "Windows without focus get darker."
                on: !!root.s && root.s.tiled.dim.enabled
              }
              SliderRow { panel: root;
                visible: !!root.s && root.s.tiled.dim.enabled
                Layout.leftMargin: root.gap
                label: "How much"; path: "tiled.dim.strength"; value: root.s ? root.s.tiled.dim.strength : 0.2; minimum: 0.05; maximum: 0.8; step: 0.01
                format: function(v) { return Model.percent(v) }
              }
            }

            // Floating workspaces' own look.
            ColumnLayout {
              visible: root.tab === "floating"
              Layout.fillWidth: true
              spacing: root.gap
              Note { text: "Windows on floating workspaces (Super + L) can look their own way. Omarchy gives them titlebars and a shadow." }
              SwitchRow { panel: root;
                path: "floating.border.same"
                label: "Border like tiled windows"
                description: "Off: a border of their own, around the window and its titlebar."
                on: !root.s || root.s.floating.border.same
              }
              ColumnLayout {
                visible: !!root.s && !root.s.floating.border.same
                Layout.fillWidth: true
                Layout.leftMargin: root.gap
                spacing: root.gap
                SliderRow { panel: root; label: "Width"; path: "floating.border.width"; value: root.s ? root.s.floating.border.width : 2; minimum: 0; maximum: 10; step: 1; integer: true; format: function(v) { return Math.round(v) + " px" } }
                ChoiceRow { panel: root; label: "Colour"; path: "floating.border.colors"; current: root.s ? Model.colorValue(root.s.floating.border.colors) : "theme"; options: Model.colorOptions(root.s ? root.s.floating.border.colors : []); save: function(v) { root.set("floating.border.colors", [v]) } }
              }
              SwitchRow { panel: root;
                path: "floating.glow.same"
                label: "Glow like tiled windows"
                description: "Off: no glow on floating windows (needs Hyprland 0.57)."
                on: !root.s || root.s.floating.glow.same
              }
              SwitchRow { panel: root;
                path: "floating.dim.same"
                label: "Dim like tiled windows"
                description: "Off: floating windows never dim."
                on: !root.s || root.s.floating.dim.same
              }
              SwitchRow { panel: root;
                path: "floating.shadow.enabled"
                label: "Style the shadow"
                description: "Its size and colour. Tracery never turns shadows on; Omarchy does, for floating windows only."
                on: !!root.s && root.s.floating.shadow.enabled
              }
              ColumnLayout {
                visible: !!root.s && root.s.floating.shadow.enabled
                Layout.fillWidth: true
                Layout.leftMargin: root.gap
                spacing: root.gap
                SliderRow { panel: root; label: "Size"; path: "floating.shadow.range"; value: root.s ? root.s.floating.shadow.range : 16; minimum: 1; maximum: 60; step: 1; integer: true; format: function(v) { return Math.round(v) + " px" } }
                SliderRow { panel: root; label: "Strength"; path: "floating.shadow.opacity"; value: root.s ? root.s.floating.shadow.opacity : 0.21; minimum: 0.05; maximum: 1; step: 0.01; format: function(v) { return Model.percent(v) } }
                ChoiceRow { panel: root; label: "Colour"; path: "floating.shadow.colors"; current: root.s ? Model.colorValue(root.s.floating.shadow.colors) : "#000000"; options: Model.colorOptions(root.s ? root.s.floating.shadow.colors : []); save: function(v) { root.set("floating.shadow.colors", [v]) } }
              }
            }

            // --- apps ---
            PanelSectionHeader { text: "Apps"; foreground: root.fg; Layout.fillWidth: true }
            Note { text: "Apps that open their own way, never animate, or never dim (a video player)." }
            // A count, not the array: a new array (every save makes one)
            // would remake every row and lose the focus in it.
            Repeater {
              model: root.s ? root.s.apps.length : 0
              delegate: ColumnLayout {
                id: appRow
                required property int index
                readonly property var app: root.s && root.s.apps[appRow.index] ? root.s.apps[appRow.index] : ({})
                Layout.fillWidth: true
                spacing: Style.spacing.sm
                RowLayout {
                  Layout.fillWidth: true
                  Label { text: appRow.app.class || ""; font.bold: true; elide: Text.ElideRight; wrapMode: Text.NoWrap }
                  Button {
                    objectName: "app-remove:" + appRow.index
                    text: "Remove"
                    focusable: true
                    foreground: root.fg
                    onClicked: root.removeApp(appRow.index)
                  }
                }
                ChoiceRow { panel: root;
                  label: "Opens"
                  path: "apps." + appRow.index + ".open"
                  current: appRow.app.open
                  options: Model.APP_OPEN
                  save: function(v) { root.changeApp(appRow.index, "open", v) }
                }
                Toggle {
                  objectName: "app-animate:" + appRow.index
                  Layout.fillWidth: true
                  label: "Animates"
                  checked: appRow.app.animate
                  onClicked: root.changeApp(appRow.index, "animate", !appRow.app.animate)
                }
                Toggle {
                  objectName: "app-dim:" + appRow.index
                  Layout.fillWidth: true
                  label: "Dims when unfocused"
                  checked: appRow.app.dim
                  onClicked: root.changeApp(appRow.index, "dim", !appRow.app.dim)
                }
              }
            }
            ChoiceRow { panel: root;
              label: "Add an open app"
              path: "apps.add"
              current: ""
              options: root.opened ? root.openClasses() : []
              save: function(v) { root.addApp(v) }
            }

            // --- the top-bar icon ---
            PanelSectionHeader { text: "Top-bar icon"; foreground: root.fg; Layout.fillWidth: true }
            Toggle {
              objectName: "switch:icon"
              Layout.fillWidth: true
              label: "Show Tracery's icon on the top bar"
              // On only when it's shown and on a bar: with no copy on any bar
              // it reads off, and switching it on puts it back.
              readonly property bool onBar: !!root.service && root.service.topBarIconShown && root.service.widgetCopies > 0
              description: root.service && root.service.widgetCopies === 0
                ? "It isn't on any bar now: switching this on puts it back."
                : root.service && root.service.onlyThroughWidget
                ? "Hide it here, not by dragging it off: on this install, dragging it off the bar turns Tracery off."
                : "Hidden, Tracery keeps working; this switch, or omarchy-shell tracery icon show, brings it back."
              checked: onBar
              onClicked: if (root.service) root.message = (function(r) { return r.indexOf("not saved") === 0 ? r : "" })(root.service.setIcon(!onBar))
            }

            // --- the Omarchy menu ---
            PanelSectionHeader { text: "Omarchy menu"; foreground: root.fg; Layout.fillWidth: true }
            RowLayout {
              Layout.fillWidth: true
              spacing: root.gap
              Note {
                text: root.menuState === "ours" ? "Appearance > Tracery opens this panel. It hides itself while Tracery isn't running."
                  : root.menuState === "theirs" ? "Your Omarchy menu has an Appearance > Tracery row Tracery didn't write; it's left alone."
                  : "Add Appearance > Tracery to the Omarchy menu, to open this panel from there."
              }
              Button {
                objectName: "menu"
                visible: root.menuState !== "theirs"
                text: root.menuState === "ours" ? "Remove" : "Add"
                bordered: true
                focusable: true
                foreground: root.fg
                onClicked: root.setMenu(root.menuState !== "ours")
              }
            }
            // --- the startup line ---
            PanelSectionHeader { text: "Load with Hyprland"; foreground: root.fg; Layout.fillWidth: true }
            RowLayout {
              Layout.fillWidth: true
              spacing: root.gap
              Note {
                text: root.lineState === "ours" ? "Hyprland loads your look itself, before Omarchy's switches: no flash of Omarchy's look after a reload, and Hyprland's config errors stay listed across reloads. Remove takes the three lines out of looknfeel.lua again."
                  : root.lineState === "theirs" ? "looknfeel.lua has a Tracery block that was changed since; it's left alone."
                  : "Optional: three lines at the end of ~/.config/hypr/looknfeel.lua make Hyprland load your look itself. No flash of Omarchy's look after a reload, and Hyprland's config errors stay listed across reloads for whoever checks."
              }
              Button {
                objectName: "line"
                visible: root.lineState !== "theirs"
                text: root.lineState === "ours" ? "Remove" : "Add"
                bordered: true
                focusable: true
                foreground: root.fg
                onClicked: root.setLine(root.lineState !== "ours")
              }
            }
            Note { text: "Settings: " + (root.service ? root.service.settingsPath : "~/.config/omarchy/tracery.json") + ". Esc closes." }
          }
        }

        ConfirmDialog {
          id: confirmDialog
          objectName: "confirm"
          anchors.fill: parent
          z: 10
          opened: root.confirmAction !== null
          message: !root.confirmAction ? ""
            : root.confirmAction.kind === "delete" ? "Delete the profile \u201c" + root.confirmAction.name + "\u201d?"
            : "Replace the profile \u201c" + root.confirmAction.name + "\u201d with the settings in use?"
          confirmText: root.confirmAction && root.confirmAction.kind === "delete" ? "Delete" : "Replace"
          background: card.color
          foreground: root.fg
          onCanceled: root.answerConfirm(false)
          onConfirmed: root.answerConfirm(true)
        }
      }
    }
  }
}
