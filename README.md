<div align="center">

# Bible Atlas

**Every cross-reference in the Bible on one map, with the original Hebrew, Aramaic and Greek under every verse, and a source for every fact.**

[**Open the live atlas**](https://everyversemap.com/) · [What it does](#what-it-does) · [Run it yourself](#quick-start) · [How it is built](#how-it-is-built) · [Ideas](IDEAS.md)

[![Live demo](https://img.shields.io/badge/live-demo-f5c26b?style=flat-square)](https://everyversemap.com/)
[![CI](https://github.com/Sixteen1-6/BibleAtlas/actions/workflows/ci.yml/badge.svg)](https://github.com/Sixteen1-6/BibleAtlas/actions/workflows/ci.yml)
[![Deploy](https://github.com/Sixteen1-6/BibleAtlas/actions/workflows/pages.yml/badge.svg)](https://github.com/Sixteen1-6/BibleAtlas/actions/workflows/pages.yml)
![Rust](https://img.shields.io/badge/engine-Rust%20%E2%86%92%20WebAssembly-b7410e?style=flat-square)
![WebGL2](https://img.shields.io/badge/render-WebGL2-45cdad?style=flat-square)
[![License: MIT](https://img.shields.io/badge/code-MIT-8a7fff?style=flat-square)](LICENSE)

![The map stepping through Genesis 3:15, Psalm 22:1, Isaiah 53:5, John 3:16, Revelation 21:4 and more, each verse lighting up its cross-references](docs/tour.gif)

**344,799** cross-references · **31,102** verses · **66** books · **3** original languages · **192** data checks · engine in **61 KB** of WebAssembly

</div>

## Start here

Every view is a link, so these open straight to the story:

| | |
| --- | --- |
| [Isaiah 53:5](https://everyversemap.com/#v=Isa.53.5) | "By His stripes we are healed", and 1 Peter 2:24, which quotes it |
| [Psalm 22:1](https://everyversemap.com/#v=Ps.22.1) | "My God, my God, why have You forsaken me?", cried from the cross in Mark 15:34 and Matthew 27:46 |
| [Genesis 3:15 to Revelation 12:9](https://everyversemap.com/#p=Gen.3.15~Rev.12.9&tab=paths) | The chain of cross-references from the first promise to the ancient serpent's defeat |
| [Agape](https://everyversemap.com/#w=G0026&tab=word) | The Greek word for love: what it means, its grammar and every place it appears |
| [The Lamb](https://everyversemap.com/#t=lamb&tab=themes) | One theme traced through specific Hebrew and Greek words, from Abel's flock to the throne |
| [Daniel 7:13](https://everyversemap.com/#v=Dan.7.13) | "One like the Son of Man", and Jesus taking up those words in Matthew 26:64 |

<table>
  <tr>
    <td width="50%"><img src="docs/map.png" alt="Isaiah 53:5 selected on the dark spectrum map with its Hebrew text"></td>
    <td width="50%"><img src="docs/light.png" alt="John 3:16 in the warm paper reading theme with the Greek under each verse"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Night sky.</b> Isaiah 53:5 and its links, each arc colored by where it starts.</sub></td>
    <td align="center"><sub><b>Paper.</b> John 3:16 in the light reading theme, Greek under every verse.</sub></td>
  </tr>
  <tr>
    <td><img src="docs/word-study.png" alt="Word study for the Hebrew word karah, to pierce, from Psalm 22:16"></td>
    <td><img src="docs/path.png" alt="Connection path from Genesis 3:15 through John 8:44 to Revelation 12:9"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Word study.</b> כָּרָה, "to pierce", from Psalm 22:16, with its meaning and every occurrence.</sub></td>
    <td align="center"><sub><b>Connection paths.</b> Genesis 3:15 to Revelation 12:9 by way of John 8:44.</sub></td>
  </tr>
  <tr>
    <td><img src="docs/themes.png" alt="The Lamb theme lighting up the map"></td>
    <td><img src="docs/wheel.png" alt="The wheel view: 66 books on a circle joined by ribbons"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Themes.</b> The Lamb, traced word by word from Genesis to Revelation.</sub></td>
    <td align="center"><sub><b>Wheel.</b> The 66 books on a circle, ribbons sized by how many references join them.</sub></td>
  </tr>
</table>

## What it does

- Arc map. All 344,799 OpenBible.info cross-references drawn at once with WebGL2. Overlapping arcs add their light together and are tone-mapped like an HDR photo, so dense regions glow instead of washing out. Three color modes: Spectrum (a rainbow from Genesis to Revelation, by where each arc starts), Reach (same book, near to far, Old Testament to New Testament) and Genre (law, history, prophets, gospels, letters and so on). Light, dark or system theme.
- Wheel. The 66 books on a circle with ribbons sized by how many references join each pair.
- Reader. English (BSB; the NET Bible, read live from its publisher, with links to its translators' notes at Study; or ESV with your API key when you run it yourself) with the original text under each verse, inline or word by word.
- Color pairs. In word-by-word mode each Hebrew, Aramaic or Greek word (down to its prefixes and suffixes) shares a color with the BSB words it became, and a "word for word" line shows the same glosses in the original order, so you can watch the translator reorder and fill in. Gray words have no partner. Tap a word to follow it through the verse.
- Word study. Tap any Hebrew, Aramaic or Greek word: root, transliteration, meaning in this verse, grammar in plain English, the lexicon definition, where it appears across the 66 books, and every occurrence.
- Manuscript evidence. Words where Greek editions or Hebrew manuscripts differ are marked, with which editions have them. Psalm 22:16, for example, shows the Dead Sea Scroll reading next to the Leningrad Codex.
- Why connected. For any two linked verses in the same language, the roots they share are highlighted.
- Themes. 163 themes in 10 groups, from Lamb, Light and Shepherd to Passover, Sabbath rest and Widows and orphans. Each traces specific Hebrew and Greek words, so every lit verse can be checked. Nine broad words (Son, King, Father, Servant, The word, The name, Jerusalem and Zion, Seven, Forty) show only at Study; Seven and Forty leave out a number inside a larger count.
  - A verse's themes. Pick a verse with the Themes tab open and it stays open, showing the verse's own themes, each with the BSB words that carry it ("Lamb: the lamb"). A word that is a close relative of a theme's word, from a reviewed list (config/theme-related.json), shows that theme labelled as a related word: Genesis 2:2 shows "Sabbath rest, a related word: rested" (שָׁבַת, from which שַׁבָּת Sabbath comes), without adding the verse to the theme. A verse with neither shows, dashed and labelled, the themes its strongest links lead to: of its 10 strongest links with 3 or more votes, 2 must carry the theme, or one link with 10 or more, never a theme of more than 500 verses or one whose left-out sense is in the verse. Otherwise one quiet line, and nothing in the reader.
  - Often linked with. Themes whose verses the cross-references join far more often than chance: 15 or more links between them, at least twice what chance would give for themes of their size, counted over every pair of verses joined by a link with 3 or more votes.
- Connection paths. The chain of cross-references between any two verses, found by the Rust engine in a few milliseconds.
- Most connected verses, by PageRank over the reference graph.
- Search by reference ("jn 3:16"), English phrase, Strong's number or transliteration ("agape", "ruach").
- Every view is a link (`#v=Isa.53.5`, `#w=G0026`, `#p=Gen.3.15~Rev.12.9`).

## Quick start

Needs git, Rust (stable, 1.88 or later) and Node 20.19+ or 22.12+. On Windows, run everything inside WSL.

```bash
rustup target add wasm32-unknown-unknown
make all        # fetch sources, build and verify data, build the engine and the site
make dev        # http://localhost:5173
```

`make all` takes a few minutes the first time (mostly compiling Rust and installing npm packages). Steps can also be run one at a time: `make fetch`, `make build-data`, `make verify`, `make wasm`, `make web`.

### ESV (optional)

1. Create an API application at https://api.esv.org/
2. `cp web/.env.example web/.env` and put the key in it.
3. Restart `make dev`, then switch the translation toggle to ESV.

The key stays on the server. The proxy in `server/esv.mjs` requests one chapter at a time and never holds more than 500 verses, which keeps the app inside Crossway's free, non-commercial terms. Search, the map and the word links always use the BSB, which is public domain. Storing the full ESV needs a license from Crossway.

### Production

```bash
make web
ESV_API_KEY=... make serve     # http://localhost:8080, serves web/dist and /api/esv
```

### GitHub Pages

Every push to `main` builds the data, the engine and the site and publishes it to GitHub Pages (`.github/workflows/pages.yml`). Pages has no server, so that copy is built with `VITE_ESV=off` and hides the ESV toggle. Everything else works the same, because the BSB and all the data are public. To publish your own fork, open Settings, then Pages, and set the source to GitHub Actions.

### Insights and the public counts

Insights, beside the other settings, shows a reader their own time and most-opened verses. That history is kept in their browser and never sent. With a counts server, it also shows everyone's totals: a small Cloudflare Worker in `server/counts` that adds up how often things are opened, with no accounts, no names and never what someone typed. `server/counts/README.md` says what it counts and how to run it. A site built without `VITE_COUNTS` has only the reader's own side.

## How it is built

```
sources.json (pinned commits)
      |  atlas fetch: sparse git checkout, SHA-256 recorded in data/raw/manifest.lock.json
      v
data/raw/  OpenBible.info cross-references, BSB, STEPBible TAHOT, TAGNT, TBESH, TBESG, Clear Bible BSB alignments,
           Easton's and Smith's Bible Dictionaries (CCEL's editions, kept in NEUU's Bible Dictionary Dataset), and the other sources in sources.json
      |  atlas build (Rust, about 2.5 s): verifies hashes, parses, maps everything to one verse numbering
      v
web/public/data/
      atlas.bin        binary container: graph, PageRank, word index, search index (8.4 MB)
      start.bin, roots.bin, english.bin
                       what the browser needs of atlas.bin, packed smaller: the map's, the word study's and search's parts
      text/<Book>/     English and original words, one file a chapter, loaded on demand
      layers/, extras/<id>/ch/, extras/notes/<Book>/
                       notes and panels' data, one small file for each chapter or stretch of notes
      <file>.json      the same as whole books and whole sets, for the checks and the MCP server; the pages do not fetch them
      lex/<n>.json     lexicon definitions, loaded on demand
      shelf.json       the Sources shelf: every work the app uses or cites, its license, where to read or find it
      dict/<id>/       Easton's and Smith's Bible Dictionaries, one file per letter, loaded on demand
      meta.json        counts, sources and commits, read first on every visit
      files.json       the checksum of every file
      |  atlas verify: 192 checks
      v
web/  Preact + TypeScript
      WebGL2 arc field + SVG overlay
      Web Worker running atlas-core compiled to WebAssembly (61 KB)
```

### The data model

The data is stored like a code-intelligence index. Every verse has a dense integer ID (Genesis 1:1 is 0). Every word is addressed by verse ID and position. Every Hebrew, Aramaic or Greek root has an ID, like a symbol. From there:

- Cross-references are a CSR adjacency (compressed sparse rows), sorted strongest first, so "what does this verse link to" is an array slice.
- An inverted index maps each root to every place it occurs, so "find every use of this word" is also an array slice, like "find references" in an editor.
- English search uses the same kind of index over BSB words.

`atlas.bin` is a container of named, 8-byte-aligned typed arrays (`crates/atlas-core/src/container.rs`). The Rust engine reads it as it is. The browser gets the same arrays in three smaller packed files (`crates/atlas-cli/src/packed.rs`), so a visit downloads only the parts its first screen needs; `atlas verify` unpacks them and checks that they equal `atlas.bin`.

### Crates

| Crate | Role |
| --- | --- |
| `atlas-core` | `no_std` engine: canon and book names, versification, container format, CSR graph, PageRank, Dijkstra connection paths, neighborhoods, reference parsing |
| `atlas-cli` | the `atlas` command: fetch, build, verify, query, themes-review |
| `atlas-wasm` | `atlas-core` as WebAssembly with a small C-style API (no wasm-bindgen) |

### Measured performance

| | |
| --- | --- |
| Full data build | 2.3 to 2.5 s |
| Engine load in the browser (all 344,799 links) | 35 ms |
| Connection path, Genesis 3:15 to Revelation 12:9 | under 1 ms |
| Random path between any two verses | about 6 ms on average |
| App JavaScript | 85 KB (32 KB gzipped) |

The arc field redraws only when you pan, zoom or change the vote filter. Hovering and selecting only redraw the highlight.

## Query from the terminal

```bash
cargo run --release -p atlas-cli -- query xref "Isa 53:5"
cargo run --release -p atlas-cli -- query path "Gen 3:15" "Rev 12:9"
cargo run --release -p atlas-cli -- query near "Ps 23:1"
cargo run --release -p atlas-cli -- query word G0026
```

To review themes before they ship, `themes-review` prints each theme's Hebrew and Greek words with their glosses, the senses left out, its size in each testament, its key verses and six sample verses, each with the BSB words the theme's word became (`--group <id>` or `--theme <id>` to narrow it):

```bash
cargo run --release -p atlas-cli -- themes-review --group nature
```

## Ask from an assistant

[mcp/](mcp/README.md) is a read-only MCP server, so an assistant such as Claude can look up verses, cross-references, original words, people, places, journeys, quotations, parallel passages, themes and subjects, and search the text, each with its source. It runs on your own computer, and can be hosted on Cloudflare.

## How it is checked

`atlas build` refuses to run if any source file no longer matches its recorded SHA-256. `atlas verify` then checks the output, including:

- every output file matches the checksum in `files.json`
- 31,102 verses, 1,189 chapters, every cross-reference points at a real verse
- every root index points at a word that really has that root (sampled)
- Genesis 1:1 begins בראשית and has 7 Hebrew words; John 3:16 begins Οὕτως; John 1:1 uses λόγος three times
- Daniel 2:5 is Aramaic and Daniel 1:1 is Hebrew
- the Greek at 2 Corinthians 13:14 sits under the English verse that translates it
- every verse has original-language words, and no source row was left unmapped

The build is deterministic: the same inputs always give the same build id. CI (`.github/workflows/ci.yml`) runs lint, unit tests, the full data build, verification and the site build.

## What the map shows

A cross-reference means readers judged two passages to be related, and the vote count shows how many agreed. The map shows how densely these books, written over many centuries, refer to one another. It shows connections, not proof, and every connection can be traced to its source in the Sources tab.

## Ideas for later

See [IDEAS.md](IDEAS.md).

## License

Code: MIT, see LICENSE. Data: see NOTICE.md (CC BY 4.0 and public domain sources; the ESV is not stored).
