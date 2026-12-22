export const meta = {
  name: 'layers-seen-span',
  description: 'Re-read kept places: parallel lines marking three or more lines, figures of speech, the said-twice label, refrains, lines that begin alike, sayings in common use, or human parts said of God, each kept, cut, moved to the form that fits, or dropped',
  phases: [
    { title: 'Read', detail: 'two readers per batch' },
    { title: 'Judge', detail: 'a third reader settles any place they differ on' },
  ],
}

const SP = args.sp
const FILE = args.file
const N = args.n
const BATCH = args.batch || 30
const MODE = args.mode || 'lines'
const TOOL = `${SP}/wshow.py`

const SETUP = `You are checking places for Bible Atlas, a Bible study web app. At its deepest level ("Deep"), behind a notice that says it is commentary and not God's Word, the app marks figures of speech and parallel lines in the BSB (Berean Standard Bible). Shubhanshu, who owns the app, chose to also show places where the Bible's own words show a figure with no writer naming it. Each such place is marked "seen in the words" with no strength label and no source. Because nobody's name stands behind these places, a place may go live only when the verse itself plainly shows the figure: a careful reader of the BSB (or, where the place says so, of the Hebrew or Greek words shown) would see it without a commentary telling them. When in doubt, the place does not go live.

The places come from searches. A search's own note is shown, but it may be wrong. Judge from the verse.

To see places, run: python3 -I ${TOOL} ${FILE} <first> <end>   (0-based, end not included). It prints, for each place, the form (its plain label and Bullinger's definition), the reference, the marked words (with a warning if one is not in the verse), the BSB verse, its poetry lines where the BSB sets it as poetry, the verses before and after, and, where the place has Strong's tags, the Hebrew or Greek words with the tagged ones marked. To see any other verse: python3 -I ${TOOL} verse "Psalm 1:1". To list every verse of one book that holds some words: python3 -I ${TOOL} find "Psalm" "endures forever". Do not edit any file and do not use the web.

The live forms (id: label) you may name are: same: Said twice (the second line says the first again in other words); opposite: Said by its opposite (the second line sets the opposite against the first); building: Built on (the second line adds to or completes the first); climbing: Climbing lines (each line takes up words of the one before and goes a step higher); mirror: Mirrored lines (A B B' A'); turns: Alternating lines (A B A' B'); frame: Framed (the same words open and close); refrain: Refrain; beginnings: Like beginnings; metonymy: One thing named for another it goes with (cause for effect, container for contents, a name for the person, the earth for its people); synecdoche: A part for the whole or the whole for a part; anthropopatheia: Human parts or feelings said of God; prosopopoeia: Things spoken of as persons; simile: A likeness with "like" or "as"; metaphor: Said to be the thing it is like; numbers; apostrophe: Turning to speak to someone or something absent; hyperbole: Saying more than is meant, for force; irony; question: A question that is not asking; doubling: The same word twice for force; inflections: The same word in different forms; euphemism: A gentle word for a hard thing; hendiadys: Two words for one thing; paradox; understatement; many-ands: And, and, and; no-ands: Without "and"; contrast: People set side by side; likeness: People alike; acrostic; type; allegory; parable; antithesis: Opposites set together; antimetabole: Words repeated in reverse order; aposiopesis: Breaking off; meiosis: Belittling one thing to magnify another; exclamation; riddle; hypocatastasis: A likeness implied, neither thing named; proverb.${args.extra ? '\n\n' + args.extra : ''}

For parallel lines (same, opposite, building, climbing, mirror, turns): the marked words must be the BSB's own poetry lines (or whole groups of them) and the lines must truly stand in that relation. "Same" needs the second line to restate the first; a line that adds something new is "building"; a line that sets the opposite is "opposite". For a figure of speech the marked words must be the words that carry the figure (the word used for something else, the likeness, the question, the doubled word), not a stretch of the verse that merely contains them. For Strong's tags: they must point at the words that carry the figure; tags on words that have nothing to do with it (an object marker, a name that is not the figure) are wrong.`



const LINES_RULE = `Each place below marks three or more of the BSB's poetry lines under one form: "same" (said twice) says every marked line restates the others, "opposite" that the lines set opposites against each other, "building" that each line adds to or completes the one before, "climbing" that each line takes up words of the one before and goes a step higher. A reader sees all the marked lines lit together under that one label, so every marked line must stand in that relation with the rest. A group of two lines restated by another group of two lines is fine (A A' restated as B B', when the second group says the first again). Not fine: a line that only introduces the others, answers them, gives a reason, adds a new thought or a new picture, sets an opposite inside a "same" place, or completes a sentence without restating; a speech formula such as "declares the LORD"; two separate pairs about different things marked as one place.

For each place answer one of:
- "all": every marked line stands in the relation; keep the place as it is.
- "trim": only some lines do; give in words the lines that do (two or more, the BSB's own lines copied exactly from the tool output, in order). Where the verse has two separate pairs, give the clearest pair.
- "drop": no two marked lines plainly stand in the relation.`

const FIGURE_RULE = `Each place below marks words under one figure of speech (or, for "contrast" and "likeness", people set side by side). A reader sees the marked words lit under the form's label, so the marked words must be the words that carry the figure and no more: the word or phrase named for another thing (for "the world" put for its people, mark "the world" or "the whole world", not "the world hates" or "not to the world"), the likeness with its "like" or "as", the question itself, the doubled word, the part put for the whole, the people set side by side. Not a clause or line that merely contains the figure, and not a verb or "not" or "if" beside it. Strong's tags, where a place has them, must point at the Hebrew or Greek words that carry the figure; a tag on any other word (another "all", an object marker, a name that is not the figure) is wrong. A figure that is only in the Hebrew or Greek (the BSB gives the plain meaning, as "language" for the Hebrew "lip") stands only where the original words shown plainly carry it; where the tagged word is shown with the plain meaning as its own sense, a reader would need a lexicon, so drop it.

For each place answer one of:
- "all": the figure is plain in the verse and the marked words are right; keep it as it is (set strip_original if its tags are wrong).
- "trim": the figure is plain but the marked words are too wide or wrong; give in words the words that carry it, each an exact piece of the BSB verse copied from the tool output, whole words only, as short as still shows the figure. Its tags are dropped with the cut.
- "drop": a careful reader would not see this figure in these words without a commentary telling them (a set name such as "the Prophets" or "speaking in tongues", a word in its ordinary sense, a figure only some would read there). When in doubt, drop.`

const FORM_RULE = `Each place below marks two or more of the BSB's poetry lines as "same" (said twice). A reader sees that label on the lines with no commentary, so it must be plain from the lines themselves that the later line says the first again in other words: the same thought, with words that match ("hear" and "listen", "my flesh" and "my skin", "rebuked the nations" and "destroyed the wicked"). Check the label against the lines:
- "building" (built on) when a later line adds something new to the first: a different thing (a second failing, another act), a cause or a result, or words that complete it;
- "climbing" when each line takes up words of the one before and goes a step higher ("What, O my son? / What, O son of my womb? / What, O son of my vows?");
- "turns" (alternating lines) when four lines run A B A' B' (scarlet / white as snow / crimson / like wool);
- "opposite" when a later line sets the opposite against the first.

For each place answer one of:
- "all": the later lines plainly say the first again; "same" stands.
- "form": the lines plainly stand in another of these relations; give its id in form (building, climbing, turns or opposite).
- "drop": no plain relation a reader would see without being told. When in doubt between "same" and another form, choose the other form only if it is plain; otherwise drop.`

const REFRAIN_RULE = `Each place below marks words as a refrain: words that come back, the same or nearly the same, again and again through one passage or book as its burden ("His loving devotion endures forever" through Psalm 136, "And there was evening, and there was morning" through Genesis 1, "So I will send fire upon ... to consume its citadels" through Amos 1 and 2). A reader sees the marked words lit under "Refrain" with no commentary, so it must be plain from the words themselves: the marked words must come back in other verses of the same book nearly word for word in the BSB (use the find command and name the verses in your reason), and they must be exactly the part of this verse that comes back, not a phrase that opens something different each time while the words that truly come back stand elsewhere, and not a whole verse around the repeated words. Not a refrain: a stock formula that recurs because it is how the text speaks ("declares the LORD", "Thus says the LORD", "the word of the LORD came to me", "Truly I tell you", "he said"); words said only once more right beside them (that is a doubling, or lines said twice); a phrase found once or twice in the book; words whose sense comes back but not their wording.

For each place answer one of:
- "all": the marked words plainly come back as a refrain and are the part that comes back; keep it as it is.
- "trim": a refrain is plain in this verse but the marked words are wider than the part that comes back, or are not the part that comes back; give in words the words of this verse that do come back, each an exact piece of the BSB verse copied from the tool output, whole words only. Its tags are dropped with the change.
- "drop": no words of this verse plainly come back as a refrain. When in doubt, drop.`

const BEGIN_RULE = `Each place below marks lines, or parts of lines, as "Lines that begin alike" (anaphora): line after line begins with the same word or words, to add weight. A reader sees the marked words lit under that label with no commentary, so it must be plain from the marked words themselves. Two or more marked entries inside this place's verses must begin with the same word or words, and every marked entry must begin with them. The shared beginning must be a word or phrase that carries weight ("Blessed are", "Woe to", "How long", "against all", "Who will", "from the tribe of"), not only a joining or common word such as "and", "for", "but", "the", "that", "I" or "you". Where the repeated beginning runs through several verses ("Blessed are" through Matthew 5:3-11, "I looked" through Jeremiah 4:23-26) and this place's verses hold only one line that begins with it, the place cannot show the figure: drop it. A marked line that does not begin with the shared words (as "for they will be shown mercy" after "Blessed are the merciful") does not belong.

For each place answer one of:
- "all": every marked entry begins with the same word or words, two or more entries, plainly; keep it as it is (set strip_original if its tags are wrong).
- "trim": two or more entries in this place's verses plainly begin alike, but some marked entries do not; give in words only the entries that do, each an exact piece of the BSB verse copied from the tool output, whole words only, each one of the BSB's lines or the start of one, two or more. Its tags are dropped with the cut.
- "drop": fewer than two entries in this place's verses begin alike, or the shared beginning is only a joining or common word. When in doubt, drop.`

const PROVERB_RULE = `Each place below marks words as "proverb": a saying in common use, quoted to make a point (Bullinger's Paroemia, "a wayside saying in common use"). A reader sees the marked words lit under that label with no commentary, so it must be plain from the verse or the verses beside it that the words are a saying people use, not only a wise saying. Keep it only where the text shows that: the words are named a proverb or a saying ("this proverb", "the saying", "as the proverb of the ancients says"), quoted as what people say ("you say", "they say", "do you not say"), or cited as something known ("Jesus Himself had testified that", "the saying is true"). A wise saying of the books of Proverbs or Ecclesiastes, or any teacher's own maxim, is that book's or speaker's own teaching, not a quoted common saying, however proverbial it sounds: the heading "proverbs of Solomon" or "sayings of the wise" marks the book's form, not a figure in the verse, so drop it unless the verse itself shows it quoted. The marked words must be the saying itself and no more.

For each place answer one of:
- "all": the text plainly shows the marked words as a saying in common use, and they are the saying itself; keep it as it is (set strip_original if its tags are wrong).
- "trim": the text plainly shows a saying in common use but the marked words are wider or narrower than the saying; give in words the saying itself, each an exact piece of the BSB verse copied from the tool output, whole words only. Its tags are dropped with the cut.
- "drop": nothing in the verse or beside it shows the words quoted as a saying people use. When in doubt, drop.`

const ANTHRO_RULE = `Each place below marks words as "anthropopatheia": human parts or feelings said of God. A reader sees the marked words lit under that label with no commentary, so the BSB's own words at the marked place must plainly give God Himself a human part (a hand, an arm, eyes, ears, a face, a mouth, feet), a human sense (seeing, hearing, smelling), a human feeling (anger, grief, delight) or a bodily act (rising up, coming down, walking, riding, waking, shouting). These places were chosen for a second read because their marked words name no human part or feeling, or name a thing beside God rather than a part of Him; a last check of a sample found such places that a reader would not see as the figure. Keep a place only where the figure is plain. Drop it where:
- the human part is only in the Hebrew or Greek and the BSB gives a plain word with no trace of it ("as the LORD commanded" or "the LORD's command" for "the mouth of the LORD", "before" for "the face of"): a reader of the BSB sees no figure, and the organ put for what it does is as much "one thing named for another". Where the BSB keeps the sense of the part ("in the sight of the LORD" for "in the eyes of", "in the hearing of" for "in the ears of"), keep it only where the place's tags point at those Hebrew words;
- the words name an offering's "pleasing aroma" and the verse does not itself say that God smells it;
- the thing named is God's gift or power in a man or in the world (the breath or spirit God gives a man, "the power of God"), not a human part or act of God Himself;
- God is given a weapon, tool, garment, seat or carriage (a bow, arrows, a sword, a whip, a staff, a throne, a chariot, the clouds or a cherub He rides on): that pictures Him in a human role, which is a likeness, not a human part or feeling said of Him; where the marked words also hold a plain human part or bodily act of God, trim to those words;
- the words hold a likeness with "like" or "as" (that is a simile, not this form);
- the words say a plain fact of God in its ordinary sense (God commands, God has power, God is pleased with someone, God's favor) with no human part, sense or bodily act borrowed.

For each place answer one of:
- "all": the BSB plainly gives God a human part, sense, feeling or bodily act at the marked words, and they are the words that carry it; keep it as it is (set strip_original if its tags are wrong).
- "trim": the figure is plain but the marked words are too wide or hold a thing beside the part; give in words the words that carry it, each an exact piece of the BSB verse copied from the tool output, whole words only. Its tags are dropped with the cut.
- "drop": any of the cases above, or a reader would need a commentary to see the figure. When in doubt, drop.`

const CONTRAST_RULE = `Each place below marks words as one of two forms of contrast: "antithesis" (Opposites side by side: Bullinger's Antithesis, "two thoughts, ideas, or phrases, are set over one against the other, in order to make the contrast more striking") or "contraries" (Not this, but that: his Enantiosis, a contrast made with a yes and a no, where one side is said and its opposite denied, as "I am God, and there is none else" or "you have not received a spirit of slavery ... but you received the Spirit of sonship"). A reader sees the marked words lit under the form's label with no commentary, so it must be plain from the marked words themselves, and they must hold both sides of the contrast and no more:
- both opposed sides, each whole as the words that are set against each other ("I went away full, but the LORD has brought me back empty"; "life and death, blessing and cursing"; "live and not die"; "not the healthy who need a doctor, but the sick"), for contraries with its "not" or "no";
- not a frame or introduction around them ("See, I have set before you today"), not a reason or result that follows, nothing of the verse beyond the two sides, and not a run that stops partway through a side.
Keep a place only where the two sides are truly opposites set against each other in the BSB's words (life and death, good and evil, full and empty, the wise and the fool, man and God), not merely two different things, a list, or a choice. For contraries, one side must be said and its opposite denied (or the reverse); a sentence that only denies, or two plain statements with no yes and no, is not contraries. This read cannot change a place's form: drop a place whose words show the other form rather than its own.

For each place answer one of:
- "all": the contrast is plain under this form and the marked words are exactly its two sides; keep it as it is.
- "trim": the contrast is plain but the marked words are too wide, or cut a side short; give in words the right words, each an exact piece of the BSB verse copied from the tool output, whole words only, with no punctuation at the start. Its tags are dropped with the change.
- "drop": no plain contrast under this form, or a reader would need a commentary to see it. When in doubt, drop.`

const CFORM_RULE = `Each place below marks words as one of two forms of contrast: "antithesis" (Opposites side by side: Bullinger's Antithesis, "two thoughts, ideas, or phrases, are set over one against the other, in order to make the contrast more striking") or "contraries" (Not this, but that: his Enantiosis, "The figure Antithesis is called Enantiosis when the contrast is expressed by affirmatives and negatives"). A last check of a sample found places of these forms that a reader would see better under another form, so read each place for its form. A reader sees the marked words lit under the form's label with no commentary, so the form must be the one the words plainly show:
- "opposite" (Opposite lines, parallel lines): where the BSB sets the verse as poetry and the two sides are two of its own lines (or groups of whole lines) set against each other as wholes, as "A wise heart will receive commandments, / but foolish lips will come to ruin". Then the words are the BSB's own lines, one entry per line, copied whole from the poetry lines the tool shows. Where both sides stand inside one poetry line ("They will perish, but You remain"), it is not opposite lines.
- "contraries": where the contrast is made with a yes and a no: one side said and its opposite denied, or the reverse ("live and not die", "With man this is impossible, but not with God", "not the healthy who need a doctor, but the sick", "God is One and there is no other"). The words hold both sides with the "not" or "no", and no more.
- "antithesis": where opposites are set against each other with no yes and no, in prose or inside one poetry line ("I went away full, but the LORD has brought me back empty", "life and death, blessing and cursing"). The words hold both sides whole and no more.
Drop a place where the two sides are not plainly opposites set against each other: two different things, a list, a choice, a change of one thing into another that the verse does not set against it for force, or a contrast that a reader would need a commentary to see. Bullinger warns that a contrast may lie "more in the words than in the thoughts"; such a place is not plain.

For each place answer one of:
- "all": its present form and marked words are right; keep it as it is.
- "form": another of the three forms above fits; give form ("opposite", "contraries" or "antithesis") and, where the marked words must change with it (always for "opposite", whose words are the BSB's lines), give words, each an exact piece of the BSB verse copied from the tool output, whole words only.
- "trim": the form is right but the marked words are too wide or cut a side short; give the right words.
- "drop": as above. When in doubt, drop.`

// "one": every kept place of one form (args.form), read again for its form and words under that form's own rules (args.extra)
const ONE = MODE === 'one'
const ONE_RULE = `Each place below is marked with one form, "${args.form}". Its rules are given above, under its name. A last check of a sample found places of this form that do not plainly show it, so read each place against those rules, strictly. A reader sees the marked words lit under the form's label with no commentary, so the words alone must plainly show it.

For each place answer one of:
- "all": the form is right and the marked words are right; keep it as it is.
- "form": another form named in the rules plainly fits better; give form (its id, such as "beginnings", "turns", "same", "antimetabole", "climbing", "refrain" or "doubling") and, where the marked words must change with it, words, each an exact piece of the BSB verse copied from the tool output, whole words only. "same", "opposite", "building", "climbing" and "turns" need the BSB's own poetry lines, one entry per line, copied whole.
- "trim": the form is right but the marked words are too wide or cut short; give the right words.
- "drop": the rules drop it, or the verse does not plainly show it. When in doubt, drop.`

const RULE = ONE ? ONE_RULE : MODE === 'cform' ? CFORM_RULE : MODE === 'contrast' ? CONTRAST_RULE : MODE === 'anthro' ? ANTHRO_RULE : MODE === 'proverb' ? PROVERB_RULE : MODE === 'beginnings' ? BEGIN_RULE : (MODE === 'figure' || MODE === 'figure-other') ? FIGURE_RULE : MODE === 'form' ? FORM_RULE : MODE === 'refrain' ? REFRAIN_RULE : LINES_RULE

const SPAN = {
  type: 'object',
  properties: {
    results: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          i: { type: 'integer' },
          id: { type: 'string' },
          verdict: { type: 'string', enum: MODE === 'form' ? ['all', 'form', 'drop'] : MODE === 'cform' || ONE ? ['all', 'form', 'trim', 'drop'] : ['all', 'trim', 'drop'] },
          form: { type: 'string', description: ONE ? 'for form: the form id that fits' : MODE === 'cform' ? 'for form: the form id that fits (opposite, contraries or antithesis)' : 'for form: the form id that fits (building, climbing, turns or opposite)' },
          words: { type: 'array', items: { type: 'string' }, description: MODE === 'cform' || ONE ? 'for trim, and for form where the words change with it: the words to mark, each copied exactly from the tool output' : 'for trim: the words to keep, each copied exactly from the tool output' },
          strip_original: { type: 'boolean', description: 'for all: true when the place\'s Strong\'s tags do not point at the words that carry the figure' },
          reason: { type: 'string', description: 'one or two sentences, quoting the verse' },
        },
        required: ['i', 'id', 'verdict', 'reason'],
      },
    },
  },
  required: ['results'],
}

const batches = []
for (let s = 0; s < N; s += BATCH) batches.push([s, Math.min(N, s + BATCH)])

function readPrompt(b, k) {
  return `${SETUP}

${RULE}

Read places ${b[0]} to ${b[1] - 1} (run: python3 -I ${TOOL} ${FILE} ${b[0]} ${b[1]}). Give one result per place, in order, with its index i and id.${k ? ' Read each verse line by line before you look at the marked words.' : ''}`
}

const same = (x, y) => x && y && x.verdict === y.verdict && (x.verdict !== 'trim' || JSON.stringify(x.words || []) === JSON.stringify(y.words || [])) && (x.verdict !== 'all' || !!x.strip_original === !!y.strip_original) && (x.verdict !== 'form' || (x.form === y.form && ((MODE !== 'cform' && !ONE) || JSON.stringify(x.words || []) === JSON.stringify(y.words || []))))

phase('Read')
const results = await pipeline(
  batches,
  b => parallel([
    () => agent(readPrompt(b, 0), { label: `span ${b[0]}-${b[1] - 1} a`, phase: 'Read', schema: SPAN }),
    () => agent(readPrompt(b, 1), { label: `span ${b[0]}-${b[1] - 1} b`, phase: 'Read', schema: SPAN }),
  ]),
  async (pair, b) => {
    const A = new Map(((pair[0] && pair[0].results) || []).map(x => [x.i, x]))
    const B = new Map(((pair[1] && pair[1].results) || []).map(x => [x.i, x]))
    const agreed = {}
    const split = []
    for (let i = b[0]; i < b[1]; i++) {
      const x = A.get(i), y = B.get(i)
      if (same(x, y)) agreed[i] = { verdict: x.verdict, words: x.words, form: x.form, strip_original: !!x.strip_original, how: 'both', reason: x.reason }
      else split.push({ i, a: x || 'missing', b: y || 'missing' })
    }
    let judged = []
    if (split.length) {
      const lines = split.map(d => `- place ${d.i}: reader 1 ${JSON.stringify(d.a)}; reader 2 ${JSON.stringify(d.b)}`).join('\n')
      const j = await agent(`${SETUP}

${RULE}

Two readers answered differently on these places. Read each yourself (python3 -I ${TOOL} ${FILE} <i> <i+1>) and decide. When in doubt between marking more and fewer, mark fewer; when in doubt whether the figure (or any pair of lines) plainly stands, drop.

${lines}`, { label: `judge ${b[0]}-${b[1] - 1} (${split.length})`, phase: 'Judge', schema: SPAN })
      judged = (j && j.results) || []
    }
    for (const x of judged) {
      // a judge's new form stands only where a reader proposed it
      const d = split.find(t => t.i === x.i)
      const proposed = d ? [d.a, d.b].filter(t => t && t.verdict === 'form').map(t => t.form) : []
      if (x.verdict === 'form' && !proposed.includes(x.form)) agreed[x.i] = { verdict: 'drop', how: 'third', reason: `the judge chose ${x.form}, which no reader proposed: ${x.reason}` }
      else agreed[x.i] = { verdict: x.verdict, words: x.words, form: x.form, strip_original: !!x.strip_original, how: 'third', reason: x.reason }
    }
    return { batch: b, verdict: agreed }
  },
)
const done = results.filter(Boolean)
log(`${done.length} of ${batches.length} batches read`)
return { file: FILE, n: N, results: done }
