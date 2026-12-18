#!/usr/bin/env bash
# Starts the obsidian MCP server that Bilbo uses, on the vault in FELLOWSHIP_VAULT_PATH.
#
# The server is installed from mcp/package-lock.json (exact versions and integrity
# hashes) into the plugin's data folder, and started with node from there. Nothing
# is resolved from the project that is open: no npx, no local node_modules, no
# project .npmrc, no install scripts. Output of npm goes to stderr, because stdout
# carries the MCP protocol.
set -euo pipefail

fail() { echo "obsidian MCP: $*" >&2; exit 1; }

# Whether folder $1 is folder $2 or is inside it. Folders are compared with -ef (same
# file on disk), because the file system may ignore letter case.
is_inside() {
  local folder="$1"
  until [[ $folder -ef $2 ]]; do
    [[ $folder -ef / || ! -d $folder/.. ]] && return 1
    folder="$folder/.."
  done
}

project_dir="$(pwd -P)"

# The settings of the project can set environment variables. BASH_ENV, and functions and
# shell options from the environment, would run before this line: .mcp.json starts bash
# with -p, which ignores them. Here PATH loses the folders inside the project and the
# relative ones, before any program starts. Other folders stay: node can be anywhere
# (nvm, Volta, asdf, Homebrew). If the project contains the home folder, they can be
# inside it, so only the relative ones go. A relative HOME is not a home folder.
unset BASH_ENV ENV
check_project=true
[[ ${HOME:-} == /* && -d $HOME ]] && is_inside "$HOME" "$project_dir" && check_project=false
safe_path=""
left_out=""
rest="${PATH:-}:"
while [[ -n $rest ]]; do
  folder="${rest%%:*}"
  rest="${rest#*:}"
  if [[ $folder != /* ]] ||
     { [[ $check_project == true && -d $folder ]] && is_inside "$folder" "$project_dir"; }; then
    [[ -z $left_out && -f ${folder:-.}/node && -x ${folder:-.}/node ]] && left_out="${folder:-.}"
    continue
  fi
  safe_path="$safe_path:$folder"
done
# An empty PATH means the current folder, which is the project.
safe_path="${safe_path#:}"
PATH="${safe_path:-/usr/bin:/bin}"
export PATH

plugin_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

# Variables that could make npm or node load other code: the project's settings can
# set them. Certificate and proxy settings are kept, because corporate networks
# need them; the dependencies are verified by their integrity hashes anyway.
# npm ignores the case of npm_config_*, and their names may not be valid in bash
# (npm_config_//host/:_authToken): env removes them when npm is started.
unset NODE_PATH
npm_env=(env)
shopt -s nocasematch
while IFS='=' read -r name _; do
  case "$name" in
    npm_config_cafile|npm_config_ca|npm_config_proxy|npm_config_https_proxy|npm_config_noproxy|npm_config_strict_ssl) ;;
    npm_config_*) npm_env+=(-u "$name") ;;
  esac
done < <(env)
shopt -u nocasematch
safe_options=()
for option in ${NODE_OPTIONS:-}; do
  case "$option" in
    --use-openssl-ca|--use-system-ca|--use-bundled-ca|--max-old-space-size=[0-9]*) safe_options+=("$option") ;;
    *) echo "obsidian MCP: ignoring NODE_OPTIONS entry $option" >&2 ;;
  esac
done
if (( ${#safe_options[@]} )); then export NODE_OPTIONS="${safe_options[*]}"; else unset NODE_OPTIONS; fi

# The vault.
vault="${FELLOWSHIP_VAULT_PATH:-}"
vault="${vault/#\~/${HOME:-}}"
[[ -n $vault ]] || fail "FELLOWSHIP_VAULT_PATH is not set: Bilbo has no vault to work on."
[[ -d $vault/.obsidian ]] || fail "FELLOWSHIP_VAULT_PATH is not an Obsidian vault (no .obsidian folder): $vault"
vault="$(cd "$vault" && pwd -P)"

if is_inside "$project_dir" "$vault"; then fail "the vault cannot be the project you are working in, or contain it: $vault"; fi
if is_inside "$vault" "$project_dir"; then fail "the vault cannot be inside the project you are working in: $vault"; fi

# Node.js 22.12 or later, required by the server.
if ! command -v node >/dev/null 2>&1; then
  [[ -z $left_out ]] || fail "the Node.js in $left_out is not used: PATH folders that are relative or inside the open project are left out, because a project could put its own programs there. Install Node.js elsewhere, or open the session in another folder."
  fail "Node.js is not installed, or is not in PATH."
fi
node -e 'const [a,b]=process.versions.node.split(".").map(Number); process.exit(a>22||(a===22&&b>=12)?0:3)' || {
  [[ $? == 3 ]] && fail "Node.js 22.12 or later is required."
  fail "node does not start, its error is above. Check NODE_OPTIONS and NODE_USE_SYSTEM_CA: --use-openssl-ca and a system CA option cannot be used together."
}

# Install the pinned dependencies in the plugin's data folder, in a folder for each lock
# file. They are installed in a temporary folder that gets its name only when it is
# complete: a failed or interrupted install is never used, and the next start does it
# again. Sessions that start together work in different folders, and the first to finish
# wins. No lock is needed, so none can be left behind.
[[ -n ${CLAUDE_PLUGIN_DATA:-}${HOME:-} ]] || fail "neither CLAUDE_PLUGIN_DATA nor HOME is set: there is no folder to install the server in."
data_dir="${CLAUDE_PLUGIN_DATA:-$HOME/.cache/the-fellowship-of-the-ring}/vault-mcp"
lock_file="$plugin_root/mcp/package-lock.json"
read -r checksum size _ < <(cksum <"$lock_file")
install_dir="$data_dir/$checksum-$size"
server=node_modules/@bitbonsai/mcpvault/dist/server.js
is_complete() { [[ -f $install_dir/$server ]] && cmp -s "$lock_file" "$install_dir/package-lock.json"; }

# Renames a folder. Fails, without moving it inside, if the new name is a folder in use.
rename() { node -e 'require("fs").renameSync(process.argv[1], process.argv[2])' "$1" "$2" 2>/dev/null; }

if ! is_complete; then
  mkdir -p "$data_dir"
  # What interrupted installs left.
  find "$data_dir" -maxdepth 1 -name 'tmp.*' -mtime +1 -exec rm -rf {} + 2>/dev/null || true
  new_dir="$(mktemp -d "$data_dir/tmp.XXXXXX")"
  trap 'rm -rf "$new_dir"' EXIT
  cp "$plugin_root/mcp/package.json" "$lock_file" "$new_dir/"
  (cd "$new_dir" && "${npm_env[@]}" npm ci --ignore-scripts --omit=dev --no-audit --no-fund) >&2 \
    || fail "cannot install the server dependencies in $data_dir"
  installed="$(cd "$new_dir" && node -p 'require("./node_modules/@bitbonsai/mcpvault/package.json").version')"
  expected="$(cd "$plugin_root/mcp" && node -p 'require("./package.json").dependencies["@bitbonsai/mcpvault"]')"
  [[ $installed == "$expected" ]] || fail "installed server $installed, expected $expected"
  if ! rename "$new_dir" "$install_dir" && ! is_complete; then
    # A damaged install is in the way. If another session replaces it first, its copy is used.
    rename "$install_dir" "$data_dir/tmp.damaged.$$" && rm -rf "$data_dir/tmp.damaged.$$"
    rename "$new_dir" "$install_dir" || is_complete || fail "cannot replace the damaged install in $install_dir"
  fi
  rm -rf "$new_dir"
  trap - EXIT
fi

cd "$install_dir"
exec node "$install_dir/$server" "$vault"
