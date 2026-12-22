export const meta = {
  name: 'wordplay-first-look',
  description: 'First look at the 285 wordplay finds of the figure catalogue: which the app already explains, which can join a passage, which need a passage of their own, and which are not a play on words',
  phases: [{ title: 'First look', detail: 'one reader per 36 finds' }],
}
const D = '/tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad/wpl'
const SCHEMA = { type: 'object', properties: { verdicts: { type: 'array', items: { type: 'object', properties: {
  n: { type: 'integer' },
  verdict: { type: 'string', enum: ['covered', 'add', 'new', 'join', 'no', 'unsure'] },
  words: { type: 'string', description: 'the two or more Hebrew or Greek words that play on each other, in plain letters, each with its meaning; empty when none' },
  bsb: { type: 'string', description: 'the exact BSB words of the verse where those words stand' },
  with: { type: 'string', description: 'covered: the passage whose note already explains this play; join: the n of the find, or the verse, it belongs to; add: the passage' },
  verse: { type: 'string', description: 'the verse where the play really stands, when it is not the one given' },
  kind: { type: 'string', enum: ['wordplay', 'name meaning', ''] },
  reconstructed: { type: 'boolean', description: 'true when the writer guesses at Aramaic or Hebrew words behind a Greek text' },
  reason: { type: 'string' } }, required: ['n', 'verdict', 'words', 'bsb', 'with', 'kind', 'reconstructed', 'reason'] } } }, required: ['verdicts'] }
const RULE = `The Bible Atlas app shows short notes that explain plays on words in the Hebrew, Aramaic or Greek of a Bible verse, each stated by a Bible-believing Christian writer. A search found E. W. Bullinger (Figures of Speech, 1898) or an older commentator naming such a play at each place below. Some are explained in the app already, some are not. For each find, read the writer's words against the BSB verse and what the app already says there, and give one verdict:
- covered: a note in "already" explains the same play (the same words of the original playing on each other, or the same name's meaning). A note that explains another play in the same verse does not cover this one. Name the passage in "with".
- add: the play is not explained yet, and "passage_exists" is true, so a note can be added to that passage. Name it in "with".
- new: the play is not explained yet and the verse has no passage, so it needs one.
- join: this find is the same play as another find in this file, or as a passage at a verse close by that would carry it naturally (give its n or the verse in "with").
- no: there is no play in the original: the likeness is only in English or in the translator's words; or the writer names the verse only while speaking of another; or he says there is none; or the words are simply the same word twice with no play the writer points to; or two words share a root with nothing made of it. Say which.
- unsure: the words given are too short to tell. Say what a writer should look up.
Name the words that play in plain letters with their meanings, from the writer's own words only. In "kind" say "name meaning" when the play explains a person's or place's name, else "wordplay". Set "reconstructed" when the writer guesses at Aramaic or Hebrew words spoken behind a Greek text. "figures" lists other notes on the verse, for your information; one that already tells of the same likeness of sound counts as covered. Be strict about "covered" and "no": a wrong one loses a find for good, while a wrong "add" or "new" only costs a writer's time. Use only the file: read it with the Read tool and run no other tools. Answer for every n in it.`
phase('First look')
const files = Array.from({ length: args.files }, (_, i) => `${D}/items-${String(i).padStart(2, '0')}.json`)
const rs = await parallel(files.map((f, i) => () => agent(`${RULE}\n\nThe file (${i + 1} of ${files.length}): ${f}\nEach item has n, ref, type, bsb (the BSB verse), bullinger (his lead words, then ">>", then his remark, quoting the King James), others (other writers' words), passage_exists, already (the app's wordplay and name notes that touch the verse) and figures (its figure notes there).`, { label: `look:${i}`, phase: 'First look', schema: SCHEMA, effort: 'medium' })))
const out = rs.filter(Boolean).flatMap(r => r.verdicts)
const c = {}
for (const v of out) c[v.verdict] = (c[v.verdict] || 0) + 1
log(JSON.stringify(c))
return { counts: c, failed: rs.map((r, i) => r ? null : i).filter(x => x !== null), verdicts: out }
