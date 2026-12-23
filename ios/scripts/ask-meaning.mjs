// What the site's build teaches Ask the Bible's matcher (web/scripts/ask-meaning.mjs):
// meaning.json, and model.bin beside it. `npm run build` in web/ writes both to
// public/data/ask, and copy-data.sh takes them from there. Where that has not been
// run, this makes the same two files, byte for byte, in a folder of the app's own
// build, with the site's own code and no packages:
//   node ios/scripts/ask-meaning.mjs <folder to write in>
// It takes about a minute the first time, and nothing after that until the questions change.

import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, realpathSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { registerHooks } from 'node:module';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const web = realpathSync(join(dirname(fileURLToPath(import.meta.url)), '../../web'));
const out = resolve(process.argv[2]);
const ask = join(web, 'public/data/ask');

// The site reads its own two files through Vite; Node reads them as they are.
registerHooks({
  resolve: (name, context, next) => (name === 'vite' ? { url: 'data:text/javascript,export const createServer = () => {}', shortCircuit: true } : next(name, context)),
});
const at = (f) => import(pathToFileURL(join(web, f)).href);
const site = await at('scripts/ask-meaning.mjs');
const words = await at('src/ui/ask/words.ts');
const pieces = await at('src/ui/ask/pieces.ts');

const read = (f) => readFileSync(f, 'utf8');
const inputs = [...['index.json', 'also.json', 'signals.json'].map((f) => join(ask, f)), join(web, '../config/ask-examples.json'), join(web, 'src/ui/ask/words.ts'), join(web, 'src/ui/ask/pieces.ts'), join(web, 'scripts/ask-meaning.mjs')];
const files = site.modelFiles();
const hash = createHash('sha256');
for (const f of inputs) hash.update(read(f));
const key = hash.update(files ? files.sha : 'no model').digest('hex').slice(0, 16);

const done = join(out, 'key');
if (existsSync(done) && read(done) === key) process.exit(0);
mkdirSync(out, { recursive: true });
rmSync(done, { force: true });

const [index, also, signals] = inputs.slice(0, 3).map((f) => JSON.parse(read(f)));
const examples = JSON.parse(read(inputs[3])).examples;
const classes = index.questions.length;
const data = site.rows(index, also, signals, examples).map(([c, kind, s]) => [c, kind, words.terms(s)]);
const w = site.prune(site.train(data, classes), classes);
const own = data.filter(([, kind, ts]) => kind === 'example' && ts.size);
const right = own.filter(([c, , ts]) => site.best(w, classes, ts) === c).length;
if (own.length && right / own.length < 0.7) throw new Error(`only ${right} of ${own.length} examples find their own question`);
const ids = site.idsHash(index.questions.map((q) => q.id));
const write = (name, bytes) => {
  writeFileSync(join(out, `${name}.new`), bytes);
  renameSync(join(out, `${name}.new`), join(out, name));
};
write('meaning.json', JSON.stringify({ format: 2, key, ids, scale: site.SCALE, w, texts: site.texts(data, classes) }));
if (files) {
  const built = site.modelBin(site.readModel(files), pieces, index, also, examples, { key, ids });
  const check = site.selfCheck(pieces, built, { key, ids });
  if (check.right / check.sample < 0.35) throw new Error('the model finds too few texts of the same question');
  write('model.bin', built.bytes);
} else {
  rmSync(join(out, 'model.bin'), { force: true });
  console.log('warning: the word-meaning model is not fetched (make fetch), so Ask the Bible matches by words alone.');
}
// Last, so that a run cut off halfway starts over.
writeFileSync(done, key);
console.log(`Ask the Bible: ${right} of ${own.length} examples find their own question.`);
