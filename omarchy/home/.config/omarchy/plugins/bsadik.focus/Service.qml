import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Owns every piece of state for the Focus plugin — todos, countdown timers,
// the stopwatch and the pomodoro cycle — so it keeps running when no panel is
// open and stays identical across the per-monitor bars. Times are stored as
// absolute wall-clock deadlines, so a shell restart resumes exactly where it
// left off. During a break it covers every monitor with an overlay.
Item {
  id: root

  property var shell: null

  readonly property string statePath: Quickshell.env("HOME") + "/.local/state/omarchy-focus.json"
  readonly property string soundDir: "/usr/share/sounds/freedesktop/stereo/"

  property bool loaded: false
  property double now: Date.now()

  property var settings: Model.normalizeSettings({})
  property var todos: []
  property var timers: []
  property var stopwatch: Model.normalizeStopwatch({})
  property var pomo: Model.normalizePomodoro({})
  property var downloads: []

  // Set by an open panel showing the stopwatch so hundredths tick smoothly.
  property int fastTickRequests: 0

  // ---------------------------------------------------------------- derived

  readonly property bool breakActive: pomo.active && pomo.running && pomo.phase !== "work"
  readonly property double pomoRemainingMs: !pomo.active ? phaseLength("work")
    : (pomo.running ? Math.max(0, pomo.endAt - now) : pomo.remainingMs)
  readonly property real pomoProgress: pomo.active && pomo.phaseMs > 0
    ? Math.min(1, Math.max(0, 1 - pomoRemainingMs / pomo.phaseMs)) : 0
  readonly property double stopwatchMs: stopwatch.accumulatedMs + (stopwatch.running ? Math.max(0, now - stopwatch.startedAt) : 0)
  readonly property int openTodoCount: {
    var n = 0
    for (var i = 0; i < todos.length; i++) if (!todos[i].done) n++
    return n
  }
  readonly property bool anyRinging: {
    for (var i = 0; i < timers.length; i++) if (timers[i].ringing) return true
    return false
  }
  readonly property var nextTimer: {
    var best = null
    for (var i = 0; i < timers.length; i++) {
      var t = timers[i]
      if (t.running && (!best || t.endAt < best.endAt)) best = t
    }
    return best
  }
  readonly property bool needsTick: (pomo.active && pomo.running) || stopwatch.running || nextTimer !== null

  function timerRemaining(t) {
    return t.running ? Math.max(0, t.endAt - now) : t.remainingMs
  }

  function phaseLength(phase) {
    var minutes = phase === "short" ? settings.shortBreakMinutes
      : phase === "long" ? settings.longBreakMinutes : settings.workMinutes
    return minutes * 60000
  }

  // ------------------------------------------------------------- persistence

  function commit() {
    // Reassign so bindings that read nested fields notice the change.
    pomo = Object.assign({}, pomo)
    if (loaded) saveTimer.restart()
  }

  function save() {
    stateFile.setText(JSON.stringify({
      version: 1,
      settings: settings,
      todos: todos,
      timers: timers,
      stopwatch: stopwatch,
      pomodoro: pomo,
      downloads: downloads
    }, null, 2))
  }

  function load(raw) {
    var data = {}
    try { data = raw ? JSON.parse(raw) : {} } catch (e) { data = {} }
    if (!data || typeof data !== "object") data = {}
    settings = Model.normalizeSettings(data.settings)
    todos = Model.normalizeTodos(data.todos)
    timers = Model.normalizeTimers(data.timers)
    stopwatch = Model.normalizeStopwatch(data.stopwatch)
    pomo = Model.normalizePomodoro(data.pomodoro)
    downloads = Model.normalizeDownloads(data.downloads)
    loaded = true
    startNextDownload()
    tick()
  }

  FileView {
    id: stateFile
    path: root.statePath
    blockLoading: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.load(text())
    onLoadFailed: root.load("")
  }

  Timer {
    id: saveTimer
    interval: 400
    onTriggered: root.save()
  }

  // Save on shutdown/reload so a running stopwatch or timer is never lost.
  Component.onDestruction: if (loaded) save()

  // -------------------------------------------------------------------- tick

  Timer {
    id: ticker
    interval: root.fastTickRequests > 0 && root.stopwatch.running ? 40 : 250
    repeat: true
    running: root.loaded && root.needsTick
    triggeredOnStart: true
    onTriggered: root.tick()
  }

  // Keeps the day counter honest and catches state left over from before a
  // restart even while nothing is ticking.
  Timer {
    interval: 60000
    repeat: true
    running: root.loaded
    onTriggered: root.tick()
  }

  function tick() {
    now = Date.now()
    if (!loaded) return

    var day = Model.today()
    if (pomo.day !== day) {
      pomo.day = day
      pomo.completedToday = 0
      commit()
    }

    tickTimers()
    tickPomodoro()
  }

  function tickTimers() {
    var changed = false
    var finished = []
    var next = timers.map(function(t) {
      if (t.running && t.endAt <= now) {
        changed = true
        finished.push(t)
        return Object.assign({}, t, { running: false, remainingMs: 0, ringing: true })
      }
      return t
    })
    if (!changed) return
    timers = next
    commit()
    for (var i = 0; i < finished.length; i++) {
      var label = finished[i].label || Model.minutesLabel(Math.round(finished[i].durationMs / 60000)) + " timer"
      notify("Timer finished", label, "critical")
    }
    playSound("alarm-clock-elapsed.oga")
  }

  function tickPomodoro() {
    if (!pomo.active || !pomo.running) return
    var remaining = pomo.endAt - now

    if (pomo.phase === "work" && !pomo.warned && settings.warnBeforeBreak
        && pomo.phaseMs > 60000 && remaining <= 30000 && remaining > 0) {
      pomo.warned = true
      commit()
      notify("Break in 30 seconds", "Wrap up what you're doing.", "normal")
    }

    if (remaining > 0) return

    // More than two minutes late means the machine was asleep or the shell
    // was down. Don't ambush the user with a break for time they weren't here.
    if (-remaining > 120000) {
      if (pomo.phase === "long") pomo.session = 0
      startWork(true)
      return
    }
    finishPhase()
  }

  // --------------------------------------------------------------- pomodoro

  function startWork(running) {
    var length = phaseLength("work")
    pomo.active = true
    pomo.phase = "work"
    pomo.phaseMs = length
    pomo.warned = false
    pomo.running = running
    pomo.endAt = now + length
    pomo.remainingMs = length
    commit()
  }

  function startBreak(kind) {
    var length = phaseLength(kind)
    pomo.active = true
    pomo.phase = kind
    pomo.phaseMs = length
    pomo.running = true
    pomo.endAt = now + length
    pomo.remainingMs = length
    pomo.pendingBreak = ""
    commit()
    playSound("bell.oga")
  }

  function nextBreakKind() {
    return (pomo.session + 1) % settings.sessionsBeforeLong === 0 ? "long" : "short"
  }

  function finishPhase() {
    if (pomo.phase === "work") {
      // A postponed break comes back as the same kind, without counting the
      // extra minutes as another focus session.
      if (pomo.pendingBreak) {
        startBreak(pomo.pendingBreak)
        return
      }
      var kind = nextBreakKind()
      pomo.session = pomo.session + 1
      pomo.completedToday = pomo.completedToday + 1
      startBreak(kind)
      return
    }

    if (pomo.phase === "long") pomo.session = 0
    var auto = settings.autoStartWork
    startWork(auto)
    playSound("complete.oga")
    if (!auto) notify("Break is over", "Start the next focus session when you're ready.", "normal")
  }

  function pomodoroStart() {
    now = Date.now()
    if (!pomo.active) { startWork(true); return }
    if (pomo.running) return
    pomo.running = true
    pomo.endAt = now + pomo.remainingMs
    commit()
  }

  function pomodoroPause() {
    now = Date.now()
    if (!pomo.active || !pomo.running || pomo.phase !== "work") return
    pomo.remainingMs = Math.max(0, pomo.endAt - now)
    pomo.running = false
    commit()
  }

  function pomodoroToggle() {
    if (pomo.active && pomo.running) pomodoroPause()
    else pomodoroStart()
  }

  function pomodoroStop() {
    pomo.active = false
    pomo.running = false
    pomo.phase = "work"
    pomo.session = 0
    pomo.pendingBreak = ""
    pomo.warned = false
    commit()
  }

  // Jump straight to the end of the current phase.
  function pomodoroSkip() {
    now = Date.now()
    if (!pomo.active) return
    if (pomo.phase !== "work" && !settings.allowSkip) return
    finishPhase()
  }

  function breakNow() {
    now = Date.now()
    if (breakActive) return
    var kind = nextBreakKind()
    pomo.session = pomo.session + 1
    startBreak(kind)
  }

  function postponeBreak() {
    now = Date.now()
    if (!breakActive || !settings.allowPostpone) return
    var kind = pomo.phase
    var length = settings.postponeMinutes * 60000
    pomo.phase = "work"
    pomo.pendingBreak = kind
    pomo.phaseMs = length
    pomo.endAt = now + length
    pomo.remainingMs = length
    pomo.warned = true
    commit()
  }

  function setSetting(key, value) {
    var next = Object.assign({}, settings)
    next[key] = value
    settings = Model.normalizeSettings(next)
    // A paused, untouched focus session picks up a new length right away.
    if (pomo.active && !pomo.running && pomo.phase === "work" && pomo.remainingMs === pomo.phaseMs) {
      pomo.phaseMs = phaseLength("work")
      pomo.remainingMs = pomo.phaseMs
    }
    commit()
  }

  // ----------------------------------------------------------------- timers

  function addTimer(minutes, label) {
    if (timers.length >= Model.MAX_TIMERS) return
    var duration = Model.clampInt(minutes, 1, 1440, 5) * 60000
    now = Date.now()
    timers = timers.concat([{
      id: Model.newId(),
      label: Model.cleanText(label, Model.MAX_LABEL_LENGTH),
      durationMs: duration,
      running: true,
      endAt: now + duration,
      remainingMs: duration,
      ringing: false
    }])
    commit()
  }

  function updateTimer(id, change) {
    timers = timers.map(function(t) { return t.id === id ? Object.assign({}, t, change(t)) : t })
    commit()
  }

  function toggleTimer(id) {
    now = Date.now()
    updateTimer(id, function(t) {
      if (t.ringing || (!t.running && t.remainingMs <= 0))
        return { running: true, ringing: false, endAt: now + t.durationMs, remainingMs: t.durationMs }
      if (t.running) return { running: false, remainingMs: Math.max(0, t.endAt - now) }
      return { running: true, endAt: now + t.remainingMs }
    })
  }

  function resetTimer(id) {
    updateTimer(id, function(t) { return { running: false, ringing: false, remainingMs: t.durationMs } })
  }

  function removeTimer(id) {
    timers = timers.filter(function(t) { return t.id !== id })
    commit()
  }

  // -------------------------------------------------------------- stopwatch

  function stopwatchToggle() {
    now = Date.now()
    var s = Object.assign({}, stopwatch)
    if (s.running) {
      s.accumulatedMs += Math.max(0, now - s.startedAt)
      s.running = false
    } else {
      s.startedAt = now
      s.running = true
    }
    stopwatch = s
    commit()
  }

  function stopwatchLap() {
    if (!stopwatch.running || stopwatch.laps.length >= Model.MAX_LAPS) return
    now = Date.now()
    var s = Object.assign({}, stopwatch)
    s.laps = s.laps.concat([stopwatchMs])
    stopwatch = s
    commit()
  }

  function stopwatchReset() {
    stopwatch = Model.normalizeStopwatch({})
    commit()
  }

  // ------------------------------------------------------------------ todos

  function addTodo(text) {
    var clean = Model.cleanText(text, Model.MAX_TODO_LENGTH)
    if (clean === "" || todos.length >= Model.MAX_TODOS) return false
    todos = [{ id: Model.newId(), text: clean, done: false }].concat(todos)
    commit()
    return true
  }

  function toggleTodo(id) {
    todos = todos.map(function(t) { return t.id === id ? Object.assign({}, t, { done: !t.done }) : t })
    commit()
  }

  function removeTodo(id) {
    todos = todos.filter(function(t) { return t.id !== id })
    commit()
  }

  function clearDoneTodos() {
    todos = todos.filter(function(t) { return !t.done })
    commit()
  }

  // -------------------------------------------------------------- downloads
  //
  // One at a time, through media-download beside this file. The list is
  // saved; the live progress of the one running is kept apart so it doesn't
  // rewrite the state file several times a second.

  readonly property string downloadScript: decodeURIComponent(String(Qt.resolvedUrl("media-download")).replace(/^file:\/\//, ""))
  property string downloadDir: Quickshell.env("HOME") + "/Downloads"
  property string activeDownload: ""
  property real dlPercent: 0
  property string dlSpeed: ""
  property string dlEta: ""
  property string dlLastError: ""
  property string dlFile: ""
  property bool dlCancelling: false
  readonly property int activeDownloads: {
    var n = 0
    for (var i = 0; i < downloads.length; i++)
      if (downloads[i].state === "queued" || downloads[i].state === "running") n++
    return n
  }

  Process {
    running: true
    command: ["xdg-user-dir", "DOWNLOAD"]
    stdout: StdioCollector {
      onStreamFinished: {
        var dir = text.trim()
        if (/^\/[^\n]+$/.test(dir) && dir !== Quickshell.env("HOME")) root.downloadDir = dir
      }
    }
  }

  function findDownload(id) {
    for (var i = 0; i < downloads.length; i++) if (downloads[i].id === id) return downloads[i]
    return null
  }

  function updateDownload(id, change) {
    downloads = downloads.map(function(d) { return d.id === id ? Object.assign({}, d, change) : d })
    commit()
  }

  // Returns false for something that isn't a link.
  function addDownload(url, mode) {
    var clean = String(url || "").trim()
    if (!Model.isMediaUrl(clean)) return false
    // Spotify only gives audio.
    var kind = Model.mediaSite(clean).key === "spotify" ? "audio" : (mode === "audio" ? "audio" : "video")
    var item = { id: Model.newId(), url: clean, mode: kind, title: "", state: "queued", file: "", error: "" }
    // Newest on top; the oldest finished ones make room.
    var next = [item].concat(downloads)
    while (next.length > Model.MAX_DOWNLOADS) {
      var drop = -1
      for (var i = next.length - 1; i >= 0; i--)
        if (next[i].state !== "queued" && next[i].state !== "running") { drop = i; break }
      if (drop < 0) return false
      next.splice(drop, 1)
    }
    downloads = next
    commit()
    startNextDownload()
    return true
  }

  function startNextDownload() {
    if (!loaded || downloadProc.running) return
    // Oldest queued first.
    var next = null
    for (var i = downloads.length - 1; i >= 0; i--) if (downloads[i].state === "queued") { next = downloads[i]; break }
    if (!next) return
    activeDownload = next.id
    dlPercent = 0
    dlSpeed = ""
    dlEta = ""
    dlLastError = ""
    dlFile = ""
    dlCancelling = false
    updateDownload(next.id, { state: "running", error: "" })
    downloadProc.command = [downloadScript, next.mode, String(settings.videoHeight),
      settings.browserLogin ? "1" : "0", downloadDir, "--", next.url]
    downloadProc.running = true
  }

  function downloadLine(line) {
    var progress = Model.parseProgress(line)
    if (progress) {
      dlPercent = progress.percent
      dlSpeed = progress.speed
      dlEta = progress.eta
      return
    }
    if (line.indexOf("TITLE ") === 0) {
      var title = Model.cleanText(line.slice(6), 200)
      if (title !== "") updateDownload(activeDownload, { title: title })
    } else if (line.indexOf("FILE ") === 0) {
      var file = line.slice(5).trim()
      if (file.charAt(0) === "/") dlFile = file
    } else if (/^ERROR:? /.test(line)) {
      // yt-dlp: "ERROR: [youtube] abc: Video unavailable"
      dlLastError = Model.cleanText(line.replace(/^ERROR:? /, "").replace(/^\[[^\]]*\] /, ""), 300)
    } else {
      // spotDL: Downloaded "Artist - Title": https://…
      var saved = /^Downloaded "(.+)":/.exec(line)
      if (saved) {
        var name = Model.cleanText(saved[1], 200)
        updateDownload(activeDownload, { title: name })
        if (name.indexOf("/") < 0) dlFile = root.downloadDir + "/" + name + ".mp3"
      } else if (/(LookupError|AudioProviderError|Traceback)/.test(line)) {
        dlLastError = Model.cleanText(line, 300)
      }
    }
  }

  function downloadExited(code) {
    var id = activeDownload
    var item = findDownload(id)
    activeDownload = ""
    if (item) {
      var name = item.title || Model.mediaSite(item.url).label
      if (dlCancelling) {
        updateDownload(id, { state: "cancelled" })
      } else if (code === 0 && dlFile !== "") {
        updateDownload(id, { state: "done", file: dlFile, error: "" })
        notify("Downloaded", name, "normal")
      } else {
        var error = dlLastError || "The download didn't finish"
        if (/log ?in|sign ?in|cookies|private|rate.?limit/i.test(error) && !settings.browserLogin)
          error += " · Try turning on \"Use my browser's login\" in settings"
        updateDownload(id, { state: "failed", error: error })
        notify("Download failed", name + ": " + error, "normal")
      }
    }
    startNextDownload()
  }

  Process {
    id: downloadProc
    stdout: SplitParser { onRead: function(line) { root.downloadLine(line) } }
    onExited: function(code) { root.downloadExited(code) }
  }

  function cancelDownload(id) {
    var item = findDownload(id)
    if (!item) return
    if (item.state === "running" && activeDownload === id) {
      dlCancelling = true
      // The script exec'd the downloader, so this stops it.
      downloadProc.signal(15)
    } else if (item.state === "queued") {
      updateDownload(id, { state: "cancelled" })
    }
  }

  function retryDownload(id) {
    var item = findDownload(id)
    if (!item || item.state === "queued" || item.state === "running") return
    updateDownload(id, { state: "queued", error: "" })
    startNextDownload()
  }

  function removeDownload(id) {
    var item = findDownload(id)
    if (!item) return
    if (item.state === "running") { cancelDownload(id); return }
    downloads = downloads.filter(function(d) { return d.id !== id })
    commit()
  }

  function clearFinishedDownloads() {
    downloads = downloads.filter(function(d) { return d.state === "queued" || d.state === "running" })
    commit()
  }

  function openDownload(id) {
    var item = findDownload(id)
    if (item && item.file) Quickshell.execDetached(["xdg-open", item.file])
  }

  function showDownloadFolder(id) {
    var item = findDownload(id)
    var file = item && item.file ? item.file : ""
    Quickshell.execDetached(["xdg-open", file ? file.slice(0, file.lastIndexOf("/")) || "/" : downloadDir])
  }

  // ------------------------------------------------------------- side effects

  function notify(title, body, urgency) {
    Quickshell.execDetached(["notify-send", "-a", "Focus", "-u", urgency || "normal",
      "-i", "alarm-symbolic", String(title), String(body || "")])
  }

  function playSound(file) {
    if (!settings.sounds) return
    Quickshell.execDetached(["pw-play", soundDir + file])
  }

  // -------------------------------------------------------------------- IPC
  //   omarchy-shell bsadik.focus start|pause|toggle|stop|skip|breakNow|endBreak|status
  //   omarchy-shell bsadik.focus addTodo "Buy milk"
  //   omarchy-shell bsadik.focus addTimer 10 "Tea"
  //   omarchy-shell bsadik.focus stopwatch|lap|resetStopwatch
  //   omarchy-shell bsadik.focus download "https://youtu.be/…" video|audio

  ShellIpc {
    target: "bsadik.focus"

    function start(): void { root.pomodoroStart() }
    function pause(): void { root.pomodoroPause() }
    function toggle(): void { root.pomodoroToggle() }
    function stop(): void { root.pomodoroStop() }
    function skip(): void { root.pomodoroSkip() }
    function breakNow(): void { root.breakNow() }
    function addTodo(text: string): void { root.addTodo(text) }
    function addTimer(minutes: int, label: string): void { root.addTimer(minutes, label) }
    function stopwatch(): void { root.stopwatchToggle() }
    // omarchy-shell bsadik.focus download "https://…" video|audio
    function download(url: string, mode: string): string { return root.addDownload(url, mode) ? "queued" : "not a link" }
    function lap(): void { root.stopwatchLap() }
    function resetStopwatch(): void { root.stopwatchReset() }
    // Ends a break even in strict mode: the escape hatch from a TTY.
    function endBreak(): void { if (root.breakActive) root.finishPhase() }
    function status(): string {
      return JSON.stringify({
        active: root.pomo.active, running: root.pomo.running, phase: root.pomo.phase,
        remaining: Model.clock(root.pomoRemainingMs, true), session: root.pomo.session,
        completedToday: root.pomo.completedToday, openTodos: root.openTodoCount
      })
    }
  }

  // ---------------------------------------------------------- break overlay

  readonly property var breakTips: [
    "Stand up and stretch your back and shoulders.",
    "Look at something far away to rest your eyes.",
    "Drink a glass of water.",
    "Take a few slow, deep breaths.",
    "Walk around for a minute.",
    "Roll your neck and loosen your wrists."
  ]
  property int tipIndex: 0
  onBreakActiveChanged: {
    if (!breakActive) return
    tipIndex = Math.floor(Math.random() * breakTips.length)
    wallpaperProbe.running = true
  }
  // A long break has time for more than one tip.
  Timer {
    interval: 20000
    repeat: true
    running: root.breakActive && root.pomo.phase === "long"
    onTriggered: root.tipIndex = (root.tipIndex + 1) % root.breakTips.length
  }

  // The wallpaper behind the break, blurred. Taken by its real path: the
  // `current/background` link keeps one name from theme to theme, and an
  // image cached under it would outlive a theme switch.
  property string wallpaper: ""
  Process {
    id: wallpaperProbe
    command: ["readlink", "-f", Quickshell.env("HOME") + "/.local/state/omarchy/current/background"]
    stdout: StdioCollector {
      onStreamFinished: {
        var path = text.trim()
        root.wallpaper = /^\/[^\n]*\.(png|jpe?g|webp|bmp)$/i.test(path) ? path : ""
      }
    }
  }

  // Breathing: in for four seconds, out for four, while a break is on.
  property bool inhale: false
  readonly property bool breathing: breakActive && Style.duration(1000) > 0
  Timer {
    interval: 4000
    repeat: true
    running: root.breathing
    triggeredOnStart: true
    onTriggered: root.inhale = !root.inhale
    onRunningChanged: if (!running) root.inhale = false
  }

  readonly property string breakEnds: breakActive ? Qt.formatTime(new Date(pomo.endAt), "HH:mm") : ""

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: overlay
      required property var modelData
      screen: modelData

      visible: root.breakActive
      color: "transparent"
      anchors { top: true; left: true; bottom: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "omarchy-focus-break"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      readonly property color fg: Commons.Color.foreground
      readonly property color bg: Commons.Color.background
      readonly property color accent: Commons.Color.accent
      readonly property bool longBreak: root.pomo.phase === "long"
      readonly property real ringSize: Math.min(width, height) * 0.34
      readonly property int doneInCycle: longBreak ? root.settings.sessionsBeforeLong
        : root.pomo.session % root.settings.sessionsBeforeLong

      Rectangle {
        id: scrim
        anchors.fill: parent
        color: overlay.bg
        opacity: overlay.visible ? 1 : 0
        clip: true
        focus: true

        // Swallow every key and pointer event so nothing reaches the windows
        // below; P and S postpone and skip where that is allowed.
        Keys.onPressed: function(event) {
          event.accepted = true
          if (event.key === Qt.Key_P && root.settings.allowPostpone) root.postponeBreak()
          else if (event.key === Qt.Key_S && root.settings.allowSkip) root.pomodoroSkip()
        }
        MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: function(w) { w.accepted = true } }

        Behavior on opacity { NumberAnimation { duration: Style.duration(260); easing.type: Easing.OutCubic } }

        // The wallpaper, soft and dimmed, so the break sits on the desktop
        // rather than in front of it.
        Image {
          id: wallpaperImage
          anchors.fill: parent
          anchors.margins: -Style.space(40)
          visible: false
          source: root.wallpaper !== "" ? "file://" + root.wallpaper : ""
          sourceSize.width: 640
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
        }
        MultiEffect {
          anchors.fill: wallpaperImage
          source: wallpaperImage
          visible: wallpaperImage.status === Image.Ready
          blurEnabled: true
          blur: 1
          blurMax: 64
          saturation: -0.1
        }
        Rectangle {
          anchors.fill: parent
          color: overlay.bg
          opacity: wallpaperImage.status === Image.Ready ? 0.78 : 1
        }

        Column {
          id: card
          anchors.centerIn: parent
          width: Math.min(parent.width - Style.space(48), Style.space(640))
          spacing: Style.space(26)
          scale: scrim.opacity < 1 ? 0.97 : 1
          Behavior on scale { NumberAnimation { duration: Style.duration(260); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

          // Which break, and the invitation.
          Column {
            width: parent.width
            spacing: Style.space(12)

            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              width: badge.implicitWidth + Style.space(24)
              height: badge.implicitHeight + Style.space(10)
              radius: height / 2
              color: Util.alpha(overlay.accent, 0.14)
              border.width: 1
              border.color: Util.alpha(overlay.accent, 0.4)

              Row {
                id: badge
                anchors.centerIn: parent
                spacing: Style.space(8)
                BreakText {
                  text: Model.Icons.coffee
                  color: overlay.accent
                  font.pixelSize: Style.font.body
                }
                BreakText {
                  text: overlay.longBreak ? "LONG BREAK" : "SHORT BREAK"
                  color: overlay.accent
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  font.letterSpacing: 2
                }
              }
            }

            BreakText {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.WordWrap
              text: "Step away for " + Model.minutesLabel(Math.max(1, Math.round(root.pomo.phaseMs / 60000)))
              font.pixelSize: Math.round(Style.font.display * 1.15)
              font.bold: true
            }
          }

          // The countdown ring, with a breathing guide inside it.
          Item {
            width: overlay.ringSize
            height: width
            anchors.horizontalCenter: parent.horizontalCenter

            Rectangle {
              anchors.centerIn: parent
              width: parent.width * 0.86
              height: width
              radius: width / 2
              color: overlay.accent
              opacity: 0.1
              scale: root.inhale ? 1 : 0.62
              Behavior on scale { NumberAnimation { duration: Style.duration(4000); easing.type: Easing.InOutSine } }
            }

            ProgressRing {
              anchors.fill: parent
              progress: root.pomoProgress
              thickness: Math.max(6, overlay.ringSize * 0.03)
              trackColor: Util.alpha(overlay.fg, 0.1)
              barColor: overlay.accent
            }

            Column {
              anchors.centerIn: parent
              spacing: Style.space(4)

              BreakText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Model.clock(root.pomoRemainingMs, true)
                font.pixelSize: overlay.ringSize * 0.24
                font.bold: true
              }
              BreakText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.breathing ? (root.inhale ? "Breathe in" : "Breathe out") : "of " + Model.minutesLabel(Math.round(root.pomo.phaseMs / 60000))
                color: Util.alpha(overlay.fg, 0.6)
                font.pixelSize: Style.font.subtitle
              }
            }
          }

          // Something to do with the time.
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, tipRow.implicitWidth + Style.space(40))
            height: tipRow.implicitHeight + Style.space(24)
            radius: Style.cornerRadius
            color: Util.alpha(overlay.fg, 0.05)
            border.width: 1
            border.color: Util.alpha(overlay.fg, 0.1)

            Row {
              id: tipRow
              anchors.centerIn: parent
              spacing: Style.space(12)
              BreakText {
                anchors.verticalCenter: parent.verticalCenter
                text: String.fromCodePoint(0xF0335)
                color: overlay.accent
                font.pixelSize: Style.font.heading
              }
              BreakText {
                id: tipText
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, card.width - Style.space(100))
                wrapMode: Text.WordWrap
                text: root.breakTips[root.tipIndex]
                color: Util.alpha(overlay.fg, 0.85)
                font.pixelSize: Style.font.heading
              }
            }
          }

          // Where this break falls in the cycle.
          Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(10)

            SessionDots {
              anchors.horizontalCenter: parent.horizontalCenter
              count: root.settings.sessionsBeforeLong
              filled: overlay.doneInCycle
              color: overlay.accent
              dotSize: Style.space(9)
            }
            BreakText {
              anchors.horizontalCenter: parent.horizontalCenter
              text: overlay.longBreak ? "Cycle complete. Well done."
                : overlay.doneInCycle + " of " + root.settings.sessionsBeforeLong + " sessions before the long break"
              color: Util.alpha(overlay.fg, 0.55)
              font.pixelSize: Style.font.bodySmall
            }
          }

          Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(10)
            visible: root.settings.allowPostpone || root.settings.allowSkip

            Row {
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Style.space(12)

              Button {
                visible: root.settings.allowPostpone
                text: "Postpone " + root.settings.postponeMinutes + " min"
                iconText: Model.Icons.snooze
                bordered: true
                foreground: overlay.fg
                fontFamily: Style.font.family
                horizontalPadding: Style.space(20)
                verticalPadding: Style.space(10)
                onClicked: root.postponeBreak()
              }

              Button {
                visible: root.settings.allowSkip
                text: "Skip break"
                iconText: Model.Icons.skip
                bordered: true
                foreground: overlay.fg
                fontFamily: Style.font.family
                horizontalPadding: Style.space(20)
                verticalPadding: Style.space(10)
                onClicked: root.pomodoroSkip()
              }
            }

            BreakText {
              anchors.horizontalCenter: parent.horizontalCenter
              text: [root.settings.allowPostpone ? "P to postpone" : "", root.settings.allowSkip ? "S to skip" : ""]
                .filter(function(s) { return s !== "" }).join("  ·  ")
              color: Util.alpha(overlay.fg, 0.4)
              font.pixelSize: Style.font.caption
            }
          }
        }

        BreakText {
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(28)
          anchors.horizontalCenter: parent.horizontalCenter
          text: "Back to focus at " + root.breakEnds + "  ·  "
            + (root.pomo.completedToday === 1 ? "1 focus session today" : root.pomo.completedToday + " focus sessions today")
          color: Util.alpha(overlay.fg, 0.45)
          font.pixelSize: Style.font.body
        }
      }
    }
  }

  component BreakText: Text {
    textFormat: Text.PlainText
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }
}
