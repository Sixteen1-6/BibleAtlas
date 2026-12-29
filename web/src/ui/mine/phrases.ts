// A passage cut into phrases short enough to hear once and say back, as the
// iPhone app does it (ios/BibleAtlas/Aloud/Phrases.swift). They end where the
// text breathes: at its marks and its lines, and a long one before a joining word.

import type { Line } from './words';

export interface Phrase {
  /** Its words, by their numbers in the passage: the first, and the one after the last. */
  from: number;
  to: number;
  spoken: string;
}

const LONGEST = 9;
/** A new thought begins with the first of these, and only a part of one with the others. */
const THOUGHTS = new Set('and but that who whom which for as so when because if than or nor before after until where while'.split(' '));
const JOINING = new Set([...THOUGHTS, ...'from with in into to of on by through'.split(' ')]);

/** The words of `lines` in order; a psalm's title has none. */
export const wordsOf = (lines: Line[]) => lines.flatMap((l) => l.pieces.filter((p) => p.word >= 0).map((p) => p.text));

/** Words `from` up to `to` as they are read out: "LORD" is a word, not four letters. */
function spoken(lines: Line[], from: number, to: number): string {
  const out: string[] = [];
  let at = -1;
  for (const l of lines) {
    if (l.title) continue;
    let text = '';
    let before = '';
    for (const p of l.pieces) {
      if (p.word >= 0) at++;
      else if (!text && at < from) {
        before = p.text;
        continue;
      }
      if (at >= from && at < to) {
        // A mark that opens the line goes with its first word.
        text += (p.word >= 0 && !text ? before : '') + p.text;
      }
      before = '';
    }
    if (text) out.push(text.trim());
  }
  return out.join(' ').replace(/[A-Z]{2,}/g, (w) => w[0] + w.slice(1).toLowerCase());
}

/** The phrases of `lines`, the lines of one verse or of several in a row. */
export function phrases(lines: Line[]): Phrase[] {
  // How firmly the text pauses after each word: 2 at a stop or a line's end, 1 at a comma.
  const rests: number[] = [];
  for (const l of lines) {
    if (l.title) continue;
    for (const p of l.pieces) {
      if (p.word >= 0) rests.push(0);
      else if (rests.length) rests[rests.length - 1] = Math.max(rests[rests.length - 1], /[.;:?!—]/.test(p.text) ? 2 : p.text.includes(',') ? 1 : 0);
    }
    if (rests.length) rests[rests.length - 1] = 2;
  }
  const cuts: [number, number][] = [];
  let from = 0;
  rests.forEach((rest, i) => {
    if (!rest && i < rests.length - 1) return;
    const last = cuts.at(-1);
    const size = i + 1 - from;
    const was = last ? last[1] - last[0] : 0;
    // A word or two alone are said with their neighbors, and so are short phrases a comma apart.
    if (last && was + size <= LONGEST && (Math.min(was, size) < 3 || (rests[last[1] - 1] < 2 && was + size <= 6))) last[1] = i + 1;
    else cuts.push([from, i + 1]);
    from = i + 1;
  });
  const words = wordsOf(lines).map((w) => w.toLowerCase());
  const split = ([a, b]: [number, number]): [number, number][] => {
    if (b - a <= LONGEST) return [[a, b]];
    const middle = (a + b) / 2;
    const places = Array.from({ length: b - a - 5 }, (_, i) => a + 3 + i);
    const good = places.filter((i) => JOINING.has(words[i]) && !JOINING.has(words[i - 1]));
    const cost = (i: number) => Math.abs(i - middle) + (THOUGHTS.has(words[i]) ? 0 : 1.5);
    const at = (good.length ? good : places).reduce((x, y) => (cost(y) < cost(x) ? y : x));
    return [...split([a, at]), ...split([at, b])];
  };
  return cuts.flatMap(split).map(([a, b]) => ({ from: a, to: b, spoken: spoken(lines, a, b) }));
}
