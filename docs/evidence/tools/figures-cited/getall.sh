cd "$CITED_DIR/dl"
n=0; grep -v -e biblehub -e newadvent urls.txt | while read -r u; do h=$(printf %s "$u" | md5sum | cut -c1-12); [ -s "f/$h" ] || curl -sf --retry 4 -o "f/$h" "$u" || echo "fail $u" >&2; printf '%s\t%s\n' "$h" "$u"; done > map.tsv
