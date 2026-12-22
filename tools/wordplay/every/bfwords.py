#!/usr/bin/env python3
"""bfwords.py <set> ...: the notes of these sets whose Bullinger page is still wanted, and a short list of words to search
the scan for (bfsearch.js) that stand close to all of them. Words already searched are not named again."""
import sys, re, json, collections, os, glob, copy
E = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, E); os.chdir(E)
import bfmap
T = bfmap.TEXT; need = []
for h in sys.argv[1:]:
    for f in sorted(glob.glob(f'h{h}/work/*/checked.json')):
        for n in json.load(open(f))['notes']:
            for c in n['cites']:
                if c['source'] == 'bullinger-fos':
                    w = bfmap.settle(copy.deepcopy(c))
                    if w:
                        p = bfmap.place(c['quote'])
                        if p: need.append((p[0], f'{h} {n["id"]}', bfmap.prove(c['quote']).get('between')))
                        else: print('NOPLACE', h, n['id'], w, '|', c['at'], '|', c['quote'][:160])
print(len(need), 'wanted')
occ = collections.defaultdict(list)
for m in re.finditer(r'[a-z]{4,}', T): occ[m.group()].append(m.start())
done = {f[:-4] for f in os.listdir(E + '/bfscan')}
cov = {}
for w, xs in occ.items():
    if len(xs) > 70 or w in done: continue
    s = {i for i, (p, _, _) in enumerate(need) if any(abs(x - p) < 350 for x in xs)}
    if s: cov[w] = s
got, words = set(), []
while len(got) < len(need) and cov:
    w = max(cov, key=lambda w: len(cov[w] - got) - len(occ[w]) * 0.02)
    new = cov[w] - got
    if not new: break
    got |= new; words.append(w); print(w, len(occ[w]), [(need[i][1], need[i][2]) for i in new])
print(json.dumps(words))
