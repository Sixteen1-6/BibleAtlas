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
for f in meta.json atlas.bin lemmas.json words.json themes.json bsb.txt; do rsync -t "$from/$f" "$to/$f"; done
# Whole books only: the one-chapter files beside them are for the site.
rsync -rt --delete --delete-excluded --include='/*.json' --exclude='*' "$from/text/" "$to/text/"
rsync -rt --delete --include='kjv.txt' --include='asv.txt' --exclude='*' "$from/search/" "$to/search/"
# The places map: its index, the map and the journeys.
mkdir -p "$to/extras/real-map"
for f in real-map.json journeys.json; do rsync -t "$from/extras/$f" "$to/extras/$f"; done
rsync -rt --delete --include='base.json' --include='places.json' --include='shapes.json' --exclude='*' "$from/extras/real-map/" "$to/extras/real-map/"

# What Christian writers wrote is 113 MB of JSON in 2,700 files. Joined into
# packs of about half a megabyte and pressed, it is about a third of that, and
# a verse opens from one to four of them. Done again only when a file changes.
rsync -t "$from/extras/voices.json" "$to/writers.json"
(
  cd "$from/extras/voices"
  packs="$to/writers"
  tmp="$TARGET_TEMP_DIR/writers"
  mkdir -p "$tmp"
  # Name, size and date of each, in the order of the Bible's chapters. The first line is the way of packing.
  { echo "packs 1"; stat -f "%N %z %m" ../../shelf.json; find . -name '*.json' -exec stat -f '%N %z %m' {} + | sed 's|^\./||' | sort -V; } > "$tmp/now"
  if ! cmp -s "$tmp/now" "$tmp/done" || [ ! -f "$packs/index.txt" ]; then
    rm -rf "$packs" "$tmp/lists"
    mkdir -p "$packs" "$tmp/lists"
    # index.txt: each file, its pack, where it starts there and how long it is.
    awk -v lists="$tmp/lists" '
      $1 !~ /^\.\.|^packs$/ { if (at > 0 && at + $2 > 524288) { n++; at = 0 }
      print $1, n + 0, at + 0, $2; print $1 > (lists "/" n + 0); at += $2 }' "$tmp/now" > "$tmp/index.txt"
    ls "$tmp/lists" | xargs -P 8 -I N sh -c 'xargs cat < "$1/N" | /usr/bin/compression_tool -encode -a lzma -o "$2/N"' pack "$tmp/lists" "$packs"
    /usr/bin/compression_tool -encode -a lzma -i ../../shelf.json -o "$packs/shelf"
    # Last, so that a build cut off halfway starts over.
    cp "$tmp/index.txt" "$packs/index.txt"
    cp "$tmp/now" "$tmp/done"
  fi
)
