#!/usr/bin/env bash
# Usage: replay-summary.sh <replay-log.tsv>
# Totals a replay log (format: templates/replay-log.tsv) per bug class.
#   gate     = a gate caught the bug
#   review   = no gate caught it; the reviewer reported it as MUST or SHOULD
#              and the reproduction did not fail to hold
#   weak     = reported only as CONSIDER or Pre-existing
#   missed   = nothing reported it
set -eu
[ $# -eq 1 ] && [ -f "$1" ] || { echo "usage: $0 <replay-log.tsv>" >&2; exit 2; }
awk -F'\t' '
  /^#/ || NF == 0 { next }
  !hdr { for (i = 1; i <= NF; i++) col[$i] = i; hdr = 1
         split("case bug_class gate_caught review_result repro_held false_other cost_usd", need, " ")
         for (k in need) if (!(need[k] in col)) { print "ERROR: missing column " need[k] > "/dev/stderr"; bad = 1; exit 2 }
         next }
  {
    c = $col["bug_class"]; if (!(c in n)) order[++nc] = c
    n[c]++; N++
    g = ($col["gate_caught"] == "yes")
    r = $col["review_result"]; held = ($col["repro_held"] != "no")
    if (g) { gate[c]++; G++ }
    else if ((r == "MUST" || r == "SHOULD") && held) { rev[c]++; R++ }
    else if (r == "CONSIDER" || r == "PRE") { weak[c]++; W++ }
    else { miss[c]++; M++ }
    F += $col["false_other"]; cost += $col["cost_usd"]
  }
  END {
    if (bad) exit 2
    printf "%-20s %5s %5s %6s %5s %6s\n", "bug_class", "cases", "gate", "review", "weak", "missed"
    for (i = 1; i <= nc; i++) { c = order[i]
      printf "%-20s %5d %5d %6d %5d %6d\n", c, n[c], gate[c], rev[c], weak[c], miss[c] }
    printf "%-20s %5d %5d %6d %5d %6d\n", "TOTAL", N, G, R, W, M
    printf "false findings per case: %.2f\n", (N ? F / N : 0)
    printf "review cost: $%.2f total", cost
    if (R) printf ", $%.2f per bug caught only by review\n", cost / R; else printf ", no bug caught only by review\n"
  }' "$1"
