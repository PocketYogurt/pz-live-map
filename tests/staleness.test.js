// Exercise the overlay's freshness rule against the cases that matter.
// Mirrors the logic in tools/zmap/overlay/overlay.js refresh().
const STALE_SECONDS = 20;

function decide(data, nowSec) {
  const updated = (data && data.updated) || 0;
  const age = Math.floor(nowSec) - updated;
  if (!updated || age > STALE_SECONDS || age < -60) return [];
  return data.players || [];
}

const now = 1796919700;
const me = [{ username: "Survivor", x: 11416, y: 6839, z: 0, heading: 0 }];

const cases = [
  ["live, 0s old",           { updated: now,       players: me }, 1],
  ["live, 2s old",           { updated: now - 2,   players: me }, 1],
  ["live, 20s old (edge)",   { updated: now - 20,  players: me }, 1],
  ["everyone left, 21s old", { updated: now - 21,  players: me }, 0],
  ["server paused, 1h old",  { updated: now - 3600, players: me }, 0],
  ["empty players list",     { updated: now,       players: [] }, 0],
  ["no timestamp at all",    { players: me }, 0],
  ["null body",              null, 0],
  ["clock skew 30s ahead",   { updated: now + 30,  players: me }, 1],
  ["clock skew 5min ahead",  { updated: now + 300, players: me }, 0],
];

let fail = 0;
for (const [name, data, want] of cases) {
  const got = decide(data, now).length;
  const ok = got === want ? "ok  " : "FAIL";
  if (got !== want) fail++;
  console.log(`${ok} ${name.padEnd(26)} want ${want} got ${got}`);
}
console.log(fail === 0 ? "\nall cases pass" : `\n${fail} FAILED`);
process.exit(fail === 0 ? 0 : 1);
