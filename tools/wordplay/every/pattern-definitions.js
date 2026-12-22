export const meta = {
  name: 'pattern-definitions',
  description: 'Find a quotable definition, in a Bible-believing writer\'s own words, for each figure form that has none',
  phases: [{ title: 'Find', detail: 'one finder per group of forms' }, { title: 'Check', detail: 'one skeptic per group' }],
}
const S = '/tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad'
const W = `${S}/wp`
const V = '/tmp/claude-0/-home-claude-bibleatlas/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad/wp'
const G = [
  { key: 'lines', forms: [
    ['two-ends-meaning-everything', 'Merism', 'Two opposite ends of something are named together to mean the whole of it, and all that lies between.', 'Try "heavens and the earth" (Genesis 1:1), "going out and coming in", "sitting down and rising up" (Psalm 139:2-3), "root and branch", "from the least to the greatest", "day and night", "both great and small", "good and evil" (Genesis 24:50, 31:24), "shut up and left".'],
    ['picture-line-then-a-plain-line', 'Emblematic parallelism', 'One line gives a picture and the other states plainly the truth it pictures.', 'Delitzsch on the proverbs of comparison and the "emblematic" proverb (Proverbs 10 to 27, for example 11:22, 25:11 to 25:28, 26:1-23; never on Proverbs 1); Barnes, Fausset, Ellicott and Benson on Proverbs 25 and 26; Lowth on parallels.'],
    ['numbers', 'Numerical saying', 'A number is named and then the next one up, to give the point more force.', 'Amos 1:3, Proverbs 6:16, 30:15-31, Job 5:19, 33:14, 33:29, Psalm 62:11, Ecclesiastes 11:2 (bar: never Ellicott or Keil and Delitzsch on Ecclesiastes), Micah 5:5, Hosea 6:2, Isaiah 17:6.'],
    ['proud-brought-low-the-lowly-lifted-up', 'Reversal of fortune', 'The proud or mighty are brought low, and the humble or lowly are lifted up.', '1 Samuel 2:4-8, Luke 1:51-53, 14:11, 18:14, Matthew 23:12, Ezekiel 17:24, 21:26, Psalm 75:7, 113:7, 147:6, Job 5:11, James 1:9-10, 4:6, 1 Peter 5:5, Proverbs 3:34, 29:23. The words must state it as the way God works or as the way Scripture tells it, in general terms.'],
  ] },
  { key: 'story', forms: [
    ['judgment-matches-the-deed', 'Measure for measure', 'Someone is repaid in kind: what comes back on him matches what he has done.', 'Judges 1:7, 1 Samuel 15:33, Obadiah 1:15, Psalm 7:15-16, 9:15, Esther 7:10, 9:25, Matthew 7:2, 26:52, Exodus 21:23-25, Revelation 13:10, 16:6, 18:6, Isaiah 33:1, Habakkuk 2:8, Galatians 6:7, Proverbs 26:27, Joshua 7:25, 2 Samuel 12:11.'],
    ['reader-knows-more-than-the-speaker', 'Dramatic irony, or irony in the story', 'Someone in the story does not know or see what the reader already knows.', 'John 11:49-52, 18:38, 19:14-22, Esther 6:6, 2 Samuel 12:5-6, Genesis 37:20, 42:7-13, 44:15, 1 Kings 22, Mark 15:18, 15:31, Matthew 27:42, Luke 24:18, Acts 12:13-16, Job 1. A general remark such as that men often speak truer or further than they know, or that God so ordered their words, would do only if it describes the thing itself.'],
    ['contrast', 'Character contrast', 'Two people are set side by side, and each shows up the other.', 'Bullinger (fos.txt) on Antithesis, Syncrisis, Paradiastole; the commentators on the book of Proverbs 10 and after; 1 Samuel 25:3, Luke 7:44, 18:9-14, 10:38-42, Genesis 13, 1 Samuel 2 and 3, Hebrews 11:4, 1 John 3:12, Matthew 7:24-27.'],
    ['likeness', 'Character parallel', 'Two people are set side by side because one is like the other.', 'Types and likenesses of persons: Romans 5:14, Hebrews 7:3, Deuteronomy 18:15, 34:10, Joshua 1:5, 2 Kings 2:15, Matthew 11:14, 12:40, Malachi 4:5, Luke 1:17, James 5:17; Bullinger on Syncrisis or Comparison.'],
  ] },
  { key: 'songs', forms: [
    ['funeral-song', 'Lament, or dirge', 'A song of grief, like those sung over the dead, raised over a fallen or doomed city, land or ruler.', '2 Samuel 1:17, 3:33, Amos 5:1, Ezekiel 19:1, 19:14, 26:17, 27:2, 28:12, 32:2, 32:16, Jeremiah 9:17-20, 2 Chronicles 35:25, Micah 2:4. Lamentations only where the writer is allowed (never the Pulpit).'],
    ['mocking-song-over-a-fallen-tyrant', 'Taunt song', 'A song or saying that mocks an oppressor over a downfall that has come or is still to come.', 'Isaiah 14:4 (mashal, "proverb" or "taunting speech"), Habakkuk 2:6, Micah 2:4, Numbers 21:27, Isaiah 37:22, Jeremiah 24:9, Lowth on Isaiah 14:4.'],
    ['god-takes-his-people-to-court', 'Covenant lawsuit', 'God brings a charge against His people as if in a court of law, for being unfaithful to Him.', 'Isaiah 1:2, 1:18, 3:13-14, 41:1, 41:21, 43:26, Micah 6:1-3, Hosea 4:1, 12:2, Jeremiah 2:9, 25:31, Psalm 50:1-7, Deuteronomy 32:1, Joel 3:2, Malachi 3:5.'],
    ['woe-after-woe-each-naming-a-sin', 'Chain of woes', 'Several woes are spoken one after another, each naming those it is against and often why.', 'Isaiah 5:8 (six woes), Habakkuk 2:6-19 (five woes), Matthew 23:13 (eight woes), Luke 6:24, 11:42, Isaiah 28 to 33, Revelation 8:13.'],
  ] },
  { key: 'words', forms: [
    ['hymn-inside-a-letter', 'Hymns and sayings in the letters', 'Short, balanced lines or a set saying, often about Christ, stand out in a letter like a hymn or a saying of the faith.', 'Ephesians 5:14, 5:19, 1 Timothy 1:15, 3:1, 3:16, 4:9, 2 Timothy 2:11-13, Titus 3:8, Colossians 1:15, 3:16, Philippians 2:6.'],
    ['common-cause', 'Anacoenosis, or common cause', 'The speaker asks his hearers, even his opponents, what they think, as people who share an interest in the matter.', 'Bullinger: fos.txt from line 29096 on.'],
    ['exchange-of-parts-of-speech', 'Antimereia', 'One kind of word is used in place of another, such as a verb for a noun, or a noun where a describing word would be.', 'Bullinger: fos.txt lines 15421 to 15430.'],
    ['exchange-of-cases', 'Antiptosis', 'One noun form is put for another, chiefly where the first of two nouns joined by "of" is meant to describe the second.', 'Bullinger: fos.txt lines 15990 to 16000.'],
    ['exchange-of-accidence', 'Heterosis', 'One form of a word is put for another, such as one tense, person, number or gender for another, or active for passive.', 'Bullinger: fos.txt lines 16074 to 16086.'],
  ] },
]
const DEF = { type: 'object', required: ['forms'], properties: { forms: { type: 'array', items: { type: 'object', required: ['id', 'found', 'reason'], properties: {
  id: { type: 'string' }, found: { type: 'boolean', description: 'true when a sound definition was found' },
  source: { type: 'string', description: 'the cite-list id, one of the quotable ones' },
  on: { type: 'string', description: 'for a commentary, the verse heading the words stand under in the local copy' },
  quote: { type: 'string', description: 'the exact words, at most 380 characters; " ... " may stand for left-out words' },
  writer: { type: 'string', description: 'who resolve.py says wrote the words' },
  where: { type: 'string', description: 'the command or file and line that shows the words' },
  second: { type: 'string', description: 'a second choice, given as source, heading and exact quote, if there is one' },
  reason: { type: 'string', description: 'why these words define or describe the form in general, or what was searched when nothing was found' } } } } } }
const tools = `Local copies, read only (run Python with -I; web pages are not needed and must not be fetched):
- Bullinger's Figures of Speech, the 1898 text: ${W}/fos.txt (id bullinger-fos).
- Clarke, Barnes, Jamieson-Fausset-Brown, Keil and Delitzsch (ids clarke, barnes, jfb, keil-delitzsch): one file a chapter in ${V}/src/mb/sacred_obsidian_vault/bib/cmt/{clarke,barnes,jfb,kad}/ (names like isa014.md). Search them with rg -i -o ".{0,200}words.{0,250}"; the names of the books are three letters (gen, sa1, isa, mat, eph, ti1).
- Matthew Henry's complete commentary (id henry) and Calvin (id calvin): ${W}/src/lc/mhc.json and calvin.json; rg -o with a window of about 300 characters on each side, never print a whole line.
- Ellicott and Benson (ids ellicott, benson): python3 -I ${W}/fig/bm.py ellicott "Isaiah 14:4" (run it without arguments for its use).
- python3 -I ${W}/cq.py <clarke|barnes|jfb|kad|mhc|calvin> "<ref>" prints a remark in full; python3 -I ${W}/cq.py check <work> "<ref>" "<quote>" says whether the words stand there letter for letter.
- python3 -I ${W}/tc/resolve.py <source>@"<on>" says who wrote that remark. "ok" false, or a non-empty "unnamed", means the words may not be quoted.
- What the forms look like now: ${S}/lwe/config/figure-forms.json (read only; other forms' "defined" fields show what a good definition is).
Change no file anywhere.`
const rules = `The app shows figures of speech in the Bible. Each kind of figure has a plain label, a plain description, and under them a "defined" line: a short quotation, in a named writer's own words, that says what the figure is. The forms below still lack that line.

A quotation will do only when, on its own:
1. it says IN GENERAL what the thing is or what Scripture does by it ("It is usual with the Hebrews to ...", "a proverb of comparison sets ...", "the prophets often bring in God as pleading with His people ..."). A remark that only explains one verse will not do, unless it states the general usage in the same words. A remark that states a doctrine and not the way of speaking or telling will not do for a figure of speech; for reversal and for measure for measure the general rule of God's dealing is what the form is, so there it will do.
2. a reader who sees the form's plain description and then the quotation sees at once that they speak of the same thing. It must not define something narrower or different.
3. it is the writer's own sentence, not one he quotes from a rabbi, a Targum, a "Jewish writer" or an unbelieving critic, and not one he goes on to reject.
4. it honors Scripture as true. No remark that treats the text as a late invention, as in error, or as only a human product.
5. it is at most 380 characters, word for word as printed in the local copy, and starts and ends so that it reads as sense. No Hebrew or Greek letters in it if that can be avoided.
Only these sources may be quoted: henry, barnes, jfb, keil-delitzsch, ellicott, benson, clarke, calvin, bullinger-fos, easton, lowth. Never the Pulpit, Gill, Spurgeon, Geneva, the Companion Bible, Henry's Concise, Wesley or the NET. Barred too: Ellicott on Psalms, Song, Obadiah, Jonah and Ecclesiastes; Keil and Delitzsch on Ecclesiastes, on Proverbs 1 and on Psalms 74, 86 and 130.
A form for which nothing sound turns up is answered with found false. That is a good answer: the line simply stays away. Never stretch a quotation.`
const list = g => g.forms.map(f => `- ${f[0]} (${f[1]}): "${f[2]}"\n  Where to look first: ${f[3]}`).join('\n')
return await pipeline(G,
  g => agent(`${rules}\n\n${tools}\n\nThe forms:\n${list(g)}\n\nFor each form search widely (several phrasings in several works, not only the verses named), choose the best quotation, prove it with cq.py check (or by finding it in fos.txt or bm.py's print), and give a second choice where there is one. Answer for every form.`, { label: `find:${g.key}`, phase: 'Find', schema: DEF }),
  (r, g) => r && agent(`${rules}\n\n${tools}\n\nThe forms:\n${list(g)}\n\nAnother reader proposes these definitions:\n${JSON.stringify(r.forms, null, 1)}\n\nTry to refute each one. Open the remark it stands in and read it in full. Is it word for word there? Is it the writer's own view, in general terms, of this very thing? Would a careful Bible reader find it plain and right beside the form's description? If a proposal fails, take the second choice if that one holds, or a better quotation of your own if you can prove it, or answer found false. Return the final answer for every form in the same shape, with the exact quotation, and in "reason" say what you checked.`, { label: `check:${g.key}`, phase: 'Check', schema: DEF }).then(v => ({ key: g.key, first: r.forms, final: v && v.forms }))
)