// node Model.test.js
const assert = require("assert")
const M = require("./Model.js")
const at = (y, mo, d, h, mi) => new Date(y, mo - 1, d, h, mi)
const L = 7 * 60, D = 19 * 60

assert.strictEqual(M.parseTime("07:00", -1), 420)
assert.strictEqual(M.parseTime("19:30", -1), 1170)
assert.strictEqual(M.parseTime("25:00", -1), -1)
assert.strictEqual(M.parseTime("soon", -1), -1)

assert.strictEqual(M.period(6 * 60 + 59, L, D), "dark")
assert.strictEqual(M.period(7 * 60, L, D), "light")
assert.strictEqual(M.period(18 * 60 + 59, L, D), "light")
assert.strictEqual(M.period(19 * 60, L, D), "dark")
assert.strictEqual(M.period(0, L, D), "dark")
// a light period that wraps midnight (light from 20:00 to 04:00)
assert.strictEqual(M.period(23 * 60, 20 * 60, 4 * 60), "light")
assert.strictEqual(M.period(3 * 60, 20 * 60, 4 * 60), "light")
assert.strictEqual(M.period(12 * 60, 20 * 60, 4 * 60), "dark")

assert.strictEqual(M.periodKey(at(2026, 11, 29, 12, 0), L, D), "light@2026-11-29")
assert.strictEqual(M.periodKey(at(2026, 11, 29, 19, 0), L, D), "dark@2026-11-29")
assert.strictEqual(M.periodKey(at(2026, 11, 29, 23, 59), L, D), "dark@2026-11-29")
// after midnight it is still the night that began the evening before
assert.strictEqual(M.periodKey(at(2026, 11, 30, 2, 0), L, D), "dark@2026-11-29")
assert.strictEqual(M.periodKey(at(2026, 12, 1, 6, 59), L, D), "dark@2026-11-30")
assert.strictEqual(M.periodKey(at(2026, 12, 1, 7, 0), L, D), "light@2026-12-01")
// the key changes exactly at each switch and nowhere else
let previous = null, changes = 0
for (let m = 0; m < 48 * 60; m++) {
  const key = M.periodKey(new Date(2026, 10, 29, 0, m), L, D)
  if (key !== previous) changes++
  previous = key
}
assert.strictEqual(changes, 5)   // the starting stretch plus four switches in two days

assert.strictEqual(M.minutesToNextSwitch(at(2026, 11, 29, 12, 0), L, D), 420)
assert.strictEqual(M.minutesToNextSwitch(at(2026, 11, 29, 19, 0), L, D), 720)
assert.strictEqual(M.minutesToNextSwitch(at(2026, 11, 29, 2, 0), L, D), 300)
assert.strictEqual(M.formatWait(45), "45min")
assert.strictEqual(M.formatWait(120), "2h")
assert.strictEqual(M.formatWait(200), "3h 20min")
assert.strictEqual(M.formatTime(425), "07:05")

// unreadable or half-written: null, so the last good state is kept
assert.strictEqual(M.parseState(""), null)
assert.strictEqual(M.parseState("not json"), null)
assert.strictEqual(M.parseState('{"handled":"dark@x'), null)
assert.strictEqual(M.parseState("[]"), null)
assert.deepStrictEqual(M.parseState('{"handled":"dark@x"}'), { handled: "dark@x", nightlight: null })
assert.deepStrictEqual(M.parseState('{"handled":5,"nightlight":true}'), { handled: "", nightlight: true })
assert.deepStrictEqual(M.parseState('{"nightlight":"on"}'), { handled: "", nightlight: null })

const defaults = { auto: true, lightAt: 420, darkAt: 1140, light: "azure", dark: "azure-dark", nightlight: false,
  followSun: false, lightOffset: 0, darkOffset: 0, warmth: 4000 }
assert.deepStrictEqual(M.parseConfig("", defaults), defaults)
assert.deepStrictEqual(M.parseConfig("[1]", defaults), defaults)
assert.deepStrictEqual(
  M.parseConfig('{"auto":false,"lightAt":"06:30","darkAt":"20:15","light":"white","dark":"nord","nightlight":true}', defaults),
  { auto: false, lightAt: 390, darkAt: 1215, light: "white", dark: "nord", nightlight: true,
    followSun: false, lightOffset: 0, darkOffset: 0, warmth: 4000 })
assert.deepStrictEqual(
  M.parseConfig('{"followSun":true,"lightOffset":30,"darkOffset":-9999}', defaults),
  Object.assign({}, defaults, { followSun: true, lightOffset: 30, darkOffset: -180 }))
assert.deepStrictEqual(M.parseConfig('{"followSun":"yes","lightOffset":"30"}', defaults), defaults)
// malformed values keep their defaults; a theme name can never carry shell syntax
assert.deepStrictEqual(
  M.parseConfig('{"auto":"no","lightAt":"99:00","light":"a; rm -rf ~","dark":"$(id)","nightlight":1}', defaults), defaults)
assert.strictEqual(M.isThemeName("tokyo-night"), true)
assert.strictEqual(M.isThemeName(""), false)
assert.strictEqual(M.isThemeName("../x"), false)
assert.strictEqual(M.isThemeName("Walk Handmade Theme"), true)
assert.strictEqual(M.isThemeName("x"), true)
assert.strictEqual(M.isThemeName("trailing "), false)
assert.strictEqual(M.isThemeName(" leading"), false)
assert.strictEqual(M.isThemeName("a/b"), false)
assert.strictEqual(M.isThemeName("a\nb"), false)

assert.strictEqual(M.stepTime(420, 15), 435)
assert.strictEqual(M.stepTime(0, -15), 1425)
assert.strictEqual(M.stepTime(1425, 15), 0)

const themes = M.parseThemes("nord\tdark\nazure\tlight\nwhite\tlight\nazure\tdark\nbad/name\tlight\n\nazure-dark\tdark\n")
assert.deepStrictEqual(themes.map(t => t.name), ["azure", "azure-dark", "nord", "white"])
assert.deepStrictEqual(M.themeChoices(themes, "light", "azure"), ["azure", "white"])
assert.deepStrictEqual(M.themeChoices(themes, "dark", "gone"), ["gone", "azure-dark", "nord"])
assert.strictEqual(M.cycle(["a", "b", "c"], "a", 1), "b")
assert.strictEqual(M.cycle(["a", "b", "c"], "a", -1), "c")
assert.strictEqual(M.cycle(["a", "b", "c"], "c", 1), "a")
assert.strictEqual(M.cycle(["a", "b"], "zz", 1), "a")
assert.strictEqual(M.cycle([], "x", 1), "x")
assert.strictEqual(M.themeLabel("azure-dark"), "Azure Dark")
assert.strictEqual(M.themeLabel("retro-82"), "Retro 82")
assert.strictEqual(M.themeMode(themes, "white"), "light")
assert.strictEqual(M.themeMode(themes, "gone"), "")
// a hand switch goes to the other half of the pair...
assert.strictEqual(M.flipTarget("azure", "azure", "azure-dark", themes), "azure-dark")
assert.strictEqual(M.flipTarget("azure-dark", "azure", "azure-dark", themes), "azure")
// ...and from an unrelated theme, to the half of the opposite mode
assert.strictEqual(M.flipTarget("white", "azure", "azure-dark", themes), "azure-dark")
assert.strictEqual(M.flipTarget("nord", "azure", "azure-dark", themes), "azure")
assert.strictEqual(M.flipTarget("", "azure", "azure-dark", themes), "azure")
// a night keeps its name across midnight even when the switch times have moved
assert.strictEqual(M.periodKey(at(2026, 11, 29, 23, 0), 433, 1040), M.periodKey(at(2026, 11, 30, 1, 0), 434, 1039))

assert.strictEqual(M.formatOffset(0), "")
assert.strictEqual(M.formatOffset(15), "+15min")
assert.strictEqual(M.formatOffset(-90), "-1h 30min")

const near = (got, want, slack) => assert.ok(Math.abs(got - want) <= slack, `${got} is not within ${slack} of ${want}`)
// Near Rabat on 29 November, by hand: solar noon about 12:16 UTC (6.8 degrees
// west, equation of time +11.5 min) and a day about 10h08 long.
const rabat = M.sunTimesUtc(at(2026, 11, 29, 12, 0), 33.80333, -6.79461)
near(rabat.rise, 7 * 60 + 12, 4)
near(rabat.set, 17 * 60 + 20, 4)
// Equator at the March equinox: about twelve hours of day around 12:07 UTC solar noon
const quito = M.sunTimesUtc(at(2026, 3, 20, 12, 0), 0, 0)
near(quito.set - quito.rise, 12 * 60 + 7, 6)
// Midsummer in London: published 04:43 and 21:21 BST, which is 03:43 and 20:21 UTC
const london = M.sunTimesUtc(at(2026, 6, 21, 12, 0), 51.5074, -0.1278)
near(london.rise, 3 * 60 + 43, 4)
near(london.set, 20 * 60 + 21, 4)
// No sunrise in the polar night, no sunset under the midnight sun
assert.strictEqual(M.sunTimesUtc(at(2026, 12, 21, 12, 0), 78.2, 15.6), null)
assert.strictEqual(M.sunTimesUtc(at(2026, 6, 21, 12, 0), 78.2, 15.6), null)

const shellJson = JSON.stringify({ bar: { layout: {
  center: [{ id: "omarchy.clock" }],
  centerEnd: [{ id: "omarchy.elsewhen", cities: [
    { name: "Nowhere", zone: "Etc/UTC" },
    { name: "Ain El Aouda", zone: "Africa/Casablanca", lat: 33.80333, lon: -6.79461 }] }] } } })
assert.deepStrictEqual(M.findLocation(shellJson), { name: "Ain El Aouda", lat: 33.80333, lon: -6.79461 })
assert.strictEqual(M.findLocation('{"bar":{"layout":{"right":[{"id":"omarchy.audio"}]}}}'), null)
assert.strictEqual(M.findLocation("nonsense"), null)
assert.strictEqual(M.findLocation(JSON.stringify({ bar: { layout: { left: [{ id: "x.elsewhen", cities: [{ lat: 999, lon: 0 }] }] } } })), null)

assert.strictEqual(M.clampWarmth(3300, 4000), 3250)
assert.strictEqual(M.clampWarmth(100, 4000), 2500)
assert.strictEqual(M.clampWarmth(9000, 4000), 5500)
assert.strictEqual(M.clampWarmth("3000", 4000), 4000)
assert.strictEqual(M.parseConfig('{"warmth":3000}', defaults).warmth, 3000)
assert.strictEqual(M.parseConfig('{"warmth":"hot"}', defaults).warmth, 4000)
// the slider and kelvin are inverses of each other across the whole range
for (let k = M.WARMEST; k <= M.COOLEST; k += M.WARMTH_STEP) assert.strictEqual(M.sliderToWarmth(M.warmthToSlider(k)), k)
assert.strictEqual(M.warmthToSlider(M.COOLEST), 0)
assert.ok(M.warmthToSlider(M.WARMEST) > M.warmthToSlider(4000))   // further right is warmer

// previews: only an image named preview inside a themes folder
const withPreviews = M.parseThemes("azure\tlight\t/home/u/.config/omarchy/themes/azure/preview.png\n"
  + "nord\tdark\t/etc/passwd\nwhite\tlight\t/x/themes/../../etc/themes/a/preview.png\ngone\tdark\n")
assert.strictEqual(M.themePreview(withPreviews, "azure"), "/home/u/.config/omarchy/themes/azure/preview.png")
assert.strictEqual(M.themePreview(withPreviews, "nord"), "")
assert.strictEqual(M.themePreview(withPreviews, "white"), "")
assert.strictEqual(M.themePreview(withPreviews, "gone"), "")
assert.strictEqual(M.themePreview(withPreviews, "missing"), "")
assert.strictEqual(M.isPreviewPath("/usr/share/omarchy/themes/tokyo-night/preview.png"), true)
assert.strictEqual(M.isPreviewPath("relative/themes/a/preview.png"), false)
assert.strictEqual(M.dayFraction(720), 0.5)
assert.strictEqual(M.dayFraction(2000), 1)

console.log("all tests passed")
