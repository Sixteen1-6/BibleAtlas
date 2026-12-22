import sys,json,glob,collections
sys.path.insert(0,__file__.rsplit('/',1)[0]); import bfmap,bfpage
C=collections.Counter()
for f in glob.glob(sys.argv[1]+'/config/figures/*.json'):
    for n in json.load(open(f))['notes']:
        for c in n['cites']:
            if c['source']=='bullinger-fos':
                w=bfmap.settle(dict(c)); C['wrong' if w else 'in order']+=1
                if w: print(n['id'],c.get('at'),w,c['quote'][:90],sep=' | ')
print(dict(C))
A=set(bfmap.known())
for r in bfpage.rows():
    p=bfmap.place(r['words'])
    if p and p[1]-p[0]>14 and (p[0],r['printed']) not in A: print('out of order:',r['printed'],r['by'][:50],'|',r['words'][:80],'|',bfmap.prove(r['words']))
