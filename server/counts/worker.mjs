// The counts server: a small Cloudflare Worker that adds up how Bible Atlas is
// used and hands the sums back to anyone (README.md in this folder).
//
//   POST /         a browser's counts since it last sent any: {"v.John.3.16":1,"s.secs":40}
//   GET  /         the sums, as the Insights window shows them
//   GET  /all.csv  every single count, for anyone who wants to look for themselves
//
// What it never has: an account, a name, a number for a device or a person, an
// address (Cloudflare's rate limiter sees it for a minute; it is never stored
// or logged), or anything a reader typed. A key that is not on the lists below
// is dropped, so words cannot get in even if someone sends them.

import features from '../../web/src/data/features.json' with { type: 'json' };
import lists from './lists.json' with { type: 'json' };

/** Facts about visits. Each is a sum of its own; no two are ever joined. */
const FACTS = {
  // Visits; devices that came that day; devices never seen before; seconds in use; seconds listened.
  s: ['visits', 'devices', 'new', 'secs', 'listen'],
  d: ['phone', 'tablet', 'computer'],
  a: ['chrome', 'safari', 'firefox', 'edge', 'samsung', 'other'],
  n: ['light', 'dark'],
  l: ['simple', 'study', 'deep'],
  b: ['BSB', 'NET', 'ESV'],
  r: ['google', 'bing', 'duckduckgo', 'yahoo', 'facebook', 'instagram', 'x', 'reddit', 'youtube', 'whatsapp', 'github', 'other', 'none'],
  // The hour a visit began, by the reader's own clock.
  o: Array.from({ length: 24 }, (_, h) => String(h)),
  // How the page opened: in good time, slowly, or with an error.
  p: ['ok', 'slow', 'error'],
};
const THEMES = new Set(lists.themes);
const WORD = /^[HG]\d{4}[A-Za-z]?$/;
const NUMBER = /^[1-9]\d{0,2}$/;

const MAX_BODY = 32_000;
const MAX_KEYS = 600;
/** The most one sending may add to one count. */
const MAX_TIMES = 200;
const MAX_SECONDS = 3 * 3600;
/** How old the public page's sums may get. */
const FRESH_MS = 10 * 60_000;
const DAYS_SHOWN = 30;
const TOP = 100;

/** Whether `key` names something that can be counted. */
export function known(key) {
  const [kind, a, b, c, more] = key.split('.');
  if (more !== undefined) return false;
  if (kind === 'v' || kind === 'c' || kind === 't') {
    if (!Object.hasOwn(lists.books, a) || !NUMBER.test(b ?? '')) return false;
    const verses = lists.books[a][Number(b) - 1];
    if (verses === undefined) return false;
    return kind === 'v' ? NUMBER.test(c ?? '') && Number(c) <= verses : c === undefined;
  }
  if (b !== undefined || a === undefined) return false;
  if (kind === 'f') return Object.hasOwn(features, a);
  if (kind === 'k') return Object.hasOwn(lists.buttons, a);
  if (kind === 'h') return THEMES.has(a);
  if (kind === 'w') return WORD.test(a);
  return Object.hasOwn(FACTS, kind) && FACTS[kind].includes(a);
}

const inSeconds = (key) => key.startsWith('t.') || key === 's.secs' || key === 's.listen';

/** The counts in a browser's message that can be kept, or null if it is not one. */
export function read(text) {
  let sent;
  try {
    sent = JSON.parse(text);
  } catch {
    return null;
  }
  if (typeof sent !== 'object' || sent === null || Array.isArray(sent)) return null;
  const out = {};
  for (const [key, n] of Object.entries(sent).slice(0, MAX_KEYS)) {
    if (!Number.isInteger(n) || n < 1 || !known(key)) continue;
    out[key] = Math.min(n, inSeconds(key) ? MAX_SECONDS : MAX_TIMES);
  }
  return out;
}

const ADD = `INSERT INTO counts (period, key, n) SELECT ?1, key, value FROM json_each(?2) WHERE true
  ON CONFLICT (period, key) DO UPDATE SET n = n + excluded.n`;

async function add(request, env) {
  const allowed = (env.SITES ?? '').split(',').map((s) => s.trim());
  if (!allowed.includes(request.headers.get('Origin') ?? '')) return new Response(null, { status: 403 });
  if (Number(request.headers.get('Content-Length') ?? 0) > MAX_BODY) return new Response(null, { status: 413 });
  if (env.LIMIT) {
    const { success } = await env.LIMIT.limit({ key: request.headers.get('CF-Connecting-IP') ?? 'unknown' });
    if (!success) return new Response(null, { status: 429 });
  }
  const text = await request.text();
  if (text.length > MAX_BODY) return new Response(null, { status: 413 });
  const counts = read(text);
  if (!counts) return new Response(null, { status: 400 });
  if (!Object.keys(counts).length) return new Response(null, { status: 204 });
  // The country Cloudflare saw the visit come from: two letters, and never beside anything else.
  const country = request.cf?.country;
  if (counts['s.visits'] && /^[A-Z]{2}$/.test(country ?? '')) counts[`g.${country}`] = counts['s.visits'];

  const day = new Date().toISOString().slice(0, 10);
  const today = Object.fromEntries(['s.visits', 's.devices', 's.secs'].filter((k) => counts[k]).map((k) => [k, counts[k]]));
  const batch = [env.DB.prepare(ADD).bind(`M${day.slice(0, 7)}`, JSON.stringify(counts))];
  if (Object.keys(today).length) batch.push(env.DB.prepare(ADD).bind(`D${day}`, JSON.stringify(today)));
  await env.DB.batch(batch);
  return new Response(null, { status: 204 });
}

/** The sums of one span of time: a month, or every month (`month` null). */
async function sums(db, month) {
  const from = month ? `period = 'M${month}'` : `period >= 'M' AND period < 'N'`;
  const few = `kind NOT IN ('v', 'c', 't', 'w', 'h')`;
  const { results } = await db
    .prepare(
      `WITH k AS (SELECT key, substr(key, 1, instr(key, '.') - 1) AS kind, SUM(n) AS n FROM counts WHERE ${from} GROUP BY key),
        r AS (SELECT kind, key, n, ROW_NUMBER() OVER (PARTITION BY kind ORDER BY n DESC, key) AS at, COUNT(*) OVER (PARTITION BY kind) AS kinds, SUM(n) OVER (PARTITION BY kind) AS total FROM k)
      SELECT kind, key, n, at, kinds, total FROM r WHERE at <= ${TOP} OR ${few} ORDER BY kind, at`,
    )
    .all();
  const out = { n: {}, top: {}, sum: {} };
  for (const r of results) {
    const name = r.key.slice(r.kind.length + 1);
    if (['v', 'c', 't', 'w', 'h'].includes(r.kind)) {
      (out.top[r.kind] ??= []).push([name, r.n]);
      // How many different ones, and how many times in all.
      if (r.at === 1) out.sum[r.kind] = [r.kinds, r.total];
    } else out.n[r.key] = r.n;
  }
  return out;
}

async function addUp(db, now) {
  const today = new Date(now).toISOString().slice(0, 10);
  const first = new Date(now - (DAYS_SHOWN - 1) * 86_400_000).toISOString().slice(0, 10);
  const { results } = await db.prepare(`SELECT period, key, n FROM counts WHERE period >= ?1 AND period < 'E'`).bind(`D${first}`).all();
  const days = {};
  for (const r of results) (days[r.period.slice(1)] ??= {})[r.key.slice(2)] = r.n;
  const since = await db.prepare(`SELECT MIN(period) AS p FROM counts WHERE period >= 'D' AND period < 'E'`).first('p');
  return {
    at: new Date(now).toISOString(),
    since: since ? since.slice(1) : null,
    today,
    days: Object.entries(days)
      .sort(([x], [y]) => (x < y ? -1 : 1))
      .map(([d, k]) => [d, k.visits ?? 0, k.devices ?? 0, k.secs ?? 0]),
    all: await sums(db, null),
    month: await sums(db, today.slice(0, 7)),
  };
}

const OPEN = { 'Access-Control-Allow-Origin': '*', 'X-Content-Type-Options': 'nosniff' };

async function page(env, ctx) {
  const now = Date.now();
  const kept = await env.DB.prepare('SELECT at, body FROM page WHERE id = 1').first();
  const fresh = async () => {
    const body = JSON.stringify(await addUp(env.DB, now));
    await env.DB.prepare('UPDATE page SET at = ?1, body = ?2 WHERE id = 1').bind(now, body).run();
    return body;
  };
  let body = kept?.body;
  if (!body) body = await fresh();
  else if (now - kept.at > FRESH_MS) {
    // One visitor's request adds it up again; everyone else gets the last sums meanwhile.
    const mine = await env.DB.prepare('UPDATE page SET at = ?1 WHERE id = 1 AND at = ?2').bind(now, kept.at).run();
    if (mine.meta.changes) ctx.waitUntil(fresh());
  }
  return new Response(body, { headers: { ...OPEN, 'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=60' } });
}

const WHAT = {
  v: 'verse opened',
  c: 'chapter opened',
  t: 'seconds in chapter',
  w: 'word studied',
  h: 'theme opened',
  f: 'feature used',
  k: 'button pressed',
  s: 'in all',
  d: 'visits by device',
  a: 'visits by browser',
  n: 'visits in light or dark',
  l: 'visits by level',
  b: 'visits by translation',
  r: 'visits by where they came from',
  o: 'visits by hour of the day',
  p: 'how the page opened',
  g: 'visits by country',
};

async function everything(env, request, ctx) {
  const cache = globalThis.caches?.default;
  const hit = await cache?.match(request);
  if (hit) return hit;
  const { results } = await env.DB.prepare(`SELECT period, key, n FROM counts WHERE period >= 'M' AND period < 'N' ORDER BY period DESC, n DESC LIMIT 100000`).all();
  const rows = results.map((r) => {
    const dot = r.key.indexOf('.');
    const kind = r.key.slice(0, dot);
    const name = r.key.slice(dot + 1);
    return `${r.period.slice(1)},${WHAT[kind] ?? kind},${kind === 'f' || kind === 'k' ? `"${(kind === 'f' ? features : lists.buttons)[name] ?? name}"` : name},${r.n}`;
  });
  const res = new Response(`month,what,name,count\n${rows.join('\n')}\n`, {
    headers: { ...OPEN, 'Content-Type': 'text/csv; charset=utf-8', 'Content-Disposition': 'attachment; filename="bible-atlas-counts.csv"', 'Cache-Control': 'public, max-age=3600' },
  });
  if (cache) ctx.waitUntil(cache.put(request, res.clone()));
  return res;
}

export default {
  async fetch(request, env, ctx) {
    const { pathname } = new URL(request.url);
    if (request.method === 'POST' && pathname === '/') return add(request, env);
    if (request.method === 'GET' && pathname === '/') return page(env, ctx);
    if (request.method === 'GET' && pathname === '/all.csv') return everything(env, new Request(new URL('/all.csv', request.url)), ctx);
    return new Response('Not found', { status: 404 });
  },
};
