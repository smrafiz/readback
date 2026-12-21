#!/usr/bin/env bash
# Stop: block a done/passes/fixed claim that has no command after the last edit, or cites no exit code.
set -u
. "$(dirname "$0")/lib.sh" || exit 0
rb_on claim-check || exit 0
rb_read || exit 0
cfgnote Stop # before stop_hook_active and sc_covers: the notice is not claim evidence, and a claimed marker cannot loop
printf '%s' "$IN" | grep -qE '"stop_hook_active":[[:space:]]*true' && exit 0
sc_covers claim-evidence-gate && exit 0
msg=$(rb_field last_assistant_message | sed 's/\\[nrt]/ /g' | tr 'A-Z' 'a-z' |
  sed -E "s/not (done|fixed|checked|run)//g; s/isn.t (done|fixed)//g; s/is not (done|fixed)//g; s/once (this|it) is done//g; s/nothing is (done|fixed)//g; s/(done|fixed)-//g")
[ -n "$msg" ] || exit 0
printf '%s' "$msg" | grep -qE '(^|[^a-z])(done|fixed|(tests?|suite|build|checks?|ci|lint|everything)( (is|are))?( now)? (pass(es|ed|ing)?|green)|all (tests )?pass(ed|ing)?)([^a-z-]|$)' || exit 0
tp=$(rb_field transcript_path); [ -n "$tp" ] || exit 0
[ -f "$tp" ] && [ -r "$tp" ] || { printf '%s\n' '{"decision":"block","reason":"readback cannot check this claim: the session transcript is missing (deleted?). Tell the person."}'; exit 0; }
RB_GT=$(rb_gates) # cached for rb_scan
gw=$(printf '%s\n' "$RB_GT" | awk '{ print $1 }')
[ -n "$gw" ] || gw=$(printf '%s\n' npm pnpm yarn bun pytest cargo go jest vitest phpunit rspec mvn gradle make)
# line 1: turn start, last edit, last Bash; then (newest first) the Bash commands after the last edit that name a gate word, with their real exit code
# shortcut: 20 candidates, raise if real transcripts hit it
CX='{"decision":"block","reason":"readback cannot check this claim: it could not read the session transcript (no temp file, or a read failed). Tell the person."}'
d=$(mktemp -d "${TMPDIR:-/tmp}/readback-cc.XXXXXX" 2>/dev/null) || d=$(mktemp -d /tmp/readback-cc.XXXXXX 2>/dev/null) || { printf '%s\n' "$CX"; exit 0; }
trap 'rm -rf "$d"' EXIT
# one read of the window; grep lists every "uuid" key on every line (linear), so a nested one cannot hide a line's own uuid
tail -c 4194304 "$tp" > "$d/w" 2>/dev/null || { printf '%s\n' "$CX"; exit 0; }
grep -aon '"uuid":"[A-Za-z0-9-]\{1,64\}"' "$d/w" > "$d/g" 2>/dev/null; [ $? -le 1 ] || { printf '%s\n' "$CX"; exit 0; }
[ -f "$d/g" ] || { printf '%s\n' "$CX"; exit 0; } # a failed > "$d/g" returns 1 like a grep with no match
ai=$(GW=$gw UG=$d/g awk '
  BEGIN { n = split(ENVIRON["GW"], gw, "\n")
    while ((getline l < ENVIRON["UG"]) > 0) { k = index(l, ":"); u = substr(l, k + 9, length(l) - k - 9); if (!(u in fu)) fu[u] = substr(l, 1, k - 1) + 0 } }
  /"type":"user"/ && !/"tool_result"/ && !/"isMeta":true/ && !/"type":"assistant"/ && match($0, /"uuid":"[A-Za-z0-9-]+"/) && RLENGTH <= 73 && fu[substr($0, RSTART + 8, RLENGTH - 9)] == NR { pu[substr($0, RSTART + 8, RLENGTH - 9)] = NR }
  substr($0, 1, 15) == "{\"parentUuid\":\"" { p = substr($0, 16); p = substr(p, 1, index(p, "\"") - 1); if ((p in pu) && pu[p] < NR && pu[p] > t) t = pu[p] }
  /"type":"tool_use"/ && /"name":"(Edit|Write|MultiEdit|NotebookEdit)"/ { e=NR; c=0 }
  /"type":"tool_use"/ && /"name":"Bash"/ {
    b=NR
    if (match($0, /"command":"([^"\\]|\\.)*"/) && RLENGTH <= 4110) {
      cmd = substr($0, RSTART + 11, RLENGTH - 12)
      for (i = 1; i <= n; i++) if (gw[i] != "" && index(cmd, gw[i])) {
        id = ""; if (match($0, /"type":"tool_use","id":"[^"]*"/)) id = substr($0, RSTART + 24, RLENGTH - 25)
        c++; cid[c % 20] = id; cc[c % 20] = cmd; break }
    } }
  /"tool_use_id":"/ && /"type":"tool_result"/ && match($0, /"tool_use_id":"[^"]*"/) {
    id = substr($0, RSTART + 15, RLENGTH - 16); r = 0
    if (/"is_error":true/) { r = "?"; if (match($0, /("content":"|"text":")Exit code [0-9]+/)) { r = substr($0, RSTART, RLENGTH); sub(/.*Exit code /, "", r) } } # only the result'"'"'s own leading line, not output text
    else if (/("content":"|"text":")Command running in background with ID/) r = "?" # a background run has no exit code yet
    rc[id] = r }
  END { print t+0, e+0, b+0
        for (k = c; k > c - 20 && k > 0; k--) print cid[k % 20] "|" ((cid[k % 20] in rc) ? rc[cid[k % 20]] : "") "|" cc[k % 20] }' "$d/w")
set -- $(printf '%s\n' "$ai" | head -1)
[ $# -eq 3 ] || exit 0
[ "$1" -gt 0 ] || { printf '%s\n' '{"decision":"block","reason":"readback cannot check this claim: the session transcript holds no turn start (emptied, or one turn over 4 MB). Tell the person."}'; exit 0; }
[ "$2" -gt "$1" ] || exit 0
if [ "$3" -le "$2" ]; then w="no command ran after the last edit"
else
  rc=; found=
  while IFS='|' read -r id r c; do
    [ -n "$c" ] || continue
    v=$(rb_scan "$c"); case $v in no) continue ;; '') exit 0 ;; esac; found=1; rc=$r; break
  done <<EOC
$(printf '%s\n' "$ai" | sed 1d)
EOC
  cited=$(printf '%s' "$msg" | grep -oE 'exit( code| status)?[ :=]*-?[0-9]+|exited [0-9]+' | grep -oE -- '-?[0-9]+$')
  if [ -z "$found" ]; then w="no gate command ran after the last edit"
  elif [ -z "$cited" ]; then w="the reply cites no exit code"
  elif [ "$v" != ok ] && [ "$v" != unk ]; then w="the gate command's exit code was masked ($v)"
  else
    case $rc in ''|'?') exit 0 ;; esac # no result line or no number: unknown, fail open
    case " $(printf '%s' "$cited" | tr '\n' ' ') " in *" $rc "*) exit 0 ;; esac
    if [ "$v" != unk ]; then w="the reply cites exit $(printf '%s' "$cited" | head -1) but the last gate command exited $rc"
    else case " $(printf '%s' "$cited" | tr '\n' ' ') " in *" 0 "*) ;; *) exit 0 ;; esac # unknown gate code: block only a cited 0
      w="the reply cites exit 0 but the command's exit code was $rc and the gate's own exit code is unknown (pipe, later command or &): restate the claim"; fi
  fi
fi
printf '{"decision":"block","reason":"readback: you reported done/passes/fixed, but %s. Run the gate, then report the command, its exit code and the environment, or say unknown."}\n' "$w"
exit 0
