#!/usr/bin/env bash
# Tests readback's hooks next to Claude Supercharger. Needs the installed Supercharger libs (read only):
# without ~/.claude/supercharger/hooks/lib-readback-covers.sh the suite is skipped (exit 0). Every write goes to a
# temp HOME and a temp project; the real HOME is only read to find those libs.
set -u
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
SCH=${SUPERCHARGER_HOOKS_DIR:-${HOME:-/nonexistent}/.claude/supercharger/hooks}
for f in lib-suppress.sh lib-readback.sh lib-readback-covers.sh; do
  if [ ! -f "$SCH/$f" ]; then echo "skipped: Supercharger is not installed ($SCH/$f missing)"; exit 0; fi
done
T=$(mktemp -d "${TMPDIR:-/tmp}/readback-sc.XXXXXX") || exit 1
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
PASS=0; FAIL=0
BASH_BIN=${BASH:-bash}
ok() { PASS=$((PASS+1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL $1"; }

H=$T/home; P=$T/p; mkdir -p "$H/.claude" "$P/tests" "$T/cfg"
GATE_ROW='| Targeted test | `pytest <file>` | `npm test -- <file>` |'
printf '# READBACK.md\n\n| Item | Your value | Example |\n|---|---|---|\n%s\n' "$GATE_ROW" > "$P/READBACK.md"
printf 'assert x == 1\n' > "$P/tests/test_a.py"
HOME=$H "$BASH_BIN" "$ROOT/install.sh" --project "$P" >/dev/null 2>&1
IH=$P/.claude/hooks/readback

# writer: the installed Supercharger function that writes the covers file at session start
writer() { # writer SID : isolated HOME
  cat > "$T/w.sh" <<'EOF'
SCH=$1; HOOKS_DIR=$1
. "$SCH/lib-suppress.sh" 2>/dev/null
. "$SCH/lib-readback.sh"
. "$SCH/lib-readback-covers.sh"
sc_rb_write_covers "$CLAUDE_PROJECT_DIR" "$2"
EOF
  HOME=$H CLAUDE_PROJECT_DIR=$P "$BASH_BIN" "$T/w.sh" "$SCH" "$1" >/dev/null 2>&1
}
sc_settings() { # sc_settings NAME... : user settings registering those Supercharger hooks
  rm -f "$H/.claude/settings.json"; body=
  for n in "$@"; do body="$body${body:+,}{\"type\":\"command\",\"command\":\"/x/hooks/$n.sh #supercharger\"}"; done
  printf '{"hooks":{"PreToolUse":[{"hooks":[%s]}]}}' "$body" > "$H/.claude/settings.json"
}
HD=$ROOT/hooks
rh() { # rh SCRIPT PAYLOAD [VAR=val ...]
  s=$1; pl=$2; shift 2
  OUT=$(printf '%s' "$pl" | env HOME="$H" CLAUDE_CONFIG_DIR="$T/cfg" CLAUDE_PROJECT_DIR="$P" CLAUDE_PLUGIN_DATA="$T/data" "$@" "$BASH_BIN" "$HD/$s.sh" 2>/dev/null); RC=$?
}
TE=$(printf '{"session_id":"sess-1","tool_name":"Edit","tool_input":{"file_path":"%s/tests/test_a.py","old_string":"assert x","new_string":"pass"}}' "$P")
FAILP=$(printf '{"hook_event_name":"PostToolUseFailure","session_id":"sess-1","tool_name":"Bash","tool_input":{"command":"pytest x"},"error":"Exit code 1"}')
asks() { [ "$RC" = 0 ] && [ "${OUT#*\"permissionDecision\":\"ask\"}" != "$OUT" ]; }
quiet() { [ "$RC" = 0 ] && [ -z "$OUT" ]; }
twice() { rm -rf "$T/data"; rh gate-count "$FAILP"; rh gate-count "$FAILP"; }
speaks() { [ "${OUT#*readback-handoff}" != "$OUT" ]; }

# r_cov: Supercharger guards test-integrity-guard and failure-tracker: both readback hooks quiet
r_cov() {
  rm -rf "$H/.claude/readback-covers"; sc_settings test-integrity-guard failure-tracker; writer sess-1
  rh test-guard "$TE"; quiet || return 1
  twice; quiet
}
# r_empty: no Supercharger hook registered: the writer makes an empty file and readback acts
r_empty() {
  rm -rf "$H/.claude/readback-covers"; sc_settings safety; writer sess-1
  [ -f "$H/.claude/readback-covers/sess-1" ] && [ ! -s "$H/.claude/readback-covers/sess-1" ] || return 1
  rh test-guard "$TE"; asks || return 1
  twice; speaks
}
# r_claim: claim-evidence-gate not covered, claim-check still blocks (an edit, no command, a done claim)
r_claim() {
  rm -rf "$H/.claude/readback-covers"; sc_settings test-integrity-guard; writer sess-1
  printf '%s\n%s\n' '{"parentUuid":"p0","type":"user","message":{"role":"user","content":"fix"},"uuid":"u0"}' '{"parentUuid":"u0","type":"assistant","message":{"content":[{"type":"tool_use","id":"t","name":"Edit","input":{"file_path":"/p/a"}}]}}' > "$T/t.jsonl"
  rh claim-check "$(printf '{"session_id":"sess-1","transcript_path":"%s","last_assistant_message":"Done, tests pass."}' "$T/t.jsonl")"
  [ "${OUT#*\"decision\":\"block\"}" != "$OUT" ] && [ "${OUT#*no command ran after the last edit}" != "$OUT" ]
}
# r_cov2: claim-evidence-gate covered: claim-check quiet
r_cov2() {
  rm -rf "$H/.claude/readback-covers"; sc_settings claim-evidence-gate; writer sess-1
  rh claim-check "$(printf '{"session_id":"sess-1","transcript_path":"%s","last_assistant_message":"Done, tests pass."}' "$T/t.jsonl")"; quiet
}
row() { if "$2"; then ok "$1"; else bad "$1"; fi; }

row "SC1 writer-made covers file: covered guards and failure-tracker stay quiet (plugin copy)" r_cov
row "SC2 writer-made empty file: readback acts" r_empty
row "SC3 claim-evidence-gate not registered: claim-check still blocks" r_claim
row "SC4 claim-evidence-gate registered: claim-check stands down" r_cov2
HD=$IH
row "SC5 installed copy: covers file honoured" r_cov
row "SC6 installed copy: empty file, readback acts" r_empty
HD=$ROOT/hooks

# the session-start note names what stands down
rm -rf "$H/.claude/readback-covers"; sc_settings test-integrity-guard failure-tracker; writer sess-1
OUT=$(printf '{"session_id":"sess-1"}' | env HOME="$H" CLAUDE_CONFIG_DIR="$T/cfg" CLAUDE_PROJECT_DIR="$P" CLAUDE_PLUGIN_DATA="$T/data" "$BASH_BIN" "$ROOT/hooks/session-start.sh" 2>/dev/null)
case $OUT in *"test-integrity-guard"*"failure-tracker"*) ok "SC7 session-start names the guards that stand down" ;; *) bad "SC7 session-start names the guards that stand down" ;; esac

# the tag keeps the two sets apart: readback's entries never carry #supercharger and vice versa
if ! grep -q '#supercharger' "$P/.claude/settings.json" && grep -q ' #readback"' "$P/.claude/settings.json" && ! grep -q ' #readback"' "$H/.claude/settings.json"; then ok "SC8 readback and Supercharger entries are tagged apart"; else bad "SC8 readback and Supercharger entries are tagged apart"; fi

# the covers lookup is what makes failure-tracker stand down: cut it out and SC1 must fail
mkdir -p "$T/mut"; cp -R "$ROOT/hooks/." "$T/mut/"
sed 's/grep -qxF "\$1"/false \&\& grep -qxF "$1"/' "$ROOT/hooks/lib.sh" > "$T/mut/lib.sh"
if cmp -s "$ROOT/hooks/lib.sh" "$T/mut/lib.sh"; then bad "SC9 mut (sed changed nothing)"
else HD=$T/mut; if r_cov; then bad "SC9 mut: covers file ignored (row still passes)"; else ok "SC9 mut: covers file ignored, SC1 fails"; fi; HD=$ROOT/hooks; fi

echo "passed $PASS, failed $FAIL"
[ "$FAIL" -eq 0 ]
