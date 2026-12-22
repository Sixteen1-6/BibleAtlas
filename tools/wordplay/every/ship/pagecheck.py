"""pagecheck.py <tree>: every Bullinger cite (Figures of Speech) of the figure notes in <tree>, its printed page held against the pages proved by the scan."""
import json,sys,re,glob,copy
sys.path.insert(0,'/tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad/wp/every')
import bfmap
n=0; bad=[]
for f in sorted(glob.glob(f'{sys.argv[1]}/config/figures/*.json')):
    for x in json.load(open(f))['notes']:
        for c in x.get('cites',[]):
            if c['source']!='bullinger-fos': continue
            n+=1
            m=re.search(r'/page/(\d+)/',c.get('url') or '')
            if not m: continue
            p=int(m.group(1)); at=bfmap.place(c['quote'],True)
            if not at: continue
            lo,hi=bfmap.between(at,bfmap.known())
            if not lo or not hi: continue
            pp=re.search(r'pp?\. (\d+)(?:-(\d+))?',c.get('at') or ''); 
            top=int(pp.group(2)) if pp and pp.group(2) else p
            if top<lo[1] or p>hi[1]:
                if not bfmap.elsewhere(c['quote'],p): bad.append((x['id'],c.get('at'),lo[1],hi[1],c['quote'][:80]))
print(n,'cites;',len(bad),'out of order'); [print(b) for b in bad]
