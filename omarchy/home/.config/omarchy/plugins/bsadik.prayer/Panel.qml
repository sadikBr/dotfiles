import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Bar button plus panel for the Prayer plugin. Every bar gets one of these;
// they are thin views over the single Service.qml instance, which keeps the
// clock and plays the adhan.
//
// The panel has two pages: the times (next prayer, the day's timeline and
// list) and the settings. Everything is sized with Style.space and the font
// tokens, so it follows the shell's font size, and the panel never grows past
// the screen: on a short screen it scrolls.
//
// Keys: Left/Right change day, t back to today, s stops the adhan, Esc leaves
// the settings or closes.
Panel {
  id: root
  moduleName: "bsadik.prayer"
  ipcTarget: "bsadik.prayer.panel"
  // This file answers the target itself, to add the settings page to it.
  manageIpc: false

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
  readonly property string methodName: (Model.METHODS[cfg.method] || Model.METHODS.morocco).name

  // ---------------------------------------------------------------- look

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color muted: Qt.darker(fg, 1.4)
  readonly property color faint: Util.alpha(fg, 0.45)
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
  // On a short screen (a small laptop, a large scale or font) the times page
  // tightens up so all six prayers fit without scrolling.
  readonly property bool compact: panel.availableCardHeight > 0 && panel.availableCardHeight < Style.space(600)
  readonly property int pad: compact ? Style.space(10) : Style.space(14)
  readonly property int radius: Math.max(Style.cornerRadius, 0)

  property bool editing: false
  property string page: "times"
  property int dayOffset: 0

  // ------------------------------------------------------------ bar button

  readonly property string barLabel: {
    if (!ready || !cfg.showLabel) return ""
    if (svc.playing) return Model.NAMES[svc.playingPrayer] || "Adhan"
    return Model.NAMES[svc.next.prayer] + " " + Model.barTime(svc.next.at, svc.untilNext)
  }
  // "far", "near" or "soon": dim, full brightness, then the accent color.
  readonly property string barPhase: ready ? Model.barPhase(svc.untilNext) : "far"

  // Icon first, then the label in the clock's text size, a little dimmer than
  // the clock. BarIconButton only puts its label before the icon.
  WidgetButton {
    id: button
    readonly property string iconText: root.ready && root.svc.playing ? Model.Icons.volume : Model.Icons.mosque
    readonly property color ink: active ? activeColor : root.barPhase === "soon" ? root.accent : foreground
    readonly property real sideMargin: (Style.bar.iconSlot - Style.bar.iconSize) / 2
    anchors.fill: parent
    bar: root.bar
    labelVisible: false
    hasVisualContent: true
    fixedWidth: vertical ? -1 : Style.bar.iconSlot + (prayerLabel.visible ? Math.ceil(prayerLabel.implicitWidth) + Style.space(6) : 0)
    fixedHeight: vertical ? Style.bar.iconSlot : -1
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

    OpticalGlyph {
      id: prayerIcon
      width: Style.bar.iconCanvas
      height: Style.bar.iconCanvas
      x: button.vertical ? (button.width - width) / 2 : button.sideMargin - (width - Style.bar.iconSize) / 2
      y: (button.height - height) / 2
      scale: button.pressScale
      text: button.iconText
      fontFamily: button.fontFamily
      fontSize: Style.bar.iconFont
      paintedSize: Style.bar.iconSize
      color: button.ink
    }

    Text {
      id: prayerLabel
      visible: !button.vertical && root.barLabel !== ""
      textFormat: Text.PlainText
      text: root.barLabel
      x: Math.round(button.sideMargin + Style.bar.iconSize + Style.space(6))
      // Center the figures, not the line box, as the clock does.
      anchors.verticalCenter: parent.verticalCenter
      anchors.verticalCenterOffset: (prayerMetrics.descent - prayerMetrics.ascent + prayerMetrics.tightBoundingRect("0").height) / 2
      font.family: button.fontFamily
      font.pixelSize: button.fontSize
      color: button.ink
      opacity: button.active || root.barPhase !== "far" ? 1 : 0.75
      scale: button.pressScale
      renderType: Text.NativeRendering
    }

    FontMetrics {
      id: prayerMetrics
      font: prayerLabel.font
    }
  }

  onOpenedChanged: if (opened) { dayOffset = 0; page = "times"; editing = false }

  //   omarchy-shell bsadik.prayer.panel open | close | toggle | settings
  ShellIpc {
    target: "bsadik.prayer.panel"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function settings(): void {
      root.open()
      Qt.callLater(function() { root.page = "settings" })
    }
  }

  function changeDay(delta) { dayOffset = Math.max(-30, Math.min(30, dayOffset + delta)) }

  // ----------------------------------------------------------------- panel

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      implicitHeight: pageColumn.implicitHeight
      anchors.fill: parent
      blocked: root.editing

      onMoveRequested: function(dx, dy) { if (dx !== 0 && root.page === "times") root.changeDay(dx) }
      onCloseRequested: {
        if (root.page !== "times") root.page = "times"
        else root.close()
      }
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
        ScrollBar.vertical.policy: pageColumn.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        Binding {
          target: scrollArea.contentItem
          property: "interactive"
          value: pageColumn.implicitHeight > scrollArea.height
        }

        Column {
          id: pageColumn
          width: scrollArea.availableWidth
          spacing: root.pad

          Header { width: parent.width }

          Loader {
            width: parent.width
            active: root.ready
            sourceComponent: root.page === "settings" ? settingsPage : timesPage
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

  // =============================================================== header

  component Header: Item {
    implicitHeight: Math.max(headerLead.implicitHeight, headerLabels.implicitHeight, headerTrail.implicitHeight)

    Item {
      id: headerLead
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      implicitWidth: root.page === "times" ? headerIcon.implicitWidth : backButton.implicitWidth
      implicitHeight: Math.max(headerIcon.implicitHeight, backButton.implicitHeight)

      PText {
        id: headerIcon
        visible: root.page === "times"
        anchors.verticalCenter: parent.verticalCenter
        text: Model.Icons.mosque
        color: root.accent
        font.pixelSize: Style.font.display
        elide: Text.ElideNone
      }
      IconButton {
        id: backButton
        visible: root.page !== "times"
        anchors.verticalCenter: parent.verticalCenter
        icon: Model.Icons.back
        bordered: true
        tooltipText: "Back"
        onClicked: root.page = "times"
      }
    }

    Column {
      id: headerLabels
      anchors.left: headerLead.right
      anchors.leftMargin: Style.space(12)
      anchors.right: headerTrail.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      PText {
        width: parent.width
        text: root.page === "times" ? "Prayer Times" : "Settings"
        font.pixelSize: Style.font.title
        font.bold: true
      }
      PText {
        width: parent.width
        text: (root.cfg.city || "Custom location") + " · " + root.methodName
        color: root.muted
        font.pixelSize: Style.font.caption
      }
    }

    Row {
      id: headerTrail
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)
      visible: root.page === "times" && root.ready

      IconButton {
        icon: root.cfg.notify ? Model.Icons.bell : Model.Icons.bellOff
        opacity: root.cfg.notify ? 1 : 0.55
        tooltipText: root.cfg.notify ? "Notifications on" : "Notifications off"
        onClicked: root.svc.setSetting("notify", !root.cfg.notify)
      }
      IconButton {
        icon: Model.Icons.cog
        tooltipText: "Settings"
        onClicked: root.page = "settings"
      }
    }
  }

  // ============================================================ times page

  Component {
    id: timesPage

    Column {
      spacing: root.pad

      NextCard { width: parent.width }

      DayHeader { width: parent.width }

      TimesList { width: parent.width }
    }
  }

  // The next prayer, a countdown to it, and where today stands between Fajr
  // and Isha. While the adhan plays it says so and offers to stop it.
  component NextCard: Rectangle {
    id: card
    readonly property bool playing: root.svc.playing
    // Empty while a test plays: no prayer's call.
    readonly property string prayer: playing ? root.svc.playingPrayer : root.svc.next.prayer
    readonly property bool tomorrow: !playing && Model.dayKey(new Date(root.svc.next.at)) !== root.svc.day

    implicitHeight: cardColumn.implicitHeight + root.pad * 2
    radius: root.radius
    color: Util.alpha(root.accent, 0.08)
    border.width: 1
    border.color: Util.alpha(root.accent, 0.35)

    Column {
      id: cardColumn
      anchors.fill: parent
      anchors.margins: root.pad
      spacing: root.compact ? Style.space(8) : Style.space(12)

      Item {
        width: parent.width
        implicitHeight: Math.max(nextLabels.implicitHeight, countdown.implicitHeight)

        Column {
          id: nextLabels
          anchors.left: parent.left
          anchors.right: countdown.left
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(2)

          PText {
            width: parent.width
            text: card.playing ? "NOW PLAYING" : (card.tomorrow ? "NEXT · TOMORROW" : "NEXT PRAYER")
            color: root.accent
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: Style.space(1)
          }
          Row {
            width: parent.width
            spacing: Style.space(8)
            PText {
              id: nextName
              text: Model.NAMES[card.prayer] || "Adhan"
              font.pixelSize: Style.font.display
              font.bold: true
              elide: Text.ElideNone
            }
            PText {
              anchors.baseline: nextName.baseline
              width: Math.max(0, parent.width - nextName.width - parent.spacing)
              text: Model.ARABIC[card.prayer] || "الأذان"
              // Arabic text aligns itself right unless told otherwise.
              horizontalAlignment: Text.AlignLeft
              color: root.muted
              font.pixelSize: Style.font.heading
            }
          }
          PText {
            width: parent.width
            text: card.playing ? (card.prayer ? "The call to prayer" : "Test of the adhan") : "at " + Model.hhmm(root.svc.next.at)
            color: root.muted
            font.pixelSize: Style.font.bodySmall
          }
        }

        Column {
          id: countdown
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(2)
          visible: !card.playing

          PText {
            anchors.right: parent.right
            text: Model.clock(root.svc.untilNext)
            font.pixelSize: Math.round(Style.font.display * (root.compact ? 1.15 : 1.35))
            font.bold: true
            elide: Text.ElideNone
          }
          PText {
            anchors.right: parent.right
            text: root.svc.untilNext >= 3600000 ? "hours · min · sec" : "min · sec"
            color: root.muted
            font.pixelSize: Style.font.caption
            elide: Text.ElideNone
          }
        }
      }

      DayTimeline {
        width: parent.width
        visible: !card.playing
      }

      PillButton {
        width: parent.width
        visible: card.playing
        primary: true
        iconText: Model.Icons.stop
        text: "Stop adhan"
        onClicked: root.svc.stopAdhan()
      }
    }
  }

  // Today from Fajr to Isha: one mark per prayer at its time, filled up to
  // now. The marks carry the prayers' icons, so it reads without labels.
  component DayTimeline: Item {
    id: timeline
    readonly property var times: root.svc.today
    readonly property real start: times.fajr
    readonly property real end: times.isha
    readonly property real dot: Style.space(9)
    readonly property real inset: Style.space(10)
    readonly property real span: Math.max(1, width - inset * 2)
    readonly property real nowAt: Model.fraction(root.svc.now, start, end)

    function xFor(ms) { return inset + span * Model.fraction(ms, start, end) }

    implicitHeight: iconRow.height + gap + dot
    // Compact drops the icons; the list below names the marks anyway.
    readonly property real gap: root.compact ? 0 : Style.space(6)

    Item {
      id: iconRow
      width: parent.width
      height: root.compact ? 0 : Style.font.body + Style.space(2)
      visible: !root.compact

      Repeater {
        model: Model.PRAYERS
        PText {
          required property string modelData
          readonly property bool isNext: root.svc.next.prayer === modelData && root.svc.next.at === timeline.times[modelData]
          x: Math.round(timeline.xFor(timeline.times[modelData]) - width / 2)
          width: implicitWidth
          text: Model.Icons[modelData]
          color: isNext ? root.accent : (timeline.times[modelData] <= root.svc.now ? root.fg : root.faint)
          font.pixelSize: Style.font.body
          elide: Text.ElideNone
        }
      }
    }

    Rectangle {
      id: track
      x: timeline.inset
      y: iconRow.height + timeline.gap + (timeline.dot - height) / 2
      width: timeline.span
      height: Style.space(4)
      radius: height / 2
      color: Util.alpha(root.fg, 0.12)

      Rectangle {
        width: parent.width * timeline.nowAt
        height: parent.height
        radius: parent.radius
        color: root.accent
      }
    }

    Repeater {
      model: Model.PRAYERS
      Rectangle {
        required property string modelData
        readonly property bool passed: timeline.times[modelData] <= root.svc.now
        readonly property bool isNext: root.svc.next.prayer === modelData && root.svc.next.at === timeline.times[modelData]
        readonly property real size: isNext ? timeline.dot * 1.3 : timeline.dot
        x: Math.round(timeline.xFor(timeline.times[modelData]) - size / 2)
        y: iconRow.height + timeline.gap + (timeline.dot - size) / 2
        width: size
        height: size
        radius: size / 2
        color: passed ? root.accent : (isNext ? Commons.Color.popups.background : Util.alpha(root.fg, 0.25))
        border.width: isNext ? Math.max(2, Style.space(2)) : 0
        border.color: root.accent
      }
    }
  }

  // ------------------------------------------------------------- day header

  readonly property string dayTitle: {
    if (dayOffset === 0) return "Today"
    if (dayOffset === 1) return "Tomorrow"
    if (dayOffset === -1) return "Yesterday"
    return shownDate.toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "dddd")
  }
  readonly property var shownDate: {
    var _ = ready ? svc.day : ""
    var d = new Date()
    d.setHours(12, 0, 0, 0)
    d.setDate(d.getDate() + dayOffset)
    return d
  }
  readonly property string daySubtitle: shownDate.toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "ddd d MMM")
    + " · " + Model.hijriText(shownDate, cfg.hijriOffset)

  component DayHeader: Item {
    implicitHeight: Math.max(dayPrev.implicitHeight, dayLabels.implicitHeight + Style.space(8))

    IconButton {
      id: dayPrev
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      bordered: true
      icon: Model.Icons.chevronLeft
      tooltipText: "Previous day"
      enabled: root.dayOffset > -30
      onClicked: root.changeDay(-1)
    }

    ClickSurface {
      anchors.left: dayPrev.right
      anchors.right: dayNext.left
      anchors.margins: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      implicitHeight: dayLabels.implicitHeight + Style.space(8)
      enabled: root.dayOffset !== 0
      onClicked: root.dayOffset = 0

      Column {
        id: dayLabels
        anchors.centerIn: parent
        width: parent.width - Style.space(8)
        spacing: Style.space(1)
        PText {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: root.dayTitle
          font.bold: true
        }
        PText {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: root.daySubtitle
          color: root.muted
          font.pixelSize: Style.font.caption
        }
      }
    }

    IconButton {
      id: dayNext
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      bordered: true
      icon: Model.Icons.chevronRight
      tooltipText: "Next day"
      enabled: root.dayOffset < 30
      onClicked: root.changeDay(1)
    }
  }

  // ------------------------------------------------------------- times list

  component TimesList: Rectangle {
    id: list
    readonly property var times: Model.timesFor(root.shownDate, root.cfg)
    // The Arabic names go when the panel is too narrow to keep them clear of
    // the English ones.
    readonly property bool roomy: width >= Style.space(330)

    implicitHeight: listColumn.implicitHeight + Style.space(8)
    radius: root.radius
    color: Util.alpha(root.fg, 0.03)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.08)

    Column {
      id: listColumn
      anchors.fill: parent
      anchors.margins: Style.space(4)

      Repeater {
        model: Model.PRAYERS

        Item {
          id: row
          required property string modelData
          required property int index
          readonly property real at: list.times[modelData]
          readonly property bool hasAdhan: Model.ADHAN_PRAYERS.indexOf(modelData) >= 0
          readonly property bool isNext: root.dayOffset === 0 && root.svc.next.prayer === modelData && root.svc.next.at === at
          readonly property bool passed: root.dayOffset < 0 || (root.dayOffset === 0 && at <= root.svc.now)
          readonly property real dim: passed && !isNext ? 0.45 : 1

          width: listColumn.width
          implicitHeight: Math.max(root.compact ? Style.space(34) : Style.space(42), rowLayout.implicitHeight + Style.space(root.compact ? 6 : 10))

          // Hairline between rows, left out around the highlighted one.
          Rectangle {
            visible: row.index > 0 && !row.isNext && list.nextIndex() !== row.index - 1
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            height: 1
            color: Util.alpha(root.fg, 0.07)
          }

          Rectangle {
            anchors.fill: parent
            visible: row.isNext
            radius: Math.max(0, root.radius - 2)
            color: Util.alpha(root.accent, 0.12)
            border.width: 1
            border.color: Util.alpha(root.accent, 0.5)
          }

          RowLayout {
            id: rowLayout
            anchors.fill: parent
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(4)
            spacing: Style.space(8)

            PText {
              Layout.preferredWidth: Style.space(20)
              horizontalAlignment: Text.AlignHCenter
              text: Model.Icons[row.modelData]
              color: row.isNext ? root.accent : root.muted
              opacity: row.dim
              font.pixelSize: Style.font.subtitle
              elide: Text.ElideNone
            }
            PText {
              Layout.fillWidth: true
              Layout.minimumWidth: Style.space(40)
              text: Model.NAMES[row.modelData]
              font.bold: row.isNext
              opacity: row.dim
            }
            Rectangle {
              visible: row.isNext && !root.svc.playing
              Layout.alignment: Qt.AlignVCenter
              implicitWidth: chipText.implicitWidth + Style.space(12)
              implicitHeight: chipText.implicitHeight + Style.space(4)
              radius: height / 2
              color: Util.alpha(root.accent, 0.18)
              PText {
                id: chipText
                anchors.centerIn: parent
                text: "in " + Model.shortCountdown(root.svc.untilNext)
                color: root.accent
                font.pixelSize: Style.font.caption
                font.bold: true
                elide: Text.ElideNone
              }
            }
            PText {
              visible: list.roomy
              text: Model.ARABIC[row.modelData]
              color: root.muted
              opacity: row.dim
              elide: Text.ElideNone
            }
            PText {
              Layout.preferredWidth: Math.ceil(timeMetrics.advanceWidth) + Style.space(4)
              horizontalAlignment: Text.AlignRight
              text: Model.hhmm(row.at)
              font.pixelSize: Style.font.subtitle
              font.bold: true
              color: row.isNext ? root.accent : root.fg
              opacity: row.dim
              elide: Text.ElideNone
            }
            Item {
              Layout.preferredWidth: bell.implicitWidth
              Layout.preferredHeight: bell.implicitHeight
              IconButton {
                id: bell
                anchors.fill: parent
                visible: row.hasAdhan
                icon: root.cfg.adhan[row.modelData] ? Model.Icons.volume : Model.Icons.bellOff
                opacity: root.cfg.adhan[row.modelData] ? (row.passed && !row.isNext ? 0.6 : 1) : 0.4
                tooltipText: root.cfg.adhan[row.modelData] ? "Adhan on · click to mute" : "Adhan off · click to turn on"
                onClicked: root.svc.toggleAdhan(row.modelData)
              }
            }
          }
        }
      }
    }

    function nextIndex() {
      if (root.dayOffset !== 0) return -1
      return Model.PRAYERS.indexOf(root.svc.next.prayer)
    }

    TextMetrics {
      id: timeMetrics
      font.family: root.fontFamily
      font.pixelSize: Style.font.subtitle
      font.bold: true
      text: "00:00"
    }
  }

  // ========================================================= settings page

  Component {
    id: settingsPage

    Column {
      spacing: Style.space(18)

      // Location
      Section {
        title: "Location"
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
            anchors.verticalCenter: parent.verticalCenter
            primary: true
            text: "Save"
            onClicked: {
              root.svc.setLocation(cityField.text, latField.text, lonField.text)
              cityField.focus = false; latField.focus = false; lonField.focus = false
              root.editing = false
            }
          }
        }
      }

      // Calculation
      Section {
        title: "Calculation"
        ChoiceRow {
          title: "Method"
          value: root.methodName
          onStep: function(d) { root.svc.cycleMethod(d) }
        }
        SwitchRow { title: "Hanafi Asr"; detail: "Later Asr time"; key: "hanafi" }
        StepperRow {
          title: "Hijri date"
          detail: Model.hijriText(new Date(), root.cfg.hijriOffset)
          unit: Math.abs(root.cfg.hijriOffset) === 1 ? "day" : "days"
          valueWidth: Style.space(74)
          value: root.cfg.hijriOffset
          low: -2; high: 2; step: 1
          signed: true
          onBump: function(v) { root.svc.setSetting("hijriOffset", v) }
        }
      }

      // Adhan & reminders
      Section {
        title: "Adhan & reminders"
        SwitchRow { title: "Notifications"; detail: "At each prayer time"; key: "notify" }
        StepperRow {
          title: "Reminder"
          detail: "Before each prayer"
          unit: "min"
          zeroText: "Off"
          value: root.cfg.reminderMinutes
          low: 0; high: 60; step: 5
          onBump: function(v) { root.svc.setSetting("reminderMinutes", v) }
        }
        StepperRow {
          title: "Adhan volume"
          unit: "%"
          value: root.cfg.volume
          low: 0; high: 100; step: 10
          onBump: function(v) { root.svc.setSetting("volume", v) }
        }
        PillButton {
          width: parent.width
          primary: root.svc.playing
          iconText: root.svc.playing ? Model.Icons.stop : Model.Icons.play
          text: root.svc.playing ? "Stop adhan" : "Test adhan"
          onClicked: root.svc.playing ? root.svc.stopAdhan() : root.svc.playAdhan("")
        }
      }

      // Bar
      Section {
        title: "Bar"
        SwitchRow { title: "Next prayer in the bar"; detail: "Its time, then a countdown in the last hour"; key: "showLabel" }
      }

      // Per-prayer offsets
      Section {
        title: "Adjust times"
        detail: "minutes"
        // Two columns when there is room for them.
        Grid {
          id: offsetGrid
          width: parent.width
          columns: width >= Style.space(340) ? 2 : 1
          columnSpacing: Style.space(16)
          rowSpacing: Style.space(10)
          readonly property real cell: (width - columnSpacing * (columns - 1)) / columns

          Repeater {
          model: Model.PRAYERS
          StepperRow {
            required property string modelData
            width: offsetGrid.cell
            valueWidth: Style.space(36)
            title: Model.NAMES[modelData]
            detail: Model.hhmm(root.svc.today[modelData])
            value: root.cfg.offsets[modelData]
            low: -30; high: 30; step: 1
            signed: true
            onBump: function(v) { root.svc.setOffset(modelData, v) }
          }
          }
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
    verticalAlignment: Text.AlignVCenter
  }

  component ClickSurface: CursorSurface {
    id: clickSurface
    signal clicked()
    foreground: root.fg
    hasCursor: clickSurface.enabled && clickArea.containsMouse
    MouseArea {
      id: clickArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: clickSurface.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: if (clickSurface.enabled) clickSurface.clicked()
    }
  }

  // A titled group of settings.
  component Section: Column {
    id: section
    property string title: ""
    property string detail: ""
    default property alias rows: sectionBody.data
    width: parent ? parent.width : 0
    spacing: Style.space(8)

    Item {
      width: parent.width
      implicitHeight: sectionTitleText.implicitHeight

      PanelSectionHeader {
        id: sectionTitleText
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
      }
    }

    Column {
      id: sectionBody
      width: parent.width
      spacing: Style.space(10)
    }
  }

  component PillButton: Button {
    property bool primary: false
    foreground: primary ? root.accent : root.fg
    fontFamily: root.fontFamily
    fontSize: Style.font.bodySmall
    iconSize: Style.font.body
    horizontalPadding: Style.space(12)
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
    opacity: enabled ? 1 : 0.35
  }

  component FocusField: TextField {
    foreground: root.fg
    placeholderTextColor: root.faint
    font.family: root.fontFamily
    onActiveFocusChanged: root.editing = activeFocus
    Keys.onEscapePressed: function(event) { focus = false; root.editing = false; event.accepted = true }
  }

  // Title and caption on the left, whatever control on the right.
  component LabeledRow: Item {
    id: labeled
    property string title: ""
    property string detail: ""
    property Item control: null
    width: parent ? parent.width : 0
    implicitHeight: Math.max(labeledText.implicitHeight, control ? control.implicitHeight : 0)

    Column {
      id: labeledText
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.rightMargin: (labeled.control ? labeled.control.width : 0) + Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(1)
      PText { width: parent.width; text: labeled.title }
      PText {
        width: parent.width
        visible: labeled.detail !== ""
        text: labeled.detail
        color: root.muted
        font.pixelSize: Style.font.caption
      }
    }
  }

  // − value + with an optional unit; the wheel steps it too.
  component StepperRow: LabeledRow {
    id: stepper
    property int value: 0
    property int low: 0
    property int high: 100
    property int step: 1
    property bool signed: false
    property string unit: ""
    // Shown for 0 instead of the number, e.g. "Off".
    property string zeroText: ""
    property real valueWidth: Style.space(62)
    signal bump(int value)
    control: stepperControls

    function change(delta) {
      stepper.bump(Math.min(stepper.high, Math.max(stepper.low, stepper.value + delta * stepper.step)))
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
        onClicked: stepper.change(-1)
      }
      PText {
        width: stepper.valueWidth
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        text: stepper.zeroText !== "" && stepper.value === 0 ? stepper.zeroText
          : (stepper.signed && stepper.value > 0 ? "+" : "") + stepper.value
            + (stepper.unit === "%" ? "%" : stepper.unit !== "" ? " " + stepper.unit : "")
        font.bold: true
        elide: Text.ElideNone
      }
      IconButton {
        icon: Model.Icons.plus
        bordered: true
        enabled: stepper.value < stepper.high
        onClicked: stepper.change(1)
      }
    }

    WheelHandler {
      property real travelled: 0
      onWheel: function(event) {
        travelled += event.angleDelta.y
        if (Math.abs(travelled) < 120) return
        stepper.change(travelled > 0 ? 1 : -1)
        travelled = 0
      }
    }
  }

  // ‹ value › for a choice from a list.
  component ChoiceRow: Item {
    id: choice
    property string title: ""
    property string value: ""
    signal step(int direction)
    width: parent ? parent.width : 0
    implicitHeight: Math.max(choicePrev.implicitHeight, choiceValue.implicitHeight)

    PText {
      id: choiceTitle
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: choice.title
      elide: Text.ElideNone
    }
    IconButton {
      id: choicePrev
      anchors.left: choiceTitle.right
      anchors.leftMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      bordered: true
      icon: Model.Icons.chevronLeft
      onClicked: choice.step(-1)
    }
    PText {
      id: choiceValue
      anchors.left: choicePrev.right
      anchors.right: choiceNext.left
      anchors.margins: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      horizontalAlignment: Text.AlignHCenter
      text: choice.value
      font.bold: true
    }
    IconButton {
      id: choiceNext
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      bordered: true
      icon: Model.Icons.chevronRight
      onClicked: choice.step(1)
    }
  }

  component SwitchRow: LabeledRow {
    id: switchRow
    property string key: ""
    control: toggle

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
