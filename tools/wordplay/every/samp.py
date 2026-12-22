#!/usr/bin/env python3
"""samp.py <set> <start> <step>: prints every step-th checked note of a set, for a read by eye."""
import json,glob,collections,sys,os
E=os.path.dirname(os.path.abspath(__file__)); s,a,k=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]); N=[]
for f in sorted(glob.glob(f'{E}/h{s}/work/*/checked.json')):
    d=json.load(open(f)); N+=d.get('notes',d) if isinstance(d,dict) else d
print(len(N),collections.Counter(x['strength'] for x in N),collections.Counter(x['form'] for x in N))
for x in N[a::k]:
    g=x.get('figure') or {}
    print(f"* {x['id']} [{x['ref']}] {x['strength']}\n  SHORT {x['short']}\n  ABOUT {x['about']}\n  FIG   {g.get('ref')} | {g.get('part')} | {g.get('words')} | {g.get('means')}\n  ORIG  {(x.get('original') or {}).get('note')}\n  LIMIT {x.get('limit')}\n  EVID  {x['evidence']}")
    for l in x.get('lines') or []: print('  LINE',l.get('mark',''),l.get('ref'),l.get('words'))
    for l in x.get('sides') or []: print('  SIDE',l.get('who'),l.get('label'),l.get('ref'),l.get('words'))
    for c in x['cites']: print(f"  CITE  {c['source']} on {c['on']} {c.get('at') or ''}: {c['quote'][:260]}")
