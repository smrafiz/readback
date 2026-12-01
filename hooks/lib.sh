# Shared helpers for readback hooks. Sourced, never run. Fail open: callers use `set -u`, no `-e`.
LC_ALL=C; export LC_ALL # byte-oriented greps; ${#IN} counts bytes
IN=
PROJ=${CLAUDE_PROJECT_DIR:-$PWD}
STATE=${CLAUDE_PLUGIN_DATA:-${HOME:-/nonexistent}/.cache/readback}

RB_LIBDIR=$(dirname "${BASH_SOURCE[0]}")

# rb_plugin_on : 0 when the readback plugin is enabled; the narrowest scope that names it wins (local > project > user), false does not count
rb_plugin_on() {
  rb_u=${CLAUDE_CONFIG_DIR:-${HOME:-/nonexistent}/.claude}; rb_p=$PROJ/.claude
  for rb_f in "$rb_p/settings.local.json" "$rb_p/settings.json" "$rb_u/settings.json"; do
    [ -f "$rb_f" ] || continue
    rb_v=$(tr -d '\r' < "$rb_f" 2>/dev/null | grep -oE '"readback@[^"]*"[[:space:]]*:[[:space:]]*(true|false)' | head -1 | grep -oE '(true|false)$')
    # enabled counts only with proof the plugin is installed
    if [ -n "$rb_v" ]; then [ "$rb_v" = true ] && grep -qs '"readback@' "$rb_u/plugins/installed_plugins.json"; return; fi
  done
  return 1
}

# rb_dup_user NAME : 0 when this install.sh copy is not the user-scope one but the user scope has hook NAME installed too
# (both would act on every event; the user-scope copy acts, this one stands down)
rb_dup_user() {
  [ -f "$RB_LIBDIR/.installed" ] || return 1
  rb_uc=${CLAUDE_CONFIG_DIR:-${HOME:-/nonexistent}/.claude}
  [ -f "$rb_uc/hooks/readback/.installed" ] || return 1
  rb_me=$(cd -P "$RB_LIBDIR" 2>/dev/null && pwd -P); rb_you=$(cd -P "$rb_uc/hooks/readback" 2>/dev/null && pwd -P)
  [ -n "$rb_me" ] && [ "$rb_me" != "$rb_you" ] || return 1
  grep -F "CLAUDE_CONFIG_DIR:-\$HOME/.claude}/hooks/readback/${1:-}.sh" "$rb_uc/settings.json" 2>/dev/null | grep -q ' #readback"' # user-shaped entries only
}

# rb_row : column 3 of the READBACK.md row named "Hooks off", read like cell() in scripts/readback-tier.sh; status 3 no row, 4 ambiguous
rb_row() {
  head -c 65536 "$PROJ/READBACK.md" 2>/dev/null | tr -d '\r' | awk -F'|' -v k="Hooks off" '
    { if (match($0, /^[ \t]*(```+|~~~+)/)) {
        m=substr($0, RSTART, RLENGTH); gsub(/[ \t]/, "", m); c=substr(m, 1, 1); l=length(m)
        if (!fence) { fence=1; fc=c; fl=l }
        else if (c == fc && l >= fl && substr($0, RSTART+RLENGTH) ~ /^[ \t]*$/) fence=0
        next }
      inc=0
      if (!fence) {
        line=$0; gsub(/`[^`]*`/, "", line); inc=incom; s=line
        while (1) {
          if (incom) { i=index(s, "-->"); if (!i) break; s=substr(s, i+3); incom=0 }
          else { i=index(s, "<!--"); if (!i) break; inc=1; s=substr(s, i+4); incom=1 } } }
      if ($0 !~ /^[ \t]*\|/) next
      n=$2; gsub(/^[ \t]+|[ \t]+$/, "", n)
      if (n == k) { rows++; if (fence || inc) bad = 1; if (rows == 1) { v=$3; gsub(/^[ \t]+|[ \t]+$/, "", v) } } }
    END { if (!rows) exit 3; if (rows > 1 || bad) exit 4; print v }'
}

# rb_offset : sets RB_OFF (" name " per hook turned off) and RB_OFFWARN. The env var wins, even set to empty.
rb_offset() {
  RB_OFF=; RB_OFFWARN=
  if [ "${READBACK_HOOKS_OFF+x}" ]; then rb_ov=$READBACK_HOOKS_OFF
  else
    rb_ov=$(rb_row); rb_rc=$?
    if [ "$rb_rc" = 4 ]; then RB_OFFWARN="the Hooks off row is ambiguous (twice, or in a code fence or comment): nothing turned off"; rb_ov=; fi
  fi
  while IFS= read -r rb_n; do
    case $rb_n in
      '') ;;
      test-guard|claim-check|gate-count|session-start) RB_OFF="$RB_OFF $rb_n " ;;
      *) RB_OFFWARN="$RB_OFFWARN${RB_OFFWARN:+; }unknown hook name in Hooks off: $(printf '%s' "$rb_n" | tr -cd 'A-Za-z0-9_-')" ;;
    esac
  done <<EOL
$(printf '%s' "$rb_ov" | tr -d '`' | tr ', ;' '\n\n\n')
EOL
}

# rb_root : the project root the off flag is keyed on, the same in a hook and in scripts/readback-toggle.sh (keep both copies equal):
# CLAUDE_PROJECT_DIR, else the nearest parent of PWD holding READBACK.md, else the git top level, else PWD; physical path, no trailing slash
rb_root() {
  rb_d=${CLAUDE_PROJECT_DIR:-}
  if [ -z "$rb_d" ]; then
    rb_d=$PWD
    while [ ! -f "$rb_d/READBACK.md" ]; do [ -n "$rb_d" ] || break; rb_d=${rb_d%/*}; done
    [ -n "$rb_d" ] || rb_d=$(git rev-parse --show-toplevel 2>/dev/null) || rb_d=
    [ -n "$rb_d" ] || rb_d=$PWD
  fi
  (cd -P "$rb_d" 2>/dev/null && pwd -P) || printf '%s\n' "$rb_d"
}

# rb_flag_off : 0 when a flag under <config>/readback-off switches readback off here (sets RB_FLAG to "this project" or "all projects").
# The project flag is p-<cksum of rb_root>; its first line must be rb_root itself, so a cksum collision does no harm.
# Anything doubtful (no config dir, no cksum, a symlink, an unreadable file, another path) counts as not off: the guards stay on.
rb_flag_off() {
  RB_FLAG=
  rb_fc=${CLAUDE_CONFIG_DIR:-}; [ -n "$rb_fc" ] || { [ -n "${HOME:-}" ] && rb_fc=$HOME/.claude; }
  [ -n "$rb_fc" ] || return 1
  rb_fd=$rb_fc/readback-off
  [ -d "$rb_fd" ] && [ ! -L "$rb_fd" ] || return 1
  if [ -f "$rb_fd/global" ] && [ ! -L "$rb_fd/global" ] && [ -r "$rb_fd/global" ]; then RB_FLAG="all projects"; return 0; fi
  rb_fr=$(rb_root); rb_fk=$(printf '%s' "$rb_fr" | cksum 2>/dev/null); rb_fk=${rb_fk%% *}
  case $rb_fk in ''|*[!0-9]*) return 1 ;; esac
  rb_ff=$rb_fd/p-$rb_fk
  [ -f "$rb_ff" ] && [ ! -L "$rb_ff" ] && [ -r "$rb_ff" ] || return 1
  rb_fl=; IFS= read -r rb_fl 2>/dev/null < "$rb_ff"
  [ -n "$rb_fl" ] && [ "$rb_fl" = "$rb_fr" ] || return 1
  RB_FLAG="this project"
}

# rb_on NAME : 0 when hook NAME should act: no off flag, READBACK.md exists, READBACK_HOOKS is not 0, the hook is not switched off,
# and this is not an install.sh copy next to an enabled plugin (the plugin copy acts then)
rb_on() {
  rb_flag_off && return 1
  if [ -f "$RB_LIBDIR/.installed" ] && { rb_plugin_on || rb_dup_user "${1:-}"; }; then return 1; fi
  [ "${READBACK_HOOKS:-1}" != 0 ] && [ -f "$PROJ/READBACK.md" ] || return 1
  rb_offset
  case $RB_OFF in *" ${1:-}"" "*) return 1 ;; esac
  return 0
}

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

# rb_segs CMD : sets RB_SEGS (one segment per command; leading env assignments dropped, then a copy with the launcher dropped too)
# and RB_W (the text after the first " -- " of a segment led by an absolute path, plus a launcher-stripped copy). CMD is unescaped text, never run.
rb_segs() {
  rb_la='((npx|bunx|pnpm( exec)?|yarn|uv run|poetry run|python3? -m|bundle exec|time|env|timeout [0-9]+[smhd]?) )?'
  RB_SEGS=$(printf '%s' "$1" | awk '{ gsub(/&&|;|\||\\n/, "\n"); print }' | sed -E 's/^ *([A-Z_][A-Z0-9_]*=[^ ]* )*//')
  RB_SEGS=$(printf '%s\n%s\n' "$RB_SEGS" "$(printf '%s\n' "$RB_SEGS" | sed -E "s/^$rb_la//")")
  # Hooks see commands rewritten by other hooks (e.g. `wrapper shrink -- npm test`): also try the text after the first " -- ".
  # Only a segment whose first word is an absolute path (how rewriting hooks emit wrappers): `grep -- pytest f` is not one.
  RB_W=$(printf '%s\n' "$RB_SEGS" | awk '/^["\047]?\// { i = index($0, " -- "); if (i) print substr($0, i + 4) }' | sed -E 's/^ *([A-Z_][A-Z0-9_]*=[^ ]* )*//')
  RB_W=$(printf '%s\n%s\n' "$RB_W" "$(printf '%s\n' "$RB_W" | sed -E "s/^$rb_la//")") # kept apart: needs a word end (`-- jest.config.js` is not jest)
}

# rb_norm : stdin to stdout, so a gate row and a command compare alike: no quotes, no leading VAR=val, no leading absolute directory
rb_norm() { sed -E -e "s/[\"']//g" -e 's/^ *([A-Z_][A-Z0-9_]*=[^ ]* )*//' -e 's#^/([^ /]*/)*([^ /])#\2#'; }

# rb_is_gate CMD : 0 when a segment of CMD starts with an rb_gates prefix, or with a known test runner when READBACK.md has no gate rows
rb_is_gate() {
  rb_segs "$1"
  rb_gt=$(rb_gates)
  if [ -n "$rb_gt" ]; then
    RB_SEGS=$(printf '%s\n' "$RB_SEGS" | rb_norm); RB_W=$(printf '%s\n' "$RB_W" | rb_norm)
    while IFS= read -r rb_p; do
      rb_p=$(printf '%s' "$rb_p" | rb_norm)
      { printf '%s\n' "$RB_SEGS" | P=$rb_p awk 'index($0, ENVIRON["P"]) == 1 { f = 1 } END { exit !f }' ||
        printf '%s\n' "$RB_W" | P=$rb_p awk 'index($0 " ", ENVIRON["P"] " ") == 1 { f = 1 } END { exit !f }'; } && return 0
    done <<EOG
$rb_gt
EOG
    return 1
  fi
  rb_rx='^(\./)?(vendor/bin/|node_modules/\.bin/)?((npm|pnpm|yarn|bun) (run )?test|pytest|cargo test|go test|jest|vitest|phpunit|rspec|mvn test|gradle test|make test)'
  printf '%s\n' "$RB_SEGS" | grep -qE "$rb_rx" || printf '%s\n' "$RB_W" | grep -qE "$rb_rx( |\$)"
}
