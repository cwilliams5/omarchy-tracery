import QtQuick
import Quickshell
import qs.Ui
import qs.Commons as Commons
import "Looks.js" as Looks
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
      if (root.lookups === 40) console.log("tracery: the widget hasn't found Tracery's service yet; looking every 5 s")
    }
    return !!found
  }
  property bool counted: false
  // Whether it's still looking (it stops once found: nothing polls, rule 10).
  readonly property alias looking: lookupTimer.running
  Timer {
    id: lookupTimer
    interval: root.lookups < 40 ? 250 : 5000
    running: !root.serviceReady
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

  function wear(id) {
    if (root.serviceReady) root.service.wearLook(id)
  }

  // The switch hangs off the icon: close the dropdown first, then hide.
  function hideIcon() {
    root.close()
    if (root.serviceReady) root.service.setIcon(false)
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
      Text {
        textFormat: Text.PlainText
        text: "\u{f05d8}"
        color: button.foreground
        font.family: Commons.Style.font.family
        font.pixelSize: Commons.Style.font.icon
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
      }
    }
    tooltipText: "Tracery: window motion and decoration"
    onPressed: function (pressedButton) { root.toggle() }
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

    content: PanelKeyCatcher {
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onCloseRequested: root.close()

      Column {
        id: column
        width: parent.width
        spacing: Commons.Style.space(10)

        PanelHero {
          width: parent.width
          title: "Tracery"
          meta: root.s && root.s.look ? ((Looks.byId(root.s.look) || {}).name || "") + " look" : "Window motion and decoration"
          foreground: root.bar ? root.bar.foreground : Commons.Color.foreground
          iconComponent: Component {
            Text {
              textFormat: Text.PlainText
              text: "\u{f05d8}"
              color: Commons.Color.accent
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.display
            }
          }
        }

        ButtonGroup {
          id: looks
          objectName: "looks"
          options: Looks.LOOKS.map(function(l) { return { value: l.id, label: l.name, tooltip: l.description } })
          value: root.s ? root.s.look : ""
          onChanged: function(v) {
            root.wear(v)
            looks.value = Qt.binding(function() { return root.s ? root.s.look : "" })
          }
        }

        Button {
          objectName: "open"
          text: "Open Tracery's panel"
          bordered: true
          onClicked: root.openPanel()
        }

        Toggle {
          objectName: "icon-switch"
          width: parent.width
          label: "Top-bar icon"
          description: root.serviceReady && root.service.onlyThroughWidget
            ? "Hide it here, not by dragging it off: on this install, dragging it off the bar turns Tracery off. omarchy-shell tracery icon show brings it back."
            : "Hidden, Tracery keeps working. omarchy-shell tracery icon show brings it back."
          checked: root.showIcon
          onClicked: root.hideIcon()
        }
      }
    }
  }
}
