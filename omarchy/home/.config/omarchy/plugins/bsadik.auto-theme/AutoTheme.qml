import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Light theme by day, dark theme by night.
//
// Settings, on this widget's entry in ~/.config/omarchy/shell.json:
//   light    theme for the day     (default "azure")
//   dark     theme for the night   (default "azure-dark")
//   lightAt  when the day starts   (default "07:00")
//   darkAt   when the night starts (default "19:00")
//
// Left click switches to the other theme by hand; that choice stands until the
// next scheduled switch. Right click turns the schedule off or on.
//
//   omarchy-shell bsadik.auto-theme toggle | auto on|off | status
BarWidget {
  id: root
  moduleName: "bsadik.auto-theme"

  readonly property string lightTheme: String(setting("light", "azure"))
  readonly property string darkTheme: String(setting("dark", "azure-dark"))
  readonly property int lightAt: Model.parseTime(setting("lightAt", "07:00"), 7 * 60)
  readonly property int darkAt: Model.parseTime(setting("darkAt", "19:00"), 19 * 60)

  // An edited schedule takes effect at once.
  onLightAtChanged: tick()
  onDarkAtChanged: tick()

  // The theme Omarchy has applied, as its folder name ("azure-dark").
  property string currentTheme: ""
  property bool themeLoaded: false

  // Kept in a state file so it survives shell restarts and is shared by the
  // copies of this widget on other monitors.
  property bool auto: true
  property string handled: ""
  property bool stateLoaded: false
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/omarchy"
  readonly property string statePath: stateDir + "/auto-theme.json"

  // Re-evaluated every tick so the tooltip's countdown stays current.
  property int minutesLeft: 0

  readonly property bool showsDark: currentTheme === darkTheme
  readonly property bool showsLight: currentTheme === lightTheme

  // One bar exists per monitor; only the first copy of the widget acts.
  function isPrimary() {
    if (!bar || typeof bar.moduleWidgets !== "function") return true
    var copies = bar.moduleWidgets(moduleName)
    return copies.length === 0 || copies[0] === root
  }

  function saveState() {
    if (!bar) return
    var json = JSON.stringify({ auto: root.auto, handled: root.handled })
    bar.run("mkdir -p " + Util.shellQuote(stateDir) + " && printf %s " + Util.shellQuote(json)
      + " > " + Util.shellQuote(statePath))
  }

  function applyTheme(name) {
    if (!bar || !name || name === currentTheme) return
    // Assume it lands, so a second tick before Omarchy reports back doesn't
    // start the switch again.
    currentTheme = name
    bar.run("omarchy theme set " + Util.shellQuote(name))
  }

  function tick() {
    var now = new Date()
    minutesLeft = Model.minutesToNextSwitch(now, lightAt, darkAt)
    if (!stateLoaded || !themeLoaded || !auto || !isPrimary()) return

    var key = Model.periodKey(now, lightAt, darkAt)
    if (key === handled) return
    handled = key
    saveState()
    applyTheme(key.indexOf("light") === 0 ? lightTheme : darkTheme)
  }

  // Switch by hand. The current stretch is already marked handled, so the
  // schedule leaves this alone until its next switch.
  function toggleTheme() {
    applyTheme(showsLight ? darkTheme : lightTheme)
  }

  function setAuto(value) {
    if (auto === value) return
    auto = value
    // Turning it on applies the schedule straight away.
    if (value) handled = ""
    saveState()
    if (bar) bar.run("omarchy-osd -i " + Util.shellQuote("󰔎") + " -m "
      + Util.shellQuote(value ? "Auto theme on" : "Auto theme off"))
    tick()
  }

  FileView {
    id: stateFile
    path: root.statePath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var state = Model.parseState(text())
      root.auto = state.auto
      root.handled = state.handled
      root.stateLoaded = true
      root.tick()
    }
    // No file yet: first run, with the schedule on.
    onLoadFailed: {
      root.stateLoaded = true
      root.tick()
    }
  }

  FileView {
    id: themeFile
    path: root.stateDir + "/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.currentTheme = String(text() || "").trim()
      root.themeLoaded = true
      root.tick()
    }
    onLoadFailed: {
      root.themeLoaded = true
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

  ShellIpc {
    target: "bsadik.auto-theme"

    function toggle(): void { root.toggleTheme() }
    function auto(value: string): string {
      root.setAuto(value !== "off")
      return root.auto ? "on" : "off"
    }
    function status(): string {
      return JSON.stringify({
        auto: root.auto, theme: root.currentTheme, light: root.lightTheme, dark: root.darkTheme,
        lightAt: Model.formatTime(root.lightAt), darkAt: Model.formatTime(root.darkAt),
        handled: root.handled, minutesToNextSwitch: root.minutesLeft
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
    tooltipText: root.auto
      ? "Auto theme: light at " + Model.formatTime(root.lightAt) + ", dark at " + Model.formatTime(root.darkAt)
        + " (next switch in " + Model.formatWait(root.minutesLeft) + ")"
      : "Auto theme is off. Right click to turn it on"
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.setAuto(!root.auto)
      else root.toggleTheme()
    }
  }
}
