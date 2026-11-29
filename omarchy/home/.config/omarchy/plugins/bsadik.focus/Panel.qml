import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Bar button plus popup for the Focus plugin. Every bar on every monitor gets
// one of these; they are all thin views over the single Service.qml instance,
// which owns the state and keeps the clocks running.
Panel {
  id: root
  moduleName: "bsadik.focus"
  ipcTarget: "bsadik.focus.panel"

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

  // ---------------------------------------------------------------- state

  property string tab: "focus"
  property bool editing: false
  property bool scheduleOpen: false
  readonly property var tabs: [
    { value: "focus", label: "Focus", icon: Model.Icons.focus },
    { value: "timers", label: "Timers", icon: Model.Icons.timer },
    { value: "stopwatch", label: "Stopwatch", icon: Model.Icons.stopwatch },
    { value: "todos", label: "Todos", icon: Model.Icons.todo }
  ]

  function cycleTab(delta) {
    var i = 0
    for (var k = 0; k < tabs.length; k++) if (tabs[k].value === tab) i = k
    tab = tabs[(i + delta + tabs.length) % tabs.length].value
  }

  // Hundredths only need a fast tick while someone is looking at them.
  readonly property bool wantsFastTick: opened && tab === "stopwatch" && ready
  property bool holdingFastTick: false
  onWantsFastTickChanged: syncFastTick()
  Component.onDestruction: { if (holdingFastTick && svc) svc.fastTickRequests-- }
  function syncFastTick() {
    if (!svc || wantsFastTick === holdingFastTick) return
    svc.fastTickRequests += wantsFastTick ? 1 : -1
    holdingFastTick = wantsFastTick
  }

  onOpenedChanged: if (!opened) editing = false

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

  TextMetrics {
    id: labelMetrics
    font.family: root.fontFamily
    font.pixelSize: Style.bar.iconFont
    // Size for the digits' shape, not their value, so the slot doesn't jitter.
    text: root.barLabel.replace(/[0-9]/g, "0")
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barIcon
    labelText: vertical ? "" : root.barLabel
    // Widen the slot for the countdown so neighbours make room for it.
    slotSize: Style.bar.iconSlot + (labelText !== "" ? Math.ceil(labelMetrics.advanceWidth) + Style.space(6) : 0)
    active: root.ready && root.svc.anyRinging
    tooltipText: root.ready && root.pomo.active
      ? root.phaseName + " · " + Model.clock(root.svc.pomoRemainingMs, true) : "Focus"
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
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(720))

    content: PanelKeyCatcher {
      id: keyCatcher
      implicitHeight: panelColumn.implicitHeight
      anchors.fill: parent
      blocked: root.editing

      onMoveRequested: function(dx, dy) { if (dx !== 0) root.cycleTab(dx) }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onActivateRequested: root.primaryAction()
      onTextKey: function(t) {
        if (t === " ") root.primaryAction()
        else if (t >= "1" && t <= "4") root.tab = root.tabs[Number(t) - 1].value
        else if (t === "n" && root.tab === "todos" && root.todoInput) root.todoInput.forceActiveFocus()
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
          spacing: Style.space(14)

          // ---------- Hero ----------
          Item {
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight)

            PText {
              id: heroIcon
              text: root.barIcon
              color: root.ready && (root.svc.breakActive || root.svc.anyRinging) ? root.accent : root.fg
              font.pixelSize: Style.font.display
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Column {
              id: heroLabels
              anchors.left: heroIcon.right
              anchors.leftMargin: Style.space(14)
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              PText {
                width: parent.width
                text: "Focus"
                font.pixelSize: Style.font.title
                font.bold: true
              }

              PText {
                width: parent.width
                text: root.heroCaption.toUpperCase()
                color: root.muted
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.2
              }
            }
          }

          // ---------- Tabs ----------
          Grid {
            id: tabRow
            width: parent.width
            columns: root.tabs.length
            spacing: Style.spacing.xs
            readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

            Repeater {
              model: root.tabs

              Button {
                required property var modelData
                width: tabRow.cellWidth
                text: modelData.label
                iconText: modelData.icon
                fontSize: Style.font.caption
                iconSize: Style.font.body
                foreground: root.fg
                fontFamily: root.fontFamily
                horizontalPadding: Style.spacing.sm
                verticalPadding: Style.spacing.controlPaddingY
                bordered: true
                active: root.tab === modelData.value
                onClicked: root.tab = modelData.value
              }
            }
          }

          PanelSeparator { foreground: root.fg }

          Loader {
            width: parent.width
            active: root.ready
            sourceComponent: root.tab === "focus" ? focusPage
              : root.tab === "timers" ? timersPage
              : root.tab === "stopwatch" ? stopwatchPage : todosPage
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
    if (tab === "focus") {
      if (!pomo.active) return Model.minutesLabel(cfg.workMinutes) + " focus · " + Model.minutesLabel(cfg.shortBreakMinutes) + " break"
      return phaseName + (pomo.running ? "" : " · paused") + " · " + Model.clock(svc.pomoRemainingMs, true) + " left"
    }
    if (tab === "timers") {
      var running = 0
      for (var i = 0; i < svc.timers.length; i++) if (svc.timers[i].running) running++
      if (svc.anyRinging) return "Timer finished"
      return svc.timers.length === 0 ? "No timers" : running + " of " + svc.timers.length + " running"
    }
    if (tab === "stopwatch") return svc.stopwatch.running ? "Running" : (svc.stopwatchMs > 0 ? "Paused" : "Ready")
    var open = svc.openTodoCount
    return open === 0 ? (svc.todos.length ? "All done" : "Nothing to do") : (open === 1 ? "1 thing to do" : open + " things to do")
  }

  function primaryAction() {
    if (!ready) return
    if (tab === "focus") svc.pomodoroToggle()
    else if (tab === "stopwatch") svc.stopwatchToggle()
  }

  // =============================================================== pages

  // ---------------------------------------------------------------- Focus
  Component {
    id: focusPage

    Column {
      spacing: Style.space(16)

      Item {
        id: dial
        width: parent.width
        height: Style.space(210)

        ProgressRing {
          id: dialRing
          width: Style.space(200)
          height: width
          anchors.centerIn: parent
          progress: root.svc.pomoProgress
          thickness: Style.space(7)
          trackColor: Util.alpha(root.fg, 0.08)
          barColor: root.pomo.phase === "work" ? root.accent : root.fg
        }

        Column {
          anchors.centerIn: parent
          spacing: Style.space(4)

          PText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.phaseName.toUpperCase()
            color: root.pomo.active ? root.accent : root.muted
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 2
          }

          PText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Model.clock(root.svc.pomoRemainingMs, true)
            font.pixelSize: Math.round(Style.font.display * 1.75)
            font.bold: true
            opacity: root.pomo.active && !root.pomo.running ? 0.55 : 1
            Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
          }

          PText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Session " + Math.min(root.cfg.sessionsBeforeLong, root.pomo.session % root.cfg.sessionsBeforeLong + 1)
              + " of " + root.cfg.sessionsBeforeLong
            color: root.muted
            font.pixelSize: Style.font.bodySmall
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
          onClicked: root.svc.pomodoroToggle()
        }
        PillButton {
          width: focusControls.side
          iconText: Model.Icons.coffee
          tooltipText: "Take a break now"
          onClicked: root.svc.breakNow()
        }
        PillButton {
          width: focusControls.side
          iconText: Model.Icons.skip
          tooltipText: "Skip to the end of this session"
          enabled: root.pomo.active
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

      PText {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        color: root.muted
        font.pixelSize: Style.font.bodySmall
        text: {
          var done = root.pomo.completedToday
          var left = root.cfg.sessionsBeforeLong - (root.pomo.session % root.cfg.sessionsBeforeLong)
          var today = done === 1 ? "1 session today" : done + " sessions today"
          var next = left === 1 ? "long break after this one" : "long break in " + left + " sessions"
          return today + "  ·  " + next
        }
      }

      PanelSeparator { width: parent.width; foreground: root.fg }

      // ---- Schedule (collapsible) ----
      ClickSurface {
        width: parent.width
        implicitHeight: scheduleHeader.implicitHeight + Style.space(8)
        onClicked: root.scheduleOpen = !root.scheduleOpen

        Item {
          id: scheduleHeader
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width
          implicitHeight: Math.max(scheduleTitle.implicitHeight, scheduleChevron.implicitHeight)

          PanelSectionHeader {
            id: scheduleTitle
            text: "Schedule"
            foreground: root.fg
            fontFamily: root.fontFamily
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }
          PText {
            anchors.right: scheduleChevron.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            text: root.cfg.workMinutes + " / " + root.cfg.shortBreakMinutes + " / " + root.cfg.longBreakMinutes + " min"
            color: root.muted
            font.pixelSize: Style.font.caption
            font.bold: true
          }
          PText {
            id: scheduleChevron
            anchors.right: parent.right
            anchors.rightMargin: Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            text: root.scheduleOpen ? Model.Icons.chevronUp : Model.Icons.chevronDown
            color: root.muted
          }
        }
      }

      Column {
        visible: root.scheduleOpen
        width: parent.width
        spacing: Style.space(10)

        StepperRow {
          title: "Focus length"
          key: "workMinutes"
          detail: "minutes"
        }
        StepperRow {
          title: "Short break"
          key: "shortBreakMinutes"
          detail: "minutes"
        }
        StepperRow {
          title: "Long break"
          key: "longBreakMinutes"
          detail: "minutes"
        }
        StepperRow {
          title: "Long break every"
          key: "sessionsBeforeLong"
          detail: (root.cfg.sessionsBeforeLong === 1 ? "session" : "sessions") + " · "
            + Model.minutesLabel(root.cfg.sessionsBeforeLong * root.cfg.workMinutes)
        }

        PanelSeparator { width: parent.width; foreground: root.fg; strength: 0.06 }

        SwitchRow {
          title: "Allow skipping breaks"
          key: "allowSkip"
        }
        SwitchRow {
          title: "Allow postponing breaks"
          key: "allowPostpone"
        }
        StepperRow {
          visible: root.cfg.allowPostpone
          title: "Postpone by"
          key: "postponeMinutes"
          detail: "minutes"
        }
        SwitchRow {
          title: "Start next session automatically"
          key: "autoStartWork"
        }
        SwitchRow {
          title: "Heads-up 30 s before a break"
          key: "warnBeforeBreak"
        }
        SwitchRow {
          title: "Sounds"
          key: "sounds"
        }

        PText {
          width: parent.width
          wrapMode: Text.WordWrap
          color: root.faint
          font.pixelSize: Style.font.caption
          text: !root.cfg.allowSkip && !root.cfg.allowPostpone
            ? "Strict mode: breaks can't be skipped. Emergency exit from a terminal: omarchy-shell bsadik.focus endBreak"
            : "Turn off skipping and postponing to make breaks mandatory."
        }
      }
    }
  }

  // --------------------------------------------------------------- Timers
  Component {
    id: timersPage

    Column {
      spacing: Style.space(12)

      SectionTitle { title: "Quick start" }

      Grid {
        id: presetGrid
        width: parent.width
        columns: 6
        spacing: Style.spacing.xs
        readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

        Repeater {
          model: [1, 3, 5, 10, 25, 45]

          PillButton {
            required property var modelData
            width: presetGrid.cellWidth
            text: modelData + "m"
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
          width: Style.space(70)
          primary: true
          iconText: Model.Icons.plus
          text: "Add"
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

      SectionTitle {
        title: "Timers"
        detail: root.svc.timers.length > 0 ? String(root.svc.timers.length) : ""
      }

      EmptyState {
        visible: root.svc.timers.length === 0
        icon: Model.Icons.timer
        text: "No timers yet. Pick a preset above."
      }

      Repeater {
        model: root.svc.timers

        Card {
          id: timerCard
          required property var modelData
          readonly property double remaining: root.svc.timerRemaining(modelData)
          highlighted: modelData.ringing
          width: parent ? parent.width : 0
          implicitHeight: timerRow.implicitHeight + Style.space(20)

          Item {
            id: timerRow
            anchors.fill: parent
            anchors.margins: Style.space(10)
            implicitHeight: Math.max(Style.space(40), timerInfo.implicitHeight)

            ProgressRing {
              id: timerRing
              width: Style.space(38)
              height: width
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              progress: 1 - timerCard.remaining / timerCard.modelData.durationMs
              thickness: Style.space(4)
              trackColor: Util.alpha(root.fg, 0.1)
              barColor: timerCard.modelData.ringing ? root.accent : (timerCard.modelData.running ? root.accent : root.muted)

              PText {
                anchors.centerIn: parent
                text: timerCard.modelData.ringing ? Model.Icons.bell : (timerCard.modelData.running ? Model.Icons.play : Model.Icons.pause)
                color: timerCard.modelData.ringing ? root.accent : root.muted
                font.pixelSize: Style.font.bodySmall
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
                text: timerCard.modelData.ringing ? "Time's up" : Model.clock(timerCard.remaining, true)
                font.pixelSize: Style.font.heading
                font.bold: true
                color: timerCard.modelData.ringing ? root.accent : root.fg
              }
              PText {
                width: parent.width
                text: (timerCard.modelData.label || "Timer") + " · " + Model.minutesLabel(Math.round(timerCard.modelData.durationMs / 60000))
                color: root.muted
                font.pixelSize: Style.font.caption
              }
            }

            Row {
              id: timerButtons
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.xs

              IconButton {
                icon: timerCard.modelData.ringing ? Model.Icons.restart
                  : (timerCard.modelData.running ? Model.Icons.pause : Model.Icons.play)
                tooltipText: timerCard.modelData.ringing ? "Run again" : (timerCard.modelData.running ? "Pause" : "Resume")
                onClicked: root.svc.toggleTimer(timerCard.modelData.id)
              }
              IconButton {
                visible: !timerCard.modelData.ringing
                icon: Model.Icons.restart
                tooltipText: "Reset"
                onClicked: root.svc.resetTimer(timerCard.modelData.id)
              }
              IconButton {
                icon: Model.Icons.close
                tooltipText: timerCard.modelData.ringing ? "Dismiss" : "Remove"
                onClicked: root.svc.removeTimer(timerCard.modelData.id)
              }
            }
          }
        }
      }
    }
  }

  // ------------------------------------------------------------ Stopwatch
  Component {
    id: stopwatchPage

    Column {
      spacing: Style.space(16)

      Item {
        width: parent.width
        height: Style.space(120)

        Column {
          anchors.centerIn: parent
          spacing: Style.space(6)

          PText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Model.precise(root.svc.stopwatchMs)
            font.pixelSize: Math.round(Style.font.display * 1.9)
            font.bold: true
            opacity: root.svc.stopwatch.running || root.svc.stopwatchMs === 0 ? 1 : 0.55
          }
          PText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.svc.stopwatch.laps.length > 0
              ? "Lap " + (root.svc.stopwatch.laps.length + 1) + " · " + Model.precise(root.svc.stopwatchMs - root.svc.stopwatch.laps[root.svc.stopwatch.laps.length - 1])
              : (root.svc.stopwatch.running ? "RUNNING" : "SPACE TO START")
            color: root.muted
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 1.2
          }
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
          text: "Lap"
          enabled: root.svc.stopwatch.running
          onClicked: root.svc.stopwatchLap()
        }
        PillButton {
          width: swControls.cell
          iconText: Model.Icons.restart
          text: "Reset"
          enabled: root.svc.stopwatchMs > 0
          onClicked: root.svc.stopwatchReset()
        }
      }

      SectionTitle {
        visible: root.svc.stopwatch.laps.length > 0
        title: "Laps"
        detail: String(root.svc.stopwatch.laps.length)
      }

      Column {
        id: lapList
        width: parent.width
        spacing: Style.space(2)
        visible: root.svc.stopwatch.laps.length > 0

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

          Item {
            required property var modelData
            width: lapList.width
            height: Style.space(26)

            Rectangle {
              anchors.fill: parent
              radius: Style.cornerRadius
              color: Util.alpha(root.fg, 0.03)
            }
            PText {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              text: "Lap " + modelData.n
              color: root.muted
              font.pixelSize: Style.font.bodySmall
            }
            PText {
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.verticalCenter: parent.verticalCenter
              text: "+" + Model.precise(modelData.split)
              color: modelData.best ? root.accent : (modelData.worst ? root.urgent : root.fg)
              font.pixelSize: Style.font.body
              font.bold: modelData.best || modelData.worst
            }
            PText {
              anchors.right: parent.right
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              text: Model.precise(modelData.total)
              color: root.muted
              font.pixelSize: Style.font.bodySmall
            }
          }
        }
      }
    }
  }

  // ---------------------------------------------------------------- Todos
  property Item todoInput: null

  Component {
    id: todosPage

    Column {
      spacing: Style.space(12)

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

      EmptyState {
        visible: root.svc.todos.length === 0
        icon: Model.Icons.todo
        text: "Nothing on your list. Press n to add something."
      }

      Column {
        id: todoList
        width: parent.width
        spacing: Style.space(4)
        visible: root.svc.todos.length > 0

        // Open items first, finished ones sink to the bottom.
        readonly property var ordered: root.svc.todos.filter(function(t) { return !t.done })
          .concat(root.svc.todos.filter(function(t) { return t.done }))

        Repeater {
          model: todoList.ordered

          Card {
            id: todoCard
            required property var modelData
            width: todoList.width
            implicitHeight: Math.max(Style.space(36), todoText.implicitHeight + Style.space(16))
            hoverable: true

            ClickSurface {
              id: todoCheck
              width: Style.space(36)
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              onClicked: root.svc.toggleTodo(todoCard.modelData.id)

              PText {
                anchors.centerIn: parent
                text: todoCard.modelData.done ? Model.Icons.checked : Model.Icons.unchecked
                color: todoCard.modelData.done ? root.accent : root.muted
                font.pixelSize: Style.font.heading
              }
            }

            PText {
              id: todoText
              anchors.left: todoCheck.right
              anchors.right: todoDelete.left
              anchors.rightMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              text: todoCard.modelData.text
              wrapMode: Text.Wrap
              elide: Text.ElideNone
              color: todoCard.modelData.done ? root.faint : root.fg
              font.strikeout: todoCard.modelData.done

              TapHandler { onTapped: root.svc.toggleTodo(todoCard.modelData.id) }
            }

            IconButton {
              id: todoDelete
              anchors.right: parent.right
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              icon: Model.Icons.trash
              tooltipText: "Delete"
              opacity: todoCard.hovered ? 1 : 0
              Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }
              onClicked: root.svc.removeTodo(todoCard.modelData.id)
            }
          }
        }
      }

      Item {
        visible: root.svc.todos.length > 0
        width: parent.width
        implicitHeight: clearDone.implicitHeight

        PText {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: root.svc.openTodoCount + " left"
          color: root.muted
          font.pixelSize: Style.font.caption
          font.bold: true
        }
        PillButton {
          id: clearDone
          anchors.right: parent.right
          visible: root.svc.todos.length > root.svc.openTodoCount
          text: "Clear completed"
          iconText: Model.Icons.trash
          onClicked: root.svc.clearDoneTodos()
        }
      }
    }
  }

  // ========================================================== components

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

  component SectionTitle: Item {
    id: sectionTitle
    property string title: ""
    property string detail: ""
    width: parent ? parent.width : 0
    implicitHeight: sectionTitleText.implicitHeight

    PanelSectionHeader {
      id: sectionTitleText
      text: sectionTitle.title
      foreground: root.fg
      fontFamily: root.fontFamily
      anchors.left: parent.left
    }
    PText {
      anchors.right: parent.right
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      visible: sectionTitle.detail !== ""
      text: sectionTitle.detail
      color: root.muted
      font.pixelSize: Style.font.caption
      font.bold: true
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
    verticalPadding: Style.space(7)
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
  }

  component FocusField: TextField {
    foreground: root.fg
    placeholderTextColor: root.faint
    font.family: root.fontFamily
    onActiveFocusChanged: root.editing = activeFocus
    Keys.onEscapePressed: function(event) { focus = false; root.editing = false; event.accepted = true }
  }

  component Card: Rectangle {
    id: card
    property bool highlighted: false
    property bool hoverable: false
    readonly property bool hovered: cardHover.hovered
    radius: Style.cornerRadius
    color: Util.alpha(highlighted ? root.accent : root.fg, highlighted ? 0.1 : (hoverable && hovered ? 0.07 : 0.035))
    border.width: 1
    border.color: Util.alpha(highlighted ? root.accent : root.fg, highlighted ? 0.6 : 0.08)
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    HoverHandler { id: cardHover }
  }

  component EmptyState: Column {
    id: empty
    property string icon: ""
    property string text: ""
    width: parent ? parent.width : 0
    spacing: Style.space(6)
    topPadding: Style.space(10)
    bottomPadding: Style.space(10)

    PText {
      anchors.horizontalCenter: parent.horizontalCenter
      text: empty.icon
      color: root.faint
      font.pixelSize: Style.font.display
    }
    PText {
      anchors.horizontalCenter: parent.horizontalCenter
      text: empty.text
      color: root.muted
      font.pixelSize: Style.font.bodySmall
    }
  }

  // Label, optional caption, and a − value + stepper bound to one setting.
  component StepperRow: Item {
    id: stepper
    property string title: ""
    property string detail: ""
    property string key: ""
    readonly property int value: root.cfg[key] || 0
    readonly property var range: Model.SETTING_RANGES[key] || [0, 0]
    width: parent ? parent.width : 0
    implicitHeight: Math.max(stepperLabels.implicitHeight, stepperControls.implicitHeight)

    function bump(delta) {
      var step = stepper.value >= 30 && stepper.key.indexOf("Minutes") >= 0 ? 5 : 1
      root.svc.setSetting(stepper.key, Math.min(stepper.range[1], Math.max(stepper.range[0], stepper.value + delta * step)))
    }

    Column {
      id: stepperLabels
      anchors.left: parent.left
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
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.xs

      IconButton {
        icon: Model.Icons.minus
        bordered: true
        enabled: stepper.value > stepper.range[0]
        opacity: enabled ? 1 : 0.35
        onClicked: stepper.bump(-1)
      }
      PText {
        width: Style.space(40)
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        text: String(stepper.value)
        font.pixelSize: Style.font.subtitle
        font.bold: true

        WheelHandler {
          onWheel: function(event) { stepper.bump(event.angleDelta.y > 0 ? 1 : -1) }
        }
      }
      IconButton {
        icon: Model.Icons.plus
        bordered: true
        enabled: stepper.value < stepper.range[1]
        opacity: enabled ? 1 : 0.35
        onClicked: stepper.bump(1)
      }
    }
  }

  component SwitchRow: ClickSurface {
    id: switchRow
    property string title: ""
    property string key: ""
    width: parent ? parent.width : 0
    implicitHeight: Math.max(switchLabel.implicitHeight, toggle.implicitHeight) + Style.space(4)
    onClicked: root.svc.setSetting(key, !root.cfg[key])

    PText {
      id: switchLabel
      anchors.left: parent.left
      anchors.right: toggle.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      text: switchRow.title
    }
    ToggleSwitch {
      id: toggle
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      checked: root.cfg[switchRow.key] === true
      foreground: root.fg
      onToggled: root.svc.setSetting(switchRow.key, !root.cfg[switchRow.key])
    }
  }
}
