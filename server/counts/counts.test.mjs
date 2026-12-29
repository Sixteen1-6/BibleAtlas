// node --test server/counts/counts.test.mjs

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { lists } from './lists.mjs';
import { openDb } from './local.mjs';
import worker, { known, read } from './worker.mjs';

const SITE = 'https://everyversemap.com';

function server(more = {}) {
  const env = { DB: openDb(), SITES: SITE, ...more };
  const waiting = [];
  const ctx = { waitUntil: (p) => waiting.push(p) };
  const send = (body, { origin = SITE, country } = {}) => {
    const r = new Request('https://counts.test/', { method: 'POST', body: typeof body === 'string' ? body : JSON.stringify(body), headers: origin ? { Origin: origin } : {} });
    Object.defineProperty(r, 'cf', { value: { country } });
    return worker.fetch(r, env, ctx);
  };
  const get = async (path = '/') => {
    const r = await worker.fetch(new Request(`https://counts.test${path}`), env, ctx);
    await Promise.all(waiting.splice(0));
    return r;
  };
  return { env, send, get };
}

test('lists.json is up to date', () => {
  assert.equal(readFileSync(new URL('./lists.json', import.meta.url), 'utf8'), lists());
});

test('only real things can be counted', () => {
  for (const k of ['v.John.3.16', 'v.Ps.119.176', 'c.Jude.1', 't.Gen.50', 'f.search', 'f.x-voices', 'k.share', 'k.other', 'a.safari', 'n.dark', 'h.lamb', 'w.G0026', 'w.H2022G', 's.visits', 'd.phone', 'o.0', 'o.23', 'r.none']) assert.ok(known(k), k);
  for (const k of ['v.John.3.37', 'v.John.22.1', 'v.John.3', 'c.John.3.16', 'v.John.03.16', 'v.John.3.16.1', 'v.constructor.1.1', 'f.constructor', 'k.constructor', 'k.my note', 'f.how do I forgive', 'h.nonsense', 'w.love', 'o.24', 'g.US', 'g.my words', 's.toString', 'toString.x', 'John 3:16', '', '.', 'v', 'q.what is hell'])
    assert.ok(!known(k), k);
});

test('every button has one name, and words that can be matched', () => {
  const rows = JSON.parse(readFileSync(new URL('../../web/src/ui/insights/buttons.json', import.meta.url), 'utf8'));
  assert.equal(new Set(rows.map(([id]) => id)).size, rows.length);
  for (const [id, label, selector, words] of rows) {
    assert.match(id, /^[a-z][a-z-]*$/);
    assert.ok(label && selector, id);
    if (words) new RegExp(words);
  }
  assert.equal(rows.at(-1)[0], 'other');
});

test('a message keeps only what can be counted, within limits', () => {
  assert.deepEqual(read('{"v.John.3.16":2,"f.search":1,"my question":1,"f.ask":-1,"f.map":1.5,"f.share":"3","s.secs":9999999,"f.theme":9999}'), { 'v.John.3.16': 2, 'f.search': 1, 's.secs': 10800, 'f.theme': 200 });
  for (const bad of ['', 'x', '[]', 'null', '3', '"words"']) assert.equal(read(bad), null);
  assert.deepEqual(read('{"__proto__":{"f.search":1}}'), {});
});

test('counts add up, small ones too', async () => {
  const s = server();
  assert.equal((await s.send({ 'v.John.3.16': 1, 'c.John.3': 1, 't.John.3': 40, 's.visits': 1, 's.devices': 1, 's.new': 1, 's.secs': 60, 'f.search': 2 }, { country: 'NP' })).status, 204);
  assert.equal((await s.send({ 'v.John.3.16': 1, 'v.Ps.23.1': 1, 's.visits': 1, 's.secs': 30, 'f.ask': 1 }, { country: 'US' })).status, 204);
  const t = await (await s.get()).json();
  assert.deepEqual(t.all.top.v, [['John.3.16', 2], ['Ps.23.1', 1]]);
  assert.deepEqual(t.all.sum.v, [2, 3]);
  assert.deepEqual(t.all.n, { 'f.search': 2, 'f.ask': 1, 'g.NP': 1, 'g.US': 1, 's.secs': 90, 's.visits': 2, 's.devices': 1, 's.new': 1 });
  assert.deepEqual(t.month, t.all);
  const today = new Date().toISOString().slice(0, 10);
  assert.deepEqual(t.days, [[today, 2, 1, 90]]);
  assert.equal(t.since, today);
});

test('the sums are kept for a while, then added up again', async () => {
  const s = server();
  await s.send({ 'f.map': 1 });
  assert.equal((await (await s.get()).json()).all.n['f.map'], 1);
  await s.send({ 'f.map': 1 });
  assert.equal((await (await s.get()).json()).all.n['f.map'], 1);
  await s.env.DB.prepare('UPDATE page SET at = 1').run();
  await s.get(); // the last sums, while they are added up again
  assert.equal((await (await s.get()).json()).all.n['f.map'], 2);
});

test('older months count in all, not in this month', async () => {
  const s = server();
  await s.env.DB.prepare(`INSERT INTO counts VALUES ('M2026-01', 'v.John.3.16', 5)`).run();
  await s.send({ 'v.John.3.16': 1 });
  const t = await (await s.get()).json();
  assert.deepEqual([t.all.top.v, t.month.top.v], [[['John.3.16', 6]], [['John.3.16', 1]]]);
});

test('the longest lists are cut to a hundred, and still say how many there are', async () => {
  const s = server();
  await s.send(Object.fromEntries(Array.from({ length: 150 }, (_, i) => [`v.Ps.119.${i + 1}`, 1])));
  const t = await (await s.get()).json();
  assert.equal(t.all.top.v.length, 100);
  assert.deepEqual(t.all.sum.v, [150, 150]);
});

test('only the site can send, and not too often or too much', async () => {
  const s = server();
  assert.equal((await s.send({ 'f.map': 1 }, { origin: 'https://example.com' })).status, 403);
  assert.equal((await s.send({ 'f.map': 1 }, { origin: null })).status, 403);
  assert.equal((await s.send('x'.repeat(40_000))).status, 413);
  assert.equal((await s.send('not counts')).status, 400);
  assert.equal((await s.send({ 'my question': 1 })).status, 204);
  assert.equal((await server({ LIMIT: { limit: async () => ({ success: false }) } }).send({ 'f.map': 1 })).status, 429);
  assert.deepEqual((await (await s.get()).json()).all.n, {});
});

test('every count can be downloaded', async () => {
  const s = server();
  await s.send({ 'v.John.3.16': 1, 'f.own-audio': 1 });
  const lines = (await (await s.get('/all.csv')).text()).trim().split('\n');
  const month = new Date().toISOString().slice(0, 7);
  assert.equal(lines[0], 'month,what,name,count');
  assert.deepEqual(lines.slice(1).sort(), [`${month},feature used,"Your own audio",1`, `${month},verse opened,John.3.16,1`]);
  assert.equal((await s.get('/other')).status, 404);
});
