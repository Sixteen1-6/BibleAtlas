#!/usr/bin/env python3
"""Finish a reading run that a usage limit cut short.

Usage: python3 -I sparts.py make PARTIAL.json ARGS.json OUT.json
       python3 -I sparts.py join PARTIAL.json FINISH.json OUT.json

PARTIAL.json is the run's return value ({nn, results, incomplete}), ARGS.json the arguments
it had. make writes the arguments for seen-read3.js that ask only for what is left: a batch
with a reader missing gets that reading, and a disputed place with no judgement gets one,
unless both readers would drop it and neither names a live form that fits (that settles it).
join puts the two results together, as sapply.py reads them."""
import json, sys


def load(p):
    d = json.load(open(p, encoding='utf-8'))
    r = d.get('result', d)
    return json.loads(r) if isinstance(r, str) else r


def none(x):
    return str(x.get('better_form') or 'none').strip().lower() == 'none'


def agreed(d):
    return isinstance(d['a'], dict) and isinstance(d['b'], dict) and not d['a']['keep'] and not d['b']['keep'] and none(d['a']) and none(d['b'])


def full(r, b):
    """A reading that covers every place of its batch."""
    return bool(r) and set(range(*b['batch'])) <= {x['i'] for x in r.get('results') or []}


def whole(b):
    return all(full(r, b) for r in b['readers'])


def main():
    cmd, partp, second, out = sys.argv[1:5]
    part = load(partp)
    if cmd == 'make':
        args = json.load(open(second, encoding='utf-8'))
        todo, need = [], []
        for b in part['results']:
            if whole(b):
                have = {j['i'] for j in b.get('judged') or []}
                need += [d for d in b['disputed'] if d['i'] not in have and not agreed(d)]
            else:
                a, c = [r['results'] if full(r, b) else None for r in b['readers']]
                todo.append({'b': b['batch'], 'a': a, 'c': c})
        todo += [{'b': b if isinstance(b, list) else b['batch'], 'a': None, 'c': None} for b in part.get('incomplete') or []]
        if need:
            todo.append({'b': [need[0]['i'], need[-1]['i'] + 1], 'judge': need})
        args['todo'] = todo
        json.dump(args, open(out, 'w', encoding='utf-8'), ensure_ascii=False)
        print(f"{len(need)} places to judge, {sum('judge' not in t for t in todo)} batches to read again, {len(json.dumps(args))} characters")
        return
    fin = load(second)
    assert fin['nn'] == part['nn'] and not fin['incomplete'] and not fin['unjudged'], 'the finishing run is not whole'
    J = {j['i']: j for b in fin['results'] for j in b['judged']}
    done, res = {tuple(b['batch']): b for b in fin['results'] if b['readers']}, []
    for b in part['results']:
        if not whole(b):
            res.append(done.pop(tuple(b['batch'])))
            continue
        have = {j['i'] for j in b.get('judged') or []}
        b['judged'] = (b.get('judged') or []) + [J[d['i']] for d in b['disputed'] if d['i'] not in have and d['i'] in J]
        b['agreed'] = [d['i'] for d in b['disputed'] if d['i'] not in have and agreed(d)]
        res.append(b)
    res += done.values()
    res.sort(key=lambda b: b['batch'])
    json.dump({'nn': part['nn'], 'results': res, 'incomplete': []}, open(out, 'w', encoding='utf-8'), ensure_ascii=False)
    print(len(res), 'batches,', sum(len(b['clean']) for b in res), 'clean,', sum(len(b['judged']) for b in res), 'judged,',
          sum(len(b.get('agreed') or []) for b in res), 'dropped by both')


main()
