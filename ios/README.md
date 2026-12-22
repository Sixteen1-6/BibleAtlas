# Bible Atlas for iPhone

A native SwiftUI app over the site's own data. Reading, search, links, original words, themes and "Your own audio" work with no connection. Everything deeper opens the site itself at the same verse, one tap away, so its rules (the commentary notice, credits, depth levels) hold without being written twice.

## Run it

1. `make data` at the top of the repository. The app copies what it needs from `web/public/data` when it is built; no data is committed here.
2. Open `ios/BibleAtlas.xcodeproj` in Xcode 16 or later and press Run, or:
   `xcodebuild -project ios/BibleAtlas.xcodeproj -scheme BibleAtlas -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath ios/build test`
3. For a real iPhone, sign in under Xcode, Settings, Accounts, and put your team id in `ios/Signing.local.xcconfig` (see `Signing.xcconfig`). That file is never committed.

## Where things are

- `BibleAtlas/Data`: `Atlas` maps `atlas.bin` and mirrors `web/src/data/atlas.ts`; `TextStore` reads a book's original words.
- `BibleAtlas/Read`: the page, the book picker, a verse's sheet, a word, a theme, the site at a verse.
- `BibleAtlas/Search`: the site's search (`web/src/data/search.ts`, `fold.ts`) in Swift, tested against it.
- `BibleAtlas/Audio`: "Your own audio". `AudioShelf` is where a voice for everyone would plug in; none is included.

New Swift files are picked up by themselves: the project uses folders that stay in step with the disk.

## Rules that bind here too

The ESV and the NET are never in the app or kept by it. No recording ships with it. Nothing opens empty. Credits name the original source.
