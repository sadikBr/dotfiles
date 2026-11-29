import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Bar button plus popup for the Prayer plugin. Every bar gets one of these;
// they are thin views over the single Service.qml instance, which keeps the
// clock and plays the adhan.
Panel {
  id: root
  moduleName: "bsadik.prayer"
  ipcTarget: "bsadik.prayer.panel"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // ------------------------------------------------------------- service

  property var svc: null
  function resolveService() {
    if (svc) return
    var shell = root.bar ? root.bar.shell : null
    if (shell && typeof shell.serviceFor === "function") svc = shell.serviceFor("bsadik.prayer")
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
  readonly property var cfg: ready ? svc.settings : Model.normalizeSettings({})

  // ---------------------------------------------------------------- look

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color muted: Qt.darker(fg, 1.4)
  readonly property color faint: Util.alpha(fg, 0.45)
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

  property bool editing: false
  property bool settingsOpen: false
  property int dayOffset: 0

  // ------------------------------------------------------------ bar button

  readonly property string barLabel: {
    if (!ready || !cfg.showLabel) return ""
    if (svc.playing) return Model.NAMES[svc.playingPrayer] || "Adhan"
    return Model.NAMES[svc.next.prayer] + " " + Model.shortCountdown(svc.untilNext)
  }

  TextMetrics {
    id: labelMetrics
    font.family: root.fontFamily
    font.pixelSize: Style.bar.iconFont
    text: root.barLabel.replace(/[0-9]/g, "0")
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.ready && root.svc.playing ? Model.Icons.volume : Model.Icons.mosque
    labelText: vertical ? "" : root.barLabel
    slotSize: Style.bar.iconSlot + (labelText !== "" ? Math.ceil(labelMetrics.advanceWidth) + Style.space(6) : 0)
    active: root.ready && root.svc.playing
    tooltipText: !root.ready ? "Prayer times"
      : root.svc.playing ? "Adhan playing · click to stop"
      : Model.NAMES[root.svc.next.prayer] + " at " + Model.hhmm(root.svc.next.at) + " · in " + Model.shortCountdown(root.svc.untilNext)
    onPressed: function(b) {
      // While the adhan plays, any click on the bar button silences it.
      if (root.ready && root.svc.playing) { root.svc.stopAdhan(); return }
      if (b === Qt.MiddleButton) return
      root.toggle()
    }
  }

  onOpenedChanged: if (opened) dayOffset = 0

  // ----------------------------------------------------------------- panel

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(760))

    content: PanelKeyCatcher {
      implicitHeight: panelColumn.implicitHeight
      anchors.fill: parent
      blocked: root.editing

      onMoveRequested: function(dx, dy) { if (dx !== 0) root.dayOffset = Math.max(-30, Math.min(30, root.dayOffset + dx)) }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onActivateRequested: if (root.ready && root.svc.playing) root.svc.stopAdhan()
      onTextKey: function(t) {
        if (t === "t") root.dayOffset = 0
        else if (t === "s" && root.ready) root.svc.stopAdhan()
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
              text: Model.Icons.mosque
              color: root.accent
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
                text: "Prayer Times"
                font.pixelSize: Style.font.title
                font.bold: true
              }
              PText {
                width: parent.width
                text: (root.cfg.city || "Custom location") + " · " + (Model.METHODS[root.cfg.method] || Model.METHODS.morocco).name
                color: root.muted
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }
          }

          Loader {
            width: parent.width
            active: root.ready
            sourceComponent: mainPage
          }

          PText {
            visible: !root.ready
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Starting the prayer service…"
            color: root.muted
          }
        }
      }
    }
  }

  // ================================================================ page

  Component {
    id: mainPage

    Column {
      spacing: Style.space(14)

      // ---------- Next prayer dial ----------
      Item {
        width: parent.width
        height: Style.space(190)

        ProgressRing {
          width: Style.space(180)
          height: width
          anchors.centerIn: parent
          progress: root.svc.progress
          thickness: Style.space(6)
          trackColor: Util.alpha(root.fg, 0.08)
          barColor: root.accent
        }

        Column {
          anchors.centerIn: parent
          spacing: Style.space(3)

          PText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.svc.playing ? "ADHAN" : "NEXT · " + Model.NAMES[root.svc.next.prayer].toUpperCase()
            color: root.accent
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 2
          }
          PText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Model.ARABIC[root.svc.playing && root.svc.playingPrayer ? root.svc.playingPrayer : root.svc.next.prayer]
            font.pixelSize: Style.font.heading
          }
          PText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Model.clock(root.svc.untilNext)
            font.pixelSize: Math.round(Style.font.display * 1.5)
            font.bold: true
          }
          PText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "at " + Model.hhmm(root.svc.next.at)
            color: root.muted
            font.pixelSize: Style.font.bodySmall
          }
        }
      }

      // ---------- Playing / test ----------
      Row {
        id: playRow
        width: parent.width
        spacing: Style.spacing.sm
        readonly property real cell: (width - spacing) / 2

        PillButton {
          width: playRow.cell
          primary: root.svc.playing
          iconText: root.svc.playing ? Model.Icons.stop : Model.Icons.play
          text: root.svc.playing ? "Stop adhan" : "Test adhan"
          onClicked: root.svc.playing ? root.svc.stopAdhan() : root.svc.playAdhan("")
        }
        PillButton {
          width: playRow.cell
          iconText: root.cfg.notify ? Model.Icons.bell : Model.Icons.bellOff
          text: root.cfg.notify ? "Notifications on" : "Notifications off"
          onClicked: root.svc.setSetting("notify", !root.cfg.notify)
        }
      }

      PanelSeparator { width: parent.width; foreground: root.fg }

      // ---------- Day header ----------
      Item {
        width: parent.width
        implicitHeight: dayPrev.implicitHeight

        IconButton {
          id: dayPrev
          anchors.left: parent.left
          icon: Model.Icons.chevronLeft
          tooltipText: "Previous day"
          onClicked: root.dayOffset = Math.max(-30, root.dayOffset - 1)
        }
        ClickSurface {
          anchors.centerIn: parent
          width: dayTitle.implicitWidth + Style.space(16)
          implicitHeight: dayTitle.implicitHeight + Style.space(6)
          onClicked: root.dayOffset = 0
          PText {
            id: dayTitle
            anchors.centerIn: parent
            text: root.dayTitle
            font.bold: true
          }
        }
        IconButton {
          anchors.right: parent.right
          icon: Model.Icons.chevronRight
          tooltipText: "Next day"
          onClicked: root.dayOffset = Math.min(30, root.dayOffset + 1)
        }
      }

      // ---------- Times ----------
      Column {
        id: timesList
        width: parent.width
        spacing: Style.space(4)

        readonly property var times: {
          var _ = root.svc.day
          var d = new Date()
          d.setHours(12, 0, 0, 0)
          d.setDate(d.getDate() + root.dayOffset)
          return Model.timesFor(d, root.cfg)
        }

        Repeater {
          model: Model.PRAYERS

          Card {
            id: row
            required property string modelData
            readonly property bool hasAdhan: Model.ADHAN_PRAYERS.indexOf(modelData) >= 0
            readonly property bool isNext: root.dayOffset === 0 && root.svc.next.prayer === modelData
              && root.svc.next.at === timesList.times[modelData]
            readonly property bool passed: root.dayOffset < 0 || (root.dayOffset === 0 && timesList.times[modelData] <= root.svc.now)
            width: timesList.width
            height: Style.space(40)
            highlighted: isNext

            PText {
              id: rowIcon
              anchors.left: parent.left
              anchors.leftMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(22)
              text: Model.Icons[row.modelData]
              color: row.isNext ? root.accent : root.muted
              font.pixelSize: Style.font.subtitle
            }
            PText {
              anchors.left: rowIcon.right
              anchors.leftMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              text: Model.NAMES[row.modelData]
              font.bold: row.isNext
              opacity: row.passed && !row.isNext ? 0.5 : 1
            }
            PText {
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.horizontalCenterOffset: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              text: Model.ARABIC[row.modelData]
              color: root.muted
              opacity: row.passed && !row.isNext ? 0.5 : 1
            }
            PText {
              anchors.right: bellButton.left
              anchors.rightMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              text: Model.hhmm(timesList.times[row.modelData])
              font.pixelSize: Style.font.subtitle
              font.bold: true
              color: row.isNext ? root.accent : root.fg
              opacity: row.passed && !row.isNext ? 0.5 : 1
            }
            IconButton {
              id: bellButton
              anchors.right: parent.right
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              visible: row.hasAdhan
              enabled: row.hasAdhan
              width: Style.space(30)
              icon: root.cfg.adhan[row.modelData] ? Model.Icons.volume : Model.Icons.bellOff
              opacity: root.cfg.adhan[row.modelData] ? 1 : 0.45
              tooltipText: root.cfg.adhan[row.modelData] ? "Adhan on" : "Adhan off"
              onClicked: root.svc.toggleAdhan(row.modelData)
            }
            Item {
              anchors.right: parent.right
              width: Style.space(34)
              visible: !row.hasAdhan
            }
          }
        }
      }

      PanelSeparator { width: parent.width; foreground: root.fg }

      // ---------- Settings (collapsible) ----------
      ClickSurface {
        width: parent.width
        implicitHeight: settingsHeader.implicitHeight + Style.space(8)
        onClicked: root.settingsOpen = !root.settingsOpen

        Item {
          id: settingsHeader
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width
          implicitHeight: settingsTitle.implicitHeight
          PanelSectionHeader {
            id: settingsTitle
            text: "Settings"
            foreground: root.fg
            fontFamily: root.fontFamily
            anchors.left: parent.left
          }
          PText {
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            text: root.settingsOpen ? Model.Icons.chevronUp : Model.Icons.chevronDown
            color: root.muted
          }
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(10)
        visible: root.settingsOpen

        // Location
        SectionTitle { title: "Location" }
        FocusField {
          id: cityField
          width: parent.width
          placeholderText: "City name"
          text: root.cfg.city
          maximumLength: Model.MAX_CITY_LENGTH
          onAccepted: latField.forceActiveFocus()
        }
        Row {
          id: coordRow
          width: parent.width
          spacing: Style.spacing.sm
          readonly property real cell: (width - saveLocation.width - spacing * 2) / 2

          FocusField {
            id: latField
            width: coordRow.cell
            placeholderText: "Latitude"
            text: String(root.cfg.latitude)
            validator: DoubleValidator { bottom: -89; top: 89; decimals: 6; notation: DoubleValidator.StandardNotation }
            onAccepted: lonField.forceActiveFocus()
          }
          FocusField {
            id: lonField
            width: coordRow.cell
            placeholderText: "Longitude"
            text: String(root.cfg.longitude)
            validator: DoubleValidator { bottom: -180; top: 180; decimals: 6; notation: DoubleValidator.StandardNotation }
            onAccepted: saveLocation.clicked()
          }
          PillButton {
            id: saveLocation
            width: Style.space(70)
            primary: true
            text: "Save"
            onClicked: {
              root.svc.setLocation(cityField.text, latField.text, lonField.text)
              cityField.focus = false; latField.focus = false; lonField.focus = false
              root.editing = false
            }
          }
        }

        // Method
        SectionTitle { title: "Calculation" }
        Item {
          width: parent.width
          implicitHeight: methodPrev.implicitHeight
          IconButton {
            id: methodPrev
            anchors.left: parent.left
            bordered: true
            icon: Model.Icons.chevronLeft
            onClicked: root.svc.cycleMethod(-1)
          }
          PText {
            anchors.centerIn: parent
            text: (Model.METHODS[root.cfg.method] || Model.METHODS.morocco).name
          }
          IconButton {
            anchors.right: parent.right
            bordered: true
            icon: Model.Icons.chevronRight
            onClicked: root.svc.cycleMethod(1)
          }
        }
        SwitchRow { title: "Hanafi Asr (later Asr time)"; key: "hanafi" }
        SwitchRow { title: "Show countdown in the bar"; key: "showLabel" }

        StepperRow {
          title: "Adhan volume"
          value: root.cfg.volume
          low: 0; high: 100; step: 10
          onBump: function(v) { root.svc.setSetting("volume", v) }
        }
        StepperRow {
          title: "Reminder before prayer"
          detail: root.cfg.reminderMinutes === 0 ? "Off" : "minutes"
          value: root.cfg.reminderMinutes
          low: 0; high: 60; step: 5
          onBump: function(v) { root.svc.setSetting("reminderMinutes", v) }
        }

        SectionTitle { title: "Adjust times"; detail: "minutes" }
        Repeater {
          model: Model.PRAYERS
          StepperRow {
            required property string modelData
            title: Model.NAMES[modelData]
            value: root.cfg.offsets[modelData]
            low: -30; high: 30; step: 1
            signed: true
            onBump: function(v) { root.svc.setOffset(modelData, v) }
          }
        }
      }
    }
  }

  readonly property string dayTitle: {
    if (dayOffset === 0) return "Today"
    if (dayOffset === 1) return "Tomorrow"
    if (dayOffset === -1) return "Yesterday"
    var _ = ready ? svc.day : ""
    var d = new Date()
    d.setDate(d.getDate() + dayOffset)
    return d.toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "ddd d MMM")
  }

  // ========================================================== components

  component PText: Text {
    textFormat: Text.PlainText
    color: root.fg
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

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
    property bool highlighted: false
    radius: Style.cornerRadius
    color: Util.alpha(highlighted ? root.accent : root.fg, highlighted ? 0.1 : 0.035)
    border.width: 1
    border.color: Util.alpha(highlighted ? root.accent : root.fg, highlighted ? 0.6 : 0.08)
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
  }

  // Label, optional caption, and a − value + stepper.
  component StepperRow: Item {
    id: stepper
    property string title: ""
    property string detail: ""
    property int value: 0
    property int low: 0
    property int high: 100
    property int step: 1
    property bool signed: false
    signal bump(int value)
    width: parent ? parent.width : 0
    implicitHeight: Math.max(stepperLabels.implicitHeight, stepperControls.implicitHeight)

    function change(delta) {
      stepper.bump(Math.min(stepper.high, Math.max(stepper.low, stepper.value + delta * stepper.step)))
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
        enabled: stepper.value > stepper.low
        opacity: enabled ? 1 : 0.35
        onClicked: stepper.change(-1)
      }
      PText {
        width: Style.space(40)
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        text: (stepper.signed && stepper.value > 0 ? "+" : "") + stepper.value
        font.pixelSize: Style.font.subtitle
        font.bold: true
        WheelHandler {
          onWheel: function(event) { stepper.change(event.angleDelta.y > 0 ? 1 : -1) }
        }
      }
      IconButton {
        icon: Model.Icons.plus
        bordered: true
        enabled: stepper.value < stepper.high
        opacity: enabled ? 1 : 0.35
        onClicked: stepper.change(1)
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
