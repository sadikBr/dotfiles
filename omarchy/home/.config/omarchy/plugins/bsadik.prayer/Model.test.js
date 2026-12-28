// node Model.test.js  (Model.js is a QML .pragma library; strip that line for node)
// Morocco is on UTC+0 in December 2026; Node's bundled zone data may lag behind.
process.env.TZ = "UTC"
const fs = require("fs"), vm = require("vm"), assert = require("assert")
const src = fs.readFileSync(__dirname + "/Model.js", "utf8").replace(/^\.pragma library\s*$/m, "")
const ctx = { module: { exports: {} } }
vm.runInNewContext(src, ctx)
const M = ctx.module.exports
const at = (y, mo, d) => new Date(y, mo - 1, d, 12, 0)

// Known tabular (islamic-civil) dates: 1 Ramadan 1447 is 18 Feb 2026, 1 Muharram 1448 is 17 Jun 2026.
assert.deepStrictEqual({ ...M.hijri(at(2026, 2, 18), 0) }, { year: 1447, month: 9, day: 1 })
assert.deepStrictEqual({ ...M.hijri(at(2026, 6, 17), 0) }, { year: 1448, month: 1, day: 1 })
// The offset moves it by whole days, across a month end too.
assert.deepStrictEqual({ ...M.hijri(at(2026, 6, 17), -1) }, { year: 1447, month: 12, day: 30 })
assert.strictEqual(M.hijriText(at(2026, 2, 18), 1), "2 Ramadan 1447")

assert.strictEqual(M.fraction(5, 0, 10), 0.5)
assert.strictEqual(M.fraction(-5, 0, 10), 0)
assert.strictEqual(M.fraction(50, 0, 10), 1)
assert.strictEqual(M.fraction(5, 10, 10), 0)

const s = M.normalizeSettings({ hijriOffset: 9 })
assert.strictEqual(s.hijriOffset, 2)
assert.strictEqual(M.normalizeSettings({ hijriOffset: "x" }).hijriOffset, 0)

// Ain El Aouda times stay ordered through the day.
const t = M.timesFor(at(2026, 12, 8), M.normalizeSettings({}))
for (let i = 1; i < M.PRAYERS.length; i++) assert.ok(t[M.PRAYERS[i]] > t[M.PRAYERS[i - 1]], M.PRAYERS[i])
assert.strictEqual(M.hhmm(t.asr), "15:00")

// The bar label: a time, then a countdown in the last hour, loud at the end.
const min = 60000
assert.strictEqual(M.barPhase(60 * min), "far")
assert.strictEqual(M.barPhase(59 * min), "near")
assert.strictEqual(M.barPhase(10 * min + 1), "near")
assert.strictEqual(M.barPhase(10 * min), "soon")
assert.strictEqual(M.barPhase(0), "soon")
assert.strictEqual(M.barTime(t.asr, 60 * min), "15:00")
assert.strictEqual(M.barTime(t.asr, 42 * min), "42m")

console.log("all tests passed", M.hijriText(new Date(), 0))
