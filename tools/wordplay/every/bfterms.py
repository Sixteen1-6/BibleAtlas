import sys,re,json,collections,bisect
sys.path.insert(0,__file__.rsplit('/',1)[0]); import bfmap
A=bfmap.known(); T=bfmap.TEXT
need=[json.loads(l) for l in sys.stdin]
pos=sorted(bfmap.place(d['words'])[0] for d in need)
# regions
reg=[]
for p in pos:
    lo,hi=bfmap.between((p,p+20),A)
    if lo and hi and (lo[0],hi[0]) not in reg: reg.append((lo[0],hi[0]))
occ=collections.defaultdict(list)
for m in re.finditer(r'[a-z]{4,}',T): occ[m.group()].append(m.start())
def inr(xs): return [x for x in xs if any(a<=x<=b for a,b in reg)]
cand={w:(len(xs),inr(xs)) for w,xs in occ.items() if len(xs)<=70}
best=sorted(((len(i)/ (1+n/100),n,len(i),w) for w,(n,i) in cand.items()),reverse=True)[:60]
# greedy cover of 400-character cells
cell=lambda x:x//700
got=set(); picks=[]
for _ in range(26):
    w=max(cand,key=lambda w:len({cell(x) for x in cand[w][1]}-got)-cand[w][0]*0.03)
    new={cell(x) for x in cand[w][1]}-got
    if len(new)<3: break
    got|=new; picks.append((w,cand[w][0],len(cand[w][1]),len(new)))
tot=len({c for a,b in reg for c in range(cell(a),cell(b)+1)})
print(len(reg),'regions',tot,'cells',len(got),'covered'); [print(p) for p in picks]
