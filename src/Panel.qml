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
import "Generator.js" as Generator

// Tracery's panel: a card at the right of the screen (nothing dimmed, so the
// windows being styled stay in sight), in Omarchy's own kit.
// Opened by `omarchy-shell tracery open` (or Omarchy's `shell summon`, the
// opt-in menu row, the optional bar icon); Esc or a click outside closes it.
//
// It edits tracery.json through the service (service.setSetting and
// friends), so every change goes through the same checks as the command
// line: read again first, refused while the file has a problem. What it
// shows follows the service's settings, so an edit by hand shows up here.
// Sliders save once they stop (a touchpad flick sends many releases). A
// save lands a moment after the call: what the service refuses at once is
// shown straight away, the rest when the save ends (the service's
// `answered` signal: this panel may be gone by then, and then nothing is
// told).
Item {
  id: root

  // Injected by the Omarchy panel host.
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  property var service: null
  // The service, unless it's older than the files installed: after
  // `omarchy plugin update` the shell keeps running the service it compiled
  // before, while a panel first opened since is built from the new files
  // and would call what that service doesn't have. Until the shell
  // restarts, the panel says so and changes nothing.
  readonly property string restartFor: root.service && root.manifest && typeof root.manifest.version === "string" && root.service.version !== root.manifest.version ? root.manifest.version : ""
  readonly property var api: root.restartFor === "" ? root.service : null

  property bool opened: false
  // Which windows the Decoration section edits: "tiled" or "floating".
  property string tab: "tiled"
  // Kept by the service across closes (Omarchy destroys a hidden panel).
  onTabChanged: if (root.api) root.api.panelTab = root.tab
  // The last thing a change said, when it wasn't saved.
  property string message: ""
  // Appearance > Tracery in the Omarchy menu: "ours", "theirs", "none"
  // ("checking" until the service has read the file; "unreadable").
  readonly property string menuState: root.api ? root.api.menuState : "none"
  // The startup line in looknfeel.lua: "ours", "old", "theirs", "none"
  // (likewise).
  readonly property string lineState: root.api ? root.api.lineState : "none"
  // The repeats of a held key (Omarchy's Button and Toggle act on each), for
  // every control that writes a file: one press, one change.
  readonly property var heldKeys: heldKeysGuard

  readonly property var s: root.api && root.api.settings ? root.api.settings : null
  readonly property bool hasSettings: root.s !== null
  readonly property string problem: root.api ? root.api.settingsProblem
    : root.restartFor !== "" ? "Tracery " + root.restartFor + " is installed: restart the shell to finish updating it (omarchy restart shell)"
    : "Tracery's service isn't running"
  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property real gap: Style.spacing.xl
  // The spring's controls show wherever the spring is used: moves, or
  // "Pop in on the spring" for opening windows.
  // Where the copies of one's own settings go, as the user would write it.
  readonly property string backupsShown: {
    var dir = root.api ? root.api.backupDir : ""
    var home = Quickshell.env("HOME") || ""
    if (dir === "") return "~/.local/state/tracery/backups"
    return home !== "" && dir.indexOf(home + "/") === 0 ? "~" + dir.slice(home.length) : dir
  }
  readonly property bool springUsed: !!root.s && (root.s.motion.moves === "spring" || root.s.motion.open === "springpop")
  readonly property bool wobbleOn: !!root.s && root.s.wobble.style !== "off"
  readonly property bool motionBlurOn: !!root.s && root.s.motion_blur.enabled

  function open(payloadJson) {
    root.opened = true
    root.message = ""
    // The service saves the panel's changes when it closes (saves are
    // batched: each one keeps the version it replaced beside the file).
    if (root.api) root.api.panelShown()
    // looknfeel.lua and the menu file read again; a state folder refused
    // before is checked again, so one put right meanwhile takes a backup at
    // the first press.
    if (root.api && typeof root.api.refreshFileStates === "function") root.api.refreshFileStates()
    // The window list's classes come from Hyprland's IPC: fetched again, so
    // windows opened since show in "Add an open app".
    if (typeof Hyprland.refreshToplevels === "function") Hyprland.refreshToplevels()
    // The tab it was closed on.
    if (root.api) root.tab = root.api.panelTab === "floating" ? "floating" : "tiled"
    Qt.callLater(function() { if (root.opened) keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.flush()
    root.opened = false
    if (root.api) root.api.panelHidden()
  }
  // Omarchy calls close() before it destroys a hidden panel; if it ever
  // doesn't, the changes are still saved.
  Component.onDestruction: if (root.opened) root.close()

  function dismiss() {
    var id = (root.manifest && root.manifest.id) || "io.github.cwilliams5.tracery"
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(id)
    else root.close()
  }

  // What the service said straight away: a refusal is shown, anything else
  // clears the message (how it went comes later, by `answered`).
  function said(result) {
    root.message = result.indexOf("not saved") === 0 || result.indexOf("not changed") === 0 ? result : ""
  }
  Connections {
    target: root.api
    function onAnswered(what, answer, from) { if (from === "panel") root.said(answer) }
  }

  // One setting, now (a slider still waiting is saved first, so the two
  // land in the order they were made).
  function set(path, value) {
    if (!root.api) return
    if (saveSoon.running) root.flush()
    root.said(root.api.setSetting(path, value, "panel"))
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
    var list = []
    for (var path in waiting) list.push([path, waiting[path]])
    if (list.length === 0 || !root.api) return
    root.said(root.api.setSettings(list, "panel"))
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
    if (!root.api) return
    root.flush()
    root.said(root.api.wearLook(id, "panel"))
  }

  // While a slider is held, the card doesn't take the drag (a few pixels of
  // drift would let it steal the drag).
  property bool sliderHeld: false

  function setApps(list) { root.set("apps", list) }
  function appsCopy() { return root.s ? JSON.parse(JSON.stringify(root.s.apps)) : [] }
  function addApp(windowClass) {
    var list = root.appsCopy()
    for (var i = 0; i < list.length; i++) if (list[i].class === windowClass) return
    list.push({ class: windowClass, open: "same", animate: true, dim: true, wobble: true })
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
    var classes = []
    var windows = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var j = 0; j < windows.length; j++) {
      var ipc = windows[j].lastIpcObject || {}
      var c = typeof ipc.class === "string" ? ipc.class : ""
      // Not fetched yet (a window opened since): its Wayland app id, which
      // is the same class.
      if (c === "" && windows[j].wayland && typeof windows[j].wayland.appId === "string") c = windows[j].wayland.appId
      classes.push(c)
    }
    return Model.openApps(classes, root.s ? root.s.apps : [])
  }

  // The menu row's and the line's buttons: their state follows the
  // service's reads of the files, and they wait while the file is being
  // read or changed.
  function setMenu(on) {
    if (!root.api) return
    root.said(root.api.setMenuRow(on, "panel"))
  }
  function setLine(on) {
    if (!root.api) return
    root.said(root.api.setStartupLine(on, "panel"))
  }
  readonly property bool menuReady: !!root.api && !root.api.menuBusy && root.menuState !== "checking"
  readonly property bool lineReady: !!root.api && !root.api.lineBusy && root.lineState !== "checking"

  // What the header says under the title.
  // The header's line: a few words (Omarchy's PanelHero draws it on one
  // line, in capitals, cut off); the whole story goes in statusDetail(),
  // which wraps under it.
  function statusLine() {
    if (!root.api) return "Not running"
    var status = root.api.statusText || ""
    if (root.api.applyState === "error") return "Not applied"
    if (root.api.applyState === "waiting") return "Waiting for a reload"
    if (status.indexOf("no-animations") >= 0 || status.indexOf("software-rendering") >= 0) return "Animations off"
    if (status.indexOf("window-no-gaps") >= 0) return "No Gaps on"
    var id = root.api ? root.api.wornLook : ""
    var worn = id ? Looks.byId(id) : null
    return worn ? worn.name + " look" + (root.api.applyState === "applied" ? ", applied" : "") : (root.api.applyState === "applied" ? "Applied" : "")
  }
  function statusDetail() {
    if (!root.api) return "Tracery's service isn't running."
    var status = root.api.statusText || ""
    if (root.api.applyState === "error" || root.api.applyState === "waiting") return status
    if (status.indexOf("no-animations") >= 0) return "Appearance > Animations Off is on: motion, wobble, motion blur and the glow stand down."
    if (status.indexOf("software-rendering") >= 0) return "Omarchy turned animations off (this session draws without a graphics card): motion, wobble, motion blur and the glow stand down."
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

  // Takes a held key's repeats (Return, Enter, Space) before the control
  // does: Omarchy's Button and Toggle act on every repeat, so a held Enter
  // on a control that writes a file would write it again and again (Add
  // under "Load with Hyprland", a switch). Such controls forward their keys
  // here first (Keys.forwardTo); everything but a repeat goes on to them.
  component HeldKeys: Item {
    Keys.onPressed: function(event) { event.accepted = Model.heldRepeat(event.isAutoRepeat, event.key) }
  }

  // A switch row for one boolean setting.
  component SwitchRow: Toggle {
    id: sw
    property var panel: null
    property string path: ""
    property bool on: false
    objectName: "switch:" + sw.path
    Keys.forwardTo: sw.panel ? [sw.panel.heldKeys] : []
    checked: sw.on
    foreground: sw.panel ? sw.panel.fg : Commons.Color.popups.text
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
      Keys.onEscapePressed: root.dismiss()
      HeldKeys { id: heldKeysGuard }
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
              // Tracery's mark: its lines in the panel's text colour, its
              // glass in the theme's accent.
              iconComponent: Component {
                TraceryMark {
                  size: Style.font.display
                  weight: 1.3
                  color: root.fg
                  glassColor: Commons.Color.accent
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
                || (root.message === "" && !!root.api && root.api.applyState === "error") ? Commons.Color.urgent : root.fg
              font.pixelSize: Style.font.bodySmall
            }
            Note {
              visible: !root.hasSettings && !!root.api
              text: "tracery.json couldn't be read, so Tracery shows Omarchy's look until it's fixed."
            }

            // --- looks ---
            PanelSectionHeader { text: "Looks"; foreground: root.fg; Layout.fillWidth: true }
            Note {
              objectName: "looks-note"
              text: "A look replaces your motion and decoration settings below, all but wobble and motion blur (your own are copied to " + root.backupsShown + "/tracery.json first, the last ones only); Omarchy puts Omarchy's own back."
            }
            RowLayout {
              Layout.fillWidth: true
              spacing: root.gap
              ButtonGroup {
                id: looks
                objectName: "looks"
                Keys.forwardTo: [heldKeysGuard]
                options: Looks.LOOKS.map(function(l) { return { value: l.id, label: l.name, tooltip: l.description } })
                value: root.api ? root.api.wornLook : ""
                foreground: root.fg
                onChanged: function(v) {
                  root.look(v)
                  looks.value = Qt.binding(function() { return root.api ? root.api.wornLook : "" })
                }
              }
            }

            // --- motion ---
            PanelSectionHeader { text: "Motion"; foreground: root.fg; Layout.fillWidth: true }
            Toggle {
              objectName: "switch:motion.moves"
              Keys.forwardTo: [heldKeysGuard]
              foreground: root.fg
              Layout.fillWidth: true
              label: "Spring motion"
              description: "Windows move and resize on a spring: tiles making room, swaps, maximize."
              checked: !!root.s && root.s.motion.moves === "spring"
              onClicked: root.set("motion.moves", checked ? "omarchy" : "spring")
            }
            SliderRow { panel: root;
              // The spring's settle time (longer is slower), shown only while
              // the spring is on.
              visible: root.springUsed
              label: "Settle time"
              path: "motion.duration"
              value: root.s ? root.s.motion.duration : 0.29
              minimum: 0.1; maximum: 1.5; step: 0.01
              format: function(v) { return Model.ms(v) }
            }
            SliderRow { panel: root;
              visible: root.springUsed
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
              visible: root.springUsed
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
            // Wobbly windows (Hyprland 0.57): a preset fills the sliders;
            // moving one, or picking "Your own", makes it your own.
            ChoiceRow { panel: root;
              label: "Wobbly windows"
              path: "wobble.style"
              current: root.s ? root.s.wobble.style : "off"
              options: Model.WOBBLE
              save: function(v) { root.set("wobble.style", v) }
            }
            // Its settings, indented under it as the glow's are (the move
            // spring above has a settle time and bounce too).
            ColumnLayout {
              visible: root.wobbleOn
              Layout.fillWidth: true
              Layout.leftMargin: root.gap
              spacing: root.gap
              Note {
                text: "Windows bend as they move, dragged or when tiles make room, and spring back. Needs Hyprland 0.57."
              }
              SliderRow { panel: root;
                id: wobbleSwing
                // One swing: how long the window takes to bend back once.
                label: "Swing"
                path: "wobble.swing"
                value: root.s ? Generator.wobbleShown(root.s.wobble, "swing") : 0.44
                minimum: 0.2; maximum: 1; step: 0.01
                format: function(v) { return Model.ms(v) }
              }
              SliderRow { panel: root;
                label: "Bounce"
                path: "wobble.bounce"
                value: root.s ? Generator.wobbleShown(root.s.wobble, "bounce") : 0.58
                minimum: 0; maximum: 0.8; step: 0.01
                // What the eye sees: how long a window keeps wobbling.
                format: function(v) { return Model.lasts(Generator.wobbleLasts(wobbleSwing.live, v)) }
              }
              SliderRow { panel: root;
                label: "Bend"
                path: "wobble.bend"
                value: root.s ? Generator.wobbleShown(root.s.wobble, "bend") : 0.2
                minimum: 0.05; maximum: 1; step: 0.01
                format: function(v) { return Model.percent(v) }
              }
              ChoiceRow { panel: root;
                label: "Detail"
                path: "wobble.detail"
                current: root.s ? root.s.wobble.detail : "standard"
                options: Model.WOBBLE_DETAIL
              }
              SwitchRow { panel: root;
                path: "wobble.tiled"
                label: "Tiled windows wobble"
                description: "When tiles make room, swap or resize."
                on: !root.s || root.s.wobble.tiled
              }
              SwitchRow { panel: root;
                path: "wobble.floating"
                label: "Floating windows wobble"
                description: "Dragged or moved. Fullscreen windows never wobble."
                on: !root.s || root.s.wobble.floating
              }
            }
            SwitchRow { panel: root;
              path: "motion_blur.enabled"
              label: "Motion blur"
              description: "Moving windows leave a faint smear along their path, every window alike. Fullscreen windows never blur."
              on: root.motionBlurOn
            }
            ColumnLayout {
              visible: root.motionBlurOn
              Layout.fillWidth: true
              Layout.leftMargin: root.gap
              spacing: root.gap
              ChoiceRow { panel: root;
                label: "Detail"
                path: "motion_blur.detail"
                current: root.s ? root.s.motion_blur.detail : "standard"
                options: Model.BLUR_DETAIL
              }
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
                description: "Windows without focus get darker. Floating windows follow, unless their tab says otherwise."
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
                // Only while tiled windows glow: otherwise there's nothing
                // for floating ones to do differently.
                visible: !!root.s && root.s.tiled.glow.enabled
                on: !root.s || root.s.floating.glow.same
              }
              SwitchRow { panel: root;
                path: "floating.dim.same"
                label: "Dim like tiled windows"
                description: "Off: floating windows dim or not on their own."
                on: !root.s || root.s.floating.dim.same
              }
              ColumnLayout {
                visible: !!root.s && !root.s.floating.dim.same
                Layout.fillWidth: true
                Layout.leftMargin: root.gap
                spacing: root.gap
                SwitchRow { panel: root;
                  path: "floating.dim.enabled"
                  label: "Dim unfocused windows"
                  description: root.s && root.s.tiled.dim.enabled
                    ? "Off: windows on floating workspaces never dim (a dialog over a tiled workspace still does)."
                    : "Tiled windows don't. A window floating over a tiled workspace (a dialog) dims too."
                  on: !!root.s && root.s.floating.dim.enabled
                }
                // Hyprland has one strength for every window.
                SliderRow { panel: root;
                  visible: !!root.s && root.s.floating.dim.enabled
                  label: "How much (tiled windows too)"; path: "tiled.dim.strength"; value: root.s ? root.s.tiled.dim.strength : 0.2; minimum: 0.05; maximum: 0.8; step: 0.01
                  format: function(v) { return Model.percent(v) }
                }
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
            Note { text: "Apps that open their own way, never animate, never dim (a video player), or never wobble." }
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
                    Keys.forwardTo: [heldKeysGuard]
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
                  Keys.forwardTo: [heldKeysGuard]
                  foreground: root.fg
                  Layout.fillWidth: true
                  label: "Animates"
                  checked: appRow.app.animate
                  onClicked: root.changeApp(appRow.index, "animate", !appRow.app.animate)
                }
                Toggle {
                  objectName: "app-dim:" + appRow.index
                  Keys.forwardTo: [heldKeysGuard]
                  foreground: root.fg
                  Layout.fillWidth: true
                  label: "Dims when unfocused"
                  checked: appRow.app.dim
                  onClicked: root.changeApp(appRow.index, "dim", !appRow.app.dim)
                }
                Toggle {
                  objectName: "app-wobble:" + appRow.index
                  Keys.forwardTo: [heldKeysGuard]
                  // An app that never animates never wobbles either.
                  visible: root.wobbleOn && appRow.app.animate
                  foreground: root.fg
                  Layout.fillWidth: true
                  label: "Wobbles"
                  checked: appRow.app.wobble
                  onClicked: root.changeApp(appRow.index, "wobble", !appRow.app.wobble)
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
              Keys.forwardTo: [heldKeysGuard]
              foreground: root.fg
              Layout.fillWidth: true
              label: "Show Tracery's icon on the top bar"
              // On only when it's shown and on a bar: with no copy on any bar
              // it reads off, and switching it on puts it back.
              readonly property bool onBar: !!root.api && root.api.topBarIconShown && root.api.widgetCopies > 0
              description: root.api && root.api.widgetCopies === 0
                ? "It isn't on any bar now: switching this on puts it back."
                : root.api && root.api.onlyThroughWidget
                ? "Hide it here, not by dragging it off: on this install, dragging it off the bar turns Tracery off (omarchy plugin enable io.github.cwilliams5.tracery brings it back)."
                : "Hidden, Tracery keeps working; this switch, or omarchy-shell tracery icon show, brings it back."
              checked: onBar
              onClicked: if (root.api) root.said(root.api.setIcon(!onBar, "panel"))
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
                enabled: root.menuReady
                opacity: enabled ? 1 : 0.5
                Keys.forwardTo: [heldKeysGuard]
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
                text: root.lineState === "ours" ? "Hyprland loads your look itself, before Omarchy's switches: no flash of Omarchy's look after a reload, and Tracery leaves Hyprland's config errors listed across reloads (another plugin that evals after a reload can still empty them). Remove takes the three lines out of looknfeel.lua again." + (root.api && root.api.oldLineWhy !== "" ? " Note: " + root.api.oldLineWhy + "." : "")
                  : root.lineState === "old" ? "looknfeel.lua has the lines an earlier Tracery wrote, which load your look without this version's checks, so Tracery hands them no look" + (root.api && root.api.oldLineWhy !== "" ? " (it didn't replace them: " + root.api.oldLineWhy + ")" : "") + ". Update puts this version's lines in their place; Remove takes them out."
                  : root.lineState === "theirs" ? "looknfeel.lua has a Tracery block that was changed since; it's left alone."
                  : "Optional: three lines at the end of ~/.config/hypr/looknfeel.lua make Hyprland load your look itself. No flash of Omarchy's look after a reload, and Tracery no longer empties Hyprland's list of config errors after one."
              }
              Button {
                objectName: "line"
                visible: root.lineState !== "theirs"
                enabled: root.lineReady
                opacity: enabled ? 1 : 0.5
                Keys.forwardTo: [heldKeysGuard]
                text: root.lineState === "ours" ? "Remove" : root.lineState === "old" ? "Update" : "Add"
                bordered: true
                focusable: true
                foreground: root.fg
                onClicked: root.setLine(root.lineState !== "ours")
              }
              // An earlier release's lines can be taken out too.
              Button {
                objectName: "lineRemoveOld"
                visible: root.lineState === "old"
                enabled: root.lineReady
                opacity: enabled ? 1 : 0.5
                Keys.forwardTo: [heldKeysGuard]
                text: "Remove"
                bordered: true
                focusable: true
                foreground: root.fg
                onClicked: root.setLine(false)
              }
            }
            Note { text: "Settings: " + (root.api ? root.api.settingsPath : "~/.config/omarchy/tracery.json") + ". Esc closes." }
          }
        }

      }
    }
  }
}
