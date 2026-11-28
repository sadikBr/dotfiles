import QtQuick
import qs.Commons
import qs.Ui

// Bar button that shows or hides the on-screen keyboard.
BarWidget {
  id: root
  moduleName: "bsadik.osk"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰌌"
    slotSize: Style.bar.statusSlot
    // The keyboard glyph is wide and short, so at the shared icon size it
    // reads smaller than its neighbours; draw it a little larger.
    scale: 1.2
    tooltipText: "On-screen keyboard"
    onPressed: if (root.bar) root.bar.run("osk-toggle")
  }
}
