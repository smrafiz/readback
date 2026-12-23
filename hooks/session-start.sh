#!/usr/bin/env bash
# SessionStart: print the rule, then a short note naming Supercharger guards that make readback's hooks stand down.
# Two meanings of off: the Hooks off row and READBACK_HOOKS never hide the rule; an off flag (scripts/readback-toggle.sh) does:
# the plugin copy then prints only a notice, no rule. The installed copy prints no rule (<CFG>/rules/readback.md already loads it)
# and prints the notice only when it would act itself. Any doubt about the flag prints the rule as before.
set -u
D=$(dirname "$0")
w=$(
  . "$D/lib.sh" || exit 0
  rb_flag_off || exit 0
  if [ -f "$D/.installed" ]; then rb_plugin_on && exit 0; rb_dup_user session-start && exit 0; fi
  printf '%s' "$RB_FLAG"
) 2>/dev/null
if [ -n "$w" ]; then
  if [ -f "$D/.installed" ]; then on=/readback-on; else on=/readback:readback-on; fi
  echo "readback is OFF ($w). Tell the person once. Do not apply the readback workflow until $on."
  exit 0
fi
cat "$D/../rules/readback.md" 2>/dev/null
(
  . "$D/lib.sh" || exit 0
  rb_on session-start || exit 0
  rb_read || IN=
  [ -d "$STATE" ] && find "$STATE" -maxdepth 1 -type f \( -name 'fails-*' -o -name 'cfgnote-*' \) -mtime +7 -exec rm -f {} + 2>/dev/null
  a=""; for g in test-integrity-guard test-mask-guard; do sc_covers $g && a="$a${a:+, }$g"; done
  b=""; sc_covers claim-evidence-gate && b=claim-evidence-gate
  c=""; sc_covers failure-tracker && c=failure-tracker
  [ "$RB_MDGIT" = 1 ] && echo "readback: READBACK.md is missing here but tracked in git, so readback stays ON. Tell the person."
  [ "$RB_MDGIT" = 2 ] && echo "readback: READBACK.md is missing here and git could not read this repo, so readback stays ON. Tell the person."
  [ -n "$RB_FLAG_BAD" ] && echo "readback: an off flag for $RB_FLAG_BAD was not set by a person-typed /readback-off, so readback stays ON. Tell the person; /readback-off sets a trusted one."
  [ -n "$RB_OFFWARN" ] && echo "readback: $RB_OFFWARN"
  bash "$D/config-check.sh" --note </dev/null 2>/dev/null | head -c 4096 | while IFS= read -r l; do printf '%s Tell the person once.\n' "$l"; done
  [ -n "$a$b$c" ] || exit 0
  echo; echo "Parts of this rule may be covered by Supercharger here; readback's own hooks stand down for these:"
  [ -n "$a" ] && echo "- tests not weakened: $a"
  [ -n "$b" ] && echo "- evidence for done/passes: $b"
  [ -n "$c" ] && echo "- two failures at one gate: $c"
) || true
exit 0
