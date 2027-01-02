// The same server on Cloudflare, for assistants that connect over the internet.
// Anyone may read; there is nothing to sign in to, nothing to change, and
// nothing about who asked or what they asked is kept.
//
//   https://<address>/mcp

import { createMcpHandler } from '@modelcontextprotocol/server';
import { openBible } from './atlas';
import { oneCall } from './hosted-files';
import { VERSION, createServer } from './server';
import { readSources } from './sources';

interface Env {
  /** Counts requests by address, for a minute at a time. */
  LIMIT: { limit(q: { key: string }): Promise<{ success: boolean }> };
}

/** Far longer than any real request. */
const MAX_BODY = 64 * 1024;
/** Most requests sent as one. */
const MAX_BATCH = 10;

const ABOUT = `Bible Atlas, for assistants (Model Context Protocol).

Add this address to your assistant as a connector, with /mcp at the end. It is free, read-only and needs no account.
It gives the Bible's text, the links between its verses, its Hebrew, Aramaic and Greek words, its people, places and themes, each with its source.

The site: https://everyversemap.com
What it holds and where it comes from: https://github.com/Sixteen1-6/BibleAtlas/tree/main/mcp
`;

// Read while the server starts, which is not counted against any request.
const bible = await openBible();
await bible.extra();
const sources = readSources(bible);
const mcp = createMcpHandler(() => createServer(bible, sources, VERSION), { onerror: (e) => console.error(e) });

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'POST, OPTIONS',
  'access-control-allow-headers': 'content-type, accept, authorization, mcp-protocol-version, mcp-session-id, mcp-method, mcp-name, last-event-id',
  'access-control-max-age': '86400',
};

/** An error as the protocol words it. */
const refuse = (status: number, message: string, headers = {}) => Response.json({ jsonrpc: '2.0', id: null, error: { code: -32600, message } }, { status, headers });

/** The body, or null if it is longer than any real request. */
async function read(request: Request): Promise<string | null> {
  if (Number(request.headers.get('content-length')) > MAX_BODY) return null;
  const parts: Uint8Array[] = [];
  let size = 0;
  for await (const part of (request.body ?? []) as AsyncIterable<Uint8Array>) {
    size += part.byteLength;
    if (size > MAX_BODY) return null;
    parts.push(part);
  }
  return new TextDecoder().decode(await new Blob(parts as BlobPart[]).arrayBuffer());
}

async function answer(request: Request, env: Env): Promise<Response> {
  const path = new URL(request.url).pathname;
  if (path === '/' && (request.method === 'GET' || request.method === 'HEAD')) return new Response(ABOUT, { headers: { 'content-type': 'text/plain; charset=utf-8' } });
  if (path !== '/mcp') return new Response('Not found. The address ends in /mcp.\n', { status: 404 });
  if (request.method === 'OPTIONS') return new Response(null, { status: 204 });
  if (request.method !== 'POST') return refuse(405, 'Method not allowed.', { allow: 'POST, OPTIONS' });

  const { success } = await env.LIMIT.limit({ key: request.headers.get('cf-connecting-ip') ?? '' });
  if (!success) return refuse(429, 'Too many requests. Wait a minute and ask again.', { 'retry-after': '60' });

  const body = await read(request);
  if (body === null) return refuse(413, 'That request is too long.');
  let asked: unknown;
  try {
    asked = JSON.parse(body);
  } catch {
    return Response.json({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'That is not JSON.' } }, { status: 400 });
  }
  if (Array.isArray(asked) && asked.length > MAX_BATCH) return refuse(400, `Send at most ${MAX_BATCH} requests at once.`);
  return oneCall(() => mcp.fetch(new Request(request.url, { method: 'POST', headers: request.headers, body }), { parsedBody: asked }));
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const r = await answer(request, env);
    const out = new Response(r.body, r);
    for (const [k, v] of Object.entries(CORS)) out.headers.set(k, v);
    return out;
  },
};
