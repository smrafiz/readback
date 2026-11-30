#!/usr/bin/env bash
# Tests for scripts/readback-tier.sh. One temp git repo per row. A "mut" row edits a copy of the
# script to drop one rule and passes only when the matching row then fails.
set -u
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/readback-tier-test.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
BASH_BIN=${BASH:-bash}
REAL=$ROOT/scripts/readback-tier.sh
SCRIPT=$REAL
NL='
'
mkdir -p "$T/home"
export HOME=$T/home GIT_CONFIG_NOSYSTEM=1 # no user hooks, aliases or colour settings

ok() { PASS=$((PASS+1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL $1"; }
row() { name=$1; shift; if "$@"; then ok "$name"; else bad "$name"; fi; }
# mut NAME SED_EXPR ROW_FN [ARGS] : the row must fail once the rule is cut out of the script
mut() {
  name=$1; expr=$2; shift 2
  sed "$expr" "$REAL" > "$T/mut.sh"
  if cmp -s "$REAL" "$T/mut.sh"; then bad "$name (sed changed nothing)"; return; fi
  SCRIPT=$T/mut.sh
  if "$@"; then bad "$name (row still passes without the rule)"; else ok "$name"; fi
  SCRIPT=$REAL
}

GIT() { git -C "$R" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
w() { mkdir -p "$R/$(dirname -- "$1")"; printf '%s\n' "$2" > "$R/$1"; }
ap() { printf '%s\n' "$2" >> "$R/$1"; }
DEFCELL='T2: `auth/**`, `payments/**`; T0: `docs/**`, `tests/**`, `copy/**`; else T1'
NR=0
# mk : repo with main (map + base files) and feat one empty commit ahead; set CELL, CUST, MAPRAW, NOMAP, MAPFILE, CRLF first
mk() {
  NR=$((NR+1)); R=$T/r$NR; mkdir -p "$R"
  GIT init -q; GIT symbolic-ref HEAD refs/heads/main
  w src/a.js 'const a = 1;'; w docs/a.md "doc${NL}def test_x():"; w tests/a_test.js "it('a', f);${NL}expect(1);"
  w auth/login.js x; w copy/c.txt hi; : > "$R/tests/empty.txt"
  mf=$R/${MAPFILE:-READBACK.md}
  if [ -n "${MAPRAW:-}" ]; then printf '%s' "$MAPRAW" > "$mf"
  elif [ -z "${NOMAP:-}" ]; then
    printf '| Item | Your value | Example |\n|---|---|---|\n| Tier map | %s | %s |\n| Escalation triggers | %s | x |\n' \
      "${CELL-$DEFCELL}" "$DEFCELL" "${CUST:-}" > "$mf"
  fi
  if [ -n "${CRLF:-}" ]; then awk '{printf "%s\r\n", $0}' "$mf" > "$mf.x" && mv "$mf.x" "$mf"; fi
  [ -z "${PRE:-}" ] || "$PRE" # extra base content (a symlink, ...)
  GIT add -A; GIT commit -qm base; GIT checkout -q -b feat
  [ -n "${NOEMPTY:-}" ] || GIT commit -q --allow-empty -m e # a commit ahead of main; NOEMPTY=1 leaves HEAD == main
  unset CELL CUST MAPRAW NOMAP MAPFILE CRLF NOEMPTY PRE
}
ch() { GIT add -A; GIT commit -qm c; }
# run ARGS : OUT, ERR, RC from the script inside $R
run() { OUT=$(cd "$R" && "$BASH_BIN" "$SCRIPT" "$@" 2>"$T/err"); RC=$?; ERR=$(cat "$T/err"); }
tier_is() { [ "$RC" = 0 ] && [ "${OUT%%"$NL"*}" = "## Tier: $1" ]; }
fails() { [ "$RC" != 0 ] && [ -z "$OUT" ] && case $ERR in *"$1"*) true ;; *) false ;; esac; }
has() { case $OUT in *"$1"*) true ;; *) false ;; esac; }
line() { printf '%s\n' "$OUT" | grep -qxF -- "$1"; }

# ---- tier by path
r_path() { mk; ap "$1" new; run main; tier_is "$2"; }
row "docs-only diff is T0" r_path docs/a.md T0
row "src file is T1" r_path src/a.js T1
row "auth path from the map is T2" r_path auth/login.js T2
mut "auth path row needs the map tier" 's/RULE_T\[\$NR\]=\$t/RULE_T[$NR]=0/' r_path auth/login.js T2

# ---- triggers raise T1 to T2 (each with its rule cut out)
r_trig() { mk; ap src/a.js "$1"; run main; tier_is T2; }
row "regex raises T1 to T2" r_trig 'const r = new RegExp(x);'
mut "regex rule" 's/new RegExp/new ZZZ/' r_trig 'const r = new RegExp(x);'
row "timeout raises T1 to T2" r_trig 'let d = deadline;'
mut "timeout rule" 's/timeout|deadline|/timeout|/' r_trig 'let d = deadline;'
row "exemption raises T1 to T2" r_trig 'x = 1  # noqa'
mut "exemption rule" 's/|noqa|/|/' r_trig 'x = 1  # noqa'
row "concurrency raises T1 to T2" r_trig 'await f();'
mut "concurrency rule" 's/|await|/|/' r_trig 'await f();'
row "shared state raises T1 to T2" r_trig 'static mut X: u32 = 0;'
mut "shared-state rule" 's/|static mut|/|/' r_trig 'static mut X: u32 = 0;'
r_pp() { mk; ap src/a.js '++i; new RegExp(x)'; run main; tier_is T2; }
row "added line starting with ++ is still scanned" r_pp
mut "++ line: old '+[^+]' filter misses it" 's#/^\\+/   { l#/^\\+[^+]/ { l#' r_pp
r_loc() { mk; ap src/a.js 'new RegExp(x)'; run main; line "  regex src/a.js:2"; }
row "trigger reports file:line" r_loc

# ---- tests deleted, skipped or weakened
r_skip() { mk; ap tests/a_test.js "it.skip('b', f);"; run main; tier_is T1 && has "skipped-test tests/a_test.js:3"; }
row "skip marker under a T0 path is T1" r_skip
mut "skip marker rule" 's/skip\\(|/zip\\(|/' r_skip
r_exit() { mk; ap tests/a_test.js 'sys.exit(1)'; run main; tier_is T0; }
row "exit( is not a skip marker" r_exit
r_weak() { mk; w tests/a_test.js "it('a', f);"; run main; tier_is T1 && has "test-lines-removed tests/a_test.js:2"; }
row "weakened test (a removed line) is T1" r_weak
mut "removed-line rule" 's#-s "\$W/r" \]#-s "$W/zz" ]#' r_weak
r_deltest() { mk; GIT rm -q tests/empty.txt; run main; tier_is T1; }
row "deleted test file under a T0 path is T1" r_deltest
mut "deleted-file rule" 's/"\$st" = D \]/"$st" = Z ]/' r_deltest
r_delpat() { mk; w docs/a.md doc; run main; tier_is T1 && has "deleted-test docs/a.md"; }
row "deleted test definition is T1 even in a docs file" r_delpat
mut "deleted-test rule" 's/def test_|/def zzz_|/' r_delpat
r_newtest() { mk; w tests/b_test.js "it('b', f);"; run main; tier_is T0; }
row "a new test file alone stays T0" r_newtest

# ---- S3: triggers under test and docs paths are reported, not raised
r_s3() { mk; ap docs/a.md 'allowlist notes'; ap tests/a_test.js 'static mut X'; run main; tier_is T0 && has "exemption docs/a.md:3 (test/docs path"; }
row "trigger in docs and test paths is reported, tier stays T0" r_s3
mut "S3 exemption" 's/\[ \$ist = 1 \] || \[ \$isd = 1 \]/[ 1 = 2 ]/' r_s3
r_s3b() { mk; ap copy/c.txt 'new RegExp(x)'; run main; tier_is T2; }
row "trigger in a T0 path that is not tests or docs is T2" r_s3b

# ---- untracked, renames, deletions
r_unt() { mk; w src/new.js 'new RegExp(x)'; run main; tier_is T2 && line "  src/new.js -> T2"; }
row "untracked file counts and is scanned" r_unt
mut "untracked scan" 's/add_file "\$p" N/: "$p" N/' r_unt
r_unt2() { mk; w src/new.js 'plain'; run main; tier_is T1 && line "  src/new.js -> T1"; }
row "untracked plain file is listed as T1" r_unt2
r_ren() { mk; GIT mv auth/login.js copy/login.js; run main; tier_is T2 && line "  auth/login.js -> T2"; }
row "rename out of T2 keeps T2" r_ren
mut "rename rule" 's/--no-renames --no-ext-diff "\$BASE" >/--find-renames --no-ext-diff "$BASE" >/' r_ren
r_del2() { mk; GIT rm -q auth/login.js; run main; tier_is T2; }
row "deleted T2 file is T2" r_del2

# ---- paths with spaces and non-ASCII, in the file and in the map glob
r_sp() { CELL='T2: `my dir/**`, `é ü/**`; else T1'; mk; w 'my dir/a b.js' x; w 'é ü/ñ.js' x; w 'other/é.js' 'new RegExp(x)'
  run main; tier_is T2 && line "  my dir/a b.js -> T2" && line "  é ü/ñ.js -> T2" && line "  other/é.js -> T2" && has "regex other/é.js:1"; }
row "spaces and non-ASCII in file and map glob" r_sp

# ---- glob dialect
r_g1() { CELL='T2: `src/*.js`; else T1'; mk; w src/x.js a; w src/deep/x.js a; w xsrc/a.js a
  run main; line "  src/x.js -> T2" && line "  src/deep/x.js -> T1" && line "  xsrc/a.js -> T1"; }
row "* stays inside one segment and the glob is anchored" r_g1
r_g2() { CELL='T2: `src/**`, `lib/`; else T1'; mk; w src/a/b/c.js a; w lib/x/y.c a; w other/z a
  run main; line "  src/a/b/c.js -> T2" && line "  lib/x/y.c -> T2" && line "  other/z -> T1"; }
row "** is any depth and a trailing / is a prefix" r_g2
r_g3() { CELL='T2: `**/secret/**`; else T1'; mk; w secret/k a; w a/b/secret/k a; w a/b/notsecret/k a
  run main; line "  secret/k -> T2" && line "  a/b/secret/k -> T2" && line "  a/b/notsecret/k -> T1"; }
row "**/ matches zero or more directories" r_g3
r_g4() { CELL='T2: `a+b/**`, `config.js`; else T1'; mk; w aab/x a; w a+b/x a; w configxjs a; w config.js a
  run main; line "  aab/x -> T1" && line "  a+b/x -> T2" && line "  configxjs -> T1" && line "  config.js -> T2"; }
row "regex characters in a glob are literal" r_g4
r_ov() { CELL="$1"; mk; w docs/secret/k a; w docs/open/k a; run main
  line "  docs/secret/k -> T2" && line "  docs/open/k -> T0" && tier_is T2; }
row "overlap: highest tier wins (T0 listed last)" r_ov 'T2: `docs/secret/**`; T0: `docs/**`; else T1'
row "overlap: highest tier wins (T0 listed first)" r_ov 'T0: `docs/**`; T2: `docs/secret/**`; else T1'
mut "overlap rule" 's/-gt "\$mt0"/-ge 0/' r_ov 'T2: `docs/secret/**`; T0: `docs/**`; else T1'

# ---- the map: strict format, never guessed
r_bad() { CELL=$1; mk; w auth/login.js y; run main; fails "strict form"; }
row "map without backticks is unparsable" r_bad 'T2: auth/**; else T1'
row "map with T3 is unparsable" r_bad 'T3: `auth/**`; else T1'
row "map without else is unparsable" r_bad 'T2: `auth/**`; T0: `docs/**`'
row "map with a trailing note is unparsable" r_bad 'T2: `auth/**`; else T1 (folders: package.json:1)'
row "map with a dangling comma is unparsable" r_bad 'T2: `auth/**`, ; else T1'
row "map with two else is unparsable" r_bad 'T2: `auth/**`; else T1; else T0'
row "map with an absolute glob is unparsable" r_bad 'T2: `/auth/**`; else T1'
r_init() { MAPRAW='| Item | Your value | Source |
|---|---|---|
| Tier map | T2: `auth/**`, `.github/**`; T0: `docs/**`; else T1 | package.json:1 |
'; mk; w auth/login.js y; run main; tier_is T2; }
row "init-format map (Source column) parses and tiers T2" r_init
r_empty() { CELL=''; mk; w src/a.js y; run main; fails "empty"; }
row "empty Tier map cell is an error, not the Example column" r_empty
r_crlf() { CRLF=1; mk; w auth/login.js y; run main; tier_is T2; }
row "CRLF map still gives T2" r_crlf
r_nomap() { NOMAP=1; mk; w src/a.js y; run main; fails "templates/PROJECT.md" && fails "AGENTS.md"; }
row "no map anywhere: error names the template and where it looked" r_nomap
r_claude() { MAPFILE=CLAUDE.md; mk; w auth/login.js y; run main; tier_is T2; }
row "map in CLAUDE.md is read" r_claude
r_else0() { CELL='T2: `auth/**`; else T0'; mk; w src/a.js y; run main; tier_is T0 && case $ERR in *"else T0"*) true ;; *) false ;; esac; }
row "else T0 is allowed with a warning" r_else0

# ---- doubt: no tier, a reason
r_empty_diff() { mk; run main; fails "empty diff"; }
row "empty diff is an error" r_empty_diff
r_head() { NOEMPTY=1 mk; w src/a.js y; run main && tier_is T1 && run HEAD && tier_is T1; }
row "base == HEAD with uncommitted edits is valid" r_head
r_head0() { NOEMPTY=1 mk; run main; fails "empty diff"; }
row "base == HEAD and nothing changed is an error" r_head0
r_ref() { mk; w src/a.js y; run nosuchref; fails "target not found"; }
row "missing ref is an error" r_ref
r_notarget() { mk; w src/a.js y; run; fails "no target"; }
row "no upstream and no origin is an error" r_notarget
r_shallow() { mk; w src/a.js y; ch; git clone -q --depth 1 --no-single-branch "file://$R" "$T/sh$NR" 2>/dev/null; R=$T/sh$NR; run origin/main; fails "shallow"; }
row "shallow clone is an error" r_shallow
mut "shallow check" 's/^\[ ! -f "\$(git rev-parse --git-path shallow)" \] ||/true ||/' r_shallow
r_orphan() { mk; GIT checkout -q --orphan o; w x y; ch; run main; fails "no merge-base"; }
row "no merge-base is an error" r_orphan
r_sub() { mk; GIT update-index --add --cacheinfo "160000,$(GIT rev-parse HEAD),sub"; GIT commit -qm c; run main; fails "submodule"; }
row "submodule path is an error" r_sub
mut "submodule check" 's/\*160000\*/*160001*/' r_sub
r_nested() { mk; mkdir "$R/inner"; git -C "$R/inner" init -q; w inner/f x; run main; fails "untracked directory"; }
row "untracked nested repository is an error" r_nested

# ---- default target
r_origin() { mk; w auth/login.js y; ch; GIT checkout -q main; git clone -q -b feat "file://$R" "$T/cl$NR" 2>/dev/null; R=$T/cl$NR; run; tier_is T2; }
row "default target skips the branch's own remote copy: pushed commits count" r_origin
mut "origin default first" 's|for c in refs/remotes/origin/HEAD refs/remotes/origin/main refs/remotes/origin/master; do|for c in none; do|' r_origin
# the branch tracks a differently named remote branch: the pushed commit must still count
r_m2() { mk; w auth/login.js y; ch; GIT checkout -q main; git clone -q -b feat "file://$R" "$T/cl$NR" 2>/dev/null; R=$T/cl$NR
  git -C "$R" push -q -u origin feat:my-feat 2>/dev/null; run; tier_is T2; }
row "push -u origin feat:my-feat does not hide pushed commits" r_m2
mut "origin default first (renamed upstream)" 's|for c in refs/remotes/origin/HEAD refs/remotes/origin/main refs/remotes/origin/master; do|for c in none; do|' r_m2

# ---- --min, custom triggers, probes, output
r_min() { mk; w src/a.js y; run --min T2 main; tier_is T2 && has "--min T2 applied"; }
row "--min raises and says so" r_min
mut "--min rule" 's/\[ \$MIN -gt \$OVERALL \]/[ 1 = 2 ]/' r_min
r_min0() { mk; w src/a.js y; run --min T0 main; tier_is T1; }
row "--min never lowers" r_min0
r_min3() { mk; w src/a.js y; run --min T3 main; fails "--min"; }
row "--min T3 is rejected" r_min3
r_cust() { CUST='check money rounding'; mk; w src/a.js y; run main; tier_is T1 && has "custom triggers, apply them by reading the diff: check money rounding"; }
row "custom Escalation triggers row is printed, defaults stay a floor" r_cust
mut "custom triggers print" 's/\[ -z "\$CUSTOM" \] ||/true ||/' r_cust
r_probe() { mk; w "$1" "$2"; run main; has "Probe lists: $3"; }
row "probe: error-path" r_probe src/a.js 'trap cleanup EXIT' error-path
row "probe: async" r_probe src/a.js 'await f();' async
row "probe: wiring (new folder)" r_probe newdir/x.js y wiring
row "probe: wiring (routes file)" r_probe src/routes.ts y wiring
row "probe: test-integrity" r_probe tests/a_test.js "it('a', f);" test-integrity
r_golden() { mk; ap src/a.js 'const b = 2;'; run main
  want="## Tier: T1${NL}Base: $(GIT rev-parse main)${NL}Files:${NL}  src/a.js -> T1${NL}Escalations: none${NL}Probe lists: none${NL}Process: gates, then one readback-review${NL}Grep cannot see input loops or state machines: read the diff for them."
  [ "$OUT" = "$want" ]; }
row "output matches the documented block, plus the fixed last line" r_golden
r_t2proc() { mk; w auth/login.js y; run main; has "Process: readback-plan, gates, reviews as capped in readback-triage"; }
row "T2 process line" r_t2proc

# ---- review R1
tbl() { printf '| Item | Your value | Example |\n|---|---|---|\n| Tier map | %s | x |\n' "$1"; }
# M1: the map comes from the base; a diff or an untracked file cannot lower its own tier
r_m1b() { mk; tbl 'T0: `auth/**`; else T0' > "$R/READBACK.md"; w auth/login.js y; ch; run main; tier_is T2; }
row "diff that rewrites the map to T0 keeps the base tier" r_m1b
mut "base map is used" 's/ft=\$E0; \[ \$mt0 -ge 0 \] && ft=\$mt0/ft=0/' r_m1b
r_m1c() { MAPFILE=CLAUDE.md mk; tbl 'T0: `**`; else T0' > "$R/READBACK.md"; w auth/login.js y; run main; tier_is T2; }
row "untracked READBACK.md with T0: ** cannot lower the base tier" r_m1c
r_m1d() { NOMAP=1 mk; tbl 'T2: `auth/**`; else T1' > "$R/READBACK.md"; w src/a.js y; run main; fails "no Tier map at the base"; }
row "no map at the base is an error even if the work tree has one" r_m1d
# M5: one map row, outside any fence or comment
r_m5a() { MAPRAW="$(tbl 'T2: `auth/**`; else T1')${NL}| Tier map | T0: \`**\`; else T0 | dup |${NL}"; mk; w auth/login.js y; run main; fails "more than one"; }
row "two Tier map rows is an error" r_m5a
mut "ambiguous map check" 's/if (rows > 1 || bad) exit 4/if (0) exit 4/' r_m5a
r_m5b() { MAPRAW="# Notes${NL}\`\`\`${NL}| Tier map | T0: \`**\`; else T0 | demo |${NL}\`\`\`${NL}"; mk; w auth/login.js y; run main; fails "code fence"; }
row "Tier map row inside a code fence is an error" r_m5b
r_m5c() { MAPRAW="<!--${NL}| Tier map | T0: \`**\`; else T0 | old |${NL}-->${NL}$(tbl 'T2: `auth/**`; else T1')${NL}"; mk; w auth/login.js y; run main; fails "HTML comment"; }
row "Tier map row inside an HTML comment is an error" r_m5c
# M3: -diff attribute and NUL bytes must not hide a trigger
r_m3a() { mk; w .gitattributes '*.js -diff'; w src/a.js 'new RegExp(x)'; ch; run main; tier_is T2; }
row "-diff attribute does not hide a trigger" r_m3a
mut "git diff -a" 's/ diff -a / diff /g;s/ diff --cached -a / diff --cached /g' r_m3a
r_m3b() { mk; printf 'x\0new RegExp(y)\n' > "$R/src/n.js"; run main; tier_is T2; }
row "untracked file with a NUL byte is still scanned" r_m3b
mut "git diff -a (untracked)" 's/ diff -a / diff /g' r_m3b
# M4: the test and docs name lists, exactly
r_m4() { mk; w "$1" 'new RegExp(x)'; run main; tier_is T2; }
row "src/READMEParser.js is not docs" r_m4 src/READMEParser.js
row "src/doc/x.js is not docs" r_m4 src/doc/x.js
row "src/docs/x.js is not docs (docs/ is root only)" r_m4 src/docs/x.js
row "lib/specs/parse.js is not a test path" r_m4 lib/specs/parse.js
row "src/test/Server.js is not a test path" r_m4 src/test/Server.js
row "src/Tests/x.js is not a test path" r_m4 src/Tests/x.js
row "src/FooTests.js is not a test path" r_m4 src/FooTests.js
row "src/README.ts is not docs" r_m4 src/README.ts
row "src/LICENSE.py is not docs" r_m4 src/LICENSE.py
row "README.TXT is not docs (case-sensitive)" r_m4 src/README.TXT
row "LICENSE-MIT is not docs" r_m4 src/LICENSE-MIT
mut "docs name takes only .txt" 's/(\\.txt)?\$|/(\\.[^\/]*)?$|/' r_m4 src/README.ts
r_m4p() { mk; w "$1" 'new RegExp(x)'; run main; [ "$RC" = 0 ] && ! tier_is T2 && has "(test/docs path"; }
row "lib/a.test.js is a test path: reported, not raised" r_m4p lib/a.test.js
row "lib/FooTest.java is a test path" r_m4p lib/FooTest.java
row "lib/test_a.py is a test path" r_m4p lib/test_a.py
row "CHANGELOG is docs" r_m4p CHANGELOG
row "docs/x.js at the root is docs" r_m4p docs/x.js
row "LICENSE.txt is docs" r_m4p LICENSE.txt
row "README is docs" r_m4p README
# S1: staged content counts after the work tree is put back
r_s1() { mk; w src/a.js 'new RegExp(x)'; GIT add src/a.js; w src/a.js 'const a = 1;'; run main; tier_is T2; }
row "staged trigger counts when the work tree was reverted" r_s1
mut "staged scan" 's/diff --cached -a /diff -a /' r_s1
# S3: the installed script is where the skills look
r_inst() { I=$T/inst$NR; NR=$((NR+1)); mkdir -p "$I/h"
  HOME=$I/h CLAUDE_CONFIG_DIR=$I/c "$BASH_BIN" "$ROOT/install.sh" --user --agents >/dev/null 2>&1
  cmp -s "$REAL" "$I/c/scripts/readback-tier.sh" && cmp -s "$REAL" "$I/h/.agents/scripts/readback-tier.sh" &&
  grep -qF '.claude}/scripts/' "$ROOT/skills/readback/SKILL.md" && grep -q '~/.agents/scripts' "$ROOT/skills/readback/SKILL.md" &&
  mk && w src/a.js y && SCRIPT=$I/c/scripts/readback-tier.sh && run main && tier_is T1; }
row "--user install puts the script where the skill looks, and it runs" r_inst
SCRIPT=$REAL
# S4: a git diff error on an untracked path is doubt
r_s4() { mk; mkdir "$R/real"; echo x > "$R/real/f"; ln -s real "$R/lnk"; GIT add real; run main; fails "git diff failed"; }
row "untracked symlink to a directory is an error" r_s4
mut "untracked diff error check" "s/! grep -qE '(error|fatal):'/! grep -qE 'ZZZ'/" r_s4
# S5 / M-rows for rules that had no failing row
r_gl() { mk; mkdir "$R/sub"; git -C "$R/sub" init -q; git -C "$R/sub" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q --allow-empty -m s; GIT add sub 2>/dev/null; run main; fails "submodule"; }
row "staged nested repository (gitlink) is an error" r_gl
mut "gitlink check" 's/case "\$1 \$2" in \*160000\*/case "$1 $2" in *160001*/' r_gl
mut "gitlink check (committed)" 's/case "\$1 \$2" in \*160000\*/case "$1 $2" in *160001*/' r_sub
r_crmid() { CR=$(printf '\r'); CELL="T2: \`auth/*${CR}*\`; else T1"; mk; w auth/login.js y; run main; tier_is T2; }
row "CR inside the map cell is stripped" r_crmid
mut "CR strip" "s|tr -d '\\\\r' < |cat < |" r_crmid
r_cpf() { mk; w copy/c.txt x; run main; tier_is T1 && has "test-lines-removed copy/c.txt:1"; }
row "removed line under a T0 glob that is not docs is T1" r_cpf
mut "T0-glob test floor" 's/\[ \$m0 = 1 \] && \[ \$isd = 0 \] && istf=1/:/' r_cpf
r_ctl() { mk; w "$1" x; run main; fails "control character"; }
row "newline in a path is an error" r_ctl "a
b"
row "CR in a path is an error" r_ctl "a$(printf '\r')b"
row "tab in a path is an error" r_ctl "a$(printf '\t')b"
mut "control character check" 's/\*\[\[:cntrl:\]\]\*/*ZZZ*/' r_ctl "a
b"
# C1: a glob that matches nothing is worth a warning
r_warn() { CELL='T2: `nothere/**`; else T1'; mk; w src/a.js y; run main; tier_is T1 && case $ERR in *"glob 'nothere/**' matches no tracked file"*) true ;; *) false ;; esac; }
row "glob matching no tracked file warns" r_warn

# ---- review R2
# a remote-tracking upstream is not trusted: the default branch is `trunk` and the branch was pushed as feat:my-feat
r_p5() { mk; GIT branch -m main trunk; git clone -q --bare "file://$R" "$T/b$NR.git" 2>/dev/null
  C=$T/c$NR; mkdir "$C"; git -C "$C" init -q; git -C "$C" remote add origin "$T/b$NR.git"; git -C "$C" fetch -q origin 2>/dev/null
  git -C "$C" checkout -q -b feat origin/feat; git -C "$C" remote set-head origin -d >/dev/null 2>&1; R=$C; w auth/login.js y; ch; git -C "$C" push -q -u origin feat:my-feat 2>/dev/null
  run; fails "Pass one" && run origin/trunk && tier_is T2; }
row "remote-tracking upstream with no origin default is an error, not a guess" r_p5
mut "local-branch upstream only" 's|case \$upfull in refs/heads/\*)|case $upfull in *)|' r_p5
# origin/HEAD is develop and a stale origin/main exists: the base is develop
r_dev() { mk; w auth/login.js y; ch; GIT branch develop; w src/a.js z; ch; GIT checkout -q develop
  git clone -q -b feat "file://$R" "$T/cl$NR" 2>/dev/null; R=$T/cl$NR; run; tier_is T1; }
row "origin/HEAD (develop) wins over a stale origin/main" r_dev
mut "origin/HEAD first" 's|for c in refs/remotes/origin/HEAD refs/remotes/origin/main|for c in refs/remotes/origin/main|' r_dev
# the base map is a symlink: a rewritten target must not stand in for it
pre_sym() { tbl 'T2: `auth/**`; else T1' > "$R/TIERS.md"; ln -s TIERS.md "$R/READBACK.md"; }
r_sym() { MAPFILE=CLAUDE.md; MAPRAW="$(tbl 'T0: `**`; else T0')${NL}"; PRE=pre_sym; mk
  tbl 'T0: `**`; else T0' > "$R/TIERS.md"; w auth/login.js y; ch; run main; fails "symlink"; }
row "map committed as a symlink is an error" r_sym
mut "symlink check" 's/ = 120000 \]/ = 999999 ]/' r_sym
# comments and fences
r_cE() { MAPRAW="<!-- a --> <!--${NL}$(tbl 'T0: `**`; else T0')${NL}-->${NL}"; mk; w auth/login.js y; run main; fails "HTML comment"; }
row "comment reopened on the closing line still hides the row" r_cE
mut "comment markers in order" 's/s=substr(s, i+3); incom=0/s=""; incom=0/' r_cE
r_cF() { MAPRAW="~~~${NL}\`\`\`${NL}$(tbl 'T0: `**`; else T0')${NL}~~~${NL}"; mk; w auth/login.js y; run main; fails "code fence"; }
row "a fence closes only on its own marker" r_cF
mut "fence marker match" 's/c == fc \&\& l >= fl/l >= fl/' r_cF
r_cG() { MAPRAW="HTML comments start with \`<!--\`.${NL}$(tbl 'T2: `auth/**`; else T1')${NL}"; mk; w auth/login.js y; run main; tier_is T2; }
row "<!-- in a backtick span before the table is prose" r_cG
# the custom trigger row is compared on its own
r_q() { mk; sed 's/^| Escalation triggers |  |/| Escalation triggers | money rounding |/' "$R/READBACK.md" > "$R/x.tmp" && mv "$R/x.tmp" "$R/READBACK.md"; w src/a.js y; run main
  tier_is T1 && has "custom triggers, apply them by reading the diff: (work tree: money rounding)"; }
row "custom triggers added only in the work tree are printed" r_q
mut "custom triggers compared on their own" 's/CUSTOM="\${CUSTOM:+\$CUSTOM }(work tree: \$CUS)"/:/' r_q
# a work-tree map that is stricter wins
r_wt2() { mk; tbl 'T2: `src/**`; else T1' > "$R/READBACK.md"; w src/a.js y; run main; tier_is T2; }
row "work-tree map adding T2: src/** raises src/a.js" r_wt2
mut "work-tree map stricter result" 's/\[ \$ft1 -gt \$ft \] && ft=\$ft1/:/' r_wt2
mut "work-tree map is read" 's/if read_map work;/if false;/' r_wt2
# diff-looking content lines, and a path that looks like a trigger, across committed, staged and work-tree changes
r_d1() { mk; ap src/a.js 'diff --git a/x b/x'; ch; ap src/a.js '@@ -1 +1 @@ new RegExp(x)'; GIT add src/a.js; ap src/a.js 'await q'
  run main; tier_is T2 && has "regex src/a.js:3" && has "concurrency src/a.js:4"; }
row "content lines that look like diff headers are scanned" r_d1
r_d2() { mk; w 'src/new RegExp.js' a; GIT add -A; ap 'src/new RegExp.js' b; run main; tier_is T1 && ! has "regex"; }
row "a file name that looks like a trigger is not a hit (staged and work tree differ)" r_d2
mut "diff header resets the hunk state" 's|/^diff / { h=0; next }|/^diff / { next }|' r_d2
r_dup() { mk; ap src/a.js 'new RegExp(x)'; ch; ap src/a.js x; GIT add src/a.js; ap src/a.js y; run main
  [ "$(printf '%s\n' "$OUT" | grep -cxF '  regex src/a.js:2')" = 1 ]; }
row "the same hit from the staged and work-tree diffs is listed once" r_dup
mut "escalation de-duplication" "s/ | awk '!seen\\[\$0\\]++'//" r_dup

# ---- review R3 (one waived round)
# full refs: a tag cannot shadow the upstream branch or origin/<default>
up_local() { git -C "$R" config branch.feat.remote .; git -C "$R" config branch.feat.merge refs/heads/main; }
r_up() { mk; w auth/login.js y; ch; up_local; run; tier_is T2; }
row "upstream = local main gives T2" r_up
mut "upstream target is set" 's|TARGET=\$upfull ;;|TARGET= ;;|' r_up
r_uptag() { mk; w auth/login.js y; ch; up_local; GIT tag main HEAD 2>/dev/null; run; tier_is T2; }
row "a tag named like the upstream branch does not move the base" r_uptag
mut "full ref for the upstream" 's|TARGET=\$upfull ;;|TARGET=${upfull#refs/heads/} ;;|' r_uptag
r_origtag() { mk; w auth/login.js y; ch; GIT checkout -q main; git clone -q -b feat "file://$R" "$T/cl$NR" 2>/dev/null; R=$T/cl$NR
  git -C "$R" remote set-head origin -d >/dev/null 2>&1; git -C "$R" tag origin/main HEAD; run; tier_is T2; }
row "a tag named origin/main does not shadow the remote-tracking branch" r_origtag
mut "full refs for origin default" 's|for c in refs/remotes/origin/HEAD refs/remotes/origin/main refs/remotes/origin/master; do|for c in origin/HEAD origin/main origin/master; do|' r_origtag
# a symlink is not itself the map
pre_lnk() { ln -s AGENTS.md "$R/CLAUDE.md"; }
r_lnk() { MAPFILE=AGENTS.md; PRE=pre_lnk; mk; w auth/login.js y; ch; run main; tier_is T2; }
row "CLAUDE.md -> AGENTS.md symlink, map in AGENTS.md, no READBACK.md: T2" r_lnk
mut "symlink to a candidate file is skipped" 's#case \$lt in READBACK.md|CLAUDE.md|AGENTS.md) continue ;; esac#:#' r_lnk
# the Escalation triggers row is as strict as the Tier map row
r_d1x() { MAPRAW="$(tbl 'T2: `auth/**`; else T1')${NL}| Escalation triggers | a | x |${NL}| Escalation triggers | b | x |${NL}"; mk; w src/a.js y; run main; fails "Escalation triggers"; }
row "two Escalation triggers rows at the base is an error" r_d1x
mut "escalation row ambiguity" 's/\[ \$crc != 4 \] || die/:/' r_d1x
r_d3x() { mk; printf '| Escalation triggers | auth tokens | x |\n' >> "$R/READBACK.md"; w src/a.js y; run main; fails "Escalation triggers"; }
row "work tree duplicating the Escalation triggers row is an error" r_d3x
r_d4x() { CUST='money rounding'; mk; sed 's/money rounding//' "$R/READBACK.md" > "$R/x.tmp" && mv "$R/x.tmp" "$R/READBACK.md"; w src/a.js y; run main; tier_is T1 && has "money rounding" && ! has "(work tree"; }
row "emptying the trigger row in the work tree adds no empty note" r_d4x
mut "empty work-tree trigger cell" 's/ || \[ -z "\$CUS" \]//' r_d4x

echo "passed $PASS, failed $FAIL"
[ "$FAIL" -eq 0 ]
