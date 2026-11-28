import QtQuick
import qs.Ui

// The Omarchy logo button, opening omacast instead of the Omarchy menu.
// Right click still opens a terminal, as the built-in button does.
BarWidget {
  id: root
  moduleName: "bsadik.omacast-button"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    fontFamily: "omarchy"
    onPressed: function(button) {
      if (!root.bar) return
      if (button === Qt.RightButton) root.bar.run("xdg-terminal-exec")
      else root.bar.run("omarchy-shell omacast toggle")
    }
  }
}
