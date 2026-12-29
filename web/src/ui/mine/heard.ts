// Which words of a passage were in what the browser heard, as the iPhone app
// does it (ios/BibleAtlas/Aloud/HeardWords.swift; keep the two alike). A
// browser mishears names, drops small words and writes numbers its own way, so
// a word counts when it sounds near enough. This is there to follow along and
// never to grade: when unsure, the reader had it.

export interface Found {
  words: Set<number>;
  /** How far the reader is: the word they last came to, or -1. */
  reached: number;
  /** The last words said follow one another in the text, so the reader is saying it, if only again. */
  onIt: boolean;
  /** It was said to its last word, and is not being said once more from an earlier place. */
  over: boolean;
}

interface Unit {
  word: number;
  sound: string;
  bones: string;
  name: boolean;
  groups: ReadonlySet<number>;
}

const NONE: ReadonlySet<number> = new Set();
/** What it costs to go back, where a word that fits brings 2. */
const BACK = 3.6;
const PAUSES = new Set(['um', 'umm', 'uhm', 'uh', 'er', 'erm', 'hm', 'hmm', 'mm']);
/** Said while looking for the next word. */
const WAITS = new Set('wait sorry oh ah no yes yeah what whats okay ok well like let lets think hold hang again right so now how help next'.split(' '));
/** Capitals in the middle of a sentence that are no names, and are heard well. */
const PLAIN = new Set('i god lord he him his my me you your son father spirit who whom'.split(' '));
const ORDINALS = 'first second third fourth fifth sixth seventh eighth ninth tenth eleventh twelfth'.split(' ');

/** Short words that cannot be told apart by ear. */
const SAME = (
  'to too two|for four|in and an|a the uh|o oh|their there theyre|his is|him them|by buy bye|no know|son sun|one won|or are our|i eye|you ye your|be bee|whose whos|its it|on own|of off|at that|' +
  'here hear|see sea|right write|peace piece|knew new|whole hole|led lead|ate eight|heir air|hour our|bear bare|holy wholly|plow plough|plows ploughs|plowed ploughed|gray grey|' +
  'heel heal|meet meat|pray prey|reign rain|sow sew so|blew blue|threw through|pour poor|weak week|way weigh|sent scent|read red|road rode|seen scene|steal steel|wait weight|would wood|dew due do|night knight|throne thrown|prophet profit|isle aisle|made maid|days daze|feet feat|root route'
)
  .split('|')
  .map((g) => g.split(' '));
const GROUPS = new Map<string, Set<number>>();
SAME.forEach((words, i) => words.forEach((w) => GROUPS.set(w, (GROUPS.get(w) ?? new Set()).add(i))));

const ONES = 'zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen'.split(' ');
const TENS = '  twenty thirty forty fifty sixty seventy eighty ninety'.split(' ');
function spell(n: number): string[] {
  if (n < 20) return [ONES[n]];
  if (n < 100) return [TENS[Math.floor(n / 10)], ...(n % 10 ? [ONES[n % 10]] : [])];
  for (const [size, name] of [[1e9, 'billion'], [1e6, 'million'], [1000, 'thousand'], [100, 'hundred']] as const)
    if (n >= size) return [...spell(Math.floor(n / size)), name, ...(n % size ? spell(n % size) : [])];
  return [];
}

/** A word as it is said: small letters, no marks, and numbers in words. */
export function sounds(word: string): string[] {
  const plain = word.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
  return plain.split(/[-—–/]/).flatMap((part) => {
    const s = part.replace(/[^\p{L}\p{N}]/gu, '');
    const digits = /^\d{1,12}/.exec(s)?.[0];
    if (!digits) return s ? [s] : [];
    const n = Number(digits);
    const tail = s.slice(digits.length);
    if (['st', 'nd', 'rd', 'th'].includes(tail) && n >= 1 && n <= ORDINALS.length) return [ORDINALS[n - 1]];
    return [...spell(n), ...(tail ? [tail] : [])];
  });
}

const LIKE: [RegExp, string][] = [['ph', 'f'], ['ch', 'k'], ['sh', 's'], ['th', 't'], ['wr', 'r'], ['kn', 'n'], ['x', 'ks'], ['c', 'k'], ['q', 'k'], ['z', 's'], ['j', 'g'], ['v', 'f'], ['b', 'p'], ['d', 't']].map(([a, b]) => [new RegExp(a, 'g'), b]);
/** What is left of a word without its vowels, with letters that sound the same made one. */
function frame(word: string): string {
  let s = word;
  for (const [from, to] of LIKE) s = s.replace(from, to);
  let out = '';
  for (const c of s) if (!'aeiouyhw'.includes(c) && out.at(-1) !== c) out += c;
  return out;
}

function distance(a: string, b: string): number {
  if (!a.length || !b.length) return Math.max(a.length, b.length);
  const row = Array.from({ length: b.length + 1 }, (_, i) => i);
  for (let i = 1; i <= a.length; i++) {
    let corner = row[0];
    row[0] = i;
    for (let j = 1; j <= b.length; j++) {
      const next = Math.min(row[j] + 1, row[j - 1] + 1, corner + (a[i - 1] === b[j - 1] ? 0 : 1));
      corner = row[j];
      row[j] = next;
    }
  }
  return row[b.length];
}

const ENDS = new Set(['s', 'es', 'd', 'ed', 'ing', 'ly', 'eth', 'n']);
/** 1 for the same word, less for one that sounds like it, 0 for another word. */
function nearness(a: string, b: string, aBones: string, bBones: string, same: boolean, name: boolean): number {
  if (a === b) return 1;
  if (same) return 0.7;
  // The end of a word is the part that is lost: "king" for "kings", "bless" for "blessed".
  const [short, long] = a.length < b.length ? [a, b] : [b, a];
  if (short.length >= 3 && long.startsWith(short) && ENDS.has(long.slice(short.length))) return 0.8;
  if (name) return aBones === bBones || distance(aBones, bBones) * 3 <= Math.max(aBones.length, bBones.length) ? 0.7 : 0;
  if (short.length >= 6 && distance(a, b) === 1) return 0.7;
  if (a[0] !== b[0] && aBones !== bBones) return 0;
  if (short.length >= 5 && distance(a, b) * 4 <= long.length) return 0.7;
  return aBones.length >= 3 && aBones === bBones ? 0.7 : 0;
}

const meet = (a: ReadonlySet<number>, b: ReadonlySet<number>) => {
  for (const x of a) if (b.has(x)) return true;
  return false;
};
/** Two sounds that are one word when put together. */
const joined = (two: string, one: string, name: boolean) => Math.abs(two.length - one.length) <= 2 && (distance(two, one) <= 1 || (name && nearness(two, one, frame(two), frame(one), false, true) > 0));

const enum Step { none, extra, skip, swap, one, twoSaid, twoRead }

export class HeardWords {
  readonly count: number;
  private units: Unit[];
  private rows = new Map<string, number[]>();

  constructor(words: string[]) {
    this.count = words.length;
    this.units = words.flatMap((w, i) => {
      const parts = sounds(w);
      const name = i > 0 && /^\p{Lu}/u.test(w) && !PLAIN.has(parts[0] ?? '');
      return parts.map((s): Unit => ({ word: i, sound: s, bones: frame(s), name, groups: GROUPS.get(s) ?? NONE }));
    });
  }

  /** How near a heard word is to each of the text. Kept, since all that was heard is laid along it again at each new word. */
  private row(word: string): number[] {
    let r = this.rows.get(word);
    if (!r) {
      const bones = frame(word);
      const groups = GROUPS.get(word) ?? NONE;
      r = this.units.map((u) => nearness(word, u.sound, bones, u.bones, meet(groups, u.groups), u.name));
      this.rows.set(word, r);
    }
    return r;
  }

  /** Lay what was heard along the text, in order, so that the most of it fits. The reader
   *  may go back and say a part again: that is another pass over the same words. */
  find(heard: string): Found {
    const { units } = this;
    const out: Found = { words: new Set(), reached: -1, onIt: false, over: false };
    const said = heard.split(/\s+/).flatMap(sounds).filter((s) => !PAUSES.has(s) || units.some((u) => u.sound === s));
    const n = said.length;
    const m = units.length;
    if (!n || !m) return out;
    const near = said.map((s) => this.row(s));
    if (n > 1) for (let j = 1; j < m && !out.onIt; j++) out.onIt = near[n - 1][j] > 0 && near[n - 2][j - 1] > 0;

    // best[i * w + j]: what fits best of the first i sounds, with the reader then at the first j of the text.
    const w = m + 1;
    const best = new Float64Array((n + 1) * w).fill(-Infinity);
    const steps = new Uint8Array((n + 1) * w);
    // Where the reader went back from, if they did just after the first i sounds.
    const from = new Int32Array((n + 1) * w).fill(-1);
    // Beginning partway in is allowed, and has to earn it.
    for (let j = 0; j <= m; j++) best[j] = -Math.min(0.4 * j, 5);
    let end = 0;
    for (let i = 1; i <= n; i++) {
      const now = i * w;
      const was = now - w;
      const row = near[i - 1];
      const size = said[i - 1].length;
      for (let j = 0; j <= m; j++) {
        let top = best[was + j] - 0.25;
        let step = Step.extra;
        const offer = (score: number, s: Step) => {
          if (score > top + 1e-9) {
            top = score;
            step = s;
          }
        };
        if (j > 0) {
          const u = units[j - 1];
          if (row[j - 1] > 0) offer(best[was + j - 1] + 2 * row[j - 1], Step.one);
          else offer(best[was + j - 1] - 0.2, Step.swap);
          offer(best[now + j - 1] - 0.35, Step.skip);
          // "Abed nego" for Abednego, and "forever" for "for ever".
          if (i > 1 && u.sound.length > 4 && row[j - 1] < 1 && near[i - 2][j - 1] < 1 && Math.abs(said[i - 2].length + size - u.sound.length) <= 2 && joined(said[i - 2] + said[i - 1], u.sound, u.name)) offer(best[was - w + j - 1] + 2, Step.twoSaid);
          if (j > 1 && size > 4 && Math.abs(size - units[j - 2].sound.length - u.sound.length) <= 2 && joined(said[i - 1], units[j - 2].sound + u.sound, false)) offer(best[was + j - 2] + 3, Step.twoRead);
        }
        best[now + j] = top;
        steps[now + j] = step;
      }
      if (i === n) for (let j = 1; j <= m; j++) if (best[now + j] > best[now + end]) end = j;
      // Going back costs so much that one small word does not do it.
      let far = m;
      for (let j = m - 1; j >= 0; j--) {
        if (best[now + far] - BACK > best[now + j]) {
          best[now + j] = best[now + far] - BACK;
          from[now + j] = far;
        } else if (best[now + j] > best[now + far]) far = j;
      }
    }

    let i = n;
    let j = end;
    let pass = 0;
    /** A word of the text again, or one that only fills a pause. */
    const nothingNew = (s: number) => {
      const b = frame(said[s]);
      const g = GROUPS.get(said[s]) ?? NONE;
      return WAITS.has(said[s]) || units.some((u) => nearness(said[s], u.sound, b, u.bones, meet(g, u.groups), false) > 0);
    };
    // What fits, from the last back to the first, with how many words were passed over just before it.
    const fits: { a: number; b: number; pass: number; long: boolean; passed: number }[] = [];
    const after: number[] = [];
    const fit = (a: number, b: number, long: boolean) => fits.push({ a, b, pass, long, passed: 0 });
    while (i > 0 && steps[i * w + j] !== Step.none) {
      const step = steps[i * w + j] as Step;
      if (step === Step.extra) {
        if (!fits.length) after.push(i - 1);
        i--;
      } else if (step === Step.skip) {
        if (fits.length) fits[fits.length - 1].passed++;
        j--;
      } else if (step === Step.swap) {
        // Something was said where a name stands: that was the name. The last word of all takes one word, and not a remark.
        const remark = !fits.length && j === m && (after.length > 0 || steps[(i - 1) * w + j - 1] === Step.extra);
        if (units[j - 1].name && !remark && !nothingNew(i - 1)) fit(j - 1, j - 1, false);
        else if (!fits.length) after.push(i - 1);
        i--;
        j--;
      } else if (step === Step.twoRead) {
        fit(j - 2, j - 1, true);
        i--;
        j -= 2;
      } else {
        fit(j - 1, j - 1, units[j - 1].sound.length > 4 || step === Step.twoSaid);
        i -= step === Step.one ? 1 : 2;
        j--;
      }
      if (step !== Step.skip && from[i * w + j] >= 0) {
        j = from[i * w + j];
        pass++;
      }
    }
    if (fits.length) fits[fits.length - 1].passed += j;
    // One small word far ahead says nothing: it takes a long one, or two together.
    while (fits.length && fits[0].passed > 2 && !fits[0].long) fits.shift();
    // A number of several words, or a joined word, counts when half of it was heard.
    const lit = new Set(fits.flatMap((f) => (f.a === f.b ? [f.a] : [f.a, f.b])));
    const parts = new Map<number, [heard: number, all: number]>();
    units.forEach((u, k) => {
      const p = parts.get(u.word) ?? [0, 0];
      parts.set(u.word, [p[0] + (lit.has(k) ? 1 : 0), p[1] + 1]);
    });
    for (const [word, [h, all]] of parts) if (h * 2 >= all) out.words.add(word);
    const last = fits[0];
    if (!last) return out;
    // Words said after the last that fits are, most likely, the next few misheard. But the
    // text is at its end only when its last word was said, or one other in that very place.
    const fresh = after.filter((s) => !nothingNew(s)).length;
    const place = last.b === m - 1 || (last.b === m - 2 && after.length === 1 && fresh === 1) ? m - 1 : Math.min(m - 2, last.b + Math.min(fresh, 3));
    out.reached = units[Math.max(last.b, place)].word;
    // After the end, a few words that also stand earlier are not yet the text once more.
    const again = fits.findIndex((f) => f.pass !== last.pass);
    out.over = place === m - 1 || (lit.has(m - 1) && (again < 0 ? fits.length : again) < 4);
    return out;
  }
}

/** Words looked at together, and how much of them must lie behind before moving on. */
const SPAN = 150;
const MOVE = 100;
const BEHIND = 30;

/** Follows a passage of any length: a long one a stretch at a time, so that each new word is found at once. */
export class Follower {
  private at = 0;
  private ear: HeardWords;
  /** How many heard words belong to stretches already passed. */
  private gone = 0;
  private kept = new Set<number>();

  constructor(private words: string[]) {
    this.ear = new HeardWords(words.slice(0, SPAN));
  }

  find(heard: string): Found {
    const all = heard.split(/\s+/).filter(Boolean);
    const f = this.ear.find(all.slice(this.gone).join(' '));
    const words = new Set([...this.kept, ...[...f.words].map((w) => w + this.at)]);
    const reached = f.reached < 0 ? this.at - 1 : f.reached + this.at;
    const ends = this.at + SPAN >= this.words.length;
    if (!ends && f.reached >= MOVE) {
      this.kept = words;
      this.at = reached - BEHIND;
      // About as many heard words come along as words of the text.
      this.gone = Math.max(this.gone, all.length - BEHIND);
      this.ear = new HeardWords(this.words.slice(this.at, this.at + SPAN));
    }
    return { words, reached, onIt: f.onIt, over: ends && f.over };
  }
}
