.pragma library

// Pure helpers shared by the service and the panel: the astronomical prayer
// time calculation (after the PrayTimes.org algorithm), formatting, and the
// validation every value read from the state file goes through. Times are
// computed in UTC and turned into real Date instants, so the system time zone
// (including Morocco's Ramadan clock change) is applied by the Date object.

var PRAYERS = ["fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha"]
// The five that have an adhan; sunrise is shown but never called.
var ADHAN_PRAYERS = ["fajr", "dhuhr", "asr", "maghrib", "isha"]

var NAMES = {
  fajr: "Fajr", sunrise: "Sunrise", dhuhr: "Dhuhr",
  asr: "Asr", maghrib: "Maghrib", isha: "Isha"
}
var ARABIC = {
  fajr: "الفجر", sunrise: "الشروق", dhuhr: "الظهر",
  asr: "العصر", maghrib: "المغرب", isha: "العشاء"
}

// fajr/isha: sun depression angle in degrees. ishaMinutes: fixed interval
// after maghrib instead of an angle. offsets: minutes the authority adds on
// top of the astronomical time.
var METHODS = {
  morocco: { name: "Morocco (Habous)", fajr: 19, isha: 17, asr: 1,
             offsets: { dhuhr: 5, maghrib: 5 } },
  mwl:     { name: "Muslim World League", fajr: 18, isha: 17, asr: 1 },
  isna:    { name: "ISNA (North America)", fajr: 15, isha: 15, asr: 1 },
  egypt:   { name: "Egyptian Authority", fajr: 19.5, isha: 17.5, asr: 1 },
  makkah:  { name: "Umm al-Qura (Makkah)", fajr: 18.5, ishaMinutes: 90, asr: 1 },
  karachi: { name: "Karachi", fajr: 18, isha: 18, asr: 1 },
  france:  { name: "UOIF (France)", fajr: 12, isha: 12, asr: 1 }
}
var METHOD_ORDER = ["morocco", "mwl", "isna", "egypt", "makkah", "karachi", "france"]

var MAX_CITY_LENGTH = 48

var DEFAULT_SETTINGS = {
  city: "Ain El Aouda",
  latitude: 33.80333,
  longitude: -6.79461,
  method: "morocco",
  hanafi: false,
  adhan: { fajr: true, dhuhr: true, asr: true, maghrib: true, isha: true },
  offsets: { fajr: 0, sunrise: 0, dhuhr: 0, asr: 0, maghrib: 0, isha: 0 },
  volume: 80,
  reminderMinutes: 10,
  notify: true,
  showLabel: true,
  // Days to move the computed Hijri date by, to match the local moon sighting.
  hijriOffset: 0
}

var SETTING_RANGES = {
  volume: [0, 100],
  reminderMinutes: [0, 60],
  offset: [-30, 30],
  hijriOffset: [-2, 2]
}

// ------------------------------------------------------------------ maths

function dtr(d) { return d * Math.PI / 180 }
function rtd(r) { return r * 180 / Math.PI }
function sin(d) { return Math.sin(dtr(d)) }
function cos(d) { return Math.cos(dtr(d)) }
function tan(d) { return Math.tan(dtr(d)) }
function arcsin(x) { return rtd(Math.asin(x)) }
function arccos(x) { return rtd(Math.acos(x)) }
function arctan2(y, x) { return rtd(Math.atan2(y, x)) }
function arccot(x) { return rtd(Math.atan(1 / x)) }
function fix(a, b) { a = a - b * Math.floor(a / b); return a < 0 ? a + b : a }
function fixAngle(a) { return fix(a, 360) }
function fixHour(a) { return fix(a, 24) }

function julian(year, month, day) {
  if (month <= 2) { year -= 1; month += 12 }
  var A = Math.floor(year / 100)
  var B = 2 - A + Math.floor(A / 4)
  return Math.floor(365.25 * (year + 4716)) + Math.floor(30.6001 * (month + 1)) + day + B - 1524.5
}

function sunPosition(jd) {
  var D = jd - 2451545.0
  var g = fixAngle(357.529 + 0.98560028 * D)
  var q = fixAngle(280.459 + 0.98564736 * D)
  var L = fixAngle(q + 1.915 * sin(g) + 0.020 * sin(2 * g))
  var e = 23.439 - 0.00000036 * D
  var RA = arctan2(cos(e) * sin(L), cos(L)) / 15
  return { declination: arcsin(sin(e) * sin(L)), equation: q / 15 - fixHour(RA) }
}

// Hours (UTC, before the longitude shift) for a single date.
function computeRaw(jdate, lat, method, hanafi) {
  function midDay(t) { return fixHour(12 - sunPosition(jdate + t).equation) }
  function sunAngleTime(angle, t, ccw) {
    var decl = sunPosition(jdate + t).declination
    var noon = midDay(t)
    var T = arccos((-sin(angle) - sin(decl) * sin(lat)) / (cos(decl) * cos(lat))) / 15
    return noon + (ccw ? -T : T)
  }
  function asrTime(factor, t) {
    var decl = sunPosition(jdate + t).declination
    return sunAngleTime(-arccot(factor + tan(Math.abs(lat - decl))), t)
  }

  // One refinement pass from rough guesses, as PrayTimes does.
  var riseSet = 0.833
  var t = { fajr: 5, sunrise: 6, dhuhr: 12, asr: 13, sunset: 18, isha: 18 }
  var r = {
    fajr: sunAngleTime(method.fajr, t.fajr / 24, true),
    sunrise: sunAngleTime(riseSet, t.sunrise / 24, true),
    dhuhr: midDay(t.dhuhr / 24),
    asr: asrTime(hanafi ? 2 : 1, t.asr / 24),
    sunset: sunAngleTime(riseSet, t.sunset / 24),
    isha: method.ishaMinutes ? NaN : sunAngleTime(method.isha, t.isha / 24)
  }
  r.maghrib = r.sunset
  if (method.ishaMinutes) r.isha = r.maghrib + method.ishaMinutes / 60

  // Far north in summer the sun may never get low enough: fall back to the
  // "angle-based" share of the night so there is always a time to show.
  var night = 24 + r.sunrise - r.sunset
  if (isFinite(night)) {
    if (!isFinite(r.fajr) || (r.sunrise - r.fajr) > night * method.fajr / 60)
      r.fajr = r.sunrise - night * method.fajr / 60
    if (!method.ishaMinutes && (!isFinite(r.isha) || (r.isha - r.sunset) > night * method.isha / 60))
      r.isha = r.sunset + night * method.isha / 60
  }
  return r
}

// Prayer instants (ms since epoch) for the local calendar day containing
// `date`, after the method's own and the user's minute offsets.
function timesFor(date, cfg) {
  var method = METHODS[cfg.method] || METHODS.morocco
  var y = date.getFullYear(), m = date.getMonth() + 1, d = date.getDate()
  var jdate = julian(y, m, d) - cfg.longitude / (15 * 24)
  var raw = computeRaw(jdate, cfg.latitude, method, cfg.hanafi)
  var base = Date.UTC(y, m - 1, d)
  var out = {}
  for (var i = 0; i < PRAYERS.length; i++) {
    var p = PRAYERS[i]
    var hours = raw[p] - cfg.longitude / 15
    var minutes = ((method.offsets && method.offsets[p]) || 0) + ((cfg.offsets && cfg.offsets[p]) || 0)
    // Round to the minute the way printed timetables do.
    out[p] = isFinite(hours) ? Math.round((base + hours * 3600000) / 60000) * 60000 + minutes * 60000 : NaN
  }
  return out
}

// ------------------------------------------------------------- formatting

function pad2(n) { return n < 10 ? "0" + n : String(n) }

function hhmm(ms) {
  if (!isFinite(ms)) return "--:--"
  var d = new Date(ms)
  return pad2(d.getHours()) + ":" + pad2(d.getMinutes())
}

// 3725000 -> "1:02:05"; 125000 -> "02:05". Rounds up so the last second
// reads "00:01" rather than "00:00".
function clock(ms) {
  var total = Math.max(0, Math.ceil(ms / 1000))
  var h = Math.floor(total / 3600), m = Math.floor((total % 3600) / 60), s = total % 60
  return h > 0 ? h + ":" + pad2(m) + ":" + pad2(s) : pad2(m) + ":" + pad2(s)
}

// Compact countdown for the bar: "2h 05m", "17m", "<1m".
function shortCountdown(ms) {
  var minutes = Math.ceil(Math.max(0, ms) / 60000)
  if (minutes <= 0) return "now"
  var h = Math.floor(minutes / 60), m = minutes % 60
  return h > 0 ? h + "h " + pad2(m) + "m" : m + "m"
}

// How loud the bar label is: "far" until the last hour, then "near", and
// "soon" for the last ten minutes. Counted in the minutes the label shows.
function barPhase(ms) {
  var minutes = Math.ceil(Math.max(0, ms) / 60000)
  return minutes <= 10 ? "soon" : minutes < 60 ? "near" : "far"
}

// The bar's text after the prayer's name: its time while far off, then a
// countdown.
function barTime(at, ms) {
  return barPhase(ms) === "far" ? hhmm(at) : shortCountdown(ms)
}

function dayKey(date) {
  return date.getFullYear() + "-" + pad2(date.getMonth() + 1) + "-" + pad2(date.getDate())
}

// ------------------------------------------------------------------ hijri

var HIJRI_MONTHS = ["Muharram", "Safar", "Rabi\u02bb I", "Rabi\u02bb II", "Jumada I", "Jumada II",
  "Rajab", "Sha\u02bbban", "Ramadan", "Shawwal", "Dhu al-Qa\u02bbdah", "Dhu al-Hijjah"]
var HIJRI_MONTHS_AR = ["محرم", "صفر", "ربيع الأول", "ربيع الآخر", "جمادى الأولى", "جمادى الآخرة",
  "رجب", "شعبان", "رمضان", "شوال", "ذو القعدة", "ذو الحجة"]

// The tabular (arithmetic) Islamic calendar date of a local calendar day,
// moved by `adjust` days. It can differ from a sighted calendar by a day or
// two, which the user's offset makes up for.
function hijri(date, adjust) {
  var day = new Date(date.getFullYear(), date.getMonth(), date.getDate() + (adjust || 0))
  var jd = Math.floor(julian(day.getFullYear(), day.getMonth() + 1, day.getDate()) + 0.5)
  var l = jd - 1948440 + 10632
  var n = Math.floor((l - 1) / 10631)
  l = l - 10631 * n + 354
  var j = Math.floor((10985 - l) / 5316) * Math.floor((50 * l) / 17719)
        + Math.floor(l / 5670) * Math.floor((43 * l) / 15238)
  l = l - Math.floor((30 - j) / 15) * Math.floor((17719 * j) / 50)
        - Math.floor(j / 16) * Math.floor((15238 * j) / 43) + 29
  var month = Math.floor((24 * l) / 709)
  return { year: 30 * n + j - 30, month: month, day: l - Math.floor((709 * month) / 24) }
}

function hijriText(date, adjust) {
  var h = hijri(date, adjust)
  return h.day + " " + HIJRI_MONTHS[h.month - 1] + " " + h.year
}

// Where `at` falls between `start` and `end`, from 0 to 1.
function fraction(at, start, end) {
  if (!(end > start)) return 0
  return Math.min(1, Math.max(0, (at - start) / (end - start)))
}

// ------------------------------------------------------------- validation

function clampInt(value, low, high, fallback) {
  var n = Math.round(Number(value))
  if (!isFinite(n)) return fallback
  return Math.min(high, Math.max(low, n))
}

function clampReal(value, low, high, fallback) {
  var n = Number(value)
  if (value === "" || value === null || !isFinite(n)) return fallback
  return Math.min(high, Math.max(low, n))
}

function cleanText(value, maxLength) {
  return String(value === undefined || value === null ? "" : value)
    .replace(/[\u0000-\u001f\u007f]/g, " ")
    .trim()
    .slice(0, maxLength)
}

function normalizeSettings(raw) {
  var s = raw && typeof raw === "object" ? raw : {}
  var d = DEFAULT_SETTINGS
  var adhan = {}, offsets = {}
  var rawAdhan = s.adhan && typeof s.adhan === "object" ? s.adhan : {}
  var rawOffsets = s.offsets && typeof s.offsets === "object" ? s.offsets : {}
  for (var i = 0; i < ADHAN_PRAYERS.length; i++) {
    var a = ADHAN_PRAYERS[i]
    adhan[a] = typeof rawAdhan[a] === "boolean" ? rawAdhan[a] : d.adhan[a]
  }
  for (var j = 0; j < PRAYERS.length; j++) {
    var p = PRAYERS[j]
    offsets[p] = clampInt(rawOffsets[p], SETTING_RANGES.offset[0], SETTING_RANGES.offset[1], 0)
  }
  return {
    city: cleanText(s.city === undefined ? d.city : s.city, MAX_CITY_LENGTH),
    latitude: clampReal(s.latitude, -89, 89, d.latitude),
    longitude: clampReal(s.longitude, -180, 180, d.longitude),
    method: METHODS.hasOwnProperty(s.method) ? s.method : d.method,
    hanafi: typeof s.hanafi === "boolean" ? s.hanafi : d.hanafi,
    adhan: adhan,
    offsets: offsets,
    volume: clampInt(s.volume, SETTING_RANGES.volume[0], SETTING_RANGES.volume[1], d.volume),
    reminderMinutes: clampInt(s.reminderMinutes, SETTING_RANGES.reminderMinutes[0], SETTING_RANGES.reminderMinutes[1], d.reminderMinutes),
    notify: typeof s.notify === "boolean" ? s.notify : d.notify,
    showLabel: typeof s.showLabel === "boolean" ? s.showLabel : d.showLabel,
    hijriOffset: clampInt(s.hijriOffset, SETTING_RANGES.hijriOffset[0], SETTING_RANGES.hijriOffset[1], d.hijriOffset)
  }
}

// ------------------------------------------------------------------ icons

var Icons = {
  mosque: String.fromCodePoint(0xF1827),
  crescent: String.fromCodePoint(0xF0979),   // star-crescent
  fajr: String.fromCodePoint(0xF0594),       // weather-night
  sunrise: String.fromCodePoint(0xF059C),    // weather-sunset-up
  dhuhr: String.fromCodePoint(0xF0599),      // weather-sunny
  asr: String.fromCodePoint(0xF05A8),        // weather-partly-cloudy
  maghrib: String.fromCodePoint(0xF059B),    // weather-sunset-down
  isha: String.fromCodePoint(0xF0F65),       // weather-night-partly-cloudy
  bell: String.fromCodePoint(0xF009A),
  cog: String.fromCodePoint(0xF0493),
  back: String.fromCodePoint(0xF004D),       // arrow-left
  calendar: String.fromCodePoint(0xF00ED),
  bellOff: String.fromCodePoint(0xF009B),
  volume: String.fromCodePoint(0xF057E),
  stop: String.fromCodePoint(0xF04DB),
  play: String.fromCodePoint(0xF040A),
  marker: String.fromCodePoint(0xF034E),
  minus: String.fromCodePoint(0xF0374),
  plus: String.fromCodePoint(0xF0415),
  chevronDown: String.fromCodePoint(0xF0140),
  chevronUp: String.fromCodePoint(0xF0143),
  chevronLeft: String.fromCodePoint(0xF0141),
  chevronRight: String.fromCodePoint(0xF0142)
}

if (typeof module !== "undefined") module.exports = {
  PRAYERS: PRAYERS, ADHAN_PRAYERS: ADHAN_PRAYERS, timesFor: timesFor, hhmm: hhmm, clock: clock,
  shortCountdown: shortCountdown, barPhase: barPhase, barTime: barTime, normalizeSettings: normalizeSettings, hijri: hijri,
  hijriText: hijriText, fraction: fraction, DEFAULT_SETTINGS: DEFAULT_SETTINGS
}
