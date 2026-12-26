// Writes BibleAtlasTests/search-fixtures.json: what the site's own search code
// answers for a list of queries, which the Swift search must equal exactly.
// Run after changing web/src/data/search.ts, fold.ts or refs.rs, or after `make data`
// (Node 22.15 or later, and cargo for the references):
//   node ios/scripts/search-fixtures.mjs [path to the repository, if not this one]

import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { registerHooks } from 'node:module';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(process.argv[2] ?? join(here, '../..'));
const data = join(repo, 'web/public/data');

// The site's files import each other without ".ts"; Node wants it.
registerHooks({
  resolve(name, context, next) {
    if (name.startsWith('.') && context.parentURL?.startsWith('file:')) {
      const at = new URL(`${name}.ts`, context.parentURL);
      if (existsSync(at)) return { url: at.href, shortCircuit: true };
    }
    return next(name, context);
  },
});
const S = await import(pathToFileURL(join(repo, 'web/src/data/search.ts')).href);

const json = (f) => JSON.parse(readFileSync(join(data, f), 'utf8'));
const lines = (f) => {
  const ls = readFileSync(join(data, f), 'utf8').split('\n');
  if (ls.at(-1) === '') ls.pop();
  return ls;
};

/** The parts of the site's Atlas that search reads (see readContainer in atlas.ts). */
function atlas() {
  const file = readFileSync(join(data, 'atlas.bin'));
  const buf = file.buffer.slice(file.byteOffset, file.byteOffset + file.byteLength);
  const dv = new DataView(buf);
  const types = [Uint8Array, Uint16Array, Uint32Array, Int16Array, Float32Array, Int32Array];
  const s = {};
  for (let i = 0; i < dv.getUint32(8, true); i++) {
    const at = 16 + i * 32;
    const name = String.fromCharCode(...new Uint8Array(buf, at, 16)).replace(/\0.*$/s, '');
    s[name] = new types[dv.getUint32(at + 16, true)](buf, dv.getUint32(at + 24, true), dv.getUint32(at + 20, true));
  }
  return { rank: s.v_rank, verseBook: s.v_book, eOff: s.e_off, eVerse: s.e_verse, englishWords: json('words.json') };
}

const QUERIES = [
  // Phrases as people remember them
  'the lord is my shepherd', 'for god so loved the world', 'in the beginning', 'in the beginning was the word', 'jesus wept',
  'be still and know that i am god', 'love your enemies', 'blessed are the poor in spirit', 'the truth will set you free',
  'faith without works is dead', 'all things work together for good', 'i can do all things through christ', 'walk by faith not by sight',
  'love is patient love is kind', 'the wages of sin is death', 'eye for an eye', 'walk in the light', 'do not be anxious about anything',
  'cast all your cares on him', 'they will soar on wings like eagles', 'a soft answer turns away wrath', 'pride goes before a fall',
  'let there be light', 'my grace is sufficient', 'the joy of the lord is my strength', 'plans to prosper you and not to harm you',
  'though i walk through the valley of the shadow of death', 'where two or three are gathered', 'seek and you shall find',
  'god is love', 'fruit of the spirit', 'armor of god', 'trust in the lord with all your heart', 'fishers of men', 'the last shall be first',
  'greater love has no one than this', 'come to me all who are weary and burdened', 'greater is he that is in you', 'iron sharpens iron',
  'a time to be born and a time to die', 'be strong and courageous', 'who is my neighbor', 'your word is a lamp to my feet',
  // King James and American Standard wording
  'the lord is my shepherd i shall not want', 'yea though i walk through the valley', 'thou shalt not kill', 'verily verily i say unto you',
  'in my fathers house are many mansions', 'charity suffereth long', 'suffer the little children', 'vanity of vanities', 'judge not that ye be not judged',
  'my cup runneth over', 'thy kingdom come thy will be done', 'he maketh me to lie down in green pastures', 'the quick and the dead', 'honour thy father',
  'how art thou fallen from heaven o lucifer', 'i am the resurrection and the life', 'gird up thy loins', 'jehovah is my shepherd', 'whosoever believeth',
  'evil communications corrupt good manners', 'lovingkindness', 'spake unto moses', 'elias', 'esaias the prophet', 'holy ghost', 'study to shew thyself approved',
  // Typos
  'shepard', 'the lord is my shepard', 'rightousness', 'jeruslaem', 'nebuchadnezer', 'forgivness', 'beleive in the lord jesus', 'philistene',
  'resurection', 'wisdon', 'pharoah', 'mathew', 'corinthans', 'comandments', 'tabernacel', 'lazurus come forth', 'zzyzx shepherd', 'galilea',
  // Numbers
  '7000', '7,000', 'seven thousand', '7 thousand', '144,000', 'hundred and forty four thousand', '666', 'six hundred threescore and six',
  'threescore and ten', 'seventy times seven', 'forty days and forty nights', '40 days', '12 disciples', 'twelve tribes', 'five loaves and two fish',
  'third day', '3rd day', 'on the 7th day', 'first born', 'one', 'seven thous', 'thirty pieces of silver', '1 2 3', 'five and twenty', '153 fish',
  'a thousand years', 'six hundredth year', 'twenty twenty', 'hundred', 'thousand thousands', '3', 'three and a half', 'seven 5 000', '99999999999999999999',
  // The last word still being typed, and finished
  'sheph', 'shep', 'the lord is my sh', 'righ', 'bles', 'lov', 'love', 'love ', 'jesu', 'a', 'th', 'forgi', 'be st', 'fa', 'crucif', 'he is ris', 'kingd of hea',
  // Joined and split words, short forms, apostrophes
  'peace makers', 'blessed are the peace makers', 'breast plate of righteousness', 'pass over', 'for ever and ever', 'every one', 'corner stone', 'first-born',
  "don't be afraid", "it's finished", "god's love", 'god’s love', "the lord's prayer", "i'm the way", "let's go", "it's", "won't", 'dont worry', "o'clock",
  "can't", "they're blind", "children's children", 'scape goat', 'sun rise', "i'll be with you", "''", 'fellow workers', 'beth lehem',
  // Remembered across two verses
  'create in me a clean heart cast me not away from your presence', 'consider the lilies solomon in all his glory not arrayed grass of the field',
  'therefore go and make disciples teaching them to obey i am with you always', 'our father in heaven hallowed be your name your kingdom come',
  'by grace you have been saved not by works so that no one can boast', 'trust in the lord do not lean acknowledge him he will make your paths straight',
  'the lord bless you and keep you make his face shine upon you', 'neither death nor life nor height nor depth can separate us from the love of god',
  // Other wording, repeated words, mixed marks, and words that are nowhere
  'look at the birds', 'do not worry', 'worry', 'god sees the heart', 'eternal life', 'holy holy holy', 'the the the', 'AND JESUS SAID', 'jesus, wept!',
  'grace & peace', '(selah)', 'café', 'naïve æneas', '  spaced   out  ', 'xylophone', 'qwertyuiop asdfgh', 'zzz', '!!!', 'bitcoin', 'moses telephone', 'dinosaur', '😀 joy',
  'judgement', 'saviour', 'colour purple', 'the', 'and', 'of', 'king david', 'mary magdalene', 'mustard seed', 'lukewarm', 'dry bones', 'burning bush',
];

const REFS = [
  'jn 3 16', '1 cor 13', 'ps 23', 'rom 8:28-30', 'John 3:16', 'jn3:16', 'Gen.1.1', '1 Cor 13:4-7', '1cor 13', 'Psalm 23', 'psalms 119:105', 'II Kings 2:11',
  'i samuel 3:4', 'Song of Songs 2:1', 'sos 2', 'Revelation 21:1-22:5', 'Gen 1-3', 'Jude', 'jude 5', 'jude 5-7', 'jude 1:5', 'philemon 6', 'obadiah', 'revel 1',
  'Revelations 21:4', 'Mathew 5:3', 'Phillipians 4:13', 'Isiah 53:5', 'Duet 6:4', 'Jonh 3:16', '1 Jonh 4:8', 'John 3 v 16', 'John 3v16', 'John 3vs16',
  'John ch 3 verse 16', 'John chapter 3', 'John 3:16, 18', 'Romans 8:28; 12:2', '1 Ch 3:4', 'Rev. 3 vv. 20', 'first corinthians 13', '2nd timothy 1:7',
  'third john 4', '3 jn 1:4', 'john', 'mark', 'job', 'acts 2', 'mt 5-7', 'mt 5:3–12', 'mt 5:3—12', 'jn 3:16-4:2', 'jn 3:18-16', 'jn 3:16-99', 'jn 99', 'jn 3:99', 'jn 0',
  'jn 3:0', 'ps 151', 'ps 150', 'truth', 'love', 'Mathew', 'Corinthians 13', 'love 3', 'Hezekiah 3:1', 'John x:y', '', 'phi 1', 'phil 4', '3:16', '16', 'jn 3 16 17',
  'jn 3:', 'jn 3:16-', 'jn 70000', 'JOHN 3:16', ' john  3 : 16 ', 'the', 'is', 'am', 'isa', 'song', 'ephes 2', 'exodus20', 'gen 1:1-2:3', '1 kings', '1kgs 8', 'eccl. 3', 'hab 2.4', '4 john 1',
];

const a = atlas();
const bsb = lines('bsb.txt');
const extra = S.buildExtra(['KJV', 'ASV'], [lines('search/kjv.txt'), lines('search/asv.txt')], bsb);

function answer(q, x) {
  const r = S.searchEnglish(a, q, 30, bsb, x);
  return {
    verses: r.verses,
    spans: r.spans,
    via: r.via,
    total: r.total,
    guesses: r.guesses.map(([w, as]) => [w, ...as]),
    unknown: r.unknown,
    words: [...r.words].sort(),
    // The best verse with its matched words in brackets.
    marked: r.verses.length ? S.markWords(bsb[r.verses[0]], r.words).map((p) => (p.mark ? `[${p.text}]` : p.text)).join('') : '',
  };
}

/** References go through the site's own Rust, in a small program built aside. */
function references() {
  const dir = mkdtempSync(join(tmpdir(), 'atlas-refs-'));
  try {
    mkdirSync(join(dir, 'src'));
    writeFileSync(join(dir, 'Cargo.toml'), `[package]\nname = "refs"\nversion = "0.0.0"\nedition = "2021"\n[dependencies]\natlas-core = { path = ${JSON.stringify(join(repo, 'crates/atlas-core'))} }\n[workspace]\n`);
    writeFileSync(
      join(dir, 'src/main.rs'),
      `use atlas_core::{refs, Versification};
use std::io::BufRead;
fn main() {
    let mut lines = std::io::stdin().lock().lines().map(|l| l.unwrap());
    let counts: Vec<Vec<u16>> = lines.next().unwrap().split(';').map(|b| b.split(',').map(|n| n.parse().unwrap()).collect()).collect();
    let vz = Versification::from_counts(&counts);
    for l in lines {
        match refs::parse(&l).and_then(|q| refs::resolve(q, &vz)) {
            Some((a, b)) => println!("{a} {b}"),
            None => println!("-"),
        }
    }
}
`,
    );
    const counts = json('meta.json').books.map((b) => b.chapters.join(',')).join(';');
    const out = execFileSync('cargo', ['run', '--quiet', '--offline'], { cwd: dir, input: `${[counts, ...REFS].join('\n')}\n`, encoding: 'utf8' }).trimEnd().split('\n');
    return REFS.map((q, i) => ({ q, range: out[i] === '-' ? null : out[i].split(' ').map(Number) }));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

const rows = QUERIES.map((q) => JSON.stringify({ q, plain: answer(q, null), extra: answer(q, extra) }));
const refs = references().map((r) => JSON.stringify(r));
writeFileSync(join(here, '../BibleAtlasTests/search-fixtures.json'), `{"queries":[\n${rows.join(',\n')}\n],"references":[\n${refs.join(',\n')}\n]}\n`);
console.log(`${QUERIES.length} queries, each with and without the KJV and ASV; ${REFS.length} references`);
