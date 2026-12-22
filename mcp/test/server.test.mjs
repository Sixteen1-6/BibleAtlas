// Runs the built server as a real MCP client would, against the built data.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { Client } from '@modelcontextprotocol/client';
import { StdioClientTransport } from '@modelcontextprotocol/client/stdio';

const here = (p) => fileURLToPath(new URL(p, import.meta.url));
const data = (p) => readFileSync(here(`../../web/public/data/${p}`), 'utf8');
const client = new Client({ name: 'test', version: '1' });

before(() => client.connect(new StdioClientTransport({ command: process.execPath, args: [here('../dist/bible-atlas-mcp.mjs')] })));
after(() => client.close());

async function call(name, args = {}) {
  const r = await client.callTool({ name, arguments: args });
  // The sources write accents and vowel points in more than one order; NFC settles it.
  return { text: r.content[0].text.normalize('NFC'), error: !!r.isError };
}
const ok = async (name, args) => {
  const r = await call(name, args);
  assert.equal(r.error, false, r.text);
  return r.text;
};
const refused = async (name, args) => {
  const r = await call(name, args);
  assert.equal(r.error, true, r.text);
  return r.text;
};

test('every tool is marked read-only', async () => {
  const { tools } = await client.listTools();
  assert.deepEqual(tools.map((t) => t.name).sort(), ['cross_references', 'original_words', 'search', 'sources', 'themes', 'verses', 'word_study']);
  for (const t of tools) assert.equal(t.annotations.readOnlyHint, true, t.name);
});

test('verses come word for word from the BSB', async () => {
  const meta = JSON.parse(data('meta.json'));
  const bsb = data('bsb.txt').split('\n');
  const john = meta.books.find((b) => b.osis === 'John');
  const at = john.start + john.chapters[0] + john.chapters[1] + 15;
  const text = await ok('verses', { reference: 'jn 3:16' });
  assert.ok(text.includes(`John 3:16  ${bsb[at]}\n`));
  assert.match(text, /Sources:\n- Bible text: Berean Standard Bible/);
});

test('reads lists of references, and says so when one is not in the Bible', async () => {
  assert.equal((await ok('verses', { reference: 'John 3:16, 18; 4:1; Romans 8:28' })).split('\n')[0], 'John 3:16; John 3:18; John 4:1; Romans 8:28');
  assert.equal((await ok('verses', { reference: 'Psalm 23, 24' })).split('\n')[0], 'Psalm 23; Psalm 24');
  assert.equal((await ok('verses', { reference: 'Jude 5, 7' })).split('\n')[0], 'Jude 1:5; Jude 1:7');
  assert.match(await refused('verses', { reference: 'Hezekiah 3:1' }), /not a reference/);
  assert.match(await refused('verses', { reference: 'John 3:16-99' }), /not a reference/);
});

test('says when a passage is cut short, and when the BSB leaves a verse out', async () => {
  assert.match(await ok('verses', { reference: 'Genesis' }), /the first 200 of 1,533 verses\. Ask again from Genesis 8:17 for more/);
  assert.match(await ok('verses', { reference: 'Matthew 17:21' }), /does not include this verse/);
});

test('cross-references are strongest first and stay inside "within"', async () => {
  const text = await ok('cross_references', { reference: 'Isaiah 53:5', within: 'New Testament', limit: 10 });
  const votes = [...text.matchAll(/\[(\d+) votes?\]/g)].map((m) => Number(m[1]));
  assert.equal(votes.length, 10);
  assert.deepEqual(votes, [...votes].sort((x, y) => y - x));
  assert.match(text, /1 Peter 2:24/);
  assert.doesNotMatch(text, /\n(Psalm|Genesis|Isaiah) .*votes?\]/);
  assert.match(text, /OpenBible\.info\. License: CC BY 4\.0/);
});

test('original words: Hebrew, Greek, and English left out where the links slip', async () => {
  assert.match(await ok('original_words', { reference: 'Genesis 1:1' }), /בָּרָ֣א .*"he created" \| BSB: "created" \| root בָּרָא, Strong's H1254A \| verb, Qal perfect/);
  assert.match(await ok('original_words', { reference: 'John 3:16' }), /BSB: "loved" \| root ἀγαπάω, Strong's G0025/);
  const dan = await ok('original_words', { reference: 'Daniel 2:4' });
  assert.doesNotMatch(dan, /"tell!" \| BSB/);
  assert.match(dan, /left out where the links/);
  assert.match(await ok('original_words', { reference: 'Mark 16:9' }), /Manuscripts differ at words 1 to \d+.*double brackets/);
});

test('word study gives Strong first, never the Online Bible definitions', async () => {
  const text = await ok('word_study', { word: 'H7225', limit: 1 });
  assert.match(text, /Strong's dictionary, number H7225: .*the first, in place, time, order or rank/);
  // TBESH's own definition of this word starts so.
  assert.doesNotMatch(text, /1\) first, beginning, best, chief/);
  for (const word of ['agape', 'ἀγάπη', 'G26', 'g0026']) assert.match(await ok('word_study', { word, limit: 0 }), /^ἀγάπη .*G0026/);
  assert.match(await ok('word_study', { word: 'agape' }), /Abbott-Smith's lexicon:\nἀγάπη/);
  // A gap STEPBible filled from another lexicon is not given as Abbott-Smith's.
  assert.doesNotMatch(await ok('word_study', { word: 'G0063' }), /Abbott-Smith/);
  await refused('word_study', { word: 'zzzz' });
});

test('themes: the list, one theme, one verse', async () => {
  assert.match(await ok('themes'), /Lamb \(\d+\)/);
  const lamb = await ok('themes', { theme: 'lamb', within: 'Revelation', limit: 100 });
  assert.match(lamb, /Revelation 5:6/);
  assert.doesNotMatch(lamb, /\nGenesis/);
  assert.match(await ok('themes', { reference: 'John 1:29' }), /- Lamb: "Lamb" \[ἀμνός/);
  await refused('themes', { theme: 'lamb', reference: 'John 1:29' });
  await refused('themes', { theme: 'zzzz' });
});

test('search finds half-remembered and King James wording, and shows only the BSB', async () => {
  assert.match(await ok('search', { query: 'stil small voice' }), /:\n\n1 Kings 19:12 /);
  const kjv = await ok('search', { query: 'yea though I walk through the valley of the shadow of death', limit: 1 });
  assert.match(kjv, /:\n\nPsalm 23:4  Even though I walk/);
  assert.doesNotMatch(kjv, /Yea, though/);
  assert.match(await ok('search', { query: 'love', within: 'Obadiah' }), /^No verse in Obadiah matches "love"/);
  assert.doesNotMatch(await ok('search', { query: 'love', within: 'Ruth' }), /\n(?!Ruth)[1-3]? ?[A-Z][a-z]+ \d+:\d+ /);
});

test('sources are all open, and name no closed translation', async () => {
  const text = await ok('sources');
  const licenses = [...text.matchAll(/ {2}License: (.*)/g)].map((m) => m[1]);
  assert.equal(licenses.length, 10);
  for (const l of licenses) assert.match(l, /^(Public domain|CC BY)/);
  assert.doesNotMatch(text, /English Standard|NET Bible/);
});

test('bad arguments are refused before a tool runs', async () => {
  for (const [name, arguments_] of [['verses', {}], ['search', { query: 'love', limit: 5000 }], ['cross_references', { reference: 'John 3:16', min_votes: 0 }]]) {
    const r = await client.callTool({ name, arguments: arguments_ }).catch((e) => ({ isError: true, e }));
    assert.equal(r.isError, true, name);
  }
});
