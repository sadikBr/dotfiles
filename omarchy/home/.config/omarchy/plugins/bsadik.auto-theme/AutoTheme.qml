import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Light theme by day, dark theme by night, with a panel to set it all up.
//
// Bar icon: left click opens the panel, right click switches theme by hand,
// middle click turns the schedule off or on. In the panel, arrow keys (or
// h/j/k/l) move and adjust, Enter or Space activates, Esc closes.
//
//   omarchy-shell bsadik.auto-theme toggle | open | close   the panel
//   omarchy-shell bsadik.auto-theme flip                    switch theme by hand
//   omarchy-shell bsadik.auto-theme auto on|off
//   omarchy-shell bsadik.auto-theme status
//
// Everything set in the panel is saved to ~/.config/omarchy/auto-theme.json.
// The `light`, `dark`, `lightAt` and `darkAt` keys on this widget's entry in
// shell.json are only the defaults used until that file exists.
//
// "Follow the sun" switches at sunrise and sunset, worked out for the first
// city of the World Clock widget; the two time steppers then set how long
// before or after.
Panel {
  id: root
  moduleName: "bsadik.auto-theme"
  ipcTarget: "bsadik.auto-theme"
  // Off so this file can own the one IPC handler the target allows.
  manageIpc: false

  // ---- Configuration (auto-theme.json) ----
  property bool auto: true
  property int lightAt: Model.parseTime(setting("lightAt", "07:00"), 7 * 60)
  property int darkAt: Model.parseTime(setting("darkAt", "19:00"), 19 * 60)
  property string lightTheme: String(setting("light", "azure"))
  property string darkTheme: String(setting("dark", "azure-dark"))
  // Turn the night light on with the dark theme and off with the light one.
  property bool nightlightAuto: false
  // Switch at sunrise and sunset instead of at the fixed times, each shifted
  // by an offset in minutes (negative is earlier).
  property bool followSun: false
  property int lightOffset: 0
  property int darkOffset: 0
  // How warm the night light is, in kelvin (lower is warmer).
  property int warmth: 4000
  property bool configLoaded: false

  // ---- State ----
  // The theme Omarchy has applied, as its folder name ("azure-dark").
  property string currentTheme: ""
  property bool themeLoaded: false
  // A switch this widget asked for that hasn't landed yet, and the one to make
  // after it when another was asked for meanwhile. Switches run one at a time:
  // two at once finish in no particular order.
  property string wantedTheme: ""
  property string queuedTheme: ""
  // What the bar and the panel show: the theme on its way, else the one on.
  readonly property string shownTheme: wantedTheme !== "" ? wantedTheme : currentTheme
  // The stretch of the schedule already acted on (see Model.periodKey). Kept
  // in a file so a manual choice survives shell restarts and is shared by the
  // copies of this widget on other monitors.
  property string handled: ""
  property bool stateLoaded: false
  property bool nightlight: false
  property bool nightlightKnown: false
  // Whether the night light was last left on, kept with the state so it can be
  // put back after a reboot (hyprsunset starts neutral). Null until known.
  property var savedNightlight: null
  property bool nightlightRestored: false
  property var themes: []
  // Home, from the first World Clock city that has coordinates; null if none.
  property var location: null
  // Today's sunrise and sunset there, as minutes of the day; null if unknown.
  property var sun: null
  readonly property bool sunActive: followSun && sun !== null
  // The times in force: the sun's when following it, the fixed ones otherwise.
  readonly property int dayStart: sunActive ? Model.stepTime(sun.rise, lightOffset) : lightAt
  readonly property int nightStart: sunActive ? Model.stepTime(sun.set, darkOffset) : darkAt

  // Refreshed every tick so the countdown stays current.
  property string period: "light"
  property int minutesLeft: 0

  readonly property string home: Quickshell.env("HOME")
  readonly property string switchScript: decodeURIComponent(String(Qt.resolvedUrl("switch-theme.sh")).replace(/^file:\/\//, ""))
  readonly property string configPath: home + "/.config/omarchy/auto-theme.json"
  readonly property string stateDir: home + "/.local/state/omarchy"
  readonly property string statePath: stateDir + "/auto-theme.json"

  readonly property bool showsDark: shownTheme === darkTheme
  readonly property bool showsLight: shownTheme === lightTheme
  readonly property var lightChoices: Model.themeChoices(themes, "light", lightTheme)
  readonly property var darkChoices: Model.themeChoices(themes, "dark", darkTheme)
  // Minutes each press of a time stepper moves it.
  readonly property int timeStep: 15

  readonly property string statusLine: !auto
    ? "Schedule off"
    : (period === "light" ? "Light until " + Model.formatTime(nightStart) : "Dark until " + Model.formatTime(dayStart))
      + " · " + Model.formatWait(minutesLeft)

  // ---- Pages and the keyboard cursor ----
  // The panel shows the themes and the schedule; the gear opens the settings.
  property string page: "main"
  readonly property var rows: page === "main"
    ? ["light", "dark", "auto", "nightlight", "warmth"]
    : ["sun", "lightAt", "darkAt", "nightlightAuto"]
  property int cursor: 0
  property bool cursorActive: false
  onPageChanged: { cursor = 0; cursorActive = false }

  function cursorOn(row) { return cursorActive && rows[cursor] === row }
  function pointAt(row) {
    var index = rows.indexOf(row)
    if (index === -1) return
    cursor = index
    cursorActive = true
  }

  function moveCursor(dx, dy) {
    if (!cursorActive) { cursorActive = true; return }
    if (dy !== 0) cursor = Math.max(0, Math.min(rows.length - 1, cursor + dy))
    else if (dx !== 0) adjust(rows[cursor], dx)
  }

  // Left/right on a row.
  function adjust(row, direction) {
    if (row === "light") chooseTheme("light", Model.cycle(lightChoices, lightTheme, direction))
    else if (row === "dark") chooseTheme("dark", Model.cycle(darkChoices, darkTheme, direction))
    else if (row === "lightAt") stepStart("light", direction)
    else if (row === "darkAt") stepStart("dark", direction)
    // Right is warmer, which is fewer kelvin.
    else if (row === "warmth") setWarmth(warmth - direction * Model.WARMTH_STEP)
  }

  // Enter/Space on a row.
  function activate() {
    if (!cursorActive) return
    var row = rows[cursor]
    if (row === "light") switchByHand(lightTheme)
    else if (row === "dark") switchByHand(darkTheme)
    else if (row === "auto") setAuto(!auto)
    else if (row === "sun") setFollowSun(!followSun)
    else if (row === "nightlightAuto") setNightlightAuto(!nightlightAuto)
    else if (row === "nightlight") setNightlight(!nightlight)
  }

  // ---- Acting ----

  // One bar exists per monitor; only the first copy of the widget acts.
  function isPrimary() {
    if (!bar || typeof bar.moduleWidgets !== "function") return true
    var copies = bar.moduleWidgets(moduleName)
    return copies.length === 0 || copies[0] === root
  }

  // Both files are written whole and swapped into place, so a reader never
  // sees half of one.
  function saveState() {
    // Before the file is read, writing it would drop what it holds.
    if (!stateLoaded) return
    var data = { handled: root.handled }
    if (root.savedNightlight !== null) data.nightlight = root.savedNightlight
    stateFile.setText(JSON.stringify(data) + "\n")
  }

  function saveConfig() {
    configFile.setText(JSON.stringify({
      auto: root.auto,
      lightAt: Model.formatTime(root.lightAt),
      darkAt: Model.formatTime(root.darkAt),
      light: root.lightTheme,
      dark: root.darkTheme,
      nightlight: root.nightlightAuto,
      followSun: root.followSun,
      lightOffset: root.lightOffset,
      darkOffset: root.darkOffset,
      warmth: root.warmth
    }, null, 2) + "\n")
  }

  // Edits are saved, and the schedule re-read, a moment after the last one, so
  // stepping a time across "now" doesn't switch theme on every press.
  function edited() { settle.restart() }

  function applyTheme(name) {
    if (!Model.isThemeName(name) || name === shownTheme) return
    wantedTheme = name
    if (switcher.running) queuedTheme = name
    else startSwitch(name)
  }

  function startSwitch(name) {
    switcher.target = name
    switcher.command = ["env", "-u", "MALLOC_CONF", "bash", "-l", root.switchScript, name]
    switcher.running = true
  }

  function switchFinished(name, ok) {
    // Omarchy wrote theme.name before returning; take it now rather than wait
    // for the file watcher, so the icon doesn't flick back for a moment.
    if (ok) currentTheme = name
    var next = queuedTheme
    queuedTheme = ""
    if (next !== "" && next !== currentTheme) {
      startSwitch(next)
      return
    }
    // A theme picked in the panel for the half showing waits for the pick
    // to settle; keep showing it meanwhile.
    wantedTheme = pendingTheme
    themeFile.reload()
  }

  // A switch made by hand holds until the schedule's next switch, even when
  // the schedule hadn't dealt with this stretch of the day yet.
  function markHandled() {
    if (!auto || !configLoaded || !stateLoaded) return
    var key = Model.periodKey(new Date(), dayStart, nightStart)
    if (key === handled) return
    handled = key
    saveState()
  }

  function switchByHand(name) {
    markHandled()
    applyTheme(name)
  }

  function tick() {
    var now = new Date()
    sun = location ? Model.sunTimes(now, location.lat, location.lon) : null
    period = Model.period(now.getHours() * 60 + now.getMinutes(), dayStart, nightStart)
    minutesLeft = Model.minutesToNextSwitch(now, dayStart, nightStart)
    if (!configLoaded || !stateLoaded || !themeLoaded || settle.running) return
    if (!auto || !isPrimary()) return

    var key = Model.periodKey(now, dayStart, nightStart)
    if (key === handled) return
    handled = key
    saveState()
    applyTheme(period === "dark" ? darkTheme : lightTheme)
    if (nightlightAuto) setNightlight(period === "dark")
  }

  // Switch by hand. The current stretch is already marked handled, so the
  // schedule leaves this alone until its next switch.
  function flipTheme() {
    switchByHand(Model.flipTarget(shownTheme, lightTheme, darkTheme, themes))
  }

  function setAuto(value) {
    if (auto === value) return
    auto = value
    // Turning it on applies the schedule straight away.
    if (value) handled = ""
    edited()
  }

  // Step when the day or the night starts: the fixed time, or the offset from
  // sunrise or sunset when following the sun.
  function stepStart(which, direction) {
    var delta = direction * timeStep
    if (sunActive) {
      if (which === "light") lightOffset = Model.clampOffset(lightOffset + delta, lightOffset)
      else darkOffset = Model.clampOffset(darkOffset + delta, darkOffset)
    } else if (which === "light") {
      lightAt = Model.stepTime(lightAt, delta)
    } else {
      darkAt = Model.stepTime(darkAt, delta)
    }
    edited()
  }

  function setFollowSun(value) {
    // Nothing to follow without a place.
    if (value && location === null) return
    followSun = value
    edited()
  }

  // Picking a different theme for the half of the day that is showing now
  // switches to it once the choice settles.
  property string pendingTheme: ""
  function chooseTheme(mode, name) {
    if (!Model.isThemeName(name)) return
    var showing = mode === "light" ? showsLight : showsDark
    if (mode === "light") lightTheme = name
    else darkTheme = name
    // Show it as on its way at once; the switch waits for the choice to settle.
    if (showing) {
      pendingTheme = name
      wantedTheme = name
    }
    edited()
  }

  function setNightlightAuto(value) {
    nightlightAuto = value
    if (value && auto) setNightlight(period === "dark")
    edited()
  }

  // After a reboot hyprsunset starts neutral. With the night light following
  // the schedule, put back how it was last left, once, as soon as both the
  // saved state and the real one are known. Later, a change made elsewhere
  // (a keybinding, the Omarchy menu) is taken as the user's and remembered.
  function nightlightProbed(enabled) {
    nightlight = enabled
    nightlightKnown = true
    if (!stateLoaded || !configLoaded) return
    if (!nightlightRestored) {
      nightlightRestored = true
      if (isPrimary() && auto && nightlightAuto && savedNightlight !== null && savedNightlight !== enabled) {
        setNightlight(savedNightlight)
        return
      }
    }
    if (savedNightlight !== enabled && !nightlightSettle.running) {
      savedNightlight = enabled
      saveState()
    }
  }

  // Omarchy's own night light is one fixed warmth, so turning it on sets the
  // chosen temperature directly and then has the service re-read it, which
  // keeps the bar's indicator and `omarchy toggle nightlight` in step.
  function setNightlight(value) {
    if (!bar) return
    nightlight = value
    if (savedNightlight !== value) {
      savedNightlight = value
      saveState()
    }
    if (value) {
      bar.run("pgrep -x hyprsunset >/dev/null || { setsid uwsm-app -- hyprsunset >/dev/null 2>&1 & sleep 1; }; "
        + "hyprctl hyprsunset temperature " + Number(root.warmth) + " >/dev/null; omarchy-shell -q nightlight refresh")
    } else {
      bar.run("omarchy-shell -q nightlight disable")
    }
    nightlightSettle.restart()
  }

  function setWarmth(kelvin) {
    var next = Model.clampWarmth(kelvin, warmth)
    if (next === warmth) return
    warmth = next
    // Show it straight away when the night light is on.
    if (nightlight) setNightlight(true)
    edited()
  }

  onOpenedChanged: {
    if (!opened) return
    page = "main"
    cursorActive = false
    cursor = 0
    tick()
    nightlightProbe.running = true
    themeProbe.running = true
  }

  Timer {
    id: settle
    interval: 700
    onTriggered: {
      root.saveConfig()
      if (root.pendingTheme !== "") {
        var name = root.pendingTheme
        root.pendingTheme = ""
        // wantedTheme already names it, which applyTheme would take for done.
        root.wantedTheme = ""
        root.applyTheme(name)
      }
      root.tick()
    }
  }

  // Also catches waking from sleep: the first tick after resume sees the new
  // stretch and switches.
  Timer {
    interval: 30000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.tick()
  }

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      // Mid-edit, what is on disk is older than what is on screen.
      if (settle.running) return
      var config = Model.parseConfig(text(), {
        auto: root.auto, lightAt: root.lightAt, darkAt: root.darkAt,
        light: root.lightTheme, dark: root.darkTheme, nightlight: root.nightlightAuto,
        followSun: root.followSun, lightOffset: root.lightOffset, darkOffset: root.darkOffset,
        warmth: root.warmth
      })
      root.auto = config.auto
      root.lightAt = config.lightAt
      root.darkAt = config.darkAt
      root.lightTheme = config.light
      root.darkTheme = config.dark
      root.nightlightAuto = config.nightlight
      root.followSun = config.followSun
      root.lightOffset = config.lightOffset
      root.darkOffset = config.darkOffset
      root.warmth = config.warmth
      root.configLoaded = true
      root.tick()
      root.restoreNightlightWhenReady()
    }
    // No file yet: first run, on the defaults.
    onLoadFailed: {
      root.configLoaded = true
      root.tick()
      root.restoreNightlightWhenReady()
    }
  }

  FileView {
    id: stateFile
    path: root.statePath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      // An unreadable file keeps what is known rather than starting over.
      var state = Model.parseState(text())
      if (state) {
        root.handled = state.handled
        if (state.nightlight !== null) root.savedNightlight = state.nightlight
      }
      root.stateLoaded = true
      root.tick()
      root.restoreNightlightWhenReady()
    }
    onLoadFailed: {
      root.stateLoaded = true
      root.tick()
      root.restoreNightlightWhenReady()
    }
  }

  FileView {
    id: themeFile
    path: root.stateDir + "/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      // Mid-switch Omarchy rewrites it; the switch's end reads it again.
      var name = String(text() || "").trim()
      if (name !== "" || !switcher.running) root.currentTheme = name
      root.themeLoaded = true
      root.tick()
    }
    onLoadFailed: {
      root.themeLoaded = true
      root.tick()
    }
  }

  // The World Clock keeps its cities, with coordinates, on its entry in
  // shell.json; the first of them is taken as home.
  FileView {
    path: root.home + "/.config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.location = Model.findLocation(text())
      root.tick()
    }
    onLoadFailed: root.location = null
  }

  // Installed themes with their mode, resolved the way Omarchy does it (the
  // `mode` key, the older `theme_type` key or light.mode marker, else the
  // background's brightness). A user theme folder may hold only a few override
  // files over the stock theme of the same name, so either may say.
  Process {
    id: themeProbe
    running: true
    command: ["env", "-u", "MALLOC_CONF", "bash", "-lc",
      "user=\"$HOME/.config/omarchy/themes\"; stock=\"${OMARCHY_PATH:-/usr/share/omarchy}/themes\"; "
      + "for dir in \"$user\"/*/ \"$stock\"/*/; do [ -d \"$dir\" ] || continue; dir=${dir%/}; name=${dir##*/}; "
      + "colors=\"$user/$name/colors.toml\"; [ -f \"$colors\" ] || colors=\"$stock/$name/colors.toml\"; "
      + "mode=dark; if [ -f \"$user/$name/light.mode\" ] || [ -f \"$stock/$name/light.mode\" ]; then mode=light; "
      + "elif [ -f \"$colors\" ] && [ \"$(omarchy-theme-color --file \"$colors\" mode 2>/dev/null)\" = light ]; then mode=light; fi; "
      + "preview=; for p in \"$user/$name/preview.png\" \"$stock/$name/preview.png\" \"$user/$name/preview.jpg\" \"$stock/$name/preview.jpg\"; do "
      + "[ -f \"$p\" ] && { preview=$p; break; }; done; "
      + "printf '%s\\t%s\\t%s\\n' \"$name\" \"$mode\" \"$preview\"; done"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var found = Model.parseThemes(text)
        if (found.length > 0) root.themes = found
      }
    }
  }

  Process {
    id: nightlightProbe
    running: true
    command: ["omarchy-shell", "nightlight", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var enabled
        try {
          enabled = JSON.parse(text || "{}").enabled === true
        } catch (e) {
          return
        }
        root.nightlightProbed(enabled)
      }
    }
  }

  function restoreNightlightWhenReady() {
    if (nightlightKnown && !nightlightRestored) nightlightProbed(nightlight)
  }

  // Switches the theme, one at a time (see switch-theme.sh).
  Process {
    id: switcher
    property string target: ""
    onExited: function(exitCode) { root.switchFinished(switcher.target, exitCode === 0) }
  }

  // The night light takes a moment to report its new state.
  Timer {
    id: nightlightSettle
    interval: 1500
    onTriggered: nightlightProbe.running = true
  }

  ShellIpc {
    target: "bsadik.auto-theme"

    function open(): void { root.open() }
    function close(): void { root.close() }
    function settings(): void {
      root.open()
      Qt.callLater(function() { root.page = "settings" })
    }
    function toggle(): void { root.toggle() }
    function flip(): void { root.flipTheme() }
    function auto(value: string): string {
      root.setAuto(value !== "off")
      return root.auto ? "on" : "off"
    }
    function status(): string {
      return JSON.stringify({
        auto: root.auto, theme: root.currentTheme, period: root.period,
        light: root.lightTheme, dark: root.darkTheme,
        lightAt: Model.formatTime(root.dayStart), darkAt: Model.formatTime(root.nightStart),
        followSun: root.followSun, location: root.location ? root.location.name : "",
        sunrise: root.sun ? Model.formatTime(root.sun.rise) : "", sunset: root.sun ? Model.formatTime(root.sun.set) : "",
        lightOffset: root.lightOffset, darkOffset: root.darkOffset,
        nightlightWithDark: root.nightlightAuto, nightlight: root.nightlight, warmth: root.warmth,
        handled: root.handled, minutesToNextSwitch: root.minutesLeft,
        switching: root.wantedTheme
      })
    }
  }


  // ================================================================== look

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color muted: Qt.darker(fg, 1.4)
  readonly property color faint: Util.alpha(fg, 0.45)
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
  // On a short screen the panel tightens up rather than scroll.
  readonly property bool compact: panel.availableCardHeight > 0 && panel.availableCardHeight < Style.space(560)
  readonly property int pad: compact ? Style.space(10) : Style.space(14)

  readonly property var icons: ({
    sun: String.fromCodePoint(0xF05A8),
    moon: String.fromCodePoint(0xF0594),
    mixed: String.fromCodePoint(0xF0510),
    gear: String.fromCodePoint(0xF0493),
    back: String.fromCodePoint(0xF004D),
    left: String.fromCodePoint(0xF0141),
    right: String.fromCodePoint(0xF0142),
    minus: String.fromCodePoint(0xF0374),
    plus: String.fromCodePoint(0xF0415),
    clock: String.fromCodePoint(0xF0954),
    bulb: String.fromCodePoint(0xF0335),
    palette: String.fromCodePoint(0xF03D8)
  })
  readonly property string modeIcon: showsDark ? icons.moon : (showsLight ? icons.sun : icons.mixed)

  // ============================================================ bar button

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // Sun on the light theme, moon on the dark one, half-and-half on any other.
    text: root.modeIcon
    slotSize: Style.bar.statusSlot
    dimmed: !root.auto
    tooltipText: root.opened ? "" : "Auto theme: " + root.statusLine
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.flipTheme()
      else if (mouseButton === Qt.MiddleButton) root.setAuto(!root.auto)
      else root.toggle()
    }
  }

  // ================================================================= panel

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      implicitHeight: pageColumn.implicitHeight
      anchors.fill: parent
      onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
      onActivateRequested: root.activate()
      onCloseRequested: {
        if (root.page !== "main") root.page = "main"
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: scroller
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: pageColumn.implicitHeight
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: pageColumn
          // A pixel in from the edges: at fractional display scales the popup's
          // clip otherwise shaves the left border off the first control in a row.
          x: 1
          width: scroller.width - 2
          spacing: root.pad

          Header { width: parent.width }

          Loader {
            width: parent.width
            sourceComponent: root.page === "settings" ? settingsPage : mainPage
          }
        }
      }
    }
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
        text: root.modeIcon
        color: root.accent
        font.pixelSize: Style.font.display
        elide: Text.ElideNone
      }
      IconButton {
        id: backButton
        visible: root.page !== "main"
        anchors.verticalCenter: parent.verticalCenter
        icon: root.icons.back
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
        text: root.page === "main" ? "Auto theme" : "Schedule settings"
        font.pixelSize: Style.font.title
        font.bold: true
      }
      PText {
        width: parent.width
        text: root.statusLine
        color: root.muted
        font.pixelSize: Style.font.caption
      }
    }

    IconButton {
      id: gearButton
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      visible: root.page === "main"
      icon: root.icons.gear
      tooltipText: "Schedule settings"
      onClicked: root.page = "settings"
    }
  }

  // ============================================================= main page

  Component {
    id: mainPage

    Column {
      spacing: root.pad

      Row {
        id: tiles
        width: parent.width
        spacing: Style.space(10)
        readonly property real cell: (width - spacing) / 2

        ThemeTile { width: tiles.cell; mode: "light" }
        ThemeTile { width: tiles.cell; mode: "dark" }
      }

      ScheduleCard { width: parent.width }

      NightlightCard { width: parent.width }
    }
  }

  // One half of the day: the theme's preview (click to switch to it now),
  // and ‹ › to pick which theme that half uses.
  component ThemeTile: Rectangle {
    id: tile
    property string mode: "light"
    readonly property bool isLight: mode === "light"
    readonly property string theme: isLight ? root.lightTheme : root.darkTheme
    readonly property bool on: isLight ? root.showsLight : root.showsDark
    readonly property bool cursor: root.cursorOn(mode)
    readonly property string preview: Model.themePreview(root.themes, theme)

    implicitHeight: previewBox.height + footer.implicitHeight + Style.space(16)
    color: Util.alpha(root.fg, tileHover.hovered ? 0.06 : 0.03)
    border.width: on || cursor ? Math.max(2, Style.space(2)) : 1
    border.color: on ? root.accent : (cursor ? root.fg : Util.alpha(root.fg, 0.12))
    radius: Style.cornerRadius

    HoverHandler {
      id: tileHover
      onHoveredChanged: if (hovered) root.pointAt(tile.mode)
    }

    Item {
      id: previewBox
      x: Style.space(6)
      y: Style.space(6)
      width: parent.width - Style.space(12)
      height: Math.round(width * (root.compact ? 0.45 : 0.58))
      clip: true

      Rectangle {
        anchors.fill: parent
        color: tile.isLight ? "#eef3f8" : "#16202b"
        visible: previewImage.status !== Image.Ready
        PText {
          anchors.centerIn: parent
          text: tile.isLight ? root.icons.sun : root.icons.moon
          color: tile.isLight ? "#2a3440" : "#d8e1ea"
          font.pixelSize: Style.font.display
          elide: Text.ElideNone
        }
      }

      Image {
        id: previewImage
        anchors.fill: parent
        source: tile.preview !== "" ? "file://" + tile.preview : ""
        sourceSize.width: Math.ceil(width * 2)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
        mipmap: true
      }

      // "On now", over the preview's corner.
      Rectangle {
        visible: tile.on
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(6)
        implicitWidth: onText.implicitWidth + Style.space(12)
        implicitHeight: onText.implicitHeight + Style.space(4)
        radius: height / 2
        color: root.accent
        PText {
          id: onText
          anchors.centerIn: parent
          text: root.switching ? "SWITCHING" : "ON"
          color: Commons.Color.popups.background
          font.pixelSize: Style.font.caption
          font.bold: true
          elide: Text.ElideNone
        }
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: tile.on ? Qt.ArrowCursor : Qt.PointingHandCursor
        onClicked: root.switchByHand(tile.theme)
      }
    }

    Item {
      id: footer
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: previewBox.bottom
      anchors.topMargin: Style.space(4)
      anchors.leftMargin: Style.space(4)
      anchors.rightMargin: Style.space(4)
      implicitHeight: Math.max(prevTheme.implicitHeight, footerLabels.implicitHeight)

      IconButton {
        id: prevTheme
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        icon: root.icons.left
        tooltipText: "Previous " + (tile.isLight ? "light" : "dark") + " theme"
        onClicked: root.adjust(tile.mode, -1)
      }
      Column {
        id: footerLabels
        anchors.left: prevTheme.right
        anchors.right: nextTheme.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(1)
        PText {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: (tile.isLight ? root.icons.sun + "  DAY" : root.icons.moon + "  NIGHT")
          color: tile.on ? root.accent : root.muted
          font.pixelSize: Style.font.caption
          font.bold: true
        }
        PText {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: Model.themeLabel(tile.theme)
          font.bold: true
        }
      }
      IconButton {
        id: nextTheme
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        icon: root.icons.right
        tooltipText: "Next " + (tile.isLight ? "light" : "dark") + " theme"
        onClicked: root.adjust(tile.mode, 1)
      }
    }
  }
  readonly property bool switching: wantedTheme !== "" && wantedTheme !== currentTheme

  // The schedule: on or off, and a bar of the whole day with the light and
  // dark stretches and where now falls on it.
  component ScheduleCard: Card {
    id: schedule
    cursor: root.cursorOn("auto")

    Column {
      width: parent.width
      spacing: Style.space(12)

      Item {
        width: parent.width
        implicitHeight: Math.max(scheduleLabels.implicitHeight, scheduleSwitch.implicitHeight)

        Column {
          id: scheduleLabels
          anchors.left: parent.left
          anchors.right: scheduleSwitch.left
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(1)
          PText { width: parent.width; text: "Switch by itself"; font.bold: true }
          PText {
            width: parent.width
            text: !root.auto ? "Off · the theme stays as you leave it"
              : root.sunActive ? "At sunrise and sunset" + (root.location && root.location.name ? " in " + root.location.name : "")
              : "At set times"
            color: root.muted
            font.pixelSize: Style.font.caption
          }
        }
        ToggleSwitch {
          id: scheduleSwitch
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          checked: root.auto
          foreground: root.fg
          onToggled: root.setAuto(!root.auto)
        }
      }

      DayBar {
        width: parent.width
        opacity: root.auto ? 1 : 0.45
      }
    }
  }

  component DayBar: Item {
    id: dayBar
    readonly property real inset: Style.space(2)
    readonly property real span: width - inset * 2
    readonly property real barHeight: Style.space(root.compact ? 8 : 12)
    readonly property real dayX: inset + span * Model.dayFraction(root.dayStart)
    readonly property real nightX: inset + span * Model.dayFraction(root.nightStart)
    readonly property real nowMinutes: {
      var _ = root.minutesLeft
      var d = new Date()
      return d.getHours() * 60 + d.getMinutes()
    }
    readonly property real nowX: inset + span * Model.dayFraction(nowMinutes)

    implicitHeight: bar.height + Style.space(6) + marks.implicitHeight

    // Night across the whole day, with the day stretch drawn over it; when the
    // day wraps past midnight it is two pieces.
    Rectangle {
      id: bar
      x: dayBar.inset
      width: dayBar.span
      height: dayBar.barHeight
      radius: Style.cornerRadius > 0 ? height / 2 : 0
      color: Util.alpha(root.fg, 0.16)
      clip: true

      Rectangle {
        readonly property bool wraps: root.dayStart > root.nightStart
        x: wraps ? 0 : dayBar.dayX - dayBar.inset
        width: wraps ? dayBar.nightX - dayBar.inset : dayBar.nightX - dayBar.dayX
        height: parent.height
        color: Util.alpha(root.accent, 0.55)
      }
      Rectangle {
        visible: root.dayStart > root.nightStart
        x: dayBar.dayX - dayBar.inset
        width: dayBar.span - x
        height: parent.height
        color: Util.alpha(root.accent, 0.55)
      }
    }

    // Now: a tick through the bar.
    Rectangle {
      x: Math.round(dayBar.nowX - width / 2)
      y: -Style.space(3)
      width: Math.max(2, Style.space(3))
      height: bar.height + Style.space(6)
      radius: width / 2
      color: root.fg
    }

    Item {
      id: marks
      anchors.top: bar.bottom
      anchors.topMargin: Style.space(6)
      width: parent.width
      implicitHeight: dayMark.implicitHeight

      Mark {
        id: dayMark
        at: dayBar.dayX
        text: root.icons.sun + " " + Model.formatTime(root.dayStart)
      }
      Mark {
        at: dayBar.nightX
        text: root.icons.moon + " " + Model.formatTime(root.nightStart)
      }
    }
  }

  // A label centred under a point of the day bar, kept inside it.
  component Mark: PText {
    property real at: 0
    x: Math.max(0, Math.min((parent ? parent.width : 0) - width, at - width / 2))
    width: implicitWidth
    color: root.muted
    font.pixelSize: Style.font.caption
    font.bold: true
    elide: Text.ElideNone
  }

  // The night light, and how warm it is.
  component NightlightCard: Card {
    cursor: root.cursorOn("nightlight") || root.cursorOn("warmth")

    Column {
      width: parent.width
      spacing: Style.space(10)

      Item {
        width: parent.width
        implicitHeight: Math.max(nlLabels.implicitHeight, nlSwitch.implicitHeight)

        HoverHandler { onHoveredChanged: if (hovered) root.pointAt("nightlight") }

        PText {
          id: nlIcon
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: root.icons.bulb
          color: root.nightlight ? root.accent : root.muted
          font.pixelSize: Style.font.heading
          elide: Text.ElideNone
        }
        Column {
          id: nlLabels
          anchors.left: nlIcon.right
          anchors.leftMargin: Style.space(10)
          anchors.right: nlSwitch.left
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(1)
          PText { width: parent.width; text: "Night light"; font.bold: true }
          PText {
            width: parent.width
            text: (root.nightlight ? "On" : "Off") + (root.nightlightAuto ? " · comes on with the dark theme" : "")
            color: root.muted
            font.pixelSize: Style.font.caption
          }
        }
        ToggleSwitch {
          id: nlSwitch
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          checked: root.nightlight
          foreground: root.fg
          onToggled: root.setNightlight(!root.nightlight)
        }
      }

      Item {
        width: parent.width
        implicitHeight: warmthSlider.implicitHeight

        HoverHandler { onHoveredChanged: if (hovered) root.pointAt("warmth") }

        PText {
          id: coolLabel
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: "Cool"
          color: root.muted
          font.pixelSize: Style.font.caption
          elide: Text.ElideNone
        }
        PanelSlider {
          id: warmthSlider
          bar: root.bar
          anchors.left: coolLabel.right
          anchors.right: warmLabel.left
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          minimum: 0
          maximum: Model.warmthToSlider(Model.WARMEST)
          step: 1
          integer: true
          value: Model.warmthToSlider(root.warmth)
          onReleased: function(position) { root.setWarmth(Model.sliderToWarmth(position)) }
        }
        PText {
          id: warmLabel
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(implicitWidth, kelvinMetrics.advanceWidth)
          horizontalAlignment: Text.AlignRight
          // While dragging, show where the knob is rather than the saved value.
          text: Commons.I18n.formatNumber(warmthSlider.dragging
            ? Model.sliderToWarmth(warmthSlider.liveValue) : root.warmth) + "K"
          color: root.fg
          font.pixelSize: Style.font.caption
          font.bold: true
          elide: Text.ElideNone
        }
        TextMetrics {
          id: kelvinMetrics
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          text: "5,500K"
        }
      }
    }
  }

  // ========================================================= settings page

  Component {
    id: settingsPage

    Column {
      spacing: Style.space(18)

      Section {
        title: "When to switch"

        SwitchRow {
          row: "sun"
          title: "Follow the sun"
          detail: root.location === null
            ? "Add your city to the World Clock first"
            : (root.sun === null
              ? "No sunrise or sunset today in " + root.location.name + "; using the set times"
              : "Sunrise " + Model.formatTime(root.sun.rise) + ", sunset " + Model.formatTime(root.sun.set)
                + (root.location.name !== "" ? " in " + root.location.name : ""))
          checked: root.followSun
          enabled: root.location !== null
          onToggled: root.setFollowSun(!root.followSun)
        }
        TimeRow {
          row: "lightAt"
          title: "Day starts"
          detail: root.sunActive ? (root.lightOffset === 0 ? "At sunrise" : Model.formatOffset(root.lightOffset) + " from sunrise") : "At a set time"
          value: Model.formatTime(root.dayStart)
          onStepped: function(d) { root.adjust("lightAt", d) }
        }
        TimeRow {
          row: "darkAt"
          title: "Night starts"
          detail: root.sunActive ? (root.darkOffset === 0 ? "At sunset" : Model.formatOffset(root.darkOffset) + " from sunset") : "At a set time"
          value: Model.formatTime(root.nightStart)
          onStepped: function(d) { root.adjust("darkAt", d) }
        }
      }

      Section {
        title: "Night light"
        SwitchRow {
          row: "nightlightAuto"
          title: "With the dark theme"
          detail: "On at night, off in the day"
          checked: root.nightlightAuto
          onToggled: root.setNightlightAuto(!root.nightlightAuto)
        }
      }

      PText {
        width: parent.width
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
        text: "A switch by hand holds until the next scheduled one. On the bar icon: right-click switches, middle-click turns the schedule off or on."
        color: root.muted
        font.pixelSize: Style.font.caption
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
    verticalAlignment: Text.AlignVCenter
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

  // A framed group; `cursor` marks it as where the keyboard is.
  component Card: Rectangle {
    id: card
    property bool cursor: false
    default property alias body: cardBody.data
    implicitHeight: cardBody.childrenRect.height + root.pad * 2
    color: Util.alpha(root.fg, 0.03)
    border.width: cursor ? Math.max(2, Style.space(2)) : 1
    border.color: cursor ? root.fg : Util.alpha(root.fg, 0.1)
    radius: Style.cornerRadius

    Item {
      id: cardBody
      x: root.pad
      y: root.pad
      width: parent.width - root.pad * 2
      height: childrenRect.height
    }
  }

  component Section: Column {
    id: section
    property string title: ""
    default property alias rows: sectionBody.data
    width: parent ? parent.width : 0
    spacing: Style.space(8)

    PanelSectionHeader {
      text: section.title.toUpperCase()
      foreground: root.fg
      fontFamily: root.fontFamily
    }
    Column {
      id: sectionBody
      width: parent.width
      spacing: Style.space(8)
    }
  }

  // A row of the settings page that the keyboard cursor can sit on.
  component SettingRow: CursorSurface {
    id: settingRow
    property string row: ""
    property string title: ""
    property string detail: ""
    width: parent ? parent.width : 0
    implicitHeight: Math.max(settingLabels.implicitHeight, Style.space(36)) + Style.space(12)
    hasCursor: root.cursorOn(row)
    foreground: root.fg
    bordered: true
    property real controlWidth: 0

    HoverHandler { onHoveredChanged: if (hovered) root.pointAt(settingRow.row) }

    Column {
      id: settingLabels
      anchors.left: parent.left
      anchors.leftMargin: Style.space(12)
      anchors.right: parent.right
      anchors.rightMargin: settingRow.controlWidth + Style.space(20)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(1)
      PText { width: parent.width; text: settingRow.title }
      PText {
        width: parent.width
        visible: settingRow.detail !== ""
        text: settingRow.detail
        color: root.muted
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
        maximumLineCount: 2
      }
    }
  }

  component SwitchRow: SettingRow {
    id: switchRow
    property bool checked: false
    signal toggled()
    controlWidth: rowSwitch.width
    opacity: enabled ? 1 : 0.55

    ToggleSwitch {
      id: rowSwitch
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      checked: switchRow.checked
      interactive: switchRow.enabled
      foreground: root.fg
      onToggled: switchRow.toggled()
    }
  }

  // ‹ 07:20 › with the wheel stepping it too.
  component TimeRow: SettingRow {
    id: timeRow
    property string value: ""
    signal stepped(int direction)
    controlWidth: timeControls.width

    Row {
      id: timeControls
      anchors.right: parent.right
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      IconButton { icon: root.icons.minus; bordered: true; onClicked: timeRow.stepped(-1) }
      PText {
        width: Style.space(62)
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        text: timeRow.value
        font.bold: true
        elide: Text.ElideNone
      }
      IconButton { icon: root.icons.plus; bordered: true; onClicked: timeRow.stepped(1) }
    }

    WheelHandler {
      property real travelled: 0
      onWheel: function(event) {
        travelled += event.angleDelta.y
        if (Math.abs(travelled) < 120) return
        timeRow.stepped(travelled > 0 ? 1 : -1)
        travelled = 0
      }
    }
  }
}
