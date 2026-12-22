# one.sh <hand-off number> <parts> [<forms.json>]: assemble, build, test, commit in the packaging tree
cd /tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad/wp/every
F=""; [ -n "$3" ] && F="--forms $3"
python3 -I ship.py $1 $2 /tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad/lwe HEAD /tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad/ship/h$1 $F > /tmp/claude-0/-home-claude/8f2fa849-c61c-5244-bf9c-beef3d451f62/scratchpad/ship/h$1.out 2>&1
echo exit $?
