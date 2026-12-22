// Ways to travel the sky: tours that fly from verse to verse, and threads
// that light one kind of link across the whole Bible.
//
// Tours, in three kinds. Whole Bible: the map's own (config/tours.json) and
// more made the same way (config/stories.json), Scripture only. Lives: one
// person's story in chosen verses (config/stories.json), and walks through one
// book from the events data (Theographic Bible Metadata, CC BY-SA 4.0).
// Journeys: the Places map's own (config/journeys.json). Threads: the New Testament's quotations, from the
// BSB's own footnotes, and the older passages the New Testament itself says
// it fulfils. Pairs that only commentators make are left out here: those are
// people's words, which the map keeps behind its commentary notice.

import { type Atlas, locate } from '../data/atlas';
import { type Nouns, getJson } from './nouns';

export type StoryKind = 'theme' | 'life' | 'journey';
export const STORY_KINDS: Record<StoryKind, string> = { theme: 'Whole Bible', life: 'Lives', journey: 'Journeys' };

export interface Tour {
  id: string;
  kind: StoryKind;
  title: string;
  /** Verse indexes, in order. */
  steps: number[];
  /** What happens at each step of a walk, or the place reached on a journey. */
  names?: string[];
  /** The person followed, by noun index. */
  noun?: number;
}

export type ThreadId = 'quotes' | 'fulfilled';

/** [older verse, New Testament verse, 1 for an echo rather than a quotation] */
export type Pair = [number, number, number];

export interface Stories {
  tours: Tour[];
  threads: Record<ThreadId, Pair[]>;
}

export const THREADS: Record<ThreadId, { title: string; color: string; about: string }> = {
  quotes: {
    title: 'The New Testament quoting the Old',
    color: '#ff8fbf',
    about: 'Each line joins a New Testament verse to the older words it quotes, as the BSB’s footnotes give them.',
  },
  fulfilled: {
    title: 'Written before, then fulfilled',
    color: '#8fe3a1',
    about: 'Each line joins an older passage to the New Testament verse that points back to it in its own words.',
  },
};

/** People whose events read as one story in one book: [name, book, whether to
 *  keep events titled after someone else]. Each walk was read through; people
 *  the data serves less well (Moses has four events in Exodus) have their
 *  verses chosen in config/stories.json instead. */
const WALKS: [string, string, boolean][] = [
  ['Jesus Christ', 'Matt', true],
  ['Jesus Christ', 'John', true],
  ['Paul', 'Acts', false],
  ['Barnabas', 'Acts', false],
];

/** An event is counted as a person's when its verse, or one of the next few,
 *  names them: the data gives only the verse where the telling starts. */
const REACH = 5;

function walks(a: Atlas, nouns: Nouns): Tour[] {
  const events = nouns.list.filter((x) => x.kind === 'event').sort((p, q) => p.verses[0] - q.verses[0]);
  const starts = events.map((e) => e.verses[0]);
  const words = (s: string) => new Set(s.toLowerCase().replace(/['’]s?\b/g, '').match(/[a-z]+/g) ?? []);
  const out: Tour[] = [];
  for (const [name, osis, all] of WALKS) {
    const i = nouns.list.findIndex((x) => x.kind === 'person' && x.label === name);
    if (i < 0) continue;
    const steps: number[] = [];
    const names: string[] = [];
    for (const e of events) {
      const v = e.verses[0];
      const at = locate(a, v);
      const book = a.books[at.book];
      if (book.osis !== osis || e.name.startsWith('Lifetime') || steps[steps.length - 1] === v) continue;
      const next = starts.find((s) => s > v) ?? a.n;
      const end = Math.min(v + REACH, v + book.chapters[at.chapter - 1] - at.verse, next - 1);
      const title = words(e.name);
      let here = false;
      let other = false;
      let titled = false;
      for (let u = v; u <= end; u++)
        for (let k = nouns.nounOff[u]; k < nouns.nounOff[u + 1]; k++) {
          const j = nouns.nounAt[k];
          if (nouns.list[j].kind !== 'person') continue;
          const inTitle = title.has(nouns.list[j].name.split(' ')[0].toLowerCase());
          if (j === i) {
            here = true;
            titled ||= inTitle;
          } else other ||= inTitle;
        }
      if (!here || (other && !titled && !all)) continue;
      steps.push(v);
      names.push(e.name);
    }
    if (steps.length < 4) continue;
    const short = name.replace(/ \(.*\)$/, '');
    const id = `with-${short.toLowerCase().replace(/ /g, '-')}`;
    out.push({ id: out.some((t) => t.id === id) ? `${id}-${osis.toLowerCase()}` : id, kind: 'life', title: `${short}, through ${a.books.find((b) => b.osis === osis)!.name}`, steps, names, noun: i });
  }
  return out;
}

type Told = { id: string; title: string; steps: number[] };
/** Stops as [verse, place, the name the verse uses]. */
type Journey = { id: string; title: string; stops: [number, number, string][] };

/** A journey's stops, those told in one verse as one step. */
function travelled({ id, title, stops }: Journey): Tour {
  const steps: number[] = [];
  const names: string[] = [];
  for (const [v, , place] of stops) {
    if (steps[steps.length - 1] === v) names[names.length - 1] += `, ${place}`;
    else {
      steps.push(v);
      names.push(place);
    }
  }
  return { id: `journey-${id}`, kind: 'journey', title, steps, names };
}

export async function loadStories(a: Atlas, nouns: Nouns): Promise<Stories> {
  // The sky still opens if one of these small files fails to load.
  const [t, s, j, q, p] = await Promise.all([
    getJson<{ tours: Told[] }>(a, 'tours.json').catch(() => ({ tours: [] as Told[] })),
    getJson<{ themes: Told[]; lives: (Told & { person: string })[] }>(a, 'extras/stories.json').catch(() => ({ themes: [], lives: [] })),
    getJson<{ journeys: Journey[] }>(a, 'extras/journeys.json').catch(() => ({ journeys: [] as Journey[] })),
    getJson<{ links: number[][] }>(a, 'extras/quotes.json').catch(() => ({ links: [] as number[][] })),
    getJson<{ pairs: number[][] }>(a, 'extras/prophecies.json').catch(() => ({ pairs: [] as number[][] })),
  ]);
  const lives = s.lives.map(({ id, title, person, steps }): Tour => {
    const noun = nouns.list.findIndex((x) => x.kind === 'person' && x.label === person);
    return { id, kind: 'life', title, steps, noun: noun < 0 ? undefined : noun };
  });
  return {
    tours: [
      ...[...t.tours, ...s.themes].map(({ id, title, steps }): Tour => ({ id, kind: 'theme', title, steps })),
      // In the order the Bible comes to them.
      ...[...lives, ...walks(a, nouns)].sort((x, y) => x.steps[0] - y.steps[0]),
      ...j.journeys.map(travelled),
    ],
    threads: {
      quotes: q.links.map(([nt, , ot, , echo]) => [ot, nt, echo]),
      fulfilled: p.pairs.filter((x) => x[4] === 1).map(([ot, , nt]) => [ot, nt, 0]),
    },
  };
}
