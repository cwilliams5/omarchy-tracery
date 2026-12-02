import QtQuick
import QtQuick.Shapes

// The Tracery mark (branding/framed): the family's rounded-square window
// holding a pointed stained-glass window, its glass in four panes, two of
// them in a second tone. Drawn here rather than from the SVG (whose
// currentColor Qt draws black), so it stays sharp at bar size and takes the
// theme's colours. Geometry is the logo's 64-unit grid (framed/icon.svg).
Item {
  id: root

  property real size: 64
  // The frame, the arch's outline and the glazing bars.
  property color color: "white"
  // Two of the panes, and the other two (the brand's cobalt and ruby; in one
  // colour, the second pair at 45%, as framed/icon.svg).
  property color glassColor: root.color
  property color highlightColor: root.glassColor
  property real highlightOpacity: 0.45
  // Bar icons draw about 12-16 px wide; the logo's lines would thin out there.
  property real weight: 1.0
  readonly property real unit: size / 64

  function faded(c, opacity) { return Qt.rgba(c.r, c.g, c.b, c.a * opacity) }

  width: size
  height: size
  implicitWidth: size
  implicitHeight: size

  Shape {
    width: 64
    height: 64
    preferredRendererType: Shape.CurveRenderer
    transform: Scale { xScale: root.unit; yScale: root.unit }

    ShapePath { // two panes: the arch's left half and the lower right
      strokeColor: "transparent"
      fillColor: root.glassColor
      PathSvg { path: "M17 36 A26 26 0 0 1 32 12.5 V36 Z M32 36 H47 V51 H32 Z" }
    }
    ShapePath { // the other two, in the second tone
      strokeColor: "transparent"
      fillColor: root.faded(root.highlightColor, root.highlightOpacity)
      PathSvg { path: "M32 36 V12.5 A26 26 0 0 1 47 36 Z M17 36 H32 V51 H17 Z" }
    }
    ShapePath { // the glazing bars
      strokeColor: root.color
      strokeWidth: 3 * root.weight
      fillColor: "transparent"
      PathSvg { path: "M32 13 V51 M17 36 H47" }
    }
    ShapePath { // the pointed window's outline
      strokeColor: root.color
      strokeWidth: 3 * root.weight
      fillColor: "transparent"
      joinStyle: ShapePath.RoundJoin
      PathSvg { path: "M17 51 V36 A26 26 0 0 1 32 12.5 A26 26 0 0 1 47 36 V51 Z" }
    }
    ShapePath { // the family's rounded-square frame
      strokeColor: root.color
      strokeWidth: 4 * root.weight
      fillColor: "transparent"
      joinStyle: ShapePath.RoundJoin
      PathSvg { path: "M16 7 H48 A9 9 0 0 1 57 16 V48 A9 9 0 0 1 48 57 H16 A9 9 0 0 1 7 48 V16 A9 9 0 0 1 16 7 Z" }
    }
  }
}
