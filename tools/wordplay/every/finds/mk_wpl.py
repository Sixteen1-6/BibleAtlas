#!/usr/bin/env python3
"""mk_wpl.py: the catalogue's 285 wordplay finds (play on sounds, words from one root, play across languages) with what the
app already says there: files of 36 for the first look (wpl-triage.js)."""
import json, sys, re, glob
S='/tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad'
sys.path[:0]=[S+'/wp/fig',S+'/wp',S+'/wp/w3',S+'/wp/every']
import figcheck as fc
R=[json.loads(l) for l in open('/mnt/project-files/bible-atlas/figures/every/work/wordplay-candidates.jsonl')]
W=[r for r in R if r['label']!='A quotation']
P=json.load(open(S+'/lwe/config/layers.json'))['passages']
def rng(ref):
    try: return fc.resolve(ref)
    except Exception: return None
L=[]
for p in P:
    a=rng(p['ref'])
    for l in p['layers']:
        if l['kind'] in ('wordplay','name meaning'):
            at=[a] if a else []
            at+=[x for x in (rng(w['ref']) for w in l.get('words',[])) if x]
            L.append((at,{'passage':p['ref'],'kind':l['kind'],'text':l['text'],'words':[f"{w['ref']} {w['strong']}" for w in l.get('words',[])]}))
F=[]
for f in glob.glob(S+'/lwe/config/figures/*.json'):
    for n in json.load(open(f))['notes']:
        if n['form'] in ('inflections','doubling','hendiadys','name-change') or 'sound' in n['about']:
            a=rng(n['ref'])
            if a: F.append((a,{'form':n['form'],'ref':n['ref'],'about':n['about']}))
out=[]
for i,r in enumerate(W):
    a=rng(r['verse']) or rng(r['ref'])
    hit=lambda b: a and b and a[0]<=b[1] and b[0]<=a[1]
    out.append({'n':i,'ref':r['ref'],'type':r['label'],
      'bsb':' '.join(fc.verse_text(k) for k in range(a[0],min(a[1],a[0]+3)+1)) if a else '',
      'bullinger':[(b.get('lead') or '')[-120:]+' >> '+b['words'][:700] for b in r['bullinger']][:3],
      'others':[f"{q.get('writer')} ({q.get('source')}) at {q.get('at')}: {q['quote'][:450]}" for q in r['quotes']][:4],
      'passage_exists':any(p['ref'].replace('Psalm ','Psalms ')==r['ref'].replace('Psalm ','Psalms ') for p in P),
      'already':[x for at,x in L if any(hit(b) for b in at)][:5],
      'figures':[x for b,x in F if hit(b)][:3]})
json.dump(W,open('cands.json','w'),ensure_ascii=False)
for k in range(0,len(out),36): json.dump(out[k:k+36],open(f'items-{k//36:02d}.json','w'),ensure_ascii=False,indent=1)
print(len(out),sum(bool(x['already']) for x in out),sum(x['passage_exists'] for x in out),[x['ref'] for x in out if not x['bsb']])
