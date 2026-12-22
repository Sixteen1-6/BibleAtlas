import json,re,sys
h=sys.argv[1]; N=[n for v in json.load(open(f'{h}/fixed/notes.json'))['files'].values() for n in v]
one=[n for n in N if n.get('strength')=='some interpreters']; print(len(N),'notes',len(one),'rest on one writer')
pat=re.compile(r'proverb|common saying|by-?word|adage|maxim|saying|idiom|common expression|usual expression|phrase|current',re.I)
for n in one:
    q=' || '.join(c.get('quote','') for c in n['cites'])
    lim=n.get('limit',''); f=[]
    if not re.search(r'proverb',q,re.I): f.append('NOPROVERB')
    if not lim: f.append('NOLIMIT')
    if f: print('\n#',n['id'],f,[c['source'] for c in n['cites']],'\n S:',n['short'],'\n A:',n['about'],'\n L:',lim,'\n Q:',q[:420])
