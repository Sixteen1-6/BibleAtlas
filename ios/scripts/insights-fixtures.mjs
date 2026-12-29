// What the counts server (server/counts) answers after a few made-up visits, for
// InsightsTests: the app reads the same answer.
//
//   node ios/scripts/insights-fixtures.mjs

import { readFileSync, writeFileSync } from 'node:fs';

// The same days each time this is run.
const NOW = Date.UTC(2026, 11, 29, 15);
let now = NOW;
const Real = Date;
globalThis.Date = class extends Real {
  constructor(...a) {
    super(...(a.length ? a : [now]));
  }
  static now() {
    return now;
  }
};
const { default: worker } = await import('../../server/counts/worker.mjs');
const { openDb } = await import('../../server/counts/local.mjs');
const { known } = await import('../../server/counts/worker.mjs');

const env = { DB: openDb(), SITES: 'https://everyversemap.com' };
const wait = { waitUntil: () => {} };
const visit = { 's.visits': 1, 's.devices': 1, 'd.phone': 1, 'a.safari': 1, 'n.dark': 1, 'l.simple': 1, 'b.BSB': 1, 'r.none': 1, 'o.9': 1 };
const visits = [
  [30, { ...visit, 's.new': 1, 's.secs': 600, 'v.John.3.16': 3, 'c.John.3': 1, 't.John.3': 540, 'f.search': 2, 'k.search': 2, 'k.verse': 5, 'h.lamb': 1 }],
  [1, { ...visit, 's.secs': 90, 'v.Ps.23.1': 1, 'c.Ps.23': 1, 't.Ps.23': 80, 'k.verse': 1, 'w.G0026': 2 }],
  [0, { ...visit, 's.new': 1, 's.secs': 300, 'v.John.3.16': 1, 'c.John.3': 1, 't.John.3': 280, 'f.share': 1, 'k.share': 1 }],
];
for (const [ago, body] of visits) {
  now = NOW - ago * 864e5;
  const request = new Request('https://counts/', { method: 'POST', headers: { Origin: env.SITES }, body: JSON.stringify(body) });
  Object.defineProperty(request, 'cf', { value: { country: 'US' } });
  const r = await worker.fetch(request, env, wait);
  if (r.status !== 204) throw new Error(`The server said ${r.status}`);
}
now = NOW;
const get = async () => (await worker.fetch(new Request('https://counts/'), env, wait)).json();

const read = (p) => JSON.parse(readFileSync(new URL(p, import.meta.url), 'utf8'));
const features = Object.keys(read('../../web/src/data/features.json'));
const watch = readFileSync(new URL('../BibleAtlas/Insights/Watch.swift', import.meta.url), 'utf8');
writeFileSync(
  new URL('../BibleAtlasTests/insights-fixtures.json', import.meta.url),
  `${JSON.stringify({ totals: await get(), features: features.length, buttons: read('../../web/src/ui/insights/buttons.json').length }, null, 1)}\n`,
);
// A name the app counts under and the site does not have is a slip, unless it is the app's own.
const own = ['explore', 'daily', 'talks'];
for (const [, f] of watch.matchAll(/(?:used\(|: )"([a-z-]+)"/g)) if (!own.includes(f) && !known(`f.${f}`)) throw new Error(`"${f}" is not in features.json`);
