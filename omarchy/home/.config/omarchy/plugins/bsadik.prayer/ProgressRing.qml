import QtQuick
import QtQuick.Shapes
import qs.Commons

// Circular progress: a faint full track with a rounded arc drawn over it,
// starting at twelve o'clock and running clockwise.
Item {
  id: ring

  property real progress: 0
  property real thickness: 6
  property color trackColor: "#20ffffff"
  property color barColor: "white"

  readonly property real radius: Math.max(0, Math.min(width, height) / 2 - thickness / 2)
  property real shown: progress
  Behavior on shown { NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeColor: ring.trackColor
      strokeWidth: ring.thickness
      fillColor: "transparent"
      PathAngleArc {
        centerX: ring.width / 2; centerY: ring.height / 2
        radiusX: ring.radius; radiusY: ring.radius
        startAngle: 0; sweepAngle: 360
      }
    }

    ShapePath {
      strokeColor: ring.shown > 0.001 ? ring.barColor : "transparent"
      strokeWidth: ring.thickness
      capStyle: ShapePath.RoundCap
      fillColor: "transparent"
      PathAngleArc {
        centerX: ring.width / 2; centerY: ring.height / 2
        radiusX: ring.radius; radiusY: ring.radius
        startAngle: -90
        sweepAngle: 360 * Math.min(1, Math.max(0, ring.shown))
      }
    }
  }
}
