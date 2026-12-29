# Bible Atlas MCP

Lets an assistant that speaks the Model Context Protocol (Claude Code, Claude Desktop and others) look things up in Bible Atlas. It only reads: no tool changes anything. It runs on your own computer, where it opens no port and does not go online, or on Cloudflare ("Hosting it" below).

| Tool | What it gives |
| --- | --- |
| `overview` | Start here for a passage: its text and, in a line each, everything below that it has, with the tool for more |
| `verses` | A verse, passage or chapter in the Berean Standard Bible, or the KJV or ASV, with the verses around it if wanted |
| `cross_references` | The passages linked to a verse, strongest first, with readers' votes |
| `connections` | Chains of cross-references that join two verses |
| `quotations_and_parallels` | The Old Testament quoted in the New, what the New Testament itself calls fulfilled, and passages told more than once |
| `manuscript_differences` | Where old copies and translations differ, from the BSB's footnotes. Those the site cannot take apart are given as printed |
| `people` | A person's family, places and verses, or everyone a passage names |
| `places` | Where a place was, how sure that is, its events, people and verses, or every place a passage names |
| `journeys` | 11 journeys stop by stop, and 5 guided tours verse by verse |
| `original_words` | A verse word by word in Hebrew, Aramaic or Greek: sound, meaning, grammar, root, Strong's number and the BSB's words for it. The Syriac New Testament too, if asked |
| `word_study` | One original word: Strong's entry, Abbott-Smith's for Greek, its forms, its family and where it is used |
| `themes` | All themes, one theme's words and verses, or the themes in a verse |
| `topics` | Verses by subject in Nave's Topical Bible, or the subjects of a passage |
| `search` | Verses by their words, even half remembered, misspelled or in King James wording |
| `sources` | Every work used, its maker, license, credit and exact copy |

Every answer ends with its sources and their licenses.

## Set it up

It needs Node 22.12 or later. From the root of the repository:

```
make data wasm mcp
```

`make data` downloads and builds the Bible data, so skip `data wasm` if you have already built the site. Then add it to Claude Code, with the full path to your copy:

```
claude mcp add --transport stdio --scope user bible-atlas -- node /full/path/to/BibleAtlas/mcp/dist/bible-atlas-mcp.mjs
```

For Claude Desktop, add this to its configuration file (Settings, Developer, Edit Config) and restart it:

```json
{ "mcpServers": { "bible-atlas": { "command": "node", "args": ["/full/path/to/BibleAtlas/mcp/dist/bible-atlas-mcp.mjs"] } } }
```

The server reads `web/public/data`. To read built data kept elsewhere, add `--data <folder>`.

## What it leaves out, and why

- **The ESV and the NET.** Neither is in the build, and the server never goes online for them.
- **Commentary**: study notes, Layers, figures, the Christian writers and the old dictionaries. On the site these open only after a notice that they are not God's Word, and there is no such notice here. For the same reason the prophecies that only Christian writers link to a fulfilment are left out: the file that lists them is read, but only the pairs the New Testament itself calls fulfilled are given.
- **Ask the Bible.** `search` matches words. It does not answer questions. `topics` reads Nave's index of subjects, which the build keeps in Ask's folder, and nothing else there.
- **The Hebrew definitions the site shows.** They come from STEPBible's TBESH file, which is CC BY 4.0 but says of its definitions: "Permission should be gained from Online Bible before these are applied in any project." Strong's dictionary (1890) is given instead. The one-word meanings in the same file are STEPBible's own and are used.
- **The Septuagint's Greek for each Hebrew word**, because it is not settled whether that data came from a source limited to non-commercial use.
- **The themes' one-line descriptions**, which name no outside source.

`src/open.ts` lists the only files the server can open, and `src/sources.ts` stops it from starting if one of its sources is not public domain, CC BY or CC BY-SA.

People, places and events come from data others compiled. The answers say how sure each site is, that the years follow one traditional reckoning, and that a verse is listed only where the BSB uses the name.

The word links between the BSB and the original words slip by a word or two in some verses. Where a check of the meanings shows that, the BSB's words are left out and the answer says so.

## How it is built

The lookups, search and themes are the site's own code in `web/src/data`, bundled by `build.mjs`, so the two always agree. The build also writes `dist/search-index.json`, so the first search does not wait while three Bibles are indexed. Keep it beside the server; without it, or with other data, the server makes the index itself on the first search.

`make mcp` also runs the tests, which start the built server and call it as a client would.

## Hosting it

Shubhanshu asked on 2026-12-29 to "host the mcp on cloudflare". The hosted server is the same code and gives the same answers, at `https://mcp.everyversemap.com/mcp` once it is switched on. Then nothing needs installing: in Claude, add that address as a custom connector, or

```
claude mcp add --transport http --scope user bible-atlas https://mcp.everyversemap.com/mcp
```

**Switching it on.** `.github/workflows/host-mcp.yml` builds, tests and publishes it after each change to `main`, and does nothing until the repository has the secret `CLOUDFLARE_API_TOKEN`, made in Cloudflare from the "Edit Cloudflare Workers" template for the one account and zone that hold everyversemap.com. `npx wrangler delete` in `mcp/` takes it down.

**Who can use it.** Anyone with the address, with no account: it holds only open data and changes nothing. One address may ask 300 times a minute, a request may be 64 KB and a batch 10 requests. Only the server's own errors are logged, never who asked or what.

**How it fits.** `src/hosted.ts` answers requests and `src/hosted-files.ts` stands in for `files.ts` and `ready.ts`. The files most answers need are packed into the server and read while it starts. The chapters and shards are static files beside it that only the server can open, read again for each call, because everything at once would not fit in the 128 MB Cloudflare allows. `wrangler.jsonc` holds the settings.

**The plan.** Measured in Cloudflare's runtime on a cloud container on 2026-12-29: most calls take 2 to 6 ms of processor time, a person or a word about 15, a search 15 to 60, and the first search with a misspelled word about 220. The free plan allows 10 ms a request, so longer ones may be cut off there. The Workers Paid plan ($5 a month for the account) allows them all. Shubhanshu chose it on 2026-12-29, and `wrangler.jsonc` needs it.

`npx wrangler dev` in `mcp/` runs it on your own computer after `make mcp`, whose tests put it through the same tests as the local server and a few of its own.
