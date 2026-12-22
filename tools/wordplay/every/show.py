#!/usr/bin/env python3
"""show.py <checked.json> ...: prints notes for reading."""
import json,sys
for f in sys.argv[1:]:
    d=json.load(open(f)); d=d.get('notes',d) if isinstance(d,dict) else d
    for x in d:
        g=x.get('figure') or {}
        print(f"* {x['id']} [{x['ref']}] {x['strength']}\n  SHORT {x['short']}\n  ABOUT {x['about']}\n  FIG   {g.get('part')} | {g.get('words')} | {g.get('means')}\n  ORIG  {json.dumps(x.get('original'),ensure_ascii=False)}\n  LIMIT {x.get('limit')}\n  EVID  {x['evidence']}")
        for c in x['cites']: print(f"  CITE  {c['source']} on {c['on']}: {c['quote'][:260]}")
