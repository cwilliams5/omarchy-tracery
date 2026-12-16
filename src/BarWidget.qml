import QtQuick
import Quickshell
import qs.Ui
import qs.Commons as Commons
import "Looks.js" as Looks
import "PanelModel.js" as Model
import "Registry.js" as Registry

// The optional top-bar icon: the looks, and Tracery's panel, from the bar.
// Optional (omarchy-plugin skill, optional-widget.md): Tracery works the
// same without it. Hidden with its switch (here, or in the panel), it stays
// on the bar invisible and zero-sized, so an `omarchy plugin add --enable`
// install, which lists Tracery only through this widget, keeps Tracery on.
// `omarchy-shell tracery icon show` brings it back, putting it on the bar
// again if it was dragged off.
//
// No amnesia: the widget keeps nothing of its own. Everything lives in
// tracery.json, through the service. At rest: a static icon.
Panel {
  id: root
  moduleName: "io.github.cwilliams5.tracery"
  ipcTarget: "io.github.cwilliams5.tracery.bar"

  readonly property string pluginId: "io.github.cwilliams5.tracery"

  // The service: Omarchy's lookup, or the shared registry when this copy is
  // hosted on a bar whose shell doesn't answer for Tracery. Looked up again
  // until found (the service may start after the widget).
  property var service: null
  readonly property bool serviceReady: !!root.service
  property int lookups: 0
  function findService() {
    var found = null
    if (root.bar && root.bar.shell && typeof root.bar.shell.serviceFor === "function") found = root.bar.shell.serviceFor(root.pluginId)
    if (!found) found = Registry.service
    if (found && found !== root.service) {
      if (root.counted && root.service) root.service.widgetRemoved()
      root.service = found
      root.service.widgetAdded()
      root.counted = true
    }
    if (!found) {
      root.lookups++
      if (root.lookups === 40) console.log("tracery: the widget hasn't found Tracery's service yet; looking every 5 s for two minutes")
      if (root.lookups === 64) console.log("tracery: the widget never found Tracery's service; it stops looking (restart the shell)")
    }
    return !!found
  }
  property bool counted: false
  // Whether it's still looking: it stops once found, or after about two
  // minutes without (nothing polls for ever, rule 10).
  readonly property alias looking: lookupTimer.running
  Timer {
    id: lookupTimer
    interval: root.lookups < 40 ? 250 : 5000
    running: !root.serviceReady && root.lookups < 64
    repeat: true
    triggeredOnStart: true
    onTriggered: root.findService()
  }
  Component.onDestruction: if (root.counted && root.service) root.service.widgetRemoved()

  readonly property var s: root.serviceReady ? root.service.settings : null
  // Shown until the service says otherwise (and while it can't read its
  // file: the icon is a way into the panel).
  readonly property bool showIcon: !root.serviceReady || root.service.topBarIconShown
  // Hidden: invisible and zero-sized, or Omarchy's bar still counts it for
  // Tab and its numbered panel keys.
  visible: showIcon
  implicitWidth: showIcon ? button.implicitWidth : 0
  implicitHeight: showIcon ? button.implicitHeight : 0

  function openPanel() {
    root.close()
    if (root.serviceReady) root.service.openPanel()
  }

  // A look refused (the settings file broken, or the copy of one's own
  // settings couldn't be made) is said by the service, when the save ends
  // (the dropdown may be closed by then, and has no message line), in
  // Tracery's own words only. The panel's message line and the command's
  // answer give the reason.
  function wear(id) {
    if (root.serviceReady) root.service.wearLook(id, "dropdown")
  }

  // The switch hangs off the icon: close the dropdown first, then hide.
  function hideIcon() {
    root.close()
    if (root.serviceReady) root.service.setIcon(false, "dropdown")
  }

  Item {
    id: anchorPoint
    anchors.fill: parent
  }

  BarIconButton {
    id: button
    objectName: "icon"
    anchors.fill: parent
    bar: root.bar
    iconComponent: Component {
      // Tracery's mark, in the bar's colour (one colour: the second pair of
      // panes at 45%).
      TraceryMark {
        weight: 1.6
        color: button.foreground
      }
    }
    tooltipText: "Tracery: window motion and decoration"
    onPressed: function (pressedButton) { root.toggle() }
  }

  // The keyboard cursor in the dropdown: -1 until an arrow is pressed (as
  // Omarchy's panels), then the looks, the panel button, the icon switch.
  property int cursor: -1
  onOpenedChanged: if (!root.opened) root.cursor = -1
  function activateCursor() {
    if (root.cursor < 0) return
    if (root.cursor < Looks.LOOKS.length) root.wear(Looks.LOOKS[root.cursor].id)
    else if (root.cursor === Looks.LOOKS.length) root.openPanel()
    else root.hideIcon()
  }

  KeyboardPanel {
    id: panel
    anchorItem: anchorPoint
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Commons.Style.space(420))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Commons.Style.space(480))

    // The keyboard, as Omarchy's own bar panels: the arrows move a
    // cursor through the looks, "Open Tracery's panel" and the icon switch;
    // Enter or Space acts; Tab goes to the next bar panel; Esc closes.
    content: PanelKeyCatcher {
      objectName: "keys"
      // A held key's repeats taken first: Omarchy's catcher acts on each, and
      // each would save tracery.json again.
      Keys.forwardTo: [heldKeys]
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onCloseRequested: root.close()
      onMoveRequested: function(dx, dy) {
        if (root.cursor < 0) { root.cursor = 0; return }
        var step = dx !== 0 ? dx : dy
        root.cursor = Math.max(0, Math.min(Looks.LOOKS.length + 1, root.cursor + step))
      }
      // (Omarchy's catcher sends returnRequested and then activateRequested
      // for one Enter: only the second is taken, as Omarchy's panels do.)
      onActivateRequested: root.activateCursor()
      onTabRequested: function(direction) {
        if (root.bar && typeof root.bar.switchPanelFrom === "function") root.bar.switchPanelFrom(root, direction)
      }
      Item {
        id: heldKeys
        Keys.onPressed: function(event) { event.accepted = Model.heldRepeat(event.isAutoRepeat, event.key) }
      }

      Column {
        id: column
        width: parent.width
        spacing: Commons.Style.space(10)

        PanelHero {
          width: parent.width
          title: "Tracery"
          meta: root.serviceReady && root.service.wornLook !== "" ? Looks.byId(root.service.wornLook).name + " look" : "Window motion and decoration"
          foreground: root.bar ? root.bar.foreground : Commons.Color.foreground
          // Tracery's mark, as in the panel's header.
          iconComponent: Component {
            TraceryMark {
              size: Commons.Style.font.display
              weight: 1.3
              color: root.bar ? root.bar.foreground : Commons.Color.foreground
              glassColor: Commons.Color.accent
            }
          }
        }

        ButtonGroup {
          id: looks
          objectName: "looks"
          options: Looks.LOOKS.map(function(l) { return { value: l.id, label: l.name, tooltip: l.description } })
          value: root.serviceReady ? root.service.wornLook : ""
          cursorIndex: root.cursor >= 0 && root.cursor < Looks.LOOKS.length ? root.cursor : -1
          onChanged: function(v) {
            root.wear(v)
            looks.value = Qt.binding(function() { return root.serviceReady ? root.service.wornLook : "" })
          }
        }

        Text {
          objectName: "looks-note"
          width: parent.width
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          text: "A look replaces your motion and decoration settings; your own are copied to Tracery's backups first (the last ones only)."
          color: root.bar ? root.bar.foreground : Commons.Color.foreground
          opacity: 0.65
          font.family: Commons.Style.font.family
          font.pixelSize: Commons.Style.font.caption
        }

        Button {
          objectName: "open"
          text: "Open Tracery's panel"
          bordered: true
          hasCursor: root.cursor === Looks.LOOKS.length
          onClicked: root.openPanel()
        }

        Toggle {
          objectName: "icon-switch"
          width: parent.width
          label: "Top-bar icon"
          description: root.serviceReady && root.service.onlyThroughWidget
            ? "Hide it here, not by dragging it off: on this install, dragging it off the bar turns Tracery off (omarchy plugin enable io.github.cwilliams5.tracery brings it back)."
            : "Hidden, Tracery keeps working. omarchy-shell tracery icon show brings it back."
          checked: root.showIcon
          hasCursor: root.cursor === Looks.LOOKS.length + 1
          onClicked: root.hideIcon()
        }
      }
    }
  }
}
