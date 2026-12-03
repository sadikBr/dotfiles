import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// A strip of touch buttons, shown only while the laptop is folded into a
// tablet. It stands in for the keyboard shortcuts that move between windows
// and workspaces, opens a grid of apps to launch, takes screenshots, and sits
// above fullscreen windows.
//
// The grip at the top of the strip moves it: drag it anywhere on screen, or
// tap it to fold the strip down to just the grip and back. Where it sits and
// whether it is folded are kept in ~/.local/state/bsadik-tablet-nav.json.
//
// The camera button shoots the whole screen; hold it to pick a region
// instead. The strip hides itself while the shot is taken.
//
// osk-auto shows and hides it over IPC when the fold switch flips:
//   omarchy-shell bsadik.tablet-nav show|hide
// `apps` opens or closes the app grid while the strip is showing,
// `collapse` folds or unfolds it, and `screenshot [mode]` takes a shot.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool active: false
  property bool appsOpen: false

  // Hidden for a moment while a screenshot is taken, so it stays out of it.
  property bool capturing: false

  onActiveChanged: if (!active) appsOpen = false

  // Folded down to just the grip, and where the strip sits: its horizontal
  // centre and its top edge, as fractions of the screen so a rotated screen
  // keeps it in a sensible place. A negative top means "centred".
  readonly property bool collapsed: saved.collapsed
  readonly property real posX: saved.x
  readonly property real posY: saved.y

  onCollapsedChanged: if (collapsed) appsOpen = false

  function setCollapsed(value) {
    saved.collapsed = value
    stateFile.writeAdapter()
  }

  function moveTo(x, y) {
    saved.x = Math.max(0, Math.min(1, x))
    saved.y = Math.max(0, Math.min(1, y))
  }

  function savePosition() { stateFile.writeAdapter() }

  function screenshot(mode) {
    if (root.capturing) return
    root.appsOpen = false
    root.capturing = true
    shot.mode = mode || "fullscreen"
    shot.running = true
  }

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
  readonly property int dragThreshold: 10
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
      { icon: glyph(0xF018D), command: hypr("workspace.toggle_special(\"qconsole\")") },
      { icon: glyph(0xF0100), screenshot: true }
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
    function apps(): void { if (root.active && !root.collapsed) root.appsOpen = !root.appsOpen }
    function collapse(): void { root.setCollapsed(!root.collapsed) }
    function screenshot(mode: string): void { root.screenshot(mode) }
  }

  FileView {
    id: stateFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/bsadik-tablet-nav.json"
    blockLoading: true
    printErrors: false

    JsonAdapter {
      id: saved
      property bool collapsed: false
      property real x: 1
      property real y: -1
    }
  }

  // Waits a beat so the strip is off screen, then shoots. The strip comes
  // back once the capture is done (or given up on).
  Process {
    id: shot
    property string mode: "fullscreen"
    command: ["bash", "-c", "sleep 0.25; exec omarchy-capture-screenshot \"$1\"", "tablet-nav", mode]
    onExited: root.capturing = false
  }

  // In case the capture tool lingers after the shot, never stay hidden long.
  Timer {
    interval: shot.mode === "fullscreen" ? 2500 : 60000
    running: root.capturing
    onTriggered: root.capturing = false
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
    signal held()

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
      onPressAndHold: button.held()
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

      visible: root.active && !root.capturing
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

        readonly property real maxX: Math.max(root.edgeGap, window.width - width - root.edgeGap)
        readonly property real maxY: Math.max(root.edgeGap, window.height - height - root.edgeGap)
        readonly property real centreX: x + width / 2
        readonly property bool onRight: centreX > window.width / 2

        x: Math.max(root.edgeGap, Math.min(maxX, root.posX * window.width - width / 2))
        y: Math.max(root.edgeGap, Math.min(maxY,
          root.posY < 0 ? (window.height - expandedHeight) / 2 : root.posY * window.height))

        // The height it has unfolded, to centre it before it is ever moved.
        readonly property real expandedHeight: grip.height + groupsColumn.implicitHeight + 15
        width: column.implicitWidth + 10
        height: column.implicitHeight + 10
        radius: Style.cornerRadius
        color: root.surface
        border.width: 1
        border.color: root.line
        clip: true

        Behavior on height {
          NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }

        // Swallow taps that land between buttons while the grid is open.
        MouseArea { anchors.fill: parent }

        Column {
          id: column
          anchors.top: parent.top
          anchors.topMargin: 5
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: 5

          // Drag to move the strip, tap to fold or unfold it.
          Rectangle {
            id: grip

            property bool dragging: false
            property real startX: 0
            property real startY: 0
            property real startStripX: 0
            property real startStripY: 0

            width: root.buttonSize
            height: root.collapsed ? root.buttonSize : 26
            radius: root.innerRadius
            color: gripTouch.pressed ? Qt.alpha(Commons.Color.accent, 0.22) : "transparent"
            Behavior on color { ColorAnimation { duration: Style.duration(120) } }

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              // A four-way drag mark while folded, a short grab bar otherwise.
              text: root.collapsed ? root.glyph(0xF01DD) : root.glyph(0xF01DC)
              font.family: Style.font.family
              font.pixelSize: root.glyphSize
              color: root.collapsed || grip.dragging ? Commons.Color.accent : Qt.alpha(root.ink, 0.6)
            }

            MouseArea {
              id: gripTouch
              anchors.fill: parent
              preventStealing: true

              onPressed: mouse => {
                var p = mapToItem(scrim, mouse.x, mouse.y)
                grip.startX = p.x
                grip.startY = p.y
                grip.startStripX = strip.x
                grip.startStripY = strip.y
                grip.dragging = false
              }
              onPositionChanged: mouse => {
                var p = mapToItem(scrim, mouse.x, mouse.y)
                var dx = p.x - grip.startX
                var dy = p.y - grip.startY
                if (!grip.dragging && Math.sqrt(dx * dx + dy * dy) < root.dragThreshold) return
                if (!grip.dragging) {
                  grip.dragging = true
                  root.appsOpen = false
                }
                var nx = Math.max(root.edgeGap, Math.min(strip.maxX, grip.startStripX + dx))
                var ny = Math.max(root.edgeGap, Math.min(strip.maxY, grip.startStripY + dy))
                root.moveTo((nx + strip.width / 2) / window.width, ny / window.height)
              }
              onReleased: {
                if (grip.dragging) root.savePosition()
                else root.setCollapsed(!root.collapsed)
                grip.dragging = false
              }
              onCanceled: {
                if (grip.dragging) root.savePosition()
                grip.dragging = false
              }
            }
          }

          Column {
           id: groupsColumn
           visible: !root.collapsed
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
                    onHeld: if (modelData.screenshot === true) root.screenshot("region")
                    onTapped: {
                      if (modelData.apps === true) {
                        root.appsOpen = !root.appsOpen
                      } else if (modelData.screenshot === true) {
                        root.screenshot("fullscreen")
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
      }

      Rectangle {
        id: drawer

        readonly property int pad: 12
        readonly property int rows: Math.max(1, Math.ceil(grid.count / root.appColumns))

        // Opens beside the strip, on whichever side has the room.
        x: strip.onRight ? strip.x - width - root.edgeGap : strip.x + strip.width + root.edgeGap
        y: Math.max(root.edgeGap, Math.min(parent.height - height - root.edgeGap,
          strip.y + strip.height / 2 - height / 2))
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
        transformOrigin: strip.onRight ? Item.Right : Item.Left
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
