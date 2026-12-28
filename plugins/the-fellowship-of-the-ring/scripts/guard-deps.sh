#!/usr/bin/env bash
# PreToolUse hook on shell and file editing tools, for the agents of the fellowship only:
# - a command that adds or updates a dependency, or a change to a build or dependency
#   file, needs the user's confirmation (aragorn, celeborn, galadriel, boromir) and is
#   denied to the other agents. A hook cannot know what legolas approved: the user does;
# - a command that installs without switching off install scripts or source builds is
#   denied, when it adds or updates a package, or when the dependency files have changes
#   that are not on the remote. Installing what the project already declares is allowed.
# The main session and the agents outside the plugin are not affected.
# This is a guard against mistakes, not a sandbox: README.md lists what it misses.
set -uo pipefail

# hooks.json starts bash with -p, which ignores BASH_ENV and the functions and shell
# options of the environment: the programs started here must not read it either.
unset BASH_ENV ENV

input=$(cat)
plugin='the-fellowship-of-the-ring'

if ! command -v jq >/dev/null 2>&1; then
  # Without jq the input cannot be parsed, so block anything that might match.
  if [[ $input == *"\"$plugin:"* ]] &&
     [[ $input =~ (npm|pnpm|yarn|bun|npx|pip|uv|poetry|ng|mvn|mvnw)[^\"]*(install|add|update|upgrade|new|sync|\ ci) ||
        $input =~ (pom\.xml|build\.gradle|package\.json|pyproject\.toml|requirements) ]]; then
    echo "The $plugin plugin needs jq to check dependency changes. Install jq and retry." >&2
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
name=${agent#"$plugin:"}
case "$name" in
  aragorn|celeborn|galadriel|boromir) adds=true ;;
  *) adds=false ;;
esac
dir=${cwd:-$PWD}

denied=''
added=''
# A reason is one line, without the character that separates the two.
deny() { [[ -n $denied ]] || denied=${1//[$'\n\x1f']/ }; }
# An addition or update of a dependency, or a change to its files: $1 says what. All of
# them are listed, so that the user knows what is being confirmed.
addition() {
  local what=${1//[$'\n\x1f']/ }
  [[ "; $added; " != *"; $what; "* ]] || return 0
  added+=${added:+; }$what
}

# Build and dependency files, and the files that say where packages come from.
is_dependency_file() {
  local status=1
  shopt -s nocasematch
  dependency_name "$1" && status=0
  shopt -u nocasematch
  return "$status"
}
dependency_name() {
  local base=${1##*/}
  case "$base" in
    pom.xml|build.gradle|build.gradle.kts|settings.gradle|settings.gradle.kts|*.versions.toml|extensions.xml) return 0 ;;
    package.json|package-lock.json|npm-shrinkwrap.json|yarn.lock|pnpm-lock.yaml|pnpm-workspace.yaml|bun.lock|bun.lockb) return 0 ;;
    .npmrc|.yarnrc|.yarnrc.yml|pip.conf|uv.toml|poetry.toml|bunfig.toml|.bunfig.toml) return 0 ;;
    .pnpmfile.cjs|.pnpmfile.mjs|pnpmfile.cjs|maven-wrapper.properties|gradle-wrapper.properties) return 0 ;;
    settings.xml) [[ $1 == *.m2/* || $1 == *.mvn/* ]] && return 0 ;;
    requirements*.txt|constraints*.txt|pyproject.toml|setup.py|setup.cfg|Pipfile|Pipfile.lock|poetry.lock|uv.lock) return 0 ;;
    *.txt) [[ $1 == */requirements/* || $1 == requirements/* ]] && return 0 ;;
  esac
  return 1
}

# The files a patch changes, from its text on standard input.
patched() {
  local line file
  while IFS= read -r line; do
    case "$line" in
      '*** Add File: '*|'*** Update File: '*|'*** Delete File: '*) file=${line#*File: } ;;
      '*** Move to: '*) file=${line#*Move to: } ;;
      '+++ '*|'--- '*) file=${line#??? }; file=${file%%$'\t'*} ;;
      'rename to '*) file=${line#rename to } ;;
      *) continue ;;
    esac
    is_dependency_file "${file%$'\r'}" && addition "a patch of ${file##*/}"
  done
}

# Credentials written in a command do not go into the messages: user and password of an
# address, its query, the values of the options that take a secret and of assignments to
# a name that holds one. Other words stay: they can be the packages to confirm.
redact() {
  local secret='([Tt][Oo][Kk][Ee][Nn]|[Pp][Aa][Ss][Ss][Ww][Oo][Rr][Dd]|[Pp][Aa][Ss][Ss][Ww][Dd]|[Ss][Ee][Cc][Rr][Ee][Tt]|_[Aa][Uu][Tt][Hh]|[Aa][Pp][Ii][_-]?[Kk][Ee][Yy]|_[Kk][Ee][Yy]|[Oo][Tt][Pp])'
  local option='(_auth|_authToken|_password|otp|token|auth-token|access-token|password|passwd|secret|client-secret|api-key|apikey|key|[^[:space:]=]*:_[A-Za-z]+)'
  sed -E \
    -e 's#(://)[^/[:space:]]*@#\1***@#g' \
    -e 's#(://[^[:space:]?;]*)\?[^[:space:];]*#\1?***#g' \
    -e "s#((^|[[:space:]])--$option(=|[[:space:]]+))[^[:space:];]+#\\1***#g" \
    -e "s#($secret([_-][A-Za-z0-9_]*)?=)[^=[:space:];][^[:space:];]*#\\1***#g" <<<"$1"
}

finish() {
  local decision reason
  if [[ -n $added && $adds != true ]]; then
    decision=deny reason="$name does not add or update dependencies ($added). Report what is needed."
  elif [[ -n $denied ]]; then
    decision=deny reason=$denied
  elif [[ -n $added ]]; then
    decision=ask reason="$name wants to add or update dependencies: $added. This hook cannot know what Legolas approved: confirm only if he approved exactly all of this."
  else
    exit 0
  fi
  # Without sed the details are left out rather than shown as they are.
  reason=$(redact "$reason") && [[ -n $reason ]] || reason="The $plugin plugin checks a dependency change: confirm only what Legolas approved."
  jq -n --arg decision "$decision" --arg reason "$reason" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: $decision,
      permissionDecisionReason: $reason
    }
  }'
  exit 0
}

case "$tool" in
  Bash|PowerShell|Monitor|bash|powershell) ;;
  Read|Grep|Glob|LS|read|view|grep|glob) exit 0 ;;
  apply_patch)
    patched < <(jq -r '.tool_input | if type == "string" then . else .patch // .input // "" end' <<<"$input")
    finish ;;
  *)
    { read -r action; read -r path; } < <(jq -r '.tool_input | if type == "object" then (.command // ""), (.file_path // .path // .notebook_path // "") else "", "" end' <<<"$input")
    [[ $action != view ]] && is_dependency_file "${path:-}" && addition "a change to ${path##*/}"
    finish ;;
esac

command=$(jq -r '.tool_input.command // ""' <<<"$input")
[[ $command != *$'\r'* ]] || command=$(tr -d '\r' <<<"$command")
# Most commands stop here. NPM can be npm: the file system may ignore letter case. The
# shell joins quoted parts of a word, as in n""pm, so they are read without quotes.
plain=$command
if [[ $command == *[\"\'\\]* ]]; then
  plain=$(tr -d "\\\\\"'" <<<"$command") || plain=$command
fi
shopt -s nocasematch
[[ $plain =~ (npm|pnpm|yarn|bun|npx|ng|pip|uv|poetry|pipenv|pdm|hatch|rye|conda|mamba|mvn|package|pom\.xml|gradle|requirements|constraints|pyproject|setup|Pipfile|npmrc|yarnrc|pip\.conf|\.toml|\.xml|lock|apply|patch| am |pnpmfile|wrapper) || $plain == *sh*'<'* || $plain == *'<'*sh* ]] || exit 0
shopt -u nocasematch

# Claude Code lets a call through when the hook is not over in its timeout (10 s in
# hooks.json): a command that cannot be checked well within it is denied.
too_long="The $plugin plugin cannot check a command this long for dependency changes. Split it into shorter commands, and write files with the file tools."
if (( ${#command} > 20000 )); then
  denied=$too_long
  finish
fi

# The repository that holds the folder $1: the nearest folder above it with ".git".
repository() {
  local folder
  folder=$(cd -- "$1" 2>/dev/null && pwd -P) || return 1
  while [[ -n $folder ]]; do
    [[ -e $folder/.git ]] && { printf '%s' "$folder"; return 0; }
    folder=${folder%/*}
  done
  return 1
}

# git runs programs named in the configuration of the repository it reads, so this hook
# reads only the one of the session's project, never one a command moves into.
project=''
session_dir=$dir
in_project() {
  [[ -n $project ]] || project=$(repository "$session_dir") || return 1
  [[ $(repository "$dir") == "$project" ]]
}
project_git() {
  git --no-optional-locks -c core.fsmonitor=false -c safe.bareRepository=explicit -c log.showSignature=false "$@" </dev/null
}

# Whether build or dependency files have changes that are not committed, or commits that
# are not on the remote. In another repository, or when git cannot tell, they are taken
# as changed.
changed_answer=''
changed() {
  in_project || return 0
  [[ -z $changed_answer ]] || return "$changed_answer"
  changed_answer=0
  local files line
  files=$(project_git -C "$project" status --porcelain --untracked-files=all --ignore-submodules=all 2>/dev/null) || return 0
  files=$(cut -c4- <<<"$files")
  if [[ -n $(project_git -C "$project" remote 2>/dev/null) ]]; then
    files+=$'\n'$(project_git -C "$project" log --format= --name-only HEAD --not --remotes 2>/dev/null) || return 0
  fi
  while IFS= read -r line; do
    line=${line%\"}
    [[ -n $line ]] && is_dependency_file "${line#\"}" && return 0
  done <<<"$files"
  changed_answer=1
  return 1
}

# Protections written in the command: before a program, or exported earlier in it.
x_js='' x_pip='' x_uv='' x_poetry='' x_ng=''
assignment() {
  case "$1" in
    [Nn][Pp][Mm]_[Cc][Oo][Nn][Ff][Ii][Gg]_[Ii][Gg][Nn][Oo][Rr][Ee]_[Ss][Cc][Rr][Ii][Pp][Tt][Ss]=true|[Nn][Pp][Mm]_[Cc][Oo][Nn][Ff][Ii][Gg]_[Ii][Gg][Nn][Oo][Rr][Ee]_[Ss][Cc][Rr][Ii][Pp][Tt][Ss]=1) js=1 ;;
    [Nn][Pp][Mm]_[Cc][Oo][Nn][Ff][Ii][Gg]_[Ii][Gg][Nn][Oo][Rr][Ee]_[Ss][Cc][Rr][Ii][Pp][Tt][Ss]=*) js='' ;;
    YARN_ENABLE_SCRIPTS=false|YARN_ENABLE_SCRIPTS=0) js=1 ;;
    YARN_ENABLE_SCRIPTS=*) js='' ;;
    PIP_ONLY_BINARY=:all:) pip=1 ;;
    PIP_ONLY_BINARY=*|PIP_NO_BINARY=?*) pip='' ;;
    UV_NO_BUILD=1|UV_NO_BUILD=true) uv=1 ;;
    UV_NO_BUILD=*) uv='' ;;
    POETRY_INSTALLER_ONLY_BINARY=:all:) poetry=1 ;;
    POETRY_INSTALLER_ONLY_BINARY=*) poetry='' ;;
    NG_DISABLE_VERSION_CHECK=1|NG_DISABLE_VERSION_CHECK=true) ng=1 ;;
    NG_DISABLE_VERSION_CHECK=*) ng='' ;;
  esac
}

# Whether $1 is one of the words of $2 ("a|b|c").
one_of() { [[ -n $1 && $1 != *'|'* && "|$2|" == *"|$1|"* ]]; }

has() {
  local wanted=$1 word
  shift
  for word in "$@"; do [[ $word == "$wanted" ]] && return 0; done
  return 1
}

# The words that are not options, nor the values of the options that take one. The value
# of an option that takes a secret counts as a word, hidden: found goes into messages.
positional() {
  found=()
  while (($#)); do
    case "$1" in
      --*=*) ;;
      --_auth|--_authToken|--_password|--otp|--token|--auth-token|--access-token|--password|--passwd|--secret|--client-secret|--api-key|--apikey|--key|--*:_*)
        [[ -z ${2:-} || $2 == -* ]] || { found+=('***'); shift; } ;;
      -r|-c|-e|-t|-i|-w|-C|--requirement|--constraint|--editable|--target|--prefix|--workspace|--registry|--index-url|--extra-index-url|--group|--directory|--project|--from|--to|--name|--filter|--cwd) shift ;;
      -*) ;;
      *) found+=("$1") ;;
    esac
    (($#)) && shift
  done
}

# Looks for the first word that is one of the list $1 ("a|b|c"), wherever the options
# before it put it: sets sub to it and after to the words that follow. $2 lists the
# options whose value is the next word, which is not looked at.
find_sub() {
  local list="|$1|" valued="|$2|"
  shift 2
  sub='' after=()
  while (($#)); do
    if [[ -n $1 && $1 != *'|'* ]]; then
      if [[ $valued == *"|$1|"* ]]; then
        shift
      elif [[ $list == *"|$1|"* ]]; then
        sub=$1
        shift
        after=("$@")
        return 0
      fi
    fi
    (($#)) && shift
  done
  return 1
}

# Runs a command that another one was given, such as "uv run": the first known program
# in it, with the protections written before.
inner() {
  local x_js=$js x_pip=$pip x_uv=$uv x_poetry=$poetry x_ng=$ng
  (($#)) && simple env "$@"
}

# Installs what "$1" describes: adding it, or what the project declares. $2 is 1 if the
# protection is there, $3 says which one is needed.
install() {
  if [[ $1 == add:* ]]; then
    addition "${1#add:}"
  else
    changed || return 0
  fi
  [[ $2 == 1 ]] || deny "Write $3 in the command: ${1#*:} may run code of a package that has not been reviewed. If the package cannot work without it, do not install it: report it."
}

# The last option about install scripts wins.
js_flags() {
  while (($#)); do
    case "$1" in
      --) return 0 ;;
      --ignore-scripts) if [[ ${2:-} == false ]]; then js=''; else js=1; fi ;;
      --ignore-scripts=true|--mode=skip-build) js=1 ;;
      --ignore-scripts=*|--no-ignore-scripts) js='' ;;
    esac
    shift
  done
}

js_install() {
  js_flags "$@"
  install "$kind:$what" "$js" '--ignore-scripts (or npm_config_ignore_scripts=true, or YARN_ENABLE_SCRIPTS=false for Yarn 2 and later)'
}

angular() {
  local sub=${1:-}
  (($#)) && shift
  case "$sub" in
    add) kind=add what="ng add $*"; js_install "$@" ;;
    update|u)
      positional "$@"
      ((${#found[@]})) || return 0
      [[ $ng == 1 ]] || deny 'Write NG_DISABLE_VERSION_CHECK=1 in the command: otherwise ng update can download and run another, unapproved, version of @angular/cli.'
      has --migrate-only "$@" && return 0
      kind=add what="ng update ${found[*]}"; js_install "$@" ;;
    new|n)
      has --skip-install "$@" && { has --skip-git "$@" || has -g "$@"; } ||
        deny 'Write "ng new ... --skip-install --skip-git": install after the dependencies are approved, and never let it create a commit.' ;;
  esac
}

# A package downloaded to be run: npx, dlx, uvx and the like.
remote_js() {
  local package='' word yes=''
  js_flags "$@"
  while (($#)); do
    case "$1" in
      -y|--yes) yes=1 ;;
      -p|--package) yes=1; package=${2:-}; shift ;;
      --package=*) yes=1; package=${1#*=} ;;
      -c|--call|--call=*) addition 'a command given to npx or npm exec' ;;
      -*) ;;
      *) break ;;
    esac
    (($#)) && shift
  done
  word=${1:-}
  (($#)) && shift
  [[ -n $package ]] || package=$word
  [[ -n $package ]] || return 0
  local folder=$dir local_bin=''
  while [[ $folder == /?* ]]; do
    [[ -e $folder/node_modules/.bin/$word ]] && { local_bin=1; break; }
    folder=${folder%/*}
  done
  if [[ -n $yes || ${package:1} == *@* || -z $local_bin ]]; then
    kind=add what="download of $package"
    js_install "$@"
  fi
  case "$word" in
    ng|@angular/cli|@angular/cli@*) angular "$@" ;;
    *) is_program "$word" && inner "$word" "$@" ;;
  esac
}

# npm, pnpm, yarn and bun. $1 is the program.
node_manager() {
  local program=$1 sub after=()
  shift
  local valued=''
  case "$program" in
    npm) valued='-C|--prefix|-w|--workspace|--userconfig|--globalconfig|--cache|--registry|--loglevel' ;;
    pnpm) valued='-C|--dir|-F|--filter|--filter-prod|--store-dir|--registry|--loglevel' ;;
    yarn) valued='--cwd|--modules-folder|--cache-folder|--registry|workspace' ;;
    bun) valued='--cwd|-F|--filter|--registry|--cache-dir' ;;
  esac
  js_flags "$@"
  if ! find_sub 'ci|clean-install|ic|install-clean|isntall-clean|cit|install-ci-test|sit|rebuild|rb|focus|dedupe|ddp|find-dupes|prune|import|pm|approve-builds|install|i|in|ins|inst|insta|instal|isnt|isnta|isntal|isntall|it|install-test|add|a|update|up|upgrade|udpate|upgrade-interactive|global|link|ln|exec|x|dlx|create|init|innit|audit|pkg|run|run-script|test|t|start|view|info|show|ls|list|ll|la|uninstall|remove|rm|r|un|unlink|why|explain|outdated|query|config|version|pack|publish|cache|set|get' "$valued" "$@"; then
    # Yarn alone installs, unless asked for its version or help; any other word is the
    # name of a script.
    positional "$@"
    [[ $program == yarn ]] && ((${#found[@]} == 0)) || return 0
    has --version "$@" || has -v "$@" || has --help "$@" || has -h "$@" && return 0
    kind=locked what=yarn
    js_install "$@"
    return 0
  fi
  set -- ${after[@]+"${after[@]}"}
  positional "$@"
  what="$program $sub ${found[*]-}"
  case "$sub" in
    ci|clean-install|ic|install-clean|isntall-clean|cit|install-ci-test|sit|rebuild|rb|focus|dedupe|ddp|prune|import) kind=locked; js_install "$@" ;;
    find-dupes) ;;
    approve-builds) deny "$program $sub turns install scripts on: do not enable them." ;;
    pm) has trust "$@" && deny 'bun pm trust runs install scripts: do not enable them.' ;;
    install|i|in|ins|inst|insta|instal|isnt|isnta|isntal|isntall|it|install-test)
      if ((${#found[@]})) || [[ -n $piped ]]; then kind=add; else kind=locked; fi
      js_install "$@" ;;
    add|a|update|up|upgrade|udpate|upgrade-interactive|global) kind=add; js_install "$@" ;;
    link|ln) ((${#found[@]})) && { kind=add; js_install "$@"; } ;;
    exec|x|dlx) remote_js --yes "$@" ;;
    create|init|innit) ((${#found[@]})) && { kind=add; js_install "$@"; } ;;
    audit) has fix "$@" && { kind=add; js_install "$@"; } ;;
    pkg) one_of "${1:-}" 'set|delete|fix' && addition 'npm pkg' ;;
  esac
}

# A requirements file of the project: inside it and tracked by git.
declared_file() {
  [[ $1 != /* && $1 != '~'* && $1 != *..* ]] && in_project &&
    project_git -C "$dir" ls-files --error-unmatch -- "$1" >/dev/null 2>&1
}

# What follows "pip install", "pip download" or "pip wheel". Only the project itself and
# its requirements files are what it declares: any other name or path is an addition.
pip_install() {
  local names='' no_binary='' value
  while (($#)); do
    case "$1" in
      -h|--help) return 0 ;;
      --) shift; names+="${*:+ $*}"; break ;;
      --only-binary=:all:) pip=1 ;;
      --only-binary=*) pip='' ;;
      --only-binary) if [[ ${2:-} == :all: ]]; then pip=1; else pip=''; fi; shift ;;
      --no-binary=*) no_binary=1 ;;
      --no-binary) no_binary=1; shift ;;
      -r|--requirement|--requirement=*|-r?*)
        case "$1" in -r|--requirement) value=${2:-}; shift ;; --*) value=${1#*=} ;; *) value=${1#-r} ;; esac
        declared_file "$value" || names+=" -r $value" ;;
      -e|--editable|--editable=*)
        case "$1" in -e|--editable) value=${2:-}; shift ;; *) value=${1#*=} ;; esac
        [[ $value == . || $value == .\[* ]] || names+=" -e $value" ;;
      -c|-i|-t|-d|-w|-f|-C|--constraint|--index-url|--extra-index-url|--target|--prefix|--root|--src|--dest|--wheel-dir|--python-version|--platform|--abi|--implementation|--timeout|--retries|--proxy|--trusted-host|--find-links|--upgrade-strategy|--progress-bar|--report|--config-settings|--global-option|--log|--cache-dir|--cert|--client-cert|--python) shift ;;
      -*) ;;
      .|.\[*) ;;
      *) names+=" $1" ;;
    esac
    (($#)) && shift
  done
  [[ -z $no_binary ]] || pip=''
  [[ -z $piped ]] || names+=' (names from a pipe)'
  if [[ -n $names ]]; then kind=add what="pip install$names"; else kind=locked what='pip install'; fi
  install "$kind:$what" "$pip" '--only-binary :all: (or PIP_ONLY_BINARY=:all:), without --no-binary,'
}

pip_run() {
  local sub after=()
  find_sub 'install|download|wheel|uninstall|list|freeze|show|config|cache|check|index|inspect|hash|help|debug' \
    '--log|--python|--cache-dir|--proxy|--timeout|--retries|--cert|--client-cert|--trusted-host|--index-url|-i' "$@" || return 0
  one_of "$sub" 'install|download|wheel' || return 0
  pip_install ${after[@]+"${after[@]}"}
}

# A file that "$2" writes.
writes() { is_dependency_file "$1" && addition "$2 on ${1##*/}"; }

# A patch file that "git apply" or "patch" reads: what it changes, if it can be read.
patch_file() {
  local file=$1
  [[ $file == /* ]] || file=$dir/$file
  if [[ -f $file && -r $file ]]; then
    patched < <(LC_ALL=C head -c 1000000 "$file" | grep -E '^(\+\+\+ |--- |rename to |\*\*\* )')
  else
    addition 'a patch that this hook cannot read'
  fi
}

# Programs, other than the package managers, that write files.
writer() {
  local program=$1 word value='' remote='' sub after=()
  shift
  case "$program" in
    sed|perl)
      for word in "$@"; do case "$word" in -i*|-pi*|-ni*|--in-place*) remote=1 ;; esac; done
      [[ -n $remote ]] || return 0
      for word in "$@"; do writes "$word" "$program"; done ;;
    yq)
      has -i "$@" || has --inplace "$@" || return 0
      for word in "$@"; do writes "$word" yq; done ;;
    tee|truncate|dd) for word in "$@"; do writes "${word#of=}" "$program"; done ;;
    cp|mv|ln|rsync|install)
      (($#)) || return 0
      local last=${@: -1} folder
      folder=$last
      [[ $folder == /* ]] || folder=$dir/$folder
      if [[ $last == */ || -d $folder ]]; then
        for word in "$@"; do [[ $word == "$last" ]] || writes "$word" "$program"; done
      else
        writes "$last" "$program"
      fi ;;
    curl|wget)
      while (($#)); do
        case "$1" in
          -o|--output|--output-document) [[ $program == curl || $1 != -o ]] && { writes "${2:-}" "$program"; value=1; shift; } ;;
          -O) if [[ $program == wget ]]; then writes "${2:-}" wget; value=1; shift; else remote=1; fi ;;
          --remote-name) remote=1 ;;
          --output=*|--output-document=*) writes "${1#*=}" "$program"; value=1 ;;
          -o?*) [[ $program == curl ]] && writes "${1#-o}" curl ;;
          http://*|https://*) [[ $program == wget && -z $value || -n $remote ]] && writes "${1%%\?*}" "$program" ;;
        esac
        (($#)) && shift
      done ;;
    git)
      find_sub 'apply|am|checkout|restore|add|commit|diff|log|show|status|switch|stash|fetch|pull|merge|rebase|reset|config|grep|ls-files|clone|init|push|branch|tag|rev-parse|blame' '-C|-c|--git-dir|--work-tree|--namespace' "$@" || return 0
      set -- ${after[@]+"${after[@]}"}
      case "$sub" in
        apply|am)
          has --check "$@" || has --stat "$@" && return 0
          positional "$@"
          ((${#found[@]})) || { addition 'a patch that this hook cannot read'; return 0; }
          for word in "${found[@]}"; do patch_file "$word"; done ;;
        checkout)
          # From a commit or branch, not from the index.
          positional "$@"
          ((${#found[@]} > 1)) && ! is_dependency_file "${found[0]}" || return 0
          for word in "${found[@]}"; do writes "$word" 'git checkout'; done ;;
        restore)
          for word in "$@"; do case "$word" in -s|--source|--source=*) remote=1 ;; esac; done
          [[ -n $remote ]] || return 0
          for word in "$@"; do writes "$word" 'git restore'; done ;;
      esac ;;
    patch)
      has --dry-run "$@" && return 0
      while (($#)); do
        case "$1" in
          -i|--input) value=1; patch_file "${2:-}"; shift ;;
          --input=*) value=1; patch_file "${1#*=}" ;;
          -*) ;;
          *) writes "$1" patch ;;
        esac
        (($#)) && shift
      done
      [[ -n $value ]] || addition 'a patch that this hook cannot read' ;;
  esac
}

is_program() {
  local name=$1
  [[ $name != *[[:upper:]]* ]] || name=$(tr '[:upper:]' '[:lower:]' <<<"$name")
  case "$name" in
    npm|pnpm|yarn|bun|npx|bunx|ng|pip|pip[0-9]*|python|python[0-9]*|py|uv|uvx|poetry|pipx|pipenv) return 0 ;;
    mvn|mvnw|mvnd|git|sed|perl|tee|cp|mv|ln|rsync|curl|wget|yq|patch|pdm|hatch|rye|conda|mamba|sh|bash|zsh|dash|ksh) return 0 ;;
  esac
  return 1
}

# One simple command, as words.
simple() {
  local js=$x_js pip=$x_pip uv=$x_uv poetry=$x_poetry ng=$x_ng kind='' what=''
  local found=() after=() program sub wrapped='' piped=''
  while (($#)); do
    case "$1" in
      [A-Za-z_]*=*) assignment "$1" ;;
      then|do|else|elif|if|while|until|'!'|'{'|time|command|exec|builtin|eval|noglob|nocorrect) ;;
      env|sudo|doas|nice|nohup|timeout|gtimeout|stdbuf|setsid|ionice|caffeinate|corepack|xargs|watch)
        wrapped=1
        [[ $1 == xargs ]] && piped=1 ;;
      -*) ;;
      # Behind a wrapper, its options may take values: the program is the first word
      # that is one this hook knows.
      # A whole command in one word, as given to watch.
      *[[:space:]]*)
         [[ -n $wrapped ]] || break
         local words
         set -f; words=($1); set +f
         inner "${words[@]}"
         return 0 ;;
      *) [[ -z $wrapped ]] && break
         is_program "${1##*/}" && break ;;
    esac
    (($#)) && shift
  done
  (($#)) || return 0
  program=${1##*/}
  [[ $program != *[[:upper:]]* ]] || program=$(tr '[:upper:]' '[:lower:]' <<<"$program")
  shift
  case "$program" in
    export) while (($#)); do assignment "$1"; shift; done; x_js=$js x_pip=$pip x_uv=$uv x_poetry=$poetry x_ng=$ng ;;
    sh|bash|zsh|dash|ksh)
      # A shell without a script reads its commands from a pipe or a redirection.
      local stdin=''
      while (($#)); do
        case "$1" in
          --norc|--noprofile) ;;
          # What follows is a script and its arguments, unless -s came before.
          -|--) shift; (($#)) && [[ -z $stdin ]] && return 0; break ;;
          --*) return 0 ;;
          -*c*) return 0 ;;
          [-+]*)
            [[ $1 != -*s* ]] || stdin=1
            [[ $1 != *[oO] ]] || shift ;;
          *) [[ -n $stdin ]] || return 0
             break ;;
        esac
        (($#)) && shift
      done
      if [[ -n $fromfile ]]; then
        addition 'commands a shell reads from a file, which this hook cannot read'
        return 0
      fi
      # Any subcommand of a package manager, as it has many aliases. "\n" ends a word.
      local text
      text=$(tr -d "\"'" <<<"${command//\\[ntr]/ }")
      [[ $text =~ (^|[^[:alnum:]_-])(npm|pnpm|yarn|bun|npx|bunx|pip|pip3|uv|uvx|poetry|pipx|ng)([^[:alnum:]_-]|$) ]] &&
        addition 'commands piped into a shell, which this hook cannot read' ;;
    cd|pushd)
      # A folder known only at run time leaves the one before it.
      local to=${1:-}
      [[ $to == /* ]] || to=$dir/$to
      [[ -n ${1:-} && -d $to ]] && dir=$to ;;
    find)
      while (($#)); do
        one_of "$1" '-exec|-execdir|-ok|-okdir' && { shift; (($#)) && simple "$@"; return 0; }
        shift
      done ;;
    python|python[0-9]*|py)
      while (($#)); do
        case "$1" in
          -m) sub=${2:-}; shift; (($#)) && shift; break ;;
          -m?*) sub=${1#-m}; shift; break ;;
          -*) shift ;;
          *) return 0 ;;
        esac
      done
      case "${sub:-}" in
        pip) pip_run "$@" ;;
        uv|poetry|pipx) simple "$sub" "$@" ;;
      esac ;;
    pip|pip[0-9]*) pip_run "$@" ;;
    npm|pnpm|yarn|bun) node_manager "$program" "$@" ;;
    npx|bunx) remote_js "$@" ;;
    ng) angular "$@" ;;
    uvx|pipx)
      [[ $program == pipx ]] && ! has run "$@" && ! has install "$@" && ! has upgrade "$@" && ! has inject "$@" && return 0
      addition "$program $*"
      [[ $uv == 1 || $pip == 1 ]] || deny 'Write UV_NO_BUILD=1 (uv) or PIP_ONLY_BINARY=:all: (pipx) in the command: building from source runs code that has not been reviewed.' ;;
    uv)
      find_sub 'add|remove|lock|sync|run|tool|pip|venv|init|export|tree|python|self|build|publish|cache|version|format|auth' \
        '--directory|--project|--cache-dir|--config-file|--color|--python|-p' "$@" || return 0
      local before=("${@:1:$(($# - ${#after[@]}))}")
      set -- ${after[@]+"${after[@]}"}
      local flag='UV_NO_BUILD=1' word with='' tool_command=''
      # Options of uv: before "--", and for "run" before the command it runs.
      local options=(${before[@]+"${before[@]}"})
      if [[ $sub == tool ]]; then
        # "uv tool run", "install" and "upgrade": their options end at the package.
        for word in "$@"; do
          if [[ -n $with ]]; then with=''; continue; fi
          case "$word" in
            --from|--with|-w|--with-requirements|--with-editable|--python|-p|--index|--default-index|--index-url|--extra-index-url|--directory|--project|--cache-dir|--config-file|--color|--env-file) with=1 ;;
            --) break ;;
            -*) options+=("$word") ;;
            # An option may come before the subcommand, with a value this does not know.
            *) [[ -z $tool_command ]] || break
               one_of "$word" 'run|install|upgrade|list|uninstall|update-shell|dir' && tool_command=$word ;;
          esac
        done
        with=''
      elif [[ $sub != run ]]; then
        for word in "$@"; do [[ $word == -- ]] && break; options+=("$word"); done
      fi
      for word in ${options[@]+"${options[@]}"}; do
        case "$word" in
          -h|--help) return 0 ;;
          --no-build) uv=1 ;;
          --no-binary) uv='' ;;
        esac
      done
      case "$sub" in
        add) install "add:uv add $*" "$uv" "$flag" ;;
        lock) if has --upgrade "$@" || has -U "$@" || has --upgrade-package "$@" || has -P "$@"; then install "add:uv lock $*" "$uv" "$flag"; fi ;;
        sync) if has --upgrade "$@" || has -U "$@"; then install "add:uv sync $*" "$uv" "$flag"; else install 'locked:uv sync' "$uv" "$flag"; fi ;;
        run)
          # The options of "uv run" end at the command it runs.
          local module=''
          while (($#)); do
            case "$1" in
              -h|--help) return 0 ;;
              --no-build) uv=1 ;;
              --no-binary) uv='' ;;
              -w|--with|--with-requirements|--with-editable) with=1; shift ;;
              -w?*|--with=*|--with-requirements=*|--with-editable=*) with=1 ;;
              -m|--module) module=1; shift; break ;;
              -p|--python|--project|--directory|--extra|--group|--env-file|--package|--index-url|--cache-dir|--config-file|--color) shift ;;
              --) shift; break ;;
              -*) ;;
              *) break ;;
            esac
            (($#)) && shift
          done
          if [[ -n $with ]]; then install 'add:uv run --with' "$uv" "$flag"; else install 'locked:uv run' "$uv" "$flag"; fi
          if [[ -n $module ]]; then inner python -m "$@"; else inner "$@"; fi ;;
        tool) one_of "$tool_command" 'run|install|upgrade' && install "add:uv tool $*" "$uv" "$flag" ;;
        pip)
          find_sub 'install|sync' '--directory|--project|--cache-dir|--python|-p' "$@" || return 0
          pip=$uv
          pip_install ${after[@]+"${after[@]}"} ;;
      esac ;;
    poetry)
      find_sub 'add|update|install|sync|run|self|remove|show|lock|build|check|env|config|init|new|publish|version|search|export|source|shell|about|cache' \
        '-C|--directory|-P|--project' "$@" || return 0
      set -- ${after[@]+"${after[@]}"}
      [[ $sub != run && ( ${1:-} == -h || ${1:-} == --help ) ]] && return 0
      case "$sub" in
        add|update) install "add:poetry $sub $*" "$poetry" 'POETRY_INSTALLER_ONLY_BINARY=:all:' ;;
        self) one_of "${1:-}" 'add|update' && install "add:poetry self $*" "$poetry" 'POETRY_INSTALLER_ONLY_BINARY=:all:' ;;
        install|sync) install "locked:poetry $sub" "$poetry" 'POETRY_INSTALLER_ONLY_BINARY=:all:' ;;
        run) inner "$@" ;;
      esac ;;
    pdm|hatch|rye|conda|mamba) [[ ${1:-} == run ]] && { shift; inner "$@"; } ;;
    pipenv)
      [[ ${1:-} == run ]] && { shift; inner "$@"; return 0; }
      positional "$@"
      one_of "${found[0]-}" 'install|update|upgrade' && [[ ( ${#found[@]} -gt 1 || ${found[0]} != install ) ]] && addition "pipenv ${found[*]}" ;;
    mvn|mvnw|mvnd)
      local word
      for word in "$@"; do
        case "$word" in *versions*:use*|*versions*:update*|*dependency*:get) addition "mvn $word" ;; esac
      done ;;
    git|sed|perl|tee|cp|mv|ln|rsync|install|truncate|dd|patch|curl|wget|yq) writer "$program" "$@" ;;
  esac
  return 0
}

# The check of the whole command. Prints the two reasons, then "checked".
analyse() {
  local split line file words=() complete=false count=0 fromfile=''
  split=$(LC_ALL=C awk -v commands_only=1 -v marks_input=1 -f "${BASH_SOURCE[0]%/*}/shell-words.awk" <<<"$command")
  while IFS= read -r line; do
    case "$line" in
      C*) words+=("${line#C}") ;;
      I*) [[ ${line#I} == /dev/null ]] || fromfile=1 ;;
      R*) file=${line#R}
        is_dependency_file "$file" && addition "writing ${file##*/}" ;;
      E|'('|')')
        ((${#words[@]})) && simple "${words[@]}"
        words=() fromfile=''
        ((++count > 400)) && break ;;
      Z) complete=true ;;
    esac
  done <<<"$split"
  ((${#words[@]})) && simple "${words[@]}"
  [[ $complete == true ]] || deny "$too_long"
  printf '%s\x1f%s\x1fchecked' "$denied" "$added"
}

# The check runs in a second process with a limit in real time.
result=''
left=$(( SECONDS < 6 ? 7 - SECONDS : 1 ))
IFS= read -r -d '' -t "$left" result < <(
  exec 2>/dev/null
  ulimit -t 7
  analyse
  printf '\0'
)
if [[ $result == *$'\x1f'checked ]]; then
  IFS=$'\x1f' read -r -d '' denied added _ <<<"$result"
else
  denied=$too_long added=''
fi
finish
