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

  // ---- Keyboard cursor: one row at a time, top to bottom ----
  readonly property var rows: ["now", "auto", "sun", "lightAt", "lightTheme", "darkAt", "darkTheme", "nightlightAuto", "nightlight", "warmth"]
  property int cursor: 0
  property bool cursorActive: false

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
    if (row === "now") switchByHand(direction > 0 ? darkTheme : lightTheme)
    else if (row === "lightAt") stepStart("light", direction)
    else if (row === "darkAt") stepStart("dark", direction)
    else if (row === "lightTheme") chooseTheme("light", Model.cycle(lightChoices, lightTheme, direction))
    else if (row === "darkTheme") chooseTheme("dark", Model.cycle(darkChoices, darkTheme, direction))
    // Right is warmer, which is fewer kelvin.
    else if (row === "warmth") setWarmth(warmth - direction * Model.WARMTH_STEP)
  }

  // Enter/Space on a row.
  function activate() {
    if (!cursorActive) return
    var row = rows[cursor]
    if (row === "now") flipTheme()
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
      + "printf '%s\\t%s\\n' \"$name\" \"$mode\"; done"]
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

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // Sun on the light theme, moon on the dark one, half-and-half on any other.
    text: root.showsDark ? "󰖔" : (root.showsLight ? "󰖨" : "󰔎")
    slotSize: Style.bar.statusSlot
    dimmed: !root.auto
    tooltipText: root.opened ? "" : "Auto theme: " + root.statusLine
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.flipTheme()
      else if (mouseButton === Qt.MiddleButton) root.setAuto(!root.auto)
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(340))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(780))

    content: PanelKeyCatcher {
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
      onActivateRequested: root.activate()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        // A pixel in from the edges: at fractional display scales the popup's
        // clip otherwise shaves the left border off the first control in a row.
        x: 1
        width: parent.width - 2
        spacing: Style.space(14)

        PanelHero {
          title: "Auto theme"
          meta: root.statusLine
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          iconComponent: Text {
            textFormat: Text.PlainText
            text: root.showsDark ? "󰖔" : (root.showsLight ? "󰖨" : "󰔎")
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.display
          }
        }

        // ---------- Now: switch by hand ----------
        Row {
          id: nowRow
          width: parent.width
          spacing: Style.spacing.xs
          readonly property real cell: (width - spacing) / 2

          Repeater {
            model: [
              { dark: false, label: "Light", icon: "󰖨" },
              { dark: true, label: "Dark", icon: "󰖔" }
            ]

            Button {
              required property var modelData

              width: nowRow.cell
              text: modelData.label
              iconText: modelData.icon
              fontSize: Style.font.caption
              iconSize: Style.font.body
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              horizontalPadding: Style.spacing.sm
              verticalPadding: Style.spacing.controlPaddingY
              bordered: true
              active: modelData.dark ? root.showsDark : root.showsLight
              hasCursor: root.cursorOn("now") && active
              onClicked: root.switchByHand(modelData.dark ? root.darkTheme : root.lightTheme)
              onHovered: function(isHovered) { if (isHovered) root.pointAt("now") }
            }
          }
        }

        PanelSeparator { foreground: root.bar.foreground }

        Toggle {
          width: parent.width
          label: "Follow the schedule"
          description: "Switch theme by itself, day and night"
          checked: root.auto
          hasCursor: root.cursorOn("auto")
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          titleSize: Style.font.body
          activeFocusOnTab: false
          onClicked: root.setAuto(!root.auto)
          onHovered: function(isHovered) { if (isHovered) root.pointAt("auto") }
        }

        Toggle {
          width: parent.width
          label: "Follow the sun"
          description: root.location === null
            ? "Add your city to the World Clock first"
            : (root.sun === null
              ? "No sunrise or sunset today in " + root.location.name + "; using the set times"
              : "Sunrise " + Model.formatTime(root.sun.rise) + ", sunset " + Model.formatTime(root.sun.set)
                + (root.location.name !== "" ? " in " + root.location.name : ""))
          checked: root.followSun
          opacity: root.location === null ? 0.55 : 1
          hasCursor: root.cursorOn("sun")
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          titleSize: Style.font.body
          activeFocusOnTab: false
          onClicked: root.setFollowSun(!root.followSun)
          onHovered: function(isHovered) { if (isHovered) root.pointAt("sun") }
        }

        // ---------- Day and night ----------
        Column {
          width: parent.width
          spacing: Style.space(6)

          PanelSectionHeader {
            text: "DAY"
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
          }
          Stepper {
            row: "lightAt"
            label: root.sunActive ? "Sunrise " + (Model.formatOffset(root.lightOffset) || "exactly") : "Starts at"
            value: Model.formatTime(root.dayStart)
            faded: !root.auto
            onStepped: function(direction) { root.adjust("lightAt", direction) }
          }
          Stepper {
            row: "lightTheme"
            label: "Theme"
            value: Model.themeLabel(root.lightTheme)
            onStepped: function(direction) { root.adjust("lightTheme", direction) }
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(6)

          PanelSectionHeader {
            text: "NIGHT"
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
          }
          Stepper {
            row: "darkAt"
            label: root.sunActive ? "Sunset " + (Model.formatOffset(root.darkOffset) || "exactly") : "Starts at"
            value: Model.formatTime(root.nightStart)
            faded: !root.auto
            onStepped: function(direction) { root.adjust("darkAt", direction) }
          }
          Stepper {
            row: "darkTheme"
            label: "Theme"
            value: Model.themeLabel(root.darkTheme)
            onStepped: function(direction) { root.adjust("darkTheme", direction) }
          }
        }

        PanelSeparator { foreground: root.bar.foreground }

        // ---------- Night light ----------
        Toggle {
          width: parent.width
          label: "Night light at night"
          description: "Warm the screen with the dark theme"
          checked: root.nightlightAuto
          hasCursor: root.cursorOn("nightlightAuto")
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          titleSize: Style.font.body
          activeFocusOnTab: false
          onClicked: root.setNightlightAuto(!root.nightlightAuto)
          onHovered: function(isHovered) { if (isHovered) root.pointAt("nightlightAuto") }
        }

        Toggle {
          width: parent.width
          label: "Night light"
          description: root.nightlight ? "On now" : "Off now"
          checked: root.nightlight
          hasCursor: root.cursorOn("nightlight")
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          titleSize: Style.font.body
          activeFocusOnTab: false
          onClicked: root.setNightlight(!root.nightlight)
          onHovered: function(isHovered) { if (isHovered) root.pointAt("nightlight") }
        }

        // ---------- Warmth ----------
        Column {
          width: parent.width
          spacing: Style.space(6)

          Item {
            width: parent.width
            implicitHeight: Math.max(warmthTitle.implicitHeight, warmthValue.implicitHeight)

            PanelSectionHeader {
              id: warmthTitle
              text: "WARMTH"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              id: warmthValue
              textFormat: Text.PlainText
              // While dragging, show where the knob is rather than the saved value.
              text: Commons.I18n.formatNumber(warmthSlider.dragging
                ? Model.sliderToWarmth(warmthSlider.liveValue) : root.warmth) + "K"
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              anchors.right: parent.right
              anchors.rightMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          CursorSurface {
            width: parent.width
            height: warmthSlider.implicitHeight + Style.spacing.controlGap
            hasCursor: root.cursorOn("warmth")
            foreground: root.bar.foreground
            outline: true

            PanelSlider {
              id: warmthSlider
              bar: root.bar
              anchors.fill: parent
              anchors.leftMargin: Style.space(6)
              anchors.rightMargin: Style.space(6)
              minimum: 0
              maximum: Model.warmthToSlider(Model.WARMEST)
              step: 1
              integer: true
              value: Model.warmthToSlider(root.warmth)
              onReleased: function(position) { root.setWarmth(Model.sliderToWarmth(position)) }
            }

            HoverHandler {
              onHoveredChanged: if (hovered) root.pointAt("warmth")
            }
          }
        }
      }
    }
  }

  // A labeled value with a button either side to step it: a time, a theme.
  component Stepper: CursorSurface {
    id: stepper

    required property string row
    property string label: ""
    property string value: ""
    property bool faded: false

    signal stepped(int direction)

    width: parent ? parent.width : 0
    implicitHeight: Math.max(previous.implicitHeight, valueText.implicitHeight) + Style.space(8)
    hasCursor: root.cursorOn(row)
    bordered: true
    foreground: root.bar.foreground

    HoverHandler {
      onHoveredChanged: if (hovered) root.pointAt(stepper.row)
    }

    // The wheel steps it too.
    WheelHandler {
      property real travelled: 0
      onWheel: function(event) {
        travelled += event.angleDelta.y
        if (Math.abs(travelled) < 120) return
        stepper.stepped(travelled > 0 ? 1 : -1)
        travelled = 0
      }
    }

    Text {
      textFormat: Text.PlainText
      text: stepper.label
      color: root.bar.foreground
      opacity: stepper.faded ? 0.55 : 1
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.body
      anchors.left: parent.left
      anchors.leftMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
    }

    Row {
      anchors.right: parent.right
      anchors.rightMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      Button {
        id: previous
        iconText: "󰅁"
        iconSize: Style.font.body
        foreground: root.bar.foreground
        fontFamily: root.bar.fontFamily
        horizontalPadding: Style.spacing.sm
        verticalPadding: Style.spacing.controlPaddingY
        onClicked: stepper.stepped(-1)
      }

      Text {
        id: valueText
        textFormat: Text.PlainText
        text: stepper.value
        width: Style.space(132)
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        color: root.bar.foreground
        opacity: stepper.faded ? 0.55 : 1
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }

      Button {
        iconText: "󰅂"
        iconSize: Style.font.body
        foreground: root.bar.foreground
        fontFamily: root.bar.fontFamily
        horizontalPadding: Style.spacing.sm
        verticalPadding: Style.spacing.controlPaddingY
        onClicked: stepper.stepped(1)
      }
    }
  }
}
