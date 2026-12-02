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
