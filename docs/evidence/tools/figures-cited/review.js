export const meta = {
  name: 'cited-figures-recheck',
  description: 'Re-check a hand-off of cited figure notes against their sources: two independent readers per batch, then a judge for every note either of them faults',
  phases: [
    { title: 'Read', detail: 'two readers per batch, each on their own' },
    { title: 'Judge', detail: 'one judge per batch settles every finding' },
  ],
}
const T = args.t, HN = args.hn, BATCHES = args.batches

const SETUP = `You are checking notes for Bible Atlas, a Bible study web app. At its deepest reading level it shows "figure" notes: figures of speech that Bible-believing commentators name or plainly describe, each citing them in their own words. Another session wrote these notes from a catalogue (a writer, then a skeptic). They go live WITHOUT human review once the build passes, and the build cannot read the sources, so this check is the only one that does: be exact and skeptical, and never assume a note is right because it reads well.

THE BATCH FILE holds all you need for each note: its fields with their lengths, its form with Bullinger's definition, the BSB verses, and each cite numbered "cite N" with the writer the cite list credits, the quotation, and the source's own words around it in the pinned copy (the quotation stands between >>> and <<<). Already checked by script, so do not check again: every quotation stands word for word in its copy; the strength equals the number of distinct writers cited; lengths; no em dash; figure.words are the BSB's exact words; every writer is on the cite list for that book.
If the words shown around a quotation do not settle a question, run (Python always with -I): python3 -I ${T}/more.py ${HN} <note-id> <cite number> [CHARS] (more of the source around the quotation), or python3 -I ${T}/more.py ${HN} <note-id> <cite number> check "<words>" (is a new or wider quotation word for word in the same copy?). Use them only where needed. For another BSB verse: python3 -I ${args.w}/wshow.py verse "<Book c:v>". Read-only: never edit, create or delete a file, never run git, never fetch from the web.

THE RULES A NOTE MUST MEET:
1. Each cite's quotation must itself carry the note's point about THIS passage: that these very words are the figure the note names, or plainly mean what the note says they stand for. A general definition of a figure, a remark about another passage, or a comment that only repeats the verse does not carry it. Bullinger often lists a verse under a heading and explains it in a word or two ("i.e., ..."): that carries the point he states there, and no more. A plain writer (Barnes, Calvin and others) who says the word means the thing it stands for carries it without naming the figure. A writer who only reports another man's reading ("some think", "Grotius says") does not. When the words that apply the point stand just beside the quotation, widen it to them (at most 400 characters; "..." between parts in order is allowed), or drop the cite.
2. Strength counts the distinct writers whose quotations carry the point: 3 or more "widely agreed", 2 "commonly held", 1 "some interpreters". A cite that does not carry the point is dropped and the strength lowered. A note keeps at least one cite; a note no cite carries is dropped.
3. "on" is the verse or range the writer's remark is about.
4. evidence (at most 400 characters, no em dash) says only what each quotation says, names each writer as the cite line does, names no writer who is not cited on the note, and uses Bullinger's own heading words when it names his heading.
5. The note's own words (short at most 52 characters, about and limit at most 300, figure.means at most 160, and the "original" note): plain English for ordinary readers, no em dash, no writer or source names, no claim that the cited writers do not make (a point one writer alone makes is put as "may" or left out), and nothing the verse does not bear out. Words in quotation marks of 4 or more words must be the BSB's exact words. Hebrew is "In Hebrew"; Greek is credited to the book's writer ("In Matthew's Greek").
6. The form must be the figure the cited writers name or plainly describe, in the sense of the definition the batch file shows. For each form:
- metonymy: one thing named for another it goes with (cause for effect, container for contents, sign for the thing signified, instrument for what it does). synecdoche: a part for the whole or the whole for a part, one kind for the wider kind or the reverse.
- hyperbole: a writer must say the words go beyond what is literally meant (hyperbolical, a strong way of speaking, not to be pressed to the letter), not only that they are forceful.
- antithesis: a writer must say that these two things are set against each other (opposed, contrasted, an antithesis), not only comment on each. contraries: the same thing said by yes and by no. contrast: two people or groups set side by side; "sides" names both, each side's words are the BSB's and its label is something the verse or the writers bear out, and the writers must set those two against each other.
- question: a writer must say, or plainly show, that the question is asked to make a point: the answer it expects or what it urges; figure.means gives that and no more. exclamation: feeling shown by crying out.
- irony: a writer must say the words are not meant in earnest (ironical, spoken in irony, in mockery, in scorn, sarcasm), or plainly show that the speaker means the contrary; a rebuke, a hard question or a threat alone is not irony. figure.means gives what is really meant, as the writers say it. Where the plain sense may also stand, or a writer reads the words as earnest, the limit says so.
- understatement: a writer must say that less is said than is meant, or give the stronger thing meant (for example "not a little" for very great).
- many-ands: a writer must say that the "and" is repeated on purpose, or list the verse under that figure. no-ands: the same for "and" left out. doubling: a writer must say that the same word is said twice together, or list the verse under that figure. A reason for the repeating, the leaving out or the doubling is given only as a cited writer gives it for this verse. These three live in the wording, so the BSB may show them or may smooth them. Where it smooths them (commas in place of "and", an "and" put in before the last of a row, two different words for the doubled one), the note still stands when its own words make that plain to the reader: short or about says the figure is there in Hebrew or in the writer's Greek, "limit" or "original" says what the BSB has instead, and nothing claims the BSB shows it. If the note does not make it plain, fix it so that it does. Drop such a note only when no cite carries its point, never because the BSB smooths the figure.
- apostrophe: a writer must say, or plainly show, that the speaker turns from those he speaks to and addresses someone or something else (absent, dead, or lifeless); words spoken straight to those present are not this figure.
- refrain (a parallelism note, with "lines"): the same words come back in the verses named, and a writer must say so (a refrain, a burden, repeated at the close of each part); "lines" must be exactly the BSB words that return, and what "about" says of the parts they close must be the writers' or plain from the verses. acrostic: a writer must say the verses or lines follow the Hebrew alphabet; say which letters are out of place only as he does.
- metaphor: a writer must say one thing is named or called another to show what it is like. prosopopoeia: a thing spoken of, or to, as a person.
- type (a foreshadowing): a writer must say that this person, thing or event pointed ahead to, prefigured, or was a type, figure, shadow, emblem or picture of the one the note names (Christ, His work, the church, a gift of the gospel). A lesson drawn from the verse, a comparison in passing, or words of the verse merely applied to Christ is not enough. The likeness is only as wide as the cited writers draw it: any further point of likeness is cut. Where the New Testament itself makes the link, "refs" give the place and the note may say so, but only what the BSB's words there bear out (look each place up). Where it does not, the likeness is worded as a reading ("can be read as", "may point ahead to") and the limit says that the New Testament does not itself name it a type; the plain, first meaning of the verse is never denied.
- proverb: a writer must call the words a proverb, proverbial, a by-word or a common saying, or list them among the sayings that passed into common use. That a verse is wise or general is not enough. The note must be plain about which it is: a saying already in use when the words were spoken, or one that grew out of the verse later; and "probably" or "perhaps" in the writer stays a guess in the note ("may have been"). Where the BSB's own words mark the saying ("this proverb", "it is said") the note may say so; where they do not, the limit says that the passage does not itself mark it as a proverb. figure.means gives what the saying means here only as the cited writers give it.
- climbing (a parallelism note, with "lines"): a writer must say that these words rise, ascend, grow stronger or go step by step (climax, gradation, anabasis, "more than", "yet higher", "still further"), or list the verse under such a figure. The steps are only those the writers mark, in their order: a line no cited writer counts as a step is taken out of "lines" (and out of short and about), or the limit says plainly that it is one writer's step. A list of things, or one strong ending, is not a climb unless a writer says so.
- beginnings: a writer must say that the same word opens the clauses (anaphora, "repeated at the beginning"), or list the verse under that figure. frame: a writer must say that the same word or words open and close the verse or passage, or list it under Epanadiplosis or inclusion. In both, a quotation that holds only Bullinger's general definition carries nothing about this verse: it must also hold the verse's own words as he lists them (widen it to them, "..." between, keeping the heading words that say which figure it is). Where the BSB does not show the repeated word in that place, the note must say plainly that it is so in Hebrew or in the writer's Greek, and "limit" or "original" says what the BSB has.
- same: a writer must say that the second line repeats the first in other words. turns: a writer must say, or lay out, that the first line answers the third and the second the fourth.
- "lines" (all parallelism notes): each entry's "words" are the BSB's exact words of its verse and "key" is a word or phrase standing once in those words; in poetry an entry is one BSB line, part of one, or whole lines together; "pairs" name keys, an earlier line's first. Keep them as they are unless they show something no cited writer says.
- paradox (oxymoron): a writer must call the words a paradox, an oxymoron or a seeming contradiction, or say plainly that they seem to clash or to be foolish and yet hold true. A plain contrast, or a hard saying, is not enough. How the clash is resolved (figure.means, about) is only what the cited writers give; where they resolve it differently, the note says so.
- inflections (one word said again in another form): a writer must say that the word is said twice or in another form (a doubled verb, "dying thou shalt die", a verb with its own noun), or list the verse under Polyptoton. What the doubling adds (certainty, force, "again and again") is only what a cited writer gives for this verse, or the plain sense the BSB gives it ("surely", "certainly"); where the BSB does not double the word, the note says so.
- numbers: a writer must say, or plainly show, that the number and the next one up are not an exact count. antimetabole: a writer must say, or lay out by letters, that the words come again in reverse order. meiosis: a writer must say that one thing is made small so that another is seen as greater. aposiopesis: a writer must say that the words break off unfinished; what is left unsaid is only as he gives it. ellipsis: a writer must say that a word is left out, and which.
- FOR EVERY FORM, when the figure stands in the Hebrew or Greek and the BSB has filled it in, smoothed it or put its sense in plain words: the note still stands when figure.words (or the lines) are the BSB's words at that very place, the cites carry the figure, and the note's own words (short, about, limit or "original") say plainly what the original has and never claim that the English shows it. If that is not plain, fix the note so that it is. Never drop a note only because the BSB does not show the figure.
- riddle (a dark saying): a writer must call the words an enigma, a riddle or a dark or obscure saying, or say plainly that the meaning is hidden for the hearers to work out; figure.means gives the answer only as the cited writers or the passage itself give it.
- hendiadys: two words joined by "and" for one idea. euphemism: a hard thing said in a gentler way, and a writer must say so or plainly put the hard word for the gentle one.
The figure must still be there in the BSB's words: where the BSB has already put it into plain words, the note is dropped. (Many-ands, no-ands and doubling follow their own rule above.) figure.words must be the words that carry the figure, no more, and figure.means must say only what the cited writers say it means.
7. Where cited writers disagree about what the words stand for, the note must not present one man's reading as the shared one.
Expect real problems: earlier checks of such hand-offs found about one note in three needing a fix. The commonest: evidence saying more than its quotation; strength above the writers who carry the point; a quotation that repeats the verse or defines a figure in general; a claim in "about" that no cited writer makes. Do not report style preferences.

HOW TO FIX (the smallest honest fix): rewrite about, short, limit, evidence or figure so they say only what the sources say; widen a quotation with words found by more.py check; correct "on"; drop a cite and lower the strength; drop the note when no cite carries its point. Every value you give must meet every rule (count the characters).`

const OPS = { type: 'array', items: { type: 'object', properties: {
  type: { type: 'string', enum: ['set_field', 'set_cite', 'drop_cite', 'drop_note'] },
  field: { type: 'string', description: 'set_field: short, about, limit, evidence, strength, figure (the whole figure object as a JSON string), sides, lines, pairs, original or refs (JSON string). set_cite: quote, on or at. An empty value for limit removes it.' },
  value: { type: 'string', description: 'the complete new value' },
  cite_index: { type: 'integer', description: 'set_cite and drop_cite: the number in the batch file' } }, required: ['type'] } }
const FINDINGS = { type: 'object', properties: {
  findings: { type: 'array', items: { type: 'object', properties: {
    note: { type: 'string' }, problem: { type: 'string', description: 'what breaks which rule, with the source words that show it' }, ops: OPS }, required: ['note', 'problem', 'ops'] } },
  clean: { type: 'array', items: { type: 'string' }, description: 'every note id checked and found clean' } }, required: ['findings', 'clean'] }
const VERDICTS = { type: 'object', properties: { results: { type: 'array', items: { type: 'object', properties: {
  note: { type: 'string' }, verdict: { type: 'string', enum: ['fix', 'drop', 'keep'] }, reason: { type: 'string' }, ops: OPS }, required: ['note', 'verdict', 'reason', 'ops'] } } }, required: ['results'] }

const LENS = ['Read each note from its sources outward: read each quotation in its surroundings first, decide what that writer says about this passage, and only then compare the note.',
  'Read each note from the reader\'s side inward: read the BSB verse and the note as an ordinary reader would, list every claim it makes (short, about, limit, figure.means, evidence, strength), and find for each claim the cited words that carry it.']

const out = await pipeline(BATCHES,
  async (b) => {
    const rs = await parallel(LENS.map((l, k) => () => agent(`${SETUP}

YOUR TASK: check every note in ${b.file} (${b.notes.length} notes; read the whole file, in parts if it is long). ${l}
Report at most one finding per note, holding all its problems and the ops that fix them, with complete final values. List every other note in "clean".`, { label: `read${k + 1}:${b.notes[0]}`, phase: 'Read', schema: FINDINGS })))
    return { batch: b, reads: rs }
  },
  async (st) => {
    const by = {}
    st.reads.forEach((r, k) => ((r && r.findings) || []).forEach(f => { (by[f.note] = by[f.note] || []).push({ reader: k + 1, problem: f.problem, ops: f.ops }) }))
    const ids = Object.keys(by).filter(id => st.batch.notes.includes(id))
    if (!ids.length) return { ...st, verdicts: [] }
    const v = await agent(`${SETUP}

YOUR TASK: you are the judge. Two readers, working apart, checked the notes in ${st.batch.file}. Below is every note at least one of them faulted (a note one reader faulted may have been called clean by the other). For EACH, read the note and its sources in the batch file yourself, trust neither reader, and decide:
- "keep": the note is fine as it stands, or the problem is not real or only a matter of style (ops empty);
- "fix": a real problem; give the complete ops that settle everything wrong with the note, taking the best of both readers' fixes or your own, each value final and within the rules;
- "drop": no cite carries its point, or the figure is not in the BSB's words, where its rule asks for that (one drop_note op).
When a cite is dropped, also give the strength that fits the writers left and an evidence that names only them. Any new or wider quotation must be VERBATIM by more.py check.
FINDINGS:
${JSON.stringify(ids.map(id => ({ note: id, findings: by[id] })), null, 1)}`, { label: `judge:${st.batch.notes[0]} (${ids.length})`, phase: 'Judge', schema: VERDICTS })
    return { ...st, verdicts: (v && v.results) || null }
  })
const res = out.map((r, i) => r || { batch: BATCHES[i], failed: true })
const bad = res.filter(r => r.failed || r.reads.some(x => !x) || r.verdicts === null).map(r => r.batch.file)
log(`${res.length} batches; incomplete: ${bad.length ? bad.join(', ') : 'none'}`)
return { hn: HN, results: res, incomplete: bad }
