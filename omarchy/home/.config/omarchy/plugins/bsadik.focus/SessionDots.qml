import QtQuick
import qs.Commons

// One dot per focus session in the cycle; completed ones are filled.
Row {
  id: dots

  property int count: 4
  property int filled: 0
  property color color: "white"
  property real dotSize: 8

  spacing: dotSize * 0.75

  Repeater {
    model: dots.count

    Rectangle {
      required property int index
      readonly property bool done: index < dots.filled
      width: dots.dotSize
      height: dots.dotSize
      radius: dots.dotSize / 2
      color: done ? dots.color : "transparent"
      border.width: Math.max(1, dots.dotSize / 6)
      border.color: done ? dots.color : Qt.rgba(dots.color.r, dots.color.g, dots.color.b, 0.35)
      Behavior on color { ColorAnimation { duration: Style.duration(180) } }
    }
  }
}
