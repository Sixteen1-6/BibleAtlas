#!/usr/bin/env python3
"""mk.py <repo>: puts the definitions of defs.json into config/figure-forms.json (forms that lack one; a form not there
yet is named and skipped) and says so in the file's comment."""
import json, os, sys
H = os.path.dirname(os.path.abspath(__file__))
p = f'{sys.argv[1]}/config/figure-forms.json'
t = open(p, encoding='utf-8').read(); F = json.loads(t)
assert json.dumps(F, ensure_ascii=False, indent=2) + '\n' == t
D = json.load(open(f'{H}/defs.json', encoding='utf-8'))
for k, d in D.items():
    f = next((f for f in F['forms'] if f['id'] == k), None)
    if not f: print('not on this tree yet:', k); continue
    assert not f.get('defined'), k
    f['defined'] = d; print('defined', k)
a = 'url the page they are on,'
b = "on, for a set whose writers go book by book, the passage the words stand on, "
i = next(i for i, c in enumerate(F['_comment']) if a in c)
if b not in F['_comment'][i]:
    F['_comment'][i] = F['_comment'][i].replace(a, b + a)
open(p, 'w', encoding='utf-8').write(json.dumps(F, ensure_ascii=False, indent=2) + '\n')
