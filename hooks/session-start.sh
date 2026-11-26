#!/usr/bin/env bash
# SessionStart: print the rule, then a short note naming Supercharger guards that make readback's hooks stand down.
set -u
D=$(dirname "$0")
cat "$D/../rules/readback.md" 2>/dev/null
(
  . "$D/lib.sh" || exit 0
  rb_on || exit 0
  rb_read || IN=
  [ -d "$STATE" ] && find "$STATE" -maxdepth 1 -type f -name 'fails-*' -mtime +7 -exec rm -f {} + 2>/dev/null
  a=""; for g in test-integrity-guard test-mask-guard; do sc_covers $g && a="$a${a:+, }$g"; done
  b=""; sc_covers claim-evidence-gate && b=claim-evidence-gate
  c=""; sc_covers failure-tracker && c=failure-tracker
  [ -n "$a$b$c" ] || exit 0
  echo; echo "Supercharger enforces parts of this rule here; readback's own hooks stand down:"
  [ -n "$a" ] && echo "- tests not weakened: $a"
  [ -n "$b" ] && echo "- evidence for done/passes: $b"
  [ -n "$c" ] && echo "- two failures at one gate: $c"
) || true
exit 0
