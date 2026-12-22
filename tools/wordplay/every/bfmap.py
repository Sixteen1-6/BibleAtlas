#!/usr/bin/env python3
"""bfmap.py: the printed page of a passage in Bullinger's Figures of Speech, proved from pages already found.

The local copy (fos.txt) holds the book in its printed order. Every page already found (bfpage.py) is placed in that text;
a passage that lies between two of those places on the SAME printed page must be on that page too. Nothing is estimated:
when the pages before and after differ, it says so and a search is still needed.

  bfmap.py "<his exact words>"      prints {"page": N, ...} when proved, else the two pages it lies between
  bfmap.py --check                  tests that the pages already found go up as the text goes on
"""
import bisect, json, os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bfpage


def norm(t):
    return ' '.join(re.findall(r"[a-z0-9]+", t.lower().replace('’', "'").replace("'", '')))


TEXT = ' ' + norm(open(f'{os.path.dirname(HERE)}/fos.txt', encoding='utf-8').read()) + ' '


def place(q, whole=False):
    """(start, end) of the only place these words stand in the book, or None. A quote of a heading and a remark
    ("heading ... remark") is placed by the remark, its last part of five words or more, since the page given is the remark's; with whole,
    from its first part to its last."""
    parts = [p for p in re.split(r'\s*(?:\.\.\.|…|\[[^\]]*\])\s*', q) if norm(p)]
    spots = []
    for p in parts:
        w = ' ' + norm(p) + ' '
        i = TEXT.find(w)
        if i < 0 or TEXT.find(w, i + 1) >= 0:
            return None
        spots.append((i, i + len(w)))
    if not spots:
        return None
    if whole:
        return min(s for s, _ in spots), max(e for _, e in spots)
    return next((s for s, p in zip(spots[::-1], parts[::-1]) if len(norm(p).split()) >= 5), max(spots, key=lambda s: s[1] - s[0]))


def anchors(rows):
    out = {}
    for r in rows:
        p = place(r['words'])
        if p and p[1] - p[0] > 14:
            out.setdefault((p[0], r['printed']), r)
    pts = sorted(out)
    # keep the longest run whose pages never go down: a misread page falls out
    tails, idx, back = [], [], [-1] * len(pts)
    for i, (_, pg) in enumerate(pts):
        j = bisect.bisect_right(tails, pg)
        if j == len(tails):
            tails.append(pg); idx.append(i)
        else:
            tails[j] = pg; idx[j] = i
        back[i] = idx[j - 1] if j else -1
    keep, i = [], idx[-1]
    while i >= 0:
        keep.append(pts[i]); i = back[i]
    return keep[::-1], len(pts)


def between(p, A):
    k = bisect.bisect_right(A, (p[0], 10 ** 6))
    lo = A[k - 1] if k else None
    m = bisect.bisect_left(A, (p[1], 0))
    hi = A[m] if m < len(A) else None
    return lo, hi


_A = None


def known():
    global _A
    if _A is None:
        _A = anchors([r for r in bfpage.rows() if isinstance(r.get('printed'), int)])[0]
    return _A


def prove(q):
    p = place(q)
    if not p:
        return {'page': None, 'why': 'these words do not stand once, word for word, in the local copy'}
    A = known()
    lo, hi = between(p, A)
    if lo and hi and lo[1] == hi[1]:
        return {'page': lo[1], 'found': f'it lies between two passages already found on printed page {lo[1]} (bfmap.py)'}
    return {'page': None, 'between': [lo and lo[1], hi and hi[1]]}


def settle(c):
    """For a bullinger-fos cite: fills in a page given as 0 when it can be proved. Returns None when the cite's page
    is sound, else what is wrong with it."""
    m = re.search(r'/page/(\d+)/mode/1up$', c.get('url') or '')
    if not m:
        return 'its url gives no printed page'
    page = int(m.group(1))
    hit = next((r['printed'] for r in bfpage.rows() if bfpage.grams(bfpage.words(c['quote'])) & bfpage.grams(bfpage.words(r['words']))
                and isinstance(r.get('printed'), int) and not str(r.get('by', '')).startswith('live')), None) if not page else None
    got = prove(c['quote'])
    if not page:
        page = hit or got.get('page')
        b = got.get('between') or [None, None]
        if not page and all(b) and b[1] - b[0] == 1:
            # the words stand on one of two facing pages: cite both, as the notes already on main do ("pp. 356-357")
            c['url'] = c['url'].replace('/page/0/', f'/page/{b[0]}/')
            c['at'] = re.sub(r'p\. ?0\b', f'pp. {b[0]}-{b[1]}', c.get('at', ''))
            if f'pp. {b[0]}-{b[1]}' not in c['at']:
                c['at'] = (c['at'] + ', ' if c['at'] else '') + f'pp. {b[0]}-{b[1]}'
            return None
        if not page:
            return f"PAGE WANTED (between {got.get('between')})"
        c['url'] = c['url'].replace('/page/0/', f'/page/{page}/')
        c['at'] = re.sub(r'p\. ?0\b', f'p. {page}', c.get('at', ''))
        if f'p. {page}' not in c['at']:
            c['at'] = (c['at'] + ', ' if c['at'] else '') + f'p. {page}'
    p = place(c['quote'], True)
    b = [x and x[1] for x in between(p, known())] if p else [None]
    if all(b) and not b[0] <= page <= b[1]:
        return f'page {page} is out of order: the words stand between pages {b[0]} and {b[1]}'
    return None


def main():
    rows = [r for r in bfpage.rows() if isinstance(r.get('printed'), int)]
    if sys.argv[1] == '--check':
        A, n = anchors(rows)
        same = sum(1 for i in range(1, len(A) - 1) if A[i - 1][1] == A[i + 1][1])
        print(f'{len(rows)} records, {n} placed in the text, {len(A)} of them in page order, {n - len(A)} out of order and not used; '
              f'{same} would have been proved by their neighbours alone')
        off = sorted({pg for _, pg in A})
        print(len(off), 'different pages of', off[0], 'to', off[-1])
        return
    print(json.dumps(prove(' '.join(sys.argv[1:]))))


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print(__doc__); sys.exit(2)
    main()
