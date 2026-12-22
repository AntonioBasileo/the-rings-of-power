#!/usr/bin/env bash
# Checks that the GitHub Copilot copy of each plugin still matches its Claude Code one:
# - .github/plugin/plugin.json has the name, description, version and author of
#   .claude-plugin/plugin.json;
# - every agents/<name>.md has a com.github.copilot/agents/<name>.agent.md and the other way
#   round, with the same name and description, and the Copilot file ends with the
#   whole body of the Claude Code one. Only the tools and a section about Copilot,
#   before that body, may differ. Other files in the two folders, and <name>.agent.md
#   files elsewhere in the plugin, are reported;
#   frontmatter fields other than name and description are not compared.
# Run it from anywhere, before every commit that touches a plugin. It needs jq.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
status=0
fail() { echo "FAIL: $*" >&2; status=1; }

command -v jq >/dev/null 2>&1 || { echo "FAIL: jq is required" >&2; exit 2; }

# The lines after the frontmatter.
body() { awk 'NR == 1 { next } done { print; next } /^---$/ { done = 1 }' "$1"; }
field() { grep -m1 "^$2:" "$1"; }

for plugin in "$root"/plugins/*/; do
  plugin="${plugin%/}"
  copilot_manifest="$plugin/.github/plugin/plugin.json"
  [[ -f $copilot_manifest ]] || continue
  name="$(basename "$plugin")"

  for key in name description version author; do
    claude_value="$(jq -c ".$key" "$plugin/.claude-plugin/plugin.json")"
    copilot_value="$(jq -c ".$key" "$copilot_manifest")"
    [[ $claude_value == "$copilot_value" ]] ||
      fail "$name: \"$key\" differs between .claude-plugin/plugin.json and .github/plugin/plugin.json"
  done

  agents_dir="$(jq -r '.agents // empty' "$copilot_manifest")"
  [[ -n $agents_dir ]] || { fail "$name: .github/plugin/plugin.json has no \"agents\""; continue; }

  for claude_agent in "$plugin"/agents/*.md; do
    [[ -e $claude_agent ]] || continue
    agent="$(basename "$claude_agent" .md)"
    copilot_agent="$plugin/$agents_dir/$agent.agent.md"
    if [[ ! -f $copilot_agent ]]; then
      fail "$name: $agents_dir/$agent.agent.md is missing"
      continue
    fi
    for key in name description; do
      [[ "$(field "$claude_agent" "$key")" == "$(field "$copilot_agent" "$key")" ]] ||
        fail "$name: the $key of $agent differs between agents/ and $agents_dir/"
    done
    claude_body="$(body "$claude_agent")"
    copilot_body="$(body "$copilot_agent")"
    [[ $copilot_body == *"$claude_body" ]] ||
      fail "$name: $agents_dir/$agent.agent.md does not end with the body of agents/$agent.md"
  done

  # Anything else in the two folders is not loaded as an agent, or not the same way.
  for entry in "$plugin"/agents/* "$plugin"/agents/.[!.]*; do
    [[ -e $entry ]] || continue
    [[ -f $entry && $entry == *.md && $entry != *.agent.md ]] ||
      fail "$name: agents/$(basename "$entry") is not an agent file (<name>.md)"
  done
  for entry in "$plugin/$agents_dir"/* "$plugin/$agents_dir"/.[!.]*; do
    [[ -e $entry ]] || continue
    [[ -f $entry && $entry == *.agent.md ]] ||
      fail "$name: $agents_dir/$(basename "$entry") is not an agent file (<name>.agent.md)"
  done

  # A Copilot agent outside that folder, e.g. left behind in an old one, is not loaded.
  while IFS= read -r stray; do
    fail "$name: ${stray#"$plugin"/} is outside $agents_dir/, the folder named in .github/plugin/plugin.json"
  done < <(find "$plugin" -name '*.agent.md' -not -path "$plugin/$agents_dir/*" -not -path '*/node_modules/*')

  for copilot_agent in "$plugin/$agents_dir"/*.agent.md; do
    [[ -e $copilot_agent ]] || continue
    agent="$(basename "$copilot_agent" .agent.md)"
    [[ -f $plugin/agents/$agent.md ]] || fail "$name: $agents_dir/$agent.agent.md has no agents/$agent.md"
  done
done

[[ $status == 0 ]] && echo "Claude Code and GitHub Copilot copies are in sync."
exit "$status"
