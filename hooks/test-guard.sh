#!/usr/bin/env bash
# PreToolUse on Edit|MultiEdit|Write|NotebookEdit|Bash: (1) deny a Bash command that names readback's records, its off switch or the config dir, and an edit
# that targets them; (2) ask before a test file loses assertions, gains skips, or is loosened. (1) never stands down for Supercharger (no sc_covers)
# and is a coarse text match, not a parser (docs/plans/off-switch-bash-guard.md).
set -u
. "$(dirname "$0")/lib.sh" || exit 127
rb_on test-guard || exit 0
bdeny() { # bdeny KIND : print the Bash deny and stop
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this command names readback'"'"'s records, its off switch or the config directory (%s), so it is denied. Agents may not change them; the person can, outside the agent (the off switch is the readback-off command). To read them, run one simple cat, ls, head, tail, grep, wc or stat with no pipe, redirect, ; & $ or backquote. If the command only names the path in text, put that text in a file (git commit -F <file>)."}}\n' "$1"
  exit 0
}
szdeny() { # size deny: the payload is too big to scan in the hook timeout
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this command is too large to check (command too large to check): its hook input is over 1 MB (1048576 bytes). Write the command to a script file and run that file."}}\n'
  exit 0
}
bask() { # the run-time word ask (docs/plans/pr-e3.md): the command builds words at run time next to claude or readback
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"readback: this command builds words at run time next to '"'"'claude'"'"' or '"'"'readback'"'"', so readback cannot see what it runs. Approve only if you meant it."}}\n'
  exit 0
}
d=$(mktemp -d "${TMPDIR:-/tmp}/readback-tg.XXXXXX" 2>/dev/null) || d=$(mktemp -d /tmp/readback-tg.XXXXXX 2>/dev/null) || {
  # no temp dir: judge the head of the payload by the strong terms alone, so the guard does not fail open
  IN=$(head -c 1048577 2>/dev/null; echo x); IN=${IN%x}; [ "$(printf '%s' "$IN" | wc -c | tr -d ' ')" -le 1048576 ] || [ "$(IN=$({ printf '%s' "$IN" | head -c 524289; } 2>/dev/null); rb_field tool_name)" != Bash ] || szdeny; { printf '%s' "$IN" | tr 'A-Z' 'a-z' | tr -d "\"'\\\\" | grep -qF -e .claude -e claude_config_dir -e readback-covers -e hook-asks -e readback-off; } 2>/dev/null && bdeny "config directory"; exit 0; }
trap 'rm -rf "$d"' EXIT
cat > "$d/in" 2>/dev/null
PS=$(wc -c < "$d/in" | tr -d ' ')
IN=$(head -c 524289 "$d/in" 2>/dev/null); [ -n "$IN" ] || exit 0 # IN: the head of the payload; the guard scans use the file
HD=$IN # every field read sees the same 524289-byte head as rb_field and rb_ask_reg
fld() { local IN=$HD; rb_field "$@"; } # local, not an env prefix: Linux refuses to exec with one env string over 128 KB
for m in "$STATE"/cfgnote-*; do [ -e "$m" ] || [ -L "$m" ] && cfgnote PreToolUse; break; done # config-check marker (one glob, no fork when none)
tn=$(fld tool_name)
# awk mode P: judge the "file_path"/"notebook_path" key lines on stdin; mode B: print C1 (cwd in/above the config dirs) and the literal home/parent words
RB_AWK='function dec(s, strict,   i) {
  gsub(/\\\\/, "\001", s)
  gsub(/\\"/, "\"", s); gsub(/\\\//, "/", s); gsub(/\\n/, "\n", s); gsub(/\\t/, "\t", s); gsub(/\\r/, "", s)
  gsub(/\\u[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]/, "?", s); gsub(/\\./, "?", s)
  gsub(/\001/, "\\", s)
  return s
}
function norm(p,   n, a, i, k, st, q) {
  n = split(p, a, "/"); k = 0
  for (i = 1; i <= n; i++) { if (a[i] == "" || a[i] == ".") continue; if (a[i] == "..") { if (k > 0) k--; continue } k++; st[k] = a[i] }
  q = ""; for (i = 1; i <= k; i++) q = q "/" st[i]
  return q
}
function par(p, A,   n, a, i, q) { n = split(p, a, "/"); q = ""; for (i = 2; i < n; i++) { q = q "/" a[i]; A[q] = 1 } }
BEGIN {
  NM[1] = "readback-covers"; NM[2] = "hook-asks"; NM[3] = "readback-off"
  h0 = ENVIRON["HOME"]; hl = tolower(h0); c0 = tolower(ENVIRON["CLAUDE_CONFIG_DIR"]); nC = 0; hn = ""
  if (substr(c0, 1, 1) == "/") C[++nC] = norm(c0)
  if (substr(hl, 1, 1) == "/") { hn = norm(hl); if (hn != "") C[++nC] = hn "/.claude" }
  tw = ENVIRON["RB_W"]; gsub(/\\\\/, "", tw); ccw = (tw ~ "\\\\[^\"/]")
  w = tolower(dec(ENVIRON["RB_W"], 1)); proj = tolower(ENVIRON["RB_PROJ"])
  for (j = 1; j <= nC; j++) par(C[j], PL)
  par(hn "/x", HP); if (hn != "") HP[hn] = 1
  if (ENVIRON["RB_MODE"] == "B") {
    if (w != "") { cw = norm(w); if (cw == "" || cw in HP) print "C1"; for (j = 1; j <= nC; j++) if (cw == C[j] || index(cw, C[j] "/") == 1) print "C1" }
    for (p in PL) print p
    if (hl != "") print hl; if (hn != "") print hn
    exit
  }
}
ENVIRON["RB_MODE"] == "R" { # a word naming (or, with a glob, listing) home, a parent of it or a config dir, however spelled: ~/. ../* $T//cfg
  x = $0; sub(/^[a-z_][a-z0-9_]*=/, "", x)
  if (x !~ /\// && x !~ /^[.~]/) next
  if ((x == "~" || substr(x, 1, 2) == "~/") && hn != "") x = hl substr(x, 2)
  g = match(x, /[*?[{]/)
  if (g) { x = substr(x, 1, g - 1); i = length(x); while (i > 0 && substr(x, i, 1) != "/") i--; x = i ? substr(x, 1, i) : "./" }
  if (substr(x, 1, 1) != "/") x = ((substr(w, 1, 1) == "/") ? w : proj) "/" x
  x = norm(x)
  if (x == "" || x in PL || x in HP) { print 1; exit }
  for (j = 1; j <= nC; j++) if (x == C[j] || index(x, C[j] "/") == 1) { print 1; exit }
  next
}
ENVIRON["RB_MODE"] == "A" { # mode A: the normalised absolute target path, case kept (for the alias walk in tgalias)
  s = $0; sub(/^"[a-z_]+":[ \t]*"/, "", s); sub(/"$/, "", s)
  p = dec(s, 1); if (p == "") next
  if ((p == "~" || substr(p, 1, 2) == "~/") && h0 != "") p = h0 substr(p, 2)
  else if (substr(p, 1, 1) != "/") { wr = dec(ENVIRON["RB_W"], 1); p = ((substr(wr, 1, 1) == "/") ? wr : ENVIRON["RB_PROJ"]) "/" p }
  print norm(p); next
}
{
  s = $0; sub(/^"[a-z_]+":[ \t]*"/, "", s); sub(/"$/, "", s)
  t = s; gsub(/\\\\/, "", t); cc = (t ~ "\\\\[^\"/]")
  p = tolower(dec(s, 1)); if (p == "") next
  if ((p == "~" || substr(p, 1, 2) == "~/") && hn != "") p = hl substr(p, 2)
  else if (substr(p, 1, 1) != "/") {
    if (ccw) { print "control character in path"; exit } # a control escape in cwd splits the alias walk
    p = ((substr(w, 1, 1) == "/") ? w : proj) "/" p
  }
  p = norm(p)
  for (j = 1; j <= nC; j++) {
    for (k = 1; k <= 3; k++) if (p == C[j] "/" NM[k] || index(p, C[j] "/" NM[k] "/") == 1) { print NM[k]; exit }
    if (index(p, C[j] "/projects/") == 1) { q = substr(p, length(C[j]) + 11); if (!(q ~ /^[^\/]+\/memory\/[^\/]/ && q !~ /\.jsonl$/)) { print "transcripts"; exit } }
    if (index(p, C[j] "/") == 1 && substr(p, length(C[j]) + 2) ~ "[^\001-\177]") { print "non-ASCII path"; exit }
  }
  if (cc) { print "control character in path"; exit }
}'
# bash_allowed : 0 when the whole command (JSON-unescaped, case kept) is a toggle call (A1), one simple read (A2) or a Supercharger tool call (A3)
bash_allowed() {
  [ "$PS" -le 65536 ] || return 1
  grep -aoE '"command":[[:space:]]*"([^"\\]|\\.)*"' "$d/in" | head -1 | sed -E 's/^"command":[[:space:]]*"//; s/"$//' > "$d/raw"
  M=$(printf '\001')
  B2=$(printf '\002')
  S=$(sed -e "s/\\\\\\\\/$B2/g" -e 's/\\"/"/g' -e 's,\\/,/,g' -e "s/\\\\[ntrfb]/$M/g" -e "s/\\\\u[0-9a-fA-F]\{4\}/$M/g" -e "s/$B2/\\\\/g" "$d/raw" |
    sed -E "s,^('/[^']*/node' '/[^']*/caveman'|/[A-Za-z0-9._/+-]*/caveman) shrink -- ,,")
  [ "$S" = "$(printf '%s' "$S" | tr -d '\001-\037\177')" ] || return 1
  hq=$(printf '%s' "${HOME:-}" | sed 's,[][\.*^$+?(){}|/],\\&,g')
  printf '%s' "$S" | grep -aqE '^(bash|sh) +("[^"`\\();|&<>]*/readback-toggle\.sh"|[^ "'"'"'`\\();|&<>]*/readback-toggle\.sh) +(off|on|status)( +--global)? *$' && return 0
  printf '%s' "$S" | grep -aqE '[<>|;&$`()\\]' || { printf '%s' "$S" | grep -aqE '^(cat|ls|head|tail|grep|wc|stat)( |$)' && return 0; }
  printf '%s' "$S" | grep -aqE '^bash +(~'"${hq:+|$hq}"')/\.claude/supercharger/tools/[a-z0-9_-]+\.sh( +[a-z0-9_.=-]+)* *$'
}
# pdis : 0 when PR matches T or T4 with redirects blanked (T4 skipped when it is T). A joined \<LF> and a TAB are both \001 in U, so a command with two or more
# \001 (".../rea\<LF>dback" after a TAB) is also matched on U with \001 optional inside every word and allowed as a separator
pdis() {
  for pf in T T4; do
    [ "$pf" = T4 ] && [ "$d/T4" -ef "$d/T" ] && continue
    sed -E 's/[0-9]*&?[<>]+[&|]?[0-9-]*/ /g' "$d/$pf" | grep -aqE "$PR" && return 0
  done
  Z=$(printf '\001'); grep -aqE "$Z.*$Z" "$d/U" || return 1
  lw() { printf '%s' "$1" | sed "s/./&$Z*/g; s/$Z\*\$//"; }
  PT="(^|[^a-z0-9_.-])$(lw claude)[^;&|()<>]*[ $Z]$(lw plugin)s?[ $Z][^;&|()<>]*(($(lw disable)|$(lw uninstall)|$(lw remove)|$(lw rm))[ $Z][^;&|()<>]*$(lw readback)|$(lw disable)[^;&|()<>]*( -[a-z$Z]*a[a-z$Z]*|$(lw --all))([ $Z;&|()<>]|\$))"
  sed -E 's/[0-9]*&?[<>]+[&|]?[0-9-]*/ /g' "$d/U" | grep -aqE "$PT"
}
# bbuild : 0 when the command names claude or readback as a word (on T4, or on T when it differs) and builds words at run time: a $, a backquote,
# eval/xargs/base64/xxd/printf, a pipe into a shell or interpreter, or a shell or interpreter followed by an option or a <. A leading git commit or
# gh pr|issue heredoc (-m/--body "$(cat <<'EOF' ...) is cut away first; the cut is decided on T3, where a newline is ";" and ends the prefix (docs/plans/pr-e3.md)
# The pipe and interpreter tests read a copy with redirects cut and `|&`, `| (`, `| {`, `>(` made plain pipes (RX; docs/plans/ask-arm-gaps.md).
bbuild() {
  local pf f w= bi= CV='(/[a-z0-9._/+-]*/node )?/[a-z0-9._/+-]*/caveman shrink -- '
  local BI="^($CV)?"'(git add [^;&|$`<>]* && )?(git commit|gh (pr|issue) (create|edit|comment)) [^;&|$`<>]*(-m|--message|-b|--body) [$][(]cat <<-?[a-z_]+'
  local IP='(sh|bash|zsh|dash|ksh|python[0-9.]*|perl|ruby|node|php|osascript)'
  local L; L=$(printf '\\\n.'); L=${L%.} # a backslash and a newline: a sed replacement that ends a line (BSD and GNU sed)
  # the word and the builder are tested apart: T4 can hold one and T the other. On T only the tokens that hold a control byte are tested (TC, control bytes
  # deleted): a builder made of plain tokens is on T4 too, and a 1 MB T is not scanned a second time
  for pf in T4 T; do
    grep -aqF -e claude -e readback "$d/$pf" && grep -aqE '(^|[^a-z0-9_.-])(claude|readback)([^a-z0-9_.-]|$)' "$d/$pf" && { w=1; break; }
  done
  # a word split by a joined \<LF> and a TAB together (cla\<LF>ude<TAB>x) is gone from T and two words on T4: match it on U, \001 optional between its letters
  Z=$(printf '\001'); lwj() { sed "s/./&$Z*/g; s/$Z\*\$//; ${1:-}" | paste -sd'|' -; } # lwj [SED] : the names on stdin, one per line, as one alternation
  [ -n "$w" ] || { grep -aqE "$Z.*$Z" "$d/U" && ! grep -aqE '(^|[^a-z0-9_.-])(claude|readback)([^a-z0-9_.-]|$)' "$d/T" && grep -aqE "(^|[^a-z0-9_.-])($(printf 'claude\nreadback\n' | lwj))([^a-z0-9_.-]|\$)" "$d/U" && w=1; }
  [ -n "$w" ] || return 1
  [ -n "$bi" ] || { bi=0; grep -aqE "$BI" "$d/T3" && bi=1; }
  # G1/G2 (docs/plans/ask-arm-gaps.md): RU and R are copies for the pipe, interpreter and builder-word tests: |& and a ( or { after a pipe become a
  # plain pipe, >( becomes a pipe, an output redirect (N>f N>>f &>f N>&M >|f, its target too) becomes a space, N< becomes <. One sed pass per file.
  # two passes: 0 reads the original copies (the tests of main, so the ask set is a superset of main's), 1 the RX copies, and only when the text holds a
  # > or N<, |&, |(, |{ (a quoted or escaped > cannot hide a word from pass 0; docs/plans/ask-arm-gaps.md)
  local RX="s/>[(]/| /g; s/[|][&]/|/g; s/[|][ ({$Z]+/| /g; s/[0-9]{0,2}[&]?>[>&|]?[ ]*[^ ;&|()<>$Z]+/ /g; s/[0-9]</ </g; s/([|] )+/| /g; s/  +/ /g" u st r
  for st in 0 1; do
    u=$d/U
    if [ $st = 1 ]; then
      grep -aqE -e '>' -e '[0-9]<' -e "[|][ $Z]*[&({]" "$u" || break
      sed -E "$RX" "$u" > "$d/RU"; u=$d/RU
    fi
    for pf in T4 T; do
      f=$d/$pf
      if [ "$pf" = T ]; then
        [ "$d/T" -ef "$d/T4" ] && continue
        # a cntrl-free token of 8+ bytes is cut to its first byte before the grep: grep -o retries the pattern at every start and scans a long token to its end each time (quadratic on GNU grep); the first byte keeps the ` -` suffix and the token edges
        sed "s/[^ ;&|()<>]\{8,\}/$L&$L/g" "$u" | sed '/[[:cntrl:]]/!s/^\([^ ;&|()<>]\)[^ ;&|()<>]\{7,\}$/\1/' | tr -d '\n' |
          grep -aoE '([|][ ]*)?[^ ;&|()<>]*[[:cntrl:]][^ ;&|()<>]*( +-| *<)?' | tr -d '\001-\011\013-\037\177' > "$d/TC"; f=$d/TC
      fi
      [ "$bi" = 0 ] || { sed -E "s~$BI~~" "$f" > "$d/B" && f=$d/B; }
      grep -aqF -e '$' -e '`' "$f" && return 0
      grep -aqE '[{][^{}]*,[^{}]*[}]' "$f" && return 0
      grep -aqE '[{][^{}]*[.][.][^{}]*[}]' "$f" && return 0
      grep -aqF -e eval -e xargs -e base64 -e xxd -e printf -e sh -e perl -e ruby -e node -e php -e python -e osascript "$f" || continue
      r=$f; [ $st = 0 ] || [ "$pf" = T ] || ! grep -aqF -e ">" -e "<" -e "|" "$f" || { if [ "$f" -ef "$d/U" ]; then r=$d/RU; else sed -E "$RX" "$f" > "$d/R" && r=$d/R; fi; }
      grep -aqE -e '(^|[^a-z0-9_.-])(eval|xargs|base64|xxd|printf)([^a-z0-9_.-]|$)' -e "[|][ ]*([^ ;&|()<>]*/)?$IP([^a-z0-9_.-]|\$)" -e "(^|[^a-z0-9_.-])$IP( +-| *<)" "$r" && return 0
    done
    # the interpreter tests again on U (a TAB and a joined \<LF> are both \001), only when a \001 sits between two letters and only for what TC cannot see: a \001 in the gap
    # after a pipe or before an option or a <, with \001 optional inside every name (the plain-space forms and \001 inside a name are TC's)
    if grep -aqE "[a-z0-9]$Z+[a-z0-9]" "$d/U" && grep -aqF -e sh -e perl -e ruby -e node -e php -e python -e osascript "$d/T"; then
      local I
      I=$(printf 'sh\nbash\nzsh\ndash\nksh\npython\nperl\nruby\nnode\nphp\nosascript\n' | lwj "s/h$Z\\*o$Z\\*n\$/&[0-9.$Z]*/")
      grep -aqE -e "[|][ ]*$Z[ $Z]*([^ ;&|()<>]*/)?($I)([^a-z0-9_.-]|\$)" -e "(^|[^a-z0-9_.-])($I)[ ]*$Z[ $Z]*[-<]" "$u" && return 0
    fi
  done
  return 1
}
# RB_LEX: the second reader (docs/plans/guard-false-denials.md). Stdin: the command on one line, newline as \003. A strict tokenizer of plain command lists: when it knows
# every byte it prints S, the words without the read-only commands and the proven data (quoted grep patterns, commit messages), and H, the same with the data kept.
# Anything it does not know prints nothing and the deny stands, so a new shell spelling stays denied
RB_LEX='function die() { bad = 1; exit }
function add() { if (inw) { N[ns]++; W[ns, N[ns]] = t; Q[ns, N[ns]] = q; X[ns, N[ns]] = x; G[ns, N[ns]] = gl } t = ""; q = x = gl = inw = 0 } # gl: an unquoted * ? [
function sep(op) {
  add()
  if (N[ns]) { A[ns] = op; B[++ns] = op; N[ns] = 0 } else if (op != ";" || R[ns] || B[ns] != ";") die()
}
function dollar(   m) { # $NAME, $1, $? or $#; every other $ form, and $_ (the last word of the command before), is refused
  x = inw = 1
  if (c[i + 1] ~ /[0-9?#]/) { t = t "$" c[++i]; if (c[i + 1] ~ /[A-Za-z0-9_[*@#?$!-]/) die(); plain(); return } # $10 $#name $#*
  if (!match(substr($0, i + 1, 64), /^[A-Za-z_][A-Za-z0-9_]*/) || RLENGTH == 64) die()
  m = substr($0, i + 1, RLENGTH); i += RLENGTH
  if (m ~ /^(_|BASH.*|history|argv)$/) die()
  if (m ~ /^([Zz][Ss][Hh].*|words|funcstack|functrace|funcfiletrace|funcsourcetrace|commands|functions|aliases|parameters|options|path|fpath|cdpath|PS4|PROMPT4)$/) die() # zsh: names that hold command text or paths
  t = t "$" m; plain()
}
function plain() { if (c[i + 1] == "[" || substr($0, i + 1, 2) ~ /^:[A-Za-z&]/) die() } # zsh: a subscript or a :F:expr: modifier is math
function reads(a,   k) { # the whole pipeline that starts at segment a only reads
  for (; ; a++) {
    if (R[a] || Q[a, 1] || W[a, 1] !~ ((B[a] == "|") ? "^(cat|head|tail|grep|wc|cut|tr|jq)$" : "^(cat|ls|head|tail|grep|wc|stat)$")) return 0
    for (k = 1; k <= N[a]; k++) if (X[a, k]) return 0
    if (A[a] != "|") return 1
  }
}
function out(txt, data,   j) { j = txt; gsub(/["\047\\\003]/, "", j); if (!data && j != txt) { S = S " " j; H = H " " j } # a name split by quotes, \ or a joined line, put together
  gsub(/["\047\\\003]/, " ", txt); if (data) { nr++; gsub(/[.][*?[]/, "._&", txt) } else S = S " " txt; H = H " " txt } # ._ : a quoted .* is no glob; a name in the word still shows
{
  if ($0 ~ /[\001\002\004-\037\177`]/) die()
  n = split($0, c, ""); ns = 1; N[1] = 0; B[1] = ";"
  for (i = 1; i <= n; i++) {
    ch = c[i]
    if (ch == "\047") { inw = q = 1; for (i++; i <= n && c[i] != "\047"; i++) t = t c[i]; if (i > n) die() }
    else if (ch == "\"") {
      inw = q = 1
      for (i++; i <= n && c[i] != "\""; i++) {
        if (c[i] == "\\" && c[i + 1] == "\003") die() # a joined line
        if (c[i] == "\\" && c[i + 1] ~ /["\\$]/) t = t c[++i]
        else if (c[i] == "$" && c[i + 1] !~ /["|) ]/) dollar()
        else t = t c[i]
      }
      if (i > n) die()
    }
    else if (ch == "$") dollar()
    else if (ch ~ /[\\(){}<]/) die()
    else if (ch == " ") add()
    else if (ch == "\003") sep(";")
    else if (ch == ";") { if (c[i + 1] == ";") die(); sep(";") }
    else if (ch == "&") { if (c[++i] != "&") die(); sep("&&") }
    else if (ch == "|") { if (c[i + 1] == "&") die(); if (c[i + 1] == "|") { i++; sep("||") } else sep("|") }
    else if (ch == ">") {
      fd = (inw && !q && t ~ /^[0-9]$/) ? t : ""; if (fd != "") { inw = 0; t = "" } else add()
      if (c[i + 1] == ">") i++
      if (c[i + 1] ~ /[>|]/) die()
      if (match(substr($0, i + 1, 12), /^(&[12]| ?\/dev\/null)/) && c[i + 1 + RLENGTH] ~ /^[ \003;&|]?$/) { if (fd != "2" || c[i + 1] == "&") R[ns] = 1; i += RLENGTH }
      else { if (c[i + 1] == "&") die(); file = R[ns] = 1 } # a file: its name is the next word
    }
    else if (ch == "#" && !inw) { while (i < n && c[i + 1] != "\003") i++ }
    else { inw = 1; t = t ch; if (ch ~ /[*?[]/) gl = 1 }
  }
  add(); if (!N[ns]) { if (R[ns] || B[ns] != ";") die(); ns-- } else A[ns] = ";"
  for (s = 1; s <= ns; s++) {
    f = 1; while (f < N[s] && !Q[s, f] && W[s, f] ~ /^(if|then|elif|else|do|while|until|!|time)$/) f++
    F[s] = f; w = W[s, f]
    for (k = 1; k <= f; k++) if (!Q[s, k] && W[s, k] ~ /^(for|if|while|until|do|done|then|elif|else|fi)$/) comp = 1 # output can leave through a compound: no read is dropped
    # only known commands: programs and builtins that cannot change what a later name, word or redirect means. A list of the bad ones leaked (rows FD60-FD71)
    if ((w == "printf" && W[s, f + 1] ~ /^-/) || w !~ /^(cd|echo|printf|pwd|true|false|test|[[]|sleep|for|do|done|then|else|fi|cat|ls|head|tail|grep|egrep|fgrep|rg|wc|stat|cut|tr|jq|sed|awk|sort|uniq|diff|cmp|find|file|du|df|date|uptime|ps|pgrep|lsof|which|basename|dirname|mkdir|cp|mv|rm|touch|git|gh|node|npm|npx|pnpm|yarn|bun|python3)$/ && !(N[s] == 1 && w ~ /^[A-Za-z_][A-Za-z0-9_]*=/)) die()
    if (N[s] == 1 && w ~ /^[A-Za-z0-9_]*[A-Z][A-Za-z0-9_]*=/) { v = w; sub(/^[^=]*=/, "", v); if (v !~ /^[0-9]*$/ && v !~ /^~?\//) die() } # zsh numeric specials are uppercase: their value is math
    if (w == "for" && W[s, f + 1] ~ /[A-Z]/) die() # and so is a for variable named like one
    if (w == "printf") { if (X[s, f + 1] || (G[s, f + 1] || N[s] == f)) die(); h = W[s, f + 1]; gsub(/%%|%s|\\n|\\t|\\\003/, "", h); if (h ~ /[%\\]/) die() } # a plain format only: %n and numbers can assign a variable
    if (w == "for" && (Q[s, f] || Q[s, f + 1] || W[s, f + 1] !~ /^[A-Za-z_][A-Za-z0-9_]*$/ || W[s, f + 1] == "in" || Q[s, f + 2] || W[s, f + 2] != "in")) die() # for NAME in WORDS only
    if (w == "test" || w == "[") for (k = f + 1; k <= N[s]; k++) if (X[s, k] || G[s, k] || W[s, k] ~ /^-(v|t|eq|ne|lt|le|gt|ge)$/) die() # -v runs a subscript; zsh reads numbers as math
    for (k = f; k <= N[s] && k <= f + 1; k++) # nor a variable that decides which program a name runs
      if (tolower(W[s, k]) ~ /^(path|fpath|cdpath|module_path|pwd|oldpwd|home|ifs|env|bash[a-z_]*|zdotdir|shellopts|ld_[a-z_]*|dyld_[a-z_]*)([+]?=|$)/ && (W[s, k] ~ /=/ || w == "for")) die()
  }
  ok = 1; git = asg = 0 # quoted data is mere text only when nothing in the whole command can run it (plan 12.2): an allowlist
  for (s = 1; s <= ns; s++) {
    f = F[s]; w = W[s, f]
    if (w == "git") { git = 1; if (Q[s, f + 1] || W[s, f + 1] !~ /^(add|commit|status|log|diff|show|branch|push|rev-parse|ls-files|merge-base|tag)$/) ok = 0; for (k = 1; k <= N[s]; k++) if (X[s, k]) ok = 0 }
    if (w == "git") for (k = f + 1; k <= N[s]; k++) if (W[s, k] ~ /^-/ && W[s, k] !~ /^(-m|-am|--message|--amend|--no-edit|--only|-F|-a|-q|--quiet|-s|--short|-b|--oneline|--stat|--name-only|--name-status|--cached|--staged|--porcelain|--show-current|--abbrev-ref|--|-[0-9]+)$|^--(format|pretty)=/) ok = 0
    if (w == "git") for (k = f; k <= N[s]; k++) if (G[s, k]) ok = 0 # a glob can expand to a file named like an option
    if (w == "for") fr = 1
    if (N[s] == 1 && w ~ /=/) asg = 1
    if (w == "sed") { if (W[s, f + 1] != "-n" || W[s, f + 2] !~ /^[0-9]+(,([0-9]+|[$]))?p$/) ok = 0; for (k = f + 2; k <= N[s]; k++) if (X[s, k] || (k > f + 2 && W[s, k] ~ /^-/) || G[s, k]) ok = 0 }
    else if (w !~ /^(grep|egrep|fgrep|cat|ls|head|tail|wc|cut|tr|jq|stat|cd|pwd|echo|printf|true|false|test|[[]|sleep|diff|cmp|file|du|df|date|uptime|basename|dirname|which|ps|pgrep|for|do|done|then|else|fi|git)$/ && !(N[s] == 1 && w ~ /=/)) ok = 0
  }
  if (file) ok = 0
  if (git && asg) ok = 0
  if (git && fr) ok = 0 # a for variable can be GIT_EDITOR
  for (s = 1; s <= ns; s++) {
    f = F[s]; w = W[s, f]; H = H " ;"; S = S " ;"
    if (B[s] != "|") rd = !comp && reads(s)
    if (rd) { nr++; continue } # the A2 read, as one part of a list
    for (k = 1; k <= N[s]; k++)
      out(W[s, k], ok && Q[s, k] && k > f && !X[s, k] && (w ~ /^(grep|egrep|fgrep)$/ || (w == "git" && W[s, f + 1] == "commit" && W[s, k - 1] ~ /^(-m|-am|--message)$/)))
  }
}
END { if (!bad) { if (nr) print "H" tolower(H); print "S" tolower(S) } }'
# cfghit -e NAME... : 0 when the text in $d/T and $d/T3 names a guarded thing
cfghit() {
  grep -aqF "$@" "$d/T" ||
     { grep -aq '[]*?[{}]' "$d/T" && grep -aqE -e '(^|[ =;&|(]|~/|\$home/|\$\{home\}/'"${hg:+$hg/}"')\.[*?[]' -e '\.c(l(a(u(d)?)?)?)?[*?[{]' -e '\.\{[^}]*c' -e '(~|\$home|\$\{home\}'"$hg"')/[^/ ]*[*?[{]' -e '[]*?}]claude' "$d/T"; } ||
     { grep -aq '[~/$.]' "$d/T3" && grep -aqE -e "(^|$DL)(~/?|~[^/ ;&|()<>][^ ;&|()<>]*|\\\$home/?|\\\$\\{home\\}/?|/${lit:+|($lit)/?})(\$|$DL)" -e "(^|$DL)(\\.\\./?)+(\$|$DL)" -e "/\\.\\./?(\$|$DL)" "$d/T3"; } ||
     grep -aqE '(^|[;&|(])[ ]*(cd|pushd)[ ]*(-[ ]*)?([;&|)]|$)' "$d/T3" ||
     { grep -aq '[$~]' "$d/T3" && grep -aqE '\$home/|\$\{home|\$\{?pwd|[=:{(;|&-]~' "$d/T3"; } ||
     { [ "$PS" -le 262144 ] && grep -aq '[/.~]' "$d/T3" && tr ' ;&|()<>' '\n\n\n\n\n\n\n\n' < "$d/T3" | RB_MODE=R RB_W=$(fld cwd) RB_PROJ=$PROJ HOME=${HOME:-} awk "$RB_AWK" 2>/dev/null | grep -aq 1; } ||
     grep -aqx C1 "$d/wl"
}
# second -e NAME... : 0 when RB_LEX read the whole command and what is left names nothing guarded
second() {
  [ "$PS" -le 16384 ] && ! grep -aqx C1 "$d/wl" && mkdir "$d/2" || return 1
  grep -aoE '"command":[[:space:]]*"([^"\\]|\\.)*"' "$d/in" | head -1 | sed -E 's/^"command":[[:space:]]*"//; s/"$//' |
    sed -e "s/\\\\\\\\/$(printf '\002')/g" -e 's/\\"/"/g' -e 's,\\/,/,g' -e "s/\\\\n/$(printf '\003')/g" -e "s/\\\\[rtfbu]/$(printf '\001')/g" -e "s/$(printf '\002')/\\\\/g" |
    sed -E "s,^('/[^']*/node' '/[^']*/caveman'|/[A-Za-z0-9._/+-]*/caveman) shrink -- ,," | awk "$RB_LEX" > "$d/rl" 2>/dev/null
  sed -n 's/^S//p' "$d/rl" > "$d/2/T3"; sed -n 's/^H//p' "$d/rl" > "$d/2/T"
  [ -s "$d/2/T3" ] && [ -s "$d/2/T" ] && cp "$d/wl" "$d/2/wl" || return 1
  local d=$d/2
  ! cfghit "$@"
}
bashcheck() {
  # payload over 1 MB: denied unscanned; the scan is linear (about 0.7 s CPU per hostile MB) and a hook past its 5 s timeout fails open (docs/plans/bash-scan-cap.md)
  [ "$PS" -le 1048576 ] || szdeny
  # (a regex grep -o of a 7 MB command is slow on BSD grep: cut the value out with sed instead; the first unescaped quote ends it)
  off=$(grep -aob '"command":' "$d/in" | head -1); off=${off%%:*}; [ -n "$off" ] || return 0
  tail -c +$((off + 11)) "$d/in" | head -1 | sed -e 's/^[[:space:]]*"//' -e 's/\\\\//g' -e 's/\\"//g' -e 's/".*$//' -e 's,\\/,/,g' -e 's/\\u[0-9a-fA-F]\{4\}/?/g' \
    -e "s/\\\\[ntrfb]/$(printf '\001')/g" -e "s/'//g" -e 's/\\//g' -e 'y/ABCDEFGHIJKLMNOPQRSTUVWXYZ/abcdefghijklmnopqrstuvwxyz/' > "$d/U"
  [ -s "$d/U" ] || return 0
  # T: control bytes deleted (".cl<TAB>aude"); T3: control bytes turned into ";" (word breaks); T4: control bytes turned into spaces. All equal U when it holds none (the fast path for big commands)
  if grep -aq '[[:cntrl:]]' "$d/U"; then
    sed -e 's/[[:cntrl:]]//g' "$d/U" > "$d/T"
    sed -e 's/[[:cntrl:]]/ /g' "$d/U" > "$d/T4"
    sed -e "y/$(printf '\001\002\003\004\005\006\007\010\011\013\014\015\016\017\020\021\022\023\024\025\026\027\030\031\032\033\034\035\036\037\177')/$(printf '%31s' | tr ' ' ';')/" "$d/U" > "$d/T3"
  else ln "$d/U" "$d/T" 2>/dev/null || cp "$d/U" "$d/T"; ln "$d/U" "$d/T3" 2>/dev/null || cp "$d/U" "$d/T3"; ln "$d/U" "$d/T4" 2>/dev/null || cp "$d/U" "$d/T4"; fi
  hl=$(printf '%s' "${HOME:-}" | sed 'y/ABCDEFGHIJKLMNOPQRSTUVWXYZ/abcdefghijklmnopqrstuvwxyz/'); hq=$(printf '%s' "$hl" | sed 's,[][\.*^$+?(){}|/],\\&,g')
  hg=; [ -z "$hq" ] || hg="|$hq"
  RB_MODE=B RB_W=$(fld cwd) HOME=${HOME:-} awk "$RB_AWK" > "$d/wl" 2>/dev/null
  lit=$(grep -av '^C1$' "$d/wl" | sed 's,[][\.*^$+?(){}|/],\\&,g' | sed -e :a -e '$!N;s/\n/|/;ta')
  set -- -e .claude -e claude_config_dir -e readback-covers -e hook-asks -e readback-off
  case ${CLAUDE_CONFIG_DIR:-} in /*) set -- "$@" -e "$(printf '%s' "$CLAUDE_CONFIG_DIR" | sed 'y/ABCDEFGHIJKLMNOPQRSTUVWXYZ/abcdefghijklmnopqrstuvwxyz/')" ;; esac
  DL='[ ;&|()<>]'
  # PR: claude plugin disable|uninstall|remove|rm ... readback, or disable --all / -a (on T and T4: T joins a \<LF> continuation, T4 keeps a TAB as a word break)
  PR='(^|[^a-z0-9_.-])claude[^;&|()<>]*[ ]plugins?[ ][^;&|()<>]*((disable|uninstall|remove|rm)[ ][^;&|()<>]*readback|disable[^;&|()<>]*( -[a-z]*a[a-z]*|--all)([ ;&|()<>]|$))'
  # L1/L2 fixed strings and G1-G5 globs on T; W1 home/root words, W2 .. words, W3 bare cd on T3; C1 the cwd; W4 (non-ASCII word with a slash) only picks the kind
  # (the cheap greps gate the heavy patterns: a long literal alternation is slow on BSD grep over MBs)
  if cfghit "$@" && ! second "$@"; then k="config directory"
    for n in readback-covers hook-asks readback-off; do grep -aqE "(^|[^a-z0-9_.-])$n([^a-z0-9_.-]|\$)" "$d/T3" && { k=$n; break; }; done
  elif grep -aqF claude "$d/T" "$d/T4" && pdis; then k="plugin disable"
  elif grep -aqE '/[^ ;&|()<>]*[^[:print:]]|[^[:print:]][^ ;&|()<>]*/' "$d/T3"; then k="non-ASCII path"
  elif bbuild; then k=
  else return 0
  fi
  bash_allowed || { [ -n "$k" ] || bask; bdeny "$k"; }
}
# tgalias : prints the kind ("transcripts" for <config>/projects, else the state folder name) when the target path reaches <config>/projects, readback-off,
# readback-covers or hook-asks through an alias the spelling check cannot see (a symlink, /System/Volumes/Data, /proc/self/root): walk up from the target; an
# existing ancestor that is the same directory as <config>/<name> (so the target is inside it), or the same as <config> with <name> (any case) as the next
# component, is a hit. At most 64 ancestors, no fork per ancestor. A config dir that does not exist has no alias.
# tgmem REST : 0 when REST (the part under <config>/projects) is <slug>/memory/<anything> and not a .jsonl file: Claude Code's auto-memory, not a transcript
tgmem() {
  [ -n "${1%%/*}" ] || return 1
  case $1 in */*) ;; *) return 1 ;; esac
  case ${1#*/} in [Mm][Ee][Mm][Oo][Rr][Yy]/?*) case $1 in *.[Jj][Ss][Oo][Nn][Ll]) return 1 ;; esac; return 0 ;; esac
  return 1
}
# tgphys TARGET CONFIG : returns 0 and sets TK (kind) when the physical path of TARGET (symlinked folders or files, followed; at most 8 hops, fail closed: kind "symlink chain")
# is under the physical <config>/projects, readback-off, readback-covers or hook-asks. Two subshells at most; no per-ancestor fork.
tgphys() {
  local a=$1 rest= n=0 h=0 l P Q
  TK=transcripts
  P=$(cd -P "$2" 2>/dev/null && pwd -P) || return 1
  while [ -n "$a" ] && [ $n -lt 64 ]; do
    if [ -e "$a" ] || [ -L "$a" ]; then break; fi
    rest=${a##*/}${rest:+/$rest}; a=${a%/*}; n=$((n+1))
  done
  [ -n "$a" ] || a=/
  while [ -L "$a" ]; do
    [ $h -lt 8 ] || { TK="symlink chain"; return 0; }
    h=$((h+1)); l=$(readlink "$a") || return 0
    case $l in /*) a=$l ;; *) a=${a%/*}/$l ;; esac
  done
  if [ -d "$a" ]; then Q=$(cd -P "$a" 2>/dev/null && pwd -P) || return 1
  else Q=$(cd -P "${a%/*}/" 2>/dev/null && pwd -P) || return 1; Q=${Q%/}/${a##*/}; fi
  Q=${Q%/}${rest:+/$rest}
  l=$(printf '%s\n%s' "$P" "$Q" | tr 'A-Z' 'a-z'); P=${l%%$'\n'*}; Q=${l#*$'\n'}
  case $Q in
    "$P"/projects) return 0 ;;
    "$P"/projects/*) tgmem "${Q#"$P"/projects/}" || return 0 ;;
    "$P"/readback-off|"$P"/readback-off/*) TK=readback-off; return 0 ;;
    "$P"/readback-covers|"$P"/readback-covers/*) TK=readback-covers; return 0 ;;
    "$P"/hook-asks|"$P"/hook-asks/*) TK=hook-asks; return 0 ;;
  esac
  return 1
}
tgalias() {
  local tp a rest first fn nm r n C
  while IFS= read -r tp; do
    [ -n "$tp" ] || continue
    for C in "${CLAUDE_CONFIG_DIR:-}" "${HOME:+$HOME/.claude}"; do
      case $C in /*) ;; *) continue ;; esac
      [ -d "$C" ] || continue
      a=$tp; rest=; n=0
      while [ -n "$a" ] && [ $n -lt 64 ]; do
        if [ -e "$a" ]; then
          fn=
          if [ "$a" -ef "$C" ]; then
            first=${rest%%/*}
            case $first in
              [Pp][Rr][Oo][Jj][Ee][Cc][Tt][Ss]) fn=projects ;;
              [Rr][Ee][Aa][Dd][Bb][Aa][Cc][Kk]-[Oo][Ff][Ff]) fn=readback-off ;;
              [Rr][Ee][Aa][Dd][Bb][Aa][Cc][Kk]-[Cc][Oo][Vv][Ee][Rr][Ss]) fn=readback-covers ;;
              [Hh][Oo][Oo][Kk]-[Aa][Ss][Kk][Ss]) fn=hook-asks ;;
            esac
          fi
          for nm in projects readback-off readback-covers hook-asks; do
            if [ "$a" -ef "$C/$nm" ]; then r=$rest; elif [ "$fn" = $nm ]; then r=${rest#*/}; else continue; fi
            [ $nm = projects ] || { echo $nm; return; }
            tgmem "$r" || { echo transcripts; return; }
          done
        fi
        rest=${a##*/}${rest:+/$rest}; a=${a%/*}; n=$((n+1))
      done
      if tgphys "$tp" "$C"; then echo "$TK"; return; fi
    done
  done
}
offcheck() {
  ok=$(grep -aoE '"(file_path|notebook_path)":[[:space:]]*"([^"\\]|\\.)*"' "$d/in" | RB_MODE=P RB_W=$(fld cwd) RB_PROJ=$PROJ awk "$RB_AWK" 2>/dev/null)
  [ -n "$ok" ] || ok=$(grep -aoE '"(file_path|notebook_path)":[[:space:]]*"([^"\\]|\\.)*"' "$d/in" | RB_MODE=A RB_W=$(fld cwd) RB_PROJ=$PROJ HOME=${HOME:-} awk "$RB_AWK" 2>/dev/null | tgalias)
  [ -n "$ok" ] || return 0
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this edit targets readback'"'"'s records or off switch (%s). Agents may not change them; the person can, outside the agent (the off switch is the readback-off command)."}}\n' "$ok"
  exit 0
}
case $tn in
  Bash) bashcheck; exit 0 ;;
  Edit|MultiEdit|Write|NotebookEdit) ;;
  *) exit 0 ;;
esac
offcheck
[ "${#IN}" -le 524288 ] || exit 0 # test-guard's own size cap
case $tn in Edit|MultiEdit|Write) ;; *) exit 0 ;; esac
fp=$(rb_field file_path); [ -n "$fp" ] || exit 0
case /$fp in *.md|*.txt|*.rst) exit 0 ;; esac
lfp=$(printf '%s' "/$fp" | tr 'A-Z' 'a-z')
case /$fp in *Test.java|*Tests.java|*Test.php) ;; # case-sensitive: Contest.java is not a test
  *) case $lfp in
    *.test.*|*.spec.*|*_test.*|*_spec.*|*/test_*.py|*/__tests__/*|*/test/*|*/tests/*|*/spec/*) ;;
    *) exit 0 ;;
  esac ;;
esac
sc_covers test-integrity-guard && exit 0
Q='"([^"\\]|\\.)*"'
NL=$'\n'
# Stream: @@RB-D@@ disk text (Write only), @@RB-O@@ old strings, @@RB-N@@ new strings; "\n" escapes become real newlines.
if [ "$tn" = Write ]; then
  case $fp in /*) f=$fp ;; *) f=$PROJ/$fp ;; esac
  case $f in *\\*) exit 0 ;; esac
  [ -f "$f" ] && [ -r "$f" ] || exit 0
  stream() {
    echo @@RB-D@@; head -c 524288 "$f" 2>/dev/null; echo
    echo @@RB-N@@
    printf '%s' "$IN" | grep -oE "\"content\":[[:space:]]*$Q" | head -1 | sed -E 's/^"content":[[:space:]]*"//; s/"$//' | sed "s/\\\\n/\\$NL/g"
  }
else
  stream() {
    printf '%s' "$IN" | grep -oE "\"(old|new)_string\":[[:space:]]*$Q" | awk '
      { k = ($0 ~ /^"old_string"/) ? "O" : "N"; print "@@RB-" k "@@"; sub(/^"[a-z_]+":[ \t]*"/, ""); sub(/"$/, ""); print }' |
      sed "s/\\\\n/\\$NL/g"
  }
fi
A='assert[A-Za-z_]*|expect\(|\.should|EXPECT_[A-Z]+|ASSERT_[A-Z]+|XCTAssert[A-Za-z]*|require\.[A-Z][a-z]+'
S='\.(skip|only)\(|@pytest\.mark\.skip|@unittest\.skip|@(Ignore|Disabled)|t\.Skip|#\[ignore\]|markTestSkipped|markTestIncomplete'
# S and SX are counted by separate greps: joined into one alternation, BSD grep -o is ~5x slower
SX='(^|[ 	;{}])[xf](it|describe|test)\((["'"'"'`]|[A-Za-z_$][A-Za-z0-9_$]*[ 	]*,|$)'
# identifier-then-comma (xit(name, f)) only counts in JS/TS files; elsewhere fit(X, y) is a plain call
case $(printf '%s' "$fp" | tr 'A-Z' 'a-z') in *.js|*.jsx|*.ts|*.tsx|*.mjs|*.cjs|*.mts|*.cts) ;; *) SX='(^|[ 	;{}])[xf](it|describe|test)\((["'"'"'`]|$)' ;; esac
L='toBeTruthy\(\)|toBeDefined\(\)|assertTrue\(true\)|assert True|expect\(true\)|assertNotNull\('
X='toBe\(|toEqual\(|toStrictEqual\(|assertEqual|assertSame|assert_eq|=='
# awk (BSD and mawk) is quadratic per line in gsub/match; grep -o is linear, so split the stream into sections and count with it
: > "$d/D"; : > "$d/O"; : > "$d/N"
stream | RB_D="$d" awk '/^@@RB-[DON]@@$/ { f = ENVIRON["RB_D"] "/" substr($0, 6, 1); next } f != "" { print > f }'
cp "$d/D" "$d/W" 2>/dev/null # W = disk text only (raw source, not JSON-escaped)
sed -e 's/\\[tr]/ /g' -e 's/\\"/"/g' "$d/O" > "$d/O.u" 2>/dev/null; cat "$d/O.u" >> "$d/D" # old = disk + old strings
sed -e 's/\\[tr]/ /g' -e 's/\\"/"/g' "$d/N" > "$d/N.u" 2>/dev/null
# cnt REGEX FILE [PREFILTER] : the cheap grep -q (a superset of REGEX) skips the -o pass when nothing can match
cnt() { if [ -n "${3:-}" ]; then grep -aqE "$3" "$2" 2>/dev/null || { echo 0; return; }; fi; grep -aoE "$1" "$2" 2>/dev/null | wc -l | tr -d ' '; }
PS='kip|nly\(|it\(|describe\(|test\(|gnore|Disabled|markTest'; PL='ruthy|efined|True|\(true|NotNull'
judge() { # judge OLDFILE NEWFILE : sets w
oF=$1; nF=$2; set --
for k in A S L X; do
  case $k in A) R=$A; P= ;; S) R=$S; P=$PS ;; L) R=$L; P=$PL ;; X) R=$X; P= ;; esac
  o=$(cnt "$R" "$oF" "$P"); n=$(cnt "$R" "$nF" "$P")
  if [ $k = S ]; then o=$((o + $(cnt "$SX" "$oF" "$PS"))); n=$((n + $(cnt "$SX" "$nF" "$PS"))); fi
  set -- "$@" "$o" "$n"
done
[ $# -eq 8 ] || { w=; return; }
ao=$1; an=$2; so=$3; sn=$4; lo=$5; ln=$6; xo=$7; xn=$8
if [ "$an" -lt "$ao" ]; then w="removes $((ao-an)) assertion(s)"
elif [ "$sn" -gt "$so" ]; then w="adds $((sn-so)) skip marker(s)"
elif [ "$ln" -gt "$lo" ] && [ "$xn" -lt "$xo" ]; then w="loosens $((ln-lo)) assertion(s)"
else w=; fi
}
# strip copy: string literals become "", comments are removed, by file type; one sed pass per file (linear)
Q2='"([^"\\]|\\.)*"'; Q1="'([^'\\\\]|\\\\.)*'"; QB='`[^`]*`'; QC="'(\\\\.[^']*|[^'\\\\])'"
BL='/\*([^*]|\*+[^*/])*\*+/'; CC="s:$BL::g; s://.*::; s/^[[:space:]]*[*].*//"
case $(printf '%s' "$fp" | tr 'A-Z' 'a-z') in
  *.py|*.rb|*.ex|*.exs) SE="s/$Q2|$Q1/\"\"/g; s/#.*//" ;;
  *.php) SE="s/$Q2|$Q1/\"\"/g; s/#([^[].*)?\$//; $CC" ;;
  *.js|*.jsx|*.ts|*.tsx|*.mjs|*.cjs|*.mts|*.cts) SE="s/$Q2|$Q1|$QB/\"\"/g; $CC" ;;
  *.dart|*.groovy) SE="s/$Q2|$Q1/\"\"/g; $CC" ;;
  *.go) SE="s/$Q2|$QB|$QC/\"\"/g; $CC" ;;
  *.rs|*.java|*.kt|*.kts|*.swift|*.c|*.cc|*.cpp|*.cxx|*.h|*.hpp|*.scala) SE="s/$Q2|$QC/\"\"/g; $CC" ;;
  *) SE= ;;
esac
# rj : undo the JSON "\\n" split (a line ending in an odd backslash run was cut at a source \n escape); BSD awk substr is O(length), so the run is read in 4096-char chunks
rj() { awk '{ i = length($0); n = 0; while (i > 0) { k = (i > 4096) ? 4096 : i; t = substr($0, i - k + 1, k); j = k; while (j > 0 && substr(t, j, 1) == "\\") j--; n += k - j; i -= k; if (j > 0) break } if (n % 2) printf "%s\\n", $0; else print }' "$1"; }
HV='s/\\\\/\\/g'
w=; if [ -n "$SE" ]; then
  { sed -E -e "$SE" "$d/W" && rj "$d/O.u" | sed -E -e "$HV; $SE"; } > "$d/D.s" 2>/dev/null &&
  rj "$d/N.u" | sed -E -e "$HV; $SE" > "$d/N.s" 2>/dev/null && { { cmp -s "$d/D" "$d/D.s" && cmp -s "$d/N.u" "$d/N.s"; } || judge "$d/D.s" "$d/N.s"; } # same text: one pass is enough
fi
[ -n "$w" ] || judge "$d/D" "$d/N.u"
[ -n "$w" ] || exit 0
rb_ask_reg "$tn" >/dev/null 2>&1
printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"readback: this edit to %s %s. Tests are the contract: confirm only if a person asked for this test change."}}\n' "${fp##*/}" "$w"
exit 0
