#!/usr/bin/env python3
"""fos.py: Bullinger's Figures of Speech (1898) from the UniqueBible module at commit 4017a67
(blob fa7da80c of "Bullinger - Figures of Speach.book.zip", unzipped).
usage: fos.py find 'exact words'      chapter(s) holding them, after HTML is stripped and spaces joined
       fos.py text CH [from] [chars]  plain text of a chapter"""
import html, os, re, sqlite3, sys
DB = os.environ.get('FOS_DB', 'Bullinger - Figures of Speach.book')  # the unzipped module file
c = sqlite3.connect(f'file:{DB}?mode=ro', uri=True)
CH = [(ch, re.sub(r'\s+', ' ', html.unescape(re.sub(r'<[^>]+>', ' ', t))).strip()) for ch, t in c.execute('select Chapter, Content from Reference')]
def norm(s):
    s = s.replace('’', "'").replace('‘', "'").replace('“', '"').replace('”', '"')
    s = re.sub(r'\s+', ' ', s).strip()
    return re.sub(r'\s+([.,;:!?)\]])', r'\1', re.sub(r'([(\[])\s+', r'\1', s))
def find(q):
    q = norm(q)
    return [(ch, norm(t).find(q)) for ch, t in CH if q in norm(t)]
if __name__ == '__main__':
    a = sys.argv[1:]
    if a[0] == 'find':
        print(find(a[1]) or 'NOT FOUND')
    elif a[0] == 'text':
        t = dict(CH)[a[1]] if a[1] in dict(CH) else CH[int(a[1])][1]
        s = int(a[2]) if len(a) > 2 else 0; n = int(a[3]) if len(a) > 3 else 3000
        print(t[s:s + n])
    elif a[0] == 'list':
        for ch, t in CH: print(ch, len(t))

# sections: the module's text split at its rules of dashes; SEC is [(chapter, start offset in ALL, text)]
ALL = ' '.join(norm(t) for _, t in CH)
SEC = []
_o = 0
for _ch, _t in CH:
    _t = norm(_t)
    for _m in re.finditer(r'(?:^|-{5,})\s*((?:(?!-{5,}).)+)', _t):
        SEC.append((_ch, _o + _m.start(1), _m.group(1).strip()))
    _o += len(_t) + 1
def section(heading):
    h = norm(heading).lower()
    hits = [s for s in SEC if s[2].lower().startswith(h)]
    return hits[0] if len(hits) == 1 else None
def where(quote, heading):
    """offset of the quote inside the section that starts with heading, or None"""
    s = section(heading)
    if not s: return None
    i = s[2].find(norm(quote))
    return i if i >= 0 else None
if __name__ == '__main__' and sys.argv[1] == 'sec':
    s = section(sys.argv[2]); n = int(sys.argv[3]) if len(sys.argv) > 3 else 6000
    print(s[0] if s else 'NO SUCH SECTION'); print(s[2][:n] + (' [...]' if s and len(s[2]) > n else '') if s else '')
if __name__ == '__main__' and sys.argv[1] == 'where':
    print(where(sys.argv[2], sys.argv[3]))
