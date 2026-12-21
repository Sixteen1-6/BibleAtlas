#!/usr/bin/env python3
"""ship.py <hand-off number> <part>[,<part>...] <worktree> <base ref> <out dir> [--forms <forms.json>]

Assembles one cited hand-off of the figure catalogue on <base ref> (main, or main plus the hand-offs before it as
local commits that are never pushed) and makes the folder the Layers thread applies:
- resets <worktree> to <base ref>, builds and verifies it first (the "before" numbers);
- runs assemble_every.py for each part in order (hand-off 5 is parts 05 and 05b), so a later part sees an earlier
  part's notes as already there; the parts' evidence files are joined into one;
- builds, verifies, runs cargo test and the poetry line rule;
- writes hNN.patch (patience diff against <base ref>), insert/ (notes.json, the evidence file, insert_notes.py),
  report.json (each part's assembler report and the results), tested.sha256 (the changed files as tested);
- applies the patch to a second checkout of <base ref> and compares every changed file byte for byte;
- commits the result in <worktree> as a local commit, so the next hand-off can be tested on top of it.
Prints a summary; the README is written by hand from report.json."""
import hashlib, json, os, re, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
W = os.path.dirname(HERE)
TARGET = '/home/claude/bibleatlas/target'
RAW = '/tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad/lw/data/raw'
argv = sys.argv[1:]
forms = None
if '--forms' in argv:
    i = argv.index('--forms')
    forms = argv[i + 1]
    del argv[i:i + 2]
NUM, parts, wt, base, out = argv[0], argv[1].split(','), argv[2], argv[3], argv[4]
base = subprocess.run(['git', 'rev-parse', base], cwd=wt, capture_output=True, text=True, check=True).stdout.strip()
os.makedirs(out, exist_ok=True)
log = open(f'{out}/ship.log', 'a')
ENV = dict(os.environ, CARGO_TARGET_DIR=TARGET)


def sh(cmd, cwd=wt, check=True):
    log.write(f'\n$ {cmd}\n')
    log.flush()
    r = subprocess.run(cmd, shell=True, cwd=cwd, env=ENV, capture_output=True, text=True)
    log.write(r.stdout + r.stderr)
    log.flush()
    if check and r.returncode:
        sys.exit(f'failed ({r.returncode}): {cmd}\n{(r.stdout + r.stderr)[-3000:]}')
    return r.stdout + r.stderr


def build_verify(tag):
    b = sh('cargo run --release -q -p atlas-cli -- build')
    v = sh('cargo run --release -q -p atlas-cli -- verify')
    bid = re.search(r'build ([0-9a-f]{12})', b)
    fig = re.search(r'figures: [^\n]*', b)
    chk = re.search(r'(\d+) checks passed', v)
    seen = re.findall(r'[^\n]*seen in the words[^\n]*', b, re.I)
    res = {'build': bid and bid.group(1), 'figures': fig and fig.group(0), 'checks': chk and int(chk.group(1)),
           'seen': seen[:3]}
    print(tag, json.dumps(res))
    return res


def sha(p):
    return hashlib.sha256(open(p, 'rb').read()).hexdigest()


# 1. a clean tree at the base, with the pinned raw data beside it
sh(f'git reset -q --hard {base} && git clean -qfd')
os.makedirs(f'{wt}/data', exist_ok=True)
if not os.path.exists(f'{wt}/data/raw'):
    os.symlink(RAW, f'{wt}/data/raw')
before = build_verify('before')

# 2. the parts, in order
reports = {}
for p in parts:
    o = f'{out}/assemble-{p}'
    cmd = f'python3 -I {HERE}/assemble_every.py {p} {wt} {o}' + (f' --forms {forms}' if forms else '')
    print(sh(cmd, cwd=HERE).strip().splitlines()[-2:])
    reports[p] = json.load(open(f'{o}/report.json'))

# 3. one evidence file for the hand-off
evs = sorted(f for f in os.listdir(f'{wt}/docs/evidence') if re.match(r'figures-wordplay-every-h(%s)-' % '|'.join(map(re.escape, parts)), f)
             and subprocess.run(['git', 'ls-files', '--error-unmatch', f'docs/evidence/{f}'], cwd=wt, capture_output=True).returncode)
date = re.search(r'(\d{4}-\d{2}-\d{2})\.json$', evs[0]).group(1)
ev_name = f'figures-wordplay-every-h{NUM}-{date}.json'
merged = None
for f in evs:
    d = json.load(open(f'{wt}/docs/evidence/{f}', encoding='utf-8'))
    if merged is None:
        merged = d
        merged['_comment'][0] = merged['_comment'][0].replace(f'hand-off {parts[0]} ', f'hand-off {NUM} ')
    else:
        merged['checked'] += d['checked']
    os.remove(f'{wt}/docs/evidence/{f}')
with open(f'{wt}/docs/evidence/{ev_name}', 'w', encoding='utf-8') as o:
    o.write(json.dumps(merged, ensure_ascii=False, indent=2) + '\n')

# 4. build, verify, test, poetry rule
after = build_verify('after')
t = sh('cargo test --workspace --release 2>&1', check=False)
tests = re.findall(r'test result: (\w+)\. (\d+) passed; (\d+) failed', t)
print('tests', tests)
poetry = sh(f'python3 -I {W}/fig/poetrycheck.py {wt}/config/figures', cwd=W, check=False).strip().splitlines()[-1:]
print('poetry', poetry)

# 5. the patch, the insert pack, the hashes
sh('git add -A')
changed = sh(f'git diff --cached --name-only {base}').split()
patch = sh(f'git diff --cached --patience --binary {base}')
open(f'{out}/h{NUM}.patch', 'w', encoding='utf-8').write(patch)
with open(f'{out}/tested.sha256', 'w') as o:
    for f in changed:
        o.write(f'{sha(f"{wt}/{f}")}  {f}\n')
os.makedirs(f'{out}/insert', exist_ok=True)
files, new_forms = {}, []
for f in changed:
    m = re.match(r'config/figures/(\w+)\.json$', f)
    if m:
        old = subprocess.run(['git', 'show', f'{base}:{f}'], cwd=wt, capture_output=True, text=True)
        old_ids = {n['id'] for n in json.loads(old.stdout)['notes']} if old.returncode == 0 else set()
        files[m.group(1)] = [n for n in json.load(open(f'{wt}/{f}', encoding='utf-8'))['notes'] if n['id'] not in old_ids]
if 'config/figure-forms.json' in changed:
    old = json.loads(subprocess.run(['git', 'show', f'{base}:config/figure-forms.json'], cwd=wt, capture_output=True, text=True).stdout)
    have = {x['id'] for x in old['forms']}
    new_forms = [x for x in json.load(open(f'{wt}/config/figure-forms.json', encoding='utf-8'))['forms'] if x['id'] not in have]
with open(f'{out}/insert/notes.json', 'w', encoding='utf-8') as o:
    o.write(json.dumps({'files': files, 'forms': new_forms, 'evidence': ev_name}, ensure_ascii=False, indent=2) + '\n')
shutil.copyfile(f'{wt}/docs/evidence/{ev_name}', f'{out}/insert/{ev_name}')
shutil.copyfile(f'{HERE}/insert_notes.py', f'{out}/insert/insert_notes.py')

# 6. the patch and the insert pack each give the tested files, on a second checkout of the base
chk = f'{out}/.applycheck'
subprocess.run(['git', 'worktree', 'remove', '--force', chk], cwd=wt, capture_output=True)
sh(f'git worktree add -q --detach {chk} {base}')
sh(f'git apply {out}/h{NUM}.patch', cwd=chk)
bad_patch = [f for f in changed if not os.path.exists(f'{chk}/{f}') or sha(f'{chk}/{f}') != sha(f'{wt}/{f}')]
sh(f'git reset -q --hard {base} && git clean -qfd', cwd=chk)
sh(f'python3 -I {out}/insert/insert_notes.py {out}/insert/notes.json {chk}', cwd=out)
bad_insert = [f for f in changed if not os.path.exists(f'{chk}/{f}') or sha(f'{chk}/{f}') != sha(f'{wt}/{f}')]
sh(f'git worktree remove --force {chk}')
print('patch mismatches', bad_patch, 'insert mismatches', bad_insert)

# 7. a local commit, never pushed, for the next hand-off to stand on
sh(f'git -c user.name=wordplay -c user.email=wordplay@localhost commit -q -m "local test commit: hand-off {NUM}"')
head = sh('git rev-parse HEAD').strip()
res = {'hand_off': NUM, 'parts': parts, 'base': sh(f'git rev-parse {base}').strip(), 'local_commit': head,
       'before': before, 'after': after, 'tests': tests, 'poetry': poetry, 'changed_files': len(changed),
       'patch_mismatches': bad_patch, 'insert_mismatches': bad_insert, 'evidence': ev_name,
       'evidence_records': len(merged['checked']), 'assembler': reports}
with open(f'{out}/report.json', 'w', encoding='utf-8') as o:
    o.write(json.dumps(res, ensure_ascii=False, indent=2) + '\n')
print('done', head, len(changed), 'files')
