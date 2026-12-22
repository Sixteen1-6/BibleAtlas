#!/usr/bin/env python3
"""mk_wpl50.py <first batch> [n ...]: the wordplay finds no Layers passage can carry (one writer names the play), as a set
of figure candidates, h50b: every verse of wpl/batches.json from <first batch> on, and the finds named by n. Forms:
rhyming-words (Paronomasia), derivation (Paregmenon), foreign-rhyming-words (Parechesis)."""
import json, os, sys
import mk_every as me
S = '/tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad'
first, more = int(sys.argv[1]), {int(x) for x in sys.argv[2:]}
B = json.load(open(f'{S}/wpl/batches.json')); C = json.load(open(f'{S}/wpl/cands.json'))
FORM = {'b040-paronomasia': 'rhyming-words', 'b039-paregmenon': 'derivation', 'b041-parechesls': 'foreign-rhyming-words'}
figs, lay = me.live()
rows = []
for i, b in enumerate(B):
    for v in b['verses']:
        if i < first and v['n'] not in more:
            continue
        r = dict(C[v['n']]); r['form'] = FORM[r['fig']]; r['form_is_new'] = True; r['n'] = v['n']
        if v['found_at'] != v['ref']:
            r['headed'] = r['ref']; r['ref'] = r['verse'] = v['ref']
        r['why'] = f"first look: words {v['first_look']['words']}; {v['first_look']['remark']}"[:900]
        if v['first_look'].get('guess_at_words_behind_the_greek'):
            r['form'] = 'foreign-rhyming-words'
        at = me.parse(r['ref'])
        r['live'] = [f'{x} ({fm})' for a, x, fm in figs if me.meets(a, at)]
        r['layers'] = [f'{x} ({", ".join(k)})' for a, x, k in lay if me.meets(a, at)]
        rows.append(r)
rows.sort(key=lambda r: (me.parse(r['ref']) or (99, 0, 0, 0), r['n']))
os.makedirs(f'{me.HERE}/h50b/work', exist_ok=True)
json.dump([{'key': f'h50b-{i // 8:02d}', 'cands': rows[i:i + 8]} for i in range(0, len(rows), 8)], open(f'{me.HERE}/h50b/batches.json', 'w'), ensure_ascii=False, indent=1)
import collections
print(len(rows), collections.Counter(r['form'] for r in rows), sum(bool(r['layers']) for r in rows))
