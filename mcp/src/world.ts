// The people and places of the Bible, and the journeys between them.

import { type Reading, coords, inHundred, info, readingLine, sureLine, tieWords } from 'atlas:places';
import { label } from '../../web/src/data/atlas';
import { Ask, type Bible, parseRefs } from './atlas';
import { type Path, type People, type Person, type Places, paths, people, places } from './facts';
import { named, sameName } from './names';
import { type Dataset, type Sources, credit } from './sources';
import { ONLY_NAMED, count, keepWithin, names, quote, versesOf } from './tools';

/** Most people or places told in full at once. */
const MAX_FULL = 5;
/** Most named in a list. */
const MAX_LIST = 40;

const LISTED = 'A verse is listed only where the BSB uses the name itself, so verses that say only "he" or "the king" are not, and the data misses some that do use it: search finds every one.';

const PEOPLE_NOTE = `${LISTED} Where a land or tribe has a person's name (Moab, Judah), its verses can be listed under the person. The families are as Theographic Bible Metadata gives them; not every tie is stated in so many words in the Bible. The places are those the data ties to someone, not every place they went.`;

/** The verses to show under a name, after how many there are. */
function shownVerses(b: Bible, vs: number[], limit: number, where: string): string[] {
  if (!limit) return [];
  if (!vs.length) return [`No verse${where} uses the name.`];
  const shown = vs.slice(0, limit);
  return [`Verses${where}${shown.length < vs.length ? ` (the first ${shown.length} of ${vs.length.toLocaleString('en-US')}, in Bible order)` : ''}:`, ...shown.map((v) => quote(b, v))];
}

// ---------------------------------------------------------------- people

const FAMILY = ['Father', 'Mother', 'Married to', 'Children', 'Brothers and sisters'];

const JESUS = 'Jesus Christ';

/** What the Bible itself says where a family tie in the data needs it. */
const FAMILY_NOTES: Record<string, string> = {
  [JESUS]: 'On Joseph as father: Luke 3:23 says Jesus "was regarded as the son of Joseph", and Matthew 1:20 of Mary, "the One conceived in her is from the Holy Spirit".',
  "Joseph (Mary's Husband)": 'On Jesus as a child: Luke 3:23 says Jesus "was regarded as the son of Joseph", and Matthew 1:20 of Mary, "the One conceived in her is from the Holy Spirit".',
  'Mary (Mother of Jesus)': 'On Heli as father: Luke 3:23 names Heli after Joseph and does not name Mary. That he was her father is one reading of the verse.',
};

const PEOPLE_CREDIT: Partial<Record<Dataset, string>> = { theographic: 'People and families', bsb: 'Bible text' };

/** One person in a line, told apart from others of the name. */
function who(b: Bible, all: People, p: Person): string {
  const [father, mother] = p.family;
  // Jesus was "regarded as the son of Joseph" (Luke 3:23), so Mary is named.
  const parent = [...(p.name === JESUS ? [] : (father ?? [])), ...(mother ?? [])].map((i) => all.all[i].name)[0];
  return `${p.name}${parent && !p.name.includes('(') ? `, child of ${parent}` : ''}: ${count(p.verses.length, 'verse')}, first in ${label(b.a, p.verses[0])}`;
}

function aPerson(b: Bible, all: People, where: Places, p: Person, limit: number, inside: ReturnType<typeof keepWithin>): string[] {
  const out = [`${p.name}: named in ${count(p.verses.length, 'verse')}, from ${label(b.a, p.verses[0])} to ${label(b.a, p.verses[p.verses.length - 1])}`];
  p.family.forEach((l, k) => {
    if (l.length) out.push(`${FAMILY[k]}: ${l.map((i) => all.all[i].name).join(', ')}`);
  });
  if (FAMILY_NOTES[p.name]) out.push(FAMILY_NOTES[p.name]);
  const ties = tiesOf(all, where, p);
  if (ties.length) out.push(`Places: ${ties.map(([place, bits, v]) => `${where.names[place]} (${tieWords(bits).replace(/ here$/, '')} there${v < 0 ? '' : `, ${label(b.a, v)}`})`).join('; ')}`);
  return [...out, ...shownVerses(b, p.verses.filter(inside.ok), limit, inside.name)];
}

/** [place, tie, verse]: the places a person is tied to. The places file names
 *  people without saying which of a name, so a tie counts only where its own
 *  verse names exactly one person of that name, or the Bible has only one. */
function tiesOf(all: People, where: Places, p: Person): [number, number, number][] {
  const out: [number, number, number][] = [];
  where.tiesAt.forEach((ties, place) => {
    for (const [who, bits, v] of ties || []) {
      if (!sameName(p.name, where.tiedNames[who])) continue;
      const here = (all.at.get(v) ?? []).filter((x) => sameName(x.name, p.name));
      const fits = here.length ? here : all.all.filter((x) => sameName(x.name, p.name));
      if (fits.length === 1 && fits[0] === p) out.push([place, bits, v]);
    }
  });
  return out;
}

export async function peopleTool(b: Bible, s: Sources, q: { name?: string; reference?: string; within?: string; limit: number }): Promise<string> {
  const [all, where] = await Promise.all([people(), places(b.a)]);
  if (!q.name && !q.reference) throw new Ask('Give a name ("Ruth"), a reference ("Ruth 1"), or both to pick one of several people with the same name.');
  const inside = keepWithin(b, q.within);
  if (q.within && !q.name) throw new Ask(ONLY_NAMED('person'));
  const ranges = q.reference ? parseRefs(b, q.reference) : [];
  const vs = versesOf(ranges);
  const used = { ...PEOPLE_CREDIT };
  const end = (out: string[]) => {
    if (out.some((l) => l.startsWith('Places: '))) used['openbible-geo'] = 'Place names';
    if (!q.limit) delete used.bsb;
    return [...out, '', PEOPLE_NOTE, '', credit(s, used)].join('\n');
  };
  const here = q.reference ? [...new Set(vs.flatMap((v) => all.at.get(v) ?? []))] : all.all;
  if (!q.name) {
    if (!here.length) return end([`${names(b.a, ranges)} names nobody in the list. God, the Holy Spirit and Satan are not in it.`]);
    if (here.length > MAX_FULL) {
      const by = here.sort((x, y) => y.verses.length - x.verses.length);
      const shown = by.slice(0, MAX_LIST);
      return end([`${names(b.a, ranges)} names ${count(here.length, 'person', 'people')}${shown.length < by.length ? ` (the ${shown.length} most named in the Bible are shown)` : ''}. Ask for one by name, with this reference, for their family and verses.`, '', ...shown.map((p) => `- ${who(b, all, p)}`)]);
    }
    return end([`${names(b.a, ranges)} names ${count(here.length, 'person', 'people')}.`, ...here.flatMap((p) => ['', ...aPerson(b, all, where, p, Math.min(q.limit, 3), inside)])]);
  }
  const found = named(here, (p) => [p.name], q.name).sort((x, y) => y.verses.length - x.verses.length);
  if (!found.length) throw new Ask(nobody(b, all, q.name, q.reference ? { name: names(b.a, ranges), verses: vs } : null));
  const also = calledSo(b, all, q.name, q.reference ? vs : null, found);
  const more = also ? ['', `The BSB also uses "${q.name}" in ${count(also.verses, 'verse')} that ${also.verses === 1 ? 'names' : 'name'} none of these. ${also.person.name} is named in ${also.both} of them, and may be the one meant.`] : [];
  if (sameName(q.name, 'Saul')) more.push('', SAUL);
  if (found.length === 1) return end([...aPerson(b, all, where, found[0], q.limit, inside), ...more]);
  const shown = found.slice(0, MAX_LIST);
  return end([
    `${count(found.length, 'person', 'people')} could be meant by "${q.name}"${shown.length < found.length ? ` (the first ${shown.length} are shown)` : ''}. To see one, ask again with the name and a reference that names them.`,
    '',
    ...shown.map((p) => `- ${who(b, all, p)}`),
    '',
    'The one named most:',
    ...aPerson(b, all, where, found[0], q.limit, inside),
    ...more,
  ]);
}

/** Someone the list has under another name ("Abram", for Abraham): the person
 *  named in most of the verses that use the name and none of those found. */
function calledSo(b: Bible, all: People, name: string, within: number[] | null, found: Person[]): { person: Person; verses: number; both: number } | null {
  const word = new RegExp(`(?<![\\p{L}])${name.trim().replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(?![\\p{L}])`, 'u');
  const known = new Set(found);
  const has = (within ?? b.bsb.map((_, v) => v)).filter((v) => word.test(b.bsb[v]) && !(all.at.get(v) ?? []).some((p) => known.has(p)));
  const n = new Map<Person, number>();
  for (const v of has) for (const p of all.at.get(v) ?? []) n.set(p, (n.get(p) ?? 0) + 1);
  const [best, next] = [...n].sort((x, y) => y[1] - x[1]);
  // Someone who only happens to be there is not named so steadily, or not alone.
  if (!best || best[1] < has.length * 0.75 || best[1] === next?.[1]) return null;
  return { person: best[0], verses: has.length, both: best[1] };
}

/** Paul's other name, which the list gives only to the king. */
const SAUL = 'From Acts 7:58 to Acts 13:9, and where he tells of it later, Saul is Paul: Acts 13:9 says "Saul, who was also called Paul". Ask for "Paul".';

function nobody(b: Bible, all: People, name: string, where: { name: string; verses: number[] } | null): string {
  const say = `Nobody is listed as "${name}"${where ? ` in ${where.name}` : ''}.`;
  if (sameName(name, 'Saul')) return `${say} ${SAUL}`;
  if (/^(god|lord|the lord|yahweh|jehovah|(the )?holy spirit|satan|(the )?devil)$/i.test(name.trim())) return `${say} God, the Holy Spirit and Satan are not in the list of people. Use search or word_study for their names.`;
  const also = calledSo(b, all, name, where?.verses ?? null, []);
  if (also) return `${say} The BSB uses that name in ${count(also.verses, 'verse')}${where ? ' there' : ''}, and ${also.person.name} is named in ${also.both} of them, so may be the one meant. Ask for "${also.person.name}"${where ? ' with the same reference' : ''}.`;
  if (where) {
    const there = [...new Set(where.verses.filter((v) => ` ${b.bsb[v].replace(/[^\p{L}]+/gu, ' ')} `.includes(` ${name.trim()} `)).flatMap((v) => all.at.get(v) ?? []))];
    if (there.length) return `${say} The verses there that use the name are listed under ${there.slice(0, MAX_LIST).map((p) => p.name).join(', ')}: one of them may have both names.`;
  }
  return `${say} Try the spelling of the BSB, ${where ? 'ask with only the reference to see everyone it names, ' : ''}or use search to find the word.`;
}

// ---------------------------------------------------------------- places

/** "1491 BC", "AD 30". */
const year = (y: number) => (y <= 0 ? `${1 - y} BC` : `AD ${y}`);

const YEARS = 'The years follow one traditional reckoning from the Bible\'s own numbers, close to Archbishop Ussher\'s (Creation in 4004 BC, the Exodus in 1491 BC). Many scholars date the earlier events differently, some by centuries.';

const PLACES_NOTE = `${LISTED} A name that also means a people or a kingdom (Judah, Israel) is listed only where the data takes it as a place.`;

/** The site speaks of its map; there is none here. */
const noMap = (t: string) => t.replace('is not on this map', 'has no position here').replace('not on this map', 'no position given').replace('so the map marks it only roughly', 'so its position is only rough').replace('a source whose license this app does not use', 'a source whose license Bible Atlas does not use');

/** Everything about how sure a place's site is. */
export function siteLines(w: Places, i: number): string[] {
  const p = info(w.file, i);
  if (!p) return [];
  const reading: 0 | Reading = p.row[5];
  const out = [noMap(sureLine(w.file, i))];
  if (reading) out.push(`Another reading of the word. ${readingLine(reading)}`);
  if (p.area && p.best) out.push(`It was a wide area, so a position here is only one point that stands for it.`);
  const sites = p.row[4].length;
  if (sites) out.push(`Proposed sites${sites > 5 ? ` (the first 5 of ${sites})` : ''}, with how sure OpenBible.info's data is of each: ${p.row[4].slice(0, 5).map((x) => `${x[3]} at ${coords(x)} (${inHundred(x[2])})`).join('; ')}`);
  return out;
}

function aPlace(b: Bible, w: Places, i: number, limit: number, inside: ReturnType<typeof keepWithin>, routes: Path[]): string[] {
  const p = info(w.file, i);
  const vs = w.versesOf[i];
  const aka = w.aka.get(i) ?? [];
  const out = [`${w.names[i]}${p ? `, ${p.line}${p.label ? ` (${noMap(p.label)})` : ''}` : ''}: named in ${count(vs.length, 'verse')}`];
  if (aka.length) out.push(`Also called: ${aka.join(', ')}`);
  out.push(...siteLines(w, i));
  const events = (w.eventsAt[i] || []).map((e) => w.events[e]);
  if (events.length) out.push(`Events here: ${events.slice(0, 20).map(([t, y, v]) => `${t} (${year(y)}, ${label(b.a, v)})`).join('; ')}${events.length > 20 ? `; and ${events.length - 20} more` : ''}. ${YEARS}`);
  const ties = w.tiesAt[i] || [];
  if (ties.length) out.push(`People here: ${ties.slice(0, 20).map(([who, bits, v]) => `${w.tiedNames[who]} (${tieWords(bits)}${v >= 0 ? `, ${label(b.a, v)}` : ''})`).join('; ')}${ties.length > 20 ? `; and ${ties.length - 20} more` : ''}`);
  const on = routes.filter((r) => r.steps.some((x) => x[2] === i));
  if (on.length) out.push(`On the journeys: ${on.map((r) => r.title).join('; ')}`);
  return [...out, ...shownVerses(b, vs.filter(inside.ok), limit, inside.name)];
}

export async function placesTool(b: Bible, s: Sources, q: { name?: string; reference?: string; within?: string; limit: number }): Promise<string> {
  const [w, routes] = await Promise.all([places(b.a), paths()]);
  if (!q.name && !q.reference) throw new Ask('Give a name ("Bethlehem"), a reference ("Acts 13"), or both to pick one of several places with the same name.');
  if (q.within && !q.name) throw new Ask(ONLY_NAMED('place'));
  const inside = keepWithin(b, q.within);
  const ranges = q.reference ? parseRefs(b, q.reference) : [];
  const end = (out: string[]) => {
    const used: Partial<Record<Dataset, string>> = { 'openbible-geo': 'Places, sites and how sure each is' };
    if (out.some((l) => /^(Events|People) here: /.test(l))) used.theographic = 'Events, people and years';
    if (q.limit) used.bsb = 'Bible text';
    return [...out, '', PLACES_NOTE, '', credit(s, used)].join('\n');
  };
  const line = (i: number) => {
    const p = info(w.file, i);
    return `- ${w.names[i]}${p ? `, ${p.line}${p.label ? ` (${noMap(p.label)})` : ''}` : ''}${p?.best && p.best[3] !== w.names[i] ? `, site ${p.best[3]}` : ''}: ${count(w.versesOf[i].length, 'verse')}, first in ${label(b.a, w.versesOf[i][0])}`;
  };
  const here = q.reference ? [...new Set(versesOf(ranges).flatMap((v) => (w.byVerse.get(v) ?? []).map((m) => m.place)))] : w.names.map((_, i) => i).filter((i) => w.versesOf[i].length);
  const most = (l: number[]) => [...l].sort((x, y) => w.versesOf[y].length - w.versesOf[x].length);
  if (!q.name) {
    if (!here.length) return end([`${names(b.a, ranges)} names no place in the list.`]);
    if (here.length > MAX_FULL) return end([`${names(b.a, ranges)} names ${count(here.length, 'place')}${here.length > MAX_LIST ? ` (the first ${MAX_LIST} are shown, in the order they are named)` : ', in the order they are named'}. Ask for one by name for its site, events and verses.`, '', ...here.slice(0, MAX_LIST).map(line)]);
    return end([`${names(b.a, ranges)} names ${count(here.length, 'place')}.`, ...here.flatMap((i) => ['', ...aPlace(b, w, i, Math.min(q.limit, 3), inside, routes)])]);
  }
  const namesOf = (i: number) => [w.names[i], ...(w.aka.get(i) ?? [])];
  const close = most(named(here, namesOf, q.name, 1));
  const found = [...new Set([...close, ...most(named(here, namesOf, q.name))])];
  if (!found.length) throw new Ask(`No place is listed as "${q.name}"${q.reference ? ` in ${names(b.a, ranges)}` : ''}. Try the spelling of the BSB, or use search to find the word.`);
  const [first, ...rest] = found;
  return end([...aPlace(b, w, first, q.limit, inside, routes), ...(rest.length ? ['', `${count(rest.length, 'other place')} the name could mean. To see one, ask again with the name and a reference that names it:`, ...rest.slice(0, MAX_LIST).map(line)] : [])]);
}

// ---------------------------------------------------------------- journeys and tours

const PATHS = 'Which verses, and their order: Bible Atlas (config/journeys.json and config/tours.json)';

export async function journeysTool(b: Bible, s: Sources, q: { name?: string }): Promise<string> {
  const all = await paths();
  const end = (out: string[], used: Partial<Record<Dataset, string>>) => [...out, '', credit(s, used, PATHS)].join('\n');
  if (!q.name) {
    const list = (kind: Path['kind']) => all.filter((p) => p.kind === kind).map((p) => `- ${p.title} (${count(p.steps.length, kind === 'journey' ? 'stop' : 'verse')})`);
    return end(['Journeys, stop by stop:', ...list('journey'), '', 'Guided tours, verse by verse:', ...list('tour'), '', 'Ask for one by its title, or a word of it.'], { bsb: 'The verses' });
  }
  const found = named(all, (p) => [p.title.replace(/[’']s\b/g, ''), p.title, p.id], q.name);
  if (!found.length) throw new Ask(`No journey or tour matches "${q.name}". There are: ${all.map((p) => p.title).join('; ')}.`);
  if (found.length > 1) throw new Ask(`Several match "${q.name}": ${found.map((p) => p.title).join('; ')}. Ask for one of them.`);
  const [p] = found;
  const w = p.kind === 'journey' ? await places(b.a) : null;
  const out = [`${p.title}: ${count(p.steps.length, p.kind === 'journey' ? 'stop' : 'verse')}${p.kind === 'journey' ? ', in the order the Bible tells them. Only places the verses name are stops' : ''}.`, ''];
  p.steps.forEach(([v, name, place], i) => {
    const at = w && place !== undefined ? info(w.file, place) : null;
    if (name) out.push(`${i + 1}. ${name}${at?.best ? `, ${coords(at.best)}${at.area ? ' (a point standing for a wide area)' : ''}` : ''}${at?.label ? ` (${noMap(at.label)})` : ''}`);
    out.push(`${name ? '   ' : `${i + 1}. `}${p.steps[i - 1]?.[0] === v ? `${label(b.a, v)}, the same verse` : quote(b, v)}`);
  });
  return end(out, { bsb: 'Bible text', ...(w ? { 'openbible-geo': 'Where each place is' } : {}) });
}
