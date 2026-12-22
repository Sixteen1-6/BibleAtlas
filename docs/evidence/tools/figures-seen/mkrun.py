#!/usr/bin/env python3
"""Write a run script with its arguments inside it, so that a long rules text or a list of
places left over is never retyped.

Usage: python3 -I mkrun.py SCRIPT.js ARGS.json OUT.js

ARGS.json is the arguments object; a value {"@file": PATH} is read from that text file. The
script reads its arguments as args.NAME; OUT.js holds them as a constant and needs none."""
import json, re, sys

src, argsp, out = sys.argv[1:4]
a = json.load(open(argsp, encoding='utf-8'))
for k, v in a.items():
    if isinstance(v, dict) and set(v) == {'@file'}:
        a[k] = open(v['@file'], encoding='utf-8').read()
s = open(src, encoding='utf-8').read()
m = re.search(r'export const meta = \{.*?\n\}\n', s, re.S)
body = re.sub(r'\bargs\.', 'ARGS.', s[m.end():])
assert 'args' not in re.sub(r'ARGS|//[^\n]*', '', body), 'a use of args was not caught'
open(out, 'w', encoding='utf-8').write(s[:m.end()] + '\nconst ARGS = ' + json.dumps(a, ensure_ascii=True) + '\n' + body)
print(out, len(s) + len(json.dumps(a)), 'characters')
