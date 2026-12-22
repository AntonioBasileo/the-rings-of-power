#!/usr/bin/env bash
# Tests the SessionStart hook link-gandalf.sh of the-fellowship-of-the-ring, in temporary
# folders used as HOME: the real one is never touched. It needs jq.
set -uo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
plugin="$repo/plugins/the-fellowship-of-the-ring"
script="$plugin/scripts/link-gandalf.sh"
command -v jq >/dev/null 2>&1 || { echo "FAIL: jq is required" >&2; exit 2; }
base=$(mktemp -d) || exit 2
trap 'chmod -R u+w "$base"; rm -rf "$base"' EXIT
failures=0

check() {
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi
}
new_home() {
  home=$(mktemp -d "$base/home.XXXXXX")
  link="$home/.claude/agents/gandalf.md"
  app="$home/Library/Application Support/Claude/local-agent-mode-sessions"
  app="$app/00000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-000000000002/rpm"
}
# A copy of a plugin named $2 in folder $1.
make_copy() {
  mkdir -p "$1/agents" "$1/.claude-plugin"
  echo gandalf > "$1/agents/gandalf.md"
  printf '{"name": "%s"}\n' "$2" > "$1/.claude-plugin/plugin.json"
}
link_to() { mkdir -p "${link%/*}"; ln -s "$1" "$link"; }
# Runs the hook from the plugin copy $1, with more variables in the other arguments.
run() {
  local root=$1; shift
  output=$(env -i PATH=/usr/bin:/bin HOME="$home" CLAUDE_PLUGIN_ROOT="$root" CLAUDECODE=1 "$@" bash -p "$script" 2>&1)
  status=$?
}
silent() { [[ $status == 0 && -z $output ]]; }
points_to() { silent && [[ -L $link && $(readlink "$link") == "$1" ]]; }
untouched() { silent && [[ ! -e $home/.claude ]]; }

new="$base/cache/the-fellowship-of-the-ring/2"
make_copy "$new" the-fellowship-of-the-ring
wanted="$new/agents/gandalf.md"

new_home; run ""; check "no plugin root" untouched
new_home; run "$base/nowhere"; check "no source file" untouched
new_home; run "$new" COPILOT_CLI=1; check "Copilot CLI" untouched
new_home; run "$new" CLAUDECODE=; check "not Claude Code" untouched
new_home; run "$new"; check "creates the link" 'points_to "$wanted"'
run "$new"; check "second run" 'points_to "$wanted"'
new_home; link_to "$base/gone/the-fellowship-of-the-ring/1/agents/gandalf.md"; run "$new"
check "broken link of the command line" 'points_to "$wanted"'

new_home; make_copy "$app/plugin_01Old" the-fellowship-of-the-ring
link_to "$app/plugin_01Old/agents/gandalf.md"; run "$new"
check "link to the app's copy" 'points_to "$wanted"'
new_home; make_copy "$app/plugin_01Old" the-fellowship-of-the-ring
run "$app/plugin_01Old"; check "creates the link from the app's copy" 'points_to "$app/plugin_01Old/agents/gandalf.md"'
make_copy "$app/plugin_01New" the-fellowship-of-the-ring; rm -rf "$app/plugin_01Old"
run "$app/plugin_01New"; check "broken link to the app's copy" 'points_to "$app/plugin_01New/agents/gandalf.md"'
new_home; link_to "$home/.claude/plugins/synced/a_b/the-fellowship-of-the-ring~g2/agents/gandalf.md"; run "$new"
check "link to a synced copy" 'points_to "$wanted"'

new_home; make_copy "$app/plugin_01Other" another-plugin
link_to "$app/plugin_01Other/agents/gandalf.md"; run "$new"
check "app copy of another plugin is kept" 'points_to "$app/plugin_01Other/agents/gandalf.md"'
new_home; mkdir -p "$app/plugin_01Bare"; link_to "$app/plugin_01Bare/agents/gandalf.md"; run "$new"
check "app folder without plugin.json is kept" 'points_to "$app/plugin_01Bare/agents/gandalf.md"'

# Broken links that are not of the desktop app's shape.
new_home
for target in \
  "/elsewhere/gandalf.md" \
  "/elsewhere/rpm/plugin_01Old/agents/gandalf.md" \
  "/elsewhere/${app#"$home"/}/plugin_01Old/agents/gandalf.md" \
  "${app%/*/*/rpm}/a/b/rpm/plugin_01Old/agents/gandalf.md" \
  "$app/plugin_01Old/agents/aragorn.md" \
  "$app/plugin_01Old/extra/agents/gandalf.md" \
  "$app/other/agents/gandalf.md" \
  "$home/.claude/plugins/synced/a_b/the-fellowship-of-the-ring-fork/agents/gandalf.md"; do
  rm -f "$link"; link_to "$target"; run "$new"
  check "kept: ${target/#"$home"/HOME}" 'points_to "$target"'
done

new_home; mkdir -p "${link%/*}"; echo mine > "$link"; run "$new"
check "regular file is kept" 'silent && [[ ! -L $link && $(cat "$link") == mine ]]'
new_home; mkdir -p "$link"; run "$new"
check "folder is kept" 'silent && [[ -d $link && -z $(ls "$link") ]]'
new_home; echo x > "$home/.claude"; run "$new"; check "agents folder cannot be made" silent
new_home; mkdir -p "${link%/*}"; chmod 500 "${link%/*}"; run "$new"
check "agents folder is read-only" 'silent && [[ ! -e $link ]]'

new_home
hook=$(jq -r '.hooks.SessionStart[0].hooks[0].command' "$plugin/hooks/hooks.json")
output=$(env -i PATH=/usr/bin:/bin HOME="$home" CLAUDE_PLUGIN_ROOT="$plugin" CLAUDECODE=1 sh -c "$hook" 2>&1)
status=$?
check "command of hooks.json" 'points_to "$plugin/agents/gandalf.md"'

check "guard-lookalikes accepts the link" \
  '[[ $(bash -p "$plugin/scripts/guard-lookalikes.sh" --check "${link%/*}" | tr "\0" "\n") == ok ]]'

echo "$failures failed"
[[ $failures == 0 ]]
