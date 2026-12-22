#!/usr/bin/env python3
"""Cut the marked words of a "Giving the reason" hand-off to the reason word before anyone reads it.

Usage: python3 -I ctrim.py NN OUTDIR

The search marked a stretch around the reason word it found (", for I am"), or the whole verse. Each place's words
become the reason word at the spot the search found ("for", "because", "That is why"), with a word or two after it
where the same letters stand earlier in the verse, since the display lights the first match. A place whose reason word
cannot be found is left as it was. Writes OUTDIR/words-NN.jsonl; run the other tools with SEEN_WORK=OUTDIR.
"""
import importlib.util, json, os, re, sys, collections
H = os.path.dirname(os.path.abspath(__file__)); s = importlib.util.spec_from_file_location('wshow', f'{H}/wshow.py'); W = importlib.util.module_from_spec(s); s.loader.exec_module(W)
nn, out = sys.argv[1:3]; os.makedirs(out, exist_ok=True); c = collections.Counter(); odd = []
R = re.compile(r"\b(?:(?:[Tt]hat|[Tt]his) is why|[Ff]or this (?:very )?(?:reason|purpose|cause)|[Ff]or (?:that|the same) reason|[Ii]n order (?:that|to)|[Ss]o then|[Bb]ecause of (?:this|that|these)|[Bb]ecause|[Tt]herefore|[Ss]ince|[Ff]or)\b")
with open(f'{out}/words-{nn}.jsonl', 'w', encoding='utf-8') as f:
    for l in open(f'{W.WORK}/words-{nn}.jsonl', encoding='utf-8'):
        r = json.loads(l); b, ch, v1, v2 = W.parse(r['ref']); T = [W.verse(b, ch, v)[0] for v in range(v1, v2 + 1)]; new = []
        for m in r['matched']:
            t = next((t for t in T if m['match'] and m['match'] in t), None)
            if t is None: continue
            a = t.index(m['match']); k = R.search(t, max(0, a - 1)) if a and t[a - 1].isalpha() else R.search(t, a)
            if not k or k.start() > a + len(m['match']) + 3: continue
            e = k.end(); w = t[k.start():e]
            while any(x.find(w) != -1 and (x is not t or x.find(w) != k.start()) for x in T[:T.index(t) + 1]) and e < len(t):
                n = re.compile(r"[\s,;:—“‘]*[\w’'-]+").match(t, e)
                if not n: break
                e = n.end(); w = t[k.start():e]
            if w not in new: new.append(w)
        if new and new != r['words']: c['cut'] += 1; r['words'] = new
        elif new: c['as it was'] += 1
        else: c['no reason word found'] += 1; odd.append((r['ref'], r['words'][0][:60], r['matched'][:1]))
        c[f'{max(len(w.split()) for w in r["words"])} words'] += 1
        f.write(json.dumps(r, ensure_ascii=False) + '\n')
print(nn, dict(c)); print(odd[:12])
