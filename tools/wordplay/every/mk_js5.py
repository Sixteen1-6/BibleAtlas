#!/usr/bin/env python3
"""mk_js5.py: writes every-cited5.js, which is every-cited4.js with the form notes of every set, the list of forms and the
date built in, so a run needs only {nn, family, from, to} (or batches). Run it again after changing form-notes.json."""
import json, os, sys
H = os.path.dirname(os.path.abspath(__file__))
S = os.path.dirname(os.path.dirname(H)) + '/resume'
s = open(f'{H}/every-cited4.js').read()
notes = json.load(open(f'{S}/form-notes.json'))
forms = json.load(open(f'{S}/forms_list_25.json'))
def sub(a, b):
    global s
    assert s.count(a) == 1, (a, s.count(a))
    s = s.replace(a, b)
sub('const NN = args.nn\n', f'const NN = args.nn\nconst NOTES = {json.dumps(notes, ensure_ascii=False)}\nconst ALLFORMS = {json.dumps(forms)}\nconst NOTE_ = args.note || NOTES[NN] || \'\'\nif (!NOTE_) throw new Error(`no form note for ${{NN}}`)\n')
sub('const TODAY = args.today\n', f"const TODAY = args.today\nif (!TODAY) throw new Error('today is wanted')\n")
sub('const FORMS = args.forms_list\n', 'const FORMS = args.forms_list || ALLFORMS\n')
sub('const BATCHES = args.batches\n', 'const BATCHES = args.batches || Array.from({ length: args.to - args.from + 1 }, (_, i) => args.from + i)\n')
sub("const FORMNOTE = args.note ? `\\n\\nWhat the forms in this hand-off need:\\n${args.note}` : ''", "const FORMNOTE = NOTE_ ? `\\n\\nWhat the forms in this hand-off need:\\n${NOTE_}` : ''")
s = s.replace("name: 'every-figure-cited-notes-3'", "name: 'every-figure-cited-notes-5'")
open(f'{H}/every-cited5.js', 'w').write(s)
print(len(s), 'bytes;', len(notes), 'notes;', len(forms), 'forms')
