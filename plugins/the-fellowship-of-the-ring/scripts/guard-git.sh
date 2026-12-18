#!/usr/bin/env bash
# PreToolUse hook: gimli needs the user's confirmation to commit or push, the
# other agents of the fellowship cannot do it. Other agents are not affected.
# This is a guard against mistakes, not a sandbox: README.md lists what it misses.
set -uo pipefail

# hooks.json starts bash with -p, which ignores BASH_ENV and the functions and shell
# options of the environment: the programs started here must not read it either.
unset BASH_ENV ENV

input=$(cat)
plugin='the-fellowship-of-the-ring'

if ! command -v jq >/dev/null 2>&1; then
  # Without jq the input cannot be parsed, so block anything that might match.
  # The shell joins quoted parts of a word, so the input is also read without quotes.
  # The file system may ignore letter case: GIT can be git.
  shopt -s nocasematch
  input="$input $(tr -d "\\\\\"'" <<<"$input")"
  if [[ $input == *"\"$plugin:"* && $input == *git* && $input =~ (commit|push|send-pack|p4.*submit) ]]; then
    echo "The $plugin plugin needs jq to check git commands. Install jq and retry." >&2
    exit 2
  fi
  exit 0
fi

# jq for Windows ends its lines with CRLF, and Git Bash would change arguments that look
# like paths.
case "${OSTYPE:-}" in
  msys*|cygwin*) jq() { MSYS_NO_PATHCONV=1 command jq "$@" | tr -d '\r'; } ;;
esac

{ read -r agent; read -r tool; read -r cwd; } < <(jq -r '.agent_type // "", .tool_name // "", .cwd // ""' <<<"$input")
[[ ${agent:-} == "$plugin:"* ]] || exit 0

command=$(jq -r '.tool_input.command // ""' <<<"$input")
if [[ $command == *$'\r'* ]]; then
  # Lines that end with CRLF, also after a backslash.
  rewritten=$(LC_ALL=C sed $'s/\r$//' <<<"$command" 2>/dev/null) && command="$rewritten"
fi

# In PowerShell the escape character is the backtick, also before a line break, and the
# backslash is an ordinary one: rewrite them the way shell-words.awk reads them.
if [[ $tool == PowerShell ]]; then
  rewritten=$(LC_ALL=C awk '{
    gsub(/\\/, "&&")
    joined = sub(/`$/, " "); gsub(/`/, "\\")
    printf "%s%s", $0, joined ? "" : "\n"
  }' <<<"$command" 2>/dev/null) && command="$rewritten"
fi

# The git commands that commit or publish: alone, or as the first word after another one.
verbs='commit|push|commit-tree|send-pack|http-push'
svn_verbs='dcommit|set-tree|commit-diff'
# The other commands of git: they cannot be aliases. Those that also create commits
# (merge, revert, cherry-pick, am, rebase...) are local work, and are not checked.
known='add|am|annotate|apply|archive|bisect|blame|branch|bugreport|bundle|cat-file|check-attr|check-ignore|check-mailmap|check-ref-format|checkout|checkout-index|cherry|cherry-pick|citool|clean|clone|column|commit-graph|config|count-objects|credential|daemon|describe|diagnose|diff|diff-files|diff-index|diff-tree|difftool|fast-export|fast-import|fetch|fetch-pack|filter-branch|fmt-merge-msg|for-each-ref|for-each-repo|format-patch|fsck|gc|grep|gui|hash-object|help|hook|imap-send|index-pack|init|interpret-trailers|log|ls-files|ls-remote|ls-tree|mailinfo|mailsplit|maintenance|merge|merge-base|merge-file|merge-index|merge-tree|mergetool|mktag|mktree|multi-pack-index|mv|name-rev|notes|pack-objects|pack-refs|patch-id|prune|prune-packed|pull|range-diff|read-tree|rebase|receive-pack|reflog|refs|remote|repack|replace|replay|request-pull|rerere|reset|restore|rev-list|rev-parse|revert|rm|send-email|shortlog|show|show-branch|show-index|show-ref|sparse-checkout|stage|stash|status|stripspace|submodule|switch|symbolic-ref|tag|unpack-file|unpack-objects|update-index|update-ref|update-server-info|upload-archive|upload-pack|var|verify-commit|verify-pack|verify-tag|version|whatchanged|worktree|write-tree'

# Most commands stop here, before any other process: those without git, and those that
# name no verb and where each git is followed by one of the commands above, or is part
# of another name (.gitignore, .git/config).
shopt -s nocasematch
plain="$command"
if [[ $command == *[\"\'\\]* ]]; then
  plain=$(tr -d "\\\\\"'\n" <<<"$command") || plain="$command"
fi
[[ $plain == *git* ]] || exit 0
if [[ ${#plain} -lt 2000 && ! $plain =~ (commit|push|send-pack|submit) ]]; then
  subcommand='^[[:space:]]+([a-z-]+)([[:space:];&|)]|$)'
  rest="$plain"
  while [[ $rest == *[Gg][Ii][Tt]* ]]; do
    rest="${rest#*[Gg][Ii][Tt]}"
    [[ $rest == [a-z0-9_/]* ]] && continue
    [[ $rest =~ $subcommand && "|$known|" == *"|${BASH_REMATCH[1]}|"* ]] || { rest=unknown; break; }
  done
  [[ $rest == unknown ]] || exit 0
fi
shopt -u nocasematch

# Matches "git commit" and "git push", also with global options in between, such as
# "git -C path commit" or "git --no-pager push", and also in text given to other programs.
value="(\"[^\"]*\"|'[^']*'|[^[:space:]]+)"
option="[[:space:]]+((-C|-c|--git-dir|--work-tree|--namespace)[[:space:]]+$value|-$value)"
verb="($verbs|(subtree|lfs)($option)*[[:space:]]+push|svn[[:space:]]+($svn_verbs)|p4[[:space:]]+submit)"
pattern="(^|[^[:alnum:]_-])git($option)*[[:space:]]+$verb([^[:alnum:]_-]|\$)"

# The pattern does not see words that the shell joins from quoted parts, as in the value
# of -c a="b c", nor lines joined by a backslash. shell-words.awk does: this reads its
# output for the command $1. $2 is set if a verb is written anywhere in the command, $3
# if the command has no redirections, substitutions or comments. Prints
#   alias NAME NEXT FOLDER  for a git command that is not known, with the word after it
# and at the end, only if the command was read completely, one of
#   found     it commits or pushes, or may do it with a name known only at run time
#   harmless  it only prints or searches text
#   clear     none of these
read_words() {
  LC_ALL=C awk -v commands_only=1 -f "${BASH_SOURCE[0]%/*}/shell-words.awk" <<<"$1" |
  LC_ALL=C awk -v mentioned="$2" -v direct="$3" -v verbs="$verbs" -v svn_verbs="$svn_verbs" -v known="$known" '
    BEGIN {
      depth = 0; verbs = "^(" verbs ")$"
      n = split(known, names, "|")
      for (i = 1; i <= n; i++) is_known[names[i]] = 1
      group["subtree"] = group["lfs"] = "^push$"; group["p4"] = "^submit$"; group["svn"] = "^(" svn_verbs ")$"
    }
    # There is one state for each subshell or substitution that is open:
    # 1 after git and its options, 2 if the next word is the value of an option (back is
    # the state after it), 3 after a command of group, such as subtree.
    function reset() {
      state[depth] = joined[depth] = runtime[depth] = launcher[depth] = 0
      first[depth] = wanted[depth] = ""
    }
    function finish() {
      if ((state[depth] == 1 || state[depth] == 3) && (runtime[depth] || launcher[depth])) unsure = 1
      look_up("-")
      reset()
    }
    function hit() { found = 1; if (other) exit }
    function look_up(after,    line) {
      if (wanted[depth] == "") return
      if (after !~ /^[a-z0-9_.\/=-]+$/) after = "-"
      line = "alias " wanted[depth] " " after " " place[depth]
      wanted[depth] = ""
      if (!(line in printed)) print line
      printed[line] = 1
    }
    function inside(base, name) {
      if (name ~ /[$`*?\[]/) return base
      return (base == "" || name ~ /^([\/~]|[A-Za-z]:)/) ? name : base "/" name
    }
    function open_git() { state[depth] = 1; joined[depth] = runtime[depth] = 0; place[depth] = folder[depth] }
    function enter(name) { state[depth] = 3; current[depth] = name }

    { type = substr($0, 1, 1); raw = substr($0, 2); word = tolower(raw) }
    type == "Z" { finish(); complete = 1 }
    type == "E" { finish() }
    type == "(" { folder[depth + 1] = folder[depth]; depth++; reset() }
    type == ")" { finish(); if (depth > 0) depth--; joined[depth] = 0 }
    type == "G" { joined[depth] = 1 }
    type == "X" {
      other = 1
      if (state[depth] == 2) state[depth] = back[depth]
    }
    type == "C" {
      look_up(word)
      if (match(word, /alias\.[a-z0-9-]+/)) defined[substr(word, RSTART + 6, RLENGTH - 6)] = 1
      if (word ~ /^--pre/) other = 1
      if (word ~ /^(.*\/)?(xargs|parallel)$/) launcher[depth] = 1
      if (first[depth] == "") {
        if (word !~ /^(echo|printf|ls|cat|grep|egrep|fgrep|rg|head|tail|wc|cd|pwd)$/) other = 1
        if (word !~ /^(if|then|else|elif|do|while|until|!|[{]|time|env|command|exec|[a-z_][a-z0-9_]*=.*)$/) {
          first[depth] = word
          if (word ~ /^(.*[\/\\])?git-/) {
            name = word; sub(/^.*git-/, "", name); sub(/\.exe$/, "", name)
            open_git()
            if (name ~ verbs) hit()
            else if (name in group) enter(name)
            else state[depth] = 0
            next
          }
        }
      } else if (first[depth] ~ /^(cd|pushd)$/ && word !~ /^-/) {
        folder[depth] = inside(folder[depth], raw); first[depth] = "done"
      }

      if (state[depth] == 2) {
        if (option[depth] == "-C" || option[depth] == "--git-dir") place[depth] = inside(place[depth], raw)
        state[depth] = back[depth]
      } else if (state[depth] == 1) {
        if (word ~ verbs) hit()
        else if (joined[depth]) { }
        else if (raw ~ /^(-C|-c|--git-dir|--work-tree|--namespace|--config-env|--attr-source|--super-prefix)$/) {
          option[depth] = raw; back[depth] = 1; state[depth] = 2
        }
        else if (word ~ /^-/) { if (word ~ /^--git-dir=/) place[depth] = inside(place[depth], substr(raw, 11)) }
        else if (word ~ /[$]/ || word == "{}" || word == "") runtime[depth] = 1
        else if (word in group) enter(word)
        else {
          state[depth] = 0
          if (!(word in is_known)) {
            if (runtime[depth] || launcher[depth] || word in defined) unsure = 1
            if (word ~ /^[a-z0-9][a-z0-9-]*$/) wanted[depth] = word
          }
        }
      } else if (state[depth] == 3) {
        if (word ~ group[current[depth]]) hit()
        else if (joined[depth]) { }
        else if (raw ~ /^(-P|--prefix|-m|--message|-b|--branch)$/) { option[depth] = raw; back[depth] = 3; state[depth] = 2 }
        else if (word ~ /[$]/ || word == "{}") runtime[depth] = 1
        else if (word !~ /^-/) {
          state[depth] = 0
          if (runtime[depth] || launcher[depth]) unsure = 1
        }
      }
      joined[depth] = 0
      if (state[depth] == 0 && wanted[depth] == "" && word ~ /^(.*[\/\\])?git(\.exe)?$/) open_git()
    }
    END {
      if (found && other) print "found"
      else if (!complete) exit
      else if (direct && !other) print "harmless"
      else if (unsure && mentioned) print "found"
      else print "clear"
    }'
}

# Whether the git alias $1, used in folder $2 and followed by $3, commits or pushes. $4
# is the number of aliases already followed. It only reads the configuration: if that
# fails, the alias is treated as one that does.
aliases=()
aliases_of=''
aliases_status=''
publishing_alias() {
  local folder="${2/#\~/$HOME}" entry key text=''
  [[ $folder == /* || $folder == [A-Za-z]:* ]] || folder="$cwd/$folder"
  [[ -d $folder ]] || folder="$cwd"
  if [[ $aliases_of != "$folder" ]]; then
    aliases=()
    aliases_of="$folder"
    aliases_status=''
    while IFS= read -r -d '' entry; do
      if [[ $entry == 'status '* ]]; then aliases_status="${entry#status }"; else aliases+=("$entry"); fi
    done < <(git -C "$folder" config -z --get-regexp '^alias\.' </dev/null; printf 'status %s\0' $?)
  fi
  [[ $aliases_status == [01] ]] || return 0  # 1: there are no aliases
  for entry in ${aliases[@]+"${aliases[@]}"}; do
    key="${entry%%$'\n'*}"
    key="${key#alias.}"
    [[ ${key%.command} == "$1" && $entry == *$'\n'* ]] && text="${entry#*$'\n'}"
  done
  [[ -n $text ]] || return 1
  if [[ $text == '!'* ]]; then text="${text#!}"; else text="git $text"; fi
  [[ $3 == - ]] || text="$text $3"
  publishes "$text" "$folder" $(($4 + 1))
}

# Whether the command $1, run in folder $2, commits or pushes, or may do it.
publishes() {
  local direct='' matched='' mentioned='' lines=() line name after place i
  (( $3 > 10 )) && return 0  # a chain of aliases this long is treated as a loop
  # What is in these characters can run, or turn printed text into a script. ${x@P},
  # ${!x}, ${a[x]}, ${x:x} and $[x] can run a command written in a variable (with $'...'
  # or printf -v), through a prompt or an array index: only plain ${name} is allowed.
  local expansion='\$\{[^}]*[^A-Za-z0-9_}]|printf[^;&|]*[[:space:]]-v'
  [[ $tool == PowerShell || $1 == *[\<\>\(\)\`\#]* || $1 == *'$['* || $1 =~ $expansion ]] || direct=1
  if grep -Eq -- "$pattern" <<<"$1"; then
    [[ -n $direct ]] || return 0
    matched=1
  fi
  grep -Eqi "(^|[^[:alnum:]_])($verbs|$svn_verbs|submit)([^[:alnum:]_-]|\$)" <<<"$1" && mentioned=1
  # Such an expansion, or eval, can run a git command written in a variable, also as
  # $'\x24\x28...'.
  [[ -n $mentioned && ( $1 == *'$['* || $1 =~ $expansion || $1 =~ (^|[^[:alnum:]_-])eval([^[:alnum:]_-]|$) ) ]] && return 0

  while IFS= read -r line; do lines+=("$line"); done < <(read_words "$1" "$mentioned" "$direct")
  (( ${#lines[@]} )) || return 0
  case "${lines[${#lines[@]} - 1]}" in
    harmless) return 1 ;;
    clear) [[ -z $matched ]] || return 0 ;;
    *) return 0 ;;  # found, or not read to the end
  esac
  for (( i = 0; i < ${#lines[@]} - 1; i++ )); do
    read -r _ name after place <<<"${lines[i]}"
    publishing_alias "$name" "$place" "$after" "$3" && return 0
  done
  return 1
}

# Claude Code lets the call through if this hook is not over in its timeout (10 s in
# hooks.json), so the check has a limit in real time. In doubt (no awk, or too slow) the
# command is treated as a match. The CPU limit ends what is left in the background.
left=$(( SECONDS < 6 ? 7 - SECONDS : 1 ))
verdict=''
IFS= read -r -t "$left" verdict < <(
  exec 2>/dev/null
  ulimit -t 7
  if publishes "$command" "$cwd" 0; then echo found; else echo clear; fi
)
[[ $verdict == clear ]] && exit 0

if [[ $agent == "$plugin:gimli" ]]; then
  decision='ask'
  reason='Gimli wants to commit or push. Confirm only if you approved this change.'
else
  decision='deny'
  reason='Only gimli can commit or push, after the user approves. Finish your work and report it.'
fi

jq -n --arg decision "$decision" --arg reason "$reason" '{
  hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: $decision,
    permissionDecisionReason: $reason
  }
}'
