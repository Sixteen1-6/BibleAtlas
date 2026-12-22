// Strong's own short definitions (1890), which build.mjs reads from the pinned
// copy in data/raw and packs into the bundle.
//
// They stand here in place of the Hebrew definitions in STEPBible's TBESH. That
// file says of its definitions: "Permission should be gained from Online Bible
// before these are applied in any project", so they are not open data and this
// server never gives them. TBESH's one-word meanings are STEPBible's own.

import raw from 'atlas:strongs';

export interface Strong {
  n: string;
  entry: string;
  kjv: string;
}

const tidy = (s = '') => s.replace(/\s+/g, ' ').trim();

/** "H7225" -> its entry, as printed: where the word comes from, then its meaning. */
export const STRONGS: Record<string, Strong | undefined> = Object.fromEntries(
  Object.entries(raw).map(([n, e]) => [n, { n, entry: tidy(`${e.derivation ?? ''} ${e.strongs_def ?? ''}`), kjv: tidy(e.kjv_def) }]),
);
