#!/usr/bin/env bash
# Stop: block a done/passes/fixed claim that has no command after the last edit, or cites no exit code.
set -u
. "$(dirname "$0")/lib.sh" || exit 0
rb_on claim-check || exit 0
rb_read || exit 0
printf '%s' "$IN" | grep -qE '"stop_hook_active":[[:space:]]*true' && exit 0
sc_covers claim-evidence-gate && exit 0
msg=$(rb_field last_assistant_message | sed 's/\\[nrt]/ /g' | tr 'A-Z' 'a-z' |
  sed -E "s/not (done|fixed|checked|run)//g; s/isn.t (done|fixed)//g; s/is not (done|fixed)//g; s/once (this|it) is done//g; s/nothing is (done|fixed)//g; s/(done|fixed)-//g")
[ -n "$msg" ] || exit 0
printf '%s' "$msg" | grep -qE '(^|[^a-z])(done|fixed|(tests?|suite|build|checks?|ci|lint|everything)( (is|are))?( now)? (pass(es|ed|ing)?|green)|all (tests )?pass(ed|ing)?)([^a-z-]|$)' || exit 0
tp=$(rb_field transcript_path); [ -n "$tp" ] && [ -f "$tp" ] && [ -r "$tp" ] || exit 0
set -- $(tail -c 4194304 "$tp" 2>/dev/null | awk '
  /"type":"user"/ && !/"tool_result"/ && !/"isMeta":true/ { t=NR }
  /"type":"tool_use"/ && /"name":"(Edit|Write|MultiEdit|NotebookEdit)"/ { e=NR }
  /"type":"tool_use"/ && /"name":"Bash"/ { b=NR }
  END { print t+0, e+0, b+0 }')
[ $# -eq 3 ] || exit 0
[ "$2" -gt "$1" ] || exit 0
if [ "$3" -le "$2" ]; then w="no command ran after the last edit"
elif printf '%s' "$msg" | grep -qE 'exit( code| status)?[ :=]*-?[0-9]+|exited [0-9]+'; then exit 0
else w="the reply cites no exit code"; fi
printf '{"decision":"block","reason":"readback: you reported done/passes/fixed, but %s. Run the gate, then report the command, its exit code and the environment, or say unknown."}\n' "$w"
exit 0
