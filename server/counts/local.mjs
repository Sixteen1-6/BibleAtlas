// The counts server on this computer, for trying the site and for the tests:
// the same worker.mjs over a database in memory (or in the file named by DB).
//
//   node server/counts/local.mjs            http://localhost:8787
//   VITE_COUNTS=http://localhost:8787 npm run dev   (in web/)

import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import worker from './worker.mjs';

/** node:sqlite behind the part of Cloudflare's D1 that worker.mjs uses. */
export function openDb(file = ':memory:') {
  const db = new DatabaseSync(file);
  db.exec(readFileSync(new URL('./schema.sql', import.meta.url), 'utf8'));
  const prepare = (sql, values = []) => ({
    bind: (...v) => prepare(sql, v),
    all: async () => ({ results: db.prepare(sql).all(...values) }),
    first: async (column) => {
      const row = db.prepare(sql).get(...values) ?? null;
      return column && row ? row[column] : row;
    },
    run: async () => ({ meta: { changes: Number(db.prepare(sql).run(...values).changes) } }),
  });
  return { prepare, batch: async (all) => Promise.all(all.map((s) => s.run())) };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const port = Number(process.env.PORT ?? 8787);
  const env = { DB: openDb(process.env.DB), SITES: process.env.SITES ?? 'http://localhost:5173,http://localhost:4173' };
  createServer(async (req, res) => {
    const chunks = [];
    for await (const c of req) chunks.push(c);
    const request = new Request(`http://localhost:${port}${req.url}`, { method: req.method, headers: req.headers, body: chunks.length ? Buffer.concat(chunks) : undefined });
    const answer = await worker.fetch(request, env, { waitUntil: () => {} });
    res.writeHead(answer.status, Object.fromEntries(answer.headers));
    res.end(Buffer.from(await answer.arrayBuffer()));
  }).listen(port, () => console.log(`Counts on http://localhost:${port}`));
}
