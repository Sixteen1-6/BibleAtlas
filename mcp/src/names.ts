// Finding people, places and subjects by name.

const plain = (s: string) =>
  s
    .normalize('NFD')
    .replace(/\p{M}|[’']/gu, '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim();

const bare = (s: string) => plain(s.replace(/\(.*?\)/g, ''));

/** From the closest kind of fit to the loosest. */
const FITS: ((name: string, q: string) => boolean)[] = [
  // "James" is every James, whatever the list adds to tell them apart.
  (n, q) => bare(n) === q || plain(n) === q,
  // "Israel" for "Jacob (Israel)".
  (n, q) => (n.match(/\(.*?\)/g) ?? []).some((x) => plain(x) === q),
  // "Peter" for "Simon Peter".
  (n, q) => ` ${bare(n)} `.includes(` ${q} `),
  // "wife of Cleophas" for "Mary (wife of Cleophas)".
  (n, q) => ` ${plain(n)} `.includes(` ${q} `),
];

/** Everything a name fits, by the closest kinds of fit there are. Whole words
 *  only: nothing is guessed from spelling. `alike` is how many kinds count as
 *  one: "Jesus" is Jesus Christ as well as the Jesus called Justus. */
export function named<T>(items: readonly T[], namesOf: (x: T) => readonly string[], query: string, alike = 3, kinds = FITS.length): T[] {
  const q = plain(query);
  if (!q) return [];
  const by = (fits: typeof FITS) => items.filter((x) => namesOf(x).some((n) => fits.some((fit) => fit(n, q))));
  // A name given in full, "John Mark", is that one alone.
  const full = q.includes(' ') ? by(FITS.slice(0, 1)) : [];
  if (full.length) return full;
  for (let k = 0; k < kinds; k = k ? k + 1 : alike) {
    const found = by(FITS.slice(0, k ? k + 1 : alike));
    if (found.length) return found;
  }
  return [];
}

/** The same name, whatever the lists add in brackets to tell people apart. */
export const sameName = (x: string, y: string) => bare(x) === bare(y);
