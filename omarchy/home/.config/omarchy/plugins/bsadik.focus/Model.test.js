// node Model.test.js  (Model.js is a QML .pragma library; strip that line for node)
const fs = require("fs"), vm = require("vm"), assert = require("assert")
const src = fs.readFileSync(__dirname + "/Model.js", "utf8").replace(/^\.pragma library\s*$/m, "")
const M = {}
vm.runInNewContext(src, M)

// clock and durations
assert.strictEqual(M.clock(65000, false), "01:05")
assert.strictEqual(M.clock(3725000, false), "1:02:05")
assert.strictEqual(M.clock(500, true), "00:01")
assert.strictEqual(M.precise(12345), "00:12.34")
assert.strictEqual(M.minutesLabel(90), "1 h 30 min")

// settings: new keys get defaults, values are clamped
const s = M.normalizeSettings({ videoHeight: 99999, browserLogin: "yes" })
assert.strictEqual(s.videoHeight, 2160)
assert.strictEqual(s.browserLogin, false)
assert.strictEqual(M.normalizeSettings({}).videoHeight, 1080)

// links
assert.strictEqual(M.isMediaUrl("https://www.youtube.com/watch?v=abc"), true)
assert.strictEqual(M.isMediaUrl("  https://youtu.be/abc  "), true)
assert.strictEqual(M.isMediaUrl("-o /etc/passwd"), false)
assert.strictEqual(M.isMediaUrl("file:///etc/passwd"), false)
assert.strictEqual(M.isMediaUrl("https://a.com/x y"), false)
assert.strictEqual(M.isMediaUrl("https://localhost"), false)
assert.strictEqual(M.isMediaUrl("https://a.com/" + "x".repeat(3000)), false)

// sites
assert.strictEqual(M.mediaSite("https://www.youtube.com/watch?v=1").key, "youtube")
assert.strictEqual(M.mediaSite("https://music.youtube.com/watch?v=1").key, "youtube")
assert.strictEqual(M.mediaSite("https://youtu.be/1").key, "youtube")
assert.strictEqual(M.mediaSite("https://www.instagram.com/reel/x/").key, "instagram")
assert.strictEqual(M.mediaSite("https://vm.tiktok.com/x").key, "tiktok")
assert.strictEqual(M.mediaSite("https://open.spotify.com/track/x").key, "spotify")
assert.strictEqual(M.mediaSite("https://notyoutube.com/x").key, "web")
assert.strictEqual(M.mediaSite("https://vimeo.com/1").label, "vimeo.com")
assert.strictEqual(M.mediaSite("").key, "")

// progress lines
assert.deepStrictEqual(JSON.parse(JSON.stringify(M.parseProgress("PROGRESS  42.1%|   3.20MiB/s|00:12"))),
  { percent: 42.1, speed: "3.20MiB/s", eta: "00:12" })
assert.deepStrictEqual(JSON.parse(JSON.stringify(M.parseProgress("PROGRESS 100.0%|1.02MiB/s|NA"))),
  { percent: 100, speed: "1.02MiB/s", eta: "" })
assert.strictEqual(M.parseProgress("[download] Destination: x"), null)

// saved downloads: bad entries dropped, interrupted ones queued again
const d = M.normalizeDownloads([
  { url: "https://youtu.be/a", state: "running", mode: "audio", title: "A\u0007", file: "relative.mp3" },
  { url: "-rf /", state: "done" },
  { url: "https://youtu.be/b", state: "weird", file: "/home/u/b.mp4" },
  null
])
assert.strictEqual(d.length, 2)
assert.strictEqual(d[0].state, "queued")
assert.strictEqual(d[0].mode, "audio")
assert.strictEqual(d[0].title, "A")
assert.strictEqual(d[0].file, "")
assert.strictEqual(d[1].state, "failed")
assert.strictEqual(d[1].file, "/home/u/b.mp4")

console.log("all tests passed")
