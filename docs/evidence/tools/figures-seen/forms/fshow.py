#!/usr/bin/env python3
"""fshow.py i j: the new forms i..j-1 (0-based) of input.json, with sample places from the words files.
fshow.py labels: every label now in use or proposed by the catalogue."""
import json, os, sys
H = os.path.dirname(os.path.abspath(__file__))
X = json.load(open(f'{H}/input.json', encoding='utf-8'))
if sys.argv[1] == 'labels':
    print(open(f'{H}/existing.txt', encoding='utf-8').read())
    print('\nCatalogue labels proposed for the new forms (not yet live; each may change):')
    for x in X: print(f'- {x["id"]}: "{x["catalogue_label"]}"')
    sys.exit()
i, j = int(sys.argv[1]), int(sys.argv[2])
for k in range(i, min(j, len(X))):
    x = X[k]
    print(f'===== new form {k}: id "{x["id"]}"')
    if x['bullinger']:
        print(f'  Bullinger section heading: {x["heading"]} (his section begins on p. {x["page"]}; {x["page_note"]})')
        print(f'  read it: python3 -I {H}/fos.py sec "{x["heading"]}" 6000')
    else:
        print(f'  not one of Bullinger\'s figures: the figure catalogue named it "{x["term"]}"; give no quote')
    print(f'  catalogue term: {x["term"]}; catalogue label: "{x["catalogue_label"]}"')
    print(f'  used by {x["places"]} places (from words-{x["first_file"]:02d} on); {x["places_with_2plus_entries"]} of them mark two or more separate entries')
    for s in x['samples']:
        print(f'    {s["ref"]}: marks {json.dumps(s["words"], ensure_ascii=False)}   (search note: {s["note"]})')
