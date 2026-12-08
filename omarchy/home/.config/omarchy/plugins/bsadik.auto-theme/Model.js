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

// Names the stretch of time `date` falls in, e.g. "dark@2026-11-29": the period
// plus the day it began. It changes exactly when a switch is due, so the widget
// switches once per stretch and leaves a manual choice alone after. The start
// time itself is left out: sunrise moves a minute a day, and a night that began
// yesterday must keep its name when today's sunset is worked out after midnight.
function periodKey(date, lightAt, darkAt) {
  var now = date.getHours() * 60 + date.getMinutes()
  var current = period(now, lightAt, darkAt)
  var began = current === "light" ? lightAt : darkAt
  var start = new Date(date.getFullYear(), date.getMonth(), date.getDate())
  if (now < began) start.setDate(start.getDate() - 1)   // it began yesterday
  return current + "@" + start.getFullYear() + "-" + pad(start.getMonth() + 1) + "-" + pad(start.getDate())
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

// The state file: the stretch already dealt with (see periodKey) and whether
// the night light was last left on. Null when the file can't be read as such,
// so a half-written or damaged file never counts as "nothing handled yet",
// which would undo a choice made by hand.
function parseState(text) {
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { return null }
  if (!data || typeof data !== "object" || Array.isArray(data)) return null
  return {
    handled: typeof data.handled === "string" ? data.handled.slice(0, 64) : "",
    nightlight: typeof data.nightlight === "boolean" ? data.nightlight : null
  }
}

// A theme folder name. Omarchy allows spaces ("Walk Handmade Theme"); it is
// only ever passed as one argument, never through a shell.
function isThemeName(value) {
  return typeof value === "string" && /^[A-Za-z0-9](?:[A-Za-z0-9 ._-]{0,62}[A-Za-z0-9._-])?$/.test(value)
}

// The saved configuration laid over `defaults`; anything missing or malformed
// keeps its default.
function parseConfig(text, defaults) {
  var config = {
    auto: defaults.auto, lightAt: defaults.lightAt, darkAt: defaults.darkAt,
    light: defaults.light, dark: defaults.dark, nightlight: defaults.nightlight,
    followSun: defaults.followSun, lightOffset: defaults.lightOffset, darkOffset: defaults.darkOffset,
    warmth: defaults.warmth
  }
  try {
    var data = JSON.parse(String(text || ""))
    if (!data || typeof data !== "object") return config
    if (typeof data.auto === "boolean") config.auto = data.auto
    if (typeof data.nightlight === "boolean") config.nightlight = data.nightlight
    if (typeof data.followSun === "boolean") config.followSun = data.followSun
    config.lightOffset = clampOffset(data.lightOffset, config.lightOffset)
    config.darkOffset = clampOffset(data.darkOffset, config.darkOffset)
    config.warmth = clampWarmth(data.warmth, config.warmth)
    config.lightAt = parseTime(data.lightAt, config.lightAt)
    config.darkAt = parseTime(data.darkAt, config.darkAt)
    if (isThemeName(data.light)) config.light = data.light
    if (isThemeName(data.dark)) config.dark = data.dark
  } catch (e) {}
  return config
}

// Night light color temperature in kelvin: lower is warmer. The range stays
// under 6000K, the point the night light service counts as "off".
var WARMEST = 2500, COOLEST = 5500, WARMTH_STEP = 250
function clampWarmth(value, fallback) {
  if (typeof value !== "number" || !isFinite(value)) return fallback
  var stepped = Math.round(value / WARMTH_STEP) * WARMTH_STEP
  return Math.max(WARMEST, Math.min(COOLEST, stepped))
}

// The slider runs the other way from kelvin, so further right is warmer.
function warmthToSlider(kelvin) { return (COOLEST - kelvin) / WARMTH_STEP }
function sliderToWarmth(position) { return clampWarmth(COOLEST - Math.round(position) * WARMTH_STEP, COOLEST) }

// Minutes before (negative) or after sunrise or sunset, at most three hours.
var MAX_OFFSET = 180
function clampOffset(value, fallback) {
  if (typeof value !== "number" || !isFinite(value)) return fallback
  return Math.max(-MAX_OFFSET, Math.min(MAX_OFFSET, Math.round(value)))
}

// "" for none, else "+15min" / "-1h 30min".
function formatOffset(minutes) {
  if (!minutes) return ""
  return (minutes > 0 ? "+" : "-") + formatWait(Math.abs(minutes))
}

// Sunrise and sunset on `date`'s day at a place, in minutes after midnight UTC
// (NOAA's general solar position formulas, good to a minute or two). Null
// where the sun doesn't rise or set that day.
function sunTimesUtc(date, latitude, longitude) {
  var start = Date.UTC(date.getFullYear(), 0, 0)
  var dayOfYear = Math.floor((Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) - start) / 86400000)
  var g = 2 * Math.PI / 365 * (dayOfYear - 1)
  var equationOfTime = 229.18 * (0.000075 + 0.001868 * Math.cos(g) - 0.032077 * Math.sin(g)
    - 0.014615 * Math.cos(2 * g) - 0.040849 * Math.sin(2 * g))
  var declination = 0.006918 - 0.399912 * Math.cos(g) + 0.070257 * Math.sin(g) - 0.006758 * Math.cos(2 * g)
    + 0.000907 * Math.sin(2 * g) - 0.002697 * Math.cos(3 * g) + 0.00148 * Math.sin(3 * g)
  var lat = latitude * Math.PI / 180
  // 90.833 degrees: the horizon, plus refraction and the sun's radius.
  var cosHourAngle = Math.cos(90.833 * Math.PI / 180) / (Math.cos(lat) * Math.cos(declination))
    - Math.tan(lat) * Math.tan(declination)
  if (cosHourAngle > 1 || cosHourAngle < -1) return null
  var hourAngle = Math.acos(cosHourAngle) * 180 / Math.PI
  return {
    rise: 720 - 4 * (longitude + hourAngle) - equationOfTime,
    set: 720 - 4 * (longitude - hourAngle) - equationOfTime
  }
}

// The same in the clock time of this machine, as whole minutes of the day.
function sunTimes(date, latitude, longitude) {
  var utc = sunTimesUtc(date, latitude, longitude)
  if (!utc) return null
  var shift = -date.getTimezoneOffset()
  return { rise: stepTime(Math.round(utc.rise), shift), set: stepTime(Math.round(utc.set), shift) }
}

// Where "here" is: the first city of the World Clock widget in shell.json that
// carries coordinates. Null when there is none.
function findLocation(shellJsonText) {
  try {
    var layout = JSON.parse(String(shellJsonText || "")).bar.layout
    for (var section in layout) {
      var entries = layout[section]
      if (!Array.isArray(entries)) continue
      for (var i = 0; i < entries.length; i++) {
        var entry = entries[i]
        if (!entry || !/(^|\.)elsewhen$/.test(String(entry.id || "")) || !Array.isArray(entry.cities)) continue
        for (var c = 0; c < entry.cities.length; c++) {
          var city = entry.cities[c]
          var lat = city ? Number(city.lat) : NaN, lon = city ? Number(city.lon) : NaN
          if (city && city.lat !== undefined && city.lon !== undefined && isFinite(lat) && isFinite(lon)
              && Math.abs(lat) <= 90 && Math.abs(lon) <= 180)
            return { name: String(city.name || "").slice(0, 60), lat: lat, lon: lon }
        }
      }
    }
  } catch (e) {}
  return null
}

// A time of day moved by `delta` minutes, wrapping around midnight.
function stepTime(minutes, delta) {
  return (((minutes + delta) % 1440) + 1440) % 1440
}

// A theme's preview image: an absolute path to a picture inside a themes
// folder, or "" when the probe found none or sent something else.
function isPreviewPath(value) {
  var path = String(value || "")
  return /^\/[^\0\n]*\/themes\/[^\/]+\/preview\.(png|jpe?g|webp)$/i.test(path)
    && path.split("/").indexOf("..") === -1 && path.length <= 512
}

// "slug<TAB>mode<TAB>preview" lines -> [{ name, mode, preview }], sorted by
// name. The preview column may be missing or empty.
function parseThemes(text) {
  var seen = {}, themes = []
  String(text || "").split("\n").forEach(function(line) {
    var parts = line.split("\t")
    if (!isThemeName(parts[0]) || seen[parts[0]]) return
    seen[parts[0]] = true
    themes.push({ name: parts[0], mode: parts[1] === "light" ? "light" : "dark",
      preview: isPreviewPath(parts[2]) ? parts[2] : "" })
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

// The preview image of a theme, or "".
function themePreview(themes, name) {
  for (var i = 0; i < themes.length; i++) if (themes[i].name === name) return themes[i].preview || ""
  return ""
}

// Where a time of day falls across the day, from 0 (midnight) to 1.
function dayFraction(minutes) {
  return Math.min(1, Math.max(0, minutes / 1440))
}

// "light", "dark", or "" for a theme not in the list.
function themeMode(themes, name) {
  for (var i = 0; i < themes.length; i++) if (themes[i].name === name) return themes[i].mode
  return ""
}

// The theme a switch by hand goes to from the one showing: the other half of
// the pair, or for any other theme, the half of the opposite mode.
function flipTarget(shown, light, dark, themes) {
  if (shown === light) return dark
  if (shown === dark) return light
  return themeMode(themes, shown) === "light" ? dark : light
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
    themeChoices: themeChoices, cycle: cycle, themeLabel: themeLabel,
    themeMode: themeMode, flipTarget: flipTarget,
    themePreview: themePreview, isPreviewPath: isPreviewPath, dayFraction: dayFraction,
    clampOffset: clampOffset, formatOffset: formatOffset, sunTimesUtc: sunTimesUtc,
    sunTimes: sunTimes, findLocation: findLocation, MAX_OFFSET: MAX_OFFSET,
    clampWarmth: clampWarmth, warmthToSlider: warmthToSlider, sliderToWarmth: sliderToWarmth,
    WARMEST: WARMEST, COOLEST: COOLEST, WARMTH_STEP: WARMTH_STEP
  }
}
