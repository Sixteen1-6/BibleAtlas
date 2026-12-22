#!/usr/bin/env python3
"""bfload.py <file.tsv> "<word searched>": adds the matches of one search of the scan to the pages already found. Each line is
the page number the search gives, a tab, and the words it shows around the match. A line is kept only when 5 or more of its
words in a row stand exactly once in the local copy; the printed page is the search page minus 54."""
import fcntl, json, os, re, sys
H = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, H)
import bfmap, bfpage
kept = bad = 0
rows = []
for line in open(sys.argv[1], encoding='utf-8'):
    m = re.match(r'\s*(\d+)\s*\t\s*(.+)', line)
    if not m or not 55 <= int(m.group(1)) <= 1110:
        bad += 1
        continue
    ws = bfmap.norm(m.group(2)).split()
    best = None
    for n in range(len(ws), 4, -1):   # the longest run of these words that stands once in the book
        for i in range(0, len(ws) - n + 1):
            if bfmap.place(' '.join(ws[i:i + n])):
                best = ' '.join(ws[i:i + n])
                break
        if best:
            break
    if not best:
        bad += 1
        continue
    rows.append({'words': best, 'search_page': int(m.group(1)), 'printed': int(m.group(1)) - 54, 'by': f'scan search "{sys.argv[2]}"'})
    kept += 1
with open(bfpage.DB, 'a') as o:
    fcntl.flock(o, fcntl.LOCK_EX)
    for r in rows:
        o.write(json.dumps(r, ensure_ascii=False) + '\n')
print(kept, 'lines placed,', bad, 'not')
