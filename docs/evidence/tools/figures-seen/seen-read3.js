export const meta = {
  name: 'layers-seen-read',
  description: 'Read "seen in the words" figure places against their BSB verses: two readers, then a judge for any place at least one of them would keep or move',
  phases: [
    { title: 'Read', detail: 'two readers per batch of places' },
    { title: 'Judge', detail: 'a third reader settles the places they question, 25 at a time' },
  ],
}

const SP = args.sp
const NN = args.nn
const BATCH = args.batch || 40
const N = args.n
const FILE = args.file
const TOOL = `${SP}/wshow.py`

const SETUP = `You are checking places for Bible Atlas, a Bible study web app. At its deepest level ("Deep"), behind a notice that says it is commentary and not God's Word, the app marks figures of speech and parallel lines in the BSB (Berean Standard Bible). Shubhanshu, who owns the app, chose to also show places where the Bible's own words show a figure with no writer naming it. Each such place is marked "seen in the words" with no strength label and no source. Because nobody's name stands behind these places, a place may go live only when the verse itself plainly shows the figure: a careful reader of the BSB (or, where the place says so, of the Hebrew or Greek words shown) would see it without a commentary telling them. When in doubt, the place does not go live.

The places come from searches. A search's own note is shown, but it may be wrong. Judge from the verse.

To see places, run: python3 -I ${TOOL} ${FILE} <first> <end>   (0-based, end not included). It prints, for each place, the form (its plain label and Bullinger's definition), the reference, the marked words (with a warning if one is not in the verse), the BSB verse, its poetry lines where the BSB sets it as poetry, the verses before and after, and, where the place has Strong's tags, the Hebrew or Greek words with the tagged ones marked. To see any other verse: python3 -I ${TOOL} verse "Psalm 1:1". Do not edit any file and do not use the web.

The live forms (id: label) you may name are: same: Said twice (the second line says the first again in other words); opposite: Said by its opposite (the second line sets the opposite against the first); building: Built on (the second line adds to or completes the first); climbing: Climbing lines (each line takes up words of the one before and goes a step higher); mirror: Mirrored lines (A B B' A'); turns: Alternating lines (A B A' B'); frame: Framed (the same words open and close); refrain: Refrain; beginnings: Like beginnings; metonymy: One thing named for another it goes with (cause for effect, container for contents, a name for the person, the earth for its people); synecdoche: A part for the whole or the whole for a part; anthropopatheia: Human parts or feelings said of God; prosopopoeia: Things spoken of as persons; simile: A likeness with "like" or "as"; metaphor: Said to be the thing it is like; numbers; apostrophe: Turning to speak to someone or something absent; hyperbole: Saying more than is meant, for force; irony; question: A question that is not asking; doubling: The same word twice for force; inflections: The same word in different forms; euphemism: A gentle word for a hard thing; hendiadys: Two words for one thing; paradox; understatement; many-ands: And, and, and; no-ands: Without "and"; contrast: People set side by side; likeness: People alike; acrostic; type; allegory; parable; antithesis: Opposites set together; antimetabole: Words repeated in reverse order; aposiopesis: Breaking off; meiosis: Belittling one thing to magnify another; exclamation; riddle; hypocatastasis: A likeness implied, neither thing named; proverb.@@RULES@@

For parallel lines (same, opposite, building, climbing, mirror, turns): the marked words must be the BSB's own poetry lines (or whole groups of them) and the lines must truly stand in that relation. "Same" needs the second line to restate the first; a line that adds something new is "building"; a line that sets the opposite is "opposite". For a figure of speech the marked words must be the words that carry the figure (the word used for something else, the likeness, the question, the doubled word), not a stretch of the verse that merely contains them. For Strong's tags: they must point at the words that carry the figure; tags on words that have nothing to do with it (an object marker, a name that is not the figure) are wrong.`

const STRICT = `Rules the last checks of earlier files taught (a sample of every file is read again by two skeptics, and these are what failed):
- Parallel lines: every marked line must stand in the relation with the rest. "Same" only when the later line plainly says the first again in other words; when it names a different thing (a second failing, another act), a cause or a result, or completes the sentence, it is "building"; when each line takes up words of the one before and goes a step higher, "climbing"; four lines running A B A' B', "turns". A line that only introduces the others, answers them, or gives a reason does not belong. If only some marked lines stand, give the lines that do as the new words.
- Figures of speech: the marked words must be the words that carry the figure and no more: for "the world" put for its people, "the world", not "the world hates"; for a euphemism, the gentle word ("sleep"), not the clause around it ("We will not all sleep"); the question itself, without "said the LORD" or the narration around it. No stray punctuation at the start.
- A refrain is a line that comes back at intervals through one passage as its burden (look at the verses around with the verse tool). Mark only the words that come back in this verse. A stock formula that recurs because it is how the text speaks ("declares the LORD", "Truly I tell you", "he said") is not a refrain.
- An acrostic shows in the Hebrew: the verse (or each of its lines) begins with the letter of the alphabet that follows the one before. Check the first Hebrew word of this verse and of the verses around it with the verse tool, and keep the place only where the letters plainly run in order through the passage. A word or name spelled by the first letters of a few words or verses (a hidden acrostic) is not plain.
- A set name read in its ordinary sense ("the Prophets", "speaking in tongues", "the Passover", "O house of Israel") is not a figure, and neither is a word in its ordinary meaning.
- A figure seen only in the Hebrew or Greek needs Strong's tags on the very words that carry it. If the BSB words shown do not carry it and the tags are missing or are a run of other words, drop it.`

const READ = {
  type: 'object',
  properties: {
    results: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          i: { type: 'integer' },
          id: { type: 'string' },
          keep: { type: 'boolean', description: 'true only if the verse plainly shows this kind of figure at these words' },
          form_ok: { type: 'boolean', description: 'the form named is the right one of the live forms' },
          better_form: { type: 'string', description: 'when form_ok is false: the live form id that fits, or "none"' },
          words_ok: { type: 'boolean', description: 'the marked words are the right span for this figure' },
          original_ok: { type: 'boolean', description: 'only for places with Strong\'s tags: the tags point at the words that carry the figure' },
          reason: { type: 'string', description: 'one or two sentences, quoting the verse' },
        },
        required: ['i', 'id', 'keep', 'form_ok', 'words_ok', 'reason'],
      },
    },
  },
  required: ['results'],
}

const JUDGE = {
  type: 'object',
  properties: {
    results: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          i: { type: 'integer' },
          id: { type: 'string' },
          final: { type: 'string', enum: ['keep', 'drop'] },
          form: { type: 'string', description: 'the live form id it keeps (the same as now, or the better one)' },
          words: { type: 'array', items: { type: 'string' }, description: 'only if the marked words must change: the new list, each an exact substring of the BSB verse, copied from the tool output' },
          strip_original: { type: 'boolean', description: 'true to drop the Strong\'s tags because they do not point at the figure' },
          reason: { type: 'string' },
        },
        required: ['i', 'id', 'final', 'form', 'strip_original', 'reason'],
      },
    },
  },
  required: ['results'],
}

const batches = []
for (let s = 0; s < N; s += BATCH) batches.push([s, Math.min(N, s + BATCH)])

// The rules of the forms new to the app. args.rules (form: [label, rules]) with args.forms (the form of each place) gives an
// agent only the rules of the forms among its own places, and names the file's others; args.extra gives every agent one text.
function setup(places) {
  let x = args.extra || ''
  if (args.rules) {
    const own = [...new Set(places.map(i => args.forms[i]))].filter(f => args.rules[f])
    const rest = Object.keys(args.rules).filter(f => !own.includes(f))
    x = `These places use ${own.length === 1 ? 'a form' : 'forms'} new to the app. Judge each place by the rules of the form it names.\n\n${own.map(f => args.rules[f][1]).join('\n\n')}`
      + (rest.length ? `\n\nOther new forms you may name (id: label): ${rest.map(f => `${f}: ${args.rules[f][0]}`).join('; ')}.` : '')
  }
  return SETUP.replace('@@RULES@@', () => x ? '\n\n' + x : '')
}

function readPrompt(b, lens) {
  const [s, e] = b
  const L = lens === 'figure'
    ? 'Your lens: is the figure really there? Read each verse in its context and ask whether a careful reader would see this very figure in these words without being told. Be strict: a place that only might be read that way is not plain.'
    : 'Your lens: are the marked words and the form exactly right? Check each marked span is the part of the verse that shows the figure (for parallel lines, the BSB\'s own lines, in the right relation), that the form is the right live form, and that any Strong\'s tags point at the words that carry it. Also say whether the figure is plainly there.'
  return `${setup(Array.from({ length: e - s }, (_, k) => s + k))}

${STRICT}

${L}

Read places ${s} to ${e - 1} of words-${NN} as checked (run: python3 -I ${TOOL} ${FILE} ${s} ${e}). Read every one; give one result per place, in order, with its index i and id. Set keep to false for any place that does not plainly show its figure. Give original_ok only for places that have Strong's tags.`
}

function judgePrompt(b, disputed) {
  const lines = disputed.map(d => `- place ${d.i} (${d.id}): reader 1 ${JSON.stringify(d.a)}; reader 2 ${JSON.stringify(d.b)}`).join('\n')
  return `${setup(disputed.map(d => d.i))}

${STRICT}

Two readers checked these places independently and at least one of them questioned each. Read each place yourself (python3 -I ${TOOL} ${FILE} <i> <i+1>) and decide. Keep a place only if the verse plainly shows a live form at the marked words; if the figure is plain but the form is wrong, keep it under the right form; if the figure is plain but the marked words are wrong, give the right words copied exactly from the BSB verse; set strip_original when the Strong's tags do not point at the figure. Otherwise drop it.

${lines}`
}

// args.todo (optional) finishes a run a usage limit cut short: [{ b: [first, end], a, c, judge }], where a and c are the
// readings already made (null for one to make) and judge lists the disputed places still to judge (both readings made).
// A place both readers would drop, neither naming a live form that fits, is settled there ("agreed"), without a judge.
const none = x => !x.better_form || String(x.better_form).trim().toLowerCase() === 'none'
const agreedDrop = d => d.a !== 'missing' && d.b !== 'missing' && !d.a.keep && !d.b.keep && none(d.a) && none(d.b)
const todo = args.todo || batches.map(b => ({ b, a: null, c: null }))

// one reading of a batch; a reader that leaves places out is asked once more
async function reading(b, lens) {
  const label = `read ${b[0]}-${b[1] - 1} ${lens}`
  const r = await agent(readPrompt(b, lens), { label, phase: 'Read', schema: READ })
  if (!r || new Set((r.results || []).map(x => x.i)).size >= b[1] - b[0]) return r
  const again = await agent(`${readPrompt(b, lens)}\n\nReturn all ${b[1] - b[0]} results in one call: an earlier reader left places out.`, { label: `${label} again`, phase: 'Read', schema: READ })
  return again && (again.results || []).length > (r.results || []).length ? again : r
}

phase('Read')
const read = (await parallel(todo.map(t => async () => {
  const b = t.b
  if (t.judge) return { batch: b, clean: [], disputed: t.judge, agreed: [], ask: t.judge, readers: null }
  const [a, c] = await parallel([
    () => t.a ? Promise.resolve({ results: t.a }) : reading(b, 'figure'),
    () => t.c ? Promise.resolve({ results: t.c }) : reading(b, 'words'),
  ])
  if (!a || !c) return { batch: b, unread: true, readers: [a, c] }
  const byI = r => new Map((r.results || []).map(x => [x.i, x]))
  const A = byI(a), B = byI(c)
  const ok = x => x && x.keep && x.form_ok && x.words_ok && x.original_ok !== false
  const clean = [], disputed = [], agreed = [], ask = []
  for (let i = b[0]; i < b[1]; i++) {
    const x = A.get(i), y = B.get(i)
    if (ok(x) && ok(y)) { clean.push(i); continue }
    const d = { i, id: (x || y || {}).id || '', a: x || 'missing', b: y || 'missing' }
    disputed.push(d)
    if (agreedDrop(d)) agreed.push(i)
    else ask.push(d)
  }
  return { batch: b, clean, disputed, agreed, ask, readers: [a, c] }
}))).filter(Boolean)

const asks = read.filter(r => !r.unread).flatMap(r => r.ask)
const parts = []
for (let k = 0; k < asks.length; k += 25) parts.push(asks.slice(k, k + 25))
log(`${read.filter(r => !r.unread).length} of ${todo.length} batches read; ${asks.length} places to judge`)

phase('Judge')
const judgements = await parallel(parts.map(part => () =>
  agent(judgePrompt(null, part), { label: `judge ${part[0].i}-${part[part.length - 1].i} (${part.length})`, phase: 'Judge', schema: JUDGE })))
const J = new Map(judgements.filter(Boolean).flatMap(j => j.results || []).map(j => [j.i, j]))
const done = read.filter(r => !r.unread).map(r => ({
  batch: r.batch, clean: r.clean, disputed: r.disputed, agreed: r.agreed, judged: r.ask.map(d => J.get(d.i)).filter(Boolean), readers: r.readers,
}))
const unjudged = asks.filter(d => !J.has(d.i)).map(d => d.i)
log(`${J.size} judged, ${unjudged.length} without a judgement`)
return { nn: NN, results: done, incomplete: read.filter(r => r.unread), unjudged }
