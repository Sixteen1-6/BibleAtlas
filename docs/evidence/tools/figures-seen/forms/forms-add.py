#!/usr/bin/env python3
"""forms-add.py REPO ID [ID ...]: add new forms from ready-all.json to REPO's config/figure-forms.json
(after the forms already there, in the order given) and their definitions' quote records to
docs/evidence/figures-seen-forms-2026-11-29.json. A form already in the file is left as it is."""
import json, os, sys
H = os.path.dirname(os.path.abspath(__file__))
repo, ids = sys.argv[1], sys.argv[2:]
ready = {f['id']: f for f in json.load(open(f'{H}/ready-all.json', encoding='utf-8'))['forms']}
recs = {r['form']: r for r in json.load(open(f'{H}/evidence-all.json', encoding='utf-8'))}
fp = f'{repo}/config/figure-forms.json'
ff = json.load(open(fp, encoding='utf-8'))
have = {f['id'] for f in ff['forms']}
EV = f'{repo}/docs/evidence/figures-seen-forms-2026-11-29.json'
ev = json.load(open(EV, encoding='utf-8')) if os.path.exists(EV) else {
    'kind': 'figure-quotes',
    '_comment': [
        "Where each definition of a form added for the places seen in the words (config/figures-seen/) was found. Records as in figures-2026-10-21.json; each form's \"defined\" in config/figure-forms.json was read on its \"retrieved\" date.",
        "found_in is the public-domain copy the words were read in, pinned to a commit: Bullinger's Figures of Speech as a UniqueBible module (the local copy read is that commit's blob fa7da80c). context is the copy's text around the quotation, lowercased with punctuation dropped, as the comparison was made.",
        "The page in each definition's \"at\" and \"url\" is the page Bullinger's table of contents gives for the section, where the quote stands near the section's start. For Synathroesmos (436), Prosopographia (446), Apophasis (486) and Metalepsis (609) the table's scan is hard to read; each of those pages agrees with the section's place in the text between the printed pages of the sections before and after it.",
    ],
    'checked': [],
}
in_ev = {r['form'] for r in ev['checked']}
added = []
for i in ids:
    f = ready[i]
    if i in have:
        continue
    ff['forms'].append(f)
    have.add(i)
    added.append(i)
    if 'defined' in f and i not in in_ev:
        r = recs[i]
        assert r['quote'] == f['defined']['quote'], i
        ev['checked'].append(r)
        in_ev.add(i)
with open(fp, 'w', encoding='utf-8') as o:
    o.write(json.dumps(ff, indent=2, ensure_ascii=False) + '\n')
with open(EV, 'w', encoding='utf-8') as o:
    o.write(json.dumps(ev, indent=2, ensure_ascii=False) + '\n')
print('added', added, '; evidence records', len(ev['checked']))
