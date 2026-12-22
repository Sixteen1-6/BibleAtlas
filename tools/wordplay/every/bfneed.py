#!/usr/bin/env python3
"""bfneed.py: the passages of Bullinger whose printed page is still wanted (asked of bfpage.py, or cited with page 0 in a
checked or drafted note), with a few exact words to search the scan for. One passage per printed gap is enough when a page
is proved by its neighbours, so run it again after each round."""
import glob, json, os, re, sys
H = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, H)
import bfmap, bfpage
want = {}
for l in open(f'{H}/bfwanted.jsonl'):
    want.setdefault(json.loads(l)['words'], 'asked')
for f in glob.glob(f'{H}/h*/work/*/checked.json') + glob.glob(f'{H}/h*/work/*/notes.json') + glob.glob(f'{H}/h*/work/*/held.json'):
    try:
        d = json.load(open(f))
    except ValueError:
        continue
    for n in (d.get('notes') if isinstance(d, dict) else d) or []:
        for c in n.get('cites', []):
            if c.get('source') == 'bullinger-fos' and re.search(r'/page/(0|PAGE)/', c.get('url') or ''):
                want[c['quote']] = n.get('id')
out, lost = [], []
for q, who in want.items():
    m = bfmap.prove(q)
    if m.get('page'):
        continue
    p = bfmap.place(q)
    if not p:
        lost.append((q, who))
        continue
    out.append((p[0], q, who, m['between']))
out.sort()
seen = -1
for at, q, who, b in out:
    if at == seen:
        continue
    seen = at
    print(json.dumps({'words': q[:400], 'for': who, 'between': b}, ensure_ascii=False))
print(len(out), 'wanted;', len(lost), 'not found once in the local copy', file=sys.stderr)
for x in lost: print('  lost:', x[0][:120], '|', x[1], file=sys.stderr)
