#!/bin/sh
# Join small files of the site's data into packs of about half a megabyte and
# press them, the way copy-data.sh packs the writers' notes. index.txt says,
# for each file, its pack, where it starts there and how long it is.
# Done again only when a file changes.
#   pack.sh <folder of the files> <folder for the packs> <folder to work in>
# The names of the files, one on a line and relative to their folder, come on standard input.
set -eu
from="$1"
packs="$2"
tmp="$3"
mkdir -p "$tmp"
cd "$from"
# Name, size and date of each. The first line is the way of packing.
{ echo "packs 1"; sort -V | tr '\n' '\0' | xargs -0 stat -f '%N %z %m'; } > "$tmp/now"
if cmp -s "$tmp/now" "$tmp/done" && [ -f "$packs/index.txt" ]; then exit 0; fi
rm -rf "$packs" "$tmp/lists"
mkdir -p "$packs" "$tmp/lists"
awk -v lists="$tmp/lists" '
  $1 != "packs" { if (at > 0 && at + $2 > 524288) { n++; at = 0 }
  print $1, n + 0, at + 0, $2; print $1 > (lists "/" n + 0); at += $2 }' "$tmp/now" > "$tmp/index.txt"
ls "$tmp/lists" | xargs -P 8 -I N sh -c 'xargs cat < "$1/N" | /usr/bin/compression_tool -encode -a lzma -o "$2/N"' pack "$tmp/lists" "$packs"
# Last, so that a build cut off halfway starts over.
cp "$tmp/index.txt" "$packs/index.txt"
cp "$tmp/now" "$tmp/done"
