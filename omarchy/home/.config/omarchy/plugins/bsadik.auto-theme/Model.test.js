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

assert.strictEqual(M.periodKey(at(2026, 11, 29, 12, 0), L, D), "light@2026-11-29T07:00")
assert.strictEqual(M.periodKey(at(2026, 11, 29, 19, 0), L, D), "dark@2026-11-29T19:00")
assert.strictEqual(M.periodKey(at(2026, 11, 29, 23, 59), L, D), "dark@2026-11-29T19:00")
// after midnight it is still the night that began the evening before
assert.strictEqual(M.periodKey(at(2026, 11, 30, 2, 0), L, D), "dark@2026-11-29T19:00")
assert.strictEqual(M.periodKey(at(2026, 12, 1, 6, 59), L, D), "dark@2026-11-30T19:00")
assert.strictEqual(M.periodKey(at(2026, 12, 1, 7, 0), L, D), "light@2026-12-01T07:00")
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

assert.strictEqual(M.parseState(""), "")
assert.strictEqual(M.parseState("not json"), "")
assert.strictEqual(M.parseState('{"handled":"dark@x"}'), "dark@x")
assert.strictEqual(M.parseState('{"handled":5}'), "")

const defaults = { auto: true, lightAt: 420, darkAt: 1140, light: "azure", dark: "azure-dark", nightlight: false }
assert.deepStrictEqual(M.parseConfig("", defaults), defaults)
assert.deepStrictEqual(M.parseConfig("[1]", defaults), defaults)
assert.deepStrictEqual(
  M.parseConfig('{"auto":false,"lightAt":"06:30","darkAt":"20:15","light":"white","dark":"nord","nightlight":true}', defaults),
  { auto: false, lightAt: 390, darkAt: 1215, light: "white", dark: "nord", nightlight: true })
// malformed values keep their defaults; a theme name can never carry shell syntax
assert.deepStrictEqual(
  M.parseConfig('{"auto":"no","lightAt":"99:00","light":"a; rm -rf ~","dark":"$(id)","nightlight":1}', defaults), defaults)
assert.strictEqual(M.isThemeName("tokyo-night"), true)
assert.strictEqual(M.isThemeName(""), false)
assert.strictEqual(M.isThemeName("../x"), false)

assert.strictEqual(M.stepTime(420, 15), 435)
assert.strictEqual(M.stepTime(0, -15), 1425)
assert.strictEqual(M.stepTime(1425, 15), 0)

const themes = M.parseThemes("nord\tdark\nazure\tlight\nwhite\tlight\nazure\tdark\nbad name\tlight\n\nazure-dark\tdark\n")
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
console.log("all tests passed")
