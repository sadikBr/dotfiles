// Pure schedule logic for the auto theme widget, kept apart from the QML so it
// can be tested on its own (node Model.test.js).

// "07:30" -> minutes since midnight, or the fallback when it isn't a time.
function parseTime(value, fallback) {
  var match = /^\s*(\d{1,2}):(\d{2})\s*$/.exec(String(value || ""))
  if (!match) return fallback
  var hours = parseInt(match[1], 10), minutes = parseInt(match[2], 10)
  if (hours > 23 || minutes > 59) return fallback
  return hours * 60 + minutes
}

// "light" or "dark" for a time of day. The light period runs from lightAt up
// to darkAt, wrapping past midnight when lightAt is the later of the two.
function period(nowMinutes, lightAt, darkAt) {
  if (lightAt === darkAt) return "light"
  if (lightAt < darkAt) return nowMinutes >= lightAt && nowMinutes < darkAt ? "light" : "dark"
  return nowMinutes >= lightAt || nowMinutes < darkAt ? "light" : "dark"
}

function pad(n) { return (n < 10 ? "0" : "") + n }

// Names the stretch of time `date` falls in, e.g. "dark@2026-11-29T19:00": the
// period plus the moment it began. It changes exactly when a switch is due, so
// the widget switches once per stretch and leaves a manual choice alone after.
function periodKey(date, lightAt, darkAt) {
  var now = date.getHours() * 60 + date.getMinutes()
  var current = period(now, lightAt, darkAt)
  var began = current === "light" ? lightAt : darkAt
  var start = new Date(date.getFullYear(), date.getMonth(), date.getDate())
  if (now < began) start.setDate(start.getDate() - 1)   // it began yesterday
  return current + "@" + start.getFullYear() + "-" + pad(start.getMonth() + 1) + "-" + pad(start.getDate())
    + "T" + pad(Math.floor(began / 60)) + ":" + pad(began % 60)
}

// Minutes from `date` until the next switch.
function minutesToNextSwitch(date, lightAt, darkAt) {
  var now = date.getHours() * 60 + date.getMinutes()
  var next = period(now, lightAt, darkAt) === "light" ? darkAt : lightAt
  var wait = next - now
  return wait > 0 ? wait : wait + 24 * 60
}

function formatTime(minutes) {
  return pad(Math.floor(minutes / 60)) + ":" + pad(minutes % 60)
}

function formatWait(minutes) {
  var hours = Math.floor(minutes / 60), rest = minutes % 60
  if (hours === 0) return rest + "min"
  return rest === 0 ? hours + "h" : hours + "h " + rest + "min"
}

// {"auto": bool, "handled": key} from the state file; defaults when unreadable.
function parseState(text) {
  var state = { auto: true, handled: "" }
  try {
    var data = JSON.parse(String(text || ""))
    if (data && typeof data.auto === "boolean") state.auto = data.auto
    if (data && typeof data.handled === "string") state.handled = data.handled.slice(0, 64)
  } catch (e) {}
  return state
}

if (typeof module !== "undefined") {
  module.exports = {
    parseTime: parseTime, period: period, periodKey: periodKey,
    minutesToNextSwitch: minutesToNextSwitch, formatTime: formatTime,
    formatWait: formatWait, parseState: parseState
  }
}
