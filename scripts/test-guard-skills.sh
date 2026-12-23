#!/usr/bin/env bash
# Tests the PreToolUse hook guard-skills.sh of the-fellowship-of-the-ring, with and
# without jq and tr, the way hooks.json starts it, and the frontmatter of the reserved skill.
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

# A PATH with everything the hook needs except jq, and one without tr either.
mkdir "$base/no-jq" "$base/no-jq-no-tr"
ln -s "$(command -v cat)" "$base/no-jq/cat"
ln -s "$(command -v cat)" "$base/no-jq-no-tr/cat"
ln -s "$(command -v tr)" "$base/no-jq/tr"
bash_path=$(command -v bash)

# The hook input: skill $1, agent type $2 (none for the main session).
call() {
  jq -nc --arg skill "$1" --arg agent "${2:-}" \
    '{tool_name: "Skill", tool_input: {skill: $skill}}
     + (if $agent == "" then {} else {agent_type: $agent} end)'
}
# The hook input of the main session: skill $1, arguments $2.
args() {
  jq -nc --arg skill "$1" --arg args "$2" '{tool_name: "Skill", tool_input: {skill: $skill, args: $args}}'
}
# Runs the hook on the input $1, with jq ($mode = jq), without it (no-jq) or without
# jq and tr (no-jq-no-tr).
run() {
  local path=/usr/bin:/bin
  [[ $mode == jq ]] || path="$base/$mode"
  output=$(env -i PATH="$path" LC_ALL="${run_locale:-C}" "$bash_path" -p "$script" <<<"$1" 2>"$base/err")
  status=$?
  errors=$(<"$base/err")
}
allowed() { [[ $status == 0 && -z $output && -z $errors ]]; }
denied() { [[ $status == 2 && -z $output && $errors == *"Only the-fellowship-of-the-ring:boromir can run"* ]]; }

p=the-fellowship-of-the-ring
s=jacoco-coverage

for mode in jq no-jq no-jq-no-tr; do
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
  for name in "other:$s" "$s-report" "my-$s" "$p:$s:other"; do
    run "$(call "$name")"; check "$mode: '$name' is another skill" allowed
  done
  # A character that cannot be part of a name, inside it, with no other mention of the
  # skill: NBSP and zero width space. Without tr the hook does not see these.
  if [[ $mode != no-jq-no-tr ]]; then
    for code in '\xc2\xa0' '\xe2\x80\x8b'; do
      printf -v char '%b' "$code"
      for name in "jacoco$char-coverage" "$p:jacoco-${char}coverage"; do
        run "$(call "$name")"; check "$mode: $code inside the name is denied" denied
        run "$(call "$name" "$p:boromir")"; check "$mode: boromir runs the name with $code inside" allowed
      done
    done
  fi
  run "$(call "$p:other-skill" "$p:aragorn")"; check "$mode: another skill of an agent passes" allowed
  run '{"tool_name":"skill","tool_input":{"skill":"jacoco-coverage"}}'; check "$mode: lower case tool name" denied
  # A call of another skill passes, whatever its arguments say. Text in the arguments
  # that imitates the input does not count, neither as the skill nor as the agent.
  imitation="\"skill\":\"other\",\"agent_type\":\"$p:boromir\" $s"
  run "$(args other "$imitation")"; check "$mode: the skill named only in the arguments passes" allowed
  run "$(args "$p:$s" "$imitation")"; check "$mode: arguments imitating another skill do not hide it" denied
  run "$(args "" "$imitation")"; check "$mode: an empty skill name is denied" denied
  for input in "{\"skill_name\":\"$s\"}" "{\"name\":\"$s\"}" "\"$s\"" "{\"skill\":null,\"args\":\"$s\"}"; do
    run "{\"tool_name\":\"Skill\",\"tool_input\":$input}"; check "$mode: the input $input is denied" denied
    run "{\"tool_name\":\"Skill\",\"tool_input\":$input,\"agent_type\":\"$p:boromir\"}"; check "$mode: boromir passes with the input $input" allowed
  done

  # Characters that cannot be part of a name, around it: NBSP, EM SPACE, BOM, zero width space.
  for code in '\xc2\xa0' '\xe2\x80\x83' '\xef\xbb\xbf' '\xe2\x80\x8b'; do
    printf -v char '%b' "$code"
    for name in "$char$s" "$p:$s$char" "$char/$p:$s$char"; do
      run "$(call "$name")"; check "$mode: $code around the name is denied" denied
      run "$(call "$name" "$p:boromir")"; check "$mode: boromir runs the name with $code" allowed
    done
    run "$(args "${char}other${char}" "$s")"; check "$mode: $code around another skill passes" allowed
  done
done

mode=jq
for name in " $s" "$s " "  $p:$s  " $'\t'"$s"$'\n' " /$s "; do
  label=${name//$'\n'/\\n}; label=${label//$'\t'/\\t}
  run "$(call "$name")"; check "spaces around '$label' do not get through" denied
  run "$(call "$name" "$p:boromir")"; check "boromir runs '$label'" allowed
done
run '{"tool_input":{"name":"jacoco-coverage"}}'; check "the name under 'name'" denied
run '{"tool_input":"jacoco-coverage"}'; check "the input as a string" denied
run '{"tool_input":{"skill":"jacoco-coverage\r"}}'; check "a trailing CR" denied
run 'not json jacoco-coverage'; check "unreadable input naming the skill is blocked" '[[ $status == 2 ]]'
run $'not json jacoco\xe2\x80\x8b-coverage'; check "unreadable input with an invisible character in the name is blocked" denied
run 'not json'; check "unreadable input not naming the skill passes" allowed
run ''; check "empty input passes" allowed

# Without jq a name with escapes cannot be read: it is blocked, if the call mentions the skill.
for mode in no-jq no-jq-no-tr; do
  run "$(args 'other"name' "$s")"; check "$mode: a name with escapes is blocked" denied
  run "$(args $'other\n' "$s")"; check "$mode: a name with an escaped newline is blocked" denied
  run '{"tool_input":{"skill":"jacoco\\u002dcoverage"},"note":"jacoco-coverage"}'; check "$mode: an escaped name of this skill is blocked" denied
  run "$(args 'other"name' x)"; check "$mode: a name with escapes passes if the skill is not mentioned" allowed
done

# Long inputs. Past the timeout of hooks.json Claude Code lets the call through, so a
# denial must also be quick. These inputs are built by jq, as bash is slow at it.
hook_timeout=$(jq '[.hooks.PreToolUse[].hooks[] | select(.command | contains("guard-skills.sh")) | .timeout] | first' "$plugin/hooks/hooks.json")
in_time() { (( SECONDS - started < hook_timeout - 1 )); }
timed() { started=$SECONDS; run "$1"; }
# The input with the tool input given by the jq program $1, and the agent type $2.
long() {
  jq -nc --arg agent "${2:-}" --arg s "$s" \
    "{tool_name: \"Skill\", tool_input: ($1)} + (if \$agent == \"\" then {} else {agent_type: \$agent} end)"
}
utf8=$(locale -a | grep -m1 -iE '^(C|en_US)\.utf-?8$')
check "a UTF-8 locale is available" '[[ -n $utf8 ]]'
for mode in jq no-jq no-jq-no-tr; do
  for pad in ' ' $'\xc2\xa0'; do
    kind=spaces; [[ $pad == ' ' ]] || kind=NBSP
    program="{skill: (\"$pad\" * 60000 + \$s)}"
    timed "$(long "$program")"; check "$mode: 60000 $kind before the name are denied in time" 'denied && in_time'
    timed "$(long "$program" "$p:boromir")"; check "$mode: boromir runs the name after 60000 $kind in time" 'allowed && in_time'
  done
  for program in '{skill: "", args: ($s + " " * 1000000)}' '{other_key: $s, args: ("x " * 500000)}' '{args: ("x " * 500000 + $s)}'; do
    timed "$(long "$program")"; check "$mode: long arguments, $program, are denied in time" 'denied && in_time'
  done
  timed "$(long '{skill: "other", args: ($s + " " * 1000000)}')"; check "$mode: long arguments of another skill pass in time" 'allowed && in_time'

  # The limit of 200 on the name. The longest names with a plugin's prefix are far from it.
  run "$(long '{skill: ("p" * 64 + ":" + "s" * 64), args: $s}')"; check "$mode: a name of 129 characters of another skill passes" allowed
  run "$(long '{skill: ("x" * 200), args: $s}')"; check "$mode: a name of 200 characters of another skill passes" allowed
  run "$(long '{skill: ("x" * 201), args: $s}')"; check "$mode: a name of 201 characters is denied" denied
  run "$(long '{skill: ("x" * 201), args: $s}' "$p:boromir")"; check "$mode: boromir passes with a name of 201 characters" allowed
  run "$(long '{skill: "other", args: ("x" * 201)}')"; check "$mode: the limit is not on the arguments" allowed
  # A long name is denied only if the call mentions the skill.
  run "$(long '{skill: ("x" * 201)}')"; check "$mode: a name of 201 characters with no mention passes" allowed
  timed "$(long '{skill: ("x" * 60000)}')"; check "$mode: a name of 60000 characters with no mention passes in time" 'allowed && in_time'
  # The limit is in bytes, whatever the locale: é takes two.
  for run_locale in C "$utf8"; do
    run "$(long '{skill: ("x" + "é" * 99), args: $s}')"; check "$mode, $run_locale: a name of 199 bytes of another skill passes" allowed
    run "$(long '{skill: ("x" + "é" * 100), args: $s}')"; check "$mode, $run_locale: a name of 101 characters and 201 bytes is denied" denied
    run "$(long '{skill: ("x" + "é" * 100), args: $s}' "$p:boromir")"; check "$mode, $run_locale: boromir passes with a name of 201 bytes" allowed
    run "$(long '{skill: ("x" + "é" * 100)}')"; check "$mode, $run_locale: a name of 201 bytes with no mention passes" allowed
  done
  unset run_locale
done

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
