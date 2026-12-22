#!/usr/bin/env python3
"""pack.py HNN OUTDIR [SIZE [FOLDER]]: everything a reader of a cited hand-off needs, on paper, so that no reader has to look a source up.
For each note: its fields with lengths, its form with Bullinger's definition, the BSB verses, and each cite with the writer
the cite list names, whether the quotation stands word for word in the pinned copy, and the copy's own words around it.
Prints every mechanical problem: a quotation not found, a strength that is not the writers' count, a length, an em dash,
marked words that are not the BSB's, quoted words that are in no verse the note names. Writes OUTDIR/batches/NN.txt (SIZE notes each) and OUTDIR/index.json."""
import collections, difflib, glob, hashlib, html, json, os, re, sqlite3, sys, unicodedata
C = os.environ.get('CITED_DIR', 'cited')
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'figures-seen'))
import resolve, parse
import wshow as W
H = os.environ.get('CITED_HANDOFFS', 'every')
MAP = {l.split('\t')[1].strip(): l.split('\t')[0] for l in open(f'{C}/dl/map.tsv')}
CACHE = {}

def strip(t):
    t = re.sub(r'(?s)<(script|style).*?</\1>', ' ', t)
    t = re.sub(r'<br ?/?>|</p>|</h\d>|</tr>', '\n', t)
    return html.unescape(re.sub(r'<[^>]+>', '', t))

def raw(url):
    """the copy's text in pieces: [(label, text)]"""
    h = MAP.get(url)
    if not h: return None
    p = f'{C}/dl/f/{h}'; r = []
    if url.endswith('.md'): r = [(url.rsplit('/', 2)[1] + ' ' + url.rsplit('/', 1)[1], strip(open(p, encoding='utf-8', errors='replace').read()))]
    elif url.endswith('.jsonl'):
        for l in open(p, encoding='utf-8'):
            x = json.loads(l); r.append((f"{x.get('citation')} | {x.get('father') or x.get('author') or x.get('source') or ''}", strip(x.get('text') or '')))
    elif url.endswith('.json'):
        for e in json.load(open(p, encoding='utf-8'))['entries']: r.append((f"{e['book']} {e['chapter']}:{e['verse']}", strip(e['body'])))
    elif url.endswith('.zip'):
        f = [x for x in glob.glob(f'{C}/dl/z/{h}/*') + glob.glob(f'{C}/dl/z/{h}/.SQLite3')][0]
        con = sqlite3.connect(f'file:{f}?mode=ro', uri=True)
        if 'commentaries' in {t[0] for t in con.execute("select name from sqlite_master where type='table'")}:
            for b, c1, v1, c2, v2, t in con.execute('select * from commentaries'): r.append((f'bk{b} {c1}:{v1}-{v2}', strip(t or '')))
        else:
            for ch, t in con.execute('select Chapter, Content from Reference'): r.append((strip(str(ch)), strip(t if isinstance(t, str) else (t or b'').decode('utf-8', 'replace'))))
    return r

def units(url):
    """the same pieces, each with its letters and digits and a map back to the text; kept, since a hand-off uses a copy many times"""
    if url not in CACHE:
        r = raw(url); CACHE[url] = None if r is None else [(a, t, *norm(t)) for a, t in r]
    return CACHE[url]

def norm(t):
    """letters and digits only, with a map back to the text"""
    o, m = [], []
    for i, ch in enumerate(t):
        for d in unicodedata.normalize('NFKD', ch):
            if unicodedata.combining(d): continue
            if d.isalnum(): o.append(d.lower()); m.append(i)
    return ''.join(o), m

def find(url, quote, on):
    us = units(url)
    if us is None: return None
    parts = [norm(p)[0] for p in re.split(r'\s*(?:\.\.\.|…|\. \. \.)\s*', quote) if norm(p)[0]]
    hits = []
    for lab, t, n, m in us:
        at, ok, a0 = 0, True, None
        for p in parts:
            i = n.find(p, at)
            if i < 0: ok = False; break
            a0 = i if a0 is None else a0; at = i + len(p)
        if ok: hits.append((lab, t, m[a0], m[at - 1]))
    return hits

def window(t, a, z, before=650, after=450):
    s = re.sub(r'\s+', ' ', t[max(0, a - before):a]); q = re.sub(r'\s+', ' ', t[a:z + 1]); e = re.sub(r'\s+', ' ', t[z + 1:z + 1 + after])
    if len(q) > 1600: q = q[:900] + ' [...] ' + q[-600:]
    return ('…' if a > before else '') + s + ' >>>' + q + '<<< ' + e

def bare(s):
    """letters and digits only, as the build's normalize() compares words"""
    return ' '.join(''.join(ch.lower() if ch.isalnum() else ' ' if ch.isspace() or ch in '\u2014\u2013' else '' for ch in s).split())

def unquoted(n):
    """words a note quotes (four or more) that are not the BSB's in any verse the note names, as the build checks them"""
    named = [n['ref']] + list(n.get('refs') or []) + [s['ref'] for s in n.get('sides') or []]
    T = []
    for r in named:
        b, c, a, z = W.parse(r) or (*W.parse(r + ':1')[:2], 1, 200)  # a bare chapter
        T.append(' ' + bare(' '.join((W.verse(b, c, v) or ('',))[0] for v in range(a, z + 1))) + ' ')
    fg = n.get('figure') or {}
    F = [(k, n.get(k)) for k in ('short', 'about', 'evidence', 'limit')] + [('original note', (n.get('original') or {}).get('note')), ('figure means', fg.get('means'))]
    return [(k, q) for k, s in F if s for q in re.findall('[“"]([^”"]*)[”"]', s) if len(bare(q).split()) >= 4 and not any(' ' + bare(q) + ' ' in t for t in T)]

MISS = [0, 0]

def main(hn, out, size=10, src=None):
    """src: the folder that holds notes.json, when it is not the hand-off's own insert folder"""
    src = src or f'{H}/{hn}/insert'
    forms = {f['id']: f for f in json.load(open(os.path.join(os.environ.get('BIBLEATLAS_REPO', '.'), 'config/figure-forms.json')))['forms']}
    D = json.load(open(f'{src}/notes.json'))
    for g in sorted(glob.glob(f'{H}/h*/insert/notes.json')): forms.update((f['id'], f) for f in json.load(open(g)).get('forms') or [] if f['id'] not in forms)  # forms an earlier or this hand-off brings, not yet in the app
    ev = json.load(open(f'{src}/' + D['evidence']))['checked']
    rec = collections.defaultdict(list)
    ev = [r for r in ev if 'note' in r]  # a new form's own definition has a record too
    for r in ev: rec[(r['note'], r['source'], r['on'])].append(r)
    notes = [(b, n) for b, ns in (D['files'].items() if isinstance(D['files'], dict) else D['files']) for n in ns]
    def key(n):
        b, c, v1, _ = W.parse(n['ref']); return (W.books.index(b), c, v1, n['id'])
    notes.sort(key=lambda x: key(x[1]))
    prob, texts = [], []
    for b, n in notes:
        P = lambda m: prob.append(f"{n['id']}: {m}")
        o = [f"=== {n['id']}  | {n['kind']} / {n['form']} | strength \"{n['strength']}\" | ref {n['ref']}"]
        f = forms[n['form']]; o.append(f"form: {f['term']} (label \"{f['label']}\"): {f['about']} Bullinger: \"{(f.get('defined') or {}).get('quote')}\"")
        bk, c, v1, v2 = W.parse(n['ref'])
        vs = {v: W.verse(bk, c, v) for v in range(max(1, v1 - 2), v2 + 2)}
        for v, x in vs.items():
            if x: o.append(f"BSB {n['ref'].rsplit(' ', 1)[0]} {c}:{v}{' (the note)' if v1 <= v <= v2 else ' (near it)'}: {x[0]}")
        for k, mx in (('short', 52), ('about', 300), ('limit', 300), ('evidence', 400)):
            if k in n:
                o.append(f'{k} ({len(n[k])}): {n[k]}')
                if len(n[k]) > mx: P(f'{k} {len(n[k])} characters')
                if '—' in n[k]: P(f'{k} em dash')
        for k in ('refs', 'lines', 'pairs', 'figure', 'sides', 'original'):
            if n.get(k): o.append(f'{k}: {json.dumps(n[k], ensure_ascii=False)}')
        if n['form'] in ('exchange-of-accidence', 'exchange-of-parts-of-speech'):  # the form of every original word, so that a reader can check what the note says of it
            tags = (n.get('original') or {}).get('strong') or []; o.append('words of the verse in the original, with their forms (<== the note tags this word):')
            for v in range(v1, min(v2, v1 + 5) + 1):
                fs, miss = parse.forms(bk['step'], c, v, (W.verse(bk, c, v) or ('', []))[1]); MISS[0] += miss; MISS[1] += len(fs)
                for w, code, x in fs:
                    st = W.lem['key'][w[3]]; hit = ' <==' if any(st[:5] == t[:5] for t in tags) else ''
                    o.append(f"   {c}:{v} {w[0]} {w[1]} \"{w[2]}\" {st} | {x or code or 'form not found'}{hit}")
        for k, q in unquoted(n): P(f'{k} quotes words not in the BSB of the verses it names: {q!r}')
        fg = n.get('figure')
        if fg:
            fb, fc, f1, f2 = W.parse(fg['ref'])
            if not any(fg['words'] in (W.verse(fb, fc, v) or ('',))[0] for v in range(f1, f2 + 1)): P(f"figure.words {fg['words']!r} not in {fg['ref']}")
            if any((W.verse(fb, fc, v) or ('',))[0].count(fg['words']) > 1 for v in range(f1, f2 + 1)): P(f"figure.words {fg['words']!r} stand more than once in the verse")
            if len(fg['means']) > 160: P(f"means {len(fg['means'])}")
        keys = set()
        for i, ct in enumerate(n['cites']):
            r = resolve.resolve(ct); who = ', '.join(r.get('names') or []) or (r.get('unnamed') or '?')
            if r.get('role') == 'interpreter' and r.get('key'): keys.add(r['key'])
            else: P(f"cite {i} role {r.get('role')}")
            rs = [x for x in rec[(n['id'], ct['source'], ct['on'])] if x['quote'] == ct['quote']] or rec[(n['id'], ct['source'], ct['on'])]
            if not rs: P(f"cite {i} {ct['source']}: no record"); src = None
            else: src = rs[0]['found_in']
            o.append(f"cite {i}: {who} (key {r.get('key')}; {ct['source']}{' / ' + ct['work'] if ct.get('work') else ''}) on {ct['on']}{' at ' + ct['at'] if ct.get('at') else ''}")
            o.append(f"   quote ({len(ct['quote'])}): {ct['quote']}")
            if len(ct['quote']) > 400: P(f'cite {i} quote {len(ct["quote"])}')
            h = find(src, ct['quote'], ct['on']) if src else None
            if h is None:
                o.append(f"   NOT CHECKED HERE (read on the web: {src}); record's context: {rs[0].get('context') if rs else ''}"); 
            elif not h:
                P(f"cite {i} {ct['source']} {ct['on']}: quote not found word for word"); o.append(f"   QUOTE NOT FOUND word for word in the copy; record's context: {rs[0].get('context')}")
            else:
                tag = ct['on'].split(' ')[-1]
                best = next((x for x in h if tag.split('-')[0] in x[0]), h[0])
                o.append(f"   word for word in the copy ({best[0][:80]}), with the words around it: {window(*best[1:])}")
        k = len(keys); want = {0: None, 1: 'some interpreters', 2: 'commonly held'}.get(k, 'widely agreed')
        o.append(f'distinct interpreters cited: {k} ({", ".join(sorted(keys))})')
        if want != n['strength']: P(f"strength {n['strength']} but {k} writers")
        texts.append((n['id'], '\n'.join(o)))
    if MISS[1]: print(f'{MISS[0]} of {MISS[1]} words without a form')
    os.makedirs(f'{out}/batches', exist_ok=True); idx = []
    for i in range(0, len(texts), size):
        p = f'{out}/batches/{i // size:02d}.txt'; open(p, 'w', encoding='utf-8').write('\n\n'.join(t for _, t in texts[i:i + size]) + '\n'); idx.append({'file': p, 'notes': [a for a, _ in texts[i:i + size]]})
    json.dump(idx, open(f'{out}/index.json', 'w'), indent=1)
    print(len(texts), 'notes', len(idx), 'batches', 'chars per batch', [os.path.getsize(x['file']) for x in idx][:8]); print(len(prob), 'mechanical problems'); print('\n'.join(prob[:40]))
    return prob


if __name__ == '__main__':
    a = sys.argv
    main(a[1], a[2], int(a[3]) if len(a) > 3 else 10, a[4] if len(a) > 4 else None)
