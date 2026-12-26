// Writes BibleAtlas/Ask/AskTables.swift: the word lists Ask the Bible reads a question
// by, taken from the site's own files (web/src/ui/ask/*.ts), never typed again here.
// Run after changing one of those lists (Node 22.15 or later):
//   node ios/scripts/ask-tables.mjs

import { existsSync, readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { registerHooks } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const web = realpathSync(join(here, '../../web'));

/** Lists the site keeps to its own file. */
const INNER = {
  'words.ts': ['PLAIN', 'SAME', 'OTHER', 'ASKING'],
  'ask.ts': ['KEEP', 'ABOUT', 'INFLECT', 'TELLING'],
  'books.ts': ['PERSON_BOOKS', 'WORD_BOOKS', 'SHORT', 'IN_PARTS'],
  'quote.ts': ['SMALL'],
  'gather.ts': ['BIBLE_WORDS', 'INSTEAD', 'TWO', 'FILLER', 'PERSONAL', 'SPANS', 'WHY', 'REASON', 'PHRASES', 'OLD_SENSE', 'TEACHING'],
};
// Words about ending one's life are left out: SearchEngine.isAboutEndingLife has them.
/** What those files read that these lists do not need. */
const EMPTY = 'export const signal = (value) => ({ value, peek() { return this.value; } }); export const effect = () => {}; export const paletteOpen = signal(false), openPanel = signal(null);' +
  'export const loadJson = () => {}, loadBytes = loadJson, closeExtra = loadJson, setOpener = loadJson, locate = loadJson, chapterRange = loadJson, loadExtraText = loadJson, loadPlainText = loadJson, plainText = loadJson, extraText = loadJson, tokens = loadJson;';
globalThis.__ASK_KEY__ = '';
registerHooks({
  resolve(name, context, next) {
    if (!name.startsWith('.') && !name.startsWith('file:') && !name.startsWith('node:')) return { url: 'stub:', shortCircuit: true };
    if (name.startsWith('./') && context.parentURL?.includes('/ui/ask/') && existsSync(new URL(`${name}.ts`, context.parentURL))) return { url: new URL(`${name}.ts`, context.parentURL).href, shortCircuit: true };
    if (name.startsWith('..') && context.parentURL?.includes('/ui/ask/')) return { url: 'stub:', shortCircuit: true };
    return next(name, context);
  },
  load(url, context, next) {
    if (url === 'stub:') return { format: 'module', source: EMPTY, shortCircuit: true };
    const file = url.split('/').pop();
    if (!url.includes('/ui/ask/') || !INNER[file]) return next(url, context);
    return { format: 'module-typescript', source: `${readFileSync(fileURLToPath(url), 'utf8')}\nexport { ${INNER[file].join(', ')} };\n`, shortCircuit: true };
  },
});
const at = (f) => import(pathToFileURL(join(web, 'src/ui/ask', f)).href);
const [W, A, B, Q, G] = [await at('words.ts'), await at('ask.ts'), await at('books.ts'), await at('quote.ts'), await at('gather.ts')];

/** A long string over many lines, which Swift joins again. */
function text(s) {
  const out = [];
  let line = '';
  for (const word of s.split(/(?<=[ |,])/)) {
    if ((line + word).length > 150) {
      out.push(line);
      line = '';
    }
    line += word;
  }
  return `"""\n        ${[...out, line].join('\\\n        ')}\n        """`;
}
const set = (x) => text([...x].join(' '));
const re = (r) => `#"${r.source}"#`;
const pair = ([k, vs]) => `${k}=${vs.join(',')}`;

const swift = `// The word lists of Ask the Bible, written by scripts/ask-tables.mjs from the
// site's own (web/src/ui/ask): change them there, and run that again.
// Words are split by spaces; "die=death,dead|sad=sorrow" gives each word its list.
// The patterns are the site's, as JavaScript reads them (AskPattern).

enum AskTables {
    static let question = ${set(W.QUESTION_WORDS)}
    static let stop = ${set(W.STOP)}
    static let plain = ${set(W.PLAIN)}
    /// Each word with the one that stands for its group.
    static let same = ${text([...W.SAME].map(([k, v]) => `${k}=${v}`).join('|'))}
    static let other = ${set(W.OTHER)}
    static let asking: [(String, String)] = [
${W.ASKING.map(([k, r]) => `        ("${k}", ${re(r)}),`).join('\n')}
    ]

    static let keep = ${set(A.KEEP)}
    static let about = ${re(A.ABOUT)}
    static let inflect = ${set(A.INFLECT)}
    static let telling = ${set(A.TELLING)}

    static let personBooks = ${set(B.PERSON_BOOKS)}
    static let wordBooks = ${set(B.WORD_BOOKS)}
    static let short = ${text(Object.entries(B.SHORT).map(([k, v]) => `${k}=${v}`).join('|'))}
    static let inParts = ${set(B.IN_PARTS)}
    static let cite = ${re(B.CITE)}

    static let small = ${set(Q.SMALL)}

    static let bibleWords = ${text(Object.entries(G.BIBLE_WORDS).map(pair).join('|'))}
    static let instead = ${set(G.INSTEAD)}
    static let two = ${set(G.TWO)}
    static let filler = ${set(G.FILLER)}
    static let spans = ${set(G.SPANS)}
    static let oldSense = ${set(G.OLD_SENSE)}
    static let personal = ${re(G.PERSONAL)}
    static let why = ${re(G.WHY)}
    static let reason = ${re(G.REASON)}
    static let teaching: [String: Double] = [${Object.entries(G.TEACHING).map(([k, v]) => `"${k}": ${v}`).join(', ')}]
    static let phrases: [(String, String)] = [
${G.PHRASES.map(([r, ws]) => `        (${re(r)}, "${ws.join(',')}"),`).join('\n')}
    ]
}
`;
writeFileSync(join(here, '../BibleAtlas/Ask/AskTables.swift'), swift);
const flags = [W.ASKING.map((x) => x[1]), A.ABOUT, B.CITE, G.PERSONAL, G.WHY, G.REASON, G.PHRASES.map((x) => x[0])].flat().map((r) => r.flags);
console.log(`${Object.keys(G.BIBLE_WORDS).length} words, ${G.PHRASES.length} phrases; flags: ${[...new Set(flags)].join(', ')}`);
