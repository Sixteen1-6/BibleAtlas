#!/usr/bin/env python3
"""mkread.py NN PRE.jsonl RULESDIR FORMS.json SCRIPT.js OUT.js [BATCH]: write the reading run of a words file, each agent
to get only the rules of the forms among its own places (RULESDIR/<form>.txt)."""
import json, os, subprocess, sys
nn, pre, rd, fp, script, out = sys.argv[1:7]; batch = int(sys.argv[7]) if len(sys.argv) > 7 else 40
H = os.path.dirname(os.path.abspath(__file__))
rows = [json.loads(l)['form'] for l in open(pre, encoding='utf-8')]
label = {f['id']: f['label'] for f in json.load(open(fp, encoding='utf-8'))['forms']}
rules = {f: [label[f], open(f'{rd}/{f}.txt', encoding='utf-8').read().strip()] for f in dict.fromkeys(rows) if os.path.exists(f'{rd}/{f}.txt')}
none = sorted({f for f in rows if f not in rules}); print('forms with rules', len(rules), '; without', none)
a = {'sp': H, 'nn': nn, 'file': os.path.abspath(pre), 'n': len(rows), 'batch': batch, 'rules': rules, 'forms': rows}
ap = out[:-3] + '.args.json'; json.dump(a, open(ap, 'w', encoding='utf-8'), ensure_ascii=False)
subprocess.run([sys.executable, '-I', f'{H}/mkrun.py', script, ap, out], check=True)
