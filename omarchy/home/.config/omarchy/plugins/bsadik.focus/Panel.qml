import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Bar button plus popup for the Focus plugin. Every bar on every monitor gets
// one of these; they are all thin views over the single Service.qml instance,
// which owns the state and keeps the clocks running.
//
//   omarchy-shell bsadik.focus.panel open | close | toggle | settings
//   omarchy-shell bsadik.focus.panel tab focus|timers|stopwatch|todos|downloads
Panel {
  id: root
  moduleName: "bsadik.focus"
  ipcTarget: "bsadik.focus.panel"
  // Off so this file can add `settings` to the panel's IPC target.
  manageIpc: false

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // ------------------------------------------------------------- service

  property var svc: null
  function resolveService() {
    if (svc) return
    var shell = root.bar ? root.bar.shell : null
    if (shell && typeof shell.serviceFor === "function") svc = shell.serviceFor("bsadik.focus")
  }
  Component.onCompleted: resolveService()
  onBarChanged: resolveService()
  Timer {
    interval: 500
    repeat: true
    running: root.svc === null
    onTriggered: root.resolveService()
  }

  readonly property bool ready: svc !== null && svc.loaded
  readonly property var pomo: ready ? svc.pomo : Model.normalizePomodoro({})
  readonly property var cfg: ready ? svc.settings : Model.normalizeSettings({})

  // ---------------------------------------------------------------- look

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color muted: Qt.darker(fg, 1.4)
  readonly property color faint: Util.alpha(fg, 0.45)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
  // On a short screen the panel tightens up; on a narrow one the tabs drop
  // their words.
  readonly property bool compact: panel.availableCardHeight > 0 && panel.availableCardHeight < Style.space(620)
  readonly property bool narrow: panel.contentWidth > 0 && panel.contentWidth < Style.space(360)
  readonly property int gap: compact ? Style.space(10) : Style.space(14)

  // ---------------------------------------------------------------- state

  property string page: "main"
  property string tab: "focus"
  property bool editing: false
  readonly property var tabs: [
    { value: "focus", label: "Focus", icon: Model.Icons.focus },
    { value: "timers", label: "Timers", icon: Model.Icons.timer },
    { value: "stopwatch", label: "Stopwatch", icon: Model.Icons.stopwatch },
    { value: "todos", label: "Todos", icon: Model.Icons.todo },
    { value: "downloads", label: "Downloads", icon: Model.Icons.download }
  ]

  function cycleTab(delta) {
    var i = 0
    for (var k = 0; k < tabs.length; k++) if (tabs[k].value === tab) i = k
    tab = tabs[(i + delta + tabs.length) % tabs.length].value
  }

  // A count beside a tab's name: what is waiting there.
  function tabBadge(value) {
    if (!ready) return ""
    if (value === "timers") return svc.timers.length > 0 ? String(svc.timers.length) : ""
    if (value === "todos") return svc.openTodoCount > 0 ? String(svc.openTodoCount) : ""
    if (value === "downloads") return svc.activeDownloads > 0 ? String(svc.activeDownloads) : ""
    return ""
  }
  // Whether something is running on a tab.
  function tabLive(value) {
    if (!ready) return false
    if (value === "focus") return pomo.active && pomo.running
    if (value === "timers") return svc.nextTimer !== null || svc.anyRinging
    if (value === "stopwatch") return svc.stopwatch.running
    if (value === "downloads") return svc.activeDownload !== ""
    return false
  }

  // Hundredths only need a fast tick while someone is looking at them.
  readonly property bool wantsFastTick: opened && page === "main" && tab === "stopwatch" && ready
  property bool holdingFastTick: false
  onWantsFastTickChanged: syncFastTick()
  Component.onDestruction: { if (holdingFastTick && svc) svc.fastTickRequests-- }
  function syncFastTick() {
    if (!svc || wantsFastTick === holdingFastTick) return
    svc.fastTickRequests += wantsFastTick ? 1 : -1
    holdingFastTick = wantsFastTick
  }

  onOpenedChanged: {
    if (!opened) { editing = false; page = "main" }
    else if (tab === "downloads") clipboardProbe.running = true
  }

  ShellIpc {
    target: "bsadik.focus.panel"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function settings(): void {
      root.open()
      Qt.callLater(function() { root.page = "settings" })
    }
    // Opens on a tab: focus, timers, stopwatch, todos or downloads.
    function tab(name: string): void {
      for (var i = 0; i < root.tabs.length; i++) {
        if (root.tabs[i].value !== name) continue
        root.page = "main"
        root.tab = name
        root.open()
      }
    }
  }

  // ------------------------------------------------------------ bar button

  readonly property string phaseName: !pomo.active ? "Ready"
    : pomo.phase === "short" ? "Short break" : pomo.phase === "long" ? "Long break"
    : pomo.pendingBreak ? "Postponed" : "Focus"

  readonly property string barIcon: {
    if (!ready) return Model.Icons.focus
    if (svc.breakActive) return Model.Icons.coffee
    if (svc.anyRinging) return Model.Icons.bell
    if (pomo.active && pomo.running) return Model.Icons.focus
    if (svc.nextTimer) return Model.Icons.timer
    if (svc.stopwatch.running) return Model.Icons.stopwatch
    if (pomo.active) return Model.Icons.pause
    return Model.Icons.focus
  }

  readonly property string barLabel: {
    if (!ready || root.setting("showLabel", true) === false) return ""
    if (pomo.active && pomo.running) return Model.clock(svc.pomoRemainingMs, true)
    if (svc.nextTimer) return Model.clock(svc.timerRemaining(svc.nextTimer), true)
    if (svc.stopwatch.running) return Model.clock(svc.stopwatchMs, false)
    return ""
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barIcon
    labelText: vertical ? "" : root.barLabel
    // BarIconButton widens itself for the label since Omarchy 4.6.
    slotSize: Style.bar.iconSlot
    active: root.ready && root.svc.anyRinging
    tooltipText: root.opened ? "" : (root.ready && root.pomo.active
      ? root.phaseName + " · " + Model.clock(root.svc.pomoRemainingMs, true) : "Focus")
    onPressed: function(b) {
      if (b === Qt.MiddleButton && root.ready) root.svc.pomodoroToggle()
      else root.toggle()
    }
  }

  // ----------------------------------------------------------------- panel

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(760))

    content: PanelKeyCatcher {
      id: keyCatcher
      implicitHeight: panelColumn.implicitHeight
      anchors.fill: parent
      blocked: root.editing

      onMoveRequested: function(dx, dy) { if (dx !== 0 && root.page === "main") root.cycleTab(dx) }
      onCloseRequested: {
        if (root.page !== "main") root.page = "main"
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onActivateRequested: root.primaryAction()
      onTextKey: function(t) {
        if (root.page !== "main") return
        if (t === " ") root.primaryAction()
        else if (t >= "1" && t <= String(root.tabs.length)) root.tab = root.tabs[Number(t) - 1].value
        else if (t === "s") root.page = "settings"
        else if (t === "n" && root.tab === "todos" && root.todoInput) root.todoInput.forceActiveFocus()
        else if (t === "n" && root.tab === "timers" && root.timerInput) root.timerInput.forceActiveFocus()
        else if (t === "n" && root.tab === "downloads" && root.linkInput) root.linkInput.forceActiveFocus()
        else if (t === "l" && root.tab === "stopwatch" && root.ready) root.svc.stopwatchLap()
        else if (t === "r" && root.tab === "stopwatch" && root.ready) root.svc.stopwatchReset()
      }

      ScrollView {
        id: scrollArea
        anchors.fill: parent
        clip: true
        leftPadding: 1
        rightPadding: 1
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.vertical.policy: panelColumn.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        Binding {
          target: scrollArea.contentItem
          property: "interactive"
          value: panelColumn.implicitHeight > scrollArea.height
        }

        Column {
          id: panelColumn
          width: scrollArea.availableWidth
          spacing: root.gap

          Header { width: parent.width }

          TabBar {
            visible: root.page === "main"
            width: parent.width
          }

          Loader {
            width: parent.width
            active: root.ready
            sourceComponent: root.page === "settings" ? settingsPage
              : root.tab === "focus" ? focusPage
              : root.tab === "timers" ? timersPage
              : root.tab === "stopwatch" ? stopwatchPage
              : root.tab === "todos" ? todosPage : downloadsPage
          }

          PText {
            visible: !root.ready
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Starting the Focus service…"
            color: root.muted
          }
        }
      }
    }
  }

  readonly property string heroCaption: {
    if (!ready) return ""
    if (page === "settings") return "Cycle: " + Model.minutesLabel(cfg.workMinutes) + " focus, "
      + Model.minutesLabel(cfg.shortBreakMinutes) + " break"
    if (tab === "focus") {
      if (!pomo.active) return Model.minutesLabel(cfg.workMinutes) + " focus, " + Model.minutesLabel(cfg.shortBreakMinutes) + " break"
      return phaseName + (pomo.running ? "" : " · paused") + " · " + Model.clock(svc.pomoRemainingMs, true) + " left"
    }
    if (tab === "timers") {
      var running = 0
      for (var i = 0; i < svc.timers.length; i++) if (svc.timers[i].running) running++
      if (svc.anyRinging) return "Time's up"
      return svc.timers.length === 0 ? "No timers" : running + " of " + svc.timers.length + " running"
    }
    if (tab === "stopwatch") return svc.stopwatch.running ? "Running" : (svc.stopwatchMs > 0 ? "Paused" : "Ready")
    if (tab === "downloads") {
      if (svc.activeDownload !== "") return "Downloading · " + Math.round(svc.dlPercent) + "%"
        + (svc.activeDownloads > 1 ? " · " + (svc.activeDownloads - 1) + " waiting" : "")
      return "YouTube, Instagram, TikTok, Spotify and more"
    }
    var open = svc.openTodoCount
    return open === 0 ? (svc.todos.length ? "All done" : "Nothing to do") : (open === 1 ? "1 thing to do" : open + " things to do")
  }

  function primaryAction() {
    if (!ready || page !== "main") return
    if (tab === "focus") svc.pomodoroToggle()
    else if (tab === "stopwatch") svc.stopwatchToggle()
  }

  // ================================================================ header

  component Header: Item {
    implicitHeight: Math.max(lead.implicitHeight, labels.implicitHeight, gearButton.implicitHeight)

    Item {
      id: lead
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      implicitWidth: root.page === "main" ? leadIcon.implicitWidth : backButton.implicitWidth
      implicitHeight: Math.max(leadIcon.implicitHeight, backButton.implicitHeight)

      PText {
        id: leadIcon
        visible: root.page === "main"
        anchors.verticalCenter: parent.verticalCenter
        text: root.barIcon
        color: root.ready && (root.svc.breakActive || root.svc.anyRinging || (root.pomo.active && root.pomo.running))
          ? root.accent : root.fg
        font.pixelSize: Style.font.display
        elide: Text.ElideNone
      }
      IconButton {
        id: backButton
        visible: root.page !== "main"
        anchors.verticalCenter: parent.verticalCenter
        icon: Model.Icons.back
        bordered: true
        tooltipText: "Back"
        onClicked: root.page = "main"
      }
    }

    Column {
      id: labels
      anchors.left: lead.right
      anchors.leftMargin: Style.space(12)
      anchors.right: gearButton.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      PText {
        width: parent.width
        text: root.page === "main" ? "Focus" : "Focus settings"
        font.pixelSize: Style.font.title
        font.bold: true
      }
      PText {
        width: parent.width
        text: root.heroCaption
        color: root.muted
        font.pixelSize: Style.font.caption
      }
    }

    IconButton {
      id: gearButton
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      visible: root.page === "main"
      icon: Model.Icons.settings
      tooltipText: "Settings (s)"
      onClicked: root.page = "settings"
    }
  }

  // One rounded strip with the current tab filled in; a dot marks a tab with
  // something running, a number what is waiting there.
  component TabBar: Rectangle {
    id: tabBar
    readonly property real inset: Style.space(3)
    implicitHeight: tabRow.height + inset * 2
    radius: Style.cornerRadius
    color: Util.alpha(root.fg, 0.04)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.1)

    Row {
      id: tabRow
      x: tabBar.inset
      y: tabBar.inset
      width: tabBar.width - tabBar.inset * 2
      // The current tab takes two shares and shows its name; the rest are
      // icons, so five tabs fit at any width.
      readonly property real share: width / (root.tabs.length + 1)

      Repeater {
        model: root.tabs

        Item {
          id: tabCell
          required property var modelData
          required property int index
          readonly property bool current: root.tab === modelData.value
          readonly property string badge: root.tabBadge(modelData.value)
          width: current ? tabRow.share * 2 : tabRow.share
          height: Style.space(root.compact ? 30 : 34)
          Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

          Rectangle {
            anchors.fill: parent
            radius: Math.max(0, Style.cornerRadius - tabBar.inset / 2)
            color: tabCell.current ? Util.alpha(root.accent, 0.16)
              : (tabMouse.containsMouse ? Util.alpha(root.fg, 0.06) : "transparent")
            border.width: tabCell.current ? 1 : 0
            border.color: Util.alpha(root.accent, 0.5)
            Behavior on color { ColorAnimation { duration: Style.duration(120) } }
          }

          Row {
            anchors.centerIn: parent
            spacing: Style.space(6)

            PText {
              anchors.verticalCenter: parent.verticalCenter
              text: tabCell.modelData.icon
              color: tabCell.current ? root.accent : root.muted
              font.pixelSize: Style.font.body
              elide: Text.ElideNone
            }
            PText {
              visible: tabCell.current
              anchors.verticalCenter: parent.verticalCenter
              text: tabCell.modelData.label
              color: tabCell.current ? root.fg : root.muted
              font.pixelSize: Style.font.caption
              font.bold: tabCell.current
              elide: Text.ElideNone
            }
            Rectangle {
              visible: tabCell.badge !== ""
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(height, badgeText.implicitWidth + Style.space(8))
              height: badgeText.implicitHeight + Style.space(2)
              radius: height / 2
              color: Util.alpha(tabCell.current ? root.accent : root.fg, 0.16)
              PText {
                id: badgeText
                anchors.centerIn: parent
                text: tabCell.badge
                font.pixelSize: Math.round(Style.font.caption * 0.9)
                font.bold: true
                elide: Text.ElideNone
              }
            }
          }

          // Something is running here.
          Rectangle {
            visible: root.tabLive(tabCell.modelData.value) && !tabCell.current
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: Style.space(5)
            width: Style.space(6)
            height: width
            radius: width / 2
            color: root.accent
          }

          MouseArea {
            id: tabMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.tab = tabCell.modelData.value
          }

          PanelToolTip {
            visible: tabMouse.containsMouse && !tabCell.current
            text: tabCell.modelData.label + "  " + (tabCell.index + 1)
          }
        }
      }
    }
  }

  // ================================================================ Focus

  Component {
    id: focusPage

    Column {
      spacing: root.gap

      HeroCard {
        width: parent.width
        live: root.pomo.active

        Column {
          width: parent.width
          spacing: Style.space(root.compact ? 8 : 12)

          Item {
            id: dial
            width: parent.width
            readonly property real size: Math.min(width, Style.space(root.compact ? 150 : 190))
            height: size

            ProgressRing {
              id: dialRing
              width: dial.size
              height: width
              anchors.horizontalCenter: parent.horizontalCenter
              progress: root.svc.pomoProgress
              thickness: Math.max(4, Math.round(dial.size * 0.035))
              trackColor: Util.alpha(root.fg, 0.08)
              barColor: root.pomo.phase === "work" ? root.accent : root.fg
            }

            Column {
              anchors.centerIn: dialRing
              spacing: Style.space(2)

              PText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.phaseName.toUpperCase()
                color: root.pomo.active ? root.accent : root.muted
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.6
                elide: Text.ElideNone
              }
              PText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Model.clock(root.svc.pomoRemainingMs, true)
                font.pixelSize: Math.round(dial.size * 0.23)
                font.bold: true
                elide: Text.ElideNone
                opacity: root.pomo.active && !root.pomo.running ? 0.5 : 1
                Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
              }
              PText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.pomo.active && root.pomo.phase !== "work"
                  ? "of " + Model.minutesLabel(Math.round(root.pomo.phaseMs / 60000))
                  : "Session " + Math.min(root.cfg.sessionsBeforeLong, root.pomo.session % root.cfg.sessionsBeforeLong + 1)
                    + " of " + root.cfg.sessionsBeforeLong
                color: root.muted
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideNone
              }
            }
          }

          SessionDots {
            anchors.horizontalCenter: parent.horizontalCenter
            count: root.cfg.sessionsBeforeLong
            filled: root.pomo.phase === "long" ? root.cfg.sessionsBeforeLong : root.pomo.session % root.cfg.sessionsBeforeLong
            color: root.accent
            dotSize: Style.space(7)
          }

          Row {
            id: focusControls
            width: parent.width
            spacing: Style.spacing.sm
            readonly property real side: (width - spacing * 3) / 5

            PillButton {
              width: focusControls.side * 2
              primary: true
              iconText: root.pomo.active && root.pomo.running ? Model.Icons.pause : Model.Icons.play
              text: !root.pomo.active ? "Start" : (root.pomo.running ? "Pause" : "Resume")
              // A break can't be paused; the service would ignore it.
              enabled: !root.svc.breakActive
              onClicked: root.svc.pomodoroToggle()
            }
            PillButton {
              width: focusControls.side
              iconText: Model.Icons.coffee
              tooltipText: "Take a break now"
              enabled: !root.svc.breakActive
              onClicked: root.svc.breakNow()
            }
            PillButton {
              width: focusControls.side
              iconText: Model.Icons.skip
              tooltipText: "Skip to the end of this session"
              enabled: root.pomo.active && (root.pomo.phase === "work" || root.cfg.allowSkip)
              onClicked: root.svc.pomodoroSkip()
            }
            PillButton {
              width: focusControls.side
              iconText: Model.Icons.stop
              tooltipText: "Stop and reset the cycle"
              enabled: root.pomo.active
              onClicked: root.svc.pomodoroStop()
            }
          }
        }
      }

      Grid {
        id: stats
        width: parent.width
        columns: 3
        spacing: Style.spacing.sm
        readonly property real cell: (width - spacing * (columns - 1)) / columns
        readonly property int toLong: root.cfg.sessionsBeforeLong - (root.pomo.session % root.cfg.sessionsBeforeLong)

        Stat {
          width: stats.cell
          value: String(root.pomo.completedToday)
          label: root.pomo.completedToday === 1 ? "session today" : "sessions today"
        }
        Stat {
          width: stats.cell
          value: Model.minutesLabel(root.pomo.completedToday * root.cfg.workMinutes)
          label: "focused today"
        }
        Stat {
          width: stats.cell
          value: root.pomo.phase === "long" ? "Now" : String(stats.toLong)
          label: root.pomo.phase === "long" ? "long break" : "to long break"
        }
      }

      // The cycle at a glance; click to change it.
      ClickSurface {
        width: parent.width
        implicitHeight: cycleRow.implicitHeight + Style.space(16)
        bordered: true
        onClicked: root.page = "settings"

        Row {
          id: cycleRow
          anchors.left: parent.left
          anchors.leftMargin: Style.space(12)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(16)

          CyclePart { icon: Model.Icons.focus; label: Model.minutesLabel(root.cfg.workMinutes) }
          CyclePart { icon: Model.Icons.coffee; label: Model.minutesLabel(root.cfg.shortBreakMinutes) }
          CyclePart { icon: Model.Icons.sofa; label: Model.minutesLabel(root.cfg.longBreakMinutes) }
        }
        PText {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(12)
          anchors.verticalCenter: parent.verticalCenter
          text: Model.Icons.chevronRight
          color: root.muted
          elide: Text.ElideNone
        }
      }
    }
  }

  // ---------------------------------------------------------------- Timers

  property Item timerInput: null

  Component {
    id: timersPage

    Column {
      spacing: root.gap

      Section {
        title: "Quick start"

        Grid {
          id: presetGrid
          width: parent.width
          columns: root.narrow ? 3 : 6
          spacing: Style.spacing.xs
          readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

          Repeater {
            model: [1, 3, 5, 10, 25, 45]

            PillButton {
              required property var modelData
              width: presetGrid.cellWidth
              text: modelData + "m"
              enabled: root.svc.timers.length < Model.MAX_TIMERS
              onClicked: root.svc.addTimer(modelData, "")
            }
          }
        }

        Row {
          id: customRow
          width: parent.width
          spacing: Style.spacing.sm

          FocusField {
            id: timerLabel
            width: customRow.width - minutesField.width - addTimerButton.width - customRow.spacing * 2
            placeholderText: "Label (optional)"
            maximumLength: Model.MAX_LABEL_LENGTH
            Component.onCompleted: root.timerInput = timerLabel
            Component.onDestruction: if (root.timerInput === timerLabel) root.timerInput = null
            onAccepted: minutesField.forceActiveFocus()
          }
          FocusField {
            id: minutesField
            width: Style.space(64)
            placeholderText: "min"
            horizontalAlignment: Text.AlignHCenter
            validator: IntValidator { bottom: 1; top: 1440 }
            onAccepted: addTimerButton.clicked()
          }
          PillButton {
            id: addTimerButton
            width: Style.space(root.narrow ? 44 : 70)
            primary: true
            iconText: Model.Icons.plus
            text: root.narrow ? "" : "Add"
            tooltipText: "Add a timer"
            enabled: root.svc.timers.length < Model.MAX_TIMERS
            onClicked: {
              var minutes = parseInt(minutesField.text, 10)
              if (!(minutes > 0)) { minutesField.forceActiveFocus(); return }
              root.svc.addTimer(minutes, timerLabel.text)
              timerLabel.text = ""
              minutesField.text = ""
              minutesField.focus = false
              timerLabel.focus = false
            }
          }
        }
      }

      Section {
        title: "Timers"
        detail: root.svc.timers.length > 0 ? String(root.svc.timers.length) : ""

        Group {
          width: parent.width

          EmptyState {
            visible: root.svc.timers.length === 0
            icon: Model.Icons.timer
            text: "No timers yet. Pick a length above, or press n to name one."
          }

          Repeater {
            model: root.svc.timers

            GroupRow {
              id: timerRow
              required property var modelData
              readonly property double remaining: root.svc.timerRemaining(modelData)
              readonly property bool ringing: modelData.ringing
              highlighted: ringing
              implicitHeight: Math.max(Style.space(root.compact ? 46 : 56), timerInfo.implicitHeight + Style.space(14))

              ProgressRing {
                id: timerRing
                width: Style.space(root.compact ? 32 : 38)
                height: width
                anchors.left: parent.left
                anchors.leftMargin: Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                progress: timerRow.ringing ? 1 : 1 - timerRow.remaining / timerRow.modelData.durationMs
                thickness: Style.space(3)
                trackColor: Util.alpha(root.fg, 0.1)
                barColor: timerRow.ringing || timerRow.modelData.running ? root.accent : root.muted

                PText {
                  anchors.centerIn: parent
                  text: timerRow.ringing ? Model.Icons.bell : (timerRow.modelData.running ? Model.Icons.play : Model.Icons.pause)
                  color: timerRow.ringing ? root.accent : root.muted
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideNone
                }
              }

              Column {
                id: timerInfo
                anchors.left: timerRing.right
                anchors.leftMargin: Style.space(12)
                anchors.right: timerButtons.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(1)

                PText {
                  width: parent.width
                  text: timerRow.ringing ? "Time's up" : Model.clock(timerRow.remaining, true)
                  font.pixelSize: Style.font.heading
                  font.bold: true
                  color: timerRow.ringing ? root.accent : root.fg
                  opacity: timerRow.ringing || timerRow.modelData.running ? 1 : 0.6
                }
                PText {
                  width: parent.width
                  text: (timerRow.modelData.label || "Timer") + " · " + Model.minutesLabel(Math.round(timerRow.modelData.durationMs / 60000))
                  color: root.muted
                  font.pixelSize: Style.font.caption
                }
              }

              Row {
                id: timerButtons
                anchors.right: parent.right
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.spacing.xs

                IconButton {
                  icon: timerRow.ringing ? Model.Icons.restart
                    : (timerRow.modelData.running ? Model.Icons.pause : Model.Icons.play)
                  tooltipText: timerRow.ringing ? "Run again" : (timerRow.modelData.running ? "Pause" : "Resume")
                  onClicked: root.svc.toggleTimer(timerRow.modelData.id)
                }
                IconButton {
                  visible: !timerRow.ringing
                  icon: Model.Icons.restart
                  tooltipText: "Reset"
                  onClicked: root.svc.resetTimer(timerRow.modelData.id)
                }
                IconButton {
                  icon: Model.Icons.close
                  tooltipText: timerRow.ringing ? "Dismiss" : "Remove"
                  onClicked: root.svc.removeTimer(timerRow.modelData.id)
                }
              }
            }
          }
        }
      }
    }
  }

  // ------------------------------------------------------------- Stopwatch

  Component {
    id: stopwatchPage

    Column {
      spacing: root.gap

      HeroCard {
        width: parent.width
        live: root.svc.stopwatch.running

        Column {
          width: parent.width
          spacing: Style.space(root.compact ? 10 : 16)

          Column {
            width: parent.width
            spacing: Style.space(4)
            topPadding: Style.space(root.compact ? 2 : 8)

            PText {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: root.svc.stopwatch.running ? "RUNNING" : (root.svc.stopwatchMs > 0 ? "PAUSED" : "STOPWATCH")
              color: root.svc.stopwatch.running ? root.accent : root.muted
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.6
            }
            PText {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: Model.precise(root.svc.stopwatchMs)
              font.pixelSize: Math.round(Style.font.display * (root.compact ? 1.5 : 1.9))
              font.bold: true
              elide: Text.ElideNone
              opacity: root.svc.stopwatch.running || root.svc.stopwatchMs === 0 ? 1 : 0.55
            }
            PText {
              id: lapNow
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              readonly property var laps: root.svc.stopwatch.laps
              text: laps.length > 0
                ? "Lap " + (laps.length + 1) + "  ·  " + Model.precise(root.svc.stopwatchMs - laps[laps.length - 1])
                : (root.svc.stopwatch.running ? "Press l for a lap" : "Space to start")
              color: root.muted
              font.pixelSize: Style.font.bodySmall
            }
          }

          Row {
            id: swControls
            width: parent.width
            spacing: Style.spacing.sm
            readonly property real cell: (width - spacing * 2) / 4

            PillButton {
              width: swControls.cell * 2
              primary: true
              iconText: root.svc.stopwatch.running ? Model.Icons.pause : Model.Icons.play
              text: root.svc.stopwatch.running ? "Pause" : (root.svc.stopwatchMs > 0 ? "Resume" : "Start")
              onClicked: root.svc.stopwatchToggle()
            }
            PillButton {
              width: swControls.cell
              iconText: Model.Icons.lap
              text: root.narrow ? "" : "Lap"
              tooltipText: "Lap (l)"
              enabled: root.svc.stopwatch.running && root.svc.stopwatch.laps.length < Model.MAX_LAPS
              onClicked: root.svc.stopwatchLap()
            }
            PillButton {
              width: swControls.cell
              iconText: Model.Icons.restart
              text: root.narrow ? "" : "Reset"
              tooltipText: "Reset (r)"
              enabled: root.svc.stopwatchMs > 0
              onClicked: root.svc.stopwatchReset()
            }
          }
        }
      }

      Section {
        visible: root.svc.stopwatch.laps.length > 0
        title: "Laps"
        detail: String(root.svc.stopwatch.laps.length)

        Group {
          id: lapList
          width: parent.width

          // Newest first, each with its own split and the running total.
          readonly property var rows: {
            var laps = root.svc.stopwatch.laps
            var out = []
            var fastest = -1, slowest = -1
            for (var i = 0; i < laps.length; i++) {
              var split = laps[i] - (i > 0 ? laps[i - 1] : 0)
              out.push({ n: i + 1, split: split, total: laps[i] })
              if (fastest < 0 || split < out[fastest].split) fastest = i
              if (slowest < 0 || split > out[slowest].split) slowest = i
            }
            if (laps.length >= 3) { out[fastest].best = true; out[slowest].worst = true }
            return out.reverse()
          }

          Repeater {
            model: lapList.rows

            GroupRow {
              id: lapRow
              required property var modelData
              implicitHeight: Style.space(root.compact ? 30 : 36)

              PText {
                id: lapName
                anchors.left: parent.left
                anchors.leftMargin: Style.space(12)
                anchors.verticalCenter: parent.verticalCenter
                text: "Lap " + lapRow.modelData.n
                color: root.muted
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideNone
              }
              Rectangle {
                id: lapChip
                visible: lapRow.modelData.best === true || lapRow.modelData.worst === true
                readonly property color tone: lapRow.modelData.best ? root.accent : root.urgent
                anchors.left: lapName.right
                anchors.leftMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                width: chipText.implicitWidth + Style.space(10)
                height: chipText.implicitHeight + Style.space(2)
                radius: height / 2
                color: Util.alpha(tone, 0.15)
                PText {
                  id: chipText
                  anchors.centerIn: parent
                  text: lapRow.modelData.best ? "FASTEST" : "SLOWEST"
                  color: lapChip.tone
                  font.pixelSize: Math.round(Style.font.caption * 0.85)
                  font.bold: true
                  elide: Text.ElideNone
                }
              }
              PText {
                anchors.right: lapTotal.left
                anchors.rightMargin: Style.space(16)
                anchors.verticalCenter: parent.verticalCenter
                text: "+" + Model.precise(lapRow.modelData.split)
                color: lapRow.modelData.best ? root.accent : (lapRow.modelData.worst ? root.urgent : root.fg)
                font.bold: true
                elide: Text.ElideNone
              }
              PText {
                id: lapTotal
                anchors.right: parent.right
                anchors.rightMargin: Style.space(12)
                anchors.verticalCenter: parent.verticalCenter
                text: Model.precise(lapRow.modelData.total)
                color: root.muted
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideNone
              }
            }
          }
        }
      }
    }
  }

  // ----------------------------------------------------------------- Todos

  property Item todoInput: null

  Component {
    id: todosPage

    Column {
      id: todosColumn
      spacing: root.gap
      readonly property int doneCount: root.svc.todos.length - root.svc.openTodoCount

      Row {
        id: todoAddRow
        width: parent.width
        spacing: Style.spacing.sm

        FocusField {
          id: todoField
          width: todoAddRow.width - todoAdd.width - todoAddRow.spacing
          placeholderText: "What needs doing?"
          maximumLength: Model.MAX_TODO_LENGTH
          Component.onCompleted: root.todoInput = todoField
          Component.onDestruction: if (root.todoInput === todoField) root.todoInput = null
          onAccepted: {
            if (root.svc.addTodo(text)) text = ""
          }
        }
        PillButton {
          id: todoAdd
          width: Style.space(44)
          primary: true
          iconText: Model.Icons.plus
          tooltipText: "Add todo"
          onClicked: if (root.svc.addTodo(todoField.text)) todoField.text = ""
        }
      }

      // How far through the list: a count and a thin bar.
      Column {
        visible: root.svc.todos.length > 0
        width: parent.width
        spacing: Style.space(6)

        Item {
          width: parent.width
          implicitHeight: Math.max(doneLabel.implicitHeight, clearDone.implicitHeight)

          PText {
            id: doneLabel
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: todosColumn.doneCount + " of " + root.svc.todos.length + " done"
            color: root.muted
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideNone
          }
          Button {
            id: clearDone
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: todosColumn.doneCount > 0
            text: "Clear done"
            iconText: Model.Icons.trash
            foreground: root.fg
            fontFamily: root.fontFamily
            fontSize: Style.font.caption
            iconSize: Style.font.caption
            horizontalPadding: Style.space(6)
            verticalPadding: Style.space(2)
            onClicked: root.svc.clearDoneTodos()
          }
        }
        Rectangle {
          width: parent.width
          height: Style.space(4)
          radius: height / 2
          color: Util.alpha(root.fg, 0.1)
          Rectangle {
            width: parent.width * (root.svc.todos.length > 0 ? todosColumn.doneCount / root.svc.todos.length : 0)
            height: parent.height
            radius: parent.radius
            color: root.accent
            Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
          }
        }
      }

      Group {
        id: todoList
        width: parent.width

        // Open items first, finished ones sink to the bottom.
        readonly property var ordered: root.svc.todos.filter(function(t) { return !t.done })
          .concat(root.svc.todos.filter(function(t) { return t.done }))

        EmptyState {
          visible: root.svc.todos.length === 0
          icon: Model.Icons.todo
          text: "Nothing on your list. Press n to add something."
        }

        Repeater {
          model: todoList.ordered

          GroupRow {
            id: todoRow
            required property var modelData
            implicitHeight: Math.max(Style.space(root.compact ? 36 : 42), todoText.implicitHeight + Style.space(16))

            HoverHandler { id: todoHover }

            ClickSurface {
              id: todoCheck
              width: Style.space(40)
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              onClicked: root.svc.toggleTodo(todoRow.modelData.id)

              PText {
                anchors.centerIn: parent
                text: todoRow.modelData.done ? Model.Icons.checked : Model.Icons.unchecked
                color: todoRow.modelData.done ? root.accent : root.muted
                font.pixelSize: Style.font.heading
                elide: Text.ElideNone
              }
            }

            PText {
              id: todoText
              anchors.left: todoCheck.right
              anchors.right: todoDelete.left
              anchors.rightMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              text: todoRow.modelData.text
              wrapMode: Text.Wrap
              elide: Text.ElideNone
              color: todoRow.modelData.done ? root.faint : root.fg
              font.strikeout: todoRow.modelData.done

              TapHandler { onTapped: root.svc.toggleTodo(todoRow.modelData.id) }
            }

            IconButton {
              id: todoDelete
              anchors.right: parent.right
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              icon: Model.Icons.trash
              tooltipText: "Delete"
              opacity: todoHover.hovered ? 1 : 0
              Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }
              onClicked: root.svc.removeTodo(todoRow.modelData.id)
            }
          }
        }
      }
    }
  }

  // ------------------------------------------------------------- Downloads

  property Item linkInput: null
  property string downloadMode: "video"
  // A link waiting on the clipboard fills the field when the tab opens.
  onTabChanged: if (tab === "downloads" && opened) clipboardProbe.running = true
  Process {
    id: clipboardProbe
    command: ["wl-paste", "--no-newline", "--type", "text"]
    stdout: StdioCollector {
      onStreamFinished: {
        var url = text.trim()
        if (root.linkInput && root.linkInput.text === "" && Model.isMediaUrl(url)) {
          // Not one already in the list.
          var known = root.ready && root.svc.downloads.some(function(d) { return d.url === url })
          if (!known) {
            root.linkInput.text = url
            root.linkInput.selectAll()
          }
        }
      }
    }
  }
  property bool pasteRequested: false
  Process {
    id: pasteProc
    command: ["wl-paste", "--no-newline", "--type", "text"]
    stdout: StdioCollector {
      onStreamFinished: {
        var value = text.trim()
        if (root.linkInput && value.length <= Model.MAX_URL_LENGTH) root.linkInput.text = value
      }
    }
  }

  function startDownload() {
    if (!ready || !linkInput) return
    if (svc.addDownload(linkInput.text, downloadMode)) {
      linkInput.text = ""
      linkInput.focus = false
    } else {
      linkInput.forceActiveFocus()
    }
  }

  Component {
    id: downloadsPage

    Column {
      spacing: root.gap

      HeroCard {
        width: parent.width
        live: root.svc.activeDownload !== ""

        Column {
          width: parent.width
          spacing: Style.space(10)

          Row {
            id: linkRow
            width: parent.width
            spacing: Style.spacing.sm

            FocusField {
              id: linkField
              width: linkRow.width - pasteButton.width - linkRow.spacing
              placeholderText: "Paste a link"
              maximumLength: Model.MAX_URL_LENGTH
              Component.onCompleted: root.linkInput = linkField
              Component.onDestruction: if (root.linkInput === linkField) root.linkInput = null
              onAccepted: root.startDownload()
            }
            PillButton {
              id: pasteButton
              width: Style.space(44)
              iconText: Model.Icons.paste
              tooltipText: "Paste"
              onClicked: pasteProc.running = true
            }
          }

          // What the link is, and what will come of it.
          Row {
            id: linkInfo
            width: parent.width
            spacing: Style.space(8)
            readonly property string url: root.linkInput ? root.linkInput.text.trim() : ""
            readonly property bool valid: Model.isMediaUrl(url)
            readonly property var site: Model.mediaSite(url)
            readonly property bool spotify: site.key === "spotify"

            PText {
              anchors.verticalCenter: parent.verticalCenter
              text: linkInfo.url === "" ? Model.Icons.link : (linkInfo.valid ? linkInfo.site.icon : Model.Icons.error)
              color: linkInfo.valid ? root.accent : root.muted
              elide: Text.ElideNone
            }
            PText {
              width: linkInfo.width - Style.space(30)
              anchors.verticalCenter: parent.verticalCenter
              text: linkInfo.url === "" ? "YouTube, Instagram, TikTok, Spotify and more"
                : !linkInfo.valid ? "That doesn't look like a link"
                : linkInfo.spotify ? "Spotify · audio only, as MP3 with its cover"
                : linkInfo.site.label + " · " + (root.downloadMode === "audio" ? "audio as MP3"
                  : "video as MP4, " + (root.cfg.videoHeight === 0 ? "best quality" : "up to " + root.cfg.videoHeight + "p"))
              color: root.muted
              font.pixelSize: Style.font.caption
            }
          }

          Row {
            id: modeRow
            width: parent.width
            spacing: Style.spacing.sm
            readonly property real cell: (width - spacing * 2) / 4
            readonly property bool audioOnly: Model.mediaSite(root.linkInput ? root.linkInput.text.trim() : "").key === "spotify"

            PillButton {
              width: modeRow.cell
              iconText: Model.Icons.video
              text: root.narrow ? "" : "Video"
              tooltipText: "Video"
              active: root.downloadMode === "video" && !modeRow.audioOnly
              enabled: !modeRow.audioOnly
              onClicked: root.downloadMode = "video"
            }
            PillButton {
              width: modeRow.cell
              iconText: Model.Icons.musicNote
              text: root.narrow ? "" : "Audio"
              tooltipText: "Audio"
              active: root.downloadMode === "audio" || modeRow.audioOnly
              onClicked: root.downloadMode = "audio"
            }
            PillButton {
              width: modeRow.cell * 2
              primary: true
              iconText: Model.Icons.download
              text: "Download"
              enabled: root.linkInput !== null && Model.isMediaUrl(root.linkInput.text)
              onClicked: root.startDownload()
            }
          }
        }
      }

      Section {
        title: "Downloads"
        detail: root.svc.downloads.length > 0 ? String(root.svc.downloads.length) : ""

        Group {
          width: parent.width

          EmptyState {
            visible: root.svc.downloads.length === 0
            icon: Model.Icons.download
            text: "Copy a link, open this tab and press Enter. The link on your clipboard fills in by itself."
          }

          Repeater {
            model: root.svc.downloads

            GroupRow {
              id: dlRow
              required property var modelData
              readonly property bool running: modelData.state === "running"
              readonly property bool failed: modelData.state === "failed"
              readonly property var site: Model.mediaSite(modelData.url)
              implicitHeight: dlInfo.implicitHeight + Style.space(root.compact ? 14 : 18)

              // Site, in a round badge.
              Rectangle {
                id: dlBadge
                anchors.left: parent.left
                anchors.leftMargin: Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(root.compact ? 30 : 34)
                height: width
                radius: width / 2
                color: Util.alpha(dlRow.failed ? root.urgent : root.accent, dlRow.modelData.state === "done" || dlRow.running ? 0.16 : 0.08)
                PText {
                  anchors.centerIn: parent
                  text: dlRow.failed ? Model.Icons.error : dlRow.site.icon
                  color: dlRow.failed ? root.urgent : (dlRow.modelData.state === "cancelled" ? root.muted : root.accent)
                  font.pixelSize: Style.font.body
                  elide: Text.ElideNone
                }
              }

              Column {
                id: dlInfo
                anchors.left: dlBadge.right
                anchors.leftMargin: Style.space(10)
                anchors.right: dlButtons.left
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(3)

                PText {
                  width: parent.width
                  text: dlRow.modelData.title || dlRow.modelData.url.replace(/^https?:\/\/(www\.)?/, "")
                  font.bold: dlRow.modelData.title !== ""
                  font.pixelSize: Style.font.bodySmall
                }

                // Progress while it runs.
                Rectangle {
                  visible: dlRow.running
                  width: parent.width
                  height: Style.space(4)
                  radius: height / 2
                  color: Util.alpha(root.fg, 0.1)
                  Rectangle {
                    width: parent.width * root.svc.dlPercent / 100
                    height: parent.height
                    radius: parent.radius
                    color: root.accent
                    Behavior on width { NumberAnimation { duration: Style.duration(200) } }
                  }
                }

                PText {
                  width: parent.width
                  wrapMode: dlRow.failed ? Text.WordWrap : Text.NoWrap
                  maximumLineCount: 2
                  text: {
                    var d = dlRow.modelData
                    var kind = d.mode === "audio" ? "MP3" : "MP4"
                    if (d.state === "running") {
                      if (root.svc.dlPercent <= 0) return "Starting · " + dlRow.site.label
                      var parts = [Math.round(root.svc.dlPercent) + "%"]
                      if (root.svc.dlSpeed) parts.push(root.svc.dlSpeed)
                      if (root.svc.dlEta) parts.push(root.svc.dlEta + " left")
                      return parts.join(" · ")
                    }
                    if (d.state === "queued") return "Waiting · " + kind + " · " + dlRow.site.label
                    if (d.state === "done") return "Saved · " + kind + " · " + dlRow.site.label
                    if (d.state === "cancelled") return "Cancelled"
                    return d.error || "Failed"
                  }
                  color: dlRow.failed ? root.urgent : root.muted
                  font.pixelSize: Style.font.caption
                }
              }

              Row {
                id: dlButtons
                anchors.right: parent.right
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.spacing.xs

                IconButton {
                  visible: dlRow.modelData.state === "done"
                  icon: Model.Icons.open
                  tooltipText: "Open"
                  onClicked: root.svc.openDownload(dlRow.modelData.id)
                }
                IconButton {
                  visible: dlRow.modelData.state === "done"
                  icon: Model.Icons.folder
                  tooltipText: "Show in folder"
                  onClicked: root.svc.showDownloadFolder(dlRow.modelData.id)
                }
                IconButton {
                  visible: dlRow.failed || dlRow.modelData.state === "cancelled"
                  icon: Model.Icons.retry
                  tooltipText: "Try again"
                  onClicked: root.svc.retryDownload(dlRow.modelData.id)
                }
                IconButton {
                  icon: Model.Icons.close
                  tooltipText: dlRow.running || dlRow.modelData.state === "queued" ? "Cancel" : "Remove from list"
                  onClicked: {
                    if (dlRow.running || dlRow.modelData.state === "queued") root.svc.cancelDownload(dlRow.modelData.id)
                    else root.svc.removeDownload(dlRow.modelData.id)
                  }
                }
              }
            }
          }
        }
      }

      // Where they go, and tidying up.
      Item {
        width: parent.width
        implicitHeight: Math.max(folderLink.implicitHeight, clearFinished.implicitHeight)

        Button {
          id: folderLink
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: root.svc.downloadDir.replace(Quickshell.env("HOME"), "~")
          iconText: Model.Icons.folder
          foreground: root.muted
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          iconSize: Style.font.caption
          horizontalPadding: Style.space(4)
          verticalPadding: Style.space(2)
          tooltipText: "Open the folder"
          onClicked: Quickshell.execDetached(["xdg-open", root.svc.downloadDir])
        }
        Button {
          id: clearFinished
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          visible: root.svc.downloads.length > root.svc.activeDownloads
          text: "Clear finished"
          iconText: Model.Icons.trash
          foreground: root.fg
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          iconSize: Style.font.caption
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(2)
          onClicked: root.svc.clearFinishedDownloads()
        }
      }
    }
  }

  // -------------------------------------------------------------- Settings

  Component {
    id: settingsPage

    Column {
      spacing: Style.space(root.compact ? 12 : 18)

      Section {
        title: "Cycle"

        Group {
          width: parent.width
          StepperRow { title: "Focus"; key: "workMinutes"; detail: "minutes per session" }
          StepperRow { title: "Short break"; key: "shortBreakMinutes"; detail: "minutes" }
          StepperRow { title: "Long break"; key: "longBreakMinutes"; detail: "minutes" }
          StepperRow {
            title: "Long break every"
            key: "sessionsBeforeLong"
            detail: (root.cfg.sessionsBeforeLong === 1 ? "session" : "sessions") + " · "
              + Model.minutesLabel(root.cfg.sessionsBeforeLong * root.cfg.workMinutes) + " of focus"
          }
        }
      }

      Section {
        title: "Breaks"

        Group {
          width: parent.width
          SwitchRow { title: "Allow skipping"; key: "allowSkip" }
          SwitchRow { title: "Allow postponing"; key: "allowPostpone" }
          StepperRow {
            visible: root.cfg.allowPostpone
            title: "Postpone by"
            key: "postponeMinutes"
            detail: "minutes"
          }
          SwitchRow { title: "Start the next session by itself"; key: "autoStartWork" }
          SwitchRow { title: "Heads-up 30 s before a break"; key: "warnBeforeBreak" }
          SwitchRow { title: "Sounds"; key: "sounds" }
        }
      }

      Section {
        title: "Downloads"

        Group {
          width: parent.width

          GroupRow {
            id: qualityRow
            implicitHeight: Math.max(qualityLabel.implicitHeight, qualityChoices.implicitHeight) + Style.space(root.compact ? 12 : 16)
            PText {
              id: qualityLabel
              anchors.left: parent.left
              anchors.leftMargin: Style.space(12)
              anchors.right: qualityChoices.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              text: "Video quality"
            }
            Row {
              id: qualityChoices
              anchors.right: parent.right
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.xs
              Repeater {
                model: Model.VIDEO_HEIGHTS
                Button {
                  required property var modelData
                  text: modelData === 0 ? "Best" : modelData + "p"
                  foreground: root.fg
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(8)
                  verticalPadding: Style.space(4)
                  bordered: true
                  active: root.cfg.videoHeight === modelData
                  onClicked: root.svc.setSetting("videoHeight", modelData)
                }
              }
            }
          }
          SwitchRow {
            title: "Use my browser's login"
            detail: "For private posts, and Instagram when it asks to log in. Reads your default browser's cookies."
            key: "browserLogin"
          }
        }
      }

      // Strict mode, spelled out.
      Rectangle {
        id: strictNote
        readonly property bool strict: !root.cfg.allowSkip && !root.cfg.allowPostpone
        width: parent.width
        implicitHeight: strictText.implicitHeight + Style.space(20)
        radius: Style.cornerRadius
        color: Util.alpha(strict ? root.accent : root.fg, strict ? 0.08 : 0.03)
        border.width: 1
        border.color: Util.alpha(strict ? root.accent : root.fg, strict ? 0.35 : 0.08)

        PText {
          id: strictText
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.margins: Style.space(12)
          wrapMode: Text.WordWrap
          elide: Text.ElideNone
          color: strictNote.strict ? root.fg : root.muted
          font.pixelSize: Style.font.caption
          text: strictNote.strict
            ? "Strict mode: breaks can't be skipped or postponed. Way out from a terminal: omarchy-shell bsadik.focus endBreak"
            : "Turn off skipping and postponing to make breaks mandatory."
        }
      }
    }
  }

  // ============================================================ components

  component PText: Text {
    textFormat: Text.PlainText
    color: root.fg
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  // Hoverable row surface from the shell kit, made clickable.
  component ClickSurface: CursorSurface {
    id: clickSurface
    signal clicked()
    foreground: root.fg
    hasCursor: clickArea.containsMouse
    MouseArea {
      id: clickArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: clickSurface.clicked()
    }
  }

  // The accent-tinted card at the top of the Focus and Stopwatch tabs; `live`
  // deepens the tint while something is running.
  component HeroCard: Rectangle {
    id: hero
    property bool live: false
    default property alias body: heroBody.data
    readonly property real pad: Style.space(root.compact ? 12 : 16)
    implicitHeight: heroBody.childrenRect.height + pad * 2
    radius: Style.cornerRadius
    color: Util.alpha(root.accent, live ? 0.1 : 0.05)
    border.width: 1
    border.color: Util.alpha(root.accent, live ? 0.45 : 0.22)
    Behavior on color { ColorAnimation { duration: Style.duration(180) } }

    Item {
      id: heroBody
      x: hero.pad
      y: hero.pad
      width: parent.width - hero.pad * 2
      height: childrenRect.height
    }
  }

  component Stat: Rectangle {
    id: stat
    property string value: ""
    property string label: ""
    implicitHeight: statColumn.implicitHeight + Style.space(root.compact ? 12 : 18)
    radius: Style.cornerRadius
    color: Util.alpha(root.fg, 0.03)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.08)

    Column {
      id: statColumn
      anchors.centerIn: parent
      width: parent.width - Style.space(12)
      spacing: Style.space(1)
      PText {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: stat.value
        font.pixelSize: Style.font.heading
        font.bold: true
      }
      PText {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: stat.label
        color: root.muted
        font.pixelSize: Style.font.caption
      }
    }
  }

  component CyclePart: Row {
    id: part
    property string icon: ""
    property string label: ""
    spacing: Style.space(6)
    PText {
      anchors.verticalCenter: parent.verticalCenter
      text: part.icon
      color: root.muted
      elide: Text.ElideNone
    }
    PText {
      anchors.verticalCenter: parent.verticalCenter
      text: part.label
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      elide: Text.ElideNone
    }
  }

  component Section: Column {
    id: section
    property string title: ""
    property string detail: ""
    default property alias body: sectionBody.data
    width: parent ? parent.width : 0
    spacing: Style.space(8)

    Item {
      width: parent.width
      implicitHeight: sectionTitle.implicitHeight

      PanelSectionHeader {
        id: sectionTitle
        text: section.title.toUpperCase()
        foreground: root.fg
        fontFamily: root.fontFamily
        anchors.left: parent.left
      }
      PText {
        anchors.right: parent.right
        anchors.rightMargin: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        visible: section.detail !== ""
        text: section.detail
        color: root.muted
        font.pixelSize: Style.font.caption
        font.bold: true
        elide: Text.ElideNone
      }
    }
    Column {
      id: sectionBody
      width: parent.width
      spacing: Style.space(8)
    }
  }

  // Rows in one rounded container, split by hairlines.
  component Group: Rectangle {
    default property alias groupRows: groupColumn.data
    implicitHeight: groupColumn.implicitHeight
    radius: Style.cornerRadius
    color: Util.alpha(root.fg, 0.03)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.1)
    clip: true

    Column {
      id: groupColumn
      width: parent.width
    }
  }

  component GroupRow: Item {
    id: groupRow
    property bool highlighted: false
    width: parent ? parent.width : 0

    // A hairline above every row but the first one showing.
    readonly property bool firstShown: {
      if (!parent) return true
      var kids = parent.children
      for (var i = 0; i < kids.length; i++) {
        if (kids[i] === groupRow) return true
        if (kids[i].visible && kids[i].height > 0) return false
      }
      return true
    }

    Rectangle {
      anchors.fill: parent
      visible: groupRow.highlighted
      color: Util.alpha(root.accent, 0.1)
    }
    Rectangle {
      visible: !groupRow.firstShown
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.08)
    }
  }

  // Bordered button sized by its parent; `primary` carries the accent.
  component PillButton: Button {
    property bool primary: false
    foreground: primary ? root.accent : root.fg
    fontFamily: root.fontFamily
    fontSize: Style.font.bodySmall
    iconSize: Style.font.body
    horizontalPadding: Style.spacing.sm
    verticalPadding: Style.space(root.compact ? 6 : 8)
    bordered: true
    active: primary
    opacity: enabled ? 1 : 0.4
  }

  component IconButton: Button {
    property string icon: ""
    iconText: icon
    foreground: root.fg
    fontFamily: root.fontFamily
    iconSize: Style.font.body
    horizontalPadding: Style.space(7)
    verticalPadding: Style.space(5)
    opacity: enabled ? 1 : 0.35
  }

  component FocusField: TextField {
    foreground: root.fg
    placeholderTextColor: root.faint
    font.family: root.fontFamily
    onActiveFocusChanged: root.editing = activeFocus
    Keys.onEscapePressed: function(event) { focus = false; root.editing = false; event.accepted = true }
  }

  component EmptyState: Column {
    id: empty
    property string icon: ""
    property string text: ""
    width: parent ? parent.width : 0
    spacing: Style.space(6)
    topPadding: Style.space(root.compact ? 12 : 18)
    bottomPadding: Style.space(root.compact ? 12 : 18)

    PText {
      anchors.horizontalCenter: parent.horizontalCenter
      text: empty.icon
      color: root.faint
      font.pixelSize: Style.font.display
      elide: Text.ElideNone
    }
    PText {
      width: parent.width - Style.space(24)
      anchors.horizontalCenter: parent.horizontalCenter
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.WordWrap
      elide: Text.ElideNone
      text: empty.text
      color: root.muted
      font.pixelSize: Style.font.bodySmall
    }
  }

  // Label, optional caption, and a − value + stepper bound to one setting.
  component StepperRow: GroupRow {
    id: stepper
    property string title: ""
    property string detail: ""
    property string key: ""
    readonly property int value: root.cfg[key] || 0
    readonly property var range: Model.SETTING_RANGES[key] || [0, 0]
    implicitHeight: Math.max(stepperLabels.implicitHeight, stepperControls.implicitHeight) + Style.space(root.compact ? 12 : 16)

    function bump(delta) {
      var step = stepper.value >= 30 && stepper.key.indexOf("Minutes") >= 0 ? 5 : 1
      root.svc.setSetting(stepper.key, Math.min(stepper.range[1], Math.max(stepper.range[0], stepper.value + delta * step)))
    }

    Column {
      id: stepperLabels
      anchors.left: parent.left
      anchors.leftMargin: Style.space(12)
      anchors.right: stepperControls.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(1)
      PText { width: parent.width; text: stepper.title }
      PText {
        width: parent.width
        visible: stepper.detail !== ""
        text: stepper.detail
        color: root.muted
        font.pixelSize: Style.font.caption
      }
    }

    Row {
      id: stepperControls
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.xs

      IconButton {
        icon: Model.Icons.minus
        bordered: true
        enabled: stepper.value > stepper.range[0]
        onClicked: stepper.bump(-1)
      }
      PText {
        width: Style.space(40)
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        text: String(stepper.value)
        font.pixelSize: Style.font.subtitle
        font.bold: true
        elide: Text.ElideNone
      }
      IconButton {
        icon: Model.Icons.plus
        bordered: true
        enabled: stepper.value < stepper.range[1]
        onClicked: stepper.bump(1)
      }
    }

    WheelHandler {
      property real travelled: 0
      onWheel: function(event) {
        travelled += event.angleDelta.y
        if (Math.abs(travelled) < 120) return
        stepper.bump(travelled > 0 ? 1 : -1)
        travelled = 0
      }
    }
  }

  component SwitchRow: GroupRow {
    id: switchRow
    property string title: ""
    property string detail: ""
    property string key: ""
    implicitHeight: Math.max(switchLabels.implicitHeight, toggle.implicitHeight) + Style.space(root.compact ? 6 : 10) + (detail !== "" ? Style.space(8) : 0)

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: root.svc.setSetting(switchRow.key, !root.cfg[switchRow.key])
    }
    Column {
      id: switchLabels
      anchors.left: parent.left
      anchors.leftMargin: Style.space(12)
      anchors.right: toggle.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(1)
      PText { width: parent.width; text: switchRow.title }
      PText {
        width: parent.width
        visible: switchRow.detail !== ""
        text: switchRow.detail
        color: root.muted
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
      }
    }
    ToggleSwitch {
      id: toggle
      anchors.right: parent.right
      anchors.rightMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      checked: root.cfg[switchRow.key] === true
      foreground: root.fg
      onToggled: root.svc.setSetting(switchRow.key, !root.cfg[switchRow.key])
    }
  }
}
