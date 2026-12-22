"""care.py NN: the notes of a packaged hand-off whose limit gives another reading, short, to choose what to point out to Layers."""
import json, re, sys
d = json.load(open(f'/mnt/project-files/bible-atlas/wordplay/every/h{sys.argv[1]}/insert/notes.json'))
def walk(o):
    if isinstance(o, dict):
        if 'id' in o and 'short' in o:
            l = o.get('limit') or ''
            if re.search(r'differ|Christian|Others |other view|Some |does not (say|settle|mean)|baptis|elect|hell|law|not settle', l):
                print(o['id'], '|', o['short'], '|', l[:150])
        else:
            for v in o.values(): walk(v)
    elif isinstance(o, list):
        for v in o: walk(v)
walk(d)
