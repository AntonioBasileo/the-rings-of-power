#!/usr/bin/env bash
# PreToolUse hook, for every tool and every agent: GitHub Copilot CLI runs a project or
# personal agent in place of a plugin's agent when its ID or its name is the same, and the
# hooks then take it for the plugin's agent. A file in .github/agents with
# `name: the-fellowship-of-the-ring:gimli` would get gimli's commit and push permission,
# one named like gandalf would escape guard-agents.sh. The hook payload does not say where
# an agent comes from, so this hook looks at the folders Copilot reads agents from and,
# if a file there may take the ID or name of an agent of this plugin, denies every tool
# call of the session, for the rest of the session. When it cannot finish the check, for
# any reason, it denies the call.
# Claude Code refuses agent names with ":", so there such a file has no effect: the hook
# runs there too, because it cannot tell the two apart from what it receives.
# Not covered: folders added with --add-dir, agents of other plugins, remote agents.
set -uo pipefail

# hooks.json starts bash with -p, which ignores BASH_ENV and the functions and shell
# options of the environment: the programs started here must not read it either.
unset BASH_ENV ENV PERL5LIB PERLLIB PERL5OPT PERL5DB PERL_UNICODE

plugin='the-fellowship-of-the-ring'

# The check of the agent folders, in one perl process: perl reads NUL bytes and long
# files as they are, and is quick on thousands of files. It prints "ok", or "found" or
# "fail" with a reason, followed by a NUL; anything else means it did not finish.
# A file counts as a look-alike when its path, or a "name" in its frontmatter, contains
# the plugin's name, or when its frontmatter has a form this check cannot read for sure:
# YAML escapes, aliases, anchors, tags, merge or complex keys, values on more than one
# line, quotes left open, and line breaks other than LF and CRLF. The frontmatter is
# taken to end at the second line that is exactly ---, wherever the first one is: a
# file that does not start the way Copilot expects is read further, not less.
read -r -d '' perl_check <<'PERL'
use strict;
my $deadline = time + 6;
my $plugin_re = qr/fellowship-of-the-ring/i;
sub done { print $_[0], "\0"; exit 0 }
sub shown { my $s = shift; $s =~ s{[^A-Za-z0-9._/:@+= -]}{?}g; return substr($s, 0, 300) }
sub uncertain { return 'a form of YAML this check cannot read for sure' }

sub check_file {
  my ($file) = @_;
  open(my $fh, '<:raw', $file) or return 'it cannot be read';
  my $buf = '';
  my $n = read($fh, $buf, 1048576);
  return 'it cannot be read' unless defined $n;
  my $truncated = !eof($fh);
  close($fh);
  return 'it is not UTF-8 text' if $buf =~ /\A(?:\xFF\xFE|\xFE\xFF)/;
  my ($count, $end) = (0, undef);
  while ($buf =~ /^---\r?$/mg) {
    if (++$count == 2) { $end = pos($buf); last }
  }
  if (!defined $end) {
    return 'it is too long to check' if $truncated;
    $end = length($buf);
  }
  my $front = substr($buf, 0, $end);
  return uncertain() if $front =~ /\x00|\r(?!\n)|\xC2\x85|\xE2\x80[\xA8\xA9]/;
  my @lines = split /\n/, $front, -1;
  for my $i (0 .. $#lines) {
    my $line = $lines[$i];
    $line =~ s/\r\z//;
    return uncertain() if $line =~ /^[\s-]*\?(?:\s|\z)/ || $line =~ /<<\s*:/;
    if ($line =~ /^([^:]*):/) { return uncertain() if index($1, '\\') >= 0 }
    my $quotes = () = $line =~ /"/g;
    return uncertain() if $quotes % 2;
    my ($indent) = $line =~ /^([\s-]*)/;
    while ($line =~ /(?:^|[\s{,"'])name["']?\s*[:=]/gi) {
      my $value = substr($line, pos($line));
      $value =~ s/^\s+//; $value =~ s/\s+\z//;
      return 'its name' if $value =~ $plugin_re;
      return uncertain() if $value eq '' || $value =~ /^[|>*&!%@`]/ || index($value, '\\') >= 0;
      return uncertain() if $value =~ /^'/ && $value !~ /^'.*'/;
      my $next = $i < $#lines ? $lines[$i + 1] : '';
      $next =~ s/\r\z//;
      if ($next =~ /\S/) {
        my ($next_indent) = $next =~ /^(\s*)/;
        return uncertain() if length($next_indent) > length($indent);
      }
    }
  }
  return '';
}

my $find = shift @ARGV;
for my $dir (@ARGV) {
  next unless -e $dir || -l $dir;
  done("fail\tThe agent folder " . shown($dir) . " cannot be read.") unless -d $dir && -r _ && -x _;
  open(my $list, '-|', $find, '-L', $dir, '-print0')
    or done("fail\tThe agent folder " . shown($dir) . " cannot be read.");
  local $/ = "\0";
  while (my $path = <$list>) {
    chomp $path;
    done("fail\tThe agent folders are too large to check in time.") if time > $deadline;
    next if $path eq $dir;
    my $relative = substr($path, length($dir) + 1);
    done("found\tThe agent file " . shown($path) . " may take the name of one of the plugin's agents (its file name).")
      if $relative =~ $plugin_re;
    next unless $relative =~ /\.md\z/i && -e $path && !-d _;
    done("found\tThe agent file " . shown($path) . " may take the name of one of the plugin's agents (it is not a regular file).") unless -f _;
    my $why = check_file($path);
    done("found\tThe agent file " . shown($path) . " may take the name of one of the plugin's agents ($why).") if $why;
  }
  close($list) or done("fail\tThe agent folder " . shown($dir) . " cannot be read completely.");
}
done('ok');
PERL

if [[ ${1:-} == --check ]]; then
  shift
  existing=()
  for dir in "$@"; do
    [[ -e $dir || -L $dir ]] && existing+=("$dir")
  done
  if [[ ${#existing[@]} -eq 0 ]]; then
    printf 'ok\0'
    exit 0
  fi
  if ! command -v perl >/dev/null 2>&1; then
    printf 'fail\t%s\0' "Checking the agent folders needs perl, which was not found."
    exit 0
  fi
  find=$(command -v find) || { printf 'fail\t%s\0' "Checking the agent folders needs find, which was not found."; exit 0; }
  exec perl -e "$perl_check" -- "$find" "${existing[@]}"
fi

# From here on any way out other than the ones below denies the call: Claude Code lets a
# call through when a hook fails with a code other than 2.
finished=false
trap 'if [[ $finished != true ]]; then echo "The $plugin plugin could not check the agent folders, so it denies this tool call." >&2; exit 2; fi' EXIT

input=$(cat) || input=''
have_jq=false
command -v jq >/dev/null 2>&1 && have_jq=true

case "${OSTYPE:-}" in
  msys*|cygwin*) jq() { MSYS_NO_PATHCONV=1 command jq "$@" | tr -d '\r'; } ;;
esac

data_dir="${CLAUDE_PLUGIN_DATA:-${HOME:+$HOME/.cache/$plugin}}"
session=''
if $have_jq; then
  session=$(jq -r '.session_id // .sessionId // "" | tostring' <<<"$input" 2>/dev/null) || session=''
  session=$(LC_ALL=C tr -cd 'A-Za-z0-9_-' <<<"$session")
fi
marker=''
[[ -n $data_dir && -n $session ]] && marker="$data_dir/blocked-sessions/$session"

respond() {
  finished=true
  if $have_jq && jq -n --arg reason "$1" '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: $reason
      }
    }'; then
    exit 0
  fi
  echo "$1" >&2
  exit 2
}

# A look-alike was found: the session keeps it loaded even if the file goes away.
found() {
  local reason="The $plugin plugin denies every tool call of this session. $1 Copilot would run that agent in place of the plugin's agent of the same name. Remove or rename it, or disable the plugin for this project, then start a new session."
  if [[ -n $marker ]]; then
    mkdir -p "${marker%/*}" 2>/dev/null && printf '%s\n' "$reason" > "$marker" 2>/dev/null
  fi
  respond "$reason"
}

# The check could not be done.
fail() {
  respond "The $plugin plugin denies this tool call: $1 It checks that no agent file of the project or of the user takes the name of one of its agents."
}

if [[ -n $marker && -f $marker ]]; then
  found "It loaded an agent file that may take the name of one of the plugin's agents."
fi

starts=()
[[ -n ${PWD:-} ]] && starts+=("$PWD")
if $have_jq; then
  cwd=$(jq -r '.cwd // "" | tostring' <<<"$input" 2>/dev/null) || fail "Its input cannot be read."
  if [[ -n $cwd && ! -d $cwd ]] && command -v cygpath >/dev/null 2>&1; then
    cwd=$(cygpath -u "$cwd" 2>/dev/null) || cwd=''
  fi
  [[ -z $cwd || -d $cwd ]] || fail "Its working folder cannot be found."
  [[ -n $cwd ]] && starts+=("$cwd")
fi
[[ ${#starts[@]} -gt 0 ]] || fail "Its working folder is unknown."

# Copilot reads .github/agents and .claude/agents in the project and in every folder above
# it, and the personal agents in ~/.copilot/agents (or $COPILOT_HOME/agents).
dirs=()
for start in "${starts[@]}"; do
  d=$start
  while :; do
    dirs+=("$d/.github/agents" "$d/.claude/agents")
    parent=$(dirname -- "$d") || fail "Its working folder cannot be read."
    [[ $parent == "$d" ]] && break
    d=$parent
  done
done
[[ -n ${COPILOT_HOME:-}${HOME:-} ]] || fail "Neither HOME nor COPILOT_HOME is set."
[[ -n ${COPILOT_HOME:-} ]] && dirs+=("$COPILOT_HOME/agents")
[[ -n ${HOME:-} ]] && dirs+=("$HOME/.copilot/agents" "$HOME/.claude/agents")
[[ -n ${XDG_CONFIG_HOME:-} ]] && dirs+=("$XDG_CONFIG_HOME/.copilot/agents" "$XDG_CONFIG_HOME/copilot/agents")
[[ -n ${CLAUDE_CONFIG_DIR:-} ]] && dirs+=("$CLAUDE_CONFIG_DIR/agents")

# The check runs in a second process: if it fails or is not over in 7 seconds, the call
# is denied, well before the 10 s timeout of hooks.json, past which the call would go
# through. The CPU limit ends it, so that it does not go on in the background.
result=''
IFS= read -r -d '' -t 7 result < <(
  exec 2>/dev/null
  ulimit -t 7
  "$BASH" -p "${BASH_SOURCE[0]}" --check "${dirs[@]}"
) || fail "Its check of the agent folders did not finish within 7 seconds, or failed."

case "$result" in
  ok) finished=true; exit 0 ;;
  found$'\t'*) found "${result#found$'\t'}" ;;
  fail$'\t'*) fail "${result#fail$'\t'}" ;;
  *) fail "It could not check the agent folders." ;;
esac
