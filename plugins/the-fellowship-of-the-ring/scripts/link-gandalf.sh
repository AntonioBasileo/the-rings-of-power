#!/usr/bin/env bash
# SessionStart hook: links the plugin's gandalf into the personal agents of Claude Code,
# so that he can be mentioned as @gandalf, without the plugin's prefix. It only creates
# the link, or updates one that leads to a copy of this plugin: a file of the user, or a
# link that leads elsewhere, is left as it is. It never makes a session start fail.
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

# Whether the link target $1 is in a copy of this plugin.
is_ours() {
  local target=$1 copy name
  # The installs of the command line, and a clone of the repository.
  [[ $target == */the-fellowship-of-the-ring/* ]] && return 0
  # The synced copies, in a folder named after the plugin and a generation number.
  [[ $target =~ ^"$HOME/.claude/plugins/synced/"[^/]+/the-fellowship-of-the-ring~g[0-9]+/agents/gandalf\.md$ ]] && return 0
  # The copy of the desktop app, in a folder that does not have the plugin's name.
  local id='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
  local app="$HOME/Library/Application Support/Claude/local-agent-mode-sessions/"
  [[ $target =~ ^"$app"$id/$id/rpm/plugin_[A-Za-z0-9]+/agents/gandalf\.md$ ]] || return 1
  copy=${target%/agents/gandalf.md}
  # The app removed the folder: the link is broken, and only its path tells whose it was.
  [[ -e $copy ]] || return 0
  # The folder is there: it must say that it is this plugin.
  name=$(jq -r '.name' "$copy/.claude-plugin/plugin.json" 2>/dev/null) || return 1
  [[ $name == the-fellowship-of-the-ring ]]
}

if [[ -L $link ]]; then
  is_ours "$(readlink "$link" 2>/dev/null)" &&
    ln -sfn "$source_file" "$link" 2>/dev/null
elif [[ ! -e $link ]]; then
  ln -s "$source_file" "$link" 2>/dev/null
fi
exit 0
