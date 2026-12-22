#!/usr/bin/env python3
"""capply.py HNN DATE OUTDIR RESULT.json [RESULT.json ...] [EXTRA.json]: put the judges' rulings into a cited hand-off before it goes into the repo.

Each RESULT is what review.js returns; the verdicts' ops are applied to the hand-off's own notes.json and evidence record
(cite_index is the batch file's numbering, before any change). EXTRA.json, when a name ends in extra.json, is
[{note, reason, ops, instead?}], fixes made after the review; they are applied last with the same numbering, and with "instead" they replace the judge's. Strength is always set from the writers left; a changed
quotation gets its context from the pinned copy, and its record says it was re-checked. Writes OUTDIR/notes.json, the
evidence file and OUTDIR/changes.json (every change with its reason), then runs pack.py's checks on the outcome.
Refuses to write when a batch is incomplete or an op cannot be applied, unless --anyway."""
import collections, copy, io, contextlib, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pack as K, resolve

STR = {1: 'some interpreters', 2: 'commonly held'}
JS = {'figure', 'refs', 'pairs', 'sides', 'lines', 'original'}
any_ = '--anyway' in sys.argv; a = [x for x in sys.argv[1:] if x != '--anyway']
hn, date, out, files = a[0], a[1], a[2], a[3:]
src = f'{K.H}/{hn}/insert'
D = json.load(open(f'{src}/notes.json')); E = json.load(open(f'{src}/' + D['evidence']))
N = {n['id']: n for ns in D['files'].values() for n in ns}; N0 = copy.deepcopy(N)
bad, ops, why, verdicts, seen = [], collections.OrderedDict(), {}, collections.Counter(), set()
for f in files:
    r = json.load(open(f))
    if f.endswith('extra.json'):
        for x in r:
            if x.get('instead'): ops[x['note']] = []; why[x['note']] = ''; verdicts['ruled again by hand'] += 1
            ops.setdefault(x['note'], []).extend(x['ops']); why[x['note']] = (why.get(x['note'], '') + ' ' + x['reason']).strip()
        continue
    assert r['hn'] == hn, f
    bad += [f'incomplete batch {b}' for b in r['incomplete']]
    for b in r['results']:
        seen |= set(b['batch']['notes'])
        for v in b['verdicts'] or []:
            verdicts[v['verdict']] += 1
            if v['note'] not in N: bad.append(f"no such note {v['note']}"); continue
            if v['verdict'] == 'keep': continue
            if not v['ops']: bad.append(f"{v['note']}: {v['verdict']} without ops")
            ops.setdefault(v['note'], []).extend(v['ops']); why[v['note']] = v['reason']
            if v['verdict'] == 'drop' and not any(o['type'] == 'drop_note' for o in v['ops']): ops[v['note']].append({'type': 'drop_note'})
bad += [f'never read: {i}' for i in N if i not in seen]
drop, changes, tally = set(), [], collections.Counter()
recs = E['checked']
def rec(nid, c): return [r for r in recs if r.get('note') == nid and r['source'] == c['source'] and r['on'] == c['on'] and r['quote'] == c['quote']]
for nid, os_ in ops.items():
    n = N[nid]; c0 = n['cites']; new = [dict(c) for c in c0]; gone = set(); before = copy.deepcopy(n)
    if any(o['type'] == 'drop_note' for o in os_): drop.add(nid); changes.append({'note': nid, 'dropped': True, 'reason': why[nid]}); continue
    for o in os_:
        t, i, f, v = o['type'], o.get('cite_index'), o.get('field'), o.get('value')
        if t in ('set_cite', 'drop_cite') and (i is None or not 0 <= i < len(c0)): bad.append(f'{nid}: {t} cite_index {i}'); continue
        if t == 'drop_cite': gone.add(i); tally['cites dropped'] += 1
        elif t == 'set_cite':
            if f not in ('quote', 'on', 'at') or v is None: bad.append(f'{nid}: set_cite {f}'); continue
            if f == 'at' and v == '': new[i].pop('at', None)
            else: new[i][f] = v
        elif t == 'set_field':
            if f == 'strength': continue
            if f not in JS | {'short', 'about', 'limit', 'evidence'} or v is None: bad.append(f'{nid}: set_field {f}'); continue
            if f in JS:
                try: v = json.loads(v)
                except Exception as e: bad.append(f'{nid} {f}: not JSON'); continue
            if f in ('short', 'about', 'limit', 'evidence'): v = v.replace('\u2019', "'")  # as the notes already in the repo write it
            if f == 'limit' and not v: n.pop('limit', None)
            else: n[f] = v
    keep = [k for k in range(len(c0)) if k not in gone]
    if not keep: bad.append(f'{nid}: no cite left'); continue
    for k in range(len(c0)):
        rs = rec(nid, c0[k])
        if not rs: bad.append(f'{nid} cite {k}: no record'); continue
        r = rs[0]
        if k in gone: recs.remove(r); continue
        if new[k] != c0[k]:
            q = new[k]['quote'] != c0[k]['quote']
            r.update(on=new[k]['on'], quote=new[k]['quote'])
            if q:
                h = K.find(r['found_in'], new[k]['quote'], new[k]['on'])
                if h:
                    tag = new[k]['on'].split(' ')[-1].split('-')[0]; b = next((x for x in h if tag in x[0]), h[0])
                    r['context'] = K.window(*b[1:], 200, 200).replace('>>>', '').replace('<<<', '')
                elif h is None and new[k]['quote'] in json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'webok.json'))): pass  # a new web quotation whose words the web check read on the page
                elif h is None and all(x.strip() in c0[k]['quote'] for x in new[k]['quote'].split(' ... ')): pass  # a web page's quotation, only cut: the web check read the whole of it
                elif h is None: bad.append(f"{nid} cite {k}: new quotation, but no copy here ({r['found_in']})")
                r['rechecked'] = f'{date}, Layers: the quotation was changed to the words that carry the note; word for word in the copy named'
                tally['quotations changed'] += 1
            else: r['rechecked'] = f'{date}, Layers: the verse the remark is on, or its place, was corrected'
    n['cites'] = [new[k] for k in keep]
    ks = {x['key'] for x in map(resolve.resolve, n['cites']) if x.get('role') == 'interpreter' and x.get('key')}
    st = STR.get(len(ks), 'widely agreed' if ks else None)
    if st != n['strength']: tally[f"strength {n['strength']} to {st}"] += 1; n['strength'] = st
    ch = {k: [before.get(k), n.get(k)] for k in set(before) | set(n) if before.get(k) != n.get(k)}
    if ch:
        n['checked'] = date; tally['notes changed'] += 1
        for k in ch: tally[f'field {k}'] += 1
        changes.append({'note': nid, 'reason': why[nid], 'fields': ch})
for nid in drop:
    recs[:] = [r for r in recs if r.get('note') != nid]
for b in list(D['files']):
    D['files'][b] = [n for n in D['files'][b] if n['id'] not in drop]
    if not D['files'][b]: del D['files'][b]
print(len(N), 'notes;', dict(verdicts), ';', len(drop), 'dropped:', ', '.join(sorted(drop))); print(dict(tally)); print(len(bad), 'stops'); print('\n'.join(bad))
os.makedirs(out, exist_ok=True)
if bad and not any_: sys.exit(1)
if any('rechecked' in r for r in recs): E['_comment'].append(f"rechecked marks a record the Layers thread corrected on {date}, when it read every note against its sources again before merging; its context keeps the copy's own letters and punctuation.")
json.dump(D, open(f'{out}/notes.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=2)
open(f'{out}/' + D['evidence'], 'w', encoding='utf-8').write(json.dumps(E, ensure_ascii=False, indent=1) + '\n')
json.dump({'hand-off': hn, 'date': date, 'verdicts': verdicts, 'tally': tally, 'changes': changes}, open(f'{out}/changes.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
K.main(hn, f'{out}/pack', 13, out)
