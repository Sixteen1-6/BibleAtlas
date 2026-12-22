"""shown.py HNN ID ... : print notes of a corrected hand-off in full"""
import json,sys
C='/tmp/claude-0/-home-claude/61976993-32eb-50fd-aaf4-296e4e1bb94d/scratchpad/cited/'; h=sys.argv[1]
import os
f=f'{C}{h}/fixed/notes.json'; f=f if os.path.exists(f) else f'/mnt/project-files/bible-atlas/wordplay/every/{h}/insert/notes.json'
D=json.load(open(f))['files']; N={n['id']:n for ns in (D.values() if isinstance(D,dict) else [x[1] for x in D]) for n in ns}
for i in sys.argv[2:]:
    n=N[i]; print('==',i,'|',n['ref'],'|',n['strength'],'| refs',n.get('refs')); 
    for k in ('short','about','limit','evidence'): print(f'  {k}:',n.get(k))
    print('  figure:',json.dumps(n.get('figure'),ensure_ascii=False)); print('  original:',json.dumps(n.get('original'),ensure_ascii=False))
    for c in n['cites']: print('  -',c['source'],c['on'],c.get('at') or '','::',c['quote'])
