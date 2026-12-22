#!/usr/bin/env bash
# SessionStart hook: links the plugin's gandalf into the personal agents of Claude Code,
# so that he can be mentioned as @gandalf, without the plugin's prefix. It only creates
# the link, or updates one that leads to this plugin: a file of the user, or a link that
# leads elsewhere, is left as it is. It never makes a session start fail.
set -uo pipefail
unset BASH_ENV ENV

# Claude Code only. Copilot CLI runs the same hooks and also reads ~/.claude/agents:
# there the link would add a gandalf with Claude Code's tools and without the hook of
# gandalf's Copilot file (guard-agents.sh).
[[ ${CLAUDECODE:-} == 1 && -z ${COPILOT_CLI:-} ]] || exit 0

# Git Bash copies the file instead of linking it, and a copy would never be updated.
case "${OSTYPE:-}" in msys*|cygwin*) exit 0 ;; esac

[[ -n ${CLAUDE_PLUGIN_ROOT:-} && -n ${HOME:-} ]] || exit 0
source_file="$CLAUDE_PLUGIN_ROOT/agents/gandalf.md"
[[ -f $source_file ]] || exit 0
agents_dir="$HOME/.claude/agents"
link="$agents_dir/gandalf.md"
mkdir -p "$agents_dir" 2>/dev/null || exit 0

if [[ -L $link ]]; then
  [[ $(readlink "$link" 2>/dev/null) == */the-fellowship-of-the-ring/* ]] &&
    ln -sfn "$source_file" "$link" 2>/dev/null
elif [[ ! -e $link ]]; then
  ln -s "$source_file" "$link" 2>/dev/null
fi
exit 0
