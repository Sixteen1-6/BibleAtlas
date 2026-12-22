#!/usr/bin/env python3
"""mk_batches.py: the wordplay finds the first look (look.json) calls new, to add or unsure, in batches of 5 for wpwrite.js"""
import json, re
S='/tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad'
L=json.load(open(S+'/wpl/look.json'))['verdicts']; W=json.load(open(S+'/wpl/cands.json'))
P={}
for p in json.load(open(S+'/lwe/config/layers.json'))['passages']: P.setdefault(p['ref'],p)
sing=lambda r: r.replace('Psalms ','Psalm ')
out=[]
join={}
for v in L:
    if v['verdict']=='join': join.setdefault(str(v['with']).strip(),[]).append(v)
for v in L:
    if v['verdict'] not in ('new','add','unsure'): continue
    r=W[v['n']]; ref=sing((v.get('verse') or '').strip() or r['ref'])
    if not re.fullmatch(r'(?:[1-3] )?[A-Za-z ]+ \d+:\d+(-\d+)?',ref): ref=sing(r['ref'])
    live=P.get(ref) or P.get(sing(r['ref']))
    leads=[{'work':"Bullinger, Figures of Speech",'snippet':((b.get('lead') or '')[-160:]+' >> '+b['words'])[:900]} for b in r['bullinger']]
    leads+=[{'work':f"{q.get('writer')} ({q.get('source')}) at {q.get('at')}",'snippet':q['quote'][:700]} for q in r['quotes']]
    for j in join.get(str(v['n']),[])+join.get(ref,[]):
        rj=W[j['n']]; leads+=[{'work':'same play, found at '+rj['ref'],'snippet':((rj['bullinger'] or [{'words':''}])[0]['words'] or (rj['quotes'] or [{'quote':''}])[0]['quote'])[:500]}]
    out.append({'n':v['n'],'ref':ref,'found_at':sing(r['ref']),'kind':v['kind'] or 'wordplay','existing_passage':live and live['id'],'existing_kinds':live and [l['kind'] for l in live['layers']],
                'first_look':{'verdict':v['verdict'],'words':v['words'],'bsb':v['bsb'],'guess_at_words_behind_the_greek':v['reconstructed'],'remark':v['reason']},'leads':leads})
B=[{'key':f'wpl-{i//5}','verses':out[i:i+5]} for i in range(0,len(out),5)]
json.dump(B,open('batches.json','w'),ensure_ascii=False,indent=1); print(len(out),len(B),sum(bool(x['existing_passage']) for x in out))
