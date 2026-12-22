#!/usr/bin/env python3
"""quoted.py NOTES.json ...: only pack.py's check that a note's quoted words are in a verse it names"""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pack as K
for f in sys.argv[1:]:
    D = json.load(open(f)); N = [n for v in D['files'].values() for n in v]
    print(f, len(N)); [print('  ', n['id'], k, repr(q)) for n in N for k, q in K.unquoted(n)]
