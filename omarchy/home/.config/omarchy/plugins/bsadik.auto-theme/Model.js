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

// The key of the stretch already dealt with, from the state file.
function parseState(text) {
  try {
    var data = JSON.parse(String(text || ""))
    if (data && typeof data.handled === "string") return data.handled.slice(0, 64)
  } catch (e) {}
  return ""
}

function isThemeName(value) {
  return typeof value === "string" && /^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/.test(value)
}

// The saved configuration laid over `defaults`; anything missing or malformed
// keeps its default.
function parseConfig(text, defaults) {
  var config = {
    auto: defaults.auto, lightAt: defaults.lightAt, darkAt: defaults.darkAt,
    light: defaults.light, dark: defaults.dark, nightlight: defaults.nightlight
  }
  try {
    var data = JSON.parse(String(text || ""))
    if (!data || typeof data !== "object") return config
    if (typeof data.auto === "boolean") config.auto = data.auto
    if (typeof data.nightlight === "boolean") config.nightlight = data.nightlight
    config.lightAt = parseTime(data.lightAt, config.lightAt)
    config.darkAt = parseTime(data.darkAt, config.darkAt)
    if (isThemeName(data.light)) config.light = data.light
    if (isThemeName(data.dark)) config.dark = data.dark
  } catch (e) {}
  return config
}

// A time of day moved by `delta` minutes, wrapping around midnight.
function stepTime(minutes, delta) {
  return (((minutes + delta) % 1440) + 1440) % 1440
}

// "slug<TAB>mode" lines -> [{ name, mode }], sorted by name.
function parseThemes(text) {
  var seen = {}, themes = []
  String(text || "").split("\n").forEach(function(line) {
    var parts = line.split("\t")
    if (!isThemeName(parts[0]) || seen[parts[0]]) return
    seen[parts[0]] = true
    themes.push({ name: parts[0], mode: parts[1] === "light" ? "light" : "dark" })
  })
  themes.sort(function(a, b) { return a.name < b.name ? -1 : (a.name > b.name ? 1 : 0) })
  return themes
}

// Names of the themes of one mode, always including `current` so a choice
// that is not in the list (a theme of the other mode, or one since removed)
// still shows and can be stepped away from.
function themeChoices(themes, mode, current) {
  var names = themes.filter(function(t) { return t.mode === mode }).map(function(t) { return t.name })
  if (current && names.indexOf(current) === -1) names.unshift(current)
  return names
}

// The entry `direction` steps from `current`, wrapping at the ends.
function cycle(list, current, direction) {
  if (!list.length) return current
  var index = list.indexOf(current)
  if (index === -1) return list[0]
  return list[(index + direction + list.length) % list.length]
}

// "azure-dark" -> "Azure Dark"
function themeLabel(name) {
  return String(name || "").split(/[-_]+/).filter(function(w) { return w !== "" })
    .map(function(w) { return w.charAt(0).toUpperCase() + w.slice(1) }).join(" ")
}

if (typeof module !== "undefined") {
  module.exports = {
    parseTime: parseTime, period: period, periodKey: periodKey,
    minutesToNextSwitch: minutesToNextSwitch, formatTime: formatTime,
    formatWait: formatWait, parseState: parseState, parseConfig: parseConfig,
    isThemeName: isThemeName, stepTime: stepTime, parseThemes: parseThemes,
    themeChoices: themeChoices, cycle: cycle, themeLabel: themeLabel
  }
}
