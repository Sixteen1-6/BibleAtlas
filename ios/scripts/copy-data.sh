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
