// Writes lists.json: the names the counts server accepts, so that nothing but
// a real verse, chapter, theme or button can ever be counted. Run it when a
// theme or a button is added (counts.test.mjs fails until it has been run):
//
//   node server/counts/lists.mjs

import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const at = (path) => fileURLToPath(new URL(path, import.meta.url));

export function lists() {
  // The books and how many verses each chapter has, as 404.html keeps them.
  const table = /var TABLE = '([^']+)'/.exec(readFileSync(at('../../web/public/404.html'), 'utf8'))[1];
  const books = Object.fromEntries(
    table.split(';').map((row) => {
      const [osis, , , verses] = row.split('|');
      return [osis, verses.split(',').map(Number)];
    }),
  );
  const themes = JSON.parse(readFileSync(at('../../config/themes.json'), 'utf8')).themes.map((t) => t.id);
  const buttons = Object.fromEntries(JSON.parse(readFileSync(at('../../web/src/ui/insights/buttons.json'), 'utf8')).map(([id, label]) => [id, label]));
  return `${JSON.stringify({ books, themes, buttons })}\n`;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) writeFileSync(at('./lists.json'), lists());
