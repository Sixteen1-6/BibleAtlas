#!/usr/bin/env python3
"""ship_facts.py <ship out dir> <hNN dirs,comma separated>: the counts a hand-off's README states, from its own files."""
import collections, json, os, sys
out, hs = sys.argv[1], sys.argv[2].split(',')
HERE = os.path.dirname(os.path.abspath(__file__))
C = collections.Counter
r = json.load(open(f'{out}/report.json'))
for p, a in r['assembler'].items():
    print(p, a['counts']['notes'], 'notes;', len(a['unfinished']), 'unfinished;', {k: len(a[k]) for k in ('dropped_cites', 'held', 'needs_writer', 'duplicates', 'renamed')})
    for k in ('dropped_cites', 'held', 'needs_writer', 'duplicates', 'renamed'):
        for x in a[k]:
            print('   ', k, json.dumps(x, ensure_ascii=False)[:400])
n = json.load(open(f'{out}/insert/notes.json'))
N = [x for v in n['files'].values() for x in v]
print(len(N), 'notes', dict(C(x['kind'] for x in N)), dict(C(x['form'] for x in N)))
print('strength', dict(C(x['strength'] for x in N)))
print('cites', C(c['source'] for x in N for c in x['cites']).most_common())
print('books', len(n['files']), {k: len(v) for k, v in n['files'].items()}, 'forms added', [f['id'] for f in n['forms']])
print('single writer', C(tuple(sorted({c['source'] for c in x['cites']})) for x in N if x['strength'] == 'some interpreters').most_common())
print('a cite under another verse heading:', sum(any(c['on'] != x['ref'] for c in x['cites']) for x in N))
ev = json.load(open(f"{out}/insert/{n['evidence']}"))
print('evidence', n['evidence'], len(ev['checked']), dict(C('web: ' + e['found_in'].split('/')[2] if 'github' not in e['found_in'] else 'github' for e in ev['checked'])))
print({k: r[k] for k in ('base', 'before', 'after', 'tests', 'poetry', 'changed_files', 'patch_mismatches', 'insert_mismatches')})
cand = kept = 0
for h in hs:
    b = json.load(open(f'{HERE}/h{h}/batches.json'))
    done = sum(len(x.get('items') or x.get('cands') or x.get('ns') or []) for x in b)
    print(h, 'batches', len(b), 'keys', list(b[0].keys()), 'items', done)
    s = f'{HERE}/h{h}/skipped-bsb.json'
    if os.path.exists(s):
        d = json.load(open(s)); print('  set aside', len(d), str(d[:1] if isinstance(d, list) else list(d.items())[:1])[:300])
