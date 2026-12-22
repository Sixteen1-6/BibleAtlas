#!/usr/bin/env python3
"""bftwice.py <set>:<note id> ...: every place in the book where a note's Bullinger words stand, with the pages each lies between
and the words round it, so that bfhand.json can say which one the note's heading means."""
import sys, os, json, glob, re
E = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, E); os.chdir(E)
import bfmap
A = bfmap.known()
for a in sys.argv[1:]:
    h, i = a.split(':')
    for f in glob.glob(f'h{h}/work/*/checked.json'):
        for n in json.load(open(f))['notes']:
            if n['id'] != i: continue
            for c in n['cites']:
                if c['source'] != 'bullinger-fos': continue
                print('==', i, '|', c['at'], '|', c['quote'][:200])
                for p in re.split(r'\s*(?:\.\.\.|…|\[[^\]]*\])\s*', c['quote']):
                    w = ' ' + bfmap.norm(p) + ' '
                    if len(w) < 6: continue
                    k = bfmap.TEXT.find(w)
                    while k >= 0:
                        lo, hi = bfmap.between((k, k + len(w)), A)
                        print('   ', repr(p[:40]), (lo and lo[1], hi and hi[1]), '…' + bfmap.TEXT[max(0, k - 130):k + len(w) + 90])
                        k = bfmap.TEXT.find(w, k + 1)
