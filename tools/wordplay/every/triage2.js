export const meta = {
  name: 'every-triage-2',
  description: 'Before writing a hand-off of figure notes, mark the candidates whose figure the BSB has translated away, or whose verse the writer only mentions in passing, so writers read only the ones that can become notes',
  phases: [{ title: 'Triage', detail: 'one reader per chunk of candidates: does the BSB keep the words that carry the figure, and does the writer speak of this verse?' }],
}

const SCHEMA = {
  type: 'object',
  properties: {
    verdicts: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          n: { type: 'integer' },
          verdict: { type: 'string', enum: ['keep', 'lost', 'elsewhere', 'passing', 'unsure'] },
          at: { type: 'string', description: 'for elsewhere only: the verse the writer means, as "Luke 10:41"' },
          bsb_words: { type: 'string', description: 'the BSB words that carry the figure (keep), or the BSB words that stand where the figure was (lost)' },
          reason: { type: 'string' },
        },
        required: ['n', 'verdict', 'bsb_words', 'reason'],
      },
    },
  },
  required: ['verdicts'],
}

const RULE = `Each candidate below is a place where a search found E. W. Bullinger (Figures of Speech, 1898), or another old commentator, naming a figure of speech at a Bible verse, often in the King James wording. Our notes show the figure in the BSB's own words: a note needs exact BSB words of that verse that carry the figure, and a writer who says so of that verse. The search is rough, so some candidates can never become notes. For each candidate give one verdict:
- lost: the BSB plainly has no word or phrase that carries this figure as the writer reads it, because it states the plain meaning instead, or leaves the words out. Name the BSB words that stand where the figure was. Example: the writer says "her strength" is put for the fruits; the BSB has "it will no longer yield its produce to you".
- elsewhere: the writer does say this figure is there, but at another verse. An old commentator often heads his remark with the first verse of a section and speaks of words further on, so the BSB text given here does not hold them. Give the verse he means in "at" (a full reference in English Bible numbering; Delitzsch and Keil often number a psalm's verses one higher). These become notes at the right verse, so never call them lost or passing.
- passing: the words given show plainly that the writer names no such figure at this verse or near it. He only cites the verse as a cross-reference while explaining another book or passage, or the figure word is about something else entirely. Say in the reason what he is doing with the verse.
- keep: some BSB words still carry the figure (the same word, or another word that is still the same figure for the same thing), and the writer speaks of this verse or could well be. Name the BSB words.
- unsure: anything else, including a remark too short to tell which words he means or whether he means this verse, or a place where the figure might be in the BSB words but you cannot tell.

Be strict about "lost" and "passing": a wrong one removes a note for good, while a wrong "keep" only costs a writer's time. When the words given are cut short, or a list of verses in which each is an example of the figure, that is not "passing". Do not judge whether the figure is well chosen, or whether the writer is right. Use only the text in the candidates file: read it with the Read tool and run no other tools. Answer for every candidate in it, by its n.`

phase('Triage')
// args: { nn, prefix, sets: [["15", 350], ...], note }: trg.py files' <prefix>-<NN>-<k>.json, 40 to a file, n + 1000 * NN
const files = [], ranges = []
for (const [nn, count] of args.sets) for (let k = 0; k * 40 < count; k++) {
  files.push(`${args.prefix}-${nn}-${String(k).padStart(2, '0')}.json`)
  ranges.push([1000 * Number(nn) + k * 40, 1000 * Number(nn) + Math.min(count, k * 40 + 40) - 1])
}
const results = await parallel(files.map((f, i) => () => agent(
  `${RULE}${args.note ? '\n\n' + args.note : ''}\n\nThe candidates file (hand-off ${args.nn}, chunk ${i + 1} of ${files.length}): ${f}\nIt is a JSON list; each item has n, ref, form, bsb (the BSB text of the place), lead (the words before Bullinger's remark), words (his words on the place, quoting the King James; empty when he does not speak of it) and others (other writers' words, if any; each may be cut short).`,
  { label: `triage:${args.nn}:${i}`, phase: 'Triage', schema: SCHEMA, effort: 'medium' })))
const out = []
results.forEach((r, i) => {
  const [lo, hi] = ranges[i]  // the n of each file's first and last candidate (n run in order within a file)
  const want = new Set(Array.from({ length: hi - lo + 1 }, (_, j) => lo + j))
  for (const v of (r && r.verdicts) || []) if (want.has(v.n)) { out.push(v); want.delete(v.n) }
  for (const n of want) out.push({ n, verdict: 'unsure', bsb_words: '', reason: 'no verdict returned' })
})
const tally = {}
for (const v of out) tally[v.verdict] = (tally[v.verdict] || 0) + 1
log(`${out.length} candidates: ${JSON.stringify(tally)}`)
return { nn: args.nn, verdicts: out, tally }
