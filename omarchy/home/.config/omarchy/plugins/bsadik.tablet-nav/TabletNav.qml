import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// A strip of touch buttons on the right screen edge, shown only while the
// laptop is folded into a tablet. It stands in for the keyboard shortcuts
// that move between windows and workspaces, opens a grid of apps to launch,
// and sits above fullscreen windows.
//
// osk-auto shows and hides it over IPC when the fold switch flips:
//   omarchy-shell bsadik.tablet-nav show|hide
// `apps` opens or closes the app grid while the strip is showing.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool active: false
  property bool appsOpen: false

  onActiveChanged: if (!active) appsOpen = false

  // Apps listed first in the grid, by desktop file name without ".desktop".
  // Everything else follows alphabetically.
  readonly property var pinnedApps: [
    "omarchy-browser",
    "org.gnome.Nautilus",
    "obsidian",
    "YouTube",
    "WhatsApp"
  ]

  readonly property int buttonSize: 46
  readonly property int glyphSize: 22
  readonly property int edgeGap: 8
  readonly property int appColumns: 5
  readonly property int appCellWidth: 92
  readonly property int appCellHeight: 88
  readonly property int appIconSize: 44

  readonly property color surface: Commons.Color.popups.background
  readonly property color ink: Commons.Color.popups.text
  readonly property color line: Commons.Color.popups.border
  readonly property int innerRadius: Math.max(0, Style.cornerRadius - 3)

  function glyph(codePoint) {
    return String.fromCodePoint(codePoint)
  }

  function hypr(dispatcher) {
    return "hyprctl eval 'hl.dispatch(hl.dsp." + dispatcher + ")'"
  }

  // Buttons run top to bottom; a thin rule separates each group.
  // Icons are Material Design glyphs from the Nerd Font.
  readonly property var groups: [
    [
      { icon: glyph(0xF003B), apps: true }
    ],
    [
      { icon: glyph(0xF013F), command: hypr("focus({ workspace = \"m-1\" })") },
      { icon: glyph(0xF0141), command: hypr("focus({ direction = \"l\" })") },
      { icon: glyph(0xF0142), command: hypr("focus({ direction = \"r\" })") },
      { icon: glyph(0xF013C), command: hypr("focus({ workspace = \"m+1\" })") }
    ],
    [
      { icon: glyph(0xF0293), command: hypr("window.fullscreen({ mode = \"fullscreen\" })") },
      { icon: glyph(0xF097B), command: "osk-toggle" },
      { icon: glyph(0xF018D), command: hypr("workspace.toggle_special(\"qconsole\")") }
    ],
    [
      { icon: glyph(0xF0156), command: hypr("window.close()"), danger: true }
    ]
  ]

  // Pinned apps in their listed order (even ones hidden from the launcher,
  // like the default browser entry), then every launcher-visible app by name.
  readonly property var apps: {
    var values = DesktopEntries.applications.values || []
    var pinned = []
    for (var p = 0; p < root.pinnedApps.length; p++) {
      var found = DesktopEntries.byId(root.pinnedApps[p])
      if (found) pinned.push(found)
    }
    var rest = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (!entry || entry.noDisplay) continue
      if (root.pinnedApps.indexOf(String(entry.id)) < 0) rest.push(entry)
    }
    rest.sort(function(a, b) {
      return String(a.name || a.id).toLowerCase().localeCompare(String(b.name || b.id).toLowerCase())
    })
    return pinned.concat(rest)
  }

  function iconSource(icon) {
    var value = String(icon || "")
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    var themed = value.length > 0 ? Quickshell.iconPath(value, true) : ""
    return themed.length > 0 ? themed : Quickshell.iconPath("application-x-executable", true)
  }

  // Launches the way the Omarchy app menu does: terminal apps through the TUI
  // launcher, everything else in its own scope via gtk-launch.
  function launch(entry) {
    root.appsOpen = false
    if (!entry) return
    if (entry.runInTerminal) {
      var words = (entry.command || []).filter(function(word) { return !/^%[a-zA-Z]$/.test(String(word)) })
      if (words.length > 0) {
        Util.execArgv(["omarchy-launch-tui"].concat(words))
        return
      }
    }
    Util.execArgv(["uwsm-app", "--", "gtk-launch", String(entry.id) + ".desktop"])
  }

  ShellIpc {
    target: "bsadik.tablet-nav"

    function show(): void { root.active = true }
    function hide(): void { root.active = false }
    function toggle(): void { root.active = !root.active }
    function apps(): void { if (root.active) root.appsOpen = !root.appsOpen }
  }

  // Pick the state back up after a shell or plugin reload.
  Process {
    command: ["osk-auto", "status"]
    running: true
    stdout: SplitParser {
      onRead: data => root.active = String(data).trim() === "running"
    }
  }

  component NavButton: Rectangle {
    id: button

    property string icon: ""
    property bool danger: false
    property bool selected: false
    signal tapped()

    readonly property color tone: danger ? Commons.Color.urgent : Commons.Color.accent

    width: root.buttonSize
    height: root.buttonSize
    radius: root.innerRadius
    color: touch.pressed ? tone
      : selected ? Qt.alpha(tone, 0.2)
      : "transparent"
    scale: touch.pressed ? 0.94 : 1

    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    Behavior on scale {
      NumberAnimation { duration: Style.duration(120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: button.icon
      font.family: Style.font.family
      font.pixelSize: root.glyphSize
      color: touch.pressed ? root.surface
        : button.danger ? Commons.Color.urgent
        : button.selected ? Commons.Color.accent
        : root.ink
    }

    MouseArea {
      id: touch
      anchors.fill: parent
      onClicked: button.tapped()
    }
  }

  Variants {
    model: Quickshell.screens

    // The window covers the screen so the app grid has room to open, but it
    // only takes touches on the strip — and everywhere while the grid is open,
    // so a tap outside dismisses it.
    PanelWindow {
      id: window

      required property var modelData
      screen: modelData

      visible: root.active
      color: "transparent"
      WlrLayershell.namespace: "tablet-nav"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore
      exclusiveZone: 0

      anchors { top: true; bottom: true; left: true; right: true }

      mask: Region { item: root.appsOpen ? scrim : strip }

      Rectangle {
        id: scrim
        anchors.fill: parent
        color: Commons.Color.menu.scrim
        opacity: root.appsOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Style.duration(root.appsOpen ? 180 : 120) } }

        MouseArea {
          anchors.fill: parent
          onClicked: root.appsOpen = false
        }
      }

      Rectangle {
        id: strip
        anchors.right: parent.right
        anchors.rightMargin: root.edgeGap
        anchors.verticalCenter: parent.verticalCenter
        width: column.implicitWidth + 10
        height: column.implicitHeight + 10
        radius: Style.cornerRadius
        color: root.surface
        border.width: 1
        border.color: root.line

        // Swallow taps that land between buttons while the grid is open.
        MouseArea { anchors.fill: parent }

        Column {
          id: column
          anchors.centerIn: parent
          spacing: 5

          Repeater {
            model: root.groups

            Column {
              id: group
              required property var modelData
              required property int index
              spacing: 5

              Rectangle {
                visible: group.index > 0
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.buttonSize - 16
                height: 1
                color: Qt.alpha(root.ink, 0.18)
              }

              Column {
                spacing: 2

                Repeater {
                  model: group.modelData

                  NavButton {
                    required property var modelData
                    icon: modelData.icon
                    danger: modelData.danger === true
                    selected: modelData.apps === true && root.appsOpen
                    onTapped: {
                      if (modelData.apps === true) {
                        root.appsOpen = !root.appsOpen
                      } else {
                        root.appsOpen = false
                        Util.execDetached(modelData.command)
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }

      Rectangle {
        id: drawer

        readonly property int pad: 12
        readonly property int rows: Math.max(1, Math.ceil(grid.count / root.appColumns))

        anchors.right: strip.left
        anchors.rightMargin: root.edgeGap
        anchors.verticalCenter: parent.verticalCenter
        width: root.appColumns * root.appCellWidth + pad * 2
        // Whole rows only, so the last visible row is never cut in half.
        readonly property int fitRows: Math.max(1, Math.floor((parent.height - root.edgeGap * 8 - pad * 2) / root.appCellHeight))
        height: Math.min(rows, fitRows) * root.appCellHeight + pad * 2
        radius: Style.cornerRadius
        color: root.surface
        border.width: 1
        border.color: root.line

        visible: opacity > 0
        opacity: root.appsOpen ? 1 : 0
        scale: root.appsOpen ? 1 : 0.97
        transformOrigin: Item.Right
        Behavior on opacity {
          NumberAnimation { duration: Style.duration(root.appsOpen ? 180 : 120); easing.type: Easing.OutCubic }
        }
        Behavior on scale {
          NumberAnimation {
            duration: Style.duration(root.appsOpen ? 180 : 120)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
        }

        // Taps on the padding should not fall through to the scrim.
        MouseArea { anchors.fill: parent }

        GridView {
          id: grid
          anchors.fill: parent
          anchors.margins: drawer.pad
          clip: true
          cellWidth: root.appCellWidth
          cellHeight: root.appCellHeight
          boundsBehavior: Flickable.StopAtBounds
          model: root.apps

          // Start from the top each time it opens.
          Connections {
            target: root
            function onAppsOpenChanged() { if (root.appsOpen) grid.positionViewAtBeginning() }
          }

          delegate: Item {
            id: cell
            required property var modelData

            width: root.appCellWidth
            height: root.appCellHeight

            Rectangle {
              anchors.fill: parent
              anchors.margins: 2
              radius: root.innerRadius
              color: tap.pressed ? Qt.alpha(Commons.Color.accent, 0.22) : "transparent"
              scale: tap.pressed ? 0.96 : 1
              Behavior on scale {
                NumberAnimation { duration: Style.duration(120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
              }

              Column {
                anchors.centerIn: parent
                width: parent.width - 8
                spacing: 6

                Image {
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: root.appIconSize
                  height: root.appIconSize
                  sourceSize.width: root.appIconSize * 2
                  sourceSize.height: root.appIconSize * 2
                  fillMode: Image.PreserveAspectFit
                  asynchronous: true
                  smooth: true
                  source: root.iconSource(cell.modelData.icon)
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: String(cell.modelData.name || cell.modelData.id)
                  horizontalAlignment: Text.AlignHCenter
                  elide: Text.ElideRight
                  maximumLineCount: 1
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  color: root.ink
                }
              }
            }

            MouseArea {
              id: tap
              anchors.fill: parent
              onClicked: root.launch(cell.modelData)
            }
          }
        }
      }
    }
  }
}
