import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

Panel {
  id: root
  moduleName: "omarchy.monitor"
  ipcTarget: "omarchy.monitor"
  manageIpc: false

  // manageIpc: false so this panel can own the single IpcHandler the target
  // permits — needed for the brightness + state methods below.
  property int brightnessPercent: 0
  property int pendingBrightnessPercent: 0
  property bool brightnessSetQueued: false
  property bool brightnessAvailable: false
  property string internalMonitor: ""
  property string externalMonitor: ""
  property string focusedMonitor: ""
  property bool internalEnabled: false
  property bool mirrorEnabled: false
  property string monitorScale: ""
  property var displays: []
  property int enabledDisplayCount: 0

  // ---- Windows tab: layouts, scrolling, gaps, borders, corners ----
  // The panel has two pages behind a tab row. Everything on the Windows page
  // is read and written through the wm-settings script beside this file.
  property string tab: "display"
  property var wm: ({
    workspace: "", layout: "", defaultLayout: "", columnWidth: 50,
    focusFit: "fit", gaps: 5, border: 2, corners: "theme", dim: false
  })
  // Changes waiting for the script, newest per setting. While any are queued
  // the optimistic values in `wm` stand and stale reads are ignored.
  property var wmQueue: []
  readonly property string wmScript: String(Qt.resolvedUrl("wm-settings")).replace(/^file:\/\//, "")

  // Column width slider: 30% to 100% in steps of 5.
  readonly property int widthMin: 30
  readonly property int widthStep: 5
  readonly property int gapsMax: 20

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property var tabOptions: [
    { value: "display", label: strings.t("tab.display"), icon: "\uDB80\uDF79" },
    { value: "windows", label: strings.t("tab.windows"), icon: "\uDB81\uDDB2" }
  ]
  // Same shapes the workspaces widget shows in the bar.
  readonly property var layoutOptions: [
    { value: "dwindle", label: strings.t("layout.tiling"), icon: "\uDB85\uDCFB" },
    { value: "scrolling", label: strings.t("layout.scrolling"), icon: "\uDB81\uDF65" },
    { value: "floating", label: strings.t("layout.floating"), icon: "\uDB81\uDD36" }
  ]
  readonly property var focusOptions: [
    { value: "center", label: strings.t("focus.center") },
    { value: "fit", label: strings.t("focus.fit") }
  ]
  readonly property var borderOptions: [
    { value: "0", label: strings.t("border.off") },
    { value: "1", label: Commons.I18n.formatNumber(1) + "px" },
    { value: "2", label: Commons.I18n.formatNumber(2) + "px" },
    { value: "3", label: Commons.I18n.formatNumber(3) + "px" },
    { value: "4", label: Commons.I18n.formatNumber(4) + "px" }
  ]
  readonly property var cornerOptions: [
    { value: "theme", label: strings.t("corners.theme") },
    { value: "sharp", label: strings.t("corners.sharp") },
    { value: "rounded", label: strings.t("corners.rounded") }
  ]

  function layoutLabel(mode) {
    for (var i = 0; i < layoutOptions.length; i++)
      if (layoutOptions[i].value === mode) return layoutOptions[i].label
    return ""
  }

  // Option rows (pills) by section; null for sections that are not one.
  function sectionOptions(section) {
    if (section === "tabs") return tabOptions
    if (section === "wslayout" || section === "deflayout") return layoutOptions
    if (section === "focusfit") return focusOptions
    if (section === "border") return borderOptions
    if (section === "corners") return cornerOptions
    return null
  }

  function sectionValue(section) {
    if (section === "tabs") return tab
    if (section === "wslayout") return wm.layout
    if (section === "deflayout") return wm.defaultLayout
    if (section === "focusfit") return wm.focusFit
    if (section === "border") return String(wm.border)
    if (section === "corners") return wm.corners
    return ""
  }

  // Sliders and the dim switch are one control per row: selectedIndex = -1.
  function sectionIsSentinel(section) {
    return section === "brightness" || section === "textsize"
      || section === "colwidth" || section === "gaps" || section === "dim"
  }

  function chooseOption(section, value) {
    if (section === "tabs") {
      root.tab = value
      if (value === "windows") root.refreshWm()
    }
    else if (section === "wslayout") setWm("layout", value)
    else if (section === "deflayout") setWm("default-layout", value)
    else if (section === "focusfit") setWm("focus-fit", value)
    else if (section === "border") setWm("border", value)
    else if (section === "corners") setWm("corners", value)
  }

  readonly property var wmFields: ({
    "layout": "layout", "default-layout": "defaultLayout", "column-width": "columnWidth",
    "focus-fit": "focusFit", "gaps": "gaps", "border": "border", "corners": "corners", "dim": "dim"
  })

  function setWm(key, value) {
    var patch = {}
    if (key === "dim") patch.dim = value === "on"
    else if (key === "column-width" || key === "gaps" || key === "border") patch[wmFields[key]] = Number(value)
    else patch[wmFields[key]] = String(value)
    root.wm = Object.assign({}, root.wm, patch)

    var queue = root.wmQueue.filter(function(entry) { return entry[0] !== key })
    queue.push([key, String(value)])
    root.wmQueue = queue
    runWmQueue()
  }

  function runWmQueue() {
    if (wmProc.running || wmQueue.length === 0) return
    var queue = wmQueue.slice()
    var next = queue.shift()
    wmQueue = queue
    wmProc.command = [wmScript, "set", next[0], next[1]]
    wmProc.running = true
  }

  function refreshWm() {
    if (wmProc.running || wmQueue.length > 0) return
    wmProc.command = [wmScript, "state"]
    wmProc.running = true
  }

  function applyWmState(raw) {
    if (wmQueue.length > 0) return
    var state
    try { state = JSON.parse(String(raw || "").trim()) } catch (e) { return }
    if (!state || typeof state !== "object") return
    function mode(value, fallback) {
      return ["dwindle", "scrolling", "floating"].indexOf(value) >= 0 ? value : fallback
    }
    function number(value, low, high, fallback) {
      var n = Number(value)
      return isFinite(n) ? Math.max(low, Math.min(high, Math.round(n))) : fallback
    }
    root.wm = {
      workspace: /^[0-9]{1,4}$/.test(String(state.workspace)) ? String(state.workspace) : "",
      layout: mode(state.layout, root.wm.layout),
      defaultLayout: mode(state.defaultLayout, root.wm.defaultLayout),
      columnWidth: number(state.columnWidth, root.widthMin, 100, root.wm.columnWidth),
      focusFit: state.focusFit === "center" ? "center" : "fit",
      gaps: number(state.gaps, 0, root.gapsMax, root.wm.gaps),
      border: number(state.border, 0, 4, root.wm.border),
      corners: ["theme", "sharp", "rounded"].indexOf(state.corners) >= 0 ? state.corners : "theme",
      dim: state.dim === true
    }
  }

  function adjustColumnWidth(deltaSteps) {
    var next = Math.max(widthMin, Math.min(100, wm.columnWidth + deltaSteps * widthStep))
    if (next !== wm.columnWidth) setWm("column-width", next)
  }

  function adjustGaps(delta) {
    var next = Math.max(0, Math.min(gapsMax, wm.gaps + delta))
    if (next !== wm.gaps) setWm("gaps", next)
  }

  // Carry sub-notch touchpad deltas between wheel events.
  property real wheelAccumulator: 0

  // Cursor model shared by keyboard and mouse. Sections:
  //   "brightness" - single slider row, selectedIndex = -1 sentinel
  //                  (mirrors Audio's slider rows). Only present if a
  //                  controllable backlight was detected.
  //   "scale"      - 6 Button scale presets; treated as a single
  //                  horizontal row from j/k's perspective. h/l moves
  //                  between presets, identical to bluetooth's header.
  //   "monitors"   - vertical display row list for enabling/disabling displays;
  //                  j/k walks each row.
  // Mouse hover on a target updates root state via the components' `hovered`
  // signal so keyboard cursor and pointer share one highlight.
  readonly property var scalePresets: ["1", "1.25", "1.6", "2", "3", "4"]
  readonly property var scaleValues: {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.availableScales(scalePresets, display.width, display.height)
    }
    return scalePresets
  }
  property string focusSection: "scale"
  property int selectedIndex: 0
  property bool cursorActive: false

  // Text size slider — curated macOS-style notches (px). The panel snaps to
  // these stops; the CLI (omarchy-display-text-size) accepts any integer in range.
  readonly property var textSizeStops: [9, 10, 11, 12, 14, 16, 20]
  // While a change is in flight, the chosen stop index overrides the live
  // base-size so the knob doesn't snap back during the file round-trip. -1 =
  // no pending change; follow Style.font.baseSize.
  property int textSizePreviewIndex: -1

  // A text-size change reflows the whole panel (both font and spacing scale),
  // which slides rows under a stationary pointer and fires synthetic hover.
  // While true, hover is not allowed to hijack the keyboard focus section —
  // otherwise h/l on the text-size slider can jump focus to another row.
  property bool reflowingText: false
  function markReflowing() {
    root.reflowingText = true
    reflowSettle.restart()
  }

  readonly property var visibleSections: {
    var list = ["tabs"]
    if (tab === "windows") {
      list.push("wslayout", "deflayout", "colwidth", "focusfit", "gaps", "border", "corners", "dim")
      return list
    }
    if (brightnessAvailable) list.push("brightness")
    list.push("textsize")
    list.push("scale")
    if (displays.length > 1) list.push("monitors")
    return list
  }

  function sectionCount(section) {
    if (section === "brightness") return 0  // only the slider sentinel at -1
    if (section === "textsize") return 0    // slider sentinel at -1, like brightness
    if (section === "scale") return scaleValues.length
    if (section === "monitors") return displays.length
    var options = sectionOptions(section)
    if (options) return options.length
    return 0
  }

  function sectionIsSingleRow(section) {
    // Everything but the display list is one row: a lone slider or switch,
    // or a horizontal row of pills.
    return section !== "monitors"
  }

  function sectionFirstIndex(section) {
    if (sectionIsSentinel(section)) return -1
    // Land on the pill that is currently chosen, so the cursor arrives on
    // the existing choice.
    var options = sectionOptions(section)
    if (options) {
      var current = sectionValue(section)
      for (var i = 0; i < options.length; i++)
        if (options[i].value === current) return i
    }
    return 0
  }

  function moveCursor(delta) {
    var sections = visibleSections
    if (!sections || sections.length === 0) return
    var sIdx = sections.indexOf(focusSection)
    if (sIdx < 0) {
      focusSection = sections[0]
      selectedIndex = sectionFirstIndex(focusSection)
      return
    }
    var inSingleRow = sectionIsSingleRow(focusSection)
    var max = inSingleRow ? 0 : sectionCount(focusSection) - 1

    if (delta > 0) {
      if (!inSingleRow && selectedIndex < max) { selectedIndex = selectedIndex + 1; return }
      if (sIdx < sections.length - 1) {
        focusSection = sections[sIdx + 1]
        selectedIndex = sectionFirstIndex(focusSection)
      }
    } else {
      if (!inSingleRow && selectedIndex > 0) { selectedIndex = selectedIndex - 1; return }
      if (sIdx > 0) {
        var prev = sections[sIdx - 1]
        focusSection = prev
        // Coming up from below — land on the last navigable row of the prev
        // section, or its sentinel for single-row sections.
        selectedIndex = sectionIsSingleRow(prev) ? sectionFirstIndex(prev) : sectionCount(prev) - 1
      }
    }
  }

  // h/l: in scale section, walks the preset row; everywhere else, no-op
  // because adjustBrightness handles horizontal motion on the brightness
  // slider.
  function moveCursorH(delta) {
    if (sectionIsSentinel(focusSection) || !sectionIsSingleRow(focusSection)) return
    var count = sectionCount(focusSection)
    var next = selectedIndex + delta
    if (next > count - 1) next = count - 1
    if (next < 0) next = 0
    selectedIndex = next
  }

  function adjustBrightness(delta) {
    if (focusSection !== "brightness") return
    if (!brightnessAvailable) return
    setBrightness(root.brightnessPercent + delta)
  }

  function activateCursor() {
    if (focusSection === "scale" && selectedIndex >= 0 && selectedIndex < scaleValues.length) {
      setScale(scaleValues[selectedIndex])
      return
    }
    if (focusSection === "monitors" && selectedIndex >= 0 && selectedIndex < displays.length) {
      var d = displays[selectedIndex]
      if (d) toggleDisplay(d.name, d.enabled)
    }
    if (focusSection === "dim") {
      setWm("dim", wm.dim ? "off" : "on")
      return
    }
    var options = sectionOptions(focusSection)
    if (options && selectedIndex >= 0 && selectedIndex < options.length)
      chooseOption(focusSection, options[selectedIndex].value)
    // sliders: no separate action; the slider value is the action.
  }

  function clampCursor() {
    var sections = visibleSections
    if (!sections || !sections.length) return
    if (sections.indexOf(focusSection) < 0) {
      focusSection = sections[0]
      selectedIndex = sectionFirstIndex(focusSection)
      return
    }
    var count = sectionCount(focusSection)
    if (sectionIsSingleRow(focusSection)) {
      // brightness/text size use the -1 sentinel; scale clamps into the presets.
      if (sectionIsSentinel(focusSection)) selectedIndex = -1
      else if (selectedIndex < 0 || selectedIndex >= count) selectedIndex = 0
      return
    }
    if (count === 0) {
      var sIdx = sections.indexOf(focusSection)
      focusSection = sIdx > 0 ? sections[sIdx - 1] : sections[0]
      selectedIndex = sectionFirstIndex(focusSection)
      return
    }
    if (selectedIndex > count - 1) selectedIndex = count - 1
    if (selectedIndex < 0) selectedIndex = 0
  }

  // Keep the keyboard-focused row inside the viewport when the panel grows
  // taller than its allotted height (lots of displays). Mirrors audio's
  // ensureCursorVisible helper.
  function ensureCursorVisible(item) {
    var scrollArea = panel.loadedContent ? panel.loadedContent.scrollArea : null
    if (!item || !scrollArea) return
    var flick = scrollArea.contentItem
    if (!flick || flick.contentY === undefined) return
    var pt = item.mapToItem(flick.contentItem || flick, 0, 0)
    var top = pt.y
    var bottom = top + (item.height || 0)
    var viewTop = flick.contentY
    var viewBottom = viewTop + flick.height
    var margin = 6
    if (top < viewTop + margin) flick.contentY = Math.max(0, top - margin)
    else if (bottom > viewBottom - margin)
      flick.contentY = bottom + margin - flick.height
  }

  function brightnessIpc(percent) {
    var value = Number(percent)
    root.setBrightness(value)
    return "got " + root.pendingBrightnessPercent
  }

  function stateIpc() {
    return JSON.stringify({
      brightness: root.brightnessPercent,
      brightnessAvailable: root.brightnessAvailable,
      focusedMonitor: root.focusedMonitor,
      scale: root.monitorScale,
      displays: root.displays
    })
  }

  ShellIpc {
    target: "omarchy.monitor"

    function brightness(percent: string): string { return root.brightnessIpc(percent) }
    function state(): string { return root.stateIpc() }
    // Open straight onto a page: `omarchy-shell omarchy.monitor page windows`.
    function page(name: string) {
      root.chooseOption("tabs", name === "windows" ? "windows" : "display")
      root.open()
    }
    function open() { root.open() }
    function close() { root.close() }
    function toggle() { root.toggle() }
    function show() { root.open() }
    function hide() { root.close() }
  }

  function refresh() {
    if (!stateProc.running) stateProc.running = true
  }

  function setBrightness(value) {
    var percent = Model.clampBrightness(value)
    root.brightnessPercent = percent
    root.pendingBrightnessPercent = percent

    if (setBrightnessProc.running) {
      root.brightnessSetQueued = true
      return
    }

    root.brightnessSetQueued = false
    setBrightnessProc.command = ["omarchy-brightness-display", "--no-osd", "--monitor", root.focusedMonitor, percent + "%"]
    setBrightnessProc.running = true
  }

  function previewBrightness(value) {
    root.brightnessPercent = Model.clampBrightness(value)
    brightnessDebounce.restart()
  }

  function showBrightnessOsd(percent) {
    if (!bar || !bar.shell) return
    bar.shell.summon("omarchy.osd", JSON.stringify({
      icon: "brightness",
      value: percent
    }))
  }

  function normalizeScale(scale) {
    return Model.normalizeScale(scale)
  }

  function activeScaleIndex() {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.matchingScaleIndex(scaleValues, monitorScale, display.width, display.height)
    }
    return -1
  }

  function effectiveScale(scale) {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.cleanScale(scale, display.width, display.height)
    }
    return normalizeScale(scale)
  }

  // Playful mood-name for a given brightness percent. Bands intentionally
  // span ~10–20 points so casual tweaks change the label, while small
  // nudges within one band don't.
  function brightnessName(percent) {
    return Model.brightnessName(percent, Commons.I18n.t)
  }

  function updateDisplays(displaysJson) {
    var parsed = Model.parseDisplays(displaysJson)
    root.displays = parsed.displays
    root.enabledDisplayCount = parsed.enabledDisplayCount
  }

  function toggleDisplay(name, enabled) {
    if (!name) return
    if (enabled && root.enabledDisplayCount <= 1) return

    // hyprctl keyword is rejected under the Lua config ("non-legacy parsers"),
    // so drive the monitor through the hl.monitor eval API instead.
    var output = '"' + name.replace(/[\\"]/g, "\\$&") + '"'
    // hl.monitor updates the existing rule. Keep its mode, position and scale
    // when bringing the display back.
    var expr = enabled
      ? 'hl.monitor({ output = ' + output + ', disabled = true })'
      : 'hl.monitor({ output = ' + output + ', disabled = false })'
    actionProc.command = ["hyprctl", "eval", expr]
    if (!actionProc.running) actionProc.running = true
  }

  function setScale(scale) {
    actionProc.command = ["bash", "-c", "omarchy-hyprland-monitor-scaling " + scale]
    if (!actionProc.running) actionProc.running = true
  }

  // ---- Text size (shell base font + GTK text-scaling, via one CLI) ----
  function nearestTextStop(px) {
    var best = 0
    var bestDist = 1e9
    for (var i = 0; i < textSizeStops.length; i++) {
      var d = Math.abs(textSizeStops[i] - px)
      if (d < bestDist) { bestDist = d; best = i }
    }
    return best
  }

  // Effective stop index: the pending choice while a change is in flight,
  // otherwise whatever Style's live base-size rounds to.
  function currentTextIndex() {
    return textSizePreviewIndex >= 0 ? textSizePreviewIndex : nearestTextStop(Style.font.baseSize)
  }

  // px shown in the header: the pending stop if any, else the true base-size
  // (which may be an off-notch value set from the CLI).
  function displayedTextPx() {
    return textSizePreviewIndex >= 0 ? textSizeStops[textSizePreviewIndex] : Style.font.baseSize
  }

  function setTextSize(px) {
    textScaleProc.command = ["omarchy-display-text-size", String(px)]
    if (!textScaleProc.running) textScaleProc.running = true
  }

  function adjustTextSize(deltaSteps) {
    var idx = currentTextIndex() + deltaSteps
    if (idx < 0) idx = 0
    if (idx > textSizeStops.length - 1) idx = textSizeStops.length - 1
    markReflowing()
    textSizePreviewIndex = idx
    setTextSize(textSizeStops[idx])
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: refresh()

  // KeyboardPanel primes focus at open-time, so SUPER-bound IPC summons land
  // with j/k ready to navigate. Keep a default landing point, but don't paint
  // the cursor until hover or the first navigation key.
  onOpenedChanged: {
    if (opened) {
      refresh()
      refreshWm()
      if (tab === "windows") {
        focusSection = "wslayout"
        selectedIndex = sectionFirstIndex("wslayout")
      } else if (brightnessAvailable) {
        focusSection = "brightness"
        selectedIndex = -1
      } else {
        focusSection = "scale"
        selectedIndex = 0
      }
      cursorActive = false
    }
  }

  onBrightnessAvailableChanged: clampCursor()
  onDisplaysChanged: clampCursor()
  onScaleValuesChanged: clampCursor()
  onVisibleSectionsChanged: clampCursor()

  // Only poll while the panel is open; the bar glyph tracks monitor count via
  // Quickshell.screens, and open-time refresh + Component.onCompleted cover the
  // rest. External brightness changes are reflected whenever the panel is open.
  Timer {
    interval: 5000
    running: root.opened
    repeat: true
    onTriggered: {
      root.refresh()
      if (root.tab === "windows") root.refreshWm()
    }
  }

  Process {
    id: wmProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyWmState(text)
    }
    onRunningChanged: if (!running) root.runWmQueue()
  }

  Process {
    id: stateProc
    command: ["omarchy-monitor-state"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        var brightness = String(lines[0] || "").trim()
        root.brightnessAvailable = brightness !== "unavailable" && brightness !== ""
        root.brightnessPercent = root.brightnessAvailable ? Math.max(0, Math.min(100, parseInt(brightness, 10))) : 0
        root.internalMonitor = String(lines[1] || "").trim()
        root.externalMonitor = String(lines[2] || "").trim()
        root.internalEnabled = String(lines[3] || "").trim() !== ""
        root.mirrorEnabled = String(lines[4] || "").trim() === root.externalMonitor && root.externalMonitor !== ""
        root.focusedMonitor = String(lines[5] || "").trim()
        root.monitorScale = root.normalizeScale(String(lines[6] || "").trim())
        root.updateDisplays(String(lines[7] || "[]").trim())
      }
    }
  }

  Timer {
    id: brightnessDebounce
    interval: 180
    repeat: false
    onTriggered: root.setBrightness(root.brightnessPercent)
  }

  Process {
    id: setBrightnessProc
    stdout: StdioCollector { waitForEnd: true }
    // Do NOT call refresh() after a brightness set completes. The local
    // brightnessPercent we just wrote is authoritative; re-reading via
    // `omarchy-brightness-display` races the hardware/driver and can
    // return an empty string, which the parser then coerces to 0 —
    // visible as a "bounce to zero" after h/l keypresses. External
    // brightness changes are still picked up by the 5s periodic refresh,
    // the open-time refresh, and Component.onCompleted.
    onRunningChanged: {
      if (running) return
      if (root.brightnessSetQueued) {
        root.setBrightness(root.pendingBrightnessPercent)
      }
    }
  }

  Process {
    id: actionProc
    stdout: StdioCollector { waitForEnd: true }
    onRunningChanged: if (!running) root.refresh()
  }

  // Applies text size via the CLI, which rewrites the shell override file;
  // Style picks the new base-size up through its own file watch, so there's
  // nothing to refresh here.
  Process {
    id: textScaleProc
    stdout: StdioCollector { waitForEnd: true }
  }

  // Clears the hover-suppression flag once the reflow triggered by a text-size
  // change has settled.
  Timer {
    id: reflowSettle
    interval: 300
    repeat: false
    onTriggered: root.reflowingText = false
  }

  // Once Style's base-size catches up to the pending choice, drop the preview
  // so the slider tracks the live value again. The change itself reflows the
  // panel, so suppress hover for a beat while it lands.
  Connections {
    target: Style
    function onFontBaseSizeChanged() {
      root.markReflowing()
      if (root.textSizePreviewIndex >= 0
          && root.nearestTextStop(Style.font.baseSize) === root.textSizePreviewIndex)
        root.textSizePreviewIndex = -1
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Quickshell.screens.length > 1 ? "󰍺" : "󰍹"
    onPressed: function(b) { root.toggle() }
    onWheelMoved: function(delta) {
      if (!root.brightnessAvailable) return
      var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
      root.wheelAccumulator = wheel.remainder
      if (wheel.steps === 0) return
      root.setBrightness(root.brightnessPercent + wheel.steps * 5)
      root.showBrightnessOsd(root.brightnessPercent)
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(780))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias scrollArea: scrollArea
      implicitHeight: panelColumn.implicitHeight
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dy !== 0) root.moveCursor(dy)
        else if (dx !== 0) {
          if (root.focusSection === "brightness") root.adjustBrightness(dx * 5)
          else if (root.focusSection === "textsize") root.adjustTextSize(dx)
          else if (root.focusSection === "colwidth") root.adjustColumnWidth(dx)
          else if (root.focusSection === "gaps") root.adjustGaps(dx)
          else root.moveCursorH(dx)
        }
      }
      onActivateRequested: if (root.cursorActive) root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      ScrollView {
        id: scrollArea
        anchors.fill: parent
        clip: true
        // A pixel of room each side: at fractional display scales the clip
        // otherwise shaves the left border off the first button in each row.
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

          // ---------- Hero: display icon · title/status ----------
          Item {
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight)

            Text {
              id: heroIcon
              textFormat: Text.PlainText
              text: root.tab === "windows" ? "\uDB81\uDDB2" : (root.displays.length > 1 ? "󰍺" : "󰍹")
              color: root.bar.foreground
              font.family: root.bar.fontFamily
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

              Text {
                text: root.tab === "windows" ? strings.t("tab.windows") : Commons.I18n.t("monitor.display")
                textFormat: Text.PlainText
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                elide: Text.ElideRight
                width: parent.width
              }

              Text {
                id: heroLabel
                textFormat: Text.PlainText
                text: {
                  if (root.tab === "windows") {
                    if (root.wm.layout === "" || root.wm.workspace === "") return ""
                    return strings.t("hero.layout")
                      .arg(root.layoutLabel(root.wm.layout).toUpperCase())
                      .arg(Commons.I18n.formatNumber(Number(root.wm.workspace)))
                  }
                  if (root.brightnessAvailable) {
                    return root.brightnessName(brightnessSlider.dragging ? brightnessSlider.liveValue : root.brightnessPercent).toUpperCase()
                  }
                  return Commons.I18n.t("monitor.fixedBrightness")
                }
                color: Qt.darker(root.bar.foreground, 1.4)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.2
                elide: Text.ElideRight
                width: parent.width
              }
            }
          }

          // ---------- Tabs: Display | Windows ----------
          OptionRow {
            width: parent.width
            section: "tabs"
            options: root.tabOptions
            current: root.tab
          }

          // ---------- Display page ----------
          Column {
            visible: root.tab === "display"
            width: parent.width
            spacing: Style.space(14)

            // ---------- Brightness ----------
            PanelSeparator {
              visible: root.brightnessAvailable
              foreground: root.bar.foreground
            }

            Column {
              visible: root.brightnessAvailable
              width: parent.width
              spacing: Style.space(6)

              Item {
                width: parent.width
                implicitHeight: Math.max(brightnessHeader.implicitHeight, brightnessPercent.implicitHeight)

                PanelSectionHeader {
                  id: brightnessHeader
                  text: Commons.I18n.t("monitor.brightness")
                  foreground: root.bar.foreground
                  fontFamily: root.bar.fontFamily
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  id: brightnessPercent
                  textFormat: Text.PlainText
                  text: Commons.I18n.formatNumber(Math.round(brightnessSlider.dragging ? brightnessSlider.liveValue : root.brightnessPercent)) + "%"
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
                id: brightnessRow
                width: parent.width
                height: brightnessSlider.implicitHeight + Style.spacing.controlGap
                hasCursor: root.cursorActive && root.focusSection === "brightness" && root.selectedIndex === -1
                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(brightnessRow)
                foreground: root.bar.foreground
                outline: true

                PanelSlider {
                  id: brightnessSlider
                  bar: root.bar
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(6)
                  anchors.rightMargin: Style.space(6)
                  minimum: 1
                  maximum: 100
                  step: 1
                  value: root.brightnessPercent
                  integer: true
                  onMoved: function(v) { root.previewBrightness(v) }
                  onReleased: function(v) {
                    brightnessDebounce.stop()
                    root.setBrightness(v)
                  }
                }

                HoverHandler {
                  onHoveredChanged: if (hovered && !root.reflowingText) {
                    root.cursorActive = true
                    root.focusSection = "brightness"
                    root.selectedIndex = -1
                  }
                }
              }
            }

            // ---------- Text size ----------
            PanelSeparator {
              foreground: root.bar.foreground
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              Item {
                width: parent.width
                implicitHeight: Math.max(textSizeHeader.implicitHeight, textSizePx.implicitHeight)

                PanelSectionHeader {
                  id: textSizeHeader
                  text: Commons.I18n.t("monitor.textSize")
                  foreground: root.bar.foreground
                  fontFamily: root.bar.fontFamily
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  id: textSizePx
                  textFormat: Text.PlainText
                  text: Commons.I18n.formatNumber(textSizeSlider.dragging
                         ? root.textSizeStops[Math.round(textSizeSlider.liveValue)]
                         : root.displayedTextPx()) + "px"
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
                id: textSizeRow
                width: parent.width
                height: textSizeSlider.implicitHeight + Style.spacing.controlGap
                hasCursor: root.cursorActive && root.focusSection === "textsize" && root.selectedIndex === -1
                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(textSizeRow)
                foreground: root.bar.foreground
                outline: true

                PanelSlider {
                  id: textSizeSlider
                  bar: root.bar
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(6)
                  anchors.rightMargin: Style.space(6)
                  minimum: 0
                  maximum: root.textSizeStops.length - 1
                  step: 1
                  integer: true
                  tickCount: root.textSizeStops.length
                  value: root.currentTextIndex()
                  onReleased: function(v) { root.setTextSize(root.textSizeStops[Math.round(v)]) }
                }

                HoverHandler {
                  onHoveredChanged: if (hovered && !root.reflowingText) {
                    root.cursorActive = true
                    root.focusSection = "textsize"
                    root.selectedIndex = -1
                  }
                }
              }
            }

            // ---------- Scale ----------
            PanelSeparator {
              foreground: root.bar.foreground
            }

            Column {
              width: parent.width
              spacing: Style.space(10)

              Item {
                width: parent.width
                implicitHeight: Math.max(scaleHeader.implicitHeight, scaleMonitor.implicitHeight)

                PanelSectionHeader {
                  id: scaleHeader
                  text: Commons.I18n.t("monitor.scale")
                  foreground: root.bar.foreground
                  fontFamily: root.bar.fontFamily
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                }

                // Name the monitor SCALE targets, since it only applies to the
                // focused one.
                Text {
                  id: scaleMonitor
                  textFormat: Text.PlainText
                  text: root.focusedMonitor
                  // Only worth naming when more than one display is in play.
                  visible: root.focusedMonitor !== "" && root.enabledDisplayCount > 1
                  color: Qt.darker(root.bar.foreground, 1.4)
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(6)
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              Grid {
                id: scaleRow
                width: parent.width
                columns: root.scaleValues.length
                spacing: Style.spacing.xs

                readonly property real cellWidth: root.scaleValues.length > 0
                  ? (width - spacing * (columns - 1)) / columns
                  : 0

                Repeater {
                  model: root.scaleValues

                  ScalePill {
                    required property string modelData
                    required property int index

                    scaleValue: modelData
                    scaleIndex: index
                    width: scaleRow.cellWidth
                  }
                }
              }
            }

            // ---------- Monitors ----------
            PanelSeparator {
              visible: root.displays.length > 1
              foreground: root.bar.foreground
            }

            Column {
              width: parent.width
              spacing: Style.space(10)
              visible: root.displays.length > 1

              PanelSectionHeader {
                text: Commons.I18n.t("monitor.displays")
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
              }

              Repeater {
                model: root.displays

                MonitorRow {
                  required property var modelData
                  required property int index

                  width: panelColumn.width
                  display: modelData
                  rowIndex: index
                }
              }
            }
          }

          // ---------- Windows page ----------
          Column {
            visible: root.tab === "windows"
            width: parent.width
            spacing: Style.space(14)

            PanelSeparator {
              foreground: root.bar.foreground
            }

            // Layout of the workspace in front of you.
            Column {
              width: parent.width
              spacing: Style.space(10)

              SectionTitle {
                title: strings.t("windows.layout")
                detail: root.wm.workspace !== ""
                  ? strings.t("windows.workspace").arg(Commons.I18n.formatNumber(Number(root.wm.workspace)))
                  : ""
              }

              OptionRow {
                width: parent.width
                section: "wslayout"
                options: root.layoutOptions
                current: root.wm.layout
              }
            }

            // Layout every workspace without one of its own starts in.
            Column {
              width: parent.width
              spacing: Style.space(10)

              SectionTitle {
                title: strings.t("windows.defaultLayout")
                detail: strings.t("windows.newWorkspaces")
              }

              OptionRow {
                width: parent.width
                section: "deflayout"
                options: root.layoutOptions
                current: root.wm.defaultLayout
              }
            }

            PanelSeparator {
              foreground: root.bar.foreground
            }

            // Scrolling layout: how wide windows open, and where the focused
            // one sits.
            SliderSection {
              section: "colwidth"
              title: strings.t("windows.width")
              detail: Commons.I18n.formatNumber(root.widthMin + Math.round(shownValue) * root.widthStep) + "%"
              minimum: 0
              maximum: (100 - root.widthMin) / root.widthStep
              value: (root.wm.columnWidth - root.widthMin) / root.widthStep
              onReleased: function(v) {
                root.setWm("column-width", root.widthMin + Math.round(v) * root.widthStep)
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(10)

              SectionTitle {
                title: strings.t("windows.focus")
              }

              OptionRow {
                width: parent.width
                section: "focusfit"
                options: root.focusOptions
                current: root.wm.focusFit
              }
            }

            PanelSeparator {
              foreground: root.bar.foreground
            }

            // Look of the windows, in every layout.
            SliderSection {
              section: "gaps"
              title: strings.t("windows.gaps")
              detail: Commons.I18n.formatNumber(Math.round(shownValue)) + "px"
              minimum: 0
              maximum: root.gapsMax
              value: root.wm.gaps
              onReleased: function(v) { root.setWm("gaps", Math.round(v)) }
            }

            Column {
              width: parent.width
              spacing: Style.space(10)

              SectionTitle {
                title: strings.t("windows.border")
              }

              OptionRow {
                width: parent.width
                section: "border"
                options: root.borderOptions
                current: String(root.wm.border)
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(10)

              SectionTitle {
                title: strings.t("windows.corners")
              }

              OptionRow {
                width: parent.width
                section: "corners"
                options: root.cornerOptions
                current: root.wm.corners
              }
            }

            Toggle {
              id: dimToggle
              width: parent.width
              label: strings.t("windows.dim")
              description: strings.t("windows.dimHint")
              checked: root.wm.dim
              hasCursor: root.cursorActive && root.focusSection === "dim"
              onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(dimToggle)
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              titleSize: Style.font.body
              activeFocusOnTab: false
              onClicked: root.setWm("dim", root.wm.dim ? "off" : "on")
              onHovered: function(isHovered) {
                if (!isHovered || root.reflowingText) return
                root.cursorActive = true
                root.focusSection = "dim"
                root.selectedIndex = -1
              }
            }
          }

          Item {
            width: parent.width
            height: Style.space(4)
          }
        }
      }
    }
  }

  // Section label on the left, current value or scope on the right.
  component SectionTitle: Item {
    id: sectionTitle
    property string title: ""
    property string detail: ""

    width: parent ? parent.width : 0
    implicitHeight: Math.max(sectionTitleText.implicitHeight, sectionDetailText.implicitHeight)

    PanelSectionHeader {
      id: sectionTitleText
      text: sectionTitle.title
      foreground: root.bar.foreground
      fontFamily: root.bar.fontFamily
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      id: sectionDetailText
      textFormat: Text.PlainText
      text: sectionTitle.detail
      visible: sectionTitle.detail !== ""
      color: Qt.darker(root.bar.foreground, 1.4)
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
      anchors.right: parent.right
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  // A row of equal-width pills, one chosen. `section` ties it to the cursor
  // model; picking a pill goes through root.chooseOption.
  component OptionRow: Grid {
    id: optionRow
    required property string section
    property var options: []
    property string current: ""

    columns: Math.max(1, options.length)
    spacing: Style.spacing.xs

    readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

    Repeater {
      model: optionRow.options

      Button {
        id: optionPill
        required property var modelData
        required property int index

        width: optionRow.cellWidth
        text: modelData.label
        iconText: modelData.icon || ""
        fontSize: Style.font.caption
        iconSize: Style.font.body
        foreground: root.bar.foreground
        fontFamily: root.bar.fontFamily
        horizontalPadding: Style.spacing.sm
        verticalPadding: Style.spacing.controlPaddingY
        bordered: true

        active: modelData.value === optionRow.current
        hasCursor: root.cursorActive && root.focusSection === optionRow.section && root.selectedIndex === index
        onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(optionPill)

        onClicked: root.chooseOption(optionRow.section, modelData.value)
        onHovered: function(isHovered) {
          if (!isHovered || root.reflowingText) return
          root.cursorActive = true
          root.focusSection = optionRow.section
          root.selectedIndex = index
        }
      }
    }
  }

  // Titled slider row. The value is applied when the knob is let go.
  component SliderSection: Column {
    id: sliderSection
    required property string section
    property string title: ""
    property string detail: ""
    property real minimum: 0
    property real maximum: 1
    property real value: 0
    readonly property real shownValue: sectionSlider.dragging ? sectionSlider.liveValue : value

    signal released(real value)

    width: parent ? parent.width : 0
    spacing: Style.space(6)

    SectionTitle {
      title: sliderSection.title
      detail: sliderSection.detail
    }

    CursorSurface {
      id: sliderSurface
      width: parent.width
      height: sectionSlider.implicitHeight + Style.spacing.controlGap
      hasCursor: root.cursorActive && root.focusSection === sliderSection.section && root.selectedIndex === -1
      onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(sliderSurface)
      foreground: root.bar.foreground
      outline: true

      PanelSlider {
        id: sectionSlider
        bar: root.bar
        anchors.fill: parent
        anchors.leftMargin: Style.space(6)
        anchors.rightMargin: Style.space(6)
        minimum: sliderSection.minimum
        maximum: sliderSection.maximum
        step: 1
        integer: true
        value: sliderSection.value
        onReleased: function(v) { sliderSection.released(v) }
      }

      HoverHandler {
        onHoveredChanged: if (hovered && !root.reflowingText) {
          root.cursorActive = true
          root.focusSection = sliderSection.section
          root.selectedIndex = -1
        }
      }
    }
  }

  component ScalePill: Button {
    id: pill
    required property string scaleValue
    required property int scaleIndex

    text: Commons.I18n.formatNumber(root.effectiveScale(scaleValue)) + "x"
    fontSize: Style.font.caption
    foreground: root.bar.foreground
    fontFamily: root.bar.fontFamily
    horizontalPadding: Style.spacing.sm
    verticalPadding: Style.spacing.controlPaddingY
    bordered: true

    active: root.activeScaleIndex() === scaleIndex
    hasCursor: root.cursorActive && root.focusSection === "scale" && root.selectedIndex === scaleIndex

    onClicked: root.setScale(scaleValue)
    onHovered: function(isHovered) {
      if (!isHovered || root.reflowingText) return
      root.cursorActive = true
      root.focusSection = "scale"
      root.selectedIndex = pill.scaleIndex
    }
  }

  component MonitorRow: CursorSurface {
    id: monitorRow
    required property var display
    required property int rowIndex

    readonly property bool isFocused: display && display.focused
    readonly property bool canToggle: display && (!display.enabled || root.enabledDisplayCount > 1)

    hasCursor: root.cursorActive && root.focusSection === "monitors" && root.selectedIndex === rowIndex
    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(monitorRow)
    current: isFocused
    foreground: root.bar.foreground
    fill: Style.hoverFillFor(root.bar.foreground, Commons.Color.accent)
    currentFill: Style.selectedFillFor(root.bar.foreground, Commons.Color.accent)
    implicitHeight: monitorInner.implicitHeight + Style.spacing.xl
    opacity: canToggle ? 1.0 : 0.45

    Row {
      id: monitorInner
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(6)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(8)

      Text {
        text: "󰍹"
        color: root.bar.foreground
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.title
        width: Style.space(22)
        horizontalAlignment: Text.AlignHCenter
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        textFormat: Text.PlainText
        text: monitorRow.display.focused
          ? Commons.I18n.t("monitor.displayFocused").arg(monitorRow.display.name)
          : monitorRow.display.name
        color: root.bar.foreground
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
        width: parent.width - Style.space(22) - Style.space(14) - Style.space(16)
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        textFormat: Text.PlainText
        text: monitorRow.display.enabled ? "󰄬" : ""
        color: root.bar.foreground
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.subtitle
        width: Style.space(14)
        horizontalAlignment: Text.AlignRight
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: monitorRow.canToggle ? Qt.PointingHandCursor : Qt.ArrowCursor
      onContainsMouseChanged: if (containsMouse && !root.reflowingText) {
        root.cursorActive = true
        root.focusSection = "monitors"
        root.selectedIndex = monitorRow.rowIndex
      }
      onClicked: if (monitorRow.canToggle) root.toggleDisplay(monitorRow.display.name, monitorRow.display.enabled)
    }
  }
}
