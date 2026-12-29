#!/usr/bin/env bash
# Tests for tests/lib-rows.sh (docs/plans/pr-b1.md FR1-FR14, FR22-FR28, FM1-FM8), on a small fixture suite.
set -u
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/readback-rows.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
BASH_BIN=${BASH:-bash}
LIB=$ROOT/tests/lib-rows.sh

ok() { PASS=$((PASS+1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL $1"; }

mkdir -p "$T/cwd" "$T/fx"; : > "$T/cwd/somefile"
# The fixture: table rows A1 A2 A3 A3, inline rows B1 B2, mutations M1 M2. FX_A2: with A2 and M2. FX_MIX: C1 as a table and an inline row. FX_HALF: a second half, like the installed copy.
# D1: a row whose helper fails before it passes. E1: a row that overwrites the name its helper holds. FX_UNSEL: a failing inline row nobody asks for.
cat > "$T/fx.sh" <<'FX'
#!/usr/bin/env bash
set -u
T=$(mktemp -d "${TMPDIR:-/tmp}/readback-fx.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
BASH_BIN=${BASH:-bash}
HD=none # A and B rows: the lone letter lets FR9 pass the stem check and reach the exact match
. "$RB_LIB"
rows_init "$@"
V=good
yr() { local ROWS_WANT=$ROWS_WANT; rows_row "$1" || return 0; if "$2"; then ok "$1"; else bad "$1"; fi; }
mut() { local ROWS_WANT=$ROWS_WANT; rows_row "$1" || return 0
  rows_ctl "$1" "$HD" rrun "$2" || return 0
  V=bad; if "r_$2"; then bad "$1 (row still passes)"; else ok "$1"; fi; V=good; }
run1() { rows_live || return 0; : > "$FX_DIR/b1"; }
r_A1() { [ "$V" = good ]; }
r_A2() { false; }
yr "A1 passes" r_A1
[ -z "${FX_A2:-}" ] || yr "A2 fails" r_A2
yr "A3 first" r_A1
yr "A3 second" r_A1
run1; ok "B1 writes a file"
if [ -e "$FX_DIR/b1" ]; then ok "B2 reads it"; else bad "B2 reads it"; fi
[ -z "${FX_MIX:-}" ] || { yr "C1 table" r_A1; ok "C1 inline"; }
r_D1() { bad "helper built the wrong size"; true; }
[ -z "${FX_BAD:-}" ] || yr "D1 helper fails inside" r_D1
yg() { local ROWS_WANT=$ROWS_WANT; rows_row "$1" || return 0; g_name=$1; if "$2"; then ok "$g_name"; else bad "$g_name"; fi; }
r_E1() { g_name=1; }
[ -z "${FX_GLOB:-}" ] || yg "E1 name overwritten" r_E1
[ -z "${FX_UNSEL:-}" ] || bad "U1 broken inline"
if [ -z "${RB_HOOKS_DIR:-}" ]; then
  mut "M1 mut: V is bad" A1
  [ -z "${FX_A2:-}" ] || mut "M2 mut: V is bad" A2
  [ -z "${FX_HALF:-}" ] || rows_half "installed copy" "$T"
fi
rows_end
FX

# fx ARGS : run the fixture (OUT, RC); FXE holds VAR=val words for it
FXE=
fx() { rm -rf "$T/fx/b1"; OUT=$(cd "$T/cwd" && env -u RB_HOOKS_DIR RB_LIB="$LIB" FX_DIR="$T/fx" $FXE "$BASH_BIN" "$T/fx.sh" "$@" 2>&1); RC=$?; FXE=; }
last() { [ "$(printf '%s\n' "$OUT" | tail -n 1)" = "$1" ]; }
line() { printf '%s\n' "$OUT" | grep -qxF -- "$1"; }
count() { printf '%s\n' "$OUT" | grep -c -- "$1"; }
rc() { [ "$RC" = "$1" ]; }

fr1() { fx; last 'passed 6, failed 0' && rc 0; }
fr2() { fx A1; [ "$(count '^ok ')" = 1 ] && line 'ok   A1 passes' && last 'partial: ran 1 rows of A1, failed 0' && rc 0; }
fr3() { FXE=FX_A2=1; fx A2; [ "$(count '^FAIL A2')" = 1 ] && last 'partial: ran 1 rows of A2, failed 1' && rc 1; }
fr4() { fx A3; last 'partial: ran 2 rows of A3, failed 0' && rc 0; }
fr5() { fx B2; line 'note: inline rows, slower: B2' && line 'ok   B2 reads it' && [ "$(count '^ok   B1')" = 0 ] && last 'partial: ran 1 rows of B2, failed 0' && rc 0; }
fr6() { fx A1 B2; [ "$(count '^ok   A1')" = 1 ] && [ "$(count '^ok   B2')" = 1 ] && last 'partial: ran 2 rows of A1 B2, failed 0' && rc 0; }
fr7() { fx Z9; line 'FAIL Z9 no such row' && [ "$(count '^ok ')" = 0 ] && [ ! -e "$T/fx/b1" ] && rc 2; }
fr8() { fx A1 A1x; line 'ok   A1 passes' && line 'FAIL A1x no such row' && rc 2; }
fr9() { fx A; line 'FAIL A no such row' && [ "$(count '^ok ')" = 0 ] && rc 2; }
fr10() { fx ''; line 'FAIL (empty) no such row' && [ "$(count '^ok ')" = 0 ] && rc 2; }
fr11() { fx '*'; line 'FAIL * no such row' && [ "$(count somefile)" = 0 ] && rc 2 || return 1; fx 'A1 A2'; line 'FAIL A1 A2 no such row' && [ "$(count '^ok ')" = 0 ] && rc 2; }
fr12() { fx M1; line 'ok   M1 mut: V is bad' && [ "$(count '^ok   A1')" = 0 ] && rc 0; }
fr13() { FXE=FX_A2=1; fx M2; line 'FAIL M2 (control: A2 fails on unmodified code)' && rc 1; }
fr14() { fx; a=$OUT; FXE=ONLY=A1; fx; [ "$OUT" = "$a" ] && last 'passed 6, failed 0' && rc 0; }
fr22() { FXE=FX_MIX=1; fx C1; line 'ok   C1 table' && line 'ok   C1 inline' && last 'partial: ran 2 rows of C1, failed 0' && rc 0; }
fr23() { FXE=FX_HALF=1; fx A1 M1; line 'installed copy: ran 1 rows, failed 0' && [ "$(count 'no such row')" = 0 ] && last 'partial: ran 3 rows of A1 M1, failed 0' && rc 0; }

fr24() { FXE=FX_HALF=1; fx M1; [ "$(count 'note: inline rows, slower')" = 0 ] && [ ! -e "$T/fx/b1" ] && line 'installed copy: ran 0 rows, failed 0' && last 'partial: ran 1 rows of M1, failed 0' && rc 0; }
fr25() { FXE=FX_HALF=1; fx B2; line 'note: inline rows, slower: B2' && line '[installed copy] note: inline rows, slower: B2' && line 'installed copy: ran 1 rows, failed 0' && last 'partial: ran 2 rows of B2, failed 0' && rc 0; }

fr26() { FXE=FX_BAD=1; fx D1; line 'FAIL helper built the wrong size' && line 'ok   D1 helper fails inside' && last 'partial: ran 2 rows of D1, failed 1' && rc 1; }
fr27() { FXE=FX_GLOB=1; fx E1; [ "$(count 'no such row')" = 0 ] && last 'partial: ran 1 rows of E1, failed 0' && rc 0; }
fr28() { FXE=FX_UNSEL=1; fx B2; line 'note: unselected row failed: U1 broken inline' && last 'partial: ran 1 rows of B2, failed 0' && rc 0; }

t() { if "$2"; then ok "$1"; else bad "$1 (rc=$RC out=${OUT:0:300})"; fi; }
t "FR1 no arguments: full run" fr1
t "FR2 one table row" fr2
t "FR3 a failing row" fr3
t "FR4 an id used by two rows" fr4
t "FR5 an inline row comes through pass 2" fr5
t "FR6 table and inline ids together" fr6
t "FR7 unknown id: nothing runs" fr7
t "FR8 known stem, unknown id" fr8
t "FR9 no prefix match" fr9
t "FR10 an empty argument is not a full run" fr10
t "FR11 no glob, no space-split" fr11
t "FR12 a mutation alone" fr12
t "FR13 control step of a mutation" fr13
t "FR14 ONLY in the environment is ignored" fr14
t "FR22 an id with a table and an inline row runs both" fr22
t "FR23 a second half: rows counted, outer-only ids not an error" fr23
t "FR24 a second half: an outer-only id needs no inline pass there" fr24
t "FR25 a second half: an inline id gets pass 2 in both halves" fr25
t "FR26 a failing check inside a selected row counts" fr26
t "FR27 a row that overwrites its helper's name is seen under its own ID" fr27
t "FR28 pass 2 reports an unrequested failing row as a note" fr28

fm() { # fm NAME SED_EXPR FR... : lib-rows.sh edited; every listed FR row must stop passing
  name=$1; expr=$2; shift 2
  sed "$expr" "$ROOT/tests/lib-rows.sh" > "$T/lib.mut"
  if cmp -s "$ROOT/tests/lib-rows.sh" "$T/lib.mut"; then bad "$name (sed changed nothing)"; return; fi
  LIB=$T/lib.mut; still=
  for r in "$@"; do if "$r"; then still="$still $r"; fi; done
  LIB=$ROOT/tests/lib-rows.sh
  if [ -z "$still" ]; then ok "$name"; else bad "$name (rows still pass:$still)"; fi
}
fm "FM1 mut: no exit for an unknown id" 's/exit 2/:/' fr7 fr8 fr9 fr10 fr11
fm "FM2 mut: no pass 2" 's/\[ -n "$rows_need" \]/false/' fr5 fr6
fm "FM3 mut: no control step" 's/^rows_ctl() {.*$/&\
  return 0/' fr13
fm "FM4 mut: prefix match" 's/^rows_has() {.*$/rows_has() { for rows_i in $ROWS_LIST; do case $1 in "$rows_i"*) return 0 ;; esac; done; return 1; }/' fr9
fm "FM5 mut: a filtered run ends like a full one" 's/echo "partial: .*$/echo "passed $PASS, failed $FAIL"/' fr2
fm "FM6 mut: the second half runs pass 2 for outer-only ids" 's/\*" \$rows_i "\*) continue ;; esac # outer-only$/*" ") ;; esac/' fr24
fm "FM7 mut: a check in a selected row is dropped unless its first word was asked for" 's/then ROWS_SEEN="$ROWS_SEEN$ROWS_WANT "; return 0; fi/then rows_has "${1%% *}" || return 1; ROWS_SEEN="$ROWS_SEEN$ROWS_WANT "; return 0; fi/' fr26
fm "FM8 mut: no note for an unrequested failing row" 's/echo "note: unselected row failed: $1"/:/' fr28

echo "passed $PASS, failed $FAIL"
[ "$FAIL" -eq 0 ]
