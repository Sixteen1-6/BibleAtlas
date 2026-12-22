"""assemble_wpl.py <tree> <out folder> [--merge]: the checked wordplay finds (work/wpl-<k>/checked.json) as one hand-off.

Writes new-passages.json, additions.json and the reads record (docs/evidence shape, one record per cite). With --merge
adds them to <tree>/config/layers.json (read from git HEAD of that tree, so a second run starts clean) in main's layout
and writes the reads file into <tree>/docs/evidence. The date is the day of the last read."""
import collections, glob, json, os, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
WP = os.path.join(os.path.dirname(HERE), 'wp')
sys.path.insert(0, os.path.join(WP, 'tc'))
import layersfmt
TREE, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
SOURCE = 'Sources: the BSB, the Hebrew and Greek texts from STEPBible (Tyndale House, Cambridge), and the writers named under each note.'
LAYER_KEYS = ['kind', 'strength', 'refs', 'words', 'evidence', 'cites', 'text']
TIME = re.compile(r'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ')
problems, reads, passages, additions = [], [], [], collections.OrderedDict()
base = json.loads(subprocess.run(['git', '-C', TREE, 'show', 'HEAD:config/layers.json'], capture_output=True, text=True, check=True).stdout)
have = {p['id']: p for p in base['passages']}


def fos_at(at):
    m = re.search(r'(\w[\w\u00e9]*) \(([^)]*)\)\s*$', at or '')
    return f'under {m.group(1)} ({m.group(2)})' if m and not at.startswith('under ') else at


def layer_out(pid, idx, l):
    cites = []
    for c in l['cites']:
        if c.get('counts') is False:
            problems.append(f'{pid} #{idx}: a cite marked counts false ({c["source"]}) was left out')
            continue
        x = {'source': c['source'], 'on': c['on']}
        if c.get('at'):
            x['at'] = fos_at(c['at']) if c['source'] == 'bullinger-fos' else c['at']
        for f in ('url', 'work'):
            if c.get(f):
                x[f] = c[f]
        cites.append(x)
        t = c.get('time') or ''
        if not TIME.fullmatch(t):
            problems.append(f'{pid} #{idx} {c["source"]}: bad time {t!r}')
        rec = {'passage': pid, 'note': idx, 'kind': l['kind'], 'source': c['source'], 'on': c['on']}
        if 'at' in x:
            rec['at'] = x['at']
        rec.update(url=c.get('page') or c.get('url'), fetched=t[:10], time=t, status='added',
                   read_for='Wordplay thread, the wordplay finds of the figure catalogue: the note cites this comment',
                   read_how='read on this page while the note was written, and read again there by a second reader, who found each part of the quotation',
                   verdict=c.get('verdict', 'respects'))
        rec['pointer' if c.get('pointer') else 'quote'] = c.get('pointer') or c.get('quote')
        if c.get('remark'):
            rec['remark'] = c['remark']
        if rec['verdict'] != 'respects':
            problems.append(f'{pid} #{idx} {c["source"]}: verdict {rec["verdict"]}')
        reads.append(rec)
    return {k: (cites if k == 'cites' else l[k]) for k in LAYER_KEYS if k in l}


seen = set()
for f in sorted(glob.glob(f'{HERE}/work/wpl-*/checked.json'), key=lambda x: int(re.search(r'wpl-(\d+)', x).group(1))):
    d = json.load(open(f))
    for p in d.get('passages', []):
        if p['id'] in have or p['id'] in seen:
            problems.append(f"{p['id']} is already a passage")
            continue
        seen.add(p['id'])
        passages.append({'id': p['id'], 'section': p['section'], 'ref': p['ref'], 'saying': p['saying'], 'source': SOURCE, 'reviewed_by': [],
                         'layers': [layer_out(p['id'], i, l) for i, l in enumerate(p['layers'])]})
    for a in d.get('additions', []):
        live = have.get(a['passage_id'])
        if not live:
            problems.append(f"addition to {a['passage_id']}: no such passage")
            continue
        got = additions.setdefault(a['passage_id'], {'passage_id': a['passage_id'], 'ref': a['ref'], 'layers': []})
        start = len(live['layers']) + len(got['layers'])
        got['layers'].extend(layer_out(a['passage_id'], start + i, l) for i, l in enumerate(a['layers']))
additions = list(additions.values())
days = sorted({r['fetched'] for r in reads}) or ['']
day = days[-1]
name = f'layers-reads-wordplay-finds-{day}.json'
reads_file = {
    '_comment': [
        "Pages read for the Wordplay thread's notes on the wordplay finds of the figure catalogue: one record per citation. passage and note: the passage id and the 0-based index of the note in its layers list in config/layers.json; kind: the note's kind; source, on and at: the citation as config/layers.json gives it; url: the page the citation links to.",
        "fetched and time: the day the page was read and the UTC time taken right after the read. Pages were read with a text reader that returns the page's text but no HTTP status or hash. Each note was written by one reader and checked by a second, who read the linked pages again.",
        "quote: the writer's words, for public-domain works, as found on the page; pointer: for the Pulpit Commentary, where on the page the point is made, never its words. verdict (founder's decision 20): whether the cited comment respects or denies Scripture, judged on its own words.",
    ],
    'kind': 'reads', 'batch': f'Wordplay, the finds of the figure catalogue, read {days[0]}' + (f' to {day}' if len(days) > 1 else ''), 'from': days[0], 'to': day, 'records': reads,
}
for fn, o in (('new-passages.json', {'passages': passages}), ('additions.json', {'additions': additions}), (name, reads_file)):
    json.dump(o, open(f'{OUT}/{fn}', 'w'), ensure_ascii=False, indent=1)
kinds = collections.Counter(l['strength'] for p in passages for l in p['layers'][1:]) + collections.Counter(l['strength'] for a in additions for l in a['layers'])
print(f'{len(passages)} passages, {sum(len(p["layers"]) for p in passages)} notes; {len(additions)} additions, {sum(len(a["layers"]) for a in additions)} notes; {len(reads)} reads; {dict(kinds)}')
for x in problems:
    print('problem:', x)
if '--merge' in sys.argv:
    for a in additions:
        have[a['passage_id']]['layers'].extend(a['layers'])
    base['passages'].extend(passages)
    open(f'{TREE}/config/layers.json', 'w').write(layersfmt.dumps(base))
    json.dump(reads_file, open(f'{TREE}/docs/evidence/{name}', 'w'), indent=1, ensure_ascii=False)
    print('merged into', TREE)
