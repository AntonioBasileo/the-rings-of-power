#!/usr/bin/env bash
# PreToolUse hook: among the agents of the fellowship only bilbo can touch the
# second brain vault, and he can never delete or move a note and must get the user's
# confirmation for every write. The others are blocked from the obsidian MCP tools
# and from the tool calls that reach the vault. The main session without gandalf and
# the agents outside the plugin are not affected.
# This is a guard against mistakes, not a sandbox.
set -uo pipefail

# hooks.json starts bash with -p, which ignores BASH_ENV and the functions and shell
# options of the environment: the programs started here must not read it either.
unset BASH_ENV ENV

plugin='the-fellowship-of-the-ring'

if ! command -v jq >/dev/null 2>&1; then
  # Without jq the input cannot be parsed: block plugin agents other than bilbo
  # from anything that looks like the vault.
  input=$(cat)
  if [[ $input == *"\"$plugin:bilbo\""* && $input =~ (delete_note|move_note|move_file|write_note|patch_note|update_frontmatter|manage_tags) ]]; then
    echo "The $plugin plugin needs jq to check Bilbo's writes. Install jq and retry." >&2
    exit 2
  fi
  # Bilbo has only the obsidian tools: anything else under his name is not him.
  bilbo_pattern="\"agent_type\"[[:space:]]*:[[:space:]]*\"$plugin:bilbo\""
  tool_pattern='"tool_name"[[:space:]]*:[[:space:]]*"[^"]*obsidian'
  if [[ $input =~ $bilbo_pattern && ! $input =~ $tool_pattern ]]; then
    echo "The $plugin plugin needs jq to check this call. Install jq and retry." >&2
    exit 2
  fi
  if [[ $input == *"\"$plugin:"* && $input != *"\"$plugin:bilbo\""* ]] &&
     [[ $input == *obsidian* || ( -n ${FELLOWSHIP_VAULT_PATH:-} && $input == *"${FELLOWSHIP_VAULT_PATH}"* ) ]]; then
    echo "The $plugin plugin needs jq to protect the vault. Install jq and retry." >&2
    exit 2
  fi
  exit 0
fi

# Windows with Git Bash. jq for Windows ends its lines with CRLF, and Git Bash would
# change arguments that look like paths.
windows=false
case "${OSTYPE:-}" in
  msys*|cygwin*)
    windows=true
    jq() { MSYS_NO_PATHCONV=1 command jq "$@" | tr -d '\r'; } ;;
esac

# Long contents (a file to write, a text for an MCP server) are never checked: they
# are dropped once, here, so that the rest does not slow down with their size.
input=$(jq -c '
  def trim($key):
    if type == "object" then with_entries(.key as $k | .value |= trim($k))
    elif type == "array" then map(trim($key))
    elif type == "string" and length > 4096
      and ($key | test("^(file_path|path|notebook_path|pattern|command|cmd|script)$"; "i") | not) then ""
    else . end;
  .tool_input |= trim("")')
agent=$(jq -r '.agent_type // ""' <<<"$input")
[[ $agent == "$plugin:"* ]] || exit 0

decide() {
  jq -n --arg decision "$1" --arg reason "$2" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: $decision,
      permissionDecisionReason: $reason
    }
  }'
  exit 0
}
deny() { decide deny "$1"; }

tool=$(jq -r '.tool_name // ""' <<<"$input")

# The obsidian tools. Claude Code names them mcp__<server>__<tool>, GitHub Copilot CLI
# <server>-<tool>, such as obsidian-read_note. The tools of Claude Code that are not
# MCP tools never contain "obsidian", nor do the built-in tools of Copilot.
vault_tool=false
if [[ $tool =~ ^mcp__.*obsidian ]]; then
  vault_tool=true
  operation="${tool##*__}"
elif [[ $tool != mcp__* && $tool == *obsidian* ]]; then
  vault_tool=true
  operation="${tool##*-}"
fi

# Bilbo can read the vault freely. He can never delete or move a note, and every
# write needs the user's confirmation. He has no other tool: a call to anything else
# under his name comes from an agent that took his name, which must not pass unchecked.
if [[ $agent == "$plugin:bilbo" ]]; then
  [[ $vault_tool == true ]] || deny 'Bilbo works only with the obsidian tools of this plugin.'
  case "$operation" in
    delete_note|move_note|move_file)
      deny 'Bilbo never deletes, moves or renames notes. Report the problem and propose a change to the content instead.' ;;
    write_note|patch_note|update_frontmatter|manage_tags)
      decide ask 'Bilbo wants to change the vault. Confirm only if you approved exactly this change.' ;;
  esac
  exit 0
fi

reason='Only bilbo can read or change the second brain vault. Put what you need to know, or what should be recorded, in your final report: Gandalf passes it to Bilbo.'

[[ $vault_tool == true ]] && deny "$reason"
if [[ $tool == ReadMcpResourceTool ]]; then
  [[ $(jq -r '.tool_input.server // "" | tostring' <<<"$input") == *obsidian* ]] && deny "$reason"
fi

vault="${FELLOWSHIP_VAULT_PATH:-}"
[[ -n $vault ]] || exit 0

# Claude Code lets the call through if a hook fails or exceeds its timeout (10 s in
# hooks.json). So the check runs in a second process: if it fails or is not over in
# 8 seconds, the call is denied. "onFailure": "block" in hooks.json would do it too,
# but for every agent and session, and would block all their tools if this script
# could not start.
slow_reason='This call could not be checked against the second brain vault in time. Split it, or use shorter paths and narrower globs. If it happens with short commands too, check that awk works.'
if [[ ${1:-} != --check ]]; then
  # The check ends its output with a NUL only if it succeeds. The CPU limit ends it,
  # so that it does not go on in the background.
  IFS= read -r -d '' -t 8 decision < <(
    exec 2>/dev/null
    ulimit -t 8
    "$BASH" -p "${BASH_SOURCE[0]}" --check <<<"$input" && printf '\0'
  ) || deny "$slow_reason"
  [[ -z $decision ]] || printf '%s\n' "$decision"
  exit 0
fi

vault="${vault/#\~/$HOME}"
vault="${vault%/}"
[[ -d $vault ]] && vault="$(cd "$vault" && pwd -P)"
vault_name="$(basename "$vault")"

# The folders that contain the vault, up to the root.
parents=()
parent="$vault"
while [[ $parent == */* && -n $parent ]]; do
  parent="${parent%/*}"
  parents+=("${parent:-/}")
done

cwd=$(jq -r '.cwd // ""' <<<"$input")
cwd="${cwd:-$PWD}"

# The loops over words and files give up by themselves before the limit above.
too_long() { (( SECONDS >= 5 )) && deny "$slow_reason"; }

# Folders are compared with -ef (same file on disk), not by name: this covers
# symbolic links, ".." and file systems that ignore letter case. The functions
# below start no process for ordinary words, because a command can have thousands.

# Sets $path to the absolute form of $1, relative to the folder $2.
absolute() {
  path="$1"
  if [[ $windows == true ]]; then
    # C:\folder is /c/folder in Git Bash.
    path="${path//\\//}"
    [[ $path == [A-Za-z]:* ]] && path="/${path:0:1}/${path:2}"
  fi
  case "$path" in
    '~'|'~/'*) path="$HOME${path:1}" ;;
    '$HOME'|'$HOME/'*) path="$HOME${path:5}" ;;
    '${HOME}'*) path="$HOME${path:7}" ;;
    '$PWD'|'$PWD/'*) path="$2${path:4}" ;;
    '${PWD}'*) path="$2${path:6}" ;;
  esac
  [[ $path == /* ]] || path="$2/$path"
}

# The system cannot open a path over its limit (1024 bytes on macOS), so the checks
# below do not recognise it, but a program that first removes "." and ".." can, and so
# can a shell that is already in the folder. Sets $short to the path $1 without them,
# and fails if that changes nothing. After a symbolic link ".." has two meanings: with
# $2 = text the folder that holds the link, as for cd and Node; with $2 = disk the one
# above its target, as for the system. The second is what the checks below see anyway,
# except in long paths: 256 characters are never more than 1024 bytes. The others are
# skipped, because a command can have thousands of words.
shorten() {
  local part IFS=/
  (( ${#1} > 256 )) || [[ $2 == text && $1/ == */../* ]] || return 1
  short=""
  for part in $1; do
    case "$part" in
      ''|.) ;;
      ..)
        if [[ $2 == disk && -L $short ]]; then
          short="$(cd -P "$short/.." 2>/dev/null && pwd -P)"
          short="${short%/}"
        else
          short="${short%/*}"
        fi ;;
      *) short="$short/$part" ;;
    esac
  done
  short="${short:-/}"
  [[ $short != "$1" ]]
}

# Inside the vault: the deepest existing folder of the path, or one above it, is
# the vault.
in_vault() {
  local path short target hops=0
  absolute "$1" "$2"
  shorten "$path" text && in_vault "$short" / && return 0
  shorten "$path" disk && in_vault "$short" / && return 0
  while [[ -L $path && ! -d $path ]] && (( hops++ < 10 )); do
    target="$(readlink "$path")"
    [[ $target == /* ]] || target="${path%/*}/$target"
    path="$target"
  done
  while [[ ! -d $path && $path == */* ]]; do path="${path%/*}"; done
  path="${path:-/}"
  while true; do
    [[ $path -ef $vault ]] && return 0
    [[ $path -ef / || ! -d $path/.. ]] && return 1
    path="$path/.."
  done
}

# An existing folder that contains the vault: searching it reaches the vault too.
contains_vault() {
  local path short parent
  absolute "$1" "$2"
  shorten "$path" text && contains_vault "$short" / && return 0
  shorten "$path" disk && contains_vault "$short" / && return 0
  [[ -d $path ]] || return 1
  for parent in "${parents[@]}"; do
    [[ $path -ef $parent ]] && return 0
  done
  return 1
}

reaches_vault() { in_vault "$1" "$2" || contains_vault "$1" "$2"; }

# Denies if the glob $1, relative to the folder $2, expands to something that fails
# the check $3 (default: in the vault, or a folder that contains it). Sets
# $first_folder to the first folder found. Plain files are in the vault only if
# their folder is, so each folder is checked once.
# "." and ".." found by a wildcard are ignored: ".*" is usually a pattern for names.
check_glob() {
  local path match folder="" check="${3:-reaches_vault}" complete=false start rest found
  absolute "$1" "$2"
  start="${path%%[\*\?\[]*}"
  start="${start%/*}/"
  rest="/${path:${#start}}/"
  first_folder=""
  while IFS= read -r -t 3 match; do
    too_long
    [[ $match == '//complete' ]] && { complete=true; break; }
    found="/${match:${#start}}/"
    [[ $rest != */../* && ( $found == */../* || $found == */./* ) ]] && continue
    if [[ ${match%/*} != "$folder" ]]; then
      folder="${match%/*}"
      in_vault "$folder/" / && deny "$reason"
    fi
    if [[ -d $match ]]; then
      first_folder="${first_folder:-$match}"
      "$check" "$match" / && deny "$reason"
    elif [[ -L $match ]]; then
      in_vault "$match" / && deny "$reason"
    fi
  done < <(exec 2>/dev/null; ulimit -t 3; shopt -s nocaseglob; compgen -G "$path"; echo '//complete')
  # Without the last line, the expansion took more than 3 seconds. The CPU limit
  # ends it, so that it does not go on in the background.
  [[ $complete == true ]] || deny "$slow_reason"
}

# The parts of a word that can be a path on their own: --file=PATH, PATH:/mount,
# {PATH,x}, and the value attached to an option, such as -C../folder. $3 is the
# check, as in check_glob. A lone "~" is not a path here: it can come from "=~".
check_parts() {
  local word="$1" base="$2" check="${3:-reaches_vault}" part IFS
  if [[ $word == -[!-]?* ]]; then
    part="${word:2}"
    [[ ! $part =~ ^/+$ ]] && "$check" "$part" "$base" && deny "$reason"
  fi
  [[ $word == *[=:,{}]* ]] || return
  IFS='=:,{}'
  for part in $word; do
    [[ -z $part || $part == '~' || $part =~ ^/+$ ]] && continue
    "$check" "$part" "$base" && deny "$reason"
  done
}

set -f  # words are split and expanded only where this script says so

# 1. Working directory inside the vault.
in_vault "$cwd" / && deny "$reason"

# 2. Path fields. Searches (Grep, Glob) cannot start from a folder that contains
#    the vault, cwd included. A Glob pattern starts from its part without wildcards.
max_path=4096  # longer ones are denied, because shortening them could take too long
paths=$(jq -r '.tool_input | (.file_path, .path, .notebook_path) // empty | strings' <<<"$input")
while IFS= read -r field; do
  [[ -n $field ]] || continue
  (( ${#field} > max_path )) && deny "$slow_reason"
  in_vault "$field" "$cwd" && deny "$reason"
  [[ $tool == Grep || $tool == Glob || $tool == LS ]] && contains_vault "$field" "$cwd" && deny "$reason"
done <<<"$paths"
if [[ ($tool == Grep || $tool == Glob) && -z $paths ]]; then
  contains_vault "$cwd" / && deny "$reason"
fi
if [[ $tool == Glob ]]; then
  pattern=$(jq -r '.tool_input.pattern // ""' <<<"$input")
  (( ${#pattern} > max_path )) && deny "$slow_reason"
  absolute "${paths:-.}" "$cwd"
  start_folder="$path"
  start="${pattern%%[\*\?\[\{]*}"
  [[ $start == */* ]] && reaches_vault "${start%/*}/" "$start_folder" && deny "$reason"
  check_parts "$pattern" "$start_folder"
  check_glob "$pattern" "$start_folder"
fi

# 3. Other MCP servers, and tools such as LSP or SendUserFile: every field that holds a path, by its name, and every other
#    one-line value with a slash, globs included. Folders that contain the vault are blocked too,
#    because the server may search them.
case "$tool" in
  Read|Write|Edit|MultiEdit|NotebookEdit|TodoWrite|Grep|Glob|LS|Bash|PowerShell|Monitor) other_tool=false ;;
  *) other_tool=true ;;
esac
if [[ $other_tool == true ]]; then
  while IFS=$'\t' read -r kind value; do
    too_long
    if [[ $value == file://* ]]; then
      value="${value#file://}"
      printf -v value '%b' "${value//\%/\\x}" 2>/dev/null
    fi
    [[ $kind == path || $value == */* || $value == .. ]] || continue
    [[ $kind != path && $value =~ ^/+$ ]] && continue
    reaches_vault "$value" "$cwd" && deny "$reason"
    [[ $value == */* && $value == *[\*\?\[]* ]] && check_glob "$value" "$cwd"
  done < <(jq -r '
    .tool_input | paths(strings) as $p | getpath($p) as $value
    | select($value != "" and ($value | length) <= 4096 and ($value | test("[\n\t]") | not))
    | (([$p[] | strings] | last) // "") as $key
    | (if $key | test("path|file|dir|folder|source|src|dest|dst|target|root|cwd|uri"; "i") then "path" else "text" end)
      + "\t" + $value' <<<"$input")
fi

# 4. Shell commands. shell-words.awk splits them, and every word is checked as a
#    path from the folder the command is in, following cd. MCP servers use several
#    names for the field.
command=$(jq -r '
  .tool_input | [paths(strings) as $p
    | select(([$p[] | strings] | last // "") | test("^(command|cmd|script)$"; "i"))
    | getpath($p)] | join("\n")' <<<"$input")
[[ -n $command ]] || exit 0

# In PowerShell the backslash separates folders, and the backtick is the escape character.
if [[ $windows == true && $tool == PowerShell ]]; then
  command=$(LC_ALL=C awk '{
    sub(/\r$/, ""); gsub(/\\/, "/")
    joined = sub(/`$/, " "); gsub(/`/, "\\")
    printf "%s%s", $0, joined ? "" : "\n"
  }' <<<"$command") || deny "$slow_reason"
fi

# The shell removes quotes and backslashes: so does this comparison.
[[ $(tr -d "\\\\\"'" <<<"$command") == *FELLOWSHIP_VAULT_PATH* ]] && deny "$reason"

base="$cwd"
previous_base=""
unknown_base=false  # the command moved to a folder only known at run time
pushed=""           # folders to go back to with popd, one per line

start_command() {
  command_name=""
  harmless=false   # the command does not read the folders it names
  moving=""        # cd or pushd, until its folder is found
  physical=false   # cd -P
  walks=false      # the command searches folders recursively, the current one by default
  reads=false      # the command works on whole folders, so a lone / is the root
  pattern=false    # the next word is the pattern of a search, not a path
  has_path=false   # the command names an existing path
  tool_name=""
}

end_command() {
  [[ $moving == cd ]] && { previous_base="$base"; base="$HOME"; }
  [[ $walks == true && $has_path == false ]] && contains_vault "$base" / && deny "$reason"
  start_command
}

# A subshell starts from the current folder and, when it ends, leaves both the
# folder and the command around it as they were.
state='base previous_base unknown_base pushed command_name harmless moving walks reads pattern has_path tool_name'
depth=0
open_scope() {
  local name
  for name in $state; do eval "saved_${depth}_$name=\$$name"; done
  (( depth++ ))
  start_command
}
close_scope() {
  local name
  (( depth > 0 )) || return  # the ")" of a case pattern
  (( depth-- ))
  for name in $state; do eval "$name=\$saved_${depth}_$name"; done
}

move_to() {
  previous_base="$base"
  base="$1"
}

# A word whose value is only known at run time, such as $X/Vault/a.md: all that can
# be recognised is the name of the vault folder: with its exact case anywhere, and
# in any case right after the unknown part. Otherwise a vault named Acme would block
# $X/src/com/acme.
names_vault() {
  local found=1 rest="$1"
  [[ "/$rest/" == *"/$vault_name/"* ]] && return 0
  if [[ $rest == *'$'* ]]; then
    rest="${rest##*\$}"
    [[ $rest == */* ]] || return 1
    rest="${rest#*/}"
  fi
  while [[ $rest == ./* || $rest == ../* ]]; do rest="${rest#*/}"; done
  shopt -s nocasematch
  [[ "$rest/" == "$vault_name"/* ]] && found=0
  shopt -u nocasematch
  return $found
}

check_word() {
  local word="$1" type="$2" path short is_tool=true check=reaches_vault assignment='^[A-Za-z_][A-Za-z0-9_]*='

  if [[ $type == C && $pattern == true && $word != -* ]]; then
    pattern=false
    in_vault "$word" "$base" && deny "$reason"
    return
  fi

  if [[ $type == C && -z $command_name && ! $word =~ $assignment ]]; then
    case "$word" in
      if|then|elif|else|while|until|do|'!'|'{'|time) ;;
      *) command_name="$word" ;;
    esac
    case "$word" in
      echo|printf|'['|'[['|test|expr|export|basename|dirname) harmless=true ;;
    esac
  fi

  # Naming a folder that contains the vault matters only to a command that could
  # read it. Text, redirections and assignments are checked for the vault itself.
  [[ $type != C || $harmless == true || $word =~ $assignment ]] && check=in_vault

  if [[ $type == C && $harmless == false ]]; then
    # The path of a command in front (/usr/bin/env rg) is not a folder to search.
    case "$tool_name:${word##*/}" in
      :rg|:ag|:ack|:fd|:find|:tree|:du) has_path=false ;;
    esac
    case "${word##*/}" in
      grep|egrep|fgrep|zgrep)
        [[ $tool_name == git ]] && walks=true
        tool_name=grep; reads=true; pattern=true ;;
      rg|ag|ack|fd) tool_name=rg; walks=true; reads=true; pattern=true ;;
      find|tree|du) tool_name=find; walks=true; reads=true ;;
      ls) tool_name=ls; reads=true ;;
      cp|mv|rsync|tar|zip|chmod|chown|rm) reads=true ;;
      git) tool_name=git ;;
      *) is_tool=false ;;
    esac
    case "$word" in
      cd|pushd) moving="$word"; physical=false; return ;;
      popd)
        if [[ -n $pushed ]]; then
          move_to "${pushed%%$'\n'*}"
          pushed="${pushed#*$'\n'}"
        fi
        return ;;
      -)
        if [[ -n $moving ]]; then
          [[ -n $previous_base ]] || deny 'The folder that "cd -" leads to is not known here, and the second brain vault must stay out of reach. Use its path.'
          moving=""
          move_to "$previous_base"
        fi
        return ;;
      --files|--regexp*|--file*) pattern=false ;;
      --recursive|--dereference-recursive) [[ $tool_name == grep ]] && walks=true ;;
      -[!-]*)
        [[ -n $moving && $word == -*P* ]] && physical=true
        [[ $word == -*[ef]* ]] && pattern=false
        [[ $tool_name == grep || $tool_name == rg ]] && [[ $word == -*e ]] && pattern=true
        [[ ($tool_name == grep || $tool_name == ls) && $word == -*[rR]* ]] && walks=true ;;
    esac
  fi

  # A lone slash is the root only for commands that work on folders. Elsewhere it
  # is a division, a separator, or with // and /* a comment in code.
  if [[ $word =~ ^(/+|/\*+/?|\*+/)$ || ($type == L && $word =~ ^[/*]+$) ]]; then
    [[ $type != L && $reads == true && $word =~ ^/\**$ ]] && deny "$reason"
    return
  fi
  [[ $type == L && $word == '~' ]] && return

  if [[ $word == -* ]]; then
    check_parts "$word" "$base" "$check"
    return
  fi

  in_vault "$word" "$base" && deny "$reason"
  absolute "$word" "$base"
  if [[ $path == *'$'* || $unknown_base == true ]]; then
    names_vault "$word" && deny "$reason"
  fi

  if [[ -n $moving && $type == C ]]; then
    # Moving to a folder is allowed; what the command then does there is checked.
    [[ $moving == pushd ]] && pushed="$base"$'\n'"$pushed"
    moving=""
    # cd removes ".." from the text of the path, unless it has the option -P. With -P a
    # path over the limit of the system opens only once shortened, see above.
    if [[ $physical == true ]]; then
      path="$( { cd -P "$path" || { shorten "$path" disk && cd -P "$short"; }; } 2>/dev/null && pwd -P || printf '%s' "$path")"
    elif shorten "$path" text && [[ -d $short ]]; then
      path="$short"
    fi
    if [[ -d $path ]]; then
      move_to "$path"
      [[ $word == /* || $word == '~'* ]] && unknown_base=false
    elif [[ $word == *[\*\?\[]* ]]; then
      check_glob "$word" "$base" in_vault
      [[ -n $first_folder ]] && move_to "$first_folder"
    elif [[ $path == *'$'* ]]; then
      unknown_base=true
    fi
    return
  fi

  "$check" "$word" "$base" && deny "$reason"
  [[ $type == C && $is_tool == false && -e $path ]] && has_path=true
  check_parts "$word" "$base" "$check"
  # In text, only globs with a folder: a lone * is a bullet or a product.
  if [[ $word == *[\*\?\[]* && ($type != L || $word == */*) ]]; then
    check_glob "$word" "$base" "$check"
    [[ $type == C && -n $first_folder ]] && has_path=true
  fi
}

start_command
complete=false
while IFS= read -r -t 3 line; do
  too_long
  case "$line" in
    Z) complete=true ;;
    E) end_command ;;
    '(') open_scope ;;
    ')') close_scope ;;
    X)
      [[ -z $moving ]] || deny "$slow_reason"
      pattern=false ;;
    ?*) check_word "${line:1}" "${line:0:1}" ;;
  esac
done < <(exec 2>/dev/null; ulimit -t 5; LC_ALL=C awk -f "$(dirname "${BASH_SOURCE[0]}")/shell-words.awk" <<<"$command")
# Too long, or awk did not work.
[[ $complete == true ]] || deny "$slow_reason"

exit 0
