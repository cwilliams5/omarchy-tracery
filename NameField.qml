import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A one-line field for a profile's name that is not a native Qt text input.
// Qt 6.12's editable TextInput/TextField reads offered clipboard text by
// itself, whenever the clipboard changes, with no size or time limit (the
// marketplace's reviewers block plugins on it); this field never touches the
// clipboard. Its text lives in a QML string, drawn as plain Text; only
// printable characters typed one at a time reach it, at most maxLength.
// (Legato's SignInField, without its paste: a name is typed.)
//
// It looks like the shell's TextField: the same fill, border and padding.
FocusScope {
  id: root

  property string text: ""
  property string placeholderText: ""
  property int maxLength: 40
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent

  signal accepted()   // Enter
  signal escaped()    // Esc

  readonly property bool _focused: activeFocus
  readonly property bool _hot: pointer.containsMouse
  readonly property var _borderSpec: Border.controlSpec(_focused ? "focus" : (_hot ? "hover-cursor" : "normal"), foreground, accent)
  readonly property real _padX: Style.spacing.controlPaddingX
  readonly property real _padY: Style.spacing.inputPaddingY

  activeFocusOnTab: true
  implicitWidth: Style.space(200)
  implicitHeight: shown.implicitHeight + _padY * 2 + Border.top(_borderSpec) + Border.bottom(_borderSpec)

  Keys.onPressed: function(event) {
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.accepted(); event.accepted = true; return }
    if (event.key === Qt.Key_Escape) { root.escaped(); event.accepted = true; return }
    if (event.key === Qt.Key_Backspace) {
      root.text = ctrl ? "" : root.text.slice(0, -1)
      event.accepted = true
      return
    }
    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) return  // focus moves on
    if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return  // shortcuts aren't text
    // Printable text only: no control characters reach the field.
    if (event.text.length > 0 && !/[\x00-\x1f\x7f]/.test(event.text)) {
      if (root.text.length + event.text.length <= root.maxLength) root.text += event.text
      event.accepted = true
    }
  }

  BorderSurface {
    anchors.fill: parent
    color: Style.controlFill(root._focused, root._hot, root.foreground, root.accent)
    borderSpec: root._borderSpec
    radius: Style.cornerRadius
  }

  Item {
    id: viewport
    anchors.fill: parent
    anchors.leftMargin: root._padX + Border.left(root._borderSpec)
    anchors.rightMargin: root._padX + Border.right(root._borderSpec)
    clip: true

    Text {
      id: shown
      anchors.verticalCenter: parent.verticalCenter
      // The end of a long name stays in view, next to the caret.
      x: Math.min(0, viewport.width - implicitWidth - caret.width - 1)
      textFormat: Text.PlainText
      text: root.text === "" ? root.placeholderText : root.text
      color: root.text === "" ? Qt.darker(root.foreground, 1.6) : root.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    Rectangle {
      id: caret
      visible: root.activeFocus
      width: Math.max(1, Math.round(Style.font.body / 12))
      height: shown.font.pixelSize + 2
      anchors.verticalCenter: parent.verticalCenter
      x: root.text === "" ? 0 : shown.x + shown.implicitWidth + 1
      color: root.accent
    }
  }

  MouseArea {
    id: pointer
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.IBeamCursor
    onPressed: root.forceActiveFocus()
  }
}
