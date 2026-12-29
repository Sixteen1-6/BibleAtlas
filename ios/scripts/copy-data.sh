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
for f in meta.json atlas.bin lemmas.json words.json themes.json bsb.txt eras.json tours.json; do rsync -t "$from/$f" "$to/$f"; done
# What Insights calls each feature and button, as the site does.
/usr/bin/jq -cn --slurpfile f "$SRCROOT/../web/src/data/features.json" --slurpfile k "$SRCROOT/../web/src/ui/insights/buttons.json" \
  '{features: $f[0], buttons: ($k[0] | map({key: .[0], value: .[1]}) | from_entries)}' > "$to/insights.json"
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
# Each word's meanings, forms, family and use outside the Bible: 13.4 MB down to 2.3.
(cd "$from" && { echo lxx.json; find forms lex world -name '*.json'; }) | pack "$from" study/words
# What Christian writers wrote: 113 MB down to about a third.
rsync -t "$from/extras/voices.json" "$to/writers.json"
(cd "$from/extras/voices" && find . -name '*.json' | sed 's|^\./||') | pack "$from/extras/voices" writers
# The site's Sources shelf, beside them.
if [ ! -f "$to/writers/shelf" ] || [ "$from/shelf.json" -nt "$to/writers/shelf" ]; then
  /usr/bin/compression_tool -encode -a lzma -i "$from/shelf.json" -o "$to/writers/shelf"
fi

# Ask the Bible: its questions, answers and subjects, 6 MB of JSON in 1,950 files,
# and Nave's subjects verse by verse.
(cd "$from/ask" && find index.json also.json signals.json q topics -name '*.json') | pack "$from/ask" ask
(cd "$from/naves" && ls *.json) | pack "$from/naves" naves
# What matches a question to its answer. `npm run build` in web/ makes the two files;
# where that has not been run, ask-meaning.mjs makes the same ones here, in about a minute.
learned="$from/ask"
if [ ! -f "$learned/meaning.json" ] || [ ! -f "$learned/model.bin" ]; then
  learned="$TARGET_TEMP_DIR/ask-meaning"
  node="$(PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/.volta/bin" command -v node || true)"
  if [ -z "$node" ]; then
    echo "error: Ask the Bible needs web/public/data/ask/meaning.json and model.bin. Run 'npm run build' in web/ first, or install Node."
    exit 1
  fi
  "$node" "$SRCROOT/scripts/ask-meaning.mjs" "$learned"
fi
for f in meaning.json model.bin; do
  packed="$to/ask/${f%%.*}"
  if [ -f "$learned/$f" ] && { [ ! -f "$packed" ] || [ "$learned/$f" -nt "$packed" ]; }; then
    /usr/bin/compression_tool -encode -a lzma -i "$learned/$f" -o "$packed"
  fi
done

# The notes at Deep: 40 MB of JSON in 2,900 small files, 7 MB in the app.
# figures/ch and figures-seen/ch are what the site's own pages read; the larger
# parts beside them hold the same notes over again.
deep() {
  name="$1"
  shift
  (cd "$from/extras" && find "$@" -name '*.json') | pack "$from/extras" "deep/$name"
}
deep figures figures.json figures/ch
deep seen figures-seen.json figures-seen/ch
deep built structure.json structure patterns.json patterns
deep grammar grammar.json grammar
deep peshitta peshitta.json peshitta/ch
