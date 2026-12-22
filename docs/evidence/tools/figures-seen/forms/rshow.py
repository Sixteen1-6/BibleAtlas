#!/usr/bin/env python3
"""rshow.py ID [ID ...]: for each new form, its staged entry (label, term, about, Bullinger's
definition), the catalogue's notes (Bullinger's section heading, subtitle, samples), and 12 places
of the first words file that uses it, spread through the file, as the readers will see them."""
import json, os, sys
H = os.path.dirname(os.path.abspath(__file__))
W = '/mnt/project-files/bible-atlas/figures/every/work'
ready = {f['id']: f for f in json.load(open(f'{H}/ready-all.json', encoding='utf-8'))['forms']}
inp = {x['id']: x for x in json.load(open(f'{H}/input.json', encoding='utf-8'))}
for i in sys.argv[1:]:
    f, x = ready[i], inp[i]
    print(f'=== {i}  (first used by words-{x["first_file"]:02d}; {x["places"]} places in all)')
    print('label:', f['label']); print('term:', f['term']); print('about:', f['about'])
    if 'defined' in f: print('definition quote:', f['defined']['quote'], '|', f['defined']['at'])
    else: print('definition: none yet (printed page unchecked)')
    print('Bullinger section heading (pass to fos.py sec):', x['heading']); print('subtitle:', x.get('subtitle'))
    nn = x['first_file']
    ps = [json.loads(l) for l in open(f'{W}/words-{nn:02d}.jsonl', encoding='utf-8')]
    ps = [p for p in ps if p['form'] == i]
    step = max(1, len(ps) // 12)
    print(f'{len(ps)} places of this form in words-{nn:02d}; 12 of them:')
    for p in ps[::step][:12]:
        print('  ', p['ref'], '| words:', json.dumps(p['words'], ensure_ascii=False), '| found by:', ','.join(p.get('methods', [])),
              '| only in the Hebrew or Greek' if p.get('hebrew_or_greek_only') else '')
    print()
