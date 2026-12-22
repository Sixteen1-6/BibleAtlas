#!/bin/sh
# Put the site's own data in the app: the same files `make data` builds for
# everyversemap.com, never a second copy in the repository.
set -eu
from="$SRCROOT/../web/public/data"
to="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/data"
if [ ! -f "$from/meta.json" ]; then
  echo "error: The Bible data is not built yet. Run 'make data' at the top of the repository first."
  exit 1
fi
mkdir -p "$to/text" "$to/search"
for f in meta.json atlas.bin lemmas.json words.json themes.json bsb.txt eras.json; do rsync -t "$from/$f" "$to/$f"; done
# Whole books only: the one-chapter files beside them are for the site.
rsync -rt --delete --delete-excluded --include='/*.json' --exclude='*' "$from/text/" "$to/text/"
rsync -rt --delete --include='kjv.txt' --include='asv.txt' --exclude='*' "$from/search/" "$to/search/"
# The places map: its index, the map and the journeys.
mkdir -p "$to/extras/real-map"
for f in real-map.json journeys.json; do rsync -t "$from/extras/$f" "$to/extras/$f"; done
rsync -rt --delete --include='base.json' --include='places.json' --include='shapes.json' --exclude='*' "$from/extras/real-map/" "$to/extras/real-map/"

# The notes. Where the Bible points to itself: about half a megabyte in all.
for n in quotes prophecies parallels; do
  rsync -t "$from/extras/$n.json" "$to/extras/$n.json"
  rsync -rt --delete "$from/extras/$n/" "$to/extras/$n/"
done
# A verse's words and people. The notes on plays on words are the site's Layers
# with only what their page shows: 6 MB down to about half of one.
mkdir -p "$to/extras/aramaic" "$to/extras/readings" "$to/extras/wordplay"
for f in aramaic.json aramaic/deep.json readings.json readings/notes.json people.json wordplay.json; do rsync -t "$from/extras/$f" "$to/extras/$f"; done
plays="$to/extras/wordplay/notes.json"
if [ ! -f "$plays" ] || [ "$from/layers.json" -nt "$plays" ] || [ "$SRCROOT/scripts/copy-data.sh" -nt "$plays" ]; then
  /usr/bin/jq -c '[.[] | select(.draft | not) | {v, layers: [.layers[] | select(.kind == "wordplay" or .kind == "name meaning") | select(.draft | not) | {kind, strength, words, text, evidence}]} | select(.layers | length > 0)]' "$from/layers.json" > "$plays.new"
  mv "$plays.new" "$plays"
fi
# Often asked, and the passages people find hard.
mkdir -p "$to/extras/hard-verses"
for f in hard-verses.json hard-verses/cards.json; do rsync -t "$from/extras/$f" "$to/extras/$f"; done
# Which verses have study notes, customs of Bible times and dictionary entries.
for f in notes.json customs.json dictionary.json; do rsync -t "$from/extras/$f" "$to/extras/$f"; done

# The rest is thousands of small files. pack.sh joins them into packs of about half
# a megabyte and presses them, and a page opens from one to four packs.
pack() { "$SRCROOT/scripts/pack.sh" "$1" "$to/$2" "$TARGET_TEMP_DIR/$2"; }
# Layers of meaning, and the list of the passages that have them: 6 MB down to 0.9.
(cd "$from" && { echo layers-index.json; find layers -name '*.json'; }) | pack "$from" layers
(cd "$from" && find extras/notes -mindepth 2 -name '*.json') | pack "$from" study/notes
(cd "$from" && find extras/customs/ch -name '*.json') | pack "$from" study/customs
# An entry is in the file of its first two letters; the files of one letter hold the same entries again.
(cd "$from" && find extras/dictionary dict/easton dict/smith -name '*.json' ! -path 'dict/*/?.json') | pack "$from" study/dictionary
# What Christian writers wrote: 113 MB down to about a third.
rsync -t "$from/extras/voices.json" "$to/writers.json"
(cd "$from/extras/voices" && find . -name '*.json' | sed 's|^\./||') | pack "$from/extras/voices" writers
# The site's Sources shelf, beside them.
if [ ! -f "$to/writers/shelf" ] || [ "$from/shelf.json" -nt "$to/writers/shelf" ]; then
  /usr/bin/compression_tool -encode -a lzma -i "$from/shelf.json" -o "$to/writers/shelf"
fi
