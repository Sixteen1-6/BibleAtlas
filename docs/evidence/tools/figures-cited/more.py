#!/usr/bin/env python3
"""more.py HNN <note-id> <cite number> [CHARS]         the source's own words around a cite's quotation, CHARS each way (default 2500)
more.py HNN <note-id> <cite number> check "<quote>"   is this quotation word for word in the same copy? ("..." between parts in order is allowed)"""
import sys
a = sys.argv[1:]; sys.argv = ['pack.py', a[0], '/dev/null', '99999']
import json, os, io, contextlib
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'pack.py')).read().split('forms = {f[')[0]
exec(src)
D = json.load(open(f'{H}/{a[0]}/insert/notes.json')); ev = json.load(open(f'{H}/{a[0]}/insert/' + D['evidence']))['checked']
def find(url, quote, on):
    """as pack.py finds it, one piece at a time, so that a look-up needs little memory: first the pieces that hold the quotation's
    longest plain words, then, if none has it, every piece"""
    r = raw(url); parts = [norm(p)[0] for p in re.split(r'\s*(?:\.\.\.|…|\. \. \.)\s*', quote) if norm(p)[0]]
    ws = sorted(re.findall(r'[A-Za-z]{5,}', quote), key=len, reverse=True)[:3]
    for some in (True, False):
        hits = []
        for lab, t in r:
            if some and not all(w in t for w in ws): continue
            n, m = norm(t); at, a0 = 0, None
            for p in parts:
                i = n.find(p, at)
                if i < 0: break
                a0 = i if a0 is None else a0; at = i + len(p)
            else: hits.append((lab, t, m[a0], m[at - 1]))
        if hits: return hits
    return hits
n = next(n for b, ns in D['files'].items() for n in ns if n['id'] == a[1]); c = n['cites'][int(a[2])]
r = next(x for x in ev if x.get('note') == a[1] and x['source'] == c['source'] and x['on'] == c['on'] and x['quote'] == c['quote'])
if r['found_in'] not in MAP: sys.exit(f"no copy here; it was read on the web at {r['found_in']}")
if len(a) > 4 and a[3] == 'check':
    h = find(r['found_in'], a[4], c['on']); print('VERBATIM' if h else 'NOT FOUND word for word', len(a[4]), 'characters')
    for x in h[:3]: print(x[0][:80], '|', window(*x[1:], 120, 120))
else:
    k = int(a[3]) if len(a) > 3 else 2500; tag = c['on'].split(' ')[-1].split('-')[0]
    h = find(r['found_in'], c['quote'], c['on']); x = next((x for x in h if tag in x[0]), h[0]); print(x[0][:80]); print(window(*x[1:], k, k))
