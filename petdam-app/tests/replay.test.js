// 실제 pet.html의 산책 스크립트에 geolocation.js를 붙여, 화면이 꺼진 동안의 점을 몰아서 전달해 본다.
// 실행: node tests/replay.test.js [pet.html 경로]
const fs = require("fs"), path = require("path"), vm = require("vm"), assert = require("assert");
const html = fs.readFileSync(process.argv[2] || ["../../pet.html", "../../vibe-coding/pet.html"].map(f => path.join(__dirname, f)).find(f => fs.existsSync(f) && fs.readFileSync(f, "utf8").includes('"latte-walk-live"')), "utf8");
const walk = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m => m[1]).find(s => s.includes('"latte-walk-live"'))?.replace(/^[\s\S]*?(?=\/\* 산책 측정)/, "");
assert(walk, "pet.html에서 산책 스크립트를 찾지 못함");
const shim = fs.readFileSync(path.join(__dirname, "../LatteWalk/geolocation.js"), "utf8");
const meters = (a, b) => { const r = Math.PI / 180, x = (b[1] - a[1]) * r * Math.cos((a[0] + b[0]) / 2 * r), y = (b[0] - a[0]) * r; return Math.hypot(x, y) * 6371000 };

function page(storage, clock, { last = 0, inject = true } = {}) {
  const posts = [], els = {}, docEv = {}, winEv = {};
  const el = id => els[id] ||= { dataset: {}, textContent: "", open: false, setAttribute() {}, removeAttribute() {}, addEventListener() {}, replaceChildren() {},
    classList: { add() {}, remove() {} }, showModal() { this.open = true }, close() { this.open = false } };
  class FakeDate extends Date { constructor(...a) { a.length ? super(...a) : super(clock.now) } static now() { return clock.now } }
  const g = { Date: FakeDate, console, crypto: { randomUUID: () => "id-" + clock.now }, setInterval: () => 1, clearInterval() {}, setTimeout, clearTimeout, alert() {}, confirm: () => true, Map, MutationObserver: class { observe() {} },
    navigator: { geolocation: { watchPosition: () => 1, clearWatch() {} } },
    localStorage: { getItem: k => storage[k] ?? null, setItem: (k, v) => { storage[k] = v }, removeItem: k => { delete storage[k] } },
    document: { hidden: false, documentElement: { hasAttribute: () => false }, getElementById: el, addEventListener: (n, f) => (docEv[n] ||= []).push(f) },
    addEventListener: (n, f) => (winEv[n] ||= []).push(f), webkit: { messageHandlers: { latteWalk: { postMessage: m => posts.push(m) } } },
    latteRoute: { meters, map: () => ({ update() {} }), pack: x => x }, latteTrail: () => null, latteSharedRecords: { uid: () => "u", canWrite: () => true, save: async () => {} } };
  g.PETDAM_KEY = k => k;
  g.window = g; vm.createContext(g);
  if (inject) vm.runInContext(shim.replace("/*LAST_QUEUED_TS*/0", String(last)), g);
  vm.runInContext(walk, g);
  return { g, posts, el, fire: (n, w) => ((w ? winEv : docEv)[n] || []).forEach(f => f()), saved: () => JSON.parse(storage["latte-walk-live"]) };
}
const START = Date.UTC(2026, 11, 30, 5), STEP = 10 / 111194.93;
// 10초마다 10m씩 북쪽으로
const points = (from, n, seq = 1, i0 = 0) => Array.from({ length: n }, (_, i) => ({ seq: seq + i, ts: from + i * 10000, lat: 37.5 + (i0 + i) * STEP, lon: 127, acc: 5 }));
const near = (a, b, m) => assert(Math.abs(a - b) < 1, `${m}: ${a} ≠ ${b}`);
let n = 0; const test = (name, f) => { f(); n++; console.log("통과:", name) };

test("화면이 꺼진 30분을 몰아 받아도 거리·시각이 맞는다", () => {
  const c = { now: START }, st = {}, p = page(st, c); p.g.latteWalk.start("pet");
  const pts = points(START + 1000, 180); c.now = START + 1900000; p.fire("visibilitychange");
  assert.deepStrictEqual(p.posts, ["start", "stop", "start"]);
  assert.strictEqual(p.g.__latteWalk.deliver(pts), 180);
  near(p.saved().m, 1790, "거리"); assert.strictEqual(p.saved().segs.length, 1);
  assert.strictEqual(p.saved().segs[0][5][2], pts[5].ts); assert.strictEqual(p.g.Date.now(), c.now);
});
test("(비교) 시각을 바꾸지 않으면 거리가 틀린다", () => {
  const c = { now: START }, st = {}, p = page(st, c, { inject: false }); let ok;
  p.g.navigator.geolocation.watchPosition = f => { ok = f; return 1 }; p.g.latteWalk.start("pet"); c.now += 1900000;
  points(START + 1000, 180).forEach(q => ok({ timestamp: q.ts, coords: { latitude: q.lat, longitude: q.lon, accuracy: 5 } }));
  assert(Math.abs(p.saved().m - 1790) > 500, "거리 " + p.saved().m);
});
test("같은 묶음을 두 번 받아도 거리가 늘지 않는다", () => {
  const c = { now: START }, st = {}, p = page(st, c); p.g.latteWalk.start("pet");
  const pts = points(START + 1000, 50); c.now += 600000; p.g.__latteWalk.deliver(pts); const m = p.saved().m;
  p.g.__latteWalk.deliver(pts); assert.strictEqual(p.saved().m, m);
});
test("웹 프로세스가 종료되고 3시간 뒤 다시 열어도 이어서 잰다", () => {
  const c = { now: START }, st = {}; let p = page(st, c); p.g.latteWalk.start("pet"); p.g.__latteWalk.deliver(points(START + 1000, 10));
  const rest = points(START + 101000, 1070, 11, 10); c.now = START + 3 * 3600000; p = page(st, c, { last: rest.at(-1).ts });
  assert.strictEqual(p.g.__latteWalk.deliver(rest.slice(0, 200)), 0, "페이지가 준비되기 전에는 받지 않아야 함");
  p.fire("latte:access", true); assert.strictEqual(p.saved().pausedAt, 0);
  for (let i = 0; i < rest.length; i += 200) p.g.__latteWalk.deliver(rest.slice(i, i + 200));
  near(p.saved().m, 10790, "거리");
});
test("일시정지하면 중지를 보내고 점을 받지 않는다", () => {
  const c = { now: START }, st = {}, p = page(st, c); p.g.latteWalk.start("pet"); p.g.__latteWalk.deliver(points(START + 1000, 5)); c.now += 60000;
  p.el("trackPause").onclick(); assert.strictEqual(p.posts.at(-1), "stop"); assert.strictEqual(p.g.__latteWalk.deliver(points(START + 61000, 5, 6, 5)), 0);
  c.now += 60000; p.el("trackGo").onclick(); assert.strictEqual(p.posts.at(-1), "start");
});
test("이전 산책에서 남은 점은 새 산책에 넣지 않는다", () => {
  const c = { now: START }, st = {}, p = page(st, c); p.g.latteWalk.start("pet");
  assert.strictEqual(p.g.__latteWalk.deliver(points(START - 600000, 20)), 20); assert.strictEqual(p.saved().segs[0].length, 0);
});
console.log(n + "개 모두 통과");
