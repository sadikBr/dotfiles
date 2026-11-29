import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "Model.js" as Model

// Owns the Prayer plugin's state: settings, today's times, and the adhan
// player. Lives once for the whole shell (keepLoaded), so the adhan plays even
// with every panel closed, and only once however many monitors have a bar.
// Everything is computed locally from the saved coordinates — no network.
Item {
  id: root

  property var shell: null

  readonly property string statePath: Quickshell.env("HOME") + "/.local/state/omarchy-prayer.json"
  readonly property string bundledAdhan: Qt.resolvedUrl("sounds/adhan.opus").toString().replace(/^file:\/\//, "")

  property bool loaded: false
  property double now: Date.now()
  property var settings: Model.normalizeSettings({})

  // Which calls have already happened today, so a shell reload inside the
  // two-minute window never plays the same adhan twice.
  property string firedDay: ""
  property var fired: []

  // ---------------------------------------------------------------- derived

  property string day: Model.dayKey(new Date(now))
  readonly property var today: timesForOffset(0, day, settings)
  readonly property var tomorrow: timesForOffset(1, day, settings)
  readonly property var yesterday: timesForOffset(-1, day, settings)

  function timesForOffset(offset, _day, _settings) {
    var d = new Date()
    d.setHours(12, 0, 0, 0)
    d.setDate(d.getDate() + offset)
    return Model.timesFor(d, settings)
  }

  // The next prayer that has an adhan, rolling over to tomorrow's Fajr.
  readonly property var next: {
    var list = Model.ADHAN_PRAYERS
    for (var i = 0; i < list.length; i++)
      if (today[list[i]] > now) return { prayer: list[i], at: today[list[i]] }
    return { prayer: "fajr", at: tomorrow.fajr }
  }

  // The prayer whose time we are in, and when it began.
  readonly property var current: {
    var list = Model.ADHAN_PRAYERS
    for (var i = list.length - 1; i >= 0; i--)
      if (today[list[i]] <= now) return { prayer: list[i], at: today[list[i]] }
    return { prayer: "isha", at: yesterday.isha }
  }

  readonly property double untilNext: Math.max(0, next.at - now)
  readonly property real progress: next.at > current.at
    ? Math.min(1, Math.max(0, (now - current.at) / (next.at - current.at))) : 0

  // ------------------------------------------------------------- persistence

  function save() {
    stateFile.setText(JSON.stringify({
      version: 1,
      settings: settings,
      fired: { day: firedDay, prayers: fired }
    }, null, 2))
  }

  function load(raw) {
    var data = {}
    try { data = raw ? JSON.parse(raw) : {} } catch (e) { data = {} }
    if (!data || typeof data !== "object") data = {}
    settings = Model.normalizeSettings(data.settings)
    var f = data.fired && typeof data.fired === "object" ? data.fired : {}
    firedDay = typeof f.day === "string" ? f.day.slice(0, 10) : ""
    fired = Array.isArray(f.prayers) ? f.prayers.filter(function(p) { return typeof p === "string" }).slice(0, 20) : []
    loaded = true
    tick()
  }

  FileView {
    id: stateFile
    path: root.statePath
    blockLoading: true
    atomicWrites: true
    printErrors: false
    // Pick up hand edits to the state file without a shell restart.
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.load(text())
    onLoadFailed: root.load("")
  }

  Timer {
    id: saveTimer
    interval: 400
    onTriggered: root.save()
  }

  function commit() { if (loaded) saveTimer.restart() }

  // Flush a pending write on shutdown; never rewrite an untouched file.
  Component.onDestruction: if (loaded && saveTimer.running) save()

  function setSetting(key, value) {
    var next = Object.assign({}, settings)
    next[key] = value
    settings = Model.normalizeSettings(next)
    commit()
  }

  function setLocation(city, latitude, longitude) {
    var next = Object.assign({}, settings, { city: city, latitude: Number(latitude), longitude: Number(longitude) })
    settings = Model.normalizeSettings(next)
    commit()
  }

  function toggleAdhan(prayer) {
    var adhan = Object.assign({}, settings.adhan)
    adhan[prayer] = !adhan[prayer]
    setSetting("adhan", adhan)
  }

  function setOffset(prayer, minutes) {
    var offsets = Object.assign({}, settings.offsets)
    offsets[prayer] = minutes
    setSetting("offsets", offsets)
  }

  function cycleMethod(delta) {
    var order = Model.METHOD_ORDER
    var i = Math.max(0, order.indexOf(settings.method))
    setSetting("method", order[(i + delta + order.length) % order.length])
  }

  // -------------------------------------------------------------------- tick

  Timer {
    interval: 1000
    repeat: true
    running: root.loaded
    triggeredOnStart: true
    onTriggered: root.tick()
  }

  function markFired(key) {
    if (firedDay !== day) { firedDay = day; fired = [] }
    fired = fired.concat([key])
    commit()
  }

  function hasFired(key) {
    return firedDay === day && fired.indexOf(key) >= 0
  }

  function tick() {
    now = Date.now()
    var d = Model.dayKey(new Date(now))
    if (d !== day) day = d
    if (!loaded) return

    var list = Model.ADHAN_PRAYERS
    for (var i = 0; i < list.length; i++) {
      var p = list[i]
      var at = today[p]
      if (!isFinite(at)) continue

      // Reminder a few minutes before.
      var lead = settings.reminderMinutes * 60000
      if (settings.notify && lead > 0 && now >= at - lead && now < at - lead + 120000 && !hasFired("pre-" + p)) {
        markFired("pre-" + p)
        notify(Model.NAMES[p] + " in " + settings.reminderMinutes + " min",
          Model.ARABIC[p] + " · " + Model.hhmm(at), "normal")
      }

      // The call itself. More than two minutes late means the machine was
      // asleep or the shell was down; don't start an adhan out of nowhere.
      if (now >= at && now < at + 120000 && !hasFired(p)) {
        markFired(p)
        if (settings.notify)
          notify("It's time for " + Model.NAMES[p], Model.ARABIC[p] + " · " + Model.hhmm(at)
            + (settings.city ? " · " + settings.city : ""), "critical")
        if (settings.adhan[p]) playAdhan(p)
      }
    }
  }

  // ------------------------------------------------------------------ adhan

  property string playingPrayer: ""
  readonly property bool playing: player.running

  // A recording of your own at this path wins over the bundled one. It lives
  // outside the plugin folder so it never ends up in the dotfiles repo.
  readonly property string customAdhan: Quickshell.env("HOME") + "/.local/share/omarchy-prayer/adhan.opus"

  function playAdhan(prayer) {
    if (player.running) player.running = false
    playingPrayer = prayer || ""
    // Check for the custom file at play time, so dropping one in needs no reload.
    customCheck.running = false
    customCheck.running = true
  }

  function startPlayer(file) {
    player.command = ["mpv", "--no-video", "--no-terminal", "--really-quiet",
      "--volume=" + settings.volume, "--", file]
    player.running = true
  }

  function stopAdhan() {
    customCheck.running = false
    player.running = false
    playingPrayer = ""
  }

  Process {
    id: customCheck
    command: ["test", "-r", root.customAdhan]
    onExited: function(code) { root.startPlayer(code === 0 ? root.customAdhan : root.bundledAdhan) }
  }

  Process {
    id: player
    onExited: root.playingPrayer = ""
  }

  function notify(title, body, urgency) {
    Quickshell.execDetached(["notify-send", "-a", "Prayer Times", "-u", urgency || "normal",
      "-i", "preferences-system-time", String(title), String(body || "")])
  }

  // -------------------------------------------------------------------- IPC
  //   omarchy-shell bsadik.prayer next|times|stop|test|status

  ShellIpc {
    target: "bsadik.prayer"

    function stop(): void { root.stopAdhan() }
    function test(): void { root.playAdhan("") }
    function next(): string {
      return Model.NAMES[root.next.prayer] + " " + Model.hhmm(root.next.at) + " (in " + Model.shortCountdown(root.untilNext) + ")"
    }
    function times(): string {
      var out = []
      for (var i = 0; i < Model.PRAYERS.length; i++) {
        var p = Model.PRAYERS[i]
        out.push(Model.NAMES[p] + " " + Model.hhmm(root.today[p]))
      }
      return out.join("\n")
    }
    function status(): string {
      var t = {}
      for (var i = 0; i < Model.PRAYERS.length; i++) t[Model.PRAYERS[i]] = Model.hhmm(root.today[Model.PRAYERS[i]])
      return JSON.stringify({
        city: root.settings.city, method: root.settings.method, times: t,
        next: root.next.prayer, nextAt: Model.hhmm(root.next.at), playing: root.playing
      })
    }
  }
}
