#!/usr/bin/env python3
"""readme.py <NUM> <parts> <title> <before text> <ship out dir> <shared folder>: writes the README of a packaged
hand-off from its own files (report.json, insert/, the batches and the set-aside list), so no count is typed by hand,
and copies the folder the Layers thread uses to the shared folder. <title> is like "metonymy, second part (Isaiah to
1 Corinthians)"; <before text> names what must be merged first."""
import collections, json, os, shutil, sys
HERE = os.path.dirname(os.path.abspath(__file__))
W = os.path.dirname(HERE)
sys.path.insert(0, f'{W}/fig')
import figpost
NUM, parts, title, first, out, dest = sys.argv[1], sys.argv[2].split(','), *sys.argv[3:7]
extra = f' {sys.argv[7]}' if len(sys.argv) > 7 else ''  # a sentence on leads from other hand-offs, or on what the notes rest on
C = collections.Counter
J = '/root/.claude/projects/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/subagents/workflows'
NAME = {'bullinger-fos': 'Bullinger', 'barnes': "Barnes' Notes", 'jfb': 'Jamieson, Fausset and Brown', 'keil-delitzsch': 'Keil and Delitzsch',
        'catena-aurea': 'Catena Aurea', 'forbes': 'Forbes', 'augustine': 'Augustine', 'lowth': 'Lowth'}
nm = lambda s: NAME.get(s, s.replace('-', ' ').title())
load = lambda p: json.load(open(p, encoding='utf-8'))
r = load(f'{out}/report.json')
pack = load(f'{out}/insert/notes.json')
N = [x for v in pack['files'].values() for x in v]
ev = load(f"{out}/insert/{pack['evidence']}")['checked']
date = pack['evidence'][-15:-5]
lst = lambda c, f=str: ', '.join(f'{f(k)} {v}' for k, v in c.most_common())
H = f'/mnt/project-files/bible-atlas/figures/every/work/handoff-{NUM}.jsonl'
# a part that comes from no file of the catalogue (hand-off 50 and the left-over part) says itself where it comes from
OWN = load(f'{HERE}/h{parts[0]}/readme-own.json') if os.path.exists(f'{HERE}/h{parts[0]}/readme-own.json') else {}
total = OWN.get('total') or sum(1 for x in open(H) if x.strip())
aside = []
for p in dict.fromkeys([NUM] + parts):
    f = f'{HERE}/h{p}/skipped-bsb.json'
    if os.path.exists(f):
        aside += load(f)
read = total - len(aside)
# a set-aside entry of the later first passes says why: lost (the BSB put the figure into plain words) or passing (the writer only names the verse)
K = C(x.get('verdict') or 'lost' for x in aside)
WHY = [('lost', 'because the BSB has already put the figure into plain words'), ('passing', 'because the writer only names the verse while explaining another'),
       ('joined', 'because the remark belongs to a verse that another candidate already stands on, so the two were joined'),
       ('told', 'because a live Layers note already tells the play'), ('no-play', 'because the words of the play are not both in the text, or the writer does not call them a play')]
unknown = set(K) - {k for k, _ in WHY}
assert not unknown, unknown
parts_why = [f'{K[k]} {w}' for k, w in WHY if K[k]]
why = f"{len(aside)} of the {total} candidates were set aside" + (' ' + WHY[0][1] if set(K) <= {'lost'} else ': ' + ', '.join(parts_why))
# drafted against kept, from the batches that went in
drafted = kept = same = 0
body = lambda n: json.dumps({k: n.get(k) for k in ('short', 'about', 'figure', 'sides', 'lines', 'refs', 'evidence', 'limit', 'strength')} |
                            {'q': [(c['source'], c.get('on'), c['quote']) for c in n.get('cites', [])]}, sort_keys=True)
for p in parts:
    R = figpost.journal_results([q for q in (f'{J}/{x}/journal.jsonl' for x in load(f'{HERE}/h{p}/runs.json')) if os.path.exists(q)])
    for k in r['assembler'][p]['batches']:
        if not r['assembler'][p]['batches'][k]['notes'] and not os.path.exists(f'{HERE}/h{p}/work/{k}/checked.json'):
            continue
        d = load(f'{HERE}/h{p}/work/{k}/draft.json')['notes']
        c = (R.get(f'check:{k}') or load(f'{HERE}/h{p}/work/{k}/checked.json'))['notes']
        db = {n['id']: body(n) for n in d}
        drafted += len(d); kept += len(c); same += sum(db.get(n['id']) == body(n) for n in c)
A = r['assembler'].values()
tot = lambda k: sum(len(a.get(k, [])) for a in A)
one = C(tuple(sorted({c['source'] for c in x['cites']})) for x in N if x['strength'] == 'some interpreters')
solo = '; '.join(f"{' and '.join(nm(s) for s in k)} {v}" for k, v in one.most_common())
under = sum(any(c['on'] != x['ref'] for c in x['cites']) for x in N)
web = C(e['found_in'].split('/')[2] for e in ev if 'github' not in e['found_in'])
main_form = C(x['form'] for x in N)
num = lambda x: f'{x:,}'
od = f", {tot('originals_dropped')} without its note on the Greek, since the build counts no root of a word only other editions have" if tot('originals_dropped') else ''
b, a = r['before'], r['after']
seen = lambda s: s['seen'][0].split('; ')[-1].split(' ')[0] if s['seen'] else '?'
t = f"""# Figure catalogue, hand-off {int(NUM)}: {title} ({date})

For the Layers thread, which owns `config/figures/` and `config/figure-forms.json`. The Wordplay thread changes none of those files on `main`; this folder holds a patch for Layers to apply, re-check and merge as one PR{first}.

## What it adds

- {len(N)} new notes at Deep, from {OWN.get('from') or f'`work/handoff-{NUM}.jsonl` of the catalogue ({total} candidates)'}: {lst(C(x['kind'] for x in N))}.
- Forms: {lst(main_form)}. {'New forms: ' + ', '.join(f['id'] for f in pack['forms']) + '.' if pack['forms'] else 'No new forms.'} No note already on `main` changes.
- Strength, counted from distinct writers as the build resolves them: {lst(C(x['strength'] for x in N))}.
- Cites: {', '.join(f'{nm(k)} {v}' for k, v in C(c['source'] for x in N for c in x['cites']).most_common())}.
- {len(pack['files'])} book files: {', '.join(f'{k} {len(v)}' for k, v in pack['files'].items())}.
- `docs/evidence/{pack['evidence']}`: {len(ev)} records, one for every cite{': ' + str(len(ev) - sum(web.values())) + ' in pinned copies on GitHub, ' + lst(web) + ' (pages a checking reader fetched, by the fetch log)' if web else ', all in pinned copies on GitHub'}.

## How it was checked

1. {OWN.get('first') or f"First pass: {why}. They are listed with the reader's reason in `set-aside.json`, so they can be looked at again."}
2. {OWN.get('read') or f'''A writer for each batch of 8 read the other {read} against the BSB verse, checked the quote, looked for more writers, and drafted {drafted} notes. The rest were dropped with a reason: the figure is not in the BSB's words, the writer names the verse only in passing, or a live note already says it.'''}{extra}
3. A skeptic for each batch re-read every quote in its source, every claim against the quotes, the BSB words in the `figure` field and the strength against the writer count: {kept} kept ({kept - same} corrected, {same} unchanged), {drafted - kept} dropped.
4. The third reader was skipped, as for the hand-offs before, because Layers re-reads every note before merging.
5. Assembly (`assemble_every.py`): {tot('dropped_cites')} cites dropped, {tot('held')} notes held, {tot('needs_writer')} left without a writer, {tot('duplicates')} duplicates of a live or earlier note skipped, {tot('renamed')} renamed because the id was taken{od}. Details are in `report.json`.

## Results

On a clean checkout of `{r['base'][:7]}`{' (a local commit: `main` with the hand-offs before this one)' if first else ' (`main`)'}:

- Before: build `{b['build']}`, {b['figures'].split(' notes')[0].split(': ')[1]} figure notes, `atlas verify` {num(b['checks'])} checks passed.
- After: build `{a['build']}`, "{a['figures']}", `atlas verify` {num(a['checks'])} checks passed. "Figures seen in the words" leaves out {seen(a)} places where a cited note now has the same form ({seen(b)} before).
- `cargo test --workspace --release`: {', '.join(x[1] for x in r['tests'] if x[1] != '0')} passed, {sum(int(x[2]) for x in r['tests'])} failed.
- The poetry line rule: {r['poetry'][0]}.
- `git apply h{NUM}.patch` on a second checkout, and `insert/insert_notes.py` on another, each give files byte for byte the same as the tree tested (`tested.sha256`, {r['changed_files']} files).
- `cargo clippy` was not run: the patch changes no Rust.

## If the patch no longer applies

`python3 insert/insert_notes.py insert/notes.json <repo>` puts the same notes in without the patch.

## For Layers to look at

1. {under} notes quote a remark that sits under another verse heading in the pinned copy, so the cite's `on` names that heading. The build accepts these.
2. {sum(one.values())} notes rest on one writer, named in the evidence: {solo}.

## Files

`h{NUM}.patch` (`git apply --3way`), `insert/`, `set-aside.json`, `report.json`, `tested.sha256`. Tools: `tools/wordplay/every/` on branch `claude/project-thread-1eyqzh`.
"""
assert '\u2014' not in t
open(f'{out}/README.md', 'w', encoding='utf-8').write(t)
json.dump(aside, open(f'{out}/set-aside.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
os.makedirs(f'{dest}/insert', exist_ok=True)
for f in ('README.md', f'h{NUM}.patch', 'report.json', 'tested.sha256', 'set-aside.json', 'insert/notes.json', 'insert/insert_notes.py', f"insert/{pack['evidence']}"):
    shutil.copyfile(f'{out}/{f}', f'{dest}/{f}')
print(t)
