// Runs the built server as a real MCP client would, against the built data.
// hosted.test.mjs runs the same tests on the hosted server, at ATLAS_MCP_URL.
import assert from 'node:assert/strict';
import { copyFileSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, before, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { Client, StreamableHTTPClientTransport } from '@modelcontextprotocol/client';
import { StdioClientTransport } from '@modelcontextprotocol/client/stdio';

const here = (p) => fileURLToPath(new URL(p, import.meta.url));
const data = (p) => readFileSync(here(`../../web/public/data/${p}`), 'utf8');
const client = new Client({ name: 'test', version: '1' });

const url = process.env.ATLAS_MCP_URL;
before(() => client.connect(url ? new StreamableHTTPClientTransport(new URL(url)) : new StdioClientTransport({ command: process.execPath, args: [here('../dist/bible-atlas-mcp.mjs')] })));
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
  assert.deepEqual(tools.map((t) => t.name).sort(), [
    'connections',
    'cross_references',
    'journeys',
    'manuscript_differences',
    'original_words',
    'overview',
    'people',
    'places',
    'quotations_and_parallels',
    'search',
    'sources',
    'themes',
    'topics',
    'verses',
    'word_study',
  ]);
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
  for (const reference of ['John 3:16-99', 'John 3:18-16', 'Genesis 1:0']) assert.match(await refused('verses', { reference }), /not a reference/);
  assert.equal((await ok('verses', { reference: 'Jude 1-3' })).split('\n')[0], 'Jude 1:1–3');
  assert.match(await ok('verses', { reference: 'Malachi 4:6 - Matthew 1:1' }), /\nMalachi 4:6 .*\nMatthew 1:1 .*\n\n/);
});

test('says when a passage is cut short, and when the BSB leaves a verse out', async () => {
  assert.match(await ok('verses', { reference: 'Genesis' }), /the first 200 of 1,533 verses\. Ask again from Genesis 8:17 for more/);
  assert.match(await ok('verses', { reference: 'Matthew 17:21' }), /does not include this verse/);
});

test('cross-references are strongest first and stay inside "within"', async () => {
  const text = await ok('cross_references', { reference: 'Isaiah 53:5', within: 'New Testament', limit: 10 });
  const votes = [...text.matchAll(/\[(\d+) votes?[,\]]/g)].map((m) => Number(m[1]));
  assert.equal(votes.length, 10);
  assert.deepEqual(votes, [...votes].sort((x, y) => y - x));
  assert.match(text, /1 Peter 2:24/);
  assert.doesNotMatch(text, /\n(Psalm|Genesis|Isaiah) .*votes?[,\]]/);
  assert.match(text, /OpenBible\.info\. License: CC BY 4\.0/);
});

test('votes are each link\'s own, and a verse inside a linked passage has its links', async () => {
  const deut = await ok('cross_references', { reference: 'Deuteronomy 6:7', within: 'Deuteronomy 4' });
  assert.match(deut, /\nDeuteronomy 4:9 {2}\[231 votes\]/);
  assert.match(deut, /\nDeuteronomy 4:9–10 {2}\[14 votes\]/);
  assert.match(await ok('cross_references', { reference: 'Psalm 51:17', within: '1 Samuel 15:22' }), /1 Samuel 15:22 {2}\[364 votes, linked to Psalm 51:16–17\]/);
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

test('verses in an older translation, and with the verses around them', async () => {
  const kjv = await ok('verses', { reference: 'John 3:16', translation: 'KJV' });
  assert.match(kjv, /John 3:16 {2}For God so loved the world, that he gave his only begotten Son/);
  assert.doesNotMatch(kjv, /Berean/);
  const end = await ok('verses', { reference: 'Malachi 4:6', context: 2 });
  assert.deepEqual([...end.matchAll(/^(\w+ \d+:\d+) {2}/gm)].map((m) => m[1]), ['Malachi 4:4', 'Malachi 4:5', 'Malachi 4:6']);
});

test('overview gathers what there is and names the tool for each', async () => {
  const text = await ok('overview', { reference: 'Matthew 3' });
  assert.match(text, /Strongest links: .*\[cross_references\]/);
  assert.match(text, /Matthew 3:3 quotes Isaiah 40:3\. \[quotations_and_parallels\]/);
  assert.match(text, /People named: John the Baptist; .*\[people\]/);
  assert.match(text, /Places named: .*Judea.*\[places\]/);
  const { tools } = await client.listTools();
  for (const [, name] of text.matchAll(/\[([a-z_]+)\]/g)) assert.ok(tools.some((t) => t.name === name), name);
  assert.match(await refused('overview', { reference: 'Matthew' }), /90 verses or fewer/);
});

test('connections: every step is a link with enough votes, and the ends are right', async () => {
  const text = await ok('connections', { from: 'Genesis 3:15', to: 'Revelation 12:9', min_votes: 5 });
  const chain = text.split('Chain 1')[1].split('Chain 2')[0].split('\n').filter((l) => / {2}/.test(l) && !l.startsWith(' '));
  assert.match(chain[0], /^Genesis 3:15 /);
  assert.match(chain.at(-1), /^Revelation 12:9 /);
  // Each step against the links themselves, which cross_references lists with their votes.
  for (const part of text.split(/Chain \d/).slice(1)) {
    const steps = [...part.matchAll(/^((?:[1-3] )?[A-Z][A-Za-z ]+ \d+:\d+) {2}.*(?:\n {2}\[linked by (\d+) votes?)?/gm)];
    for (let i = 0; i + 1 < steps.length; i++) {
      assert.ok(Number(steps[i][2]) >= 5);
      const links = await ok('cross_references', { reference: steps[i][1], within: steps[i + 1][1], limit: 100 });
      assert.match(links, new RegExp(`\\[${steps[i][2]} votes?[,\\]]`), `${steps[i][1]} to ${steps[i + 1][1]}`);
    }
  }
  assert.match(await refused('connections', { from: 'Genesis 3', to: 'John 1:1' }), /one verse/);
});

test('people: family, several of one name, and picking one by a verse', async () => {
  assert.match(await ok('people', { name: 'Ruth' }), /Married to: .*Boaz/);
  assert.match(await ok('people', { name: 'Israel', limit: 0 }), /^Jacob \(Israel\): /);
  assert.match(await ok('people', { name: 'Zechariah' }), /people could be meant by "Zechariah"/);
  assert.match(await ok('people', { name: 'Zechariah', reference: 'Luke 1:5' }), /^Zechariah: .*\nMarried to: Elizabeth\nChildren: John the Baptist/);
  assert.match(await ok('people', { name: 'Hezekiah', limit: 0 }), /\nFather: Ahaz\nMother: Abijah\n[\s\S]*Places: Jerusalem \(born and died there, 2 Chronicles 32:33\)/);
  // The best known of a name leads, however the list writes the others.
  assert.match(await ok('people', { name: 'Jesus', limit: 0 }), /The one named most:\nJesus Christ: [\s\S]*Luke 3:23 says Jesus "was regarded as the son of Joseph"/);
  const john = await ok('people', { name: 'John', limit: 0 });
  for (const n of ['John the Baptist', 'John the Apostle', 'John Mark']) assert.match(john, new RegExp(`- ${n}`));
  assert.match(await ok('people', { name: 'Saul', limit: 0 }), /Ask for "Paul"/);
  assert.match(await refused('people', { name: 'Levi', reference: 'Mark 2' }), /listed under .*Matthew/);
  assert.match(await refused('people', { reference: 'Ruth 1', within: 'Ruth' }), /"within" goes with the name/);
  assert.match(await refused('people', { name: 'Abram' }), /Ask for "Abraham"/);
  assert.match(await refused('people', { name: 'God' }), /not in the list of people/);
});

test('places: how sure the site is, and never the site\'s own talk of its map', async () => {
  assert.match(await ok('places', { name: 'Jerusalem', limit: 1 }), /31\.78° N, 35\.23° E \(100 in 100\)/);
  assert.match(await ok('places', { name: 'Antioch', reference: 'Acts 13:14' }), /named in 4 verses/);
  assert.match(await ok('places', { name: 'Egypt', limit: 0 }), /only one point that stands for it[\s\S]*Exodus from Egypt \(1491 BC, [\s\S]*Jacob \(Israel\) \(died here, [\s\S]*Theographic/);
  assert.match(await ok('places', { name: 'Eden', reference: 'Genesis 2:8' }), /unknown|uncertain/i);
  for (const name of ['Azekah', 'Zarephath']) assert.doesNotMatch(await ok('places', { name, limit: 0 }), /\bmap\b/);
});

test('journeys and tours: the list, and one of them in order', async () => {
  assert.match(await ok('journeys'), /Paul’s voyage to Rome \(13 stops\)[\s\S]*The Shepherd \(34 verses\)/);
  assert.match(await ok('journeys', { name: 'Rome' }), /\n1\. Jerusalem, .*\n {3}Acts 23:11[\s\S]*\n13\. Rome, /);
  assert.match(await refused('journeys', { name: 'Paul' }), /Several match/);
});

test('quotations, fulfilments and parallels, with no writer\'s opinion among them', async () => {
  assert.match(await ok('quotations_and_parallels', { reference: 'Isaiah 7:14' }), /Matthew 1:23 quotes Isaiah 7:14[\s\S]*fulfilled in Matthew 1:23\. Matthew 1:22 says[\s\S]*config\/parallels\.json/);
  assert.match(await ok('quotations_and_parallels', { reference: 'Mark 15:24' }), /Mark 15:24 echoes Psalm 22:18/);
  assert.match(await ok('overview', { reference: 'Mark 15:24' }), /\nEchoed: Mark 15:24 echoes Psalm 22:18/);
  assert.match(await ok('quotations_and_parallels', { reference: 'Mark 1:9' }), /The same account: Matthew 3:13–17/);
  // Every pair in the data that only Christian writers name stays out.
  const { pairs } = JSON.parse(data('extras/prophecies.json'));
  assert.ok(pairs.some((p) => p[4] === 0));
  const whole = await ok('quotations_and_parallels', { reference: 'Old Testament', limit: 100 });
  assert.equal(whole.match(/, fulfilled in /g).length, pairs.filter((p) => p[4] === 1).length);
  assert.doesNotMatch(whole, /Matthew Henry|Calvin|Catena/);
});

test('manuscript differences give one footnote once', async () => {
  const text = await ok('manuscript_differences', { reference: 'John 7:53-8:11' });
  assert.equal(text.match(/Some early manuscripts do not include John 7:53/g).length, 1);
  assert.match(text, /John 7:53–8:11, from the footnote on John 7:52/);
  assert.match(await ok('manuscript_differences', { reference: '1 John 5:21' }), /: add "Amen"/);
  assert.match(await ok('manuscript_differences', { reference: 'Matthew 5:22' }), /: add "without cause"/);
  assert.match(text, /leave out John 7:53–8:11/);
  // Footnotes the site's build cannot take apart are given whole.
  assert.match(await ok('manuscript_differences', { reference: 'Mark 16:8' }), /Some early manuscripts end the Gospel of Mark after verse 8/);
  assert.match(await ok('manuscript_differences', { reference: 'Luke 22:43-44' }), /Some manuscripts do not include verses 43 and 44/);
  assert.match(await ok('manuscript_differences', { reference: 'John 11:35' }), /no footnote here/);
});

test('topics: a subject, a verse, and a near miss', async () => {
  assert.match(await ok('topics', { topic: 'forgiveness', within: 'Matthew', limit: 50 }), /\nMatthew 6:14 /);
  assert.match(await ok('topics', { reference: 'Matthew 6:14' }), /- Forgiveness \(/);
  assert.match(await ok('topics', { topic: 'love', within: '1 Corinthians 13', limit: 50 }), /\n1 Corinthians 13:13 /);
  assert.match(await ok('topics', { topic: 'prodigal son', limit: 1 }), /^Prodigal Son: 22 verses[\s\S]*\nLuke 15:11 /);
  assert.match(await ok('topics', { topic: 'love', limit: 1 }), /Brady Stephenson/);
  assert.match(await refused('topics', { topic: 'marrying' }), /Close ones: .*Marriage/);
  await refused('topics', {});
});

test('word study adds forms and family, and Syriac is called a later translation', async () => {
  const text = await ok('word_study', { word: 'G26', limit: 0 });
  assert.match(text, /- ἀγάπης, 18 times: noun, genitive/);
  assert.match(text, /- ἀγαπάω .*: the word it comes from/);
  assert.match(await ok('original_words', { reference: 'John 11:35', syriac: true }), /In Syriac.*\n.*\nThis is a later translation made from the Greek, the Peshitta/);
  assert.match(await ok('original_words', { reference: 'Jude 1:2', syriac: true }), /a Syriac version later than the Peshitta/);
  assert.match(await ok('word_study', { word: 'hesed', limit: 0 }), /H2617A\n/);
});

test('search points to the other tools that know the name', async () => {
  assert.match(await ok('search', { query: 'Jericho', limit: 1 }), /places: 2 places of that name/);
  assert.match(await refused('search', { query: 'John 3:16' }), /Use verses/);
  assert.match(await ok('search', { query: 'love is patient', limit: 3 }), /\n1 Corinthians 13:4 .*\n\nThese have only some of the words:/);
  assert.match(await ok('search', { query: 'forgiveness', limit: 1 }), /topics: Forgiveness/);
});

test('each answer credits the works it draws on', async () => {
  const uses = [
    ['original_words', { reference: 'Genesis 1:1' }, ['Berean Standard Bible', 'TAHOT', 'Clear']],
    ['word_study', { word: 'G26' }, ['TAGNT', 'TBESG', "Strong's Hebrew and Greek"]],
    ['people', { name: 'Ruth' }, ['Theographic', 'Berean Standard Bible']],
    ['places', { name: 'Bethlehem' }, ['Bible Geocoding Data', 'Theographic', 'Berean Standard Bible']],
    ['journeys', { name: 'Rome' }, ['config/journeys.json', 'Bible Geocoding Data', 'Berean Standard Bible']],
    ['themes', { theme: 'lamb' }, ['config/themes.json', 'TAHOT', 'TAGNT', 'OpenBible.info Cross References']],
    ['overview', { reference: 'Matthew 3' }, ['Theographic', 'Bible Geocoding Data', "Nave's", 'OpenBible.info Cross References', 'config/themes.json']],
  ];
  for (const [name, args, works] of uses) {
    const end = (await ok(name, args)).split('\nSources:\n')[1];
    for (const w of works) assert.ok(end.includes(w), `${name}: ${w}\n${end}`);
  }
});

test('counts agree with the verses given', async () => {
  const word = await ok('word_study', { word: 'G0025', within: 'Ephesians', limit: 100 });
  const [, inBook] = /Verses by book: .*Ephesians (\d+)/.exec(word);
  assert.equal(word.match(/^Ephesians \d+:\d+ {2}/gm).length, Number(inBook));
  const found = await ok('search', { query: 'Jericho', within: 'Luke', limit: 50 });
  assert.equal(found.match(/^Luke \d+:\d+ {2}/gm).length, Number(/^(\d+) verse/.exec(found)[1]));
});

test('the first search does not wait for an index, and other data makes its own with the same answers', async () => {
  const saved = here('../dist/search-index.json');
  const { build } = JSON.parse(readFileSync(saved, 'utf8'));
  assert.equal(build, JSON.parse(data('meta.json')).buildId);
  // A copy of the server with no index beside it.
  const dir = mkdtempSync(join(tmpdir(), 'atlas-mcp-'));
  copyFileSync(here('../dist/bible-atlas-mcp.mjs'), join(dir, 'server.mjs'));
  const bare = new Client({ name: 'test', version: '1' });
  try {
    await bare.connect(new StdioClientTransport({ command: process.execPath, args: [join(dir, 'server.mjs'), '--data', here('../../web/public/data')] }));
    for (const query of ['yea though I walk', 'stil small voice', 'three score and ten', 'hast thou not known', 'loving kindness']) {
      const r = await bare.callTool({ name: 'search', arguments: { query } });
      assert.equal(r.content[0].text.normalize('NFC'), await ok('search', { query }));
    }
  } finally {
    await bare.close();
    rmSync(dir, { recursive: true });
  }
});

test('sources are all open, and name no closed translation', async () => {
  const text = await ok('sources');
  const licenses = [...text.matchAll(/ {2}License: (.*)/g)].map((m) => m[1]);
  assert.equal(licenses.length, 15);
  for (const l of licenses) assert.match(l, /^(Public domain|CC BY)/);
  assert.doesNotMatch(text, /English Standard|NET Bible/);
});

test('bad arguments are refused before a tool runs', async () => {
  for (const [name, arguments_] of [['verses', {}], ['search', { query: 'love', limit: 5000 }], ['cross_references', { reference: 'John 3:16', min_votes: 0 }]]) {
    const r = await client.callTool({ name, arguments: arguments_ }).catch((e) => ({ isError: true, e }));
    assert.equal(r.isError, true, name);
  }
});
