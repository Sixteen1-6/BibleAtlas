#!/usr/bin/env python3
"""pageheld.py: every lead a writer left out only because Bullinger's printed page could not be found, from the journals
of every recorded run; and every checked note whose evidence names Bullinger but does not cite him."""
import glob, json, os, re
H = os.path.dirname(os.path.abspath(__file__))
J = '/root/.claude/projects/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/subagents/workflows'
pat = re.compile(r'printed page|page number|no page|bfpage|web-fetch budget|fetch budget|page (?:is|was|could|cannot)|budget', re.I)
out = []
for f in sorted(glob.glob(f'{H}/h*/runs.json')):
    nn = os.path.basename(os.path.dirname(f))
    for r in json.load(open(f)):
        p = f'{J}/{r}/journal.jsonl'
        if not os.path.exists(p):
            continue
        for line in open(p):
            d = json.loads(line)
            if d.get('type') != 'result':
                continue
            x = d.get('result')
            if isinstance(x, str):
                try: x = json.loads(x)
                except ValueError: continue
            if not isinstance(x, dict):
                continue
            for key in ('dropped', 'dropped_by_writer', 'drops'):
                for y in x.get(key) or []:
                    if isinstance(y, dict) and pat.search(str(y.get('reason', ''))):
                        out.append((nn, r, y.get('n'), y.get('ref'), y.get('reason')))
seen = set()
for nn, r, n, ref, why in out:
    if (nn, n, ref) in seen: continue
    seen.add((nn, n, ref))
    print(nn, n, ref, '|', why[:330].replace('\n', ' '))
print(len(seen))
