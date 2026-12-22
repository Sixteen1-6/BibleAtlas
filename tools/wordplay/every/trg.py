#!/usr/bin/env python3
"""trg.py: the triage before writing (triage.js): which candidates' figures the BSB has translated away.

  trg.py items <NN> [from] [--offset K]   prints the candidates of hNN/batches.json from batch <from> on, as
                                          triage.js items {n, ref, form, bsb, lead, words} (n + K when an offset
                                          is given, to run two hand-offs in one triage)
  trg.py files <prefix> <NN>[,<NN>...]    writes the items of whole hand-offs, 40 to a file and at n + 1000*NN, to
                                          <prefix>-<NN>-<k>.json, and the args for triage2.js to <prefix>-args.json
  trg.py apply <NN> <verdicts.json> <from> <new> [forms]   writes every/h<new>/batches.json: the candidates of hNN from
                                          batch <from> on, less those marked "lost" or "passing", in batches of 8 keyed
                                          h<new>-KK (one marked "elsewhere" moves to the verse the writer means);
                                          the ones left out go to hNN/skipped-bsb.json with the reader's reason
  trg.py score <NN> <verdicts.json> [--offset K]   compares the verdicts with what the writers did on batches
                                          already written: a "lost" whose candidate became a note is a wrong "lost"
"""
import json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
W = os.path.dirname(HERE)
sys.path[:0] = [f'{W}/fig', W, f'{W}/w3', HERE]
import figcheck as fc

R = '/root/.claude/projects/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/subagents/workflows'


def bsb(ref):
    try:
        a, b = fc.resolve(ref)
    except Exception:
        return ''
    return ' '.join(fc.verse_text(i) for i in range(a, min(b, a + 3) + 1))


def what():
    """the plain meaning of every form, on the branch or staged by Layers, for first looks over new forms"""
    d = {}
    for p in (f'{W}/../resume/ready-all.json', f'{W}/../lwe/config/figure-forms.json'):
        for f in json.load(open(p))['forms']:
            d[f['id']] = f"{f['label']} ({f['term']}): {f['about']}"
    return d


def items(nn, frm=0, off=0):
    out = []
    wh = what()
    for b in json.load(open(f'{HERE}/h{nn}/batches.json'))[frm:]:
        for c in b['cands']:
            bl = c.get('bullinger') or []
            out.append({'n': c['n'] + off, 'ref': c['ref'], 'form': c['form'], 'what': wh.get(c['form'], c.get('figure', '')), 'bsb': bsb(c['ref']),
                        'lead': ' | '.join(x.get('lead', '') for x in bl)[:300],
                        'words': ' | '.join(x.get('words', '') for x in bl)[:600],
                        'others': [q.get('quote', '')[:600 if not bl else 200] for q in c.get('quotes', [])][:3 if not bl else 2]})
    return out


def verdicts(p, off=0):
    d = json.load(open(p))
    d = d.get('result', d)
    return {v['n'] - off: v for v in d['verdicts'] if v['n'] >= off}


if __name__ == '__main__':
    a = sys.argv[1:]
    off = 0
    if '--offset' in a:
        i = a.index('--offset')
        off = int(a[i + 1])
        del a[i:i + 2]
    if a[0] == 'items':
        its = items(a[1], int(a[2]) if len(a) > 2 else 0, off)
        print(json.dumps(its, ensure_ascii=False))
    elif a[0] == 'files':
        fs, rg = [], []
        for nn in a[2].split(','):
            its = items(nn, 0, 1000 * int(nn))
            its.sort(key=lambda x: x['n'])
            for k in range(0, len(its), 40):
                f = f'{a[1]}-{nn}-{k // 40:02d}.json'
                json.dump(its[k:k + 40], open(f, 'w'), ensure_ascii=False, indent=1)
                fs.append(f)
                rg.append([its[k]['n'], its[k:k + 40][-1]['n']])
            print(nn, len(its), 'items')
        json.dump({'nn': ', '.join(f'{x} (n+{1000 * int(x)})' for x in a[2].split(',')), 'files': fs, 'ranges': rg}, open(f'{a[1]}-args.json', 'w'), indent=1)
        print(len(fs), 'files')
    elif a[0] == 'apply':
        import mk_every as mk
        nn, vp, frm, new = a[1], a[2], int(a[3]), a[4]
        only = set(a[5].split(',')) if len(a) > 5 else None  # keep only these forms (a family of its own)
        v = verdicts(vp, off)
        keep, skip, moved, joined = [], [], 0, 0
        figs, lay = mk.live()
        cands = [c for b in json.load(open(f'{HERE}/h{nn}/batches.json'))[frm:] for c in b['cands'] if not only or c['form'] in only]
        away = []
        for c in cands:
            x = v.get(c['n'])
            if x and x['verdict'] in ('lost', 'passing'):
                skip.append({'verdict': x['verdict'], 'n': c['n'], 'ref': c['ref'], 'form': c['form'], 'bsb_words': x['bsb_words'], 'reason': x['reason']})
            elif x and x['verdict'] == 'elsewhere' and mk.parse(x.get('at') or ''):
                away.append((c, x))
            else:
                keep.append(c)
        # a remark headed at one verse that speaks of another: the candidate moves there, or joins the one already there
        for c, x in away:
            at = mk.parse(x['at'])
            on = next((k for k in keep if k['form'] == c['form'] and mk.meets(mk.parse(k['ref']), at)), None)
            if on:
                on['quotes'] = on.get('quotes', []) + c.get('quotes', [])
                on['bullinger'] = (on.get('bullinger') or []) + (c.get('bullinger') or [])
                on.setdefault('also_headed', []).append(c['ref'])
                skip.append({'verdict': 'joined', 'n': c['n'], 'ref': c['ref'], 'form': c['form'], 'bsb_words': '', 'reason': f"the writer speaks of {x['at']}: joined to candidate {on['n']}"})
                joined += 1
            else:
                x['at'] = x['at'].replace('Psalm ', 'Psalms ').replace('Song of Songs', 'Song of Solomon')
                c.update(headed=c['ref'], ref=x['at'], verse=x['at'],
                         live=[f'{i} ({fm})' for p, i, fm in figs if mk.meets(p, at)],
                         layers=[f'{i} ({", ".join(k)})' for p, i, k in lay if mk.meets(p, at)])
                keep.append(c)
                moved += 1
        keep.sort(key=lambda r: (mk.parse(r['ref']) or (99, 0, 0, 0), r['n']))
        os.makedirs(f'{HERE}/h{new}', exist_ok=True)
        bs = [{'key': f'h{new}-{i // 8:02d}', 'cands': keep[i:i + 8]} for i in range(0, len(keep), 8)]
        json.dump(bs, open(f'{HERE}/h{new}/batches.json', 'w'), ensure_ascii=False, indent=1)
        sp = f'{HERE}/h{nn}/skipped-bsb.json'
        old = json.load(open(sp)) if os.path.exists(sp) else []
        have = {s['n'] for s in skip}
        json.dump([s for s in old if s['n'] not in have] + skip, open(sp, 'w'), ensure_ascii=False, indent=1)
        cnt = lambda k: sum(s['verdict'] == k for s in skip)
        print(f'{len(keep)} kept in {len(bs)} batches (h{new}), {moved} moved to the verse the writer means; set aside: {cnt("lost")} lost in the BSB, {cnt("passing")} named only in passing, {joined} joined to another candidate')
    elif a[0] == 'score':
        import figpost
        nn, vp = a[1], a[2]
        v = verdicts(vp, off)
        res = figpost.journal_results([f'{R}/{r}/journal.jsonl' for r in json.load(open(f'{HERE}/h{nn}/runs.json'))])
        tally = {}
        wrong = []
        for b in json.load(open(f'{HERE}/h{nn}/batches.json')):
            w = res.get(f'write:{b["key"]}')
            if not w:
                continue
            made = {x.get('n') for x in w.get('notes', [])}
            dropped = {x.get('n'): x.get('reason', '') for x in w.get('dropped', [])}
            for c in b['cands']:
                x = v.get(c['n'])
                if not x:
                    continue
                outcome = 'note' if c['n'] in made else ('dropped' if c['n'] in dropped else 'none')
                tally[(x['verdict'], outcome)] = tally.get((x['verdict'], outcome), 0) + 1
                if x['verdict'] == 'lost' and outcome == 'note':
                    wrong.append({'n': c['n'], 'ref': c['ref'], 'triage': x['reason']})
        for k in sorted(tally):
            print(k, tally[k])
        print(json.dumps(wrong, ensure_ascii=False, indent=1))
