# Splits a shell command into words for guard-vault.sh and guard-git.sh, without running anything.
# Quotes, backslashes, comments and heredocs are honoured. Each output line is a
# type letter followed by a word:
#   C  word of a command, without its quotes
#   X  word of a command over 4096 characters or on several lines, left out
#   R  target of a redirection
#   I  file read by a redirection, instead of R, only with -v marks_input=1, which also
#      leaves out the number of a redirected descriptor (2>&1)
#   E  end of a simple command (no word)
#   L  word found in text the shell does not run: quoted text, comments, heredocs
#   (  start of a subshell, a command substitution or a script given to a shell
#   )  its end: the folder is again the one before it
#   Z  end of the output: without it, the command was not split completely
# With -v commands_only=1 (guard-git.sh) there are no L words, and one more type:
#   G  after ")": the next word is the rest of the word that holds the substitution
# Quoted text and heredocs given to a shell (bash -c "...") are split as commands.

function emit(type, word) {
  if (word ~ /\n/ || length(word) > 4096) {
    if (type == "C") print "X"
    return
  }
  if (type == "L") {
    if (word in seen) return
    seen[word] = 1
  }
  # After a change of folder the same text can lead elsewhere.
  if (type == "C" && (word == "cd" || word == "pushd" || word == "popd")) split("", seen)
  print type word
}

function loose(text,    lines, words, n, m, i, j, rest, part) {
  if (commands_only) return
  n = split(text, lines, "\n")
  for (i = 1; i <= n; i++) {
    m = split(lines[i], words, /[ \t\r"'`;|&()<>=]+/)
    for (j = 1; j <= m; j++) if (words[j] != "") emit("L", words[j])
    # Quoted paths with spaces, such as open("../My Notes/a.md").
    rest = lines[i]
    while (match(rest, /"[^"]*"|'[^']*'/)) {
      part = substr(rest, RSTART + 1, RLENGTH - 2)
      if (part ~ / / && part ~ /\//) emit("L", part)
      rest = substr(rest, RSTART + RLENGTH)
    }
  }
}

function scope(mark) {
  split("", seen)
  print mark
}

# A script that runs in its own shell.
function subshell(script) {
  scope("("); tokenize(script); print "E"; scope(")")
}

# Position of the ")" that closes a "$(" whose content starts at i, or 0.
function closing(chars, n, i,    depth, quote, c) {
  depth = 1
  for (; i <= n; i++) {
    c = chars[i]
    if (c == "\\" && quote != "'") { i++; continue }
    if (quote != "") { if (c == quote) quote = ""; continue }
    if (c == "'" || c == "\"") { quote = c; continue }
    if (c == "(") depth++
    if (c == ")" && --depth == 0) return i
  }
  return 0
}

# End of the command substitution that starts at i, or 0 if there is none.
function substitution_end(chars, n, i) {
  if (chars[i] == "$" && chars[i + 1] == "(") return closing(chars, n, i + 2)
  if (chars[i] != "`") return 0
  for (i++; i <= n; i++) {
    if (chars[i] == "\\") i++
    else if (chars[i] == "`") return i
  }
  return 0
}

# The characters from start to the one before end. Long texts are built in pieces, here
# and for quoted words: adding each character to a long string takes a time that grows
# with the square of its length.
function join(chars, start, end,    result, piece) {
  for (; start < end; start++) {
    piece = piece chars[start]
    if (start % 256 == 0) { result = result piece; piece = "" }
  }
  return result piece
}

# Text that the shell only expands: its command substitutions do run.
function expanded(text,    chars, n, i, last, start) {
  loose(text)
  if (text !~ /\$\(|`/) return
  n = split(text, chars, "")
  for (i = 1; i <= n; i++) {
    if (chars[i] == "\\") { i++; continue }
    last = substitution_end(chars, n, i)
    if (!last) continue
    start = i + ((chars[i] == "$") ? 2 : 1)
    i = last
    subshell(join(chars, start, last))
  }
}

function is_shell(word) {
  if (length(word) > 4096) return 0  # sub would look for a slash from each character
  sub(/.*\//, "", word)
  return word ~ /^(bash|sh|zsh|dash|ksh|eval)$/
}

# Length of the heredoc body that starts at position i, or -1 if it never ends.
# Sets body.
function heredoc(chars, n, i, delimiter, dashed,    start, line, test) {
  start = i; body = ""; line = ""
  for (; i <= n + 1; i++) {
    if (i <= n && chars[i] != "\n") { line = line chars[i]; continue }
    test = line
    if (dashed) sub(/^\t+/, "", test)
    if (test == delimiter) return i - start
    body = body line "\n"; line = ""
  }
  return -1
}

function tokenize(text,    chars, n, i, j, c, word, have, quoted, redirect, shell, line_shell, nested, kind, pending, documents, delimiters, dashed, literal, size, want, dash, start, ansi, single, last, tick, opens, piece) {
  n = split(text, chars, "")
  i = 1
  while (i <= n + 1) {
    c = (i <= n) ? chars[i] : "\n"

    if (c == "\\" && i < n) {
      if (chars[i + 1] != "\n") { word = word chars[i + 1]; have = 1 }
      i += 2; continue
    }
    ansi = 0
    if (c == "$" && chars[i + 1] == "'") { ansi = 1; c = "'"; i++ }
    if (c == "'" || c == "\"") {
      have = 1; quoted = 1
      if (c == "'") single = 1
      piece = ""
      for (i++; i <= n && chars[i] != c; i++) {
        if (chars[i] == "\\" && (ansi || (c == "\"" && chars[i + 1] ~ /["\\$`]/))) i++
        else if (c == "\"" && (last = substitution_end(chars, n, i))) {
          # Quotes inside "$(...)" do not close the outer ones.
          piece = piece join(chars, i, last); i = last
        }
        piece = piece chars[i]
        if (length(piece) > 256) { word = word piece; piece = "" }
      }
      word = word piece
      if (i <= n) i++
      continue
    }
    if (c == "#" && !have) {
      start = ""
      for (; i <= n && chars[i] != "\n"; i++) start = start chars[i]
      loose(start)
      continue
    }
    if (c !~ /[ \t\r\n;|&()`<>]/) { word = word c; have = 1; i++; continue }

    # The character ends the current word.
    if (have) {
      if (want) {
        delimiters[++documents] = word; dashed[documents] = dash
        literal[documents] = quoted; want = 0
      } else if (!(marks_input && !quoted && (c == "<" || c == ">") && word ~ /^[0-9]+$/)) {
        # With marks_input, the descriptor of a redirection is not a word.
        if (is_shell(word)) { shell = (word == "eval") ? "eval" : "shell"; line_shell = 1 }
        emit(redirect ? (redirect == 2 && marks_input ? "I" : "R") : "C", word)
        if (quoted && word ~ /[ \t\n;|&()<>="'`]/) {
          nested[++pending] = word
          kind[pending] = shell ? shell : (single ? "text" : "expanded")
        }
        redirect = 0
      }
      word = ""; have = 0; quoted = 0; single = 0
    }

    if (c == "<" || c == ">") {
      if (c == "<" && chars[i + 1] == "<" && chars[i + 2] == "<") { i += 3; continue }
      if (c == "<" && chars[i + 1] == "<") {
        want = 1; i += 2
        dash = (chars[i] == "-")
        if (dash) i++
        continue
      }
      redirect = (c == "<" && chars[i + 1] != ">") ? 2 : 1; i++
      if (chars[i] == "&" || chars[i] == ">" || chars[i] == "|") i++
      continue
    }
    if (c ~ /[;|&()`\n]/) {
      # What follows "$(...)" or "`...`" directly belongs to a word whose start is
      # only known at run time: it keeps a "$" in front.
      if (c == "`") tick = !tick
      opens = (c == "(" || (c == "`" && tick))
      if (c == "`" && tick) emit("C", "$")
      if (!opens) print "E"
      for (j = 1; j <= pending; j++) {
        if (kind[j] == "shell") subshell(nested[j])
        else if (kind[j] == "eval") { tokenize(nested[j]); print "E" }
        else if (kind[j] == "text") loose(nested[j])
        else expanded(nested[j])
      }
      pending = 0; redirect = 0; shell = 0
      if (opens) scope("(")
      else if (c == ")" || c == "`") scope(")")
      if (!opens && (c == ")" || c == "`") && chars[i + 1] == "/") { word = "$"; have = 1 }
      if (commands_only && (c == ")" || (c == "`" && !opens)) && i < n && chars[i + 1] !~ /[ \t\r\n;|&()<>]/) print "G"
    }
    i++
    if (c == "\n") {
      for (j = 1; j <= documents; j++) {
        size = heredoc(chars, n, i, delimiters[j], dashed[j])
        if (size < 0) break
        i += size + 1
        if (line_shell) subshell(body)
        else if (literal[j]) loose(body)
        else expanded(body)
      }
      documents = 0; want = 0; line_shell = 0
    }
  }
}

{ input = input $0 "\n" }
END { tokenize(input); print "Z" }
