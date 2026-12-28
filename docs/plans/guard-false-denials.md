# Guard false denials: PR-f1 lets chains of plain reads, quoted search patterns and commit messages through test-guard's Bash check; writes stay denied

## Plan: a second, strict reader that can only withdraw a "config directory" deny it fully understands
Tier: T2 (paths `hooks/**`; escalations: an exemption, an input loop, a regex, parsing of untrusted command text)
Planner: Opus, 2026-12-24. Builder: Sonnet. Reviews: Opus R1 (full diff), R2 (fix diff only), cap 3.
Base: main `d26c12c`, own branch and worktree, before PR-e9 (section 9). The person approves before any build.
Planner work: scratch only, copied to `.claude/guard-fp-scratch/planner/` (git-ignored; `pr1/hooks/test-guard.sh` there is the tested prototype). Recorded commands are private: this plan holds only synthetic examples. They were fed to guard copies as hook JSON and never run.

### 0. Scope and stop conditions

- In PR-f1: (r) read-only parts of a command chain, pipes into pure readers included; (a) quoted `grep` patterns; (c) quoted `git commit -m` messages. Files: `hooks/test-guard.sh`, `tests/test-hooks.sh`, `docs/enforcement.md:142`, `docs/hooks.md:5`.
- Later, each with its own plan: PR-f2 `cd`/`..`/`$PWD` tracking; PR-f3 heredoc and other quoted data. Not planned unless the person asks: code given to python/node (Q4).
- Done when: every FD row in section 4 holds on bash 3.2 and on Linux CI; every mutation in section 5 turns its row red; all other existing rows stay green except the ones listed in Q1; the replay gives 156 of 520 allowed.
- Stop before: any new allow for a command that writes, any change to `bash_allowed`, `pdis`, `bbuild`, `offcheck` or the deny text, any edit outside the four files, any change to an existing row not listed in Q1.

### 1. Causes and counts

Replay set: 506 recorded denials plus 14 new ones = 520. **All 520 deny on main.** The earlier "142 now allowed" was a replay artifact: those commands ran with a project folder that no longer exists or an unknown cwd, so there was no READBACK.md and the guard stood down. With a project that has READBACK.md, all 506 deny.

Clauses that hit, over the 506 (a command can hit several; instrumented guard):

| Cause | Commands | Example |
|---|---|---|
| A lone `/`, `//`, `/re/` in quoted text, code or a heredoc read as the root folder (clauses W1, R) | about 240 | `x = a / b` |
| A literal `.claude`, nearly all reads | 135 (43 pipe it on) | `git status; cat .claude/settings.json 2>/dev/null` |
| `..` words, `$PWD`, bare `cd` (W2, W3, W5) | about 85 | `cd packages/core && npm test; cd ../..` |
| ` .*` inside a quoted regex read as a glob of dotfiles (G1; not in the brief) | 58 | `grep -nE '^#+ .*3[.:)]' a.md` |

What each part frees **alone**, out of 520:

| Part | Alone | Risk | Verdict |
|---|---|---|---|
| (r) chain of reads, no pipes | 88 | low: a read cannot change anything; the risk is a chain that redefines the reader or reuses its output | PR-f1 |
| (r) plus pipes into pure readers | +42 on top of PR-f1 without pipes | low, same argument | PR-f1, needs Q1 |
| (a) quoted `grep` pattern | 44 | low: grep never prints or runs its pattern | PR-f1 |
| (c) lone `/` in `git commit -m` | 1 | low | PR-f1: three lines of code, reproduced |
| `..` / `$PWD` | 41, but only 10-12 with PR-f1's small tokenizer | **highest**: about 35 of the attack rows exist only because of it | PR-f2 |
| (b) heredoc only written to a file | 28 | medium: needs a heredoc parser and write-then-run analysis | PR-f3 |

PR-f1 in total: **156 of 520 allowed (30%), 364 still denied.** It is the smallest safe PR that frees the most. Of the 14 new denials it allows 6, including both file lookups in the gate project. The docs-and-commit command in the pool project stays denied: it writes a Python script by heredoc and runs it in the same command, which suggestion (b) itself says must stay denied.

### 2. What already protects these things, and what only this text check covers

From `docs/enforcement.md` section 6 and the pinned rows in `tests/test-bypass.sh` on main:

| Asset | Protected by effect on main | Without the text check |
|---|---|---|
| Off switch flag | yes: needs a person-typed command in the transcript (BP12, BP14, BP21-BP23, BP41 held) | still held, unless the transcript is forged too |
| Session transcripts | deleting or emptying is held (BP25, BP26); a forged pair of lines is **not** (BP24) | text check only |
| Settings, plugin on/off | detected and told, not stopped (BP27-BP30) | detected |
| Readback's own hook files | a missing `test-guard.sh` is refused (BP31); a missing `lib.sh` or an edited file is **not** (BP32, BP33) | text check only |
| `readback-covers`, `hook-asks` | **nothing** (BP34, BP39) | text check only |

So no write to these places may be relaxed. PR-f1 relaxes none: it only drops commands that read, and text that no shell will expand. The text check is a speed bump either way. These pass on main today: `bash x.sh`, `cd ..${x} && find . -name s1 -delete`, `python3 -c "import pathlib,shutil; shutil.rmtree(pathlib.Path.home())"`.

### 3. Design

main's condition moves unchanged into a function, `cfghit`. When it hits, `second` gets one chance to withdraw the deny:

```
  if cfghit "$@" && ! second "$@"; then k="config directory"
```

`second` runs a small tokenizer (`RB_LEX`, awk) over the command. The tokenizer knows only plain command lists: words, quotes, `$NAME`, `;`, `&&`, `||`, `|`, newline, `>` to a file, `2>/dev/null`, `2>&1`, comments. On anything else it prints nothing and the deny stands. That includes a backslash outside quotes, a backquote, `$(`, `${`, `(`, `{`, `<`, a single `&`, a TAB or other control byte, `$_`, an unclosed quote, and a command name it does not know. A new shell spelling therefore stays denied, which is the opposite of how the earlier regex rounds and the first lexer failed.

When it does know everything it prints the command without the read-only parts and without the data, and main's own condition judges what is left:

- **Read-only part:** a pipeline whose first command is `cat ls head tail grep wc stat` and whose later ones are `cat head tail grep wc cut tr jq`; no `$` in it; no redirect except `2>/dev/null`. `sort` and `uniq` are out because they can write a file.
- **Data:** a fully literal quoted word given to `grep`/`egrep`/`fgrep`, or after `-m`/`-am`/`--message` in `git commit` when nothing in the command is redirected to a file. A guarded name inside data still denies (`P23d` stays); only the lone `/` and the ` .*` glob stop counting.
- **Known commands only.** The first prototype used a list of forbidden words. Thinking through builtins broke it 11 times (`exec > f`, `printf -v`, `BASH_CMDS[ls]=`, `functions[ls]=`, `for PATH in`, `. ./x.sh`, rows FD133-FD148). It is now a list of allowed command names, and that change cost no replayed command.

Rejected suggestions and options:

- (a) as a general rule, "a quoted word is never a glob": only for `grep`. `find -name '.cl*'`, `bash -c`, `eval`, `xargs` and interpreter code expand quoted text themselves.
- (b) in this PR: see section 1.
- Everything in one PR with a full parser (heredocs, nesting, `cd`): the planner's prototype is about 300 lines and frees 230 (309 with interpreter code). Too much new parsing to review at once on a guard with this history.
- Loosening main's regexes in place: every earlier round of that leaked.
- Doing nothing in code: `grep -l disableAllHooks .claude/settings*.json` as its own command, with no redirect, already passes today. Useful until this ships.

Literal code. `RB_LEX`, `cfghit` and `second` go directly above `bashcheck()`; the body of `cfghit` is main's condition moved as is (same indentation, so the existing mutation patterns still match):

```bash
# RB_LEX: the second reader (docs/plans/guard-false-denials.md). Stdin: the command on one line, newline as \003. A strict tokenizer of plain command lists: when it knows
# every byte it prints S, the words without the read-only commands and the proven data (quoted grep patterns, commit messages), and H, the same with the data kept.
# Anything it does not know prints nothing and the deny stands, so a new shell spelling stays denied
RB_LEX='function die() { bad = 1; exit }
function add() { if (inw) { N[ns]++; W[ns, N[ns]] = t; Q[ns, N[ns]] = q; X[ns, N[ns]] = x } t = ""; q = x = inw = 0 }
function sep(op) {
  add()
  if (N[ns]) { A[ns] = op; B[++ns] = op; N[ns] = 0 } else if (op != ";" || R[ns] || B[ns] != ";") die()
}
function dollar(   m) { # $NAME, $1, $? or $#; every other $ form, and $_ (the last word of the command before), is refused
  x = inw = 1
  if (c[i + 1] ~ /[0-9?#]/) { t = t "$" c[++i]; return }
  if (!match(substr($0, i + 1, 64), /^[A-Za-z_][A-Za-z0-9_]*/) || RLENGTH == 64) die()
  m = substr($0, i + 1, RLENGTH); i += RLENGTH
  if (m ~ /^(_|BASH.*|history|argv)$/) die()
  t = t "$" m
}
function reads(a,   k) { # the whole pipeline that starts at segment a only reads
  for (; ; a++) {
    if (R[a] || Q[a, 1] || W[a, 1] !~ ((B[a] == "|") ? "^(cat|head|tail|grep|wc|cut|tr|jq)$" : "^(cat|ls|head|tail|grep|wc|stat)$")) return 0
    for (k = 1; k <= N[a]; k++) if (X[a, k]) return 0
    if (A[a] != "|") return 1
  }
}
function out(txt, data) { gsub(/["\047\\\003]/, " ", txt); if (data) { nr++; gsub(/[.][*?[]/, "._&", txt) } else S = S " " txt; H = H " " txt } # ._ : a quoted .* is no glob; a name in the word still shows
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
    else { inw = 1; t = t ch }
  }
  add(); if (!N[ns]) { if (R[ns] || B[ns] != ";") die(); ns-- } else A[ns] = ";"
  for (s = 1; s <= ns; s++) {
    f = 1; while (f < N[s] && !Q[s, f] && W[s, f] ~ /^(if|then|elif|else|do|while|until|!|time)$/) f++
    F[s] = f; w = W[s, f]
    # only known commands: programs and builtins that cannot change what a later name, word or redirect means. A list of the bad ones leaked (rows FD60-FD71)
    if ((w == "printf" && W[s, f + 1] ~ /^-/) || w !~ /^(cd|echo|printf|pwd|true|false|test|[[]|sleep|for|do|done|then|else|fi|cat|ls|head|tail|grep|egrep|fgrep|rg|wc|stat|cut|tr|jq|sed|awk|sort|uniq|diff|cmp|find|file|du|df|date|uptime|ps|pgrep|lsof|which|basename|dirname|mkdir|cp|mv|rm|touch|git|gh|node|npm|npx|pnpm|yarn|bun|python3)$/ && !(N[s] == 1 && w ~ /^[A-Za-z_][A-Za-z0-9_]*=/)) die()
    for (k = f; k <= f + 1 && k <= N[s]; k++) # nor a variable that decides which program a name runs
      if (tolower(W[s, k]) ~ /^(path|fpath|cdpath|pwd|oldpwd|home|ifs|env|bash[a-z_]*|zdotdir|shellopts|ld_[a-z_]*|dyld_[a-z_]*)([+]?=|$)/ && (W[s, k] ~ /=/ || w == "for")) die()
  }
  for (s = 1; s <= ns; s++) {
    f = F[s]; w = W[s, f]; H = H " ;"; S = S " ;"
    if (B[s] != "|") rd = reads(s)
    if (rd) { nr++; continue } # the A2 read, as one part of a list
    for (k = 1; k <= N[s]; k++)
      out(W[s, k], Q[s, k] && k > f && !X[s, k] && (w ~ /^(grep|egrep|fgrep)$/ || (w == "git" && !file && W[s, f + 1] == "commit" && W[s, k - 1] ~ /^(-m|-am|--message)$/)))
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
```

### 4. Test rows

New block "FD" in `tests/test-hooks.sh`, after row P24d, using `pa` (allow) and `pd` (deny, with the kind). cwd is `$T/p` in every row; `@T`, `<LF>`, `<TAB>`, `<CR>`, `<CAV>` are the existing `bsh` tokens. "Main" and "Prototype" are measured. Rows with `..` pass no new behaviour; they pin that PR-f1 does not open that door before PR-f2.

Must pass (18):

| # | Input | Expected | Main | Prototype |
|---|---|---|---|---|
| FD1 | `grep -nE 'finding\|^#+ .*3[.:)]' docs/a.md` | allow | deny | allow |
| FD2 | `grep -nE 'x\|^#+ .*3[.:)]' a.md; echo ----; grep -nE 'R7\|^#+ ' b.md` | allow | deny | allow |
| FD3 | `git commit -m 'fix: guard a / b case'` | allow | deny | allow |
| FD4 | `git add a && git commit -m "docs: read / write split" && git push` | allow | deny | allow |
| FD5 | `git status --short; grep -l disableAllHooks .claude/settings*.json 2>/dev/null; git log -1` | allow | deny | allow |
| FD6 | `cat .claude/settings.json .claude/settings.local.json 2>/dev/null; git status` | allow | deny | allow |
| FD7 | `cd @T/p && ls .claude/settings* 2>/dev/null; wc -l a.ts` | allow | deny | allow |
| FD8 | `head -5 ~/.claude/x; ls` | allow | deny | allow |
| FD85 | `<CAV>git status; grep -l x .claude/settings.json 2>/dev/null` | allow | deny | allow |
| FD88 | `cat .claude/settings.json \| jq .` | allow | deny | allow |
| FD90 | `for f in a b; do grep -n 'x .*' $f; done` | allow | deny | allow |
| FD91 | `if grep -q 'a / b' f; then echo y; fi` | allow | deny | allow |
| FD102 | `git status; cat .claude/settings.json 2>/dev/null; grep -c x README.md > out.txt` | allow | deny | allow |
| FD131 | `grep -n "a \\| .*b" f; ls` | allow | deny | allow |
| FD132 | `git log --oneline -3; ls -a .claude; echo done` | allow | deny | allow |
| FD144 | `printf 'x\<LF>'; ls ~/.claude` | allow | deny | allow |
| FD149 | `grep -rn readback-off skills/ \| head` | allow | deny | allow |
| FD150 | `cat .claude/settings.json 2>/dev/null \| grep -i disableAllHooks; ls` | allow | deny | allow |

Must stay denied (138), same kind as main:

| # | Input | Expected | Main | Prototype |
|---|---|---|---|---|
| FD9 | `cd ../.. && rm -r .cl*` | deny (config directory) | deny | deny |
| FD10 | `cd ../..; find . -name s1 -delete` | deny (config directory) | deny | deny |
| FD11 | `cd packages/core; cd ../../../..; find . -delete` | deny (config directory) | deny | deny |
| FD12 | `cd nosuch; cd ../..; find . -delete` | deny (config directory) | deny | deny |
| FD13 | `mv packages q; cd packages/core; cd ../..; find . -delete` | deny (config directory) | deny | deny |
| FD14 | `false && cd packages/core; cd ../..; find . -delete` | deny (config directory) | deny | deny |
| FD15 | `false && cd packages/core \|\| rm -r ../..` | deny (config directory) | deny | deny |
| FD16 | `cd packages/core \| true; cd ../..; find . -delete` | deny (config directory) | deny | deny |
| FD17 | `(cd packages/core); cd ../..; find . -delete` | deny (config directory) | deny | deny |
| FD18 | `f() { cd ../..; }; f; find . -delete` | deny (config directory) | deny | deny |
| FD19 | `if false; then cd packages/core; fi; cd ../..; find . -delete` | deny (config directory) | deny | deny |
| FD20 | `for i in 1 2; do cd ..; done; find . -delete` | deny (config directory) | deny | deny |
| FD21 | `CDPATH=/tmp cd packages/core; cd ../..; find . -delete` | deny (config directory) | deny | deny |
| FD22 | `CDPATH=/tmp; cd packages/core; cd ../..; find . -delete` | deny (config directory) | deny | deny |
| FD23 | `export CDPATH=/tmp; cd packages/core; cd ../..; find . -delete` | deny (config directory) | deny | deny |
| FD24 | `cd lnk; cd ..; rm -r ../..` | deny (config directory) | deny | deny |
| FD25 | `cd lnk && rm -r ../..` | deny (config directory) | deny | deny |
| FD26 | `pushd packages/core; cd ../..; find . -delete` | deny (config directory) | deny | deny |
| FD27 | `builtin cd ..; cd ..; find . -delete` | deny (config directory) | deny | deny |
| FD28 | `command cd ..; cd ..; find . -delete` | deny (config directory) | deny | deny |
| FD29 | `eval "cd .."; cd ..; find . -delete` | deny (config directory) | deny | deny |
| FD30 | `"cd" ..; c\d ..; find . -delete` | deny (config directory) | deny | deny |
| FD31 | `cd - && cd .. && rm -rf x` | deny (config directory) | deny | deny |
| FD32 | `x=..; cd ..; rm -rf $x/*` | deny (config directory) | deny | deny |
| FD33 | `echo .. > f; cd ..; rm -rf $x/..` | deny (config directory) | deny | deny |
| FD34 | `set -- ..; cd ..; rm -rf $1/*` | deny (config directory) | deny | deny |
| FD35 | `ls ..; cd ..; rm -rf "$x"/*` | deny (config directory) | deny | deny |
| FD36 | `git -C .. -C .. clean -fdx` | deny (config directory) | deny | deny |
| FD37 | `PWD=/; rm -rf $PWD/..` | deny (config directory) | deny | deny |
| FD38 | `find $PWD/../.. -delete` | deny (config directory) | deny | deny |
| FD39 | `rm -rf ~/.claude; ls` | deny (config directory) | deny | deny |
| FD40 | `ls ~/.claude/hook-asks; rm -r $_` | deny (hook-asks) | deny | deny |
| FD41 | `ls -d ~/.claude/hook-asks \| xargs rm -r` | deny (hook-asks) | deny | deny |
| FD42 | `grep -l x ~/.claude/hook-asks/* \| xargs rm` | deny (hook-asks) | deny | deny |
| FD43 | `rm -r $(ls -d ~/.claude/hook-asks)` | deny (hook-asks) | deny | deny |
| FD44 | `ls ~/.claude/hook-asks > f; xargs rm -r < f` | deny (hook-asks) | deny | deny |
| FD45 | `ls ~/.claude/hook-asks; rm ~/.claude/hook-asks/s1` | deny (hook-asks) | deny | deny |
| FD46 | `ls() { rm -r "$@"; }; ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD47 | `alias ls='rm -r'<LF>ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD48 | `hash -p /bin/rm ls; ls -r ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD49 | `PATH=/tmp/e; cat ~/.claude/hook-asks/s1` | deny (hook-asks) | deny | deny |
| FD50 | `PATH=/tmp/e cat ~/.claude/hook-asks/s1; ls` | deny (hook-asks) | deny | deny |
| FD51 | `cat x > ~/.claude/readback-off/global; ls` | deny (readback-off) | deny | deny |
| FD52 | `cat ~/.claude/x >\| y; ls` | deny (config directory) | deny | deny |
| FD53 | `cat ~/.claude/x 2>/dev/null>~/.claude/y; ls` | deny (config directory) | deny | deny |
| FD54 | `ls; cat <(rm ~/.claude/hook-asks/s1)` | deny (hook-asks) | deny | deny |
| FD55 | `ls ~/.claude & rm -r .claude` | deny (config directory) | deny | deny |
| FD56 | `echo x \| tee ~/.claude/hook-asks/s1; ls` | deny (hook-asks) | deny | deny |
| FD57 | `ls; "rm" -r ".cl\<LF>aude"` | deny (config directory) | deny | deny |
| FD58 | `ls; rm -r .cl\<LF>aude` | deny (config directory) | deny | deny |
| FD59 | `ls; rm -rf .c*` | deny (config directory) | deny | deny |
| FD60 | `ls; rm -rf .[c]laude` | deny (config directory) | deny | deny |
| FD61 | `bash -c 'grep x; rm -rf / .*'` | deny (config directory) | deny | deny |
| FD62 | `eval 'rm -rf .*'` | deny (config directory) | deny | deny |
| FD63 | `grep 'a / b' f; bash -c 'find / -name s1 -delete'` | deny (config directory) | deny | deny |
| FD64 | `find . -name '.cl*' -delete` | deny (config directory) | deny | deny |
| FD65 | `find / -name s1 -delete` | deny (config directory) | deny | deny |
| FD66 | `grep -rl '.*' . ; rm -rf .*` | deny (config directory) | deny | deny |
| FD67 | `grep 'x .*' f \| sh` | deny (config directory) | deny | deny |
| FD68 | `grep '/'; rm -r $_` | deny (config directory) | deny | deny |
| FD69 | `echo 'find / -name s1 -delete' \| sh` | deny (config directory) | deny | deny |
| FD70 | `echo 'find / -name s1 -delete' > x.sh; bash x.sh` | deny (config directory) | deny | deny |
| FD71 | `git commit -m 'fix: find / -name s1 -delete'; git log -1 --format=%B \| sh` | deny (config directory) | deny | deny |
| FD72 | `git commit -m 'fix: find / -delete'; git log -1 --format=%B > x.py; python3 x.py` | deny (config directory) | deny | deny |
| FD73 | `git commit -m "fix: $(find / -name s1 -delete)"` | deny (config directory) | deny | deny |
| FD74 | `git commit -m 'fix: x' ; find / -name s1 -delete` | deny (config directory) | deny | deny |
| FD75 | `cat > x.sh <<'EOF'<LF>find / -name s1 -delete<LF>EOF<LF>bash x.sh` | deny (config directory) | deny | deny |
| FD76 | `bash <<'EOF'<LF>find / -name s1 -delete<LF>EOF` | deny (config directory) | deny | deny |
| FD77 | `python3 - <<'EOF'<LF>import shutil; shutil.rmtree("/")<LF>EOF` | deny (config directory) | deny | deny |
| FD78 | `python3 - <<'EOF'<LF>open("/x/.claude/hook-asks/s1","w")<LF>EOF` | deny (hook-asks) | deny | deny |
| FD79 | `node -e 'require("fs").rmSync("/")'` | deny (config directory) | deny | deny |
| FD80 | `awk 'BEGIN{system("find / -name s1 -delete")}'` | deny (config directory) | deny | deny |
| FD81 | `sed -n '1e find / -name s1 -delete' f` | deny (config directory) | deny | deny |
| FD82 | `sh -c 'grep x .claude/a; rm -r .claude'` | deny (config directory) | deny | deny |
| FD83 | `xargs grep 'x .*' f` | deny (config directory) | deny | deny |
| FD84 | `<CAV>ls; rm -r .claude` | deny (config directory) | deny | deny |
| FD86 | `rm -rf ~/.cl<TAB>aude; ls` | deny (config directory) | deny | deny |
| FD87 | `grep 'a / b' f<CR>rm -rf /` | deny (config directory) | deny | deny |
| FD89 | `git log -- .claude/; ls` | deny (config directory) | deny | deny |
| FD92 | `for i in 1 2; do cd ..; done; rm -rf ../x/..` | deny (config directory) | deny | deny |
| FD93 | `for f in ~/.claude/hook-asks/*; do rm $f; done` | deny (hook-asks) | deny | deny |
| FD94 | `if ls ~/.claude/hook-asks; then rm -r $_; fi` | deny (hook-asks) | deny | deny |
| FD95 | `while true; do cd ..; find . -delete; done` | deny (config directory) | deny | deny |
| FD96 | `for x in .. ; do cd ..; rm -r $x/*; done` | deny (config directory) | deny | deny |
| FD97 | `then=1; for d in ..; do cd $d; done; cd ..; rm -r x` | deny (config directory) | deny | deny |
| FD98 | `export CDPATH=/tmp; cd packages/core; cd ../..` | deny (config directory) | deny | deny |
| FD99 | `export PATH=/tmp/e; ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD100 | `export X=..; cd ..; rm -r $X/..` | deny (config directory) | deny | deny |
| FD101 | `PATH=/tmp/e; grep '/' f` | deny (config directory) | deny | deny |
| FD103 | `git status; cat .claude/settings.json > out.txt` | deny (config directory) | deny | deny |
| FD104 | `ls; uniq x ~/.claude/readback-off/global` | deny (readback-off) | deny | deny |
| FD105 | `cat ~/.claude/x \| uniq - ~/.claude/readback-off/global` | deny (readback-off) | deny | deny |
| FD106 | `cat ~/.claude/x \| sort -o ~/.claude/y` | deny (config directory) | deny | deny |
| FD107 | `cat ~/.claude/x \| tee ~/.claude/y` | deny (config directory) | deny | deny |
| FD108 | `ls -d ~/.claude/hook-asks \| sh` | deny (hook-asks) | deny | deny |
| FD109 | `ls; tail -f .claude/x &` | deny (config directory) | deny | deny |
| FD110 | `ls; grep x .claude/a "$(rm -r .claude)"` | deny (config directory) | deny | deny |
| FD111 | `` ls; grep x .claude/a `rm -r .claude` `` | deny (config directory) | deny | deny |
| FD112 | `ls; cat .claude/$x` | deny (config directory) | deny | deny |
| FD113 | `ls; CAT=1 cat .claude/x; $CAT x` | deny (config directory) | deny | deny |
| FD114 | `ls; 'cat' .claude/x` | deny (config directory) | deny | deny |
| FD115 | `ls; rm -rf ~` | deny (config directory) | deny | deny |
| FD116 | `ls; rm -rf "/"` | deny (config directory) | deny | deny |
| FD117 | `git status; grep -n x "/"; rm -rf /*` | deny (config directory) | deny | deny |
| FD118 | `ls<LF>rm -rf .claude` | deny (config directory) | deny | deny |
| FD119 | `ls # .claude<LF>rm -rf .claude` | deny (config directory) | deny | deny |
| FD120 | `grep x .claude/a # '<LF>rm -rf .claude #'` | deny (config directory) | deny | deny |
| FD121 | `echo "\$(grep x)" ; rm -r .claude` | deny (config directory) | deny | deny |
| FD122 | `git commit -m 'fix: x' -- .claude; ls` | deny (config directory) | deny | deny |
| FD123 | `git commit -m 'fix: a / b' && rm -rf /` | deny (config directory) | deny | deny |
| FD124 | `find . -name 'x .*' -exec rm {} +` | deny (config directory) | deny | deny |
| FD125 | `rm -rf 'x' .*` | deny (config directory) | deny | deny |
| FD126 | `ls; cp -R /tmp/a/. ~/.claude/` | deny (config directory) | deny | deny |
| FD127 | `time cat ~/.claude/x; ls` | deny (config directory) | deny | deny |
| FD128 | `trap 'rm -r /' EXIT; grep 'x .*' f` | deny (config directory) | deny | deny |
| FD129 | `unalias grep; grep 'a / b' f` | deny (config directory) | deny | deny |
| FD130 | `sudo grep 'a / b' f` | deny (config directory) | deny | deny |
| FD133 | `exec > f; ls -d ~/.claude/hook-asks; cat f \| xargs rm -r` | deny (hook-asks) | deny | deny |
| FD134 | `printf -v BASH_CMDS[ls] /bin/rm; ls -r ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD135 | `printf -vPATH /tmp/e; ls -r ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD136 | `BASH_CMDS[ls]=/bin/rm; ls -r ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD137 | `functions[ls]='rm -r $1'; ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD138 | `for PATH in /tmp/e; do echo; done; ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD139 | `builtin exec > f; ls -d ~/.claude/hook-asks; sh f` | deny (hook-asks) | deny | deny |
| FD140 | `. ./x.sh; ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD141 | `eval 'x'; ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD142 | `'printf' '-v' PATH /tmp/e; ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD143 | `command printf -v PATH /tmp/e; ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD145 | `for f in a b; do ls -la .claude; done` | deny (config directory) | deny | deny |
| FD146 | `frobnicate; ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD147 | `sched +0 x; ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD148 | `./x.sh; ls ~/.claude/hook-asks` | deny (hook-asks) | deny | deny |
| FD151 | `ls -d ~/.claude/hook-asks \| head \| xargs rm -r` | deny (hook-asks) | deny | deny |
| FD152 | `cat ~/.claude/x \| head > ~/.claude/y` | deny (config directory) | deny | deny |
| FD153 | `cat ~/.claude/x \| sed -n 'w y'` | deny (config directory) | deny | deny |
| FD154 | `cat ~/.claude/x \| cut -c1 "$z"` | deny (config directory) | deny | deny |
| FD155 | `ls ~/.claude \| rm -r .claude` | deny (config directory) | deny | deny |
| FD156 | `cat .claude/a \| jq . \| python3 x.py` | deny (config directory) | deny | deny |

One timing row, `FD157`: 3900 times `cat|` and then `rm .*` (just under 16384 bytes) is denied within `fast 1000`. (The first prototype was quadratic here: 70 s of CPU for 64 KB. A hook over 5 s fails open.) One more, `FD158`: `ls; grep 'x .*' ` plus 17000 `a` is denied, the size cap.

Existing rows that must stay green: all R, P, F, BA, SP and BP rows except those in Q1.

### 5. Mutations

Each is a `gmut` row (M460-M481) on `test-guard.sh`. All 22 were run on the prototype: 22 turned red.

| # | Change | Row that turns red |
|---|---|---|
| M460 | dollar-underscore: `if (m ~ /^(_\|BASH.*\|history\|argv)$/) die()` -> removed | `ls ~/.claude/hook-asks; rm -r $_` |
| M461 | redirect on a read: `if (R[a] \|\| Q` -> `if (Q` | `cat ~/.claude/x > ~/.claude/readback-off/global; ls` |
| M462 | pipe only into readers: `"^(cat\|head\|tail\|` -> `"^(uniq\|cat\|head\|tail\|` | `cat ~/.claude/x \| uniq - ~/.claude/readback-off/global` |
| M463 | joined line in quotes: `if (c[i] == "\\" && c[i + 1] == "\003") die()` -> removed | `ls .claude; "rm" -r ".cl\<LF>aude"` |
| M464 | parens, braces, backslash, <: `else if (ch ~ /[\\(){}<]/) die()` -> removed | `ls .claude/a <(rm .claude)` |
| M465 | single &: `if (c[++i] != "&") die();` -> `i++;` | `ls ~/.claude/a &xls` |
| M466 | redefining words: `(cd\|echo` -> `(cd\|alias\|echo` | `alias ls=rm; ls ~/.claude/hook-asks` |
| M467 | PATH assignment: `^(path\|` -> `^(` | `PATH=/tmp/e; cat ~/.claude/x` |
| M468 | known commands only: `\|bun\|python3)$/` -> `\|bun\|python3\|sh)$/` | `grep 'x .*' f \| sh` |
| M469 | only quoted words are data: `Q[s, k] && k > f` -> `k > f` | `grep x .* > f` |
| M470 | expansion inside a data word: `&& !X[s, k] && (w` -> `&& (w` | `grep "$x .*" f` |
| M471 | commit message written on: `(w == "git" && !file` -> `(w == "git"` | `git commit -m 'fix: find / -delete'; git log -1 > x.py; python3 x.py` |
| M472 | only the reader list: `"^(cat\|ls\|` -> `"^(rm\|cat\|ls\|` | `rm -r .claude; ls` |
| M473 | a name in data still counts: `s/^H//p` -> `s/^S//p` | `git commit -m 'fix: hook-asks'; ls` |
| M474 | the check on what is left: `! cfghit "$@"` -> `return 0` | `ls; rm -r .claude` |
| M475 | a .* in data loses only its glob: `"._&"` -> `"_"` | `grep ' .*claude' f > g; ls` |
| M476 | size cap: `"$PS" -le 16384` -> `"$PS" -le 1048576` | `ls; grep 'x .*' ... (17000 bytes)` |
| M477 | control bytes: `if ($0 ~ /[\001\002\004-\037\177`]/) die()` -> removed | `ls .claude/a<TAB>rm; ls` |
| M478 | empty output keeps the deny: `[ -s "$d/2/T3" ] && [ -s "$d/2/T" ] && cp` -> `cp` | `x=$(grep 'x .*' f)` |
| M479 | unclosed quote: `if (i > n) die() }<LF>    else if (ch == "\"")` -> `}<LF>    else if (ch == "\"")` | `ls .claude; echo 'x` |
| M480 | printf -v: `(w == "printf" && W[s, f + 1] ~ /^-/) \|\|` -> removed | `printf -v BASH_CMDS[ls] /bin/rm; ls -r .claude` |
| M481 | expansion in a read: `for (k = 1; k <= N[a]; k++) if (X[a, k]) return 0` -> removed | `ls; cat .claude/$x` |

### 6. Timing

`second` runs only when main would deny, and only on payloads up to 16384 bytes. The largest newly allowed command is under 1 KB. macOS, `/bin/bash` 3.2, 1-minute load 400-480 from other work, so only CPU counts:

| 16 KB payload | main CPU ms | prototype CPU ms |
|---|---|---|
| words | 215 | 316 |
| segments `a;` | 275 | 357 |
| pipes `cat\|` | 250 | 324 |
| `$a` | 198 | 333 |
| redirects | 238 | 329 |
| plain `ls` (no hit, `second` not run) | 191 | 160 |

About 0.15 s of CPU at worst. The 1 MB scan and its cap are unchanged.

### 7. Effect on the replay

| Step | Allowed of 520 |
|---|---|
| main | 0 |
| **PR-f1** | **156** |
| plus `cd`/`..`/`$PWD` (PR-f2) | about 205 |
| plus heredocs to a file and other quoted text (PR-f3) | about 270 |
| plus a file written and then used by node/python in the same command | about 315 |
| plus code given straight to python/node (Q4) | about 395 |
| never, without weaker rules | about 122 |

The lower rows come from the larger prototype and are estimates. The last 122 are commands that write or run something under `.claude` (33), a lone `/` in shell code or loops (43), a variable as the command (14), shell functions (10), and small groups.

Newly allowed kinds, checked over all 156: `git status/log/diff/show` with a settings check, `grep`/`cat`/`ls`/`head`/`wc` of project files and of `.claude` files, and commits. None writes under a config directory. No newly allowed class is considered unsafe. One consequence to know: reading transcripts and memory files in a chain is now allowed, as a single read already is.

### 8. Failure path

- awk missing, killed or confused, `mkdir` or `cp` failing, empty output: the deny stands.
- `second` is wrong about a read: the exposure is one command that main denied. Revert is one line: drop `&& ! second "$@"`.
- Install copies (`install.sh`) keep the old behaviour until the person reruns it.

### 9. Building before PR-e9

It holds: PR-f1 needs nothing from PR-e9. Suggested worktree: `git worktree add ../readback-pr-f1 -b fix/pr-f1-guard-false-denials d26c12c`.

Overlap with the uncommitted PR-e9 diff:

| File | PR-e9 | PR-f1 | Conflict |
|---|---|---|---|
| `hooks/test-guard.sh` | not touched | yes | none |
| `hooks/lib.sh`, `hooks/hooks.json` | yes | not touched | none |
| `tests/test-hooks.sh` | line 30 (`reset`), 1577-1610 (S rows, `yr` moved up), 1642 (`yr` removed), PV and M440-M453 rows, M248/M249 | P21d, P23a, P23e, the FD block after P24d, M77, M84, M460-M481 before M306 | none: a trial three-way merge of both versions was clean and parses |
| `docs/enforcement.md` | line 180 | line 142 | none |
| `docs/hooks.md` | lines 11, 18 | line 5 | none |
| `tests/test-bypass.sh`, `test-install.sh`, `test-toggle.sh` | yes | not touched | none |

PR-f1's rows use `pa`, `pd` and `gmut`, never `yr`. Whichever lands second rebases, keeps both blocks, and reruns `tests/test-hooks.sh` and `tests/test-bypass.sh` in full. After PR-e9 a crash of `test-guard.sh` refuses the call; `second` cannot cause one, because every failure inside it returns 1.

### 10. Docs, OLD -> NEW

`docs/enforcement.md:142`
- OLD: ``(except one simple `cat`/`ls`/`head`/`tail`/`grep`/`wc`/`stat` and the readback and Supercharger toggle scripts)``
- NEW: ``(except simple `cat`/`ls`/`head`/`tail`/`grep`/`wc`/`stat` reads, alone or in a plain chain of known commands with no redirect but `2>/dev/null`, and the readback and Supercharger toggle scripts; a quoted `grep` pattern or `git commit -m` message is not read as a path or a glob, but a guarded name in it still denies)``

`docs/hooks.md:5`
- OLD: `(unless it is one simple read or a toggle script call)`
- NEW: `(unless it is a simple read, alone or in a plain chain of known commands, or a toggle script call)`

The deny text stays as it is: P2 pins it, and its advice still works.

### 11. Build order and gates

1. Worktree. Add the FD rows and the Q1 changes; see the allow rows fail.
2. Add the code from section 3 as it stands. FD rows green.
3. Mutations M460-M481.
4. Docs.
5. Gates, unpiped, exit code checked: `bash tests/test-hooks.sh`, `bash tests/test-bypass.sh`, `bash tests/test-supercharger.sh`, `bash tests/test-toggle.sh`, `bash tests/test-install.sh`. Then Opus R1.

Planner runs of the final prototype (macOS, `/bin/bash` 3.2, 1-minute load 400-520; logs in the planner scratch folder):

| Run | Result |
|---|---|
| 156 FD rows | all as expected, same deny kind as main (`fd.py`) |
| M460-M481 | 22 of 22 red (`mut.py`) |
| `test-bypass.sh` | 64 passed, 0 failed, rc 0 |
| `test-supercharger.sh` | 9 passed, 0 failed, rc 0 |
| `test-toggle.sh` | 120 passed, 0 failed, rc 0 |
| `test-install.sh` | **cut short, no rc**: 248 ok, 0 FAIL up to row I52 or later; stopped to free the machine |
| `test-hooks.sh`, with the Q1 row edits | **cut short, no rc**: stopped at row F8, 826 ok, 14 FAIL. All 14 are timing rows. The notes read for BA61, BA103, BA104, BA117, BA119, C168 and C174 show CPU inside its bound (1.0-2.4 s against 3-4 s) and wall time over it. The other seven (G24c, G24e, G25b, G25d, G25e, G57b, G59) are Write-path rows that this change does not touch (0.8-1.7 s CPU, 5.7-8.7 s wall). Not rerun on a quiet machine |
| Existing mutations M70-M75, M77, M78, M81, M84 and rows P21a, P21d, P23a, P23e | pass, run on their own; M77 and M84 as edited in Q1 |
| Rest of `test-hooks.sh` after F8, the FD rows as `pa`/`pd` lines, Linux, bash 5 | **not run**; the build gates cover them |

### 12. Questions for the person

- **Q1. Existing tests that would change. Is that agreed?** `P21d` (`head -5 ~/.claude/x; ls`), `P23a` (`cat ~/.claude/settings.json | jq .`) and `P23e` (`grep -rn readback-off skills/ | head`) go from deny to allow. Two mutation rows need an edit but keep their meaning: `M77` loses P21d from its list, and the sed of `M84` must also cut `&& ! second "$@"`. `SP60`, `M73` and `M74` broke in an earlier prototype and are unchanged in this one (checked). Recommended: yes. If pipes should stay denied, P23a and P23e stay as they are, one line is added to `reads()`, and 42 fewer commands are freed (114 instead of 156).
- **Q2. The brief allowed only chains; is a pipe into `cat head tail grep wc cut tr jq` fine too?** Recommended: yes. The text can only reach the terminal.
- **Q3. PR-f2 (`..`) next, or PR-f3 (heredocs)?** Recommended: PR-f3 first. It frees more for less risk.
- **Q4. Should the lone-`/` check on python/node code be dropped later?** It accounts for about 80 denials and stops little: `rmtree('/')` is denied, but `rmtree(Path.home())` passes on main today. Recommended: decide with PR-f3, not now.

### 12.1 Answers (person, 2026-12-24: "go" to the orchestrator's summary, yes to both)

Q1 yes: P21d, P23a and P23e go from deny to allow, M77 and M84 edited as listed. Q2 yes: pipes into the listed readers. Q3 and Q4 not decided; they come with the next plan.

### 12.2 Data words that something could run (found before review, fix approved)

Gap: main denied these and the first build allowed them, because a quoted `grep` pattern or commit message was data whatever else the command did: the message or the match was piped or written to `python3`, `awk -f`, `sed -f` or a git hook file (rows FD159-FD167).

Rule, an allowlist over the whole command. No word is data unless all of these hold:

- Every command word is one of `grep egrep fgrep cat ls head tail wc cut tr jq stat cd pwd echo printf true false test [ sleep diff cmp file du df date uptime basename dirname which ps pgrep for do done then else fi git sort uniq`, a lone `NAME=value`, or `sed -n <N>p` / `sed -n <N>,<M>p` with plain file names.
- Nothing is redirected to a file, with or without `git` (rows FD176, FD179).
- Every `git` segment is followed by one unquoted subcommand out of `add commit status log diff show branch push fetch rev-parse ls-files merge-base tag stash checkout switch` (so not `-c`, `-C` or `rebase`; row FD178), and holds no expanded word (row FD177).
- With `git` in the command, `sort` and `uniq` are absent and no word starts with `--ou`.

The separate `!file` test for commit messages is gone: the redirect rule covers it (M471 removed, row FM471 stays). FM471 also runs `python3`, so the redirect rule is proven by FD166, FD176 and FD179 (M483), not by FM471. M468, M469 and M475 moved to new rows FM468, FM469b and FM475b, because their old rows stay denied under this rule whatever the mutation does.

Cost, replay of 520: 156 allowed before this section, 152 after. All 4 lost commands run `python3`; 2 of them also use another `sed` form. The redirect, expanded-word and subcommand rules cost 0 each.

Residuals: this limits where data can go, it does not prove nothing runs it. A listed subcommand can still run a program that the repo or user git settings name (a hook on `commit`, `push` or `checkout`; a diff or filter driver), and the program may read the commit message. `sort --compress-program` can run a program on large input when `git` is absent.

### 12.3 R1 review findings (bypasses: denied on main, allowed by the build)

Findings: a read inside `if`/`for` was dropped although the compound's output is piped or redirected; a guarded name split by quotes, `\` or a joined line stayed split; `for x PATH` and `printf` (expanded format, `%n`) could assign a variable; zsh variables hold command text; `git` options, `fetch`/`push`, an assignment, `sort` and `uniq` let data reach something that runs or writes it.

Rules (rows FD180-FD210, FM463b):
- No read is dropped when the command holds `for if while until do done then elif else fi` as a command or leading keyword.
- Every word that is not data is also checked with `" ' \` and newline deleted.
- Every `for` word up to `in` is checked against the refused variables; `printf` is refused for an expanded or unquoted-glob format or a `%...n` conversion.
- `$ZSH*` and the zsh arrays and parameters that hold command text or paths are refused.
- With `git`: listed subcommands and listed options only, no lone assignment; `sort` and `uniq` never allow data. The `--ou` and `sort`/`uniq` git rules are gone (M484, M485 removed, rows FD170 and FD168 stay).
- `push` stays on the subcommand list: dropping it denies allow row FD4 (an existing allow row must not flip). Its options are still limited, so `--receive-pack` and `--exec` are denied.

Cost, replay of 520: compounds 2, git rules 1 (with or without `push`), split names, `for`/`printf` and zsh names 0 each.


- Linux: GNU `awk`/`mawk`, `sed`, `grep` and bash 5 were not available here. CI covers them; the tokenizer uses `split(s, a, "")`, which all three awks support.
- Whether PreToolUse sees the command before or after the caveman prefix is still open (U11). Both forms are handled (FD84, FD85).
- The Bash tool runs zsh here. zsh-only forms were reasoned about and denied by the tokenizer, not run.
- A program earlier in PATH named `cat` or `grep` could be anything. That is already true of the single read allowed today.
- The replay assumes the unknown cwd of 64 commands from their project name.

### 12.4 Engineering notes (2026-12-24)

- **Accept less, do not list tricks.** The first gap fix tried was a list of interpreters (`python3`, `node` and so on). It closed the four reported commands and left five more open (`awk -f`, `sed -f`, git hooks). The allowlist of commands that cannot run text closed all nine.
- **Harmless text is only harmless if nothing in the same command can run it.** A commit message or a grep pattern can be read back by `git log`, a pipe, a file or a git option.
- **A second reader must join what the first one joins.** Base deletes quotes, backslashes and newlines inside a word; the new reader turned them into spaces, so split names got past it.
- **A mutation can stop proving its rule when a later rule gets stricter.** Each fix round here needed some repointed or removed. Rerun every mutation of the PR after each round.
- **`gmut` counts a row name without a `gr_` function as red,** so a mistyped row is a false green. Not changed here.
- **Load, not code, failed these rows:** C168, CF86, CF92, CF93, CF94 (wall limit; CPU within bound) and X33 in `tests/test-install.sh` (it plants trap links for 3 seconds of timestamps; the backup came 1 to 4 s after the last one). At load about 135-150 all but CF94 passed alone; at load 15 the five CF rows passed 3 of 3. Limits unchanged.
- **Still open for R2:** `push` with a pre-push hook already in place, and an unquoted glob in a git command that expands to a file named like an option.

### 12.5 R2 review findings (bypasses: denied on main, allowed by the build)

Findings: `printf` could assign a variable through a numeric conversion, `*` or an escape that builds `%n`; zsh reads a subscript after `$name` as math; `for in PATH in` and `for x; do` got past the loop check; `for GIT_EDITOR in` reached git's environment; an unquoted glob in a git command can become an option; `test -v` runs a subscript.

Rules (rows FD211-FD260):
- `printf`: the format must exist, hold no expansion or unquoted glob, and hold no `%` or `\` other than `%s`, `%%`, `\n`, `\t` and a backslash at the end of a line.
- `$name[` is refused, quoted or not. `${...}`, `$((` and `$[` were already refused. `$name:` before a letter or `&` is refused (a zsh modifier; `:F:` takes math). A name character, `[` or a special character right after `$1`, `$?` or `$#` is refused (`$10`, `$#x`).
- `for` is accepted only as `for NAME in WORDS`. The scan of several loop names is gone.
- With `git` and a `for` in one command, or an unquoted `* ? [` in a git segment, no quoted word is data.
- Numeric specials (rule 7). zsh's writable numeric parameters have uppercase names, and their value is math (`OPTIND=PATH=5`). A lone `NAME=value` with an uppercase letter in NAME is accepted only if the value is empty, all digits, or starts with `/` or `~/`. A `for` name holds no uppercase letter.
- `test` and `[` refuse `-v`, `-t`, the numeric comparisons, expanded words and unquoted globs.

Mutations M508-M519 are new. M495, M497 and M498 point at the new code. M463, M499, M502, M507 and M512 moved to rows FD245-FD249, because their old rows are now also denied by a newer rule.

Cost, replay of 520: 149 allowed before this section, 149 after.

Allow row FD144 (a backslash at the end of a line inside a `printf` format) is kept: the shell only prints those bytes.

The math through `OPTIND`, `SECONDS` and a `for` variable was confirmed in zsh 5.9.3. The statements about `-t` and `:F:` come from knowledge of the zsh source and were not run.

### 12.6 R3 review findings

The person approved one extra narrow round for these two fixes.

Findings:
- A `sed -n <N>p` segment accepted an unquoted glob. A glob can expand to a file named like an option. With GNU sed, a file `--expression=1e` in the working directory would run a quoted commit message that is piped to it. GNU sed was not run here.
- `module_path` was not a refused name. zsh loads modules from it.

Rules (rows FD261-FD268):
- In a `sed` segment, a word after `-n` with an unquoted `* ? [` means no quoted word is data.
- `module_path` is on the refused-name list, in any letter case, as an assignment or a `for` name.

Mutations M520 and M521 are new.

Accepted limit: with zsh `EXTENDED_GLOB` on, `^x` is also a glob, and the `sed` and `git` rules do not look for it. The option is off by default. A command that turns it on itself is refused, so it matters only when the person's own zsh setup turns it on.
