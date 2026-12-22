# Bible Atlas for iPhone

A native SwiftUI app over the site's own data. Reading, search, links, places and journeys, original words, themes, the Christian writers, the notes on a verse and "Your own audio" work with no connection. What the site has and the app has not yet (figures of speech, structure, patterns, what was seen, tours, grammar, asking a question, the Peshitta) opens on the site itself at the same verse, from More.

Tap a verse and the bar is about that verse: Read, Links, Places, Writers, Words, More. Only what the verse has is there. Every screen has one shape: a picture above, a card with large keys under the thumb, the bar below. The levels are the site's (`web/src/depth.ts`) and start at Simple; Study adds Words and journeys, Deep adds Writers. A deeper part asked for by name in More opens for that verse only: the level changes nowhere but at its own switch.

More is a list of what else the verse has: its strongest links in the Bible as whole lines, then the rest by group, its themes, and one quiet row for what the next level adds, which unfolds in place on that verse only. A page can go deeper than the level too, and only that page does (`PageDepth`). Where no note leads to another passage, the verse's strongest link stands there in its own words, so More never opens empty. The level's own switch is one tap away in the quiet line at its foot, which holds still while the list changes.

## Run it

1. `make data` at the top of the repository. The app copies what it needs from `web/public/data` when it is built; no data is committed here.
2. Open `ios/BibleAtlas.xcodeproj` in Xcode 16 or later and press Run, or:
   `xcodebuild -project ios/BibleAtlas.xcodeproj -scheme BibleAtlas -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath ios/build test`
3. For a real iPhone, sign in under Xcode, Settings, Accounts, and put your team id in `ios/Signing.local.xcconfig` (see `Signing.xcconfig`). That file is never committed.

## Where things are

- `BibleAtlas/Data`: `Atlas` maps `atlas.bin` and mirrors `web/src/data/atlas.ts`; `TextStore` reads a book's original words.
- `BibleAtlas/App`: `AppModel` is where the reader is: the place, the verse in focus, its tab, the level and the way back. The verse in focus and the way back are kept when iOS closes the app. `RootView` puts the page, the verse's screens and the bar together.
- `BibleAtlas/Read`: the page, the book picker, a word and a theme (the steps inside Words and More), Settings and its Sources, the site at a verse.
- `BibleAtlas/Verse`: the bar of a tapped verse (`VerseBar`) and a screen for each of its keys. `Card.swift` holds the shape they share.
  - Links: `LinksMap` draws the site's arcs. The glow of every strong link behind them is a picture, `LinksGlow.heic`; when the links in the data change a test fails, and `scripts/glow.swift` draws it again.
  - Places: `PlaceMap` draws the site's own map data. A place is never shown as surer than the data says it is, and a journey's line to or from an uncertain one is dashed.
  - Writers: the notes the site shows, in the same words and order. They open only after the two-page commentary notice (`CommentaryNotice`), as on the site; anything else that is commentary, links to it included, must go behind it too.
- `BibleAtlas/Notes`: the notes on a verse. `VerseNotes` lists them in the site's order; a note is a line under a verse, or nothing, and a page (`VerseNote`, in `Note.swift`). `MoreFinder` asks them all before More opens.
  - The pages and what they lead to are the cases of `VerseStep` (`VerseSheet.swift`), so that Back is always at the foot, above the bar, a swipe from the edge goes back too, and a verse opened from a page leads back to that page. Add a case for a new page rather than a link with a page inside it.
  - A page that is gone back to is as it was left (`LeftPages.swift`): its scroll view has `keepsPlace()`, and what the reader opens or picks on it is `@Stays` rather than `@State`.
  - What people wrote about the Bible stays behind the commentary notice: a note's own page shows the site's closed words (`AfterNotice`), with the key to the notice at its foot by the thumb (`noteFoot`).
  - `PageNotes` holds what the page itself shows of them: the Layers mark on a verse, and under a chapter's title when it happened and whether it is an alphabet poem or partly in Aramaic.
- `BibleAtlas/Search`: the site's search (`web/src/data/search.ts`, `fold.ts`) in Swift, tested against it.
- `BibleAtlas/Audio`: "Your own audio". `AudioShelf` is where a voice for everyone would plug in; none is included.

`scripts/copy-data.sh` puts the data in the app. The writers' notes, the study notes, customs, dictionaries and layers are thousands of small files: `scripts/pack.sh` joins them into pressed packs there (the writers' 113 MB down to 32), which takes a few seconds the first time.

These tests hold the app to the site's own code on every verse or chapter, by a file of fixtures each. When the data or the part of the site named here changes, make the file again: `node ios/scripts/<name>-fixtures.mjs <a TypeScript 5 package folder>` (search needs no TypeScript, but cargo).

| Fixtures | Tests | The site's code |
| --- | --- | --- |
| `search` | `SearchTests` | `web/src/data/search.ts`, `fold.ts`, `refs.rs` |
| `writers` | `WritersTests` | `web/src/ui/extras/voices` |
| `bible-notes` | `BibleNotesTests` | `web/src/ui/extras/quotes`, `prophecies`, `parallels`, `web/src/ui/mapKinds.ts` |
| `notes-words` | `NotesWordsTests` | the extras for Aramaic, wordplay, two readings and people |
| `layers` | `LayersTests` | `web/src/ui/Layers.tsx`, "Often asked", "Hard passages" |
| `study` | `StudyTests` | the extras for study notes, customs and the old dictionaries, `web/src/ui/Dictionary.tsx` |
| `when` | `WhenTests` | `web/src/ui/ChapterWhen.tsx`, `web/src/data/eras.ts` |

Those tests hold the words. `NotePagesTests` puts the pages of the same fixtures on the screen and holds them to showing those words at each level, nothing of a deeper one, and no commentary before the notice; a new page of commentary needs a verse to be tried on there.

To open a debug build at a verse: launch it with `-debugVerse 26136 -debugTab links -depth deep` (a verse is its number from 0 for Genesis 1:1), and `-placesStop 9` for a stop of its journey.

New Swift files are picked up by themselves: the project uses folders that stay in step with the disk.

## Rules that bind here too

The ESV and the NET are never in the app or kept by it. No recording ships with it. Nothing opens empty, and nothing deeper than the reader's level shows before it is asked for. Credits name the original source: every work in the app is in `UsedSources` (`SettingsScreen.swift`), with the credit from `meta.json`.
