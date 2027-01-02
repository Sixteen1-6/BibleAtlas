# Bible Atlas for iPhone

A native SwiftUI app over the site's own data. Reading, search, Ask the Bible, links and why they are linked, places and journeys, original words and their studies, themes, tours, the wheel, the Christian writers, every note on a verse and "Your own audio" work with no connection. Other translations are on the site only, which More opens at the same verse.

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
  - Share: `SharePicture` draws a verse as a picture in the site's three sizes and words (`web/src/ui/share.ts`), with the links map's own arcs and glow turned on their side; `ShareSheet` shows it. Without the photos line in `Info.plist` iOS leaves Save Image out of its share sheet.
  - Places: `PlaceMap` draws the site's own map data. A place is never shown as surer than the data says it is, and a journey's line to or from an uncertain one is dashed.
  - Writers: the notes the site shows, in the same words and order. They open only after the two-page commentary notice (`CommentaryNotice`), as on the site; anything else that is commentary, links to it included, must go behind it too.
- `BibleAtlas/Notes`: the notes on a verse. `VerseNotes` lists them in the site's order; a note is a line under a verse, or nothing, and a page (`VerseNote`, in `Note.swift`). `MoreFinder` asks them all before More opens.
  - The pages and what they lead to are the cases of `VerseStep` (`VerseSheet.swift`), so that Back is always at the foot, above the bar, a swipe from the edge goes back too, and a verse opened from a page leads back to that page. Add a case for a new page rather than a link with a page inside it.
  - A page that is gone back to is as it was left (`LeftPages.swift`): its scroll view has `keepsPlace()`, and what the reader opens or picks on it is `@Stays` rather than `@State`. A long list also keeps the row that was followed (`LeftPage.row`) and opens at it. The pages belong to the key of the bar they were opened under (`Way.tab`), and tapping a verse on the page starts afresh.
  - What people wrote about the Bible stays behind the commentary notice: a note's own page shows the site's closed words (`AfterNotice`), with the key to the notice at its foot by the thumb (`noteFoot`).
  - `PageNotes` holds what the page itself shows of them: the Layers mark on a verse, and under a chapter's title when it happened and whether it is an alphabet poem or partly in Aramaic, and at Deep its choice of words. More than one such line is folded behind one, which opens `ChapterNotesPage`.
  - The notes of Deep (figures, structure, patterns, what was seen, word choice, the Syriac) share `DeepPage`, `DeepParts` and `DeepSky`.
- `BibleAtlas/Words`: a word's whole study (`WordStudyPage`, reached from Words and from any note that names a word), why two verses are linked and the chains of links between two (`LinkPages`, `RoadPages`, from the card on Links, from Study on). `WordStudy`, `SharedWords` and `Roads` hold what they say, without a screen; `Roads` is the site's own engine (`atlas-core`) in Swift.
- `BibleAtlas/Search`: the site's search (`web/src/data/search.ts`, `fold.ts`) in Swift, tested against it. A verse followed from it leads back to the results or the answer as they were left (`LeftSearch`).
- `BibleAtlas/Ask`: Ask the Bible (`web/src/ui/ask`) in Swift. Search shows what a question opens; a verse's own line is `AskNote`; `AskNaves` names the Nave's subjects of a verse, headings only. `AskTables.swift` is made from the site's word lists: after they change, run `node ios/scripts/ask-tables.mjs`. Words with a slip in them are also asked with the slip put right, which the site does not do (`AskIndex.again`).
- `BibleAtlas/Around`: what is not about one verse, all reached from Explore in the "..." menu: the guided tours, the most connected verses and the wheel of books. A tour is kept by its stop's verse, so it carries on after the app was closed and after the tours change.
- `Daily`: the verse of the day, shared by the app and the widget. `DailyCalendar` says which days have verses of their own, `DailyVerse` picks the day's verse from the date and the phone's region alone, `DailyCard` draws it whole at every size. `daily.json` holds only references, in an order settled so that no verse comes back within a year; `scripts/daily-words.sh` takes their words from `web/public/data/bsb.txt` at each build. New verses go in a new edition that starts on a coming January 1, so that no earlier day changes, and `DailyTests` holds the rest.
- `BibleAtlasWidget`: the widget for the Home Screen and the Lock Screen, a target of its own (`com.everyversemap.app.daily`, `WidgetInfo.plist`) inside the app. Its version numbers must equal the app's. A tap sends `bibleatlas://verse/John.3.16` to `AppModel.arrive(at:)` (`FromWidget.swift`).
- `BibleAtlas/Guide`: "Show me around". When the app gains a feature, add a stop in `GuideStops.swift`. Its picture is the app itself, made smaller, behind the same commentary notice. It has highlights and notes of its own (`GuideStage.kept`): views take the store from `app.mine`, never `MineStore.shared`, or the picture would touch the reader's.
- `BibleAtlas/Mine`: what is the reader's own: highlights, notes and verses learned by heart, as on the site (`web/src/data/mine.ts`, `web/src/ui/mine`). The pen beside a tapped verse's name opens the colors and the keys to a note and to memorizing (`MarkRow`); the "..." menu says how many verses are ready to practice and lists it all (`MineList`). Several verses in a row can be learned as one (`Passage`, kept under the site's range names, "Ps.23.1-Ps.23.6"): "Add more verses" on the practice page shows the chapter to choose from (`ChoosePassage`), then all of them are on the page together, with words hidden across all of them.
  - `MineStore` keeps it in one file on the phone, `Application Support/Mine/mine.json`, with the site's own three lists in it. A file that cannot be read is put aside, never written over, and the list goes on offering to save it. The page reads only `colors` and `written` there, so that a letter typed in a note draws no verse again. Nothing is sent anywhere.
  - "Save a copy" is the site's own text with one line under it that holds everything, colors and days too. The app brings back its own copies and the site's (`MineCopy`). The site cannot bring one back yet.
- `BibleAtlas/Insights`: Insights, in Settings, as on the site (`web/src/data/insights.ts`, `web/src/ui/insights`).
  - Yours: `Insights` counts the time here and what was opened, in one file on the phone, `Application Support/Insights/insights.json`, under the site's names for things. It is never sent, and nothing typed is in it. `Watch` tells it what happens from the app's own state, so a new screen needs no line of its own unless it is one of these: a new case of `Sheet`, `VerseStep` or `Around.Screen` (the compiler asks), or something else worth a name (`app.used("share")`). The clock runs while the app is on the screen, and stops after ten minutes with nothing opened and the page not moved.
  - Everyone: the site's totals from the counts server (`server/counts`), asked for when that side is opened. The app adds nothing to them: while it is on one phone, its counts would be one person's.
  - The names of features and buttons are the site's own lists, put in the app at each build. Names only the app has are in `InsightNames.own`.
- `BibleAtlas/Aloud`: memorizing out loud, all of it with what iOS has built in. `ReadToMe` reads a verse or a passage a phrase at a time and waits while it is said back, on the practice page ("Hear it") and hands-free over the verses being learned (`HandsFreePage`), where it goes on with the phone locked and never uses the microphone. `SayIt` lights up each word as it is heard ("Say it") and, once every word is hidden, whispers the next one after a pause.
  - It never grades: `HeardWords` forgives a mishearing, a name most of all, and only the reader says whether they had it.
  - The reader may go back and say a part again; `HeardWords` takes that as another pass over the same words. Only the verse's last word, or "I said it", ends it early, and never while they still speak. Being cut off (a call, another app, headphones put away) leaves the verse as it was and asks nothing. Other voices in the room do not keep it listening, and it never listens for more than a minute and three seconds a word.
  - A paused practice does not stop "Play Listen"; one that reads or listens does.
  - Hearing is Apple's `SpeechTranscriber`, which works on the phone itself and needs iOS 26; where it is missing "Say it" is not shown. Nothing said is sent or kept. iOS may fetch its English file once.
  - A practice borrows the sound (`SoundTurn.borrow`): the chapters or Listen are paused, keep their bar and place, and have the lock screen and the headphones' button back after it.
  - In the simulator the mouth and the ear are always silent stand-ins, so nothing is heard from or by the computer; `-debugAround practice -debugVerse 26136 -debugSaid "For God|so loved"` shows it. The real ones run only on an iPhone.
- `BibleAtlas/Audio`: "Your own audio". `AudioShelf` is where a voice for everyone would plug in; none is included.
- `BibleAtlas/Listen`: "Listen", talks and other recordings from a folder the reader chooses, one at a time. See below.

## The photo widget

The reader chooses a folder of photos once, under "Photo widget" in the "..." menu. A second widget then shows one photo over all of it, another one each hour.

- `BibleAtlas/Photos`: `PhotoAlbum` copies the photos and follows the folder each time the app comes to the front, the way Listen does and with the same code (`ListenFolder`). The folder is only ever read. `PhotoScreen` is its page.
- `PhotoShare`: what the app and the widget share. `PhotoShelf` is the list and where the copies are, `PhotoPlan` the order, `PhotoPicture` makes pictures small, `PhotoCard` draws the widget. The app writes, the widget only reads.
- `BibleAtlasWidget` holds both widgets in one extension (`AtlasWidgets`). A widget's `kind` must never change: iOS takes one with another `kind` off the Home Screen.

The copies are in an App Group, `group.com.everyversemap.app` (`AppGroup.entitlements`), which a free Apple team may use. Nothing else of the app's is in it. They open while the phone is locked, once it was unlocked after it started. They are never put in Apple Photos, are not in backups, and nothing is sent.

The order is settled by the app and worked out from the hour, so every size shows the same photo and the widget remembers nothing. Every photo has its hour before any comes again; when the folder changes, those already seen in the round wait for the next one. iOS decides when a widget is drawn, so the change may come some minutes late.

A widget gets about 30 MB of memory. So no copy has more dots than the largest widget (a small JPEG is copied as it is), each picture is opened only when it is drawn and cut to the widget's shape without being enlarged, and a timeline has four hours in it. `PhotoTests` draw their own pictures. Never put a real photo, or a photo's name, in this repository.

## Listen

The reader chooses a folder once. The app copies its recordings to `Application Support/Listen`, since a folder in iCloud may not open while the phone is locked, and follows the folder each time it comes to the front and while Listen plays. The folder is only ever read. `ListenKept` holds what is remembered and every decision, `ListenFolder` the copying, `Listen` the player. It needs neither the Bible's text nor a window.

The chapters (`Player`) and Listen are two players. `SoundTurn` says which one has the sound, the lock screen and the headphones; the other is paused, and only one bar shows.

"Play Listen" (`PlayListen`) is an action in Shortcuts. It goes on where the reader stopped, or plays another recording when that one was finished. A recording whose copy is missing or does not open makes way for another. If something else is playing, it does nothing. To have it start when headphones connect:

1. Open Bible Atlas, choose "Listen" in the "..." menu, and choose the folder.
2. In Shortcuts, open Automation, add one for Bluetooth, choose the headphones, and choose "Run Immediately".
3. Give it one action, "Play Listen" from Bible Atlas. If it does not start with the phone locked, look for "Allow Running When Locked" in the shortcut's Privacy settings.

`ListenTests` hold the player still and use silence. Whether iOS lets the action start with the app closed and the phone locked, only a real iPhone can show.

`scripts/copy-data.sh` puts the data in the app. The writers' notes, the study notes, customs, dictionaries, layers and word studies are thousands of small files: `scripts/pack.sh` joins them into pressed packs there (the writers' 113 MB down to 32), which takes a few seconds the first time. How Ask tells one question from another (`meaning.json`, `model.bin`) is made by the site's own prebuild, or by `scripts/ask-meaning.mjs` where that has not run, which needs Node and about 40 seconds the first time.

These tests hold the app to the site's own code on every verse or chapter, by a file of fixtures each. When the data or the part of the site named here changes, make the file again: `node ios/scripts/<name>-fixtures.mjs <a TypeScript 5 package folder>` (search needs no TypeScript, but cargo).

| Fixtures | Tests | The site's code |
| --- | --- | --- |
| `search` | `SearchTests` | `web/src/data/search.ts`, `fold.ts`, `refs.rs` |
| `writers` | `WritersTests` | `web/src/ui/extras/voices` |
| `bible-notes` | `BibleNotesTests` | `web/src/ui/extras/quotes`, `prophecies`, `parallels`, `web/src/ui/mapKinds.ts` |
| `notes-words` | `NotesWordsTests` | the extras for Aramaic, wordplay, two readings and people |
| `layers` | `LayersTests` | `web/src/ui/Layers.tsx`, "Often asked", "Hard passages" |
| `study` | `StudyTests` | the extras for study notes, customs and the old dictionaries, `web/src/ui/Dictionary.tsx` |
| `word-study` | `WordStudyTests` | `web/src/ui/WordStudy.tsx`, `WordWorld.tsx`, `WordSky.tsx`, `WhyLinked.tsx`, `Roads.tsx`, and the engine's wasm from `make wasm` |
| `ask` | `AskTests` | `web/src/ui/ask`; it also takes the folder of `meaning.json` and `model.bin` |
| `around` | `AroundTests` | `web/src/data/tours.ts`, `web/src/ui/Explore.tsx`, `Wheel.tsx`, `WheelCards.tsx` |
| `deep` | `DeepTests` | the extras for figures, structure, patterns, what was seen, grammar and the Peshitta |
| `when` | `WhenTests` | `web/src/ui/ChapterWhen.tsx`, `web/src/data/eras.ts` |
| `mine` | `MineTests` | `web/src/data/mine.ts`, `web/src/ui/mine` |
| `insights` | `InsightsTests` | `server/counts/worker.mjs`, whose answer the app reads (needs Node 22.5 or later, no TypeScript) |

Those tests hold the words. `NotePagesTests` puts the pages of the same fixtures on the screen and holds them to showing those words at each level, nothing of a deeper one, and no commentary before the notice; a new page of commentary needs a verse to be tried on there.

To open a debug build at a verse: launch it with `-debugVerse 26136 -debugTab links -depth deep` (a verse is its number from 0 for Genesis 1:1), and `-placesStop 9` for a stop of its journey. `-debugAround tour`, `wheel`, `hubs`, `daily`, `explore` or `guide` opens one of those, with `-debugTour psalm-22 -debugStep 3`, `-debugBook 22` or `-debugStop links`.

New Swift files are picked up by themselves: the project uses folders that stay in step with the disk.

## Rules that bind here too

The ESV and the NET are never in the app or kept by it. No recording ships with it. Nothing opens empty, and nothing deeper than the reader's level shows before it is asked for. Credits name the original source: every work in the app is in `UsedSources` (`SettingsScreen.swift`), with the credit from `meta.json`.
