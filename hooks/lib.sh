# Shared helpers for readback hooks. Sourced, never run. Fail open: callers use `set -u`, no `-e`.
LC_ALL=C; export LC_ALL # byte-oriented greps; ${#IN} counts bytes
IN=
PROJ=${CLAUDE_PROJECT_DIR:-$PWD}
STATE=${CLAUDE_PLUGIN_DATA:-${HOME:-/nonexistent}/.cache/readback}

RB_LIBDIR=$(dirname "${BASH_SOURCE[0]}")

# rb_plugin_on : 0 when the readback plugin is enabled and installed_plugins.json names it; the narrowest scope that names it wins (local > project > user), false does not count; 1 otherwise (installed_plugins.json missing or unreadable is 1 too); 2 only when a settings file is over 262144 bytes (not read: unknown, the walk stops)
rb_plugin_on() {
  rb_u=${CLAUDE_CONFIG_DIR:-${HOME:-/nonexistent}/.claude}; rb_p=$PROJ/.claude
  for rb_f in "$rb_p/settings.local.json" "$rb_p/settings.json" "$rb_u/settings.json"; do
    [ -f "$rb_f" ] || continue
    rb_n=$(head -c 262145 "$rb_f" 2>/dev/null | wc -c | tr -d ' '); [ "${rb_n:-0}" -le 262144 ] || return 2
    rb_v=$(head -c 262144 "$rb_f" 2>/dev/null | tr -d '\r' | grep -oE '"readback@[^"]*"[[:space:]]*:[[:space:]]*(true|false)' | head -1 | grep -oE '(true|false)$')
    # enabled counts only with proof the plugin is installed
    if [ -n "$rb_v" ]; then [ "$rb_v" = true ] && grep -qs '"readback@' "$rb_u/plugins/installed_plugins.json" && return 0; return 1; fi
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

# rb_git ARGS : git -C PROJ in a subshell with every GIT_* variable dropped (a settings env block is untrusted; no globbing of env names, odd names do not print), no fsmonitor, no lazy fetch,
# no transport, no prompt, stderr dropped. Only ever called with cat-file: no index read, no hooks, no textconv or filters.
# Bounded: git runs in the background with the caller's stdin passed on (a background job would get /dev/null); a watchdog kills it after 1 s
# (include.path naming a FIFO, a stuck mount), so the call returns 137, a git failure, and the hook never reaches its own timeout through git.
# The watchdog is killed when git ends first; its sleep (no output, no pipe of the caller) runs out within 1 s on its own. Job notices go to /dev/null.
rb_git() (
  unset GIT_DIR GIT_WORK_TREE GIT_IMPLICIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_CONFIG GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_GRAFT_FILE GIT_NO_REPLACE_OBJECTS GIT_REPLACE_REF_BASE GIT_PREFIX GIT_SHALLOW_FILE GIT_EXEC_PATH GIT_CEILING_DIRECTORIES
  set -f
  for rb_v in $(compgen -e); do case $rb_v in GIT_*) unset "$rb_v" 2>/dev/null ;; esac; done
  exec 3<&0 2>/dev/null
  GIT_NO_LAZY_FETCH=1 GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0 git -C "$PROJ" -c core.fsmonitor=false -c protocol.allow=never "$@" <&3 3<&- &
  rb_gp=$!
  exec 3<&-
  ( sleep 1; kill -9 $rb_gp ) >/dev/null </dev/null &
  rb_wp=$!
  wait $rb_gp; rb_rc=$?
  kill $rb_wp
  exit $rb_rc
)

# rb_gitent : 0 when PROJ or a parent (up to /) holds a .git entry (directory, file or link) and the nearest one is the person's own;
# 3 when the nearest is not the person's own (git may refuse such a repo, or read it by safe.directory: rb_tracked asks git); 1 no .git entry (not git).
# The walk starts at the physical path (git -C resolves symlinks): one fork for cd -P, run only when READBACK.md is missing (rb_on), a working-copy
# Hooks off row exists (rb_headcut) or the toggle asks; the rest is pure bash. Each step drops the last path component, so the walk ends.
rb_gitent() {
  rb_gd=$(cd -P -- "$PROJ" 2>/dev/null && pwd -P) || rb_gd=$PROJ
  while :; do
    if [ -e "$rb_gd/.git" ] || [ -L "$rb_gd/.git" ]; then [ -O "$rb_gd/.git" ] && return 0; return 3; fi
    case $rb_gd in */*) rb_gd=${rb_gd%/*} ;; *) return 1 ;; esac
  done
}

# rb_tracked : 0 git HEAD holds ./READBACK.md (relative to PROJ), 1 it does not (no .git entry, unborn HEAD, HEAD lacks it, or git refused a .git that is not
# the person's own), 2 git failed in the person's own repo: the answer is unknown and callers fail closed. %(objectname) needs no blob read.
# rb_gitent 3: run git and trust a clean answer (safe.directory; a planted link git walks past); a failure there stands down.
rb_tracked() {
  rb_gitent; rb_ge=$?
  [ "$rb_ge" = 1 ] && return 1
  rb_ta=$(printf 'HEAD:./READBACK.md\n' | rb_git cat-file --batch-check='%(objectname)') || { [ "$rb_ge" = 3 ] && return 1; return 2; }
  case $rb_ta in 'HEAD:./READBACK.md missing') return 1 ;; esac
  case ${#rb_ta} in 40|64) case $rb_ta in *[!0-9a-f]*) ;; *) return 0 ;; esac ;; esac
  [ "$rb_ge" = 3 ] && return 1
  return 2
}

# rb_row : column 3 of the READBACK.md row named "Hooks off", read like cell() in scripts/readback-tier.sh; status 3 no row (or READBACK.md is not a regular file), 4 ambiguous
rb_row() { [ -f "$PROJ/READBACK.md" ] || return 3; head -c 65536 "$PROJ/READBACK.md" 2>/dev/null | rb_rowp; } # a regular file only: a FIFO would block the read
# rb_rowp : rb_row's parser; READBACK.md text on stdin
rb_rowp() {
  tr -d '\r' | awk -F'|' -v k="Hooks off" '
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

# rb_headcut : rb_ov holds the working-copy Hooks off names. When git HEAD holds READBACK.md, keep a hook name only if HEAD's row lists it too
# (HEAD text can only remove names, never add); dropped names go to RB_OFFWARN. No HEAD copy (not git, unborn HEAD, never committed): rb_ov as is.
# git exit 0, or 141 (SIGPIPE after the 64 KB cap), means HEAD has it. rb_tracked decides first; when git fails (rb_tracked 2, or the blob read fails) the HEAD row counts as empty, so every valid name is dropped.
rb_headcut() {
  rb_tracked; rb_tk=$?
  [ $rb_tk = 1 ] && return 0 # no HEAD copy (not git, unborn HEAD, never committed): rb_ov as is
  rb_qr=; [ $rb_tk = 2 ] || rb_qr=$(rb_git cat-file blob HEAD:./READBACK.md | head -c 65536 | tr -d '\0' | rb_rowp; echo "[${PIPESTATUS[0]}:${PIPESTATUS[3]}]")
  rb_qs=${rb_qr##*\[}; rb_qr=${rb_qr%\[*}
  case ${rb_qs%%:*} in 0|141) ;; *) rb_qr=; rb_tk=2 ;; esac # git failed: an empty HEAD row, so every valid name is dropped
  rb_qs=${rb_qs#*:}; [ "${rb_qs%\]}" = 0 ] || rb_qr=
  rb_qh=
  while IFS= read -r rb_n; do
    case $rb_n in test-guard|claim-check|gate-count|session-start|config-check) rb_qh="$rb_qh $rb_n " ;; esac
  done <<EOL
$(printf '%s' "$rb_qr" | tr -d '`' | tr ', ;' '\n\n\n')
EOL
  rb_qk=; rb_qd=
  while IFS= read -r rb_n; do
    case $rb_n in
      '') ;;
      test-guard|claim-check|gate-count|session-start|config-check)
        case $rb_qh in *" $rb_n "*) rb_qk="$rb_qk $rb_n" ;; *) rb_qd="$rb_qd${rb_qd:+, }$rb_n" ;; esac ;;
      *) rb_qk="$rb_qk $rb_n" ;;
    esac
  done <<EOL
$(printf '%s' "$rb_ov" | tr -d '`' | tr ', ;' '\n\n\n')
EOL
  rb_ov=$rb_qk
  [ -z "$rb_qd" ] || RB_OFFWARN="Hooks off names not in the committed READBACK.md are ignored: $rb_qd"
  [ -z "$rb_qd" ] || [ $rb_tk != 2 ] || RB_OFFWARN="git could not read the committed READBACK.md, so these Hooks off names are ignored: $rb_qd"
}

# rb_offset : sets RB_OFF (" name " per hook turned off) and RB_OFFWARN. The env var wins, even set to empty.
rb_offset() {
  RB_OFF=; RB_OFFWARN=
  if [ "${READBACK_HOOKS_OFF+x}" ]; then rb_ov=$READBACK_HOOKS_OFF
  else
    rb_ov=$(rb_row); rb_rc=$?
    if [ "$rb_rc" = 4 ]; then RB_OFFWARN="the Hooks off row is ambiguous (twice, or in a code fence or comment): nothing turned off"; rb_ov=; fi
    [ -n "$rb_ov" ] && rb_headcut
  fi
  while IFS= read -r rb_n; do
    case $rb_n in
      '') ;;
      test-guard|claim-check|gate-count|session-start|config-check) RB_OFF="$RB_OFF $rb_n " ;;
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

# rb_hcmd FILE [UUID] : the person-typed /readback-off and /readback-on lines of a session transcript, one per hit in file order:
# "<uuid> <off|on> <g|-> <cwd>" (g: <command-args> holds --global). A line counts only when its content is a user string that starts with the
# slash command (nothing before it), is not meta or sidechain, has origin kind human when it has one, and has a uuid. Agent text (task notifications,
# subagent prompts, tool output, assistant text) never matches. FILE must be a regular file, not a symlink, at most 128 MB; else no output.
# Status 2 (output may be partial: callers treat it as no witness) when grep fails, or awk gets over 100000 lines or 16 MB, or more than 256 hits.
# An off hit must hold exactly one "uuid" key (at any depth), so a nested key cannot stand in for the line's own uuid (an on hit always counts).
# With UUID (already validated) a line that STARTS with {"parentUuid":"<UUID>", also prints a "+" record, in file order: the witness has a child line;
# and an off hit with that uuid counts only on the first line of the file that holds "uuid":"<UUID>" as a key (any depth, any length), so a forged line
# that copies an earlier line's uuid is skipped. One grep -n pass: awk sees file line numbers although grep drops the other lines.
# NUL bytes are mapped 1:1 to \177 after the cap, so they count against it and tr's work is bounded by it (BSD awk length() stops at a NUL, so a NUL line would undercount b and hide a cut).
# Consecutive "+" records print once (a file of child lines costs one record).
rb_hcmd() {
  [ -f "$1" ] && [ ! -L "$1" ] || return 0
  [ "$(wc -c < "$1" 2>/dev/null | tr -d ' ')" -le 134217728 ] 2>/dev/null || return 0
  rb_hq=; [ -n "${2:-}" ] && rb_hq="uid\":\"$2\"" # in both {"parentUuid":"<UUID>", and "uuid":"<UUID>"; awk checks each exactly
  grep -anF -e 'command-name>/' ${rb_hq:+-e "$rb_hq"} "$1" 2>/dev/null | head -c 16777217 | tr '\000' '\177' | RB_U=${2:-} awk '
function dec(s) {
  gsub(/\\\\/, "\001", s)
  gsub(/\\"/, "\"", s); gsub(/\\\//, "/", s); gsub(/\\u[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]/, "?", s); gsub(/\\./, "?", s)
  gsub(/\001/, "\\", s)
  return s
}
{
  b += length($0) + 1; if (b > 16777216 || NR > 100000) exit 3
  k = index($0, ":"); n = substr($0, 1, k - 1) + 0; $0 = substr($0, k + 1)
  if (ENVIRON["RB_U"] != "" && !f && index($0, "\"uuid\":\"" ENVIRON["RB_U"] "\"")) f = n
  if (length($0) > 262144) next
  if (ENVIRON["RB_U"] != "" && index($0, "{\"parentUuid\":\"" ENVIRON["RB_U"] "\",") == 1) { if (!p) print "+"; p = 1 }
  K = "\"type\":\"user\",\"message\":{\"role\":\"user\",\"content\":\""
  i = index($0, K); if (!i) next
  if (index($0, "\"message\":") != i + length("\"type\":\"user\",")) next
  c = substr($0, i + length(K))
  if (!match(c, /^(<command-message>(readback:)?readback-o(ff|n)<\/command-message>\\n)?<command-name>\/(readback:)?readback-o(ff|n)<\/command-name>/)) next
  nm = substr(c, RSTART, RLENGTH); r = substr(c, RSTART + RLENGTH)
  if (r !~ /^"/ && r !~ /^\\n<command-args>([^"\\]|\\.)*<\/command-args>"/) next
  if (index($0, "\"isMeta\":true")) next
  if (index($0, "\"isSidechain\":true")) next
  j = index($0, "\"origin\":{\"kind\":\"")
  if (j) { o = substr($0, j + 18); if (substr(o, 1, 6) != "human\"") next }
  if (!match($0, /"uuid":"[A-Za-z0-9-]+"/)) next
  u = substr($0, RSTART + 8, RLENGTH - 9); if (length(u) > 64) next
  on = (nm ~ /readback-on<\/command-name>$/)
  if (!on && index(substr($0, index($0, "\"uuid\":\"") + 1), "\"uuid\":\"")) next
  if (!on && u == ENVIRON["RB_U"] && f != n) next
  g = (r ~ /(<command-args>|[ ])--global( |<\/command-args>)/) ? "g" : "-"
  w = ""
  j = index($0, "\"cwd\":\"")
  if (j) { o = substr($0, j + 7); if (match(o, /^([^"\\]|\\.)*/)) w = dec(substr(o, 1, RLENGTH)) }
  print u, (on ? "on" : "off"), g, w; p = 0
  if (++h > 256) exit 3
}'
  rb_hx="${PIPESTATUS[0]:-x}:${PIPESTATUS[1]:-x}:${PIPESTATUS[2]:-x}:${PIPESTATUS[3]:-x}"
  case $rb_hx in [01]:0:0:0) return 0 ;; esac
  return 2
}

# rb_hscope SCOPE ROOT G CWD : 0 when a hit (its g flag and cwd) fits the flag scope: global needs g, a project flag needs the cwd at or under ROOT
rb_hscope() {
  [ "$1" = global ] && { [ "$3" = g ]; return; }
  case $4 in /*) ;; *) return 1 ;; esac
  rb_hp=$(cd -P "$4" 2>/dev/null && pwd -P) || return 1
  case $rb_hp/ in "$2"/*) return 0 ;; esac
  return 1
}

# rb_flagpath : sets rb_fr (the root) and rb_ff (the project flag file p-<cksum of rb_root>); 1 when there is no usable key
rb_flagpath() {
  rb_fr=$(rb_root); rb_fk=$(printf '%s' "$rb_fr" | cksum 2>/dev/null); rb_fk=${rb_fk%% *}
  case $rb_fk in ''|*[!0-9]*) return 1 ;; esac
  rb_ff=$rb_fd/p-$rb_fk
}

# rb_flag_scope SCOPE : SCOPE is global or project. 0 a trusted off flag exists for it, 1 no flag (or no way to tell), 2 a flag exists but no
# person-typed /readback-off backs it. Line 1 must be rb_root itself (project; a cksum collision does no harm) or "all projects" (global).
# Line 2 must be "w <sid> <uuid>": exactly one regular file <config>/projects/*/<sid>.jsonl, in which the LAST /readback-on|off that fits the scope
# (global: --global ones; project: the others, at or under the root) is "<uuid> off" (rb_hcmd drops an off line that reuses an earlier line's uuid or holds two uuid keys) and a later line starts with {"parentUuid":"<uuid>",.
# Anything doubtful counts as not off: the guards stay on.
rb_flag_scope() {
  rb_fc=${CLAUDE_CONFIG_DIR:-}; [ -n "$rb_fc" ] || { [ -n "${HOME:-}" ] && rb_fc=$HOME/.claude; }
  [ -n "$rb_fc" ] || return 1
  rb_fd=$rb_fc/readback-off
  [ -d "$rb_fd" ] && [ ! -L "$rb_fd" ] || return 1
  if [ "$1" = global ]; then rb_fr="all projects"; rb_ff=$rb_fd/global; else rb_flagpath || return 1; fi
  [ -f "$rb_ff" ] && [ ! -L "$rb_ff" ] && [ -r "$rb_ff" ] || return 1
  rb_fl=; rb_f2=; { IFS= read -r rb_fl; IFS= read -r rb_f2; } 2>/dev/null < "$rb_ff"
  [ -n "$rb_fl" ] && [ "$rb_fl" = "$rb_fr" ] || return 1
  rb_wk=; rb_ws=; rb_wu=; rb_wx=
  IFS=' ' read -r rb_wk rb_ws rb_wu rb_wx <<EOL
$rb_f2
EOL
  [ "$rb_wk" = w ] && [ -z "$rb_wx" ] || return 2
  for rb_wv in "$rb_ws" "$rb_wu"; do
    case $rb_wv in ''|*[!A-Za-z0-9-]*) return 2 ;; esac
    [ "${#rb_wv}" -le 64 ] || return 2
  done
  rb_tn=0; rb_tf=
  for rb_tc in "$rb_fc"/projects/*/"$rb_ws".jsonl; do
    [ -e "$rb_tc" ] || [ -L "$rb_tc" ] || continue
    rb_tn=$((rb_tn+1)); rb_tf=$rb_tc
  done
  [ "$rb_tn" = 1 ] || return 2
  # the last hit that fits the scope must be this flag's off, and a later line must name it as parent (child line); a failed or capped read is no witness
  rb_hs=$(rb_hcmd "$rb_tf" "$rb_wu") || return 2
  rb_hl=; rb_hch=; rb_mok=; rb_mno=; rb_nl='
'
  while IFS=' ' read -r rb_hu rb_hk rb_hg rb_hc; do
    if [ "$rb_hu" = + ]; then [ "$rb_hl" = "$rb_wu off" ] && rb_hch=1; continue; fi
    if [ "$1" = global ]; then rb_hscope global "$rb_fr" "$rb_hg" "$rb_hc" || continue
    else
      [ "$rb_hg" = - ] || continue
      case $rb_nl$rb_mok in *"$rb_nl$rb_hc$rb_nl"*) ;; *)
        case $rb_nl$rb_mno in *"$rb_nl$rb_hc$rb_nl"*) continue ;; esac
        if rb_hscope project "$rb_fr" - "$rb_hc"; then rb_mok=$rb_mok$rb_hc$rb_nl; else rb_mno=$rb_mno$rb_hc$rb_nl; continue; fi ;;
      esac
    fi
    rb_hl="$rb_hu $rb_hk"; rb_hch=
  done <<EOL
$rb_hs
EOL
  [ "$rb_hl" = "$rb_wu off" ] && [ -n "$rb_hch" ] && return 0
  return 2
}

# rb_flag_off : 0 when a trusted flag under <config>/readback-off switches readback off here (sets RB_FLAG to "this project" or "all projects").
# A flag without a person-typed /readback-off behind it counts as no flag; RB_FLAG_BAD then names its scope (for a notice).
rb_flag_off() {
  RB_FLAG=
  RB_FLAG_BAD=
  rb_flag_scope global; rb_fs=$?
  [ $rb_fs = 2 ] && RB_FLAG_BAD="all projects"
  [ $rb_fs = 0 ] && { RB_FLAG="all projects"; return 0; }
  rb_flag_scope project; rb_fs=$?
  [ $rb_fs = 2 ] && RB_FLAG_BAD="this project"
  [ $rb_fs = 0 ] || return 1
  RB_FLAG="this project"
  RB_FLAG_BAD=
}

# rb_on NAME : 0 when hook NAME should act: no off flag, READBACK.md exists (or rb_tracked: in HEAD, or git failed), READBACK_HOOKS is not 0, the hook is not switched off,
# and this is not an install.sh copy next to an enabled plugin (the plugin copy acts then)
rb_on() {
  rb_flag_off && return 1
  if [ -f "$RB_LIBDIR/.installed" ] && { rb_plugin_on || rb_dup_user "${1:-}"; }; then return 1; fi
  RB_MDGIT=
  [ "${READBACK_HOOKS:-1}" != 0 ] || return 1
  # READBACK.md deleted from the working copy but tracked in HEAD (./ = relative to PROJ, not the repo top): the hooks still act
  # RB_MDGIT 1: tracked; 2: git failed in the person's own repo, so the hooks act (fail closed)
  [ -f "$PROJ/READBACK.md" ] || { rb_tracked; case $? in 0) RB_MDGIT=1 ;; 2) RB_MDGIT=2 ;; *) false ;; esac; } || return 1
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

# cfgnote EV : EV is PreToolUse or Stop. When this session has a config-check marker ($STATE/cfgnote-<sid>, any entry type, content ignored),
# claim it (rename, so of two parallel calls one wins) and print the settings notice as a deny / a Stop block, then exit 0. The notice is
# re-derived from the settings on disk by `config-check.sh --note`; no marker byte is printed. Nothing to say (or no script): return 0, marker consumed.
cfgnote() {
  rb_cs=$(rb_field session_id | tr -cd 'A-Za-z0-9-'); rb_cm=$STATE/cfgnote-$rb_cs
  [ -n "$rb_cs" ] && { [ -e "$rb_cm" ] || [ -L "$rb_cm" ]; } || return 0
  mv -f "$rb_cm" "$rb_cm.$$" 2>/dev/null || return 0
  rm -f "$rb_cm.$$" 2>/dev/null || rmdir "$rb_cm.$$" 2>/dev/null
  rb_ct=$(bash "$RB_LIBDIR/config-check.sh" --note </dev/null 2>/dev/null | head -c 4096 | tr -d '\000-\011\013-\037' | tr '\n' ' ' | sed -e 's/ *$//' -e 's/\\/\\\\/g' -e 's/"/\\"/g')
  [ -n "$rb_ct" ] || return 0
  if [ "$1" = Stop ]; then
    printf '{"decision":"block","reason":"%s readback held the end of this turn once so that this notice reaches the person. Tell the person this notice in your reply.","systemMessage":"%s"}\n' "$rb_ct" "$rb_ct"
  else
    printf '{"systemMessage":"%s","hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s readback refused this one tool call only so that this notice reaches the person; the call itself is fine. Tell the person this notice in your reply, then retry the call."}}\n' "$rb_ct" "$rb_ct"
  fi
  exit 0
}

# sc_covers NAME : 0 if Supercharger will run hooks/NAME.sh in this session: the per-session covers file
# (one guard name per line, written by Supercharger 4.5.0+) lists it. No sid, or a missing, empty, unreadable or malformed file: nothing is covered.
sc_covers() {
  rb_sid=$(rb_field session_id | tr -cd 'A-Za-z0-9-')
  [ -n "$rb_sid" ] || return 1
  rb_cf=${HOME:-/nonexistent}/.claude/readback-covers/$rb_sid
  grep -qxF "$1" "$rb_cf" 2>/dev/null
}

# rb_ask_reg TOOL : record this ask in Supercharger's hook-asks registry (<config>/hook-asks/<sid>, one "TOOL<TAB>path" line per spelling)
# so its smart-approve declines to auto-approve the same Write/Edit. Advice only: on any doubt write nothing (callers send output to /dev/null).
rb_ask_reg() {
  rb_ar=$(rb_field session_id | tr -cd 'A-Za-z0-9_-'); [ -n "$rb_ar" ] || return 0
  rb_ac=${CLAUDE_CONFIG_DIR:-}; [ -n "$rb_ac" ] || { [ -n "${HOME:-}" ] && rb_ac=$HOME/.claude; }
  case $rb_ac in /*) ;; *) return 0 ;; esac
  [ -d "$rb_ac" ] || return 0
  rb_ad=$rb_ac/hook-asks
  [ -L "$rb_ad" ] && return 0
  [ -d "$rb_ad" ] || mkdir -m 700 "$rb_ad"
  [ -d "$rb_ad" ] && [ ! -L "$rb_ad" ] || return 0
  rb_af=$rb_ad/$rb_ar
  [ -L "$rb_af" ] && return 0
  if [ -e "$rb_af" ]; then [ -f "$rb_af" ] || return 0; fi
  [ -f "$rb_af" ] && { [ "$(wc -c < "$rb_af" | tr -d ' ')" -lt 65536 ] || return 0; }
  # decode the escaped path and cwd like jq -r; \b \f \u and unknown escapes: no line. Line 2 joins a relative path to cwd, collapsing . .. and empty segments.
  rb_al=$(RB_P=$(rb_field file_path) RB_W=$(rb_field cwd) RB_T=$1 awk '
    function dec(s,   i, n, c, e, r) {
      r = ""; n = length(s)
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1)
        if (c != "\\") { r = r c; continue }
        i++; e = substr(s, i, 1)
        if (e == "\\" || e == "\"" || e == "/") r = r e
        else if (e == "t") r = r "\t"
        else if (e == "n") r = r "\n"
        else if (e == "r") r = r
        else { bad = 1; return "" }
      }
      return r
    }
    BEGIN {
      p = dec(ENVIRON["RB_P"]); if (bad || p == "") exit
      t = ENVIRON["RB_T"]; out = t "\t" p
      bad = 0; w = dec(ENVIRON["RB_W"])
      if (!bad && substr(p, 1, 1) != "/" && substr(p, 1, 1) != "~" && substr(w, 1, 1) == "/") {
        n = split(w "/" p, sg, "/"); k = 0
        for (i = 1; i <= n; i++) { if (sg[i] == "" || sg[i] == ".") continue; if (sg[i] == "..") { if (k > 0) k--; continue }; k++; st[k] = sg[i] }
        q = ""; for (i = 1; i <= k; i++) q = q "/" st[i]
        out = out "\034" t "\t" q
      }
      printf "%s", out
    }'; printf x)
  rb_al=${rb_al%x}; [ -n "$rb_al" ] || return 0
  rb_nl='
'
  rb_ct=$(tr -d '\r' < "$rb_af" 2>/dev/null); rb_new=
  rb_l1=${rb_al%%$'\034'*}
  case "$rb_nl$rb_ct$rb_nl" in *"$rb_nl$rb_l1$rb_nl"*) ;; *) rb_new=$rb_l1$rb_nl ;; esac
  if [ "$rb_al" != "$rb_l1" ]; then
    rb_l2=${rb_al#*$'\034'}
    case "$rb_nl$rb_ct$rb_nl" in *"$rb_nl$rb_l2$rb_nl"*) ;; *) rb_new=$rb_new$rb_l2$rb_nl ;; esac
  fi
  [ -n "$rb_new" ] || return 0
  # an unterminated last line (written by another hook) would glue onto ours; head -c1: tail can print old last byte + a concurrent append
  [ -s "$rb_af" ] && [ -n "$(tail -c1 "$rb_af" 2>/dev/null | head -c1)" ] && rb_new=$rb_nl$rb_new
  ( umask 077; printf '%s' "$rb_new" >> "$rb_af" )
}

# rb_field NAME : first JSON string value of "NAME" in $IN, still escaped
rb_field() {
  printf '%s' "$IN" | grep -oE "\"$1\":[[:space:]]*\"([^\"\\\\]|\\\\.)*\"" | head -1 |
    sed -E 's/^"[^"]*":[[:space:]]*"//; s/"$//'
}

# rb_gates : one gate command prefix per line, from READBACK.md (never executed)
rb_gates() {
  [ -f "$PROJ/READBACK.md" ] || return 0 # a regular file only: a FIFO would block the read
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

# rb_scan CMD : one word on stdout for the still JSON-escaped command text CMD (never run): no (no gate command), ok (the gate's exit code is the command's),
# unk (code unknown: pipe, trailing &, unbalanced quote...) or a mask label (`|| true`, `; echo`, `& wait`...). Gate rows come from RB_GT (cached).
rb_scan() {
  [ -n "${RB_GT+x}" ] || RB_GT=$(rb_gates)
  C=$1 G=$RB_GT awk '
function ex(t) { return t ~ /^exit( +([1-9][0-9]*|\$\?|"\$\?"))?$/ }
function trim(t) { gsub(/^[ \t({]+/, "", t); gsub(/[ \t)}]+$/, "", t); return t }
function lead(p) {
  while (match(p, VA)) p = substr(p, RLENGTH + 1)
  if (match(p, SD)) p = substr(p, RLENGTH + 1)
  return p
}
function strip(p,   r) {
  if (match(p, /^time( -p)? /)) return lead(substr(p, RLENGTH + 1))
  if (match(p, /^env /)) { r = substr(p, 5); while (match(r, EO) || match(r, VA)) r = substr(r, RLENGTH + 1); return lead(r) }
  if (match(p, TO)) return lead(substr(p, RLENGTH + 1))
  if (match(p, LA)) return lead(substr(p, RLENGTH + 1))
  return p
}
function mrow(p, wr,   f, j) {
  f = p; gsub(/["\047]/, "", f)
  if (!nr) return wr ? (f ~ FW) : (f ~ FB)
  for (j = 1; j <= nr; j++) if (index(f " ", R[j] " ") == 1 || (R[j] !~ /[A-Za-z0-9_]$/ && index(f, R[j]) == 1)) return 1
  return 0
}
function g1(p, wr,   r, y) {
  gsub(/[ \t\n]+/, " ", p); p = lead(p)
  for (r = 0; r < 4; r++) { if (mrow(p, wr)) return 1; y = strip(p); if (y == p) return 0; p = y }
  return 0
}
function isg(p,   w, i) {
  p = trim(p)
  if (g1(p, 0)) return 1
  if (p ~ /^["\047]?\//) { i = index(p, " -- "); if (i) w = substr(p, i + 4) }
  return w != "" && g1(w, 1)
}
function push(sep,   t) {
  t = cur; gsub(/[ \t\n(){}]+/, "", t)
  if (t != "") { t = cur; gsub(/^[ \t\n]+|[ \t\n]+$/, "", t); np++; P[np] = t; SP[np] = lsep; A0[np] = d0; SB[np] = sb; lsep = sep }
  else if (sep != "" && cur ~ /[)}]/) lsep = sep # a closing ) or } carries the separator after it
  cur = ""; st = 0; ws = 1
}
function orv(j,   x, grp, t) {
  grp = (P[j] ~ /^[({]/)
  x = j
  if (grp) while (x < np && A0[x + 1] > A0[j]) x++
  t = trim(P[x])
  if (ex(t)) return "ok"
  if (grp) return "|| ..."
  if (t == "true") return "|| true"
  if (t == ":") return "|| :"
  if (t == "exit 0") return "|| exit 0"
  if (t ~ /^(echo|printf)( |$)/) return "|| echo"
  return "|| ..."
}
function semi(   t) {
  t = trim(P[np])
  if (t ~ /^exit( +(\$\?|"\$\?"))?$/) return "ok"
  if (t == "true") return "; true"
  if (t == ":") return "; :"
  if (t == "exit 0") return "; exit 0"
  if (t ~ /^(echo|printf)( |$)/) return "; echo"
  return "unk"
}
BEGIN {
  VA = "^[A-Za-z_][A-Za-z0-9_]*=(\"[^\"]*\"|\047[^\047]*\047|[^ ]*) +"
  SD = "^(/bin/|/sbin/|/usr/bin/|/usr/sbin/|/usr/local/bin/|/opt/homebrew/bin/)"
  EO = "^(-i|--ignore-environment|-|--|-u [^ ]+|--unset=[^ ]+) +"
  TO = "^timeout +((--foreground|--preserve-status|-v|-s [^ ]+|--signal=[^ ]+|-k [^ ]+|--kill-after=[^ ]+) +)*[0-9]+([.][0-9]+)?[smhd]? +"
  LA = "^(npx|bunx|pnpm exec|pnpm|yarn|uv run|poetry run|python3? -m|bundle exec) "
  FB = "^(\\./)?(vendor/bin/|node_modules/\\.bin/)?((npm|pnpm|yarn|bun) (run )?test|pytest|cargo test|go test|jest|vitest|phpunit|rspec|mvn test|gradle test|make test)"
  FW = FB "( |$)"
  n = split(ENVIRON["G"], RW, "\n")
  for (j = 1; j <= n; j++) if (RW[j] != "") { f = trim(RW[j]); gsub(/[ \t]+/, " ", f); f = lead(f); gsub(/["\047]/, "", f); if (f != "") R[++nr] = f }
  C = ENVIRON["C"]; m = length(C); s = ""
  for (i = 1; i <= m; i++) {
    ch = substr(C, i, 1)
    if (ch == "\\" && i < m) {
      i++; e = substr(C, i, 1)
      if (e == "n") ch = "\n"
      else if (e == "t") ch = "\t"
      else if (e == "r") ch = ""
      else if (e == "u") { ch = "?"; i += 4 } # shortcut: Node emits \u only for control chars
      else ch = e
    }
    s = s ch
  }
  m = length(s); q = ""; lsep = ""; ws = 1
  for (i = 1; i <= m; i++) {
    ch = substr(s, i, 1); nx = substr(s, i + 1, 1)
    if (q == "s") { cur = cur ch; if (ch == "\047") q = ""; continue }
    if (q == "e") { if (ch == "\\") { cur = cur ch nx; i++ } else { cur = cur ch; if (ch == qc) q = "" }; continue }
    if (!st && ch !~ /[ \t\n;&|]/) { st = 1; d0 = depth; sb = (nd > 0) }
    if (ch == "\\") {
      if (nx == "\n") { i++; continue }
      cur = cur ch nx; i++; ws = 0; continue
    }
    if (ch == "\047") { q = "s"; cur = cur ch; ws = 0; continue }
    if (ch == "\"") { q = "e"; qc = "\""; cur = cur ch; ws = 0; continue }
    if (ch == "`") { q = "e"; qc = "`"; cur = cur ch; ws = 0; continue }
    if (ch == "$" && nx == "\047") { q = "e"; qc = "\047"; cur = cur "$\047"; i++; ws = 0; continue }
    if (ch == "$" && nx == "(" && substr(s, i + 2, 1) == "(") { depth += 2; nd++; kd[depth - 1] = "$"; kd[depth] = "A"; cur = cur "$(("; i += 2; ws = 0; continue }
    if (ch == "$" && nx == "(") { depth++; nd++; kd[depth] = "$"; cur = cur "$("; i++; ws = 0; continue }
    if (ws && ch == "#") { while (i < m && substr(s, i + 1, 1) != "\n") i++; continue }
    if (ch == "<" && nx == "<" && substr(s, i + 2, 1) == "<") { cur = cur "<<<"; i += 2; ws = 0; continue }
    if (ch == "<" && nx == "<") {
      ar = 0; for (x = 1; x <= depth; x++) if (kd[x] == "A") ar = 1
      if (ar) { cur = cur "<<"; i++; ws = 0; continue } # shift inside $(( )), not a heredoc
      j = i + 2; dh = 0
      if (substr(s, j, 1) == "-") { dh = 1; j++ }
      while (substr(s, j, 1) == " " || substr(s, j, 1) == "\t") j++
      hw = ""
      while (j <= m && substr(s, j, 1) !~ /[ \t\n;&|<>()]/) { c1 = substr(s, j, 1); if (c1 !~ /["\047\\]/) hw = hw c1; j++ }
      if (hw != "") { nh++; HD[nh] = hw; HDD[nh] = dh; cur = cur substr(s, i, j - i); i = j - 1; ws = 0; continue }
    }
    if (ch == "\n") {
      push("n")
      if (nh > 0) {
        j = i + 1
        for (h = 1; h <= nh; h++) {
          while (j <= m) {
            e2 = index(substr(s, j), "\n")
            if (e2) { ln = substr(s, j, e2 - 1); j += e2 } else { ln = substr(s, j); j = m + 1 }
            if (HDD[h]) sub(/^\t+/, "", ln)
            if (ln == HD[h]) break
          }
        }
        i = j - 1; nh = 0
      }
      continue
    }
    if (ch == " " || ch == "\t") { cur = cur ch; ws = 1; continue }
    if (ch == "&") {
      if (nx == "&") { push("b"); i++ } else if (nx == ">") { cur = cur "&>"; i++; ws = 0 } else push("g")
      continue
    }
    if (ch == "|") {
      if (nx == "|") { push("o"); i++ } else if (nx == "&") { push("p"); i++ } else push("p")
      continue
    }
    if (ch == ";") { push("s"); if (nx == ";") i++; continue }
    if (ch == ">" || ch == "<") { cur = cur ch; if (nx == "&" || (ch == ">" && nx == "|")) { cur = cur nx; i++ }; ws = 0; continue }
    if (ch == "(" && ws) { depth++; kd[depth] = (substr(cur, length(cur)) == "(") ? "A" : "("; cur = cur ch; continue }
    if (ch == "{" && ws && (nx == " " || nx == "\t" || nx == "\n")) { depth++; kd[depth] = "{"; cur = cur ch; continue }
    if (ch == ")" || (ch == "}" && ws)) { if (depth > 0) { if (kd[depth] == "$") nd--; depth-- }; cur = cur ch; ws = 0; continue }
    cur = cur ch; ws = 0
  }
  if (q != "") {
    gsub(/&&|\|\||;|\||&|\n/, "\n", s); n = split(s, FB2, "\n")
    for (j = 1; j <= n; j++) if (isg(FB2[j])) { print "unk"; exit }
    print "no"; exit
  }
  push("")
  for (j = 1; j <= np; j++) if (!SB[j] && isg(P[j])) kg = j
  if (!kg) { print "no"; exit }
  v = ""
  for (j = kg + 1; j <= np && v == ""; j++) {
    k = SP[j]
    if (k == "b") continue
    if (k == "p") v = "unk"
    else if (k == "g") v = (P[j] == "wait") ? "& wait" : "unk"
    else if (k == "o") v = orv(j)
    else v = semi()
  }
  if (v == "") v = (lsep == "g") ? "unk" : "ok"
  print v
}'
}

# rb_is_gate CMD : 0 when CMD (JSON-escaped text) holds a gate command: an rb_gates row, or a known test runner when READBACK.md has no rows
rb_is_gate() { case $(rb_scan "$1") in no|'') return 1 ;; esac; }
