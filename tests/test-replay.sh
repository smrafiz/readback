#!/usr/bin/env bash
# Tests for scripts/replay-case.sh and scripts/replay-summary.sh.
set -u
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/readback-replay.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL $1"; }
check() { name=$1; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }
nocheck() { name=$1; shift; if "$@" >/dev/null 2>&1; then bad "$name"; else ok "$name"; fi; }
g() { git -C "$T/src" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }

# --- replay-case: source repo with base, bug-introducing change, later fix
mkdir -p "$T/src" && g init -q
printf 'a\n' > "$T/src/f.txt"; g add -A; g commit -q -m one
printf 'a\nbug\n' > "$T/src/f.txt"; printf 'new\n' > "$T/src/g.txt"; g add -A; g commit -q -m introduce
intro=$(g rev-parse HEAD)
printf 'a\nfixed\n' > "$T/src/f.txt"; g add -A; g commit -q -m "fix the bug"

check "case: builds" bash "$ROOT/scripts/replay-case.sh" "$T/src" "$intro" "$T/out"
check "case: two commits" test "$(git -C "$T/out" rev-list --count HEAD)" = 2
check "case: change applied" grep -qx bug "$T/out/f.txt"
check "case: added file present" test -f "$T/out/g.txt"
nocheck "case: fix not in history" sh -c "git -C '$T/out' log --all --format=%s | grep -q 'fix the bug'"
check "case: base is parent tree" test "$(git -C "$T/out" show HEAD^:f.txt)" = a
nocheck "case: refuses existing out dir" bash "$ROOT/scripts/replay-case.sh" "$T/src" "$intro" "$T/out"
nocheck "case: refuses root commit" bash "$ROOT/scripts/replay-case.sh" "$T/src" "$(g rev-list --max-parents=0 HEAD)" "$T/out2"
nocheck "case: refuses bad commit" bash "$ROOT/scripts/replay-case.sh" "$T/src" nope "$T/out3"

# --- replay-summary
log=$T/log.tsv
cp "$ROOT/templates/replay-log.tsv" "$log"
printf 'c1\tasync\ta\tb\tT2\tspawn\tno\tMUST\tno\tyes\t1\t0\t1\t2.00\t\n' >> "$log"
printf 'c2\tasync\ta\tb\tT1\t\tno\tnone\t\tna\t1\t0\t0\t1.00\t\n' >> "$log"
printf 'c3\tparse\ta\tb\tT2\tregex\tyes\tnone\t\tna\t0\t0\t0\t0\t\n' >> "$log"
printf 'c4\tparse\ta\tb\tT2\t\tno\tSHOULD\tno\tno\t2\t1\t1\t3.00\t\n' >> "$log"
printf 'c5\tfocus\ta\tb\tT1\t\tno\tCONSIDER\t\tna\t1\t0\t0\t2.00\t\n' >> "$log"
printf 'c6\tfocus\ta\tb\tT1\t\tno\tMUST\tno\tna\t1\t0\t0\t1.00\t\n' >> "$log"
printf 'c7\tasync\ta\tb\tT2\t\tno\tSHOULD\tyes\tyes\t1\t0\t0\t1.00\t\n' >> "$log"
printf 'c8\tparse\ta\tb\tT2\t\tno\tMUST\tyes\tno\t1\t0\t0\t1.00\t\n' >> "$log"
out=$(bash "$ROOT/scripts/replay-summary.sh" "$log")
expected='bug_class            cases  gate review unrepro  weak missed
async                    3     0      1       0     1      1
parse                    3     1      0       0     0      2
focus                    2     0      0       1     1      0
TOTAL                    8     1      1       1     2      3
false findings per case: 0.25
review cost: $11.00 total, $11.00 per bug caught only by review'
if [ "$out" = "$expected" ]; then ok "summary: totals"; else bad "summary: totals"; printf '%s\n' "$out"; fi

printf 'case\tbug_class\tgate_caught\treview_result\trepro_held\tfalse_other\tcost_usd\nl1\tx\tno\tMUST\tyes\t0\t0\n' > "$T/legacy.tsv"
check "summary: log without partial column counts review" sh -c "bash '$ROOT/scripts/replay-summary.sh' '$T/legacy.tsv' | grep -qE '^TOTAL +1 +0 +1 +0 +0 +0\$'"

printf 'case\tbug_class\tgate_caught\treview_result\trepro_held\tfalse_other\tcost_usd\nl1\tx\tno\tMUST\t\t0\t0\n' > "$T/blankrepro.tsv"
nocheck "summary: blank repro_held fails" bash "$ROOT/scripts/replay-summary.sh" "$T/blankrepro.tsv"

cp "$ROOT/templates/replay-log.tsv" "$T/empty.tsv"
check "summary: empty log works" bash "$ROOT/scripts/replay-summary.sh" "$T/empty.tsv"
printf 'case\tbug_class\n' > "$T/badcols.tsv"
nocheck "summary: missing columns fail" bash "$ROOT/scripts/replay-summary.sh" "$T/badcols.tsv"
nocheck "summary: missing file fails" bash "$ROOT/scripts/replay-summary.sh" "$T/nope.tsv"

echo "passed $PASS, failed $FAIL"
[ "$FAIL" -eq 0 ]
