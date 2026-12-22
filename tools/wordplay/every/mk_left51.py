#!/usr/bin/env python3
"""mk_left51.py: puts the finished notes that waited for Bullinger's printed page (leftover.json) into a set of their
own, h51b, so assemble_every.py can take them as a last part. Nothing in a note is changed: the page is filled in by
bfmap.settle() when it is proved, and a note whose page is still unknown is held again."""
import json, os
H = os.path.dirname(os.path.abspath(__file__))
L = json.load(open(f'{H}/leftover.json'))
sets = {}
for x in L:
    sets.setdefault(x['set'], []).append(x['note'])
batches, keys = [], []
for i, (s, ids) in enumerate(sorted(sets.items())):
    got = {'draft': {}, 'checked': {}}
    for d in sorted(os.listdir(f'{H}/h{s}/work')):
        for f in got:
            p = f'{H}/h{s}/work/{d}/{f}.json'
            if os.path.exists(p):
                got[f].update({n['id']: n for n in json.load(open(p))['notes']})
    k = f'h51b-{i:02d}'
    missing = [n for n in ids if n not in got['checked']]
    assert not missing, (s, missing)
    os.makedirs(f'{H}/h51b/work/{k}', exist_ok=True)
    for f in got:
        json.dump({'notes': [got[f][n] for n in ids if n in got[f]]}, open(f'{H}/h51b/work/{k}/{f}.json', 'w'), ensure_ascii=False, indent=1)
    batches.append({'key': k, 'from': f'h{s}', 'cands': [{'note': n} for n in ids]}); keys.append(k)
    print(k, s, len(ids))
json.dump(batches, open(f'{H}/h51b/batches.json', 'w'), indent=1)
json.dump(keys, open(f'{H}/h51b/files-ok.json', 'w'))
json.dump([], open(f'{H}/h51b/runs.json', 'w'))
json.dump({'forms': []}, open(f'{H}/h51b/forms.json', 'w'))
