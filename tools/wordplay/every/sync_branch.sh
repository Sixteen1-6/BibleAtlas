#!/bin/bash
# sync_branch.sh "<commit subject>": copies the tools and run records from the scratch folder to this thread's branch
# and pushes them. Scripts and records only: no reading packs, no drafts, no text of any work.
set -e; shopt -s nullglob
E=$(cd "$(dirname "$0")" && pwd); S=$(cd "$E/../.." && pwd); R=/home/claude/bibleatlas; T=$R/tools/wordplay/every
cd $R; test "$(git branch --show-current)" = claude/project-thread-1eyqzh
for f in $T/*.py $T/*.js $T/*.sh; do b=$(basename "$f"); [ -f "$E/$b" ] && cp "$E/$b" "$T/$b" || true; done
cp $E/sample.py $E/bfmap.py $E/bfall.py $E/mk_left.py $E/pageheld.py $E/bfneed.py $E/bfterms.py $E/bfload.py $E/bfhand.json $E/fixes.json $E/bfsearch.js $E/every-cited4.js $E/every-cited5.js $E/every-cited6.js $E/every-cited6d.js $E/every-cited7.js $E/every-cited8.js $E/mk_wpl50.py $E/mk_wpl50c.py $E/mk_left51.py $E/pattern-definitions.js $E/bfwords.py $E/bftwice.py $E/samp.py $E/mk_js5.py $E/mk_notes33.py $E/show.py $E/sync_branch.sh $T/
for f in cq.py vw.py figname.py fig/poetrycheck.py fig/figcheck.py; do [ -f $R/tools/wordplay/$f ] && cp $S/wp/$f $R/tools/wordplay/$f || true; done
mkdir -p $T/ship $T/finds $T/finds/records $T/definitions
cp $S/defs/defs.py $S/defs/mk.py $T/definitions/
cp $S/ship/one.sh $S/ship/one2.sh $S/ship/next.sh $S/ship/rep.py $S/ship/care.py $S/ship/pagecheck.py $T/ship/
cp $S/wpl/*.py $S/wpl/*.js $T/finds/; cp $S/wpl/look.json $S/wpl/runs.json $T/finds/records/
cp $E/leftover.json $T/records/
cp $E/runs.txt $S/resume/form-notes.json $S/resume/forms_list_25.json $T/records/
cp $S/trg/run7-note.txt $T/records/first-look-25-32-note.txt
for d in $E/h*b $E/h*c $E/hL*; do n=$(basename $d); [ -s $d/runs.json ] && [ "$(cat $d/runs.json)" != "[]" ] && cp $d/runs.json $T/records/$n-runs.json || true; done
for n in $(seq 13 49) 50b; do [ -f $E/h$n/skipped-bsb.json ] && cp $E/h$n/skipped-bsb.json $T/records/h$n-set-aside.json || true; done
git add -u tools/wordplay; git add tools/wordplay/every
git diff --cached --quiet && { echo nothing new; exit 0; }
git commit -q -m "$1" -m "Claude-Session: https://claude.ai/code/session_01CRsyMFywVGbdBiAR1GjbXu"
git push -q -u origin claude/project-thread-1eyqzh; git log --oneline -1
