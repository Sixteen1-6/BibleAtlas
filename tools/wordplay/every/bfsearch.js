export const meta = {
  name: 'bullinger-pages',
  description: 'Search the 1898 scan of Figures of Speech for common words and record which page each match is on',
  phases: [{ title: 'Search' }],
}
const E = '/tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad/wp/every'
const Q = args.words
const N = 7
const groups = []
for (let i = 0; i < Q.length; i += N) groups.push(Q.slice(i, i + N))
const SCHEMA = { type: 'object', properties: { done: { type: 'array', items: { type: 'object', properties: { word: { type: 'string' }, matches: { type: 'integer' }, placed: { type: 'integer' }, note: { type: 'string' } }, required: ['word', 'matches', 'placed'] } }, refused: { type: 'array', items: { type: 'string' } } }, required: ['done', 'refused'] }
const out = await parallel(groups.map((g, i) => () => agent(`E. W. Bullinger's Figures of Speech Used in the Bible (1898, public domain) is scanned at archive.org (item figuresofspeechu00bull). Its search page says on which page of the scan a word stands. Your job: run one search for each word below and record every match, so that other readers can prove the printed page of a passage without searching again.

Words: ${g.join(', ')}

For each word, one WebFetch of
https://ia600409.us.archive.org/fulltext/inside.php?item_id=figuresofspeechu00bull&doc=figuresofspeechu00bull&path=/13/items/figuresofspeechu00bull&q=<word>
with this prompt: "This is JSON with a list of matches. For EVERY match, in order, give one line: the page number in its par[0].page, then a tab, then 8 to 14 consecutive words copied exactly from its text around the {{{marked}}} word (drop the braces; no ellipsis; keep the spelling as it is). Skip nothing and add nothing else."
If the answer stops before the last match, fetch the same address once more and ask for the rest, naming the last page you have.
Write the lines (page, a real tab character, words) to ${E}/bfscan/<word>.tsv, exactly as given, then run
python3 -I ${E}/bfload.py ${E}/bfscan/<word>.tsv "<word>"
which prints how many lines it could place in the local copy. Never invent or repair a line, and never guess a page.

The fetch budget is shared (400 an hour, one call refills every 9 seconds), and a refusal says not to keep retrying. So when a call is refused for the budget, leave that word and go on to the next; after the last word wait five minutes once (sleep 300), try each refused word one more time, and then stop: name the words still refused in refused. Any other error twice for the same word: leave the word out and name it in refused.
Return, for each word, how many matches the search gave and how many lines were placed.`, { label: `search ${i + 1}`, phase: 'Search', schema: SCHEMA, effort: 'low' })))
return out