#!/usr/bin/env bash
# PreToolUse hook of gandalf's GitHub Copilot CLI agent only (com.github.copilot/agents/gandalf.agent.md):
# he can start only the agents of the fellowship. Copilot's task tool also offers its own
# agents (general-purpose, explore...), with every tool and none of the plugin's checks.
# Claude Code does not use this script: there gandalf's tools list does the same.
set -uo pipefail
unset BASH_ENV ENV

plugin='the-fellowship-of-the-ring'
input=$(cat)

if ! command -v jq >/dev/null 2>&1; then
  echo "The $plugin plugin needs jq to check which agents gandalf starts. Install jq and retry." >&2
  exit 2
fi

case "${OSTYPE:-}" in
  msys*|cygwin*) jq() { MSYS_NO_PATHCONV=1 command jq "$@" | tr -d '\r'; } ;;
esac

# Copilot reports its task tool as Agent to hooks in Claude Code's format, and as task
# to the others.
deny_unreadable() {
  echo "The $plugin plugin cannot read this tool call, so gandalf cannot make it." >&2
  exit 2
}

[[ -n ${input//[[:space:]]/} ]] || deny_unreadable
tool=$(jq -r '.tool_name // ""' <<<"$input" 2>/dev/null) || deny_unreadable
case "$tool" in
  Agent|Task|task) ;;
  *) exit 0 ;;
esac

# Compared inside jq: the shell would drop a trailing newline or a NUL from the name.
fellow=$(jq -r --arg p "$plugin" '(.tool_input.agent_type // "") as $a
  | if ([$p + ":aragorn", $p + ":celeborn", $p + ":galadriel", $p + ":boromir", $p + ":legolas", $p + ":gimli", $p + ":bilbo"] | index([$a])) != null
    then "yes" else "no" end' <<<"$input" 2>/dev/null) || deny_unreadable
[[ $fellow == yes ]] && exit 0
requested=$(jq -r '.tool_input.agent_type // "" | tostring' <<<"$input" 2>/dev/null) || deny_unreadable

jq -n --arg reason "Gandalf delegates only to the fellowship: the-fellowship-of-the-ring:aragorn, celeborn, galadriel, boromir, legolas, gimli or bilbo. \"$requested\" is not one of them." '{
  hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: "deny",
    permissionDecisionReason: $reason
  }
}'
