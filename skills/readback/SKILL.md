---
name: readback
description: Use for any code change in a project with READBACK.md. Tiers the change with a script, then runs the steps that tier needs by calling the other readback skills.
---
# readback

Front door. It decides nothing itself: the script tiers, the other skills do the steps.

## Steps
1. Before building, if the files you plan to touch match a `T2` glob in the Tier map, start with readback-plan. Otherwise build, then tier.
2. Tier: `bash scripts/readback-tier.sh [--min T<n>] [target]`, unpiped, then read the exit code. Script locations, first that exists: `${CLAUDE_PLUGIN_ROOT}/scripts/`, `./.claude/scripts/`, `./.agents/scripts/`, `~/.claude/scripts/`, `~/.agents/scripts/` (all `readback-tier.sh`). Non-zero means no tier: print the reason, fix its cause (no map: readback-init; bad target: pass one) and re-run. Never pick a tier by hand.
3. Follow the printed `Process:` line:
   - T0: gates only.
   - T1: gates, then one readback-review.
   - T2: readback-plan (if not already done), gates, readback-review.
   Gates run unpiped with the exit code checked, as in the rule.
4. Read the diff yourself for input loops and state machines. Grep cannot see them, the script's last line says so, and no tier skips this. If the output has a `custom triggers` line, apply that text while reading. A hit you find raises the tier: re-run with `--min T<n>`.
5. After each review round, readback-triage: caps, issues list. Re-run the script when the fix diff grows, with `--min` set to the tier you had, so a re-run never lowers it.
6. Two failed attempts at the same gate, or the end of a chunk: readback-handoff, then continue in a fresh session.
7. End the reply with the `## Issues` list.
