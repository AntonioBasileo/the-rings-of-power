#!/usr/bin/env bash
# Tests of the agents of the fellowship: guard-agents.sh lets gandalf start them and no
# one else, the hooks treat every developer as an agent of the fellowship, and the lists
# of agents, written in several files, name the same ones. It needs jq.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
plugin="$root/plugins/the-fellowship-of-the-ring"
p='the-fellowship-of-the-ring'
failed=0

check() { # name, condition
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1 (status $status: $output)"; failed=$((failed + 1)); fi
}
run() { # script, input
  output=$(bash "$plugin/scripts/$1" <<<"$2" 2>&1); status=$?
}
denied() { [[ $status == 2 || $output == *'"deny"'* ]]; }
allowed() { [[ $status == 0 && -z $output ]]; }
call() { jq -nc --arg tool "$1" --arg type "$2" '{tool_name: $tool, tool_input: {agent_type: $type}}'; }

# Every agent file but gandalf's is an agent that gandalf delegates to.
fellows=$(cd "$plugin/agents" && ls -- *.md | sed 's/\.md$//' | grep -vx gandalf | sort)
status=0 output=''
check "celeborn and galadriel are among the agents" 'grep -qx celeborn <<<"$fellows" && grep -qx galadriel <<<"$fellows"'

for tool in Agent Task task; do
  for agent in $fellows; do
    run guard-agents.sh "$(call $tool "$p:$agent")"; check "$tool: $agent is allowed" allowed
  done
  for agent in "$p:gandalf" general-purpose explore celeborn galadriel "$p:sauron" "$p:Celeborn" \
    "$p:galadriel " "$p:celeborn"$'\n' "other:galadriel" "$p:celeborn,$p:galadriel" ''; do
    run guard-agents.sh "$(call $tool "$agent")"; check "$tool: '${agent//$'\n'/\\n}' is denied" denied
  done
done

# The hooks that keep the agents of the fellowship in their role.
for agent in celeborn galadriel; do
  for command in 'git commit -m x' 'git push' 'git -C . push origin master'; do
    run guard-git.sh "$(jq -nc --arg a "$p:$agent" --arg c "$command" --arg cwd "$root" '{tool_name: "Bash", agent_type: $a, cwd: $cwd, tool_input: {command: $c}}')"
    check "$agent cannot run '$command'" denied
  done
  run guard-git.sh "$(jq -nc --arg a "$p:$agent" --arg cwd "$root" '{tool_name: "Bash", agent_type: $a, cwd: $cwd, tool_input: {command: "git status"}}')"
  check "$agent can run 'git status'" allowed
  run guard-vault.sh "$(jq -nc --arg a "$p:$agent" '{tool_name: "mcp__obsidian__read_note", agent_type: $a, tool_input: {path: "a.md"}}')"
  check "$agent cannot read the vault" denied
  run guard-skills.sh "$(jq -nc --arg a "$p:$agent" '{tool_name: "Skill", agent_type: $a, tool_input: {skill: "jacoco-coverage"}}')"
  check "$agent cannot run jacoco-coverage" denied
done

# The lists of agents. Each prints the names it has, sorted.
names() { grep -oE "$p:[a-z]+" | sed "s/^$p://" | grep -vx gandalf | sort -u; }
status=0 output=''
listed=$(grep -m1 '^tools:' "$plugin/agents/gandalf.md" | names)
check "gandalf's tools list the fellowship" '[[ $listed == "$fellows" ]]'
table=$(sed -n 's/^| `\([a-z]*\)` |.*/\1/p' "$plugin/agents/gandalf.md" | grep -xF "$fellows" | sort -u)
check "gandalf's table lists the fellowship" '[[ $table == "$fellows" ]]'
copilot=$(grep -m1 'Use only `' "$plugin/com.github.copilot/agents/gandalf.agent.md" |
  sed 's/.*Use only \(.*\)\. Never use.*/\1/' | grep -oE '`[a-z]+`' | tr -d '`' | sort -u)
check "gandalf on Copilot lists the fellowship" '[[ $copilot == "$fellows" ]]'
developers=$(grep -m1 '^const DEVELOPERS' "$plugin/workflows/quest.js" | grep -oE '[a-z]+:' | tr -d ':' | sort)
check "the developers of the quest are aragorn, celeborn and galadriel" '[[ $developers == $'\''aragorn\nceleborn\ngaladriel'\'' ]]'

echo "$failed failed"
(( failed == 0 ))
