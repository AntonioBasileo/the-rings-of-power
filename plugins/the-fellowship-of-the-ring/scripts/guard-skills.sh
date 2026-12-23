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
reason="Only $plugin:boromir can run the $skill skill. Ask for it to be done by him, and do not carry out its steps yourself. A call that mentions the skill and whose skill name cannot be checked is denied too."

shopt -s nocasematch

# Exit code 2 blocks the call and does not need jq.
block() {
  echo "$reason" >&2
  exit 2
}

# Whether the input mentions the skill, also with characters inside the name that
# cannot be part of it, visible or not. Without tr the input is searched as it is.
mentioned() {
  local plain
  plain=$(LC_ALL=C tr -cd 'A-Za-z0-9_:./-' <<<"$input" 2>/dev/null) || plain=$input
  # A regular expression: bash takes far longer to search long text with a pattern.
  [[ $plain =~ $skill ]]
}

# Spaces and any other character that cannot be part of a name are removed from the
# name asked for, which is then compared whole, in any letter case. The agent, on the
# contrary, must be exactly boromir. A name longer than 200 bytes is not cleaned, not to
# spend on it the timeout of hooks.json: a call that mentions the skill with such a name
# is blocked, one that does not mention it passes.
if ! command -v jq >/dev/null 2>&1; then
  mentioned || exit 0
  # A plain name of another skill passes, whatever its arguments say. A name that
  # cannot be read without jq, such as one with escapes, is blocked.
  name_pattern='"skill"[[:space:]]*:[[:space:]]*"([^"\\]*)"'
  if [[ $input =~ $name_pattern ]]; then
    name=${BASH_REMATCH[1]}
    # In the C locale the length is in bytes, as with jq.
    LC_ALL=C
    if (( ${#name} <= 200 )); then
      name=${name//[^A-Za-z0-9_:.\/-]/}
      name=${name#/}
      [[ -n $name && $name != "$skill" && $name != "$plugin:$skill" ]] && exit 0
    fi
  fi
  shopt -u nocasematch
  boromir_pattern="\"agent_type\"[[:space:]]*:[[:space:]]*\"$plugin:boromir\""
  [[ $input =~ $boromir_pattern ]] && exit 0
  block
fi

# The skill asked for is read from "skill", where Claude Code puts it. An input that
# names no skill there is taken as a call of this one if any of its texts mentions it.
# A call that cannot be read is blocked if it mentions the skill.
if ! name=$(jq -r --arg skill "$skill" '
  # Keeps - . / 0-9 : A-Z _ a-z, in linear time: gsub takes quadratic time.
  def clean: explode | map(select((. >= 45 and . <= 58) or (. >= 65 and . <= 90)
    or (. >= 97 and . <= 122) or . == 95)) | implode;
  (.tool_input // .) as $asked
  | (if ($asked | type) == "object" and ($asked.skill | type) == "string"
     then $asked.skill else "" end
     | if utf8bytelength > 200 then "" else clean end) as $name
  | if $name != "" then $name
    elif any($asked | .. | strings; clean | ascii_downcase | contains($skill)) then $skill
    else "" end' <<<"$input" 2>/dev/null); then
  mentioned && block
  exit 0
fi
name="${name%$'\r'}"
name="${name#/}"
[[ $name == "$skill" || $name == "$plugin:$skill" ]] || exit 0
shopt -u nocasematch

agent=$(jq -r '.agent_type // ""' <<<"$input") || block
[[ ${agent%$'\r'} == "$plugin:boromir" ]] && exit 0
block
