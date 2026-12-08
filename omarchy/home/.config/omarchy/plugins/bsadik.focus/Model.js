.pragma library

// Pure helpers shared by the service and the panel: time formatting and the
// validation that every value read from the state file goes through.

var MAX_TODOS = 200
var MAX_TODO_LENGTH = 300
var MAX_TIMERS = 20
var MAX_LABEL_LENGTH = 60
var MAX_LAPS = 99

var DEFAULT_SETTINGS = {
  workMinutes: 15,
  shortBreakMinutes: 1,
  longBreakMinutes: 10,
  sessionsBeforeLong: 4,
  autoStartWork: true,
  allowSkip: true,
  allowPostpone: true,
  postponeMinutes: 2,
  warnBeforeBreak: true,
  sounds: true
}

// Bounds for each numeric setting: [min, max].
var SETTING_RANGES = {
  workMinutes: [1, 180],
  shortBreakMinutes: [1, 60],
  longBreakMinutes: [1, 120],
  sessionsBeforeLong: [1, 12],
  postponeMinutes: [1, 15]
}

function pad2(n) {
  return n < 10 ? "0" + n : String(n)
}

// 65000 -> "01:05", 3725000 -> "1:02:05". Rounds up so a countdown reads
// "00:01" during its final second rather than "00:00".
function clock(ms, roundUp) {
  var total = Math.max(0, roundUp ? Math.ceil(ms / 1000) : Math.floor(ms / 1000))
  var h = Math.floor(total / 3600)
  var m = Math.floor((total % 3600) / 60)
  var s = total % 60
  if (h > 0) return h + ":" + pad2(m) + ":" + pad2(s)
  return pad2(m) + ":" + pad2(s)
}

// Stopwatch reading with hundredths: "00:12.34" / "1:02:03.45".
function precise(ms) {
  var safe = Math.max(0, Math.floor(ms))
  return clock(safe, false) + "." + pad2(Math.floor((safe % 1000) / 10))
}

// Short human duration for captions: 90 -> "1 h 30 min", 15 -> "15 min".
function minutesLabel(minutes) {
  var h = Math.floor(minutes / 60)
  var m = minutes % 60
  if (h > 0 && m > 0) return h + " h " + m + " min"
  if (h > 0) return h + " h"
  return m + " min"
}

function clampInt(value, low, high, fallback) {
  var n = Math.round(Number(value))
  if (!isFinite(n)) return fallback
  return Math.min(high, Math.max(low, n))
}

function cleanText(value, maxLength) {
  return String(value === undefined || value === null ? "" : value)
    .replace(/[\u0000-\u001f\u007f]/g, " ")
    .trim()
    .slice(0, maxLength)
}

function finiteOr(value, fallback) {
  var n = Number(value)
  return isFinite(n) ? n : fallback
}

function newId() {
  return Date.now().toString(36) + Math.floor(Math.random() * 1e6).toString(36)
}

function normalizeSettings(raw) {
  var out = {}
  var src = raw && typeof raw === "object" ? raw : {}
  for (var key in DEFAULT_SETTINGS) {
    var fallback = DEFAULT_SETTINGS[key]
    if (typeof fallback === "boolean") {
      out[key] = typeof src[key] === "boolean" ? src[key] : fallback
    } else {
      var range = SETTING_RANGES[key]
      out[key] = clampInt(src[key], range[0], range[1], fallback)
    }
  }
  return out
}

function normalizeTodos(raw) {
  if (!Array.isArray(raw)) return []
  var out = []
  for (var i = 0; i < raw.length && out.length < MAX_TODOS; i++) {
    var t = raw[i]
    if (!t || typeof t !== "object") continue
    var text = cleanText(t.text, MAX_TODO_LENGTH)
    if (text === "") continue
    out.push({ id: cleanText(t.id, 40) || newId(), text: text, done: t.done === true })
  }
  return out
}

function normalizeTimers(raw) {
  if (!Array.isArray(raw)) return []
  var out = []
  for (var i = 0; i < raw.length && out.length < MAX_TIMERS; i++) {
    var t = raw[i]
    if (!t || typeof t !== "object") continue
    var duration = clampInt(t.durationMs, 1000, 24 * 3600 * 1000, 0)
    if (duration <= 0) continue
    out.push({
      id: cleanText(t.id, 40) || newId(),
      label: cleanText(t.label, MAX_LABEL_LENGTH),
      durationMs: duration,
      running: t.running === true,
      endAt: finiteOr(t.endAt, 0),
      remainingMs: clampInt(t.remainingMs, 0, duration, duration),
      ringing: t.ringing === true
    })
  }
  return out
}

function normalizeStopwatch(raw) {
  var src = raw && typeof raw === "object" ? raw : {}
  var laps = []
  if (Array.isArray(src.laps)) {
    for (var i = 0; i < src.laps.length && laps.length < MAX_LAPS; i++) {
      var lap = finiteOr(src.laps[i], -1)
      if (lap >= 0) laps.push(lap)
    }
  }
  return {
    running: src.running === true,
    startedAt: finiteOr(src.startedAt, 0),
    accumulatedMs: Math.max(0, finiteOr(src.accumulatedMs, 0)),
    laps: laps
  }
}

function normalizePomodoro(raw) {
  var src = raw && typeof raw === "object" ? raw : {}
  var phase = src.phase === "short" || src.phase === "long" ? src.phase : "work"
  return {
    active: src.active === true,
    running: src.running === true,
    phase: phase,
    endAt: finiteOr(src.endAt, 0),
    remainingMs: Math.max(0, finiteOr(src.remainingMs, 0)),
    phaseMs: Math.max(0, finiteOr(src.phaseMs, 0)),
    session: clampInt(src.session, 0, 12, 0),
    completedToday: clampInt(src.completedToday, 0, 1000, 0),
    day: cleanText(src.day, 10),
    pendingBreak: src.pendingBreak === "short" || src.pendingBreak === "long" ? src.pendingBreak : "",
    warned: src.warned === true
  }
}

function today() {
  var d = new Date()
  return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
}

// Material Design glyphs from the Nerd Font the shell already uses.
var Icons = {
  focus: String.fromCodePoint(0xF051B),     // timer-outline
  timer: String.fromCodePoint(0xF051F),     // timer-sand
  stopwatch: String.fromCodePoint(0xF13AB), // timer
  todo: String.fromCodePoint(0xF0756),      // format-list-checks
  checked: String.fromCodePoint(0xF0133),   // checkbox-marked-circle
  unchecked: String.fromCodePoint(0xF0130), // checkbox-blank-circle-outline
  close: String.fromCodePoint(0xF0156),
  plus: String.fromCodePoint(0xF0415),
  play: String.fromCodePoint(0xF040A),
  pause: String.fromCodePoint(0xF03E4),
  stop: String.fromCodePoint(0xF04DB),
  restart: String.fromCodePoint(0xF0709),
  trash: String.fromCodePoint(0xF09E7),
  coffee: String.fromCodePoint(0xF0176),
  skip: String.fromCodePoint(0xF04AD),
  settings: String.fromCodePoint(0xF08BB),
  lap: String.fromCodePoint(0xF023B),       // flag-variant
  bell: String.fromCodePoint(0xF009E),
  snooze: String.fromCodePoint(0xF068E),    // alarm-snooze
  minus: String.fromCodePoint(0xF0374),
  chevronDown: String.fromCodePoint(0xF0140),
  chevronUp: String.fromCodePoint(0xF0143),
  chevronRight: String.fromCodePoint(0xF0142),
  back: String.fromCodePoint(0xF004D),       // arrow-left
  sofa: String.fromCodePoint(0xF04B9)        // long break
}
