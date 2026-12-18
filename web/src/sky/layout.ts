// Where each verse sits in the sky page's star field.
//
// Every verse starts on a spiral arm: the Old Testament on one arm and the New
// Testament on the other, both running outward from Genesis 1:1 and Matthew
// 1:1 in canon order. Then each verse is drawn part of the way toward the
// verses it is linked to, a few times over, so passages that speak to each
// other end up near each other while every book keeps its place on its arm.
// Nothing here is random: the same build always gives the same sky.

import type { Atlas } from '../data/atlas';
import { GENRE, rgb } from '../ui/colors';

export interface Stars {
  n: number;
  /** x, y, z per verse. */
  pos: Float32Array;
  /** Where each verse starts on its arm, before the pull of its links. */
  home: Float32Array;
  /** Point size per verse, from its PageRank. */
  size: Float32Array;
  /** r, g, b per verse: its book group's colour. */
  color: Float32Array;
  /** Centre of each book's stars, x, y, z per book. */
  bookCentre: Float32Array;
}

/** Turns of each arm from the centre to its rim. */
const TURNS = 1.35;
/** How strongly a verse keeps to its own place on the arm, each round. */
const KEEP = 0.62;
/** Rounds of pulling toward linked verses. */
const ROUNDS = 6;

/** A fixed pseudo-random number in [0, 1) for verse v and stream k. */
function hash(v: number, k: number): number {
  let h = Math.imul(v + 1, 0x9e3779b1) ^ Math.imul(k + 7, 0x85ebca77);
  h ^= h >>> 15;
  h = Math.imul(h, 0x2c1b3c6d);
  h ^= h >>> 12;
  h = Math.imul(h, 0x297a2d39);
  h ^= h >>> 15;
  return (h >>> 0) / 4294967296;
}

export function buildStars(a: Atlas): Stars {
  const n = a.n;
  const ntStart = a.books.find((b) => b.testament === 'NT')?.start ?? n;
  const home = new Float32Array(n * 3);
  for (let v = 0; v < n; v++) {
    const nt = v >= ntStart;
    const u = nt ? (v - ntStart) / Math.max(1, n - ntStart) : v / Math.max(1, ntStart);
    const theta = u * TURNS * 2 * Math.PI + (nt ? Math.PI : 0);
    const r = 0.12 + 0.88 * u;
    // A little spread across the arm and above and below the disc, so an arm
    // reads as a band of stars and not a thread.
    const spread = 0.035 + 0.03 * u;
    const g1 = hash(v, 1) + hash(v, 2) - 1;
    const g2 = hash(v, 3) + hash(v, 4) - 1;
    const g3 = hash(v, 5) + hash(v, 6) - 1;
    home[v * 3] = r * Math.cos(theta) + g1 * spread;
    home[v * 3 + 1] = g3 * spread * 0.9;
    home[v * 3 + 2] = r * Math.sin(theta) + g2 * spread;
  }

  // Undirected link weights: one per pair of verses and direction of reading,
  // only links readers voted up.
  const off = new Uint32Array(n + 1);
  for (let e = 0; e < a.xDst.length; e++) {
    if (a.xVotes[e] <= 0 || a.xSrc[e] === a.xDst[e]) continue;
    off[a.xSrc[e] + 1]++;
    off[a.xDst[e] + 1]++;
  }
  for (let i = 0; i < n; i++) off[i + 1] += off[i];
  const nb = new Uint32Array(off[n]);
  const w = new Float32Array(off[n]);
  const cur = off.slice(0, n);
  for (let e = 0; e < a.xDst.length; e++) {
    const s = a.xSrc[e];
    const d = a.xDst[e];
    if (a.xVotes[e] <= 0 || s === d) continue;
    const wt = Math.log2(1 + a.xVotes[e]);
    nb[cur[s]] = d;
    w[cur[s]++] = wt;
    nb[cur[d]] = s;
    w[cur[d]++] = wt;
  }

  let pos = home.slice();
  let next = new Float32Array(n * 3);
  for (let round = 0; round < ROUNDS; round++) {
    for (let v = 0; v < n; v++) {
      let sx = 0;
      let sy = 0;
      let sz = 0;
      let sw = 0;
      for (let i = off[v]; i < off[v + 1]; i++) {
        const u = nb[i] * 3;
        const k = w[i];
        sx += pos[u] * k;
        sy += pos[u + 1] * k;
        sz += pos[u + 2] * k;
        sw += k;
      }
      const o = v * 3;
      if (sw === 0) {
        next[o] = home[o];
        next[o + 1] = home[o + 1];
        next[o + 2] = home[o + 2];
        continue;
      }
      // A verse with few links keeps more of its own place.
      const keep = KEEP + (1 - KEEP) / (1 + sw);
      next[o] = keep * home[o] + (1 - keep) * (sx / sw);
      next[o + 1] = keep * home[o + 1] + (1 - keep) * (sy / sw);
      next[o + 2] = keep * home[o + 2] + (1 - keep) * (sz / sw);
    }
    [pos, next] = [next, pos];
  }

  const size = new Float32Array(n);
  const color = new Float32Array(n * 3);
  for (let v = 0; v < n; v++) {
    size[v] = 1.4 + 7 * Math.sqrt(a.rank[v]);
    const g = GENRE[a.books[a.verseBook[v]].genre];
    const [r, gr, b] = rgb(g?.color ?? '#ffffff');
    // Toward white, as starlight is.
    color[v * 3] = 0.55 * r + 0.45;
    color[v * 3 + 1] = 0.55 * gr + 0.45;
    color[v * 3 + 2] = 0.55 * b + 0.45;
  }

  const bookCentre = new Float32Array(a.books.length * 3);
  const count = new Uint32Array(a.books.length);
  for (let v = 0; v < n; v++) {
    const b = a.verseBook[v];
    bookCentre[b * 3] += pos[v * 3];
    bookCentre[b * 3 + 1] += pos[v * 3 + 1];
    bookCentre[b * 3 + 2] += pos[v * 3 + 2];
    count[b]++;
  }
  for (let b = 0; b < a.books.length; b++) {
    const c = Math.max(1, count[b]);
    bookCentre[b * 3] /= c;
    bookCentre[b * 3 + 1] /= c;
    bookCentre[b * 3 + 2] /= c;
  }
  return { n, pos, home, size, color, bookCentre };
}
