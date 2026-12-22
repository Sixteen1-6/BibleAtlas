import json,sys,os
S='/tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad'
n,parts=sys.argv[1],sys.argv[2].split(',')
p=S+'/wp/every/leftover.json'; L=json.load(open(p))
for q in parts:
    r=json.load(open(f'{S}/ship/h{n}/assemble-{q}/report.json')); print(r['counts'],'\nheld',[(x['note'],x['why']) for x in r['held']],'\ndup',[(x['note'],x['same_as']) for x in r['duplicates']],'\ndropped',r['dropped_cites'],r['needs_writer'],r['renamed'],r['originals_dropped'],r['unfinished'])
    for h in r['held']:
        if 'PAGE WANTED' in h['why'] and not any(x['note']==h['note'] for x in L): L.append({'set':q,'note':h['note']})
json.dump(L,open(p,'w'),indent=1); print('leftover',len(L))
