# twin.py hNN BRANCH : notes of a hand-off whose words overlap those of a note already in the branch at the same verse, so that two panels would say one thing twice
import json,subprocess,sys,re
h,b=sys.argv[1:3]; R='/home/claude/bibleatlas'
g=lambda *a: subprocess.run(['git','-C',R,*a],capture_output=True,text=True).stdout
A={}
for f in g('ls-tree','-r','--name-only',b,'config/figures/').split():
    for n in json.loads(g('show',b+':'+f))['notes']: A.setdefault(n['ref'],[]).append(n)
W=lambda n: set(re.findall(r"[a-z']+",' '.join([str((n.get('figure') or {}).get('means',''))]).lower()))-set('the a an of and or in to can be read as one on reading for is it that his her their its not'.split())
Q=lambda n: str((n.get('figure') or {}).get('words','')).lower()
c=0
for v in json.load(open(f'{h}/fixed/notes.json'))['files'].values():
    for n in v:
        for m in A.get(n['ref'],[]):
            q,r=Q(n),Q(m)
            if m['id']==n['id'] or not q or not r: continue
            if (q in r or r in q or len(set(q.split())&set(r.split()))>=2) and len(W(n)&W(m))>=1:
                c+=1; print(f"{n['ref']}\n  NEW {n['form']} [{n['strength']}] {n['short']} | {q} | {(n.get('figure') or {}).get('means')}\n  OLD {m['form']} [{m['strength']}] {m['short']} | {r} | {(m.get('figure') or {}).get('means')}")
print(c,'pairs')
