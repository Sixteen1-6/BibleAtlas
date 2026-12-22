# next.sh NUM parts title "before text" extra NEXTNUM nextparts nextforms : reports NUM, starts NEXT, writes NUM's README
S=/tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad; D=/mnt/project-files/bible-atlas/wordplay/every; cd $S/wp/every
cat $S/ship/one$1.log; tail -5 $S/ship/h$1.out | cut -c1-420; python3 -I $S/ship/rep.py $1 $2 | cut -c1-1200; date -u
grep -q "exit 0" $S/ship/one$1.log || exit 1
[ -n "$6" ] && (nohup bash $S/ship/one2.sh $6 $7 $8 > $S/ship/one$6.log 2>&1 &)
python3 -I readme.py $1 $2 "$3" "$4" $S/ship/h$1 $D/h$1 ${5:+"$5"} > /dev/null; cmp $S/ship/h$1/h$1.patch $D/h$1/h$1.patch
sed -n 5,12p $D/h$1/README.md; grep -A4 "^## For Layers" $D/h$1/README.md
