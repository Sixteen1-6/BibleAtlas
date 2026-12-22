#!/usr/bin/env python3
"""mk_left.py <SET> <hNN>:<n>[@<verse>],... [<hNN>:...]   puts leads held back from earlier sets (for want of a page, or
because the figure stands in another verse) into a set of their own, hSET/batches.json, 8 to a batch. @ gives the verse
the lead moves to."""
import json, os, sys
H = os.path.dirname(os.path.abspath(__file__))
SET, want = sys.argv[1], sys.argv[2:]
out = []
for w in want:
    h, ns = w.split(':', 1)
    B = {c['n']: c for b in json.load(open(f'{H}/h{h}/batches.json')) for c in b['cands']}
    for x in ns.split(','):
        n, _, at = x.partition('@')
        c = dict(B[int(n)])
        c['n'] = int(n) + (int(h[:2]) * 1000 if int(n) < 1000 else 0)
        c['from'] = f'h{h} n {n}'
        if at:
            c['ref'] = c['verse'] = at.replace('_', ' ')
        out.append(c)
os.makedirs(f'{H}/h{SET}/work', exist_ok=True)
json.dump([{'key': f'h{SET}-{i // 8:02d}', 'cands': out[i:i + 8]} for i in range(0, len(out), 8)], open(f'{H}/h{SET}/batches.json', 'w'), ensure_ascii=False, indent=1)
if not os.path.exists(f'{H}/h{SET}/forms.json'):
    json.dump({'forms': []}, open(f'{H}/h{SET}/forms.json', 'w'))
print(len(out), 'leads in', (len(out) + 7) // 8, 'batches')
