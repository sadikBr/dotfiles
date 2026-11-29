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

assert.deepStrictEqual(M.parseState(""), { auto: true, handled: "" })
assert.deepStrictEqual(M.parseState("not json"), { auto: true, handled: "" })
assert.deepStrictEqual(M.parseState('{"auto":false,"handled":"dark@x"}'), { auto: false, handled: "dark@x" })
assert.deepStrictEqual(M.parseState('{"auto":"yes","handled":5}'), { auto: true, handled: "" })
console.log("all tests passed")
