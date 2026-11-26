# Shared helpers for readback hooks. Sourced, never run. Fail open: callers use `set -u`, no `-e`.
LC_ALL=C; export LC_ALL # byte-oriented greps; ${#IN} counts bytes
IN=
PROJ=${CLAUDE_PROJECT_DIR:-$PWD}
STATE=${CLAUDE_PLUGIN_DATA:-${HOME:-/nonexistent}/.cache/readback}

# rb_on : 0 when READBACK.md exists in the project and READBACK_HOOKS is not 0
rb_on() { [ "${READBACK_HOOKS:-1}" != 0 ] && [ -f "$PROJ/READBACK.md" ]; }

# rb_read [BYTES] : stdin into $IN; 1 (caller exits 0) when empty or over BYTES (default 8 MB)
rb_read() {
  rb_cap=${1:-8388608}
  IN=$(head -c $((rb_cap+1)) 2>/dev/null)
  [ -n "$IN" ] && [ "${#IN}" -le "$rb_cap" ]
}

# sc_covers NAME : 0 if Supercharger will run hooks/NAME.sh in this project.
# A per-session covers file (one guard name per line) wins; without it only the settings grep
# applies, and failure-tracker never stands down.
sc_covers() {
  rb_sid=$(rb_field session_id | tr -cd 'A-Za-z0-9-')
  rb_cf=${HOME:-/nonexistent}/.claude/readback-covers/$rb_sid
  if [ -n "$rb_sid" ] && [ -f "$rb_cf" ]; then grep -qxF "$1" "$rb_cf" 2>/dev/null; return; fi
  [ "$1" = failure-tracker ] && return 1
  case $1 in
    test-integrity-guard) [ "${SUPERCHARGER_TEST_INTEGRITY_GUARD:-1}" = 0 ] && return 1 ;;
    claim-evidence-gate)  [ "${SUPERCHARGER_CLAIM_EVIDENCE_GATE:-1}" = 0 ] && return 1 ;;
  esac
  [ -f "${HOME:-/nonexistent}/.claude/supercharger/scope/.supercharger-disabled" ] && return 1
  rb_u=${CLAUDE_CONFIG_DIR:-${HOME:-/nonexistent}/.claude}; rb_p=$PROJ/.claude
  grep -qsE '"supercharger@[^"]*"[[:space:]]*:[[:space:]]*false' "$rb_p/settings.json" "$rb_p/settings.local.json" && return 1
  grep -qsE "hooks/$1\.sh #supercharger|\"supercharger@[^\"]*\"[[:space:]]*:[[:space:]]*true" \
    "$rb_u/settings.json" "$rb_u/settings.local.json" "$rb_p/settings.json" "$rb_p/settings.local.json"
}

# rb_field NAME : first JSON string value of "NAME" in $IN, still escaped
rb_field() {
  printf '%s' "$IN" | grep -oE "\"$1\":[[:space:]]*\"([^\"\\\\]|\\\\.)*\"" | head -1 |
    sed -E 's/^"[^"]*":[[:space:]]*"//; s/"$//'
}

# rb_gates : one gate command prefix per line, from READBACK.md (never executed)
rb_gates() {
  head -c 65536 "$PROJ/READBACK.md" 2>/dev/null | awk -F'|' '
    { n=$2; gsub(/^[ \t]+|[ \t]+$/, "", n) }
    n=="Targeted test" || n=="Full suite" || n=="New warnings" || n=="Secret scan" {
      v=$3; bt=0
      if (match(v, /`[^`]+`/)) { v=substr(v, RSTART+1, RLENGTH-2); bt=1 }
      w=v; sub(/[<(].*/, "", v)
      q=v; d=gsub(/"/, "", q); q=v; a=gsub(/\047/, "", q)
      if ((v != w || !bt) && (d % 2 || a % 2)) next # cut broke a quoted string, or prose with a stray quote
      gsub(/^[ \t"\047]+|[ \t"\047]+$/, "", v)
      if (v != "") print v
    }'
}
