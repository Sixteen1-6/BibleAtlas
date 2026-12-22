#!/usr/bin/env python3
"""sample.py <run> <id,id,...|every K>: prints checked notes of a run for a read by eye."""
import json,sys,os
sys.path[:0]=[os.path.dirname(os.path.dirname(os.path.abspath(__file__)))+x for x in('/fig','','/w3')]
import figpost
J='/root/.claude/projects/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/subagents/workflows'
from collections import Counter
R=figpost.journal_results([f'{J}/{r}/journal.jsonl' for r in sys.argv[1].split(',')])
N=[n for k,v in sorted(R.items()) if k.startswith('check:') for n in v['notes']]
print(len(N),Counter(n['strength'] for n in N), Counter(n['form'] for n in N))
if sys.argv[2]=='ids': print(' '.join(n['id'] for n in N)); sys.exit()
ids=sys.argv[2].split(',') if sys.argv[2]!='every' else [n['id'] for n in N[::int(sys.argv[3])]]
for n in N:
    if n['id'] in ids:
        f=n.get('figure') or {}
        print('\n##',n['id'],'|',n['ref'],'|',n['strength'],'\n ',n['short'],'\n ',n['about'])
        if f: print('  FIG',f.get('part') or '',f.get('words'),'=>',f.get('means'))
        for l in n.get('lines',[]): print('  LINE',l.get('mark',''),l['ref'],l['words'])
        if n.get('original'): print('  ORIG',n['original'])
        print('  EV',n['evidence'],'\n  LIM',n.get('limit'))
        for c in n['cites']: print('   -',c['source'],c['on'],'|',c['quote'][:230])
