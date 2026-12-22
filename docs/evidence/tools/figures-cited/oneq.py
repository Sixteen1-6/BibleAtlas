import json,re,sys
h=sys.argv[1]; N=[n for v in json.load(open(f'{h}/fixed/notes.json'))['files'].values() for n in v]
for n in N:
    if n['strength']!='some interpreters': continue
    q=' || '.join(c['quote'] for c in n['cites']); m=re.search(r'proverb|adage|maxim|saying|metaphor',q,re.I); i=m.start() if m else 0
    print(f"{n['ref']} [{n['cites'][0]['source']}] {n['short']} | A: {n['about'][:230]} | L: {n.get('limit','')[:200]} | Q: ..{q[max(0,i-60):i+110]}")
