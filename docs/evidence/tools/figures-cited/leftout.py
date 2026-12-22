#!/usr/bin/env python3
"""leftout.py NOTES.json: every cite whose verse is one of the writers' leave-outs in config/voices/ (or whose words overlap one)."""
import glob, json, re, sys
sys.path.insert(0, __file__.rsplit('/', 1)[0])
import os; R = os.environ.get('BIBLEATLAS_REPO', '.') + '/'
n1 = lambda t: re.sub(r'[^a-z0-9 ]', '', re.sub(r'\s+', ' ', t.lower()))
ex = [(f.rsplit('/', 1)[1][:-5], x) for f in glob.glob(R + 'config/voices/*.json') for x in (json.load(open(f)).get('exclude') or []) if isinstance(x, dict)]
SRC = {'barnes-nt': 'barnes', 'calvin-commentaries': 'calvin', 'henry-complete': 'henry', 'jfb': 'jfb', 'keil-delitzsch': 'keil|kad|delitzsch', 'luther': 'luther'}
D = json.load(open(sys.argv[1])); k = 0
def rng(r):
    m = re.match(r'(.+?) (\d+)(?::(\d+)(?:-(\d+))?)?', r)
    return (m[1], int(m[2]), int(m[3] or 0), int(m[4] or m[3] or 999)) if m else None
for ns in D['files'].values():
    for n in ns:
        for i, c in enumerate(n['cites']):
            for v, x in ex:
                if not re.search(SRC[v], c['source']): continue
                a, b = rng(c['on']), rng(x['on'])
                same = a and b and a[:2] == b[:2] and a[2] <= b[3] and b[2] <= a[3]
                over = n1(x['words']) in n1(c['quote'])
                if same or over: k += 1; print('WORDS OVERLAP' if over else 'same verse', n['id'], i, c['source'], c['on'], '| left out:', x['on'], x['words'][:90], '|', x['reason'], '| scope', x['scope'], '| cite:', c['quote'][:120])
print(k, 'cites on a left-out verse')
