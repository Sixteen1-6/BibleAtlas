export const meta = {
  name: 'layers-seen-form-rules',
  description: 'Write and check the reading rules for each new figure form the words files 21 to 45 use: a writer from Bullinger and sample verses, then a skeptic',
  phases: [
    { title: 'Write', detail: 'a writer per group of forms, from Bullinger\'s section and sample verses' },
    { title: 'Check', detail: 'a skeptic checks every quote and tests the rules on sample places' },
  ],
}

const FM = args.fm
const SP = args.sp
const GROUPS = args.groups

const CONTEXT = `You are helping Bible Atlas, a Bible study web app. At its deepest level ("Deep"), behind a notice that says it is commentary and not God's Word, the app marks figures of speech in the BSB (Berean Standard Bible). Shubhanshu, who owns the app, chose to also show places where the Bible's own words show a figure with no writer naming it, marked "seen in the words" with no strength label and no source. Because nobody's name stands behind them, a place may go live only when the BSB verse itself plainly shows the figure to a careful reader, without a doctrine, a commentary or the Hebrew or Greek alone.

Each place is one verse (or a few) with a form id, the marked words (exact BSB words, lit inline in the verse; several entries allowed) and sometimes Strong's tags on Hebrew or Greek words. Searches found them; their notes may be wrong. Two readers and a judge decide for each place: keep, drop, change the marked words, or move it to another form. Then a sample of 25 kept places is read by two skeptics, and the file passes only if 24 of 25 hold.

The readers already know the live forms (id: label): same: Said twice; opposite: Said by its opposite; building: Built on; climbing: Climbing lines; mirror: Mirrored lines; turns: Alternating lines; frame: Framed; refrain; beginnings: Like beginnings; metonymy: One thing named for another it goes with; synecdoche: A part for the whole or the whole for a part; anthropopatheia: Human parts or feelings said of God; prosopopoeia: Things spoken of as persons; simile: A likeness with "like" or "as"; metaphor; numbers; apostrophe: Turning to speak to someone or something absent; hyperbole; irony; question: A question that is not asking; doubling: The same word twice for force; inflections: The same word in different forms; euphemism; hendiadys: Two words for one thing; paradox; understatement; many-ands: And, and, and; no-ands: Without "and"; contrast: People set side by side; likeness: People alike; acrostic; type; allegory; parable; antithesis: Opposites set together; antimetabole: Words repeated in reverse order; aposiopesis: Breaking off; meiosis; exclamation; riddle; hypocatastasis: A likeness implied; proverb; indicating: A call to look; contraries: Not this, but that.

The forms you work on are new. Each new form needs a rules block that is added to the readers' instructions, so they can judge its places strictly and alike.

Tools (run them with Bash; do not edit any file and do not use the web):
- python3 -I ${FM}/rshow.py ID [ID ...]   each form's label, term, about line, Bullinger's definition as staged, his section heading, and 12 places of the first file that uses it
- python3 -I ${FM}/fos.py sec "<section heading>" 9000   Bullinger's section (Figures of Speech Used in the Bible, 1898), as plain text
- python3 -I ${FM}/fos.py where "<exact words>" "<section heading>"   prints a number if the words stand in that section, None if not (it joins spaces and straightens quote marks)
- python3 -I ${SP}/tools/wshow.py verse "Psalm 1:1"   a BSB verse, its poetry lines, and its Hebrew or Greek words with Strong's numbers`

const FORMAT = `Write each block in this shape (plain text, plain English, no em dashes, no emoji, at most about 1,800 characters):

<id>: <label>. It is Bullinger's <term>, "<his section subtitle>": "<one or two short sentences of his definition, copied exactly from fos.py's text>". <One sentence naming two or three of his examples by reference, with a few of his words if they help.>

Rules for this form:
- Keep a place only where ... (what the BSB's own words at the marked place must plainly show, in terms a reader can check against the verse).
- The marked words are ... (exactly which words carry the figure, the smallest span that holds all of it, and when a second entry is right).
- Drop it where ... (the common false finds you saw or can foresee in the samples: ordinary speech, a stock phrase, a set pair or term used in its plain sense, a figure seen only in the Hebrew or Greek or only after interpretation).
- (When it applies) How to tell it from the live forms or the other new forms it is close to, and which live form id to name as better_form when that one fits instead.
- (When the form usually needs tags) What the Strong's tags must point at.

The rules must be strict enough that a sample of 25 kept places would hold 24, but must not rule out the plain cases Bullinger gives. If the form can hardly ever be seen in the BSB's English (for example a change of grammatical case, tense or part of speech that shows only in the Hebrew or Greek), say so plainly in the rules and say what little may be kept, if anything. Quote no Bible translation other than the BSB and the King James wording Bullinger himself quotes.`

const WRITE_SCHEMA = {
  type: 'object',
  properties: {
    forms: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          id: { type: 'string' },
          text: { type: 'string', description: 'the rules block' },
          quotes: { type: 'array', items: { type: 'string' }, description: 'every Bullinger quote in the block, exactly as written there' },
          verses_read: { type: 'array', items: { type: 'string' }, description: 'references of the sample places you read with wshow.py' },
          expected: { type: 'string', description: 'what share of the sample places you expect the rules to keep, and why' },
        },
        required: ['id', 'text', 'quotes', 'verses_read', 'expected'],
      },
    },
  },
  required: ['forms'],
}

const CHECK_SCHEMA = {
  type: 'object',
  properties: {
    forms: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          id: { type: 'string' },
          text: { type: 'string', description: 'the final rules block, the writer\'s or your corrected one' },
          changed: { type: 'boolean' },
          quotes_found: { type: 'boolean', description: 'fos.py where found every Bullinger quote in the final block' },
          tested: { type: 'array', items: { type: 'object', properties: { ref: { type: 'string' }, keep: { type: 'boolean' }, why: { type: 'string' } }, required: ['ref', 'keep', 'why'] }, description: 'at least 8 sample places and what the final rules decide for each' },
          problems: { type: 'string', description: 'what was wrong with the writer\'s block and what you changed, or "none"' },
        },
        required: ['id', 'text', 'changed', 'quotes_found', 'tested', 'problems'],
      },
    },
  },
  required: ['forms'],
}

const results = await pipeline(
  GROUPS,
  (g, _o, gi) => g.pre_file ? Promise.resolve({ file: g.pre_file }) : agent(`${CONTEXT}

${FORMAT}

Your forms (first used by words-${String(g.file).padStart(2, '0')}): ${g.ids.join(', ')}.

Steps: run rshow.py on them. For each form, read Bullinger's whole section with fos.py sec and read at least 8 of its sample places with wshow.py verse (more if the form is new to you), noting which plainly show the figure in the BSB and which do not. Then write the block. Check every quote with fos.py where before you return. Return one entry per form, in the order given.`, { label: `write:${g.ids.join('+').slice(0, 60)}`, phase: 'Write', schema: WRITE_SCHEMA }),
  (w, g, gi) => agent(`${CONTEXT}

${FORMAT}

A writer drafted the rules blocks below for these new forms (first used by words-${String(g.file).padStart(2, '0')}): ${g.ids.join(', ')}. Your job is to find what is wrong with them and fix it. Default to doubt.

For each form:
1. Run rshow.py and fos.py sec for it. Check every Bullinger quote in the block with fos.py where; replace any that is not found with his exact words.
2. Read at least 8 sample places with wshow.py verse, including some the writer did not read, and decide each by the block's rules alone. Where the rules would keep a place that does not plainly show the figure in the BSB, or drop one Bullinger would count and the BSB plainly shows, or leave the reader unsure, rewrite the rule.
3. Check the block keeps to the shape, is plain English with no em dashes, quotes no other translation, and tells the form apart from the close live forms.
Return the final block for every form (the writer's if it needs nothing), with what you tested.

The writer's blocks:
${w && w.file ? 'They are in ' + w.file + ' (a JSON list of {id, text, quotes, verses_read, expected}); read the whole file with cat before you start.' : JSON.stringify((w && w.forms) || [], null, 1)}`, { label: `check:${g.ids.join('+').slice(0, 60)}`, phase: 'Check', schema: CHECK_SCHEMA }).then(c => ({ group: gi, file: g.file, ids: g.ids, writer: w, check: c })),
)
const done = results.filter(Boolean)
const missing = GROUPS.map((g, i) => i).filter(i => !done.find(d => d.group === i && d.check))
log(`${done.length} of ${GROUPS.length} groups written and checked; missing: ${missing.join(', ') || 'none'}`)
return { groups: done, missing }
