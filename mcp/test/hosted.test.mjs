// Runs the hosted server in Cloudflare's own runtime on this computer (nothing
// goes online), puts it through every test in server.test.mjs, then tries what
// only a server on the internet meets.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createServer } from 'node:net';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';

const here = (p) => fileURLToPath(new URL(p, import.meta.url));

const free = () =>
  new Promise((done) => {
    const s = createServer().listen(0, '127.0.0.1', () => {
      const { port } = s.address();
      s.close(() => done(port));
    });
  });
const [port, inspector] = [await free(), await free()];
const at = `http://127.0.0.1:${port}`;
const dev = spawn(process.execPath, [here('../node_modules/wrangler/bin/wrangler.js'), 'dev', '--ip', '127.0.0.1', '--port', port, '--inspector-port', inspector], {
  cwd: here('..'),
  env: { ...process.env, WRANGLER_SEND_METRICS: 'false', CI: '1' },
  stdio: ['ignore', 'pipe', 'pipe'],
});
let log = '';
for (const s of [dev.stdout, dev.stderr]) s.on('data', (d) => (log += d));
after(() => dev.kill());
for (let i = 0; ; i++) {
  const up = await fetch(at).then((r) => r.ok, () => false);
  if (up) break;
  if (i > 120 || dev.exitCode !== null) {
    dev.kill();
    throw new Error(`the hosted server did not start:\n${log}`);
  }
  await new Promise((r) => setTimeout(r, 500));
}

const post = (body, headers = {}) => fetch(`${at}/mcp`, { method: 'POST', headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream', ...headers }, body });
const verse = (id = 1) => ({ jsonrpc: '2.0', id, method: 'tools/call', params: { name: 'verses', arguments: { reference: 'John 11:35' } } });

process.env.ATLAS_MCP_URL = `${at}/mcp`;
await import('./server.test.mjs');

test('hosted: the front page says how to connect', async () => {
  const r = await fetch(at);
  assert.match(await r.text(), /\/mcp at the end/);
});

test('hosted: the data files cannot be fetched on their own', async () => {
  for (const p of ['text/John/3.json', 'files/text/John/3.json', 'lex/0.json', 'data/lex/0.json', 'server.js', 'extras/notes.json']) assert.equal((await fetch(`${at}/${p}`)).status, 404, p);
});

test('hosted: a page in a browser may ask', async () => {
  const r = await fetch(`${at}/mcp`, { method: 'OPTIONS', headers: { origin: 'https://example.com', 'access-control-request-method': 'POST' } });
  assert.equal(r.status, 204);
  assert.equal(r.headers.get('access-control-allow-origin'), '*');
  assert.equal((await post(JSON.stringify(verse()), { origin: 'https://example.com' })).status, 200);
});

test('hosted: requests it cannot use are refused, not crashed on', async () => {
  assert.equal((await fetch(`${at}/mcp`)).status, 405);
  assert.equal((await post('{')).status, 400);
  assert.equal((await post('null')).status, 400);
  assert.equal((await post(JSON.stringify({ ...verse(), pad: 'x'.repeat(70_000) }))).status, 413);
  assert.equal((await post(JSON.stringify(Array.from({ length: 11 }, (_, i) => verse(i))))).status, 400);
  // The same body with its length not given beforehand.
  const unsaid = new Blob(['x'.repeat(100_000)]).stream();
  assert.equal((await fetch(`${at}/mcp`, { method: 'POST', body: unsaid, duplex: 'half' })).status, 413);
});

test('hosted: many at once each get their own answer', async () => {
  const refs = ['Genesis 1:1', 'Psalm 23:1', 'Isaiah 53:5', 'John 3:16', 'Romans 8:28', 'Revelation 21:4'];
  const ask = (reference) => post(JSON.stringify({ ...verse(), params: { name: 'original_words', arguments: { reference } } })).then((r) => r.text());
  const alone = [];
  for (const r of refs) alone.push(await ask(r));
  assert.equal(new Set(alone).size, refs.length);
  const together = await Promise.all([...refs, ...refs, ...refs].map(ask));
  together.forEach((t, i) => assert.equal(t, alone[i % refs.length]));
});

test('hosted: one address asking without end is told to wait', async () => {
  let r;
  // The count starts again on each minute of the clock, which may come midway:
  // enough for a whole minute's 300 on both sides of it.
  for (let i = 0; i < 610 && r?.status !== 429; i++) {
    r = await post(JSON.stringify(verse()));
    await r.text();
  }
  assert.equal(r.status, 429);
  assert.equal(r.headers.get('retry-after'), '60');
});
