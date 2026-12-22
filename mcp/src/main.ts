// Starts the server on this computer, over stdin and stdout. It opens no port
// and reads only the built data. Stdout carries the protocol, so messages for
// people go to stderr.
//
//   node mcp/dist/bible-atlas-mcp.mjs [--data <folder>]

import { existsSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { serveStdio } from '@modelcontextprotocol/server/stdio';
import { openBible } from './atlas';
import { setDataDir } from './files';
import { saveIndex } from './ready';
import { createServer } from './server';
import { readSources } from './sources';

const VERSION = '0.2.0';

async function main(): Promise<void> {
  const { values } = parseArgs({ options: { data: { type: 'string' }, 'save-index': { type: 'boolean' } } });
  const dir = values.data ? resolve(values.data) : fileURLToPath(new URL('../../web/public/data', import.meta.url));
  if (!existsSync(join(dir, 'meta.json'))) throw new Error(`no Bible Atlas data in ${dir}. Run "make data" in the repository first, or give its folder with --data.`);
  setDataDir(dir);
  const bible = await openBible();
  // Only build.mjs asks for this, having removed any older index.
  if (values['save-index']) return saveIndex(bible.a.meta.buildId, await bible.extra());
  const sources = readSources(bible);
  serveStdio(() => createServer(bible, sources, VERSION), { onerror: (e) => console.error(e) });
}

main().catch((e) => {
  console.error(`Bible Atlas MCP: ${e instanceof Error ? e.message : e}`);
  process.exit(1);
});
