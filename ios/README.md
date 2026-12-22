# Bible Atlas for iPhone

A native SwiftUI app over the site's own data. Reading, search, links, places and journeys, original words, themes, the Christian writers and "Your own audio" work with no connection. What is not in the app (study notes and more) opens on the site itself at the same verse, from More.

Tap a verse and the bar is about that verse: Read, Links, Places, Writers, Words, More. Only what the verse has is there. Every screen has one shape: a picture above, a card with large keys under the thumb, the bar below. The levels are the site's (`web/src/depth.ts`) and start at Simple; Study adds Words and journeys, Deep adds Writers. A deeper part asked for by name in More opens for that verse only: the level changes nowhere but at its own switch.

## Run it

1. `make data` at the top of the repository. The app copies what it needs from `web/public/data` when it is built; no data is committed here.
2. Open `ios/BibleAtlas.xcodeproj` in Xcode 16 or later and press Run, or:
   `xcodebuild -project ios/BibleAtlas.xcodeproj -scheme BibleAtlas -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath ios/build test`
3. For a real iPhone, sign in under Xcode, Settings, Accounts, and put your team id in `ios/Signing.local.xcconfig` (see `Signing.xcconfig`). That file is never committed.

## Where things are

- `BibleAtlas/Data`: `Atlas` maps `atlas.bin` and mirrors `web/src/data/atlas.ts`; `TextStore` reads a book's original words.
- `BibleAtlas/App`: `AppModel` is where the reader is: the place, the verse in focus, its tab, the level and the way back. The verse in focus and the way back are kept when iOS closes the app. `RootView` puts the page, the verse's screens and the bar together.
- `BibleAtlas/Read`: the page, the book picker, a word and a theme (the steps inside Words and More, `VerseSteps`), Settings and its Sources, the site at a verse.
- `BibleAtlas/Verse`: the bar of a tapped verse (`VerseBar`) and a screen for each of its keys. `Card.swift` holds the shape they share.
  - Links: `LinksMap` draws the site's arcs. The glow of every strong link behind them is a picture, `LinksGlow.heic`; when the links in the data change a test fails, and `scripts/glow.swift` draws it again.
  - Places: `PlaceMap` draws the site's own map data. A place is never shown as surer than the data says it is, and a journey's line to or from an uncertain one is dashed.
  - Writers: the notes the site shows, in the same words and order. They open only after the two-page commentary notice (`CommentaryNotice`), as on the site; anything else that is commentary, links to it included, must go behind it too.
- `BibleAtlas/Search`: the site's search (`web/src/data/search.ts`, `fold.ts`) in Swift, tested against it.
- `BibleAtlas/Audio`: "Your own audio". `AudioShelf` is where a voice for everyone would plug in; none is included.

`scripts/copy-data.sh` puts the data in the app. The writers' notes are packed there, 113 MB down to 32, which takes a few seconds the first time.

`WritersTests` holds every verse's notes to the site's own code by `writers-fixtures.json`. When the writers' data or `web/src/ui/extras/voices` changes, make it again: `node ios/scripts/writers-fixtures.mjs <a TypeScript 5 package folder>`.

To open a debug build at a verse: launch it with `-debugVerse 26136 -debugTab links -depth deep` (a verse is its number from 0 for Genesis 1:1), and `-placesStop 9` for a stop of its journey.

New Swift files are picked up by themselves: the project uses folders that stay in step with the disk.

## Rules that bind here too

The ESV and the NET are never in the app or kept by it. No recording ships with it. Nothing opens empty, and nothing deeper than the reader's level shows before it is asked for. Credits name the original source: every work in the app is in `UsedSources` (`SettingsScreen.swift`), with the credit from `meta.json`.
