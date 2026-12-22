// Everything the atlas has on a passage, in short, and which tool has the rest.

import { label, rangeLabel } from '../../web/src/data/atlas';
import { verseThemes } from '../../web/src/data/themes';
import { Ask, type Bible, parseRefs, rangeName } from './atlas';
import { differences, paths, people, placeIndex, subjectsAt } from './facts';
import { relatedTo, toldAs } from './pairs';
import { type Dataset, type Sources, credit } from './sources';
import { THEME_LISTS, count, linksOf, names, quote, versesOf } from './tools';

/** Most verses looked over at once: about the longest chapters but Psalm 119. */
export const MAX_OVERVIEW = 90;
/** Most verses whose text is printed. */
const MAX_TEXT = 12;
const MAX_LINKS = 8;
const MAX_NAMES = 12;

/** What the most verses share first, then how many verses each has. */
function tally<T>(vs: number[], of: (v: number) => readonly T[]): [T, number][] {
  const n = new Map<T, number>();
  for (const v of vs) for (const x of of(v)) n.set(x, (n.get(x) ?? 0) + 1);
  return [...n].sort((x, y) => y[1] - x[1]);
}

export async function overview(b: Bible, s: Sources, q: { reference: string }): Promise<string> {
  const { a } = b;
  const ranges = parseRefs(b, q.reference);
  const vs = versesOf(ranges);
  if (vs.length > MAX_OVERVIEW) throw new Ask(`That is ${count(vs.length, 'verse')}. Ask for an overview of ${MAX_OVERVIEW} verses or fewer at a time, such as a chapter.`);
  const [who, where, topic, routes, notes, r] = await Promise.all([people(), placeIndex(a), subjectsAt(a, vs), paths(), differences(a), relatedTo(vs)]);
  const used: Partial<Record<Dataset, string>> = { bsb: 'Bible text' };
  const out = [names(a, ranges), ''];
  out.push(...vs.slice(0, MAX_TEXT).map((v) => quote(b, v)));
  if (vs.length > MAX_TEXT) out.push(`(the first ${MAX_TEXT} of ${vs.length} verses; verses gives them all)`);
  out.push('');

  /** One line: what it is, the first few, how many more, and the tool for the rest. */
  const line = (what: string, items: string[], tool: string, most = MAX_NAMES) => {
    if (items.length) out.push(`${what}: ${items.slice(0, most).join('; ')}${items.length > most ? `; and ${items.length - most} more` : ''}. [${tool}]`);
    return items.length > 0;
  };

  const links = linksOf(a, vs).filter((l) => l.votes >= 1);
  if (line('Strongest links', links.map((l) => `${rangeLabel(a, l.to, l.span)} (${count(l.votes, 'vote')})`), 'cross_references', MAX_LINKS)) used['openbible-xref'] = 'Links and votes';
  const quoted = line('Old Testament quoted in the New', r.quotes.filter((x) => !x.echo).map((x) => `${rangeName(a, x.nt)} quotes ${rangeName(a, x.ot)}`), 'quotations_and_parallels');
  const echoed = line('Echoed', r.quotes.filter((x) => x.echo).map((x) => `${rangeName(a, x.nt)} echoes ${rangeName(a, x.ot)}`), 'quotations_and_parallels');
  line("Fulfilled, in the New Testament's own words", r.fulfilled.map((x) => `${rangeName(a, x.ot)} in ${rangeName(a, x.nt)}`), 'quotations_and_parallels');
  const told = line('Told or given more than once', r.told.map((x) => `${toldAs(x).toLowerCase()}, ${x.passages.map((p) => rangeName(a, p)).join(' and ')}`), 'quotations_and_parallels');
  const differ = line('Old copies or translations differ at', vs.filter((v) => notes.has(v)).map((v) => label(a, v)), 'manuscript_differences');
  if (quoted || echoed || told || differ) used['bsb-usfm'] = 'Quotations, parallel passages and footnotes';
  if (line('People named', tally(vs, (v) => who.at.get(v) ?? []).map(([p]) => p.name), 'people')) used.theographic = 'People';
  if (line('Places named', tally(vs, (v) => (where.byVerse.get(v) ?? []).map((m) => m.place)).map(([p]) => where.names[p]), 'places')) used['openbible-geo'] = 'Places';
  const themes = line('Themes in its words', tally(vs, (v) => verseThemes(a, v, 'study').map((t) => a.themes[t.theme].name)).map(([t, n]) => (vs.length > 1 ? `${t} (${count(n, 'verse')})` : t)), 'themes');
  if (themes) {
    used.tahot = 'Hebrew and Aramaic words';
    used.tagnt = 'Greek words';
  }
  if (line("Subjects in Nave's Topical Bible", topic.map((t) => t.name), 'topics')) used.naves = 'Subjects';
  const own = new Set(vs);
  line('On a journey or tour', routes.filter((p) => p.steps.some(([v]) => own.has(v))).map((p) => p.title), 'journeys');
  out.push('For the Hebrew, Aramaic or Greek word by word: [original_words], then [word_study] for one word.', '');
  return [...out, credit(s, used, themes ? THEME_LISTS : undefined)].join('\n');
}
