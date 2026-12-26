#!/bin/sh
# The words of the verses of the day, for the widget and the app: every verse named in
# Daily/daily.json, from the site's own Bible (the BSB), into daily-words.json.
# A psalm's title ("A Psalm of David.") is left off, as the page sets it apart from the
# verse. Nothing else is. The build stops if a verse is missing or empty.
set -eu
from="$SRCROOT/../web/public/data"
list="$SRCROOT/Daily/daily.json"
to="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/daily-words.json"
if [ ! -f "$from/meta.json" ]; then
  echo "error: The Bible data is not built yet. Run 'make data' at the top of the repository first."
  exit 1
fi
mkdir -p "$(dirname "$to")"
new="$TARGET_TEMP_DIR/daily-words.json"
mkdir -p "$TARGET_TEMP_DIR"
# How each verse is set: only the books that are named, one line for each verse with a title.
books="$(/usr/bin/jq -r '[.editions[] | (.lists[][][]), .ordinary[][] | split(".")[0]] | unique[]' "$list")"
for b in $books; do
  /usr/bin/jq -c --arg b "$b" '.lines // {} | to_entries[] | . as $v | [.value[] | select(.[1] % 8 == 5)] | select(length > 0)
    | {key: "\($b).\($v.key)", value: ([$v.value[] | select(.[1] % 8 != 5)][0][0] // error("\($b).\($v.key) is a title only"))}' "$from/text/$b.json"
done | /usr/bin/jq -s 'from_entries' > "$new.titles"
if ! /usr/bin/jq -c -n --slurpfile meta "$from/meta.json" --slurpfile list "$list" --slurpfile titles "$new.titles" --rawfile bsb "$from/bsb.txt" '
  ($bsb | split("\n")) as $lines
  | ($meta[0].books | map({key: .osis, value: .}) | from_entries) as $books
  | [$list[0].editions[] | (.lists[][][]), .ordinary[][]] | unique
  | map(. as $id | split(".") as $p | $books[$p[0]] as $b | ($p[1] | tonumber) as $c | ($p[2] | split("-") | map(tonumber)) as $v
      | if $b == null or $c < 1 or $c > ($b.chapters | length) or $v[0] < 1 or $v[-1] > $b.chapters[$c - 1] then error("There is no \($id)") else . end
      | ($b.start + ($b.chapters[:$c - 1] | add // 0)) as $at
      | [range($v[0]; $v[-1] + 1) | $lines[$at + . - 1][($titles[0]["\($p[0]).\($c).\(.)"] // 0):] | gsub("^\\s+|\\s+$"; "") | if . == "" then error("\($id) has no words") else . end]
      | {key: $id, value: ["\(if $p[0] == "Ps" then "Psalm" else $b.name end) \($c):\($v | map(tostring) | join("–"))", join(" ")]})
  | from_entries' > "$new"; then
  echo "error: The verses of the day in Daily/daily.json do not all have words in web/public/data/bsb.txt."
  exit 1
fi
rm -f "$new.titles"
cmp -s "$new" "$to" || cp "$new" "$to"
