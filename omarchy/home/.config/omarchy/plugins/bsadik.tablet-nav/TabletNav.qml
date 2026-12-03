import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// A floating dock of touch buttons, shown only while the laptop is folded
// into a tablet. It stands in for the keyboard shortcuts that move between
// windows and workspaces, opens a grid of apps to launch, takes screenshots,
// and sits above fullscreen windows.
//
// The dock always rests against a screen edge: drag its handle anywhere and,
// on release, it snaps to the nearest edge (a guide on that edge shows where
// it will land). Along the left or right edge it stands upright; along the
// top or bottom it lies flat. Tap the handle to fold the dock down to a
// single button and back. Edge, place along it and folded state are kept in
// ~/.local/state/bsadik-tablet-nav.json.
//
// The camera button shoots the whole screen; hold it to pick a region
// instead. The dock hides itself while the shot is taken.
//
// osk-auto shows and hides it over IPC when the fold switch flips:
//   omarchy-shell bsadik.tablet-nav show|hide
// `apps` opens or closes the app grid while the dock is showing,
// `collapse` folds or unfolds it, `screenshot [mode]` takes a shot, and
// `dock <left|right|top|bottom>` moves it to an edge.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool active: false
  property bool appsOpen: false

  // Hidden for a moment while a screenshot is taken, so it stays out of it.
  property bool capturing: false

  onActiveChanged: if (!active) appsOpen = false

  readonly property var edges: ["left", "right", "top", "bottom"]
  readonly property string edge: edges.indexOf(saved.edge) >= 0 ? saved.edge : "right"
  readonly property real along: Math.max(0, Math.min(1, saved.along))
  readonly property bool horizontal: edge === "top" || edge === "bottom"
  readonly property bool collapsed: saved.collapsed

  onCollapsedChanged: if (collapsed) appsOpen = false

  function setCollapsed(value) {
    saved.collapsed = value
    stateFile.writeAdapter()
  }

  function dockTo(edge, along) {
    if (edges.indexOf(edge) < 0) return
    saved.edge = edge
    saved.along = Math.max(0, Math.min(1, along))
    stateFile.writeAdapter()
  }

  function screenshot(mode) {
    if (root.capturing) return
    root.appsOpen = false
    root.capturing = true
    shot.mode = mode === "region" ? "region" : "fullscreen"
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

  readonly property int buttonSize: 44
  readonly property int glyphSize: 21
  readonly property int edgeGap: 10
  readonly property int dockPad: 6
  readonly property int dockRadius: 20
  readonly property int buttonRadius: 14
  readonly property int handleDepth: 18
  readonly property int dragThreshold: 10
  readonly property int appColumns: 5
  readonly property int appCellWidth: 92
  readonly property int appCellHeight: 88
  readonly property int appIconSize: 44

  readonly property color surface: Commons.Color.popups.background
  readonly property color ink: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent

  function glyph(codePoint) {
    return String.fromCodePoint(codePoint)
  }

  function hypr(dispatcher) {
    return "hyprctl eval 'hl.dispatch(hl.dsp." + dispatcher + ")'"
  }

  // Buttons in order; a "sep" entry draws a thin divider between groups.
  // Icons are Material Design glyphs from the Nerd Font.
  readonly property var items: [
    { icon: glyph(0xF003B), apps: true },
    { sep: true },
    { icon: glyph(0xF013F), command: hypr("focus({ workspace = \"m-1\" })") },
    { icon: glyph(0xF0141), command: hypr("focus({ direction = \"l\" })") },
    { icon: glyph(0xF0142), command: hypr("focus({ direction = \"r\" })") },
    { icon: glyph(0xF013C), command: hypr("focus({ workspace = \"m+1\" })") },
    { sep: true },
    { icon: glyph(0xF0293), command: hypr("window.fullscreen({ mode = \"fullscreen\" })") },
    { icon: glyph(0xF097B), command: "osk-toggle" },
    { icon: glyph(0xF018D), command: hypr("workspace.toggle_special(\"qconsole\")") },
    { icon: glyph(0xF0100), screenshot: true },
    { sep: true },
    { icon: glyph(0xF0156), command: hypr("window.close()"), danger: true }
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
    function dock(edge: string): void { root.dockTo(edge, root.along) }
  }

  FileView {
    id: stateFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/bsadik-tablet-nav.json"
    blockLoading: true
    printErrors: false

    JsonAdapter {
      id: saved
      property bool collapsed: false
      property string edge: "right"
      property real along: 0.5
    }
  }

  // Waits a beat so the dock is off screen, then shoots. The dock comes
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

  component NavButton: Item {
    id: button

    property string icon: ""
    property bool danger: false
    property bool selected: false
    signal tapped()
    signal held()

    readonly property color tone: danger ? Commons.Color.urgent : root.accent

    Rectangle {
      anchors.fill: parent
      radius: root.buttonRadius
      color: touch.pressed ? button.tone
        : button.selected ? Qt.alpha(button.tone, 0.18)
        : "transparent"
      scale: touch.pressed ? 0.92 : 1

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
          : button.selected ? root.accent
          : Qt.alpha(root.ink, 0.86)
      }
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

    // The window covers the screen (below the bar) so the dock can sit on any
    // edge and the app grid has room to open, but it only takes touches on
    // the dock — and everywhere while the grid is open, so a tap outside
    // dismisses it.
    PanelWindow {
      id: window

      required property var modelData
      screen: modelData

      visible: root.active && !root.capturing
      color: "transparent"
      WlrLayershell.namespace: "tablet-nav"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0

      anchors { top: true; bottom: true; left: true; right: true }

      mask: Region { item: root.appsOpen ? scrim : dock }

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

      // While dragging: a glowing bar on the edge the dock will snap to.
      Rectangle {
        id: guide

        readonly property bool alongSide: dock.target.edge === "left" || dock.target.edge === "right"
        readonly property real span: Math.max(dock.width, dock.height)

        visible: opacity > 0
        opacity: dock.dragging ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Style.duration(dock.dragging ? 160 : 120) } }

        width: alongSide ? 4 : span
        height: alongSide ? span : 4
        radius: 2
        color: Qt.alpha(root.accent, 0.75)

        x: dock.target.edge === "left" ? 3
          : dock.target.edge === "right" ? window.width - width - 3
          : Math.max(root.edgeGap, Math.min(window.width - width - root.edgeGap, dock.target.along * window.width - width / 2))
        y: dock.target.edge === "top" ? 3
          : dock.target.edge === "bottom" ? window.height - height - 3
          : Math.max(root.edgeGap, Math.min(window.height - height - root.edgeGap, dock.target.along * window.height - height / 2))

        Behavior on x { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      }

      Item {
        id: dock

        property bool dragging: false
        property real dragX: 0
        property real dragY: 0
        property real startX: 0
        property real startY: 0
        property real startDockX: 0
        property real startDockY: 0

        // The edge nearest the dock's centre, and where along it.
        readonly property var target: {
          var cx = x + width / 2
          var cy = y + height / 2
          var W = window.width, H = window.height
          var best = "left", d = cx
          if (W - cx < d) { best = "right"; d = W - cx }
          if (cy < d) { best = "top"; d = cy }
          if (H - cy < d) { best = "bottom"; d = H - cy }
          var side = best === "left" || best === "right"
          return { edge: best, along: side ? cy / Math.max(1, H) : cx / Math.max(1, W) }
        }

        readonly property real snapX: root.edge === "left" ? root.edgeGap
          : root.edge === "right" ? window.width - width - root.edgeGap
          : Math.max(root.edgeGap, Math.min(window.width - width - root.edgeGap, root.along * window.width - width / 2))
        readonly property real snapY: root.edge === "top" ? root.edgeGap
          : root.edge === "bottom" ? window.height - height - root.edgeGap
          : Math.max(root.edgeGap, Math.min(window.height - height - root.edgeGap, root.along * window.height - height / 2))

        x: dragging ? dragX : snapX
        y: dragging ? dragY : snapY
        width: content.width + root.dockPad * 2
        height: content.height + root.dockPad * 2

        // Glide into place after a drag or a flip; follow the finger exactly.
        Behavior on x {
          enabled: !handleTouch.pressed
          NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic }
        }
        Behavior on y {
          enabled: !handleTouch.pressed
          NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic }
        }

        scale: dragging ? 1.04 : 1
        Behavior on scale { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }

        RectangularShadow {
          anchors.fill: background
          radius: background.radius
          offset.y: dock.dragging ? 10 : 5
          blur: dock.dragging ? 34 : 22
          spread: 0
          color: Qt.alpha("black", dock.dragging ? 0.32 : 0.24)
          Behavior on blur { NumberAnimation { duration: Style.duration(160) } }
        }

        Rectangle {
          id: background
          anchors.fill: parent
          radius: Math.min(root.dockRadius, Math.min(width, height) / 2)
          color: root.surface
          border.width: 1
          border.color: Qt.alpha(root.ink, 0.10)
        }

        // Swallow taps that land between buttons while the grid is open.
        MouseArea { anchors.fill: parent }

        Grid {
          id: content
          x: root.dockPad
          y: root.dockPad
          rows: root.horizontal ? 1 : -1
          columns: root.horizontal ? -1 : 1
          spacing: 3
          horizontalItemAlignment: Grid.AlignHCenter
          verticalItemAlignment: Grid.AlignVCenter

          // Drag to move the dock, tap to fold or unfold it.
          Item {
            id: handle

            width: root.collapsed ? root.buttonSize : (root.horizontal ? root.handleDepth : root.buttonSize)
            height: root.collapsed ? root.buttonSize : (root.horizontal ? root.buttonSize : root.handleDepth)

            Rectangle {
              anchors.fill: parent
              radius: root.buttonRadius
              color: handleTouch.pressed && !dock.dragging ? Qt.alpha(root.accent, 0.18) : "transparent"
              Behavior on color { ColorAnimation { duration: Style.duration(120) } }
            }

            // A grab bar, like the handle on a phone's bottom sheet.
            Rectangle {
              visible: !root.collapsed
              anchors.centerIn: parent
              width: root.horizontal ? 4 : 22
              height: root.horizontal ? 22 : 4
              radius: 2
              color: dock.dragging ? root.accent : Qt.alpha(root.ink, 0.32)
              Behavior on color { ColorAnimation { duration: Style.duration(120) } }
            }

            // Folded, the dock is a single button that opens it again.
            Text {
              visible: root.collapsed
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.glyph(root.horizontal ? 0xF01D8 : 0xF01D9)
              font.family: Style.font.family
              font.pixelSize: root.glyphSize + 3
              color: root.accent
            }

            MouseArea {
              id: handleTouch
              anchors.fill: parent
              // A finger is wider than the bar: reach a little past it.
              anchors.margins: -root.dockPad
              preventStealing: true

              onPressed: mouse => {
                var p = mapToItem(scrim, mouse.x, mouse.y)
                dock.startX = p.x
                dock.startY = p.y
                dock.startDockX = dock.x
                dock.startDockY = dock.y
              }
              onPositionChanged: mouse => {
                var p = mapToItem(scrim, mouse.x, mouse.y)
                var dx = p.x - dock.startX
                var dy = p.y - dock.startY
                if (!dock.dragging) {
                  if (Math.sqrt(dx * dx + dy * dy) < root.dragThreshold) return
                  root.appsOpen = false
                  dock.dragX = dock.startDockX
                  dock.dragY = dock.startDockY
                  dock.dragging = true
                }
                dock.dragX = Math.max(0, Math.min(window.width - dock.width, dock.startDockX + dx))
                dock.dragY = Math.max(0, Math.min(window.height - dock.height, dock.startDockY + dy))
              }
              onReleased: {
                if (dock.dragging) {
                  var t = dock.target
                  root.dockTo(t.edge, t.along)
                  dock.dragging = false
                } else {
                  root.setCollapsed(!root.collapsed)
                }
              }
              onCanceled: {
                if (dock.dragging) {
                  var t = dock.target
                  root.dockTo(t.edge, t.along)
                }
                dock.dragging = false
              }
            }
          }

          Repeater {
            model: root.items

            Item {
              id: cell
              required property var modelData

              visible: !root.collapsed
              width: modelData.sep ? (root.horizontal ? 9 : root.buttonSize) : root.buttonSize
              height: modelData.sep ? (root.horizontal ? root.buttonSize : 9) : root.buttonSize

              Rectangle {
                visible: cell.modelData.sep === true
                anchors.centerIn: parent
                width: root.horizontal ? 1 : 22
                height: root.horizontal ? 22 : 1
                color: Qt.alpha(root.ink, 0.14)
              }

              NavButton {
                visible: cell.modelData.sep !== true
                anchors.fill: parent
                icon: cell.modelData.icon || ""
                danger: cell.modelData.danger === true
                selected: cell.modelData.apps === true && root.appsOpen
                onHeld: if (cell.modelData.screenshot === true) root.screenshot("region")
                onTapped: {
                  if (cell.modelData.apps === true) {
                    root.appsOpen = !root.appsOpen
                  } else if (cell.modelData.screenshot === true) {
                    root.screenshot("fullscreen")
                  } else {
                    root.appsOpen = false
                    Util.execDetached(cell.modelData.command)
                  }
                }
              }
            }
          }
        }
      }

      Item {
        id: drawer

        readonly property int pad: 12
        readonly property int rows: Math.max(1, Math.ceil(grid.count / root.appColumns))
        readonly property real dockCX: dock.snapX + dock.width / 2
        readonly property real dockCY: dock.snapY + dock.height / 2

        width: root.appColumns * root.appCellWidth + pad * 2
        // Whole rows only, so the last visible row is never cut in half.
        readonly property int roomY: root.horizontal ? parent.height - dock.height - root.edgeGap * 4 : parent.height - root.edgeGap * 4
        readonly property int fitRows: Math.max(1, Math.floor((roomY - pad * 2) / root.appCellHeight))
        height: Math.min(rows, fitRows) * root.appCellHeight + pad * 2

        // Opens beside the dock, away from its edge.
        x: root.edge === "right" ? dock.snapX - width - root.edgeGap
          : root.edge === "left" ? dock.snapX + dock.width + root.edgeGap
          : Math.max(root.edgeGap, Math.min(parent.width - width - root.edgeGap, dockCX - width / 2))
        y: root.edge === "bottom" ? dock.snapY - height - root.edgeGap
          : root.edge === "top" ? dock.snapY + dock.height + root.edgeGap
          : Math.max(root.edgeGap, Math.min(parent.height - height - root.edgeGap, dockCY - height / 2))

        visible: opacity > 0
        opacity: root.appsOpen ? 1 : 0
        scale: root.appsOpen ? 1 : 0.97
        transformOrigin: root.edge === "right" ? Item.Right
          : root.edge === "left" ? Item.Left
          : root.edge === "top" ? Item.Top
          : Item.Bottom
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

        RectangularShadow {
          anchors.fill: drawerBackground
          radius: drawerBackground.radius
          offset.y: 8
          blur: 30
          spread: 0
          color: Qt.alpha("black", 0.26)
        }

        Rectangle {
          id: drawerBackground
          anchors.fill: parent
          radius: root.dockRadius
          color: root.surface
          border.width: 1
          border.color: Qt.alpha(root.ink, 0.10)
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
            id: appCell
            required property var modelData

            width: root.appCellWidth
            height: root.appCellHeight

            Rectangle {
              anchors.fill: parent
              anchors.margins: 3
              radius: root.buttonRadius
              color: tap.pressed ? Qt.alpha(root.accent, 0.2) : "transparent"
              scale: tap.pressed ? 0.95 : 1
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
                  source: root.iconSource(appCell.modelData.icon)
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: String(appCell.modelData.name || appCell.modelData.id)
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
              onClicked: root.launch(appCell.modelData)
            }
          }
        }
      }
    }
  }
}
