import QtQuick
import Quickshell
import qs.Commons

// Tracery's service: applies the look in ~/.config/omarchy/tracery.json to
// the running Hyprland. (A1 skeleton: it only says it started.)
Item {
  id: root

  // Injected by the Omarchy service-plugin host.
  property var shell: null
  property var manifest: null

  readonly property string version: "0.1.0"

  Component.onCompleted: console.log("tracery: started " + root.version)
}
