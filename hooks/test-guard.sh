#!/usr/bin/env bash
# PreToolUse on Edit|MultiEdit|Write: ask before a test file loses assertions, gains skips, or is loosened.
set -u
. "$(dirname "$0")/lib.sh" || exit 0
rb_on test-guard || exit 0
rb_read 524288 || exit 0
tn=$(rb_field tool_name)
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
d=$(mktemp -d "${TMPDIR:-/tmp}/readback-tg.XXXXXX" 2>/dev/null) || d=$(mktemp -d /tmp/readback-tg.XXXXXX 2>/dev/null) || exit 0
trap 'rm -rf "$d"' EXIT
: > "$d/D"; : > "$d/O"; : > "$d/N"
stream | RB_D="$d" awk '/^@@RB-[DON]@@$/ { f = ENVIRON["RB_D"] "/" substr($0, 6, 1); next } f != "" { print > f }'
sed -e 's/\\[tr]/ /g' -e 's/\\"/"/g' "$d/O" >> "$d/D" 2>/dev/null # old = disk + old strings
sed -e 's/\\[tr]/ /g' -e 's/\\"/"/g' "$d/N" > "$d/N.u" 2>/dev/null
# cnt REGEX FILE [PREFILTER] : the cheap grep -q (a superset of REGEX) skips the -o pass when nothing can match
cnt() { if [ -n "${3:-}" ]; then grep -aqE "$3" "$2" 2>/dev/null || { echo 0; return; }; fi; grep -aoE "$1" "$2" 2>/dev/null | wc -l | tr -d ' '; }
PS='kip|nly\(|it\(|describe\(|test\(|gnore|Disabled|markTest'; PL='ruthy|efined|True|\(true|NotNull'
set --
for k in A S L X; do
  case $k in A) R=$A; P= ;; S) R=$S; P=$PS ;; L) R=$L; P=$PL ;; X) R=$X; P= ;; esac
  o=$(cnt "$R" "$d/D" "$P"); n=$(cnt "$R" "$d/N.u" "$P")
  if [ $k = S ]; then o=$((o + $(cnt "$SX" "$d/D" "$PS"))); n=$((n + $(cnt "$SX" "$d/N.u" "$PS"))); fi
  set -- "$@" "$o" "$n"
done
[ $# -eq 8 ] || exit 0
ao=$1; an=$2; so=$3; sn=$4; lo=$5; ln=$6; xo=$7; xn=$8
if [ "$an" -lt "$ao" ]; then w="removes $((ao-an)) assertion(s)"
elif [ "$sn" -gt "$so" ]; then w="adds $((sn-so)) skip marker(s)"
elif [ "$ln" -gt "$lo" ] && [ "$xn" -lt "$xo" ]; then w="loosens $((ln-lo)) assertion(s)"
else exit 0; fi
printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"readback: this edit to %s %s. Tests are the contract: confirm only if a person asked for this test change."}}\n' "${fp##*/}" "$w"
exit 0
