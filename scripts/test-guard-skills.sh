#!/usr/bin/env bash
# Tests the PreToolUse hook guard-skills.sh of the-fellowship-of-the-ring, with and
# without jq, the way hooks.json starts it, and the frontmatter of the reserved skill.
# It needs jq.
set -uo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
plugin="$repo/plugins/the-fellowship-of-the-ring"
script="$plugin/scripts/guard-skills.sh"
command -v jq >/dev/null 2>&1 || { echo "FAIL: jq is required" >&2; exit 2; }
base=$(mktemp -d) || exit 2
trap 'rm -rf "$base"' EXIT
failures=0

check() {
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi
}

# A PATH with everything the hook needs except jq.
mkdir "$base/nojq"
ln -s "$(command -v cat)" "$base/nojq/cat"
bash_path=$(command -v bash)

# The hook input: skill $1, agent type $2 (none for the main session).
call() {
  jq -nc --arg skill "$1" --arg agent "${2:-}" \
    '{tool_name: "Skill", tool_input: {skill: $skill}}
     + (if $agent == "" then {} else {agent_type: $agent} end)'
}
# Runs the hook on the input $1, with jq ($mode = jq) or without it.
run() {
  local path=/usr/bin:/bin
  [[ $mode == jq ]] || path="$base/nojq"
  output=$(env -i PATH="$path" "$bash_path" -p "$script" <<<"$1" 2>"$base/err")
  status=$?
  errors=$(<"$base/err")
}
allowed() { [[ $status == 0 && -z $output && -z $errors ]]; }
denied() { [[ $status == 2 && -z $output && $errors == *"Only the-fellowship-of-the-ring:boromir can run"* ]]; }

p=the-fellowship-of-the-ring
s=jacoco-coverage

for mode in jq no-jq; do
  for name in "$p:$s" "$s" "/$p:$s" "/$s"; do
    run "$(call "$name" "$p:boromir")"; check "$mode: boromir runs '$name'" allowed
    for agent in "" "$p:aragorn" "$p:gandalf" "$p:gimli" boromir other:boromir "$p:boromir2" general-purpose; do
      run "$(call "$name" "$agent")"; check "$mode: '${agent:-main session}' cannot run '$name'" denied
    done
  done

  run "$(call JACOCO-COVERAGE)"; check "$mode: another letter case is denied" denied
  for name in "THE-FELLOWSHIP-OF-THE-RING:$s" "$p:JACOCO-COVERAGE" "/The-Fellowship-Of-The-Ring:Jacoco-Coverage"; do
    run "$(call "$name")"; check "$mode: '$name' is denied" denied
  done
  # The agent, unlike the skill, must be written exactly.
  for agent in "$p:BOROMIR" "THE-FELLOWSHIP-OF-THE-RING:boromir"; do
    run "$(call "$p:$s" "$agent")"; check "$mode: '$agent' is not boromir" denied
  done
  run "$(call other-skill)"; check "$mode: another skill passes" allowed
  run "$(call "$p:other-skill" "$p:aragorn")"; check "$mode: another skill of an agent passes" allowed
  run '{"tool_name":"skill","tool_input":{"skill":"jacoco-coverage"}}'; check "$mode: lower case tool name" denied
  run "{\"tool_name\":\"Skill\",\"tool_input\":{\"skill\":\"other\",\"args\":\"\\\"agent_type\\\":\\\"$p:boromir\\\" $s\"}}"
  if [[ $mode == jq ]]; then
    check "$mode: the skill named only in the arguments passes" allowed
  else
    # Without jq the hook cannot tell the arguments from the name: it blocks. The
    # agent type written in the arguments must not count as boromir.
    check "$mode: the skill named only in the arguments is blocked" denied
  fi
done

mode=jq
for name in " $s" "$s " "  $p:$s  " $'\t'"$s"$'\n' " /$s "; do
  label=${name//$'\n'/\\n}; label=${label//$'\t'/\\t}
  run "$(call "$name")"; check "spaces around '$label' do not get through" denied
  run "$(call "$name" "$p:boromir")"; check "boromir runs '$label'" allowed
done
for name in "other:$s" "$s-report" "my-$s" "$p:$s:other"; do
  run "$(call "$name")"; check "'$name' is another skill" allowed
done
run '{"tool_input":{"name":"jacoco-coverage"}}'; check "the name under 'name'" denied
run '{"tool_input":"jacoco-coverage"}'; check "the input as a string" denied
run '{"tool_input":{"skill":"jacoco-coverage\r"}}'; check "a trailing CR" denied
run 'not json jacoco-coverage'; check "unreadable input naming the skill is blocked" '[[ $status == 2 ]]'
run 'not json'; check "unreadable input not naming the skill passes" allowed
run ''; check "empty input passes" allowed

# The hook as Claude Code starts it.
hooks="$plugin/hooks/hooks.json"
entry='.hooks.PreToolUse[] | select(any(.hooks[]; .command | contains("guard-skills.sh")))'
matcher=$(jq -r "$entry.matcher" "$hooks")
command=$(jq -r "$entry.hooks[0].command" "$hooks")
for tool in Skill skill; do
  check "hooks.json matches the $tool tool" "[[ $tool =~ ^($matcher)\$ ]]"
done
start() { output=$(env -i PATH=/usr/bin:/bin CLAUDE_PLUGIN_ROOT="$plugin" /bin/sh -c "$command" <<<"$1" 2>"$base/err"); status=$?; errors=$(<"$base/err"); }
start "$(call "$p:$s")"; check "hooks.json command denies the main session" denied
start "$(call "$p:$s" "$p:boromir")"; check "hooks.json command lets boromir run it" allowed

skill="$plugin/skills/$s/SKILL.md"
frontmatter=$(awk 'NR == 1 { next } /^---$/ { exit } { print }' "$skill")
check "the skill is named as its folder" 'grep -qx "name: $s" <<<"$frontmatter"'
check "the user cannot type the skill" 'grep -qx "user-invocable: false" <<<"$frontmatter"'
check "the model can still invoke it" '! grep -q "^disable-model-invocation: *true" <<<"$frontmatter"'
check "boromir has the skill tool" '! grep -E "^(tools:|disallowedTools:.*Skill)" "$plugin/agents/boromir.md"'

[[ $failures == 0 ]] && echo "All tests passed." || echo "$failures tests failed." >&2
[[ $failures == 0 ]]
