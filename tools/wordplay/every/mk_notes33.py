#!/usr/bin/env python3
"""mk_notes33.py: the guides ("form notes") and forms.json for hand-offs 33 to 49, whose 150 or so forms are new. Each
guide is the general part below, then one entry a form: its label, term and meaning as Layers staged them, the
definition with Bullinger's own examples (from Layers' checked rules texts), and a line of our own where a form needs
one. Run after trg.py apply; then mk_js5.py."""
import collections, json, os
H = os.path.dirname(os.path.abspath(__file__))
S = os.path.dirname(os.path.dirname(H))
R = '/mnt/project-files/bible-atlas/layers/words/forms/rules'
load = lambda p: json.load(open(p, encoding='utf-8'))
ready = {x['id']: x for x in load(S + '/resume/ready-all.json')['forms']}
live = {x['id']: x for x in load(S + '/lwe/config/figure-forms.json')['forms']}
OPP = {'id': 'opposite-name', 'kind': 'figure', 'label': 'Called by the opposite name', 'term': 'Antiphrasis, or permutation',
       'about': 'A person or thing is called by a name that means the opposite of what it is, or of what the name first meant.',
       'defined': {'source': 'bullinger-fos', 'quote': 'A new and opposite Name for a thing after the original Meaning has ceased',
                   'at': 'Antiphrasis; or, Permutation: i.e. , A New Name for the Old Thing, p. 691',
                   'url': 'https://archive.org/details/figuresofspeechu00bull/page/691/mode/1up',
                   'read': 'the UniqueBible.app module of the 1898 text, at github.com/darrelwright/UniqueBible_Books (commit 4017a67)', 'retrieved': '2026-11-14'}}
ready['opposite-name'] = OPP
LINES = {'frame', 'climbing', 'mirror', 'turns', 'beginnings', 'refrain'}
OLD = 'permutation-i-e-a-new-name-for-the-old-thing'

GENERAL = '''- The forms here are less common figures. For most of them the old commentators do not use the figure's technical name; they say in plain words that the verse does it ("he gives the reason", "he now returns to his subject", "he anticipates an objection"). That is enough: the writer must say, in his own voice and of this very place, that the words do what the form's meaning below describes. The figure's name comes from the form itself. This takes the place of the rule that a writer must name the figure.
- Judge by the meaning given below, not by the everyday sense of the word. A summary of what the verse is about, or the same word (threat, prayer, order, digression, contempt, judgment) used of something else, does not count.
- Most of these figures are made of what is said, not of one word. figure.words are the few BSB words where it is done, the ones a reader should look at (the reason itself, the words that turn back to the subject, the answer to the objection), not the whole verse; means says plainly what they do here ("the reason for the command: the LORD Himself rested"). figure.part only when the writer gives a subdivision for this place.
- about first says what happens or is said in the verse, then what the figure does there and what that shows, as far as the writer says so. It must tell a reader something he would not get from the label alone. When the writer's remark adds nothing to the verse beyond the label, drop the candidate.
- Several candidates may stand on one verse or on verses close together with different forms: keep each that is truly there, and never give the same words two notes that say the same thing.
- A figure that lives in the Hebrew or Greek wording or sound (words that rhyme, begin alike, share endings, change case, gender or number, a word cut short or out of its usual place) needs an original note that names the language, gives the words as the writer gives them and checks them in vw.py. The note stands as long as BSB words stand where the figure was. Use no grammar terms beyond the plainest in short, about and means.
- Say what the words teach as true. Never let a figure explain away a miracle, a command, a prophecy or who God is. A curse, a threat or scorn in the mouth of God, His prophets or the psalmists is told as the writer explains it (God's just judgment, a prayer that He would do right), never as spite.'''
OWN = {
    'cause-shown': 'The note names both halves: what is said or done, and the reason given for it. A plain "for" or "because" with no remark by the writer on what the reason does is not enough.',
    'fuller-explaining': 'The note says which words are explained and which words explain them; both must be in the BSB.',
    'redundancy': 'Say what the added words do (make it sure, make it vivid, leave no doubt), as the writer says. Never call God\'s words needless or empty.',
    'reprimand': 'Say who rebukes whom, and for what.',
    'epithet': 'Drop it when the describing word is only needed to tell one person or thing from another.',
    'anticipation': 'Say what is still to come and how the words speak of it as here already.',
    'prolepsis': 'Give the objection as the writer states it, and where the text answers it.',
    'regression': 'Say what the writer or speaker turned aside to, and what he comes back to.',
    'digression': 'Say what he turns aside from, and to what.',
    'sign-that-stands-for-a-truth': 'Say what the thing is, and what it stands for as the verse or the writers explain it. The thing or act was real: never make the account a mere picture.',
    'judgment-matches-the-deed': 'The note names the deed and what came back, each from the BSB\'s own words, with the verse of the deed in refs when it is elsewhere.',
    'reader-knows-more-than-the-speaker': 'Say what the reader has been told and where, and what the speaker does not know.',
    'first-last': 'The account is true: say only that it is told in another order, and give the place in the order of time as the writer gives it.',
    'subsequent-narration': 'The two accounts agree: say what the later place adds, with the earlier place in refs. Never set one against the other.',
    'non-sequence': 'Say where the sentence changes course and how it goes on. Never call it a mistake.',
    'incongruity': 'Say what the word usually means and what it is made to mean here.',
    'transposition': 'Say which word stands out of its usual order in the Hebrew or Greek, and what that stresses.',
    'interchange': 'Say which word is joined to what, and what it is truly said of.',
    'double-meaning': 'Give both meanings only as a cited writer gives them, and say that both are true of the place.',
    'many-names': 'Say whose name it is, the name given, and the deeper meaning the writer finds.',
    'imprecation': 'Keep to what the writer says of why it is spoken. A psalmist\'s curse is a prayer that leaves the judgment to God, when the writer says so.',
    'mocking': 'When the wicked mock, say so; when God or His prophet does, tell it as judgment on what is false.',
    'opposite-name': 'Say what the name says and what the person or thing truly is.',
    'inclusion': 'Say whom the speaker counts himself among. When he counts himself among sinners, say as the writer does whether he truly shared in the sin.',
    'under-estimating': 'Say what bold words are softened, and by which words.',
    'end-cut': 'An original note is always needed: the full word, and the short form that stands here.',
    'front-cut': 'An original note is always needed: the full word, and the short form that stands here.',
    'vain-repetition': 'Only of people the Bible records doing so (1 Kings 18:26, Acts 19:34), never of Scripture\'s own repetitions.',
    'exchange-of-cases': 'Say what the two names joined by "of" mean together, as the writer gives it, and what the Hebrew or Greek has word for word.',
}


def first_par(k):
    p = f'{R}/{k}.txt'
    if not os.path.exists(p):
        return ''
    t = open(p, encoding='utf-8').read().split('\n\n')[0].split(': ', 1)
    return t[1] if len(t) == 2 else t[0]


if __name__ == '__main__':
    np = S + '/resume/form-notes.json'
    notes = load(np)
    sizes = {}
    for n in range(33, 50):
        p = f'{H}/h{n}b/batches.json'
        bs = load(p)
        cands = [c for b in bs for c in b['cands']]
        for c in cands:
            if c['form'] == OLD:
                c['form'] = 'opposite-name'
        ln = [c for c in cands if c['form'] in LINES]
        rest = [c for c in cands if c['form'] not in LINES]
        for key, cs in ((f'{n}b', rest), (f'{n}c', ln)):
            if not cs:
                continue
            os.makedirs(f'{H}/h{key}', exist_ok=True)
            json.dump([{'key': f'h{key}-{i // 8:02d}', 'cands': cs[i:i + 8]} for i in range(0, len(cs), 8)], open(f'{H}/h{key}/batches.json', 'w'), ensure_ascii=False, indent=1)
            if not os.path.exists(f'{H}/h{key}/runs.json'):
                json.dump([], open(f'{H}/h{key}/runs.json', 'w'))
            fs = collections.Counter(c['form'] for c in cs)
            json.dump({'forms': [ready[k] for k in fs if k not in live]}, open(f'{H}/h{key}/forms.json', 'w'), ensure_ascii=False, indent=1)
            if key.endswith('c'):
                notes[key] = notes['23c']
            else:
                out = [GENERAL, '- The forms, with their meaning, the definition and its own examples:']
                for k, _ in fs.most_common():
                    f = ready.get(k) or live[k]
                    out.append(f"  * {k} ({f['label']}; name {f['term']}): {f['about']}" + (' ' + first_par(k) if first_par(k) else '') + (' For the note: ' + OWN[k] if k in OWN else ''))
                notes[key] = '\n'.join(out)
            sizes[key] = (len(cs), (len(cs) + 7) // 8, len(notes[key]))
    json.dump(notes, open(np, 'w'), ensure_ascii=False, indent=1)
    print(sizes)
