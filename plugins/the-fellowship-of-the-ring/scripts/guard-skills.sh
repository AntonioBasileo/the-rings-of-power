#!/usr/bin/env bash
# PreToolUse hook on the skill tool: only boromir can run the jacoco-coverage skill.
# Unlike the other checks of the plugin, this one also covers the main session and the
# agents outside the plugin. A skill the user types does not go through this hook:
# "user-invocable: false" in SKILL.md is what stops it in Claude Code.
# This is a guard against mistakes, not a sandbox: README.md lists what it misses.
set -uo pipefail

# hooks.json starts bash with -p, which ignores BASH_ENV and the functions and shell
# options of the environment: the programs started here must not read it either.
unset BASH_ENV ENV

input=$(cat)
plugin='the-fellowship-of-the-ring'
skill='jacoco-coverage'
reason="Only $plugin:boromir can run the $skill skill. Ask for it to be done by him, and do not carry out its steps yourself."

# Every call of another skill stops here.
shopt -s nocasematch
[[ $input == *"$skill"* ]] || exit 0

# Exit code 2 blocks the call and does not need jq.
block() {
  echo "$reason" >&2
  exit 2
}

if ! command -v jq >/dev/null 2>&1; then
  # The agent must be exactly boromir, as below.
  shopt -u nocasematch
  boromir_pattern="\"agent_type\"[[:space:]]*:[[:space:]]*\"$plugin:boromir\""
  [[ $input =~ $boromir_pattern ]] && exit 0
  block
fi

# The skill asked for, without the plugin's prefix and a leading slash. A call that
# cannot be read is blocked.
name=$(jq -r '.tool_input | if type == "object" then (.skill // .name // "") else . end | tostring' <<<"$input") || block
# Spaces around the name are removed, and it is compared whole, in any letter case:
# removing the prefix from it would be case sensitive.
name="${name#"${name%%[![:space:]]*}"}"
name="${name%"${name##*[![:space:]]}"}"
name="${name#/}"
[[ $name == "$skill" || $name == "$plugin:$skill" ]] || exit 0
# The agent, on the contrary, must be exactly boromir.
shopt -u nocasematch

agent=$(jq -r '.agent_type // ""' <<<"$input") || block
[[ ${agent%$'\r'} == "$plugin:boromir" ]] && exit 0
block
