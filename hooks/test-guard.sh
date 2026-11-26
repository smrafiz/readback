#!/usr/bin/env bash
# PreToolUse on Edit|MultiEdit|Write: ask before a test file loses assertions, gains skips, or is loosened.
set -u
. "$(dirname "$0")/lib.sh" || exit 0
rb_on || exit 0
rb_read 524288 || exit 0
tn=$(rb_field tool_name)
case $tn in Edit|MultiEdit|Write) ;; *) exit 0 ;; esac
fp=$(rb_field file_path); [ -n "$fp" ] || exit 0
case /$fp in *.md|*.txt|*.rst) exit 0 ;; esac
case /$fp in
  *.test.*|*.spec.*|*_test.*|*_spec.*|*/test_*.py|*Test.java|*Tests.java|*Test.php|*/__tests__/*|*/test/*|*/tests/*|*/spec/*) ;;
  *) exit 0 ;;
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
S='\.(skip|only)\(|(^|[ 	;{}])[xf](it|describe|test)\((["'"'"'`]|[A-Za-z_$][A-Za-z0-9_$]*[ 	]*,|$)|@pytest\.mark\.skip|@unittest\.skip|@(Ignore|Disabled)|t\.Skip|#\[ignore\]|markTestSkipped|markTestIncomplete'
# identifier-then-comma (xit(name, f)) only counts in JS/TS files; elsewhere fit(X, y) is a plain call
case $(printf '%s' "$fp" | tr 'A-Z' 'a-z') in *.js|*.jsx|*.ts|*.tsx|*.mjs|*.cjs|*.mts|*.cts) ;; *) S='\.(skip|only)\(|(^|[ 	;{}])[xf](it|describe|test)\((["'"'"'`]|$)|@pytest\.mark\.skip|@unittest\.skip|@(Ignore|Disabled)|t\.Skip|#\[ignore\]|markTestSkipped|markTestIncomplete' ;; esac
L='toBeTruthy\(\)|toBeDefined\(\)|assertTrue\(true\)|assert True|expect\(true\)|assertNotNull\('
X='toBe\(|toEqual\(|toStrictEqual\(|assertEqual|assertSame|assert_eq|=='
# shortcut: fold cuts lines into 4096-byte pieces (match is quadratic per line); a marker split across a piece boundary can be missed
set -- $(stream | fold -b -w 4096 | RB_A=$A RB_S=$S RB_L=$L RB_X=$X awk '
  BEGIN { R[1] = ENVIRON["RB_A"]; R[2] = ENVIRON["RB_S"]; R[3] = ENVIRON["RB_L"]; R[4] = ENVIRON["RB_X"] }
  /^@@RB-[DON]@@$/ { sec = substr($0, 6, 1); next }
  sec != "" {
    t = $0
    if (sec != "D") { gsub(/\\[tr]/, " ", t); gsub(/\\"/, "\"", t) }
    o = (sec == "N") ? 1 : 0
    for (k = 1; k <= 4; k++) {
      # cheap substring prefilters (supersets of the regexes) keep the 512 KB case inside the hook timeout
      if (k == 2 && !(index(t, "kip") || index(t, "nly(") || index(t, "it(") || index(t, "describe(") || index(t, "test(") || index(t, "gnore") || index(t, "Disabled") || index(t, "markTest"))) continue
      if (k == 3 && !(index(t, "ruthy") || index(t, "efined") || index(t, "True") || index(t, "(true") || index(t, "NotNull"))) continue
      u = t; while (match(u, R[k])) { c[o, k]++; u = substr(u, RSTART + RLENGTH) }
    }
  }
  END { for (k = 1; k <= 4; k++) printf "%d %d ", c[0, k], c[1, k]; print "" }')
[ $# -eq 8 ] || exit 0
ao=$1; an=$2; so=$3; sn=$4; lo=$5; ln=$6; xo=$7; xn=$8
if [ "$an" -lt "$ao" ]; then w="removes $((ao-an)) assertion(s)"
elif [ "$sn" -gt "$so" ]; then w="adds $((sn-so)) skip marker(s)"
elif [ "$ln" -gt "$lo" ] && [ "$xn" -lt "$xo" ]; then w="loosens $((ln-lo)) assertion(s)"
else exit 0; fi
printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"readback: this edit to %s %s. Tests are the contract: confirm only if a person asked for this test change."}}\n' "${fp##*/}" "$w"
exit 0
