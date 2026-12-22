# Bible Atlas MCP

Lets an assistant that speaks the Model Context Protocol (Claude Code, Claude Desktop and others) look things up in Bible Atlas. It only reads: no tool changes anything. It runs on your own computer, opens no port and does not go online. It is not hosted anywhere, and Shubhanshu decides whether it ever is.

| Tool | What it gives |
| --- | --- |
| `verses` | A verse, passage or chapter in the Berean Standard Bible |
| `cross_references` | The passages linked to a verse, strongest first, with readers' votes |
| `original_words` | A verse word by word in Hebrew, Aramaic or Greek: sound, meaning, grammar, root, Strong's number and the BSB's words for it |
| `word_study` | One original word: Strong's entry, Abbott-Smith's for Greek, and where it is used |
| `themes` | All themes, one theme's words and verses, or the themes in a verse |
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
- **Commentary**: study notes, Layers, figures, the Christian writers and the old dictionaries. On the site these open only after a notice that they are not God's Word, and there is no such notice here.
- **Ask the Bible.** `search` matches words. It does not answer questions.
- **The Hebrew definitions the site shows.** They come from STEPBible's TBESH file, which is CC BY 4.0 but says of its definitions: "Permission should be gained from Online Bible before these are applied in any project." Strong's dictionary (1890) is given instead. The one-word meanings in the same file are STEPBible's own and are used.
- **The themes' one-line descriptions**, which name no outside source.

`src/files.ts` lists the only files the server can open, and `src/sources.ts` stops it from starting if one of its sources is not public domain, CC BY or CC BY-SA.

The word links between the BSB and the original words slip by a word or two in some verses. Where a check of the meanings shows that, the BSB's words are left out and the answer says so.

## How it is built

The lookups, search and themes are the site's own code in `web/src/data`, bundled by `build.mjs`, so the two always agree. `make mcp` also runs the tests, which start the built server and call it as a client would.
