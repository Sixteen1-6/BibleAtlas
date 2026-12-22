"""parse.py: the form (tense, person, number, gender, state) of every Hebrew, Aramaic or Greek word of a BSB verse, from STEPBible's tagged texts (CC BY), so that a reader can check what a note says of a form.
forms(book, c, v, words) -> lines, one per word; words is the app's own word list of the verse."""
import collections, glob, os, re, unicodedata
R = glob.glob(os.environ.get('BIBLEATLAS_REPO', '.') + '/data/raw/STEPBible-Data@*')[0]
T, X = collections.defaultdict(list), {}
def load():
    for f in glob.glob(R + '/Morphology codes/*.txt'):
        for l in open(f, encoding='utf-8'):
            m = re.match(r'^([A-Z][\w-]*)\t(Function=.*)', l)
            if m: X[m.group(1)] = re.sub(r'\s*\(hence [^)]*\)', '', m.group(2)).strip()
    for f in glob.glob(R + '/Translators Amalgamated OT+NT/*.txt'):
        ot = 'TAHOT' in f
        for l in open(f, encoding='utf-8'):
            m = re.match(r'^([1-3A-Z]\w\w)\.(\d+)\.(\d+)(?:[(\[{]([\d.]+)[)\]}])?#(\d+)', l)
            if not m: continue
            p = l.rstrip('\n').split('\t'); code = p[5] if ot else p[3].split('=', 1)[-1] if '=' in p[3] else ''
            if ot: s = p[1]
            else: s = p[1].split(' (')[0]
            T[(m.group(1), int(m.group(2)), int(m.group(3)))].append((s, code, p[3] if ot else p[2]))
            if m.group(4): a = m.group(4).split('.'); T[(m.group(1), 'alt', int(a[0]), int(a[1]))].append((s, code, p[3] if ot else p[2]))
key = lambda s: ''.join(ch for ch in unicodedata.normalize('NFD', s) if unicodedata.category(ch) == 'Lo' or ('a' <= ch.lower() <= 'ω'))
def expand(code):
    if not code: return ''
    lang = code[0] if code[0] in 'HA' else ''
    out = []
    for i, part in enumerate(code.split('/')):
        c = part if (i == 0 or not lang) else lang + part
        e = X.get(c) or X.get(part)
        if e and re.search(r'Verb|Noun|Pronoun|Adjective|Suffix|Participle|Article|Infinitive', e): out.append(re.sub(r'(Function|Stem|Form|Gender|Number|State|Person|Tense|Voice|Mood|Case|Type|Extra)=', '', e).replace(' ;', ',').replace(';', ','))
    return ' + '.join(out)
def forms(step, c, v, ws):
    if not T: load()
    rows = T.get((step, c, v)) or T.get((step, 'alt', c, v)) or []
    by = collections.defaultdict(list)
    for r in rows: by[key(r[0])].append(r)
    out, miss = [], 0
    for w in ws:
        k = key(w[0]); r = by[k].pop(0) if by.get(k) else None
        if not r: miss += 1
        out.append((w, r[1] if r else '', expand(r[1]) if r else ''))
    return out, miss
